-- 行动背包专项：使用隔离内存账户，验证入口、真实携行、整理和保险箱状态隔离。
local UI = require("urhox-libs/UI")
local Gesture = require("urhox-libs/UI/Core/Gesture")
local Inventory = require("TradeInventory")
local Deployment = require("DeploymentUI")
local Map = require("ActionMapUI")
local Loot = require("LootUI")
local Session = require("ActionSession")
local Results = require("ExtractionUI")
local Lock = require("LockGame")
local LootRoll = require("LootRoll")
local V = _G["V"]
local saved, storage = Inventory:GetSnapshot(), Inventory.storageEnabled
local originalNew, originalGenerate = Lock.New, LootRoll.Generate
---@type LockSession?
local captured = nil
---@type LootContainer?
local chest = nil
local generated = 0

local function Equal(a, b)
    if type(a) ~= type(b) then return false end
    if type(a) ~= "table" then return a == b end
    for k, v in pairs(a) do if not Equal(v, b[k]) then return false end end
    for k in pairs(b) do if a[k] == nil then return false end end
    return true
end

local function Widget(id)
    local root = UI.GetRoot()
    assert(root)
    local widget = root:FindById(id)
    assert(widget, "缺少控件：" .. id)
    return widget
end

local function Click(id, mouse)
    UI.Layout(); Gesture.Reset()
    local r = Widget(id):GetAbsoluteLayoutForHitTest()
    local scale = UI.GetScale()
    local x, y = (r.x + r.w / 2) * scale, (r.y + r.h / 2) * scale
    if mouse then UI.HandleMouseDown(x, y, MOUSEB_LEFT); UI.HandleMouseUp(x, y, MOUSEB_LEFT)
    else UI.HandleTouchBegin(41, x, y, 1); UI.HandleTouchEnd(41, x, y) end
end

