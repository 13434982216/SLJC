-- 藏宝阁界面：左「藏宝阁」右「仓库」并排，直接拖拽存入 / 取回，1000 万信用点激活。
-- 激活后右侧改为升级模块：显示总资产估值，可用信用点或激励视频逐级扩容。
local UI = require("urhox-libs/UI")
local Money = require("DeploymentConfig")
local Inventory = require("TradeInventory")
local TradeUI = require("TradeUI")
local TreasureVault = require("TreasureVault")
local Ad = require("SafeCaseAd")

local TreasureVaultUI = {}
---@type TreasureVault
local vault = Inventory.vault

local COLUMNS = TreasureVault.COLUMNS
local WAREHOUSE_COLUMNS = 12

local C = {
    bg = { 9, 16, 20, 255 }, surface = { 17, 29, 32, 255 },
    border = { 48, 68, 70, 255 }, white = { 232, 239, 235, 255 },
    muted = { 136, 158, 156, 255 }, dim = { 87, 113, 111, 255 },
    green = { 72, 225, 172, 255 }, gold = { 255, 216, 84, 255 }, red = { 255, 104, 100, 255 },
}

---@type Panel?
local root_ = nil
---@type Panel?
local vaultGrid_ = nil
---@type ScrollView?
local vaultScroll_ = nil
---@type Panel?
local warehouseGrid_ = nil
---@type ScrollView?
local warehouseScroll_ = nil
---@type Panel?
local warehouseColumn_ = nil
---@type Panel?
local detailBody_ = nil
---@type ScrollView?
local detailScroll_ = nil
---@type Button?
local activate_ = nil
---@type Label?
local statusLabel_ = nil
---@type Panel[]
local vaultCells_, warehouseCells_ = {}, {}
---@type table<string, Panel>
local vaultCards_, warehouseCards_ = {}, {}
---@type Panel?
local ghost_ = nil
local ghostArtId_, ghostArtRotated_ = "", nil
---@type number
local vaultCellSize_, warehouseCellSize_ = 44, 30
local warehouseRows_ = 12
local layoutKey_ = ""
local refreshPending_ = false
local suppressClick_ = false
local selectedId_, selectedWarehouseId_ = "", ""
local dragActive_ = false
---@type SafeCaseAdRequest?
local adRequest_ = nil

---@class VaultPointer
---@field source string
---@field id string
---@field card Panel
---@field pointerId number
---@field pointerType string
---@field x number
---@field y number
---@field lastX number
---@field lastY number
---@field grabFractionX number
---@field grabFractionY number
---@field rotated boolean
---@field previewRotated boolean?
---@field dragging boolean
---@type VaultPointer?
local pointer_ = nil
---@type table<string, number>
local listeners_ = {}
local ResetPointer
local RefreshDetail

local function Text(id, content, size, color, props)
    local p = props or {}
    p.id, p.text, p.fontSize = id, content, size
    p.fontColor = color or C.white
    p.fontWeight = p.fontWeight or "normal"
    return UI.Label(p)
end

local function Button(id, content, callback, props)
    local p = props or {}
    p.id, p.text = id, content
    p.onClick = function(_, event)
        if event and not event:IsPrimaryAction() then return end
        callback()
    end
    p.fontSize, p.fontWeight = p.fontSize or 11, "bold"
    p.height = p.height or 40
    p.borderRadius, p.borderWidth = 0, p.borderWidth or 1
    p.borderColor = p.borderColor or C.border
    p.backgroundColor = p.backgroundColor or { 22, 37, 39, 255 }
    p.hoverBackgroundColor = p.hoverBackgroundColor or { 38, 60, 58, 255 }
    p.pressedBackgroundColor = p.pressedBackgroundColor or { 12, 25, 27, 255 }
    p.disabledBackgroundColor, p.disabledTextColor = { 29, 40, 42, 255 }, C.dim
    p.textColor, p.boxShadow = p.textColor or C.white, false
    return UI.Button(p)
end

local function SetText(id, content, color)
    if not root_ then return end
    local label = root_:FindById(id) --[[@as Label?]]
    if label then
        label:SetText(content)
        if color then label:SetFontColor(color) end
    end
end

-- 大额信用点用「万 / 亿」，避免 1000 万显示成 10000k。
local function FormatCredits(value)
    value = tonumber(value) or 0
    local function trim(text) return (text:gsub("%.?0+$", "")) end
    if value >= 100000000 then return trim(string.format("%.2f", value / 100000000)) .. " 亿" end
    if value >= 10000 then return trim(string.format("%.2f", value / 10000)) .. " 万" end
    return Money.FormatMoney(value)
end

local function SetStatus(content, color)
    if statusLabel_ then
        statusLabel_:SetText(content)
        statusLabel_:SetFontColor(color or C.muted)
    end
end

local function DestroyChildren(widget)
    local copy = {}
    for i, child in ipairs(widget:GetChildren()) do copy[i] = child end
    for _, child in ipairs(copy) do child:Destroy() end
end

-- 拖拽期间不让滚动抢走手势。
local function StopScroll(scroll)
    if not scroll then return end
    scroll.state.isDragging = false
    scroll.state.velocityX, scroll.state.velocityY = 0, 0
    scroll:CancelSnap_()
end

-- 按下物品卡片后接管平移手势，否则 ScrollView 会取消指针、拖拽直接失效。
local function GuardScroll(scroll)
    local panStart = scroll.OnPanStart
    local panMove = scroll.OnPanMove
    scroll.OnPanStart = function(self, event)
        if pointer_ ~= nil then return false end
        return panStart(self, event)
    end
    scroll.OnPanMove = function(self, event)
        if pointer_ ~= nil then StopScroll(self); return end
        panMove(self, event)
    end
    scroll.OnWheel = function(self, dx, dy)
        if pointer_ ~= nil then return end
        UI.ScrollView.OnWheel(self, dx, dy)
    end
end

local function Contains(widget, x, y)
    if not widget then return false end
    local r = widget:GetAbsoluteLayoutForHitTest()
    return x >= r.x and x < r.x + r.w and y >= r.y and y < r.y + r.h
end

-- 网格可滚动，整块网格矩形会超出可视区，命中判定只认滚动视口。
local function VaultHover(x, y)
    return Contains(vaultScroll_, x, y)
end

