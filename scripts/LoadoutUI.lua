-- 行动整备：复用交易账户、启动预热的本地图片与声明式 UI 生命周期。
local UI = require("urhox-libs/UI")
local Inventory = require("TradeInventory")
local TradeUI = require("TradeUI")
local Money = require("DeploymentConfig")
local CarryInteraction = require("CarryInteraction")
local LoadoutUI = {}
LoadoutUI.Images = {
    warehouse = "image/loadout/warehouse-background.png",
}
local C = {
    bg = { 13, 23, 29, 255 }, panel = { 10, 17, 22, 240 }, border = { 66, 81, 86, 255 },
    white = { 212, 222, 222, 255 }, muted = { 137, 156, 161, 255 }, dim = { 77, 97, 105, 255 },
    green = { 72, 225, 172, 255 }, amber = { 231, 183, 108, 255 }, red = { 255, 104, 100, 255 },
}
---@type Panel?
local root_ = nil
---@type Panel?
local warehouse_ = nil
---@type Panel?
local body_ = nil
---@type Panel?
local left_ = nil
---@type Panel?
local middle_ = nil
---@type ScrollView?
local carryScroll_ = nil
---@type ScrollView?
local warehouseScroll_ = nil
---@type Panel?
local dragGhost_ = nil
---@type DragDropContext?
local drag_ = nil
---@type Panel[]
local targets_ = {}
---@type table<string, Panel>
local sections_ = {}
---@type table<string, Panel>
local equipSlots_ = {}
---@type table<string, Panel>
local grids_ = {}
---@type table<string, number>
local cellSizes_ = {}
local width_, height_, revision_ = -1, -1, -1
---@type Panel?
local warehousePreview_ = nil
local warehouseCellSize_, warehouseRows_ = 1, 9
local filter_ = "all"
local selectedId_, selectedFrom_ = "", "warehouse"
---@type number?
local selectedIndex_ = nil
---@type boolean?
local selectedRotated_ = nil
-- 批量回库模式：开启后点击随身物资即勾选，底部按钮一次性放回仓库。
local batchMode_ = false
---@type table<string, boolean>
local checked_ = {}
---@class LoadoutPointer
---@field id string
---@field from string
---@field panel Panel
---@field pointerId number
---@field x number
---@field y number
---@field offsetX number
---@field offsetY number
---@field sourceIndex number?
---@field grabColumn number
---@field grabRow number
---@field rotated boolean?
---@field previewRotated boolean?
---@field grabFractionX number
---@field grabFractionY number
---@field lastX number?
---@field lastY number?
---@type LoadoutPointer?
local pointer_ = nil
local tradeRequested_ = false
local suppressClick_ = false
local onBack_ = function() end
local onContinue_ = function() end
local onTrade_ = function() end

local function Text(id, text, size, color, props)
    local p = props or {}
    p.id, p.text, p.fontSize, p.fontColor = id, text, size, color or C.white
    return UI.Label(p)
end

local function Button(id, text, action, props)
    local p = props or {}
    p.id, p.text, p.fontSize = id, text, p.fontSize or 10
    p.height, p.borderRadius, p.borderWidth = p.height or 34, 0, 1
    p.borderColor, p.backgroundColor = p.borderColor or C.border, p.backgroundColor or { 25, 39, 46, 255 }
    p.hoverBackgroundColor, p.pressedBackgroundColor = { 42, 62, 67, 255 }, { 16, 31, 35, 255 }
    p.textColor, p.boxShadow = p.textColor or C.white, false
    p.disabledBackgroundColor, p.disabledTextColor = { 31, 43, 47, 255 }, C.dim
    p.onClick = function(_, event)
        if event and not event:IsPrimaryAction() then return end
        action()
    end
    return UI.Button(p)
end

local function SetText(id, text, color)
    local label = root_ and root_:FindById(id) --[[@as Label?]]
    if label then
        label:SetText(text)
        if color then label:SetFontColor(color) end
    end
end

local function Status(message, ok)
    SetText("loadoutStatus", message, ok == false and C.red or C.muted)
    print("[行动整备] " .. message)
end

local function Clear(panel)
    local children = {}
    for i, child in ipairs(panel:GetChildren()) do children[i] = child end
    for _, child in ipairs(children) do child:Destroy() end
end

