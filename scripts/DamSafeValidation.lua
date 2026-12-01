-- 鹰嘴坝区柜墙回归：本地素材、多柜门独立破解、整墙共用倒计时、超时锁死和真实搜刮接入。
local UI = require("urhox-libs/UI")
local Dam = require("DamSafeUI")
local Game = require("DamSafeGame")
local Session = require("ActionSession")
local Loot = require("LootUI")
local Map = require("ActionMapUI")
local Deployment = require("DeploymentUI")
local Inventory = require("TradeInventory")
local Maps = require("ActionMapConfig")
local Lock = require("LockGame")
local BREACH_CHEST = 27
local DOORS = Dam.DoorColumns
local originalNew = Lock.New
local originalDamUpdate = Dam.Update
local preview = ""
for _, argument in ipairs(GetArguments()) do
    local selected = argument:match("^%-dam%-safe%-preview=(.+)$")
    if selected then preview = selected end
end
assert(preview == "" or preview == "bright" or preview == "dim" or preview == "decoder", "未知柜墙截图模式")
---@type LockSession?
local captured = nil
Lock.New = function()
    captured = originalNew()
    return captured
end
---@type {atFrame: fun(frame: integer, callback: function), finish: fun()}
local V = _G["V"]
local snapshot, storage = Inventory:GetSnapshot(), Inventory.storageEnabled
Inventory.storageEnabled = false
local fixture = Inventory.New(286500):GetSnapshot()
-- 保险箱普通模式出 2 件，单件最大 4×3：用 32 格远征背包保证两件大件都能同时装入。
fixture.counts.rig_light, fixture.counts.pack_expedition = 1, 1
fixture.equipped.rig, fixture.equipped.backpack = "rig_light", "pack_expedition"
assert(Inventory:Restore(fixture))

---@param chest number
---@return number
local function DoorIndex(chest)
    return Dam.DoorFirstIndex + (chest - Dam.DoorChestBase) - 1
end

-- 单个柜门破解逻辑：与整墙倒计时解耦，超时只由墙负责。
---@type DamLockerSession
local a = Game.Locker.New(73)
---@type DamLockerSession
local b = Game.Locker.New(73)
assert(a.scanner == b.scanner and #a.modules == 5 and a.requiredHits == 3 and a.hits == 0 and #a.verified == 5,
    "五个信号区/三次命中初始化错误")
assert(a.verified ~= b.verified, "不同柜门共享验证数组")
for i = 1, #a.modules do assert(a.verified[i] == false, "新柜门频带不应已验证") end
a:Update(-1); a:Update(0 / 0); a:Update(math.huge)
for i, module in ipairs(a.modules) do
    local center = (module - 0.5) / 10
    a.scanner = center + a.widths[i] / 2 - 0.000001
    assert(a:IsAligned(), "任意未验证白色频带边界内应命中")
    a.scanner = center + a.widths[i] / 2 + 0.000001
    assert(not a:IsAligned(), "频带外不应命中")
end
a.scanner = 0.5
assert(a:Select() == "miss" and a.hits == 0 and a:GetProgress() == 0)
a:Update(0.5)
-- 先命中最后一个频带，再命中中间频带；命中顺序不能依赖 active 或模块编号。
---@type integer[]
local MANUAL_BANDS = { 5, 2, 4 }
for hits, band in ipairs(MANUAL_BANDS) do
    a.scanner = (a.modules[band] - 0.5) / 10
    a.cooldown = 0
    assert(a:Select() == "hit" and a.hits == hits and a.verified[band] == true)
    assert(a:Select() == "ignored", "按下/松手或冷却期重复提交")
    if hits < a.requiredHits then
        assert(a.stage == "cracking" and math.abs(a:GetProgress() - hits / 3) < 1e-9, "人工进度没有按命中次数/3计算")
        a.cooldown = 0
        local mistakes = a.mistakes
        assert(a:Select() == "ignored" and a.hits == hits and a.mistakes == mistakes,
            "冷却结束后重复频带仍被计为新命中或失误")
        a.cooldown, a.scanner = 0, 0.5
        assert(a:Select() == "miss" and a.hits == hits and a.verified[band], "失误丢失已验证频带")
    end
end
assert(a.stage == "opening" and a.hits == 3 and not a.verified[1] and not a.verified[3],
    "三个不同频带后仍要求验证全部五个区")
