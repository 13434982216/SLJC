-- 本局行动账本：箱内物资独立于玩家安全箱；只记录成功收取实物，撤离不重复发奖。
local Inventory = require("TradeInventory")
local LootRoll = require("LootRoll")
local SupplyConfig = require("SupplyLootConfig")
local CarryLayout = require("CarryLayout")
local MorseGame = require("MorseGame")
local MapConfig = require("ActionMapConfig")
local GameAudio = require("GameAudio")
local AchievementService = require("AchievementService")
local ProfileService = require("ProfileService")
local Session = {}

---@class LootEntry
---@field token string 本局唯一标识，不能用于下一局
---@field id string
---@field column number
---@field row number
---@field width number
---@field height number
---@field taken boolean 仅在库存提交成功后置为 true
---@field found boolean UI 搜索完成后置为 true
---@field searchProgress number UI 维护搜索进度

---@class LootContainer
---@field entries LootEntry[]
---@field columns number
---@field rows number

---@class ActionEarning
---@field id string
---@field name string
---@field count number
---@field unitValue number
---@field value number

---@class ActionReport
---@field round number
---@field map string
---@field mode string
---@field elapsed number
---@field cash number
---@field materialValue number
---@field total number
---@field opened number
---@field items ActionEarning[]
---@field failed boolean? 超时未撤离时为 true
---@field dropped boolean? 丢包撤离时为 true
---@field reason string? 失败原因
---@field lostItems ActionEarning[]? 撤离失败丢失的随身物资
---@field lostValue number? 丢失物资参考价值
---@field keptItems ActionEarning[]? 安全箱保住的本局物资
---@field keptValue number? 安全箱保住价值
---@field saved boolean? 丢失结算是否已写入存档

local active_ = false
local round_ = 0
local seed_ = 1
---@type RoomLuckTier?
local roomLuck_ = nil
local SAFE_COUNT = 4
local CHEST_COUNT = SAFE_COUNT + #SupplyConfig.PointOrder
-- 行动总时限：按时限内未从撤离点离开即判定撤离失败。普通 4 分钟，机密 5 分钟，绝密 6 分钟。
local RAID_SECONDS_BY_MODE = {
    normal = 240, ["普通"] = 240,
    confidential = 300, ["机密"] = 300,
    topSecret = 360, ["绝密"] = 360,
}
local DEFAULT_RAID_SECONDS = 240
local raidSeconds_ = DEFAULT_RAID_SECONDS
local elapsed_ = 0
local cash_ = 0
local opened_ = 0
local depositSequence_ = 0
local map_, mode_ = "鹰嘴坝区", "普通"
---@type table<string, number>
local loot_ = {}
---@type table<number, boolean>
local collected_ = {} -- 旧整批奖励专用防重，不阻止新逐件搜刮。
---@type table<number, boolean>
local openedChests_ = {}
-- 开箱成就的本局去重表，与结算报表的 openedChests_ 分开维护。
---@type table<number, boolean>
local achievementChests_ = {}
---@type table<number, LootContainer>
local containers_ = {}
---@type table<number, MorseSession>
local computerSessions_ = {}
-- 本局房卡门禁是否已刷开；Begin 时按新局重置。
local roomUnlocked_ = false
---@type ActionReport?
local report_ = nil

local function IsChest(chest)
    if type(chest) ~= "number" or chest < 1 or chest ~= math.floor(chest) or chest == math.huge then return false end
    if chest <= CHEST_COUNT then return true end
    -- 新增保险柜使用补给编号之后的独立 ID，不挤占原 1–4 保险箱及 5–26 物资点。
    local definition = MapConfig.Get(map_)
    if definition then
        for _, safe in ipairs(definition.safes) do
            if chest == safe.chest then return true end
            -- 柜墙占用 chest 起的连续编号，每个柜门一个独立容器。
            local doors = safe.doors or 0
            if doors > 0 and chest > safe.chest and chest <= safe.chest + doors - 1 then return true end
        end
        -- 3D 房间内的保险箱与电脑终端是独立容器，不参与地图点位编号。
        if definition.room then
            local room = definition.room
            if chest == room.chest or chest == room.safe2 or chest == room.computer
                or chest == room.weaponCase or chest == room.coat or chest == room.server then return true end
        end
    end
    return false
