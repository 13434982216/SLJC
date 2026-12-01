-- 八哥许愿池盈亏账本：每次点进许愿池开一局，每投一件结算一条。
-- 账面口径统一用物资目录价（TradeItem.price）：投入即计 -投入价，揭晓时按奖品目录价计 +奖品价，
-- 被叼走则奖品记 0。单次盈亏 = 奖品价 - 投入价，本局总盈亏 = 全部条目单次盈亏之和。
-- 账本落盘，离开页面或重进都不会丢；只有真正投放过的局才会留在历史里。
local Inventory = require("TradeInventory")

---@class WishLedgerSummary
---@field id integer
---@field startedAt integer
---@field invested integer
---@field returned integer
---@field net integer
---@field plays integer
---@field steals integer

local Ledger = {}

local LEDGER_PATH = "wishpool_ledger.json"
local LEDGER_VERSION = 1
-- 历史最多保留 20 局，避免文件无限增长。
local MAX_ROUNDS = 20
-- 单局条目上限：正常玩法一次只处理一件，远达不到。
local MAX_ENTRIES = 500

---@class WishLedgerEntry
---@field seq integer 本局内递增序号
---@field sourceId string 投入物资 id
---@field sourcePrice integer 投入时的目录价
---@field rewardId string? 奖品 id；被叼走为 nil
---@field rewardPrice integer 奖品目录价；被叼走为 0
---@field settled boolean 是否已揭晓
---@field outcome string "higher" | "lower" | "steal" | "rolling"
---@field time integer 揭晓时间戳（秒）

---@class WishLedgerRound
---@field id integer 局号，单调递增
---@field startedAt integer 进入页面时间戳（秒）
---@field entries WishLedgerEntry[]
---@field invested integer 累计投入
---@field returned integer 累计回收
---@field net integer 总盈亏 = 回收 - 投入
---@field plays integer 已揭晓的投放次数
---@field steals integer 被叼走次数

---@type WishLedgerRound[]
local rounds_ = {}
---@type WishLedgerRound?
local current_ = nil
local nextRoundId_ = 1
local loaded_ = false

local function PriceOf(id)
    local item = id and Inventory:GetItem(id) or nil
    return item and math.max(0, math.floor(item.price or 0)) or 0
end

-- ============================================================================
-- 持久化
-- ============================================================================

---@param raw any
---@return WishLedgerEntry?
local function SanitizeEntry(raw)
    if type(raw) ~= "table" or type(raw.sourceId) ~= "string" then return nil end
    local outcome = type(raw.outcome) == "string" and raw.outcome or "rolling"
    if outcome ~= "higher" and outcome ~= "lower" and outcome ~= "steal" then outcome = "lower" end
    local rewardId = type(raw.rewardId) == "string" and raw.rewardId or nil
    return {
        seq = math.max(1, math.floor(tonumber(raw.seq) or 1)),
        sourceId = raw.sourceId,
        sourcePrice = math.max(0, math.floor(tonumber(raw.sourcePrice) or 0)),
        rewardId = rewardId,
        rewardPrice = rewardId and math.max(0, math.floor(tonumber(raw.rewardPrice) or 0)) or 0,
        settled = raw.settled ~= false,
        outcome = outcome,
        time = math.max(0, math.floor(tonumber(raw.time) or 0)),
    }
end

--- 统计永远由条目推导，容忍手工改过的存档。
---@param round WishLedgerRound
local function Recalculate(round)
    local invested, returned, plays, steals = 0, 0, 0, 0
    for _, entry in ipairs(round.entries) do
        invested = invested + entry.sourcePrice
        if entry.settled then
            plays = plays + 1
            returned = returned + entry.rewardPrice
            if entry.outcome == "steal" then steals = steals + 1 end
        end
    end
    round.invested = invested
    round.returned = returned
    round.net = returned - invested
    round.plays = plays
    round.steals = steals
end

