-- 房卡客房：从地图上的红色保险箱入口进入，是可自由走动的第一人称 3D 房间。
-- 桌面：按住左键拖动环视，WASD / 方向键移动，靠近保险箱按 E；
-- 移动端：左侧摇杆移动，右侧滑动环视，靠近后点「破解保险箱」。
-- 房间里的保险箱复用本局容器与既有破解流程，不新建奖励系统。
local UI = require("urhox-libs/UI")
local PlatformUtils = require("urhox-libs/Platform/PlatformUtils")
local VirtualControls = require("urhox-libs/UI/VirtualControls")

local RoomView = {}

local ROOM_HALF_W, ROOM_HALF_D = 5.0, 6.0
local WALL_THICKNESS = 0.2
local EYE_HEIGHT = 1.62
local PLAYER_RADIUS = 0.35
local MOVE_SPEED = 3.0
local MOUSE_SENSITIVITY = 0.12
local PITCH_LIMIT = 78.0
local SPAWN_X, SPAWN_Z = 0.0, -4.2
-- 保险箱正面的交互判定中心，玩家靠近这个点就能破解。
local SAFE_FOCUS_X, SAFE_FOCUS_Z = 0.0, 4.6
local SAFE_INTERACT_DISTANCE = 2.3

local UI_ROOT_BG = { 8, 9, 10, 255 }
local UI_ROOT_TRANSPARENT = { 0, 0, 0, 0 }

local MOBILE_RENDER_SHORT_SIDE = 640
local MOBILE_IDLE_FPS = 30
local IDLE_FPS_DELAY = 1.0

-- 房间内不可穿越的平面包围盒（门槛、床、书桌、沙发、保险箱）；用平面坐标避免额外物理组件。
local BLOCKERS = {
    { minX = -0.95, maxX = 0.95, minZ = 4.70, maxZ = 5.95 },   -- 保险箱
    { minX = -4.90, maxX = -2.55, minZ = -1.30, maxZ = 2.25 }, -- 床
    { minX = 2.50, maxX = 4.30, minZ = -2.70, maxZ = -1.75 },  -- 书桌
    { minX = 2.75, maxX = 4.35, minZ = 0.35, maxZ = 2.85 },    -- 沙发
}

local visible_, built_ = false, false
local mobile_ = PlatformUtils.IsMobilePlatform()

---@type Scene?
local scene_ = nil
---@type Node?
local cameraNode_ = nil
---@type Camera?
local camera_ = nil
---@type Node?
local doorPivot_ = nil
---@type Material?
local keypadMat_ = nil
---@type Node?
local lampNode_ = nil

---@type Panel?
local root_ = nil
---@type Label?
local title_ = nil
---@type Label?
local timerLabel_ = nil
---@type Panel?
local hintPanel_ = nil
---@type Panel?
local promptPanel_ = nil
---@type Label?
local promptLabel_ = nil
---@type Button?
local interactButton_ = nil
---@type Label?
local hintLabel_ = nil

---@type VirtualJoystick?
local joystick_ = nil
---@type TouchLookArea?
local lookArea_ = nil

local onClose_ = function() end
local onOpenSafe_ = function() end
---@type fun(): boolean
local isSafeCleared_ = function() return false end
---@type fun(): number?
local getRemainingTime_ = function() return nil end

local titleText_ = "行政楼 · 客房"
local playerX_, playerZ_ = SPAWN_X, SPAWN_Z
local yaw_, pitch_ = 0.0, 0.0
local nearSafe_ = false
local doorOpen_, doorOpenTarget_ = 0.0, 0.0
local promptCleared_ = false
local clock_ = 0.0
local timerRefresh_ = 0.0

local prevShortSide_ = 0
local prevMaxFps_ = 0
local fpsLimited_ = false
local idleTime_ = 0.0

local function Clamp(value, low, high)
    if value < low then return low end
    if value > high then return high end
    return value
end

---@param color Color
---@param metallic number
---@param roughness number
---@param emissive Color?
---@return Material
local function Pbr(color, metallic, roughness, emissive)
    local mat = Material:new()
    mat:SetTechnique(0, cache:GetResource("Technique", "Techniques/PBR/PBRNoTexture.xml"))
    mat:SetShaderParameter("MatDiffColor", Variant(color))
    mat:SetShaderParameter("Metallic", Variant(metallic))
    mat:SetShaderParameter("Roughness", Variant(roughness))
    if emissive then mat:SetShaderParameter("MatEmissiveColor", Variant(emissive)) end
    return mat
end

