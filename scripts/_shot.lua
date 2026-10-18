-- 截图专用驱动：预热完成后打开安全箱页面并保持，供 -screenshot 抓取。
local Preloader = require("ResourcePreloader")
local Page = require("SafeCaseUI")
local Deployment = require("DeploymentUI")
---@type {atFrame: fun(frame: integer, callback: function)}
local V = _G["V"]

local function Show(frame)
    V.atFrame(frame, function()
        if not Preloader.IsReady() then
            Show(frame + 20)
            return
        end
        Deployment.Hide()
        Page.Show()
    end)
end
Show(200)