---@return WishLedgerRound[]
local function ReadLedgerFile()
    if not fileSystem:FileExists(LEDGER_PATH) then return {} end
    local file = File(LEDGER_PATH, FILE_READ)
    if not file or not file:IsOpen() then
        if file then file:Dispose() end
        return {}
    end
    local text = file:ReadString()
    file:Dispose()
    local ok, data = pcall(cjson.decode, text)
    if not ok or type(data) ~= "table" or data.version ~= LEDGER_VERSION
        or type(data.rounds) ~= "table" then return {} end
    local result, highest = {}, 0
    for _, raw in ipairs(data.rounds) do
        if type(raw) == "table" and type(raw.id) == "number" then
            local entries = {}
            if type(raw.entries) == "table" then
                for _, rawEntry in ipairs(raw.entries) do
                    local entry = SanitizeEntry(rawEntry)
                    if entry then entries[#entries + 1] = entry end
                end
            end
            if #entries > MAX_ENTRIES then
                local trimmed = {}
                for index = #entries - MAX_ENTRIES + 1, #entries do
                    trimmed[#trimmed + 1] = entries[index]
                end
                entries = trimmed
            end
            ---@type WishLedgerRound
            local round = {
                id = math.floor(raw.id),
                startedAt = math.max(0, math.floor(tonumber(raw.startedAt) or 0)),
                entries = entries, invested = 0, returned = 0, net = 0, plays = 0, steals = 0,
            }
            Recalculate(round)
            result[#result + 1] = round
            highest = math.max(highest, round.id)
        end
    end
    table.sort(result, function(a, b) return a.id < b.id end)
    if #result > MAX_ROUNDS then
        local trimmed = {}
        for index = #result - MAX_ROUNDS + 1, #result do
            trimmed[#trimmed + 1] = result[index]
        end
        result = trimmed
    end
    nextRoundId_ = math.max(nextRoundId_, highest + 1)
    return result
end

--- 写盘成功才采纳传入列表；失败时内存与磁盘都保持旧状态。
---@param list WishLedgerRound[]
---@return boolean ok
local function WriteLedger(list)
    local encoded, text = pcall(cjson.encode, { version = LEDGER_VERSION, rounds = list })
    if not encoded then
        print("[盈亏] 账本序列化失败，保留原状态")
        return false
    end
    local file = File(LEDGER_PATH, FILE_WRITE)
    if not file or not file:IsOpen() then
        if file then file:Dispose() end
        print("[盈亏] 账本写入失败，保留原状态")
        return false
    end
    local written = file:WriteString(text)
    file:Dispose()
    if not written then
        print("[盈亏] 账本写入失败，保留原状态")
        return false
    end
    rounds_ = list
    return true
end

--- 当前内存账本副本，追加/删除条目时在这份副本上改，写盘成功才替换 rounds_。
---@return WishLedgerRound[]
local function CopyRounds()
    local list = {}
    for index, round in ipairs(rounds_) do list[index] = round end
    return list
end

--- 读一次本地账本；重复调用无副作用。
function Ledger.Load()
    if loaded_ then return end
    loaded_ = true
    rounds_ = ReadLedgerFile()
end

-- ============================================================================
-- 局的生命周期
-- ============================================================================

--- 进入许愿池时开一局。同一页面重复 Show（还没 Hide）沿用原局，不拆成两条记录。
---@param now integer?
---@return WishLedgerRound
function Ledger.BeginSession(now)
    Ledger.Load()
    if current_ then return current_ end
    ---@type WishLedgerRound
    local round = {
        id = nextRoundId_, startedAt = math.floor(now or os.time()),
        entries = {}, invested = 0, returned = 0, net = 0, plays = 0, steals = 0,
    }
    nextRoundId_ = nextRoundId_ + 1
    local list = CopyRounds()
    list[#list + 1] = round
    if #list > MAX_ROUNDS then table.remove(list, 1) end
    -- 写盘失败也要有可用的本局：留在内存里，后续条目继续尝试落盘。
    if not WriteLedger(list) then rounds_[#rounds_ + 1] = round end
    current_ = round
    print(string.format("[盈亏] 新一局 #%d 开始", round.id))
    return round
end

--- 离开页面：未揭晓的条目按已记录的结局收口（结局在投入时就已确定），
--- 一局都没投放就整条丢掉，避免历史里堆空记录。
function Ledger.EndSession()
    local round = current_
    current_ = nil
    if not round then return end
    if #round.entries == 0 then
        local list = {}
        for _, item in ipairs(rounds_) do
            if item.id ~= round.id then list[#list + 1] = item end
        end
        -- 写盘失败也无妨，History() 会过滤掉空局。
        WriteLedger(list)
        rounds_ = list
        return
    end
    local pending = false
    for _, entry in ipairs(round.entries) do
        if not entry.settled then
            entry.settled = true
            pending = true
        end
    end
    if pending then
        Recalculate(round)
        Ledger.Save()
    end
end

-- ============================================================================
-- 记账
-- ============================================================================

--- 投入瞬间记一条。结局在 Service.Offer 返回时其实已经确定（奖品已进待领取列表），
--- 这里先存下结局但保持「未揭晓」，界面在揭晓前显示"结算中…"，不会剧透。
--- 万一玩家在两段之间退出，下次进入时由 BeginSession 收口。
---@param source TradeItem
---@param outcomeKey string
---@param rewardId string?
---@return WishLedgerEntry?
function Ledger.RecordOffer(source, outcomeKey, rewardId)
    local round = current_
    if not round then return nil end
    local seq = (#round.entries > 0 and round.entries[#round.entries].seq or 0) + 1
    ---@type WishLedgerEntry
    local entry = {
        seq = seq, sourceId = source.id, sourcePrice = PriceOf(source.id),
        rewardId = rewardId, rewardPrice = PriceOf(rewardId),
        settled = false, outcome = outcomeKey,
        time = math.floor(os.time()),
    }
    round.entries[#round.entries + 1] = entry
    if #round.entries > MAX_ENTRIES then table.remove(round.entries, 1) end
    Recalculate(round)
    Ledger.Save()
    return entry
end

--- 揭晓：把投入时记下的那条标记为已结算，总盈亏从此计入奖品价值。
--- 传入实际揭晓结果时以它为准，用来校正待领取奖品丢失之类的极端偏差。
--- 找不到对应未结算条目（已结束的上一局遗留）时什么都不做，绝不凭空补一条重复账。
---@param sourceId string
---@param outcomeKey string?
---@param rewardId string?
---@return WishLedgerEntry?
function Ledger.Settle(sourceId, outcomeKey, rewardId)
    local round = current_
    if not round then return nil end
    local target = nil
    for index = #round.entries, 1, -1 do
        local entry = round.entries[index]
        if not entry.settled and entry.sourceId == sourceId then
            target = entry
            break
        end
    end
    if not target then return nil end
    if outcomeKey then target.outcome = outcomeKey end
    if target.outcome == "steal" then
        target.rewardId, target.rewardPrice = nil, 0
    elseif rewardId then
        target.rewardId, target.rewardPrice = rewardId, PriceOf(rewardId)
    end
    target.settled = true
    target.time = math.floor(os.time())
    Recalculate(round)
    Ledger.Save()
    return target
end

--- 把内存账本写回磁盘；写失败只打日志，不影响玩法。
---@return boolean ok
function Ledger.Save()
    local ok = WriteLedger(CopyRounds())
    if not ok then print("[盈亏] 账本保存失败，本条只在本局内可见") end
    return ok
end

--- 用于测试/重置：清空账本并落盘。
function Ledger.Clear()
    rounds_ = {}
    current_ = nil
    loaded_ = true
    nextRoundId_ = 1
    WriteLedger({})
end

-- ============================================================================
-- 查询
-- ============================================================================

---@return WishLedgerRound?
function Ledger.CurrentRound()
    return current_
end

--- 本局统计；没有当前局时返回全零，界面可直接渲染。
---@return { id: integer, startedAt: integer, invested: integer, returned: integer, net: integer, plays: integer, steals: integer }
function Ledger.Summary()
    local round = current_
    if not round then
        ---@type WishLedgerSummary
        return { id = 0, startedAt = 0, invested = 0, returned = 0, net = 0, plays = 0, steals = 0 }
    end
    ---@type WishLedgerSummary
    return {
        id = round.id, startedAt = round.startedAt,
        invested = round.invested, returned = round.returned, net = round.net,
        plays = round.plays, steals = round.steals,
    }
end

--- 本局条目（按记录顺序）。
---@return WishLedgerEntry[]
function Ledger.Entries()
    local round = current_
    if not round then return {} end
    local copy = {}
    for index, entry in ipairs(round.entries) do copy[index] = entry end
    return copy
end

--- 全部已落盘的局（含当前局），按编号升序。主要供测试与调试使用。
---@return WishLedgerRound[]
function Ledger.Rounds()
    Ledger.Load()
    local copy = {}
    for index, round in ipairs(rounds_) do copy[index] = round end
    return copy
end

--- 已结束的历史各局，最近的在前。
---@return WishLedgerRound[]
function Ledger.History()
    Ledger.Load()
    local list = {}
    for index = #rounds_, 1, -1 do
        local round = rounds_[index]
        if round ~= current_ and #round.entries > 0 then list[#list + 1] = round end
    end
    return list
end

return Ledger