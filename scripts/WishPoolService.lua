-- 八哥许愿池结算：消耗一件仓库物资，按权重给出升值/贬值/被叼走三种结局。
-- 兑换所得不会直接进仓库，而是作为"待领取奖品"留在许愿池里，由玩家手动拖回仓库，
-- 与搜刮撤离后的收纳流程一致。待领取奖品单独持久化，离开页面或重进都不会丢失。
local Inventory = require("TradeInventory")
local Config = require("WishPoolConfig")

local Service = {}

local PENDING_PATH = "wishpool_pending.json"
local PENDING_VERSION = 1
local MAX_PENDING = 64

---@class WishPendingEntry
---@field uid number
---@field id string 物品 id
---@field rotated boolean? 领取时的朝向，仅用于展示

---@class WishResult
---@field outcome WishOutcome
---@field source TradeItem 投入的物资
---@field reward TradeItem? 兑换得到的物资；被叼走时为 nil
---@field pendingUid number? 兑换所得在待领取列表中的编号
---@field message string
---@field voice string 结算语音名（GameAudio 的 effect key）

---@type WishPendingEntry[]
local pending_ = {}
local nextUid_ = 1
local loaded_ = false

local function MaterialPool()
    local pool = {}
    for _, item in ipairs(Inventory.Items) do
        -- 八哥只认金色与红色：奖品池同样只在这些品质里挑，避免换回来一件它自己都不收的货。
        if item.category == "material" and item.price > 0 and Config.IsOfferableGrade(item.grade) then
            pool[#pool + 1] = item
        end
    end
    return pool
end

-- 在比原物资更贵/更便宜的候选里，挑价值最接近目标倍率的若干件，再按距离加权抽取。
-- 距离越近权重越高，结果仍然随机，不会永远给出同一件。
---@param source TradeItem
---@param pool TradeItem[]
---@param higher boolean
---@return TradeItem?
local function PickCandidate(source, pool, higher)
    local candidates = {}
    for _, item in ipairs(pool) do
        if item.id ~= source.id and (higher and item.price > source.price or not higher and item.price < source.price) then
            candidates[#candidates + 1] = item
        end
    end
    if #candidates == 0 then return nil end
    local target = source.price * (higher and Config.HigherMultiplier or Config.LowerMultiplier)
    table.sort(candidates, function(a, b)
        local da, db = math.abs(a.price - target), math.abs(b.price - target)
        return da == db and a.id < b.id or da < db
    end)
    local count = math.min(#candidates, Config.CandidateWindow)
    local total = 0
    for index = 1, count do total = total + 1 / index end
    local roll = math.random() * total
    for index = 1, count do
        roll = roll - 1 / index
        if roll <= 0 then return candidates[index] end
    end
    return candidates[1]
end

-- ============================================================================
-- 待领取奖品：单文件持久化，写失败即整体回滚，绝不吞物资
-- ============================================================================

local function ReadPendingFile()
    if not fileSystem:FileExists(PENDING_PATH) then return {} end
    local file = File(PENDING_PATH, FILE_READ)
    if not file or not file:IsOpen() then
        if file then file:Dispose() end
        return {}
    end
    local text = file:ReadString()
    file:Dispose()
    local ok, data = pcall(cjson.decode, text)
    if not ok or type(data) ~= "table" or data.version ~= PENDING_VERSION
        or type(data.pending) ~= "table" then return {} end
    local result, highest = {}, 0
    for _, entry in ipairs(data.pending) do
        if type(entry) == "table" and type(entry.id) == "string" and Inventory:GetItem(entry.id)
            and type(entry.uid) == "number" and entry.uid >= 1 and entry.uid == math.floor(entry.uid) then
            result[#result + 1] = { uid = entry.uid, id = entry.id,
                rotated = entry.rotated == true }
            highest = math.max(highest, entry.uid)
        end
    end
    nextUid_ = math.max(nextUid_, highest + 1)
    return result
end

--- 写盘成功才采纳新列表；失败保持内存与磁盘都是旧状态。
---@param list WishPendingEntry[]
---@return boolean ok
local function WritePending(list)
    local payload = { version = PENDING_VERSION, pending = list }
    local encoded, text = pcall(cjson.encode, payload)
    if not encoded then
        print("[许愿池] 待领取列表序列化失败，保留原状态")
        return false
    end
    local file = File(PENDING_PATH, FILE_WRITE)
    if not file or not file:IsOpen() then
        if file then file:Dispose() end
        print("[许愿池] 待领取列表写入失败，保留原状态")
        return false
    end
    local written = file:WriteString(text)
    file:Dispose()
    if not written then
        print("[许愿池] 待领取列表写入失败，保留原状态")
        return false
    end
    pending_ = list
    return true
end

--- 读一次本地待领取列表；重复调用无副作用。
function Service.Load()
    if loaded_ then return end
    loaded_ = true
    pending_ = ReadPendingFile()
    if #pending_ > 0 then
        print("[许愿池] 恢复待领取奖品 " .. #pending_ .. " 件")
    end
end

---@return WishPendingEntry[]
function Service.GetPending()
    Service.Load()
    local copy = {}
    for index, entry in ipairs(pending_) do
        copy[index] = { uid = entry.uid, id = entry.id, rotated = entry.rotated }
    end
    return copy
end

---@param uid number
---@return WishPendingEntry?
function Service.FindPending(uid)
    Service.Load()
    for _, entry in ipairs(pending_) do
        if entry.uid == uid then return entry end
    end
    return nil
end

-- 仓库持有量不足时不能许愿；装备与安全箱不属于可献祭物资。
-- 蓝色及以下品质八哥看不上，第三个返回值让界面播"一文不值"。
---@param id string
---@return boolean ok
---@return string message
---@return string? voice 拒绝时播放的语音
function Service.CanOffer(id)
    local item = Inventory:GetItem(id)
    if not item then return false, "物资不存在" end
    if item.category ~= "material" then return false, "只能投入物资" end
    if Inventory:GetWarehouseCount(id) < 1 then return false, "仓库中没有该物资" end
    if not Config.IsOfferableGrade(item.grade) then
        return false, item.name .. " 太寒酸，八哥看不上（蓝色及以下不收）", "wish_worthless"
    end
    Service.Load()
    if #pending_ >= MAX_PENDING then return false, "许愿池里的奖品太多，先拖回仓库" end
    return true, "可以投入"
end

---@param itemId string
---@return WishResult?
---@return string? message
---@return string? voice 失败时播放的语音
function Service.Offer(itemId)
    local ok, message, refusalVoice = Service.CanOffer(itemId)
    if not ok then return nil, message, refusalVoice end
    local source = Inventory:GetItem(itemId)
    if not source then return nil, "物资不存在" end
    ---@cast source TradeItem
    local pool = MaterialPool()
    ---@type WishOutcome
    local outcome = Config.RollOutcome()
    ---@type TradeItem?
    local reward = nil
    if outcome.key == "higher" then
        reward = PickCandidate(source, pool, true)
        -- 已是最贵物资时没有升值空间，按贬值结算，避免"升值"却给出更便宜的物品。
        if not reward then
            outcome = Config.GetOutcome("lower") or outcome
            reward = PickCandidate(source, pool, false)
        end
    elseif outcome.key == "lower" then
        reward = PickCandidate(source, pool, false)
        if not reward then
            outcome = Config.GetOutcome("higher") or outcome
            reward = PickCandidate(source, pool, true)
        end
    end

    local sourceId, sourceName = source.id, source.name
    -- 先写待领取列表：写盘失败就不动仓库，避免"投入了却没拿到东西"。
    local newPending = Service.GetPending()
    local pendingUid = nil
    if reward then
        pendingUid = nextUid_
        newPending[#newPending + 1] = { uid = pendingUid, id = reward.id }
    end
    if reward and not WritePending(newPending) then
        return nil, "奖品存档写入失败，物资已退回"
    end

    local snapshot = Inventory:GetSnapshot()
    local counts = snapshot.counts --[[@as table<string, number>]]
    local remaining = (counts[sourceId] or 0) - 1
    counts[sourceId] = remaining > 0 and remaining or nil
    if remaining < 1 then
        -- 仓库界面读的是物资仓库布局，投入后最后一件消失要一并清掉它的旧坐标。
        snapshot.materialWarehouseLayout[sourceId] = nil
        snapshot.warehouseLayout[sourceId] = nil
    end

    local text
    if reward then
        text = string.format("%s → %s（%s）", sourceName, reward.name,
            outcome.key == "higher" and "升值" or "贬值")
    else
        text = string.format("%s 被八哥叼走了", sourceName)
    end
    local committed, committedMessage = Inventory:Commit(snapshot, "许愿池：" .. text)
    if not committed then
        -- 仓库提交失败：撤掉刚写入的待领取条目，保证两边一致。
        if reward then
            local rollback = {}
            for _, entry in ipairs(newPending) do
                if entry.uid ~= pendingUid then rollback[#rollback + 1] = entry end
            end
            WritePending(rollback)
        end
        return nil, committedMessage or "操作未保存，物资已退回"
    end
    if reward then nextUid_ = pendingUid + 1 end
    print("[许愿池] " .. text .. (reward and "，奖品留在许愿池待领取" or ""))
    ---@type WishResult
    local result = { outcome = outcome, source = source, reward = reward,
        pendingUid = pendingUid, message = text,
        voice = Config.ResolveVoice(outcome.key, source.price, reward and reward.price or nil) }
    return result
end

-- 把一件待领取奖品收进仓库：先扣掉待领取条目，再提交仓库；
-- 仓库提交失败（例如空间不足）则把条目原样写回，奖品不会丢。
---@param uid number
---@return boolean ok
---@return string message
function Service.Claim(uid)
    Service.Load()
    local target = nil
    local rest = {}
    for _, entry in ipairs(pending_) do
        if entry.uid == uid and not target then target = entry
        else rest[#rest + 1] = entry end
    end
    if not target then return false, "这件奖品已经领取过了" end
    local item = Inventory:GetItem(target.id)
    if not item then return false, "奖品不存在" end
    if not WritePending(rest) then return false, "奖品存档写入失败，请稍后重试" end
    local snapshot = Inventory:GetSnapshot()
    local counts = snapshot.counts
    local claimId = target.id
    if type(counts) == "table" then
        counts[claimId] = (counts[claimId] or 0) + 1
    end
    local ok, message = Inventory:Commit(snapshot, "从许愿池收取 " .. item.name .. " ×1")
    if not ok then
        -- 回滚待领取列表，奖品继续留在许愿池里等玩家腾出空间。
        local restore = Service.GetPending()
        restore[#restore + 1] = { uid = target.uid, id = target.id, rotated = target.rotated }
        table.sort(restore, function(a, b) return a.uid < b.uid end)
        WritePending(restore)
        return false, message or "仓库空间不足，请先整理仓库"
    end
    return true, "已收取 " .. item.name .. " ×1"
end

-- 仅用于测试/重置：清空待领取列表并落盘。
function Service.ClearPending()
    pending_ = {}
    loaded_ = true
    WritePending({})
end

return Service
