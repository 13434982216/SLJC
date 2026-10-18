-- 截图专用验证：不领取、不请求广告、不写测试数据。
local UI = require("urhox-libs/UI")
local Preloader = require("ResourcePreloader")
local Page = require("SafeCaseUI")
local Config = require("SafeCaseConfig")
local Deployment = require("DeploymentUI")
---@type {atFrame: fun(frame: integer, callback: function), finish: fun(), assert: fun(value: any, message: string?)}
local V = _G["V"]

local function Widget(id)
    local widget = UI.GetRoot():FindById(id)
    assert(widget, "缺少布局控件：" .. id)
    return widget
end

local function Verify()
    UI.Layout()
    local scroll = Widget("safeCaseScroll") --[[@as ScrollView]]
    scroll:UpdateContentSize()
    local view = scroll:GetAbsoluteLayout()
    local feedback = Widget("safeCaseFeedback"):GetAbsoluteLayout()
    assert(view.h > 0, "列表视口坍缩")
    assert(view.y + view.h <= feedback.y + 1, "列表与底部提示重叠")

    -- 每行都在列表宽度内，操作按钮完整可见且未被压缩。
    for level = 1, Config.Count() do
        local row = Widget("safeCaseRow" .. level):GetAbsoluteLayout()
        local button = Widget("safeCaseClaim" .. level):GetAbsoluteLayoutForHitTest()
        assert(row.x >= view.x - 1 and row.x + row.w <= view.x + view.w + 1, "等级行横向溢出视口")
        assert(button.w >= 80 and button.h >= 30, "操作按钮被压缩")
        assert(button.x + button.w <= row.x + row.w + 1, "操作按钮溢出等级行")
        assert(button.y >= row.y - 1 and button.y + button.h <= row.y + row.h + 1, "操作按钮纵向溢出等级行")
    end

    -- 左侧展示区与列表不重叠。
    local detail = Widget("safeCaseDetail"):GetAbsoluteLayout()
    local stacked = detail.y + detail.h <= view.y + 1
    assert(stacked or detail.x + detail.w <= view.x + 1, "展示区与列表重叠")

    scroll:ScrollToBottom()
    local lastButton = Widget("safeCaseClaim" .. Config.Count()):GetAbsoluteLayoutForHitTest()
    assert(lastButton.y >= view.y - 1 and lastButton.y + lastButton.h <= view.y + view.h + 1,
        "滚动到底后末行仍无法点击")

    Page.Hide()
    Page.Show()
    local x, y = scroll:GetScroll()
    assert(x == 0 and y == 0, "重新打开页面未复位滚动位置")

    -- 选中态：点击某行后左侧展示区跟随切换。
    Page.Select(3)
    UI.Layout()
    local name = Widget("safeCaseDetailName") --[[@as Label]]
    assert(name:GetText() == Config.Tiers[3].name, "选中行未同步到展示区")

    -- 模拟宿主安全区变化，以及胶囊存在但未上报刘海 inset 的情况。
    local originalInsets = UI.GetSafeAreaInsets
    local originalSdk = _G["sdk"]
    local w, h = UI.GetViewportSize()
    local ok, reason = pcall(function()
        UI.GetSafeAreaInsets = function() return { left = 60, right = 30, top = 12, bottom = 20 } end
        _G["sdk"] = { GetNativeExitMenuRect = function()
            return { left = 0.89, right = 0.99, top = 0.03, bottom = 0.15 }
        end }
        Page.UpdateLayout(false)
        UI.Layout()
        local safeRow = Widget("safeCaseRow1"):GetAbsoluteLayout()
        assert(safeRow.x >= 60 and safeRow.y >= 12, "安全区变化后列表未重新布局")
        UI.GetSafeAreaInsets = function() return { left = 0, right = 0, top = 0, bottom = 0 } end
        Page.UpdateLayout(false)
        UI.Layout()
        local protected = Widget("safeCaseRow1"):GetAbsoluteLayout()
        if w / h >= 1.8 then assert(protected.x * UI.GetScale() >= 44, "缺失 inset 时未避让左侧刘海") end
    end)
    UI.GetSafeAreaInsets, _G["sdk"] = originalInsets, originalSdk
    Page.UpdateLayout(true)
    assert(ok, tostring(reason))
    print("[安全箱布局验证] PASS / 行内按钮、展示区与列表分离、滚动与重开复位、安全区与刘海避让")
    V.finish()
end

local function Show(frame)
    V.atFrame(frame, function()
        if not Preloader.IsReady() then
            assert(frame < 600, "资源加载未完成")
            Show(frame + 20)
            return
        end
        Deployment.Hide()
        Page.Show()
        V.atFrame(frame + 20, Verify)
    end)
end
Show(200)
