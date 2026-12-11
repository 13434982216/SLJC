-- 通过 ResourcePreloaderValidation 的 SpaceMapValidation 套件验收航天入口与鹰嘴坝区回归。
local UI = require("urhox-libs/UI")
local Map = require("ActionMapUI")
local Maps = require("ActionMapConfig")
local Deployment = require("DeploymentUI")
local Inventory = require("TradeInventory")
local Session = require("ActionSession")
local Supply = require("SupplyLootConfig")
local Roll = require("LootRoll")
local Loot = require("LootUI")
local Computer = require("ComputerUI")
local Results = require("ExtractionUI")
local Lock = require("LockGame")
---@type {atFrame: fun(frame: integer, callback: function), finish: fun()}
local V = _G["V"]
local saved = Inventory:GetSnapshot()
local storage = Inventory.storageEnabled
Inventory.storageEnabled = false
local fixture = Inventory.New(286500):GetSnapshot()
fixture.counts.rig_light, fixture.counts.pack_field = 1, 1
fixture.equipped.rig, fixture.equipped.backpack = "rig_light", "pack_field"
assert(Inventory:Restore(fixture))
Deployment.UseInventoryBalance()
local firstContainer = {}
local firstToken = ""
local originalLockNew = Lock.New
---@type LockSession?
local captured = nil
---@type LockSession[]
local safeSessions = {}
Lock.New = function()
    captured = originalLockNew()
    return captured
end

local function Widget(id)
    return assert(assert(UI.GetRoot()):FindById(id), "[航天验证] 缺少控件：" .. id)
end

local function Click(id)
    UI.Layout()
    local r = Widget(id):GetAbsoluteLayoutForHitTest()
    local scale = UI.GetScale()
    local x, y = (r.x + r.w / 2) * scale, (r.y + r.h / 2) * scale
    UI.HandleMouseDown(x, y, MOUSEB_LEFT)
    UI.HandleMouseUp(x, y, MOUSEB_LEFT)
end

local function Key(key)
    local data = VariantMap()
    data["Key"], data["Repeat"] = key, Variant(false)
    HandleKeyDown("KeyDown", data --[[@as KeyDownEventData]])
end

local function CheckMap(name)
    UI.Layout()
    local definition = assert(Maps.Get(name))
    local r = Widget("actionMapImage"):GetAbsoluteLayout()
    assert(Map.IsVisible() and Widget("actionMapImage").props.backgroundImage == definition.image,
        "[航天验证] 底图与本局地图不一致")
    local tolerance = 2 / UI.GetScale()
    assert(math.abs(r.w / r.h - definition.width / definition.height) < 0.015,
        "[航天验证] 航天非宽屏底图被拉伸")
    assert(#Map.SupplyPoints == 22
        -- 子节点 = 22 个补给点 + 各保险箱点 + 固定撤离 + 空投撤离 + 房卡房间入口（无房间时隐藏但仍存在）。
        and #Widget("actionMapImage"):GetChildren() == 25 + #definition.safes,
        "[航天验证] 物资、保险箱或撤离标记数量不完整")
    for index, point in ipairs(definition.supplies) do
        assert(point.id == Supply.PointOrder[index], "[航天验证] 容器顺序不一致")
        local marker = Widget("supplyPoint_" .. point.id):GetAbsoluteLayout()
        assert(math.abs(marker.x + marker.w / 2 - r.x - point.x * r.w) <= tolerance
            and math.abs(marker.y + marker.h / 2 - r.y - point.y * r.h) <= tolerance,
            "[航天验证] 物资未随地图缩放：" .. point.id)
    end
    for index, point in ipairs(definition.safes) do
        -- 柜墙点位自身就是 1 号柜门，名称会带序号后缀；普通保险箱保持裸名称。
        local expected = point.doors and (point.name .. " · 1 号柜") or point.name
        assert(Session.GetContainerInfo(point.chest).name == expected, "[航天验证] 保险箱残留其他地图名称")
        local marker = Widget("highValuePoint" .. index):GetAbsoluteLayout()
        assert(math.abs(marker.x + marker.w / 2 - r.x - point.x * r.w) <= tolerance
            and math.abs(marker.y + marker.h / 2 - r.y - point.y * r.h) <= tolerance,
            "[航天验证] 保险箱未随地图缩放")
    end
    local exit = Widget("fixedExitPoint1"):GetAbsoluteLayout()
    assert(math.abs(exit.x + exit.w / 2 - r.x - definition.exit.x * r.w) <= tolerance
        and math.abs(exit.y + exit.h / 2 - r.y - definition.exit.y * r.h) <= tolerance,
        "[航天验证] 撤离点仍位于鹰嘴坝区坐标")
    -- 房卡房间入口：有房间的地图必须显示红色房间标记，并跟随底图缩放。
    if definition.room then
        local room = Widget("roomPoint"):GetAbsoluteLayout()
        assert(Widget("roomPoint"):IsVisible()
            and math.abs(room.x + room.w / 2 - r.x - definition.room.x * r.w) <= tolerance
            and math.abs(room.y + room.h / 2 - r.y - definition.room.y * r.h) <= tolerance,
            "[航天验证] 房卡房间入口未随地图缩放：" .. definition.name)
    end
