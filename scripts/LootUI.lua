-- 场景容器搜刮：沿用 scaffold-2d 控件树，点位身份与真实携行库存独立。
local UI = require("urhox-libs/UI")
local Inventory = require("TradeInventory")
local Session = require("ActionSession")
local TradeUI = require("TradeUI")
local Money = require("DeploymentConfig")
local CarryInteraction = require("CarryInteraction")
local GameAudio = require("GameAudio")
local ItemTip = require("ItemTip")
local LootUI = {}
local C = {
    white = { 221, 230, 228, 255 }, muted = { 137, 156, 159, 255 },
    border = { 62, 78, 82, 255 }, green = { 72, 225, 172, 255 },
    red = { 245, 103, 99, 255 }, panel = { 17, 28, 34, 255 },
}
local NAMES = { backpack = "背包", rig = "胸挂", pockets = "口袋", safe = "玩家安全箱" }
---@type Panel?
local root_ = nil
---@type Panel?
local chestGrid_ = nil
---@type Panel?
local ghost_ = nil
---@type ScrollView?
local carryScroll_ = nil
---@type ScrollView?
local chestScroll_ = nil
---@type Panel?
local player_ = nil
---@type Panel?
local right_ = nil
---@type Panel[]
local targets_ = {}
---@type table<string, Panel>
local entryCards_ = {}
---@type table<string, Label>
local unknownLabels_ = {}
---@type table<string, Panel>
local searchIndicators_ = {}
---@type LootContainer?
local loot_ = nil
local chest_ = 1
local cell_ = 48
local width_, height_, revision_ = -1, -1, -1
local selectedToken_, selectedId_, selectedFrom_ = "", "", ""
---@type number?
local selectedIndex_ = nil
---@type number?
local selectedRevision_ = nil
---@type boolean?
local selectedRotated_ = nil
local searching_ = true
local inventoryMode_ = false
local feedback_, feedbackTime_ = "", 0
local suppressClick_ = false
local refreshPending_ = false
local searchRefreshPending_ = false
local onClose_ = function() end
---@class LootPointer
---@field pointerId number
---@field id string
---@field token string
---@field from string
---@field panel Panel
---@field x number
---@field y number
---@field dragging boolean
---@field sourceIndex number?
---@field sourceRevision number
---@field grabColumn number
---@field grabRow number
---@field rotated boolean?
---@field previewRotated boolean?
---@field grabFractionX number
---@field grabFractionY number
---@field lastX number?
---@field lastY number?
---@type LootPointer?
local pointer_ = nil

local function Text(id, text, size, color, props)
    local p = props or {}
    p.id, p.text, p.fontSize, p.fontColor = id, text, size, color or C.white
    return UI.Label(p)
end

local function Button(id, text, action, props)
    local p = props or {}
    p.id, p.text, p.fontSize = id, text, p.fontSize or 10
    p.height, p.borderWidth, p.borderColor = p.height or 34, 1, p.borderColor or C.border
    p.backgroundColor = p.backgroundColor or { 29, 45, 50, 255 }
    p.hoverBackgroundColor, p.pressedBackgroundColor = { 45, 68, 70, 255 }, { 17, 30, 34, 255 }
    p.textColor, p.boxShadow = p.textColor or C.white, false
    p.disabledBackgroundColor, p.disabledTextColor = { 30, 39, 43, 255 }, C.muted
    p.onClick = function(_, event)
        if event and not event:IsPrimaryAction() then return end
        action()
    end
    return UI.Button(p)
end

-- 手机入口：背包轮廓与文字均不拦截输入，整块按钮都是触摸区域。
function LootUI.InventoryButton(id, action)
    local button = Button(id, "", action, { width = 72, height = 76, borderRadius = 6,
        borderColor = C.green, padding = 0, alignItems = "center", justifyContent = "center", gap = 3 })
    button:AddChild(UI.Panel { width = 40, height = 42, pointerEvents = "none", children = {
        UI.Panel { position = "absolute", left = 14, top = 1, width = 12, height = 8,
            borderWidth = 2, borderColor = C.white, borderRadius = 3, pointerEvents = "none" },
        UI.Panel { position = "absolute", left = 2, top = 17, width = 5, height = 20,
            borderWidth = 2, borderColor = C.white, borderRadius = 2, pointerEvents = "none" },
        UI.Panel { position = "absolute", right = 2, top = 17, width = 5, height = 20,
            borderWidth = 2, borderColor = C.white, borderRadius = 2, pointerEvents = "none" },
        UI.Panel { position = "absolute", left = 6, top = 7, width = 28, height = 33,
            borderWidth = 2, borderColor = C.white, borderRadius = 6, pointerEvents = "none", children = {
                UI.Panel { position = "absolute", left = 5, top = 5, right = 5, height = 2,
                    backgroundColor = C.green, pointerEvents = "none" },
                UI.Panel { position = "absolute", left = 4, top = 16, right = 4, height = 11,
                    borderWidth = 2, borderColor = C.white, borderRadius = 3, pointerEvents = "none" },
            } },
    } })
    button:AddChild(Text(nil, "背包", 10, C.white, { height = 18, pointerEvents = "none" }))
    return button
end

local function Clear(panel)
    local children = {}
    for i, child in ipairs(panel:GetChildren()) do children[i] = child end
    for _, child in ipairs(children) do child:Destroy() end
end