---@param uri string
---@param fallback Material
---@return Material
local function TextureMaterial(uri, fallback)
    local mat = cache:GetResource("Material", uri)
    if not mat then
        print("[客房] 材质缺失，使用备用纯色：" .. uri)
        return fallback
    end
    return mat --[[@as Material]]
end

---@param parent Node
---@param model Model
---@param name string
---@param scale Vector3
---@param pos Vector3
---@param mat Material
---@param rot Quaternion?
---@return Node
local function AddModel(parent, model, name, scale, pos, mat, rot)
    local node = parent:CreateChild(name)
    node.position = pos
    node.scale = scale
    if rot then node.rotation = rot end
    local sm = node:CreateComponent("StaticModel")
    sm.model = model
    sm.material = mat
    sm.castShadows = false
    return node
end

local function AddBox(parent, name, size, pos, mat, rot)
    return AddModel(parent, cache:GetResource("Model", "Models/Box.mdl"), name, size, pos, mat, rot)
end

local function AddCylinder(parent, name, size, pos, mat, rot)
    return AddModel(parent, cache:GetResource("Model", "Models/Cylinder.mdl"), name, size, pos, mat, rot)
end

---@param scene Scene
local function BuildScene(scene)
    local zone = scene:CreateChild("RoomZone"):CreateComponent("Zone")
    zone.boundingBox = BoundingBox(Vector3(-30, -30, -30), Vector3(30, 30, 30))
    zone.backgroundColor = Color(0.02, 0.025, 0.03)
    -- 室内没有天空球，用平坦环境光托底，再靠房间里的点光塑造层次。
    zone.ambientSource = AMBIENT_COLOR
    zone.ambientColor = Color(0.24, 0.26, 0.30)

    local floorMat = TextureMaterial("uuid://G43HiRFgrh9VScIcXnDO4xGs",
        Pbr(Color(0.24, 0.18, 0.13), 0.0, 0.55))
    local wallMat = TextureMaterial("uuid://DSu7mcyfcXMfcpmHSWtv4KUm",
        Pbr(Color(0.62, 0.60, 0.56), 0.0, 0.8))
    local ceilingMat = TextureMaterial("uuid://F9RR0VT43mKFKOubw-_cY5vw",
        Pbr(Color(0.55, 0.54, 0.51), 0.0, 0.85))
    local woodMat = TextureMaterial("uuid://DdH4-Su6Cppk8qaKI2AiCLs-",
        Pbr(Color(0.28, 0.18, 0.10), 0.0, 0.5))
    local leatherMat = TextureMaterial("uuid://BtiNefgEFw9WIRIi6Mflh8ik",
        Pbr(Color(0.20, 0.14, 0.12), 0.0, 0.6))
    local clothMat = Pbr(Color(0.78, 0.74, 0.66), 0.0, 0.92)
    local rugMat = Pbr(Color(0.30, 0.10, 0.10), 0.0, 0.95)
    local darkMetal = Pbr(Color(0.11, 0.12, 0.14), 0.8, 0.42)
    local midMetal = Pbr(Color(0.22, 0.24, 0.27), 0.85, 0.32)
    local brightMetal = Pbr(Color(0.55, 0.57, 0.60), 0.9, 0.22)
    local cavityMat = Pbr(Color(0.035, 0.04, 0.045), 0.1, 0.9)
    local goldMat = Pbr(Color(0.55, 0.42, 0.14), 0.7, 0.35, Color(0.35, 0.24, 0.06))
    keypadMat_ = Pbr(Color(0.05, 0.16, 0.13), 0.2, 0.4, Color(0.12, 0.95, 0.62))
    local stripMat = Pbr(Color(0.06, 0.10, 0.09), 0.2, 0.4, Color(0.18, 0.85, 0.55))
    local lampMat = Pbr(Color(0.9, 0.82, 0.62), 0.0, 0.5, Color(1.4, 1.15, 0.75))

    -- 房间壳体：地板、天花板、四面墙。
    AddBox(scene, "Floor", Vector3(ROOM_HALF_W * 2, WALL_THICKNESS, ROOM_HALF_D * 2),
        Vector3(0, -WALL_THICKNESS / 2, 0), floorMat)
    AddBox(scene, "Ceiling", Vector3(ROOM_HALF_W * 2, WALL_THICKNESS, ROOM_HALF_D * 2),
        Vector3(0, 3.2 + WALL_THICKNESS / 2, 0), ceilingMat)
    AddBox(scene, "WallLeft", Vector3(WALL_THICKNESS, 3.2, ROOM_HALF_D * 2),
        Vector3(-ROOM_HALF_W, 1.6, 0), wallMat)
    AddBox(scene, "WallRight", Vector3(WALL_THICKNESS, 3.2, ROOM_HALF_D * 2),
        Vector3(ROOM_HALF_W, 1.6, 0), wallMat)
    AddBox(scene, "WallBack", Vector3(ROOM_HALF_W * 2, 3.2, WALL_THICKNESS),
        Vector3(0, 1.6, ROOM_HALF_D), wallMat)
    AddBox(scene, "WallFront", Vector3(ROOM_HALF_W * 2, 3.2, WALL_THICKNESS),
        Vector3(0, 1.6, -ROOM_HALF_D), wallMat)

    -- 踢脚线与顶角线，避免纯色墙面过于单调。
    AddBox(scene, "BaseboardL", Vector3(0.08, 0.18, ROOM_HALF_D * 2 - 0.4),
        Vector3(-ROOM_HALF_W + 0.1, 0.09, 0), woodMat)
    AddBox(scene, "BaseboardR", Vector3(0.08, 0.18, ROOM_HALF_D * 2 - 0.4),
        Vector3(ROOM_HALF_W - 0.1, 0.09, 0), woodMat)

    -- 入口门与门禁刷卡面板：对应地图上“刷房卡进入”的入口。
    AddBox(scene, "EntryDoor", Vector3(1.5, 2.2, 0.09), Vector3(0, 1.1, -ROOM_HALF_D + 0.11), woodMat)
    AddBox(scene, "EntryDoorFrameL", Vector3(0.12, 2.32, 0.1), Vector3(-0.81, 1.16, -ROOM_HALF_D + 0.12), midMetal)
    AddBox(scene, "EntryDoorFrameR", Vector3(0.12, 2.32, 0.1), Vector3(0.81, 1.16, -ROOM_HALF_D + 0.12), midMetal)
    AddBox(scene, "EntryDoorFrameT", Vector3(1.74, 0.12, 0.1), Vector3(0, 2.28, -ROOM_HALF_D + 0.12), midMetal)
    AddBox(scene, "CardReaderFrame", Vector3(0.26, 0.36, 0.04), Vector3(1.06, 1.32, -ROOM_HALF_D + 0.16), darkMetal)
    AddBox(scene, "CardReader", Vector3(0.19, 0.28, 0.03), Vector3(1.06, 1.32, -ROOM_HALF_D + 0.14),
        Pbr(Color(0.04, 0.12, 0.10), 0.2, 0.35, Color(0.15, 0.95, 0.62)))

    -- 地毯与床。
    AddBox(scene, "Rug", Vector3(4.6, 0.03, 5.4), Vector3(1.0, 0.015, 0.4), rugMat)
    AddBox(scene, "BedBase", Vector3(2.0, 0.36, 3.4), Vector3(-3.75, 0.18, 0.5), woodMat)
    AddBox(scene, "Mattress", Vector3(1.9, 0.26, 3.2), Vector3(-3.72, 0.49, 0.5), clothMat)
    AddBox(scene, "Headboard", Vector3(0.12, 1.0, 3.4), Vector3(-4.78, 0.75, 0.5), leatherMat)
    AddBox(scene, "Pillow", Vector3(0.9, 0.16, 0.62), Vector3(-3.85, 0.68, 1.45), clothMat)
    AddBox(scene, "Duvet", Vector3(1.9, 0.07, 2.0), Vector3(-3.72, 0.64, 0.05),
        Pbr(Color(0.18, 0.22, 0.26), 0.0, 0.85))

    -- 书桌与沙发。
    AddBox(scene, "DeskTop", Vector3(1.7, 0.08, 0.85), Vector3(3.4, 0.76, -2.2), woodMat)
    for index, dx in ipairs({ -0.74, 0.74 }) do
        for _, dz in ipairs({ -0.32, 0.32 }) do
            AddBox(scene, "DeskLeg" .. index .. "_" .. tostring(dz), Vector3(0.08, 0.76, 0.08),
                Vector3(3.4 + dx, 0.38, -2.2 + dz), midMetal)
        end
    end
    AddBox(scene, "SofaBase", Vector3(1.6, 0.5, 2.5), Vector3(3.55, 0.3, 1.6), leatherMat)
    AddBox(scene, "SofaBack", Vector3(0.26, 0.95, 2.5), Vector3(4.32, 0.85, 1.6), leatherMat)
    AddBox(scene, "SofaArmA", Vector3(1.6, 0.62, 0.24), Vector3(3.55, 0.55, 0.32), leatherMat)
    AddBox(scene, "SofaArmB", Vector3(1.6, 0.62, 0.24), Vector3(3.55, 0.55, 2.88), leatherMat)

    -- 墙面装饰：深色框 + 冷色调画面。
    AddBox(scene, "ArtFrame", Vector3(0.05, 1.2, 1.9), Vector3(-ROOM_HALF_W + 0.12, 1.85, 1.0), darkMetal)
    AddBox(scene, "ArtCanvas", Vector3(0.02, 1.0, 1.7), Vector3(-ROOM_HALF_W + 0.15, 1.85, 1.0),
        Pbr(Color(0.10, 0.16, 0.22), 0.0, 0.6))

    -- 吸顶灯：中心主灯 + 两盏侧灯，给房间提供暖色层次。
    AddBox(scene, "LightFixture", Vector3(0.9, 0.08, 0.9), Vector3(0, 3.16, 0), darkMetal)
    AddBox(scene, "LightPanel", Vector3(0.7, 0.03, 0.7), Vector3(0, 3.11, 0), lampMat)
    AddBox(scene, "DownlightA", Vector3(0.34, 0.03, 0.34), Vector3(0, 3.17, 3.0), lampMat)
    AddBox(scene, "DownlightB", Vector3(0.34, 0.03, 0.34), Vector3(0, 3.17, -3.0), lampMat)

    -- 保险箱：外壳由背板/侧板/顶底板拼成，打开柜门后能看到内部与物资。
    local safeX, safeZ = 0.0, 5.35
    AddBox(scene, "SafeBack", Vector3(1.7, 1.9, 0.08), Vector3(safeX, 0.95, safeZ + 0.46), darkMetal)
    AddBox(scene, "SafeLeft", Vector3(0.10, 1.9, 1.0), Vector3(safeX - 0.80, 0.95, safeZ), darkMetal)
    AddBox(scene, "SafeRight", Vector3(0.10, 1.9, 1.0), Vector3(safeX + 0.80, 0.95, safeZ), darkMetal)
    AddBox(scene, "SafeTop", Vector3(1.7, 0.10, 1.0), Vector3(safeX, 1.85, safeZ), darkMetal)
    AddBox(scene, "SafeBottom", Vector3(1.7, 0.10, 1.0), Vector3(safeX, 0.05, safeZ), darkMetal)
    AddBox(scene, "SafeLine", Vector3(1.5, 1.66, 0.05), Vector3(safeX, 0.95, safeZ + 0.42), cavityMat)
    AddBox(scene, "SafeShelf", Vector3(1.45, 0.04, 0.82), Vector3(safeX, 0.82, safeZ), midMetal)
    -- 柜内物资：只做视觉点缀，真实掉落仍走破解后的搜刮界面。
    AddBox(scene, "SafeLootA", Vector3(0.52, 0.30, 0.34), Vector3(-0.34, 1.02, safeZ), goldMat)
    AddBox(scene, "SafeLootB", Vector3(0.42, 0.24, 0.30), Vector3(0.28, 0.99, safeZ), goldMat)
    AddBox(scene, "SafeLootC", Vector3(0.30, 0.22, 0.26), Vector3(0.12, 0.22, safeZ), midMetal)

    -- 门框前沿，让开口边缘更清楚。
    AddBox(scene, "SafeFrameT", Vector3(1.7, 0.12, 0.06), Vector3(safeX, 1.86, 4.87), midMetal)
    AddBox(scene, "SafeFrameB", Vector3(1.7, 0.12, 0.06), Vector3(safeX, 0.06, 4.87), midMetal)
    AddBox(scene, "SafeFrameL", Vector3(0.12, 1.8, 0.06), Vector3(safeX - 0.79, 0.96, 4.87), midMetal)
    AddBox(scene, "SafeFrameR", Vector3(0.12, 1.8, 0.06), Vector3(safeX + 0.79, 0.96, 4.87), midMetal)

    -- 柜门挂在左侧铰链上，搜空后绕 Y 轴打开。
    local pivot = scene:CreateChild("SafeDoorPivot")
    pivot.position = Vector3(safeX - 0.72, 0.97, 4.79)
    doorPivot_ = pivot
    AddBox(pivot, "SafeDoor", Vector3(1.44, 1.68, 0.10), Vector3(0.72, 0, 0), midMetal)
    AddCylinder(pivot, "SafeDial", Vector3(0.34, 0.08, 0.34), Vector3(1.06, 0.32, -0.09), brightMetal,
        Quaternion(90, 0, 0))
    AddBox(pivot, "SafeHandleA", Vector3(0.34, 0.05, 0.05), Vector3(1.14, -0.12, -0.09), brightMetal)
    AddBox(pivot, "SafeHandleB", Vector3(0.05, 0.26, 0.05), Vector3(1.28, -0.12, -0.09), brightMetal)
    AddBox(pivot, "SafeKeypad", Vector3(0.24, 0.36, 0.03), Vector3(0.30, 0.32, -0.08), keypadMat_)
    AddBox(pivot, "SafeStripA", Vector3(0.03, 1.5, 0.03), Vector3(0.05, 0, -0.06), stripMat)
    AddBox(pivot, "SafeStripB", Vector3(0.03, 1.5, 0.03), Vector3(1.39, 0, -0.06), stripMat)

    -- 灯光：主暖光 + 保险箱冷色补光 + 门口补光。无阴影，移动端更稳。
    local mainLightNode = scene:CreateChild("RoomLightMain")
    mainLightNode.position = Vector3(0, 2.95, 0)
    local mainLight = mainLightNode:CreateComponent("Light")
    mainLight.lightType = LIGHT_POINT
    mainLight.color = Color(1.0, 0.86, 0.66)
    mainLight.brightness = 7.0
    mainLight.range = 15.0
    mainLight.castShadows = false
    lampNode_ = mainLightNode

    local safeLightNode = scene:CreateChild("RoomLightSafe")
    safeLightNode.position = Vector3(0, 2.5, 4.4)
    local safeLight = safeLightNode:CreateComponent("Light")
    safeLight.lightType = LIGHT_POINT
    safeLight.color = Color(0.62, 0.82, 1.0)
    safeLight.brightness = 4.0
    safeLight.range = 8.0
    safeLight.castShadows = false

    local entryLightNode = scene:CreateChild("RoomLightEntry")
    entryLightNode.position = Vector3(0, 2.5, -4.4)
    local entryLight = entryLightNode:CreateComponent("Light")
    entryLight.lightType = LIGHT_POINT
    entryLight.color = Color(0.80, 0.88, 1.0)
    entryLight.brightness = 3.0
    entryLight.range = 8.0
    entryLight.castShadows = false