end

V.atFrame(15, function()
    assert(Map.SupportsMap("space") and Map.SupportsMap("苍穹发射场") and Map.SupportsMap("鹰嘴坝区")
        and Map.SupportsMap("碧流能源站") and Map.SupportsMap("nuclear"), "[航天验证] 地图能力判断错误")
    assert(cache:Exists("image/space_map_clean.png"), "[航天验证] 航天底图不在本地资源中")
    Deployment.SelectMap(3)
    Deployment.SelectMode(1)
    Click("deployButton")
    assert(Session.GetContext().map == "苍穹发射场" and Session.GetContext().mode == "机密",
        "[航天验证] 航天机密没有进入真实行动")
    CheckMap("苍穹发射场")
    for _, point in ipairs(Map.SupplyPoints) do
        local chest = assert(Session.GetSupplyContainer(point.id))
        Click("supplyPoint_" .. point.id)
        if point.id == "computer" then
            assert(Computer.IsVisible() and not Loot.IsVisible(), "[航天验证] 电脑未先解密")
            local decode = assert(Session.GetComputerDecode(chest))
            for _, digit in ipairs(decode.digits) do Computer.Input(digit) end
            Computer.Update(0.7)
        end
        assert(point.id == "computer" and Computer.IsRewardsVisible() and not Loot.IsVisible()
            or point.id ~= "computer" and Loot.IsLootVisible() and Widget("lootChestTitle").props.text == point.name,
            "[航天验证] 航天点位无法打开对应界面或点击错位：" .. point.id)
        local container = assert(Session.GetLoot(chest))
        if point.id == "server" then
            firstContainer = container
            if container.entries[1] then firstToken = container.entries[1].token end
        end
        Loot.Update(100)
        Key(KEY_ESCAPE)
        assert(Map.IsVisible() and Session.GetLoot(chest) == container, "[航天验证] 返回后刷新物资")
    end
    print("[航天验证] 机密入口、独立底图、22类实际点击搜刮、电脑解密和容器缓存通过")
end)