local function SetText(id, text, color)
    local label = root_ and root_:FindById(id) --[[@as Label?]]
    if label then
        label:SetText(text)
        if color then label:SetFontColor(color) end
    end
end

local function Status(message, ok)
    if ok == false then
        feedback_, feedbackTime_ = message, 3
        SetText("lootSearchState", message, C.red)
    elseif ok == true then
        feedback_, feedbackTime_ = "", 0
    end
    print("[物资搜刮] " .. message)
end

local function ResetPointer()
    if pointer_ then pointer_.panel.state.isDragging = false end
    pointer_ = nil
    if ghost_ then ghost_:Hide() end
    CarryInteraction.HidePreviews(targets_, "loot")
    if chestGrid_ then
        CarryInteraction.HidePreviews({ chestGrid_ }, "loot")
        chestGrid_:SetStyle({ borderColor = C.border })
    end
    for _, target in ipairs(targets_) do target:SetStyle({ borderColor = C.border }) end
end

local function GetEntry(token)
    if not loot_ then return nil end
    for _, entry in ipairs(loot_.entries) do
        if entry.token == token then return entry end
    end
    return nil
end

local function Counts()
    local remaining, found, total = 0, 0, 0
    if loot_ then
        for _, entry in ipairs(loot_.entries) do
            total = total + 1
            if not entry.taken then remaining = remaining + 1 end
            if entry.found then found = found + 1 end
        end
    end
    return remaining, found, total
end

local function UpdateSelection()
    local entry = GetEntry(selectedToken_)
    if selectedFrom_ == "chest" and (not entry or entry.taken or not entry.found) then
        selectedToken_, selectedId_, selectedFrom_ = "", "", ""
    elseif selectedFrom_ ~= "" and selectedFrom_ ~= "chest"
        and ((Inventory.carry[selectedFrom_] or {})[selectedId_] or 0) < 1 then
        selectedId_, selectedFrom_ = "", ""
    end
    for token, card in pairs(entryCards_) do
        local source = GetEntry(token)
        local definition = source and source.found and Inventory:GetItem(source.id)
        card:SetStyle({ borderColor = token == selectedToken_ and C.green or definition and definition.color or C.border,
            borderWidth = token == selectedToken_ and 2 or 1 })
    end
end

function LootUI.Select(token)
    local entry = GetEntry(token)
    if not LootUI.IsVisible() or not entry or entry.taken then return end
    if not entry.found then Status("正在搜索，尚未确认此格物资", false); return end
    selectedToken_, selectedId_, selectedFrom_, selectedIndex_ = token, entry.id, "chest", nil
    selectedRotated_ = entry.width ~= Inventory:GetMaterialFootprint(entry.id)
    UpdateSelection()
end

function LootUI.MoveSelected(target, position)
    if not LootUI.IsVisible() or selectedId_ == "" then return false end
    if inventoryMode_ and (not NAMES[target] or not Inventory.carry[selectedFrom_]) then
        Status("行动背包仅支持随身容器之间整理，不能访问仓库", false)
        return false
    end
    local ok, message
    if selectedFrom_ == "chest" then
        ok, message = Session.TakeLoot(chest_, selectedToken_, target, position)
    elseif target == "chest" and not inventoryMode_ then
        ok, message = Session.PutLoot(chest_, selectedId_, selectedFrom_, selectedIndex_, position, selectedRevision_)
    elseif target == "chest" then
        ok, message = false, "随身背包界面不能访问场景物资容器"
    else
        ok, message = Inventory:MoveMaterial(selectedId_, selectedFrom_, target, position, selectedIndex_)
    end
    if ok then
        selectedToken_, selectedId_, selectedFrom_ = "", "", ""
        refreshPending_ = true
    end
    Status(message, ok)
    return ok
end

function LootUI.Take(token, target)
    LootUI.Select(token)
    if selectedToken_ ~= token then return false end
    -- 双击自动收纳先检查完整空位，不提交试错；指定容器的点击/拖拽不跨容器兜底。
    if target == nil then
        for _, category in ipairs({ "backpack", "rig", "pockets", "safe" }) do
            if Inventory:CanReceiveLoot(selectedId_, category) then
                return LootUI.MoveSelected(category)
            end
        end
        Status("随身容器空间不足：背包、胸挂、口袋和安全箱均没有可用的完整空位", false)
        return false
    end
    return LootUI.MoveSelected(target)
end

