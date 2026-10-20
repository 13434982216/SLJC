-- 本地交易库存：统一余额、装备持有与保险箱物资，不连接玩家市场。
local Data = require("DeploymentConfig")
local CarryLayout = require("CarryLayout")
local SafeConfig = require("SafeCaseConfig")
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
}

for level, tier in ipairs(SafeConfig.Tiers) do
    local existing
    for _, item in ipairs(Inventory.Items) do if item.id == tier.id then existing = item; break end end
    if existing then
        existing.name, existing.image, existing.description = tier.name, tier.image,
            "每日领取的限时安全箱，当天有效，次日北京时间零点重置。"
    else
        Inventory.Items[#Inventory.Items + 1] = { id = tier.id, name = tier.name, category = "safe", grade = "green",
            rarity = "绿色", gridWidth = tier.columns, gridHeight = tier.rows, color = { 72, 225, 172, 255 },
            price = 0, slots = tier.slots, columns = tier.columns, rows = tier.rows, weight = "限时 1 天",
            code = "SAFE / 0" .. level, purchasable = false, image = tier.image,
            description = "每日领取的限时安全箱，当天有效，次日北京时间零点重置。" }
    end
end

local RigCatalog = require("RigCatalog")
for index = #RigCatalog.Items, 1, -1 do
    table.insert(Inventory.Items, 1, RigCatalog.Items[index])
