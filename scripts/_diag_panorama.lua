function Start()
    local scene = Scene()
    scene:CreateComponent("Octree")

    local zoneNode = scene:CreateChild("Zone")
    local zone = zoneNode:CreateComponent("Zone")
    zone.boundingBox = BoundingBox(Vector3(-100, -100, -100), Vector3(100, 100, 100))

    local camNode = scene:CreateChild("Cam")
    local cam = camNode:CreateComponent("Camera")

    local mat = Material:new()
    mat:SetTechnique(0, cache:GetResource("Technique", "Techniques/DiffSkybox.xml"))
    mat:SetTexture(TU_DIFFUSE, cache:GetResource("TextureCube", "Textures/panorama_dam.dds"))
    local skyNode = scene:CreateChild("Sky")
    local skybox = skyNode:CreateComponent("Skybox")
    skybox:SetModel(cache:GetResource("Model", "Models/Box.mdl"))
    skybox:SetMaterial(mat)

    local vp = Viewport:new(scene, cam)
    renderer:SetViewport(0, vp)

    local ok, path = pcall(function() return vp:GetRenderPath() end)
    print("[DIAG] GetRenderPath ok=" .. tostring(ok) .. " path=" .. tostring(path))
    if ok and path then
        local n = path:GetNumCommands()
        print("[DIAG] commands=" .. tostring(n) .. " targets=" .. tostring(path:GetNumRenderTargets()))
        for i = 0, n - 1 do
            local c = path:GetCommand(i)
            print(string.format("[DIAG] cmd %d tag='%s' type=%s pass='%s' enabled=%s",
                i, tostring(c.tag), tostring(c.type), tostring(c.pass), tostring(c.enabled)))
        end
    end

    print("[DIAG] default path=" .. tostring(renderer.defaultRenderPath))
    if renderer.defaultRenderPath then
        local dp = renderer.defaultRenderPath
        for i = 0, dp:GetNumCommands() - 1 do
            local c = dp:GetCommand(i)
            print(string.format("[DIAG] defcmd %d tag='%s' type=%s pass='%s'",
                i, tostring(c.tag), tostring(c.type), tostring(c.pass)))
        end
    end

    print("[DIAG] maxRenderShortSide before=" .. tostring(renderer:GetMaxRenderShortSide()))
    renderer:SetMaxRenderShortSide(480)
    print("[DIAG] maxRenderShortSide after=" .. tostring(renderer:GetMaxRenderShortSide()))
    print("[DIAG] dpr=" .. tostring(graphics:GetDPR()) .. " w=" .. tostring(graphics:GetWidth()) .. " h=" .. tostring(graphics:GetHeight()))
end
