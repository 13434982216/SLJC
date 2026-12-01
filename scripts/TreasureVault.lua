-- 藏宝阁：1000 万信用点一次性激活的独立仓储。
-- 持有量与摆格完全不进入交易仓库（Inventory.counts / warehouseLayout）：
-- 存入时从常规仓库总数扣 1，取出时加回 1；一键出售、整理仓库和撤离失败都不会触及这里。
local CarryLayout = require("CarryLayout")

---@class TreasureVault
---@field inventory table
---@field activated boolean
---@field counts table<string, number>
---@field layout table<string, TreasureVaultPosition>
local TreasureVault = {}
TreasureVault.__index = TreasureVault

TreasureVault.COST = 10000000
TreasureVault.COLUMNS = 8
TreasureVault.ROWS = 12

local MAX_COUNT = 1000000

---@class TreasureVaultPosition
---@field column number
---@field row number
---@field rotated boolean

---@class TreasureVaultState
---@field activated boolean
---@field counts table<string, number>
---@field layout table<string, TreasureVaultPosition>

-- 藏宝阁与整备仓库同为 8 列：物资按目录真实占格，装备固定 2×2。
---@param inventory any
local function Adapter(inventory)
    return {
        GetMaterialFootprint = function(_, id) return inventory:GetWarehouseFootprint(id) end,
        GetCompartments = function()
            return { { column = 1, row = 1, width = TreasureVault.COLUMNS, height = TreasureVault.ROWS } }
        end,
    }
end

-- 只统计真正持有的物品，避免数量归零后残留的坐标挡住新藏品。
---@param inventory any
---@param layout table<string, TreasureVaultPosition>
---@param ignore string?
local function Occupied(inventory, layout, ignore)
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

---@param inventory any
---@return TreasureVault
function TreasureVault.New(inventory)
    local self = setmetatable({}, TreasureVault)
    self.inventory = inventory
    self.activated = false
    ---@type table<string, number>
    self.counts = {}
    ---@type table<string, TreasureVaultPosition>
    self.layout = {}
    return self
end

function TreasureVault:IsActivated()
    return self.activated == true
end

function TreasureVault:GetCost()
    return TreasureVault.COST
end

function TreasureVault:GetSize()
    return TreasureVault.COLUMNS, TreasureVault.ROWS
end

---@param id string
---@return number
function TreasureVault:GetCount(id)
    return self.counts[id] or 0
end

---@return integer
function TreasureVault:GetKinds()
    local kinds = 0
    for _, count in pairs(self.counts) do
        if count > 0 then kinds = kinds + 1 end
    end
    return kinds
end

---@return integer
function TreasureVault:GetTotal()
    local total = 0
    for _, count in pairs(self.counts) do total = total + count end
    return total
end

-- 藏品总估值：按目录原价合计，只用于界面展示，不参与任何交易结算。
---@return number
function TreasureVault:GetValue()
    local value = 0
    for id, count in pairs(self.counts) do
        local item = self.inventory:GetItem(id)
        if item then value = value + item.price * count end
    end
    return value
end

---@return table<string, TreasureVaultPosition>
function TreasureVault:GetLayout()
    local layout = {}
    for id, p in pairs(self.layout) do
        layout[id] = { column = p.column, row = p.row, rotated = p.rotated == true }
    end
    return layout
end

---@param id string
---@param column number?
---@param row number?
---@param rotated boolean?
---@param ignore string? 移动时排除自身占格，否则卡片会挡住自己
---@return boolean ok
---@return string message
---@return any placement
function TreasureVault:FindPlacement(id, column, row, rotated, ignore)
    local adapter = Adapter(self.inventory)
    local position = column ~= nil and { compartment = 1, column = column, row = row, rotated = rotated } or nil
    return CarryLayout.Add(adapter, "treasure", Occupied(self.inventory, self.layout, ignore), id, nil, position)
end

---@param id string
---@param column number
---@param row number
---@param rotated boolean?
---@return boolean ok
---@return string message
---@return any placement
function TreasureVault:CanPlace(id, column, row, rotated)
    if not self.activated then return false, "藏宝阁尚未激活" end
    if (self.counts[id] or 0) < 1 then return false, "藏宝阁中没有该物品" end
    return self:FindPlacement(id, column, row, rotated, id)
end

---@param id string
---@param column number
---@param row number
---@param rotated boolean?
---@return boolean ok
---@return string message
function TreasureVault:MoveItem(id, column, row, rotated)
    local ok, message, placement = self:CanPlace(id, column, row, rotated)
    if not ok then return false, message end
    local item = self.inventory:GetItem(id)
    local width = self.inventory:GetWarehouseFootprint(id)
    local turn = placement.width ~= width
    local position = self.layout[id]
    if position and position.column == placement.column and position.row == placement.row
        and (position.rotated == true) == turn then return true, "物品保留原位" end
    local snapshot = self.inventory:GetSnapshot()
    snapshot.vault.layout[id] = { column = placement.column, row = placement.row, rotated = turn }
    return self.inventory:Commit(snapshot, "已保存藏宝阁摆放：" .. (item and item.name or id))