local function WarehouseHover(x, y)
    return Contains(warehouseScroll_, x, y)
end

local function SetWarehouseHot(hot, source)
    if not warehouseColumn_ then return end
    warehouseColumn_:SetStyle({ borderColor = hot and C.green or C.border,
        backgroundColor = hot and { 22, 42, 36, 255 } or C.surface })
    SetText("vaultWarehouseHint", hot and "松手即可取回" or (source == "vault" and "拖到此处取回" or "拖入左侧藏宝阁"),
        hot and C.green or C.dim)
end

local function ShowGridPreview(grid, previewId, cell, position, width, height, valid)
    if not grid then return end
    local preview = grid:FindById(previewId)
    if not preview then
        preview = UI.Panel { id = previewId, position = "absolute", zIndex = 20,
            pointerEvents = "none", borderWidth = 2 }
        grid:AddChild(preview)
    end
    preview:SetStyle({ left = (position.column - 1) * cell, top = (position.row - 1) * cell,
        width = width * cell, height = height * cell,
        borderColor = valid and C.green or C.red,
        backgroundColor = valid and { 72, 225, 172, 50 } or { 255, 104, 100, 50 } })
    preview:Show()
end

function ShowVaultPreview(position, width, height, valid)
    ShowGridPreview(vaultGrid_, "vaultCarryPreview", vaultCellSize_, position, width, height, valid)
end

local function ShowWarehousePreview(position, width, height, valid)
    ShowGridPreview(warehouseGrid_, "vaultWarehouseCarryPreview", warehouseCellSize_, position, width, height, valid)
end

local function HidePreview()
    local vaultPreview = vaultGrid_ and vaultGrid_:FindById("vaultCarryPreview")
    if vaultPreview then vaultPreview:Hide() end
    local warehousePreview = warehouseGrid_ and warehouseGrid_:FindById("vaultWarehouseCarryPreview")
    if warehousePreview then warehousePreview:Hide() end
end

