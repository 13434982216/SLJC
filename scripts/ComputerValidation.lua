-- 显式离屏回归：摩斯码规则、真实鼠标/触摸/键盘、解锁门槛和本局进度。
local UI = require("urhox-libs/UI")
local Computer = require("ComputerUI")
local Rewards = require("ComputerRewardsUI")
local Supply = require("SupplyLootConfig")
local Catalog = require("LootCatalog")
local Roll = require("LootRoll")
local Morse = require("MorseGame")
local Session = require("ActionSession")
local Map = require("ActionMapUI")
local Loot = require("LootUI")
local Deployment = require("DeploymentUI")
local Inventory = require("TradeInventory")
---@type {atFrame: fun(frame: integer, callback: function), finish: fun()}
local V = _G["V"]

local function TestLogic()
    local expected = { ["0"] = "-----", ["1"] = ".----", ["2"] = "..---", ["3"] = "...--",
        ["4"] = "....-", ["5"] = ".....", ["6"] = "-....", ["7"] = "--...", ["8"] = "---..", ["9"] = "----." }
    for digit, code in pairs(expected) do assert(Morse.Codes[digit] == code) end
    local a, b = Morse.New(7112), Morse.New(7112)
    assert(table.concat(a.digits) == table.concat(b.digits) and #a.digits == 3)
    a.digits = { "0", "0", "5" }
    assert(a:Input("-") == "ignored" and a:Input("12") == "ignored")
    assert(a:Input("1") == "miss" and a.active == 1 and a.mistakes == 1)
    assert(a:Input("0") == "ignored", "错误冷却无效")
    a:Delete(); assert(a:Input("0") == "ignored", "退格绕过错误冷却")
    a:Delete(true); assert(a:Input("0") == "ignored", "清除绕过错误冷却")
    a:Update(0.35)
    assert(a:Input("0") == "hit" and a:Input("0") == "hit" and a.active == 3, "0 或重复数字被拒绝")
    a:Delete(); assert(a.active == 2 and a.entered[2] == nil and a.entered[1] == "0")
    a:Delete(true); assert(a.active == 1 and next(a.entered) == nil and a.elapsed > 0)
    a:Input("0"); a:Input("0"); a:Input("5")
    assert(a.stage == "opening" and a:Input("5") == "ignored" and not a:Delete())
    a:Update(0.65); assert(a.stage == "success" and a:GetProgress() == 1)
    local old = a.elapsed
    a:Update(100); assert(a.elapsed == old)
    b:Update(-1); b:Update(0 / 0); b:Update(math.huge)
    assert(b.elapsed == 0, "非法时间改变状态")
    b:Update(45); assert(b.stage == "opening" and b.automatic and b.active == 4)
    b:Update(0.65); assert(b.stage == "success")
    local c = Morse.New(7112)
    c:Update(45.65); assert(c.stage == "success", "大时间步遗漏自动解锁余量")
    local d = Morse.New(7112)
    for _ = 1, 4565 do d:Update(0.01) end
    d:Update(0.000001)
    assert(d.stage == c.stage, "不同帧率解锁结果不一致")
    print("[电脑验证] 十种标准码、零/重复数字、错误冷却、退格、自动解锁和时间边界通过")
end
TestLogic()

-- 检查生产电脑主题，而不是用固定奖励自证电子掉落；原品质/空签/抽数不变。
for _, context in ipairs({ { "鹰嘴坝区", "普通" }, { "鹰嘴坝区", "机密" },
    { "碧流能源站", "机密" }, { "碧流能源站", "绝密" }, { "苍穹发射场", "机密" }, { "苍穹发射场", "绝密" } }) do
    local profile = assert(Supply.GetProfile(context[1], context[2], "computer"))
    assert(profile.itemWeights.gold_reis_music_book == nil and profile.itemWeights.red_africa_heart == nil,
        "电脑混入非电子收藏物")
    for id in pairs(profile.itemWeights) do
        assert(Catalog.KindOf(id) == "electronics", "电脑混入非电子物资：" .. id)
    end
    for _, id in ipairs({ "blue_memory_card", "purple_ssd", "purple_motherboard", "gold_cpu", "gold_ssd", "red_gpu" }) do
        assert((profile.itemWeights[id] or 0) > 0, "电脑漏掉已有电子物资：" .. id)
    end
    for seed = 1, 20 do
        local container = assert(Roll.Generate(6, 1, context[2], seed, context[1], "computer"))
        for _, entry in ipairs(container.entries) do
            assert(profile.itemWeights[entry.id] and cache:Exists(Inventory:GetItem(entry.id).image),
                "电脑掉落绕过主题或缺少本地素材")
        end
    end
end
print("[电脑验证] 三张地图六种模式电子主题及本地素材通过")

local snapshot, storage = Inventory:GetSnapshot(), Inventory.storageEnabled
Inventory.storageEnabled = false
local fixture = Inventory.New(286500):GetSnapshot()
fixture.counts.rig_light, fixture.counts.pack_field = 1, 1
fixture.equipped.rig, fixture.equipped.backpack = "rig_light", "pack_field"
assert(Inventory:Restore(fixture))
Deployment.UseInventoryBalance()
local computer = assert(Session.GetSupplyContainer("computer"))
---@type MorseSession?
local state = nil
---@type LootContainer?
local loot = nil
local view = {}

local function Widget(id)
    local widget = UI.GetRoot():FindById(id)
    assert(widget, "缺少控件：" .. id)
    return widget
end
local function Position(id)
    UI.Layout()
    local r = Widget(id):GetAbsoluteLayoutForHitTest()
    return (r.x + r.w / 2) * UI.GetScale(), (r.y + r.h / 2) * UI.GetScale()
end
local function Click(id, touch, button)
    local x, y = Position(id)
    if touch then UI.HandleTouchBegin(14, x, y, 1); UI.HandleTouchEnd(14, x, y)
    else UI.HandleMouseDown(x, y, button or MOUSEB_LEFT); UI.HandleMouseUp(x, y, button or MOUSEB_LEFT) end
end
local function Key(key, repeatKey)
    local event = VariantMap()
    event["Key"], event["Repeat"] = key, Variant(repeatKey == true)
    HandleKeyDown("KeyDown", event --[[@as KeyDownEventData]])
end

V.atFrame(15, function()
    Click("deployButton")
    assert(Map.IsVisible() and Session.IsActive())
    assert(Session.RequiresComputerDecode(computer) and not Session.CanSearch(computer))
    assert(not Session.RequiresComputerDecode(assert(Session.GetSupplyContainer("computer_case"))))
    assert(not Loot.Show(computer) and not Loot.IsVisible(), "未解密可绕过进入搜刮")
    state = assert(Session.GetComputerDecode(computer))
    state.digits = { "2", "0", "5" }
    Click("supplyPoint_computer", false, MOUSEB_RIGHT)
    assert(not Computer.IsVisible(), "右键误打开电脑")
    local x, y = Position("supplyPoint_computer")
    UI.HandleTouchBegin(14, x, y, 1)
    UI.HandleTouchMove(14, x + 20 * UI.GetScale(), y, 1)
    UI.HandleTouchEnd(14, x + 20 * UI.GetScale(), y)
    assert(not Computer.IsVisible(), "拖动误打开电脑")
    Map.ResetView()
    Map.SetZoom(1.3)
    view = Map.GetView()
    Click("supplyPoint_computer", true)
    assert(Computer.IsVisible() and not Loot.IsVisible() and not Widget("decoderOverlay"):IsVisible())
    assert(not Widget("chestViewport"):IsVisible() and Map.IsVisible(), "电脑误进保险箱或地图背景丢失")
    assert(Session.GetComputerDecode(computer) == state)
    local active = state.active
    Click("computerKey_2", false, MOUSEB_RIGHT)
    assert(state.active == active, "右键输入密码")
    Key(KEY_B); Key(KEY_F); Key(KEY_SPACE)
    assert(Computer.IsVisible() and not Loot.IsVisible() and not ExtractAction() and not OpenInventory(), "键盘或函数穿透终端")
    Map.OpenSupply("server"); Map.OpenPoint(1); Map.Extract()
    assert(Computer.IsVisible() and not Loot.IsVisible() and Session.IsActive(), "隐藏背景可操作")
    local balance = Inventory:GetBalance()
    loot = assert(Session.GetLoot(computer))
    loot.entries = { { token = "computer-validation-item", id = "purple_ssd", column = 1, row = 1,
        width = 1, height = 1, taken = false, found = false, searchProgress = 0 } }
    assert(not Session.TakeLoot(computer, loot.entries[1].token, "backpack") and Inventory:GetBalance() == balance)
    assert(not Session.CanCollect(computer), "旧整批领取接口绕过解密")
    Computer.Update(1)
    local elapsed = state.elapsed
    Key(KEY_2, true); assert(state.active == 1, "键盘长按重复输入")
    Click("computerKey_2", true)
    assert(state.active == 2 and state.entered[1] == "2")
    Key(KEY_9); assert(state.active == 2 and state.mistakes == 1)
    Key(KEY_0); assert(state.active == 2, "冷却期未阻止输入")
    Computer.Update(0.4)
    Key(KEY_KP_0); assert(state.active == 3)
    Key(KEY_BACKSPACE); assert(state.active == 2 and state.entered[2] == nil)
    Key(KEY_DELETE); assert(state.active == 1 and state.elapsed >= elapsed)
    Key(KEY_2)
    Key(KEY_ESCAPE)
    assert(not Computer.IsVisible() and Map.IsVisible() and not Deployment.IsVisible())
    local paused = state.elapsed
    Computer.Update(20)
    assert(state.elapsed == paused, "退出后自动进度仍在推进")
    Click("supplyPoint_computer")
    assert(Computer.IsVisible() and Session.GetComputerDecode(computer) == state and state.active == 2)
    assert(Map.GetView().zoom == view.zoom and Map.GetView().panX == view.panX, "终端退出丢失地图视角")
    print("[电脑验证] 真实触摸/右键/数字键/小键盘、进度恢复、搜刮及地图输入隔离通过")
end)

V.atFrame(70, function()
    assert(Computer.IsVisible())
    UI.Layout()
    local panel = Widget("computerTerminal"):GetAbsoluteLayout()
    local main = Widget("computerMain"):GetAbsoluteLayout()
    assert(panel.x >= 0 and panel.y >= 0 and panel.x + panel.w <= UI.GetWidth() + 2
        and panel.y + panel.h <= UI.GetHeight() + 2, "终端越出屏幕")
    assert(main.w > 400 and main.h > 120, "解密主区域坍缩")
    for _, value in ipairs({ "7", "8", "9", "4", "5", "6", "1", "2", "3", "退格", "0", "清除" }) do
        local r = Widget("computerKey_" .. value):GetAbsoluteLayout()
        assert(r.w >= 40 and r.h >= 30 and r.x >= main.x and r.y >= main.y
            and r.x + r.w <= main.x + main.w + 2 and r.y + r.h <= main.y + main.h + 2, "键盘越界：" .. value)
    end
    for i = 1, 3 do
        assert(#Widget("computerCode" .. i):GetChildren() == 5, "密码不是五段标准码")
    end
    Key(KEY_0)
    print(string.format("[电脑验证] 自适应布局 %.0f×%.0f，终端 %.0f×%.0f，通过", UI.GetWidth(), UI.GetHeight(), panel.w, panel.h))
end)

V.atFrame(100, function()
    Key(KEY_5)
    assert(state.stage == "opening" and not Loot.IsVisible(), "三位未验证即搜刮")
    Computer.Update(0.7)
    assert(Session.CanSearch(computer) and Computer.IsRewardsVisible() and not Loot.IsVisible(), "手动解密未进入独立下载结果页")
    assert(Map.IsVisible() and not Widget("computerTerminal"):IsVisible(), "结果页丢失地图背景或仍显示解密键盘")
    assert(Widget("computerRewardsTitle").props.text == "破译完成，已获取如下权限")
    assert(Widget("computerRewardName1").props.text == "资料：固态硬盘" and Session.GetLoot(computer) == loot)
    assert(loot.entries[1].found and loot.entries[1].searchProgress == 1, "解密后仍需逐件搜索")
    assert(not Loot.Show(computer), "电脑结果可绕回普通搜刮网格")
    assert(not Session.PutLoot(computer, "purple_ssd", "backpack"), "电脑终端可当搜刮箱放入物资")
    local before = Inventory:GetSnapshot()
    Click("computerDownload1", false, MOUSEB_RIGHT)
    assert(not loot.entries[1].taken and Inventory:GetRevision() >= 0 and Inventory:GetCount("purple_ssd") == (before.counts.purple_ssd or 0), "右键下载了物资")
    Key(KEY_B); Key(KEY_F); Key(KEY_SPACE)
    assert(Computer.IsRewardsVisible() and not OpenInventory() and not ExtractAction(), "键盘穿透下载结果页")
    Click("computerDownload1", true)
    assert(loot.entries[1].taken and Inventory:GetCount("purple_ssd") == (before.counts.purple_ssd or 0) + 1, "下载未加入真实随身库存")
    assert(Widget("computerDownload1"):IsDisabled() and Widget("computerDownload1").props.text == "已下载")
    assert(not Rewards.Download(loot.entries[1].token), "电脑物资重复下载")
    Key(KEY_ESCAPE)
    assert(Map.IsVisible() and not Computer.IsVisible() and not Loot.IsVisible())
    Click("supplyPoint_computer")
    assert(Computer.IsRewardsVisible() and not Loot.IsVisible() and Session.GetLoot(computer) == loot, "本局解锁后仍需重复解密")
    assert(Widget("computerDownload1"):IsDisabled(), "重开丢失已下载状态")
    Key(KEY_ESCAPE)
    Click("supplyPoint_computer_case")
    assert(Loot.IsLootVisible() and not Computer.IsVisible(), "误改电脑机箱玩法")
    Key(KEY_ESCAPE)
    Click("highValuePoint1"); OpenSafe()
    assert(Widget("decoderOverlay"):IsVisible() and not Computer.IsVisible(), "保险箱原玩法受影响")
    CloseSafe(); ReturnToActionMap()
    local report = assert(Session.Extract())
    assert(report.opened == 1 and report.items[1].id == "purple_ssd", "解密本身发物资或重复计账")
    assert(Session.Begin("鹰嘴坝区", "普通", 22334))
    local fresh = assert(Session.GetComputerDecode(computer))
    assert(fresh ~= state and fresh.active == 1 and fresh.elapsed == 0 and not Session.CanSearch(computer))
    assert(not Session.TakeLoot(computer, "computer-validation-item", "pockets"), "新局旧解密授权残留")
    state = fresh
    Computer.Close(); Map.Show()
    Click("supplyPoint_computer")
    Computer.Update(45)
    assert(state.stage == "opening")
    Computer.Update(0.7)
    assert(Computer.IsRewardsVisible() and not Loot.IsVisible() and state.automatic)
    Key(KEY_ESCAPE)
    assert(Map.IsVisible())
    print("[电脑验证] 手动/自动解锁、下载与防重、新局重置、机箱/保险箱隔离通过")
end)

V.atFrame(115, function()
    Click("supplyPoint_computer")
    assert(Computer.IsRewardsVisible() and not Loot.IsVisible())
    UI.Layout()
    local panel = Widget("computerRewardsPanel"):GetAbsoluteLayout()
    local close = Widget("computerRewardsClose"):GetAbsoluteLayout()
    assert(panel.x >= 0 and panel.y >= 0 and panel.x + panel.w <= UI.GetWidth()
        and panel.y + panel.h <= UI.GetHeight(), "电脑结果窗口越界")
    assert(close.x + close.w <= UI.GetWidth() and close.y >= 0, "电脑结果关闭按钮越界")
    print("[电脑验证] 解密后独立结果窗口与关闭按钮布局通过")
end)

V.atFrame(175, function()
    Computer.Close()
    assert(not Computer.IsVisible() and Session.IsActive())
    local previous = assert(Session.GetLoot(computer))
    Session.Extract(); assert(Session.Begin("鹰嘴坝区", "普通", 7))
    local fresh = assert(Session.GetLoot(computer))
    fresh.entries = {}
    assert(fresh ~= previous and not Session.CanSearch(computer))
    Map.Show(); Click("supplyPoint_computer")
    local decode = assert(Session.GetComputerDecode(computer))
    for _, digit in ipairs(decode.digits) do Computer.Input(digit) end
    Computer.Update(0.7)
    assert(Computer.IsRewardsVisible() and not Loot.IsVisible() and Widget("computerRewardsEmpty"):IsVisible(), "空终端没有显示独立结果")
    Key(KEY_ESCAPE)
    assert(Map.IsVisible() and not Computer.IsVisible())
    Session.Extract(); Map.Hide(); Deployment.Show()
    assert(Inventory:Restore(snapshot))
    Inventory.storageEnabled = storage
    Deployment.UseInventoryBalance()
    print("[电脑验证] 空箱完成/返回通过，库存与持久化设置已恢复")
    V.finish()
end)
