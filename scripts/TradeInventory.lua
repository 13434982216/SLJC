-- 本地交易库存：统一余额、装备持有与保险箱物资，不连接玩家市场。
local Data = require("DeploymentConfig")
local CarryLayout = require("CarryLayout")
local SafeConfig = require("SafeCaseConfig")
local CardPackConfig = require("CardPackConfig")
local TreasureVault = require("TreasureVault")
local Inventory = {}
Inventory.__index = Inventory

---@class TradeItem
---@field id string
---@field name string
---@field category string
---@field rarity string 中文颜色名，不使用传说/史诗等标签
---@field grade string 颜色键：red/gold/purple/blue/green/white
---@field gridWidth number 物品矩形占格宽度
---@field gridHeight number 物品矩形占格高度
---@field dropWeight number? 同品质随机池内的相对权重（不是官方爆率）
---@field footprintSource string? 占格核实来源 URL
---@field footprintVerified boolean? 是否已核实宽高
---@field color number[]
---@field price number
---@field slots number
---@field weight string
---@field description string
---@field code string
---@field columns number? 安全箱网格列数
---@field rows number? 安全箱网格行数
---@field purchasable boolean? false 表示暂未开放购买
---@field image string? 本地物品图片路径
---@field pricePending boolean? true 表示价格暂定，截图价格尚待确认
---@field compartments TradeCompartment[]? 独立收纳袋，不允许物品跨袋
---@field layoutPending boolean? true 表示仅确认容量，临时收纳区不是实际袋型
---@field layoutNote string? 袋型证据与展示排列核实状态
---@field baseId string? 皮肤对应的原版背包 ID
---@field skinKey string? 皮肤标识
---@field skinName string? 皮肤风格名
---@field pink boolean? true 表示粉色款皮肤
---@field adUnlock boolean? true 表示只能完整观看激励视频后解锁
---@field adSeconds number? 广告获得后的有效期秒数，nil 表示解锁后长期有效
---@field kind string? 物资类型键，仅物资使用，对应 LootCatalog.KindList
---@field cardMaxUses number? 门禁卡单张可使用次数
---@field cardPackLevel number? 卡包等级（1/2/3）
---@field cardPackPerMap number? 卡包每个地图可携带的房卡张数
---@field cardGradient table? 交易行卡片专属背景渐变
---@field adGrant boolean? true 表示可看广告直接获得 1 件（不占用广告解锁装备逻辑）

---@class TradeCompartment
---@field column number
---@field row number
---@field width number
---@field height number

---@class CarryLossEntry
---@field id string
---@field name string
---@field count number
---@field unitValue number
---@field value number

---@type TradeItem[]
Inventory.Items = {
    -- 旧型号只兼容已持有装备及存档，不再作为新商品展示。
    { id = "rig_light", name = "旧版轻型胸挂", category = "rig", purchasable = false, grade = "green", rarity = "绿色", gridWidth = 2, gridHeight = 2, color = { 108, 174, 133, 255 },
        price = 18000, slots = 8, weight = "0.8 kg", code = "RIG / 01",
        description = "轻量化织物胸挂，适合低负重行动。分区收纳常用物资，取用便捷。" },
    { id = "rig_assault", name = "旧版突击胸挂", category = "rig", purchasable = false, grade = "blue", rarity = "蓝色", gridWidth = 2, gridHeight = 2, color = { 90, 154, 224, 255 },
        price = 45000, slots = 12, weight = "1.2 kg", code = "RIG / 02",
        description = "模块化突击胸挂，增加物资收纳空间。兼顾容量与机动性。" },
    { id = "rig_heavy", name = "旧版重型胸挂", category = "rig", purchasable = false, grade = "purple", rarity = "紫色", gridWidth = 2, gridHeight = 2, color = { 181, 137, 220, 255 },
        price = 78000, slots = 16, weight = "1.8 kg", code = "RIG / 03",
        description = "强化结构与多组收纳袋，适合携带更多行动物资的长时间任务。" },
    { id = "pack_field", name = "野战背包", category = "backpack", purchasable = false, grade = "green", rarity = "绿色", gridWidth = 2, gridHeight = 2, color = { 108, 174, 133, 255 },
        price = 24000, slots = 16, weight = "1.1 kg", code = "PACK / 01",
        description = "紧凑型野战背包，配备基础收纳分区。轻装出发的实用选择。" },
    { id = "pack_tactical", name = "战术背包", category = "backpack", purchasable = false, grade = "blue", rarity = "蓝色", gridWidth = 2, gridHeight = 2, color = { 90, 154, 224, 255 },
        price = 62000, slots = 24, weight = "1.6 kg", code = "PACK / 02",
        description = "大容量主仓与外部挂载设计，适合整理并携带搜集到的各类物资。" },
    { id = "pack_expedition", name = "远征背包", category = "backpack", purchasable = false, grade = "purple", rarity = "紫色", gridWidth = 2, gridHeight = 2, color = { 181, 137, 220, 255 },
        price = 128000, slots = 32, weight = "2.3 kg", code = "PACK / 03",
        description = "扩展型远征背包，为长距离探索提供充足的物资收纳空间。" },
    -- 默认两格基础箱；旧四格型号保留原容量，避免旧存档内容物丢失。
    { id = "safe_basic", name = "基础安全箱", category = "safe", grade = "green", rarity = "绿色", gridWidth = 2, gridHeight = 1, color = { 108, 174, 133, 255 },
        price = 0, slots = 2, columns = 2, rows = 1, weight = "待设计", code = "SAFE / 00", purchasable = false,
        description = "默认配备的两格安全箱，收纳区为 2×1。可卸下回库或更换，外观后续设计。" },
    { id = "safe_standard", name = "安全箱（外观待设计）", category = "safe", grade = "green", rarity = "绿色", gridWidth = 2, gridHeight = 2, color = { 108, 174, 133, 255 },
        price = 0, slots = 4, columns = 2, rows = 2, weight = "待设计", code = "SAFE / 01", purchasable = false,
        description = "沿用当前四格容量。可卸下回库或替换，外观和后续型号尚未设计。" },
    { id = "documents", name = "机密文件", category = "material", grade = "purple", rarity = "紫色", gridWidth = 2, gridHeight = 2, color = { 181, 137, 220, 255 },
        price = 45000, slots = 0, weight = "0.3 kg", code = "INTEL / 01",
        description = "旧版概念物资，名称与正式物品映射尚未核实，保留原占格及价格兼容旧存档；不进入新随机掉落池。出售后结算信用点。", footprintVerified = false },
    { id = "gold", name = "金条", category = "material", grade = "gold", rarity = "金色", gridWidth = 2, gridHeight = 1, color = { 239, 197, 107, 255 },
        price = 80000, slots = 0, weight = "1.0 kg", code = "VALUABLE / 02",
        description = "旧版概念金条，保留原占格及价格兼容旧存档；不进入新随机掉落池，不等同正式物品万足金条。出售后结算信用点。", footprintVerified = false },
    { id = "room_card", name = "经理室房卡", category = "item", grade = "gold", rarity = "金色",
        gridWidth = 1, gridHeight = 1, color = { 212, 168, 92, 255 },
        price = 4750000, slots = 0, weight = "0.02 kg", code = "CARD / 01",
        image = "image/room_card.png", cardMaxUses = 4, adGrant = true,
        cardGradient = { direction = "to-bottom", from = { 96, 26, 30, 255 }, to = { 30, 8, 10, 255 } },
        description = "行政楼经理室的专属门禁卡，每张可使用 4 次。进入经理室时在门禁上刷一次消耗 1 次，用尽后卡自动作废。房间内物资数量与品质每局随机，收益可能有起伏。" },
    { id = "reactor_room_card", name = "反应堆总控制中心房卡", category = "item", grade = "gold", rarity = "金色",
        gridWidth = 1, gridHeight = 1, color = { 214, 178, 96, 255 },
        price = 5200000, slots = 0, weight = "0.02 kg", code = "CARD / 02",
        image = "image/reactor_room_card.png", cardMaxUses = 3, adGrant = true,
        cardGradient = { direction = "to-bottom", from = { 96, 26, 30, 255 }, to = { 30, 8, 10, 255 } },
        description = "碧流能源站「反应堆总控制中心」的专属门禁卡，每张可使用 3 次。进入总控中心时在门禁上刷一次消耗 1 次，用尽后自动作废。总控中心内设反应堆主控保险箱、备用保险箱、主控终端、应急武器箱、可搜刮服务器与防辐射服六处独立容器；房间物资数量与品质每局随机，收益可能有起伏。需先在碧流能源站行动（机密 / 绝密难度）中抵达地图上的红色总控入口。" },
    { id = "space_room_card", name = "发射指挥舱红卡", category = "item", grade = "red", rarity = "红色",
        gridWidth = 1, gridHeight = 1, color = { 236, 92, 84, 255 },
        price = 5800000, slots = 0, weight = "0.02 kg", code = "CARD / 03",
        image = "image/space_room_card.png", cardMaxUses = 3, adGrant = true,
        cardGradient = { direction = "to-bottom", from = { 132, 24, 22, 255 }, to = { 34, 6, 8, 255 } },
        description = "苍穹发射场「发射指挥舱」专属红卡，每张可使用 3 次。进入指挥舱时在门禁上刷一次消耗 1 次，用尽后自动作废。舱内设主控保险箱、备用保险箱、发射控制终端、应急武器箱、可搜刮遥测服务器与航天服六处独立容器；房间物资数量与品质每局随机，收益可能有起伏。需先在苍穹发射场行动（机密 / 绝密难度）中抵达地图上的红色指挥舱入口。" },
}

for level, tier in ipairs(SafeConfig.Tiers) do
    local existing
    for _, item in ipairs(Inventory.Items) do if item.id == tier.id then existing = item; break end end
    if existing then
        existing.name, existing.image = tier.name, tier.image
        existing.weight, existing.description = "限时 12 小时",
            "限时安全箱，从领取时刻起算 12 小时有效；到期后箱内物资自动回库。"
    else
        Inventory.Items[#Inventory.Items + 1] = { id = tier.id, name = tier.name, category = "safe", grade = "green",
            rarity = "绿色", gridWidth = tier.columns, gridHeight = tier.rows, color = { 72, 225, 172, 255 },
            price = 0, slots = tier.slots, columns = tier.columns, rows = tier.rows, weight = "限时 12 小时",
            code = "SAFE / 0" .. level, purchasable = false, image = tier.image,
            description = "限时安全箱，从领取时刻起算 12 小时有效；到期后箱内物资自动回库。" }
    end
end

local RigCatalog = require("RigCatalog")
for index = #RigCatalog.Items, 1, -1 do
    table.insert(Inventory.Items, 1, RigCatalog.Items[index])
