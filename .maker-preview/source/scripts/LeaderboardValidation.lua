-- 财富榜验证：预热完成后打开页面，断言关键控件与离线降级路径。
local UI = require("urhox-libs/UI")
local Preloader = require("ResourcePreloader")
local Deployment = require("DeploymentUI")
local Page = require("LeaderboardUI")
local Service = require("LeaderboardService")

---@type {atFrame: fun(frame: integer, callback: function), assert: fun(cond: any, msg: string?), finish: fun()}
local V = _G["V"]

local function Open(frame)
    V.atFrame(frame, function()
        if not Preloader.IsReady() then
            Open(frame + 20)
            return
        end
        Deployment.Hide()
        Page.Show()
    end)
end

Open(200)

V.atFrame(320, function()
    local root = UI.GetRoot()
    assert(root, "根控件存在")
    assert(Page.IsVisible(), "财富榜页面已显示")
    assert(root:FindById("leaderboardTitle"), "标题控件存在")
    assert(root:FindById("leaderboardBack"), "返回按钮存在")
    assert(root:FindById("leaderboardRow1"), "榜首行存在")
    assert(root:FindById("leaderboardMyRank"), "我的排名控件存在")
    -- 云变量在离线验证环境不可用，页面必须优雅降级而不是报错。
    print("[财富榜验证] 页面可见=" .. tostring(Page.IsVisible())
        .. " 云变量=" .. tostring(Service.IsAvailable()))
end)

V.atFrame(360, function()
    Page.Hide()
    assert(not Page.IsVisible(), "返回后页面隐藏")
    print("[财富榜验证] 完成")
    V.finish()
end)
