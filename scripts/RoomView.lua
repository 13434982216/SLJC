-- 经理室：从地图上的红色保险箱入口进入，是可自由走动的第一人称 3D 房间。
-- 桌面：按住左键拖动环视，WASD / 方向键移动，靠近保险箱或电脑按 E；
-- 移动端：左侧摇杆移动，右侧滑动环视，靠近后点「破解保险箱」。
-- 房间里的保险箱复用本局容器与既有破解流程，不新建奖励系统。
local UI = require("urhox-libs/UI")
local VirtualControls = require("urhox-libs/UI/VirtualControls")
local GameAudio = require("GameAudio")

local RoomView = {}

local ROOM_HALF_W, ROOM_HALF_D = 5.0, 6.0
local WALL_THICKNESS = 0.2
local EYE_HEIGHT = 1.62
local PLAYER_RADIUS = 0.28
local MOVE_SPEED = 3.0
local MOUSE_SENSITIVITY = 0.12
-- 触屏滑过一个屏幕短边时的旋转角度，与分辨率和像素比无关。
local TOUCH_LOOK_DEGREES = 180.0
local PITCH_LIMIT = 78.0
local SPAWN_X, SPAWN_Z = 0.0, -4.2
local SAFE_INTERACT_DISTANCE = 2.3

-- 反应堆总控制中心：比经理室更大的工业控制空间。
local REACTOR_HALF_W, REACTOR_HALF_D = 6.5, 8.0
local REACTOR_HEIGHT = 3.8
local REACTOR_SPAWN_X, REACTOR_SPAWN_Z = 0.0, -6.4

-- 发射指挥舱：发射工位旁的控制楼，正面整面落地窗直视火箭与发射塔。
local LAUNCH_HALF_W, LAUNCH_HALF_D = 7.0, 9.0
local LAUNCH_HEIGHT = 4.0
local LAUNCH_SPAWN_X, LAUNCH_SPAWN_Z = 0.0, -7.5

local UI_ROOT_BG = { 8, 9, 10, 255 }
local UI_ROOT_TRANSPARENT = { 0, 0, 0, 0 }

local MOBILE_RENDER_SHORT_SIDE = 640
local MOBILE_LAUNCH_RENDER_SHORT_SIDE = 512
local MOBILE_HIGHLIGHT_INTERVAL = 1 / 20
local MOBILE_IDLE_FPS = 30
local MOBILE_ACTIVE_FPS = 45
local IDLE_FPS_DELAY = 1.0
-- 首次进入经理室至少展示加载页的时长，避免资源很快时只闪一下。
local LOAD_MIN_SECONDS = 0.9

-- 房间内不可穿越的平面包围盒（门槛、床、书桌、沙发、保险箱）；用平面坐标避免额外物理组件。
local BLOCKERS = {
    { minX = -0.95, maxX = 0.95, minZ = 4.70, maxZ = 5.95 },    -- 主保险箱
    { minX = -3.40, maxX = -2.20, minZ = 4.70, maxZ = 5.95 },   -- 副保险箱
    { minX = -4.95, maxX = -3.90, minZ = 0.20, maxZ = 1.80 },   -- 大型武器箱
    { minX = 0.75, maxX = 3.15, minZ = 2.10, maxZ = 3.30 },     -- 大班台
    { minX = 1.50, maxX = 2.40, minZ = 2.80, maxZ = 3.60 },     -- 经理椅（收进大班台后方，避免堵住白大褂）
    { minX = 0.80, maxX = 1.60, minZ = 1.10, maxZ = 1.85 },     -- 客椅 A
    { minX = 2.30, maxX = 3.10, minZ = 1.10, maxZ = 1.85 },     -- 客椅 B
    { minX = -4.40, maxX = -1.90, minZ = -4.10, maxZ = -3.05 }, -- 沙发
    { minX = -4.15, maxX = -2.15, minZ = -2.80, maxZ = -1.85 }, -- 茶几
    { minX = 4.30, maxX = 4.95, minZ = 2.60, maxZ = 4.60 },     -- 书柜
    { minX = 4.30, maxX = 4.95, minZ = -2.85, maxZ = -0.75 },   -- 酒柜
    { minX = -4.65, maxX = -4.05, minZ = -5.45, maxZ = -4.85 }, -- 绿植 A
    { minX = 4.05, maxX = 4.65, minZ = -5.30, maxZ = -4.70 },   -- 绿植 B
}

-- 反应堆总控制中心的可走行区域：中央主控台、左右保险箱、右侧应急武器箱与两侧机柜。
---@type {minX:number, maxX:number, minZ:number, maxZ:number}[]
local REACTOR_BLOCKERS = {
    { minX = -2.45, maxX = 2.45, minZ = 5.85, maxZ = 7.70 },    -- 主控台
    { minX = -4.95, maxX = -3.85, minZ = 6.85, maxZ = 8.00 },   -- 反应堆主控保险箱
    { minX = 3.85, maxX = 4.95, minZ = 6.85, maxZ = 8.00 },     -- 备用保险箱
    { minX = 4.55, maxX = 5.45, minZ = 2.55, maxZ = 4.25 },     -- 应急武器箱
    { minX = -6.50, maxX = -5.55, minZ = -3.60, maxZ = 2.60 },  -- 左侧机柜
    { minX = 5.55, maxX = 6.50, minZ = -4.40, maxZ = 0.60 },    -- 右侧机柜
    { minX = 5.50, maxX = 6.50, minZ = 0.90, maxZ = 2.00 },     -- 可搜刮服务器机柜
    { minX = 5.10, maxX = 6.50, minZ = 7.40, maxZ = 8.00 },     -- 防辐射服柜
}

-- 发射指挥舱的可走行区域：主控台、两侧保险箱、武器箱、航天服柜与遥测机柜。
---@type {minX:number, maxX:number, minZ:number, maxZ:number}[]
local LAUNCH_BLOCKERS = {
    { minX = -2.55, maxX = 2.55, minZ = 6.15, maxZ = 7.75 },    -- 中央主控台
    { minX = -6.30, maxX = -5.20, minZ = 7.45, maxZ = 8.55 },   -- 主控保险箱
    { minX = 5.20, maxX = 6.30, minZ = 7.45, maxZ = 8.55 },     -- 备用保险箱
    { minX = 5.00, maxX = 6.05, minZ = 2.55, maxZ = 4.15 },     -- 应急武器箱
    { minX = -6.85, maxX = -5.95, minZ = 5.15, maxZ = 7.25 },   -- 航天服柜
    { minX = 5.45, maxX = 6.85, minZ = -3.10, maxZ = 0.85 },    -- 遥测服务器机柜
    { minX = -6.05, maxX = -5.05, minZ = -3.15, maxZ = -1.25 }, -- 左侧遥测工位
    { minX = -6.05, maxX = -5.05, minZ = -5.75, maxZ = -3.85 }, -- 左侧数据工位
    { minX = -3.85, maxX = -1.70, minZ = -7.20, maxZ = -6.00 }, -- 门口补给箱
}

-- 当前房间布局（经理室 / 总控中心），Configure 时由房卡房间数据决定。
local roomHalfW_, roomHalfD_ = ROOM_HALF_W, ROOM_HALF_D
local spawnX_, spawnZ_ = SPAWN_X, SPAWN_Z
---@type {minX:number, maxX:number, minZ:number, maxZ:number}[]
local blockers_ = BLOCKERS
local roomKey_ = "office"
local roomLabel_ = "经理室"
-- 发射指挥舱的窗外远景在 70 m 外，需要更远的裁剪距离；其他房间保持 60 m。
local roomFarClip_ = 60.0
local configuredKey_ = nil

local visible_, built_ = false, false
-- 使用控件库同一套原生平台判断；Web 壳无法识别时再用真实触点补判。
local mobile_ = false

---@type Scene?
local scene_ = nil
---@type Node?
local cameraNode_ = nil
---@type Camera?
local camera_ = nil
---@class RoomHighlight
---@field mat Material
---@field emissive Color
---@field baseDiffuse Color?
---@field unlit boolean?

---@class RoomTarget
---@field kind string "safe"|"computer"|"loot"
---@field chest number
---@field name string
---@field focusX number
---@field focusZ number
---@field doorPivot Node?
---@field open number
---@field openTarget number
---@field openAngle number
---@field openAxis Vector3
---@field actionLabel string?
---@field highlights RoomHighlight[]

---@type RoomTarget[]
local targets_ = {}
---@type RoomTarget?
local focusTarget_ = nil
---@type Material?
local screenMat_ = nil
---@type Color?
local screenPulse_ = nil
---@type integer[]
local safeChests_ = {}
local computerChest_ = 0
local weaponChest_ = 0
local coatChest_ = 0
local serverChest_ = 0

---@type Panel?
local root_ = nil
---@type Label?
local title_ = nil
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
---@type Panel?
local loadingPanel_ = nil
---@type Panel?
local loadingBar_ = nil
---@type Label?
local loadingPercentLabel_ = nil
---@type Label?
local loadingStatusLabel_ = nil
---@type Label?
local loadingTitleLabel_ = nil
---@type Label?
local loadingSubtitleLabel_ = nil
local loading_ = false
local loadStarted_ = 0.0
local loadPercent_ = 0

---@class RoomEntryOptions
---@field cardImage string?
---@field remaining number
---@field onSwipe fun(): boolean, number?
---@field onCancel fun()|nil
---@field onEnter fun()

local entryActive_ = false
local entryState_ = "waiting"
local entryTimer_ = 0.0
---@type RoomEntryOptions?
local entryOptions_ = nil
---@type Panel?
local entryPanel_ = nil
---@type Panel?
local entryDoorLeft_ = nil
---@type Panel?
local entryDoorRight_ = nil
---@type Panel?
local entryCard_ = nil
---@type Panel?
local entryLed_ = nil
---@type Label?
local entryStatusLabel_ = nil
---@type Label?
local entryRemainLabel_ = nil
---@type Label?
local entryTitleLabel_ = nil
---@type Label?
local entrySubtitleLabel_ = nil
---@type Button?
local entryButton_ = nil
local StartEntrySwipe, HideEntry, UpdateEntry

---@type VirtualJoystick?
local joystick_ = nil
---@type number?
local lookPointer_ = nil
---@type Node?
local inputEvents_ = nil

local onClose_ = function() end
local onOpenSafe_ = function(chest) end
local onOpenComputer_ = function(chest) end
local onOpenLoot_ = function(chest) end
---@type fun(chest: number): boolean
local isSafeCleared_ = function(chest) return false end
---@type fun(chest: number): boolean
local isSafeSearched_ = function(chest) return false end
---@type fun(chest: number): boolean
local isSafeOpened_ = function(chest) return false end
---@type fun(chest: number): boolean
local isComputerUnlocked_ = function(chest) return false end
---@type fun(chest: number): boolean
local isLootOpened_ = function(chest) return false end

local titleText_ = "行政楼 · 经理室"
local playerX_, playerZ_ = SPAWN_X, SPAWN_Z
local yaw_, pitch_ = 0.0, 0.0
-- 视角/位置变化只标记脏，由 Update 统一写回相机；滑动环视即使没移动也必须生效。
local cameraDirty_ = true
local promptState_ = ""
local clock_, nextHighlightAt_ = 0.0, 0.0

-- 3D 视口按“房间会话”复用：同一局内反复开关容器只切换视口，
-- 不反复改 SetMaxRenderShortSide（那会重建后台渲染目标，移动端表现为退出容器卡顿）。
---@type Viewport?
local sceneView_ = nil
local viewportAttached_ = false
local renderScaleApplied_ = false
local savedShortSide_ = 0
local savedViewMask_ = 0xFFFFFFFF

local prevMaxFps_ = 0
local fpsLimited_ = false
local fpsConfigured_ = false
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
        print("[经理室] 材质缺失，使用备用纯色：" .. uri)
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

local function AddSphere(parent, name, size, pos, mat)
    return AddModel(parent, cache:GetResource("Model", "Models/Sphere.mdl"), name, size, pos, mat)
end

-- 相同模型、相同材质的重复小物件合并成 StaticModelGroup，减少移动端 draw call。
---@param parent Node
---@param name string
---@param modelPath string
---@param mat Material
---@param instances {pos: Vector3, scale: Vector3, rot: Quaternion?}[]
local function AddInstances(parent, name, modelPath, mat, instances)
    if #instances == 0 then return end
    local groupNode = parent:CreateChild(name)
    local group = groupNode:CreateComponent("StaticModelGroup")
    group.model = cache:GetResource("Model", modelPath)
    group.material = mat
    group.castShadows = false
    for index, instance in ipairs(instances) do
        local node = groupNode:CreateChild(name .. "I" .. index)
        node.position = instance.pos
        node.scale = instance.scale
        if instance.rot then node.rotation = instance.rot end
        group:AddInstanceNode(node)
    end
end

-- 屏幕界面材质：不受灯光影响、直接显示生成的界面图，避免暗房间把屏幕压黑。
---@param uri string
---@return Material?
local function ScreenUIMaterial(uri)
    local texture = cache:GetResource("Texture2D", uri)
    if not texture then
        print("[总控中心] 屏幕贴图缺失：" .. uri)
        return nil
    end
    local mat = Material:new()
    mat:SetTechnique(0, cache:GetResource("Technique", "Techniques/DiffUnlit.xml"))
    mat:SetTexture(TU_DIFFUSE, texture)
    -- DiffUnlit 默认 MatDiffColor 是 0.6，会压暗贴图，这里必须设成纯白。
    mat:SetShaderParameter("MatDiffColor", Variant(Color(1.0, 1.0, 1.0, 1.0)))
    mat.cullMode = CULL_NONE
    return mat
end

-- 在屏幕前方贴一块显示界面图的四边形：本地 XY 平面、正面朝 -Z，贴图不镜像。
---@param parent Node
---@param name string
---@param width number
---@param height number
---@param pos Vector3
---@param rot Quaternion?
---@param mat Material
---@param localZ number
---@return Node
local function AddScreenQuad(parent, name, width, height, pos, rot, mat, localZ)
    local node = parent:CreateChild(name)
    node.position = pos
    if rot then node.rotation = rot end
    local geo = node:CreateComponent("CustomGeometry")
    geo:BeginGeometry(0, TRIANGLE_LIST)
    local hw, hh = width / 2, height / 2
    ---@param x number
    ---@param y number
    ---@param u number
    ---@param v number
    local function AddVertex(x, y, u, v)
        geo:DefineVertex(Vector3(x, y, localZ))
        geo:DefineNormal(Vector3(0, 0, -1))
        geo:DefineTexCoord(Vector2(u, v))
    end
    -- 左下 - 右下 - 右上，左下 - 右上 - 左上；UV 原点在左上。
    AddVertex(-hw, -hh, 0, 1)
    AddVertex(hw, -hh, 1, 1)
    AddVertex(hw, hh, 1, 0)
    AddVertex(-hw, -hh, 0, 1)
    AddVertex(hw, hh, 1, 0)
    AddVertex(-hw, hh, 0, 0)
    geo:Commit()
    geo:SetMaterial(mat)
    geo.castShadows = false
    return node
end

-- 按原保险箱图片搭建：墨绿柜体、上下铜饰条、中央铜面板、绿色屏幕与圆盘密码锁。
---@param scene Scene
---@param name string
---@param x number
---@param z number
---@param bodyMat Material
---@param copperMat Material
---@param brassMat Material
---@param screenMat Material
---@param cavityMat Material
---@param metalMat Material
---@param lootMat Material
---@return Node
local function BuildSafe(scene, name, x, z, bodyMat, copperMat, brassMat, screenMat, cavityMat, metalMat, lootMat)
    local width, height, depth = 1.0, 1.45, 0.85
    local baseY = 0.12
    local centerY = baseY + height / 2
    local frontZ = z - depth / 2

    AddBox(scene, name .. "Back", Vector3(width, height, 0.08),
        Vector3(x, centerY, z + depth / 2 - 0.04), bodyMat)
    AddBox(scene, name .. "Left", Vector3(0.08, height, depth),
        Vector3(x - width / 2 + 0.04, centerY, z), bodyMat)
    AddBox(scene, name .. "Right", Vector3(0.08, height, depth),
        Vector3(x + width / 2 - 0.04, centerY, z), bodyMat)
    AddBox(scene, name .. "Top", Vector3(width, 0.08, depth), Vector3(x, baseY + height - 0.04, z), bodyMat)
    AddBox(scene, name .. "Bottom", Vector3(width, 0.08, depth), Vector3(x, baseY + 0.04, z), bodyMat)
    AddBox(scene, name .. "Cavity", Vector3(width - 0.20, height - 0.20, 0.05),
        Vector3(x, centerY, z + depth / 2 - 0.12), cavityMat)
    AddBox(scene, name .. "Shelf", Vector3(width - 0.26, 0.04, depth - 0.30),
        Vector3(x, baseY + 0.52, z - 0.02), metalMat)
    for index, corner in ipairs({ { -1, -1 }, { 1, -1 }, { -1, 1 }, { 1, 1 } }) do
        AddBox(scene, name .. "Foot" .. index, Vector3(0.14, 0.12, 0.14),
            Vector3(x + corner[1] * (width / 2 - 0.10), 0.06, z + corner[2] * (depth / 2 - 0.10)), metalMat)
    end
    -- 柜内物资只是视觉点缀，真实掉落仍走破解后的搜刮界面。
    AddBox(scene, name .. "LootA", Vector3(0.38, 0.22, 0.26), Vector3(x - 0.16, baseY + 0.65, z - 0.05), lootMat)
    AddBox(scene, name .. "LootB", Vector3(0.28, 0.18, 0.22), Vector3(x + 0.22, baseY + 0.63, z + 0.02), lootMat)
    AddBox(scene, name .. "LootC", Vector3(0.30, 0.24, 0.24), Vector3(x + 0.04, baseY + 0.16, z), metalMat)

    -- 柜门挂在左侧铰链上；正面细节都挂到门上，开门时一起转出去。
    local pivot = scene:CreateChild(name .. "DoorPivot")
    pivot.position = Vector3(x - width / 2 + 0.02, centerY, frontZ - 0.04)
    local doorX = width / 2
    AddBox(pivot, name .. "Door", Vector3(width, height, 0.08), Vector3(doorX, 0, 0), bodyMat)
    AddBox(pivot, name .. "BandTop", Vector3(width + 0.02, 0.06, 0.10),
        Vector3(doorX, height / 2 - 0.10, -0.03), copperMat)
    AddBox(pivot, name .. "BandBottom", Vector3(width + 0.02, 0.06, 0.10),
        Vector3(doorX, -height / 2 + 0.13, -0.03), copperMat)
    AddBox(pivot, name .. "Panel", Vector3(0.30, 0.94, 0.05), Vector3(doorX, 0.02, -0.06), copperMat)
    AddBox(pivot, name .. "ScreenFrame", Vector3(0.30, 0.20, 0.02), Vector3(doorX, 0.31, -0.10), brassMat)
    AddBox(pivot, name .. "Screen", Vector3(0.24, 0.15, 0.02), Vector3(doorX, 0.31, -0.115), screenMat)
    AddBox(pivot, name .. "Slot", Vector3(0.05, 0.07, 0.02), Vector3(doorX, 0.13, -0.10), metalMat)
    AddCylinder(pivot, name .. "Dial", Vector3(0.30, 0.07, 0.30), Vector3(doorX, -0.02, -0.12), brassMat,
        Quaternion(90, 0, 0))
    AddBox(pivot, name .. "Handle", Vector3(0.24, 0.28, 0.04), Vector3(doorX, -0.35, -0.07), copperMat)
    AddBox(pivot, name .. "Label", Vector3(0.18, 0.09, 0.02), Vector3(doorX + 0.28, 0.16, -0.075), brassMat)
    return pivot
end

