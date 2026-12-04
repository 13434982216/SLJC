-- 临时验证脚本：只渲染 panorama_dam.dds 天空球，验证转换结果与初始朝向。
TestScene = nil

function Start()
    local scene = Scene()
    scene:CreateComponent("Octree")

    local zoneNode = scene:CreateChild("Zone")
    local zone = zoneNode:CreateComponent("Zone")
    zone.boundingBox = BoundingBox(Vector3(-100, -100, -100), Vector3(100, 100, 100))
    zone.backgroundColor = Color(0, 0, 0)
    zone.ambientColor = Color(0.4, 0.4, 0.4)

    local yawNode = scene:CreateChild("Yaw")
    local camNode = yawNode:CreateChild("Cam")
    camNode:SetRotation(Quaternion(0.0, 90.0, 0.0))
    print("[test] camNode rot = " .. tostring(camNode.rotation))
    local cam = camNode:CreateComponent("Camera")
    cam.fov = 80.0
    cam.nearClip = 0.05
    cam.farClip = 100.0

    local mat = Material:new()
    mat:SetTechnique(0, cache:GetResource("Technique", "Techniques/DiffSkybox.xml"))
    local tex = cache:GetResource("TextureCube", "Textures/panorama_dam.dds")
    print("[test] cubemap loaded: " .. tostring(tex ~= nil))
    mat:SetTexture(TU_DIFFUSE, tex)
    mat:SetShaderParameter("MatDiffColor", Variant(Vector4(0.5, 0.5, 0.5, 1.0)))
    print("[test] version 5, brightness=0.5")

    local skyNode = scene:CreateChild("Sky")
    local skybox = skyNode:CreateComponent("Skybox")
    skybox:SetModel(cache:GetResource("Model", "Models/Box.mdl"))
    skybox:SetMaterial(mat)

    local viewport = Viewport:new(scene, cam)
    renderer:SetViewport(0, viewport)

    TestScene = scene
    TestYawNode = yawNode
    print("[test] panorama scene started")
end
