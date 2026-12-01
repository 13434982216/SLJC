-- 基于 SpaceMapValidation 的真实 UI 测试脚手架，验收碧流能源站接入并回归鹰嘴坝区/航天。
-- 通过 ResourcePreloaderValidation 的 NuclearMapValidation 套件运行；分别以 1280×720、800×450 启动。
-- 测试全程关闭存储写入，保存前后快照；正常完成及断言失败都恢复真实库存，不删除任何存档。
local UI = require("urhox-libs/UI")
local ImageCache = require("urhox-libs/UI/Core/ImageCache")
local Map = require("ActionMapUI")
local Maps = require("ActionMapConfig")
local Deployment = require("DeploymentUI")
local DeploymentData = require("DeploymentConfig")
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
local savedSlot, savedGeneration = Inventory.activeSlot, Inventory.generation
local savedRevision, savedTrade = Inventory.revision, Inventory.lastTrade
local savedBlocked = Inventory.storageBlocked
local originalLockNew = Lock.New
local restored = false
---@type LootContainer?
local firstContainer = nil
local firstToken = ""
local firstRound = 0
---@type MorseSession?
local firstComputer = nil
---@type LockSession?
local captured = nil
---@type LockSession[]
local safeSessions = {}
---@type table<number, LootContainer>
local safeContainers = {}

-- 不依赖 JSON 键顺序，完整比较余额、数量、装备与各容器摆放元数据。
local function SameSnapshot(before, after)
    if type(before) ~= type(after) then return false end
    if type(before) ~= "table" then return before == after end
    for key, value in pairs(before) do
        if not SameSnapshot(value, after[key]) then return false end
    end
    for key in pairs(after) do
        if before[key] == nil then return false end
    end
    return true
end

local function RestoreOriginal()
    if restored then return end
    Lock.New = originalLockNew
    -- 即便断言失败，也不借恢复账户写入真实存档。
    Inventory.storageEnabled = false
    local ok = Inventory:Restore(saved)
    Inventory.storageEnabled = storage
    Inventory.activeSlot, Inventory.generation = savedSlot, savedGeneration
    Inventory.revision, Inventory.lastTrade = savedRevision, savedTrade
    Inventory.storageBlocked = savedBlocked
    Deployment.UseInventoryBalance()
    assert(ok and SameSnapshot(saved, Inventory:GetSnapshot()), "[核电验证] 最终库存快照未完整恢复")
    assert(Inventory.storageEnabled == storage and Inventory.activeSlot == savedSlot
        and Inventory.generation == savedGeneration and Inventory.storageBlocked == savedBlocked,
        "[核电验证] 存储开关或存档元数据未恢复")
    restored = true
    print("[核电验证] 已恢复测试前库存快照与存储开关，未写入或删除真实存档")
end

local function AtFrame(frame, callback)
    V.atFrame(frame, function()
        local ok, message = pcall(callback)
        if not ok then
            local recovered, recoveryMessage = pcall(RestoreOriginal)
            assert(recovered, "[核电验证] 验证失败且恢复失败：" .. tostring(message) .. " / " .. tostring(recoveryMessage))
            error(message)
        end
    end)
end

local function Widget(id)
    return assert(assert(UI.GetRoot()):FindById(id), "[核电验证] 缺少控件：" .. id)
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

local function Intersects(a, b)
    return a.x < b.x + b.w and a.x + a.w > b.x
        and a.y < b.y + b.h and a.y + a.h > b.y
end