a:Update(0.89); assert(a.stage == "opening", "0.9秒前提前成功")
a:Update(0.010001); assert(a.stage == "success" and a:GetProgress() == 1)
-- 超时只锁死尚未破解的柜门；已成功的柜门保持开启。
local expired = Game.Locker.New(9)
assert(expired:Expire() and expired.stage == "expired" and not expired:Expire(), "超时未锁死或可重复锁死")
assert(expired:Select() == "ignored" and not expired:IsAligned(), "已锁死柜门仍可继续破解")
assert(a:Expire() == false and a.stage == "success", "超时改写了已开启柜门")
print("[鹰嘴坝区验证] 单柜门五信号区、任意三不同频带、重复忽略、进度和超时锁死通过")

-- 整墙共用倒计时：所有柜门共享剩余时间，归零后一次性锁死未开启柜门。
---@type DamWallSession
local wall = Game.Wall.New(73, DOORS)
assert(wall.duration == 108 and wall.remaining == 108 and not wall.expired and wall.doors == DOORS,
    "柜墙倒计时初始化错误")
assert(wall:GetLocker(1) == wall:GetLocker(1), "同一柜门复用会话")
assert(wall:GetLocker(1) ~= wall:GetLocker(2), "不同柜门共享会话")
wall:GetLocker(1).stage = "success"
wall:GetLocker(2).stage = "opening"
assert(wall:CountOpened() == 1, "已开启计数包含未完成开门")
wall:Update(60)
assert(math.abs(wall.remaining - 48) < 1e-9 and not wall.expired, "倒计时未按整墙扣减")
wall:Update(30)
assert(wall:GetLocker(1).stage == "success" and wall:GetLocker(3).stage == "cracking", "未到零提前锁死")
wall:Update(18)
assert(wall.expired and wall.remaining == 0, "倒计时归零未触发超时")
assert(wall:GetLocker(1).stage == "success", "超时锁死了已开启柜门")
assert(wall:GetLocker(2).stage == "opening" and wall:GetLocker(3).stage == "expired", "超时锁死了正在开门或漏锁未开柜门")
for ordinal = 1, DOORS do
    local chest = Dam.DoorChestBase + ordinal
    assert(not wall:IsOpenable(chest), "超时后仍可开启柜门 " .. ordinal)
end
local closed = Game.Wall.New(5, DOORS)
closed:Update(0 / 0); closed:Update(-1); closed:Update(math.huge)
assert(closed.remaining == 108, "非法dt推进了柜墙倒计时")
closed:Update(107.5); closed:Update(0.5)
assert(closed.expired and closed.remaining == 0, "大时间步未正确触发超时")
local steady = Game.Wall.New(5, DOORS)
for _ = 1, 1080 do steady:Update(0.1) end
steady:Update(0.00001)
assert(steady.expired == closed.expired, "不同帧率超时结果不一致")
print("[鹰嘴坝区验证] 整墙共用倒计时、任意帧率归零和超时锁死通过")

local function Widget(id)
    return assert(UI.GetRoot():FindById(id), "缺少控件：" .. id)
end
local function Position(id)
    UI.Layout()
    local r = Widget(id):GetAbsoluteLayoutForHitTest()
    return (r.x + r.w / 2) * UI.GetScale(), (r.y + r.h / 2) * UI.GetScale()
end
local function Click(id, touch, button)
    local x, y = Position(id)
    if touch then UI.HandleTouchBegin(21, x, y, 1); UI.HandleTouchEnd(21, x, y)
    else UI.HandleMouseDown(x, y, button or MOUSEB_LEFT); UI.HandleMouseUp(x, y, button or MOUSEB_LEFT) end
end
local function Key(key, repeatKey)
    local event = VariantMap()
    event["Key"], event["Repeat"] = key, Variant(repeatKey or false)
    HandleKeyDown("KeyDown", event --[[@as KeyDownEventData]])
end