end

---@class ActionContainerInfo
---@field id number
---@field pointId string
---@field name string
---@field locked boolean
---@field modelIndex number
---@field lockStyle string?
---@field lootKind string? 特殊掉落池，如 single_slot 只出 1 格物资

---@type string[]
local SAFE_NAMES = { "行政辖区 · 西侧保险箱", "行政辖区 · 东侧保险箱", "水泥厂 · 保险箱", "主变电站 · 保险箱" }

---@param chest number
---@return ActionContainerInfo?
function Session.GetContainerInfo(chest)
    if not IsChest(chest) then return nil end
    local definition = MapConfig.Get(map_)
    if definition then
        for _, safe in ipairs(definition.safes) do
            -- 柜墙点位自身就是 1 号柜门，带序号的名称要优先于裸点位名。
            local doors = safe.doors or 0
            if doors > 0 and chest >= safe.chest and chest <= safe.chest + doors - 1 then
                return { id = chest, pointId = "safe", name = safe.name .. " · " .. (chest - safe.chest + 1) .. " 号柜",
                    locked = true, modelIndex = 1, lockStyle = safe.lockStyle }
            end
            if safe.chest == chest then
                return { id = chest, pointId = "safe", name = safe.name, locked = true,
                    modelIndex = 1, lockStyle = safe.lockStyle }
            end
        end
        if definition.room then
            local room = definition.room
            local prefix = room.prefix or "经理室"
            if room.chest == chest then
                return { id = chest, pointId = "safe", name = room.name, locked = true, modelIndex = 1 }
            end
            if room.safe2 and room.safe2 == chest then
                return { id = chest, pointId = "safe", name = prefix .. " · 副保险箱", locked = true, modelIndex = 1 }
            end
            if room.computer and room.computer == chest then
                return { id = chest, pointId = "computer", name = room.computerName or (prefix .. " · 电脑终端"),
                    locked = false, modelIndex = 1 }
            end
            if room.weaponCase and room.weaponCase == chest then
                return { id = chest, pointId = "large_weapon_case", name = room.weaponCaseName or (prefix .. " · 大型武器箱"),
                    locked = false, modelIndex = 1 }
            end
            if room.coat and room.coat == chest then
                return { id = chest, pointId = "coat", name = room.coatName or (prefix .. " · 白大褂"),
                    locked = false, modelIndex = 1, lootKind = "single_slot" }
            end
            if room.server and room.server == chest then
                return { id = chest, pointId = "server", name = room.serverName or (prefix .. " · 服务器"),
                    locked = false, modelIndex = 1 }
            end
        end
    end
    if chest <= SAFE_COUNT then
        return { id = chest, pointId = "safe", name = SAFE_NAMES[chest] or "物资容器", locked = true,
            modelIndex = 1 }
    end
    ---@type string[]
    local order = SupplyConfig.PointOrder
    local pointId = order[chest - SAFE_COUNT]
    if not pointId then return nil end
    local point = SupplyConfig.GetPoint(pointId)
    if not point then return nil end
    return { id = chest, pointId = pointId, name = point.name, locked = false, modelIndex = 1 }
end

---@param pointId string
---@return number?
function Session.GetSupplyContainer(pointId)
    for index, id in ipairs(SupplyConfig.PointOrder) do
        if id == pointId then return SAFE_COUNT + index end
    end
    return nil
end

function Session.GetContext()
    return { map = map_, mode = mode_, round = round_ }
end

--- 当前地图的房卡房间（含 3D 房间保险箱容器）；没有该入口的地图返回 nil。
---@return ActionRoomMarker?
function Session.GetRoomInfo()
    local definition = MapConfig.Get(map_)
    return definition and definition.room or nil
