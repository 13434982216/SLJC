-- 行动地图：每张底图使用独立点位，点位与底图共用缩放/平移坐标。
-- 普通物资点直接搜刮，电脑摩斯解密，保险箱保留滚动破解；每点独立缓存本局状态。
local UI = require("urhox-libs/UI")
local LootUI = require("LootUI")
local ComputerUI = require("ComputerUI")
local Session = require("ActionSession")
local MapConfig = require("ActionMapConfig")
local ActionMapUI = {}
local currentMap_ = assert(MapConfig.Get("dam"))
ActionMapUI.Images = {
    map = "image/action_map_clean.png",
    spaceMap = "image/space_map_clean.png",
    nuclearMap = "image/nuclear_map_clean.png",
    exit = "image/map_fixed_exit.png",
    server = "image/map_points/server.png",
    computer = "image/map_points/computer.png",
    computer_case = "image/map_points/computer_case.png",
    weapon_case = "image/map_points/weapon_case.png",
    large_weapon_case = "image/map_points/large_weapon_case.png",
    ammo_case = "image/map_points/ammo_case.png",
    tool_cabinet = "image/map_points/tool_cabinet.png",
    toolbox = "image/map_points/toolbox.png",
    clothing = "image/map_points/clothing.png",
    medical_bag = "image/map_points/medical_bag.png",
    medical_pile = "image/map_points/medical_pile.png",
    travel_bag = "image/map_points/travel_bag.png",
    briefcase = "image/map_points/briefcase.png",
    storage_locker = "image/map_points/storage_locker.png",
    advanced_storage = "image/map_points/advanced_storage.png",
    drawer_cabinet = "image/map_points/drawer_cabinet.png",
    mountain_bag = "image/map_points/mountain_bag.png",
    courier_box = "image/map_points/courier_box.png",
    aviation_storage = "image/map_points/aviation_storage.png",
    trash_bin = "image/map_points/trash_bin.png",
    mixer_truck = "image/map_points/mixer_truck.png",
    field_supplies = "image/map_points/field_supplies.png",
}
-- 保留当前点位数组的公开读取接口；新局切图时同步，底图、名称和坐标来自同一配置。
ActionMapUI.SupplyPoints = currentMap_.supplies
local AMBER = { 241, 184, 91, 255 }
local GREEN = { 47, 239, 160, 255 }
local POINTS = currentMap_.safes
local FIXED_EXIT = currentMap_.exit
---@type Panel?
local root_ = nil
---@type Panel?
local map_ = nil
---@type Panel?
local fixedExit_ = nil
---@type Panel[]
local markers_ = {}
---@type Panel[]
local supplyMarkers_ = {}
---@type {marker: Panel, action: function}[]
local markerActions_ = {}
---@type {marker: Panel, icon: Panel, ring: Panel, orbit: Panel}[]
local effects_ = {}
---@type table<number, {x: number, y: number, moved: boolean}>
local pointerStarts_ = {}
---@type table<number, {x: number, y: number}>
local pointers_ = {}
---@type table<number, boolean>
local pressedPointers_ = {} -- 全页面实际按压，用于隔离 HUD 与地图多指；不参与地图拖动。
---@type Label?
local zoomLabel_ = nil
local zoom_, panX_, panY_ = 1, 0, 0
local shownRound_ = -1
local width_, height_ = -1, -1
local animationTime_ = 0
local onOpen_ = function() end
local onExtract_ = function() end

local function CanInteract()
    return ActionMapUI.IsVisible() and Session.IsActive() and not LootUI.IsVisible() and not ComputerUI.IsVisible()
end

-- 命中区域：整张地图可拖动，图标 44×44 可点击，HUD 按钮不参与地图手势。
-- 拖过阈值再回起点也不算点击；双指及取消事件禁止误开物资点。
local function PointerDown(event)
    if not event:IsPrimaryAction() then return end
    pressedPointers_[event.pointerId] = true
    if not CanInteract() then return end
    local x, y = event.x / UI.GetScale(), event.y / UI.GetScale()
    for id, start in pairs(pointerStarts_) do
        if id ~= event.pointerId then start.moved = true end
    end
    local widget = UI.FindWidgetAt(x, y)
    while widget and widget ~= map_ do widget = widget.parent end
    if not widget then return end
    pointers_[event.pointerId] = { x = x, y = y }
    local count = 0
    for _ in pairs(pointers_) do count = count + 1 end
    if count > 1 then
        for _, start in pairs(pointerStarts_) do start.moved = true end
    end
end