---@param id string
---@param from string
---@param token string?
---@param sourceIndex number?
---@param cellSize number?
local function MakeDraggable(card, id, from, token, sourceIndex, cellSize)
    local primaryTap = false
    local tapPointerId = -1
    local tapRevision = Inventory:GetRevision()
    card.props.onPointerDown = function(event)
        if from ~= "chest" and (refreshPending_ or tapRevision ~= Inventory:GetRevision()) then return end
        ItemTip.Hide()
        primaryTap = event:IsPrimaryAction() and not pointer_
        if not primaryTap then return end
        tapPointerId = event.pointerId
        local r = card:GetAbsoluteLayoutForHitTest()
        local placement = from == "chest" and GetEntry(token)
            or sourceIndex and (Inventory:GetPlacements(from) or {})[sourceIndex]
        local width = Inventory:GetMaterialFootprint(id)
        pointer_ = { pointerId = event.pointerId, id = id, token = token or "", from = from,
            panel = card, x = event.x, y = event.y, dragging = false, sourceIndex = sourceIndex,
            sourceRevision = Inventory:GetRevision(),
            rotated = placement and placement.width ~= width or nil,
            grabColumn = cellSize and math.floor((event.x - r.x) / cellSize) or 0,
            grabRow = cellSize and math.floor((event.y - r.y) / cellSize) or 0,
            grabFractionX = (event.x - r.x) / r.w, grabFractionY = (event.y - r.y) / r.h }
        if placement then pointer_.rotated = placement.width ~= width end
        if selectedToken_ == token and selectedFrom_ == from and from == "chest" then pointer_.rotated = selectedRotated_ end
        suppressClick_ = false
        -- 理包拖拽不打断搜索，循环音由 SyncSearchAudio 每帧按真实条件维持。
    end
    card.props.onClick = function(_, event)
        if from ~= "chest" and refreshPending_ then return end
        if event and not event:IsPrimaryAction() or suppressClick_ then return end
        if event then event:StopPropagation() end
        if from ~= "chest" and tapRevision ~= Inventory:GetRevision() then
            selectedToken_, selectedId_, selectedFrom_ = "", "", ""
            Status("库存已变化，请重新选择物资", false)
            return
        end
        if from == "chest" then LootUI.Select(token)
        else
            selectedToken_, selectedId_, selectedFrom_, selectedIndex_ = "", id, from, sourceIndex
            selectedRevision_ = tapRevision
            local p = sourceIndex and (Inventory:GetPlacements(from) or {})[sourceIndex]
            selectedRotated_ = p and p.width ~= Inventory:GetMaterialFootprint(id) or false
            UpdateSelection()
        end
    end
    card.props.onDoubleTap = function(event)
        if from == "chest" and primaryTap and event.pointerId == tapPointerId and not suppressClick_ then
            LootUI.Take(token)
        end
    end
    -- 手势标记由 UI 组件处理；跨滚动区的坐标和松手由统一指针监听器收尾。
    card.OnPanStart = function(self)
        if pointer_ and pointer_.panel == self then self.state.isDragging = true; return true end
        return false
    end
    card.OnPanMove = function() end
    card.OnPanEnd = function(self) self.state.isDragging = false end
    -- 详情挂在 onClick 上，必须在上面设置完卡片自身 onClick 之后再包一层，否则会被覆盖。
    local tip = Inventory:GetItem(id)
    if tip then ItemTip.Attach(card, tip) end
end

local function ItemCard(item, width, height, id, rotated)
    local color = item.color
    return UI.Panel { id = id, position = "absolute", width = width, height = height,
        zIndex = 2, overflow = "hidden", borderWidth = 1, borderColor = color,
        backgroundGradient = TradeUI.ItemBackground(item), children = {
                UI.Panel { position = "absolute", left = 6, top = height > cell_ + 1 and 20 or 4,
                    right = 6, bottom = height > cell_ + 1 and 18 or 4, pointerEvents = "none",
                    children = { TradeUI.ItemArt(item, "100%", true, rotated) } },
                UI.Panel { position = "absolute", left = 0, bottom = 0, right = 0, height = 3,
                    backgroundColor = color, pointerEvents = "none" },
                Text(nil, item.name, 8, C.white, { position = "absolute", left = 5, top = 4, right = 5,
                    maxLines = 1, visible = height > cell_ + 1 }),
                Text(nil, Money.FormatMoney(item.price), 8, C.white, { position = "absolute", right = 5,
                    bottom = 5, visible = height > cell_ + 1, backgroundColor = { 10, 19, 23, 195 }, paddingHorizontal = 3 }),
            } }
end

local function AddCells(panel, columns, rows, prefix)
    for row = 1, rows do
        for column = 1, columns do
            panel:AddChild(UI.Panel { id = prefix .. "_" .. row .. "_" .. column,
                position = "absolute", left = (column - 1) * cell_, top = (row - 1) * cell_,
                width = cell_, height = cell_, borderWidth = 1, borderColor = { 48, 63, 69, 255 },
                backgroundColor = (row + column) % 2 == 0 and { 24, 34, 41, 255 } or { 20, 30, 37, 255 },
                pointerEvents = "none" })
        end
    end
end