end

-- 摩斯解密是电脑专属访问门槛，不复用 locked（该字段还决定保险箱掉落池）。
function Session.RequiresComputerDecode(chest)
    local info = Session.GetContainerInfo(chest)
    return info ~= nil and info.pointId == "computer"
end

---@param chest number
---@return MorseSession?
function Session.GetComputerDecode(chest)
    if not active_ or not Session.RequiresComputerDecode(chest) then return nil end
    if not computerSessions_[chest] then
        computerSessions_[chest] = MorseGame.New((seed_ + chest * 7919 + round_ * 104729) % 2147483647)
    end
    return computerSessions_[chest]
end

-- 只读查询，不会提前创建解密会话。
---@param chest number
---@return boolean
function Session.IsComputerUnlocked(chest)
    if not active_ or not IsChest(chest) then return false end
    local state = computerSessions_[chest]
    return state ~= nil and state.stage == "success"
end

function Session.CanSearch(chest)
    if not active_ or not IsChest(chest) then return false end
    if not Session.RequiresComputerDecode(chest) then return true end
    local state = computerSessions_[chest]
    return state ~= nil and state.stage == "success"
end

-- 房卡门禁在本局内只需刷一次：离开 3D 房间再回来直接放行，不再消耗房卡次数。
---@return boolean
function Session.IsRoomUnlocked()
    return active_ and roomUnlocked_
end

function Session.MarkRoomUnlocked()
    roomUnlocked_ = true
end

local function MarkOpened(chest)
    if openedChests_[chest] then return end
    openedChests_[chest] = true
    opened_ = opened_ + 1
end

-- 开箱成就独立计数：容器真正打开就上报一次，箱内空不空都不影响。
-- 与结算报表的 opened_ 解耦，避免改变既有收益口径。
local function MarkContainerOpened(chest)
    if achievementChests_[chest] then return end
    achievementChests_[chest] = true
    AchievementService.OnContainerOpened()
end

local function RecordMaterialDelta(before, after)
    for _, item in ipairs(Inventory.Items) do
        if item.category == "material" then
            local count = (after.counts[item.id] or 0) - (before.counts[item.id] or 0)
            if count ~= 0 then loot_[item.id] = (loot_[item.id] or 0) + count end
        end
    end
end

function Session.IsActive()
    return active_
end

function Session.HasEnded()
    return report_ ~= nil and not active_
end

---@return number 行动总时限（秒）
function Session.GetRaidDuration()
    return raidSeconds_
end

---@return number 剩余行动时间（秒）
function Session.GetRemainingTime()
    return math.max(0, raidSeconds_ - elapsed_)
end

---@return boolean
function Session.IsTimeUp()
    return active_ and elapsed_ >= raidSeconds_
end

---@param map string?
---@param mode string?
---@param seed number? 验证时可提供局种子，正常游戏仅在新局抽取一次
function Session.Begin(map, mode, seed)
    if active_ then
        print("[行动账本] 返回本局行动，保留收益与物资容器进度")
        return false
    end
    active_ = true
    round_ = round_ + 1
    seed_ = type(seed) == "number" and seed == seed and math.abs(seed) < math.huge
        and math.floor(seed) or math.random(1, 2147483646)
    elapsed_, cash_, opened_, depositSequence_ = 0, 0, 0, 0
    loot_, collected_, openedChests_, containers_, computerSessions_ = {}, {}, {}, {}, {}
    achievementChests_ = {}
    roomUnlocked_ = false
    roomLuck_ = nil
    report_ = nil
    map_, mode_ = map or "鹰嘴坝区", mode or "普通"
    -- 时限由本局模式决定；未知模式退回普通时长。
    raidSeconds_ = RAID_SECONDS_BY_MODE[mode_] or DEFAULT_RAID_SECONDS
    print("[行动账本] 开始第 " .. round_ .. " 局：" .. map_ .. " / " .. mode_
        .. "，时限 " .. raidSeconds_ .. " 秒")
    return true