local function PointerMove(event)
    if not CanInteract() then return end
    local pointer = pointers_[event.pointerId]
    if not pointer then return end
    local x, y = event.x / UI.GetScale(), event.y / UI.GetScale()
    local dx, dy = x - pointer.x, y - pointer.y
    local start = pointerStarts_[event.pointerId]
    if start and (math.abs(x - start.x) + math.abs(y - start.y) > 10) then start.moved = true end
    local other
    for id, p in pairs(pointers_) do
        if id ~= event.pointerId then other = p; break end
    end
    if other then
        for _, value in pairs(pointerStarts_) do value.moved = true end
        local oldDistance = math.sqrt((pointer.x - other.x)^2 + (pointer.y - other.y)^2)
        local newDistance = math.sqrt((x - other.x)^2 + (y - other.y)^2)
        if oldDistance > 8 and newDistance > 8 then
            ActionMapUI.SetZoom(zoom_ * newDistance / oldDistance,
                (pointer.x + other.x) / 2, (pointer.y + other.y) / 2)
        end
        ActionMapUI.PanBy(dx / 2, dy / 2)
    elseif not start or start.moved then
        ActionMapUI.PanBy(dx, dy)
    end
    pointer.x, pointer.y = x, y
end

local function PointerUp(event)
    if not event:IsPrimaryAction() then return end
    pointers_[event.pointerId], pressedPointers_[event.pointerId] = nil, nil
end

-- 小屏点击框可能重叠：在包含指针的候选中选最近图标中心，不能用子树顺序决定开哪一箱。
local function ActivateNearest(event, fallback)
    if not event then fallback(); return end
    local closest, distance = fallback, math.huge
    for _, candidate in ipairs(markerActions_) do
        local r = candidate.marker:GetAbsoluteLayout()
        if event.x >= r.x and event.x <= r.x + r.w and event.y >= r.y and event.y <= r.y + r.h then
            local delta = (event.x - r.x - r.w / 2)^2 + (event.y - r.y - r.h / 2)^2
            if delta < distance then closest, distance = candidate.action, delta end
        end
    end
    closest()
end

