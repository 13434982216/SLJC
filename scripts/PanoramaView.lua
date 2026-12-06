-- 全景看房：相机固定在天空球球心，拖动只旋转视角，得到“站在房间里环视一周”的效果。
-- 3D 场景只在打开时创建并挂上视口，退出立即摘下，避免影响其他纯 UI 界面。
local UI = require("urhox-libs/UI")
local PlatformUtils = require("urhox-libs/Platform/PlatformUtils")

local PanoramaView = {}

local PANORAMA_TEXTURE = "Textures/panorama_dam.dds"
local DRAG_SENSITIVITY = 0.16   -- 视角旋转度数 / UI 像素
local WHEEL_FOV_STEP = 3.0
local MIN_FOV, MAX_FOV = 55.0, 100.0
local MIN_PITCH, MAX_PITCH = -78.0, 78.0
local INERTIA_DAMPING = 5.5
local UI_ROOT_BG = { 8, 9, 10, 255 }
local UI_ROOT_TRANSPARENT = { 0, 0, 0, 0 }

-- 手机 GPU 填充率有限：全景只有一张天空盒，按短边限制 3D 渲染分辨率即可，UI 仍按原生分辨率绘制。
local MOBILE_RENDER_SHORT_SIDE = 640
-- 画面静止时不需要 60fps，降帧能显著减少发热和耗电；拖动/惯性期间保持原始帧率。
local MOBILE_IDLE_FPS = 30
local IDLE_FPS_DELAY = 1.0

-- 全景只需要场景 pass 与最终合成。DOF、FXAA、额外泛光组和水面链路对单张天空盒没有意义，
-- 禁用后手机可以少跑十几个全屏 pass。自动曝光与默认泛光组参与最终合成，不能禁用。
---@type string[]
local UNUSED_RENDER_TAGS = {
    "DOF", "FXAA2",
    "BloomHDRPlus", "BloomHDRUE",
    "GaussianBlur", "Underwater",
    "Water Background Depth", "Water Background Color", "Water Surface",
    "Water Medium Source", "Water Medium", "Water Medium Half", "Water Medium Composite",
}

local visible_ = false
local built_ = false

---@type Panel?
local root_ = nil
---@type Label?
local title_ = nil
---@type Panel?
local hintPanel_ = nil

---@type Scene?
local scene_ = nil
---@type Node?
local cameraNode_ = nil
---@type Camera?
local camera_ = nil
---@type RenderPath?
local renderPath_ = nil

local mobile_ = PlatformUtils.IsMobilePlatform()
local prevShortSide_ = 0
local prevMaxFps_ = 0
local fpsLimited_ = false
local idleTime_ = 0.0

local yaw_ = 0.0
local pitch_ = 0.0
local velocityYaw_ = 0.0
local velocityPitch_ = 0.0

local dragging_ = false
local dragPointer_ = -1.0
local lastX_ = 0.0
local lastY_ = 0.0
local movedSinceDown_ = 0.0
local hintTimer_ = 0.0
local hintVisible_ = true
local clock_ = 0.0
local lastTapClock_ = -10.0
local onClose_ = function() end

local function Clamp(value, low, high)
    if value < low then return low end
    if value > high then return high end
    return value
end

local function EnsureScene()
    if scene_ then return end

    scene_ = Scene()
    scene_:CreateComponent("Octree")

    local zoneNode = scene_:CreateChild("Zone")
    local zone = zoneNode:CreateComponent("Zone")
    zone.boundingBox = BoundingBox(Vector3(-100, -100, -100), Vector3(100, 100, 100))
    zone.backgroundColor = Color(0, 0, 0)
    zone.ambientColor = Color(0.35, 0.35, 0.35)

    cameraNode_ = scene_:CreateChild("PanoramaCamera")
    camera_ = cameraNode_:CreateComponent("Camera")
    camera_.fov = 80.0
    camera_.nearClip = 0.05
    camera_.farClip = 100.0

    local mat = Material:new()
    mat:SetTechnique(0, cache:GetResource("Technique", "Techniques/DiffSkybox.xml"))
    mat:SetTexture(TU_DIFFUSE, cache:GetResource("TextureCube", PANORAMA_TEXTURE))
    -- Skybox 走 ACES 色调映射，LDR 全景图直接显示会过曝，压到 0.5 接近原片。
    mat:SetShaderParameter("MatDiffColor", Variant(Vector4(0.5, 0.5, 0.5, 1.0)))

    local skyNode = scene_:CreateChild("PanoramaSky")
    local skybox = skyNode:CreateComponent("Skybox")
    skybox:SetModel(cache:GetResource("Model", "Models/Box.mdl"))
    skybox:SetMaterial(mat)

    print("[全景] 3D 天空球已创建，贴图 " .. PANORAMA_TEXTURE)
