-- 撤离专项验证：只用内存库存；逐件实际收益、输入防重、动效和新局重置。
local UI = require("urhox-libs/UI")
local Gesture = require("urhox-libs/UI/Core/Gesture")
local Inventory = require("TradeInventory")
local Deployment = require("DeploymentUI")
local Map = require("ActionMapUI")
local Session = require("ActionSession")
local Results = require("ExtractionUI")
local LootUI = require("LootUI")
local Catalog = require("LootCatalog")
local LootRoll = require("LootRoll")
local Money = require("DeploymentConfig")
local Lock = require("LockGame")
---@type {atFrame: fun(frame: integer, callback: function), finish: fun()}
local V = _G["V"]
local saved, storage = Inventory:GetSnapshot(), Inventory.storageEnabled
local storageBlocked, lastTrade = Inventory.storageBlocked, Inventory.lastTrade
local originalNew = Lock.New
local originalGenerate = LootRoll.Generate
---@type LockSession?
local captured = nil
---@type LockSession?
local firstLock = nil
---@type LootContainer?
local firstLoot = nil
---@type table<string, number>
local expectedItems = {}
---@type table<string, number>
local initialCounts = {}
local expectedValue, firstRound = 0, 0
local lastReportId = "gold"
local balance = 300000

-- 撤离UI收益回归独立fixture；真实占格按行first-fit，不沿用固定旧坐标或生产保底。
---@param chestIndex number
---@param round number
---@param mode string?
---@param seed number
---@return LootContainer
local function GenerateUIFixture(chestIndex, round, mode, seed)
    ---@type string[]
    local ids = { "documents", "gold" }
    for _, item in ipairs(Catalog.Items) do
        local w, h = Inventory:GetMaterialFootprint(item.id)
        if item.grade == "gold" and w == 1 and h == 1 then ids[#ids + 1] = item.id end
        if #ids == 6 then break end
    end
    assert(#ids > 2, "撤离fixture缺少单格金色物资")
    while #ids < 6 do ids[#ids + 1] = ids[3] end
    for _, id in ipairs({ "red_radar", "red_laptop", "gold_headset" }) do ids[#ids + 1] = id end
    ---@type LootContainer
    local result = { entries = {}, columns = 8, rows = 8 }
    local occupied = {}
    for index, id in ipairs(ids) do
        local w, h = Inventory:GetMaterialFootprint(id)
        local placed = false
        for turn = 1, w == h and 1 or 2 do
            if placed then break end
            local width, height = turn == 1 and w or h, turn == 1 and h or w
            for row = 1, result.rows - height + 1 do
                if placed then break end
                for column = 1, result.columns - width + 1 do
                    local fits = true
                    for y = row, row + height - 1 do
                        for x = column, column + width - 1 do
                            if occupied[y .. ":" .. x] then fits = false end
                        end
                    end
                    if fits then
                        for y = row, row + height - 1 do
                            for x = column, column + width - 1 do occupied[y .. ":" .. x] = true end
                        end
                        result.entries[#result.entries + 1] = {
                            id = id, token = "round_" .. round .. "_chest_" .. chestIndex .. "_entry_" .. index,
                            column = column, row = row, width = width, height = height,
                            found = false, taken = false, searchProgress = 0,
                        } --[[@as LootEntry]]
                        placed = true
                        break
                    end
                end
            end
        end
        assert(placed, "真实占格无法放入撤离fixture：" .. id)
    end
    return result
end

local function Widget(id)
    local widget = UI.GetRoot():FindById(id)
    assert(widget, "缺少控件：" .. id)
    return widget
end

local function Equal(a, b)
    if type(a) ~= type(b) then return false end
    if type(a) ~= "table" then return a == b end
    for key, value in pairs(a) do if not Equal(value, b[key]) then return false end end
    for key in pairs(b) do if a[key] == nil then return false end end
    return true
end

local function Position(id)
    UI.Layout()
    local r = Widget(id):GetAbsoluteLayoutForHitTest()
    assert(r.w > 0 and r.h > 0, "点击区域为空：" .. id)
    local s = UI.GetScale()
    return (r.x + r.w / 2) * s, (r.y + r.h / 2) * s
end

local function Click(id, touch)
    local x, y = Position(id)
    if touch then UI.HandleTouchBegin(6, x, y, 1); UI.HandleTouchEnd(6, x, y)
    else UI.HandleMouseDown(x, y, MOUSEB_LEFT); UI.HandleMouseUp(x, y, MOUSEB_LEFT) end
end

local function Key(key)
    local event = VariantMap(); event["Key"], event["Repeat"] = key, Variant(false)
    HandleKeyDown("KeyDown", event --[[@as KeyDownEventData]])
end

local function ScrollInto(id)
    local scroll = Widget("lootChestScroll") --[[@as ScrollView]]
    UI.Layout(); scroll:UpdateContentSize()
    local r, viewport = Widget(id):GetAbsoluteLayoutForHitTest(), scroll:GetAbsoluteLayoutForHitTest()
    local x, y = scroll:GetScroll()
    local dx = r.x < viewport.x and r.x - viewport.x
        or r.x + r.w > viewport.x + viewport.w and r.x + r.w - viewport.x - viewport.w or 0
    local dy = r.y < viewport.y and r.y - viewport.y
        or r.y + r.h > viewport.y + viewport.h and r.y + r.h - viewport.y - viewport.h or 0
    scroll:SetScroll(x + dx, y + dy); UI.Layout()
end

local function Text(id)
    local label = Widget(id) --[[@as Label]]
    return label:GetText()
end

-- 首次 cracking 直接锁定三列；仅 failed 可 RetrySafe，success 重开不得重试。
local function OpenLoot(index)
    Click("highValuePoint" .. index); OpenSafe()
    assert(captured, "没有保险箱会话")
    if captured.stage == "failed" then RetrySafe() end
    if captured.stage == "cracking" then
        for column = captured.active, #captured.columns do
            captured.cooldown = 0
            captured.columns[column].phase = captured.columns[column].target - 1
            SelectPassword()
        end
        captured:Update(1); UpdateDecoder()
    end
    assert(captured.stage == "success" and LootUI.IsVisible() and not Widget("decoderOverlay"):IsVisible(),
        "破解成功未切换搜刮页")
    for _, id in ipairs({ "lootFooter", "lootSelectedName", "lootSelectedDetail", "lootStatus", "collectSafeLoot",
        "lootMove_backpack", "lootMove_rig", "lootMove_pockets", "lootMove_safe" }) do
        assert(not UI.GetRoot():FindById(id), "撤离回归仍保留旧搜刮UI：" .. id)
    end
    LootUI.HandleKey(KEY_SPACE) -- 暂停搜索，让未选物资始终留在箱中。
    local loot = Session.GetLoot(index)
    assert(loot and #loot.entries > 2, "本局箱内物资为空")
    return loot
end

---@param chest number
---@param loot LootContainer
local function TakeForReport(chest, loot)
    -- UI fixture首先提供旧文件/金条，另含单格金色物资；不依赖生产概率或总价。
    local candidates = {}
    for _, id in ipairs({ "documents", "gold" }) do
        for _, entry in ipairs(loot.entries) do
            if entry.id == id and not entry.taken then candidates[#candidates + 1] = entry end
        end
    end
    for _, entry in ipairs(loot.entries) do
        if entry.id ~= "documents" and entry.id ~= "gold" and entry.width * entry.height <= 2
            and not entry.taken then candidates[#candidates + 1] = entry end
    end
    local taken = 0
    for _, entry in ipairs(candidates) do
        if taken == 2 then break end
        local contents = {}
        for id, count in pairs(Inventory.carry.backpack) do contents[id] = count end
        contents[entry.id] = (contents[entry.id] or 0) + 1
        if Inventory:GetPlacements("backpack", contents) then
            entry.found = true
            LootUI.Refresh()
            local before, state = Inventory:GetSnapshot(), cjson.encode(loot)
            local card = "lootEntry_" .. entry.token
            ScrollInto(card)
            -- 每件只通过真实鼠标/触摸双击收取，不调用已删除按钮或整批入口。
            Gesture.Reset()
            local touch = taken % 2 == 1
            Click(card, touch)
            Key(KEY_F); Key(KEY_RETURN)
            assert(Equal(before, Inventory:GetSnapshot()) and cjson.encode(loot) == state,
                "撤离收益测试的单击/F/Enter提前收取或改变箱体")
            Click(card, touch)
            assert(entry.taken and Inventory:GetCount(entry.id) == (before.counts[entry.id] or 0) + 1
                and Inventory.carry.backpack[entry.id] == (before.carry.backpack[entry.id] or 0) + 1,
                "箱内实物与实际入包数量不守恒")
            local after = Inventory:GetSnapshot()
            assert(not Session.TakeLoot(chest, entry.token, "backpack") and Equal(after, Inventory:GetSnapshot()),
                "同一 token 重复计入收益")
            local item = Inventory:GetItem(entry.id)
            expectedItems[entry.id] = (expectedItems[entry.id] or 0) + 1
            expectedValue = expectedValue + item.price
            taken = taken + 1
        end
    end
    assert(taken >= 1, "箱体没有可放入背包的测试物资")
    LootUI.Refresh()
    return taken
end

local function CheckCounts(soldGold)
    for _, item in ipairs(Inventory.Items) do
        if item.category == "material" then
            local expected = (initialCounts[item.id] or 0) + (expectedItems[item.id] or 0)
                - (item.id == "gold" and soldGold or 0)
            assert(Inventory:GetCount(item.id) == expected, "收益库存差额错误：" .. item.id)
        end
    end
end

V.atFrame(10, function()
    LootRoll.Generate = GenerateUIFixture
    Inventory.storageEnabled = false
    local fixture = Inventory.New(balance):GetSnapshot()
    fixture.counts.rig_gir, fixture.counts.pack_gt5 = 1, 1
    fixture.equipped.rig, fixture.equipped.backpack = "rig_gir", "pack_gt5"
    fixture.counts.gold, fixture.counts.documents = 8, 5
    assert(Inventory:Restore(fixture)); Deployment.UseInventoryBalance()
    initialCounts = Inventory:GetSnapshot().counts
    Lock.New = function() captured = originalNew(); return captured end
    assert(not ExtractAction(), "未开始可撤离")
    Click("deployButton")
    assert(Map.IsVisible() and Session.IsActive())
    UI.Layout()
    local marker = Widget("fixedExitPoint1"); local bounds = marker:GetAbsoluteLayout()
    assert(marker.props.width == 44 and marker.props.height == 44, "撤离点触控面积不足")
    local icon, orbit = Widget("fixedExitIcon1"), Widget("fixedExitPoint1Orbit")
    local oldScale, oldRotate = icon.props.scale, orbit.props.rotate
    Map.Update(0.4); UI.Layout()
    assert(icon.props.scale ~= oldScale and orbit.props.rotate ~= oldRotate, "撤离点没有动效")
    local after = marker:GetAbsoluteLayout()
    assert(math.abs(bounds.x - after.x) < 1 and math.abs(bounds.w - after.w) < 1, "动效改变点击区域")
    for index = 1, 4 do
        assert(Widget("highValuePoint" .. index .. "Pulse").props.pointerEvents == "none"
            and Widget("highValuePoint" .. index .. "Orbit").props.pointerEvents == "none", "动效装饰拦截点击")
    end
    local x, y = Position("fixedExitPoint1")
    UI.HandleMouseDown(x, y, MOUSEB_RIGHT); UI.HandleMouseUp(x, y, MOUSEB_RIGHT)
    assert(Session.IsActive() and Map.IsVisible(), "右键误撤离")
    UI.HandleTouchBegin(6, x, y, 1); UI.HandleTouchMove(6, x + 18 * UI.GetScale(), y, 1)
    UI.HandleTouchEnd(6, x + 18 * UI.GetScale(), y)
    assert(Session.IsActive(), "拖动误撤离")
    local hiddenScale = icon.props.scale
    Map.Hide(); Map.Update(1); assert(icon.props.scale == hiddenScale, "隐藏地图继续更新动效"); Map.Show()
    firstLoot = OpenLoot(1); firstLock = captured
    TakeForReport(1, firstLoot)
    CheckCounts(0)
    assert(Inventory:GetBalance() == balance, "新搜刮发放旧现金")
    Click("lootClose", true)
end)

V.atFrame(25, function()
    local state = cjson.encode(firstLoot)
    OpenSafe()
    assert(captured == firstLock and captured.stage == "success" and Session.GetLoot(1) == firstLoot
        and cjson.encode(firstLoot) == state, "部分收取关闭重开重置箱体或 taken 状态")
    RetrySafe()
    assert(captured.stage == "success" and cjson.encode(firstLoot) == state, "已破解箱体可重试刷物资")
    ReturnToActionMap()
    local second = OpenLoot(2)
    TakeForReport(2, second)
    ReturnToActionMap()
    CheckCounts(0)
    -- 回部署/交易是暂停，旧库存出售不应计为本局搜获，也不能清空本局账本。
    Key(KEY_ESCAPE); assert(Deployment.IsVisible() and Session.IsActive())
    assert(Inventory:Sell("gold", 1)); Deployment.UseInventoryBalance(); Click("deployButton")
    assert(Session.IsActive())
    captured = firstLock
    local originalState = cjson.encode(firstLoot)
    Click("highValuePoint1"); OpenSafe()
    assert(captured == firstLock and captured.stage == "success" and Session.GetLoot(1) == firstLoot
        and cjson.encode(firstLoot) == originalState, "同一点位重开没有保留物资表/已取状态")
    ReturnToActionMap()
    Click("highValuePoint3"); OpenSafe()
    assert(captured ~= firstLock and captured.stage == "cracking" and Session.GetLoot(3) ~= firstLoot
        and cjson.encode(firstLoot) == originalState, "第三保险箱不独立或污染第一箱")
    ReturnToActionMap()
end)

V.atFrame(40, function()
    CheckCounts(1)
    local before = Inventory:GetSnapshot()
    Click("fixedExitPoint1", true)
    local report = Session.GetReport()
    assert(report and not Session.IsActive() and Results.IsVisible() and not Map.IsVisible())
    firstRound = report.round
    local count, actualItems = 0, {}
    for id in pairs(expectedItems) do count = count + 1 end
    assert(report.cash == 0 and report.materialValue == expectedValue and report.total == expectedValue
        and report.opened == 2 and #report.items == count, "本局收益包含旧资产、旧现金或箱体重复计数")
    for _, item in ipairs(report.items) do
        assert(item.count == expectedItems[item.id] and item.unitValue == Inventory:GetItem(item.id).price
            and item.value == item.count * item.unitValue, "逐项参考收益统计错误")
        actualItems[item.id] = item.count
        assert(Text("extractionItem_" .. item.id) == item.name .. "  ×" .. item.count, "动态物资明细显示错误")
    end
    assert(Equal(actualItems, expectedItems) and Equal(before, Inventory:GetSnapshot()), "撤离重复发奖或漏列物资")
    assert(Text("extractionTotal") == Money.FormatMoney(expectedValue) and Text("extractionCash") == "0"
        and Text("extractionMaterialValue") == Money.FormatMoney(expectedValue), "动态结算金额显示错误")
    lastReportId = report.items[#report.items].id
    assert(not ExtractAction()); Map.Extract(); Map.OpenPoint(1); OpenSafe(); ReturnToActionMap()
    Key(KEY_F); Key(KEY_SPACE); Key(KEY_LEFT)
    assert(Results.IsVisible() and not LootUI.IsVisible() and not Widget("decoderOverlay"):IsVisible()
        and not Map.IsVisible() and Equal(before, Inventory:GetSnapshot()), "结算页可穿透继续搜刮")
    local originalCount = report.items[1].count
    report.items[1].count = 99; report.cash = 99
    local frozen = Session.GetReport()
    assert(frozen.items[1].count == originalCount and frozen.cash == 0, "结算不是冻结副本")
    print("[撤离验证] 真实撤离、动态逐件收益、零现金、部分重开、共享箱体、旧资产排除与冻结副本通过")
end)

V.atFrame(90, function()
    UI.Layout()
    local w, h = UI.GetViewportSize()
    local card = Widget("extractionCard"):GetAbsoluteLayout()
    local button = Widget("extractionBack"):GetAbsoluteLayout()
    assert(card.x >= 0 and card.y >= 0 and card.x + card.w <= w + 1 and card.y + card.h <= h + 1, "结算卡片超出屏幕")
    assert(button.w > 0 and button.h > 0 and button.y + button.h <= h + 1, "返回按钮不可用")
    local scroll = Widget("extractionScroll") --[[@as ScrollView]]
    scroll:ScrollToBottom(); UI.Layout()
    local item = Widget("extractionItem_" .. lastReportId):GetAbsoluteLayoutForHitTest()
    local viewport = scroll:GetAbsoluteLayoutForHitTest()
    assert(item.y >= viewport.y - 1 and item.y + item.h <= viewport.y + viewport.h + 1, "动态明细末项无法滚到")
    scroll:ScrollToTop()
    print("[撤离验证] 自适应结算、动态明细滚动与返回按钮可视通过")
end)

V.atFrame(135, function()
    Click("extractionBack", true)
    assert(Deployment.IsVisible() and not Results.IsVisible())
    local before = Inventory:GetSnapshot()
    Click("deployButton")
    assert(Session.IsActive() and Map.IsVisible() and not Session.GetReport())
    local nextLoot, nextSecond = Session.GetLoot(1), Session.GetLoot(2)
    assert(nextLoot and nextSecond and nextLoot ~= firstLoot, "下一局沿用上一局可变箱表或缺少第二箱")
    local oldTokens = {}
    for _, entry in ipairs(firstLoot.entries) do oldTokens[entry.token] = true end
    for _, container in ipairs({ nextLoot, nextSecond }) do
        for _, entry in ipairs(container.entries) do
            assert(not entry.found and not entry.taken and (entry.searchProgress or 0) == 0 and not oldTokens[entry.token],
                "下一局未重置搜索/收取状态或复用了旧token")
        end
    end
    Click("highValuePoint1"); OpenSafe()
    assert(captured.stage == "cracking" and not captured.collected, "下一局未重置保险箱破解")
    ReturnToActionMap(); Click("fixedExitPoint1")
    local empty = Session.GetReport()
    assert(empty.round == firstRound + 1 and empty.cash == 0 and empty.materialValue == 0 and empty.total == 0
        and empty.opened == 0 and #empty.items == 0 and Text("extractionTotal") == "0", "空收益撤离沿用上一局")
    assert(Equal(before, Inventory:GetSnapshot()), "空局撤离改变账户")
    Key(KEY_ESCAPE); assert(Deployment.IsVisible() and not Results.IsVisible())
    assert(Inventory:Restore(saved)); Inventory.storageEnabled = storage
    Inventory.storageBlocked, Inventory.lastTrade = storageBlocked, lastTrade
    Lock.New = originalNew; LootRoll.Generate = originalGenerate; Deployment.UseInventoryBalance()
    print("[撤离验证] 新局物资/锁/收益重置、空收益撤离、鼠标触摸返回与账户恢复通过")
    V.finish()
end)