end

-- 仅计本局时间，不主动搜索；found/searchProgress 全部由 LootUI 维护。
function Session.Update(dt)
    if active_ and type(dt) == "number" and dt == dt and dt < math.huge then
        elapsed_ = elapsed_ + math.max(0, dt)
    end
end

-- 返回本局原对象，UI 关闭/重开不能刷新箱内物资；新局 Begin 才会清空。
---@class RoomLuckTier
---@field key string
---@field threshold integer
---@field boost integer

-- 高价值房间的整房收获运势：由本局种子决定，同一局内所有房间容器共用。
-- 22% 亏本、45% 普通、27% 丰收、6% 大丰收；重开容器不会刷新运势。
---@type RoomLuckTier[]
local ROOM_LUCK_TIERS = {
    { key = "bad", threshold = 22, boost = -2 },
    { key = "normal", threshold = 67, boost = 0 },
    { key = "good", threshold = 94, boost = 2 },
    { key = "jackpot", threshold = 100, boost = 4 },
}

---@return integer boost
---@return string key
local function GetRoomBoost()
    if roomLuck_ then return roomLuck_.boost, roomLuck_.key end
    -- Park–Miller 两轮打散，避免连续种子只落在少数档位。
    local x = seed_ % 2147483647
    x = (x * 48271) % 2147483647
    x = (x * 48271) % 2147483647
    local roll = math.floor(x * 100 / 2147483647)
    local tier = ROOM_LUCK_TIERS[#ROOM_LUCK_TIERS]
    for _, candidate in ipairs(ROOM_LUCK_TIERS) do
        if roll < candidate.threshold then tier = candidate; break end
    end
    roomLuck_ = tier
    return tier.boost, tier.key
end

---@param chest number
---@return boolean
local function IsRoomContainer(chest)
    local definition = MapConfig.Get(map_)
    local room = definition and definition.room
    if not room then return false end
    return chest == room.chest or chest == room.safe2 or chest == room.computer
        or chest == room.weaponCase or chest == room.coat or chest == room.server
end

---@param chest number
---@return LootContainer?
function Session.GetLoot(chest)
    if not active_ or not IsChest(chest) then return nil end
    if containers_[chest] then return containers_[chest] end
    local info = Session.GetContainerInfo(chest)
    if not info then return nil end
    local boost = 0
    if IsRoomContainer(chest) then
        local luckBoost, luckKey = GetRoomBoost()
        boost = luckBoost
        print("[房间运势] " .. luckKey .. " · " .. info.name .. " 抽数修正 " .. boost)
    end
    local container
    if info.lootKind == "single_slot" then
        container = LootRoll.GenerateSingleSlot(chest, round_, mode_, seed_, boost)
    else
        container = info.locked and LootRoll.Generate(chest, round_, mode_, seed_, nil, nil, boost)
            or LootRoll.Generate(chest, round_, mode_, seed_, map_, info.pointId, boost)
    end
    if not container then return nil end
    containers_[chest] = container
    -- 成就口径：容器真正打开就计数，与箱内是否有物资无关。
    MarkContainerOpened(chest)
    print("[点位物资] " .. info.name .. " / " .. mode_ .. " 已初始化 " .. #container.entries
        .. " 件，本局重复打开不刷新")
    return container
end

-- 容器是否已经生成（打开过一次），不会提前抽取物资。
---@param chest number
---@return boolean
function Session.IsContainerOpened(chest)
    if not active_ or not IsChest(chest) then return false end
    return containers_[chest] ~= nil
end

-- 已被搜空：容器已生成且没有剩余物资；未打开过的容器不算搜过，不能提前抽取。
---@param chest number
---@return boolean
function Session.IsLootCleared(chest)
    if not active_ or not IsChest(chest) then return false end
    local container = containers_[chest]
    if not container then return false end
    for _, entry in ipairs(container.entries) do
        if not entry.taken then return false end
    end
    return true
end

-- 是否已经搜过：容器内至少有一件被发现或取走。只读已生成容器，不提前抽取。
---@param chest number
---@return boolean
function Session.IsLootSearched(chest)
    if not active_ or not IsChest(chest) then return false end
    local container = containers_[chest]
    if not container then return false end
    for _, entry in ipairs(container.entries) do
        if entry.found or entry.taken then return true end
    end
    return false
end

-- 只读已生成容器；闪烁检查不能调用 GetLoot 提前抽取物资。
function Session.HasLootRemaining(chest)
    if not active_ or not IsChest(chest) then return false end
    local container = containers_[chest]
    if not container then return true end
    for _, entry in ipairs(container.entries) do
        if not entry.taken then return true end
    end
    return false
end

-- 电脑解密即公开全部授权资料，不再逐格搜索；仍使用同一本局容器及领取防重。
---@param chest number
---@return LootContainer?
function Session.GetComputerRewards(chest)
    if not Session.RequiresComputerDecode(chest) or not Session.CanSearch(chest) then return nil end
    local container = Session.GetLoot(chest)
    if not container then return nil end
    for _, entry in ipairs(container.entries) do
        entry.found, entry.searchProgress = true, 1
    end
    return container
end

---@param chest number
---@param token string
---@return LootEntry?
function Session.GetEntry(chest, token)
    if type(token) ~= "string" then return nil end
    local container = Session.GetLoot(chest)
    if not container then return nil end
    for _, entry in ipairs(container.entries) do
        if entry.token == token then return entry end
    end
    return nil
end

-- 每次部分搜刮都记录真实提交前后的数量差额；交易失败不消耗箱内物资，也不增加收益。
---@param chest number
---@param token string
---@param target string? 默认 backpack，不自动转仓库
---@return boolean
---@return string
function Session.TakeLoot(chest, token, target, position)
    if not active_ then return false, "当前没有进行中的行动" end
    if not Session.CanSearch(chest) then return false, "请先完成电脑终端解密" end
    local entry = Session.GetEntry(chest, token)
    if not entry then return false, "箱内物资不存在或不属于本局" end
    if entry.taken then return false, "该物资已经收取" end
    if not entry.found then return false, "请先搜索发现该物资" end
    local before = Inventory:GetSnapshot()
    local ok, message = Inventory:ReceiveLoot(entry.id, target or "backpack", position)
    if not ok then return false, message end
    local after = Inventory:GetSnapshot()
    entry.taken = true
    RecordMaterialDelta(before, after)
    MarkOpened(chest)
    GameAudio.Play("loot_pickup")
    print("[行动账本] 第 " .. chest .. " 个箱子收取 " .. entry.id .. "，箱内与账户同步成功，不发现金奖励")
    return true, message
end

-- 场景箱 [....] 为单一矩形收纳区；未发现实物也占格，已取走的历史 token 不占格。
-- 退回只删指定携行实例，不挤走箱内物资；存档成功后才追加新 token，拿/放循环按有符号净增量计收益。
function Session.PreparePutLoot(chest, id, from, sourceIndex, position, expectedRevision)
    if not active_ then return nil, "当前没有进行中的行动" end
    if not Session.CanSearch(chest) then return nil, "请先完成电脑终端解密" end
    if Session.RequiresComputerDecode(chest) then return nil, "电脑终端只支持下载资料，不能放入物资" end
    local container = IsChest(chest) and containers_[chest]
    if not container then return nil, "请先打开当前物资容器" end
    local snapshot, message = Inventory:PrepareRemoveMaterial(id, from, sourceIndex, expectedRevision)
    if not snapshot then return nil, message end
    local occupied = {}
    for _, entry in ipairs(container.entries) do
        if not entry.taken then occupied[#occupied + 1] = entry end
    end
    local adapter = { GetMaterialFootprint = function(_, itemId) return Inventory:GetMaterialFootprint(itemId) end,
        GetCompartments = function() return { { column = 1, row = 1, width = container.columns, height = container.rows } } end }
    local ok, errorMessage, placement = CarryLayout.Add(adapter, "chest", occupied, id, nil, position)
    if not ok then return nil, errorMessage end
    return { snapshot = snapshot, placement = placement, container = container }, "可以放回物资容器"
end

function Session.CanPutLoot(chest, id, from, sourceIndex, position, expectedRevision)
    local prepared, message = Session.PreparePutLoot(chest, id, from, sourceIndex, position, expectedRevision)
    return prepared ~= nil, message
end

function Session.PutLoot(chest, id, from, sourceIndex, position, expectedRevision)
    local prepared, message = Session.PreparePutLoot(chest, id, from, sourceIndex, position, expectedRevision)
    if not prepared then return false, message end
    local before = Inventory:GetSnapshot()
    local ok, errorMessage = Inventory:Commit(prepared.snapshot, Inventory:GetItem(id).name .. " ×1 已放回物资容器")
    if not ok then return false, errorMessage end
    depositSequence_ = depositSequence_ + 1
    local p = prepared.placement --[[@as {column: number, row: number, width: number, height: number}]]
    prepared.container.entries[#prepared.container.entries + 1] = {
        token = "round_" .. round_ .. "_chest_" .. chest .. "_deposit_" .. depositSequence_,
        id = id, column = p.column, row = p.row, width = p.width, height = p.height,
        taken = false, found = true, searchProgress = 1,
    }
    RecordMaterialDelta(before, Inventory:GetSnapshot())
    GameAudio.Play("loot_pickup", 0.75)
    GameAudio.PlayLoot(id, p.width, p.height, 0.82)
    print("[行动账本] 第 " .. chest .. " 个箱子放回 " .. id .. "，只移出一件，现金与仓库数量不变")
    return true, Inventory:GetItem(id).name .. " ×1 已放回物资容器"
end

function Session.CanCollect(chest)
    return Session.CanSearch(chest) and not collected_[chest]
end

-- 调用方先通过库存 Commit，再用前后快照记录实际入库差额；失败交易不得进入账本。
function Session.RecordReward(chest, before, after)
    if not Session.CanCollect(chest) then return false end
    collected_[chest] = true
    cash_ = cash_ + math.max(0, after.balance - before.balance)
    RecordMaterialDelta(before, after)
    MarkOpened(chest)
    print("[行动账本] 第 " .. chest .. " 个物资容器旧整批收益已记录，现金合计 " .. cash_)
    return true
end

function Session.Extract()
    if not active_ then return nil end
    active_ = false
    local items, value = {}, 0
    for _, item in ipairs(Inventory.Items) do
        local count = loot_[item.id] or 0
        if count > 0 then
            local amount = count * item.price
            items[#items + 1] = { id = item.id, name = item.name, count = count,
                unitValue = item.price, value = amount }
            value = value + amount
        end
    end
    report_ = { round = round_, map = map_, mode = mode_, elapsed = elapsed_, cash = cash_,
        materialValue = value, total = cash_ + value, opened = opened_, items = items }
    AchievementService.OnExtract(report_)
    pcall(ProfileService.RecordRun, report_)
    print("[行动账本] 撤离完成，本局结束；现金 " .. cash_ .. "，物资参考价值 " .. value)
    return Session.GetReport()
end

-- 超时未撤离：结束本局并清空胸挂/背包/口袋物资，安全箱内容保留；不返还本局现金。
---@param reason string?
---@return ActionReport?
function Session.Fail(reason)
    if not active_ then return nil end
    active_ = false
    local saved, message, lostItems, keptItems = Inventory:ApplyRaidFailure()
    lostItems, keptItems = lostItems or {}, keptItems or {}
    local lostValue, keptValue = 0, 0
    for _, item in ipairs(lostItems) do lostValue = lostValue + item.value end
    for _, item in ipairs(keptItems) do keptValue = keptValue + item.value end
    report_ = { round = round_, map = map_, mode = mode_, elapsed = math.min(elapsed_, raidSeconds_), cash = 0,
        materialValue = keptValue, total = keptValue, opened = opened_, items = keptItems,
        failed = true, reason = reason or "行动超时",
        lostItems = lostItems, lostValue = lostValue,
        keptItems = keptItems, keptValue = keptValue, saved = saved }
    pcall(ProfileService.RecordRun, report_)
    print("[行动账本] 撤离失败：" .. tostring(reason or "行动超时") .. "；丢失物资参考价值 " .. lostValue
        .. "，安全箱保留价值 " .. keptValue .. (saved and "" or ("；存档未写入：" .. tostring(message))))
    return Session.GetReport()
end

---@param source ActionEarning[]
---@return ActionEarning[]
local function CopyEarnings(source)
    local items = {}
    for i, item in ipairs(source) do
        items[i] = { id = item.id, name = item.name, count = item.count,
            unitValue = item.unitValue, value = item.value }
    end
    return items
end

---@class BackpackSummary
---@field kinds number
---@field count number
---@field value number

-- 丢包撤离确认框展示的背包损失摘要；以当前实际携带为准，不读本局收益账本。
---@return BackpackSummary
function Session.GetBackpackSummary()
    local kinds, count, value = 0, 0, 0
    for id, amount in pairs(Inventory:GetSnapshot().carry.backpack or {}) do
        local item = Inventory:GetItem(id)
        if item and amount > 0 then
            kinds = kinds + 1
            count = count + amount
            value = value + amount * item.price
        end
    end
    return { kinds = kinds, count = count, value = value }
end

-- 丢包撤离：背包内容作为撤离代价丢弃，胸挂/口袋/安全箱保留，本局立刻结束。
---@return ActionReport?
---@return string?
function Session.ExtractDropPack()
    if not active_ then return nil, "当前没有进行中的行动" end
    local ok, message, dropped, kept = Inventory:DropRaidBackpack()
    if not ok then return nil, message end
    active_ = false
    local droppedValue, keptValue = 0, 0
    for _, item in ipairs(dropped) do droppedValue = droppedValue + item.value end
    for _, item in ipairs(kept) do keptValue = keptValue + item.value end
    ---@type ActionReport
    local report = { round = round_, map = map_, mode = mode_, elapsed = elapsed_, cash = cash_,
        materialValue = keptValue, total = cash_ + keptValue, opened = opened_, items = kept,
        dropped = true, reason = "丢包撤离",
        lostItems = dropped, lostValue = droppedValue,
        keptItems = kept, keptValue = keptValue, saved = ok }
    report_ = report
    pcall(ProfileService.RecordRun, report)
    -- 丢包撤离同样是成功撤离，成就口径与正常撤离一致，只是收益按保留物资结算。
    AchievementService.OnExtract(report)
    print("[行动账本] 丢包撤离：丢弃背包 " .. #dropped .. " 类物资，参考价值 " .. droppedValue
        .. "；保留 " .. #kept .. " 类物资，参考价值 " .. keptValue)
    return Session.GetReport()
end

---@return ActionReport?
function Session.GetReport()
    if not report_ then return nil end
    local copy = { round = report_.round, map = report_.map, mode = report_.mode, elapsed = report_.elapsed,
        cash = report_.cash, materialValue = report_.materialValue, total = report_.total,
        opened = report_.opened, items = CopyEarnings(report_.items) }
    if report_.failed or report_.dropped then
        if report_.failed then copy.failed = true end
        if report_.dropped then copy.dropped = true end
        copy.reason = report_.reason
        copy.lostItems = CopyEarnings(report_.lostItems or {})
        copy.lostValue = report_.lostValue
        copy.keptItems = CopyEarnings(report_.keptItems or {})
        copy.keptValue = report_.keptValue
        copy.saved = report_.saved
    end
    return copy
end

return Session
