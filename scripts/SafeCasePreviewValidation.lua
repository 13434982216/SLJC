-- 截图专用验证：不领取、不请求广告、不写测试数据。
local Preloader = require("ResourcePreloader")
local Page = require("SafeCaseUI")
local Deployment = require("DeploymentUI")
---@type {atFrame: fun(frame: integer, callback: function), finish: fun()}
local V = _G["V"]
local function Show(frame)
    V.atFrame(frame, function()
        if not Preloader.IsReady() then
            assert(frame < 600, "资源加载未完成")
            Show(frame + 20)
            return
        end
        Deployment.Hide()
        Page.Show()
        V.finish()
    end)
end
Show(200)