end

local function EnsureScene()
    if scene_ then return end
    scene_ = Scene()
    scene_:CreateComponent("Octree")
    BuildScene(scene_ --[[@as Scene]])

    cameraNode_ = scene_:CreateChild("RoomCamera")
    cameraNode_.position = Vector3(SPAWN_X, EYE_HEIGHT, SPAWN_Z)
    camera_ = cameraNode_:CreateComponent("Camera")
    camera_.fov = 68.0
    camera_.nearClip = 0.05
    camera_.farClip = 60.0
    print("[客房] 3D 客房场景已创建")
end

---@param limited boolean
local function SetIdleFrameRate(limited)
    if limited == fpsLimited_ then return end
    if limited then prevMaxFps_ = engine:GetMaxFps() end
    fpsLimited_ = limited
    engine:SetMaxFps(limited and MOBILE_IDLE_FPS or prevMaxFps_)
end

local function ApplyCamera()
    if not cameraNode_ then return end
    cameraNode_.position = Vector3(playerX_, EYE_HEIGHT, playerZ_)
    cameraNode_.rotation = Quaternion(yaw_, Vector3.UP) * Quaternion(pitch_, Vector3.RIGHT)
end

---@param x number
---@param z number
---@return boolean
local function Blocked(x, z)
    for _, b in ipairs(BLOCKERS) do
        if x > b.minX - PLAYER_RADIUS and x < b.maxX + PLAYER_RADIUS
            and z > b.minZ - PLAYER_RADIUS and z < b.maxZ + PLAYER_RADIUS then
            return true
        end
    end
    return false