local function CheckExitAccess()
    UI.Layout()
    local exitWidget = Widget("fixedExitPoint1")
    local exit = exitWidget:GetAbsoluteLayoutForHitTest()
    local controls = Widget("actionMapControls"):GetAbsoluteLayoutForHitTest()
    local w, h = UI.GetViewportSize()
    local tolerance = 2 / UI.GetScale()
    assert(exit.x >= -tolerance and exit.y >= -tolerance
        and exit.x + exit.w <= w + tolerance and exit.y + exit.h <= h + tolerance,
        "[核电验证] 撤离点击区域超出当前视口")
    assert(not Intersects(exit, controls), "[核电验证] 撤离点被左下缩放/复位 HUD 遮挡")
    for _, id in ipairs({ "actionMapContext", "actionInventoryButton" }) do
        assert(not Intersects(exit, Widget(id):GetAbsoluteLayoutForHitTest()),
            "[核电验证] 撤离点与其他 HUD 重叠：" .. id)
    end
    local hit = UI.FindWidgetAt(exit.x + exit.w / 2, exit.y + exit.h / 2)
    while hit and hit ~= exitWidget do hit = hit.parent end
    assert(hit == exitWidget, "[核电验证] 撤离点中心被其他控件截获，无法真实点击")
    print(string.format("[核电验证] 当前逻辑视口 %.0f×%.0f：撤离点与 HUD 不相交，中心命中真实撤离控件", w, h))
end