-- 格子只创建一次，尺寸变化时整体重建，避免残留旧尺寸的绝对定位。
local function LayoutCells(grid, cells, columns, rows, size, prefix)
    if #cells ~= columns * rows then
        for _, cell in ipairs(cells) do cell:Destroy() end
        local rebuilt = {}
        for row = 1, rows do
            for column = 1, columns do
                local cell = UI.Panel {
                    id = prefix .. row .. "_" .. column,
                    position = "absolute", left = (column - 1) * size, top = (row - 1) * size,
                    width = size, height = size, borderWidth = 1, borderColor = { 39, 55, 58, 255 },
                    backgroundColor = (row + column) % 2 == 0 and { 18, 28, 31, 255 } or { 15, 25, 28, 255 },
                    pointerEvents = "none",
                }
                rebuilt[#rebuilt + 1] = cell
                grid:AddChild(cell)
            end
        end
        for i = #cells, 1, -1 do cells[i] = nil end
        for i, cell in ipairs(rebuilt) do cells[i] = cell end
    else
        for index, cell in ipairs(cells) do
            local column = (index - 1) % columns + 1
            local row = math.floor((index - 1) / columns) + 1
            cell:SetStyle({ left = (column - 1) * size, top = (row - 1) * size, width = size, height = size })
        end
    end
    grid:SetStyle({ width = columns * size, minWidth = columns * size, height = rows * size, flexShrink = 0 })
end

local function RefreshVaultSelection()
    for id, card in pairs(vaultCards_) do
        local item = Inventory:GetItem(id)
        if item then
            card:SetStyle({ borderWidth = selectedId_ == id and 2 or 1,
                borderColor = selectedId_ == id and C.green or item.color })
        end
    end
    for id, card in pairs(warehouseCards_) do
        local item = Inventory:GetItem(id)
        if item then
            card:SetStyle({ borderWidth = selectedWarehouseId_ == id and 2 or 1,
                borderColor = selectedWarehouseId_ == id and C.gold or item.color })
        end
    end
end

-- 一张可拖拽的物品卡片；同类合并计数。
---@param source string "vault" | "warehouse"
local function MakeCard(source, item, position, count)
    local isVault = source == "vault"
    local cell = isVault and vaultCellSize_ or warehouseCellSize_
    local rotated = position.rotated == true
    local footprintW, footprintH = Inventory:GetWarehouseFootprint(item.id)
    local columns = rotated and footprintH or footprintW
    local rows = rotated and footprintW or footprintH
    local selected = isVault and selectedId_ == item.id or (not isVault and selectedWarehouseId_ == item.id)
    local prefix = isVault and "vaultItem_" or "vaultWarehouseItem_"
    local card = UI.Panel {
        id = prefix .. item.id, position = "absolute", zIndex = 2, overflow = "hidden",
        left = (position.column - 1) * cell + 2, top = (position.row - 1) * cell + 2,
        width = columns * cell - 4, height = rows * cell - 4,
        borderWidth = selected and 2 or 1,
        borderColor = selected and (isVault and C.green or C.gold) or item.color,
        backgroundGradient = TradeUI.ItemBackground(item),
        onClick = function(_, event)
            if event and not event:IsPrimaryAction() then return end
            if suppressClick_ or pointer_ then return end
            if isVault then
                selectedId_, selectedWarehouseId_ = item.id, ""
            else
                selectedWarehouseId_, selectedId_ = item.id, ""
            end
            RefreshVaultSelection()
            RefreshDetail()
        end,
    }
    card.props.onPointerDown = function(event)
        if not TreasureVaultUI.IsVisible() or pointer_ or not event:IsPrimaryAction() then return end
        local r = card:GetAbsoluteLayoutForHitTest()
        if r.w <= 0 or r.h <= 0 then return end
        -- 上一次拖拽留下的点击抑制只作用于那次松手，按下新的一次即可清除。
        suppressClick_ = false
        pointer_ = { source = source, id = item.id, card = card, pointerId = event.pointerId,
            pointerType = event.pointerType, x = event.x, y = event.y, lastX = event.x, lastY = event.y,
            grabFractionX = math.max(0, math.min(0.999999, (event.x - r.x + 2) / (r.w + 4))),
            grabFractionY = math.max(0, math.min(0.999999, (event.y - r.y + 2) / (r.h + 4))),
            rotated = rotated, dragging = false }
        if isVault then StopScroll(vaultScroll_) else StopScroll(warehouseScroll_) end
    end
    -- 自定义拖拽接管手势，屏蔽卡片上的默认平移。
    card.OnPanMove = function() end
    card.props.onPointerCancel = function(event)
        if pointer_ and pointer_.pointerId == event.pointerId then ResetPointer(true) end
    end
    card:AddChild(UI.Panel {
        id = prefix .. "Art_" .. item.id, position = "absolute", left = 5, top = 4, right = 5, bottom = 4,
        pointerEvents = "none", children = { TradeUI.ItemArt(item, "100%", true, rotated) },
    })
    card:AddChild(UI.Panel { position = "absolute", left = 0, top = 0, bottom = 0, width = 3,
        backgroundColor = item.color, pointerEvents = "none" })
    card:AddChild(Text(prefix .. "Name_" .. item.id, item.name, 9, C.white, {
        position = "absolute", top = 3, left = 8, right = 6, height = 14, maxLines = 1,
    }))
    card:AddChild(Text(nil, "×" .. count, 8, C.white, {
        position = "absolute", right = 4, bottom = 3, height = 12, paddingHorizontal = 4,
        backgroundColor = { 7, 15, 17, 230 }, fontWeight = "bold", verticalAlign = "middle",
    }))
    return card
end

local function RefreshVaultGrid()
    if not vaultGrid_ then return end
    -- 只重建卡片，格子复用；否则会留下已销毁的 cell 引用。
    for _, card in pairs(vaultCards_) do card:Destroy() end
    vaultCards_ = {}
    local locked = vaultGrid_:FindById("vaultLocked")
    if locked then locked:Destroy() end
    local rows = vault:GetRows()
    LayoutCells(vaultGrid_, vaultCells_, COLUMNS, rows, vaultCellSize_, "vaultCell_")
    local layout = vault:GetLayout()
    for _, item in ipairs(Inventory.Items) do
        local count = vault:GetCount(item.id)
        local position = layout[item.id]
        if count > 0 and position then
            local card = MakeCard("vault", item, position, count)
            vaultCards_[item.id] = card
            vaultGrid_:AddChild(card)
        end
    end
    if not vault:IsActivated() then
        vaultGrid_:AddChild(UI.Panel {
            id = "vaultLocked", position = "absolute", left = 0, top = 0,
            width = COLUMNS * vaultCellSize_, height = rows * vaultCellSize_, zIndex = 5,
            backgroundColor = { 5, 10, 12, 150 }, pointerEvents = "none",
            justifyContent = "center", alignItems = "center",
            children = { Text(nil, "激活藏宝阁后即可收藏珍品", 12, C.gold, { fontWeight = "bold" }) },
        })
    end
end

local function RefreshWarehouseGrid()
    if not warehouseGrid_ then return end
    for _, card in pairs(warehouseCards_) do card:Destroy() end
    warehouseCards_ = {}
    warehouseRows_ = Inventory:GetWarehouseRows()
    LayoutCells(warehouseGrid_, warehouseCells_, WAREHOUSE_COLUMNS, warehouseRows_, warehouseCellSize_, "vaultWarehouseCell_")
    local layout = Inventory:GetMaterialWarehouseLayout()
    for _, item in ipairs(Inventory.Items) do
        local count = Inventory:GetCount(item.id)
        local position = layout[item.id]
        if item.category == "material" and count > 0 and position then
            local card = MakeCard("warehouse", item, position, count)
            warehouseCards_[item.id] = card
            warehouseGrid_:AddChild(card)
        end
    end
end

-- 落点换算：抓取格按真实占格取整，旋转时交换宽高。
local function DropPosition(grid, cell, id, x, y, pointer, turn)
    local r = grid:GetAbsoluteLayoutForHitTest()
    local w, h = Inventory:GetWarehouseFootprint(id)
    local rotated = turn == true
    local width, height = rotated and h or w, rotated and w or h
    local grabX = math.min(width - 1, math.floor((pointer.grabFractionX or 0) * width))
    local grabY = math.min(height - 1, math.floor((pointer.grabFractionY or 0) * height))
    return { column = math.floor((x - r.x) / cell) + 1 - grabX,
        row = math.floor((y - r.y) / cell) + 1 - grabY, rotated = rotated }, width, height
end

---@param check fun(position: table, width: number, height: number): boolean
local function ResolveOnVault(id, x, y, pointer, check)
    local base = pointer.previewRotated
    if base == nil then base = pointer.rotated end
    local rows = vault:GetRows()
    local function Candidate(turn, snap)
        local position, width, height = DropPosition(vaultGrid_, vaultCellSize_, id, x, y, pointer, turn)
        if snap then
            position.column = math.max(1, math.min(position.column, COLUMNS - width + 1))
            position.row = math.max(1, math.min(position.row, rows - height + 1))
        end
        return position, width, height, check(position, width, height)
    end
    local position, width, height, valid = Candidate(base)
    if valid then return position, width, height, true end
    local fw, fh = Inventory:GetWarehouseFootprint(id)
    if fw ~= fh then
        local p2, w2, h2, ok2 = Candidate(not base)
        if ok2 then return p2, w2, h2, true end
    end
    local p3, w3, h3, ok3 = Candidate(base, true)
    if ok3 then return p3, w3, h3, true end
    if fw ~= fh then
        local p4, w4, h4, ok4 = Candidate(not base, true)
        if ok4 then return p4, w4, h4, true end
    end
    return position, width, height, false
end

---@param check fun(position: table, width: number, height: number): boolean
local function ResolveOnWarehouse(id, x, y, pointer, check)
    local base = pointer.previewRotated
    if base == nil then base = pointer.rotated end
    local function Candidate(turn, snap)
        local position, width, height = DropPosition(warehouseGrid_, warehouseCellSize_, id, x, y, pointer, turn)
        if snap then
            position.column = math.max(1, math.min(position.column, WAREHOUSE_COLUMNS - width + 1))
            position.row = math.max(1, math.min(position.row, warehouseRows_ - height + 1))
        end
        return position, width, height, check(position, width, height)
    end
    local position, width, height, valid = Candidate(base, false)
    if valid then return position, width, height, true end
    local fw, fh = Inventory:GetWarehouseFootprint(id)
    if fw ~= fh then
        local p2, w2, h2, ok2 = Candidate(not base, false)
        if ok2 then return p2, w2, h2, true end
    end
    local p3, w3, h3, ok3 = Candidate(base, true)
    if ok3 then return p3, w3, h3, true end
    if fw ~= fh then
        local p4, w4, h4, ok4 = Candidate(not base, true)
        if ok4 then return p4, w4, h4, true end
    end
    return position, width, height, false
end

local function VaultMoveCheck(id)
    return function(position)
        return vault:CanPlace(id, position.column, position.row, position.rotated)
    end
end

local function WarehouseMoveCheck(id)
    return function(position, width, height)
        local cols, rows = Inventory:GetMaterialWarehouseSize()
        if position.column < 1 or position.row < 1
            or position.column + width - 1 > cols or position.row + height - 1 > rows then
            return false
        end
        local ok = Inventory:CanPlaceMaterialWarehouseItem(id, position.column, position.row, position.rotated)
        return ok
    end
end

local function DepositCheck(id)
    return function(position, width, height)
        if not vault:IsActivated() then return false end
        if position.column < 1 or position.row < 1
            or position.column + width - 1 > COLUMNS or position.row + height - 1 > vault:GetRows() then
            return false
        end
        if vault:GetCount(id) > 0 then return true end
        return vault:FindPlacement(id, position.column, position.row, position.rotated)
    end
end

local function UpdateGhost(pointer)
    if not ghost_ or not root_ then return end
    local rotation = pointer.previewRotated
    if rotation == nil then rotation = pointer.rotated end
    local w, h = Inventory:GetWarehouseFootprint(pointer.id)
    local cell = pointer.source == "vault" and vaultCellSize_ or warehouseCellSize_
    local ghostWidth = (rotation and h or w) * cell
    local ghostHeight = (rotation and w or h) * cell
    if ghostArtId_ ~= pointer.id or ghostArtRotated_ ~= rotation then
        DestroyChildren(ghost_)
        local item = Inventory:GetItem(pointer.id)
        if item then
            ghost_:AddChild(TradeUI.ItemArt(item, "100%", true, rotation))
            ghost_:SetStyle({ backgroundGradient = TradeUI.ItemBackground(item) })
        end
        ghostArtId_, ghostArtRotated_ = pointer.id, rotation
    end
    local r = root_:GetAbsoluteLayoutForHitTest()
    ghost_:SetStyle({ left = pointer.lastX - r.x - ghostWidth * pointer.grabFractionX,
        top = pointer.lastY - r.y - ghostHeight * pointer.grabFractionY,
        width = ghostWidth, height = ghostHeight })
    ghost_:Show()
end

local function UpdateDrag()
    local pointer = pointer_
    if not pointer or not ghost_ then return end
    local x, y = pointer.lastX, pointer.lastY
    HidePreview()
    local overVault = VaultHover(x, y)
    local overWarehouse = WarehouseHover(x, y)
    local valid = false
    if pointer.source == "vault" then
        if overWarehouse then
            SetWarehouseHot(true, "vault")
            pointer.previewRotated = nil
        else
            SetWarehouseHot(false, "vault")
            if overVault then
                local position, width, height, ok = ResolveOnVault(pointer.id, x, y, pointer, VaultMoveCheck(pointer.id))
                pointer.previewRotated = position.rotated
                ShowVaultPreview(position, width, height, ok)
                valid = ok
            end
        end
    else
        SetWarehouseHot(false, "warehouse")
        if overVault then
            local position, width, height, ok = ResolveOnVault(pointer.id, x, y, pointer, DepositCheck(pointer.id))
            pointer.previewRotated = position.rotated
            ShowVaultPreview(position, width, height, ok)
            valid = ok
        elseif overWarehouse then
            -- 仓库内拖拽：直接在 12 列网格里重新摆放。
            local position, width, height, ok = ResolveOnWarehouse(pointer.id, x, y, pointer, WarehouseMoveCheck(pointer.id))
            pointer.previewRotated = position.rotated
            ShowWarehousePreview(position, width, height, ok)
            valid = ok
        end
    end
    UpdateGhost(pointer)
    if ghost_ then
        ghost_:SetStyle({ borderColor = valid and C.green or (overWarehouse and pointer.source == "vault" and C.green or C.red) })
    end
end

---@param event PointerEvent
local function PointerMove(event)
    local pointer = pointer_
    if not pointer or pointer.pointerId ~= event.pointerId then return end
    if not TreasureVaultUI.IsVisible() then ResetPointer(true); return end
    pointer.lastX, pointer.lastY = event.x / UI.GetScale(), event.y / UI.GetScale()
    if not pointer.dragging and math.abs(pointer.lastX - pointer.x) + math.abs(pointer.lastY - pointer.y) > 10 then
        pointer.dragging, suppressClick_ = true, true
        dragActive_ = true
        pointer.card:SetStyle({ opacity = 0.4 })
    end
    if pointer.dragging then UpdateDrag() end
end

---@param event PointerEvent
local function PointerUp(event)
    local pointer = pointer_
    if not pointer or pointer.pointerId ~= event.pointerId or not event:IsPrimaryAction() then return end
    if not TreasureVaultUI.IsVisible() then ResetPointer(true); return end
    if not pointer.dragging then ResetPointer(false); return end
    local x, y = event.x / UI.GetScale(), event.y / UI.GetScale()
    UI.Layout()
    local id, source = pointer.id, pointer.source
    local overVault = VaultHover(x, y)
    local overWarehouse = WarehouseHover(x, y)
    local ok, message = false, "已取消拖拽，物品保留原位"
    if source == "vault" then
        if overWarehouse then
            ok, message = vault:Withdraw(id)
        elseif overVault then
            local position, _, _, valid = ResolveOnVault(id, x, y, pointer, VaultMoveCheck(id))
            if valid then
                ok, message = vault:MoveItem(id, position.column, position.row, position.rotated)
            else
                message = "此处无法摆放：与藏品重叠或超出藏宝阁边界"
            end
        end
    elseif overVault then
        local position, _, _, valid = ResolveOnVault(id, x, y, pointer, DepositCheck(id))
        if valid then
            ok, message = vault:Deposit(id, position.column, position.row, position.rotated)
        elseif not vault:IsActivated() then
            message = "藏宝阁尚未激活，请先支付 1,000 万信用点"
        else
            message = "藏宝阁空间不足，无法存入"
        end
    elseif overWarehouse then
        local position, _, _, valid = ResolveOnWarehouse(id, x, y, pointer, WarehouseMoveCheck(id))
        if valid then
            ok, message = Inventory:MoveMaterialWarehouseItem(id, position.column, position.row, position.rotated)
        else
            message = "此处无法摆放：与仓库物资重叠或超出仓库边界"
        end
    end
    ResetPointer(true)
    SetStatus(message, ok and C.green or C.red)
    if ok then
        refreshPending_ = true
    elseif overWarehouse and source == "vault" then
        UI.Toast.Show(message or "仓库空间不足", { duration = 2.5, variant = "error" })
    end
end

ResetPointer = function(cancelPress)
    local pointer = pointer_
    pointer_ = nil
    dragActive_ = false
    if pointer then
        pointer.card.state.isDragging = false
        pointer.card:SetStyle({ opacity = 1 })
        if cancelPress then
            suppressClick_ = true
            UI.CancelPointer(pointer.pointerId, pointer.pointerType)
        end
    end
    if ghost_ then ghost_:Hide() end
    HidePreview()
    if warehouseColumn_ then warehouseColumn_:SetStyle({ borderColor = C.border, backgroundColor = C.surface }) end
    if cancelPress then refreshPending_ = true end
end

local function RefreshStats()
    local kinds, total, value = vault:GetKinds(), vault:GetTotal(), vault:GetValue()
    SetText("vaultStats", string.format("藏品 %d 种 · %d 件 · 估值 %s 信用点", kinds, total, FormatCredits(value)))
    SetText("vaultBalance", FormatCredits(Inventory:GetBalance()))
    SetText("vaultCapacity", vault:IsActivated()
        and string.format("Lv.%d · %d × %d 独立仓储", vault:GetLevel(), COLUMNS, vault:GetRows())
        or "独立仓储 · 未激活")
    SetText("vaultSizeLabel", string.format("%d × %d", COLUMNS, vault:GetRows()))
    SetText("vaultUsage", string.format("已收藏 %d 件", total), C.green)
    local warehouseCount = 0
    for _, card in pairs(warehouseCards_) do
        if card then warehouseCount = warehouseCount + 1 end
    end
    SetText("vaultWarehouseCount", string.format("%d 种物资", warehouseCount))
    -- 未激活时整条工具栏收起（按钮不可用），把高度让给两个网格。
    local toolbar = root_ and root_:FindById("vaultToolbar") --[[@as Panel?]]
    if toolbar then toolbar:SetVisible(vault:IsActivated()) end
    RefreshVaultSelection()
end

---@param parent Panel
local function AddRow(parent, label, value, valueColor)
    -- 详情栏较窄，标签与数值上下排列，避免左右挤压或文字截断。
    parent:AddChild(UI.Panel { width = "100%", gap = 1, children = {
        Text(nil, label, 9, C.muted, { width = "100%" }),
        Text(nil, value, 11, valueColor or C.white, { width = "100%", whiteSpace = "normal" }) } })
end

-- 右侧详情：未激活显示激活卡；已激活显示选中藏品 / 仓库物资与存取按钮。
RefreshDetail = function()
    if not detailBody_ then return end
    DestroyChildren(detailBody_)
    activate_ = nil
    local opened = UI.Panel { width = "100%", gap = 10 }
    if not vault:IsActivated() then
        opened:AddChild(Text(nil, "尚未激活", 20, C.white, { fontWeight = "bold", letterSpacing = 2 }))
        opened:AddChild(Text(nil, "TREASURE VAULT / 独立仓储", 8, C.dim, { letterSpacing = 1 }))
        opened:AddChild(UI.Panel { width = "100%", height = 1, backgroundColor = C.border })
        opened:AddChild(Text(nil, string.format(
            "一次性支付 %s 信用点，永久解锁 %d × %d 的独立仓储。\n\n"
                .. "· 持有量与摆格完全独立，不占用常规仓库容量\n"
                .. "· 一键出售、整理仓库不会触及此处藏品\n"
                .. "· 行动失败、撤离丢包只影响随身物资\n"
                .. "· 激活后把仓库物资直接拖进来即可",
            FormatCredits(TreasureVault.COST), COLUMNS, vault:GetRows()), 10, C.muted,
            { width = "100%", whiteSpace = "normal" }))
        opened:AddChild(UI.Panel { width = "100%", height = 1, backgroundColor = C.border })
        AddRow(opened, "当前可用余额", FormatCredits(Inventory:GetBalance()))
        activate_ = Button("vaultActivate", "支付 1,000 万激活 →", function()
            local ok, message = vault:Activate()
            SetStatus(message, ok and C.green or C.red)
            if ok then
                UI.Toast.Show(message, { duration = 3, variant = "info" })
                refreshPending_ = true
            else
                UI.Toast.Show(message, { duration = 2.5, variant = "error" })
            end
        end, { width = "100%", height = 44, fontSize = 10, backgroundColor = C.gold,
            textColor = { 38, 28, 5, 255 }, borderWidth = 0 })
        activate_:SetDisabled(Inventory:GetBalance() < TreasureVault.COST)
        opened:AddChild(activate_)
        opened:AddChild(Text(nil, Inventory:GetBalance() < TreasureVault.COST
            and "余额不足：先通过交易行或撤离收益积攒信用点" or "激活后即可开始收藏", 9, C.dim,
            { width = "100%", whiteSpace = "normal" }))
        detailBody_:AddChild(opened)
        return
    end

    local vaultItem = Inventory:GetItem(selectedId_)
    if vaultItem and vault:GetCount(vaultItem.id) < 1 then vaultItem = nil; selectedId_ = "" end
    local warehouseItem = Inventory:GetItem(selectedWarehouseId_)
    if warehouseItem and (warehouseItem.category ~= "material" or Inventory:GetWarehouseCount(warehouseItem.id) < 1) then
        warehouseItem = nil
        selectedWarehouseId_ = ""
    end
    if vaultItem then
        opened:AddChild(Text(nil, vaultItem.name, 17, C.white, { fontWeight = "bold" }))
        opened:AddChild(UI.Panel { flexDirection = "row", gap = 8, alignItems = "center", children = {
            Text(nil, vaultItem.rarity, 9, vaultItem.color), Text(nil, "·", 9, C.dim),
            Text(nil, "藏宝阁持有 ×" .. vault:GetCount(vaultItem.id), 9, C.green) } })
        opened:AddChild(UI.Panel { width = "100%", height = 1, backgroundColor = C.border })
        AddRow(opened, "目录单价", FormatCredits(vaultItem.price) .. " 信用点", C.gold)
        AddRow(opened, "此处估值", FormatCredits(vaultItem.price * vault:GetCount(vaultItem.id)) .. " 信用点", C.gold)
        if vaultItem.description and vaultItem.description ~= "" then
            opened:AddChild(Text(nil, vaultItem.description, 9, C.dim, { width = "100%", whiteSpace = "normal" }))
        end
        opened:AddChild(Button("vaultWithdraw", "取出 1 件到仓库  ←", function()
            local ok, message = vault:Withdraw(selectedId_)
            SetStatus(message, ok and C.green or C.red)
            if not ok then UI.Toast.Show(message, { duration = 2.5, variant = "error" }) end
            refreshPending_ = true
        end, { width = "100%", height = 42, fontSize = 11, borderColor = C.green, textColor = C.green }))
        opened:AddChild(Text(nil, "也可以直接把藏品拖到仓库取回", 9, C.dim, { width = "100%", whiteSpace = "normal" }))
    elseif warehouseItem then
        opened:AddChild(Text(nil, warehouseItem.name, 17, C.white, { fontWeight = "bold" }))
        opened:AddChild(UI.Panel { flexDirection = "row", gap = 8, alignItems = "center", children = {
            Text(nil, warehouseItem.rarity, 9, warehouseItem.color), Text(nil, "·", 9, C.dim),
            Text(nil, "仓库持有 ×" .. Inventory:GetWarehouseCount(warehouseItem.id), 9, C.muted) } })
        opened:AddChild(UI.Panel { width = "100%", height = 1, backgroundColor = C.border })
        AddRow(opened, "目录单价", FormatCredits(warehouseItem.price) .. " 信用点", C.gold)
        opened:AddChild(Button("vaultDepositSelected", "存入藏宝阁  →", function()
            local ok, message = vault:Deposit(selectedWarehouseId_)
            SetStatus(message, ok and C.green or C.red)
            if not ok then UI.Toast.Show(message, { duration = 2.5, variant = "error" }) end
            refreshPending_ = true
        end, { width = "100%", height = 42, fontSize = 11, borderColor = C.gold, textColor = C.gold }))
        opened:AddChild(Text(nil, "也可以直接把仓库卡片拖进左侧藏宝阁", 9, C.dim, { width = "100%", whiteSpace = "normal" }))
    end

    -- 已激活：右侧固定为升级模块，显示藏宝阁资产总估值与扩容入口。
    opened:AddChild(UI.Panel { width = "100%", height = 1, backgroundColor = C.border })
    opened:AddChild(UI.Panel { flexDirection = "row", alignItems = "center", children = {
        Text(nil, "藏宝阁升级", 15, C.white, { fontWeight = "bold" }),
        UI.Spacer(),
        Text(nil, "Lv." .. vault:GetLevel(), 12, C.gold, { fontWeight = "bold" }),
    } })
    local rows = vault:GetRows()
    AddRow(opened, "当前容量", string.format("%d × %d · %d 格", COLUMNS, rows, COLUMNS * rows))
    AddRow(opened, "总资产估值", FormatCredits(vault:GetValue()) .. " 信用点", C.gold)
    AddRow(opened, "藏品数量", string.format("%d 种 · %d 件", vault:GetKinds(), vault:GetTotal()), C.green)
    local cost, nextRows = vault:GetUpgradeCost()
    if cost then
        opened:AddChild(UI.Panel { width = "100%", height = 1, backgroundColor = C.border })
        AddRow(opened, "下一等级", string.format("Lv.%d · %d × %d · %d 格",
            vault:GetLevel() + 1, COLUMNS, nextRows or rows, COLUMNS * (nextRows or rows)))
        AddRow(opened, "升级费用", FormatCredits(cost) .. " 信用点", C.gold)
        local busy = adRequest_ ~= nil
        local upgradeButton = Button("vaultUpgrade", "支付 " .. FormatCredits(cost) .. " 升级 →", function()
            local ok, message = vault:Upgrade(false)
            SetStatus(message, ok and C.green or C.red)
            if ok then
                UI.Toast.Show(message, { duration = 3, variant = "success" })
            else
                UI.Toast.Show(message, { duration = 2.5, variant = "error" })
            end
            refreshPending_ = true
        end, { width = "100%", height = 42, fontSize = 11, borderColor = C.gold, textColor = C.gold })
        upgradeButton:SetDisabled(busy or Inventory:GetBalance() < cost)
        opened:AddChild(upgradeButton)
        local adButton = Button("vaultUpgradeAd", busy and "广告播放中…" or "看广告免费升级", function()
            if adRequest_ or not TreasureVaultUI.IsVisible() then return end
            local request
            request = Ad.Show(function(result)
                if adRequest_ == request then adRequest_ = nil end
                if not (result and result.success == true) then
                    UI.Toast.Show(Ad.Describe(result), { duration = 2.5, variant = "error" })
                    refreshPending_ = true
                    return
                end
                local ok, message = vault:Upgrade(true)
                SetStatus(message, ok and C.green or C.red)
                if ok then
                    UI.Toast.Show(message, { duration = 3, variant = "success" })
                else
                    UI.Toast.Show(message, { duration = 2.5, variant = "error" })
                end
                refreshPending_ = true
            end)
            adRequest_ = request
            if request:IsCompleted() then adRequest_ = nil end
            refreshPending_ = true
        end, { width = "100%", height = 40, fontSize = 10, borderColor = C.green, textColor = C.green })
        adButton:SetDisabled(busy)
        opened:AddChild(adButton)
        opened:AddChild(Text(nil, Inventory:GetBalance() < cost
            and "余额不足：出售物资或撤离收益可积攒信用点"
            or ("可用余额 " .. FormatCredits(Inventory:GetBalance()) .. " 信用点"), 9, C.dim,
            { width = "100%", whiteSpace = "normal" }))
    else
        opened:AddChild(UI.Panel { width = "100%", height = 1, backgroundColor = C.border })
        opened:AddChild(Text(nil, "已达到最高等级", 12, C.gold, { fontWeight = "bold" }))
        opened:AddChild(Text(nil, "容量已扩到最大，继续安心收藏吧。", 9, C.dim,
            { width = "100%", whiteSpace = "normal" }))
    end
    detailBody_:AddChild(opened)
end

local function RefreshAll()
    RefreshVaultGrid()
    RefreshWarehouseGrid()
    RefreshStats()
    RefreshDetail()
end

function TreasureVaultUI.Build(onBack)
    for event, id in pairs(listeners_) do UI.Input.Off(event, id) end
    listeners_ = {}
    ResetPointer(false)
    selectedId_, selectedWarehouseId_ = "", ""
    vaultGrid_ = UI.Panel { id = "vaultGrid", position = "relative", flexShrink = 0, alignSelf = "center" }
    -- 藏宝阁面板比 8 列网格宽时把网格居中（alignSelf），避免右侧留一大块空白。
    vaultScroll_ = UI.ScrollView { id = "vaultGridScroll", width = "100%", flexGrow = 1, flexBasis = 0,
        minHeight = 0, scrollY = true, scrollX = false, bounces = false, paddingRight = 4,
        children = { vaultGrid_ } }
    warehouseGrid_ = UI.Panel { id = "vaultWarehouseGrid", position = "relative", flexShrink = 0 }
    -- 仓库模块收窄后 12 列放不下，保留格子尺寸，改为横向滚动。
    warehouseScroll_ = UI.ScrollView { id = "vaultWarehouseScroll", width = "100%", flexGrow = 1, flexBasis = 0,
        minHeight = 0, scrollY = true, scrollX = true, bounces = false, paddingRight = 4, paddingBottom = 6,
        children = { warehouseGrid_ } }
    GuardScroll(vaultScroll_)
    GuardScroll(warehouseScroll_)
    detailBody_ = UI.Panel { width = "100%", gap = 10 }
    detailScroll_ = UI.ScrollView { id = "vaultDetailScroll", width = "100%", height = "100%",
        scrollY = true, scrollX = false, bounces = false, paddingRight = 4, children = { detailBody_ } }
    warehouseColumn_ = UI.Panel {
        id = "vaultWarehouseColumn", width = 0, flexShrink = 0,
        height = "100%", padding = 8, gap = 8,
        backgroundColor = C.surface, borderWidth = 1, borderColor = C.border, children = {
            UI.Panel { height = 22, flexDirection = "row", alignItems = "center", gap = 8, children = {
                Text(nil, "仓库", 12, C.white, { fontWeight = "bold" }),
                Text("vaultWarehouseCount", "", 9, C.muted),
                UI.Spacer(),
                Text("vaultWarehouseHint", "拖入左侧藏宝阁", 9, C.dim),
            } },
            warehouseScroll_,
        },
    }
    statusLabel_ = Text("vaultStatus", "独立仓储：与常规仓库互不影响", 9, C.muted, {
        width = "100%", height = 26, maxLines = 1, verticalAlign = "middle",
        borderTopWidth = 1, borderTopColor = C.border })
    ghost_ = UI.Panel { id = "vaultGhost", position = "absolute", left = 0, top = 0, width = 48, height = 48,
        zIndex = 140, pointerEvents = "none", visible = false, borderWidth = 2, borderColor = C.green,
        opacity = 0.9, overflow = "hidden" }
    root_ = UI.Panel { id = "vaultScreen", position = "absolute", top = 0, left = 0, right = 0, bottom = 0,
        backgroundColor = C.bg, visible = false, zIndex = 85, pointerEvents = "auto", children = {
            UI.SafeAreaView { width = "100%", height = "100%", paddingLeft = 10, paddingRight = 10,
                paddingTop = 16, paddingBottom = 10, gap = 14, children = {
                    UI.Panel { id = "vaultHeader", height = 64, flexDirection = "row", gap = 16, alignItems = "center", children = {
                        Button("vaultBack", "‹ 返回", function() TreasureVaultUI.Hide(); if onBack then onBack() end end,
                            { width = 84, height = 36 }),
                        UI.Panel { width = 3, height = 32, backgroundColor = C.gold },
                        UI.Panel { gap = 3, children = {
                            Text("vaultTitle", "藏宝阁", 24, C.white, { fontWeight = "bold", letterSpacing = 3 }),
                            Text(nil, "TREASURE VAULT / 独立仓储", 8, C.dim, { letterSpacing = 1 }) } },
                        UI.Spacer(),
                        Text("vaultCapacity", "独立仓储 · 未激活", 9, C.gold, { height = 34, verticalAlign = "middle" }),
                        Text("vaultUsage", "", 9, C.green, { height = 34, verticalAlign = "middle" }),
                        Text("vaultStats", "", 9, C.muted, { height = 34, verticalAlign = "middle" }),
                        UI.Panel { gap = 4, alignItems = "flex-end", children = {
                            Text(nil, "信用点 · 可用余额", 9, C.muted),
                            Text("vaultBalance", "", 18, C.white, { fontWeight = "bold" }) } },
                    } },
                    UI.Panel { id = "vaultToolbar", height = 40, flexDirection = "row", gap = 10, alignItems = "center", children = {
                        Button("vaultSort", "整理藏品", function()
                            local ok, message = vault:Sort()
                            SetStatus(message, ok and C.green or C.red)
                            if ok then refreshPending_ = true end
                        end, { width = 96, height = 38, textColor = C.green }),
                        Button("vaultDepositValuables", "一键收藏红色物资", function()
                            local ok, message = vault:DepositValuables()
                            SetStatus(message, ok and C.green or C.red)
                            if ok then refreshPending_ = true end
                        end, { width = 168, height = 38, textColor = C.gold }),
                    } },
                    UI.Panel { id = "vaultContent", width = "100%", flexGrow = 1, flexBasis = 0, minHeight = 0,
                        flexDirection = "row", gap = 12, children = {
                            UI.Panel { id = "vaultColumn", width = 380, flexShrink = 0, height = "100%",
                                gap = 8, padding = 8, backgroundColor = C.surface,
                                borderWidth = 1, borderColor = C.border, children = {
                                UI.Panel { height = 22, flexDirection = "row", alignItems = "center", gap = 8, children = {
                                    Text(nil, "藏宝阁", 12, C.white, { fontWeight = "bold" }),
                                    Text("vaultSizeLabel", string.format("%d × %d", COLUMNS, vault:GetRows()), 9, C.dim),
                                } },
                                vaultScroll_,
                            } },
                            warehouseColumn_,
                            UI.Panel { id = "vaultDetailColumn", width = 160, height = "100%", padding = 10,
                                backgroundColor = C.surface, borderWidth = 1, borderColor = C.border,
                                children = { detailScroll_ } },
                        } },
                    statusLabel_,
                } },
            ghost_,
        } }
    listeners_.PointerMove = UI.Input.On("PointerMove", PointerMove, 120)
    listeners_.PointerUp = UI.Input.On("PointerUp", PointerUp, 120)
    listeners_.PointerCancel = UI.Input.On("PointerCancel", function(event)
        if pointer_ and pointer_.pointerId == event.pointerId then ResetPointer(true) end
    end, 120)
    TreasureVaultUI.UpdateLayout(true)
    TreasureVaultUI.Refresh()
    print("[藏宝阁] 界面已创建：藏宝阁与仓库并排，支持直接拖拽存取")
    return root_
end

function TreasureVaultUI.Refresh()
    RefreshAll()
    SetText("vaultWarehouseHint", dragActive_ and "松手即可取回" or "拖入左侧藏宝阁", C.dim)
end

function TreasureVaultUI.Show()
    if not root_ then return end
    selectedId_, selectedWarehouseId_ = "", ""
    root_:Show()
    TreasureVaultUI.UpdateLayout(true)
    TreasureVaultUI.Refresh()
    SetStatus(vault:IsActivated() and "直接拖拽仓库物资到左侧藏宝阁即可收藏" or "支付 1,000 万信用点即可永久激活", C.muted)
end

function TreasureVaultUI.Hide()
    ResetPointer(false)
    if root_ then root_:Hide() end
end

function TreasureVaultUI.IsVisible()
    return root_ ~= nil and root_:IsVisible()
end

-- 三列横排：藏宝阁 + 仓库 + 详情。格子尺寸沿用同一套放大公式（上限 72），
-- 不随布局调整变化；宽度只重新分配：仓库模块收窄、详情栏加宽、藏宝阁拿剩余宽度。
local VAULT_CHROME = 24
local WAREHOUSE_CHROME = 24
local BASE_DETAIL = 160 -- 旧版详情栏宽度，只用于保持格子尺寸与旧版一致
local MIN_DETAIL, MAX_DETAIL = 240, 340
local MIN_WAREHOUSE = 360
local MAX_CELL = 72

local function ComputeSizes()
    local w = UI.GetViewportSize()
    local content = w - 44
    -- 格子尺寸公式与旧版完全一致，仓库 / 藏宝阁格子大小不变。
    local fitCell = math.floor((w - 44 - BASE_DETAIL - VAULT_CHROME - WAREHOUSE_CHROME)
        / (COLUMNS + WAREHOUSE_COLUMNS))
    local cell = math.max(20, math.min(MAX_CELL, fitCell))
    -- 详情栏优先给足可读宽度，差额从仓库模块宽度里让出来。
    local detailWidth = math.max(MIN_DETAIL, math.min(MAX_DETAIL, math.floor(content * 0.2)))
    local modules = content - detailWidth
    local vaultMin = COLUMNS * cell + VAULT_CHROME
    local warehouseFull = WAREHOUSE_COLUMNS * cell + WAREHOUSE_CHROME
    local warehouseMin = math.min(warehouseFull, MIN_WAREHOUSE)
    if modules < vaultMin + warehouseMin then
        -- 窄屏退回旧行为：两列网格优先，详情栏压到最小宽度。
        detailWidth = math.max(BASE_DETAIL, content - vaultMin - warehouseMin)
        modules = content - detailWidth
    end
    local vaultWidth = math.max(vaultMin, math.floor(modules * 0.5))
    local warehouseWidth = modules - vaultWidth
    if warehouseWidth > warehouseFull then
        warehouseWidth = warehouseFull
        vaultWidth = modules - warehouseWidth
    elseif warehouseWidth < warehouseMin then
        warehouseWidth = warehouseMin
        vaultWidth = modules - warehouseWidth
    end
    return cell, detailWidth, vaultWidth, warehouseWidth
end

function TreasureVaultUI.UpdateLayout(force)
    if not root_ then return end
    local w, h = UI.GetViewportSize()
    -- 激活状态会改变工具栏占位，必须一起纳入布局键。
    -- Web 端视口可能是小数，不能用 %d（整数格式化会直接报错）。
    local key = tostring(math.floor(w)) .. "x" .. tostring(math.floor(h))
        .. (vault:IsActivated() and "a" or "n")
    if not force and key == layoutKey_ then return end
    layoutKey_ = key
    local cell, detailWidth, vaultPanelWidth, warehousePanelWidth = ComputeSizes()
    if cell ~= vaultCellSize_ or cell ~= warehouseCellSize_ then
        vaultCellSize_, warehouseCellSize_ = cell, cell
        refreshPending_ = true
    end
    local vaultColumn = root_:FindById("vaultColumn") --[[@as Panel?]]
    if vaultColumn then vaultColumn:SetWidth(vaultPanelWidth) end
    local warehouseCol = root_:FindById("vaultWarehouseColumn") --[[@as Panel?]]
    if warehouseCol then warehouseCol:SetWidth(warehousePanelWidth) end
    local detailColumn = root_:FindById("vaultDetailColumn") --[[@as Panel?]]
    if detailColumn then detailColumn:SetWidth(detailWidth) end
    if vaultScroll_ then vaultScroll_:UpdateContentSize() end
    if warehouseScroll_ then warehouseScroll_:UpdateContentSize() end
    UI.Layout()
end

function TreasureVaultUI.Update(dt)
    -- 页面关闭时也要继续驱动广告超时，不能把请求锁永远留着。
    if adRequest_ then adRequest_:Update(dt or 0) end
    if not root_ or not root_:IsVisible() then return end
    TreasureVaultUI.UpdateLayout(false)
    -- 操作后延后一帧刷新，避免在按钮自己的点击回调里销毁按钮树。
    if refreshPending_ and not pointer_ then
        refreshPending_ = false
        TreasureVaultUI.Refresh()
    end
end

return TreasureVaultUI