V.atFrame(35, function()
    for index = 1, 4 do
        Click("highValuePoint" .. index)
        assert(Widget("chestViewport"):IsVisible() and not Map.IsVisible()
            and not Widget("decoderOverlay"):IsVisible(), "[航天验证] 保险箱没有先显示箱体")
        OpenSafe()
        local lock = assert(captured)
        assert(Lock.RequiredHits == 4 and #lock.columns == Lock.RequiredHits, "[航天验证] 保险箱未生成四列密码")
        safeSessions[index] = lock
        for _, column in ipairs(lock.columns) do
            column.speed = 0
            column.phase = column.target - 1
            lock.cooldown = 0
            SelectPassword()
        end
        assert(lock.stage == "opening", "[航天验证] 实际密码选择未通过")
        lock:Update(1)
        UpdateDecoder()
        assert(Loot.IsLootVisible() and Widget("lootChestTitle").props.text == Session.GetContainerInfo(index).name,
            "[航天验证] 破解成功没有进入对应保险箱搜刮")
        local container = assert(Session.GetLoot(index))
        Key(KEY_ESCAPE)
        Click("backToActionMap")
        Click("highValuePoint" .. index)
        OpenSafe()
        assert(captured == lock and Loot.IsLootVisible() and Session.GetLoot(index) == container,
            "[航天验证] 重开已破解保险箱丢失会话或刷新物资")
        Key(KEY_ESCAPE)
        Click("backToActionMap")
    end
    UI.Layout()
    local server = Widget("supplyPoint_server"):GetAbsoluteLayout()
    Map.SetZoom(2, server.x + server.w / 2, server.y + server.h / 2)
    CheckMap("苍穹发射场")
    Click("supplyPoint_server")
    assert(Loot.IsLootVisible(), "[航天验证] 二倍缩放后的点位无法点击")
    Key(KEY_ESCAPE)
    assert(Map.GetView().zoom == 2, "[航天验证] 搜刮返回丢失视图")
    Map.ResetView()
    Key(KEY_ESCAPE)
    Deployment.SelectMap(1)
    Click("deployButton")
    assert(Session.GetContext().map == "苍穹发射场" and Map.GetView().zoom == 1,
        "[航天验证] 选择其他地图覆盖了尚未撤离的航天局")
    CheckMap("苍穹发射场")
    assert(Session.GetLoot(assert(Session.GetSupplyContainer("server"))) == firstContainer,
        "[航天验证] 返回部署后容器状态丢失")
    Click("fixedExitPoint1")
    assert(Results.IsVisible() and Session.GetReport().map == "苍穹发射场" and not Session.IsActive(),
        "[航天验证] 航天撤离未结束本局")
    Key(KEY_ESCAPE)
    Deployment.SelectMap(3)
    Deployment.SelectMode(2)
    Click("deployButton")
    assert(Session.GetContext().mode == "绝密", "[航天验证] 绝密未传入本局上下文")
    CheckMap("苍穹发射场")
    Click("highValuePoint1")
    OpenSafe()
    assert(captured ~= safeSessions[1] and captured.stage == "cracking" and captured.active == 1,
        "[航天验证] 航天新局继承上局破解进度")
    CloseSafe()
    Click("backToActionMap")
    local chest = assert(Session.GetSupplyContainer("server"))
    assert(Session.GetLoot(chest) ~= firstContainer and (firstToken == "" or not Session.GetEntry(chest, firstToken)),
        "[航天验证] 航天新局继承旧物资或旧 token")
    Click("supplyPoint_aviation_storage")
    assert(Loot.IsLootVisible(), "[航天验证] 航天绝密物资未配置掉落")
    Key(KEY_ESCAPE)
    print("[航天验证] 四个保险箱、原破解、缩放命中、继续本局、撤离、新局和绝密搜刮通过")
end)

V.atFrame(55, function()
    for _, point in ipairs(Map.SupplyPoints) do
        local confidential = assert(Supply.GetProfile("苍穹发射场", "机密", point.id))
        local topSecret = assert(Supply.GetProfile("space", "topSecret", point.id))
        local sum = 0
        for _, value in pairs(topSecret.weights) do assert(value >= 0); sum = sum + value end
        assert(sum == 100 and topSecret.rollsMin == confidential.rollsMin + 1
            and topSecret.rollsMax == confidential.rollsMax + 1, "[航天验证] 绝密配置不完整")
        assert(not Supply.GetProfile("space", "normal", point.id), "[航天验证] 意外开放航天普通模式")
        for _, mode in ipairs({ "confidential", "topSecret" }) do
            local profile = assert(Supply.GetProfile("space", mode, point.id))
            local draws = 0
            local item = assert(Roll.RollProfile(profile, function()
                draws = draws + 1
                return draws == 1 and profile.weights.empty / 100 + 0.00001 or 0
            end), "[航天验证] 确定性非空签未生成实物")
            assert((profile.itemWeights[item.id] or 0) > 0 and draws == 2,
                "[航天验证] 品质/单件真实抽取未使用白名单")
            local container = assert(Roll.Generate(5, 8, mode, 73129, "space", point.id))
            for _, entry in ipairs(container.entries) do
                assert((profile.itemWeights[entry.id] or 0) > 0, "[航天验证] 掉落绕过点位白名单")
            end
        end
        local weightId, weight = next(confidential.itemWeights)
        assert(weightId and weight)
        confidential.itemWeights[weightId] = 999
        assert(Supply.GetProfile("space", "confidential", point.id).itemWeights[weightId] == weight,
            "[航天验证] 单件白名单副本污染内部配置")
        local previous = Supply.GetProfile("dam", "confidential", point.id).weights.empty
        confidential.weights.empty, topSecret.weights.empty = 999, 999
        assert(Supply.GetProfile("dam", "confidential", point.id).weights.empty == previous
            and Supply.GetProfile("space", "confidential", point.id).weights.empty ~= 999,
            "[航天验证] 航天/鹰嘴坝区可变配置相互污染")
    end
    Click("fixedExitPoint1")
    Key(KEY_ESCAPE)
    Deployment.SelectMap(1)
    Deployment.SelectMode(1)
    Click("deployButton")
    CheckMap("鹰嘴坝区")
    Click("supplyPoint_medical_bag")
    assert(Loot.IsLootVisible(), "[航天验证] 鹰嘴坝区切回后原搜刮失效")
    Key(KEY_ESCAPE)
    Click("fixedExitPoint1")
    Key(KEY_ESCAPE)
    assert(Inventory:GetBalance() == 286500 - 50000 - 150000, "[航天验证] 入场费用未按航天机密/绝密扣除")
    Lock.New = originalLockNew
    assert(Inventory:Restore(saved))
    Inventory.storageEnabled = storage
    Deployment.UseInventoryBalance()
    Deployment.SelectMap(3)
    Deployment.SelectMode(1)
    Click("deployButton")
    -- 截图阶段不收取实物；恢复真实库存后只显示航天底图。
    if not Map.IsVisible() then
        assert(Session.Begin("苍穹发射场", "机密", 73129))
        Deployment.Hide()
        Map.Show()
    end
    print("[航天验证] 两模式掉落白名单、配置隔离、鹰嘴坝区回切和库存恢复通过")
    V.finish()
end)