local function SetPointerHandlers(marker, callback, color)
    markerActions_[#markerActions_ + 1] = { marker = marker, action = callback }
    marker.props.onPointerEnter = function(_, widget)
        widget:SetStyle({ backgroundColor = { color[1], color[2], color[3], 30 } })
    end
    marker.props.onPointerLeave = function(_, widget)
        widget:SetStyle({ backgroundColor = { 0, 0, 0, 0 } })
    end
    marker.props.onPointerDown = function(event)
        if not event:IsPrimaryAction() or not CanInteract() then return end
        local count = 0
        for _ in pairs(pressedPointers_) do count = count + 1 end
        pointerStarts_[event.pointerId] = { x = event.x, y = event.y, moved = count > 1 }
    end
    marker.props.onPointerCancel = function(event) pointerStarts_[event.pointerId] = nil end
    marker.props.onClick = function(_, event)
        if not CanInteract() or event and not event:IsPrimaryAction() then return end
        if event then
            local start = pointerStarts_[event.pointerId]
            pointerStarts_[event.pointerId] = nil
            if not start or start.moved or math.abs(event.x - start.x) > 12 or math.abs(event.y - start.y) > 12 then return end
        end
        ActivateNearest(event, callback)
    end
end

local function AddEffects(marker, icon, id, color)
    local ring = UI.Panel { id = id .. "Pulse", position = "absolute", left = 6, top = 6, width = 32, height = 32,
        borderRadius = 16, borderWidth = 1, borderColor = color, opacity = 0.6,
        scale = 0.85, transformOrigin = "center", pointerEvents = "none" }
    local orbit = UI.Panel { id = id .. "Orbit", position = "absolute", left = 0, top = 0, width = 44, height = 44,
        rotate = 0, transformOrigin = "center", pointerEvents = "none", children = {
            UI.Panel { position = "absolute", left = 21, top = 2, width = 2, height = 5,
                backgroundColor = color, pointerEvents = "none" },
        } }
    marker:AddChild(ring); marker:AddChild(orbit); marker:AddChild(icon)
    effects_[#effects_ + 1] = { marker = marker, icon = icon, ring = ring, orbit = orbit }
end

local function CreateMarker(index)
    local marker = UI.Panel { id = "highValuePoint" .. index, position = "absolute", width = 44, height = 44,
        pointerEvents = "box-only", borderWidth = 0, backgroundColor = { 0, 0, 0, 0 } }
    SetPointerHandlers(marker, function() ActionMapUI.OpenPoint(index) end, AMBER)
    local icon = UI.Panel { id = "highValueIcon" .. index, position = "absolute", left = 10, top = 10,
        width = 24, height = 24, padding = 4, pointerEvents = "none", transformOrigin = "center",
        backgroundColor = AMBER, borderWidth = 1, borderColor = { 65, 43, 13, 255 }, children = {
            UI.Panel { width = "100%", height = "100%", borderWidth = 2, pointerEvents = "none",
                borderColor = { 79, 54, 20, 255 }, justifyContent = "center", alignItems = "center", children = {
                    UI.Panel { width = 6, height = 6, borderRadius = 3, pointerEvents = "none",
                        borderWidth = 1, borderColor = { 79, 54, 20, 255 } },
                } },
        } }
    AddEffects(marker, icon, "highValuePoint" .. index, AMBER)
    markers_[index] = marker
    return marker
end

-- 地图切换时同步保险箱标记数量；删除点位的命中候选与动画引用必须一起清理。
local function SyncSafeMarkers()
    if not map_ or #markers_ == #POINTS then return end
    for _, marker in ipairs(markers_) do
        for i = #markerActions_, 1, -1 do
            if markerActions_[i].marker == marker then table.remove(markerActions_, i) end
        end
        for i = #effects_, 1, -1 do
            if effects_[i].marker == marker then table.remove(effects_, i) end
        end
        marker:Destroy()
    end
    markers_ = {}
    for i = 1, #POINTS do
        -- 前面是补给，最后是撤离点；不因点位数量变化打乱层级。
        map_:InsertChild(CreateMarker(i), #supplyMarkers_ + i)
    end
end

local function CreateSupplyMarker(point)
    local marker = UI.Panel { id = "supplyPoint_" .. point.id, position = "absolute", width = 44, height = 44,
        pointerEvents = "box-only", backgroundColor = { 0, 0, 0, 0 }, children = {
            UI.Panel { id = "supplyIcon_" .. point.id, position = "absolute", left = "50%", top = "50%",
                width = 42, height = 42, marginLeft = -21, marginTop = -21,
                backgroundImage = ActionMapUI.Images[point.id], backgroundFit = "contain", pointerEvents = "none" },
        } }
    SetPointerHandlers(marker, function() ActionMapUI.OpenSupply(point.id) end, GREEN)
    return marker
end

function ActionMapUI.Build(onOpen, onExtract, onInventory)
    onOpen_, onExtract_ = onOpen, onExtract
    effects_, markers_, supplyMarkers_, markerActions_ = {}, {}, {}, {}
    local children = {}
    for i, point in ipairs(ActionMapUI.SupplyPoints) do
        local marker = CreateSupplyMarker(point)
        supplyMarkers_[i] = marker
        children[#children + 1] = marker
    end
    for i = 1, #POINTS do children[#children + 1] = CreateMarker(i) end
    fixedExit_ = UI.Panel { id = "fixedExitPoint1", position = "absolute", width = 44, height = 44,
        pointerEvents = "box-only", backgroundColor = { 0, 0, 0, 0 } }
    SetPointerHandlers(fixedExit_, function() ActionMapUI.Extract() end, GREEN)
    local exitIcon = UI.Panel { id = "fixedExitIcon1", position = "absolute", left = 7, top = 7, width = 30, height = 30,
        backgroundImage = ActionMapUI.Images.exit, backgroundFit = "contain", pointerEvents = "none",
        transformOrigin = "center" }
    AddEffects(fixedExit_, exitIcon, "fixedExitPoint1", GREEN)
    children[#children + 1] = fixedExit_
    map_ = UI.Panel { id = "actionMapImage", position = "absolute", backgroundImage = currentMap_.image,
        backgroundFit = "contain", pointerEvents = "auto", children = children }
    map_.OnWheel = function(_, _, dy)
        if not CanInteract() then return end
        local sx, sy = UI.Input.GetLastPosition(0)
        ActionMapUI.SetZoom(zoom_ * 1.2^dy, sx / UI.GetScale(), sy / UI.GetScale())
    end
    local inventoryHUD = UI.SafeAreaView { id = "actionInventoryHUD", position = "absolute",
        top = 0, left = 0, right = 0, bottom = 0, nativeMenuInset = true,
        pointerEvents = "box-none", children = {
            UI.Panel { width = "100%", height = "100%", padding = 18, alignItems = "flex-end",
                pointerEvents = "box-none", children = {
                    LootUI.InventoryButton("actionInventoryButton", function()
                        if ActionMapUI.IsVisible() and onInventory then onInventory() end
                    end),
                } },
        } }
    zoomLabel_ = UI.Label { id = "actionMapZoom", text = "100%", fontSize = 10, width = 48, height = 40,
        textAlign = "center", verticalAlign = "middle", fontColor = { 221, 230, 228, 255 }, pointerEvents = "none" }
    local function ZoomButton(id, text, action, width)
        return UI.Button { id = id, text = text, width = width or 40, height = 40, fontSize = 15,
            borderRadius = 0, borderWidth = 1, borderColor = { 62, 92, 87, 255 },
            backgroundColor = { 17, 32, 35, 240 }, textColor = { 221, 230, 228, 255 }, boxShadow = false,
            onClick = function(_, event)
                if not CanInteract() or event and not event:IsPrimaryAction() then return end
                action()
            end }
    end
    inventoryHUD:AddChild(UI.Panel { id = "actionMapControls", position = "absolute", left = 18, bottom = 18,
        height = 40, flexDirection = "row", alignItems = "center", gap = 4,
        backgroundColor = { 10, 22, 25, 225 }, children = {
            ZoomButton("actionMapZoomOut", "−", function() ActionMapUI.SetZoom(zoom_ / 1.25) end),
            zoomLabel_, ZoomButton("actionMapZoomIn", "+", function() ActionMapUI.SetZoom(zoom_ * 1.25) end),
            ZoomButton("actionMapReset", "复位", function() ActionMapUI.ResetView() end, 64),
        } })
    inventoryHUD:AddChild(UI.Label { id = "actionMapContext", position = "absolute", left = 18, top = 18,
        text = "鹰嘴坝区 · 普通", fontSize = 12, fontColor = { 221, 230, 228, 255 },
        backgroundColor = { 10, 22, 25, 210 }, padding = 8, pointerEvents = "none" })
    root_ = UI.Panel { id = "actionMapScreen", position = "absolute", top = 0, left = 0, right = 0, bottom = 0,
        backgroundColor = { 8, 12, 14, 255 }, overflow = "hidden", visible = false, zIndex = 30,
        children = { map_, inventoryHUD } }
    UI.Input.On("PointerDown", PointerDown, 120)
    UI.Input.On("PointerMove", PointerMove, 120)
    UI.Input.On("PointerUp", PointerUp, 120)
    UI.Input.On("PointerCancel", function(event)
        pointers_[event.pointerId], pointerStarts_[event.pointerId], pressedPointers_[event.pointerId] = nil, nil, nil
    end, 120)
    print(string.format("[行动地图] %d 个可搜刮点、%d 个独立保险箱，缩放范围 1–4 倍", #ActionMapUI.SupplyPoints, #POINTS))
    return root_
end

function ActionMapUI.UpdateLayout(force)
    if not root_ or not map_ then return end
    local w, h = UI.GetViewportSize()
    if not force and w == width_ and h == height_ then return end
    if width_ > 0 and height_ > 0 and (w ~= width_ or h ~= height_) then
        panX_, panY_ = panX_ * w / width_, panY_ * h / height_
    end
    width_, height_ = w, h
    local fit = math.min(w / currentMap_.width, h / currentMap_.height)
    local mapWidth, mapHeight = currentMap_.width * fit * zoom_, currentMap_.height * fit * zoom_
    local limitX, limitY = math.max(0, (mapWidth - w) / 2), math.max(0, (mapHeight - h) / 2)
    panX_, panY_ = math.max(-limitX, math.min(limitX, panX_)), math.max(-limitY, math.min(limitY, panY_))
    map_:SetStyle({ left = (w - mapWidth) / 2 + panX_, top = (h - mapHeight) / 2 + panY_,
        width = mapWidth, height = mapHeight })
    -- 放大底图而非点击层 Transform，图标仍为固定可触摸区域，避免缩放后点击错位。
    local iconSize = math.max(34, math.min(48, currentMap_.width * fit * 0.033))
    for i, marker in ipairs(supplyMarkers_) do
        local point = ActionMapUI.SupplyPoints[i]
        marker:SetStyle({ left = point.x * mapWidth - 22, top = point.y * mapHeight - 22 })
        local icon = marker:FindById("supplyIcon_" .. point.id)
        if icon then icon:SetStyle({ width = iconSize, height = iconSize,
            marginLeft = -iconSize / 2, marginTop = -iconSize / 2 }) end
    end
    for i, marker in ipairs(markers_) do
        local point = POINTS[i]
        marker:SetStyle({ left = point.x * mapWidth - 22, top = point.y * mapHeight - 22 })
    end
    if fixedExit_ then fixedExit_:SetStyle({ left = FIXED_EXIT.x * mapWidth - 22, top = FIXED_EXIT.y * mapHeight - 22 }) end
    if zoomLabel_ then zoomLabel_:SetText(string.format("%.0f%%", zoom_ * 100)) end
end

-- 缩放锚点保持在鼠标/双指中心；边界处允许夹紧，不能把地图完全拖出屏幕。
function ActionMapUI.SetZoom(value, x, y)
    if not CanInteract() or type(value) ~= "number" or value ~= value then return false end
    local nextZoom = math.max(1, math.min(4, value))
    local ratio = nextZoom / zoom_
    local w, h = UI.GetViewportSize()
    local anchorX, anchorY = x or w / 2, y or h / 2
    panX_ = (1 - ratio) * (anchorX - w / 2) + ratio * panX_
    panY_ = (1 - ratio) * (anchorY - h / 2) + ratio * panY_
    zoom_ = nextZoom
    ActionMapUI.UpdateLayout(true)
    return true
end

function ActionMapUI.PanBy(dx, dy)
    if not CanInteract() then return end
    panX_, panY_ = panX_ + dx, panY_ + dy
    ActionMapUI.UpdateLayout(true)
end

function ActionMapUI.ResetView()
    zoom_, panX_, panY_ = 1, 0, 0
    ActionMapUI.UpdateLayout(true)
end

function ActionMapUI.GetView()
    return { zoom = zoom_, panX = panX_, panY = panY_ }
end

-- 受控时间更新装饰 Transform，不更改点击层，不创建逐帧动画对象；隐藏地图时停止更新。
function ActionMapUI.Update(dt)
    ActionMapUI.UpdateLayout(false)
    if not ActionMapUI.IsVisible() then return end
    animationTime_ = animationTime_ + math.max(0, dt)
    for index, effect in ipairs(effects_) do
        local phase = animationTime_ + (index - 1) * 0.23
        local breath = (math.sin(phase * math.pi * 2 / 1.8) + 1) * 0.5
        local pulse = (phase % 1.8) / 1.8
        effect.icon:SetStyle({ scale = 0.96 + breath * 0.12, opacity = 0.78 + breath * 0.22 })
        effect.ring:SetStyle({ scale = 0.7 + pulse * 0.75, opacity = (1 - pulse) * 0.6 })
        effect.orbit:SetStyle({ rotate = (phase * 120) % 360 })
    end
end

function ActionMapUI.CancelPointers()
    pointerStarts_, pointers_ = {}, {}
end

function ActionMapUI.SupportsMap(map)
    return MapConfig.Get(map) ~= nil
end

function ActionMapUI.Show()
    if not root_ or not map_ then return end
    ActionMapUI.CancelPointers()
    local context = Session.GetContext()
    local definition = MapConfig.Get(context.map)
    if not definition then
        root_:Hide()
        print("[行动地图] 没有对应的行动底图：" .. context.map)
        return
    end
    if definition.id ~= currentMap_.id then
        currentMap_ = definition
        ActionMapUI.SupplyPoints, POINTS, FIXED_EXIT = definition.supplies, definition.safes, definition.exit
        SyncSafeMarkers()
        map_:SetStyle({ backgroundImage = definition.image })
        print(string.format("[行动地图] 切换至%s，底图%d×%d，%d个物资点、%d个保险箱",
            definition.name, definition.width, definition.height, #definition.supplies, #definition.safes))
    end
    if context.round ~= shownRound_ then ActionMapUI.ResetView(); shownRound_ = context.round end
    local label = root_:FindById("actionMapContext") --[[@as Label?]]
    if label then label:SetText(context.map .. " · " .. context.mode) end
    ActionMapUI.UpdateLayout(true)
    root_:Show()
    ActionMapUI.Update(0)
    print("[行动地图] 显示地图，等待探索或撤离")
end

function ActionMapUI.Hide()
    ActionMapUI.CancelPointers()
    if root_ then root_:Hide() end
end

function ActionMapUI.IsVisible()
    return root_ ~= nil and root_:IsVisible()
end

function ActionMapUI.OpenPoint(index)
    local point = POINTS[index]
    if not CanInteract() or not point then return end
    print("[行动地图] 高价值点位：" .. point.name .. "，箱体 " .. tostring(point.chest))
    onOpen_(point.chest, point.name)
end

function ActionMapUI.OpenSupply(pointId)
    if not CanInteract() then return end
    local chest = Session.GetSupplyContainer(pointId)
    if not chest then return end
    print("[行动地图] 物资点 " .. pointId .. "，进入独立搜刮容器 " .. chest)
    onOpen_(chest)
end

function ActionMapUI.Extract()
    if not CanInteract() then return end
    print("[行动地图] 点击固定撤离点，申请结束本局")
    onExtract_()
end

return ActionMapUI
