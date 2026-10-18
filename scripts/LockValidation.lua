-- 原生验证用例：不由游戏入口加载，只通过 -validate-test 显式运行。
local LockGame = require("LockGame")
local UI = require("urhox-libs/UI")
---@type {atFrame: fun(frame: integer, callback: function), finish: fun()}
local V = _G["V"]

local function TestLogic()
    math.randomseed(7421)
    local state = LockGame.New()
    assert(LockGame.RequiredHits == 4 and #state.columns == LockGame.RequiredHits and state.active == 1, "密码应只生成四列")
    for i, column in ipairs(state.columns) do
        assert(math.abs(column.speed - (3.3 + (i - 1) * 0.44)) < 1e-9, "解码速度没有提高到两倍")
        local lead = (column.phase - (column.target - 1)) % #column.glyphs
        assert(lead >= 3 and lead <= 7, "绿色字符初始相位没有从上方进入")
    end
    local initial = state.columns[1].phase
    state:Update(0.1)
    assert(math.abs((initial - state.columns[1].phase) % 12 - 0.33) < 1e-9, "相位方向或每秒滚动速度错误")
    local coarse, fine = LockGame.New(), LockGame.New()
    for i = 1, LockGame.RequiredHits do coarse.columns[i].phase = 0.1; fine.columns[i].phase = 0.1 end
    for _ = 1, 30 do coarse:Update(1 / 30) end
    for _ = 1, 120 do fine:Update(1 / 120) end
    for i = 1, LockGame.RequiredHits do
        local a, b = coarse.columns[i], fine.columns[i]
        assert(math.abs(a.phase - b.phase) < 1e-8 and math.abs(a.phase - (0.1 - a.speed) % 12) < 1e-8,
            "跨循环或不同帧率改变解码滚动速度")
    end
    local first = state.columns[1]
    first.phase = (first.target - 1 + 0.419) % #first.glyphs
    assert(state:IsAligned(), "判定框内应命中")
    first.phase = (first.target - 1 + 0.421) % #first.glyphs
    assert(not state:IsAligned(), "判定框外不应命中")
    first.target = 1
    first.phase = 11.8
    assert(state:IsAligned(), "循环首尾判定错误")
    first.phase = 0
    assert(state:Select() == "hit" and state.active == 2, "首列锁定错误")
    assert(state:Select() == "ignored" and state.active == 2, "冷却期重复提交")
    state:Reset()
    for i = 1, 3 do
        state.cooldown = 0
        state.columns[1].phase = (state.columns[1].target - 1 + 2) % 12
        assert(state:Select() == "miss", "错误相位应失误")
    end
    assert(state.stage == "failed", "第三次失误应结束")
    state:Reset()
    state:Update(41)
    assert(state.stage == "failed" and state.remaining == 0, "超时未结束")
    state:Reset()
    assert(#state.columns == LockGame.RequiredHits and state.active == 1 and state.stage == "cracking", "重置未恢复四列")
    for i = 1, LockGame.RequiredHits do
        state.cooldown = 0
        state.columns[i].phase = state.columns[i].target - 1
        assert(state:Select() == "hit" and state.columns[i].locked and state.active == i + 1,
            "正确密码锁定失败")
        assert(state.stage == (i < LockGame.RequiredHits and "cracking" or "opening"),
            "未命中第四列就开箱，或第四列命中后仍需额外列")
    end
    assert(state.stage == "opening" and state.openingTime == 0, "四列锁定未进入开箱")
    assert(state:Select() == "ignored", "开箱期间仍可提交密码")
    state:Update(0.89)
    assert(state.stage == "opening", "0.9秒前提前开箱成功")
    state:Update(0.010001)
    assert(state.stage == "success", "0.9秒后未完成开箱")
    local phase = state.columns[1].phase
    state:Update(10)
    assert(state.columns[1].phase == phase, "已锁定列仍在滚动")
    print("[验证] 逻辑断言全部通过：边界、首尾、连点、失误、超时、四列命中与0.9秒成功")
end

TestLogic()

local originalNew = LockGame.New
---@type LockSession?
local captured = nil
LockGame.New = function()
    captured = originalNew()
    return captured
end

local function Key(key)
    local event = VariantMap()
    event["Key"] = key
    event["Repeat"] = Variant(false)
    HandleKeyDown("KeyDown", event --[[@as KeyDownEventData]])
end

V.atFrame(8, function()
    require("DeploymentUI").Hide()
    -- 本套件验证鹰嘴坝区原有保险箱的滚轮解码，坝顶联锁行动柜墙另行验证。
    require("ActionSession").Begin("鹰嘴坝区", "普通", 7421)
    ReturnToActionMap()
    HandleUpdate("Update", { GetFloat = function() return 0 end } --[[@as UpdateEventData]])
    ShowSafePreview(1)
    UI.Layout()
    local chest = UI.GetRoot():FindById("chestSlide1")
    local rect = chest:GetAbsoluteLayout()
    HandleUpdate("Update", { GetFloat = function() return 0 end } --[[@as UpdateEventData]])
    assert(math.abs(chest.props.opacity - 1) < 1e-6, "大箱亮相位未恢复1")
    HandleUpdate("Update", { GetFloat = function() return 0.6 end } --[[@as UpdateEventData]])
    assert(math.abs(chest.props.opacity - 0.62) < 1e-6, "大箱暗半周期不是0.62")
    HandleUpdate("Update", { GetFloat = function() return 0.6 end } --[[@as UpdateEventData]])
    assert(math.abs(chest.props.opacity - 1) < 1e-6, "大箱1.2秒周期未回到亮相位")
    local afterPulse = chest:GetAbsoluteLayout()
    assert(afterPulse.x == rect.x and afterPulse.y == rect.y and afterPulse.w == rect.w and afterPulse.h == rect.h,
        "大箱闪烁改变真实点击矩形")
    local scale = UI.GetScale()
    local x, y = (rect.x + rect.w / 2) * scale, (rect.y + rect.h / 2) * scale
    UI.HandleTouchBegin(3, x, y, 1)
    UI.HandleTouchMove(3, x + 50 * scale, y, 1)
    UI.HandleTouchEnd(3, x + 50 * scale, y)
    assert(captured == nil, "滑动不应误开箱")
    UI.HandleMouseDown(x, y, MOUSEB_RIGHT)
    UI.HandleMouseUp(x, y, MOUSEB_RIGHT)
    assert(captured == nil, "右键不应开箱")
    UI.HandleMouseDown(x, y, MOUSEB_LEFT)
    UI.HandleMouseUp(x, y, MOUSEB_LEFT)
    assert(captured ~= nil and chest.props.opacity == 1, "点击箱体未创建会话或解码时仍闪烁")
    print("[验证] 真实点击已打开破解面板；滑动及右键不会误开箱")
end)

local function GreenGlyph()
    local board = UI.GetRoot():FindById("cipherBoard")
    local column = board:GetChildren()[2]:GetChildren()[1]
    for _, glyph in ipairs(column:GetChildren()) do
        if glyph.props.fontColor and glyph.props.fontColor[2] == 239 and glyph.props.text then return glyph end
    end
    error("滚轮上没有绿色目标字符")
end

V.atFrame(90, function()
    assert(captured)
    local column = captured.columns[1]
    local speed = column.speed
    column.phase = (column.target - 1 + 0.4) % #column.glyphs
    UpdateDecoder()
    local before = GreenGlyph().props.translateY
    captured:Update(0.2)
    UpdateDecoder()
    local afterGlyph = GreenGlyph()
    local after = afterGlyph.props.translateY
    assert(after > before and math.abs(after - before - speed * 0.2 * afterGlyph.props.height) < 1e-6,
        "绿色字符没有按两倍速度向下滚动，或回收字符发生跳跃")
    -- 靠近循环首尾时，同一目标仍必须从上方连续穿过中央线。
    column.target, column.phase = 1, 0.2
    UpdateDecoder(); before = GreenGlyph().props.translateY
    captured:Update(0.1)
    UpdateDecoder(); afterGlyph = GreenGlyph(); after = afterGlyph.props.translateY
    assert(after > before and math.abs(after - before - speed * 0.1 * afterGlyph.props.height) < 1e-6,
        "循环首尾改变了屏幕滚动方向")
    print("[解码运动验证] 绿色字符向下、两倍速度、跨行标签回收和循环首尾连续通过")
end)

V.atFrame(100, function()
    local root = UI.GetRoot()
    local decoder = root:FindById("decoder")
    local board = root:FindById("cipherBoard")
    assert(decoder and board, "解码控件不存在")
    local d = decoder:GetAbsoluteLayout()
    local b = board:GetAbsoluteLayout()
    print(string.format("[验证] 布局 decoder=(%.0f,%.0f,%.0f,%.0f) board=(%.0f,%.0f,%.0f,%.0f)",
        d.x, d.y, d.w, d.h, b.x, b.y, b.w, b.h))
    assert(b.w > 0 and b.h > 0, "字符窗口布局坍缩")
    if captured then
        captured.columns[1].phase = captured.columns[1].target - 1
        captured.columns[1].speed = 0
        UpdateDecoder()
    end
end)

-- 三个受控相位用于序列观察：同一绿色字符从中央框上方经过中心，再移动到下方。
V.atFrame(105, function()
    assert(captured)
    for _, column in ipairs(captured.columns) do column.speed = 0 end
    captured.columns[1].target, captured.columns[1].phase = 1, 0.6
    UpdateDecoder()
end)
V.atFrame(121, function()
    captured.columns[1].phase = 0
    UpdateDecoder()
end)
V.atFrame(129, function()
    captured.columns[1].phase = 11.4
    UpdateDecoder()
end)
V.atFrame(143, function()
    captured.columns[1].phase = 0
    UpdateDecoder()
end)

V.atFrame(145, function()
    assert(captured and captured:IsAligned(), "视觉和判定未对齐")
    local button = UI.GetRoot():FindById("selectPassword") --[[@as Button]]
    local rect = button:GetAbsoluteLayout()
    local scale = UI.GetScale()
    local x, y = (rect.x + rect.w / 2) * scale, (rect.y + rect.h / 2) * scale
    UI.HandleMouseDown(x, y, MOUSEB_RIGHT)
    UI.HandleMouseUp(x, y, MOUSEB_RIGHT)
    assert(captured.active == 1 and captured.mistakes == 0, "右键不应提交密码")
    UI.HandleTouchBegin(7, x, y, 1)
    assert(captured.active == 2, "触摸按下未锁定首列")
    UI.HandleTouchEnd(7, x, y)
    assert(captured.active == 2, "松开按钮重复提交")
    CloseSafe()
    OpenSafe()
    assert(captured.active == 2, "关闭再开丢失进度")
    print("[验证] 首列输入与关闭恢复通过")
end)

V.atFrame(155, function()
    CloseSafe()
    local root = UI.GetRoot()
    local chest = assert(root:FindById("chestSlide1"))
    assert(chest:IsVisible() and chest.props.backgroundImage == "image/edited_透明背景保险箱无白边_交付版.png",
        "保险箱页面没有保留大箱")
    for _, id in ipairs({ "chestSlide2", "previousChest", "nextChest", "chestIndicator1", "chestIndicator2" }) do
        assert(not root:FindById(id), "保险箱仍有小箱或轮播控件：" .. id)
    end
    local previous = captured
    local before = chest:GetAbsoluteLayout()
    Key(KEY_LEFT); Key(KEY_RIGHT)
    UI.Layout()
    local rect = chest:GetAbsoluteLayout()
    local scale = UI.GetScale()
    local x, y = (rect.x + rect.w / 2) * scale, (rect.y + rect.h / 2) * scale
    UI.HandleTouchBegin(9, x, y, 1)
    UI.HandleTouchMove(9, x - 80 * scale, y, 1)
    UI.HandleTouchEnd(9, x - 80 * scale, y)
    assert(chest:IsVisible() and rect.x == before.x and rect.w == before.w
        and not root:FindById("decoderOverlay"):IsVisible() and captured == previous,
        "左右键或滑动改变了箱体、会话，或误开破解")
    -- 透明留白不能算箱体；滑动后正常点击仍可恢复同一份破解进度。
    x, y = (rect.x + rect.w * 0.1) * scale, (rect.y + rect.h / 2) * scale
    UI.HandleMouseDown(x, y, MOUSEB_LEFT); UI.HandleMouseUp(x, y, MOUSEB_LEFT)
    assert(not root:FindById("decoderOverlay"):IsVisible(), "透明留白误开保险箱")
    Key(KEY_F)
    assert(captured == previous and captured.active == 2, "取消轮播后快捷键丢失原箱进度")
    CloseSafe()
    ShowSafePreview(2)
    Key(KEY_RETURN)
    assert(captured ~= previous and captured.active == 1, "不同点位的破解会话未隔离")
    Key(KEY_LEFT); Key(KEY_RIGHT)
    assert(chest:IsVisible() and captured.active == 1, "破解时方向键仍切换箱体")
    for i = 1, LockGame.RequiredHits do
        captured.cooldown = 0
        captured.columns[i].phase = captured.columns[i].target - 1
        SelectPassword()
    end
    captured:Update(1)
    UpdateDecoder()
    assert(captured.stage == "success", "界面未进入开箱结果")
    print("[验证] 单个大箱、无轮播、滑动/留白防误触、会话隔离与开箱结果通过")
end)

V.atFrame(170, function()
    local root = UI.GetRoot()
    local result = root:FindById("decoder")
    assert(result and captured.stage == "success", "结果界面异常")
    print("[验证] 全部界面测试结束")
end)

V.atFrame(180, function()
    CloseSafe()
    local second = captured
    local chest = assert(UI.GetRoot():FindById("chestSlide1"))
    UI.Layout()
    local rect = chest:GetAbsoluteLayout()
    local scale = UI.GetScale()
    local x, y = (rect.x + rect.w / 2) * scale, (rect.y + rect.h / 2) * scale
    UI.HandleTouchBegin(10, x, y, 1)
    ReturnToActionMap()
    ShowSafePreview(4)
    UI.HandleTouchEnd(10, x, y)
    assert(not UI.GetRoot():FindById("decoderOverlay"):IsVisible(), "跨页旧按压误开保险箱")
    Key(KEY_F)
    assert(captured ~= second and captured.active == 1, "第四个点位没有独立会话")
    local fourth = captured
    CloseSafe()
    ShowSafePreview(2)
    OpenSafe()
    assert(captured == fourth and second.stage == "success", "重开已解锁点位错误创建会话")
    CloseSafe()
    ShowSafePreview(4)
    OpenSafe()
    assert(captured == fourth and captured.active == 1, "第四个点位重开丢失会话")
    CloseSafe()
    print("[验证] 跨页旧按压隔离、第四点位独立会话与重开缓存通过")
end)

V.atFrame(200, function()
    local chest = assert(UI.GetRoot():FindById("chestSlide1"))
    Key(KEY_LEFT); Key(KEY_RIGHT)
    assert(chest:IsVisible() and (chest.props.translateX or 0) == 0
        and (chest.props.scale or 1) == 1 and not UI.GetRoot():FindById("chestSlide2"),
        "单箱最终视觉出现位移、缩放或小保险箱")
    print("[验证] 单个大保险箱最终视觉与无切换通过")
end)

V.atFrame(230, function()
    LockGame.New = originalNew
    V.finish()
end)