-- 一排 10 个柜门都要闪烁提示，其余四排保持装饰且不受脉动影响。
local function CheckHighlight(enabled)
    for ordinal = 1, DOORS do
        local index = DoorIndex(Dam.DoorChestBase + ordinal)
        local door = Widget("damSafeDoor" .. index)
        local highlight = assert(door:FindById("damSafeDoorHighlight" .. index), "可交互柜门缺少独立提示子控件")
        local opacity = highlight.props.opacity or 1
        assert(opacity >= 0 and opacity <= 1, "柜门提示opacity越界")
        if not enabled then
            assert(not highlight:IsVisible() or opacity == 0, "解码、搜空或切页后柜门仍闪烁")
        else
            assert(highlight:IsVisible(), "未开或有剩余物资时柜门没有提示")
        end
    end
    local changed = false
    local first = Widget("damSafeDoor" .. DoorIndex(Dam.DoorChestBase + 1))
    local highlight = assert(first:FindById("damSafeDoorHighlight" .. DoorIndex(Dam.DoorChestBase + 1)))
    local opacity = highlight.props.opacity or 1
    for _, dt in ipairs({ 0.11, 0.19, 0.23 }) do
        Dam.Update(dt)
        local nextOpacity = highlight.props.opacity or 1
        assert(nextOpacity >= 0 and nextOpacity <= 1, "柜门脉动opacity越界")
        if math.abs(nextOpacity - opacity) > 1e-6 then changed = true end
        opacity = nextOpacity
    end
    if enabled then assert(changed, "柜门提示没有使用dt更新UI opacity") end
    for i = 1, 50 do
        local isTarget = i >= Dam.DoorFirstIndex and i < Dam.DoorFirstIndex + DOORS
        if not isTarget then
            assert(not Widget("damSafeDoor" .. i):FindById("damSafeDoorHighlight" .. i), "装饰柜门也被加上闪烁提示")
        end
        assert((Widget("damSafeDoor" .. i).props.opacity or 1) == 1, "脉动错误地改变整个柜门opacity")
    end
end