local function CheckMobileIcon(id)
    UI.Layout()
    local button = Widget(id)
    local r = button:GetAbsoluteLayoutForHitTest()
    local w, h = UI.GetViewportSize()
    assert(r.x >= 0 and r.y >= 0 and r.x + r.w <= w + 1 and r.y + r.h <= h + 1,
        "背包图标超出手机画面")
    assert(r.w * UI.GetScale() >= 44 and r.h * UI.GetScale() >= 44, "背包图标触摸范围过小")
    assert(button.props.text == "" and #button:GetChildren() == 2, "入口没有使用背包图标")
    for _, child in ipairs(button:GetChildren()) do
        assert(child.props.pointerEvents == "none", "图标装饰阻挡触摸")
    end
end

local function Key(key)
    local event = VariantMap()
    event["Key"], event["Repeat"] = key, Variant(false)
    HandleKeyDown("KeyDown", event --[[@as KeyDownEventData]])
end

local function ScrollInto(id)
    local scroll = Widget("lootCarryScroll") --[[@as ScrollView]]
    UI.Layout(); scroll:UpdateContentSize()
    local r, viewport = Widget(id):GetAbsoluteLayoutForHitTest(), scroll:GetAbsoluteLayoutForHitTest()
    local x, y = scroll:GetScroll()
    local delta = r.y < viewport.y and r.y - viewport.y
        or r.y + r.h > viewport.y + viewport.h and r.y + r.h - viewport.y - viewport.h or 0
    scroll:SetScroll(x, y + delta); UI.Layout()
end

local function CheckInventory()
    assert(Loot.IsInventoryVisible() and not Loot.IsLootVisible(), "未进入独立背包模式")
    assert(not Widget("lootChestSide"):IsVisible() and not Widget("decoderOverlay"):IsVisible(), "背包误显示箱体或搜索")
    assert((Widget("lootTitle") --[[@as Label]]):GetText() == "随身背包")
    local w, h = UI.GetViewportSize()
    local r = Widget("lootPlayerSide"):GetAbsoluteLayoutForHitTest()
    assert(r.w > w * 0.75 and r.x >= 0 and r.x + r.w <= w + 1 and r.y + r.h <= h + 1,
        "单独背包未填满可用区域或超出屏幕")
    assert(Widget("lootCarryGrid_backpack").props.width > 100, "隐藏保险箱后背包格子缩小")
    assert(not UI.GetRoot():FindById("lootPlayerEquipment"), "随身背包仍构建护甲/副武器展示栏")
    local content = Widget("lootPlayerContainers"):GetAbsoluteLayoutForHitTest()
    local title = Widget("lootPlayerTitle"):GetAbsoluteLayoutForHitTest()
    local inset = math.max(12, math.min(180, math.floor(w * 0.14)))
    assert(math.abs(content.x - r.x - inset - 1) <= 2 and math.abs(title.x - content.x) <= 2,
        "标题与携行内容没有整体右移或仍保留装备占位")
    assert(content.x + content.w <= r.x + r.w - 10 and content.w > w * 0.6,
        "右移后携行区域超出面板或可用宽度不足")
    local rig = Widget("lootSection_rig"):GetAbsoluteLayout()
    local pockets = Widget("lootSection_pockets"):GetAbsoluteLayout()
    local backpack = Widget("lootSection_backpack"):GetAbsoluteLayout()
    assert(rig.y + rig.h <= pockets.y + 1 and pockets.y + pockets.h <= backpack.y + 1,
        "携行顺序不是胸挂 → 口袋 → 背包")
    assert(Widget("lootSection_safe"))
    local columns, rows = Inventory:GetContainerSize("safe")
    assert(Inventory:GetEquipped("safe").id == "safe_basic" and columns == 2 and rows == 1
        and Inventory:GetContainerCapacity("safe") == 2, "行动背包未使用默认两格安全箱")
    assert(Widget("lootCarryCell_safe_1_1_1") and Widget("lootCarryCell_safe_1_1_2")
        and not UI.GetRoot():FindById("lootCarryCell_safe_1_2_1"), "基础箱没有渲染为一行两格")
end

V.atFrame(10, function()
    Inventory.storageEnabled = false
    local fixture = Inventory.New(300000):GetSnapshot()
    fixture.counts.rig_gir, fixture.counts.pack_gt5 = 1, 1
    fixture.equipped.rig, fixture.equipped.backpack = "rig_gir", "pack_gt5"
    fixture.counts.gold_ssd, fixture.counts.gold = 2, 1
    assert(Inventory:Restore(fixture))
    assert(Inventory:MoveMaterial("gold_ssd", "warehouse", "backpack", { compartment = 1, column = 1, row = 1 }))
    assert(Inventory:MoveMaterial("gold", "warehouse", "rig", { compartment = 1, column = 1, row = 1, rotated = true }))
    Deployment.UseInventoryBalance()
    assert(not OpenInventory(), "部署页可穿透打开行动背包")
    LootRoll.Generate = function()
        generated = generated + 1
        return { columns = 8, rows = 8, entries = {
            { token = "inventory-test-loot", id = "gold_ssd", column = 1, row = 1, width = 1, height = 1,
                taken = false, found = false, searchProgress = 0 },
        } } --[[@as LootContainer]]
    end
    Lock.New = function() captured = originalNew(); return captured end
    Click("deployButton", true)
    assert(Map.IsVisible() and Session.IsActive())
    local before = Inventory:GetSnapshot()
    CheckMobileIcon("actionInventoryButton")
    Click("actionInventoryButton")
    CheckInventory()
    Loot.Update(1)
    assert(generated == 0 and Equal(before, Inventory:GetSnapshot()), "查看背包生成箱内物资或改变资产")
    Map.OpenPoint(1); OpenSafe(); assert(not ExtractAction(), "背包打开时可以穿透开箱或撤离")
    Key(KEY_SPACE); Key(KEY_F); Key(KEY_RETURN); Key(KEY_LEFT)
    assert(Loot.IsInventoryVisible() and generated == 0 and Equal(before, Inventory:GetSnapshot()), "背包按键穿透")
    Key(KEY_B)
    assert(not Loot.IsVisible() and Map.IsVisible() and not Deployment.IsVisible())
    Key(KEY_B); CheckInventory(); Key(KEY_ESCAPE)
    assert(Map.IsVisible() and not Loot.IsVisible(), "Esc关闭背包直接返回部署")
    print("[行动背包验证] 鼠标/触摸入口、B/Esc返回、无箱依赖与输入隔离通过")
end)

V.atFrame(20, function()
    Key(KEY_B); CheckInventory()
    local before = Inventory:GetSnapshot()
    ScrollInto("lootCarryItem_backpack_1")
    Click("lootCarryItem_backpack_1")
    assert(not Loot.MoveSelected("warehouse") and Equal(before, Inventory:GetSnapshot()), "行动背包允许物资回库")
    ScrollInto("lootCarryGrid_rig")
    Click("lootCarryCell_rig_3_3_1")
    Loot.Update(0)
    assert(Inventory.carry.rig.gold_ssd == 1 and (Inventory.carry.backpack.gold_ssd or 0) == 0
        and Inventory:GetCount("gold_ssd") == 2, "背包整理未守恒")
    local p = Inventory:GetPlacements("rig")[2]
    assert(p.id == "gold_ssd" and p.compartment == 3 and p.column == 3 and p.row == 3, "未按所选空格整理")
    local after = Inventory:GetSnapshot()
    Click("lootClose")
    assert(Map.IsVisible() and not Loot.IsVisible())
    Key(KEY_B); assert(Equal(after, Inventory:GetSnapshot()), "重新查看自动重排")
    Key(KEY_ESCAPE)
    Click("highValuePoint1")
    OpenSafe(); assert(captured and captured.stage == "cracking")
    captured.cooldown = 0; captured.columns[1].phase = captured.columns[1].target - 1
    SelectPassword(); assert(captured.active == 2)
    Key(KEY_B); assert(not Loot.IsVisible(), "破解过程中背包覆盖破解")
    CloseSafe()
    CheckMobileIcon("chestInventoryButton")
    Click("chestInventoryButton"); CheckInventory()
    Click("lootClose")
    assert(Widget("chestViewport"):IsVisible() and not Map.IsVisible())
    OpenSafe(); assert(captured.active == 2, "查看背包重置密码进度")
    for column = 2, #captured.columns do
        captured.cooldown = 0; captured.columns[column].phase = captured.columns[column].target - 1
        SelectPassword()
    end
    captured:Update(1); UpdateDecoder()
    assert(Loot.IsLootVisible() and Widget("lootChestSide"):IsVisible(), "背包切搜刮未恢复右栏")
    UI.Layout()
    assert(not UI.GetRoot():FindById("lootPlayerEquipment"), "搜刮界面重新创建了装备展示栏")
    local side = Widget("lootPlayerSide"):GetAbsoluteLayoutForHitTest()
    local content = Widget("lootPlayerContainers"):GetAbsoluteLayoutForHitTest()
    assert(math.abs(content.x - side.x - 61) <= 2, "搜刮模式未使用右移后的左边距")
    chest = Session.GetLoot(1)
    assert(chest and generated == 1)
    Loot.Update(Loot.GetSearchDuration("gold_ssd") + 0.01); assert(chest.entries[1].found)
    assert(Loot.Take("inventory-test-loot", "backpack")); Loot.Update(0)
    HandleUpdate("Update", { GetFloat = function() return 0 end } --[[@as UpdateEventData]])
    assert(captured.collected and chest.entries[1].taken)
    Click("lootClose")
    Key(KEY_B); CheckInventory()
    Loot.Update(2)
    HandleUpdate("Update", { GetFloat = function() return 0.25 end } --[[@as UpdateEventData]])
    assert(captured.collected and chest.entries[1].taken and generated == 1, "背包覆盖箱体收空状态")
    print("[行动背包验证] 真实携行整理、禁回库、箱预览返回与破解/收空状态隔离通过")
end)

V.atFrame(45, function()
    CheckInventory()
    Key(KEY_B); OpenSafe()
    assert(Loot.IsLootVisible() and Loot.IsEmpty() and chest and chest.entries[1].taken, "重开保险箱刷新物资")
    Click("lootClose"); ReturnToActionMap(); Key(KEY_B)
    CheckInventory()
    local scroll = Widget("lootCarryScroll") --[[@as ScrollView]]
    scroll:SetScroll(0, 0)
    print("[行动背包验证] 画面验收就绪")
end)

V.atFrame(80, function()
    CheckInventory()
    local scroll = Widget("lootCarryScroll") --[[@as ScrollView]]
    scroll:ScrollToBottom(); UI.Layout()
    local grid = Widget("lootCarryGrid_safe"):GetAbsoluteLayoutForHitTest()
    local viewport = scroll:GetAbsoluteLayoutForHitTest()
    assert(grid.y >= viewport.y - 1 and grid.y + grid.h <= viewport.y + viewport.h + 1,
        "右移后携行滚动区无法到达底部安全箱")
    scroll:ScrollToTop(); UI.Layout()
end)

V.atFrame(140, function()
    Key(KEY_ESCAPE)
    assert(ExtractAction() and Results.IsVisible() and not Session.IsActive())
    assert(not OpenInventory() and not Loot.ShowInventory(), "撤离后仍可打开行动背包")
    Results.Back()
    assert(Inventory:Restore(saved)); Inventory.storageEnabled = storage
    Lock.New, LootRoll.Generate = originalNew, originalGenerate
    Deployment.UseInventoryBalance(); Deployment.Show()
    print("[行动背包验证] 全部通过，已恢复原账户和函数hooks")
    V.finish()
end)