end

-- 花费信用点一次性激活，永久有效；未激活时不允许存入或取出。
---@return boolean ok
---@return string message
function TreasureVault:Activate()
    if self.activated then return false, "藏宝阁已经激活" end
    local inventory = self.inventory
    if inventory:GetBalance() < TreasureVault.COST then
        return false, "信用点不足，激活藏宝阁需要 1,000 万信用点"
    end
    local snapshot = inventory:GetSnapshot()
    snapshot.balance = snapshot.balance - TreasureVault.COST
    snapshot.vault.activated = true
    return inventory:Commit(snapshot, "藏宝阁已激活：独立仓储启用，与常规仓库完全隔离")
end

-- 从常规仓库存入 1 件：只扣常规仓库持有量，藏宝阁独立持有该件。
---@param id string
---@param column number?
---@param row number?
---@param rotated boolean?
---@return boolean ok
---@return string message
function TreasureVault:Deposit(id, column, row, rotated)
    if not self.activated then return false, "藏宝阁尚未激活，请先支付激活费用" end
    local inventory = self.inventory
    local item = inventory:GetItem(id)
    if not item then return false, "未知物品" end
    local snapshot = inventory:GetSnapshot()
    local existing = snapshot.vault.counts[id] or 0
    -- 仓库界面按总持有量展示卡片（含随身容器里的同种物资），
    -- 所以仓库不足时从胸挂/背包等随身容器扣，看得见的卡片都能存入。
    ---@type string?
    local fromContainer = nil
    if inventory:GetWarehouseCount(id) < 1 then
        for _, category in ipairs({ "backpack", "rig", "pockets", "safe" }) do
            if (snapshot.carry[category][id] or 0) > 0 then fromContainer = category; break end
        end
        if not fromContainer then return false, "没有可存入的 " .. item.name end
    end
    if existing < 1 then
        local ok, message, placement = self:FindPlacement(id, column, row, rotated)
        if not ok then return false, "藏宝阁空间不足：" .. message end
        local width = inventory:GetWarehouseFootprint(id)
        snapshot.vault.layout[id] = { column = placement.column, row = placement.row,
            rotated = placement.width ~= width }
    end
    if fromContainer then
        local container = snapshot.carry[fromContainer]
        container[id] = (container[id] or 0) - 1
        if container[id] < 1 then container[id] = nil end
    end
    snapshot.counts[id] = (snapshot.counts[id] or 0) - 1
    if snapshot.counts[id] < 1 then snapshot.counts[id] = nil end
    snapshot.vault.counts[id] = existing + 1
    return inventory:Commit(snapshot, "已将 " .. item.name .. " 存入藏宝阁")
end

-- 取出 1 件回到常规仓库；常规仓库放不下时整笔拒绝，藏品不会丢失。
---@param id string
---@return boolean ok
---@return string message
function TreasureVault:Withdraw(id)
    if not self.activated then return false, "藏宝阁尚未激活" end
    local inventory = self.inventory
    local count = self.counts[id] or 0
    if count < 1 then return false, "藏宝阁中没有该物品" end
    local item = inventory:GetItem(id)
    if not item then return false, "未知物品" end
    if not inventory:HasWarehouseRoomFor(id) then
        return false, "常规仓库空间不足，请先整理或扩容后再取出"
    end
    local snapshot = inventory:GetSnapshot()
    snapshot.counts[id] = (snapshot.counts[id] or 0) + 1
    snapshot.vault.counts[id] = count - 1
    if snapshot.vault.counts[id] < 1 then
        snapshot.vault.counts[id] = nil
        snapshot.vault.layout[id] = nil
    end
    return inventory:Commit(snapshot, "已从藏宝阁取出 " .. item.name .. "，回到常规仓库")
end