end
for _, item in ipairs(RigCatalog.SkinItems) do
    Inventory.Items[#Inventory.Items + 1] = item
end
print("[胸挂目录] 已加载 " .. #RigCatalog.Items .. " 款胸挂与 "
    .. #RigCatalog.SkinItems .. " 款皮肤")
local BackpackCatalog = require("BackpackCatalog")
for _, item in ipairs(BackpackCatalog.Items) do
    Inventory.Items[#Inventory.Items + 1] = item
end
for _, item in ipairs(BackpackCatalog.SkinItems) do
    Inventory.Items[#Inventory.Items + 1] = item
end
print("[背包目录] 已加载 " .. #BackpackCatalog.Items .. " 款背包与 "
    .. #BackpackCatalog.SkinItems .. " 款皮肤，旧型号保留存档兼容")
for _, item in ipairs(CardPackConfig.Items) do
    Inventory.Items[#Inventory.Items + 1] = item
end
print("[卡包目录] 已加载 " .. #CardPackConfig.Items .. " 款卡包，一级默认可携带每地图 "
    .. CardPackConfig.Tiers[1].perMap .. " 张房卡")
local LootCatalog = require("LootCatalog")
for _, item in ipairs(LootCatalog.Items) do
    Inventory.Items[#Inventory.Items + 1] = item
end
for _, item in ipairs(LootCatalog.SupplyItems) do
    Inventory.Items[#Inventory.Items + 1] = item
end
for _, item in ipairs(LootCatalog.LegacySupplyItems) do
    Inventory.Items[#Inventory.Items + 1] = item
end
print("[物资目录] 已加载 " .. #LootCatalog.Items .. " 件原有物资与 " .. #LootCatalog.SupplyItems
    .. " 件用户截图物资；旧补给 ID 仅保留存档兼容")

local SAVE_PATH = "trade_inventory_v1.json"
local SAVE_SLOTS = { "trade_inventory_a.json", "trade_inventory_b.json" }
local MAX_BALANCE = 1000000000000
-- 对外暴露：财富榜需要按它的量级选择云变量单位，避免写入 int32 溢出。
Inventory.MaxBalance = MAX_BALANCE
local MAX_COUNT = 1000000
local MAX_CARRY_COUNT = 80 -- 最大装备容量为 80 格（白色重型登山包）；单格物资也必须能完整恢复。
local WAREHOUSE_COLUMNS = 8
-- 仓库容量等级：整备仓库（8 列）与交易行物资仓库（12 列）共用同一等级，各自按行数扩容。
-- 最高级 64 行与旧版上限一致，旧存档迁移时逐级提升到能容纳现有内容，绝不因扩容丢物。
local WAREHOUSE_TIERS = {
    { rows = 12, cost = 0 },
    { rows = 18, cost = 30000 },
    { rows = 26, cost = 60000 },
    { rows = 36, cost = 110000 },
    { rows = 48, cost = 180000 },
    { rows = 64, cost = 280000 },
}
local MAX_WAREHOUSE_LEVEL = #WAREHOUSE_TIERS
local WAREHOUSE_MAX_ROWS = WAREHOUSE_TIERS[MAX_WAREHOUSE_LEVEL].rows -- 持久化行数上限，与最高等级一致。
local GEAR_SELL_RATE = 0.5 -- 装备回收价为原价的一半。

-- 按需要的行数选取最小可用等级；超过最高级时封顶，由 Normalize 重新装箱或安全回库。
---@param rows number
---@return number level
local function LevelForRows(rows)
    for level, tier in ipairs(WAREHOUSE_TIERS) do
        if tier.rows >= rows then return level end
    end
    return MAX_WAREHOUSE_LEVEL
end
local FOOTPRINT_VERSION = 3
local POCKET_VERSION = 2
local DEFAULT_SAFE_VERSION = 1
local LEGACY_POCKETS = { { column = 1, row = 1, width = 5, height = 1 } }
-- 首版电子物资的临时占格，仅用于验证旧存档；新版收取/移动始终使用目录中的真实占格。
local LEGACY_FOOTPRINTS = {
    red_supercomputer = { 2, 2 }, red_disk_array = { 3, 2 }, red_blade_server = { 3, 2 },
    red_flight_recorder = { 2, 2 }, red_info_terminal = { 2, 2 }, red_drone = { 3, 2 },
    red_control_terminal = { 2, 2 }, red_gpu = { 3, 1 }, red_ankle_monitor = { 1, 2 },
    gold_large_radio = { 2, 2 }, gold_lens = { 1, 2 }, gold_binoculars = { 2, 1 },
    gold_ballistics = { 1, 2 }, gold_camera = { 2, 1 }, gold_network = { 1, 2 },
}

-- 版本 2 的用户截图物资仍使用暂定占格；仅用于校验旧账户，不影响新版拿放。
local PREVIOUS_SUPPLY_FOOTPRINTS = {
    gold_brain_terminal = { 2, 1 }, purple_thermal_imager = { 1, 2 }, purple_damaged_thermal = { 1, 2 },
    purple_wide_lens = { 2, 1 }, purple_motherboard = { 2, 2 }, purple_ssd = { 1, 1 },
    purple_sound_card = { 2, 1 }, purple_gs5_controller = { 1, 1 }, purple_speaker = { 2, 1 },
    purple_ram = { 1, 1 }, purple_hifi_card = { 2, 1 }, purple_radio = { 2, 2 },
    purple_spy_pen = { 1, 1 }, purple_interferer = { 2, 1 }, blue_solar_panel = { 2, 1 },
    blue_relay = { 1, 1 }, blue_memory_card = { 1, 1 }, blue_audio_player = { 1, 1 },
    green_power_supply = { 2, 2 }, green_dvd_drive = { 2, 1 }, green_keyboard = { 2, 1 },
    green_air_cooler = { 2, 2 }, green_uhf_reader = { 1, 1 }, green_capacitor = { 1, 1 },
    green_hard_drive = { 1, 1 }, green_circuit_board = { 1, 1 }, green_phone_battery = { 1, 1 }, green_mouse = { 1, 1 },
}
for id, size in pairs(PREVIOUS_SUPPLY_FOOTPRINTS) do LEGACY_FOOTPRINTS[id] = size end

---@class WarehousePosition
---@field column number
---@field row number
---@field rotated boolean?

local function IsWhole(value, maximum)
    return type(value) == "number" and value == value and value >= 0
        and value <= maximum and value == math.floor(value)
end

-- 只保留仍持有的限时广告奖励到期时间；卖掉或已回收的条目随快照自然消失。
---@param counts table<string, number>
---@param adExpires table<string, number>
---@return table<string, number>?
local function TimedAdExpiries(counts, adExpires)
    local result
    for id, expiresAt in pairs(adExpires) do
        if (counts[id] or 0) > 0 then
            result = result or {}
            result[id] = expiresAt
        end
    end
    return result
end

-- 快照只保留仍持有的门禁卡剩余次数；旧存档缺省按满次数补齐。
---@param counts table<string, number>
---@param cardUses table<string, number>
---@return table<string, number>?
local function CardUsesSnapshot(counts, cardUses)
    local result
    for _, item in ipairs(Inventory.Items) do
        local maxUses = item.cardMaxUses
        local count = counts[item.id] or 0
        if maxUses and count > 0 then
            result = result or {}
            result[item.id] = math.min(maxUses * count, cardUses[item.id] or maxUses * count)
        end
    end
    return result
end

-- 卡包剩余次数 → 占用卡位张数；一张卡用尽后卡位才会释放。
---@param uses number?
---@param maxUses number
---@return number
local function PackCards(uses, maxUses)
    if not uses or uses < 1 or maxUses < 1 then return 0 end
    return math.ceil(uses / maxUses)
end

-- 换装到更小的卡包时，超出每地图上限的房卡按 id 顺序退回仓库（减少卡包次数，不减少总持有）。
---@param inventory table
---@param uses table<string, number>
---@param perMap number
---@return table<string, number>?
local function LimitPackUses(inventory, uses, perMap)
    ---@type string[]
    local ids = {}
    for id in pairs(uses) do ids[#ids + 1] = id end
    table.sort(ids)
    ---@type table<string, number>
    local budgets = {}
    for _, map in ipairs(CardPackConfig.MapList()) do budgets[map.key] = perMap end
    ---@type table<string, number>
    local result = {}
    for _, id in ipairs(ids) do
        local item = inventory:GetItem(id)
        local max = item and item.cardMaxUses
        if max then
            local key = CardPackConfig.MapOf(id).key
            local budget = budgets[key] or 0
            local remaining = uses[id]
            local cards = PackCards(remaining, max)
            if budget < cards then
                remaining = budget > 0 and math.min(remaining, budget * max) or 0
            end
            if remaining > 0 then
                result[id] = remaining
                budgets[key] = budget - PackCards(remaining, max)
            end
        end
    end
    return next(result) and result or nil
end

function Inventory.New(balance)
    local self = setmetatable({}, Inventory)
    self:init(balance)
    return self
end

function Inventory:init(balance)
    self.balance = balance or Data.Balance
    self.counts = { safe_basic = 1, cardpack_basic = 1 }
    self.equipped = { rig = "", backpack = "", safe = "safe_basic", cardpack = "cardpack_basic" }
    self.carry = { rig = {}, backpack = {}, pockets = {}, safe = {} }
    self.carryLayout = { rig = {}, backpack = {}, pockets = {}, safe = {} }
    ---@type table<string, WarehousePosition>
    self.warehouseLayout = {}
    ---@type table<string, WarehousePosition>
    self.materialWarehouseLayout = {}
    self.warehouseLevel = 1
    self.storageEnabled = false
    self.storageBlocked = false
    self.activeSlot = 0
    self.generation = 0
    self.lastTrade = "暂无交易记录"
    self.revision = 0
    ---@type SafeCaseState?
    self.dailySafe = nil
    -- 限时广告奖励：物品 id → 到期时间戳。只记录 adSeconds 类物品，其余广告解锁仍长期有效。
    ---@type table<string, number>
    self.adExpires = {}
    -- 门禁卡剩余使用次数：物品 id → 剩余次数；缺省按“持有张数 × 单张次数”计。
    ---@type table<string, number>
    self.cardUses = {}
    -- 卡包内房卡的剩余次数：物品 id → 次数；是 cardUses 的子集，按地图分别占用卡位。
    ---@type table<string, number>
    self.cardPackUses = {}
    -- 藏宝阁独立持有量与摆格，不计入 counts，也不参与常规仓库的整理、出售与撤离结算。
    ---@type TreasureVault
    self.vault = TreasureVault.New(self)
end

function Inventory:GetItem(id)
    for _, item in ipairs(Inventory.Items) do
        if item.id == id then return item end
    end
    return nil
end

function Inventory:GetBalance()
    return self.balance
end

function Inventory:GetCount(id)
    return self.counts[id] or 0
end

-- 门禁卡剩余可用次数；未持有或不是门禁卡返回 nil，持有但已耗尽返回 0。
---@param id string
---@return number? uses
function Inventory:GetCardUses(id)
    local item = self:GetItem(id)
    if not item or not item.cardMaxUses then return nil end
    local count = self:GetCount(id)
    if count < 1 then return 0 end
    return math.max(1, math.min(item.cardMaxUses * count,
        self.cardUses[id] or item.cardMaxUses * count))
end

-- 刷门禁时消耗 1 次；装备卡包时只能使用包内房卡，用尽后自动扣除一张卡。
---@param id string
---@return boolean ok
---@return string message
---@return number remaining
function Inventory:UseRoomCard(id)
    local item = self:GetItem(id)
    if not item or not item.cardMaxUses then return false, "该物品不是门禁卡", 0 end
    local pack = self:GetEquipped("cardpack")
    local uses = (pack and self:GetRaidCardUses(id) or self:GetCardUses(id)) or 0
    if self:GetCount(id) < 1 or uses < 1 then
        return false, pack and "卡包里没有可用的房卡" or "没有可用的房卡", 0
    end
    local snapshot = self:GetSnapshot()
    local remaining = uses - 1
    local totalRemaining = (self:GetCardUses(id) or 0) - 1
    snapshot.cardUses = snapshot.cardUses or {}
    if totalRemaining > 0 then
        snapshot.cardUses[id] = totalRemaining
        snapshot.counts[id] = math.ceil(totalRemaining / item.cardMaxUses)
    else
        snapshot.cardUses[id] = nil
        snapshot.counts[id] = nil
    end
    if pack then
        local packed = self.cardPackUses[id] or 0
        snapshot.cardPackUses = snapshot.cardPackUses or {}
        snapshot.cardPackUses[id] = packed - 1 > 0 and packed - 1 or nil
    end
    local ok, message = self:Commit(snapshot, "使用 " .. item.name .. "，剩余 " .. remaining .. " 次")
    return ok, message or "使用房卡失败", remaining
end

-- ============================================================================
-- 卡包：按地图分组的房卡专用容量
-- ============================================================================

---@return TradeItem? pack
function Inventory:GetCardPack()
    return self:GetEquipped("cardpack")
end

---@return boolean
function Inventory:HasCardPack()
    local pack = self:GetCardPack()
    return pack ~= nil and pack.cardPackPerMap ~= nil
end

-- 行动中实际可用的房卡次数：装备卡包后只看包内房卡，未装备时兼容旧版全仓库可用。
---@param id string
---@return number? uses
function Inventory:GetRaidCardUses(id)
    local item = self:GetItem(id)
    if not item or not item.cardMaxUses then return nil end
    if not self:HasCardPack() then return self:GetCardUses(id) end
    return math.max(0, math.min(self:GetCardUses(id) or 0, self.cardPackUses[id] or 0))
end

-- 某个地图已占用的卡位张数，用于“每地图 5/8/12 张”的容量限制。
---@param mapKey string
---@return number
function Inventory:GetCardPackUsed(mapKey)
    local used = 0
    for id, uses in pairs(self.cardPackUses) do
        local item = self:GetItem(id)
        if item and item.cardMaxUses and CardPackConfig.MapOf(id).key == mapKey then
            used = used + PackCards(uses, item.cardMaxUses)
        end
    end
    return used
end

-- 卡包内某张房卡占用的卡位张数；部分使用仍算一张，用完才释放。
---@param id string
---@return number
function Inventory:GetCardPackCount(id)
    local item = self:GetItem(id)
    if not item or not item.cardMaxUses then return 0 end
    return PackCards(self.cardPackUses[id], item.cardMaxUses)
end

-- 卡包内该房卡剩余可用次数。
---@param id string
---@return number
function Inventory:GetCardPackRemaining(id)
    return self.cardPackUses[id] or 0
end

-- 只校验不提交：界面拖拽时判断这张房卡能否再装入卡包。
---@param id string
---@return boolean ok
---@return string message
function Inventory:CanStoreCard(id)
    local item = self:GetItem(id)
    if not item or not item.cardMaxUses then return false, "只有门禁房卡可以放入卡包" end
    local pack = self:GetCardPack()
    if not pack or not pack.cardPackPerMap then return false, "请先装备卡包" end
    local map = CardPackConfig.MapOf(id)
    if self:GetCardPackUsed(map.key) >= pack.cardPackPerMap then
        return false, map.name .. "卡位已满（" .. pack.cardPackPerMap .. " 张）"
    end
    local packed = self.cardPackUses[id] or 0
    if (self:GetCount(id) or 0) - PackCards(packed, item.cardMaxUses) < 1 then
        return false, "仓库里没有可装入的房卡"
    end
    if (self:GetCardUses(id) or 0) - packed < 1 then return false, "没有可装入的房卡次数" end
    return true, "可以放入卡包"
end

-- 装入一张房卡：把仓库中一张卡的剩余次数移进卡包，不改变总持有量。
---@param id string
---@param quantity number?
---@return boolean ok
---@return string message
function Inventory:StoreCard(id, quantity)
    quantity = quantity or 1
    local item = self:GetItem(id)
    if not item or not item.cardMaxUses then return false, "只有门禁房卡可以放入卡包" end
    local pack = self:GetCardPack()
    if not pack or not pack.cardPackPerMap then return false, "请先装备卡包" end
    if not IsWhole(quantity, MAX_COUNT) or quantity < 1 then return false, "装入数量无效" end
    local map = CardPackConfig.MapOf(id)
    local max = item.cardMaxUses
    local snapshot = self:GetSnapshot()
    ---@type table<string, number>
    local packUses = {}
    for key, uses in pairs(snapshot.cardPackUses or {}) do packUses[key] = uses end
    local totalUses = self:GetCardUses(id) or 0
    local stored = 0
    for _ = 1, quantity do
        local packed = packUses[id] or 0
        local availableCards = (snapshot.counts[id] or 0) - PackCards(packed, max)
        local warehouseUses = totalUses - packed
        if availableCards < 1 or warehouseUses < 1 then break end
        local used = 0
        for otherId, uses in pairs(packUses) do
            local other = self:GetItem(otherId)
            if other and other.cardMaxUses and CardPackConfig.MapOf(otherId).key == map.key then
                used = used + PackCards(uses, other.cardMaxUses)
            end
        end
        local move = math.min(max, warehouseUses)
        local after = used - PackCards(packed, max) + PackCards(packed + move, max)
        if after > pack.cardPackPerMap then break end
        packUses[id] = packed + move
        stored = stored + 1
    end
    if stored < 1 then
        if self:GetCardPackUsed(map.key) >= pack.cardPackPerMap then
            return false, map.name .. "卡位已满（" .. pack.cardPackPerMap .. " 张）"
        end
        return false, "仓库里没有可装入的房卡"
    end
    snapshot.cardPackUses = next(packUses) and packUses or nil
    return self:Commit(snapshot, "已装入 " .. item.name .. " ×" .. stored .. "（" .. map.name .. "）")
end

-- 取出一张房卡：把包内一张卡的剩余次数放回仓库，不改变总持有量。
---@param id string
---@param quantity number?
---@return boolean ok
---@return string message
function Inventory:TakeOutCard(id, quantity)
    quantity = quantity or 1
    local item = self:GetItem(id)
    if not item or not item.cardMaxUses then return false, "该物品不是门禁房卡" end
    if not self:HasCardPack() then return false, "请先装备卡包" end
    local snapshot = self:GetSnapshot()
    ---@type table<string, number>
    local packUses = {}
    for key, uses in pairs(snapshot.cardPackUses or {}) do packUses[key] = uses end
    local remaining = packUses[id] or 0
    local stored = 0
    local wanted = math.min(quantity, PackCards(remaining, item.cardMaxUses))
    for _ = 1, wanted do
        local packed = packUses[id] or 0
        if packed < 1 then break end
        packUses[id] = packed - math.min(item.cardMaxUses, packed)
        if packUses[id] < 1 then packUses[id] = nil end
        stored = stored + 1
    end
    if stored < 1 then return false, "卡包里没有该房卡" end
    snapshot.cardPackUses = next(packUses) and packUses or nil
    return self:Commit(snapshot, "已取出 " .. item.name .. " ×" .. stored .. "，放回仓库")
end

-- 进入行动前按每个地图的上限，从仓库自动补满卡包；不改变总持有量。
---@return boolean ok
---@return string? message
function Inventory:AutoFillCardPack()
    local pack = self:GetCardPack()
    if not pack or not pack.cardPackPerMap then return true end
    local snapshot = self:GetSnapshot()
    ---@type table<string, number>
    local packUses = {}
    for key, uses in pairs(snapshot.cardPackUses or {}) do packUses[key] = uses end
    local changed = false
    for _, map in ipairs(CardPackConfig.MapList()) do
        local used = 0
        for id, uses in pairs(packUses) do
            local item = self:GetItem(id)
            if item and item.cardMaxUses and CardPackConfig.MapOf(id).key == map.key then
                used = used + PackCards(uses, item.cardMaxUses)
            end
        end
        ---@type string[]
        local ids = {}
        for _, item in ipairs(Inventory.Items) do
            if item.cardMaxUses and CardPackConfig.MapOf(item.id).key == map.key then
                ids[#ids + 1] = item.id
            end
        end
        table.sort(ids)
        for _, id in ipairs(ids) do
            local item = self:GetItem(id) --[[@as TradeItem]]
            local max = item.cardMaxUses --[[@as number]]
            local totalUses = self:GetCardUses(id) or 0
            while used < pack.cardPackPerMap do
                local packed = packUses[id] or 0
                local availableCards = (snapshot.counts[id] or 0) - PackCards(packed, max)
                local warehouseUses = totalUses - packed
                if availableCards < 1 or warehouseUses < 1 then break end
                local add = math.min(max, warehouseUses)
                local before, after = PackCards(packed, max), PackCards(packed + add, max)
                if used - before + after > pack.cardPackPerMap then break end
                packUses[id] = packed + add
                used = used - before + after
                changed = true
            end
        end
    end
    if not changed then return true end
    snapshot.cardPackUses = next(packUses) and packUses or nil
    local ok, message = self:Commit(snapshot, "已按地图上限自动装入房卡")
    return ok, message
end

function Inventory:GetEquipped(category)
    return self:GetItem(self.equipped[category])
end

function Inventory:GetWarehouseCount(id)
    local count = self:GetCount(id)
    for _, container in pairs(self.carry) do count = count - (container[id] or 0) end
    local item = self:GetItem(id)
    if item and self.equipped[item.category] == id then count = count - 1 end
    if item and item.cardMaxUses then count = count - PackCards(self.cardPackUses[id], item.cardMaxUses) end
    return math.max(0, count)
end

function Inventory:GetWarehouseLevel()
    return self.warehouseLevel
end

function Inventory:GetWarehouseLevelCount()
    return MAX_WAREHOUSE_LEVEL
end

---@param level number?
---@return number rows
function Inventory:GetWarehouseRows(level)
    local index = math.max(1, math.min(MAX_WAREHOUSE_LEVEL, math.floor(level or self.warehouseLevel)))
    return WAREHOUSE_TIERS[index].rows
end

-- 下一级扩容的费用；已满级返回 nil。
---@return number? cost
---@return number? nextRows
function Inventory:GetWarehouseUpgradeCost()
    if self.warehouseLevel >= MAX_WAREHOUSE_LEVEL then return nil end
    local next = WAREHOUSE_TIERS[self.warehouseLevel + 1]
    return next.cost, next.rows
end

function Inventory:GetWarehouseSize()
    return WAREHOUSE_COLUMNS, self:GetWarehouseRows()
end

-- 同类合并计数不改变单件占格：物资按目录真实宽高，装备卡保留 2×2。
function Inventory:GetWarehouseFootprint(id)
    local item = self:GetItem(id)
    if item and item.category == "material" then return self:GetMaterialFootprint(id) end
    -- 房卡在仓库与卡包里都按单格展示。
    if item and item.cardMaxUses then return 1, 1 end
    return 2, 2
end

local function WarehouseCount(id, counts, carry, equipped, item, cardPackUses)
    local count = counts[id] or 0
    for _, contents in pairs(carry) do count = count - (contents[id] or 0) end
    if equipped[item.category] == id then count = count - 1 end
    if item.cardMaxUses and cardPackUses then count = count - PackCards(cardPackUses[id], item.cardMaxUses) end
    return count
end

local function WarehouseAdapter(inventory)
    return { GetMaterialFootprint = function(_, id) return inventory:GetWarehouseFootprint(id) end,
        GetCompartments = function() return { { column = 1, row = 1,
            width = WAREHOUSE_COLUMNS, height = inventory:GetWarehouseRows() } } end }
end

-- [SSD][显卡显卡][雷达雷达雷达]：八列内按真实矩形检测，筛选隐藏的卡片也占格。
-- 擦边允许；越界、交叠、非法坐标拒绝，重摆排除自身但不交换或挤走其他物资。
-- 只统计当前仓库里真正持有的物资：卖掉、投进许愿池或全数带走的物资会留下过期坐标，
-- 若照样占格，玩家会看到一片空白却被告知"这里放不下"。
-- counts/carry/equipped 可显式传入：Restore 校验布局时 self 上还是旧账户。
local function WarehouseOccupied(inventory, layout, ignore, counts, carry, equipped, cardPackUses)
    local occupied = {}
    local useCounts, useCarry, useEquipped = counts or inventory.counts,
        carry or inventory.carry, equipped or inventory.equipped
    local usePack = cardPackUses or inventory.cardPackUses
    for id, p in pairs(layout or {}) do
        local item = inventory:GetItem(id)
        local held = item ~= nil and WarehouseCount(id, useCounts, useCarry, useEquipped, item, usePack) > 0
        if id ~= ignore and held then
            local w, h = inventory:GetWarehouseFootprint(id)
            occupied[#occupied + 1] = { id = id, column = p.column, row = p.row, compartment = 1,
                width = p.rotated and h or w, height = p.rotated and w or h }
        end
    end
    return occupied
end

-- 旧 2×2 展示坐标先按真实尺寸保留合法位置，再为扩大后重叠/越界的卡片补空位。
-- 只修复布局元数据，不修改输入、数量、余额、装备或携行布局。
local function NormalizeWarehouse(inventory, layout, counts, carry, equipped, cardPackUses)
    local result, pending = {}, {}
    local adapter = WarehouseAdapter(inventory)
    for _, item in ipairs(Inventory.Items) do
        if WarehouseCount(item.id, counts, carry, equipped, item, cardPackUses) > 0 then
            local p = type(layout) == "table" and layout[item.id] or nil
            local valid = false
            if type(p) == "table" and (p.rotated == nil or type(p.rotated) == "boolean") then
                valid = CarryLayout.Add(adapter, "warehouse",
                    WarehouseOccupied(inventory, result, nil, counts, carry, equipped, cardPackUses), item.id, nil,
                    { compartment = 1, column = p.column, row = p.row, rotated = p.rotated == true })
            end
            if valid then result[item.id] = { column = p.column, row = p.row, rotated = p.rotated == true }
            else pending[#pending + 1] = item.id end
        end
    end
    for _, id in ipairs(pending) do
        local ok, _, p = CarryLayout.Add(adapter, "warehouse",
            WarehouseOccupied(inventory, result, nil, counts, carry, equipped, cardPackUses), id)
        if not ok then return nil end
        local w = inventory:GetWarehouseFootprint(id)
        result[id] = { column = p.column, row = p.row, rotated = p.width ~= w }
    end
    return result
end

function Inventory:GetWarehouseLayout()
    local layout = {}
    for id, position in pairs(self.warehouseLayout) do
        layout[id] = { column = position.column, row = position.row, rotated = position.rotated }
    end
    return layout
end

function Inventory:CanPlaceWarehouseItem(id, column, row, rotated)
    if not self:GetItem(id) or self:GetWarehouseCount(id) < 1 then return false, "仓库中没有该物品" end
    return CarryLayout.Add(WarehouseAdapter(self), "warehouse",
        WarehouseOccupied(self, self.warehouseLayout, id, nil, nil, nil, self.cardPackUses), id, nil,
        { compartment = 1, column = column, row = row, rotated = rotated })
end

function Inventory:MoveWarehouseItem(id, column, row, rotated)
    local ok, message, placement = self:CanPlaceWarehouseItem(id, column, row, rotated)
    if not ok then return false, message end
    local width = self:GetWarehouseFootprint(id)
    local turn = placement.width ~= width
    local position = self.warehouseLayout[id]
    if position and position.column == placement.column and position.row == placement.row
        and (position.rotated == true) == turn then return true, "物品保留原位" end
    local snapshot = self:GetSnapshot()
    snapshot.warehouseLayout[id] = { column = placement.column, row = placement.row, rotated = turn }
    return self:Commit(snapshot, "已保存仓库摆放位置：" .. self:GetItem(id).name)
end

function Inventory:SortWarehouse()
    local items, layout = {}, {}
    for _, item in ipairs(Inventory.Items) do
        if self:GetWarehouseCount(item.id) > 0 then items[#items + 1] = item end
    end
    table.sort(items, function(a, b) return a.price == b.price and a.id < b.id or a.price > b.price end)
    local adapter = WarehouseAdapter(self)
    for _, item in ipairs(items) do
        local ok, _, p = CarryLayout.Add(adapter, "warehouse",
            WarehouseOccupied(self, layout, nil, nil, nil, nil, self.cardPackUses), item.id)
        if not ok then return false, "仓库空间不足，整理未改变原位置" end
        local w = self:GetWarehouseFootprint(item.id)
        layout[item.id] = { column = p.column, row = p.row, rotated = p.width ~= w }
    end
    local snapshot = self:GetSnapshot()
    snapshot.warehouseLayout = layout
    return self:Commit(snapshot, "仓库已按真实占格和价值整理并保存，仍可自由拖拽摆放")
end

-- 交易物资页保持真实矩形与总持有量出售语义；摆放元数据独立于整备仓库的合并卡片。
local MATERIAL_WAREHOUSE_COLUMNS = 12

local function MaterialWarehouseAdapter(inventory)
    return { GetMaterialFootprint = function(_, id) return inventory:GetMaterialFootprint(id) end,
        GetCompartments = function() return { { column = 1, row = 1,
            width = MATERIAL_WAREHOUSE_COLUMNS, height = inventory:GetWarehouseRows() } } end }
end

local function MaterialWarehouseOccupied(inventory, layout, ignore)
    local occupied = {}
    for id, p in pairs(layout or {}) do
        if id ~= ignore then
            local w, h = inventory:GetMaterialFootprint(id)
            occupied[#occupied + 1] = { id = id, column = p.column, row = p.row, compartment = 1,
                width = p.rotated and h or w, height = p.rotated and w or h }
        end
    end
    return occupied
end

local function NormalizeMaterialWarehouse(inventory, source, counts)
    local result, pending = {}, {}
    local adapter = MaterialWarehouseAdapter(inventory)
    for _, item in ipairs(Inventory.Items) do
        if item.category == "material" and (counts[item.id] or 0) > 0 then
            local p = type(source) == "table" and source[item.id]
            local valid = false
            if type(p) == "table" and (p.rotated == nil or type(p.rotated) == "boolean") then
                valid = CarryLayout.Add(adapter, "materialWarehouse", MaterialWarehouseOccupied(inventory, result), item.id, nil,
                    { compartment = 1, column = p.column, row = p.row, rotated = p.rotated == true })
            end
            if valid then result[item.id] = { column = p.column, row = p.row, rotated = p.rotated == true }
            else pending[#pending + 1] = item.id end
        end
    end
    for _, id in ipairs(pending) do
        local ok, _, p = CarryLayout.Add(adapter, "materialWarehouse", MaterialWarehouseOccupied(inventory, result), id)
        if not ok then return nil end
        local w = inventory:GetMaterialFootprint(id)
        result[id] = { column = p.column, row = p.row, rotated = p.width ~= w }
    end
    return result
end

function Inventory:GetMaterialWarehouseSize()
    return MATERIAL_WAREHOUSE_COLUMNS, self:GetWarehouseRows()
end

function Inventory:GetMaterialWarehouseLayout()
    local result = {}
    for id, p in pairs(self.materialWarehouseLayout) do
        result[id] = { column = p.column, row = p.row, rotated = p.rotated }
    end
    return result
end

function Inventory:CanPlaceMaterialWarehouseItem(id, column, row, rotated)
    local item = self:GetItem(id)
    if not item or item.category ~= "material" or self:GetCount(id) < 1 then return false, "没有可摆放物资" end
    return CarryLayout.Add(MaterialWarehouseAdapter(self), "materialWarehouse",
        MaterialWarehouseOccupied(self, self.materialWarehouseLayout, id), id, nil,
        { compartment = 1, column = column, row = row, rotated = rotated })
end

function Inventory:MoveMaterialWarehouseItem(id, column, row, rotated)
    local ok, message, placement = self:CanPlaceMaterialWarehouseItem(id, column, row, rotated)
    if not ok then return false, message end
    local snapshot = self:GetSnapshot()
    local width = self:GetMaterialFootprint(id)
    snapshot.materialWarehouseLayout[id] = { column = placement.column, row = placement.row, rotated = placement.width ~= width }
    return self:Commit(snapshot, "已保存物资仓库摆放：" .. self:GetItem(id).name)
end

function Inventory:SortMaterialWarehouse()
    local items, layout = {}, {}
    for _, item in ipairs(Inventory.Items) do
        if item.category == "material" and self:GetCount(item.id) > 0 then items[#items + 1] = item end
    end
    table.sort(items, function(a, b) return a.price == b.price and a.id < b.id or a.price > b.price end)
    for _, item in ipairs(items) do
        local ok, _, p = CarryLayout.Add(MaterialWarehouseAdapter(self), "materialWarehouse",
            MaterialWarehouseOccupied(self, layout), item.id)
        if not ok then return false, "仓库空间不足，整理未改变原位置" end
        layout[item.id] = { column = p.column, row = p.row, rotated = p.width ~= item.gridWidth }
    end
    local snapshot = self:GetSnapshot()
    snapshot.materialWarehouseLayout = layout
    return self:Commit(snapshot, "物资仓库已按价值整理并保存，可继续自由拖拽摆放")
end

-- 藏宝阁取回前确认常规仓库还能放下同类物品：装备走 8 列整备仓库，物资走 12 列物资仓库。
-- 只做试放，不修改布局；失败时由调用方给出「先整理或扩容」的提示。
---@param id string
---@return boolean room
function Inventory:HasWarehouseRoomFor(id)
    local item = self:GetItem(id)
    if not item then return false end
    local isMaterial = item.category == "material"
    local columns = isMaterial and MATERIAL_WAREHOUSE_COLUMNS or WAREHOUSE_COLUMNS
    local layout = isMaterial and self.materialWarehouseLayout or self.warehouseLayout
    local occupied = {}
    for other, p in pairs(layout) do
        if other ~= id then
            local w, h = self:GetWarehouseFootprint(other)
            occupied[#occupied + 1] = { id = other, column = p.column, row = p.row, compartment = 1,
                width = p.rotated and h or w, height = p.rotated and w or h }
        end
    end
    local adapter = {
        GetMaterialFootprint = function(_, itemId) return self:GetWarehouseFootprint(itemId) end,
        GetCompartments = function()
            return { { column = 1, row = 1, width = columns, height = self:GetWarehouseRows() } }
        end,
    }
    local ok = CarryLayout.Add(adapter, isMaterial and "materialWarehouse" or "warehouse", occupied, id, nil)
    return ok
end

function Inventory:IsReady()
    return self:GetEquipped("rig") ~= nil and self:GetEquipped("backpack") ~= nil
end

function Inventory:GetCompartments(category, equipped)
    if category == "pockets" then
        -- [1] [2] [3] [4] [5]：五个独立单格，不能拼成横向长袋。
        local pockets = {}
        for column = 1, 5 do pockets[column] = { column = column, row = 1, width = 1, height = 1 } end
        return pockets
    end
    local item = self:GetItem((equipped or self.equipped)[category])
    if not item or item.category ~= category then return {} end
    if item.compartments then return item.compartments end
    if category == "safe" then
        local columns, rows = item.columns, item.rows
        if not IsWhole(columns, 8) or columns < 1 or not IsWhole(rows, 8) or rows < 1 then return {} end
        return { { column = 1, row = 1, width = math.floor(columns), height = math.floor(rows) } }
    end
    return { { column = 1, row = 1, width = 4, height = math.floor(item.slots / 4) } }
end

function Inventory:GetContainerSize(category, equipped)
    local columns, rows = 0, 0
    for _, pocket in ipairs(self:GetCompartments(category, equipped)) do
        columns = math.max(columns, pocket.column + pocket.width - 1)
        rows = math.max(rows, pocket.row + pocket.height - 1)
    end
    return columns, rows
end

function Inventory:GetContainerCapacity(category, equipped)
    local capacity = 0
    for _, pocket in ipairs(self:GetCompartments(category, equipped)) do
        capacity = capacity + pocket.width * pocket.height
    end
    return capacity
end

---@param id string
---@return number width
---@return number height
function Inventory:GetMaterialFootprint(id)
    local item = self:GetItem(id)
    -- 空选中/未知 id 的 UI 尺寸安全回退；实际接收和布局仍需验证 material 定义。
    if not item or item.category ~= "material" or not IsWhole(item.gridWidth, 8) or item.gridWidth < 1
        or not IsWhole(item.gridHeight, 8) or item.gridHeight < 1 then return 1, 1 end
    return item.gridWidth, item.gridHeight
end

-- 独立袋示意：[X/X] [X/X] [XX/XX]，雷达 [XXX/XXX/XXX]，文件 [XX/XX]，金条 [XX]。
-- 每件物品必须完整放入同一个袋；相邻袋不能拼接。面积/边长/id 稳定排序，再优先使用最小可容纳袋。
-- 最后一行/列不可越界，满袋不能重叠；总格数足够但没有完整矩形袋时仍拒绝放入，可旋转矩形。
function Inventory:GetPlacements(category, contents, equipped, footprints, compartmentOverride)
    if not self.carry[category] then return nil end
    if contents == nil and equipped == nil and footprints == nil and compartmentOverride == nil then
        return CarryLayout.Copy(self.carryLayout[category])
    end
    local columns = self:GetContainerSize(category, equipped)
    local pockets = compartmentOverride or self:GetCompartments(category, equipped)
    local placements, occupied, pending = {}, {}, {}
    local source = contents or self.carry[category]
    if type(source) ~= "table" then return nil end
    for id, count in pairs(source) do
        local item = self:GetItem(id)
        if not item or item.category ~= "material" or not IsWhole(count, MAX_CARRY_COUNT)
            or not IsWhole(item.gridWidth, 8) or item.gridWidth < 1
            or not IsWhole(item.gridHeight, 8) or item.gridHeight < 1 then return nil end
        local width, height = self:GetMaterialFootprint(id)
        local legacy = footprints and footprints[id]
        if legacy then width, height = legacy[1], legacy[2] end
        if count > 0 then
            pending[#pending + 1] = { id = id, count = count, width = width, height = height }
        end
    end
    table.sort(pending, function(a, b)
        local areaA, areaB = a.width * a.height, b.width * b.height
        if areaA ~= areaB then return areaA > areaB end
        if a.width ~= b.width then return a.width > b.width end
        if a.height ~= b.height then return a.height > b.height end
        return a.id < b.id
    end)
    local order = {}
    for index, pocket in ipairs(pockets) do order[#order + 1] = { index = index, pocket = pocket } end
    table.sort(order, function(a, b)
        local areaA, areaB = a.pocket.width * a.pocket.height, b.pocket.width * b.pocket.height
        return areaA == areaB and a.index < b.index or areaA < areaB
    end)
    for _, entry in ipairs(pending) do
        for copy = 1, entry.count do
            local placed = false
            for _, group in ipairs(order) do
                if placed then break end
                local pocket = group.pocket
                for turn = 1, entry.width == entry.height and 1 or 2 do
                    if placed then break end
                    local width = turn == 1 and entry.width or entry.height
                    local height = turn == 1 and entry.height or entry.width
                    for row = pocket.row, pocket.row + pocket.height - height do
                        if placed then break end
                        for column = pocket.column, pocket.column + pocket.width - width do
                            local fits = true
                            for dy = 0, height - 1 do
                                for dx = 0, width - 1 do
                                    if occupied[(row + dy - 1) * columns + column + dx] then fits = false end
                                end
                            end
                            if fits then
                                for dy = 0, height - 1 do
                                    for dx = 0, width - 1 do occupied[(row + dy - 1) * columns + column + dx] = true end
                                end
                                placements[#placements + 1] = { id = entry.id, column = column, row = row,
                                    width = width, height = height, compartment = group.index }
                                placed = true
                                break
                            end
                        end
                    end
                end
            end
            if not placed then return nil end
        end
    end
    return placements
end

function Inventory:GetRevision()
    return self.revision
end

function Inventory:GetLastTrade()
    return self.lastTrade
end

function Inventory:GetSnapshot()
    local counts, carry, carryLayout = {}, {}, {}
    for category, layout in pairs(self.carryLayout) do carryLayout[category] = CarryLayout.Copy(layout) end
    for id, count in pairs(self.counts) do counts[id] = count end
    for category, contents in pairs(self.carry) do
        carry[category] = {}
        for id, count in pairs(contents) do carry[category][id] = count end
    end
    ---@type table<string, number>
    local cardPackUses = {}
    for id, uses in pairs(self.cardPackUses) do
        if uses > 0 then cardPackUses[id] = uses end
    end
    return { version = 5, footprintVersion = FOOTPRINT_VERSION, pocketVersion = POCKET_VERSION,
        defaultSafeVersion = DEFAULT_SAFE_VERSION,
        dailySafe = self.dailySafe and SafeConfig.Copy(self.dailySafe) or nil,
        adExpires = TimedAdExpiries(counts, self.adExpires),
        cardUses = CardUsesSnapshot(counts, self.cardUses),
        cardPackUses = cardPackUses,
        vault = self.vault:Serialize(),
        balance = self.balance, counts = counts, carry = carry,
        warehouseLevel = self.warehouseLevel,
        warehouseLayout = self:GetWarehouseLayout(), materialWarehouseLayout = self:GetMaterialWarehouseLayout(), carryLayout = carryLayout,
        equipped = { rig = self.equipped.rig, backpack = self.equipped.backpack,
            safe = self.equipped.safe, cardpack = self.equipped.cardpack } }
end

-- 版本2允许手动旋转/摆放，先校验旧矩形坐标，不用自动装箱失败否定合法存档。
local function PreviousCarryLayout(inventory, category, contents, equipped, source)
    local adapter = {
        GetMaterialFootprint = function(_, id)
            local size = PREVIOUS_SUPPLY_FOOTPRINTS[id]
            if size then return size[1], size[2] end
            return inventory:GetMaterialFootprint(id)
        end,
        GetCompartments = function(_, target, equipment) return inventory:GetCompartments(target, equipment) end,
        GetPlacements = function(_, target, values, equipment)
            return inventory:GetPlacements(target, values, equipment, PREVIOUS_SUPPLY_FOOTPRINTS)
        end,
    }
    return CarryLayout.Normalize(adapter, category, contents, equipped, source)
end

-- 先验证完整快照，非法存档不能产生负余额、未知物品或未持有的装备。
function Inventory:Restore(snapshot)
    if type(snapshot) ~= "table" or (snapshot.version ~= 1 and snapshot.version ~= 2 and snapshot.version ~= 3
        and snapshot.version ~= 4 and snapshot.version ~= 5) or not IsWhole(snapshot.balance, MAX_BALANCE)
        or type(snapshot.counts) ~= "table" or type(snapshot.equipped) ~= "table"
        or snapshot.version >= 4 and type(snapshot.carry) ~= "table" then return false end
    if snapshot.footprintVersion ~= nil and snapshot.footprintVersion ~= 1
        and snapshot.footprintVersion ~= 2 and snapshot.footprintVersion ~= FOOTPRINT_VERSION then return false end
    if snapshot.pocketVersion ~= nil and snapshot.pocketVersion ~= 1
        and snapshot.pocketVersion ~= POCKET_VERSION then return false end
    if snapshot.defaultSafeVersion ~= nil and snapshot.defaultSafeVersion ~= DEFAULT_SAFE_VERSION then return false end
    -- 旧版按自然日记录的安全箱快照迁移为按领取时刻计时，玩家手中当天箱体不受影响。
    local legacySafeState = nil
    if snapshot.dailySafe ~= nil then
        if SafeConfig.IsValid(snapshot.dailySafe) then
            legacySafeState = SafeConfig.Copy(snapshot.dailySafe)
        elseif SafeConfig.IsValidLegacy(snapshot.dailySafe) then
            legacySafeState = SafeConfig.MigrateLegacy(snapshot.dailySafe)
        else
            return false
        end
    end
    local legacyDefaultSafe = snapshot.defaultSafeVersion == nil
    local legacyPockets = snapshot.pocketVersion == nil or snapshot.pocketVersion == 1
    local firstFootprint = snapshot.footprintVersion == nil or snapshot.footprintVersion == 1
    local legacyFootprint = firstFootprint or snapshot.footprintVersion == 2
    local oldFootprints = firstFootprint and LEGACY_FOOTPRINTS or PREVIOUS_SUPPLY_FOOTPRINTS
    local counts = {}
    for id, count in pairs(snapshot.counts) do
        if not self:GetItem(id) or not IsWhole(count, MAX_COUNT) then return false end
        counts[id] = count
    end
    -- 限时广告奖励的到期时间：只接受目录里声明了 adSeconds 且当前确实持有的物品。
    -- 旧存档没有该字段时保持为空，由 EnsureAdRewards 在加载后统一开始计时。
    ---@type table<string, number>
    local adExpires = {}
    if snapshot.adExpires ~= nil then
        if type(snapshot.adExpires) ~= "table" then return false end
        for id, expiresAt in pairs(snapshot.adExpires) do
            local timed = self:GetItem(id)
            if not timed or timed.adSeconds == nil or (counts[id] or 0) < 1
                or not IsWhole(expiresAt, SafeConfig.MAX_TIMESTAMP) or expiresAt < 1 then return false end
            adExpires[id] = expiresAt
        end
    end
    -- 门禁卡剩余次数：只接受目录里声明了 cardMaxUses 且仍持有的物品。
    ---@type table<string, number>
    local cardUses = {}
    if snapshot.cardUses ~= nil then
        if type(snapshot.cardUses) ~= "table" then return false end
        for id, uses in pairs(snapshot.cardUses) do
            local card = self:GetItem(id)
            local count = counts[id] or 0
            local maxUses = card and card.cardMaxUses or nil
            if not maxUses or count < 1 or not IsWhole(uses, maxUses * count) or uses < 1 then return false end
            cardUses[id] = uses
        end
    end
    -- 卡包内房卡次数：必须是仍持有的房卡，且不超过总剩余次数。
    ---@type table<string, number>
    local cardPackUses = {}
    if snapshot.cardPackUses ~= nil then
        if type(snapshot.cardPackUses) ~= "table" then return false end
        for id, uses in pairs(snapshot.cardPackUses) do
            local card = self:GetItem(id)
            local count = counts[id] or 0
            local maxUses = card and card.cardMaxUses or nil
            local totalUses = cardUses[id] or (maxUses and maxUses * count) or 0
            if not maxUses or count < 1 or not IsWhole(uses, maxUses * count)
                or uses < 1 or uses > totalUses then return false end
            cardPackUses[id] = uses
        end
    end
    -- 藏宝阁独立持有：只校验，不并入 counts，也不占用常规仓库容量。
    local vaultState = TreasureVault.Load(self, snapshot.vault)
    if not vaultState then return false end
    local equipped = { rig = snapshot.equipped.rig, backpack = snapshot.equipped.backpack,
        safe = snapshot.equipped.safe,
        cardpack = snapshot.version >= 5 and snapshot.equipped.cardpack or "" }
    if equipped.cardpack == nil then equipped.cardpack = "" end
    if snapshot.version < 5 then cardPackUses = {} end
    -- 首版缺少安全箱字段：先按旧四格规则验证并回库内容，再执行基础箱补发。
    local legacySafe = snapshot.version == 1 and equipped.safe == nil
    if legacySafe then equipped.safe = "" end
    for _, category in ipairs({ "rig", "backpack", "safe", "cardpack" }) do
        local id = equipped[category]
        if type(id) ~= "string" then return false end
        if id ~= "" then
            local item = self:GetItem(id)
            if not item or item.category ~= category or (counts[id] or 0) < 1 then return false end
            if category == "safe" and self:GetContainerSize(category, equipped) == 0 then return false end
            if category == "cardpack" and item.cardPackPerMap == nil then return false end
        end
    end
    local carry, carried = { rig = {}, backpack = {}, pockets = {}, safe = {} }, {}
    local previousLayouts = {}
    if snapshot.carry ~= nil then
        if type(snapshot.carry) ~= "table" then return false end
        for category, contents in pairs(snapshot.carry) do
            if not carry[category] or type(contents) ~= "table" then return false end
            for id, count in pairs(contents) do
                local item = self:GetItem(id)
                if not item or item.category ~= "material" or not IsWhole(count, MAX_CARRY_COUNT) then return false end
                carry[category][id] = count
                carried[id] = (carried[id] or 0) + count
                if carried[id] > (counts[id] or 0) then return false end
            end
            local containerEquipment = equipped
            if legacySafe and category == "safe" then
                containerEquipment = { rig = equipped.rig, backpack = equipped.backpack, safe = "safe_standard" }
            end
            if legacyPockets and category == "pockets" then
                -- 先验证旧五格长袋，防止借迁移接受原本就超容量的账户。
                if not self:GetPlacements(category, contents, containerEquipment,
                    legacyFootprint and oldFootprints or nil, LEGACY_POCKETS) then return false end
                for id, count in pairs(contents) do
                    local w, h = self:GetMaterialFootprint(id)
                    if w ~= 1 or h ~= 1 then
                        carry.pockets[id] = nil
                        if count > 0 then print("[口袋迁移] " .. id .. " ×" .. count .. " 已安全回库，数量与余额不变") end
                    end
                end
            elseif category == "pockets" then
                -- 旧账户先按旧尺寸验证独立单格；新增多格物资安全回库，不能跨口袋。
                if not self:GetPlacements(category, contents, containerEquipment,
                    legacyFootprint and oldFootprints or nil) then return false end
                if legacyFootprint then
                    for id, count in pairs(contents) do
                        local w, h = self:GetMaterialFootprint(id)
                        if w ~= 1 or h ~= 1 then
                            carry.pockets[id] = nil
                            if count > 0 then print("[占格迁移] " .. id .. " 已超出独立口袋，安全回库；数量与余额不变") end
                        end
                    end
                end
            elseif snapshot.footprintVersion == 2 then
                local source = type(snapshot.carryLayout) == "table" and snapshot.carryLayout[category] or nil
                local previous = PreviousCarryLayout(self, category, contents, containerEquipment, source)
                if not previous then return false end
                previousLayouts[category] = previous
            elseif firstFootprint then
                if not self:GetPlacements(category, contents, containerEquipment, oldFootprints) then return false end
            elseif not (type(snapshot.carryLayout) == "table" and type(snapshot.carryLayout[category]) == "table"
                and #snapshot.carryLayout[category] > 0)
                and not self:GetPlacements(category, contents, containerEquipment) then return false end
        end
    end
    if legacySafe then carry.safe = {} end
    -- 上一版自动装备的占位箱恢复为空槽，保留持有量、内容物回库；新版玩家设置正常保存。
    if snapshot.version == 2 and equipped.safe == "safe_standard" then
        equipped.safe = ""
        carry.safe = {}
    end
    -- 旧版把上一轮的满额广告次数沿用到了新一轮，这里按当前时间清掉这份脏进度。
    if legacySafeState then
        SafeConfig.ResanitizeAds(legacySafeState, SafeConfig.Now())
    end
    local carryLayout = {}
    for category, contents in pairs(carry) do
        local source = not firstFootprint and type(snapshot.carryLayout) == "table" and snapshot.carryLayout[category] or nil
        if previousLayouts[category] then
            source = {}
            local changed = {}
            for _, p in ipairs(CarryLayout.Copy(previousLayouts[category])) do
                local w, h = self:GetMaterialFootprint(p.id)
                local old = PREVIOUS_SUPPLY_FOOTPRINTS[p.id]
                if old and (w ~= old[1] or h ~= old[2]) then
                    local rotated = old[1] ~= old[2] and p.width == old[2]
                    p.width, p.height = rotated and h or w, rotated and w or h
                    changed[#changed + 1] = p
                else source[#source + 1] = p end
            end
            -- 未改尺寸的实例先保留原位，扩张物资不能优先覆盖其他物品。
            for _, p in ipairs(changed) do source[#source + 1] = p end
        end
        if legacyPockets and category == "pockets" and type(source) == "table" then
            local mapped = {}
            for _, p in ipairs(source) do
                if type(p) == "table" and p.width == 1 and p.height == 1
                    and p.compartment == 1 and p.row == 1 and IsWhole(p.column, 5) and p.column >= 1 then
                    mapped[#mapped + 1] = { id = p.id, column = p.column, row = 1,
                        width = 1, height = 1, compartment = p.column }
                end
            end
            source = mapped
        end
        carryLayout[category] = CarryLayout.Normalize(self, category, contents, equipped, source)
        if not carryLayout[category] and legacyFootprint then
            -- 先保留合法位置，再尝试两种优先朝向自动重排；无法完成则安全回库，不丢资产。
            carryLayout[category] = self:GetPlacements(category, contents, equipped)
            if not carryLayout[category] then
                local rotated = {}
                for id in pairs(contents) do
                    local w, h = self:GetMaterialFootprint(id)
                    rotated[id] = { h, w }
                end
                carryLayout[category] = self:GetPlacements(category, contents, equipped, rotated)
            end
            if not carryLayout[category] then
                carryLayout[category] = CarryLayout.Repack(self, category, contents, equipped)
            end
            if not carryLayout[category] then
                carry[category], carryLayout[category] = {}, {}
                print("[占格迁移] " .. category .. " 新尺寸自动重排未完成，安全回库；持有数量与余额不变")
            end
        end
        if not carryLayout[category] then return false end
    end
    -- 仅旧存档首次补发；新快照保留标记，卸下后不会在交易或重新登录时自动重装。
    -- 先完成旧容器及摆放校验，不以补发为借口接受未装备容器中的非法物资。
    local grantDefaultSafe = legacyDefaultSafe and (counts.safe_basic or 0) < 1
    if grantDefaultSafe then counts.safe_basic = 1 end
    if legacyDefaultSafe and equipped.safe == "" then equipped.safe = "safe_basic" end
    -- 卡包默认配备基础款：旧存档没有卡包字段，补发一级卡包并自动装备。
    local grantDefaultPack = (counts.cardpack_basic or 0) < 1
    if grantDefaultPack then counts.cardpack_basic = 1 end
    if equipped.cardpack == "" then equipped.cardpack = "cardpack_basic" end
    -- 仓库等级：旧存档没有该字段时按现有内容自动给足容量，绝不因扩容丢物。
    local savedLevel = snapshot.warehouseLevel
    if savedLevel ~= nil and (not IsWhole(savedLevel, MAX_WAREHOUSE_LEVEL) or savedLevel < 1) then return false end
    local neededRows = 1
    if type(snapshot.warehouseLayout) == "table" then
        for id, p in pairs(snapshot.warehouseLayout) do
            if self:GetItem(id) and type(p) == "table" and IsWhole(p.row, WAREHOUSE_MAX_ROWS)
                and IsWhole(p.column, WAREHOUSE_COLUMNS) then
                local w, h = self:GetWarehouseFootprint(id)
                neededRows = math.max(neededRows, p.row + (p.rotated and w or h) - 1)
            end
        end
    else
        local area = 0
        for _, item in ipairs(Inventory.Items) do
            local count = WarehouseCount(item.id, counts, carry, equipped, item, cardPackUses)
            if count > 0 then
                local w, h = self:GetWarehouseFootprint(item.id)
                area = area + w * h * count
            end
        end
        neededRows = math.max(neededRows, math.ceil(area / WAREHOUSE_COLUMNS))
    end
    if type(snapshot.materialWarehouseLayout) == "table" then
        for id, p in pairs(snapshot.materialWarehouseLayout) do
            local item = self:GetItem(id)
            if item and item.category == "material" and type(p) == "table" and IsWhole(p.row, WAREHOUSE_MAX_ROWS)
                and IsWhole(p.column, MATERIAL_WAREHOUSE_COLUMNS) then
                local w, h = self:GetMaterialFootprint(id)
                neededRows = math.max(neededRows, p.row + (p.rotated and w or h) - 1)
            end
        end
    else
        local area = 0
        for _, item in ipairs(Inventory.Items) do
            if item.category == "material" and (counts[item.id] or 0) > 0 then
                local w, h = self:GetMaterialFootprint(item.id)
                area = area + w * h * counts[item.id]
            end
        end
        neededRows = math.max(neededRows, math.ceil(area / MATERIAL_WAREHOUSE_COLUMNS))
    end
    -- 逐级尝试：装箱失败（占格估计偏低）时提升等级重试，直到最高级；仍失败才拒绝。
    local layout, materialLayout, warehouseLevel
    for level = math.max(savedLevel or 1, LevelForRows(neededRows)), MAX_WAREHOUSE_LEVEL do
        self.warehouseLevel = level
        layout = NormalizeWarehouse(self, snapshot.version >= 4 and snapshot.warehouseLayout or nil,
            counts, carry, equipped, cardPackUses)
        if layout then
            materialLayout = NormalizeMaterialWarehouse(self, snapshot.materialWarehouseLayout, counts)
            if materialLayout then warehouseLevel = level; break end
            layout = nil
        end
    end
    if not warehouseLevel then return false end
    self.balance = math.floor(snapshot.balance)
    self.counts, self.carry, self.carryLayout = counts, carry, carryLayout
    self.equipped, self.warehouseLayout = equipped, layout
    self.materialWarehouseLayout = materialLayout
    self.warehouseLevel = warehouseLevel
    self.dailySafe = legacySafeState and SafeConfig.Copy(legacySafeState) or nil
    self.adExpires = adExpires
    self.cardUses = cardUses
    self.cardPackUses = cardPackUses
    self.vault:Apply(vaultState)
    self.revision = self.revision + 1
    if grantDefaultSafe then print("[安全箱迁移] 已补发两格基础安全箱，保留已有装备、物资与余额") end
    if grantDefaultPack then print("[卡包迁移] 已补发基础卡包，每个地图可携带 "
        .. CardPackConfig.Tiers[1].perMap .. " 张房卡") end
    return true
end

local function ReadSave(path)
    local file = File(path, FILE_READ)
    if not file or not file:IsOpen() then
        if file then file:Dispose() end
        return nil
    end
    local text = file:ReadString()
    file:Dispose()
    local ok, data = pcall(cjson.decode, text)
    return ok and data or nil
end

-- 双槽交替写入，始终保留上一份有效账户；兼容首版单文件存档。
function Inventory:Load()
    self.storageEnabled = true
    local found = false
    local bestGeneration = -1
    for index, path in ipairs(SAVE_SLOTS) do
        if fileSystem:FileExists(path) then
            found = true
            local data = ReadSave(path)
            local check = Inventory.New(0)
            if type(data) == "table" and IsWhole(data.generation, MAX_BALANCE)
                and check:Restore(data.snapshot) and data.generation > bestGeneration then
                self:Restore(data.snapshot)
                bestGeneration = data.generation
                self.activeSlot, self.generation = index, data.generation
            end
        end
    end
    if bestGeneration < 0 and fileSystem:FileExists(SAVE_PATH) then
        found = true
        local snapshot = ReadSave(SAVE_PATH)
        if self:Restore(snapshot) then bestGeneration = 0 end
    end
    if bestGeneration < 0 and found then
        self.storageBlocked = true
        self.lastTrade = "存档损坏或无法读取，交易已暂停，请先恢复存档"
        print("[交易库存] " .. self.lastTrade)
    else
        self.storageBlocked = false
        print("[交易库存] " .. (found and "已恢复账户" or "新账户") .. "，余额：" .. Data.FormatMoney(self.balance))
    end
end

function Inventory:Commit(snapshot, message)
    local validated = Inventory.New(0)
    if not validated:Restore(snapshot) then return false, "账户数据无效，操作未保存" end
    snapshot = validated:GetSnapshot()
    if self.storageEnabled then
        if self.storageBlocked then return false, "存档无法读取，交易已暂停" end
        local nextSlot = self.activeSlot == 1 and 2 or 1
        local nextGeneration = self.generation + 1
        local encoded, text = pcall(cjson.encode, { generation = nextGeneration, snapshot = snapshot })
        if not encoded then return false, "存档序列化失败，交易未结算" end
        local path = SAVE_SLOTS[nextSlot]
        local file = File(path, FILE_WRITE)
        if not file or not file:IsOpen() then
            if file then file:Dispose() end
            return false, "本地存档写入失败，交易未结算"
        end
        local written = file:WriteString(text)
        file:Dispose()
        local data = written and ReadSave(path) or nil
        local check = Inventory.New(0)
        if type(data) ~= "table" or data.generation ~= nextGeneration or not check:Restore(data.snapshot) then
            print("[交易库存] 新存档校验失败，上一份账户仍保留")
            return false, "本地存档写入失败，交易未结算"
        end
        self.activeSlot, self.generation = nextSlot, nextGeneration
    end
    self:Restore(snapshot)
    self.lastTrade = message
    print("[交易库存] " .. message .. "，余额：" .. Data.FormatMoney(self.balance))
    return true, message
end

-- 只回收已经到期的箱体，箱内物资安全回库，总数量与余额不变。
-- 各级独立计时：先领的箱子先到期，不影响仍在有效期内的其他等级。
function Inventory:EnsureDailySafe(now)
    now = now or SafeConfig.Now()
    if self.dailySafe == nil then
        -- 首次启用限时箱：手中已有的箱体从此刻开始计时，不追溯历史。
        local snapshot = self:GetSnapshot()
        local state = SafeConfig.NewState()
        for level, tier in ipairs(SafeConfig.Tiers) do
            local held = (snapshot.counts[tier.id] or 0) > 0 or snapshot.equipped.safe == tier.id
            if held then
                state.expiresAt[level] = math.min(SafeConfig.MAX_TIMESTAMP, now + SafeConfig.VALID_SECONDS)
                state.ads[level] = tier.ads
            end
        end
        snapshot.dailySafe = state
        local ok, message = self:Commit(snapshot, "限时安全箱已就绪")
        if not ok then return false, message end
        return true
    end
    local expired = {}
    for level = 1, SafeConfig.Count() do
        local expiresAt = self.dailySafe.expiresAt[level] or 0
        if expiresAt > 0 and expiresAt <= now then expired[level] = true end
    end
    if next(expired) == nil then return true end
    local snapshot = self:GetSnapshot()
    local state = SafeConfig.Copy(self.dailySafe)
    local messages = {}
    for level = 1, SafeConfig.Count() do
        if expired[level] then
            local tier = SafeConfig.Tiers[level]
            snapshot.counts[tier.id] = nil
            state.expiresAt[level], state.ads[level] = 0, 0
            messages[#messages + 1] = tier.name
        end
    end
    -- 装备中的箱体自身到期才卸下；同等级箱体已回库，不能留下悬空装备。
    if snapshot.equipped.safe ~= "" and expired[SafeConfig.Level(snapshot.equipped.safe)] then
        snapshot.equipped.safe = ""
        snapshot.carry.safe, snapshot.carryLayout.safe = {}, {}
    end
    snapshot.dailySafe = state
    return self:Commit(snapshot, "安全箱已到期：" .. table.concat(messages, "、")
        .. "，箱内物资已安全回库")
end

function Inventory:GetDailySafe()
    return self.dailySafe and SafeConfig.Copy(self.dailySafe) or SafeConfig.NewState()
end

-- 剩余有效期秒数；空或无效返回 0。
---@param level number
---@param now number?
---@return number
function Inventory:GetSafeRemaining(level, now)
    if self.dailySafe == nil then return 0 end
    local expiresAt = self.dailySafe.expiresAt[level] or 0
    if expiresAt <= 0 then return 0 end
    return math.max(0, expiresAt - (now or SafeConfig.Now()))
end

function Inventory:ClaimDailySafe(level, now)
    local tier = SafeConfig.Tiers[level]
    if not tier then return false, "安全箱等级无效" end
    now = now or SafeConfig.Now()
    local ready, message = self:EnsureDailySafe(now)
    if not ready then return false, message end
    local state = self:GetDailySafe()
    if state.expiresAt[level] > now then return false, "该等级安全箱仍在有效期内，到期后才能再次领取" end
    if state.ads[level] < tier.ads then return false, "请先完整观看所需广告" end
    local snapshot = self:GetSnapshot()
    -- 有效期从领取时刻起算 12 小时，不按自然日重置。
    state.expiresAt[level] = math.min(SafeConfig.MAX_TIMESTAMP, now + SafeConfig.VALID_SECONDS)
    snapshot.dailySafe = state
    snapshot.counts[tier.id] = 1
    local currentLevel = SafeConfig.Level(snapshot.equipped.safe)
    if currentLevel <= level then
        snapshot.equipped.safe = tier.id
        local previous = snapshot.carryLayout.safe
        local placed = CarryLayout.Normalize(self, "safe", snapshot.carry.safe, snapshot.equipped, previous)
            or CarryLayout.Repack(self, "safe", snapshot.carry.safe, snapshot.equipped)
        if placed then snapshot.carryLayout.safe = placed
        else snapshot.carry.safe, snapshot.carryLayout.safe = {}, {} end
    end
    return self:Commit(snapshot, "已领取 " .. tier.name .. "（" .. tier.slots .. " 格），有效至 "
        .. SafeConfig.FormatTime(state.expiresAt[level]))
end

-- 只供一次性广告成功回调调用；请求发出前后箱体状态变化则不计入进度。
function Inventory:RecordDailySafeAd(level, requestExpiresAt, now)
    local tier = SafeConfig.Tiers[level]
    now = now or SafeConfig.Now()
    if not tier or tier.ads == 0 then return false, "该等级无需广告" end
    local ready, message = self:EnsureDailySafe(now)
    if not ready then return false, message end
    local state = self:GetDailySafe()
    -- 广告在途期间该等级可能已经领取或到期重置，此时旧回调不能改写新一轮进度。
    if (state.expiresAt[level] or 0) ~= requestExpiresAt then
        return false, "安全箱状态已变化，本次广告不计入进度"
    end
    if state.expiresAt[level] > 0 or state.ads[level] >= tier.ads then return false, "该等级进度已完成" end
    state.ads[level] = state.ads[level] + 1
    local snapshot = self:GetSnapshot()
    snapshot.dailySafe = state
    return self:Commit(snapshot, tier.name .. "：广告进度 " .. state.ads[level] .. "/" .. tier.ads)
end

-- 刷新或换设备时由账号云变量恢复本轮权益；已到期的记录不会复活。
function Inventory:MergeDailySafe(remote, now)
    now = now or SafeConfig.Now()
    if not SafeConfig.IsValid(remote) then return true end
    local ready, message = self:EnsureDailySafe(now)
    if not ready then return false, message end
    local state = self:GetDailySafe()
    -- 旧版云端快照可能带着到期后未清理的满额进度，先按当前时间纠正再参与合并。
    local sanitizedRemote = SafeConfig.Copy(remote)
    SafeConfig.ResanitizeAds(sanitizedRemote, now)
    remote = sanitizedRemote
    local snapshot = self:GetSnapshot()
    local highest, changed = 0, false
    for level, tier in ipairs(SafeConfig.Tiers) do
        local expiresAt = math.max(state.expiresAt[level] or 0, remote.expiresAt[level] or 0)
        local ads = state.ads[level] or 0
        if expiresAt > 0 then
            if expiresAt <= now then
                -- 远端是上一轮已经到期的领取：只丢弃它的到期时间。
                -- 它的广告次数属于那一轮，若一并沿用，本轮就等于免看广告直接可领。
                expiresAt = 0
            else
                ads = tier.ads
            end
        else
            ads = math.max(ads, remote.ads[level] or 0)
        end
        if expiresAt ~= state.expiresAt[level] or ads ~= state.ads[level] then changed = true end
        state.expiresAt[level], state.ads[level] = expiresAt, ads
        if expiresAt > 0 then
            snapshot.counts[tier.id] = 1
            highest = level
        end
    end
    if not changed then return true end
    snapshot.dailySafe = state
    local equippedLevel = SafeConfig.Level(snapshot.equipped.safe)
    local currentExpiry = equippedLevel > 0 and (self.dailySafe and self.dailySafe.expiresAt[equippedLevel] or 0) or 0
    -- 只在云端箱体剩余更久时替换装备，避免覆盖玩家更晚到期的选择。
    if highest > 0 and (snapshot.equipped.safe == "" or currentExpiry <= now
        or state.expiresAt[highest] > currentExpiry) then
        snapshot.equipped.safe = SafeConfig.Tiers[highest].id
        snapshot.carryLayout.safe = {}
        if not self:GetPlacements("safe", snapshot.carry.safe, snapshot.equipped) then snapshot.carry.safe = {} end
    end
    return self:Commit(snapshot, "已恢复安全箱领取记录")
end

function Inventory:GetSellPrice(id)
    local item = self:GetItem(id)
    if not item then return nil end
    if item.category == "material" then return item.price end
    if item.category == "rig" or item.category == "backpack" then
        -- 广告解锁皮肤不可出售，否则看一次广告就能按原价套现，绕开一次性解锁的设计。
        if item.adUnlock == true then return nil end
        return math.floor(item.price * GEAR_SELL_RATE)
    end
    return nil
end

-- 只有物资与可回收装备可出售；安全箱等不参与交易。
function Inventory:IsSellable(id)
    return self:GetSellPrice(id) ~= nil
end

-- 通用信用点支出：整笔提交存档；金额为 0 时不写盘。
---@param amount number
---@param message string?
---@return boolean ok
---@return string message
function Inventory:Spend(amount, message)
    if not IsWhole(amount, MAX_BALANCE) or amount < 0 then return false, "费用无效" end
    if amount == 0 then return true, message or "无需支付费用" end
    if self.balance < amount then return false, "信用点不足" end
    local snapshot = self:GetSnapshot()
    snapshot.balance = self.balance - amount
    return self:Commit(snapshot, message or ("支出 " .. Data.FormatMoney(amount) .. " 信用点"))
end

function Inventory:Buy(id, quantity)
    local item = self:GetItem(id)
    if not item or item.category == "material" or item.purchasable == false then return false, "该物品暂未开放购买" end
    if not IsWhole(quantity, 99) or quantity < 1 then return false, "购买数量无效" end
    local total = item.price * quantity
    if self.balance < total then return false, "信用点不足" end
    if self:GetCount(id) + quantity > MAX_COUNT then return false, "装备持有数量已达上限" end
    local snapshot = self:GetSnapshot()
    snapshot.balance = snapshot.balance - total
    snapshot.counts[id] = self:GetCount(id) + quantity
    if item.cardMaxUses then
        snapshot.cardUses = snapshot.cardUses or {}
        snapshot.cardUses[id] = (self.cardUses[id] or self:GetCount(id) * item.cardMaxUses)
            + quantity * item.cardMaxUses
    end
    local firstEquipment = snapshot.equipped[item.category] == ""
    -- 租到更高等级的卡包时直接换上，省去玩家再回整备页手动装备。
    if item.category == "cardpack" then
        local current = self:GetEquipped("cardpack")
        if not current or (current.cardPackLevel or 0) < (item.cardPackLevel or 0) then
            snapshot.equipped.cardpack = id
            firstEquipment = true
        end
    end
    if firstEquipment then snapshot.equipped[item.category] = id end
    return self:Commit(snapshot, "购买 " .. item.name .. " ×" .. quantity
        .. (firstEquipment and "，已入库并装备" or "，已入库"))
end

-- 广告发放：不消耗信用点，直接入库；只在完整观看广告后由调用方触发。
-- 已持有时拒绝，避免重复播放广告后叠加多件。
-- 声明了 adSeconds 的限时奖励从到手的这一刻开始计时，到期后由 EnsureAdRewards 回收。
---@param id string
---@param now number? 发放时刻，缺省取服务器时间
---@return boolean ok
---@return string message
function Inventory:GrantAdReward(id, now)
    local item = self:GetItem(id)
    if not item then return false, "未知物品" end
    if item.adUnlock ~= true then return false, "该物品不支持广告解锁" end
    now = now or SafeConfig.Now()
    -- 已到期但还没来得及被定时任务回收时先回库，否则会误判成"仍在使用期内"而拒绝新的广告。
    local ready, reapMessage = self:EnsureAdRewards(now)
    if not ready then return false, reapMessage or "限时广告奖励回收失败" end
    if self:GetCount(id) > 0 then return false, item.adSeconds and "该物品仍在使用期内" or "该皮肤已经解锁" end
    if self:GetCount(id) + 1 > MAX_COUNT then return false, "装备持有数量已达上限" end
    local snapshot = self:GetSnapshot()
    snapshot.counts[id] = self:GetCount(id) + 1
    if item.adSeconds then
        snapshot.adExpires = snapshot.adExpires or {}
        snapshot.adExpires[id] = math.min(SafeConfig.MAX_TIMESTAMP, now + item.adSeconds)
    end
    local firstEquipment = snapshot.equipped[item.category] == ""
    if item.category == "cardpack" then
        local current = self:GetEquipped("cardpack")
        if not current or (current.cardPackLevel or 0) < (item.cardPackLevel or 0) then
            snapshot.equipped.cardpack = id
            firstEquipment = true
        end
    end
    if firstEquipment then snapshot.equipped[item.category] = id end
    return self:Commit(snapshot, "观看广告解锁 " .. item.name .. "，已入库"
        .. (firstEquipment and "并装备" or "")
        .. (item.adSeconds and "，有效至 " .. SafeConfig.FormatTime(now + item.adSeconds) or ""))
end

-- 广告奖励是否当前可用：持有且（无限时或仍在有效期内）。
---@param id string
---@return boolean
function Inventory:IsAdUnlocked(id)
    local item = self:GetItem(id)
    if item == nil or item.adUnlock ~= true or self:GetCount(id) < 1 then return false end
    if item.adSeconds == nil then return true end
    return (self.adExpires[id] or 0) > SafeConfig.Now()
end

-- 看广告直接获得 1 件可叠加道具（房卡）；独立于限时广告装备逻辑。
---@param id string
---@return boolean ok
---@return string message
function Inventory:GrantAdItem(id)
    local item = self:GetItem(id)
    if not item or item.adGrant ~= true then return false, "该物品不支持看广告获取" end
    if self:GetCount(id) + 1 > MAX_COUNT then return false, "持有数量已达上限" end
    local snapshot = self:GetSnapshot()
    snapshot.counts[id] = self:GetCount(id) + 1
    local remaining = (self:GetCardUses(id) or 0) + (item.cardMaxUses or 0)
    if item.cardMaxUses then
        snapshot.cardUses = snapshot.cardUses or {}
        snapshot.cardUses[id] = remaining
    end
    return self:Commit(snapshot, "观看广告获得 " .. item.name .. " ×1"
        .. (item.cardMaxUses and ("（剩余 " .. remaining .. " 次）") or ""))
end

-- 限时广告奖励剩余秒数；长期有效或未持有返回 nil。
---@param id string
---@param now number?
---@return number?
function Inventory:GetAdRemaining(id, now)
    local item = self:GetItem(id)
    if item == nil or item.adSeconds == nil then return nil end
    if self:GetCount(id) < 1 then return nil end
    local expiresAt = self.adExpires[id]
    if expiresAt == nil then return nil end
    return math.max(0, expiresAt - (now or SafeConfig.Now()))
end

---@param id string
---@return number 到期时间戳，无限时或未持有返回 0
function Inventory:GetAdExpiry(id)
    local expiresAt = self.adExpires[id]
    if expiresAt == nil or self:GetCount(id) < 1 then return 0 end
    return expiresAt
end

-- 回收已到期的限时广告奖励：卸下、移出持有并清空随身内容，物资全部安全回库。
-- 旧存档里已持有的限时物品没有到期记录，从本次加载时刻开始计时，不追溯历史。
-- 每次只提交一次，避免同帧内多个物品到期造成重复写盘。
---@param now number?
---@return boolean ok
---@return string? message
function Inventory:EnsureAdRewards(now)
    now = now or SafeConfig.Now()
    ---@type string[]
    local expired, adopted = {}, {}
    for id, expiresAt in pairs(self.adExpires) do
        local item = self:GetItem(id)
        -- 已被卖掉或已不在目录中的条目不再需要回收，直接丢弃记录。
        if item == nil or item.adSeconds == nil or self:GetCount(id) < 1 then
            expired[#expired + 1] = "!" .. id
        elseif expiresAt <= now then
            expired[#expired + 1] = id
        end
    end
    for _, item in ipairs(Inventory.Items) do
        if item.adSeconds and self:GetCount(item.id) > 0 and self.adExpires[item.id] == nil then
            adopted[#adopted + 1] = item.id
        end
    end
    if #expired == 0 and #adopted == 0 then return true end
    local snapshot = self:GetSnapshot()
    snapshot.adExpires = snapshot.adExpires or {}
    local names, cleared = {}, false
    for _, entry in ipairs(expired) do
        local purge = entry:sub(1, 1) == "!"
        local id = purge and entry:sub(2) or entry
        if purge then
            snapshot.adExpires[id] = nil
        else
            local item = self:GetItem(id) --[[@as TradeItem]]
            snapshot.counts[id] = nil
            snapshot.adExpires[id] = nil
            -- 装备中才需要卸下并清空随身内容；未装备时物品只存在于仓库。
            if snapshot.equipped[item.category] == id then
                snapshot.equipped[item.category] = ""
                if item.category == "cardpack" then
                    -- 租用到期：包内房卡整体回到仓库，并切回默认基础卡包。
                    snapshot.cardPackUses = nil
                    if (snapshot.counts.cardpack_basic or 0) < 1 then snapshot.counts.cardpack_basic = 1 end
                    snapshot.equipped.cardpack = "cardpack_basic"
                else
                    snapshot.carry[item.category], snapshot.carryLayout[item.category] = {}, {}
                end
            end
            names[#names + 1] = item.name
            cleared = true
        end
    end
    for _, id in ipairs(adopted) do
        local item = self:GetItem(id) --[[@as TradeItem]]
        snapshot.adExpires[id] = math.min(SafeConfig.MAX_TIMESTAMP, now + (item.adSeconds or 0))
    end
    if next(snapshot.adExpires) == nil then snapshot.adExpires = nil end
    if not cleared then
        -- 只有记录需要整理（旧存档补计时或清理失效条目），不动持有量、装备与随身物资。
        if not self:Commit(snapshot, "限时广告奖励开始计时") then return false end
        return true
    end
    return self:Commit(snapshot, "限时广告奖励已到期：" .. table.concat(names, "、")
        .. "，已卸下并移出背包，内容物已安全回库")
end

---@param id string
---@return boolean
function Inventory:IsAdUnlockable(id)
    local item = self:GetItem(id)
    return item ~= nil and item.adUnlock == true
end

-- 在快照上按持有总量出售一件物资或装备；不提交，供单件与批量共用。
-- 返回本次收入；失败返回 nil 与原因。
local function ApplySale(inventory, snapshot, id, quantity)
    local item = inventory:GetItem(id)
    if not item then return nil, "未知物品" end
    local unit = inventory:GetSellPrice(id)
    if not unit then return nil, "该物品不可出售" end
    if not IsWhole(quantity, 99) or quantity < 1 then return nil, "出售数量无效" end
    local held = snapshot.counts[id] or 0
    if held < quantity then return nil, "可售数量不足" end
    local total = unit * quantity
    if snapshot.balance + total > MAX_BALANCE then return nil, "余额已达上限" end
    local material = item.category == "material"
    -- 仓库持有量必须在扣减前按当前快照计算，批量时逐件累加仍准确。
    local stored = material and WarehouseCount(id, snapshot.counts, snapshot.carry, snapshot.equipped, item) or 0
    local remaining = held - quantity
    -- 出售后不再持有该装备时，先卸下并清空容器，内容物随持有量一并回库。
    if not material and remaining < 1 and snapshot.equipped[item.category] == id then
        snapshot.equipped[item.category] = ""
        snapshot.carry[item.category] = {}
        snapshot.carryLayout[item.category] = {}
    end
    snapshot.balance = snapshot.balance + total
    snapshot.counts[id] = remaining
    if material then
        -- 优先出售仓库物资；不足时从随身容器扣除，兼容原有“持有总量”出售界面。
        local remove = math.max(0, quantity - stored)
        for _, category in ipairs({ "backpack", "rig", "pockets", "safe" }) do
            local amount = math.min(remove, snapshot.carry[category][id] or 0)
            snapshot.carry[category][id] = (snapshot.carry[category][id] or 0) - amount
            remove = remove - amount
        end
    end
    return total
end

-- 物资按原价回收；装备按原价的一半回收，售出前若正装备则先卸下、内容物回库。
function Inventory:Sell(id, quantity)
    local snapshot = self:GetSnapshot()
    local total, message = ApplySale(self, snapshot, id, quantity)
    if not total then return false, message end
    local item = self:GetItem(id)
    local ok, committed = self:Commit(snapshot, "出售 " .. item.name .. " ×" .. quantity
        .. "，收入 " .. Data.FormatMoney(total) .. " 信用点")
    if not ok and item.category ~= "material" then return false, "仓库空间不足，无法卸下并出售该装备" end
    return ok, committed
end

-- 批量出售：先校验全部条目，再一次性提交，避免逐件写盘与部分成交。
---@param entries {id: string, quantity: number}[]
function Inventory:SellMany(entries)
    if type(entries) ~= "table" then return false, "没有可出售的物品" end
    local snapshot = self:GetSnapshot()
    local total, count, names = 0, 0, {}
    for _, entry in ipairs(entries) do
        if type(entry) ~= "table" then return false, "出售条目无效" end
        local income, message = ApplySale(self, snapshot, entry.id, entry.quantity)
        if not income then
            local item = self:GetItem(entry.id)
            return false, (item and item.name or "未知物品") .. "：" .. message
        end
        total = total + income
        count = count + entry.quantity
        names[#names + 1] = self:GetItem(entry.id).name
    end
    if count == 0 then return false, "没有选中任何物品" end
    return self:Commit(snapshot, "出售 " .. #names .. " 类物品共 ×" .. count
        .. "，收入 " .. Data.FormatMoney(total) .. " 信用点")
end

-- 把随身容器中的物资批量放回仓库；ids 为空表示该容器全部物资。
---@param from string
---@param ids string[]|nil 指定要回库的物资 id；nil 表示全部
function Inventory:MoveMaterialsToWarehouse(from, ids)
    if not self.carry[from] then return false, "未知容器" end
    ---@type table<string, boolean>|nil
    local wanted = nil
    ---@type string[]
    local list = ids or {}
    if ids then
        wanted = {}
        for _, id in ipairs(list) do wanted[id] = true end
    end
    local snapshot = self:GetSnapshot()
    local moved, kinds = 0, 0
    ---@type table<string, number>
    local contents = snapshot.carry[from] or {}
    for id, count in pairs(contents) do
        local item = self:GetItem(id)
        if count > 0 and item and item.category == "material" and (not wanted or wanted[id]) then
            contents[id] = 0
            moved = moved + count
            kinds = kinds + 1
        end
    end
    if moved == 0 then return false, "没有可回库的物资" end
    -- 源容器布局中移除已回库实例，其余实例保持原位。
    local layout = snapshot.carryLayout[from]
    if type(layout) == "table" then
        local kept = {}
        for _, p in ipairs(layout) do
            local item = self:GetItem(p.id)
            if not (item and item.category == "material" and (not wanted or wanted[p.id])) then
                kept[#kept + 1] = p
            end
        end
        snapshot.carryLayout[from] = kept
    end
    local ok, message = self:Commit(snapshot, "已将 " .. kinds .. " 类物资共 ×" .. moved .. " 放回仓库")
    if not ok then return false, "仓库空间不足，请先扩容或整理后再回库" end
    return ok, message
end

-- 花费信用点提升仓库等级：整备仓库与交易行物资仓库同时扩容。
function Inventory:UpgradeWarehouse()
    if self.warehouseLevel >= MAX_WAREHOUSE_LEVEL then return false, "仓库容量已达最高等级" end
    local next = WAREHOUSE_TIERS[self.warehouseLevel + 1]
    if self.balance < next.cost then return false, "信用点不足，无法扩容仓库" end
    local snapshot = self:GetSnapshot()
    snapshot.balance = snapshot.balance - next.cost
    snapshot.warehouseLevel = self.warehouseLevel + 1
    return self:Commit(snapshot, "仓库已扩容至 " .. next.rows .. " 行，消耗 "
        .. Data.FormatMoney(next.cost) .. " 信用点")
end

function Inventory:Equip(id)
    local item = self:GetItem(id)
    if not item or item.category == "material" or self:GetCount(id) < 1 then return false, "请先购买该装备" end
    -- 限时广告奖励到期后即便还没被定时任务回收，也不允许再装回身上。
    if item.adUnlock == true and item.adSeconds ~= nil and not self:IsAdUnlocked(id) then
        return false, "该物品的 12 小时使用期已结束，请重新观看广告获得"
    end
    if self.equipped[item.category] == id then return false, "该装备已装备" end
    local snapshot = self:GetSnapshot()
    snapshot.equipped[item.category] = id
    local returned = false
    if item.category == "cardpack" then
        -- 卡包不走背包/安全箱的格子系统，超出新容量上限的房卡自动回到仓库。
        snapshot.cardPackUses = LimitPackUses(self, snapshot.cardPackUses or {}, item.cardPackPerMap or 0)
    else
        snapshot.carryLayout[item.category] = {}
        returned = not self:GetPlacements(item.category, snapshot.carry[item.category], snapshot.equipped)
        if returned then snapshot.carry[item.category] = {} end
    end
    return self:Commit(snapshot, "已装备 " .. item.name
        .. (item.category ~= "cardpack" and returned and "，原容器内容物已全部回库" or ""))
end

function Inventory:Unequip(category)
    local item = self:GetEquipped(category)
    if not item then return false, "该位置未装备" end
    local snapshot = self:GetSnapshot()
    snapshot.equipped[category] = ""
    if category == "cardpack" then
        -- 卸下卡包：包内房卡回到仓库，并自动换上默认基础卡包。
        snapshot.cardPackUses = nil
        if (snapshot.counts.cardpack_basic or 0) > 0 then
            snapshot.equipped.cardpack = "cardpack_basic"
        end
    else
        snapshot.carry[category] = {}
    end
    return self:Commit(snapshot, "已卸下 " .. item.name
        .. (category == "cardpack" and "，包内房卡已回到仓库" or "，装备及内容物已回库"))
end

function Inventory:PrepareMaterialMove(id, from, target, position, sourceIndex)
    local item = self:GetItem(id)
    if not item or item.category ~= "material" or from == target and not position then
        return nil, "请选择另一个位置或具体空格"
    end
    if from ~= "warehouse" and not self.carry[from] or target ~= "warehouse" and not self.carry[target] then
        return nil, "未知容器"
    end
    local available = from == "warehouse" and self:GetWarehouseCount(id) or (self.carry[from][id] or 0)
    if available < 1 then return nil, "该位置没有可移动物资" end
    local snapshot = self:GetSnapshot()
    if from ~= "warehouse" then
        ---@type {id: string, column: number, row: number, width: number, height: number}[]
        local source = snapshot.carryLayout[from]
        local index = sourceIndex
        if index == nil then
            for i, p in ipairs(source) do if p.id == id then index = i; break end end
        end
        if not IsWhole(index, MAX_CARRY_COUNT) or index < 1 or not source[index] or source[index].id ~= id then
            return nil, "源物资位置已变化，请重新选择"
        end
        table.remove(source, index)
        snapshot.carry[from][id] = snapshot.carry[from][id] - 1
    end
    if target ~= "warehouse" then
        if self:GetContainerCapacity(target) == 0 then return nil, "请先装备目标容器" end
        local ok, message = CarryLayout.Add(self, target, snapshot.carryLayout[target], id, snapshot.equipped, position)
        if not ok then return nil, message end
        snapshot.carry[target][id] = (snapshot.carry[target][id] or 0) + 1
    elseif position then
        local ok, message, placement = CarryLayout.Add(WarehouseAdapter(self), "warehouse",
            WarehouseOccupied(self, snapshot.warehouseLayout, id), id, nil, position)
        if not ok then return nil, message end
        local width = self:GetWarehouseFootprint(id)
        snapshot.warehouseLayout[id] = { column = placement.column, row = placement.row, rotated = placement.width ~= width }
    end
    return snapshot, "可以放置"
end

-- 移出玩家所有权：只准备快照，场景箱通过一次 Commit 后再加入实物，失败不先回仓。
function Inventory:PrepareRemoveMaterial(id, from, sourceIndex, expectedRevision)
    if not self.carry[from] then return nil, "只能从随身容器放回保险箱" end
    if expectedRevision ~= nil and self:GetRevision() ~= expectedRevision then
        return nil, "库存已变化，请重新选择物资"
    end
    local snapshot, message = self:PrepareMaterialMove(id, from, "warehouse", nil, sourceIndex)
    if not snapshot then return nil, message end
    snapshot.counts[id] = snapshot.counts[id] - 1
    return snapshot, "可以放回保险箱"
end

function Inventory:CanMoveMaterial(id, from, target, position, sourceIndex)
    local snapshot, message = self:PrepareMaterialMove(id, from, target, position, sourceIndex)
    return snapshot ~= nil, message
end

function Inventory:MoveMaterial(id, from, target, position, sourceIndex)
    local snapshot, message = self:PrepareMaterialMove(id, from, target, position, sourceIndex)
    if not snapshot then return false, message end
    local names = { warehouse = "仓库", rig = "胸挂", backpack = "背包", pockets = "口袋", safe = "安全箱" }
    return self:Commit(snapshot, self:GetItem(id).name .. " ×1 已移入" .. names[target]
        .. (position and string.format("，位置 %d列/%d行", position.column, position.row) or ""))
end

-- 仅接收一件箱内实物；箱内 token/发现状态由 ActionSession 校验，这里不读取、不扣除箱内状态。
-- 必须完整放入指定随身容器；满包、未装备、存档失败均不改账户，不自动转仓库。
---@param id string
---@param target string? 默认 backpack
---@param position table? 指定袋、行列与旋转方向；nil 使用现有空位
function Inventory:PrepareLoot(id, target, position)
    target = target or "backpack"
    local item = self:GetItem(id)
    if not item or item.category ~= "material" then return nil, "仅能收取物资" end
    if type(target) ~= "string" or not self.carry[target] then return nil, "请选择随身容器，不能直接入库" end
    if self:GetContainerCapacity(target) == 0 then return nil, "请先装备目标容器" end
    if self:GetCount(id) >= MAX_COUNT or (self.carry[target][id] or 0) >= MAX_CARRY_COUNT then
        return nil, "物资持有数量已达上限"
    end
    local snapshot = self:GetSnapshot()
    local ok, message = CarryLayout.Add(self, target, snapshot.carryLayout[target], id, snapshot.equipped, position)
    if not ok then return nil, message end
    snapshot.carry[target][id] = (snapshot.carry[target][id] or 0) + 1
    snapshot.counts[id] = self:GetCount(id) + 1
    return snapshot, "可以放置"
end

function Inventory:CanReceiveLoot(id, target, position)
    local snapshot, message = self:PrepareLoot(id, target, position)
    return snapshot ~= nil, message
end

function Inventory:ReceiveLoot(id, target, position)
    target = target or "backpack"
    local snapshot, message = self:PrepareLoot(id, target, position)
    if not snapshot then return false, message end
    local names = { rig = "胸挂", backpack = "背包", pockets = "口袋", safe = "安全箱" }
    return self:Commit(snapshot, "搜刮 " .. self:GetItem(id).name .. " ×1，已放入" .. names[target])
end

-- 撤离失败结算：清空胸挂、背包与口袋中的物资并从总持有量扣减；安全箱内容原样保留。
---@return boolean ok
---@return string message
---@return CarryLossEntry[] lost
---@return CarryLossEntry[] kept
function Inventory:ApplyRaidFailure()
    local snapshot = self:GetSnapshot()
    local counts = snapshot.counts --[[@as table<string, number>]]
    ---@type table<string, number>
    local aggregates = {}
    for _, category in ipairs({ "rig", "backpack", "pockets" }) do
        for id, count in pairs(snapshot.carry[category] or {}) do
            if count > 0 then aggregates[id] = (aggregates[id] or 0) + count end
        end
        snapshot.carry[category] = {}
        snapshot.carryLayout[category] = {}
    end
    ---@type CarryLossEntry[]
    local lost = {}
    for id, count in pairs(aggregates) do
        local item = self:GetItem(id)
        if item then
            counts[id] = math.max(0, (counts[id] or 0) - count)
            lost[#lost + 1] = { id = id, name = item.name, count = count,
                unitValue = item.price, value = count * item.price }
        end
    end
    table.sort(lost, function(a, b) return a.value == b.value and a.id < b.id or a.value > b.value end)
    ---@type CarryLossEntry[]
    local kept = {}
    for id, count in pairs(snapshot.carry.safe or {}) do
        local item = self:GetItem(id)
        if item and count > 0 then
            kept[#kept + 1] = { id = id, name = item.name, count = count,
                unitValue = item.price, value = count * item.price }
        end
    end
    table.sort(kept, function(a, b) return a.value == b.value and a.id < b.id or a.value > b.value end)
    local ok, message = self:Commit(snapshot, "撤离失败：随身物资已丢失，安全箱物资保留")
    return ok, message, lost, kept
end

-- 丢包撤离：清空背包容器并从总持有量扣减；胸挂、口袋与安全箱原样保留。
---@return boolean ok
---@return string message
---@return CarryLossEntry[] dropped
---@return CarryLossEntry[] kept
function Inventory:DropRaidBackpack()
    local snapshot = self:GetSnapshot()
    local counts = snapshot.counts --[[@as table<string, number>]]
    ---@type CarryLossEntry[]
    local dropped = {}
    for id, count in pairs(snapshot.carry.backpack or {}) do
        if count > 0 then
            local item = self:GetItem(id)
            if item then
                counts[id] = math.max(0, (counts[id] or 0) - count)
                dropped[#dropped + 1] = { id = id, name = item.name, count = count,
                    unitValue = item.price, value = count * item.price }
            end
        end
    end
    snapshot.carry.backpack = {}
    snapshot.carryLayout.backpack = {}
    table.sort(dropped, function(a, b) return a.value == b.value and a.id < b.id or a.value > b.value end)
    ---@type table<string, number>
    local aggregates = {}
    for _, category in ipairs({ "rig", "pockets", "safe" }) do
        for id, count in pairs(snapshot.carry[category] or {}) do
            if count > 0 then aggregates[id] = (aggregates[id] or 0) + count end
        end
    end
    ---@type CarryLossEntry[]
    local kept = {}
    for id, count in pairs(aggregates) do
        local item = self:GetItem(id)
        if item then
            kept[#kept + 1] = { id = id, name = item.name, count = count,
                unitValue = item.price, value = count * item.price }
        end
    end
    table.sort(kept, function(a, b) return a.value == b.value and a.id < b.id or a.value > b.value end)
    local ok, message = self:Commit(snapshot, "丢包撤离：背包物资已丢弃，其余随身与安全箱物资保留")
    return ok, message, dropped, kept
end

-- 旧整批奖励接口仅保留存档/验证兼容，新搜刮必须改走 ReceiveLoot；撤离不重复发奖。
function Inventory:CollectSafeReward()
    if self.balance + 20000 > MAX_BALANCE or self:GetCount("documents") >= MAX_COUNT
        or self:GetCount("gold") >= MAX_COUNT then return false, "库存或余额已达上限" end
    local snapshot = self:GetSnapshot()
    snapshot.balance = snapshot.balance + 20000
    snapshot.counts.documents = self:GetCount("documents") + 1
    snapshot.counts.gold = self:GetCount("gold") + 1
    return self:Commit(snapshot, "保险箱入库：现金 20,000、机密文件 ×1、金条 ×1")
end

return Inventory.New(Data.Balance)
