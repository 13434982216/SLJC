-- 通过 -validate-test 注入：检查实际预热，再把旧回归测试相对游戏就绪帧运行。
-- 例：-validate-test=ResourcePreloaderValidation.lua -preload-suite=LoadoutValidation
local UI = require("urhox-libs/UI")
local ImageCache = require("urhox-libs/UI/Core/ImageCache")
local Preloader = require("ResourcePreloader")
local Inventory = require("TradeInventory")
local Loadout = require("LoadoutUI")
---@type {atFrame: fun(frame: integer, callback: function), finish: fun()}
local V = _G["V"]
local schedule = V.atFrame
local EXPECTED_IMAGE_COUNT = 265
local READY_FRAME = 360
local suite = ""
for _, argument in ipairs(GetArguments()) do
    local selected = argument:match("^%-preload%-suite=(.+)$")
    if selected then suite = selected end
end
local suites = {
    ActionInventoryValidation = true, ActionMapValidation = true, BackpackValidation = true,
    CarryPlacementValidation = true, DeploymentValidation = true, ExtractionValidation = true,
    LoadoutValidation = true, LockValidation = true, LootDropValidation = true,
    LootValidation = true, MarkerAnimationValidation = true, TradeValidation = true,
    SupplyLootValidation = true, ComputerValidation = true, SpaceMapValidation = true,
    NuclearMapValidation = true, DamSafeValidation = true, WishPoolValidation = true,
}