end

---@return RenderPath?
local function GetLightRenderPath()
    if true then return nil end -- DIAG: 临时使用默认渲染路径
    if renderPath_ then return renderPath_ end
    local base = renderer.defaultRenderPath
    if not base then return nil end
    local path = base:Clone()
    for _, tag in ipairs(UNUSED_RENDER_TAGS) do
        if path:IsAdded(tag) then path:SetEnabled(tag, false) end
    end
    renderPath_ = path
    return path
end

---@param limited boolean
local function SetIdleFrameRate(limited)
    if limited == fpsLimited_ then return end
    if limited then prevMaxFps_ = engine:GetMaxFps() end
    fpsLimited_ = limited
    engine:SetMaxFps(limited and MOBILE_IDLE_FPS or prevMaxFps_)
end

-- Quaternion 的欧拉角参数按“度”解释（实测 90 才是 90°），与脚手架写法一致。
local function ApplyRotation()
    if not cameraNode_ then return end
    cameraNode_.rotation = Quaternion(pitch_, yaw_, 0.0)
end

local function ResetView()
    yaw_ = 0.0
    pitch_ = 0.0
    velocityYaw_ = 0.0
    velocityPitch_ = 0.0
    if camera_ then camera_.fov = 80.0 end
    ApplyRotation()
end

local function SetHintVisible(show)
    if not hintPanel_ then return end
    if hintVisible_ == show then return end
    hintVisible_ = show
    hintPanel_:SetVisible(show)
end

---@param onClose fun()|nil
---@return Panel
function PanoramaView.Build(onClose)
    onClose_ = onClose or function() end
    if built_ then return root_ --[[@as Panel]] end
    built_ = true

    title_ = UI.Label {
        id = "panoramaTitle", text = "鹰嘴坝区 · 行政楼全景",
        fontSize = 14, fontColor = { 221, 230, 228, 255 },
        backgroundColor = { 10, 22, 25, 210 }, padding = 8, pointerEvents = "none",
        position = "absolute", top = 18, left = 180,
    }

    hintPanel_ = UI.Panel {
        id = "panoramaHint", position = "absolute", left = 0, right = 0, bottom = 26,
        alignItems = "center", pointerEvents = "none",
        children = {
            UI.Label { text = "拖动环视 · 滚轮/双指缩放视野 · 双击复位", fontSize = 11,
                fontColor = { 221, 230, 228, 235 }, backgroundColor = { 10, 22, 25, 190 },
                paddingHorizontal = 12, paddingVertical = 6, borderRadius = 4, pointerEvents = "none" },
        },
    }

    local backButton = UI.Button {
        id = "panoramaBack", text = "‹ 返回地图", width = 128, height = 40, fontSize = 14,
        borderRadius = 0, borderWidth = 1, borderColor = { 62, 92, 87, 255 },
        backgroundColor = { 17, 32, 35, 240 }, textColor = { 221, 230, 228, 255 }, boxShadow = false,
        position = "absolute", top = 18, left = 18,
        onClick = function() PanoramaView.Hide() end,
    }

    ---@type Panel
    local screen = UI.Panel {
        id = "panoramaScreen", position = "absolute", top = 0, left = 0, right = 0, bottom = 0,
        pointerEvents = "auto", backgroundColor = { 0, 0, 0, 0 }, visible = false, zIndex = 200,
        children = {
            UI.SafeAreaView {
                position = "absolute", top = 0, left = 0, right = 0, bottom = 0,
                nativeMenuInset = true, pointerEvents = "box-none",
                children = {
                    title_,
                    backButton,
                },
            },
            hintPanel_,
        },
    }

    root_ = screen
    -- 拖拽只作用于空白背景；按钮等控件优先消费自己的事件。
    screen.props.onPointerDown = function(event)
        if not visible_ or not event:IsPrimaryAction() then return end
        local widget = UI.FindWidgetAt(event.x / UI.GetScale(), event.y / UI.GetScale())
        if widget and widget ~= root_ then
            local node = widget
            while node do
                if node == backButton then return end
                node = node.parent
            end
        end
        dragging_ = true
        dragPointer_ = event.pointerId
        lastX_, lastY_ = event.x / UI.GetScale(), event.y / UI.GetScale()
        movedSinceDown_ = 0.0
        velocityYaw_, velocityPitch_ = 0.0, 0.0
        idleTime_ = 0.0
        SetIdleFrameRate(false)
        SetHintVisible(false)
    end
    screen.props.onPointerMove = function(event)
        if not visible_ or not dragging_ or event.pointerId ~= dragPointer_ then return end
        local x, y = event.x / UI.GetScale(), event.y / UI.GetScale()
        local dx, dy = x - lastX_, y - lastY_
        lastX_, lastY_ = x, y
        movedSinceDown_ = movedSinceDown_ + math.abs(dx) + math.abs(dy)
        yaw_ = yaw_ - dx * DRAG_SENSITIVITY
        pitch_ = Clamp(pitch_ - dy * DRAG_SENSITIVITY, MIN_PITCH, MAX_PITCH)
        velocityYaw_ = -dx * DRAG_SENSITIVITY * 60.0
        velocityPitch_ = -dy * DRAG_SENSITIVITY * 60.0
        ApplyRotation()
    end
    screen.props.onPointerUp = function(event)
        if event.pointerId ~= dragPointer_ then return end
        dragging_ = false
        dragPointer_ = -1
        if movedSinceDown_ < 10 then
            if clock_ - lastTapClock_ < 0.35 then
                ResetView()
                lastTapClock_ = -10.0
            else
                lastTapClock_ = clock_
            end
        end
    end
    screen.props.onPointerCancel = function()
        dragging_ = false
        dragPointer_ = -1
    end
    screen.OnWheel = function(_, _, dy)
        if not visible_ or not camera_ then return end
        camera_.fov = Clamp((camera_.fov or 80.0) - dy * WHEEL_FOV_STEP, MIN_FOV, MAX_FOV)
    end

    return screen