---@param scene Scene
local function BuildScene(scene)
    roomHalfW_, roomHalfD_ = ROOM_HALF_W, ROOM_HALF_D
    spawnX_, spawnZ_ = SPAWN_X, SPAWN_Z
    blockers_ = BLOCKERS
    roomFarClip_ = 60.0
    local zone = scene:CreateChild("RoomZone"):CreateComponent("Zone")
    zone.boundingBox = BoundingBox(Vector3(-30, -30, -30), Vector3(30, 30, 30))
    zone.backgroundColor = Color(0.02, 0.025, 0.03)
    -- 室内没有天空球，用平坦环境光托底，再靠房间里的点光塑造层次。
    zone.ambientSource = AMBIENT_COLOR
    zone.ambientColor = Color(0.18, 0.16, 0.15)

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
    local rugMat = Pbr(Color(0.30, 0.10, 0.10), 0.0, 0.95)
    local darkMetal = Pbr(Color(0.07, 0.08, 0.09), 0.35, 0.55)
    local midMetal = Pbr(Color(0.14, 0.15, 0.17), 0.45, 0.48)
    local brightMetal = Pbr(Color(0.42, 0.44, 0.47), 0.75, 0.30)
    local cavityMat = Pbr(Color(0.035, 0.04, 0.045), 0.1, 0.9)
    local goldMat = Pbr(Color(0.55, 0.42, 0.14), 0.7, 0.35, Color(0.35, 0.24, 0.06))
    -- 两个保险箱各自持有独立的柜体材质，方便分别做可搜刮高亮。
    local mainSafeBodyMat = Pbr(Color(0.045, 0.075, 0.065), 0.25, 0.55)
    local sideSafeBodyMat = Pbr(Color(0.045, 0.075, 0.065), 0.25, 0.55)
    local copperMat = Pbr(Color(0.42, 0.27, 0.16), 0.8, 0.40, Color(0.06, 0.03, 0.015))
    screenMat_ = Pbr(Color(0.05, 0.16, 0.13), 0.2, 0.4, Color(0.12, 0.95, 0.62))
    screenPulse_ = nil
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

    -- 经理室：深色实木、真皮与黄铜收边，配大理石台面和夜景落地窗。
    local marbleMat = Pbr(Color(0.86, 0.83, 0.78), 0.05, 0.22)
    local brassMat = Pbr(Color(0.72, 0.55, 0.24), 0.9, 0.28, Color(0.12, 0.09, 0.03))
    local mahoganyMat = Pbr(Color(0.20, 0.11, 0.07), 0.0, 0.45)
    local nightGlassMat = Pbr(Color(0.02, 0.05, 0.09), 0.1, 0.12, Color(0.03, 0.09, 0.16))
    local plantMat = Pbr(Color(0.09, 0.27, 0.13), 0.0, 0.85)
    local paperMat = Pbr(Color(0.88, 0.86, 0.80), 0.0, 0.9)
    local bottleGreenMat = Pbr(Color(0.06, 0.20, 0.10), 0.2, 0.18)
    local bottleAmberMat = Pbr(Color(0.35, 0.18, 0.05), 0.2, 0.18)

    -- 大班台下铺深红地毯，四边压黄铜条。
    AddBox(scene, "OfficeRug", Vector3(4.4, 0.04, 3.8), Vector3(2.1, 0.02, 1.9), rugMat)
    AddBox(scene, "RugTrimFront", Vector3(4.4, 0.02, 0.06), Vector3(2.1, 0.045, 0.03), brassMat)
    AddBox(scene, "RugTrimBack", Vector3(4.4, 0.02, 0.06), Vector3(2.1, 0.045, 3.77), brassMat)
    AddBox(scene, "RugTrimLeft", Vector3(0.06, 0.02, 3.8), Vector3(-0.07, 0.045, 1.9), brassMat)
    AddBox(scene, "RugTrimRight", Vector3(0.06, 0.02, 3.8), Vector3(4.27, 0.045, 1.9), brassMat)

    -- 大班台：实木台面 + 真皮书写垫 + 黄铜边线。
    local deskX, deskZ = 1.95, 2.7
    AddBox(scene, "DeskTop", Vector3(2.4, 0.10, 1.1), Vector3(deskX, 0.78, deskZ), mahoganyMat)
    AddBox(scene, "DeskLeatherInlay", Vector3(2.2, 0.02, 0.8), Vector3(deskX, 0.845, deskZ), leatherMat)
    AddBox(scene, "DeskPedestalL", Vector3(0.62, 0.74, 0.92), Vector3(deskX - 0.82, 0.37, deskZ), mahoganyMat)
    AddBox(scene, "DeskPedestalR", Vector3(0.62, 0.74, 0.92), Vector3(deskX + 0.82, 0.37, deskZ), mahoganyMat)
    AddBox(scene, "DeskBrassEdge", Vector3(2.36, 0.03, 0.05), Vector3(deskX, 0.735, deskZ - 0.53), brassMat)
    AddBox(scene, "DeskFrontPanel", Vector3(2.2, 0.34, 0.06), Vector3(deskX, 0.52, deskZ - 0.50), mahoganyMat)

    -- 桌面陈设：笔记本、文件、笔筒与台灯。笔记本走游戏原有的电脑摩斯解密流程。
    local laptop = scene:CreateChild("RoomLaptop")
    laptop.position = Vector3(2.20, 0.85, 2.55)
    local laptopBodyMat = Pbr(Color(0.42, 0.44, 0.47), 0.75, 0.30)
    AddBox(laptop, "LaptopBase", Vector3(0.54, 0.03, 0.36), Vector3(0, 0, 0), laptopBodyMat)
    AddBox(laptop, "LaptopKeys", Vector3(0.46, 0.012, 0.28), Vector3(0, 0.02, -0.02),
        Pbr(Color(0.05, 0.07, 0.08), 0.2, 0.6))
    AddBox(laptop, "LaptopScreen", Vector3(0.54, 0.34, 0.02), Vector3(0, 0.19, 0.16),
        screenMat_, Quaternion(-20, 0, 0))
    AddBox(laptop, "LaptopLogo", Vector3(0.08, 0.08, 0.01), Vector3(0, 0, -0.185), brassMat)
    AddBox(scene, "DeskPaperA", Vector3(0.30, 0.012, 0.22), Vector3(deskX - 0.62, 0.855, deskZ + 0.12), paperMat)
    AddBox(scene, "DeskPaperB", Vector3(0.28, 0.012, 0.20), Vector3(deskX - 0.60, 0.868, deskZ + 0.10), paperMat,
        Quaternion(0, 8, 0))
    AddCylinder(scene, "DeskPenCup", Vector3(0.10, 0.16, 0.10), Vector3(deskX - 0.95, 0.88, deskZ - 0.22), brassMat)
    AddCylinder(scene, "DeskLampBase", Vector3(0.20, 0.03, 0.20), Vector3(deskX - 0.95, 0.85, deskZ + 0.25), brassMat)
    AddCylinder(scene, "DeskLampStem", Vector3(0.035, 0.42, 0.035), Vector3(deskX - 0.95, 1.06, deskZ + 0.25), brassMat)
    AddCylinder(scene, "DeskLampShade", Vector3(0.32, 0.18, 0.32), Vector3(deskX - 0.95, 1.30, deskZ + 0.25),
        Pbr(Color(0.85, 0.74, 0.52), 0.1, 0.5, Color(0.9, 0.7, 0.42)))

    -- 经理高背皮椅与两把客椅。
    local chairX, chairZ = 1.95, 3.05
    AddBox(scene, "ExecChairSeat", Vector3(0.76, 0.12, 0.72), Vector3(chairX, 0.54, chairZ), leatherMat)
    AddBox(scene, "ExecChairBack", Vector3(0.76, 1.08, 0.16), Vector3(chairX, 1.08, chairZ + 0.36), leatherMat)
    AddBox(scene, "ExecChairHeadrest", Vector3(0.56, 0.22, 0.14), Vector3(chairX, 1.66, chairZ + 0.37), leatherMat)
    AddBox(scene, "ExecChairArmL", Vector3(0.10, 0.14, 0.68), Vector3(chairX - 0.42, 0.68, chairZ), brassMat)
    AddBox(scene, "ExecChairArmR", Vector3(0.10, 0.14, 0.68), Vector3(chairX + 0.42, 0.68, chairZ), brassMat)
    AddCylinder(scene, "ExecChairPost", Vector3(0.10, 0.44, 0.10), Vector3(chairX, 0.24, chairZ), brightMetal)
    AddCylinder(scene, "ExecChairBase", Vector3(0.66, 0.05, 0.66), Vector3(chairX, 0.06, chairZ), brightMetal)
    for index, gx in ipairs({ 1.20, 2.70 }) do
        AddBox(scene, "GuestSeat" .. index, Vector3(0.70, 0.12, 0.66), Vector3(gx, 0.50, 1.45), leatherMat)
        AddBox(scene, "GuestBack" .. index, Vector3(0.70, 0.62, 0.14), Vector3(gx, 0.84, 1.15), leatherMat)
        for leg, offset in ipairs({ { -0.28, 1.30 }, { 0.28, 1.30 }, { -0.28, 1.62 }, { 0.28, 1.62 } }) do
            AddBox(scene, "GuestLeg" .. index .. "_" .. leg, Vector3(0.06, 0.50, 0.06),
                Vector3(gx + offset[1], 0.25, offset[2]), brassMat)
        end
    end

    -- 左侧真皮沙发、大理石茶几与黄铜落地灯。
    local sofaX, sofaZ = -3.15, -3.55
    AddBox(scene, "SofaBase", Vector3(2.4, 0.48, 0.95), Vector3(sofaX, 0.32, sofaZ), leatherMat)
    AddBox(scene, "SofaBack", Vector3(2.4, 0.98, 0.22), Vector3(sofaX, 0.84, sofaZ - 0.37), leatherMat)
    AddBox(scene, "SofaArmA", Vector3(0.22, 0.64, 0.95), Vector3(sofaX - 1.09, 0.56, sofaZ), leatherMat)
    AddBox(scene, "SofaArmB", Vector3(0.22, 0.64, 0.95), Vector3(sofaX + 1.09, 0.56, sofaZ), leatherMat)
    AddBox(scene, "SofaCushionA", Vector3(1.05, 0.14, 0.80), Vector3(sofaX - 0.55, 0.60, sofaZ + 0.02),
        Pbr(Color(0.34, 0.09, 0.09), 0.0, 0.7))
    AddBox(scene, "SofaCushionB", Vector3(1.05, 0.14, 0.80), Vector3(sofaX + 0.55, 0.60, sofaZ + 0.02),
        Pbr(Color(0.34, 0.09, 0.09), 0.0, 0.7))
    AddBox(scene, "CoffeeTableTop", Vector3(1.8, 0.08, 0.95), Vector3(sofaX, 0.44, sofaZ + 1.25), marbleMat)
    AddBox(scene, "CoffeeTableShelf", Vector3(1.5, 0.05, 0.72), Vector3(sofaX, 0.16, sofaZ + 1.25), mahoganyMat)
    for index, corner in ipairs({ { -0.78, -0.35 }, { 0.78, -0.35 }, { -0.78, 0.35 }, { 0.78, 0.35 } }) do
        AddBox(scene, "CoffeeLeg" .. index, Vector3(0.06, 0.40, 0.06),
            Vector3(sofaX + corner[1], 0.22, sofaZ + 1.25 + corner[2]), brassMat)
    end
    AddCylinder(scene, "FloorLampBase", Vector3(0.36, 0.04, 0.36), Vector3(-4.42, 0.03, -1.55), brassMat)
    AddCylinder(scene, "FloorLampPole", Vector3(0.05, 1.7, 0.05), Vector3(-4.42, 0.88, -1.55), brassMat)
    AddCylinder(scene, "FloorLampShade", Vector3(0.46, 0.32, 0.46), Vector3(-4.42, 1.80, -1.55),
        Pbr(Color(0.85, 0.74, 0.52), 0.1, 0.5, Color(0.8, 0.62, 0.36)))

    -- 左侧落地窗：黄铜分格 + 深蓝夜景。
    AddBox(scene, "WindowGlass", Vector3(0.03, 2.35, 4.9), Vector3(-4.88, 1.60, 0.70), nightGlassMat)
    AddBox(scene, "WindowFrameT", Vector3(0.10, 0.14, 5.05), Vector3(-4.83, 2.84, 0.70), mahoganyMat)
    AddBox(scene, "WindowFrameB", Vector3(0.10, 0.14, 5.05), Vector3(-4.83, 0.40, 0.70), mahoganyMat)
    AddBox(scene, "WindowFrameL", Vector3(0.10, 2.58, 0.14), Vector3(-4.83, 1.62, -1.78), mahoganyMat)
    AddBox(scene, "WindowFrameR", Vector3(0.10, 2.58, 0.14), Vector3(-4.83, 1.62, 3.18), mahoganyMat)
    AddBox(scene, "WindowMullionA", Vector3(0.06, 2.35, 0.05), Vector3(-4.84, 1.60, -0.05), brassMat)
    AddBox(scene, "WindowMullionB", Vector3(0.06, 2.35, 0.05), Vector3(-4.84, 1.60, 1.45), brassMat)
    AddBox(scene, "WindowRail", Vector3(0.06, 0.05, 4.9), Vector3(-4.84, 1.60, 0.70), brassMat)
    -- 窗外城市灯火：共用同一材质与尺寸，合并成一组实例渲染。
    local cityLightMat = Pbr(Color(1.0, 0.78, 0.40), 0.0, 0.4, Color(1.5, 0.95, 0.40))
    ---@type number[][]
    local cityLights = { { -2.0, 0.7 }, { -1.5, 1.2 }, { -0.9, 0.5 }, { -0.3, 1.6 }, { 0.4, 0.9 },
        { 1.0, 1.9 }, { 1.6, 0.6 }, { 2.1, 1.3 }, { 0.2, 2.2 }, { -1.2, 2.0 }, { 1.9, 2.3 }, { -0.6, 0.3 } }
    ---@type {pos: Vector3, scale: Vector3}[]
    local cityLightInstances = {}
    for _, light in ipairs(cityLights) do
        cityLightInstances[#cityLightInstances + 1] = {
            pos = Vector3(-4.86, 0.4 + light[2], 0.7 + light[1]),
            scale = Vector3(0.02, 0.06, 0.06),
        }
    end
    AddInstances(scene, "CityLights", "Models/Box.mdl", cityLightMat, cityLightInstances)

    -- 右侧开放式书柜与酒柜。
    local bookX, bookZ = 4.60, 3.60
    AddBox(scene, "BookcaseBack", Vector3(0.06, 2.2, 1.9), Vector3(bookX + 0.21, 1.10, bookZ), mahoganyMat)
    AddBox(scene, "BookcaseSideA", Vector3(0.48, 2.2, 0.06), Vector3(bookX, 1.10, bookZ - 0.92), mahoganyMat)
    AddBox(scene, "BookcaseSideB", Vector3(0.48, 2.2, 0.06), Vector3(bookX, 1.10, bookZ + 0.92), mahoganyMat)
    AddBox(scene, "BookcaseTop", Vector3(0.48, 0.07, 1.9), Vector3(bookX, 2.16, bookZ), mahoganyMat)
    AddBox(scene, "BookcaseBottom", Vector3(0.48, 0.07, 1.9), Vector3(bookX, 0.035, bookZ), mahoganyMat)
    for row = 1, 3 do
        AddBox(scene, "BookShelf" .. row, Vector3(0.44, 0.04, 1.8), Vector3(bookX, 0.56 * row, bookZ), brassMat)
    end
    ---@type Material[]
    local bookMats = {
        Pbr(Color(0.50, 0.08, 0.08), 0.0, 0.75),
        Pbr(Color(0.08, 0.22, 0.34), 0.0, 0.75),
        Pbr(Color(0.42, 0.30, 0.10), 0.0, 0.75),
        Pbr(Color(0.18, 0.30, 0.18), 0.0, 0.75),
    }
    ---@type {pos: Vector3, scale: Vector3}[][]
    local bookInstances = { {}, {}, {}, {} }
    for row = 1, 3 do
        for slot = 1, 5 do
            local colorIndex = (row + slot) % 4 + 1
            bookInstances[colorIndex][#bookInstances[colorIndex] + 1] = {
                pos = Vector3(bookX - 0.02, 0.56 * row + 0.17, bookZ - 0.70 + (slot - 1) * 0.19),
                scale = Vector3(0.26, 0.30, 0.10),
            }
        end
    end
    for colorIndex, instances in ipairs(bookInstances) do
        AddInstances(scene, "Books" .. colorIndex, "Models/Box.mdl", bookMats[colorIndex], instances)
    end

    local wineX, wineZ = 4.62, -1.80
    AddBox(scene, "WineBack", Vector3(0.06, 1.75, 2.0), Vector3(wineX + 0.19, 0.90, wineZ), mahoganyMat)
    AddBox(scene, "WineSideA", Vector3(0.44, 1.75, 0.06), Vector3(wineX, 0.90, wineZ - 0.97), mahoganyMat)
    AddBox(scene, "WineSideB", Vector3(0.44, 1.75, 0.06), Vector3(wineX, 0.90, wineZ + 0.97), mahoganyMat)
    AddBox(scene, "WineTop", Vector3(0.44, 0.08, 1.94), Vector3(wineX, 1.74, wineZ), marbleMat)
    AddBox(scene, "WineBottom", Vector3(0.44, 0.08, 1.94), Vector3(wineX, 0.04, wineZ), mahoganyMat)
    AddBox(scene, "WineShelf1", Vector3(0.40, 0.04, 1.9), Vector3(wineX, 0.62, wineZ), brassMat)
    AddBox(scene, "WineShelf2", Vector3(0.40, 0.04, 1.9), Vector3(wineX, 1.20, wineZ), brassMat)
    ---@type {pos: Vector3, scale: Vector3}[]
    local greenBottles, amberBottles = {}, {}
    for row = 1, 2 do
        for slot = 1, 6 do
            local pos = Vector3(wineX - 0.02, 0.58 * row + 0.23, wineZ - 0.78 + (slot - 1) * 0.31)
            if (row + slot) % 2 == 0 then
                greenBottles[#greenBottles + 1] = { pos = pos, scale = Vector3(0.09, 0.34, 0.09) }
            else
                amberBottles[#amberBottles + 1] = { pos = pos, scale = Vector3(0.09, 0.34, 0.09) }
            end
        end
    end
    AddInstances(scene, "WineBottlesGreen", "Models/Cylinder.mdl", bottleGreenMat, greenBottles)
    AddInstances(scene, "WineBottlesAmber", "Models/Cylinder.mdl", bottleAmberMat, amberBottles)

    -- 角落绿植与墙面画作。
    local function AddPlant(x, z, scale)
        AddCylinder(scene, "PlantPot_" .. x, Vector3(0.48, 0.5, 0.48), Vector3(x, 0.25, z), brassMat)
        AddSphere(scene, "PlantFoliageA_" .. x, Vector3(0.9 * scale, 1.15 * scale, 0.9 * scale),
            Vector3(x, 1.25 * scale, z), plantMat)
        AddSphere(scene, "PlantFoliageB_" .. x, Vector3(0.6 * scale, 0.8 * scale, 0.6 * scale),
            Vector3(x + 0.18, 0.85 * scale, z - 0.12), plantMat)
    end
    AddPlant(-4.35, -5.15, 1.0)
    AddPlant(4.35, -5.0, 0.9)
    AddBox(scene, "ArtFrameBack", Vector3(1.7, 0.95, 0.06), Vector3(0, 2.62, 5.86), brassMat)
    AddBox(scene, "ArtCanvasBack", Vector3(1.5, 0.78, 0.03), Vector3(0, 2.62, 5.83),
        Pbr(Color(0.06, 0.12, 0.19), 0.0, 0.55))
    AddBox(scene, "ArtFrameRight", Vector3(0.06, 1.1, 1.7), Vector3(4.86, 1.95, 0.8), brassMat)
    AddBox(scene, "ArtCanvasRight", Vector3(0.03, 0.9, 1.5), Vector3(4.83, 1.95, 0.8),
        Pbr(Color(0.16, 0.08, 0.06), 0.0, 0.55))

    -- 天花板：黄铜主灯与四周暖光灯槽。
    AddBox(scene, "CeilingPlate", Vector3(1.5, 0.06, 1.5), Vector3(0, 3.16, 0), brassMat)
    AddBox(scene, "CeilingGlow", Vector3(1.15, 0.03, 1.15), Vector3(0, 3.11, 0), lampMat)
    AddBox(scene, "CoveLeft", Vector3(0.06, 0.04, 11.2), Vector3(-4.72, 3.10, 0), lampMat)
    AddBox(scene, "CoveRight", Vector3(0.06, 0.04, 11.2), Vector3(4.72, 3.10, 0), lampMat)
    AddBox(scene, "CoveFront", Vector3(9.2, 0.04, 0.06), Vector3(0, 3.10, -5.72), lampMat)
    AddBox(scene, "CoveBack", Vector3(9.2, 0.04, 0.06), Vector3(0, 3.10, 5.72), lampMat)

    -- 两个按原保险箱图片搭建的保险箱：主箱在中间，副箱在左侧；各对应一个独立容器。
    local mainPivot = BuildSafe(scene, "RoomSafeMain", 0.0, 5.35,
        mainSafeBodyMat, copperMat, brassMat, screenMat_, cavityMat, midMetal, goldMat)
    local sidePivot = BuildSafe(scene, "RoomSafeSide", -2.80, 5.35,
        sideSafeBodyMat, copperMat, brassMat, screenMat_, cavityMat, midMetal, goldMat)

    -- 大型武器箱：放在左侧落地窗下，打开箱盖后能看到内部枪械槽位。
    local caseX, caseZ = -4.36, 1.0
    local caseBodyMat = Pbr(Color(0.06, 0.10, 0.08), 0.3, 0.5)
    local caseTrimMat = Pbr(Color(0.20, 0.23, 0.19), 0.65, 0.38)
    AddBox(scene, "WeaponCaseBody", Vector3(0.62, 0.30, 1.6), Vector3(caseX, 0.17, caseZ), caseBodyMat)
    AddBox(scene, "WeaponCaseBandA", Vector3(0.66, 0.06, 0.10), Vector3(caseX, 0.20, caseZ - 0.62), caseTrimMat)
    AddBox(scene, "WeaponCaseBandB", Vector3(0.66, 0.06, 0.10), Vector3(caseX, 0.20, caseZ + 0.62), caseTrimMat)
    AddBox(scene, "WeaponCaseHandleA", Vector3(0.05, 0.06, 0.22), Vector3(caseX + 0.32, 0.18, caseZ - 0.45), brassMat)
    AddBox(scene, "WeaponCaseHandleB", Vector3(0.05, 0.06, 0.22), Vector3(caseX + 0.32, 0.18, caseZ + 0.45), brassMat)
    for index, corner in ipairs({ { -1, -1 }, { 1, -1 }, { -1, 1 }, { 1, 1 } }) do
        AddBox(scene, "WeaponCaseFoot" .. index, Vector3(0.10, 0.06, 0.10),
            Vector3(caseX + corner[1] * 0.24, 0.03, caseZ + corner[2] * 0.70), caseTrimMat)
    end
    AddBox(scene, "WeaponCaseFoam", Vector3(0.52, 0.04, 1.48), Vector3(caseX, 0.33, caseZ), cavityMat)
    AddBox(scene, "WeaponCaseRifle", Vector3(0.18, 0.06, 0.98), Vector3(caseX + 0.06, 0.37, caseZ - 0.10), midMetal)
    AddBox(scene, "WeaponCaseStock", Vector3(0.16, 0.05, 0.22), Vector3(caseX + 0.06, 0.37, caseZ + 0.58), midMetal)
    AddBox(scene, "WeaponCaseMagA", Vector3(0.14, 0.10, 0.10), Vector3(caseX - 0.16, 0.40, caseZ - 0.38), goldMat)
    AddBox(scene, "WeaponCaseMagB", Vector3(0.14, 0.10, 0.10), Vector3(caseX - 0.16, 0.40, caseZ - 0.20), goldMat)
    local weaponLid = scene:CreateChild("WeaponCaseLidPivot")
    weaponLid.position = Vector3(caseX - 0.29, 0.33, caseZ)
    AddBox(weaponLid, "WeaponCaseLid", Vector3(0.62, 0.10, 1.6), Vector3(0.29, 0.05, 0), caseBodyMat)
    AddBox(weaponLid, "WeaponCaseLidRailA", Vector3(0.66, 0.04, 0.06), Vector3(0.29, 0.105, -0.77), caseTrimMat)
    AddBox(weaponLid, "WeaponCaseLidRailB", Vector3(0.66, 0.04, 0.06), Vector3(0.29, 0.105, 0.77), caseTrimMat)
    AddBox(weaponLid, "WeaponCaseLatchA", Vector3(0.06, 0.10, 0.10), Vector3(0.56, 0.00, -0.44), brassMat)
    AddBox(weaponLid, "WeaponCaseLatchB", Vector3(0.06, 0.10, 0.10), Vector3(0.56, 0.00, 0.44), brassMat)
    AddBox(weaponLid, "WeaponCasePlate", Vector3(0.02, 0.10, 0.26), Vector3(0.58, 0.02, 0.10), brassMat)

    -- 白大褂：挂在经理椅后方的墙上，使用生成的透明贴图，比方块模型更自然。
    local coatTexture = cache:GetResource("Texture2D", "image/room_coat.png")
    local coatMat
    if coatTexture then
        coatMat = Material:new()
        coatMat:SetTechnique(0, cache:GetResource("Technique", "Techniques/DiffUnlitAlpha.xml"))
        coatMat:SetTexture(TU_DIFFUSE, coatTexture)
        coatMat:SetShaderParameter("MatDiffColor", Variant(Color(0.88, 0.88, 0.86, 1.0)))
        coatMat.cullMode = CULL_NONE
    else
        print("[经理室] 白大褂贴图缺失，使用纯色替代")
        coatMat = Pbr(Color(0.86, 0.87, 0.83), 0.0, 0.9)
    end
    AddModel(scene, cache:GetResource("Model", "Models/Plane.mdl"), "RoomCoat",
        Vector3(0.95, 1.0, 1.4), Vector3(1.95, 1.55, 5.87), coatMat, Quaternion(-90, 0, 0))

    -- 可搜刮高亮：不生成悬浮光球，改为让容器本体表面呼吸发光，未搜刮时持续提示。
    local SAFE_GLOW = Color(0.95, 0.72, 0.26)
    local CASE_GLOW = Color(0.95, 0.72, 0.26)
    local LAPTOP_GLOW = Color(0.48, 0.82, 1.0)
    local COAT_GLOW = Color(1.0, 0.92, 0.70)

    ---@type RoomHighlight
    local coatHighlight = { mat = coatMat, emissive = COAT_GLOW, unlit = true,
        baseDiffuse = Color(0.88, 0.88, 0.86, 1.0) }

    targets_ = {
        { kind = "safe", chest = safeChests_[1] or 0, name = "经理室保险箱",
            focusX = 0.0, focusZ = 4.6, doorPivot = mainPivot, open = 0.0, openTarget = 0.0,
            openAngle = 70.0, openAxis = Vector3.UP,
            highlights = { { mat = mainSafeBodyMat, emissive = SAFE_GLOW } } },
        { kind = "safe", chest = safeChests_[2] or 0, name = "副保险箱",
            focusX = -2.8, focusZ = 4.6, doorPivot = sidePivot, open = 0.0, openTarget = 0.0,
            openAngle = 70.0, openAxis = Vector3.UP,
            highlights = { { mat = sideSafeBodyMat, emissive = SAFE_GLOW } } },
        { kind = "computer", chest = computerChest_, name = "经理电脑终端",
            focusX = 2.20, focusZ = 2.2, doorPivot = nil, open = 0.0, openTarget = 0.0,
            openAngle = 0.0, openAxis = Vector3.UP,
            highlights = { { mat = laptopBodyMat, emissive = LAPTOP_GLOW } } },
        { kind = "loot", chest = weaponChest_, name = "大型武器箱", actionLabel = "搜刮武器箱",
            focusX = -3.75, focusZ = 1.0, doorPivot = weaponLid, open = 0.0, openTarget = 0.0,
            openAngle = 75.0, openAxis = Vector3.FORWARD,
            highlights = { { mat = caseBodyMat, emissive = CASE_GLOW } } },
        { kind = "loot", chest = coatChest_, name = "白大褂", actionLabel = "搜刮白大褂",
            focusX = 1.95, focusZ = 4.75, doorPivot = nil, open = 0.0, openTarget = 0.0,
            openAngle = 0.0, openAxis = Vector3.UP,
            highlights = { coatHighlight } },
    }

    -- 灯光：暖色主光、台灯与落地灯补光、窗外冷光，营造高级但不过分刺眼的层次。
    local mainLightNode = scene:CreateChild("RoomLightMain")
    mainLightNode.position = Vector3(0, 2.95, 0)
    local mainLight = mainLightNode:CreateComponent("Light")
    mainLight.lightType = LIGHT_POINT
    mainLight.color = Color(1.0, 0.84, 0.62)
    mainLight.brightness = 2.4
    mainLight.range = 16.0
    mainLight.castShadows = false

    -- 移动端只保留主光、保险箱冷光与窗外冷光这三盏点光，减少逐像素光照开销。
    if not mobile_ then
        local deskLightNode = scene:CreateChild("RoomLightDesk")
        deskLightNode.position = Vector3(1.35, 1.55, 2.95)
        local deskLight = deskLightNode:CreateComponent("Light")
        deskLight.lightType = LIGHT_POINT
        deskLight.color = Color(1.0, 0.72, 0.42)
        deskLight.brightness = 0.7
        deskLight.range = 4.0
        deskLight.castShadows = false
    end

    local windowLightNode = scene:CreateChild("RoomLightWindow")
    windowLightNode.position = Vector3(-3.9, 2.1, 0.7)
    local windowLight = windowLightNode:CreateComponent("Light")
    windowLight.lightType = LIGHT_POINT
    windowLight.color = Color(0.55, 0.72, 1.0)
    windowLight.brightness = 0.7
    windowLight.range = 9.0
    windowLight.castShadows = false

    local safeLightNode = scene:CreateChild("RoomLightSafe")
    safeLightNode.position = Vector3(0, 2.5, 4.4)
    local safeLight = safeLightNode:CreateComponent("Light")
    safeLight.lightType = LIGHT_POINT
    safeLight.color = Color(0.62, 0.82, 1.0)
    safeLight.brightness = 1.4
    safeLight.range = 8.0
    safeLight.castShadows = false

    if not mobile_ then
        local entryLightNode = scene:CreateChild("RoomLightEntry")
        entryLightNode.position = Vector3(0, 2.5, -4.4)
        local entryLight = entryLightNode:CreateComponent("Light")
        entryLight.lightType = LIGHT_POINT
        entryLight.color = Color(0.80, 0.88, 1.0)
        entryLight.brightness = 1.2
        entryLight.range = 8.0
        entryLight.castShadows = false
    end
end

-- 反应堆总控制中心：工业控制室，中央主控台、左右装甲保险箱、应急武器箱与防辐射服。
---@param scene Scene
local function BuildReactorScene(scene)
    roomHalfW_, roomHalfD_ = REACTOR_HALF_W, REACTOR_HALF_D
    spawnX_, spawnZ_ = REACTOR_SPAWN_X, REACTOR_SPAWN_Z
    blockers_ = REACTOR_BLOCKERS
    roomFarClip_ = 60.0

    local hw, hd, hgt = REACTOR_HALF_W, REACTOR_HALF_D, REACTOR_HEIGHT

    local zone = scene:CreateChild("ReactorZone"):CreateComponent("Zone")
    zone.boundingBox = BoundingBox(Vector3(-40, -40, -40), Vector3(40, 40, 40))
    zone.backgroundColor = Color(0.012, 0.018, 0.022)
    zone.ambientSource = AMBIENT_COLOR
    zone.ambientColor = Color(0.075, 0.095, 0.105)
    zone.fogColor = Color(0.02, 0.03, 0.04)
    zone.depthFogEnable = true
    zone.depthFogStart = 15.0
    zone.depthFogEnd = 36.0

    local floorMat = Pbr(Color(0.085, 0.10, 0.11), 0.0, 0.80)
    local grateMat = Pbr(Color(0.035, 0.045, 0.055), 0.35, 0.55)
    local wallMat = Pbr(Color(0.14, 0.16, 0.17), 0.0, 0.82)
    local wallDark = Pbr(Color(0.07, 0.085, 0.095), 0.20, 0.65)
    local ceilingMat = Pbr(Color(0.05, 0.06, 0.07), 0.0, 0.85)
    local steelMat = Pbr(Color(0.26, 0.29, 0.31), 0.80, 0.32)
    local midMetal = Pbr(Color(0.14, 0.17, 0.19), 0.55, 0.48)
    local darkMetal = Pbr(Color(0.04, 0.05, 0.06), 0.40, 0.55)
    local cavityMat = Pbr(Color(0.03, 0.035, 0.04), 0.20, 0.90)
    local hazardMat = Pbr(Color(0.72, 0.52, 0.06), 0.20, 0.55, Color(0.16, 0.10, 0.0))
    local hazardBlack = Pbr(Color(0.03, 0.03, 0.03), 0.30, 0.60)
    local goldMat = Pbr(Color(0.55, 0.42, 0.14), 0.70, 0.35, Color(0.30, 0.20, 0.05))
    screenMat_ = Pbr(Color(0.02, 0.10, 0.09), 0.10, 0.35, Color(0.10, 0.95, 0.62))
    screenPulse_ = nil
    local screenMat = screenMat_ --[[@as Material]]
    local cyanMat = Pbr(Color(0.03, 0.09, 0.12), 0.10, 0.30, Color(0.10, 0.62, 0.92))
    local redLedMat = Pbr(Color(0.35, 0.03, 0.03), 0.20, 0.40, Color(0.95, 0.10, 0.08))
    local amberLedMat = Pbr(Color(0.30, 0.16, 0.02), 0.20, 0.40, Color(0.90, 0.45, 0.06))
    local brassMat = Pbr(Color(0.62, 0.48, 0.22), 0.90, 0.30, Color(0.08, 0.06, 0.02))
    local pipeMat = Pbr(Color(0.22, 0.24, 0.25), 0.80, 0.35)
    local consoleBodyMat = Pbr(Color(0.11, 0.13, 0.14), 0.55, 0.45)

    -- 房间壳体：金属地面、工业吊顶与四壁。
    AddBox(scene, "ReactorFloor", Vector3(hw * 2, WALL_THICKNESS, hd * 2),
        Vector3(0, -WALL_THICKNESS / 2, 0), floorMat)
    AddBox(scene, "ReactorCeiling", Vector3(hw * 2, WALL_THICKNESS, hd * 2),
        Vector3(0, hgt + WALL_THICKNESS / 2, 0), ceilingMat)
    AddBox(scene, "ReactorWallL", Vector3(WALL_THICKNESS, hgt, hd * 2), Vector3(-hw, hgt / 2, 0), wallMat)
    AddBox(scene, "ReactorWallR", Vector3(WALL_THICKNESS, hgt, hd * 2), Vector3(hw, hgt / 2, 0), wallMat)
    AddBox(scene, "ReactorWallBack", Vector3(hw * 2, hgt, WALL_THICKNESS), Vector3(0, hgt / 2, hd), wallMat)
    AddBox(scene, "ReactorWallFront", Vector3(hw * 2, hgt, WALL_THICKNESS), Vector3(0, hgt / 2, -hd), wallMat)

    -- 地面防滑格栅与中央黄色导流线。
    local grateInstances = {}
    for x = -hw + 0.7, hw - 0.7, 0.7 do
        grateInstances[#grateInstances + 1] = { pos = Vector3(x, 0.014, 0),
            scale = Vector3(0.05, 0.022, hd * 2 - 1.0) }
    end
    AddInstances(scene, "ReactorFloorGrates", "Models/Box.mdl", grateMat, grateInstances)
    AddBox(scene, "ReactorWalkLineL", Vector3(0.06, 0.02, hd * 2 - 2.2),
        Vector3(-0.75, 0.03, 0.2), hazardMat)
    AddBox(scene, "ReactorWalkLineR", Vector3(0.06, 0.02, hd * 2 - 2.2),
        Vector3(0.75, 0.03, 0.2), hazardMat)

    -- 墙面横向加强筋与踢脚，避免大面积纯色。
    for index, y in ipairs({ 0.9, 1.9, 2.9 }) do
        AddBox(scene, "ReactorRibL" .. index, Vector3(0.05, 0.07, hd * 2 - 0.4),
            Vector3(-hw + 0.12, y, 0), wallDark)
        AddBox(scene, "ReactorRibR" .. index, Vector3(0.05, 0.07, hd * 2 - 0.4),
            Vector3(hw - 0.12, y, 0), wallDark)
    end
    AddBox(scene, "ReactorBaseL", Vector3(0.1, 0.22, hd * 2 - 0.4), Vector3(-hw + 0.16, 0.11, 0), hazardBlack)
    AddBox(scene, "ReactorBaseR", Vector3(0.1, 0.22, hd * 2 - 0.4), Vector3(hw - 0.16, 0.11, 0), hazardBlack)

    -- 入口门与门禁读卡器。
    AddBox(scene, "ReactorDoor", Vector3(1.7, 2.4, 0.12), Vector3(0, 1.2, -hd + 0.16), steelMat)
    AddBox(scene, "ReactorDoorFrameL", Vector3(0.14, 2.55, 0.16), Vector3(-0.92, 1.27, -hd + 0.18), hazardMat)
    AddBox(scene, "ReactorDoorFrameR", Vector3(0.14, 2.55, 0.16), Vector3(0.92, 1.27, -hd + 0.18), hazardMat)
    AddBox(scene, "ReactorDoorFrameT", Vector3(1.98, 0.14, 0.16), Vector3(0, 2.49, -hd + 0.18), hazardMat)
    for index, x in ipairs({ -0.72, -0.24, 0.24, 0.72 }) do
        AddBox(scene, "ReactorDoorHazard" .. index, Vector3(0.20, 0.05, 0.02), Vector3(x, 0.16, -hd + 0.23),
            index % 2 == 0 and hazardBlack or hazardMat)
    end
    AddBox(scene, "ReactorCardReaderFrame", Vector3(0.30, 0.42, 0.05),
        Vector3(1.28, 1.36, -hd + 0.24), darkMetal)
    AddBox(scene, "ReactorCardReader", Vector3(0.22, 0.30, 0.03),
        Vector3(1.28, 1.36, -hd + 0.21), Pbr(Color(0.04, 0.12, 0.10), 0.2, 0.35, Color(0.15, 0.95, 0.62)))
    AddBox(scene, "ReactorDoorSign", Vector3(0.9, 0.22, 0.02), Vector3(0, 2.78, -hd + 0.24), hazardMat)

    -- 左侧机柜排：深色服务器机柜 + 前端指示灯带。
    for index = 1, 4 do
        local z = -3.0 + (index - 1) * 1.55
        AddBox(scene, "ReactorRackL" .. index, Vector3(0.88, 2.05, 1.28),
            Vector3(-6.0, 1.03, z), wallDark)
        AddBox(scene, "ReactorRackLFace" .. index, Vector3(0.04, 1.8, 1.1),
            Vector3(-5.54, 1.03, z), midMetal)
    end
    -- 右侧机柜排：按参考图做成带黄色边框的服务器机柜，最靠近武器箱的一台可搜刮。
    local rackFrameMat = Pbr(Color(0.52, 0.47, 0.16), 0.25, 0.55)
    local rackBladeMat = Pbr(Color(0.09, 0.10, 0.12), 0.45, 0.50)
    local rackVentMat = Pbr(Color(0.06, 0.14, 0.22), 0.30, 0.45, Color(0.12, 0.50, 0.85))
    local ledGreen, ledAmber, ledRed = {}, {}, {}
    local rackBlades, rackVents = {}, {}
    local serverZs = { -3.40, -1.90, -0.40, 1.45 }
    -- 左侧机柜指示灯（沿用旧机柜）。
    for index = 1, 4 do
        local z = -3.0 + (index - 1) * 1.55
        for row = 1, 5 do
            local y = 0.42 + row * 0.30
            local bucket = (row + index) % 3
            local ledList = bucket == 0 and ledGreen or bucket == 1 and ledAmber or ledRed
            ledList[#ledList + 1] = { pos = Vector3(-5.51, y, z + 0.18), scale = Vector3(0.02, 0.035, 0.05) }
        end
    end
    local serverScreenPivot
    for index, z in ipairs(serverZs) do
        local frontX = 5.56
        AddBox(scene, "ReactorServerBody" .. index, Vector3(0.78, 2.50, 1.05),
            Vector3(5.95, 1.25, z), wallDark)
        AddBox(scene, "ReactorServerFace" .. index, Vector3(0.02, 2.20, 0.92),
            Vector3(frontX - 0.01, 1.25, z), cavityMat)
        AddBox(scene, "ReactorServerBandT" .. index, Vector3(0.07, 0.07, 1.05),
            Vector3(frontX, 2.43, z), rackFrameMat)
        AddBox(scene, "ReactorServerBandB" .. index, Vector3(0.07, 0.07, 1.05),
            Vector3(frontX, 0.07, z), rackFrameMat)
        AddBox(scene, "ReactorServerRailA" .. index, Vector3(0.07, 2.42, 0.07),
            Vector3(frontX, 1.25, z - 0.49), rackFrameMat)
        AddBox(scene, "ReactorServerRailB" .. index, Vector3(0.07, 2.42, 0.07),
            Vector3(frontX, 1.25, z + 0.49), rackFrameMat)
        AddBox(scene, "ReactorServerFoot" .. index, Vector3(0.82, 0.06, 1.12),
            Vector3(5.95, 0.03, z), rackFrameMat)
        ledGreen[#ledGreen + 1] = { pos = Vector3(frontX - 0.03, 2.30, z - 0.30),
            scale = Vector3(0.03, 0.05, 0.08) }
        -- 8 排刀片服务器与指示灯。
        for row = 1, 8 do
            local y = 0.60 + (row - 1) * 0.215
            rackBlades[#rackBlades + 1] = { pos = Vector3(frontX - 0.03, y, z),
                scale = Vector3(0.03, 0.14, 0.84) }
            local bucket = (row + index) % 3
            local ledList = bucket == 0 and ledGreen or bucket == 1 and ledAmber or ledRed
            ledList[#ledList + 1] = { pos = Vector3(frontX - 0.055, y, z + 0.32),
                scale = Vector3(0.02, 0.03, 0.05) }
        end
        -- 底部蓝色储位灯。
        for vent = 1, 3 do
            rackVents[#rackVents + 1] = { pos = Vector3(frontX - 0.035, 0.30, z - 0.30 + (vent - 1) * 0.30),
                scale = Vector3(0.03, 0.34, 0.20) }
        end
        -- 最靠近武器箱的一台是可搜刮服务器：中间槽位折出屏幕。
        if index == #serverZs then
            serverScreenPivot = scene:CreateChild("ReactorServerScreenPivot")
            -- 铰链在槽位上沿，打开时屏幕向下翻出、屏幕面朝上对着玩家。
            serverScreenPivot.position = Vector3(5.56, 1.38, z)
            AddBox(serverScreenPivot, "ReactorServerScreenBezel", Vector3(0.06, 0.40, 0.70),
                Vector3(-0.02, -0.20, 0), darkMetal)
            AddBox(serverScreenPivot, "ReactorServerScreen", Vector3(0.02, 0.32, 0.58),
                Vector3(-0.055, -0.20, 0), screenMat)
            AddBox(serverScreenPivot, "ReactorServerScreenHandle", Vector3(0.03, 0.04, 0.20),
                Vector3(-0.06, -0.37, 0), brassMat)
        end
    end
    AddInstances(scene, "ReactorRackBlades", "Models/Box.mdl", rackBladeMat, rackBlades)
    AddInstances(scene, "ReactorRackVents", "Models/Box.mdl", rackVentMat, rackVents)
    AddInstances(scene, "ReactorLedGreen", "Models/Box.mdl", screenMat, ledGreen)
    AddInstances(scene, "ReactorLedAmber", "Models/Box.mdl", amberLedMat, ledAmber)
    AddInstances(scene, "ReactorLedRed", "Models/Box.mdl", redLedMat, ledRed)

    -- 天花板管线与吊灯。
    AddCylinder(scene, "ReactorPipeA", Vector3(0.24, hd * 2 - 1.6, 0.24),
        Vector3(-3.2, 3.42, 0), pipeMat, Quaternion(90, 0, 0))
    AddCylinder(scene, "ReactorPipeB", Vector3(0.18, hd * 2 - 1.6, 0.18),
        Vector3(3.2, 3.45, 0), pipeMat, Quaternion(90, 0, 0))
    AddCylinder(scene, "ReactorPipeC", Vector3(0.14, hd * 2 - 2.0, 0.14),
        Vector3(5.6, 3.30, 0), pipeMat, Quaternion(90, 0, 0))
    local lampMat = Pbr(Color(0.9, 0.94, 1.0), 0.0, 0.5, Color(0.9, 0.98, 1.1))
    AddBox(scene, "ReactorLightBarA", Vector3(3.2, 0.06, 0.14), Vector3(0, 3.62, 1.8), lampMat)
    AddBox(scene, "ReactorLightBarB", Vector3(3.2, 0.06, 0.14), Vector3(0, 3.62, -3.6), lampMat)

    -- 中央主控台：台面、斜面屏幕组、上方反应堆状态大屏。
    AddBox(scene, "ReactorConsoleBase", Vector3(4.7, 0.85, 0.85), Vector3(0, 0.44, 6.45), consoleBodyMat)
    AddBox(scene, "ReactorConsoleTop", Vector3(4.9, 0.10, 1.05), Vector3(0, 0.90, 6.35), steelMat)
    AddBox(scene, "ReactorConsoleLip", Vector3(4.9, 0.06, 0.06), Vector3(0, 0.96, 5.86), hazardMat)
    ---@type {x:number, uri:string}[]
    local monitorSpecs = {
        { x = -1.6, uri = "image/reactor_ui_core.png" },
        { x = 0.0, uri = "image/reactor_ui_coolant.png" },
        { x = 1.6, uri = "image/reactor_ui_power.png" },
    }
    for index, spec in ipairs(monitorSpecs) do
        local uiMat = ScreenUIMaterial(spec.uri)
        -- 有界面图时监视器本体当深色边框，界面图贴在它前方；缺图时退回原来的青色屏。
        AddBox(scene, "ReactorMonitor" .. index, Vector3(1.42, 0.86, 0.06),
            Vector3(spec.x, 1.55, 6.86), uiMat and darkMetal or cyanMat, Quaternion(-12, 0, 0))
        if uiMat then
            AddScreenQuad(scene, "ReactorMonitorUI" .. index, 1.40, 0.7875,
                Vector3(spec.x, 1.55, 6.86), Quaternion(-12, 0, 0), uiMat, -0.034)
        end
        AddBox(scene, "ReactorMonitorFrame" .. index, Vector3(1.52, 0.96, 0.04),
            Vector3(spec.x, 1.55, 6.90), darkMetal, Quaternion(-12, 0, 0))
        AddBox(scene, "ReactorMonitorGlow" .. index, Vector3(1.18, 0.06, 0.02),
            Vector3(spec.x, 1.20, 6.80), hazardMat, Quaternion(-12, 0, 0))
    end
    -- 台面上的操作件：键盘、旋钮与指示灯。
    for index, x in ipairs({ -1.7, -0.6, 0.6, 1.7 }) do
        AddBox(scene, "ReactorConsoleKeypad" .. index, Vector3(0.9, 0.035, 0.30),
            Vector3(x, 0.96, 6.20), darkMetal)
        AddCylinder(scene, "ReactorConsoleKnob" .. index, Vector3(0.10, 0.06, 0.10),
            Vector3(x + 0.32, 1.0, 6.02), brassMat)
        AddBox(scene, "ReactorConsoleLed" .. index, Vector3(0.05, 0.04, 0.02),
            Vector3(x - 0.30, 1.0, 6.04), (index % 2 == 0) and redLedMat or screenMat)
    end
    -- 上方反应堆状态大屏，边框与分格。
    ---@type {x:number, uri:string}[]
    local statusSpecs = {
        { x = -1.52, uri = "image/reactor_ui_status_a.png" },
        { x = 0.0, uri = "image/reactor_ui_status_b.png" },
        { x = 1.52, uri = "image/reactor_ui_status_c.png" },
    }
    ---@type (Material|nil)[]
    local statusMats = {}
    local hasStatusUI = true
    for _, spec in ipairs(statusSpecs) do
        local mat = ScreenUIMaterial(spec.uri)
        statusMats[#statusMats + 1] = mat
        if not mat then hasStatusUI = false end
    end
    AddBox(scene, "ReactorStatusFrame", Vector3(4.9, 1.34, 0.08), Vector3(0, 2.62, hd - 0.16), darkMetal)
    AddBox(scene, "ReactorStatusScreen", Vector3(4.6, 1.08, 0.04), Vector3(0, 2.62, hd - 0.21),
        hasStatusUI and cavityMat or cyanMat)
    if hasStatusUI then
        for index, spec in ipairs(statusSpecs) do
            local uiMat = statusMats[index]
            if uiMat then
                AddScreenQuad(scene, "ReactorStatusUI" .. index, 1.50, 0.84375,
                    Vector3(spec.x, 2.62, hd - 0.21), nil, uiMat, -0.023)
            end
        end
    else
        for index, x in ipairs({ -2.1, -0.7, 0.7, 2.1 }) do
            AddBox(scene, "ReactorStatusBar" .. index, Vector3(0.42, 0.72, 0.02),
                Vector3(x, 2.62, hd - 0.24), screenMat)
        end
    end
    AddBox(scene, "ReactorStatusTitle", Vector3(3.2, 0.10, 0.02), Vector3(0, 3.10, hd - 0.24), hazardMat)

    -- 左右两台装甲保险箱（复用经理室结构，换成工业配色）。
    local safeBodyL = Pbr(Color(0.10, 0.13, 0.12), 0.40, 0.48)
    local safeBodyR = Pbr(Color(0.10, 0.12, 0.13), 0.40, 0.48)
    local leftPivot = BuildSafe(scene, "ReactorSafeLeft", -4.4, 7.35,
        safeBodyL, midMetal, brassMat, screenMat, cavityMat, midMetal, goldMat)
    local rightPivot = BuildSafe(scene, "ReactorSafeRight", 4.4, 7.35,
        safeBodyR, midMetal, brassMat, screenMat, cavityMat, midMetal, goldMat)
    -- 保险箱顶部的红色警示灯。
    AddBox(scene, "ReactorSafeLampL", Vector3(0.16, 0.09, 0.16), Vector3(-4.4, 1.62, 6.95), redLedMat)
    AddBox(scene, "ReactorSafeLampR", Vector3(0.16, 0.09, 0.16), Vector3(4.4, 1.62, 6.95), redLedMat)

    -- 右侧地面应急武器箱（长轴沿 Z，箱盖向前翻开）。
    local caseX, caseZ = 5.0, 3.4
    local caseBodyMat = Pbr(Color(0.08, 0.11, 0.10), 0.30, 0.50)
    local caseTrimMat = Pbr(Color(0.20, 0.23, 0.19), 0.65, 0.38)
    AddBox(scene, "ReactorWeaponCaseBody", Vector3(0.62, 0.30, 1.6), Vector3(caseX, 0.17, caseZ), caseBodyMat)
    AddBox(scene, "ReactorWeaponCaseBandA", Vector3(0.66, 0.06, 0.10), Vector3(caseX, 0.20, caseZ - 0.62), caseTrimMat)
    AddBox(scene, "ReactorWeaponCaseBandB", Vector3(0.66, 0.06, 0.10), Vector3(caseX, 0.20, caseZ + 0.62), caseTrimMat)
    AddBox(scene, "ReactorWeaponCaseFoam", Vector3(0.52, 0.04, 1.48), Vector3(caseX, 0.33, caseZ), cavityMat)
    AddBox(scene, "ReactorWeaponCaseRifle", Vector3(0.18, 0.06, 0.98), Vector3(caseX + 0.06, 0.37, caseZ - 0.10), midMetal)
    AddBox(scene, "ReactorWeaponCaseStock", Vector3(0.16, 0.05, 0.22), Vector3(caseX + 0.06, 0.37, caseZ + 0.58), midMetal)
    AddBox(scene, "ReactorWeaponCaseMagA", Vector3(0.14, 0.10, 0.10), Vector3(caseX - 0.16, 0.40, caseZ - 0.38), goldMat)
    AddBox(scene, "ReactorWeaponCaseMagB", Vector3(0.14, 0.10, 0.10), Vector3(caseX - 0.16, 0.40, caseZ - 0.20), goldMat)
    local weaponLid = scene:CreateChild("ReactorWeaponCaseLidPivot")
    weaponLid.position = Vector3(caseX - 0.29, 0.33, caseZ)
    AddBox(weaponLid, "ReactorWeaponCaseLid", Vector3(0.62, 0.10, 1.6), Vector3(0.29, 0.05, 0), caseBodyMat)
    AddBox(weaponLid, "ReactorWeaponCaseLidRailA", Vector3(0.66, 0.04, 0.06), Vector3(0.29, 0.105, -0.77), caseTrimMat)
    AddBox(weaponLid, "ReactorWeaponCaseLidRailB", Vector3(0.66, 0.04, 0.06), Vector3(0.29, 0.105, 0.77), caseTrimMat)
    AddBox(weaponLid, "ReactorWeaponCaseLatchA", Vector3(0.06, 0.10, 0.10), Vector3(0.56, 0.00, -0.44), brassMat)
    AddBox(weaponLid, "ReactorWeaponCaseLatchB", Vector3(0.06, 0.10, 0.10), Vector3(0.56, 0.00, 0.44), brassMat)

    -- 防辐射服：沿用白大褂透明贴图，染色成防护服的暖黄色。
    local suitTexture = cache:GetResource("Texture2D", "image/room_coat.png")
    local suitBaseColor = Color(0.95, 0.90, 0.55, 1.0)
    local suitMat
    if suitTexture then
        suitMat = Material:new()
        suitMat:SetTechnique(0, cache:GetResource("Technique", "Techniques/DiffUnlitAlpha.xml"))
        suitMat:SetTexture(TU_DIFFUSE, suitTexture)
        suitMat:SetShaderParameter("MatDiffColor", Variant(suitBaseColor))
        suitMat.cullMode = CULL_NONE
    else
        print("[总控中心] 防护服贴图缺失，使用纯色替代")
        suitMat = Pbr(Color(0.86, 0.78, 0.42), 0.0, 0.85)
    end
    AddBox(scene, "ReactorHazmatCabinet", Vector3(1.45, 2.3, 0.30), Vector3(5.85, 1.2, hd - 0.30), wallDark)
    AddBox(scene, "ReactorHazmatCabinetFrame", Vector3(1.55, 0.10, 0.34), Vector3(5.85, 2.38, hd - 0.30), hazardMat)
    AddModel(scene, cache:GetResource("Model", "Models/Plane.mdl"), "ReactorHazmatSuit",
        Vector3(0.95, 1.0, 1.4), Vector3(5.85, 1.50, hd - 0.48), suitMat, Quaternion(-90, 0, 0))
    AddBox(scene, "ReactorHazmatSign", Vector3(0.9, 0.20, 0.02), Vector3(5.85, 2.62, hd - 0.42), hazardMat)

    -- 可搜刮高亮：容器本体表面呼吸发光，未搜刮时提示，搜刮后熄灭。
    local SAFE_GLOW = Color(0.95, 0.72, 0.26)
    local CONSOLE_GLOW = Color(0.20, 0.75, 1.0)
    local CASE_GLOW = Color(0.95, 0.72, 0.26)
    local SERVER_GLOW = Color(0.95, 0.76, 0.24)
    local SUIT_GLOW = Color(1.0, 0.92, 0.70)
    ---@type RoomHighlight
    local suitHighlight = { mat = suitMat, emissive = SUIT_GLOW, unlit = true, baseDiffuse = suitBaseColor }

    targets_ = {
        { kind = "safe", chest = safeChests_[1] or 0, name = "反应堆主控保险箱",
            focusX = -4.4, focusZ = 6.35, doorPivot = leftPivot, open = 0.0, openTarget = 0.0,
            openAngle = 70.0, openAxis = Vector3.UP,
            highlights = { { mat = safeBodyL, emissive = SAFE_GLOW } } },
        { kind = "safe", chest = safeChests_[2] or 0, name = "备用保险箱",
            focusX = 4.4, focusZ = 6.35, doorPivot = rightPivot, open = 0.0, openTarget = 0.0,
            openAngle = 70.0, openAxis = Vector3.UP,
            highlights = { { mat = safeBodyR, emissive = SAFE_GLOW } } },
        { kind = "computer", chest = computerChest_, name = "反应堆主控终端",
            focusX = 0.0, focusZ = 5.15, doorPivot = nil, open = 0.0, openTarget = 0.0,
            openAngle = 0.0, openAxis = Vector3.UP,
            highlights = { { mat = consoleBodyMat, emissive = CONSOLE_GLOW } } },
        { kind = "loot", chest = weaponChest_, name = "应急武器箱", actionLabel = "搜刮应急武器箱",
            focusX = 4.0, focusZ = 3.4, doorPivot = weaponLid, open = 0.0, openTarget = 0.0,
            openAngle = 75.0, openAxis = Vector3.FORWARD,
            highlights = { { mat = caseBodyMat, emissive = CASE_GLOW } } },
        { kind = "loot", chest = serverChest_, name = "服务器", actionLabel = "搜刮服务器",
            focusX = 5.0, focusZ = 1.45, doorPivot = serverScreenPivot, open = 0.0, openTarget = 0.0,
            openAngle = -70.0, openAxis = Vector3.FORWARD,
            highlights = { { mat = rackFrameMat, emissive = SERVER_GLOW } } },
        { kind = "loot", chest = coatChest_, name = "防辐射服", actionLabel = "搜刮防辐射服",
            focusX = 5.85, focusZ = 6.70, doorPivot = nil, open = 0.0, openTarget = 0.0,
            openAngle = 0.0, openAxis = Vector3.UP,
            highlights = { suitHighlight } },
    }

    -- 灯光：顶部冷白主光、主控台青色补光与入口冷光；移动端只保留主光与控制台光。
    local mainLightNode = scene:CreateChild("ReactorLightMain")
    mainLightNode.position = Vector3(0, 3.25, -0.5)
    local mainLight = mainLightNode:CreateComponent("Light")
    mainLight.lightType = LIGHT_POINT
    mainLight.color = Color(0.82, 0.90, 1.0)
    mainLight.brightness = 2.3
    mainLight.range = 22.0
    mainLight.castShadows = false

    local consoleLightNode = scene:CreateChild("ReactorLightConsole")
    consoleLightNode.position = Vector3(0, 2.7, 5.4)
    local consoleLight = consoleLightNode:CreateComponent("Light")
    consoleLight.lightType = LIGHT_POINT
    consoleLight.color = Color(0.35, 0.85, 1.0)
    consoleLight.brightness = 1.5
    consoleLight.range = 10.0
    consoleLight.castShadows = false

    local warnLightNode = scene:CreateChild("ReactorLightWarn")
    warnLightNode.position = Vector3(0, 2.9, -6.4)
    local warnLight = warnLightNode:CreateComponent("Light")
    warnLight.lightType = LIGHT_POINT
    warnLight.color = Color(1.0, 0.36, 0.22)
    warnLight.brightness = 0.5
    warnLight.range = 7.0
    warnLight.castShadows = false

    if not mobile_ then
        local entryLightNode = scene:CreateChild("ReactorLightEntry")
        entryLightNode.position = Vector3(0, 2.6, -7.2)
        local entryLight = entryLightNode:CreateComponent("Light")
        entryLight.lightType = LIGHT_POINT
        entryLight.color = Color(0.78, 0.90, 1.0)
        entryLight.brightness = 1.1
        entryLight.range = 9.0
        entryLight.castShadows = false
    end
end

-- 发射指挥舱：冷白色航天控制室，正面整面落地窗直视发射工位与待发火箭。
-- 布局与总控中心一致（两箱 + 终端 + 武器箱 + 服务器 + 航天服），但空间更大、更开阔。
local function BuildLaunchScene(scene)
    roomHalfW_, roomHalfD_ = LAUNCH_HALF_W, LAUNCH_HALF_D
    spawnX_, spawnZ_ = LAUNCH_SPAWN_X, LAUNCH_SPAWN_Z
    blockers_ = LAUNCH_BLOCKERS
    roomFarClip_ = 240.0

    local hw, hd, hgt = LAUNCH_HALF_W, LAUNCH_HALF_D, LAUNCH_HEIGHT

    local zone = scene:CreateChild("LaunchZone"):CreateComponent("Zone")
    zone.boundingBox = BoundingBox(Vector3(-200, -30, -80), Vector3(200, 140, 260))
    zone.backgroundColor = Color(0.006, 0.012, 0.024)
    zone.ambientSource = AMBIENT_COLOR
    zone.ambientColor = Color(0.085, 0.10, 0.13)
    zone.fogColor = Color(0.015, 0.03, 0.055)
    zone.depthFogEnable = true
    zone.depthFogStart = 80.0
    zone.depthFogEnd = 210.0

    local floorMat = Pbr(Color(0.075, 0.09, 0.105), 0.10, 0.72)
    local wallMat = Pbr(Color(0.21, 0.24, 0.28), 0.08, 0.62)
    local wallLower = Pbr(Color(0.075, 0.09, 0.105), 0.30, 0.55)
    local ceilingMat = Pbr(Color(0.045, 0.055, 0.07), 0.0, 0.85)
    local steelMat = Pbr(Color(0.30, 0.34, 0.38), 0.85, 0.30)
    local midMetal = Pbr(Color(0.15, 0.18, 0.21), 0.55, 0.45)
    local darkMetal = Pbr(Color(0.035, 0.045, 0.055), 0.40, 0.55)
    local cavityMat = Pbr(Color(0.02, 0.028, 0.035), 0.15, 0.90)
    local hazardMat = Pbr(Color(0.78, 0.60, 0.10), 0.20, 0.52, Color(0.12, 0.08, 0.0))
    local hazardBlack = Pbr(Color(0.025, 0.028, 0.03), 0.30, 0.60)
    local redMat = Pbr(Color(0.55, 0.07, 0.06), 0.25, 0.42, Color(0.30, 0.02, 0.02))
    local redLedMat = Pbr(Color(0.42, 0.03, 0.03), 0.20, 0.35, Color(1.0, 0.10, 0.07))
    local blueStrip = Pbr(Color(0.05, 0.16, 0.30), 0.20, 0.40, Color(0.16, 0.52, 0.95))
    local goldMat = Pbr(Color(0.56, 0.44, 0.16), 0.75, 0.35, Color(0.28, 0.20, 0.05))
    local consoleBodyMat = Pbr(Color(0.10, 0.13, 0.16), 0.50, 0.45)
    screenMat_ = Pbr(Color(0.10, 0.06, 0.06), 0.20, 0.40, Color(1.0, 0.35, 0.28))
    screenPulse_ = Color(1.0, 0.30, 0.24)
    local screenMat = screenMat_ --[[@as Material]]

    -- 房间壳体：冷灰金属地面、深色吊顶与拼接墙面。
    AddBox(scene, "LaunchFloor", Vector3(hw * 2, WALL_THICKNESS, hd * 2),
        Vector3(0, -WALL_THICKNESS / 2, 0), floorMat)
    AddBox(scene, "LaunchCeiling", Vector3(hw * 2, WALL_THICKNESS, hd * 2),
        Vector3(0, hgt + WALL_THICKNESS / 2, 0), ceilingMat)
    AddBox(scene, "LaunchWallL", Vector3(WALL_THICKNESS, hgt, hd * 2), Vector3(-hw, hgt / 2, 0), wallMat)
    AddBox(scene, "LaunchWallR", Vector3(WALL_THICKNESS, hgt, hd * 2), Vector3(hw, hgt / 2, 0), wallMat)
    AddBox(scene, "LaunchWallFront", Vector3(hw * 2, hgt, WALL_THICKNESS),
        Vector3(0, hgt / 2, -hd), wallMat)

    -- 正面墙留出整面落地观景窗：x ∈ [-4.6, 4.6]，y ∈ [0.55, 3.78]，火箭与塔架直接落在视线正前方。
    local winHalf, winBottom, winTop = 4.6, 0.55, 3.78
    AddBox(scene, "LaunchWallBackBottom", Vector3(hw * 2, winBottom, WALL_THICKNESS),
        Vector3(0, winBottom / 2, hd), wallLower)
    AddBox(scene, "LaunchWallBackTop", Vector3(hw * 2, hgt - winTop, WALL_THICKNESS),
        Vector3(0, (hgt + winTop) / 2, hd), wallMat)
    AddBox(scene, "LaunchWallBackLeft", Vector3(hw - winHalf, winTop - winBottom, WALL_THICKNESS),
        Vector3(-(hw + winHalf) / 2, (winTop + winBottom) / 2, hd), wallMat)
    AddBox(scene, "LaunchWallBackRight", Vector3(hw - winHalf, winTop - winBottom, WALL_THICKNESS),
        Vector3((hw + winHalf) / 2, (winTop + winBottom) / 2, hd), wallMat)

    -- 观景窗框与竖向分隔，形成整面玻璃幕墙的观感。
    AddBox(scene, "LaunchWindowRailB", Vector3(winHalf * 2 + 0.30, 0.14, 0.34),
        Vector3(0, winBottom, hd - 0.10), steelMat)
    AddBox(scene, "LaunchWindowRailT", Vector3(winHalf * 2 + 0.30, 0.14, 0.34),
        Vector3(0, winTop, hd - 0.10), steelMat)
    AddBox(scene, "LaunchWindowRailL", Vector3(0.16, winTop - winBottom, 0.30),
        Vector3(-winHalf, (winTop + winBottom) / 2, hd - 0.10), steelMat)
    AddBox(scene, "LaunchWindowRailR", Vector3(0.16, winTop - winBottom, 0.30),
        Vector3(winHalf, (winTop + winBottom) / 2, hd - 0.10), steelMat)
    for index, x in ipairs({ -3.45, -1.725, 0.0, 1.725, 3.45 }) do
        AddBox(scene, "LaunchWindowMullion" .. index, Vector3(0.09, winTop - winBottom, 0.22),
            Vector3(x, (winTop + winBottom) / 2, hd - 0.10), midMetal)
    end

    -- 地砖缝与中央红色导引线，强化控制室的中轴感。
    local floorSeams = {}
    for x = -hw + 1.4, hw - 1.0, 1.4 do
        floorSeams[#floorSeams + 1] = { pos = Vector3(x, 0.012, 0), scale = Vector3(0.02, 0.02, hd * 2 - 0.8) }
    end
    for z = -hd + 1.4, hd - 1.0, 1.4 do
        floorSeams[#floorSeams + 1] = { pos = Vector3(0, 0.012, z), scale = Vector3(hw * 2 - 0.8, 0.02, 0.02) }
    end
    AddInstances(scene, "LaunchFloorSeams", "Models/Box.mdl", cavityMat, floorSeams)
    AddBox(scene, "LaunchWalkLineL", Vector3(0.05, 0.02, hd * 2 - 3.0), Vector3(-0.62, 0.03, 0.4), redMat)
    AddBox(scene, "LaunchWalkLineR", Vector3(0.05, 0.02, hd * 2 - 3.0), Vector3(0.62, 0.03, 0.4), redMat)

    -- 墙面拼接缝、蓝色灯带与深色踢脚。
    local wallSeams = {}
    for z = -hd + 1.5, hd - 1.0, 1.6 do
        wallSeams[#wallSeams + 1] = { pos = Vector3(-hw + 0.11, 2.0, z), scale = Vector3(0.03, 2.6, 0.06) }
        wallSeams[#wallSeams + 1] = { pos = Vector3(hw - 0.11, 2.0, z), scale = Vector3(0.03, 2.6, 0.06) }
    end
    AddInstances(scene, "LaunchWallSeams", "Models/Box.mdl", wallLower, wallSeams)
    AddBox(scene, "LaunchStripL", Vector3(0.05, 0.05, hd * 2 - 0.8), Vector3(-hw + 0.12, 3.12, 0), blueStrip)
    AddBox(scene, "LaunchStripR", Vector3(0.05, 0.05, hd * 2 - 0.8), Vector3(hw - 0.12, 3.12, 0), blueStrip)
    AddBox(scene, "LaunchBaseL", Vector3(0.10, 0.20, hd * 2 - 0.6), Vector3(-hw + 0.16, 0.10, 0), hazardBlack)
    AddBox(scene, "LaunchBaseR", Vector3(0.10, 0.20, hd * 2 - 0.6), Vector3(hw - 0.16, 0.10, 0), hazardBlack)
    -- 墙面横向分色：下部深色护墙板 + 上部红色任务标线，打破整面灰墙。
    for side, x in ipairs({ -hw + 0.14, hw - 0.14 }) do
        AddBox(scene, "LaunchWainscot" .. side, Vector3(0.06, 0.12, hd * 2 - 1.0),
            Vector3(x, 1.15, 0), wallLower)
        AddBox(scene, "LaunchWallBand" .. side, Vector3(0.05, 0.09, hd * 2 - 0.9),
            Vector3(x, 2.86, 0), redMat)
        AddBox(scene, "LaunchWallBandTop" .. side, Vector3(0.05, 0.05, hd * 2 - 0.9),
            Vector3(x, 3.46, 0), midMetal)
    end

    -- 入口门与红卡读卡器（进门后正对观景窗与主控台）。
    AddBox(scene, "LaunchDoor", Vector3(1.8, 2.5, 0.12), Vector3(0, 1.25, -hd + 0.16), steelMat)
    AddBox(scene, "LaunchDoorFrameL", Vector3(0.15, 2.66, 0.18), Vector3(-0.97, 1.33, -hd + 0.18), hazardMat)
    AddBox(scene, "LaunchDoorFrameR", Vector3(0.15, 2.66, 0.18), Vector3(0.97, 1.33, -hd + 0.18), hazardMat)
    AddBox(scene, "LaunchDoorFrameT", Vector3(2.09, 0.15, 0.18), Vector3(0, 2.59, -hd + 0.18), hazardMat)
    AddBox(scene, "LaunchCardReaderFrame", Vector3(0.32, 0.46, 0.06), Vector3(1.34, 1.38, -hd + 0.25), darkMetal)
    AddBox(scene, "LaunchCardReader", Vector3(0.24, 0.32, 0.03), Vector3(1.34, 1.38, -hd + 0.22),
        Pbr(Color(0.16, 0.03, 0.03), 0.25, 0.35, Color(1.0, 0.16, 0.10)))
    AddBox(scene, "LaunchDoorSign", Vector3(1.0, 0.22, 0.02), Vector3(0, 2.86, -hd + 0.24), redMat)

    -- 吊顶灯带与线槽。
    local lampMat = Pbr(Color(0.92, 0.96, 1.0), 0.0, 0.45, Color(0.85, 0.95, 1.15))
    for index, z in ipairs({ -5.4, -1.8, 1.8, 5.4 }) do
        AddBox(scene, "LaunchLightBar" .. index, Vector3(3.6, 0.06, 0.16), Vector3(0, hgt - 0.10, z), lampMat)
    end
    AddBox(scene, "LaunchCableTrayL", Vector3(0.26, 0.10, hd * 2 - 1.4), Vector3(-4.6, hgt - 0.16, 0), midMetal)
    AddBox(scene, "LaunchCableTrayR", Vector3(0.26, 0.10, hd * 2 - 1.4), Vector3(4.6, hgt - 0.16, 0), midMetal)

    -- 中央主控台：三段斜面监视器、键盘与旋钮。
    AddBox(scene, "LaunchConsoleBase", Vector3(4.8, 0.88, 0.90), Vector3(0, 0.46, 6.55), consoleBodyMat)
    AddBox(scene, "LaunchConsoleTop", Vector3(5.0, 0.10, 1.10), Vector3(0, 0.92, 6.45), steelMat)
    AddBox(scene, "LaunchConsoleLip", Vector3(5.0, 0.06, 0.06), Vector3(0, 0.98, 5.93), redMat)
    AddBox(scene, "LaunchConsoleKick", Vector3(4.6, 0.18, 0.06), Vector3(0, 0.14, 6.02), hazardBlack)
    ---@type {x:number, uri:string}[]
    local monitorSpecs = {
        { x = -1.6, uri = "image/launch_ui_trajectory.png" },
        { x = 0.0, uri = "image/launch_ui_countdown.png" },
        { x = 1.6, uri = "image/launch_ui_pad.png" },
    }
    for index, spec in ipairs(monitorSpecs) do
        local uiMat = ScreenUIMaterial(spec.uri)
        AddBox(scene, "LaunchMonitor" .. index, Vector3(1.44, 0.88, 0.06),
            Vector3(spec.x, 1.58, 6.92), uiMat and darkMetal or screenMat, Quaternion(-12, 0, 0))
        if uiMat then
            AddScreenQuad(scene, "LaunchMonitorUI" .. index, 1.42, 0.79875,
                Vector3(spec.x, 1.58, 6.92), Quaternion(-12, 0, 0), uiMat, -0.034)
        end
        AddBox(scene, "LaunchMonitorFrame" .. index, Vector3(1.54, 0.98, 0.04),
            Vector3(spec.x, 1.58, 6.96), darkMetal, Quaternion(-12, 0, 0))
        AddBox(scene, "LaunchMonitorLed" .. index, Vector3(1.10, 0.05, 0.02),
            Vector3(spec.x, 1.22, 6.86), (index == 2) and redMat or blueStrip, Quaternion(-12, 0, 0))
    end
    for index, x in ipairs({ -1.7, -0.6, 0.6, 1.7 }) do
        AddBox(scene, "LaunchKeypad" .. index, Vector3(0.92, 0.035, 0.30), Vector3(x, 0.98, 6.18), darkMetal)
        AddCylinder(scene, "LaunchKnob" .. index, Vector3(0.10, 0.06, 0.10),
            Vector3(x + 0.32, 1.02, 6.00), steelMat)
        AddBox(scene, "LaunchKeyLed" .. index, Vector3(0.05, 0.04, 0.02),
            Vector3(x - 0.30, 1.02, 6.02), (index % 2 == 0) and redLedMat or blueStrip)
    end

    -- 两名操作员座椅，让主控台看起来真的有人值守。
    local chairMat = Pbr(Color(0.055, 0.065, 0.08), 0.20, 0.70)
    for index, x in ipairs({ -1.15, 1.15 }) do
        AddBox(scene, "LaunchChairSeat" .. index, Vector3(0.52, 0.10, 0.52), Vector3(x, 0.46, 5.30), chairMat)
        AddBox(scene, "LaunchChairBack" .. index, Vector3(0.52, 0.62, 0.09), Vector3(x, 0.80, 5.56), chairMat,
            Quaternion(8, 0, 0))
        AddCylinder(scene, "LaunchChairPost" .. index, Vector3(0.10, 0.42, 0.10),
            Vector3(x, 0.21, 5.30), midMetal)
        AddCylinder(scene, "LaunchChairBase" .. index, Vector3(0.56, 0.04, 0.56),
            Vector3(x, 0.02, 5.30), darkMetal)
    end

    -- 右墙发射任务总览大屏。
    local statusMat = ScreenUIMaterial("image/launch_ui_status.png")
    AddBox(scene, "LaunchStatusFrame", Vector3(0.10, 1.98, 3.42), Vector3(hw - 0.10, 2.45, 2.60), darkMetal)
    AddBox(scene, "LaunchStatusBody", Vector3(0.05, 1.82, 3.24), Vector3(hw - 0.15, 2.45, 2.60),
        statusMat and cavityMat or screenMat)
    if statusMat then
        -- 贴图朝房间内侧（-X）；x 必须落在机身朝房一面的前方，否则会被箱体挡住。
        AddScreenQuad(scene, "LaunchStatusUI", 3.20, 1.80, Vector3(hw - 0.19, 2.45, 2.60),
            Quaternion(90, Vector3.UP), statusMat, 0.0)
    end
    AddBox(scene, "LaunchStatusRailT", Vector3(0.12, 0.06, 3.46), Vector3(hw - 0.14, 3.46, 2.60), redMat)
    AddBox(scene, "LaunchStatusRailB", Vector3(0.12, 0.06, 3.46), Vector3(hw - 0.14, 1.44, 2.60), redMat)

    -- 左墙任务看板：任务徽标与流程图，补足墙面细节。
    local boardMat = Pbr(Color(0.05, 0.07, 0.09), 0.25, 0.60)
    AddBox(scene, "LaunchBoard", Vector3(0.08, 1.60, 3.20), Vector3(-hw + 0.12, 2.40, 2.40), boardMat)
    AddBox(scene, "LaunchBoardHeader", Vector3(0.05, 0.16, 3.10), Vector3(-hw + 0.15, 3.14, 2.40), redMat)
    for index, z in ipairs({ 1.20, 2.00, 2.80, 3.60 }) do
        AddBox(scene, "LaunchBoardCard" .. index, Vector3(0.04, 0.42, 0.70),
            Vector3(-hw + 0.17, 2.55, z), (index % 2 == 0) and midMetal or blueStrip)
    end

    -- 左侧遥测工位：两张靠墙操作台，屏幕上滚着轨道与倒计时数据。
    ---@type {z:number, uri:string}[]
    local deskSpecs = {
        { z = -2.20, uri = "image/launch_ui_trajectory.png" },
        { z = -4.80, uri = "image/launch_ui_countdown.png" },
    }
    for index, spec in ipairs(deskSpecs) do
        AddBox(scene, "LaunchDeskTop" .. index, Vector3(0.80, 0.07, 1.70),
            Vector3(-5.55, 0.76, spec.z), steelMat)
        AddBox(scene, "LaunchDeskLegA" .. index, Vector3(0.07, 0.72, 0.07),
            Vector3(-5.88, 0.36, spec.z - 0.72), midMetal)
        AddBox(scene, "LaunchDeskLegB" .. index, Vector3(0.07, 0.72, 0.07),
            Vector3(-5.88, 0.36, spec.z + 0.72), midMetal)
        AddBox(scene, "LaunchDeskLegC" .. index, Vector3(0.07, 0.72, 0.07),
            Vector3(-5.24, 0.36, spec.z - 0.72), midMetal)
        AddBox(scene, "LaunchDeskLegD" .. index, Vector3(0.07, 0.72, 0.07),
            Vector3(-5.24, 0.36, spec.z + 0.72), midMetal)
        AddBox(scene, "LaunchDeskMonitor" .. index, Vector3(0.07, 0.56, 0.98),
            Vector3(-5.74, 1.24, spec.z), darkMetal)
        local uiMat = ScreenUIMaterial(spec.uri)
        if uiMat then
            AddScreenQuad(scene, "LaunchDeskUI" .. index, 0.92, 0.5175,
                Vector3(-5.70, 1.24, spec.z), Quaternion(-90, Vector3.UP), uiMat, 0.0)
        else
            AddBox(scene, "LaunchDeskFallback" .. index, Vector3(0.02, 0.50, 0.90),
                Vector3(-5.70, 1.24, spec.z), screenMat)
        end
        AddBox(scene, "LaunchDeskKeypad" .. index, Vector3(0.30, 0.03, 0.56),
            Vector3(-5.28, 0.81, spec.z), darkMetal)
        AddBox(scene, "LaunchDeskLamp" .. index, Vector3(0.16, 0.05, 0.16),
            Vector3(-5.62, 1.02, spec.z + 0.66),
            Pbr(Color(0.80, 0.76, 0.55), 0.0, 0.40, Color(1.2, 1.05, 0.65)))
    end
    -- 门口补给箱与挂在墙上的灭火器。
    local crateMat = Pbr(Color(0.13, 0.16, 0.13), 0.20, 0.55)
    AddBox(scene, "LaunchCrateA", Vector3(1.10, 0.60, 0.90), Vector3(-2.90, 0.30, -6.60), crateMat)
    AddBox(scene, "LaunchCrateB", Vector3(0.80, 0.50, 0.70), Vector3(-2.62, 0.85, -6.62), crateMat)
    AddBox(scene, "LaunchCrateBandA", Vector3(1.14, 0.06, 0.94), Vector3(-2.90, 0.48, -6.60), hazardMat)
    AddBox(scene, "LaunchCrateBandB", Vector3(0.84, 0.05, 0.74), Vector3(-2.62, 1.02, -6.62), hazardMat)
    AddCylinder(scene, "LaunchExtinguisher", Vector3(0.26, 0.70, 0.26),
        Vector3(-6.55, 1.05, -3.30), redMat)
    AddBox(scene, "LaunchExtinguisherSign", Vector3(0.03, 0.30, 0.30),
        Vector3(-6.82, 1.95, -3.30), redMat)

    -- 两台装甲保险箱：深蓝灰柜体 + 红色警示灯。
    local safeBodyL = Pbr(Color(0.09, 0.11, 0.14), 0.40, 0.46)
    local safeBodyR = Pbr(Color(0.09, 0.11, 0.14), 0.40, 0.46)
    local leftPivot = BuildSafe(scene, "LaunchSafeLeft", -5.75, 8.0,
        safeBodyL, midMetal, steelMat, screenMat, cavityMat, steelMat, goldMat)
    local rightPivot = BuildSafe(scene, "LaunchSafeRight", 5.75, 8.0,
        safeBodyR, midMetal, steelMat, screenMat, cavityMat, steelMat, goldMat)
    AddBox(scene, "LaunchSafeLampL", Vector3(0.16, 0.09, 0.16), Vector3(-5.75, 1.62, 7.60), redLedMat)
    AddBox(scene, "LaunchSafeLampR", Vector3(0.16, 0.09, 0.16), Vector3(5.75, 1.62, 7.60), redLedMat)

    -- 右侧地面应急武器箱（箱盖向玩家一侧翻开）。
    local caseX, caseZ = 5.50, 3.35
    local caseBodyMat = Pbr(Color(0.07, 0.10, 0.09), 0.30, 0.50)
    local caseTrimMat = Pbr(Color(0.22, 0.24, 0.20), 0.65, 0.38)
    AddBox(scene, "LaunchWeaponCaseBody", Vector3(0.62, 0.30, 1.6), Vector3(caseX, 0.17, caseZ), caseBodyMat)
    AddBox(scene, "LaunchWeaponCaseBandA", Vector3(0.66, 0.06, 0.10), Vector3(caseX, 0.20, caseZ - 0.62), caseTrimMat)
    AddBox(scene, "LaunchWeaponCaseBandB", Vector3(0.66, 0.06, 0.10), Vector3(caseX, 0.20, caseZ + 0.62), caseTrimMat)
    AddBox(scene, "LaunchWeaponCaseFoam", Vector3(0.52, 0.04, 1.48), Vector3(caseX, 0.33, caseZ), cavityMat)
    AddBox(scene, "LaunchWeaponCaseRifle", Vector3(0.18, 0.06, 0.98), Vector3(caseX + 0.06, 0.37, caseZ - 0.10), midMetal)
    AddBox(scene, "LaunchWeaponCaseStock", Vector3(0.16, 0.05, 0.22), Vector3(caseX + 0.06, 0.37, caseZ + 0.58), midMetal)
    AddBox(scene, "LaunchWeaponCaseMagA", Vector3(0.14, 0.10, 0.10), Vector3(caseX - 0.16, 0.40, caseZ - 0.38), goldMat)
    AddBox(scene, "LaunchWeaponCaseMagB", Vector3(0.14, 0.10, 0.10), Vector3(caseX - 0.16, 0.40, caseZ - 0.20), goldMat)
    local weaponLid = scene:CreateChild("LaunchWeaponCaseLidPivot")
    weaponLid.position = Vector3(caseX - 0.29, 0.33, caseZ)
    AddBox(weaponLid, "LaunchWeaponCaseLid", Vector3(0.62, 0.10, 1.6), Vector3(0.29, 0.05, 0), caseBodyMat)
    AddBox(weaponLid, "LaunchWeaponCaseLidRailA", Vector3(0.66, 0.04, 0.06), Vector3(0.29, 0.105, -0.77), caseTrimMat)
    AddBox(weaponLid, "LaunchWeaponCaseLidRailB", Vector3(0.66, 0.04, 0.06), Vector3(0.29, 0.105, 0.77), caseTrimMat)
    AddBox(weaponLid, "LaunchWeaponCaseLatchA", Vector3(0.06, 0.10, 0.10), Vector3(0.56, 0.00, -0.44), goldMat)
    AddBox(weaponLid, "LaunchWeaponCaseLatchB", Vector3(0.06, 0.10, 0.10), Vector3(0.56, 0.00, 0.44), goldMat)

    -- 左墙航天服柜：复用白大褂透明贴图，染成白色舱外服。
    local suitTexture = cache:GetResource("Texture2D", "image/room_coat.png")
    local suitBaseColor = Color(0.92, 0.94, 0.97, 1.0)
    local suitMat
    if suitTexture then
        suitMat = Material:new()
        suitMat:SetTechnique(0, cache:GetResource("Technique", "Techniques/DiffUnlitAlpha.xml"))
        suitMat:SetTexture(TU_DIFFUSE, suitTexture)
        suitMat:SetShaderParameter("MatDiffColor", Variant(suitBaseColor))
        suitMat.cullMode = CULL_NONE
    else
        print("[发射指挥舱] 航天服贴图缺失，使用纯色替代")
        suitMat = Pbr(Color(0.84, 0.86, 0.90), 0.0, 0.85)
    end
    AddBox(scene, "LaunchSuitCabinet", Vector3(0.30, 2.30, 1.45), Vector3(-6.30, 1.15, 6.20), darkMetal)
    AddBox(scene, "LaunchSuitCabinetFrame", Vector3(0.34, 0.10, 1.55), Vector3(-6.30, 2.34, 6.20), redMat)
    AddBox(scene, "LaunchSuitCabinetLight", Vector3(0.06, 0.05, 1.35), Vector3(-6.48, 2.20, 6.20), lampMat)
    -- 柜体朝房一面在 x = -6.15，贴图必须站在它前面才不会埋进柜子里。
    AddModel(scene, cache:GetResource("Model", "Models/Plane.mdl"), "LaunchSuit",
        Vector3(0.95, 1.0, 1.30), Vector3(-6.12, 1.45, 6.20), suitMat,
        Quaternion(-90, Vector3.UP) * Quaternion(-90, Vector3.RIGHT))
    AddBox(scene, "LaunchSuitSign", Vector3(0.02, 0.20, 0.90), Vector3(-6.10, 2.52, 6.20), redMat)

    -- 右墙遥测服务器机柜排：最靠近入口的一台可搜刮，中间槽位折出屏幕。
    local rackFrameMat = Pbr(Color(0.20, 0.23, 0.26), 0.55, 0.42)
    local rackBladeMat = Pbr(Color(0.08, 0.09, 0.11), 0.45, 0.50)
    local rackVentMat = Pbr(Color(0.06, 0.14, 0.22), 0.30, 0.45, Color(0.10, 0.45, 0.85))
    local ledGreen, ledAmber, ledRed = {}, {}, {}
    local rackBlades, rackVents = {}, {}, {}
    local serverZs = { -2.55, -1.15, 0.25 }
    local serverScreenPivot
    for index, z in ipairs(serverZs) do
        local frontX = 5.95
        AddBox(scene, "LaunchServerBody" .. index, Vector3(0.78, 2.50, 1.10),
            Vector3(6.34, 1.25, z), darkMetal)
        AddBox(scene, "LaunchServerFace" .. index, Vector3(0.02, 2.20, 0.96),
            Vector3(frontX - 0.01, 1.25, z), cavityMat)
        AddBox(scene, "LaunchServerBandT" .. index, Vector3(0.07, 0.07, 1.10),
            Vector3(frontX, 2.43, z), rackFrameMat)
        AddBox(scene, "LaunchServerBandB" .. index, Vector3(0.07, 0.07, 1.10),
            Vector3(frontX, 0.07, z), rackFrameMat)
        AddBox(scene, "LaunchServerRailA" .. index, Vector3(0.07, 2.42, 0.07),
            Vector3(frontX, 1.25, z - 0.52), rackFrameMat)
        AddBox(scene, "LaunchServerRailB" .. index, Vector3(0.07, 2.42, 0.07),
            Vector3(frontX, 1.25, z + 0.52), rackFrameMat)
        AddBox(scene, "LaunchServerFoot" .. index, Vector3(0.82, 0.06, 1.16),
            Vector3(6.34, 0.03, z), rackFrameMat)
        ledGreen[#ledGreen + 1] = { pos = Vector3(frontX - 0.03, 2.30, z - 0.32),
            scale = Vector3(0.03, 0.05, 0.08) }
        for row = 1, 8 do
            local y = 0.60 + (row - 1) * 0.215
            rackBlades[#rackBlades + 1] = { pos = Vector3(frontX - 0.03, y, z),
                scale = Vector3(0.03, 0.14, 0.88) }
            local bucket = (row + index) % 3
            local ledList = bucket == 0 and ledGreen or bucket == 1 and ledAmber or ledRed
            ledList[#ledList + 1] = { pos = Vector3(frontX - 0.055, y, z + 0.34),
                scale = Vector3(0.02, 0.03, 0.05) }
        end
        for vent = 1, 3 do
            rackVents[#rackVents + 1] = { pos = Vector3(frontX - 0.035, 0.30, z - 0.32 + (vent - 1) * 0.32),
                scale = Vector3(0.03, 0.34, 0.20) }
        end
        if index == #serverZs then
            serverScreenPivot = scene:CreateChild("LaunchServerScreenPivot")
            serverScreenPivot.position = Vector3(frontX, 1.38, z)
            AddBox(serverScreenPivot, "LaunchServerScreenBezel", Vector3(0.06, 0.40, 0.74),
                Vector3(-0.02, -0.20, 0), darkMetal)
            AddBox(serverScreenPivot, "LaunchServerScreen", Vector3(0.02, 0.32, 0.62),
                Vector3(-0.055, -0.20, 0), screenMat)
            AddBox(serverScreenPivot, "LaunchServerScreenHandle", Vector3(0.03, 0.04, 0.20),
                Vector3(-0.06, -0.37, 0), goldMat)
        end
    end
    AddInstances(scene, "LaunchRackBlades", "Models/Box.mdl", rackBladeMat, rackBlades)
    AddInstances(scene, "LaunchRackVents", "Models/Box.mdl", rackVentMat, rackVents)
    AddInstances(scene, "LaunchLedGreen", "Models/Box.mdl", screenMat, ledGreen)
    AddInstances(scene, "LaunchLedAmber", "Models/Box.mdl",
        Pbr(Color(0.30, 0.16, 0.02), 0.20, 0.40, Color(0.90, 0.45, 0.06)), ledAmber)
    AddInstances(scene, "LaunchLedRed", "Models/Box.mdl", redLedMat, ledRed)

    ----------------------------------------------------------------------
    -- 窗外：发射工位、发射塔与待发火箭，构成指挥舱的主要视觉记忆点。
    ----------------------------------------------------------------------
    local padGroundMat = Pbr(Color(0.10, 0.11, 0.12), 0.0, 0.88)
    local padMat = Pbr(Color(0.32, 0.33, 0.34), 0.0, 0.80)
    local towerMat = Pbr(Color(0.18, 0.20, 0.22), 0.70, 0.40)
    local rocketWhite = Pbr(Color(0.86, 0.88, 0.90), 0.15, 0.35)
    local rocketRed = Pbr(Color(0.62, 0.10, 0.08), 0.20, 0.45)
    local rocketDark = Pbr(Color(0.10, 0.10, 0.11), 0.55, 0.42)

    AddBox(scene, "LaunchPadGround", Vector3(150, 1.0, 100), Vector3(0, -1.0, 55), padGroundMat)
    AddCylinder(scene, "LaunchPadDeck", Vector3(15, 0.5, 15), Vector3(2.2, -0.25, 35.0), padMat)
    AddBox(scene, "LaunchPadTrench", Vector3(2.0, 0.15, 9.0), Vector3(2.2, 0.05, 35.0), cavityMat)
    -- 工位画线：以塔架为圆心的警示圈与两条进场引导线。
    AddCylinder(scene, "LaunchPadRing", Vector3(19.0, 0.06, 19.0), Vector3(2.2, -0.47, 35.0), hazardMat)
    AddCylinder(scene, "LaunchPadRingInner", Vector3(17.4, 0.06, 17.4), Vector3(2.2, -0.46, 35.0), padGroundMat)
    AddBox(scene, "LaunchPadLaneA", Vector3(0.24, 0.04, 26.0), Vector3(-4.6, -0.48, 31.0), hazardBlack)
    AddBox(scene, "LaunchPadLaneB", Vector3(0.24, 0.04, 26.0), Vector3(9.0, -0.48, 31.0), hazardBlack)
    -- 进场滑行道灯：两排小灯把窗外的纵深拉出来。
    local taxiLampMat = Pbr(Color(0.85, 0.72, 0.30), 0.0, 0.35, Color(1.4, 1.05, 0.35))
    local taxiLamps = {}
    for index = 1, 7 do
        local z = 19.0 + (index - 1) * 3.2
        taxiLamps[#taxiLamps + 1] = { pos = Vector3(-3.2, 0.10, z), scale = Vector3(0.16, 0.10, 0.16) }
        taxiLamps[#taxiLamps + 1] = { pos = Vector3(7.6, 0.10, z), scale = Vector3(0.16, 0.10, 0.16) }
    end
    AddInstances(scene, "LaunchTaxiLamps", "Models/Box.mdl", taxiLampMat, taxiLamps)
    -- 塔架的立柱、横梁和斜撑同材质合批，保留模型、角度与轮廓。
    ---@type {pos: Vector3, scale: Vector3, rot: Quaternion?}[]
    local towerParts = {}
    local function TowerPart(pos, scale, rot)
        towerParts[#towerParts + 1] = { pos = pos, scale = scale, rot = rot }
    end
    for _, corner in ipairs({ { -1, -1 }, { 1, -1 }, { -1, 1 }, { 1, 1 } }) do
        TowerPart(Vector3(2.6 + corner[1] * 1.3, 5.7, 35.4 + corner[2] * 1.3), Vector3(0.24, 11.4, 0.24))
    end
    for level = 1, 6 do
        local y = level * 1.85
        TowerPart(Vector3(2.6, y, 34.15), Vector3(2.8, 0.14, 0.14))
        TowerPart(Vector3(2.6, y, 36.65), Vector3(2.8, 0.14, 0.14))
        TowerPart(Vector3(1.33, y, 35.4), Vector3(0.14, 0.14, 2.6))
        TowerPart(Vector3(3.87, y, 35.4), Vector3(0.14, 0.14, 2.6))
    end
    for bay = 1, 5 do
        local y = (bay + 0.5) * 1.85
        TowerPart(Vector3(2.6, y, 34.15), Vector3(3.32, 0.08, 0.08), Quaternion(0, 0, 32))
        TowerPart(Vector3(2.6, y, 34.15), Vector3(3.32, 0.08, 0.08), Quaternion(0, 0, -32))
    end
    TowerPart(Vector3(2.6, 11.6, 35.4), Vector3(3.0, 0.35, 3.0))
    TowerPart(Vector3(4.0, 11.95, 35.4), Vector3(3.6, 0.16, 0.18))
    AddInstances(scene, "LaunchTowerFrame", "Models/Box.mdl", towerMat, towerParts)
    AddBox(scene, "LaunchTowerBeacon", Vector3(0.22, 0.22, 0.22), Vector3(2.6, 12.15, 35.4), redLedMat)
    -- 塔架层间工作灯：夜间最抓眼的细节。
    local towerLampMat = Pbr(Color(0.90, 0.86, 0.55), 0.0, 0.35, Color(1.5, 1.25, 0.55))
    for index, y in ipairs({ 3.6, 5.5, 7.4, 9.3 }) do
        AddBox(scene, "LaunchTowerLamp" .. index, Vector3(0.18, 0.18, 0.08),
            Vector3(3.87, y, 34.15), towerLampMat)
    end
    -- 塔架与火箭之间的勤务臂。
    for index, y in ipairs({ 4.2, 6.6 }) do
        AddBox(scene, "LaunchServiceArm" .. index, Vector3(2.2, 0.16, 0.34),
            Vector3(4.95, y, 35.0), towerMat)
    end
    -- 待发火箭：白色箭体 + 红色环带 + 整流罩 + 尾部喷管。
    AddCylinder(scene, "LaunchRocketBody", Vector3(2.1, 10.6, 2.1), Vector3(6.0, 5.7, 35.0), rocketWhite)
    AddCylinder(scene, "LaunchRocketBandA", Vector3(2.16, 0.30, 2.16), Vector3(6.0, 2.3, 35.0), rocketRed)
    AddCylinder(scene, "LaunchRocketBandB", Vector3(2.16, 0.30, 2.16), Vector3(6.0, 4.6, 35.0), rocketRed)
    AddCylinder(scene, "LaunchRocketInterstage", Vector3(1.95, 0.90, 1.95), Vector3(6.0, 11.45, 35.0), rocketDark)
    AddModel(scene, cache:GetResource("Model", "Models/Cone.mdl"), "LaunchRocketFairing",
        Vector3(2.1, 2.0, 2.1), Vector3(6.0, 12.9, 35.0), rocketWhite)
    for index, x in ipairs({ 5.45, 6.55 }) do
        AddModel(scene, cache:GetResource("Model", "Models/Cone.mdl"), "LaunchRocketNozzle" .. index,
            Vector3(0.85, 0.9, 0.85), Vector3(x, 0.0, 35.0), rocketDark, Quaternion(180, 0, 0))
    end
    AddBox(scene, "LaunchRocketFinA", Vector3(0.09, 1.4, 0.9), Vector3(5.02, 1.3, 35.0), rocketRed)
    AddBox(scene, "LaunchRocketFinB", Vector3(0.09, 1.4, 0.9), Vector3(6.98, 1.3, 35.0), rocketRed)
    -- 工位泛光灯与警示灯。
    local floodMat = Pbr(Color(0.95, 0.95, 0.88), 0.0, 0.30, Color(1.6, 1.55, 1.30))
    for index, spot in ipairs({ { -3.6, 30.0 }, { 12.2, 30.0 }, { -3.6, 40.0 }, { 12.2, 40.0 } }) do
        AddCylinder(scene, "LaunchFloodPole" .. index, Vector3(0.14, 6.5, 0.14),
            Vector3(spot[1], 3.25, spot[2]), towerMat)
        AddBox(scene, "LaunchFloodLamp" .. index, Vector3(1.0, 0.40, 0.34),
            Vector3(spot[1], 6.5, spot[2]), floodMat)
    end
    AddBox(scene, "LaunchPadBeaconA", Vector3(0.24, 0.24, 0.24), Vector3(-3.6, 6.75, 30.0), redLedMat)
    AddBox(scene, "LaunchPadBeaconB", Vector3(0.24, 0.24, 0.24), Vector3(12.2, 6.75, 30.0), redLedMat)
    -- 远景厂房与储罐剪影，补足地平线上的层次。
    local farWallMat = Pbr(Color(0.045, 0.055, 0.075), 0.0, 0.85)
    for index, spec in ipairs({
        { pos = { -40, 3.6, 76 }, size = { 28, 7.2, 12 } },
        { pos = { 34, 2.6, 82 }, size = { 22, 5.2, 10 } },
        { pos = { 2, 2.0, 90 }, size = { 40, 4.0, 8 } },
    }) do
        AddBox(scene, "LaunchFarBuilding" .. index, Vector3(spec.size[1], spec.size[2], spec.size[3]),
            Vector3(spec.pos[1], spec.pos[2], spec.pos[3]), farWallMat)
    end
    for index, spec in ipairs({ { -20, 74 }, { -14, 74 }, { 24, 72 } }) do
        AddCylinder(scene, "LaunchFarTank" .. index, Vector3(4.6, 5.6, 4.6),
            Vector3(spec[1], 2.3, spec[2]), farWallMat)
    end
    -- 星空与月亮：远景点缀，让窗外不是一块纯黑。
    local starMat = Pbr(Color(0.8, 0.85, 0.9), 0.0, 0.5, Color(0.9, 0.95, 1.0))
    local stars = {}
    for index = 1, 44 do
        local sx = -66 + (index * 47) % 132
        local sy = 6.0 + (index * 17) % 10
        local sz = 98 + (index * 9) % 10
        stars[#stars + 1] = { pos = Vector3(sx, sy, sz), scale = Vector3(0.22, 0.22, 0.12) }
    end
    AddInstances(scene, "LaunchStars", "Models/Box.mdl", starMat, stars)
    AddSphere(scene, "LaunchMoon", Vector3(2.4, 2.4, 2.4), Vector3(-16.0, 9.0, 104),
        Pbr(Color(0.80, 0.84, 0.90), 0.0, 0.9, Color(0.60, 0.63, 0.68)))

    -- 可搜刮高亮：与总控中心相同的呼吸发光规则。
    local SAFE_GLOW = Color(0.95, 0.72, 0.26)
    local CONSOLE_GLOW = Color(0.20, 0.75, 1.0)
    local CASE_GLOW = Color(0.95, 0.72, 0.26)
    local SERVER_GLOW = Color(0.95, 0.76, 0.24)
    local SUIT_GLOW = Color(1.0, 0.94, 0.76)
    ---@type RoomHighlight
    local suitHighlight = { mat = suitMat, emissive = SUIT_GLOW, unlit = true, baseDiffuse = suitBaseColor }

    targets_ = {
        { kind = "safe", chest = safeChests_[1] or 0, name = "主控保险箱",
            focusX = -5.75, focusZ = 7.00, doorPivot = leftPivot, open = 0.0, openTarget = 0.0,
            openAngle = 70.0, openAxis = Vector3.UP,
            highlights = { { mat = safeBodyL, emissive = SAFE_GLOW } } },
        { kind = "safe", chest = safeChests_[2] or 0, name = "备用保险箱",
            focusX = 5.75, focusZ = 7.00, doorPivot = rightPivot, open = 0.0, openTarget = 0.0,
            openAngle = 70.0, openAxis = Vector3.UP,
            highlights = { { mat = safeBodyR, emissive = SAFE_GLOW } } },
        { kind = "computer", chest = computerChest_, name = "发射控制终端",
            focusX = 0.0, focusZ = 5.30, doorPivot = nil, open = 0.0, openTarget = 0.0,
            openAngle = 0.0, openAxis = Vector3.UP,
            highlights = { { mat = consoleBodyMat, emissive = CONSOLE_GLOW } } },
        { kind = "loot", chest = weaponChest_, name = "应急武器箱", actionLabel = "搜刮应急武器箱",
            focusX = 4.55, focusZ = 3.35, doorPivot = weaponLid, open = 0.0, openTarget = 0.0,
            openAngle = 75.0, openAxis = Vector3.FORWARD,
            highlights = { { mat = caseBodyMat, emissive = CASE_GLOW } } },
        { kind = "loot", chest = serverChest_, name = "遥测服务器", actionLabel = "搜刮遥测服务器",
            focusX = 5.30, focusZ = 0.25, doorPivot = serverScreenPivot, open = 0.0, openTarget = 0.0,
            openAngle = -70.0, openAxis = Vector3.FORWARD,
            highlights = { { mat = rackFrameMat, emissive = SERVER_GLOW } } },
        { kind = "loot", chest = coatChest_, name = "航天服", actionLabel = "搜刮航天服",
            focusX = -5.85, focusZ = 6.20, doorPivot = nil, open = 0.0, openTarget = 0.0,
            openAngle = 0.0, openAxis = Vector3.UP,
            highlights = { suitHighlight } },
    }

    -- 灯光：冷白主光、主控台蓝光、窗口红色警戒泛光与入口补光。
    local mainLightNode = scene:CreateChild("LaunchLightMain")
    mainLightNode.position = Vector3(0, 3.55, -0.8)
    local mainLight = mainLightNode:CreateComponent("Light")
    mainLight.lightType = LIGHT_POINT
    mainLight.color = Color(0.86, 0.92, 1.0)
    mainLight.brightness = 2.5
    mainLight.range = 26.0
    mainLight.castShadows = false

    -- 两盏洗墙灯覆盖范围与主灯重叠；触屏设备保留主灯和窗口照明，减少逐像素照明开销。
    if not mobile_ then
        for side, x in ipairs({ -5.6, 5.6 }) do
            local washNode = scene:CreateChild("LaunchLightWash" .. side)
            washNode.position = Vector3(x, 3.30, -2.0)
            local washLight = washNode:CreateComponent("Light")
            washLight.lightType = LIGHT_POINT
            washLight.color = Color(0.62, 0.74, 0.92)
            washLight.brightness = 1.3
            washLight.range = 13.0
            washLight.castShadows = false
        end
    end

    local consoleLightNode = scene:CreateChild("LaunchLightConsole")
    consoleLightNode.position = Vector3(0, 2.9, 5.6)
    local consoleLight = consoleLightNode:CreateComponent("Light")
    consoleLight.lightType = LIGHT_POINT
    consoleLight.color = Color(0.32, 0.72, 1.0)
    consoleLight.brightness = 1.6
    consoleLight.range = 11.0
    consoleLight.castShadows = false

    local alertLightNode = scene:CreateChild("LaunchLightAlert")
    alertLightNode.position = Vector3(0, 3.2, 7.9)
    local alertLight = alertLightNode:CreateComponent("Light")
    alertLight.lightType = LIGHT_POINT
    alertLight.color = Color(1.0, 0.30, 0.22)
    alertLight.brightness = 0.7
    alertLight.range = 9.0
    alertLight.castShadows = false

    -- 窗外工位的泛光：一盏主灯打箭体与塔架下半段，一盏补灯点亮塔顶。
    local padLightNode = scene:CreateChild("LaunchLightPad")
    padLightNode.position = Vector3(4.2, 7.0, 30.0)
    local padLight = padLightNode:CreateComponent("Light")
    padLight.lightType = LIGHT_POINT
    padLight.color = Color(0.78, 0.86, 1.0)
    padLight.brightness = 4.5
    padLight.range = 30.0
    padLight.castShadows = false

    local padLightTopNode = scene:CreateChild("LaunchLightPadTop")
    padLightTopNode.position = Vector3(2.6, 10.5, 36.0)
    local padLightTop = padLightTopNode:CreateComponent("Light")
    padLightTop.lightType = LIGHT_POINT
    padLightTop.color = Color(1.0, 0.80, 0.55)
    padLightTop.brightness = 2.2
    padLightTop.range = 18.0
    padLightTop.castShadows = false

    if not mobile_ then
        local entryLightNode = scene:CreateChild("LaunchLightEntry")
        entryLightNode.position = Vector3(0, 2.7, -7.6)
        local entryLight = entryLightNode:CreateComponent("Light")
        entryLight.lightType = LIGHT_POINT
        entryLight.color = Color(0.80, 0.90, 1.0)
        entryLight.brightness = 1.2
        entryLight.range = 10.0
        entryLight.castShadows = false
    end
end

local function EnsureScene()
    if scene_ then return end
    scene_ = Scene()
    scene_:CreateComponent("Octree")
    if roomKey_ == "reactor" then
        BuildReactorScene(scene_ --[[@as Scene]])
    elseif roomKey_ == "launch" then
        BuildLaunchScene(scene_ --[[@as Scene]])
    else
        BuildScene(scene_ --[[@as Scene]])
    end

    cameraNode_ = scene_:CreateChild("RoomCamera")
    cameraNode_.position = Vector3(spawnX_, EYE_HEIGHT, spawnZ_)
    camera_ = cameraNode_:CreateComponent("Camera")
    camera_.fov = 68.0
    camera_.nearClip = 0.05
    camera_.farClip = roomFarClip_
    -- 视口只建一次；进入/离开容器复用同一个 Viewport 对象。
    sceneView_ = Viewport:new(scene_ --[[@as Scene]], camera_)
    print("[房卡房间] 3D 场景已创建：" .. roomLabel_)
end

-- 渲染上限只在真正进/出 3D 房间时切换，容器界面开合不触碰，避免重建渲染目标。
local function ApplyRenderScale()
    if not mobile_ or renderScaleApplied_ then return end
    savedShortSide_ = renderer:GetMaxRenderShortSide()
    renderScaleApplied_ = true
    local limit = roomKey_ == "launch" and MOBILE_LAUNCH_RENDER_SHORT_SIDE or MOBILE_RENDER_SHORT_SIDE
    if savedShortSide_ > 0 then limit = math.min(limit, savedShortSide_) end
    renderer:SetMaxRenderShortSide(limit)
end

-- 0 表示不限制，必须显式写回原值（包括原本就是 0 的情况）。
local function RestoreRenderScale()
    if not mobile_ or not renderScaleApplied_ then return end
    renderScaleApplied_ = false
    renderer:SetMaxRenderShortSide(savedShortSide_)
    savedShortSide_ = 0
end

local function AttachViewport()
    if not scene_ or not sceneView_ then return false end
    scene_:SetUpdateEnabled(true)
    if camera_ then camera_.viewMask = savedViewMask_ end
    if viewportAttached_ then return true end
    renderer:SetViewport(0, sceneView_)
    viewportAttached_ = true
    ApplyRenderScale()
    return true
end

-- 进入容器界面：视口与渲染目标都保留，只让相机不绘制任何物体。
-- 这样返回房间时不需要重新分配渲染目标（移动端退出容器卡顿的主因）。
local function SuspendViewport()
    if not viewportAttached_ then return end
    if camera_ then
        savedViewMask_ = camera_:GetViewMask()
        camera_.viewMask = 0
    end
    if scene_ then scene_:SetUpdateEnabled(false) end
end

local function DetachViewport()
    if viewportAttached_ then
        renderer:SetNumViewports(0)
        viewportAttached_ = false
    end
end

-- 丢弃场景时必须先解绑视口，再显式 Dispose，避免把销毁推迟到某次 GC。
local function ReleaseScene()
    DetachViewport()
    sceneView_ = nil
    if scene_ then
        scene_:Dispose()
        scene_ = nil
    end
    camera_, cameraNode_ = nil, nil
    targets_ = {}
    focusTarget_ = nil
    screenMat_ = nil
    savedViewMask_ = 0xFFFFFFFF
    loading_ = false
    promptState_ = ""
end

---@param limited boolean
local function SetIdleFrameRate(limited)
    if not mobile_ then return end
    local first = not fpsConfigured_
    if first then
        prevMaxFps_ = engine:GetMaxFps()
        fpsConfigured_ = true
    end
    if not first and limited == fpsLimited_ then return end
    fpsLimited_ = limited
    engine:SetMaxFps(limited and MOBILE_IDLE_FPS or MOBILE_ACTIVE_FPS)
end

local function RestoreFrameRate()
    if not mobile_ or not fpsConfigured_ then return end
    fpsConfigured_, fpsLimited_ = false, false
    engine:SetMaxFps(prevMaxFps_)
end

local function ApplyCamera()
    if not cameraNode_ then return end
    cameraNode_.position = Vector3(playerX_, EYE_HEIGHT, playerZ_)
    cameraNode_.rotation = Quaternion(yaw_, Vector3.UP) * Quaternion(pitch_, Vector3.RIGHT)
    cameraDirty_ = false
end

-- 所有视角输入（鼠标拖动 / 触摸滑动）都走这里：只改角度并置脏，位置无关。
---@param deltaYaw number
---@param deltaPitch number
local function RotateView(deltaYaw, deltaPitch)
    if deltaYaw == 0 and deltaPitch == 0 then return end
    yaw_ = yaw_ + deltaYaw
    pitch_ = Clamp(pitch_ + deltaPitch, -PITCH_LIMIT, PITCH_LIMIT)
    cameraDirty_ = true
    idleTime_ = 0.0
end

local function UpdateControlHints()
    if hintLabel_ then
        hintLabel_:SetText(mobile_ and "左侧摇杆移动 · 右侧滑动环视 · 靠近保险箱/电脑点击互动"
            or "WASD / 方向键移动 · 按住左键拖动环视 · 靠近保险箱/电脑按 E")
    end
    if promptPanel_ then promptPanel_:SetStyle({ bottom = mobile_ and 232 or 96 }) end
end

local function EnableTouchMode()
    if mobile_ then return end
    mobile_ = true
    VirtualControls.SetMobileMode(true)
    UpdateControlHints()
    if viewportAttached_ then ApplyRenderScale() end
    if visible_ and not loading_ then SetIdleFrameRate(false) end
    print("[房卡房间] 已识别触屏输入，启用移动控制与渲染设置")
end

---@param event PointerEvent
local function BeginTouchLook(event)
    if not event:IsTouch() then return end
    -- 即使触点落在门禁按钮上，也先识别设备，确保建场前就能启用移动配置。
    EnableTouchMode()
    if not visible_ or loading_ or lookPointer_ ~= nil then return end
    if event.x < graphics:GetWidth() * 0.5 then return end
    local scale = UI.GetScale()
    if UI.FindWidgetAt(event.x / scale, event.y / scale) then return end
    lookPointer_ = event.pointerId
    idleTime_ = 0.0
    SetIdleFrameRate(false)
end

---@param event PointerEvent
local function MoveTouchLook(event)
    if event.pointerId ~= lookPointer_ then return end
    -- 全局指针事件使用屏幕像素；即使手指滑过中线，也沿用最初的环视触点。
    local shortSide = math.min(graphics:GetWidth(), graphics:GetHeight())
    if shortSide > 0 then
        local scale = TOUCH_LOOK_DEGREES / shortSide
        RotateView(event.deltaX * scale, event.deltaY * scale)
    end
end

---@param event PointerEvent
local function EndTouchLook(event)
    if event.pointerId == lookPointer_ then lookPointer_ = nil end
end

---@param x number
---@param z number
---@return boolean
local function Blocked(x, z)
    for _, b in ipairs(blockers_) do
        if x > b.minX - PLAYER_RADIUS and x < b.maxX + PLAYER_RADIUS
            and z > b.minZ - PLAYER_RADIUS and z < b.maxZ + PLAYER_RADIUS then
            return true
        end
    end
    return false
end

local function TargetOpened(target)
    if target.kind == "loot" then
        return isLootOpened_(target.chest) or isSafeSearched_(target.chest) or isSafeCleared_(target.chest)
    end
    if target.kind == "computer" then
        -- 电脑没有“搜刮完”的状态，解密成功即可视为已处理。
        return isComputerUnlocked_(target.chest) or isSafeOpened_(target.chest) or isSafeSearched_(target.chest)
    end
    return isSafeOpened_(target.chest) or isSafeSearched_(target.chest)
end

local function RefreshPrompt()
    if not promptPanel_ or not promptLabel_ or not interactButton_ then return end
    local target = visible_ and focusTarget_ or nil
    if not target then
        promptPanel_:Hide()
        return
    end
    local state, label = "locked", ""
    if target.kind == "safe" then
        local cleared = isSafeCleared_(target.chest)
        local opened = isSafeOpened_(target.chest) or isSafeSearched_(target.chest)
        state = cleared and "empty" or opened and "opened" or "locked"
        if state == "empty" then
            label = target.name .. " 已搜空"
        elseif state == "opened" then
            label = target.name .. " 已打开 · 继续搜刮"
        else
            label = target.name .. " · 待破解"
        end
    elseif target.kind == "loot" then
        local cleared = isSafeCleared_(target.chest)
        local opened = TargetOpened(target)
        state = cleared and "empty" or opened and "opened" or "locked"
        if state == "empty" then
            label = target.name .. " · 已搜空"
        elseif state == "opened" then
            label = target.name .. " · 继续搜刮"
        else
            label = target.name .. " · 点击搜刮"
        end
    else
        local unlocked = isComputerUnlocked_(target.chest)
        state = unlocked and "opened" or "locked"
        label = unlocked and (target.name .. " · 查看资料") or (target.name .. " · 待解密")
    end
    local key = target.kind .. ":" .. tostring(target.chest) .. ":" .. state
    if key ~= promptState_ then
        promptState_ = key
        promptLabel_:SetText(label)
        promptLabel_:SetFontColor(state == "empty" and { 130, 148, 146, 255 } or { 224, 237, 235, 255 })
        if state == "empty" then
            interactButton_:SetVisible(false)
        else
            interactButton_:SetVisible(true)
            if target.kind == "computer" then
                interactButton_:SetText(state == "opened" and "查看资料" or "解密电脑")
            elseif target.kind == "loot" then
                interactButton_:SetText(state == "opened" and "继续搜刮" or (target.actionLabel or "搜刮"))
            else
                interactButton_:SetText(state == "opened" and "继续搜刮" or "破解保险箱")
            end
        end
    end
    promptPanel_:Show()
end

---@class RoomViewOptions
---@field title string?
---@field safeChests integer[]?
---@field computerChest integer?
---@field weaponChest integer?
---@field coatChest integer?
---@field onOpenSafe fun(chest: number)|nil
---@field onOpenComputer fun(chest: number)|nil
---@field onOpenLoot fun(chest: number)|nil
---@field isSafeCleared fun(chest: number): boolean|nil
---@field isSafeSearched fun(chest: number): boolean|nil
---@field isSafeOpened fun(chest: number): boolean|nil
---@field isComputerUnlocked fun(chest: number): boolean|nil
---@field isLootOpened fun(chest: number): boolean|nil

---@class RoomViewConfigureOptions
---@field key string 房间布局标识：office / reactor / launch
---@field title string
---@field label string 用于加载页与日志的短名称
---@field safeChests integer[]?
---@field computerChest integer?
---@field weaponChest integer?
---@field coatChest integer?
---@field serverChest integer?

-- 门禁页与加载页的标题、强调色跟随房间切换，避免所有房间都显示“经理室”。
local function ApplyRoomCopy()
    local entryTitle, entrySubtitle, loadTitle, loadSubtitle, accent
    if roomKey_ == "reactor" then
        entryTitle, entrySubtitle = "总控中心 · 门禁", "REACTOR CONTROL ACCESS"
        loadTitle, loadSubtitle = "碧流能源站 · 总控中心", "REACTOR CONTROL CENTER"
    elseif roomKey_ == "launch" then
        entryTitle, entrySubtitle = "指挥舱 · 门禁", "LAUNCH DECK ACCESS"
        loadTitle, loadSubtitle = "苍穹发射场 · 指挥舱", "LAUNCH COMMAND DECK"
        accent = { 236, 92, 84, 255 }
    else
        entryTitle, entrySubtitle = "经理室 · 门禁", "EXECUTIVE OFFICE ACCESS"
        loadTitle, loadSubtitle = "行政楼 · 经理室", "EXECUTIVE OFFICE"
    end
    if entryTitleLabel_ then entryTitleLabel_:SetText(entryTitle) end
    if entrySubtitleLabel_ then entrySubtitleLabel_:SetText(entrySubtitle) end
    if loadingTitleLabel_ then loadingTitleLabel_:SetText(loadTitle) end
    if loadingSubtitleLabel_ then loadingSubtitleLabel_:SetText(loadSubtitle) end
    -- 红卡房间用红色强调，金色房卡沿用黄铜色。
    local barColor = accent or { 212, 168, 92, 255 }
    if loadingBar_ then loadingBar_:SetStyle({ backgroundColor = barColor }) end
    if entryRemainLabel_ then entryRemainLabel_:SetFontColor(barColor) end
end

---@param options RoomViewConfigureOptions
function RoomView.Configure(options)
    roomKey_ = options.key or "office"
    roomLabel_ = options.label or "经理室"
    titleText_ = options.title or titleText_
    local chests = options.safeChests or {}
    safeChests_ = { chests[1] or 0, chests[2] or 0 }
    computerChest_ = options.computerChest or 0
    weaponChest_ = options.weaponChest or 0
    coatChest_ = options.coatChest or 0
    serverChest_ = options.serverChest or 0

    if roomKey_ == "reactor" then
        roomHalfW_, roomHalfD_ = REACTOR_HALF_W, REACTOR_HALF_D
        spawnX_, spawnZ_ = REACTOR_SPAWN_X, REACTOR_SPAWN_Z
        blockers_ = REACTOR_BLOCKERS
    elseif roomKey_ == "launch" then
        roomHalfW_, roomHalfD_ = LAUNCH_HALF_W, LAUNCH_HALF_D
        spawnX_, spawnZ_ = LAUNCH_SPAWN_X, LAUNCH_SPAWN_Z
        blockers_ = LAUNCH_BLOCKERS
    else
        roomHalfW_, roomHalfD_ = ROOM_HALF_W, ROOM_HALF_D
        spawnX_, spawnZ_ = SPAWN_X, SPAWN_Z
        blockers_ = BLOCKERS
    end

    -- 换了房间布局就丢掉旧场景，下一次进入时按新布局重建。
    if configuredKey_ ~= roomKey_ then
        configuredKey_ = roomKey_
        if visible_ then RoomView.Hide(true) end
        RestoreRenderScale()
        ReleaseScene()
    end
    ApplyRoomCopy()
    if title_ then title_:SetText(titleText_) end
    print("[房卡房间] 已配置房间：" .. roomKey_ .. " / " .. titleText_)
end

---@param onClose fun()|nil
---@param options RoomViewOptions|nil
---@return Panel
function RoomView.Build(onClose, options)
    onClose_ = onClose or function() end
    ---@type RoomViewOptions
    local opts = {}
    if options then opts = options end
    onOpenSafe_ = opts.onOpenSafe or function(chest) end
    onOpenComputer_ = opts.onOpenComputer or function(chest) end
    onOpenLoot_ = opts.onOpenLoot or function(chest) end
    isSafeCleared_ = opts.isSafeCleared or function(chest) return false end
    isSafeSearched_ = opts.isSafeSearched or function(chest) return false end
    isSafeOpened_ = opts.isSafeOpened or isSafeSearched_
    isComputerUnlocked_ = opts.isComputerUnlocked or function(chest) return false end
    isLootOpened_ = opts.isLootOpened or function(chest) return false end
    local chests = opts.safeChests or {}
    safeChests_ = { chests[1] or 0, chests[2] or 0 }
    computerChest_ = opts.computerChest or 0
    weaponChest_ = opts.weaponChest or 0
    coatChest_ = opts.coatChest or 0
    titleText_ = opts.title or titleText_
    if built_ then return root_ --[[@as Panel]] end
    built_ = true
    mobile_ = VirtualControls.IsMobile()
    print(string.format("[房卡房间] 输入初始化：平台 %s / 原生 %s，触屏模式 %s",
        GetPlatform(), GetNativePlatform(), tostring(mobile_)))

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
    hintLabel_ = UI.Label {
        text = mobile_ and "左侧摇杆移动 · 右侧滑动环视 · 靠近保险箱/电脑点击互动"
            or "WASD / 方向键移动 · 按住左键拖动环视 · 靠近保险箱/电脑按 E",
        fontSize = 11, fontColor = { 221, 230, 228, 235 }, backgroundColor = { 10, 22, 25, 190 },
        paddingHorizontal = 12, paddingVertical = 6, borderRadius = 4, pointerEvents = "none",
    }
    hintPanel_ = UI.Panel {
        id = "roomHint", position = "absolute", left = 0, right = 0, bottom = 24,
        alignItems = "center", pointerEvents = "none", children = { hintLabel_ },
    }

    promptLabel_ = UI.Label {
        id = "roomSafeState", text = "经理室保险箱 · 待破解", fontSize = 13, fontWeight = "bold",
        fontColor = { 224, 237, 235, 255 }, pointerEvents = "none",
    }
    interactButton_ = UI.Button {
        id = "roomSafeButton", text = "破解保险箱", width = 148, height = 42, fontSize = 13,
        borderRadius = 0, backgroundColor = { 241, 184, 91, 255 }, textColor = { 24, 16, 4, 255 },
        hoverBackgroundColor = { 255, 204, 122, 255 }, pressedBackgroundColor = { 209, 156, 64, 255 },
        boxShadow = false, onClick = function() RoomView.Interact() end,
    }
    promptPanel_ = UI.Panel {
        id = "roomSafePrompt", position = "absolute", left = 0, right = 0,
        bottom = mobile_ and 232 or 96,
        alignItems = "center", pointerEvents = "box-none", visible = false, children = {
            UI.Panel {
                flexDirection = "row", alignItems = "center", gap = 14, paddingHorizontal = 18,
                paddingVertical = 12, borderWidth = 1, borderColor = { 241, 184, 91, 170 },
                backgroundColor = { 10, 22, 25, 235 }, children = { promptLabel_, interactButton_ },
            },
        },
    }

    -- 3D 资源加载页：黄铜/墨绿配色，首次进入经理室时覆盖在建场景过程之上。
    loadingBar_ = UI.Panel { width = "2%", height = "100%", backgroundColor = { 212, 168, 92, 255 } }
    loadingPercentLabel_ = UI.Label { text = "0%", fontSize = 12, fontWeight = "bold",
        fontColor = { 212, 168, 92, 255 }, width = 46, textAlign = "right" }
    loadingStatusLabel_ = UI.Label { text = "正在准备房间资源…", fontSize = 11,
        fontColor = { 148, 168, 164, 255 } }
    loadingTitleLabel_ = UI.Label { text = "行政楼 · 经理室", fontSize = 26, fontWeight = "bold",
        fontColor = { 232, 220, 192, 255 }, letterSpacing = 2 }
    loadingSubtitleLabel_ = UI.Label { text = "EXECUTIVE OFFICE", fontSize = 9,
        fontColor = { 150, 128, 86, 255 }, letterSpacing = 4 }
    local loadingCard = UI.Panel {
        width = "86%", maxWidth = 430, padding = 24, gap = 14,
        borderWidth = 1, borderColor = { 96, 80, 46, 255 }, borderTopWidth = 3,
        borderTopColor = { 212, 168, 92, 255 }, backgroundColor = { 12, 22, 24, 248 },
        children = {
            UI.Panel { width = 36, height = 4, backgroundColor = { 212, 168, 92, 255 } },
            loadingTitleLabel_,
            loadingSubtitleLabel_,
            UI.Panel { width = "100%", height = 6, overflow = "hidden",
                backgroundColor = { 24, 34, 36, 255 }, children = { loadingBar_ } },
            UI.Panel { width = "100%", flexDirection = "row", alignItems = "center",
                children = { loadingStatusLabel_, UI.Spacer(), loadingPercentLabel_ } },
            UI.Label { text = "正在载入实景房间、保险箱与终端设备…", fontSize = 10,
                fontColor = { 110, 130, 128, 255 }, whiteSpace = "normal", width = "100%" },
            UI.Label { text = "首次进入需要加载 3D 资源，之后再次进入会更快。", fontSize = 9,
                fontColor = { 78, 98, 96, 255 }, whiteSpace = "normal", width = "100%" },
        },
    }
    loadingPanel_ = UI.Panel {
        id = "roomLoading", position = "absolute", top = 0, left = 0, right = 0, bottom = 0,
        backgroundColor = { 6, 10, 11, 255 }, zIndex = 500, justifyContent = "center",
        alignItems = "center", pointerEvents = "auto", visible = false,
        children = {
            UI.SafeAreaView { width = "100%", height = "100%", padding = 20,
                justifyContent = "center", alignItems = "center", children = { loadingCard } },
        },
    }

    -- 门禁刷卡界面：先刷卡再进入经理室。
    local entryDoorHeight = mobile_ and 190 or 250
    entryLed_ = UI.Panel { width = 10, height = 10, borderRadius = 5, backgroundColor = { 210, 70, 60, 255 } }
    local cardReader = UI.Panel {
        position = "absolute", left = 18, top = mobile_ and 52 or 78, width = 54, height = 84,
        backgroundColor = { 15, 26, 26, 255 }, borderWidth = 1, borderColor = { 120, 100, 58, 255 },
        alignItems = "center", justifyContent = "center", gap = 6, children = {
            UI.Panel { width = 34, height = 3, backgroundColor = { 60, 70, 66, 255 } },
            entryLed_,
            UI.Label { text = "CARD", fontSize = 7, fontColor = { 150, 128, 86, 255 }, letterSpacing = 1 },
        },
    }
    entryCard_ = UI.Panel {
        position = "absolute", left = 80, bottom = 12,
        width = mobile_ and 52 or 62, height = mobile_ and 78 or 94,
        backgroundImage = "image/room_card.png", backgroundFit = "contain",
        backgroundColor = false, borderWidth = 0, rotate = -8,
    }
    local doorFace = { direction = "to-bottom", from = { 24, 38, 34, 255 }, to = { 12, 22, 21, 255 } }
    entryDoorLeft_ = UI.Panel {
        position = "absolute", left = 0, top = 0, bottom = 0, width = "50%",
        backgroundGradient = doorFace, borderRightWidth = 1, borderRightColor = { 92, 78, 46, 255 },
        children = {
            UI.Panel { position = "absolute", right = 16, top = "50%", marginTop = -30, width = 6, height = 60,
                backgroundColor = { 150, 128, 86, 255 } },
            UI.Panel { position = "absolute", right = 0, top = 0, bottom = 0, width = 3,
                backgroundColor = { 70, 60, 36, 255 } },
        },
    }
    entryDoorRight_ = UI.Panel {
        position = "absolute", right = 0, top = 0, bottom = 0, width = "50%",
        backgroundGradient = doorFace, borderLeftWidth = 1, borderLeftColor = { 92, 78, 46, 255 },
        children = {
            UI.Panel { position = "absolute", left = 16, top = "50%", marginTop = -30, width = 6, height = 60,
                backgroundColor = { 150, 128, 86, 255 } },
            cardReader,
            entryCard_,
        },
    }
    local entryDoor = UI.Panel {
        id = "roomEntryDoor", width = "100%", height = entryDoorHeight, overflow = "hidden",
        borderWidth = 1, borderColor = { 92, 78, 46, 255 }, backgroundColor = { 8, 14, 15, 255 },
        children = { entryDoorLeft_, entryDoorRight_ },
    }
    entryStatusLabel_ = UI.Label { text = "请使用房卡刷开门禁", fontSize = 11,
        fontColor = { 176, 190, 186, 255 }, width = "100%", textAlign = "center" }
    entryRemainLabel_ = UI.Label { text = "房卡剩余 0 次", fontSize = 10,
        fontColor = { 212, 168, 92, 255 }, width = "100%", textAlign = "center" }
    entryButton_ = UI.Button {
        text = "刷卡进入", height = 46, fontSize = 14, borderRadius = 0, flexGrow = 1,
        backgroundColor = { 212, 168, 92, 255 }, textColor = { 24, 16, 4, 255 },
        hoverBackgroundColor = { 232, 190, 118, 255 }, pressedBackgroundColor = { 180, 140, 72, 255 },
        boxShadow = false, onClick = function() StartEntrySwipe() end,
    }
    local cancelEntry = UI.Button {
        text = "取消", width = 88, height = 46, fontSize = 12, borderRadius = 0,
        backgroundColor = { 22, 34, 36, 255 }, textColor = { 176, 190, 186, 255 },
        borderWidth = 1, borderColor = { 84, 110, 114, 255 }, boxShadow = false,
        onClick = function() HideEntry(false) end,
    }
    entryTitleLabel_ = UI.Label { text = "经理室 · 门禁", fontSize = 24, fontWeight = "bold",
        fontColor = { 232, 220, 192, 255 }, letterSpacing = 2 }
    entrySubtitleLabel_ = UI.Label { text = "EXECUTIVE OFFICE ACCESS", fontSize = 9,
        fontColor = { 150, 128, 86, 255 }, letterSpacing = 4 }
    entryPanel_ = UI.Panel {
        id = "roomEntry", position = "absolute", top = 0, left = 0, right = 0, bottom = 0,
        backgroundColor = { 5, 9, 10, 255 }, zIndex = 600, justifyContent = "center",
        alignItems = "center", pointerEvents = "auto", visible = false,
        children = {
            UI.SafeAreaView { width = "100%", height = "100%", padding = 18,
                justifyContent = "center", alignItems = "center", children = {
                    UI.Panel { width = "92%", maxWidth = 520, padding = 20, gap = 12,
                        borderWidth = 1, borderColor = { 96, 80, 46, 255 }, borderTopWidth = 3,
                        borderTopColor = { 212, 168, 92, 255 }, backgroundColor = { 12, 22, 24, 252 },
                        children = {
                            UI.Panel { width = 40, height = 4, backgroundColor = { 212, 168, 92, 255 } },
                            entryTitleLabel_,
                            entrySubtitleLabel_,
                            entryDoor,
                            entryStatusLabel_,
                            entryRemainLabel_,
                            UI.Panel { width = "100%", flexDirection = "row", gap = 10,
                                children = { entryButton_, cancelEntry } },
                        } },
                } },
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
                children = { title_, backButton },
            },
            crosshair,
            hintPanel_,
            promptPanel_,
            loadingPanel_,
            entryPanel_,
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

    -- 环视走 UI 的真实触屏事件，不依赖原生平台名，也不会抢走按钮的触点。
    UI.Input.On("PointerDown", BeginTouchLook)
    UI.Input.On("PointerMove", MoveTouchLook)
    UI.Input.On("PointerUp", EndTouchLook)
    UI.Input.On("PointerCancel", EndTouchLook)
    inputEvents_ = Node()
    local receiver = inputEvents_:CreateScriptObject("LuaScriptObject")
    receiver:SubscribeToEvent("InputFocus", function(_, _, eventData)
        if not eventData["Focus"]:GetBool() then lookPointer_ = nil end
    end)
    receiver:SubscribeToEvent("InputReset", function() lookPointer_ = nil end)
    UpdateControlHints()

    interactButton_:SetVisible(false)
    print("[经理室] 房卡经理室界面已创建")
    return root_
end

local function ResetEntryVisuals()
    if entryDoorLeft_ then entryDoorLeft_:SetStyle({ translateX = 0 }) end
    if entryDoorRight_ then entryDoorRight_:SetStyle({ translateX = 0 }) end
    if entryCard_ then entryCard_:SetStyle({ translateX = 0, translateY = 0, rotate = -8, opacity = 1 }) end
    if entryLed_ then entryLed_:SetStyle({ backgroundColor = { 210, 70, 60, 255 } }) end
    if entryButton_ then entryButton_:SetDisabled(false) end
    if entryStatusLabel_ then entryStatusLabel_:SetText("请使用房卡刷开门禁") end
end

StartEntrySwipe = function()
    if not entryActive_ or entryState_ ~= "waiting" then return end
    entryState_, entryTimer_ = "swiping", 0.0
    if entryButton_ then entryButton_:SetDisabled(true) end
    if entryStatusLabel_ then entryStatusLabel_:SetText("读卡中…") end
    if entryCard_ then
        entryCard_:Animate({ keyframes = {
            [0] = { translateX = 0, translateY = 0, rotate = -8, opacity = 1 },
            [1] = { translateX = -34, translateY = mobile_ and -58 or -70, rotate = 0, opacity = 0.15 },
        }, duration = 0.4, fillMode = "forwards" })
    end
end

HideEntry = function(enter)
    if not entryActive_ then return end
    entryActive_, entryState_ = false, "waiting"
    if entryPanel_ then entryPanel_:Hide() end
    local options = entryOptions_
    entryOptions_ = nil
    if root_ then root_:Hide() end
    if options then
        if enter then options.onEnter() elseif options.onCancel then options.onCancel() end
    end
    print(enter and ("[房卡房间] 门禁已解锁，进入" .. roomLabel_) or "[房卡房间] 取消刷卡，返回地图")
end

UpdateEntry = function(dt)
    if not entryActive_ then return end
    entryTimer_ = entryTimer_ + dt
    if entryState_ == "swiping" and entryTimer_ >= 0.42 then
        local ok, remaining = false, 0
        if entryOptions_ then ok, remaining = entryOptions_.onSwipe() end
        if ok then
            entryState_, entryTimer_ = "opening", 0.0
            GameAudio.Play("card_beep")
            if entryLed_ then entryLed_:SetStyle({ backgroundColor = { 70, 220, 150, 255 } }) end
            if entryStatusLabel_ then entryStatusLabel_:SetText("滴 · 门禁已解锁") end
            if entryRemainLabel_ then entryRemainLabel_:SetText("房卡剩余 " .. tostring(remaining) .. " 次") end
            if entryDoorLeft_ then entryDoorLeft_:Animate({ keyframes = {
                [0] = { translateX = 0 }, [1] = { translateX = -160 } }, duration = 0.55, fillMode = "forwards" }) end
            if entryDoorRight_ then entryDoorRight_:Animate({ keyframes = {
                [0] = { translateX = 0 }, [1] = { translateX = 160 } }, duration = 0.55, fillMode = "forwards" }) end
        else
            entryState_, entryTimer_ = "failed", 0.0
            if entryLed_ then entryLed_:SetStyle({ backgroundColor = { 230, 90, 70, 255 } }) end
            if entryStatusLabel_ then entryStatusLabel_:SetText("刷卡失败：房卡不足或存档写入失败") end
        end
    elseif entryState_ == "opening" and entryTimer_ >= 0.8 then
        HideEntry(true)
    elseif entryState_ == "failed" and entryTimer_ >= 1.2 then
        entryState_ = "waiting"
        ResetEntryVisuals()
    end
end

---@param options RoomEntryOptions
function RoomView.ShowEntry(options)
    if not built_ then RoomView.Build() end
    if visible_ then RoomView.Hide(true) end
    entryOptions_ = options
    entryActive_, entryState_, entryTimer_ = true, "waiting", 0.0
    visible_ = false
    if entryCard_ and options.cardImage then entryCard_:SetStyle({ backgroundImage = options.cardImage }) end
    if entryRemainLabel_ then entryRemainLabel_:SetText("房卡剩余 " .. options.remaining .. " 次") end
    ResetEntryVisuals()
    local uiRoot = UI.GetRoot()
    if uiRoot then uiRoot:SetStyle({ backgroundColor = UI_ROOT_BG }) end
    if entryPanel_ then entryPanel_:Show() end
    if root_ then root_:Show() end
    print("[房卡房间] 门禁等待刷卡，房卡剩余 " .. options.remaining .. " 次")
end

function RoomView.IsEntryActive()
    return entryActive_
end

function RoomView.CancelEntry()
    HideEntry(false)
end

---@param resume boolean? 从搜刮/解密界面返回时为 true，保留玩家当前位置
function RoomView.Show(resume)
    if not built_ then RoomView.Build() end
    if visible_ then return end
    visible_ = true

    -- 首次进入：先把加载页渲染出来，3D 场景的构建推迟到后续帧，避免直接黑屏卡住。
    loading_ = scene_ == nil
    loadStarted_, loadPercent_ = time:GetElapsedTime(), 0
    if loading_ then
        if loadingPanel_ then
            loadingPanel_:Show()
            if loadingBar_ then loadingBar_:SetStyle({ width = "2%" }) end
            if loadingPercentLabel_ then loadingPercentLabel_:SetText("0%") end
            if loadingStatusLabel_ then loadingStatusLabel_:SetText("正在准备房间资源…") end
        end
    else
        if loadingPanel_ then loadingPanel_:Hide() end
        AttachViewport()
    end

    local uiRoot = UI.GetRoot()
    if uiRoot then uiRoot:SetStyle({ backgroundColor = UI_ROOT_TRANSPARENT }) end

    if not resume then
        playerX_, playerZ_ = spawnX_, spawnZ_
        yaw_, pitch_ = 0.0, 0.0
        cameraDirty_ = true
    end
    focusTarget_ = nil
    promptState_ = ""
    -- 已破解/搜刮过的柜门保持打开；完全搜空时的提示由 RefreshPrompt 处理。
    for _, target in ipairs(targets_) do
        if target.doorPivot then
            target.openTarget = TargetOpened(target) and 1.0 or 0.0
            target.open = target.openTarget
            target.doorPivot.rotation = Quaternion(target.openAngle * target.open, target.openAxis)
        end
    end
    ApplyCamera()

    if joystick_ and not loading_ then
        joystick_:setVisible(true)
        joystick_:setEnabled(true)
    end
    if title_ then title_:SetText(titleText_) end
    if promptPanel_ then promptPanel_:Hide() end
    if interactButton_ then interactButton_:SetVisible(false) end

    if not loading_ then SetIdleFrameRate(false) end
    idleTime_, clock_, nextHighlightAt_ = 0.0, 0.0, 0.0
    if root_ then root_:Show() end
    print("[房卡房间] 刷房卡进入 3D " .. roomLabel_)
end

---@param silent boolean? 静默隐藏用于进入容器界面：只解绑视口，不重建渲染目标
function RoomView.Hide(silent)
    if not visible_ then return end
    visible_ = false
    if joystick_ then
        joystick_:setEnabled(false)
        joystick_:setVisible(false)
    end
    lookPointer_ = nil
    -- 进容器：保留视口与渲染目标，只停止绘制房间内容（不重建渲染目标）；
    -- 回地图：彻底解绑视口并恢复渲染上限。
    if silent then
        SuspendViewport()
    else
        DetachViewport()
        RestoreRenderScale()
    end
    RestoreFrameRate()
    loading_ = false
    if loadingPanel_ then loadingPanel_:Hide() end
    local uiRoot = UI.GetRoot()
    if uiRoot then uiRoot:SetStyle({ backgroundColor = UI_ROOT_BG }) end
    if root_ then root_:Hide() end
    if not silent then onClose_() end
    print("[房卡房间] 离开 3D " .. roomLabel_)
end

-- 房间会话结束（撤离/超时）：恢复渲染设置并释放 3D 场景，避免占用显存。
-- 可重复调用：没有场景与门禁时直接返回。
function RoomView.EndSession()
    if not scene_ and not entryActive_ and not visible_ then return end
    if visible_ then RoomView.Hide(true) end
    if entryActive_ then
        entryActive_, entryState_ = false, "waiting"
        if entryPanel_ then entryPanel_:Hide() end
        if root_ then root_:Hide() end
        entryOptions_ = nil
    end
    RestoreRenderScale()
    RestoreFrameRate()
    ReleaseScene()
    print("[房卡房间] 房间会话结束，已释放 3D 场景")
end

function RoomView.IsVisible()
    return visible_
end

function RoomView.Interact()
    local target = visible_ and focusTarget_ or nil
    if not target then return end
    if target.kind == "safe" then
        if isSafeCleared_(target.chest) then return end
        onOpenSafe_(target.chest)
    elseif target.kind == "loot" then
        if isSafeCleared_(target.chest) then return end
        onOpenLoot_(target.chest)
    else
        onOpenComputer_(target.chest)
    end
end

local function UpdateLoading()
    local elapsed = time:GetElapsedTime() - loadStarted_
    -- 先让加载页显示，建好场景后也先不挂视口，避免在全屏遮罩下重复渲染 3D。
    if not scene_ and elapsed >= 0.08 then
        local buildStarted = time:GetElapsedTime()
        EnsureScene()
        print(string.format("[房卡房间] %s场景构建耗时 %.0f ms", roomLabel_, (time:GetElapsedTime() - buildStarted) * 1000))
        ApplyCamera()
    end
    if scene_ and elapsed >= LOAD_MIN_SECONDS then
        AttachViewport()
        loading_ = false
        if loadingPanel_ then loadingPanel_:Hide() end
        if joystick_ then
            joystick_:setVisible(true)
            joystick_:setEnabled(true)
        end
        SetIdleFrameRate(false)
        print(string.format("[房卡房间] %s加载结束：%.0f ms，3D 短边上限 %d",
            roomLabel_, (time:GetElapsedTime() - loadStarted_) * 1000, renderer:GetMaxRenderShortSide()))
        return
    end

    local percent = math.floor(math.min(96, elapsed / LOAD_MIN_SECONDS * 100))
    if percent == loadPercent_ then return end
    loadPercent_ = percent
    if loadingBar_ then loadingBar_:SetStyle({ width = math.max(2, percent) .. "%" }) end
    if loadingPercentLabel_ then loadingPercentLabel_:SetText(percent .. "%") end
    if scene_ and loadingStatusLabel_ then loadingStatusLabel_:SetText("进入" .. roomLabel_ .. "…") end
end

---@param dt number
function RoomView.Update(dt)
    if entryActive_ then UpdateEntry(dt); return end
    if not visible_ then return end
    if loading_ then UpdateLoading(); return end
    if not scene_ then return end
    clock_ = clock_ + dt
    idleTime_ = idleTime_ + dt

    -- 桌面端用左键环视，触屏端由指针事件处理，避免触摸模拟鼠标时重复转动。
    if not mobile_ and input:GetMouseButtonDown(MOUSEB_LEFT) then
        RotateView(input.mouseMoveX * MOUSE_SENSITIVITY, input.mouseMoveY * MOUSE_SENSITIVITY)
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
        local limitX = roomHalfW_ - WALL_THICKNESS / 2 - PLAYER_RADIUS
        local limitZ = roomHalfD_ - WALL_THICKNESS / 2 - PLAYER_RADIUS
        local nextX = Clamp(playerX_ + dx, -limitX, limitX)
        if not Blocked(nextX, playerZ_) then playerX_ = nextX end
        local nextZ = Clamp(playerZ_ + dz, -limitZ, limitZ)
        if not Blocked(playerX_, nextZ) then playerZ_ = nextZ end
        cameraDirty_ = true
        idleTime_ = 0.0
    end

    if cameraDirty_ then ApplyCamera() end

    -- 选取最近的交互目标（保险箱/电脑），靠近才显示对应动作。
    local nearest, nearestDist = nil, SAFE_INTERACT_DISTANCE * SAFE_INTERACT_DISTANCE
    for _, target in ipairs(targets_) do
        local dx, dz = playerX_ - target.focusX, playerZ_ - target.focusZ
        local dist = dx * dx + dz * dz
        if dist <= nearestDist then nearest, nearestDist = target, dist end
    end
    focusTarget_ = nearest
    RefreshPrompt()

    -- 破解/搜刮过的柜门缓缓打开；保险箱与笔记本屏幕保持呼吸提示。
    for _, target in ipairs(targets_) do
        if target.doorPivot then
            target.openTarget = TargetOpened(target) and 1.0 or 0.0
            if math.abs(target.openTarget - target.open) > 0.001 then
                local step = math.min(1.0, dt * 5.0)
                target.open = target.open + (target.openTarget - target.open) * step
                target.doorPivot.rotation = Quaternion(target.openAngle * target.open, target.openAxis)
            end
        end
    end
    if mobile_ then
        -- 转动视角和推摇杆一样算活动，不能在滑动过程中掉回空闲帧率。
        if length > 0.01 or lookPointer_ ~= nil then
            idleTime_ = 0.0
            SetIdleFrameRate(false)
        elseif idleTime_ > IDLE_FPS_DELAY then
            SetIdleFrameRate(true)
        end
        -- 只降低呼吸灯的刷新频率，镜头、移动和柜门动画仍逐帧更新。
        if clock_ < nextHighlightAt_ then return end
        nextHighlightAt_ = clock_ + MOBILE_HIGHLIGHT_INTERVAL
    end
    if screenMat_ then
        local pulse = 0.55 + 0.45 * math.sin(clock_ * 2.6)
        local color = screenPulse_ or Color(0.10, 1.0, 0.68)
        screenMat_:SetShaderParameter("MatEmissiveColor",
            Variant(Color(color.r * pulse, color.g * pulse, color.b * pulse)))
    end
    -- 可搜刮容器表面呼吸高亮：只提示还没处理过的目标，已打开/已搜过的都不再闪烁。
    local highlightPulse = 0.5 + 0.5 * math.sin(clock_ * 3.2)
    for _, target in ipairs(targets_) do
        local active = not TargetOpened(target) and not isSafeCleared_(target.chest)
        local intensity = active and (0.15 + 0.85 * highlightPulse) or 0.0
        for _, highlight in ipairs(target.highlights) do
            local base = highlight.baseDiffuse
            if highlight.unlit and base then
                local bright = active and (0.85 + 0.6 * intensity) or 1.0
                highlight.mat:SetShaderParameter("MatDiffColor",
                    Variant(Color(base.r * bright, base.g * bright, base.b * bright, base.a)))
            else
                local glow = highlight.emissive
                highlight.mat:SetShaderParameter("MatEmissiveColor",
                    Variant(Color(glow.r * intensity, glow.g * intensity, glow.b * intensity)))
            end
        end
    end

end

return RoomView