end

local function RefreshPrompt()
    if not promptPanel_ or not promptLabel_ or not interactButton_ then return end
    if not visible_ or not nearSafe_ then
        promptPanel_:Hide()
        return
    end
    local cleared = isSafeCleared_()
    if cleared ~= promptCleared_ then
        promptCleared_ = cleared
        promptLabel_:SetText(cleared and "保险箱已搜空" or "客房保险箱 · 待破解")
        promptLabel_:SetFontColor(cleared and { 130, 148, 146, 255 } or { 224, 237, 235, 255 })
        interactButton_:SetVisible(not cleared)
    end
    promptPanel_:Show()
end

local function RefreshTimer()
    if not timerLabel_ then return end
    local remaining = getRemainingTime_()
    if not remaining then
        timerLabel_:SetText("")
        return
    end
    local seconds = math.max(0, math.floor(remaining))
    timerLabel_:SetText(string.format("剩余 %02d:%02d", math.floor(seconds / 60), seconds % 60))
    timerLabel_:SetFontColor(remaining <= 30 and { 255, 104, 100, 255 } or { 224, 237, 235, 255 })
end

---@class RoomViewOptions
---@field title string?
---@field onOpenSafe fun()|nil
---@field isSafeCleared fun(): boolean|nil
---@field getRemainingTime fun(): number|nil