V.atFrame(8, function()
    Deployment.Hide()
    assert(Session.Begin("鹰嘴坝区", "普通", 8761))
    Map.Show()
    local definition = assert(Maps.Get("鹰嘴坝区"))
    assert(#definition.safes == 5 and definition.safes[5].chest == BREACH_CHEST and definition.safes[5].doors == DOORS)
    assert(#Widget("actionMapImage"):GetChildren() == 29)
    for i = 1, 4 do
        Map.OpenPoint(i)
        assert(not Dam.IsVisible() and Widget("chestViewport"):IsVisible(), "原四个保险箱被替换成柜墙")
        assert(Widget("chestSlide1").props.backgroundImage == "image/edited_透明背景保险箱无白边_交付版.png")
        assert(not Dam.Show(i), "普通保险箱可绕过点位样式进入柜墙")
        ReturnToActionMap()
    end
    for i, point in ipairs(require("SupplyLootConfig").PointOrder) do
        assert(Session.GetSupplyContainer(point) == i + 4, "新增柜墙改变了物资点编号")
    end
    -- 10 个柜门各自是独立容器，且不挤占原 26 个点位编号。
    for ordinal = 1, DOORS do
        local chest = Dam.DoorChestBase + ordinal
        local info = assert(Session.GetContainerInfo(chest), "柜门缺少独立容器：" .. chest)
        assert(info.locked and info.lockStyle == "wall" and info.name:find(ordinal .. " 号柜", 1, true),
            "柜门容器未标记为柜墙保险箱")
    end
    assert(not Session.GetContainerInfo(Dam.DoorChestBase + DOORS + 1), "柜墙容器编号越界")
    -- 27 之前的最后一个编号仍是普通物资点，没有被柜墙挤占。
    local lastSupply = assert(Session.GetContainerInfo(Dam.DoorChestBase - 1))
    assert(not lastSupply.locked and lastSupply.pointId ~= "safe", "柜墙侵占了物资点编号")
    UI.Layout()
    local map = Widget("actionMapImage"):GetAbsoluteLayout()
    local marker = Widget("highValuePoint5"):GetAbsoluteLayout()
    assert(math.abs(marker.x + marker.w / 2 - map.x - 0.562 * map.w) <= 2 / UI.GetScale()
        and math.abs(marker.y + marker.h / 2 - map.y - 0.170 * map.h) <= 2 / UI.GetScale(), "柜墙未在箭头位置")
    Click("highValuePoint5", true)
    assert(Dam.IsVisible() and not Dam.IsDecoding() and not Map.IsVisible())
    assert(not Widget("chestViewport"):IsVisible(), "联锁行动点位仍显示旧保险箱")
    for i = 1, 50 do
        assert(Widget("damSafeDoor" .. i).props.backgroundImage == "image/dam-safe/drawer.png")
    end
    assert(cache:Exists("image/dam-safe/drawer.png"))
    CheckHighlight(true)
    Click("damSafeDoor1")
    Click("damSafeDoor50", true)
    assert(not Dam.IsDecoding(), "装饰柜门误开终端")
    local firstDoor = DoorIndex(Dam.DoorChestBase + 1)
    Click("damSafeDoor" .. firstDoor, false, MOUSEB_RIGHT)
    assert(not Dam.IsDecoding(), "右键误开终端")
    local x, y = Position("damSafeDoor" .. firstDoor)
    UI.HandleTouchBegin(22, x, y, 1)
    UI.HandleTouchMove(22, x + 70, y, 1); UI.HandleTouchEnd(22, x + 70, y)
    assert(not Dam.IsDecoding(), "滑动误开终端")
    Click("damSafeDoor" .. firstDoor, true)
    assert(Dam.IsDecoding() and Dam.GetState().hits == 0, "真实柜门没有连接终端")
    CheckHighlight(false)
    assert(not OpenInventory(), "解密期间打开背包")
    local state = assert(Dam.GetState())
    state.scanner, state.speed = (state.modules[5] - 0.5) / 10, 0
    Dam.Refresh()
    Key(KEY_SPACE, true)
    assert(state.hits == 0, "重复键提交")
    Click("damSafeUnlock", false, MOUSEB_RIGHT)
    assert(state.hits == 0)
    x, y = Position("damSafeUnlock")
    UI.HandleTouchBegin(23, x, y, 1)
    assert(state.hits == 1 and state.verified[5] and not state.verified[1], "触摸按下没有即时命中任意频带")
    UI.HandleTouchEnd(23, x, y)
    assert(state.hits == 1, "松手重复提交")
    Key(KEY_ESCAPE)
    assert(Dam.IsVisible() and not Dam.IsDecoding())
    CheckHighlight(true)
    Key(KEY_ESCAPE); assert(Map.IsVisible() and not Dam.IsVisible())
    CheckHighlight(false)
    ShowSafePreview(BREACH_CHEST)
    x, y = Position("damSafeDoor" .. firstDoor)
    UI.HandleTouchBegin(24, x, y, 1)
    Key(KEY_B); assert(Loot.IsInventoryVisible())
    Key(KEY_B); assert(Dam.IsVisible() and not Loot.IsVisible())
    UI.HandleTouchEnd(24, x, y)
    assert(not Dam.IsDecoding(), "背包返回后旧按压误开终端")
    -- 另一排柜门连接终端后，第一个柜门的进度必须原样保留。
    local otherDoor = DoorIndex(Dam.DoorChestBase + 5)
    Click("damSafeDoor" .. otherDoor, true)
    assert(Dam.IsDecoding() and Dam.GetState() ~= state and Dam.GetState().hits == 0, "不同柜门共享破解进度")
    Key(KEY_ESCAPE)
    Key(KEY_F)
    assert(Dam.GetState() == state and state.hits == 1 and state.verified[5], "返回丢失同步进度")
    CloseSafe(); ShowSafePreview(2); Key(KEY_F)
    assert(not Dam.IsVisible() and Dam.GetState() == nil and captured and captured.active == 1,
        "原保险箱与联锁行动柜墙没有隔离")
    captured.columns[1].phase = captured.columns[1].target - 1
    captured.cooldown = 0
    SelectPassword()
    assert(captured.active == 2)
    CloseSafe(); ShowSafePreview(BREACH_CHEST); Key(KEY_F)
    assert(Dam.GetState() == state and state.hits == 1 and state.verified[5])
    state.scanner, state.cooldown = 0.88, 0
    Dam.Refresh()
    Dam.UpdateLayout(true)
    UI.Layout()
    local r = Widget("damSafeTerminal"):GetAbsoluteLayout()
    local w, h = UI.GetViewportSize()
    assert(r.w > 300 and r.h > 200 and r.x >= 0 and r.y >= 0 and r.x + r.w <= w + 1 and r.y + r.h <= h + 1,
        "解密面板缩放后越界")
    print("[鹰嘴坝区验证] 50 门柜墙、10 个可开柜门、真实按下输入、防误触、点位隔离和布局通过")
end)

V.atFrame(200, function()
    local wall = assert(Dam.GetWall())
    local firstChest = Dam.DoorChestBase + 1
    local state = assert(wall:GetLocker(firstChest))
    -- 倒计时在终端打开、翻背包、搜刮期间都必须继续走动。
    local before = wall.remaining
    Dam.Update(12.5)
    assert(math.abs(wall.remaining - (before - 12.5)) < 1e-9, "打开终端或搜刮期间倒计时停止")
    assert(not wall.expired, "正常倒计时提前超时")
    ---@type integer[]
    local remainingBands = { 2, 4 }
    for _, band in ipairs(remainingBands) do
        state.cooldown = 0
        state.scanner = (state.modules[band] - 0.5) / 10
        assert(Dam.Select() == "hit")
    end
    assert(state.stage == "opening" and state.hits == 3 and state.verified[5], "第三个不同频带未开箱")
    Dam.Update(0.9)
    assert(state.stage == "success" and Loot.IsLootVisible() and not Dam.IsDecoding(), "解锁未进入搜刮")
    CheckHighlight(false)
    local container = assert(Session.GetLoot(firstChest))
    assert(#container.entries == 2 and Session.HasLootRemaining(firstChest), "柜门初始掉落不是普通模式 2 件")
    local counts = Inventory:GetSnapshot().counts
    Loot.Update(100)
    assert(container.entries[1].found and Session.HasLootRemaining(firstChest), "仅搜索发现就判为搜空")
    assert(Session.GetLoot(firstChest) == container, "解锁刷新了物资")
    Click("lootClose")
    assert(Dam.IsVisible() and not Loot.IsVisible(), "搜刮关闭没有回柜墙")
    -- 已开启柜门停止闪烁；同排其他未开柜门继续提示。
    for ordinal = 1, DOORS do
        local index = DoorIndex(Dam.DoorChestBase + ordinal)
        local highlight = assert(Widget("damSafeDoor" .. index):FindById("damSafeDoorHighlight" .. index))
        if ordinal == 1 then assert(not highlight:IsVisible(), "已开启柜门仍在闪烁")
        else assert(highlight:IsVisible(), "同排未开柜门丢失提示") end
    end
    -- 已解锁柜门不再需要破解：点击它直接回到同一份搜刮页，不刷新奖励。
    Click("damSafeDoor" .. DoorIndex(firstChest), true)
    assert(Loot.IsLootVisible() and Session.GetLoot(firstChest) == container, "重开已解锁柜门再次破解或刷新奖励")
    local entry = container.entries[1]
    assert(Session.TakeLoot(firstChest, entry.token, "backpack"), "柜门首件初始物资不能领取")
    assert(Inventory:GetSnapshot().counts[entry.id] == (counts[entry.id] or 0) + 1)
    assert(not Session.TakeLoot(firstChest, entry.token, "backpack"), "重复领取")
    -- 普通模式出 2 件：第二件要先搜索发现再收取，全部 taken 才判定搜空。
    local secondEntry = container.entries[2]
    Loot.Update(100)
    assert(secondEntry.found and Session.HasLootRemaining(firstChest), "第二件未随搜索发现或提前判定搜空")
    assert(Session.TakeLoot(firstChest, secondEntry.token, "backpack"), "柜门第二件初始物资不能领取")
    assert(Inventory:GetSnapshot().counts[secondEntry.id] == (counts[secondEntry.id] or 0) + 1)
    assert(not Session.HasLootRemaining(firstChest), "全部taken仍提示有物资")
    Click("lootClose")
    assert(Dam.IsVisible() and not Loot.IsVisible())
    -- 初始件数只约束生成；放回旧实例继续使用已有拿放机制并恢复提示。
    local placements = Inventory:GetPlacements("backpack")
    local source = #placements
    assert(placements[source].id == secondEntry.id, "本次收取未追加背包实例")
    assert(Session.PutLoot(firstChest, secondEntry.id, "backpack", source), "初始件数规则错误阻止放回")
    assert(#container.entries == 3 and Session.HasLootRemaining(firstChest), "放回未追加条目或恢复剩余状态")
    Dam.Refresh()
    -- 1 号柜门已解锁，按 F 会优先跳到仍未破解的 2 号柜门；这里显式点回 1 号柜门取回放回的物资。
    Click("damSafeDoor" .. DoorIndex(firstChest), true)
    local returned = container.entries[3]
    assert(Session.TakeLoot(firstChest, returned.token, "backpack"))
    Click("lootClose")
    -- 第二个柜门仍可独立开启，且拿到的是它自己的容器。
    local secondChest = Dam.DoorChestBase + 2
    local secondIndex = DoorIndex(secondChest)
    local secondState = wall:GetLocker(secondChest)
    Click("damSafeDoor" .. secondIndex, true)
    assert(Dam.IsDecoding() and Dam.GetState() == secondState, "第二个柜门没有独立终端")
    for band = 1, 3 do
        secondState.cooldown = 0
        secondState.scanner = (secondState.modules[band] - 0.5) / 10
        assert(Dam.Select() == "hit")
    end
    Dam.Update(0.9)
    assert(Loot.IsLootVisible() and Session.GetLoot(secondChest) ~= container, "第二个柜门复用了第一个柜门物资")
    assert(#assert(Session.GetLoot(secondChest)).entries == 2, "第二个柜门初始掉落不是普通模式 2 件")
    Click("lootClose")
    -- 超时：剩余未开柜门全部锁死，已开启柜门与物资不受影响。
    local leftBefore = wall.remaining
    HandleUpdate("Update", { GetFloat = function() return leftBefore + 1 end } --[[@as UpdateEventData]])
    assert(wall.expired and wall.remaining == 0, "整墙倒计时未归零")
    assert(wall:GetLocker(firstChest).stage == "success" and wall:GetLocker(secondChest).stage == "success",
        "超时改写了已开启柜门")
    -- 未开启柜门：既有锁定视觉，点击和按 F 都不再连上终端。
    local lockedIndex = DoorIndex(Dam.DoorChestBase + 3)
    assert(Widget("damSafeDoorState" .. lockedIndex):IsVisible(), "超时后未开柜门没有锁定视觉")
    assert(Widget("damSafeDoorState" .. lockedIndex):FindById("damSafeDoorStateLabel" .. lockedIndex).props.text == "已锁定",
        "超时柜门未显示锁定文案")
    Click("damSafeDoor" .. lockedIndex, true)
    assert(not Dam.IsDecoding(), "超时后仍能连接未开柜门终端")
    assert(not Dam.OpenDoor(lockedIndex), "超时后仍能直接开启未开柜门")
    assert(wall:GetLocker(Dam.DoorChestBase + 3).stage == "expired", "超时柜门状态被改写")
    -- 整墙超时即结束保管区任务：已开启柜门也不能再进入搜刮。
    assert(Session.HasLootRemaining(secondChest), "第二个柜门物资已提前取空，无法验证超时锁定")
    Click("damSafeDoor" .. secondIndex, true)
    assert(not Loot.IsLootVisible(), "超时后仍能搜刮已开启柜门")
    assert(not Dam.OpenDoor(secondIndex), "超时后仍能打开已开启柜门的搜刮页")
    local openedAtExpire = wall:CountOpened()
    assert(openedAtExpire == 2, "已开启计数错误：" .. openedAtExpire)
    Key(KEY_ESCAPE)
    assert(Map.IsVisible())
    ShowSafePreview(2); Key(KEY_F)
    assert(captured and captured.active == 2 and Widget("decoderOverlay"):IsVisible(), "旧箱破解进度被柜墙覆盖")
    CloseSafe(); ReturnToActionMap()
    Session.Extract()
    -- 新局重置：倒计时、柜门状态和容器全部重新开始。
    assert(Session.Begin("鹰嘴坝区", "普通", 8762))
    ShowSafePreview(BREACH_CHEST)
    for ordinal = 1, DOORS do
        local index = DoorIndex(Dam.DoorChestBase + ordinal)
        assert(not Widget("damSafeDoorState" .. index):IsVisible(), "新局沿用已开/已锁柜视觉")
    end
    CheckHighlight(true)
    local fresh = assert(Dam.GetWall())
    -- 上面的闪烁检查会推进时钟，剩余时间应接近满值而不是沿用上局的已归零。
    assert(fresh.remaining > Game.Wall.DefaultDuration - 2 and not fresh.expired and fresh:CountOpened() == 0,
        "新局沿用上局倒计时或柜门状态")
    Key(KEY_F)
    local freshState = assert(Dam.GetState())
    assert(freshState ~= state and freshState.hits == 0 and freshState.requiredHits == 3, "新局沿用了上局解锁")
    for _, verified in ipairs(freshState.verified) do assert(verified == false, "新局频带已验证") end
    CheckHighlight(false)
    -- 自动超时不再自动解锁：归零后本局无法再开任何柜门。
    HandleUpdate("Update", { GetFloat = function() return 108.9 end } --[[@as UpdateEventData]])
    assert(fresh.expired and not Loot.IsLootVisible() and Dam.IsVisible(), "超时仍自动解锁并进入搜刮")
    assert(not Dam.IsDecoding(), "超时后终端仍然打开")
    Key(KEY_ESCAPE)
    Session.Extract()
    for _, name in ipairs({ "碧流能源站", "苍穹发射场", "鹰嘴坝区", "碧流能源站", "鹰嘴坝区" }) do
        assert(Session.Begin(name, name == "鹰嘴坝区" and "普通" or "机密", 8763))
        Map.Show(); UI.Layout()
        local definition = assert(Maps.Get(name))
        local children = Widget("actionMapImage"):GetChildren()
        assert(#children == 24 + #definition.safes and children[#children].props.id == "dropExitPoint1",
            "切图遗留柜墙点位或改变撤离标记顺序")
        if name ~= "鹰嘴坝区" then
            assert(not UI.GetRoot():FindById("highValuePoint5") and not Session.GetContainerInfo(BREACH_CHEST)
                and not Dam.Show(BREACH_CHEST), "非鹰嘴坝区地图出现联锁行动柜墙")
        end
        for i = 1, #definition.safes do
            Click("highValuePoint" .. i)
            assert(name == "鹰嘴坝区" and i == 5 and Dam.IsVisible()
                or not Dam.IsVisible() and Widget("chestViewport"):IsVisible(), "切图后点位样式错误")
            ReturnToActionMap()
        end
        Session.Extract()
    end
    assert(Session.Begin("鹰嘴坝区", "普通", 8764))
    Map.Show()
    assert(Inventory:Restore(snapshot))
    Inventory.storageEnabled = storage
    Lock.New = originalNew
    print("[鹰嘴坝区验证] 多柜门独立破解、整墙共用倒计时、超时锁死、防重领取、跨地图点位清理和新局重置通过")
end)

V.atFrame(240, function()
    CloseSafe()
    ShowSafePreview(4)
end)
V.atFrame(270, function()
    ReturnToActionMap()
    Map.ResetView()
end)
V.atFrame(290, function()
    CloseSafe()
    ShowSafePreview(BREACH_CHEST)
    if preview ~= "" then
        -- 只冻结验证截图：上一段测试已开箱/超时，先重置整墙状态再取确定相位。
        Dam.CloseDecoder()
        local wall = assert(Dam.GetWall())
        wall.expired, wall.remaining = false, Game.Wall.DefaultDuration
        for ordinal = 1, DOORS do
            local locker = wall:GetLocker(Dam.DoorChestBase + ordinal)
            locker.stage, locker.verified = "cracking", { false, false, false, false, false }
            locker.hits, locker.cooldown = 0, 0
        end
        Dam.Refresh()
        Dam.UpdateHighlight(0)
        if preview == "dim" then Dam.UpdateHighlight(0.6)
        elseif preview == "decoder" then
            Key(KEY_F)
            local state = assert(Dam.GetState())
            state.speed = 0
        end
        local opacity = Widget("damSafeDoorHighlight" .. Dam.DoorFirstIndex).props.opacity or 1
        assert(preview == "decoder" and opacity == 0 or preview == "bright" and opacity > 0.99
            or preview == "dim" and opacity < 0.16, "柜墙截图亮暗相位未固定")
        Dam.Update = function()
            Dam.UpdateLayout(false)
            Dam.Refresh()
        end
    end
end)
V.atFrame(310, function()
    -- 截图模式保持确定相位直到进程退出；无截图的回归立即恢复生产更新。
    if preview == "" then Dam.Update = originalDamUpdate end
    V.finish()
end)
