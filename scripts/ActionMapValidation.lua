-- 通过 -validate-test 运行：行动地图点位、保险箱展示与输入隔离回归。
local UI = require("urhox-libs/UI")
local Map = require("ActionMapUI")
local Deployment = require("DeploymentUI")
local Inventory = require("TradeInventory")
local LockGame = require("LockGame")
local LootUI = require("LootUI")
local ComputerUI = require("ComputerUI")
local Session = require("ActionSession")
---@type {atFrame: fun(frame: integer, callback: function), finish: fun()}
local V = _G["V"]
local snapshot = Inventory:GetSnapshot()
local storage = Inventory.storageEnabled
Inventory.storageEnabled = false
local fixture = Inventory.New(286500):GetSnapshot()
fixture.counts.rig_light, fixture.counts.pack_field = 1, 1
fixture.equipped.rig, fixture.equipped.backpack = "rig_light", "pack_field"
assert(Inventory:Restore(fixture))
Deployment.UseInventoryBalance()
local originalNew = LockGame.New
---@type LockSession?
local captured = nil
LockGame.New = function()
    captured = originalNew()
    return captured
end

local function Widget(id)
    local widget = UI.GetRoot():FindById(id)
    assert(widget, "缺少控件：" .. id)
    return widget
end

local function Position(id)
    UI.Layout()
    local r = Widget(id):GetAbsoluteLayoutForHitTest()
    local scale = UI.GetScale()
    return (r.x + r.w / 2) * scale, (r.y + r.h / 2) * scale
end

local function Click(id, touch)
    local x, y = Position(id)
    if touch then
        UI.HandleTouchBegin(6, x, y, 1)
        UI.HandleTouchEnd(6, x, y)
    else
        UI.HandleMouseDown(x, y, MOUSEB_LEFT)
        UI.HandleMouseUp(x, y, MOUSEB_LEFT)
    end
end

local function Key(key)
    local event = VariantMap()
    event["Key"] = key
    event["Repeat"] = Variant(false)
    HandleKeyDown("KeyDown", event --[[@as KeyDownEventData]])
end