---@param onClose fun()|nil
---@param options RoomViewOptions|nil
---@return Panel
function RoomView.Build(onClose, options)
    onClose_ = onClose or function() end
    ---@type RoomViewOptions
    local opts = {}
    if options then opts = options end
    onOpenSafe_ = opts.onOpenSafe or function() end
    isSafeCleared_ = opts.isSafeCleared or function() return false end
    getRemainingTime_ = opts.getRemainingTime or function() return nil end
    titleText_ = opts.title or titleText_
    if built_ then return root_ --[[@as Panel]] end
    built_ = true

    local backButton = UI.Button {
        id = "roomBack", text = "‹ 返回地图", width = 128, height = 40, fontSize = 14,
        borderRadius = 0, borderWidth = 1, borderColor = { 62, 92, 87, 255 },
        backgroundColor = { 17, 32, 35, 240 }, textColor = { 221, 230, 228, 255 }, boxShadow = false,
        position = "absolute", top = 18, left = 18,
        onClick = function() RoomView.Hide() end,
    }
    title_ = UI.Label {
        id = "roomTitle", text = titleText_, fontSize = 14, fontColor = { 221, 230, 228, 255 },
        backgroundColor = { 10, 22, 25, 210 }, padding = 8, pointerEvents = "none",
        position = "absolute", top = 22, left = 160,
    }
    timerLabel_ = UI.Label {
        id = "roomTimer", text = "", fontSize = 14, fontWeight = "bold",
        fontColor = { 224, 237, 235, 255 }, backgroundColor = { 10, 22, 25, 210 },
        paddingHorizontal = 10, paddingVertical = 8, pointerEvents = "none",
        position = "absolute", top = 18, right = 18,
    }

    hintLabel_ = UI.Label {
        text = mobile_ and "左侧摇杆移动 · 右侧滑动环视 · 靠近保险箱点击开启"
            or "WASD / 方向键移动 · 按住左键拖动环视 · 靠近保险箱按 E",
        fontSize = 11, fontColor = { 221, 230, 228, 235 }, backgroundColor = { 10, 22, 25, 190 },
        paddingHorizontal = 12, paddingVertical = 6, borderRadius = 4, pointerEvents = "none",
    }
    hintPanel_ = UI.Panel {
        id = "roomHint", position = "absolute", left = 0, right = 0, bottom = 24,
        alignItems = "center", pointerEvents = "none", children = { hintLabel_ },
    }

    promptLabel_ = UI.Label {
        id = "roomSafeState", text = "客房保险箱 · 待破解", fontSize = 13, fontWeight = "bold",
        fontColor = { 224, 237, 235, 255 }, pointerEvents = "none",
    }
    interactButton_ = UI.Button {
        id = "roomSafeButton", text = "破解保险箱", width = 148, height = 42, fontSize = 13,
        borderRadius = 0, backgroundColor = { 241, 184, 91, 255 }, textColor = { 24, 16, 4, 255 },
        hoverBackgroundColor = { 255, 204, 122, 255 }, pressedBackgroundColor = { 209, 156, 64, 255 },
        boxShadow = false, onClick = function() RoomView.Interact() end,
    }
    promptPanel_ = UI.Panel {
        id = "roomSafePrompt", position = "absolute", left = 0, right = 0, bottom = 96,
        alignItems = "center", pointerEvents = "box-none", visible = false, children = {
            UI.Panel {
                flexDirection = "row", alignItems = "center", gap = 14, paddingHorizontal = 18,
                paddingVertical = 12, borderWidth = 1, borderColor = { 241, 184, 91, 170 },
                backgroundColor = { 10, 22, 25, 235 }, children = { promptLabel_, interactButton_ },
            },
        },
    }

    local crosshair = UI.Panel {
        id = "roomCrosshair", position = "absolute", left = "50%", top = "50%", width = 6, height = 6,
        marginLeft = -3, marginTop = -3, borderRadius = 3, backgroundColor = { 255, 255, 255, 150 },
        pointerEvents = "none",
    }

    root_ = UI.Panel {
        id = "roomScreen", position = "absolute", top = 0, left = 0, right = 0, bottom = 0,
        backgroundColor = { 0, 0, 0, 0 }, visible = false, zIndex = 200, pointerEvents = "box-none",
        children = {
            UI.SafeAreaView {
                position = "absolute", top = 0, left = 0, right = 0, bottom = 0,
                nativeMenuInset = true, pointerEvents = "box-none",
                children = { title_, backButton, timerLabel_ },
            },
            crosshair,
            hintPanel_,
            promptPanel_,
        },
    }

    -- 虚拟摇杆：桌面端隐藏但保留 WASD；移动端显示。
    joystick_ = VirtualControls.CreateJoystick({
        position = Vector2(190, -200),
        alignment = { HA_LEFT, VA_BOTTOM },
        baseRadius = 96, knobRadius = 40, moveRadius = 62, deadZone = 0.14,
        opacity = 0.42, activeOpacity = 0.82, isPressCenter = true, pressRegionRadius = 220,
        keyBinding = "WASD", showKeyHints = false, alwaysShow = false,
    })
    joystick_:setVisible(false)
    joystick_:setEnabled(false)

    if mobile_ then
        lookArea_ = VirtualControls.CreateTouchLookArea({
            regionPreset = "right_half", sensitivity = 0.18,
            on_look = function(deltaYaw, deltaPitch)
                if not visible_ then return end
                yaw_ = yaw_ + deltaYaw
                pitch_ = Clamp(pitch_ + deltaPitch, -PITCH_LIMIT, PITCH_LIMIT)
            end,
            on_tap = function() RoomView.Interact() end,
        })
        lookArea_:setVisible(false)
        lookArea_:setEnabled(false)
    end

    interactButton_:SetVisible(false)
    print("[客房] 房卡客房界面已创建")
    return root_