-- 一键存入当前常规仓库里全部红色物资：整笔提交一次，避免逐件写盘。
---@return boolean ok
---@return string message
function TreasureVault:DepositValuables()
    if not self.activated then return false, "藏宝阁尚未激活，请先支付激活费用" end
    local inventory = self.inventory
    local items = {}
    for _, item in ipairs(inventory.Items) do
        if item.grade == "red" and inventory:GetWarehouseCount(item.id) > 0 then items[#items + 1] = item end
    end
    table.sort(items, function(a, b) return a.price == b.price and a.id < b.id or a.price > b.price end)
    if #items == 0 then return false, "常规仓库中没有可存入的红色物资" end
    local snapshot = inventory:GetSnapshot()
    local adapter = Adapter(inventory)
    local occupied = Occupied(inventory, snapshot.vault.layout)
    local stored, total = 0, 0
    for _, item in ipairs(items) do
        local available = inventory:GetWarehouseCount(item.id)
        local existing = snapshot.vault.counts[item.id] or 0
        if existing < 1 and available > 0 then
            local ok, _, p = CarryLayout.Add(adapter, "treasure", occupied, item.id)
            if ok then
                snapshot.vault.layout[item.id] = { column = p.column, row = p.row,
                    rotated = p.width ~= inventory:GetWarehouseFootprint(item.id) }
                occupied[#occupied + 1] = { id = item.id, column = p.column, row = p.row, compartment = 1,
                    width = p.width, height = p.height }
            else
                available = 0
            end
        end
        if available > 0 then
            snapshot.vault.counts[item.id] = existing + available
            snapshot.counts[item.id] = (snapshot.counts[item.id] or 0) - available
            if snapshot.counts[item.id] < 1 then snapshot.counts[item.id] = nil end
            stored, total = stored + available, total + item.price * available
        end
    end
    if stored == 0 then return false, "藏宝阁空间不足，没有存入任何红色物资" end
    local ok, message = inventory:Commit(snapshot, string.format("藏宝阁存入 %d 件红色物资", stored))
    if not ok then return false, message end
    return true, string.format("已存入 %d 件红色物资，总价值 %s 信用点", stored,
        require("DeploymentConfig").FormatMoney(total))
end

-- 按价值重排藏品；失败时不改动原位置。
---@return boolean ok
---@return string message
function TreasureVault:Sort()
    local inventory = self.inventory
    local items = {}
    for _, item in ipairs(inventory.Items) do
        if (self.counts[item.id] or 0) > 0 then items[#items + 1] = item end
    end
    table.sort(items, function(a, b) return a.price == b.price and a.id < b.id or a.price > b.price end)
    local layout = {}
    local adapter = Adapter(inventory)
    for _, item in ipairs(items) do
        local ok, _, p = CarryLayout.Add(adapter, "treasure", Occupied(inventory, layout), item.id)
        if not ok then return false, "藏宝阁空间不足，整理未改变原位置" end
        layout[item.id] = { column = p.column, row = p.row,
            rotated = p.width ~= inventory:GetWarehouseFootprint(item.id) }
    end
    local snapshot = inventory:GetSnapshot()
    snapshot.vault.layout = layout
    return inventory:Commit(snapshot, "藏宝阁已按价值整理")
end

---@return TreasureVaultState
function TreasureVault:Serialize()
    local counts, layout = {}, {}
    for id, count in pairs(self.counts) do counts[id] = count end
    for id, p in pairs(self.layout) do
        layout[id] = { column = p.column, row = p.row, rotated = p.rotated == true }
    end
    return { activated = self.activated == true, counts = counts, layout = layout }
end

-- 只校验不赋值：由 Inventory:Restore 在全部账户字段校验通过后再 Apply。
---@param inventory any
---@param data any
---@return TreasureVaultState? state
function TreasureVault.Load(inventory, data)
    if data == nil then return { activated = false, counts = {}, layout = {} } end
    if type(data) ~= "table" or type(data.activated) ~= "boolean" then return nil end
    if type(data.counts) ~= "table" or type(data.layout) ~= "table" then return nil end
    local counts = {}
    for id, count in pairs(data.counts) do
        local item = inventory:GetItem(id)
        if not item or type(count) ~= "number" or count ~= math.floor(count)
            or count < 1 or count > MAX_COUNT then return nil end
        counts[id] = count
    end
    local layout = {}
    local adapter = Adapter(inventory)
    ---@type string[]
    local pending = {}
    for _, item in ipairs(inventory.Items) do
        if counts[item.id] then
            local p = data.layout[item.id]
            local valid = false
            if type(p) == "table" and type(p.column) == "number" and type(p.row) == "number"
                and (p.rotated == nil or type(p.rotated) == "boolean") then
                valid = CarryLayout.Add(adapter, "treasure", Occupied(inventory, layout), item.id, nil,
                    { compartment = 1, column = p.column, row = p.row, rotated = p.rotated == true })
            end
            if valid then
                layout[item.id] = { column = p.column, row = p.row, rotated = p.rotated == true }
            else
                pending[#pending + 1] = item.id
            end
        end
    end
    for _, id in ipairs(pending) do
        local ok, _, p = CarryLayout.Add(adapter, "treasure", Occupied(inventory, layout), id)
        if not ok then return nil end
        layout[id] = { column = p.column, row = p.row,
            rotated = p.width ~= inventory:GetWarehouseFootprint(id) }
    end
    return { activated = data.activated, counts = counts, layout = layout }
end

---@param state TreasureVaultState
function TreasureVault:Apply(state)
    self.activated = state.activated == true
    self.counts = state.counts
    self.layout = state.layout
end

return TreasureVault
