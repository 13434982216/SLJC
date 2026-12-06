-- 临时诊断入口：全景天空盒 + RenderPath 命令输出分析
local strip = os.getenv("DIAG_STRIP") == "1"
local shrink = tonumber(os.getenv("DIAG_SHRINK") or "0") or 0
local dump = os.getenv("DIAG_DUMP") == "1"

local scene_
local cameraNode_

function Start()
    scene_ = Scene()
    scene_:CreateComponent("Octree")
    local zoneNode = scene_:CreateChild("Zone")
    local zone = zoneNode:CreateComponent("Zone")
    zone.boundingBox = BoundingBox(Vector3(-100, -100, -100), Vector3(100, 100, 100))
    zone.backgroundColor = Color(0, 0, 0)
    zone.ambientColor = Color(0.35, 0.35, 0.35)

    cameraNode_ = scene_:CreateChild("Cam")
    local cam = cameraNode_:CreateComponent("Camera")
    cam.fov = 80.0
    cam.nearClip = 0.05
    cam.farClip = 100.0
    cameraNode_.rotation = Quaternion(-8, 60, 0)

    local mat = Material:new()
    mat:SetTechnique(0, cache:GetResource("Technique", "Techniques/DiffSkybox.xml"))
    mat:SetTexture(TU_DIFFUSE, cache:GetResource("TextureCube", "Textures/panorama_dam.dds"))
    mat:SetShaderParameter("MatDiffColor", Variant(Vector4(0.5, 0.5, 0.5, 1.0)))
    local skyNode = scene_:CreateChild("Sky")
    local skybox = skyNode:CreateComponent("Skybox")
    skybox:SetModel(cache:GetResource("Model", "Models/Box.mdl"))
    skybox:SetMaterial(mat)

    local vp = Viewport:new(scene_, cam)
    if renderer.defaultRenderPath then
        local path = renderer.defaultRenderPath:Clone()
        if dump then
            for i = 0, path:GetNumCommands() - 1 do
                local c = path:GetCommand(i)
                local outs = {}
                for k = 0, c:GetNumOutputs() - 1 do outs[#outs + 1] = tostring(c:GetOutputName(k)) end
                print(string.format("[DUMP] %d tag='%s' type=%s enabled=%s out=[%s]",
                    i, tostring(c.tag), tostring(c.type), tostring(c.enabled), table.concat(outs, ",")))
            end
        end
        if strip then
            for _, tag in ipairs({ "DOF", "FXAA2", "AutoExposure",
                "BloomHDRPlus", "BloomHDRUE",
                "GaussianBlur", "Underwater",
                "Water Background Depth", "Water Background Color", "Water Surface",
                "Water Medium Source", "Water Medium", "Water Medium Half", "Water Medium Composite" }) do
                if path:IsAdded(tag) then path:SetEnabled(tag, false) end
            end
            local n, on = path:GetNumCommands(), 0
            for i = 0, n - 1 do if path:GetCommand(i).enabled then on = on + 1 end end
            print("[DIAGSHOT] strip=1 commands=" .. n .. " enabled=" .. on)
        end
        vp:SetRenderPath(path)
    end
    renderer:SetViewport(0, vp)
    if shrink > 0 then renderer:SetMaxRenderShortSide(shrink) end
    print("[DIAGSHOT] strip=" .. tostring(strip) .. " shrink=" .. shrink ..
        " shortside=" .. tostring(renderer:GetMaxRenderShortSide()))
end