local function CheckMap(name)
    UI.Layout()
    local definition = assert(Maps.Get(name))
    local mapWidget = Widget("actionMapImage")
    local r = mapWidget:GetAbsoluteLayout()
    assert(Map.IsVisible() and mapWidget.props.backgroundImage == definition.image,
        "[核电验证] 底图与本局地图不一致")
    if name == "碧流能源站" or name == "nuclear" then
        assert(definition.id == "nuclear" and definition.image == "image/nuclear_map_clean.png"
            and definition.width == 1920 and definition.height == 1080,
            "[核电验证] 碧流能源站没有使用 1920×1080 独立干净底图")
    end
    local tolerance = 2 / UI.GetScale()
    assert(r.h > 0 and math.abs(r.w / r.h - definition.width / definition.height) < 0.015,
        "[核电验证] 底图原始宽高比被拉伸")
    local children = mapWidget:GetChildren()
    local safeCount = definition.id == "dam" and 5 or 4
    assert(#definition.supplies == 22 and #Map.SupplyPoints == 22 and #definition.safes == safeCount
        and #children == 24 + safeCount,
        "[核电验证] 物资、保险箱或撤离标记数量不完整")
    local seen = {}
    for index, point in ipairs(definition.supplies) do
        assert(point.id == Supply.PointOrder[index] and Map.SupplyPoints[index].id == point.id
            and not seen[point.id], "[核电验证] 物资类型重复或容器顺序不一致")
        seen[point.id] = true
        local chest = assert(Session.GetSupplyContainer(point.id))
        local info = assert(Session.GetContainerInfo(chest))
        assert(chest == index + 4 and info.pointId == point.id and info.name == point.name and not info.locked,
            "[核电验证] 22 类物资容器编号/名称/锁定属性发生错位：" .. point.id)
        assert(children[index].props.id == "supplyPoint_" .. point.id,
            "[核电验证] 地图物资子控件顺序改变：" .. point.id)
        assert(point.x > 0 and point.x < 1 and point.y > 0 and point.y < 1,
            "[核电验证] 物资归一化坐标超界：" .. point.id)
        local marker = Widget("supplyPoint_" .. point.id):GetAbsoluteLayout()
        assert(math.abs(marker.x + marker.w / 2 - r.x - point.x * r.w) <= tolerance
            and math.abs(marker.y + marker.h / 2 - r.y - point.y * r.h) <= tolerance,
            "[核电验证] 物资未随底图缩放/平移：" .. point.id)
    end
    for index, point in ipairs(definition.safes) do
        local info = assert(Session.GetContainerInfo(point.chest))
        -- 柜墙点位自身就是 1 号柜门，名称会带序号后缀；普通保险箱保持裸名称。
        local expected = point.doors and (point.name .. " · 1 号柜") or point.name
        assert(info.id == point.chest and info.name == expected and info.locked,
            "[核电验证] 保险箱编号错误或残留其他地图名称")
        assert(children[22 + index].props.id == "highValuePoint" .. index,
            "[核电验证] 保险箱子控件顺序改变")
        local marker = Widget("highValuePoint" .. index):GetAbsoluteLayout()
        assert(math.abs(marker.x + marker.w / 2 - r.x - point.x * r.w) <= tolerance
            and math.abs(marker.y + marker.h / 2 - r.y - point.y * r.h) <= tolerance,
            "[核电验证] 保险箱未随底图缩放/平移")
    end
    assert(children[#children].props.id == "dropExitPoint1", "[核电验证] 丢包撤离标记不在最后一个子控件")
    local exit = Widget("fixedExitPoint1"):GetAbsoluteLayout()
    assert(math.abs(exit.x + exit.w / 2 - r.x - definition.exit.x * r.w) <= tolerance
        and math.abs(exit.y + exit.h / 2 - r.y - definition.exit.y * r.h) <= tolerance,
        "[核电验证] 撤离点残留其他地图坐标")
    local dropExit = Widget("dropExitPoint1"):GetAbsoluteLayout()
    assert(math.abs(dropExit.x + dropExit.w / 2 - r.x - definition.dropExit.x * r.w) <= tolerance
        and math.abs(dropExit.y + dropExit.h / 2 - r.y - definition.dropExit.y * r.h) <= tolerance,
        "[核电验证] 丢包撤离点坐标错误")
end

local function ExitRound(name)
    CheckExitAccess()
    local before = Inventory:GetSnapshot()
    Click("fixedExitPoint1")
    local report = assert(Session.GetReport())
    assert(Results.IsVisible() and report.map == name and not Session.IsActive()
        and report.cash == 0 and report.total == 0,
        "[核电验证] 真实撤离没有结束对应本局或无收取也发放收益")
    assert(SameSnapshot(before, Inventory:GetSnapshot()), "[核电验证] 撤离改变库存或发放重复收益")
    Key(KEY_ESCAPE)
    assert(Deployment.IsVisible(), "[核电验证] 撤离结果退出后没有返回部署")
end

AtFrame(15, function()
    Inventory.storageEnabled = false
    local fixture = Inventory.New(286500):GetSnapshot()
    fixture.counts.rig_light, fixture.counts.pack_field = 1, 1
    fixture.equipped.rig, fixture.equipped.backpack = "rig_light", "pack_field"
    assert(Inventory:Restore(fixture), "[核电验证] 测试装备快照无法恢复")
    Deployment.UseInventoryBalance()
    Lock.New = function()
        captured = originalLockNew()
        return captured
    end
    assert(Map.SupportsMap("nuclear") and Map.SupportsMap("碧流能源站")
        and Map.SupportsMap("space") and Map.SupportsMap("苍穹发射场")
        and Map.SupportsMap("dam") and Map.SupportsMap("鹰嘴坝区")
        and not Map.SupportsMap("valley") and not Map.SupportsMap("青溪峡谷"),
        "[核电验证] 已开放地图中文/英文能力判断错误")
    assert(cache:Exists("image/nuclear_map_clean.png"), "[核电验证] 核电底图不在本地资源中")
    local imageWidth, imageHeight = ImageCache.GetSize("image/nuclear_map_clean.png")
    assert(ImageCache.IsLoaded("image/nuclear_map_clean.png") and imageWidth == 1920 and imageHeight == 1080,
        "[核电验证] 预热核电底图未加载或实际像素不是 1920×1080")
    local nuclear = DeploymentData.Maps[2]
    assert(nuclear.id == "nuclear" and #nuclear.modes == 2
        and nuclear.modes[1] == "confidential" and nuclear.modes[2] == "topSecret"
        and nuclear.fees[1] == 35000 and nuclear.fees[2] == 90000,
        "[核电验证] 核电入口、两个模式或原有展示费用改变")
    Deployment.SelectMap(2)
    Deployment.SelectMode(1)
    assert(Widget("modeName1").props.text == "机密" and Widget("modeName2").props.text == "绝密",
        "[核电验证] 核电部署意外开放普通模式")
    local before = Inventory:GetSnapshot()
    Click("deployButton")
    assert(Session.GetContext().map == "碧流能源站" and Session.GetContext().mode == "机密",
        "[核电验证] 核电机密没有通过真实部署按钮进入行动")
    local afterDeploy = Inventory:GetSnapshot()
    assert(afterDeploy.balance == before.balance - nuclear.fees[1],
        "[核电验证] 核电机密入场费用未按配置扣除")
    assert(SameSnapshot(before.counts, afterDeploy.counts)
        and SameSnapshot(before.carry, afterDeploy.carry)
        and SameSnapshot(before.equipped, afterDeploy.equipped),
        "[核电验证] 入场扣费以外改变了库存")
    firstRound = Session.GetContext().round
    CheckMap("碧流能源站")
    CheckExitAccess()
    for _, point in ipairs(Map.SupplyPoints) do
        local chest = assert(Session.GetSupplyContainer(point.id))
        Click("supplyPoint_" .. point.id)
        if point.id == "computer" then
            assert(Computer.IsVisible() and not Loot.IsVisible() and not Session.CanSearch(chest),
                "[核电验证] 电脑未先经过摩斯解密访问门槛")
            local decode = assert(Session.GetComputerDecode(chest))
            firstComputer = decode
            for _, digit in ipairs(decode.digits) do Click("computerKey_" .. digit) end
            Computer.Update(0.7)
            assert(decode.stage == "success" and Session.CanSearch(chest) and Computer.IsRewardsVisible(),
                "[核电验证] 真实摩斯键盘输入未解锁电脑")
        end
        assert(point.id == "computer" and Computer.IsRewardsVisible() and not Loot.IsVisible()
            or point.id ~= "computer" and Loot.IsLootVisible() and Widget("lootChestTitle").props.text == point.name,
            "[核电验证] 核电点位无法打开对应界面或真实点击错位：" .. point.id)
        local container = assert(Session.GetLoot(chest))
        if point.id == "server" then
            firstContainer = container
            if container.entries[1] then firstToken = container.entries[1].token end
        end
        Loot.Update(100)
        Key(KEY_ESCAPE)
        assert(Map.IsVisible() and Session.GetLoot(chest) == container, "[核电验证] 搜刮返回刷新了本局物资")
        if point.id == "computer" then
            Click("supplyPoint_computer")
            assert(Computer.IsRewardsVisible() and not Loot.IsVisible() and Session.GetComputerDecode(chest) == firstComputer,
                "[核电验证] 已解密电脑重开丢失摩斯会话或重复解密")
            Key(KEY_ESCAPE)
        end
    end
    print("[核电验证] 机密入口、22 点坐标/容器顺序/真实点击、摩斯键盘解密和物资缓存通过")
end)

AtFrame(35, function()
    for index = 1, 4 do
        Click("highValuePoint" .. index)
        assert(Widget("chestViewport"):IsVisible() and not Map.IsVisible()
            and not Widget("decoderOverlay"):IsVisible(), "[核电验证] 保险箱没有先显示原箱体")
        Click("chestSlide1")
        local lock = assert(captured)
        assert(Widget("decoderOverlay"):IsVisible() and lock.stage == "cracking"
            and Lock.RequiredHits == 4 and #lock.columns == Lock.RequiredHits,
            "[核电验证] 点击箱体未进入四列滚动破解")
        safeSessions[index] = lock
        local first = lock.columns[1]
        first.speed, first.phase, lock.cooldown = 0, first.target - 1, 0
        SelectPassword()
        assert(lock.active == 2 and first.locked, "[核电验证] 原密码选择没有锁定当前列")
        CloseSafe()
        Click("backToActionMap")
        Click("highValuePoint" .. index)
        OpenSafe()
        assert(captured == lock and lock.active == 2 and lock.columns[1].locked,
            "[核电验证] 重开未完成保险箱丢失破解缓存")
        for columnIndex = 2, #lock.columns do
            local column = lock.columns[columnIndex]
            column.speed, column.phase, lock.cooldown = 0, column.target - 1, 0
            SelectPassword()
        end
        assert(lock.stage == "opening", "[核电验证] 实际四列密码选择未通过")
        lock:Update(1)
        UpdateDecoder()
        assert(Loot.IsLootVisible() and Widget("lootChestTitle").props.text == Session.GetContainerInfo(index).name,
            "[核电验证] 破解成功没有进入对应保险箱搜刮")
        local container = assert(Session.GetLoot(index))
        safeContainers[index] = container
        Key(KEY_ESCAPE)
        Click("backToActionMap")
        Click("highValuePoint" .. index)
        OpenSafe()
        assert(captured == lock and Loot.IsLootVisible() and Session.GetLoot(index) == container,
            "[核电验证] 重开已破解保险箱丢失会话或刷新物资")
        Key(KEY_ESCAPE)
        Click("backToActionMap")
    end
    UI.Layout()
    local server = Widget("supplyPoint_server"):GetAbsoluteLayout()
    assert(Map.SetZoom(2, server.x + server.w / 2, server.y + server.h / 2),
        "[核电验证] 二倍锚点缩放 API 无效")
    CheckMap("碧流能源站")
    -- 使用既有平移 API，不绕过点位的真实点击；每次移动后仍逐点校验归一化坐标。
    local beforePan = Map.GetView()
    Map.PanBy(24, 16)
    local afterPan = Map.GetView()
    assert(afterPan.zoom == 2 and (math.abs(afterPan.panX - beforePan.panX) > 1
        or math.abs(afterPan.panY - beforePan.panY) > 1), "[核电验证] 缩放后的地图平移无效")
    CheckMap("碧流能源站")
    Click("supplyPoint_server")
    assert(Loot.IsLootVisible() and Widget("lootChestTitle").props.text == "服务器",
        "[核电验证] 二倍缩放/平移后的点位无法真实点击")
    Key(KEY_ESCAPE)
    assert(SameSnapshot(afterPan, Map.GetView()), "[核电验证] 搜刮返回丢失缩放/平移视图")
    Key(KEY_ESCAPE)
    Deployment.SelectMap(1)
    Click("deployButton")
    assert(Session.GetContext().map == "碧流能源站" and Session.GetContext().round == firstRound
        and SameSnapshot(afterPan, Map.GetView()), "[核电验证] 继续本局被鹰嘴坝区选择覆盖或视图重置")
    CheckMap("碧流能源站")
    assert(Session.GetLoot(assert(Session.GetSupplyContainer("server"))) == firstContainer
        and Session.GetComputerDecode(assert(Session.GetSupplyContainer("computer"))) == firstComputer,
        "[核电验证] 返回部署后物资/摩斯会话丢失")
    Map.ResetView()
    ExitRound("碧流能源站")
    Deployment.SelectMap(2)
    Deployment.SelectMode(2)
    local before = Inventory:GetSnapshot()
    Click("deployButton")
    assert(Session.GetContext().map == "碧流能源站" and Session.GetContext().mode == "绝密"
        and Session.GetContext().round > firstRound and Map.GetView().zoom == 1,
        "[核电验证] 核电绝密新局没有重置局号/视图")
    local afterDeploy = Inventory:GetSnapshot()
    assert(afterDeploy.balance == before.balance - DeploymentData.Maps[2].fees[2],
        "[核电验证] 核电绝密入场费用未按配置扣除")
    assert(SameSnapshot(before.counts, afterDeploy.counts)
        and SameSnapshot(before.carry, afterDeploy.carry)
        and SameSnapshot(before.equipped, afterDeploy.equipped),
        "[核电验证] 入场扣费以外改变了库存")
    CheckMap("碧流能源站")
    for index = 1, 4 do
        Click("highValuePoint" .. index)
        OpenSafe()
        local lock = assert(captured)
        assert(lock ~= safeSessions[index] and lock.stage == "cracking" and lock.active == 1
            and lock.mistakes == 0 and not lock.collected,
            "[核电验证] 新局继承上局保险箱破解进度")
        for _, column in ipairs(lock.columns) do assert(not column.locked, "[核电验证] 新局继承锁定密码列") end
        assert(Session.GetLoot(index) ~= safeContainers[index], "[核电验证] 新局保险箱继承上局物资对象")
        CloseSafe()
        Click("backToActionMap")
    end
    local chest = assert(Session.GetSupplyContainer("server"))
    assert(Session.GetLoot(chest) ~= firstContainer and (firstToken == "" or not Session.GetEntry(chest, firstToken)),
        "[核电验证] 核电新局继承旧服务器物资或旧 token")
    local computer = assert(Session.GetSupplyContainer("computer"))
    local decode = assert(Session.GetComputerDecode(computer))
    assert(decode ~= firstComputer and decode.stage == "cracking" and decode.active == 1 and not Session.CanSearch(computer),
        "[核电验证] 核电新局继承电脑访问授权")
    Click("supplyPoint_aviation_storage")
    assert(Loot.IsLootVisible(), "[核电验证] 核电绝密点位未配置真实掉落")
    Key(KEY_ESCAPE)
    print("[核电验证] 四保险箱原滚动破解/未完成及已完成缓存、缩放平移、继续本局、撤离和新局全量重置通过")
end)

AtFrame(55, function()
    for _, point in ipairs(Map.SupplyPoints) do
        local confidential = assert(Supply.GetProfile("碧流能源站", "机密", point.id))
        local topSecret = assert(Supply.GetProfile("nuclear", "topSecret", point.id))
        assert(SameSnapshot(confidential, Supply.GetProfile("nuclear", "confidential", point.id))
            and SameSnapshot(topSecret, Supply.GetProfile("碧流能源站", "绝密", point.id)),
            "[核电验证] 中文/英文地图及模式别名配置不一致")
        for _, profile in ipairs({ confidential, topSecret }) do
            local sum = 0
            for _, value in pairs(profile.weights) do assert(value >= 0); sum = sum + value end
            assert(sum == 100, "[核电验证] 核电品质权重总和不为 100")
        end
        assert(topSecret.rollsMin == confidential.rollsMin + 1 and topSecret.rollsMax == confidential.rollsMax + 1,
            "[核电验证] 核电绝密抽数不是机密加一")
        assert(not Supply.GetProfile("nuclear", "normal", point.id)
            and not Supply.GetProfile("碧流能源站", "普通", point.id)
            and not Roll.Generate(5, 8, "normal", 73129, "nuclear", point.id),
            "[核电验证] 意外开放核电普通掉落或回退到旧池")
        for _, mode in ipairs({ "confidential", "topSecret" }) do
            local profile = assert(Supply.GetProfile("nuclear", mode, point.id))
            local draws = 0
            local item = assert(Roll.RollProfile(profile, function()
                draws = draws + 1
                return draws == 1 and profile.weights.empty / 100 + 0.00001 or 0
            end), "[核电验证] 确定性非空签未生成实物")
            assert((profile.itemWeights[item.id] or 0) > 0 and draws == 2,
                "[核电验证] 品质/单件两次真实抽取未使用点位白名单")
            local container = assert(Roll.Generate(5, 8, mode, 73129, "nuclear", point.id))
            for _, entry in ipairs(container.entries) do
                assert((profile.itemWeights[entry.id] or 0) > 0, "[核电验证] 掉落绕过核电点位白名单")
            end
        end
        local nuclearBefore = assert(Supply.GetProfile("nuclear", "confidential", point.id))
        local secretBefore = assert(Supply.GetProfile("nuclear", "topSecret", point.id))
        local damBefore = assert(Supply.GetProfile("dam", "confidential", point.id))
        local spaceBefore = assert(Supply.GetProfile("space", "confidential", point.id))
        local spaceSecretBefore = assert(Supply.GetProfile("space", "topSecret", point.id))
        local weightId = assert(next(confidential.itemWeights))
        confidential.itemWeights[weightId] = 999
        confidential.weights.empty, topSecret.weights.empty = 999, 999
        topSecret.itemWeights[weightId] = 999
        confidential.rollsMin, topSecret.rollsMax = 999, 999
        assert(SameSnapshot(nuclearBefore, Supply.GetProfile("nuclear", "confidential", point.id))
            and SameSnapshot(secretBefore, Supply.GetProfile("nuclear", "topSecret", point.id))
            and SameSnapshot(damBefore, Supply.GetProfile("dam", "confidential", point.id))
            and SameSnapshot(spaceBefore, Supply.GetProfile("space", "confidential", point.id))
            and SameSnapshot(spaceSecretBefore, Supply.GetProfile("space", "topSecret", point.id)),
            "[核电验证] 配置副本污染内部定义、另一模式或鹰嘴坝区/航天配置")
    end
    ExitRound("碧流能源站")
    Deployment.SelectMap(1)
    Deployment.SelectMode(1)
    Click("deployButton")
    assert(Session.GetContext().map == "鹰嘴坝区" and Session.GetContext().mode == "普通",
        "[核电验证] 切回鹰嘴坝区未恢复普通入口")
    CheckMap("鹰嘴坝区")
    Click("supplyPoint_medical_bag")
    assert(Loot.IsLootVisible() and Widget("lootChestTitle").props.text == "医疗包",
        "[核电验证] 鹰嘴坝区切回后原搜刮失效")
    Key(KEY_ESCAPE)
    ExitRound("鹰嘴坝区")
    Deployment.SelectMap(3)
    Deployment.SelectMode(1)
    Click("deployButton")
    assert(Session.GetContext().map == "苍穹发射场" and Session.GetContext().mode == "机密",
        "[核电验证] 切回航天未恢复机密入口")
    CheckMap("苍穹发射场")
    Click("supplyPoint_server")
    assert(Loot.IsLootVisible() and Widget("lootChestTitle").props.text == "服务器",
        "[核电验证] 航天切回后原搜刮失效")
    Key(KEY_ESCAPE)
    ExitRound("苍穹发射场")
    assert(Inventory:GetBalance() == 286500 - 35000 - 90000 - 50000 and not Inventory.storageEnabled
        and Inventory.activeSlot == savedSlot and Inventory.generation == savedGeneration,
        "[核电验证] 入场费用或真实存档状态错误")
    -- 最终截图仍展示碧流能源站：先用隔离装备真实部署并支付入场费，再恢复玩家库存。
    Deployment.SelectMap(2)
    Deployment.SelectMode(1)
    Click("deployButton")
    CheckMap("碧流能源站")
    CheckExitAccess()
    RestoreOriginal()
    assert(Map.IsVisible() and Session.GetContext().map == "碧流能源站"
        and Widget("actionMapImage").props.backgroundImage == "image/nuclear_map_clean.png"
        and SameSnapshot(saved, Inventory:GetSnapshot()) and Inventory.storageEnabled == storage,
        "[核电验证] 最终核电截图页面或真实账户恢复状态错误")
    print("[核电验证] 两模式独立掉落白名单、普通禁用、配置副本隔离、鹰嘴坝区/航天回归、前后快照与存储恢复通过")
    V.finish()
end)