end

function PanoramaView.Show()
    if not built_ then PanoramaView.Build() end
    if visible_ then return end
    visible_ = true

    EnsureScene()
    local scene = scene_ --[[@as Scene]]
    local cam = camera_ --[[@as Camera]]
    local path = GetLightRenderPath()
    local viewport
    if path then
        viewport = Viewport:new(scene, cam, path)
    else
        viewport = Viewport:new(scene, cam)
    end
    renderer:SetViewport(0, viewport)

    if mobile_ then
        prevShortSide_ = renderer:GetMaxRenderShortSide()
        renderer:SetMaxRenderShortSide(MOBILE_RENDER_SHORT_SIDE)
    end

    local uiRoot = UI.GetRoot()
    if uiRoot then uiRoot:SetStyle({ backgroundColor = UI_ROOT_TRANSPARENT }) end

    dragging_ = false
    dragPointer_ = -1
    velocityYaw_, velocityPitch_ = 0.0, 0.0
    idleTime_ = 0.0
    SetIdleFrameRate(false)
    hintTimer_ = 0.0
    SetHintVisible(true)
    ResetView()
    if root_ then root_:Show() end
    print("[全景] 打开行政楼全景")
end

function PanoramaView.Hide()
    if not visible_ then return end
    visible_ = false
    dragging_ = false
    dragPointer_ = -1

    renderer:SetNumViewports(0)
    if mobile_ then renderer:SetMaxRenderShortSide(prevShortSide_) end
    SetIdleFrameRate(false)
    local uiRoot = UI.GetRoot()
    if uiRoot then uiRoot:SetStyle({ backgroundColor = UI_ROOT_BG }) end
    if root_ then root_:Hide() end
    onClose_()
    print("[全景] 关闭全景")
end

function PanoramaView.IsVisible()
    return visible_
end

---@param dt number
function PanoramaView.Update(dt)
    if not visible_ or not scene_ then return end
    clock_ = clock_ + dt

    if mobile_ then
        local moving = dragging_ or math.abs(velocityYaw_) > 0.5 or math.abs(velocityPitch_) > 0.5
        if moving then
            idleTime_ = 0.0
            SetIdleFrameRate(false)
        else
            idleTime_ = idleTime_ + dt
            if idleTime_ > IDLE_FPS_DELAY then SetIdleFrameRate(true) end
        end
    end

    if not dragging_ and (math.abs(velocityYaw_) > 0.5 or math.abs(velocityPitch_) > 0.5) then
        yaw_ = yaw_ + velocityYaw_ * dt
        pitch_ = Clamp(pitch_ + velocityPitch_ * dt, MIN_PITCH, MAX_PITCH)
        local damp = math.max(0.0, 1.0 - INERTIA_DAMPING * dt)
        velocityYaw_ = velocityYaw_ * damp
        velocityPitch_ = velocityPitch_ * damp
        ApplyRotation()
    end

    if hintVisible_ then
        hintTimer_ = hintTimer_ + dt
        if hintTimer_ > 4.0 then SetHintVisible(false) end
    end
end

return PanoramaView