-- 独立分袋：[XX] [X/X]，大型物资 [XXX/XXX] 必须整体装入同一袋，不能跨过分袋缝隙。
-- 空格只接收所属容器的放置请求，容量、边界与重叠由 Inventory:GetPlacements 统一校验。
local function CarryGrid(category, available)
    local cols, rows = Inventory:GetContainerSize(category)
    local pockets = Inventory:GetCompartments(category)
    local gap = #pockets > 1 and TradeUI.CompartmentGap or 0
    local size = math.max(1, math.min(cell_, math.floor((available - math.max(0, cols - 1) * gap) / math.max(1, cols))))
    local grid = UI.Panel { id = "lootCarryGrid_" .. category, width = cols * size + math.max(0, cols - 1) * gap,
        height = rows * size + math.max(0, rows - 1) * gap, pointerEvents = "box-none" }
    local bags = {}
    for index, pocket in ipairs(pockets) do
        local bag = UI.Panel { id = "lootTarget_" .. category .. "_" .. index,
            position = "absolute", left = (pocket.column - 1) * (size + gap), top = (pocket.row - 1) * (size + gap),
            width = pocket.width * size, height = pocket.height * size, borderWidth = 1, borderColor = C.border }
        for row = 1, pocket.height do
            for column = 1, pocket.width do
                bag:AddChild(UI.Panel { id = "lootCarryCell_" .. category .. "_" .. index .. "_" .. row .. "_" .. column,
                    position = "absolute", left = (column - 1) * size, top = (row - 1) * size,
                    width = size, height = size, borderWidth = 1, borderColor = { 56, 72, 77, 255 },
                    backgroundColor = { 23, 34, 41, 255 }, pointerEvents = "none" })
            end
        end
        CarryInteraction.Configure(bag, category, index, pocket, size)
        bag.props.onPointerDown = function(event)
            if event:IsPrimaryAction() and not pointer_ then suppressClick_ = false end
        end
        bag.props.onClick = function(_, event)
            if refreshPending_ or suppressClick_ or pointer_ and pointer_.dragging then return end
            if event and not event:IsPrimaryAction() then return end
            if selectedId_ ~= "" and event then
                local source = selectedFrom_ == "chest" and GetEntry(selectedToken_)
                    or selectedIndex_ and (Inventory:GetPlacements(selectedFrom_) or {})[selectedIndex_]
                local width = Inventory:GetMaterialFootprint(selectedId_)
                local rotation = { rotated = selectedRotated_ }
                if rotation.rotated == nil and source then rotation.rotated = source.width ~= width end
                local position = CarryInteraction.Resolve(bag, selectedId_, event.x, event.y, rotation, function(candidate)
                    if selectedFrom_ == "chest" then return Inventory:CanReceiveLoot(selectedId_, category, candidate) end
                    return Inventory:CanMoveMaterial(selectedId_, selectedFrom_, category, candidate, selectedIndex_)
                end)
                LootUI.MoveSelected(category, position)
            end
        end
        bags[index] = bag
        targets_[#targets_ + 1] = bag
        grid:AddChild(bag)
    end
    for index, p in ipairs(Inventory:GetPlacements(category) or {}) do
        local item = Inventory:GetItem(p.id)
        local pocket = pockets[p.compartment]
        if item and pocket then
            local card = ItemCard(item, p.width * size - 2, p.height * size - 2, "lootCarryItem_" .. category .. "_" .. index,
                p.width ~= item.gridWidth)
            card:SetStyle({ left = (p.column - pocket.column) * size + 1, top = (p.row - pocket.row) * size + 1 })
            MakeDraggable(card, item.id, category, nil, index, size)
            bags[p.compartment]:AddChild(card)
        end
    end
    return grid
end

local function CarrySection(category, available)
    local equipment = Inventory:GetEquipped(category)
    local placements = Inventory:GetPlacements(category) or {}
    local used = 0
    for _, placement in ipairs(placements) do used = used + placement.width * placement.height end
    local capacity = Inventory:GetContainerCapacity(category)
    local header = UI.Panel { width = "100%", height = 26, flexDirection = "row", alignItems = "center",
        paddingHorizontal = 8, backgroundColor = { 42, 52, 57, 255 }, children = {
            Text(nil, NAMES[category], 10), UI.Spacer(),
            Text("lootCapacity_" .. category, used .. " / " .. capacity .. (category == "pockets" and " 独立单格" or " 格"), 9, C.muted),
        } }
    local section = UI.Panel { id = "lootSection_" .. category, width = "100%", gap = 8, marginBottom = 10,
        children = { header } }
    if capacity == 0 then
        section:AddChild(Text(nil, "未装备", 9, C.muted, { height = 30, paddingLeft = 8 }))
        return section
    end
    if equipment then
        local imageSize = math.min(72, available * 0.2)
        section:AddChild(UI.Panel { width = "100%", flexDirection = "row", gap = 12, alignItems = "flex-start", children = {
            UI.Panel { width = imageSize, gap = 6, pointerEvents = "none", children = {
                TradeUI.ItemArt(equipment, imageSize, true),
                Text(nil, equipment.name, 8, C.muted, { width = "100%", whiteSpace = "normal", maxLines = 2 }),
            } },
            CarryGrid(category, math.max(1, available - imageSize - 12)),
        } })
    else section:AddChild(CarryGrid(category, available)) end
    return section
end

local function RefreshCarry()
    if not carryScroll_ or not player_ then return end
    local x, y = carryScroll_:GetScroll()
    Clear(carryScroll_)
    targets_ = {}
    local available = math.max(1, player_:GetAbsoluteLayout().w - 20)
    for _, category in ipairs({ "rig", "pockets", "backpack", "safe" }) do
        if category ~= "safe" or Inventory:GetEquipped("safe") then
            carryScroll_:AddChild(CarrySection(category, available))
        end
    end
    UI.Layout()
    carryScroll_:UpdateContentSize()
    carryScroll_:SetScroll(x, y)
end

-- 以单件参考价决定搜索时长，连续递增而不按品质封顶；旋转、占格和数量不改变等待时间。
-- 本项目手感配置，不是官方数值：价格每涨十倍多 0.75 秒，十万约 2.1 秒，千万级大红约 4.0 秒。
-- 用对数而非开方压缩，避免千万级大红把单件搜索拖到十秒以上。
---@param id string
---@return number
function LootUI.GetSearchDuration(id)
    local item = Inventory:GetItem(id)
    local price = item and item.price or 0
    return 0.85 + 0.75 * math.log10(1 + math.max(0, price) / 1000)
end

local function SearchIndicator(token, width, height)
    local size = math.max(14, math.min(30, math.min(width, height) * 0.58))
    local lens = size * 0.64
    return UI.Panel { id = "lootSearchIndicator_" .. token, position = "absolute",
        left = "50%", top = "50%", width = size, height = size,
        marginLeft = -size / 2, marginTop = -size / 2, backgroundColor = false, boxShadow = false,
        visible = false, pointerEvents = "none", children = {
            UI.Panel { position = "absolute", left = size * 0.04, top = size * 0.04,
                width = lens, height = lens, borderWidth = 2, borderColor = C.white,
                borderRadius = lens / 2, backgroundColor = false, boxShadow = false, pointerEvents = "none" },
            UI.Panel { position = "absolute", left = size * 0.55, top = size * 0.69,
                width = size * 0.46, height = 3, rotate = 45, borderRadius = 1.5,
                backgroundColor = C.white, pointerEvents = "none" },
        } }
end

-- 只有当前正在识别的物资格显示放大镜；用已消耗搜索时间驱动轻扫，暂停时原地停住。
local function UpdateSearchIndicators()
    ---@type LootEntry?
    local current = nil
    if loot_ and not inventoryMode_ then
        for _, entry in ipairs(loot_.entries) do
            if not entry.found and not entry.taken then current = entry; break end
        end
    end
    for token, indicator in pairs(searchIndicators_) do
        local active = current ~= nil and current.token == token
            and (searching_ or (current.searchProgress or 0) > 0)
        indicator:SetVisible(active)
        local label = unknownLabels_[token]
        if label then label:SetVisible(not active) end
        if active then
            local elapsed = (current.searchProgress or 0) * LootUI.GetSearchDuration(current.id)
            local angle = elapsed * math.pi * 1.5
            local radius = indicator.props.width * 0.1
            indicator:SetStyle({ translateX = math.sin(angle) * radius,
                translateY = math.sin(angle * 2) * radius * 0.5 })
        end
    end
end

local function RefreshChest()
    if not chestGrid_ or not loot_ then return end
    Clear(chestGrid_)
    entryCards_, searchIndicators_, unknownLabels_ = {}, {}, {}
    chestGrid_:SetStyle({ width = loot_.columns * cell_, height = loot_.rows * cell_ })
    CarryInteraction.Configure(chestGrid_, "chest", 1,
        { column = 1, row = 1, width = loot_.columns, height = loot_.rows }, cell_)
    chestGrid_.props.onPointerDown = function(event)
        if event:IsPrimaryAction() and not pointer_ then suppressClick_ = false end
    end
    chestGrid_.props.onClick = function(_, event)
        if inventoryMode_ or refreshPending_ or suppressClick_ or pointer_ and pointer_.dragging
            or not event or not event:IsPrimaryAction() or selectedFrom_ == "chest" or selectedId_ == "" then return end
        local position = CarryInteraction.Resolve(chestGrid_, selectedId_, event.x, event.y,
            { rotated = selectedRotated_ }, function(candidate)
                return Session.CanPutLoot(chest_, selectedId_, selectedFrom_, selectedIndex_, candidate, selectedRevision_)
            end)
        LootUI.MoveSelected("chest", position)
    end
    AddCells(chestGrid_, loot_.columns, loot_.rows, "lootChestCell")
    for _, entry in ipairs(loot_.entries) do
        if not entry.taken then
            local item = Inventory:GetItem(entry.id)
            ---@type Panel
            local card
            local w, h = entry.width * cell_ - 2, entry.height * cell_ - 2
            if entry.found and item then
                card = ItemCard(item, w, h, "lootEntry_" .. entry.token, entry.width ~= item.gridWidth)
                MakeDraggable(card, entry.id, "chest", entry.token)
            else
                local label = Text(nil, "?", 22, C.muted, { width = "100%", textAlign = "center", height = "100%",
                    verticalAlign = "middle", pointerEvents = "none" })
                local indicator = SearchIndicator(entry.token, w, h)
                card = UI.Panel { id = "lootEntry_" .. entry.token, position = "absolute", width = w, height = h,
                    zIndex = 2, overflow = "hidden", borderWidth = 1, borderColor = C.border, backgroundColor = { 28, 40, 46, 255 },
                    children = { label, indicator }, onClick = function(_, event)
                        if event and not event:IsPrimaryAction() then return end
                        LootUI.Select(entry.token)
                    end }
                -- 未搜索的物资同样可以单击查看详情，方便决定先开哪个。
                if item then ItemTip.Attach(card, item) end
                unknownLabels_[entry.token], searchIndicators_[entry.token] = label, indicator
            end
            card:SetStyle({ left = (entry.column - 1) * cell_ + 1, top = (entry.row - 1) * cell_ + 1 })
            entryCards_[entry.token] = card
            chestGrid_:AddChild(card)
        end
    end
    UpdateSearchIndicators()
    UI.Layout()
    if chestScroll_ then chestScroll_:UpdateContentSize() end
end

local function UpdateSummary()
    local value = 0
    for _, contents in pairs(Inventory.carry) do
        for id, count in pairs(contents) do
            local item = Inventory:GetItem(id)
            if item then value = value + item.price * count end
        end
    end
    SetText("lootCarryValue", "携带物资参考价值  " .. Money.FormatMoney(value))
    if inventoryMode_ then return end
    if not loot_ then return end
    local remaining, found, total = Counts()
    SetText("lootChestCount", remaining .. " 件剩余 / " .. loot_.columns .. "×" .. loot_.rows .. " 格")
    if feedbackTime_ > 0 then
        SetText("lootSearchState", feedback_, C.red)
    else
        SetText("lootSearchState", found < total and (searching_ and "正在搜索  " or "搜索暂停  ") .. found .. " / " .. total
            or remaining == 0 and "物资点已搜空" or "搜索完成  " .. found .. " / " .. total,
            found < total and C.muted or C.green)
    end
    local toggle = root_ and root_:FindById("lootSearchToggle") --[[@as Button?]]
    if toggle then
        toggle:SetText(searching_ and "暂停搜索" or "继续搜索")
        toggle:SetDisabled(found >= total)
    end
end

function LootUI.Refresh()
    if not LootUI.IsVisible() then return end
    ResetPointer()
    RefreshCarry()
    RefreshChest()
    revision_ = Inventory:GetRevision()
    refreshPending_, searchRefreshPending_ = false, false
    UpdateSummary()
    UpdateSelection()
end

function LootUI.IsEmpty()
    return not inventoryMode_ and loot_ ~= nil and Counts() == 0
end

function LootUI.IsVisible()
    return root_ ~= nil and root_:IsVisible()
end

function LootUI.IsLootVisible()
    return LootUI.IsVisible() and not inventoryMode_
end

function LootUI.IsInventoryVisible()
    return LootUI.IsVisible() and inventoryMode_
end

-- 搜索音严格跟随真实搜索条件；背包模式、暂停和搜索完成保持安静，拖拽整理不影响搜索。
local function SyncSearchAudio()
    local active = false
    if LootUI.IsLootVisible() and Session.IsActive() and loot_ and searching_ then
        for _, entry in ipairs(loot_.entries) do
            if not entry.found and not entry.taken then active = true; break end
        end
    end
    GameAudio.SetLoop("loot_search", active)
end

function LootUI.ToggleSearch()
    if not LootUI.IsLootVisible() then return end
    searching_ = not searching_
    SyncSearchAudio()
    UpdateSummary()
end

local function ShowMode(inventory)
    ResetPointer()
    inventoryMode_ = inventory
    selectedToken_, selectedId_, selectedFrom_, selectedIndex_ = "", "", "", nil
    feedback_, feedbackTime_ = "", 0
    suppressClick_, refreshPending_, searchRefreshPending_ = false, false, false
    entryCards_, searchIndicators_, unknownLabels_ = {}, {}, {}
    searching_ = not inventory
    if right_ then right_:SetVisible(not inventory) end
    SetText("lootChestTitle", (Session.GetContainerInfo(chest_) or {}).name or "物资容器")
    SetText("lootTitle", inventory and "随身背包" or "物资搜刮")
    SetText("lootPlayerTitle", inventory and "随身物资" or "玩家背包")
    if root_ then root_:Show() end
    if carryScroll_ then carryScroll_:ScrollToTop() end
    if chestScroll_ then chestScroll_:ScrollToTop() end
    LootUI.UpdateLayout(true)
    SyncSearchAudio()
end

function LootUI.Show(chest)
    -- 电脑已授权资料使用独立下载结果页，不能绕回普通搜刮网格。
    if not root_ or Session.RequiresComputerDecode(chest) or not Session.CanSearch(chest) then return false end
    local loot = Session.GetLoot(chest)
    if not loot then return false end
    chest_, loot_ = chest, loot
    ShowMode(false)
    return true
end

function LootUI.ShowInventory()
    if not root_ or not Session.IsActive() then return false end
    loot_ = nil
    ShowMode(true)
    print("[行动背包] 已打开真实随身库存，不访问物资容器或仓库")
    return true
end

function LootUI.Hide()
    GameAudio.SetLoop("loot_search", false)
    ItemTip.Hide()
    ResetPointer()
    if root_ then root_:Hide() end
    loot_, inventoryMode_ = nil, false
end

function LootUI.Close()
    local inventory = inventoryMode_
    LootUI.Hide()
    if inventory then print("[行动背包] 已关闭，返回原行动界面") else onClose_() end
end

function LootUI.UpdateLayout(force)
    if not LootUI.IsVisible() or not root_ or not right_ then return end
    local w, h = UI.GetViewportSize()
    if not force and w == width_ and h == height_ then return end
    width_, height_ = w, h
    local compact = w < 1100 or h < 590
    local safe = root_:FindById("lootSafeArea")
    if safe then safe:SetStyle({ padding = compact and 10 or 22, gap = compact and 8 or 12 }) end
    local header = root_:FindById("lootHeader")
    if header then header:SetHeight(compact and 42 or 52) end
    local side = root_:FindById("lootPlayerSide")
    if side then
        -- 标题和携行内容一起右移；只调整左栏内边距，不挤占右侧物资容器。
        side:SetStyle({ paddingLeft = inventoryMode_ and math.max(12, math.min(180, math.floor(w * 0.14))) or 60 })
    end
    UI.Layout()
    local available = inventoryMode_ and player_ and player_:GetAbsoluteLayout().w - 20
        or right_:GetAbsoluteLayout().w - 24
    cell_ = math.max(18, math.min(56, TradeUI.GetInventoryCellSize(w, h), math.floor(available / 8)))
    LootUI.Refresh()
    print(string.format("[物资搜刮] 布局 %.0f×%.0f，物资容器单格 %d", w, h, cell_))
end

local function Contains(widget, x, y)
    local r = widget:GetAbsoluteLayoutForHitTest()
    return r.w > 0 and r.h > 0 and x >= r.x and x <= r.x + r.w and y >= r.y and y <= r.y + r.h
end

local function DropTarget(x, y)
    if not inventoryMode_ and loot_ and chestScroll_ and chestGrid_
        and Contains(chestScroll_, x, y) and Contains(chestGrid_, x, y) then return chestGrid_ end
    if not carryScroll_ or not Contains(carryScroll_, x, y) then return nil end
    for _, target in ipairs(targets_) do
        if Contains(target, x, y) then return target end
    end
    return nil
end

local function CheckDrop(pointer, target, position)
    if target.props.dropCategory == "chest" then
        if inventoryMode_ or pointer.from == "chest" then return false, "请选择随身物资放回物资容器" end
        return Session.CanPutLoot(chest_, pointer.id, pointer.from, pointer.sourceIndex, position, pointer.sourceRevision)
    end
    if pointer.from == "chest" then return Inventory:CanReceiveLoot(pointer.id, target.props.dropCategory, position) end
    return Inventory:CanMoveMaterial(pointer.id, pointer.from, target.props.dropCategory, position, pointer.sourceIndex)
end

local function PointerMove(event)
    local pointer = pointer_
    if not LootUI.IsVisible() or not pointer or pointer.pointerId ~= event.pointerId then return end
    local x, y = event.x / UI.GetScale(), event.y / UI.GetScale()
    pointer.lastX, pointer.lastY = x, y
    if not pointer.dragging and math.abs(x - pointer.x) + math.abs(y - pointer.y) > 10 then
        pointer.dragging = true
        print("[携行拖拽] 开始：" .. pointer.id .. "，来源 " .. pointer.from)
        suppressClick_ = true
        pointer.panel.state.isDragging = true
        selectedToken_, selectedId_, selectedFrom_, selectedIndex_ = pointer.token, pointer.id, pointer.from, pointer.sourceIndex
        selectedRevision_ = pointer.sourceRevision
        selectedRotated_ = pointer.rotated
        UpdateSelection()
    end
    if pointer.dragging then
        local target = DropTarget(x, y)
        CarryInteraction.HidePreviews(targets_, "loot")
        if chestGrid_ then CarryInteraction.HidePreviews({ chestGrid_ }, "loot") end
        local valid = false
        if target then
            local position, pw, ph, fits = CarryInteraction.Resolve(target, pointer.id, x, y, pointer,
                function(candidate) return CheckDrop(pointer, target, candidate) end)
            pointer.previewRotated = position.rotated
            valid = fits
            CarryInteraction.Preview(target, position, pw, ph, valid, "loot")
        end
        local rotation = pointer.previewRotated
        if rotation == nil then rotation = pointer.rotated end
        CarryInteraction.UpdateGhost(ghost_, pointer.id, x, y, rotation, cell_, pointer)
        for _, bag in ipairs(targets_) do
            bag:SetStyle({ borderColor = bag == target and (valid and C.green or C.red) or C.border })
        end
        if chestGrid_ then chestGrid_:SetStyle({ borderColor = chestGrid_ == target and (valid and C.green or C.red) or C.border }) end
    end
end

local function PointerUp(event)
    local pointer = pointer_
    if not pointer or pointer.pointerId ~= event.pointerId then return end
    if not event:IsPrimaryAction() then event:StopPropagation(); return end
    if pointer.dragging then
        local x, y = event.x / UI.GetScale(), event.y / UI.GetScale()
        UI.Layout()
        local target = DropTarget(x, y)
        local position = target and CarryInteraction.Resolve(target, pointer.id, x, y, pointer,
            function(candidate) return CheckDrop(pointer, target, candidate) end)
        print("[携行拖拽] 落点：" .. tostring(target and target.props.dropCategory)
            .. "，袋 " .. tostring(position and position.compartment) .. "，列 " .. tostring(position and position.column)
            .. "，行 " .. tostring(position and position.row))
        ResetPointer()
        if target then
            selectedToken_, selectedId_, selectedFrom_, selectedIndex_ = pointer.token, pointer.id, pointer.from, pointer.sourceIndex
            selectedRevision_ = pointer.sourceRevision
            LootUI.MoveSelected(target.props.dropCategory, position)
        else Status("已取消拖拽，物资保留原位") end
        event:StopPropagation()
    else ResetPointer() end
end

function LootUI.Update(dt)
    if not LootUI.IsVisible() then return end
    feedbackTime_ = math.max(0, feedbackTime_ - math.max(0, dt))
    LootUI.UpdateLayout(false)
    if refreshPending_ or revision_ ~= Inventory:GetRevision() then LootUI.Refresh() end
    -- 拖拽整理期间搜索照常推进；发现物资时延后重建箱体，避免销毁正在拖动的卡片。
    if not inventoryMode_ and loot_ and searching_ then
        for _, entry in ipairs(loot_.entries) do
            if not entry.found and not entry.taken then
                local duration = LootUI.GetSearchDuration(entry.id)
                entry.searchProgress = math.min(1, (entry.searchProgress or 0) + math.max(0, dt) / duration)
                if entry.searchProgress >= 1 then
                    entry.found = true
                    GameAudio.Play("loot_pickup", 0.45)
                    GameAudio.PlayLoot(entry.id, entry.width, entry.height, 0.82)
                    if pointer_ then searchRefreshPending_ = true
                    else RefreshChest(); UpdateSelection() end
                    local item = Inventory:GetItem(entry.id)
                    print(string.format("[物资搜刮] 搜索发现：%s，参考价 %s，搜索时长 %.2f 秒",
                        item and item.name or entry.id, Money.FormatMoney(item and item.price or 0), duration))
                end
                break
            end
        end
    end
    if searchRefreshPending_ and not pointer_ then
        searchRefreshPending_ = false
        if LootUI.IsLootVisible() then RefreshChest(); UpdateSelection() end
    end
    SyncSearchAudio()
    UpdateSearchIndicators()
    UpdateSummary()
end

function LootUI.HandleKey(key)
    if not LootUI.IsVisible() then return false end
    if key == KEY_ESCAPE or inventoryMode_ and key == KEY_B then
        if pointer_ and pointer_.dragging then ResetPointer() else LootUI.Close() end
    elseif key == KEY_SPACE and not inventoryMode_ then LootUI.ToggleSearch() end
    return true
end

function LootUI.Build(onClose)
    onClose_ = onClose
    carryScroll_ = UI.ScrollView { id = "lootCarryScroll", width = "100%", flexGrow = 1, flexBasis = 0,
        minHeight = 0, scrollY = true, bounces = false, paddingRight = 6 }
    player_ = UI.Panel { id = "lootPlayerContainers", flexGrow = 1, flexBasis = 0, minWidth = 0,
        height = "100%", gap = 8, children = {
            Text("lootCarryValue", "携带物资参考价值  0", 10, C.muted, { height = 22 }), carryScroll_,
        } }
    chestGrid_ = UI.Panel { id = "lootChestGrid", width = 384, height = 384 }
    chestScroll_ = UI.ScrollView { id = "lootChestScroll", width = "100%", flexGrow = 1, flexBasis = 0,
        minHeight = 0, scrollY = true, scrollX = true, bounces = false, paddingRight = 6, children = { chestGrid_ } }
    right_ = UI.Panel { id = "lootChestSide", flexGrow = 1, flexBasis = 0, minWidth = 0,
        height = "100%", padding = 12, gap = 10, borderWidth = 1, borderColor = C.border, backgroundColor = C.panel,
        children = {
            UI.Panel { width = "100%", height = 28, flexDirection = "row", alignItems = "center", children = {
                Text("lootChestTitle", "物资容器", 12, C.white, { flexGrow = 1, flexBasis = 0, minWidth = 0, maxLines = 1 }),
                Text("lootChestCount", "", 9, C.muted),
            } },
            UI.Panel { width = "100%", height = 32, flexDirection = "row", gap = 8, alignItems = "center", children = {
                Text("lootSearchState", "正在搜索", 10, C.muted,
                    { flexGrow = 1, flexBasis = 0, minWidth = 0, maxLines = 1 }),
                Button("lootSearchToggle", "暂停搜索", function() LootUI.ToggleSearch() end, { width = 82, height = 28, fontSize = 9 }),
            } }, chestScroll_,
        } }
    ghost_ = UI.Panel { id = "lootDragGhost", position = "absolute", left = 0, top = 0,
        width = 72, height = 72, zIndex = 300, pointerEvents = "none", visible = false,
        backgroundColor = { 32, 48, 53, 220 }, borderWidth = 1, borderColor = C.green }
    root_ = UI.Panel { id = "lootScreen", position = "absolute", top = 0, left = 0, right = 0, bottom = 0,
        zIndex = 120, visible = false, pointerEvents = "auto", backgroundGradient = {
            direction = "to-bottom", from = { 12, 21, 27, 255 }, to = { 31, 47, 56, 255 } }, children = {
                UI.SafeAreaView { id = "lootSafeArea", width = "100%", height = "100%", padding = 22, gap = 12, children = {
                    UI.Panel { id = "lootHeader", height = 52, width = "100%", flexDirection = "row", gap = 12,
                        alignItems = "center", children = {
                            Button("lootClose", "‹ 关闭", function() LootUI.Close() end, { width = 80 }),
                            Text("lootTitle", "物资搜刮", 22, C.white, { letterSpacing = 2 }),
                            UI.Spacer(),
                        } },
                    UI.Panel { id = "lootBody", width = "100%", flexGrow = 1, flexBasis = 0, minHeight = 0,
                        flexDirection = "row", gap = 16, children = {
                            UI.Panel { id = "lootPlayerSide", flexGrow = 1, flexBasis = 0, minWidth = 0, height = "100%",
                                padding = 12, gap = 10, borderWidth = 1, borderColor = C.border, backgroundColor = C.panel, children = {
                                    Text("lootPlayerTitle", "玩家背包", 16, C.white, { height = 28 }),
                                    UI.Panel { width = "100%", flexGrow = 1, flexBasis = 0, minHeight = 0,
                                        flexDirection = "row", children = { player_ } },
                                } }, right_,
                        } },
                } }, ghost_,
            } }
    CarryInteraction.GuardScroll(carryScroll_, function() return pointer_ ~= nil end)
    CarryInteraction.GuardScroll(chestScroll_, function() return pointer_ ~= nil end)
    UI.Input.On("PointerMove", PointerMove, 110)
    UI.Input.On("PointerUp", PointerUp, 110)
    UI.Input.On("PointerCancel", function(event)
        if pointer_ and pointer_.pointerId == event.pointerId then ResetPointer() end
    end, 110)
    print("[物资搜刮] 左玩家携行、右物资容器网格界面已创建")
    return root_
end

return LootUI