local function Target(panel, category)
    panel.props.dropCategory = category
    targets_[#targets_ + 1] = panel
    if drag_ then drag_:RegisterDropTarget(panel) end
    return panel
end

local function Contains(widget, x, y)
    local r = widget:GetAbsoluteLayoutForHitTest()
    return x >= r.x and x <= r.x + r.w and y >= r.y and y <= r.y + r.h
end

local function WarehouseDrop(x, y, source)
    if not warehouse_ or not warehouseScroll_ or not Contains(warehouseScroll_, x, y)
        or not Contains(warehouse_, x, y) then return nil end
    local pointer = source or pointer_
    local item = pointer and Inventory:GetItem(pointer.id)
    if item and item.category == "material" then
        return CarryInteraction.Resolve(warehouse_, item.id, x, y, pointer, function(candidate)
            local w, h = Inventory:GetWarehouseFootprint(item.id)
            if candidate.row + (candidate.rotated and w or h) - 1 > warehouseRows_ then return false end
            if pointer.from == "warehouse" then
                return Inventory:CanPlaceWarehouseItem(item.id, candidate.column, candidate.row, candidate.rotated)
            end
            return Inventory:CanMoveMaterial(item.id, pointer.from, "warehouse", candidate, pointer.sourceIndex)
        end)
    end
    -- 装备卡仍为 2×2；内容原点已包含滚动偏移，不重复叠加视口滚动量。
    local r = warehouse_:GetAbsoluteLayoutForHitTest()
    local offsetX = pointer and pointer.from == "warehouse" and pointer.offsetX or 0
    local offsetY = pointer and pointer.from == "warehouse" and pointer.offsetY or 0
    local column = math.floor((x - r.x - offsetX) / warehouseCellSize_ + 0.5) + 1
    local row = math.floor((y - r.y - offsetY) / warehouseCellSize_ + 0.5) + 1
    return { compartment = 1, column = column, row = row, rotated = false }, 2, 2
end

local function DropTarget(x, y)
    if WarehouseDrop(x, y) then return warehouse_ end
    for _, target in ipairs(targets_) do
        if target ~= warehouse_ and Contains(target, x, y)
            and carryScroll_ and Contains(carryScroll_, x, y) then return target end
    end
    return nil
end

local function ApplyMove(id, from, target, position, sourceIndex)
    local item = Inventory:GetItem(id)
    if not item then return false, "物品不存在" end
    if from == "warehouse" and target == "warehouse" then
        if not position then return false, "请放入仓库格子" end
        return Inventory:MoveWarehouseItem(id, position.column, position.row, position.rotated)
    end
    if item.category == "material" then return Inventory:MoveMaterial(id, from, target, position, sourceIndex) end
    if target == "warehouse" and from == item.category then return Inventory:Unequip(from) end
    if from == "warehouse" and target == item.category then return Inventory:Equip(id) end
    return false, "装备类型不匹配，请放入对应装备位"
end

local function CheckDrop(data, target, position)
    local item = Inventory:GetItem(data.id)
    local category = target and target.props.dropCategory
    if not item or not category then return false, "请放到收纳格子" end
    if category == "warehouse" then
        if not position then return false, "请放入仓库格子" end
        local w, h = Inventory:GetWarehouseFootprint(data.id)
        local height = position.rotated and w or h
        if position.row + height - 1 > warehouseRows_ then return false, "仓库格子越界" end
        if data.from == "warehouse" then
            return Inventory:CanPlaceWarehouseItem(data.id, position.column, position.row, position.rotated)
        end
    end
    if item.category == "material" then
        if target.props.equipmentSlot then return false, "这里是装备位，请将物资放到旁边的收纳格子" end
        return Inventory:CanMoveMaterial(data.id, data.from, category, position, data.sourceIndex)
    end
    return category == "warehouse" and data.from == item.category
        or target.props.equipmentSlot == true and category == item.category and data.from == "warehouse",
        "装备类型不匹配，请放入对应装备位"
end

local function ResetPointer()
    if pointer_ then pointer_.panel.state.isDragging = false end
    pointer_ = nil
    if dragGhost_ then dragGhost_:Hide() end
    if warehousePreview_ then warehousePreview_:Hide() end
    CarryInteraction.HidePreviews(targets_, "loadout")
    for _, target in ipairs(targets_) do target:SetStyle({ borderColor = C.border }) end
end

local function CancelInteraction()
    ResetPointer()
    if drag_ then drag_:CancelDrag() end
end

---@param id string
---@param from string
---@param sourceIndex number?
---@param cellSize number?
local function MakeDraggable(panel, id, from, sourceIndex, cellSize)
    panel.props.onPointerDown = function(event)
        if not event:IsPrimaryAction() or pointer_ then return end
        local r = panel:GetAbsoluteLayoutForHitTest()
        suppressClick_ = false
        local placement = sourceIndex and (Inventory:GetPlacements(from) or {})[sourceIndex]
        local width = Inventory:GetMaterialFootprint(id)
        pointer_ = { id = id, from = from, panel = panel, pointerId = event.pointerId, x = event.x, y = event.y,
            offsetX = event.x - r.x + 1, offsetY = event.y - r.y + 1, sourceIndex = sourceIndex,
            rotated = placement and placement.width ~= width or nil,
            grabColumn = cellSize and math.floor((event.x - r.x) / cellSize) or 0,
            grabRow = cellSize and math.floor((event.y - r.y) / cellSize) or 0,
            grabFractionX = (event.x - r.x) / r.w, grabFractionY = (event.y - r.y) / r.h }
        if placement then pointer_.rotated = placement.width ~= width
        elseif from == "warehouse" then
            local position = Inventory:GetWarehouseLayout()[id]
            pointer_.rotated = position and position.rotated == true or false
        elseif selectedId_ == id and selectedFrom_ == from then pointer_.rotated = selectedRotated_ end
    end
    panel.props.onClick = function(_, event)
        if event and not event:IsPrimaryAction() then return end
        if event then event:StopPropagation() end
        -- 批量回库模式下点击物资即勾选，不进入选中/拖拽。
        if batchMode_ and from ~= "warehouse" and sourceIndex then
            local key = from .. ":" .. id
            checked_[key] = not checked_[key] or nil
            LoadoutUI.Refresh()
            return
        end
        LoadoutUI.SelectItem(id, from, sourceIndex)
    end
    -- 拖拽由全局指针监听器收尾，越过滚动容器或源卡片被刷新也不会丢失松开事件。
    panel.OnPanStart = function(self)
        if pointer_ and pointer_.panel == self then self.state.isDragging = true; return true end
        return false
    end
    panel.OnPanMove = function() end
    panel.OnPanEnd = function(self) self.state.isDragging = false end
end

local function PointerMove(event)
    local pointer = pointer_
    if not pointer or pointer.pointerId ~= event.pointerId or not drag_ then return end
    local x, y = event.x / UI.GetScale(), event.y / UI.GetScale()
    pointer.lastX, pointer.lastY = x, y
    if not drag_:IsDragging() and math.abs(x - pointer.x) + math.abs(y - pointer.y) > 10 then
        suppressClick_ = true
        drag_:StartDrag({ id = pointer.id, from = pointer.from, sourceIndex = pointer.sourceIndex }, pointer.panel, "", x, y)
        pointer.panel.state.isDragging = true
        LoadoutUI.SelectItem(pointer.id, pointer.from, pointer.sourceIndex)
        selectedRotated_ = pointer.rotated
        print("[行动整备] 开始拖拽：" .. pointer.id)
    end
    if drag_:IsDragging() then
        drag_:UpdateDragPosition(x, y)
        local target = DropTarget(x, y)
        local data = drag_:GetDragData()
        local position, pw, ph, valid
        if target == warehouse_ then
            position, pw, ph = WarehouseDrop(x, y)
            valid = CheckDrop(data or {}, target, position)
        elseif target and target.props.dropPocket then
            position, pw, ph, valid = CarryInteraction.Resolve(target, pointer.id, x, y, pointer,
                function(candidate) return CheckDrop(data or {}, target, candidate) end)
        else
            valid = CheckDrop(data or {}, target)
        end
        if position and position.rotated ~= nil then pointer.previewRotated = position.rotated end
        local rotation = pointer.previewRotated
        if rotation == nil then rotation = pointer.rotated end
        CarryInteraction.UpdateGhost(dragGhost_, pointer.id, x, y, rotation, cellSizes_.backpack, pointer)
        if data then data.warehousePosition = position end
        CarryInteraction.HidePreviews(targets_, "loadout")
        if target and target ~= warehouse_ and target.props.dropPocket and position then
            CarryInteraction.Preview(target, position, pw, ph, valid, "loadout")
        end
        if target == warehouse_ and position then
            if warehousePreview_ then
                warehousePreview_:SetStyle({
                    left = (position.column - 1) * warehouseCellSize_,
                    top = (position.row - 1) * warehouseCellSize_,
                    width = warehouseCellSize_ * pw, height = warehouseCellSize_ * ph,
                    borderColor = valid and C.green or C.red,
                    backgroundColor = valid and { 72, 225, 172, 55 } or { 255, 104, 100, 55 },
                })
                warehousePreview_:Show()
            end
        elseif warehousePreview_ then warehousePreview_:Hide() end
        for _, slot in ipairs(targets_) do
            slot:SetStyle({ borderColor = slot == target and (valid and C.green or C.red) or C.border })
        end
    end
end

local function PointerUp(event)
    if not pointer_ or pointer_.pointerId ~= event.pointerId then return end
    if not event:IsPrimaryAction() then event:StopPropagation(); return end
    if drag_ and drag_:IsDragging() then
        local x, y = event.x / UI.GetScale(), event.y / UI.GetScale()
        local target = DropTarget(x, y)
        local data = drag_:GetDragData()
        if data then
            if target == warehouse_ then data.warehousePosition = WarehouseDrop(x, y)
            elseif target and target.props.dropPocket then
                data.warehousePosition = CarryInteraction.Resolve(target, pointer_.id, x, y, pointer_,
                    function(candidate) return CheckDrop(data, target, candidate) end)
            else data.warehousePosition = nil end
        end
        ResetPointer()
        drag_:EndDrag(target)
        event:StopPropagation()
    else ResetPointer() end
end


local function Grid(category, columns, rows, size, availableWidth)
    local pockets = Inventory:GetCompartments(category)
    local gap = #pockets > 1 and TradeUI.CompartmentGap or 0
    local available = availableWidth or (middle_ and middle_.props.width or 295) - 24
    local cellSize = math.max(1, math.min(size, math.floor((available - math.max(0, columns - 1) * gap) / math.max(1, columns))))
    local panel = UI.Panel { id = "loadoutGrid_" .. category,
        width = columns * cellSize + math.max(0, columns - 1) * gap,
        height = rows * cellSize + math.max(0, rows - 1) * gap, pointerEvents = "box-none" }
    local pocketPanels = {}
    for index, pocket in ipairs(pockets) do
        local x, y = (pocket.column - 1) * (cellSize + gap), (pocket.row - 1) * (cellSize + gap)
        local bag = UI.Panel { id = "loadoutCompartment_" .. category .. "_" .. index,
            position = "absolute", left = x, top = y, width = pocket.width * cellSize, height = pocket.height * cellSize }
        for row = 1, pocket.height do
            for column = 1, pocket.width do
                bag:AddChild(UI.Panel { id = "loadoutCell_" .. category .. "_" .. index .. "_" .. row .. "_" .. column,
                    position = "absolute", left = (column - 1) * cellSize, top = (row - 1) * cellSize,
                    width = cellSize, height = cellSize, borderWidth = 1, borderColor = C.border,
                    backgroundColor = { 23, 33, 38, 150 }, pointerEvents = "none" })
            end
        end
        CarryInteraction.Configure(bag, category, index, pocket, cellSize)
        bag.props.onPointerDown = function(event)
            if event:IsPrimaryAction() and not pointer_ then suppressClick_ = false end
        end
        bag.props.onClick = function(_, event)
            if suppressClick_ or pointer_ and drag_ and drag_:IsDragging() then return end
            if event and not event:IsPrimaryAction() then return end
            local selected = Inventory:GetItem(selectedId_)
            if selected and selected.category == "material" and event then
                local source = selectedIndex_ and (Inventory:GetPlacements(selectedFrom_) or {})[selectedIndex_]
                local width = Inventory:GetMaterialFootprint(selectedId_)
                local rotation = { rotated = selectedRotated_ }
                if rotation.rotated == nil and source then rotation.rotated = source.width ~= width end
                local position = CarryInteraction.Resolve(bag, selectedId_, event.x, event.y, rotation,
                    function(candidate) return Inventory:CanMoveMaterial(selectedId_, selectedFrom_, category, candidate, selectedIndex_) end)
                LoadoutUI.MoveSelected(category, position)
            end
        end
        pocketPanels[index] = bag
        Target(bag, category)
        panel:AddChild(bag)
    end
    for index, placement in ipairs(Inventory:GetPlacements(category) or {}) do
        local item = Inventory:GetItem(placement.id)
        local pocket = pockets[placement.compartment]
        if item and pocket then
            local checked = batchMode_ and checked_[category .. ":" .. item.id] == true
            local card = UI.Panel { id = "loadoutCarry_" .. category .. "_" .. index,
                position = "absolute", left = (placement.column - pocket.column) * cellSize + 1,
                top = (placement.row - pocket.row) * cellSize + 1,
                width = placement.width * cellSize - 2, height = placement.height * cellSize - 2,
                borderWidth = checked and 2 or 1, borderColor = checked and C.green or item.color,
                backgroundGradient = TradeUI.ItemBackground(item),
                children = { TradeUI.ItemArt(item, "100%", true, placement.width ~= item.gridWidth) } }
            if checked then
                card:AddChild(Text(nil, "✓", 12, C.green, { position = "absolute", top = 1, right = 3,
                    backgroundColor = { 8, 24, 22, 220 }, paddingHorizontal = 3 }))
            end
            MakeDraggable(card, item.id, category, index, cellSize)
            pocketPanels[placement.compartment]:AddChild(card)
        end
    end
    grids_[category] = panel
    return panel
end

local function Header(category, name, hint)
    return UI.Panel { height = 25, width = "100%", flexDirection = "row", alignItems = "center",
        paddingHorizontal = 8, borderWidth = 1, borderColor = C.border,
        backgroundColor = { 39, 46, 50, 170 }, children = {
            Text("loadoutTitle_" .. category, name, 10), UI.Spacer(),
            Button(nil, "?", function() Status(hint) end, { width = 23, height = 22, fontSize = 9, borderWidth = 0 }),
        } }
end

local function EquipmentSection(category, name)
    local current = Inventory:GetEquipped(category)
    local size = cellSizes_[category] or 45
    local available = (middle_ and middle_.props.width or 295) - 24
    local tileSize = category == "rig" and math.min(size * 2, math.max(64, math.floor(available * 0.27))) or size * 2
    local tile = UI.Panel { id = "loadoutSlot_" .. category, width = tileSize, height = tileSize,
        backgroundColor = { 16, 26, 33, 160 }, borderWidth = 1, borderColor = C.border,
        children = current and { TradeUI.ItemArt(current, "100%", true) } or {
            -- 未装备时留空槽，不显示任何装备外观，避免误以为已经穿上。
            Text(nil, "空", 12, C.dim, { width = "100%", height = "100%", textAlign = "center", verticalAlign = "middle" }),
        } }
    if current then MakeDraggable(tile, current.id, category)
    else tile.props.onClick = function()
        local selected = Inventory:GetItem(selectedId_)
        if selected and selected.category == category and selectedFrom_ == "warehouse" then LoadoutUI.MoveSelected(category)
        else LoadoutUI.SetFilter(category); Status("在右侧仓库选择" .. name .. "后装备；未持有时可前往交易行购买") end
    end end
    tile.props.equipmentSlot = true
    equipSlots_[category] = Target(tile, category)
    if current and category == "rig" then
        -- 胸挂图片在左、单元格在右；移除原说明区，不改变分袋或装配规则。
        local cols, rows = Inventory:GetContainerSize(category)
        local imageColumn = UI.Panel { id = "loadoutImageColumn_rig", width = tileSize, gap = 6, children = {
            tile,
            Button("loadoutUnequip_rig", "卸下回库", function()
                local ok, message = Inventory:Unequip("rig")
                if ok then selectedId_ = "" end
                LoadoutUI.Refresh(); Status(message, ok)
            end, { height = 25, width = "100%", fontSize = 8 }),
        } }
        local row = UI.Panel { id = "loadoutEquipmentRow_rig", width = "100%", flexDirection = "row",
            gap = 10, alignItems = "flex-start", children = {
                imageColumn, Grid(category, cols, rows, size, available - tileSize - 10),
            } }
        sections_[category] = UI.Panel { width = "100%", gap = 7, marginBottom = 8, children = {
            Header(category, name, "点击仓库装备后选择装备，或拖到此处。卸下时内容物一并回库。"), row,
        } }
        return sections_[category]
    end
    local row = UI.Panel { width = "100%", flexDirection = "row", gap = 10, alignItems = "flex-start", children = { tile } }
    if current then
        row:AddChild(UI.Panel { flexGrow = 1, flexBasis = 0, minWidth = 0, gap = 6, children = {
            Text(nil, current.name, 10, C.white, { width = "100%", whiteSpace = "normal", maxLines = 2 }),
            Text(nil, current.slots .. " 格" .. (current.layoutPending and " / 临时容量区" or current.compartments and " / " .. #current.compartments .. " 个收纳区" or " / " .. current.weight), 8, C.muted),
            Text(nil, current.layoutPending and "真实分袋待核实" or current.category == "backpack" and current.layoutNote or current.compartments and "袋型规格已配置，排列待校准" or "", 8, C.amber,
                { width = "100%", whiteSpace = "normal", maxLines = 2 }),
            Button("loadoutUnequip_" .. category, "卸下回库", function()
                local ok, message = Inventory:Unequip(category)
                if ok then selectedId_ = "" end
                LoadoutUI.Refresh(); Status(message, ok)
            end, { height = 25, width = "100%", fontSize = 8 }),
        } })
    else
        row:AddChild(Text(nil, "未装备\n从仓库选择装备", 9, C.dim, { marginTop = 10, whiteSpace = "normal", flexGrow = 1, flexBasis = 0 }))
    end
    local children = { Header(category, name, "点击仓库装备后选择装备，或拖到此处。卸下时内容物一并回库。"), row }
    if current then
        local cols, rows = Inventory:GetContainerSize(category)
        children[#children + 1] = Grid(category, cols, rows, size)
    end
    sections_[category] = UI.Panel { width = "100%", gap = 7, marginBottom = 8, children = children }
    return sections_[category]
end

local function RefreshCarry()
    if not carryScroll_ then return end
    Clear(carryScroll_)
    if drag_ then
        for _, target in ipairs(targets_) do drag_:UnregisterDropTarget(target) end
    end
    targets_, grids_, sections_, equipSlots_ = {}, {}, {}, {}
    if warehouse_ then Target(warehouse_, "warehouse") end
    carryScroll_:AddChild(EquipmentSection("rig", "胸挂"))
    local used = 0
    for _, p in ipairs(Inventory:GetPlacements("pockets") or {}) do used = used + p.width * p.height end
    carryScroll_:AddChild(UI.Panel { width = "100%", gap = 7, marginBottom = 8, children = {
        Header("pockets", "口袋：" .. used .. "/5", "5 个独立单格，仅可放入 1×1 物资；多格物品不能跨口袋摆放。"),
        Grid("pockets", 5, 1, cellSizes_.pockets or 45),
    } })
    carryScroll_:AddChild(EquipmentSection("backpack", "背包"))
    local safeUsed = 0
    for _, p in ipairs(Inventory:GetPlacements("safe") or {}) do safeUsed = safeUsed + p.width * p.height end
    local safeCase = Inventory:GetEquipped("safe")
    local safeColumns, safeRows = Inventory:GetContainerSize("safe")
    local safeSize = math.min(cellSizes_.safe or 44, math.floor(((middle_ and middle_.props.width or 295) - 24) / math.max(1, safeColumns)))
    local safeSlot = Target(UI.Panel { id = "loadoutSlot_safe", width = safeSize * 2, height = safeSize * 2,
        backgroundColor = { 16, 26, 33, 160 }, borderWidth = 1, borderColor = C.border }, "safe")
    safeSlot.props.equipmentSlot = true
    if safeCase then
        safeSlot:AddChild(UI.Panel { width = "100%", height = "100%", backgroundImage = safeCase.image,
            backgroundFit = "contain", pointerEvents = "none" })
        MakeDraggable(safeSlot, safeCase.id, "safe")
    else safeSlot.props.onClick = function()
        local selected = Inventory:GetItem(selectedId_)
        if selected and selected.category == "safe" and selectedFrom_ == "warehouse" then LoadoutUI.MoveSelected("safe")
        else LoadoutUI.SetFilter("safe"); Status("安全箱位置已预留，设置安全箱后才显示收纳格子") end
    end end
    equipSlots_.safe = safeSlot
    local safeChildren = {
        Header("safe", safeCase and "安全箱：" .. safeUsed .. "/" .. Inventory:GetContainerCapacity("safe") or "安全箱",
            "每日安全箱当天有效，次日 00:00 重置；到期箱内物资自动回库。"),
        UI.Panel { width = "100%", flexDirection = "row", alignItems = "flex-start", gap = 10, children = {
            safeSlot,
            UI.Panel { flexGrow = 1, flexBasis = 0, minWidth = 0, gap = 6, children = {
                Text("loadoutSafeName", safeCase and safeCase.name or "未设置安全箱", 10, C.muted,
                    { width = "100%", whiteSpace = "normal", maxLines = 2 }),
                Button("loadoutReplace_safe", safeCase and "更换" or "设置", function()
                    LoadoutUI.SetFilter("safe")
                    Status("从仓库选择已持有的安全箱放入预留位置；未设置时不显示收纳格子")
                end, { width = 50, height = 26, fontSize = 9 }),
            } },
        } },
    }
    if safeCase then
        safeChildren[#safeChildren + 1] = Grid("safe", safeColumns, safeRows, safeSize)
        safeChildren[#safeChildren + 1] = Button("loadoutUnequip_safe", "卸下回库", function()
            local ok, message = Inventory:Unequip("safe")
            if ok then selectedId_ = "" end
            LoadoutUI.Refresh(); Status(message, ok)
        end, { width = 100, height = 26, fontSize = 9 })
    end
    carryScroll_:AddChild(UI.Panel { id = "loadoutSafeSection", width = "100%", gap = 7, children = safeChildren })
end

local function RefreshWarehouse()
    if not warehouse_ or not warehouseScroll_ then return end
    CancelInteraction()
    warehousePreview_ = nil
    Clear(warehouse_)
    UI.Layout()
    local columns, maxRows = Inventory:GetWarehouseSize()
    -- 使用左侧口袋/背包的单元格尺寸，不再按仓库栏宽度拉大；八列坐标保持不变。
    local size = cellSizes_.pockets or 45
    warehouseCellSize_ = size
    local layout = Inventory:GetWarehouseLayout()
    local items, bottom = {}, 0
    for _, item in ipairs(Inventory.Items) do
        local position = layout[item.id]
        if position then
            local w, h = Inventory:GetWarehouseFootprint(item.id)
            bottom = math.max(bottom, position.row + (position.rotated and w or h) - 1)
            if filter_ == "all" or filter_ == item.category then items[#items + 1] = item end
        end
    end
    local viewportRows = math.ceil(warehouseScroll_:GetAbsoluteLayout().h / size)
    local rows = math.min(maxRows, math.max(9, viewportRows, bottom + 2))
    warehouseRows_ = rows
    warehouse_:SetStyle({ width = columns * size, height = rows * size, alignSelf = "flex-start" })
    CarryInteraction.Configure(warehouse_, "warehouse", 1,
        { column = 1, row = 1, width = columns, height = rows }, size)
    for row = 1, rows do
        for column = 1, columns do
            warehouse_:AddChild(UI.Panel { id = "loadoutWarehouseCell_" .. row .. "_" .. column,
                position = "absolute", left = (column - 1) * size, top = (row - 1) * size,
                width = size, height = size, borderWidth = 1, borderColor = { 54, 67, 73, 200 },
                backgroundColor = { 26, 34, 40, 165 }, pointerEvents = "none" })
        end
    end
    -- 仓库同类合并显示，读取已保存坐标；卡片置于格子层之上，防止半透明格子盖暗图片。
    for _, item in ipairs(items) do
        local position = layout[item.id]
        local w, h = Inventory:GetWarehouseFootprint(item.id)
        local cardColumns, cardRows = position.rotated and h or w, position.rotated and w or h
        local card = UI.Panel { id = "loadoutWarehouse_" .. item.id, position = "absolute", zIndex = 2, overflow = "hidden",
            left = (position.column - 1) * size + 1, top = (position.row - 1) * size + 1,
            width = size * cardColumns - 2, height = size * cardRows - 2, borderWidth = 1, borderColor = item.color,
            backgroundGradient = TradeUI.ItemBackground(item),
            children = {
                TradeUI.ItemArt(item, "100%", true, position.rotated),
                Text(nil, item.name, 8, C.white, { position = "absolute", left = 5, top = 5, right = 4,
                    maxLines = 1, visible = cardRows > 1 }),
                Text(nil, "×" .. Inventory:GetWarehouseCount(item.id), 9, C.white,
                    { position = "absolute", right = 5, bottom = 4, backgroundColor = C.panel, paddingHorizontal = 3 }),
            } }
        MakeDraggable(card, item.id, "warehouse", nil, size)
        warehouse_:AddChild(card)
    end
    warehousePreview_ = UI.Panel { id = "loadoutWarehousePreview", position = "absolute",
        left = 0, top = 0, width = size * 2, height = size * 2, visible = false,
        zIndex = 10, borderWidth = 2, pointerEvents = "none" }
    warehouse_:AddChild(warehousePreview_)
    SetText("loadoutWarehouseCount", #items == 0 and "空仓库" or #items .. " 类物品")
    UI.Layout()
    warehouseScroll_:UpdateContentSize()
    local x, y = warehouseScroll_:GetScroll()
    warehouseScroll_:SetScroll(x, y)
end

local function UpdateSelection()
    local item = Inventory:GetItem(selectedId_)
    if item then
        local available = selectedFrom_ == "warehouse" and Inventory:GetWarehouseCount(item.id)
            or item.category == "material" and (Inventory.carry[selectedFrom_] or {})[item.id] or 0
        if item.category ~= "material" and selectedFrom_ ~= "warehouse" then
            available = Inventory.equipped[selectedFrom_] == item.id and 1 or 0
        end
        if not available or available < 1 then selectedId_ = ""; item = nil end
    end
    SetText("loadoutSelected", item and item.name .. (selectedFrom_ == "warehouse" and "  /  仓库" or "  /  已携带") or "选择仓库物品进行装配", item and C.white or C.dim)
    local actions = root_ and root_:FindById("loadoutItemActions")
    if actions then actions:SetVisible(item ~= nil) end
    if not root_ then return end
    for _, entry in ipairs(Inventory.Items) do
        local card = root_:FindById("loadoutWarehouse_" .. entry.id)
        if card then card:SetStyle({ borderColor = entry.id == selectedId_ and selectedFrom_ == "warehouse" and C.green or entry.color,
            borderWidth = entry.id == selectedId_ and selectedFrom_ == "warehouse" and 2 or 1 }) end
    end
    for _, category in ipairs({ "rig", "backpack", "pockets", "safe", "warehouse" }) do
        local button = root_:FindById("loadoutMove_" .. category) --[[@as Button?]]
        if button then
            local material = item and item.category == "material"
            local visible = item ~= nil and (material or category == item.category or category == "warehouse" and selectedFrom_ ~= "warehouse")
            button:SetVisible(visible == true)
            button:SetDisabled(category == selectedFrom_ or not material and category ~= "warehouse" and Inventory.equipped[category] == selectedId_)
        end
    end
end

function LoadoutUI.SelectItem(id, from, sourceIndex)
    if not LoadoutUI.IsVisible() or not Inventory:GetItem(id) then return end
    selectedId_, selectedFrom_, selectedIndex_ = id, from or "warehouse", sourceIndex
    local source = sourceIndex and (Inventory:GetPlacements(selectedFrom_) or {})[sourceIndex]
    selectedRotated_ = source and source.width ~= Inventory:GetMaterialFootprint(id) or nil
    if selectedFrom_ == "warehouse" then
        local position = Inventory:GetWarehouseLayout()[id]
        selectedRotated_ = position and position.rotated == true or false
    end
    UpdateSelection()
end

function LoadoutUI.MoveSelected(target, position)
    if not LoadoutUI.IsVisible() or selectedId_ == "" then return end
    local ok, message = ApplyMove(selectedId_, selectedFrom_, target, position, selectedIndex_)
    if ok then selectedId_ = ""; LoadoutUI.Refresh() end
    Status(message, ok)
end

-- 批量回库：按勾选把随身容器里的物资一次性放回仓库。容器 -> 物资 id 列表。
local function CheckedByContainer()
    local byContainer = {}
    for key in pairs(checked_) do
        local from, id = key:match("^([^:]+):(.+)$")
        if from and id and Inventory.carry[from] and (Inventory.carry[from][id] or 0) > 0 then
            byContainer[from] = byContainer[from] or {}
            table.insert(byContainer[from], id)
        end
    end
    return byContainer
end

function LoadoutUI.ToggleBatch()
    if not LoadoutUI.IsVisible() then return end
    batchMode_ = not batchMode_
    if not batchMode_ then checked_ = {} end
    CancelInteraction()
    LoadoutUI.Refresh()
    Status(batchMode_ and "批量回库：点击随身物资勾选，再点「放回仓库」" or "已退出批量回库")
end

function LoadoutUI.BatchToWarehouse()
    if not LoadoutUI.IsVisible() then return end
    local byContainer = CheckedByContainer()
    local total, message = 0, "没有勾选任何物资"
    for _, from in ipairs({ "backpack", "rig", "pockets", "safe" }) do
        local ids = byContainer[from]
        if ids and #ids > 0 then
            local ok, result = Inventory:MoveMaterialsToWarehouse(from, ids)
            if ok then total = total + #ids else message = result end
        end
    end
    if total == 0 then Status(message, false); return end
    checked_ = {}
    LoadoutUI.Refresh()
    Status("已勾选物资放回仓库")
end

local function UpdateFilterTabs()
    if root_ then
        for _, key in ipairs({ "all", "rig", "backpack", "safe", "material" }) do
            local tab = root_:FindById("loadoutFilter_" .. key)
            if tab then tab:SetStyle({ textColor = key == filter_ and C.green or C.muted,
                borderColor = key == filter_ and C.green or C.border }) end
        end
    end
end

function LoadoutUI.SetFilter(category)
    filter_ = category
    selectedId_ = ""
    RefreshWarehouse(); UpdateSelection()
    UpdateFilterTabs()
end

function LoadoutUI.Refresh()
    if not root_ then return end
    CancelInteraction()
    revision_ = Inventory:GetRevision()
    RefreshCarry(); RefreshWarehouse(); UpdateSelection()
    local value = 0
    for _, category in ipairs({ "rig", "backpack", "safe" }) do
        local item = Inventory:GetEquipped(category)
        if item then value = value + item.price end
    end
    for _, contents in pairs(Inventory.carry) do
        for id, count in pairs(contents) do
            local item = Inventory:GetItem(id)
            if item then value = value + item.price * count end
        end
    end
    SetText("loadoutValue", "装备价值  ◉ " .. Money.FormatMoney(value))
    SetText("loadoutBalance", Money.FormatMoney(Inventory:GetBalance()))
    local rows, maxLevel = Inventory:GetWarehouseRows(), Inventory:GetWarehouseLevelCount()
    local level = Inventory:GetWarehouseLevel()
    SetText("loadoutWarehouseInfo", "容量 " .. rows .. " 行 · 等级 " .. level .. "/" .. maxLevel)
    local upgradeButton = root_:FindById("loadoutWarehouseUpgrade") --[[@as Button?]]
    if upgradeButton then
        local cost = Inventory:GetWarehouseUpgradeCost()
        upgradeButton:SetDisabled(cost == nil or Inventory:GetBalance() < cost)
        upgradeButton:SetText(cost == nil and "已满级" or ("扩容 " .. Money.FormatMoney(cost)))
    end
    local batchButton = root_:FindById("loadoutBatch") --[[@as Button?]]
    if batchButton then
        batchButton:SetText(batchMode_ and "退出批量" or "批量回库")
        batchButton:SetStyle({ textColor = batchMode_ and C.green or C.amber,
            borderColor = batchMode_ and C.green or C.border })
    end
    local batchMove = root_:FindById("loadoutBatchMove") --[[@as Button?]]
    if batchMove then
        local count = 0
        for _ in pairs(CheckedByContainer()) do count = count + 1 end
        batchMove:SetDisabled(not batchMode_ or count == 0)
    end
    local ready = Inventory:IsReady()
    -- 装备不再是进入行动的前提：缺装备只提示，按钮始终可点。
    local missing = not Inventory:GetEquipped("rig") and not Inventory:GetEquipped("backpack") and "胸挂和背包"
        or not Inventory:GetEquipped("rig") and "胸挂" or "背包"
    SetText("loadoutReadiness", ready and "装备齐全 · 可以开始行动" or "未装备" .. missing .. " · 仍可开始行动",
        ready and C.green or C.amber)
    local start = root_:FindById("loadoutContinue") --[[@as Button?]]
    if start then start:SetDisabled(false); start:SetText("开始行动  →") end
    UI.Layout()
    if carryScroll_ then carryScroll_:UpdateContentSize() end
    if warehouseScroll_ then warehouseScroll_:UpdateContentSize() end
end

function LoadoutUI.Show()
    if root_ then root_:Show() end
    tradeRequested_, selectedId_, filter_ = false, "", "all"
    batchMode_, checked_ = false, {}
    -- 强制布局内部已经刷新携行区与仓库；这里只同步筛选标签，避免重复重建。
    UpdateFilterTabs()
    LoadoutUI.UpdateLayout(true)
    Status("拖到空格自动识别横竖方向，绿框可放、红框不可放；口袋为 5 个独立单格")
end

function LoadoutUI.Hide()
    ResetPointer()
    if drag_ then drag_:CancelDrag() end
    if dragGhost_ then dragGhost_:Hide() end
    if root_ then root_:Hide() end
end

function LoadoutUI.IsVisible()
    return root_ ~= nil and root_:IsVisible()
end

function LoadoutUI.Back()
    LoadoutUI.Hide(); onBack_()
end

function LoadoutUI.Continue()
    if not LoadoutUI.IsVisible() then return end
    -- 未装备胸挂/背包也允许继续行动，只做提示。
    if not Inventory:IsReady() then print("[整备UI] 未装备胸挂或背包，仍按玩家选择进入行动") end
    LoadoutUI.Hide(); onContinue_()
end

function LoadoutUI.OpenTrade()
    tradeRequested_ = true
    LoadoutUI.Hide(); onTrade_()
end

function LoadoutUI.ResumeAfterTrade()
    if not tradeRequested_ then return false end
    LoadoutUI.Show()
    return true
end

function LoadoutUI.UpdateLayout(force)
    if not root_ or not LoadoutUI.IsVisible() then return end
    local w, h = UI.GetViewportSize()
    if not force and w == width_ and h == height_ then return end
    width_, height_ = w, h
    local compact = w < 1100 or h < 590
    if left_ then left_:SetWidth(compact and 110 or 140) end
    if middle_ then middle_:SetWidth(w < 850 and 235 or compact and 295 or math.min(430, w * 0.31)) end
    if body_ then body_:SetStyle({ gap = compact and 10 or 18 }) end
    local insets = UI.GetSafeAreaInsets()
    local safe = root_:FindById("loadoutSafeArea")
    if safe then safe:SetStyle({ paddingLeft = compact and 12 or 24, paddingRight = compact and 12 or 24,
        paddingTop = compact and 6 or 12, gap = compact and 6 or 10 }) end
    local header = root_:FindById("loadoutHeader")
    if header then header:SetHeight(compact and 42 or 50) end
    local footer = root_:FindById("loadoutFooter")
    if footer then footer:SetHeight(80) end
    for _, name in ipairs({ "armor", "pistol" }) do
        local slot = root_:FindById("loadoutEquipment_" .. name)
        if slot then slot:SetHeight(compact and 56 or 94) end
    end
    for _, id in ipairs({ "loadoutPrimary1", "loadoutPrimary2" }) do
        local slot = root_:FindById(id)
        if slot then slot:SetHeight(compact and 34 or 60) end
    end
    for _, key in ipairs({ "all", "rig", "backpack", "safe", "material" }) do
        local tab = root_:FindById("loadoutFilter_" .. key)
        if tab then tab:SetHeight(compact and 30 or 40) end
    end
    local sort = root_:FindById("loadoutSort")
    if sort then sort:SetHeight(compact and 30 or 40) end
    if left_ then left_:SetStyle({ gap = compact and 6 or 10 }) end
    local continuation = root_:FindById("loadoutContinue")
    if continuation then continuation:SetWidth(compact and 205 or 250) end
    local size = TradeUI.GetInventoryCellSize(w, h)
    cellSizes_ = { rig = size, backpack = size, pockets = size, safe = math.min(44, size) }
    LoadoutUI.Refresh()
    print(string.format("[行动整备] 布局：%.0f×%.0f，安全区 %.0f/%.0f，格子 %d", w, h, insets.left, insets.right, size))
end

function LoadoutUI.Update()
    if not LoadoutUI.IsVisible() then return end
    LoadoutUI.UpdateLayout(false)
    if revision_ ~= Inventory:GetRevision() then selectedId_ = ""; LoadoutUI.Refresh() end
end

function LoadoutUI.HandleKey(key)
    if not LoadoutUI.IsVisible() then return false end
    if key == KEY_ESCAPE then
        if drag_ and drag_:IsDragging() then ResetPointer(); drag_:CancelDrag()
        elseif batchMode_ then LoadoutUI.ToggleBatch()
        else LoadoutUI.Back() end
    elseif key == KEY_RETURN then LoadoutUI.Continue() end
    return true
end

local onSafeCases_ = function() end
function LoadoutUI.Build(onBack, onContinue, onTrade, onSafeCases)
    onSafeCases_ = onSafeCases or function() end
    onBack_, onContinue_, onTrade_ = onBack, onContinue, onTrade
    drag_ = UI.DragDropContext { pointerEvents = "none", canDrop = function(data, _, target)
        return CheckDrop(data, target, data.warehousePosition)
    end, onDragEnd = function(data, _, target, success)
        if success then
            local ok, message = ApplyMove(data.id, data.from, target.props.dropCategory, data.warehousePosition, data.sourceIndex)
            if ok then selectedId_ = "" end
            LoadoutUI.Refresh(); Status(message, ok)
        elseif target then
            local _, message = CheckDrop(data, target, data.warehousePosition)
            Status(message, false)
        else Status("已取消移动，物品仍在原位置") end
    end }
    local equipmentSlots = UI.Panel { id = "loadoutEquipmentSlots", width = "100%", gap = 10 }
    for _, info in ipairs({ { "armor", "护甲" }, { "pistol", "副武器" } }) do
        equipmentSlots:AddChild(UI.Panel { id = "loadoutEquipment_" .. info[1], width = "100%", height = 94,
            borderWidth = 1, borderColor = C.border, backgroundColor = { 23, 36, 43, 155 },
            onClick = function() Status(info[2] .. "位置暂未开放，当前支持胸挂与背包装配") end,
            children = {
                -- 未开放位置也保持空槽，不展示装备外观。
                Text(nil, "空", 12, C.dim, { width = "100%", height = "100%", textAlign = "center", verticalAlign = "middle" }),
                Text(nil, info[2], 8, C.muted, { position = "absolute", left = 5, top = 4 }) } })
    end
    left_ = UI.Panel { id = "loadoutEquipment", width = 130, height = "100%", gap = 10,
        children = {
            Text(nil, "装备位", 10, C.muted, { height = 22 }), equipmentSlots,
            Text("loadoutPrimary1", "01   主武器 · 未装备", 9, C.dim, { height = 60, padding = 8, borderWidth = 1, borderColor = C.border,
                backgroundColor = { 25, 40, 47, 135 }, verticalAlign = "middle", whiteSpace = "normal", width = "100%" }),
            Text("loadoutPrimary2", "02   主武器 · 未装备", 9, C.dim, { height = 60, padding = 8, borderWidth = 1, borderColor = C.border,
                backgroundColor = { 25, 40, 47, 135 }, verticalAlign = "middle", whiteSpace = "normal", width = "100%" }),
        },
    }
    carryScroll_ = UI.ScrollView { id = "loadoutCarryScroll", width = "100%", flexGrow = 1, flexBasis = 0,
        scrollY = true, scrollX = false, bounces = false, paddingRight = 6, gap = 8 }
    middle_ = UI.Panel { id = "loadoutContainers", width = 390, height = "100%", padding = 8, gap = 8,
        backgroundColor = C.panel, children = { Text("loadoutValue", "装备价值  ◉ 0", 11, C.white, { height = 22 }), carryScroll_ } }
    warehouse_ = UI.Panel { id = "loadoutWarehouseGrid", width = "100%", height = 600 }
    warehouseScroll_ = UI.ScrollView { id = "loadoutWarehouseScroll", width = "100%", flexGrow = 1, flexBasis = 0,
        scrollY = true, scrollX = true, bounces = false, paddingRight = 6, children = { warehouse_ } }
    local tabs = {}
    for _, info in ipairs({ { "all", "全部" }, { "rig", "胸挂" }, { "backpack", "背包" }, { "safe", "安全箱" }, { "material", "物资" } }) do
        tabs[#tabs + 1] = Button("loadoutFilter_" .. info[1], info[2], function() LoadoutUI.SetFilter(info[1]) end,
            { width = "100%", height = 40, fontSize = 9 })
    end
    tabs[#tabs + 1] = UI.Spacer()
    tabs[#tabs + 1] = Button("loadoutBatch", "批量回库", function() LoadoutUI.ToggleBatch() end,
        { width = "100%", height = 40, fontSize = 9, textColor = C.amber })
    tabs[#tabs + 1] = Button("loadoutBatchMove", "放回仓库", function() LoadoutUI.BatchToWarehouse() end,
        { width = "100%", height = 40, fontSize = 9, textColor = C.green })
    tabs[#tabs + 1] = Button("loadoutSort", "整理", function()
        CancelInteraction()
        local ok, message = Inventory:SortWarehouse()
        LoadoutUI.Refresh(); Status(message, ok)
        if ok and warehouseScroll_ then warehouseScroll_:ScrollToTop() end
    end, { width = "100%", height = 40, fontSize = 9 })
    local warehouseColumn = UI.Panel { id = "loadoutWarehouse", flexGrow = 1, flexBasis = 0, minWidth = 0,
        height = "100%", gap = 8, children = {
            UI.Panel { height = 24, flexDirection = "row", alignItems = "center", gap = 8, children = {
                Text(nil, "│ 仓库", 12, C.white),
                Text("loadoutWarehouseInfo", "", 8, C.muted),
                UI.Spacer(),
                Button("loadoutWarehouseUpgrade", "扩容", function()
                    CancelInteraction()
                    local ok, message = Inventory:UpgradeWarehouse()
                    LoadoutUI.Refresh(); Status(message, ok)
                    if ok and warehouseScroll_ then warehouseScroll_:ScrollToTop() end
                end, { width = 78, height = 22, fontSize = 8, textColor = C.amber }),
                Text("loadoutWarehouseCount", "空仓库", 9, C.muted) } },
            UI.Panel { flexGrow = 1, flexBasis = 0, width = "100%", minHeight = 0, flexDirection = "row", gap = 5,
                backgroundImage = LoadoutUI.Images.warehouse, backgroundFit = "cover", children = {
                    UI.Panel { width = 46, height = "100%", gap = 3, backgroundColor = { 48, 64, 73, 140 }, children = tabs },
                    warehouseScroll_,
                } },
        } }
    body_ = UI.Panel { id = "loadoutBody", width = "100%", flexGrow = 1, flexBasis = 0, minHeight = 0,
        flexDirection = "row", gap = 18, children = { left_, middle_, warehouseColumn } }
    local itemActions = UI.Panel { id = "loadoutItemActions", flexDirection = "row", gap = 5, visible = false }
    for _, info in ipairs({ { "rig", "胸挂" }, { "backpack", "背包" }, { "pockets", "口袋" }, { "safe", "安全箱" }, { "warehouse", "回库" } }) do
        itemActions:AddChild(Button("loadoutMove_" .. info[1], info[2], function() LoadoutUI.MoveSelected(info[1]) end,
            { width = 55, height = 26, fontSize = 8 }))
    end
    dragGhost_ = UI.Panel { id = "loadoutDragGhost", position = "absolute", left = 0, top = 0, width = 72, height = 72,
        zIndex = 200, pointerEvents = "none", visible = false, borderWidth = 1, borderColor = C.green,
        backgroundColor = { 32, 51, 54, 220 } }
    root_ = UI.Panel { id = "loadoutScreen", position = "absolute", top = 0, left = 0, right = 0, bottom = 0,
        visible = false, zIndex = 90, pointerEvents = "auto", backgroundGradient = {
            direction = "to-bottom", from = { 12, 20, 26, 255 }, to = { 39, 61, 72, 255 } }, children = {
            UI.SafeAreaView { id = "loadoutSafeArea", width = "100%", height = "100%", padding = 16, gap = 10, children = {
                UI.Panel { id = "loadoutHeader", height = 50, flexDirection = "row", alignItems = "center", gap = 12, children = {
                    Button("loadoutBack", "‹ 返回", function() LoadoutUI.Back() end, { width = 75 }),
                    Text(nil, "行动整备", 20, C.white, { fontWeight = "bold", letterSpacing = 2 }), UI.Spacer(),
                    Button("loadoutSafeCases", "领取安全箱", function()
                        LoadoutUI.Hide(); onSafeCases_()
                    end, { width = 108, textColor = C.green }),
                    Button("loadoutTrade", "交易行 ⇄", function() LoadoutUI.OpenTrade() end, { width = 100, textColor = C.green }),
                    Text("loadoutBalance", "", 15, C.white, { fontWeight = "bold" }),
                } },
                body_,
                UI.Panel { id = "loadoutFooter", width = "100%", height = 80, gap = 5,
                    borderTopWidth = 1, borderTopColor = C.border, paddingTop = 6, children = {
                        UI.Panel { width = "100%", height = 30, flexDirection = "row", gap = 8, alignItems = "center", children = {
                            Text("loadoutSelected", "选择仓库物品进行装配", 9, C.muted, { flexGrow = 1, flexBasis = 0, maxLines = 1 }), itemActions,
                        } },
                        UI.Panel { width = "100%", height = 38, flexDirection = "row", alignItems = "center", gap = 8, children = {
                            UI.Panel { flexGrow = 1, flexBasis = 0, minWidth = 0, gap = 4, children = {
                                Text("loadoutReadiness", "", 10, C.amber, { width = "100%", maxLines = 1 }),
                                Text("loadoutStatus", "", 8, C.muted, { width = "100%", maxLines = 1 }),
                            } },
                            Button("loadoutContinue", "开始行动  →", function() LoadoutUI.Continue() end,
                                { width = 250, height = 38, fontSize = 11, textColor = { 8, 30, 26, 255 }, backgroundColor = C.green }),
                        } },
                    } },
            } },
            drag_, dragGhost_,
        } }
    CarryInteraction.GuardScroll(carryScroll_, function() return pointer_ ~= nil end)
    CarryInteraction.GuardScroll(warehouseScroll_, function() return pointer_ ~= nil end)
    UI.Input.On("PointerDown", function(event)
        if pointer_ and pointer_.pointerId == event.pointerId and not event:IsPrimaryAction() then
            event:StopPropagation()
        end
    end, 100)
    UI.Input.On("PointerMove", PointerMove, 100)
    UI.Input.On("PointerUp", PointerUp, 100)
    UI.Input.On("PointerCancel", function(event)
        if pointer_ and pointer_.pointerId == event.pointerId then CancelInteraction() end
    end, 100)
    print("[行动整备] 界面已创建，复用本地参考素材与交易账户")
    return root_
end

return LoadoutUI