end

function RoomView.Show()
    if not built_ then RoomView.Build() end
    if visible_ then return end
    visible_ = true

    EnsureScene()
    renderer:SetViewport(0, Viewport:new(scene_ --[[@as Scene]], camera_ --[[@as Camera]]))
    if mobile_ then
        prevShortSide_ = renderer:GetMaxRenderShortSide()
        renderer:SetMaxRenderShortSide(MOBILE_RENDER_SHORT_SIDE)
    end

    local uiRoot = UI.GetRoot()
    if uiRoot then uiRoot:SetStyle({ backgroundColor = UI_ROOT_TRANSPARENT }) end

    playerX_, playerZ_ = SPAWN_X, SPAWN_Z
    yaw_, pitch_ = 0.0, 0.0
    nearSafe_ = false
    promptCleared_ = false
    doorOpenTarget_ = isSafeCleared_() and 1.0 or 0.0
    doorOpen_ = doorOpenTarget_
    if doorPivot_ then doorPivot_.rotation = Quaternion(-68.0 * doorOpen_, Vector3.UP) end
    ApplyCamera()

    if joystick_ then
        joystick_:setVisible(true)
        joystick_:setEnabled(true)
    end
    if lookArea_ then
        lookArea_:setVisible(true)
        lookArea_:setEnabled(true)
    end
    if title_ then title_:SetText(titleText_) end
    if hintLabel_ then
        hintLabel_:SetText(mobile_ and "左侧摇杆移动 · 右侧滑动环视 · 靠近保险箱点击开启"
            or "WASD / 方向键移动 · 按住左键拖动环视 · 靠近保险箱按 E")
    end
    if promptPanel_ then promptPanel_:Hide() end
    if interactButton_ then interactButton_:SetVisible(false) end

    SetIdleFrameRate(false)
    idleTime_ = 0.0
    clock_ = 0.0
    RefreshTimer()
    if root_ then root_:Show() end
    print("[客房] 刷房卡进入 3D 客房")