schedule(1, function()
    local state = Preloader.GetStatus()
    assert(not Preloader.IsReady() and state.total == EXPECTED_IMAGE_COUNT, "启动未等候完整图片清单")
    local root = UI.GetRoot()
    assert(root and root.props.id == "resourceLoadingScreen", "启动没有显示加载页")
    assert(not root:FindById("deploymentScreen"), "图片就绪前已进入部署界面")
    local paths = Preloader.CollectImages({ { "image/a.png", "image/a.png" }, { { image = "image/b.png" }, {} }, { fallback = "image/a.png" } })
    assert(#paths == 2 and paths[1] == "image/a.png" and paths[2] == "image/b.png", "图片清单未去重或收集到空条目")
    print("[预加载验证] 加载页、" .. EXPECTED_IMAGE_COUNT .. " 张清单、路径去重通过")
end)

local function CheckFailureRecovery()
    local meta = getmetatable(cache)
    local exists, download, cancel = meta.Exists, meta.DownloadResources, meta.CancelDownloadGroup
    local imageGet = ImageCache.Get
    local root = UI.GetRoot()
    local path = Preloader.GetImages()[1]
    local present, attempts, opened, cancelled = false, 0, 0, false
    local lateComplete = function() end
    local ok, message = pcall(function()
        meta.Exists = function(_, uri)
            if uri == path then return present end
            return exists(cache, uri)
        end
        meta.DownloadResources = function(_, _, complete, progress)
            attempts = attempts + 1
            progress(0, 1, 0, 100)
            if attempts == 1 then complete(false, 1)
            elseif attempts == 2 then present = true; complete(true, 0)
            else lateComplete = complete end
            return 42
        end
        meta.CancelDownloadGroup = function(_, id) cancelled = id == 42 end
        Preloader.Start("失败重试测试", { { path } }, function() opened = opened + 1 end)
        for _ = 1, 4 do Preloader.Update(0.016) end
        assert(Preloader.GetStatus().state == "failed" and opened == 0, "下载失败后错误放行")
        local retry = UI.GetRoot():FindById("resourceLoadingRetry")
        assert(retry and retry:IsVisible() and not retry:IsDisabled(), "失败后没有可用重试按钮")
        retry.props.onClick(nil, nil)
        for _ = 1, 6 do Preloader.Update(0.016) end
        assert(Preloader.IsReady() and opened == 1 and attempts == 2, "同步回调重试没有完成")
        present = false
        Preloader.Start("取消测试", { { path } }, function() opened = opened + 1 end)
        Preloader.Update(0.016); Preloader.Update(0.016)
        Preloader.Stop()
        lateComplete(true, 0)
        Preloader.Update(0.016)
        assert(cancelled and Preloader.GetStatus().state == "stopped" and opened == 1, "取消后的迟到回调重新放行")
        cancelled = false
        Preloader.Start("下载超时测试", { { path } }, function() opened = opened + 1 end)
        Preloader.Update(0.016); Preloader.Update(0.016); Preloader.Update(91)
        lateComplete(true, 0)
        assert(cancelled and Preloader.GetStatus().state == "failed" and opened == 1, "无进展超时没有取消并保留加载页")
        present = true
        ImageCache.Get = function() return 0 end
        Preloader.Start("解码失败测试", { { path } }, function() opened = opened + 1 end)
        for _ = 1, 5 do Preloader.Update(0.016) end
        assert(Preloader.GetStatus().state == "failed" and opened == 1, "解码失败仍开放游戏")
        ImageCache.Get = imageGet
        Preloader.Start("界面异常测试", { { path } }, function() error("受控界面初始化失败") end)
        for _ = 1, 6 do Preloader.Update(0.016) end
        assert(Preloader.GetStatus().state == "failed" and not Preloader.IsReady(), "界面异常仍标记 ready")
    end)
    meta.Exists, meta.DownloadResources, meta.CancelDownloadGroup = exists, download, cancel
    ImageCache.Get = imageGet
    Preloader.Stop()
    UI.SetRoot(root, true)
    assert(ok, tostring(message))
    print("[预加载验证] 下载失败、同步重试、Stop迟到回调、下载超时、解码失败、界面异常通过（受控模拟）")
    V.finish()
end

schedule(READY_FRAME, function()
    local state = Preloader.GetStatus()
    assert(Preloader.IsReady(), "图片预热没有完成：" .. state.state .. " / " .. state.error)
    assert(state.total == EXPECTED_IMAGE_COUNT and state.warmed == state.total and state.failed == 0, "存在未预热图片")
    for _, path in ipairs(Preloader.GetImages()) do
        assert(cache:Exists(path), "图片未下载：" .. path)
        assert(ImageCache.IsLoaded(path), "图片未进入 UI 缓存：" .. path)
        local width, height = ImageCache.GetSize(path)
        assert(width > 4 and height > 4, "图片尺寸异常/仍是占位图：" .. path)
    end
    local root = UI.GetRoot()
    assert(root and root.props.id ~= "resourceLoadingScreen", "加载完成没有切换游戏界面")
    assert(not root:FindById("resourceLoadingStatus"), "加载页没有释放")
    local function CheckTree(widget)
        local path = widget.props.backgroundImage
        -- 空串表示“没有背景图”的占位状态，不是待预热的图片。
        if type(path) == "string" and path ~= "" then
            assert(ImageCache.IsLoaded(path), "正式 UI 图片未预热：" .. path)
        end
        for _, child in ipairs(widget:GetChildren()) do CheckTree(child) end
    end
    CheckTree(root)
    local stats = ImageCache.GetStats()
    assert(stats.loaded == EXPECTED_IMAGE_COUNT, "有重复缓存或漏加载图片")
    print("[预加载验证] " .. state.warmed .. "/" .. state.total .. " 图片已可绘制，全部正式页面复用图片缓存")
    if suite ~= "" then
        assert(suites[suite], "未知回归套件：" .. suite)
        -- 不改旧回归文件；游戏就绪后再加载，保存快照仍在测试动作之前。
        V.atFrame = function(frame, callback) schedule(READY_FRAME + frame, callback) end
        require(suite)
        V.atFrame = schedule
    else
        local refresh, count = Loadout.Refresh, 0
        Loadout.Refresh = function(...)
            count = count + 1
            return refresh(...)
        end
        Loadout.Show()
        Loadout.Refresh = refresh
        assert(count == 1, "打开整备界面仍在重复全量刷新")
        Loadout.SetFilter("material")
        Loadout.Hide()
        count = 0
        Loadout.Refresh = function(...)
            count = count + 1
            return refresh(...)
        end
        Loadout.Show()
        Loadout.Refresh = refresh
        assert(count == 1, "重新打开整备界面重复全量刷新")
        local all = UI.GetRoot():FindById("loadoutFilter_all")
        assert(all and all.props.textColor[2] == 225, "合并刷新后筛选标签没有复位")
        Loadout.Hide()
        assert(ImageCache.GetStats().loaded == EXPECTED_IMAGE_COUNT, "切换页面丢失预热缓存")
        print("[预加载验证] 整备打开仅刷新一次，切页缓存不丢失，余额：" .. Inventory:GetBalance())
        schedule(READY_FRAME + 4, CheckFailureRecovery)
    end
end)