local function CheckSupplyArt(container)
    for _, id in ipairs({ "lootDropProfile", "lootPointContext", "lootInteractionHint" }) do
        assert(not UI.GetRoot():FindById(id), "搜刮页面仍显示爆率或说明文字：" .. id)
    end
    local loot = assert(Session.GetLoot(container))
    for _, entry in ipairs(loot.entries) do
        if not entry.found and not entry.taken then LootUI.Update(100) end
    end
    local function CheckImage(widget, path)
        if widget.props.backgroundImage == path then return true end
        for _, child in ipairs(widget:GetChildren()) do
            if CheckImage(child, path) then return true end
        end
        return false
    end
    for _, entry in ipairs(loot.entries) do
        local item = assert(Inventory:GetItem(entry.id))
        assert(entry.found and item.image and item.image:match("^image/loot/.+%.png$"),
            "搜索后仍显示物资点或概念补给图片：" .. entry.id)
        if not entry.taken then
            assert(CheckImage(Widget("lootEntry_" .. entry.token), item.image), "搜索结果图片与物品目录不符：" .. entry.id)
        end
    end
    -- 找到能装进口袋的小件，验证收取后仍显示同一张用户素材，然后原样放回。
    for _, entry in ipairs(loot.entries) do
        local item = assert(Inventory:GetItem(entry.id))
        if not entry.taken and item.gridWidth == 1 and item.gridHeight == 1 then
            assert(Session.TakeLoot(container, entry.token, "pockets"), "用户物资无法收入背包")
            LootUI.Refresh()
            assert(CheckImage(Widget("lootCarryItem_pockets_1"), item.image), "物资收入背包后图片被替换")
            assert(Session.PutLoot(container, item.id, "pockets", 1), "用户物资无法放回容器")
            LootUI.Refresh()
            local returned = loot.entries[#loot.entries]
            assert(returned.found and returned.id == item.id
                and CheckImage(Widget("lootEntry_" .. returned.token), item.image), "放回容器后物资图片被替换")
            break
        end
    end
end

V.atFrame(15, function()
    assert(not Map.IsVisible() and not Widget("chestViewport"):IsVisible())
    Click("deployButton")
    assert(Map.IsVisible() and not Deployment.IsVisible(), "开始行动没有进入地图")
    assert(not Widget("chestViewport"):IsVisible() and not Widget("decoderOverlay"):IsVisible(), "开始行动提前显示保险箱")
    assert(Widget("actionMapImage").props.backgroundImage == "image/action_map_clean.png", "地图未使用干净本地资源")
    assert(#Widget("actionMapScreen"):GetChildren() == 2
        and #Widget("actionMapImage"):GetChildren() == 6 + #Map.SupplyPoints,
        "地图点位或背包入口结构错误")
    assert(#Map.SupplyPoints == 22, "非保险箱物资类型不完整")
    UI.Layout()
    local mapLayout = Widget("actionMapImage"):GetAbsoluteLayout()
    local seen = {}
    for _, point in ipairs(Map.SupplyPoints) do
        UI.Layout()
        assert(not seen[point.id] and not point.name:find("保险箱", 1, true), "物资图标重复或误加入保险箱")
        seen[point.id] = true
        local marker = Widget("supplyPoint_" .. point.id)
        local icon = Widget("supplyIcon_" .. point.id)
        local path = Map.Images[point.id]
        assert(path and path:match("^image/map_points/.+%.png$") and cache:Exists(path), "物资没有使用本地图片")
        assert(icon.props.backgroundImage == path and icon.props.backgroundFit == "contain", "物资类型与图片不匹配")
        assert(marker.props.pointerEvents == "box-only" and icon.props.pointerEvents == "none", "物资点击层或图片输入设置错误")
        local r = marker:GetAbsoluteLayout()
        -- Yoga 按物理像素对齐边界，尺寸/绝对坐标允许两像素以内的取整误差。
        local tolerance = 2 / UI.GetScale()
        assert(marker.props.width == marker.props.height and marker.props.width >= 34 and marker.props.width <= 48
            and math.abs(r.w - marker.props.width) <= tolerance and math.abs(r.w - r.h) <= tolerance,
            string.format("物资图标尺寸过小或变形：%s / %.2f×%.2f", point.id, r.w, r.h))
        assert(math.abs(r.x + r.w / 2 - mapLayout.x - point.x * mapLayout.w) <= tolerance
            and math.abs(r.y + r.h / 2 - mapLayout.y - point.y * mapLayout.h) <= tolerance, "物资没有跟随底图坐标")
        assert(r.x >= mapLayout.x and r.y >= mapLayout.y and r.x + r.w <= mapLayout.x + mapLayout.w
            and r.y + r.h <= mapLayout.y + mapLayout.h, "物资图标越出地图")
        local container = Session.GetSupplyContainer(point.id)
        assert(container and container >= 5, "物资点没有独立容器")
        Click("supplyPoint_" .. point.id)
        if point.id == "computer" then
            assert(ComputerUI.IsVisible() and not LootUI.IsVisible() and Map.IsVisible(), "电脑没有先进入摩斯解密")
            local decode = assert(Session.GetComputerDecode(container))
            for _, digit in ipairs(decode.digits) do ComputerUI.Input(digit) end
            ComputerUI.Update(0.7)
            assert(not ComputerUI.IsVisible() and Session.CanSearch(container), "摩斯验证没有解锁电脑")
        end
        assert(not Map.IsVisible() and LootUI.IsLootVisible() and not Widget("chestViewport"):IsVisible()
            and captured == nil, "物资点未进入搜刮或误进保险箱破解")
        local loot = Session.GetLoot(container)
        assert(loot and Widget("lootChestTitle").props.text == point.name, "点位标题或物资缓存错误")
        CheckSupplyArt(container)
        Key(KEY_ESCAPE)
        assert(Map.IsVisible() and not LootUI.IsVisible() and Session.GetLoot(container) == loot,
            "关闭搜刮没有返回地图或物资被刷新")
    end
    print("[地图验证] 22 类物资点击、独立容器、搜刮标题与返回缓存通过")
    assert(Widget("actionInventoryButton"):IsVisible(), "行动地图缺少背包入口")
    assert(not UI.GetRoot():FindById("actionMapHint") and not UI.GetRoot():FindById("actionMapBack"),
        "地图仍显示提示或底部按钮")
    assert(Widget("fixedExitIcon1").props.backgroundImage == "image/map_fixed_exit.png"
        and Widget("fixedExitPoint1").props.pointerEvents == "box-only", "固定撤离点丢失或不能点击")
    Key(KEY_F); Key(KEY_RETURN); Key(KEY_LEFT); Key(KEY_RIGHT); OpenSafe()
    assert(Map.IsVisible() and captured == nil, "快捷键绕过点位直接开箱")
    local x, y = Position("highValuePoint1")
    UI.HandleMouseDown(x, y, MOUSEB_RIGHT); UI.HandleMouseUp(x, y, MOUSEB_RIGHT)
    assert(Map.IsVisible() and captured == nil, "右键误开箱")
    UI.HandleTouchBegin(6, x, y, 1)
    UI.HandleTouchMove(6, x + 18 * UI.GetScale(), y, 1)
    UI.HandleTouchEnd(6, x + 18 * UI.GetScale(), y)
    assert(Map.IsVisible(), "滑动误触高价值点位")
    Map.ResetView()
    print("[地图验证] 开始行动、本地素材、右键/滑动和快捷键隔离通过")
end)

V.atFrame(35, function()
    for i = 1, 4 do
        UI.Layout()
        local map = Widget("actionMapImage"):GetAbsoluteLayout()
        local marker = Widget("highValuePoint" .. i):GetAbsoluteLayout()
        assert(marker.w >= 40 and marker.h >= 40, "点位点击区域过小")
        assert(marker.x >= map.x and marker.y >= map.y and marker.x + marker.w <= map.x + map.w,
            "点位离开地图布局区域")
        Click("highValuePoint" .. i, i % 2 == 0)
        assert(not Map.IsVisible() and Widget("chestViewport"):IsVisible(), "点击点位未展示保险箱")
        assert(Widget("chestSlide1"):IsVisible()
            and Widget("chestSlide1").props.backgroundImage == "image/edited_透明背景保险箱无白边_交付版.png",
            "点位没有统一显示大保险箱")
        assert(Session.GetContainerInfo(i).id == i and Session.GetContainerInfo(i).modelIndex == 1,
            "单箱展示改变了点位编号或仍然映射小保险箱")
        for _, id in ipairs({ "chestSlide2", "previousChest", "nextChest", "chestIndicator1", "chestIndicator2" }) do
            assert(not UI.GetRoot():FindById(id), "单箱页面仍有小箱或轮播控件：" .. id)
        end
        assert(not Widget("decoderOverlay"):IsVisible() and captured == nil, "点位应展示箱体而非直接破解")
        Click("backToActionMap")
        assert(Map.IsVisible() and not Widget("chestViewport"):IsVisible(), "无法返回地图")
    end
    local breach = assert(require("ActionMapConfig").Get("大坝")).safes[5]
    UI.Layout()
    local map = Widget("actionMapImage"):GetAbsoluteLayout()
    local marker = Widget("highValuePoint5"):GetAbsoluteLayout()
    local tolerance = 2 / UI.GetScale()
    assert(breach.chest == 27 and breach.lockStyle == "wall"
        and math.abs(marker.x + marker.w / 2 - map.x - breach.x * map.w) <= tolerance
        and math.abs(marker.y + marker.h / 2 - map.y - breach.y * map.h) <= tolerance,
        "坝顶破壁行动点位没有对应截图位置或覆盖原保险箱")
    Click("highValuePoint5", true)
    assert(require("DamSafeUI").IsVisible() and not Widget("chestViewport"):IsVisible(),
        "只有坝顶新增点位应显示破壁行动柜墙")
    Key(KEY_ESCAPE)
    assert(Map.IsVisible() and captured == nil)
    print("[地图验证] 原四箱保持旧款，坝顶独立破壁行动点位、鼠标/触摸及返回地图通过")
end)

V.atFrame(45, function()
    Click("actionMapZoomIn")
    assert(Map.GetView().zoom > 1, "放大按钮无效")
    local x, y = Position("supplyPoint_computer")
    UI.HandleMouseMove(x, y)
    local before = Map.GetView().zoom
    UI.HandleWheel(0, 1)
    assert(Map.GetView().zoom > before, "地图滚轮缩放无效")
    Click("supplyPoint_computer")
    assert(LootUI.IsLootVisible() and Widget("lootChestTitle").props.text == "电脑", "放大后点位点击错位")
    local view = Map.GetView()
    Key(KEY_ESCAPE)
    assert(Map.GetView().zoom == view.zoom, "返回地图丢失缩放")
    Map.SetZoom(2)
    local w, h = UI.GetViewportSize()
    local scale = UI.GetScale()
    local ax, ay = w * 0.2 * scale, h * 0.7 * scale
    UI.HandleMouseDown(ax, ay, MOUSEB_LEFT)
    UI.HandleMouseMove(ax + 45 * scale, ay + 20 * scale)
    UI.HandleMouseUp(ax + 45 * scale, ay + 20 * scale, MOUSEB_LEFT)
    assert(Map.IsVisible() and math.abs(Map.GetView().panX) > 1, "地图拖动无效或误开点位")
    Map.ResetView()
    x, y = Position("supplyPoint_server")
    UI.HandleTouchBegin(7, x, y, 1)
    UI.HandleTouchBegin(8, x + 70 * scale, y, 1)
    UI.HandleTouchMove(8, x + 140 * scale, y, 1)
    UI.HandleTouchEnd(8, x + 140 * scale, y)
    UI.HandleTouchEnd(7, x, y)
    assert(Map.IsVisible() and not LootUI.IsVisible() and Map.GetView().zoom > 1, "双指没有缩放或误开物资点")
    Map.SetZoom(99); assert(Map.GetView().zoom == 4, "缩放上限无效")
    Map.PanBy(99999, -99999)
    local r = Widget("actionMapImage"):GetAbsoluteLayout()
    local tolerance = 2 / scale
    assert(r.x <= tolerance and r.y <= tolerance and r.x + r.w >= w - tolerance
        and r.y + r.h >= h - tolerance, "地图拖动越界露出空白")
    Click("actionMapReset")
    assert(Map.GetView().zoom == 1 and Map.GetView().panX == 0 and Map.GetView().panY == 0, "复位失败")
    print("[地图验证] 放大按钮、滚轮、锚点点击、拖动、双指防误触、边界与复位通过")
end)

V.atFrame(48, function()
    local x, y = Position("supplyPoint_server")
    UI.HandleTouchBegin(7, x, y, 1)
    Click("actionInventoryButton", true)
    assert(LootUI.IsInventoryVisible(), "第二指未打开行动背包")
    Click("lootClose", true)
    UI.HandleTouchEnd(7, x, y)
    assert(Map.IsVisible() and not LootUI.IsVisible(), "关闭背包后旧按压误开服务器")
    UI.HandleTouchBegin(7, x, y, 1)
    Key(KEY_B)
    assert(LootUI.IsInventoryVisible(), "快捷键未打开背包")
    Key(KEY_ESCAPE)
    UI.HandleTouchEnd(7, x, y)
    assert(Map.IsVisible() and not LootUI.IsVisible(), "快捷键背包返回后旧按压误开服务器")
    UI.HandleTouchBegin(7, x, y, 1)
    Click("actionMapReset", true)
    UI.HandleTouchEnd(7, x, y)
    assert(Map.IsVisible() and not LootUI.IsVisible(), "第二指操作地图HUD后旧按压误开物资点")
    local hx, hy = Position("actionMapZoomIn")
    UI.HandleTouchBegin(8, hx, hy, 1)
    UI.HandleTouchBegin(7, x, y, 1)
    UI.HandleTouchEnd(7, x, y)
    assert(Map.IsVisible() and not LootUI.IsVisible(), "先按HUD再按地图的第二指误开物资点")
    UI.HandleTouchEnd(8, hx, hy)
    Map.ResetView()
    Click("supplyPoint_server", true)
    assert(LootUI.IsLootVisible(), "清理旧按压后正常触摸点击失效")
    Key(KEY_ESCAPE)
    print("[地图验证] 背包按钮/快捷键、HUD第二指、跨页旧按压隔离与正常点击恢复通过")
end)

V.atFrame(50, function()
    local r = Widget("supplyPoint_server"):GetAbsoluteLayout()
    Map.SetZoom(2, r.x + r.w / 2, r.y + r.h / 2)
    assert(Map.GetView().zoom == 2, "固定锚点二倍缩放失败")
end)

V.atFrame(52, function()
    Click("supplyPoint_server", true)
    assert(LootUI.IsLootVisible() and Widget("lootChestTitle").props.text == "服务器",
        "二倍缩放后的触摸点击未进入对应搜刮")
    CheckSupplyArt(assert(Session.GetSupplyContainer("server")))
end)

V.atFrame(64, function()
    Click("lootClose", true)
    assert(Map.IsVisible() and not LootUI.IsVisible() and Map.GetView().zoom == 2,
        "关闭搜刮未返回原二倍地图")
end)

V.atFrame(65, function()
    Map.ResetView()
    Click("highValuePoint1")
    Click("chestSlide1")
    assert(captured and Widget("decoderOverlay"):IsVisible(), "点击箱体未进入原破解流程")
    captured.columns[1].speed = 0
    captured.columns[1].phase = captured.columns[1].target - 1
    captured.cooldown = 0
    SelectPassword()
    assert(captured.active == 2)
    local first = captured
    Key(KEY_ESCAPE)
    assert(not Widget("decoderOverlay"):IsVisible() and Widget("chestViewport"):IsVisible(), "Esc 应先关闭破解")
    Key(KEY_ESCAPE)
    assert(Map.IsVisible() and not Widget("chestViewport"):IsVisible(), "Esc 应返回地图")
    Click("highValuePoint1")
    OpenSafe()
    assert(captured == first and captured.active == 2, "返回地图丢失破解进度")
    CloseSafe(); ReturnToActionMap()
    print("[地图验证] 原箱体点击、密码选择、Esc 分层返回与会话恢复通过")
end)

V.atFrame(135, function()
    Key(KEY_ESCAPE)
    assert(Deployment.IsVisible() and not Map.IsVisible(), "地图 Esc 返回部署失败")
    Map.OpenPoint(1)
    assert(not Widget("decoderOverlay"):IsVisible(), "隐藏地图仍可开箱")
    Click("deployButton")
    assert(Map.IsVisible(), "再次开始行动未回到地图")
    assert(Inventory:GetBalance() == 286500, "地图与保险箱展示改变了余额")
    assert(Inventory:Restore(snapshot))
    Inventory.storageEnabled = storage
    LockGame.New = originalNew
    Deployment.UseInventoryBalance()
    print("[地图验证] 页面回流、重复行动与账户不变通过")
    V.finish()
end)
