-- 临时验证：全景界面与 UI 叠加，确认 3D 场景在底层、标题与返回按钮在上层。
local UI = require("urhox-libs/UI")
local PanoramaView = require("PanoramaView")

function Start()
    UI.Init({
        fonts = { { family = "sans", weights = {
            normal = "Fonts/MiSans-Regular.ttf",
            bold = "Fonts/MiSans-Bold.ttf",
        } } },
        scale = UI.Scale.DEFAULT,
    })
    local root = UI.Panel {
        width = "100%", height = "100%", backgroundColor = { 8, 9, 10, 255 }, pointerEvents = "box-none",
        children = {
            PanoramaView.Build(function() print("[ui-test] panorama closed") end),
        },
    }
    UI.SetRoot(root)
    PanoramaView.Show()
    print("[ui-test] panorama shown")
end