end

---@param silent boolean?
function RoomView.Hide(silent)
    if not visible_ then return end
    visible_ = false
    if joystick_ then
        joystick_:setEnabled(false)
        joystick_:setVisible(false)
    end
    if lookArea_ then
        lookArea_:setEnabled(false)
        lookArea_:setVisible(false)
    end
    renderer:SetNumViewports(0)
    if mobile_ and prevShortSide_ > 0 then renderer:SetMaxRenderShortSide(prevShortSide_) end
    SetIdleFrameRate(false)
    local uiRoot = UI.GetRoot()
    if uiRoot then uiRoot:SetStyle({ backgroundColor = UI_ROOT_BG }) end
    if root_ then root_:Hide() end
    if not silent then onClose_() end
    print("[客房] 离开房卡客房")
end

function RoomView.IsVisible()
    return visible_
end

function RoomView.Interact()
    if not visible_ or not nearSafe_ then return end
    if isSafeCleared_() then return end
    onOpenSafe_()
end

---@param dt number
function RoomView.Update(dt)
    if not visible_ or not scene_ then return end
    clock_ = clock_ + dt
    idleTime_ = idleTime_ + dt

    -- 桌面端视角：按住左键拖动。移动端由 TouchLookArea 处理。
    if not mobile_ and input:GetMouseButtonDown(MOUSEB_LEFT) then
        yaw_ = yaw_ + input.mouseMoveX * MOUSE_SENSITIVITY
        pitch_ = Clamp(pitch_ + input.mouseMoveY * MOUSE_SENSITIVITY, -PITCH_LIMIT, PITCH_LIMIT)
        idleTime_ = 0.0
    end

    local moveForward, moveStrafe = 0.0, 0.0
    if joystick_ then
        moveStrafe = moveStrafe + joystick_.x
        moveForward = moveForward - joystick_.y
    end
    if input:GetKeyDown(KEY_UP) then moveForward = moveForward + 1 end
    if input:GetKeyDown(KEY_DOWN) then moveForward = moveForward - 1 end
    if input:GetKeyDown(KEY_LEFT) then moveStrafe = moveStrafe - 1 end
    if input:GetKeyDown(KEY_RIGHT) then moveStrafe = moveStrafe + 1 end

    local length = math.sqrt(moveForward * moveForward + moveStrafe * moveStrafe)
    if length > 1.0 then
        moveForward, moveStrafe = moveForward / length, moveStrafe / length
    end

    if length > 0.01 then
        local yawRad = math.rad(yaw_)
        local forwardX, forwardZ = math.sin(yawRad), math.cos(yawRad)
        local rightX, rightZ = math.cos(yawRad), -math.sin(yawRad)
        local dx = (forwardX * moveForward + rightX * moveStrafe) * MOVE_SPEED * dt
        local dz = (forwardZ * moveForward + rightZ * moveStrafe) * MOVE_SPEED * dt
        local limitX = ROOM_HALF_W - WALL_THICKNESS / 2 - PLAYER_RADIUS
        local limitZ = ROOM_HALF_D - WALL_THICKNESS / 2 - PLAYER_RADIUS
        local nextX = Clamp(playerX_ + dx, -limitX, limitX)
        if not Blocked(nextX, playerZ_) then playerX_ = nextX end
        local nextZ = Clamp(playerZ_ + dz, -limitZ, limitZ)
        if not Blocked(playerX_, nextZ) then playerZ_ = nextZ end
        ApplyCamera()
        idleTime_ = 0.0
    end

    -- 靠近保险箱才显示交互动作。
    local dxSafe, dzSafe = playerX_ - SAFE_FOCUS_X, playerZ_ - SAFE_FOCUS_Z
    nearSafe_ = dxSafe * dxSafe + dzSafe * dzSafe <= SAFE_INTERACT_DISTANCE * SAFE_INTERACT_DISTANCE
    RefreshPrompt()

    -- 搜空后柜门缓缓打开；同时保持密码键盘呼吸，作为可交互提示。
    doorOpenTarget_ = isSafeCleared_() and 1.0 or 0.0
    if math.abs(doorOpenTarget_ - doorOpen_) > 0.001 then
        local step = math.min(1.0, dt * 5.0)
        doorOpen_ = doorOpen_ + (doorOpenTarget_ - doorOpen_) * step
        if doorPivot_ then doorPivot_.rotation = Quaternion(-68.0 * doorOpen_, Vector3.UP) end
    end
    if keypadMat_ then
        local pulse = 0.55 + 0.45 * math.sin(clock_ * 2.6)
        keypadMat_:SetShaderParameter("MatEmissiveColor",
            Variant(Color(0.10 * pulse, 1.0 * pulse, 0.68 * pulse)))
    end

    timerRefresh_ = timerRefresh_ + dt
    if timerRefresh_ >= 0.25 then
        timerRefresh_ = 0
        RefreshTimer()
    end

    if mobile_ then
        local moving = joystick_ and joystick_.magnitude > 0.05
        if moving then
            idleTime_ = 0.0
            SetIdleFrameRate(false)
        elseif idleTime_ > IDLE_FPS_DELAY then
            SetIdleFrameRate(true)
        end
    end
end

return RoomView
