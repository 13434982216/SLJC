-- 整备与搜刮共用落点换算：按袋内真实单格计算，不把袋间缝隙视为连续网格。
local UI = require("urhox-libs/UI")
local Inventory = require("TradeInventory")
local TradeUI = require("TradeUI")
local Interaction = {}

function Interaction.Configure(bag, category, compartment, pocket, size)
    bag.props.dropCategory, bag.props.dropCompartment = category, compartment
    bag.props.dropPocket, bag.props.dropCellSize = pocket, size
end

function Interaction.Position(bag, id, x, y, pointer)
    local pocket, size = bag.props.dropPocket, bag.props.dropCellSize
    if not pocket then return nil end
    local w, h = Inventory:GetMaterialFootprint(id)
    local rotated = pointer and pointer.rotated
    if rotated == nil then rotated = w > pocket.width and h <= pocket.width and w <= pocket.height end
    local width, height = rotated and h or w, rotated and w or h
    local grabColumn = pointer and math.min(width - 1, pointer.grabFractionX
        and math.floor(pointer.grabFractionX * width) or pointer.grabColumn or 0) or 0
    local grabRow = pointer and math.min(height - 1, pointer.grabFractionY
        and math.floor(pointer.grabFractionY * height) or pointer.grabRow or 0) or 0
    local r = bag:GetAbsoluteLayoutForHitTest()
    return { compartment = bag.props.dropCompartment,
        column = pocket.column + math.floor((x - r.x) / size) - grabColumn,
        row = pocket.row + math.floor((y - r.y) / size) - grabRow, rotated = rotated }, width, height
end

-- 落点优先保持当前方向，空间不足时尝试另一方向；同袋内吸附边缘，不跨袋找空位。
-- [XX] 可横放、[X/X] 可竖放：两种方向都须通过真实占用/边界检测，不能只比较袋子宽高。
function Interaction.Resolve(bag, id, x, y, pointer, canPlace)
    local w, h = Inventory:GetMaterialFootprint(id)
    local rotated = pointer and pointer.previewRotated
    if rotated == nil then rotated = pointer and pointer.rotated or false end
    local function Candidate(turn, snap)
        local position, width, height = Interaction.Position(bag, id, x, y, {
            rotated = turn,
            grabFractionX = pointer and pointer.grabFractionX,
            grabFractionY = pointer and pointer.grabFractionY,
            grabColumn = pointer and pointer.grabColumn,
            grabRow = pointer and pointer.grabRow,
        })
        if not position then return nil, width, height, false end
        local pocket = bag.props.dropPocket
        if snap and width <= pocket.width and height <= pocket.height then
            position.column = math.max(pocket.column, math.min(position.column, pocket.column + pocket.width - width))
            position.row = math.max(pocket.row, math.min(position.row, pocket.row + pocket.height - height))
        end
        local valid = canPlace(position)
        return position, width, height, valid
    end
    local position, width, height, valid = Candidate(rotated)
    if valid then return position, width, height, true end
    if w ~= h then
        local alternative, aw, ah, fits = Candidate(not rotated)
        if fits then return alternative, aw, ah, true end
    end
    local snapped, sw, sh, fits = Candidate(rotated, true)
    if fits then return snapped, sw, sh, true end
    if w ~= h then
        local alternative, aw, ah, alternateFits = Candidate(not rotated, true)
        if alternateFits then return alternative, aw, ah, true end
    end
    return position, width, height, false
end

function Interaction.UpdateGhost(ghost, id, x, y, rotated, cellSize, pointer)
    if not ghost then return end
    local item = Inventory:GetItem(id)
    if not item then return end
    local w, h = Inventory:GetMaterialFootprint(id)
    local width, height = rotated and h or w, rotated and w or h
    local size = math.min(cellSize or 48, 160 / math.max(width, height))
    if ghost.props.carryArtId ~= id or ghost.props.carryArtRotated ~= (rotated == true) then
        local children = {}
        for i, child in ipairs(ghost:GetChildren()) do children[i] = child end
        for _, child in ipairs(children) do child:Destroy() end
        ghost:AddChild(TradeUI.ItemArt(item, "100%", true, rotated))
        ghost.props.carryArtId, ghost.props.carryArtRotated = id, rotated == true
    end
    local grabX = pointer and pointer.grabFractionX or 0.2
    local grabY = pointer and pointer.grabFractionY or 0.2
    ghost:SetStyle({ left = x - width * size * grabX, top = y - height * size * grabY,
        width = width * size, height = height * size, backgroundGradient = TradeUI.ItemBackground(item) })
    ghost:Show()
end

function Interaction.Preview(bag, position, width, height, valid, prefix)
    local preview = bag:FindById(prefix .. "CarryPreview")
    if not preview then
        preview = UI.Panel { id = prefix .. "CarryPreview", position = "absolute", zIndex = 20,
            pointerEvents = "none", borderWidth = 2 }
        bag:AddChild(preview)
    end
    local pocket, size = bag.props.dropPocket, bag.props.dropCellSize
    preview:SetStyle({ left = (position.column - pocket.column) * size,
        top = (position.row - pocket.row) * size, width = width * size, height = height * size,
        borderColor = valid and { 72, 225, 172, 255 } or { 255, 104, 100, 255 },
        backgroundColor = valid and { 72, 225, 172, 55 } or { 255, 104, 100, 55 } })
    preview:Show()
end

function Interaction.HidePreviews(targets, prefix)
    for _, bag in ipairs(targets) do
        local preview = bag:FindById(prefix .. "CarryPreview")
        if preview then preview:Hide() end
    end
end

-- 自定义物资拖拽期间不让触摸平移抢走手势、移动目标格；空白区域仍可正常滚动。
function Interaction.GuardScroll(scroll, active)
    scroll.Update = function(self, dt)
        if active() then
            self.state.velocityX, self.state.velocityY = 0, 0
            self:CancelSnap_()
            self:UpdateContentSize()
            return
        end
        UI.ScrollView.Update(self, dt)
    end
    scroll.OnPanStart = function(self, event)
        if active() then return false end
        return UI.ScrollView.OnPanStart(self, event)
    end
    scroll.OnPanMove = function(self, event)
        if active() then self.state.isDragging = false; return end
        UI.ScrollView.OnPanMove(self, event)
    end
end

return Interaction