end
local BackpackCatalog = require("BackpackCatalog")
for _, item in ipairs(BackpackCatalog.Items) do
    Inventory.Items[#Inventory.Items + 1] = item
end
print("[背包目录] 已加载 " .. #BackpackCatalog.Items .. " 款背包，旧型号保留存档兼容")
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
local MAX_COUNT = 1000000
local MAX_CARRY_COUNT = 40 -- 最大装备容量为 40 格；单格物资也必须能完整恢复。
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

function Inventory.New(balance)
    local self = setmetatable({}, Inventory)
    self:init(balance)
    return self
end

function Inventory:init(balance)
    self.balance = balance or Data.Balance
    self.counts = { safe_basic = 1 }
    self.equipped = { rig = "", backpack = "", safe = "safe_basic" }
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
    ---@type DailySafeState?
    self.dailySafe = nil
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

function Inventory:GetEquipped(category)
    return self:GetItem(self.equipped[category])
end

function Inventory:GetWarehouseCount(id)
    local count = self:GetCount(id)
    for _, container in pairs(self.carry) do count = count - (container[id] or 0) end
    local item = self:GetItem(id)
    if item and self.equipped[item.category] == id then count = count - 1 end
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
    return 2, 2
end

local function WarehouseCount(id, counts, carry, equipped, item)
    local count = counts[id] or 0
    for _, contents in pairs(carry) do count = count - (contents[id] or 0) end
    if equipped[item.category] == id then count = count - 1 end
    return count
end

local function WarehouseAdapter(inventory)
    return { GetMaterialFootprint = function(_, id) return inventory:GetWarehouseFootprint(id) end,
        GetCompartments = function() return { { column = 1, row = 1,
            width = WAREHOUSE_COLUMNS, height = inventory:GetWarehouseRows() } } end }
end

-- [SSD][显卡显卡][雷达雷达雷达]：八列内按真实矩形检测，筛选隐藏的卡片也占格。
-- 擦边允许；越界、交叠、非法坐标拒绝，重摆排除自身但不交换或挤走其他物资。
local function WarehouseOccupied(inventory, layout, ignore)
    local occupied = {}
    for id, p in pairs(layout or {}) do
        if id ~= ignore then
            local w, h = inventory:GetWarehouseFootprint(id)
            occupied[#occupied + 1] = { id = id, column = p.column, row = p.row, compartment = 1,
                width = p.rotated and h or w, height = p.rotated and w or h }
        end
    end
    return occupied
end

-- 旧 2×2 展示坐标先按真实尺寸保留合法位置，再为扩大后重叠/越界的卡片补空位。
-- 只修复布局元数据，不修改输入、数量、余额、装备或携行布局。
local function NormalizeWarehouse(inventory, layout, counts, carry, equipped)
    local result, pending = {}, {}
    local adapter = WarehouseAdapter(inventory)
    for _, item in ipairs(Inventory.Items) do
        if WarehouseCount(item.id, counts, carry, equipped, item) > 0 then
            local p = type(layout) == "table" and layout[item.id] or nil
            local valid = false
            if type(p) == "table" and (p.rotated == nil or type(p.rotated) == "boolean") then
                valid = CarryLayout.Add(adapter, "warehouse", WarehouseOccupied(inventory, result), item.id, nil,
                    { compartment = 1, column = p.column, row = p.row, rotated = p.rotated == true })
            end
            if valid then result[item.id] = { column = p.column, row = p.row, rotated = p.rotated == true }
            else pending[#pending + 1] = item.id end
        end
    end
    for _, id in ipairs(pending) do
        local ok, _, p = CarryLayout.Add(adapter, "warehouse", WarehouseOccupied(inventory, result), id)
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
    return CarryLayout.Add(WarehouseAdapter(self), "warehouse", WarehouseOccupied(self, self.warehouseLayout, id), id, nil,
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
        local ok, _, p = CarryLayout.Add(adapter, "warehouse", WarehouseOccupied(self, layout), item.id)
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
    return { version = 4, footprintVersion = FOOTPRINT_VERSION, pocketVersion = POCKET_VERSION,
        defaultSafeVersion = DEFAULT_SAFE_VERSION,
        dailySafe = self.dailySafe and SafeConfig.Copy(self.dailySafe) or nil,
        balance = self.balance, counts = counts, carry = carry,
        warehouseLevel = self.warehouseLevel,
        warehouseLayout = self:GetWarehouseLayout(), materialWarehouseLayout = self:GetMaterialWarehouseLayout(), carryLayout = carryLayout,
        equipped = { rig = self.equipped.rig, backpack = self.equipped.backpack, safe = self.equipped.safe } }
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
    if type(snapshot) ~= "table" or (snapshot.version ~= 1 and snapshot.version ~= 2 and snapshot.version ~= 3 and snapshot.version ~= 4) or not IsWhole(snapshot.balance, MAX_BALANCE)
        or type(snapshot.counts) ~= "table" or type(snapshot.equipped) ~= "table"
        or snapshot.version == 4 and type(snapshot.carry) ~= "table" then return false end
    if snapshot.footprintVersion ~= nil and snapshot.footprintVersion ~= 1
        and snapshot.footprintVersion ~= 2 and snapshot.footprintVersion ~= FOOTPRINT_VERSION then return false end
    if snapshot.pocketVersion ~= nil and snapshot.pocketVersion ~= 1
        and snapshot.pocketVersion ~= POCKET_VERSION then return false end
    if snapshot.defaultSafeVersion ~= nil and snapshot.defaultSafeVersion ~= DEFAULT_SAFE_VERSION then return false end
    if snapshot.dailySafe ~= nil and not SafeConfig.IsValid(snapshot.dailySafe) then return false end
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
    local equipped = { rig = snapshot.equipped.rig, backpack = snapshot.equipped.backpack, safe = snapshot.equipped.safe }
    -- 首版缺少安全箱字段：先按旧四格规则验证并回库内容，再执行基础箱补发。
    local legacySafe = snapshot.version == 1 and equipped.safe == nil
    if legacySafe then equipped.safe = "" end
    for _, category in ipairs({ "rig", "backpack", "safe" }) do
        local id = equipped[category]
        if type(id) ~= "string" then return false end
        if id ~= "" then
            local item = self:GetItem(id)
            if not item or item.category ~= category or (counts[id] or 0) < 1 then return false end
            if category == "safe" and self:GetContainerSize(category, equipped) == 0 then return false end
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
            local count = WarehouseCount(item.id, counts, carry, equipped, item)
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
        layout = NormalizeWarehouse(self, snapshot.version == 4 and snapshot.warehouseLayout or nil, counts, carry, equipped)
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
    self.dailySafe = snapshot.dailySafe and SafeConfig.Copy(snapshot.dailySafe) or nil
    self.revision = self.revision + 1
    if grantDefaultSafe then print("[安全箱迁移] 已补发两格基础安全箱，保留已有装备、物资与余额") end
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

-- 次日只收回限时箱体与领取进度，箱内物资安全回库，总数量与余额不变。
function Inventory:EnsureDailySafe(now)
    now = now or SafeConfig.Now()
    local day = SafeConfig.Day(now)
    if self.dailySafe and self.dailySafe.day == day then return true end
    local snapshot = self:GetSnapshot()
    for _, tier in ipairs(SafeConfig.Tiers) do snapshot.counts[tier.id] = nil end
    snapshot.equipped.safe = ""
    snapshot.carry.safe, snapshot.carryLayout.safe = {}, {}
    snapshot.dailySafe = SafeConfig.NewState(now)
    return self:Commit(snapshot, "每日安全箱已重置，原箱内物资安全回库，请重新领取")
end

function Inventory:GetDailySafe()
    return self.dailySafe and SafeConfig.Copy(self.dailySafe) or SafeConfig.NewState(SafeConfig.Now())
end

function Inventory:ClaimDailySafe(level, now)
    local tier = SafeConfig.Tiers[level]
    if not tier then return false, "安全箱等级无效" end
    now = now or SafeConfig.Now()
    local ready, message = self:EnsureDailySafe(now)
    if not ready then return false, message end
    local state = self:GetDailySafe()
    if state.claimed[level] then return false, "今日已领取，不可重复领取" end
    if state.ads[level] < tier.ads then return false, "请先完整观看所需广告" end
    local snapshot = self:GetSnapshot()
    state.claimed[level] = true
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
    return self:Commit(snapshot, "已领取 " .. tier.name .. "（" .. tier.slots .. " 格），有效至次日 00:00")
end

-- 只供一次性广告成功回调调用；跨午夜的旧请求不能计入新一天。
function Inventory:RecordDailySafeAd(level, requestDay, now)
    local tier = SafeConfig.Tiers[level]
    now = now or SafeConfig.Now()
    if not tier or tier.ads == 0 then return false, "该等级无需广告" end
    if SafeConfig.Day(now) ~= requestDay then return false, "已跨日重置，本次广告不计入新一天" end
    local ready, message = self:EnsureDailySafe(now)
    if not ready then return false, message end
    local state = self:GetDailySafe()
    if state.claimed[level] or state.ads[level] >= tier.ads then return false, "今日进度已完成" end
    state.ads[level] = state.ads[level] + 1
    local snapshot = self:GetSnapshot()
    snapshot.dailySafe = state
    return self:Commit(snapshot, tier.name .. "：广告进度 " .. state.ads[level] .. "/" .. tier.ads)
end

-- 网页刷新时由账号云变量恢复当天权益，不还原过期箱体。
function Inventory:MergeDailySafe(remote, now)
    now = now or SafeConfig.Now()
    if not SafeConfig.IsValid(remote) or remote.day ~= SafeConfig.Day(now) then return true end
    local ready, message = self:EnsureDailySafe(now)
    if not ready then return false, message end
    local state = self:GetDailySafe()
    local snapshot = self:GetSnapshot()
    local highest, changed = 0, false
    for level, tier in ipairs(SafeConfig.Tiers) do
        local claimed = state.claimed[level] or remote.claimed[level]
        local ads = math.max(state.ads[level], remote.ads[level])
        if claimed ~= state.claimed[level] or ads ~= state.ads[level] then changed = true end
        state.claimed[level], state.ads[level] = claimed, ads
        if claimed then
            snapshot.counts[tier.id] = 1
            highest = level
        end
    end
    if not changed then return true end
    snapshot.dailySafe = state
    if highest > SafeConfig.Level(snapshot.equipped.safe) then
        snapshot.equipped.safe = SafeConfig.Tiers[highest].id
        snapshot.carryLayout.safe = {}
        if not self:GetPlacements("safe", snapshot.carry.safe, snapshot.equipped) then snapshot.carry.safe = {} end
    end
    return self:Commit(snapshot, "已恢复今日安全箱领取记录")
end

function Inventory:GetSellPrice(id)
    local item = self:GetItem(id)
    if not item then return nil end
    if item.category == "material" then return item.price end
    if item.category == "rig" or item.category == "backpack" then
        return math.floor(item.price * GEAR_SELL_RATE)
    end
    return nil
end

-- 只有物资与可回收装备可出售；安全箱等不参与交易。
function Inventory:IsSellable(id)
    return self:GetSellPrice(id) ~= nil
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
    local firstEquipment = snapshot.equipped[item.category] == ""
    if firstEquipment then snapshot.equipped[item.category] = id end
    return self:Commit(snapshot, "购买 " .. item.name .. " ×" .. quantity
        .. (firstEquipment and "，已入库并装备" or "，已入库"))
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
    if self.equipped[item.category] == id then return false, "该装备已装备" end
    local snapshot = self:GetSnapshot()
    snapshot.equipped[item.category] = id
    snapshot.carryLayout[item.category] = {}
    local returned = not self:GetPlacements(item.category, snapshot.carry[item.category], snapshot.equipped)
    if returned then snapshot.carry[item.category] = {} end
    return self:Commit(snapshot, "已装备 " .. item.name .. (returned and "，原容器内容物已全部回库" or ""))
end

function Inventory:Unequip(category)
    local item = self:GetEquipped(category)
    if not item then return false, "该位置未装备" end
    local snapshot = self:GetSnapshot()
    snapshot.equipped[category] = ""
    snapshot.carry[category] = {}
    return self:Commit(snapshot, "已卸下 " .. item.name .. "，装备及内容物已回库")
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
