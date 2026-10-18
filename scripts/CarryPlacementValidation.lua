-- 仅验证运行器加载：隔离内存账户，覆盖指定空格、分袋、同类实例及真实鼠标/触摸输入。
local UI = require("urhox-libs/UI")
local Inventory = require("TradeInventory")
local Loadout = require("LoadoutUI")
local Loot = require("LootUI")
local Trade = require("TradeUI")
local Deployment = require("DeploymentUI")
local Session = require("ActionSession")
local Gesture = require("urhox-libs/UI/Core/Gesture")
local GestureEvent = require("urhox-libs/UI/Core/GestureEvent")
local V = _G["V"]
local saved, storage = Inventory:GetSnapshot(), Inventory.storageEnabled

local function Equal(a, b)
    if type(a) ~= type(b) then return false end
    if type(a) ~= "table" then return a == b end
    for k, v in pairs(a) do if not Equal(v, b[k]) then return false end end
    for k in pairs(b) do if a[k] == nil then return false end end
    return true
end

local function Position(compartment, column, row, rotated)
    return { compartment = compartment, column = column, row = row, rotated = rotated }
end

local function Widget(id)
    local widget = UI.GetRoot():FindById(id)
    assert(widget, "控件不存在：" .. id)
    return widget
end

local function ScrollInto(id, scrollId)
    local scroll = Widget(scrollId) --[[@as ScrollView]]
    UI.Layout(); scroll:UpdateContentSize()
    local r, viewport = Widget(id):GetAbsoluteLayoutForHitTest(), scroll:GetAbsoluteLayoutForHitTest()
    local x, y = scroll:GetScroll()
    local dy = r.y < viewport.y and r.y - viewport.y
        or r.y + r.h > viewport.y + viewport.h and r.y + r.h - viewport.y - viewport.h or 0
    scroll:SetScroll(x, y + dy); UI.Layout()
end

local function CheckBlankScroll(id)
    local scroll = Widget(id) --[[@as ScrollView]]
    UI.Layout(); scroll:UpdateContentSize(); scroll:ScrollToTop()
    assert(scroll:OnPanStart(GestureEvent.new(GestureEvent.Types.PanStart,
        { pointerType = "touch", pointerId = 99 })), "空白触摸滚动被禁用")
    scroll:OnPanMove(GestureEvent.new(GestureEvent.Types.PanMove,
        { totalDeltaX = 0, totalDeltaY = -20, deltaX = 0, deltaY = -20 }))
    scroll:OnPanEnd(GestureEvent.new(GestureEvent.Types.PanEnd, {}))
    local _, y = scroll:GetScroll()
    assert(y > 0, "空白区域无法触摸滚动")
    scroll.state.velocityX, scroll.state.velocityY = 0, 0
    scroll:ScrollToTop(); UI.Layout()
end

local function Click(id)
    UI.Layout(); Gesture.Reset()
    local r = Widget(id):GetAbsoluteLayoutForHitTest()
    local scale = UI.GetScale()
    UI.HandleTouchBegin(31, (r.x + r.w / 2) * scale, (r.y + r.h / 2) * scale, 1)
    UI.HandleTouchEnd(31, (r.x + r.w / 2) * scale, (r.y + r.h / 2) * scale)
end

local function Drag(from, target, mouse, valid, shape, route)
    UI.Layout(); Gesture.Reset()
    local r = Widget(from):GetAbsoluteLayoutForHitTest()
    local t = Widget(target):GetAbsoluteLayoutForHitTest()
    local scale = UI.GetScale()
    local x, y = (r.x + r.w * 0.2) * scale, (r.y + r.h * 0.2) * scale
    local tx, ty = (t.x + t.w * 0.2) * scale, (t.y + t.h * 0.2) * scale
    if mouse then UI.HandleMouseDown(x, y, MOUSEB_LEFT) else UI.HandleTouchBegin(32, x, y, 1) end
    local carryScroll = Widget(Loadout.IsVisible() and "loadoutCarryScroll" or "lootCarryScroll") --[[@as ScrollView]]
    local scrollX, scrollY = carryScroll:GetScroll()
    carryScroll.state.velocityY = 12
    carryScroll:Update(1 / 60)
    local frozenX, frozenY = carryScroll:GetScroll()
    assert(scrollX == frozenX and scrollY == frozenY and carryScroll.state.velocityY == 0,
        "已有触摸惯性在物资拖拽期间移动目标格")
    local prefix = Loadout.IsVisible() and "loadout" or "loot"
    local function Preview(expected, expectedShape)
        local preview
        local function FindPreview(widget)
            if widget.props.id == prefix .. "CarryPreview" and widget:IsVisible() then preview = widget end
            for _, child in ipairs(widget:GetChildren()) do FindPreview(child) end
        end
        FindPreview(UI.GetRoot())
        if expected ~= nil then
            assert(preview and preview:IsVisible(), "没有精确格位预览")
            assert(preview.props.borderColor[1] == (expected and 72 or 255), "预览与实际可放置性不一致")
        end
        if expectedShape then
            local ghost = Widget(prefix .. "DragGhost")
            assert(preview and preview.props.width / preview.props.height == expectedShape[1] / expectedShape[2],
                "自动预览没有切换到可放置方向")
            assert(ghost.props.width / ghost.props.height == expectedShape[1] / expectedShape[2],
                "拖拽影像与预览占格方向不同")
            assert(ghost.props.carryArtRotated == expectedShape[3], "拖拽图片方向没有自动同步")
        end
        return preview
    end
    for step = 1, 6 do
        local px, py = x + (tx - x) * step / 6, y + (ty - y) * step / 6
        if mouse then UI.HandleMouseMove(px, py) else UI.HandleTouchMove(32, px, py, 1) end
    end
    local preview = Preview(valid, shape)
    for _, stop in ipairs(route or {}) do
        local destination = Widget(stop.id):GetAbsoluteLayoutForHitTest()
        tx, ty = (destination.x + destination.w * 0.2) * scale, (destination.y + destination.h * 0.2) * scale
        -- 同一次拖拽自动来回判向；相同坐标重复更新不得抖动或改变最终落点。
        for _ = 1, 2 do
            if mouse then UI.HandleMouseMove(tx, ty) else UI.HandleTouchMove(32, tx, ty, 1) end
            preview = Preview(true, stop.shape)
        end
    end
    print("[自动格位输入] " .. from .. " -> " .. target .. "，最终坐标 " .. tx .. "," .. ty)
    if mouse then
        local before = Inventory:GetSnapshot()
        UI.HandleMouseDown(tx, ty, MOUSEB_RIGHT); UI.HandleMouseUp(tx, ty, MOUSEB_RIGHT)
        assert(Equal(before, Inventory:GetSnapshot()), "右键组合提前提交左键拖拽")
    end
    if mouse then UI.HandleMouseUp(tx, ty, MOUSEB_LEFT) else UI.HandleTouchEnd(32, tx, ty) end
    assert(not preview or not preview:IsVisible(), "松手后残留格位预览")
end

local function CheckCompartmentGaps(gridId, minimum)
    UI.Layout()
    local bags = Widget(gridId):GetChildren()
    local tolerance = 2 / UI.GetScale()
    for index, bag in ipairs(bags) do
        for nextIndex = index + 1, #bags do
            local other = bags[nextIndex]
            local a, b = bag:GetAbsoluteLayout(), other:GetAbsoluteLayout()
            local overlapX = math.min(a.x + a.w, b.x + b.w) - math.max(a.x, b.x)
            local overlapY = math.min(a.y + a.h, b.y + b.h) - math.max(a.y, b.y)
            if overlapY > tolerance then
                local gap = math.max(a.x, b.x) - math.min(a.x + a.w, b.x + b.w)
                assert(gap >= minimum - tolerance, "独立袋水平间隙过小：" .. gridId)
            elseif overlapX > tolerance then
                local gap = math.max(a.y, b.y) - math.min(a.y + a.h, b.y + b.h)
                assert(gap >= minimum - tolerance, "独立袋垂直间隙过小：" .. gridId)
            end
        end
        local pocket, size = bag.props.dropPocket, bag.props.dropCellSize
        if pocket then
            assert(bag.props.width == pocket.width * size and bag.props.height == pocket.height * size,
                "连通袋内部增加了空隙：" .. gridId)
        end
    end
end

local function DropInPocketGap(from, prefix, mouse)
    local gridId = prefix == "loadout" and "loadoutGrid_pockets" or "lootCarryGrid_pockets"
    ScrollInto(gridId, prefix .. "CarryScroll")
    UI.Layout(); Gesture.Reset()
    local bags = Widget(gridId):GetChildren()
    local a, b = bags[1]:GetAbsoluteLayoutForHitTest(), bags[2]:GetAbsoluteLayoutForHitTest()
    local source = Widget(from):GetAbsoluteLayoutForHitTest()
    local scale = UI.GetScale()
    local x, y = (source.x + source.w * 0.2) * scale, (source.y + source.h * 0.2) * scale
    local tx, ty = (a.x + a.w + b.x) * 0.5 * scale, (a.y + a.h * 0.5) * scale
    local before = Inventory:GetSnapshot()
    if mouse then UI.HandleMouseDown(x, y, MOUSEB_LEFT) else UI.HandleTouchBegin(32, x, y, 1) end
    for step = 1, 6 do
        local px, py = x + (tx - x) * step / 6, y + (ty - y) * step / 6
        if mouse then UI.HandleMouseMove(px, py) else UI.HandleTouchMove(32, px, py, 1) end
    end
    assert(Widget(prefix .. "DragGhost"):IsVisible(), "缝隙验收未实际触发拖拽")
    for _, bag in ipairs(bags) do
        local preview = bag:FindById(prefix .. "CarryPreview")
        assert(not preview or not preview:IsVisible(), "独立袋缝隙被识别为可放置格")
    end
    if mouse then UI.HandleMouseUp(tx, ty, MOUSEB_LEFT) else UI.HandleTouchEnd(32, tx, ty) end
    assert(Equal(before, Inventory:GetSnapshot()) and not Widget(prefix .. "DragGhost"):IsVisible(),
        "缝隙松手修改了账户或没有清理拖拽")
end

local function CheckPosition(category, id, compartment, column, row)
    for _, p in ipairs(Inventory:GetPlacements(category)) do
        if p.id == id and p.compartment == compartment and p.column == column and p.row == row then return p end
    end
    error("没有放到选中位置：" .. category .. "/" .. id .. "/" .. compartment .. "/" .. column .. "/" .. row)
end

local function CheckBackground(cardId, id)
    local expected = Trade.ItemBackground(Inventory:GetItem(id))
    assert(Equal(Widget(cardId).props.backgroundGradient, expected), "品质背景不一致：" .. cardId)
    local grade = Inventory:GetItem(id).grade
    if grade == "red" then assert(expected.to[1] > expected.to[2] * 2 and expected.from[1] > expected.from[3] * 2) end
end

local function LoadoutWarehouseDataTests()
    local test = Inventory.New(123456)
    local fixture = test:GetSnapshot()
    fixture.counts.gold_ssd, fixture.counts.red_gpu, fixture.counts.gold_phone_satellite = 2, 1, 1
    fixture.counts.red_radar, fixture.counts.red_disk_array, fixture.counts.red_blade_server, fixture.counts.rig_drc = 1, 1, 1, 1
    -- 旧版全为 2×2：[雷达][磁盘][服务器]，新尺寸扩大后需修复交叠；远处 SSD 原位保留。
    fixture.warehouseLayout = { red_radar = { column = 1, row = 1 }, red_disk_array = { column = 3, row = 1 },
        red_blade_server = { column = 5, row = 1 }, gold_ssd = { column = 8, row = 12 } }
    local input = cjson.decode(cjson.encode(fixture))
    assert(test:Restore(fixture) and Equal(input, fixture), "真实仓库迁移改动输入快照")
    assert(test:GetWarehouseLayout().gold_ssd.column == 8 and test:GetWarehouseLayout().gold_ssd.row == 12)
    local layout = test:GetWarehouseLayout()
    for _, item in ipairs(test.Items) do
        if test:GetWarehouseCount(item.id) > 0 then
            local w, h = test:GetWarehouseFootprint(item.id)
            assert(w == item.gridWidth and h == item.gridHeight, "仓库尺寸仍为固定 2×2：" .. item.id)
            local p = layout[item.id]
            assert(test:CanPlaceWarehouseItem(item.id, p.column, p.row, p.rotated), "迁移后物资仍重叠")
        end
    end
    local stable = test:GetSnapshot()
    assert(test:Restore(cjson.decode(cjson.encode(stable))) and Equal(stable, test:GetSnapshot()), "迁移后的仓库布局不幂等")
    assert(test:MoveWarehouseItem("gold_phone_satellite", 7, 64))
    assert(test:GetWarehouseLayout().gold_phone_satellite.rotated, "末行电话未保存自动横放")
    assert(test:MoveWarehouseItem("red_gpu", 8, 20))
    assert(test:GetWarehouseLayout().red_gpu.rotated, "末列显卡未保存自动竖放")
    local before = test:GetSnapshot()
    assert(not test:MoveWarehouseItem("red_disk_array", 8, 64) and Equal(before, test:GetSnapshot()))
    assert(not test:MoveWarehouseItem("gold_ssd", 8, 20) and Equal(before, test:GetSnapshot()))
    local copy = test:GetWarehouseLayout(); copy.red_gpu.rotated = false
    assert(test:GetWarehouseLayout().red_gpu.rotated, "仓库方向未深拷贝")
    assert(test:Restore(cjson.decode(cjson.encode(before))) and Equal(before, test:GetSnapshot()))
    local counts, carry, equipped, balance = before.counts, before.carryLayout, before.equipped, before.balance
    assert(test:SortWarehouse() and Equal(counts, test:GetSnapshot().counts) and Equal(carry, test:GetSnapshot().carryLayout)
        and Equal(equipped, test:GetSnapshot().equipped) and balance == test:GetBalance(), "真实矩形整理改变账户")
    local position = test:GetWarehouseLayout().red_radar
    assert(position.column == 1 and position.row == 1)
    assert(test:MoveMaterial("gold_ssd", "warehouse", "pockets", Position(1, 1, 1)))
    assert(test:MoveMaterial("gold_ssd", "pockets", "warehouse", Position(1, 8, 64), 1))
    assert(test:GetWarehouseLayout().gold_ssd.column == 8 and test:GetWarehouseLayout().gold_ssd.row == 64,
        "携行回库预览位置没有提交到仓库合并卡")
    before = test:GetSnapshot()
    test.storageEnabled, test.storageBlocked = true, true
    assert(not test:MoveWarehouseItem("red_gpu", 6, 30, true) and not test:SortWarehouse()
        and Equal(before, test:GetSnapshot()), "保存失败仍改变真实仓库位置")
    print("[整备真实仓库] 全目录尺寸、旧2×2迁移、自动横竖、重叠拒绝、整理、回库与守恒通过")
end

local function WarehouseDataTests()
    local test = Inventory.New(123456)
    local fixture = test:GetSnapshot()
    fixture.counts.red_gpu, fixture.counts.gold_phone_satellite, fixture.counts.gold_ssd = 2, 1, 1
    assert(test:Restore(fixture))
    local counts, balance = test:GetSnapshot().counts, test:GetBalance()
    assert(test:MoveMaterialWarehouseItem("red_gpu", 9, 6, true))
    local stable = test:GetSnapshot()
    assert(test:GetMaterialWarehouseLayout().red_gpu.rotated and test:GetMaterialWarehouseLayout().red_gpu.row == 6)
    assert(not test:MoveMaterialWarehouseItem("gold_ssd", 9, 6) and Equal(stable, test:GetSnapshot()))
    assert(not test:MoveMaterialWarehouseItem("red_gpu", 12, 64, false) and Equal(stable, test:GetSnapshot()))
    local json = cjson.decode(cjson.encode(stable))
    assert(test:Restore(json) and Equal(stable, test:GetSnapshot()), "物资仓库摆放没有保存旋转坐标")
    local copy = test:GetMaterialWarehouseLayout(); copy.red_gpu.column = 1
    assert(test:GetMaterialWarehouseLayout().red_gpu.column == 9, "物资仓库布局非深拷贝")
    assert(test:MoveMaterialWarehouseItem("gold_phone_satellite", 10, 64))
    local auto = test:GetMaterialWarehouseLayout().gold_phone_satellite
    assert(auto.rotated and auto.column == 10 and auto.row == 64, "未指定方向时没有保存实际自动横放结果")
    assert(test:Restore(stable))
    test.storageEnabled, test.storageBlocked = true, true
    assert(not test:MoveMaterialWarehouseItem("red_gpu", 10, 10, false) and Equal(stable, test:GetSnapshot()))
    assert(not test:SortMaterialWarehouse() and Equal(stable, test:GetSnapshot()), "整理写入失败仍重排物资")
    test.storageEnabled, test.storageBlocked = false, false
    assert(test:SortMaterialWarehouse() and Equal(counts, test:GetSnapshot().counts) and balance == test:GetBalance())
    local legacy = test:GetSnapshot(); legacy.materialWarehouseLayout = nil
    assert(test:Restore(legacy) and test:GetMaterialWarehouseLayout().red_gpu, "旧存档没有生成真实物资仓库位置")
    print("[物资仓库] 自由摆放、真实矩形、旋转保存、重叠/越界拒绝、整理与旧存档通过")
end

local function StorageTests(snapshot)
    -- 使用内存文件替身执行正式双槽读写，不触碰玩家真实存档。
    local originalFile, originalFileSystem = File, fileSystem
    local files, failWrite = {}, false
    _G["fileSystem"] = { FileExists = function(_, path) return files[path] ~= nil end }
    _G["File"] = function(path, mode)
        return {
            IsOpen = function() return mode == FILE_WRITE or files[path] ~= nil end,
            ReadString = function() return files[path] end,
            WriteString = function(_, text)
                files[path] = failWrite and "损坏" or text
                return not failWrite
            end,
            Dispose = function() end,
        }
    end
    local ok, message = pcall(function()
        local disk = Inventory.New(0)
        assert(disk:Restore(snapshot)); disk:Load()
        assert(disk:MoveMaterial("gold_ssd", "rig", "rig", Position(3, 3, 1), 2))
        local first = disk:GetSnapshot()
        assert(disk:MoveMaterial("gold_ssd", "rig", "rig", Position(4, 4, 1), 4))
        local second = disk:GetSnapshot()
        local reload = Inventory.New(0); reload:Load()
        assert(Equal(second, reload:GetSnapshot()), "重开加载没有保留最新指定位置")
        files["trade_inventory_b.json"] = "损坏"
        local fallback = Inventory.New(0); fallback:Load()
        assert(Equal(first, fallback:GetSnapshot()), "损坏槽没有回退到上一份完整位置")
        failWrite = true
        assert(not fallback:MoveMaterial("gold_ssd", "rig", "rig", Position(4, 4, 1), 4)
            and Equal(first, fallback:GetSnapshot()), "写入失败改变携行坐标")
    end)
    _G["File"], _G["fileSystem"] = originalFile, originalFileSystem
    assert(ok, message)
end

local function ReturnStorageTests(chest)
    local originalFile, originalFileSystem = File, fileSystem
    local storageEnabled, storageBlocked = Inventory.storageEnabled, Inventory.storageBlocked
    local files, corruptRead = {}, false
    _G["fileSystem"] = { FileExists = function(_, path) return files[path] ~= nil end }
    _G["File"] = function(path, mode)
        return {
            IsOpen = function() return mode == FILE_WRITE or files[path] ~= nil end,
            ReadString = function() return corruptRead and "损坏" or files[path] end,
            WriteString = function(_, text) files[path] = text; return corruptRead end,
            Dispose = function() end,
        }
    end
    local ok, message = pcall(function()
        Inventory.storageEnabled, Inventory.storageBlocked = true, false
        local before = Inventory:GetSnapshot()
        local contents = cjson.decode(cjson.encode(chest.entries))
        local revision, slot, generation = Inventory:GetRevision(), Inventory.activeSlot, Inventory.generation
        for i = 1, 2 do
            corruptRead = i == 2
            assert(not Session.PutLoot(1, "red_gpu", "backpack", 1, Position(1, 1, 4)))
            assert(Equal(before, Inventory:GetSnapshot()) and Equal(contents, chest.entries)
                and revision == Inventory:GetRevision() and slot == Inventory.activeSlot and generation == Inventory.generation,
                "退回写入/读回失败仍改变玩家、场景箱或活动存档")
        end
    end)
    _G["File"], _G["fileSystem"] = originalFile, originalFileSystem
    Inventory.storageEnabled, Inventory.storageBlocked = storageEnabled, storageBlocked
    assert(ok, message)
end

local function PocketTests()
    local test = Inventory.New(123456)
    local fixture = test:GetSnapshot()
    fixture.counts.gold_ssd, fixture.counts.gold, fixture.counts.gold_phone_satellite = 6, 1, 1
    assert(test:Restore(fixture))
    assert(#test:GetCompartments("pockets") == 5 and test:GetContainerCapacity("pockets") == 5)
    for i, p in ipairs(test:GetCompartments("pockets")) do
        assert(p.column == i and p.row == 1 and p.width == 1 and p.height == 1)
    end
    for _, id in ipairs({ "gold", "gold_phone_satellite" }) do
        local before = test:GetSnapshot()
        assert(not test:MoveMaterial(id, "warehouse", "pockets", Position(2, 2, 1, true)))
        assert(not test:ReceiveLoot(id, "pockets") and Equal(before, test:GetSnapshot()), "跨口袋长条物资被接受")
    end
    for i = 1, 5 do assert(test:MoveMaterial("gold_ssd", "warehouse", "pockets", Position(i, i, 1))) end
    local full = test:GetSnapshot()
    assert(not test:MoveMaterial("gold_ssd", "warehouse", "pockets") and Equal(full, test:GetSnapshot()), "满口袋被覆盖")
    assert(test:MoveMaterial("gold_ssd", "pockets", "warehouse", nil, 2))
    assert(test:MoveMaterial("gold_ssd", "pockets", "pockets", Position(2, 2, 1), 1))
    local layout = test:GetPlacements("pockets")
    assert(layout[1].compartment == 3 and layout[#layout].compartment == 2, "移动单个口袋挪动了其他实例")
    assert(test:Restore(cjson.decode(cjson.encode(test:GetSnapshot()))))
    -- 旧长袋：[金条金条][SSD][空][SSD]；合法单格保留原位，大件回库。
    local legacy = Inventory.New(123456):GetSnapshot()
    legacy.pocketVersion = nil
    legacy.counts.gold, legacy.counts.gold_ssd = 1, 2
    legacy.carry.pockets = { gold = 1, gold_ssd = 2 }
    legacy.carryLayout.pockets = {
        { id = "gold", column = 1, row = 1, width = 2, height = 1, compartment = 1 },
        { id = "gold_ssd", column = 3, row = 1, width = 1, height = 1, compartment = 1 },
        { id = "gold_ssd", column = 5, row = 1, width = 1, height = 1, compartment = 1 },
    }
    local original = cjson.decode(cjson.encode(legacy))
    assert(test:Restore(legacy) and test:GetWarehouseCount("gold") == 1 and test:GetCount("gold_ssd") == 2
        and test:GetBalance() == 123456 and Equal(original, legacy), "口袋迁移丢物、改钱或改动输入")
    layout = test:GetPlacements("pockets")
    assert(#layout == 2 and layout[1].compartment == 3 and layout[2].compartment == 5, "迁移没有保留单格位置")
    for _, version in ipairs({ false, 1 }) do
        local old = cjson.decode(cjson.encode(original))
        old.pocketVersion, old.carryLayout = version or nil, nil
        assert(test:Restore(old) and #test:GetPlacements("pockets") == 2 and test:GetWarehouseCount("gold") == 1)
    end
    local stable = test:GetSnapshot()
    local invalid = cjson.decode(cjson.encode(original)); invalid.pocketVersion = 2
    assert(not test:Restore(invalid) and Equal(stable, test:GetSnapshot()), "新版口袋规则被旧布局绕过")
    for _, version in ipairs({ 0, 3, "2" }) do
        invalid.pocketVersion = version
        assert(not test:Restore(invalid) and Equal(stable, test:GetSnapshot()))
    end
    invalid = cjson.decode(cjson.encode(original))
    invalid.counts.gold, invalid.carry.pockets.gold = 3, 3
    assert(not test:Restore(invalid) and Equal(stable, test:GetSnapshot()), "旧口袋本来超容量仍被迁移")
    print("[独立口袋验证] 五个单格、跨袋拒绝、同类实例、容量与旧存档迁移通过")
end

local function DataTests()
    PocketTests()
    LoadoutWarehouseDataTests()
    WarehouseDataTests()
    local Interaction = require("CarryInteraction")
    local test = Inventory.New(1000000)
    local fixture = test:GetSnapshot()
    fixture.counts.rig_gir, fixture.equipped.rig = 1, "rig_gir"
    fixture.counts.pack_gt5, fixture.equipped.backpack = 1, "pack_gt5"
    fixture.counts.gold_ssd, fixture.counts.gold, fixture.counts.documents = 3, 2, 1
    assert(test:Restore(fixture))
    assert(test:MoveMaterial("gold_ssd", "warehouse", "rig", Position(5, 1, 4)))
    assert(test:MoveMaterial("gold_ssd", "warehouse", "rig", Position(3, 3, 2)))
    local before = test:GetSnapshot()
    assert(not test:MoveMaterial("documents", "warehouse", "rig", Position(1, 1, 1))
        and Equal(before, test:GetSnapshot()), "跨袋或失败移动修改账户")
    assert(not test:MoveMaterial("gold_ssd", "warehouse", "rig", Position(3, 3, 2))
        and Equal(before, test:GetSnapshot()), "重叠被接受")
    assert(test:MoveMaterial("gold_ssd", "rig", "rig", Position(2, 2, 3), 2), "同胸挂内部不能移动")
    local layout = test:GetPlacements("rig")
    assert(layout[1].compartment == 5 and layout[1].column == 1 and layout[1].row == 4
        and layout[2].compartment == 2 and layout[2].row == 3, "移动同类第二件挪动了第一件")
    assert(test:MoveMaterial("documents", "warehouse", "rig", Position(6, 3, 4)))
    assert(Equal(layout[1], test:GetPlacements("rig")[1]), "放入大件后自动挤走旧位置")
    assert(test:MoveMaterial("gold", "warehouse", "rig", Position(1, 1, 2, true)))
    assert(test:GetPlacements("rig")[4].width == 1 and test:GetPlacements("rig")[4].height == 2)
    local snapshot = test:GetSnapshot()
    assert(test:Restore(cjson.decode(cjson.encode(snapshot))) and Equal(snapshot, test:GetSnapshot()), "位置JSON往返变化")
    StorageTests(snapshot)
    layout = test:GetPlacements("rig"); layout[1].column = 99
    assert(test:GetPlacements("rig")[1].column == 1, "返回位置未深拷贝")
    local badPositions = { Position(100, 1, 1), Position(1, 0, 1), Position(1, 1.5, 1),
        Position(1, 1, math.huge), Position(1, 0 / 0, 1), Position(1, 2, 1), "invalid" }
    for _, p in ipairs(badPositions) do
        local original = test:GetSnapshot()
        assert(not test:MoveMaterial("gold_ssd", "warehouse", "rig", p)
            and Equal(original, test:GetSnapshot()), "非法落点改变账户")
    end
    assert(not test:MoveMaterial("gold_ssd", "rig", "rig", Position(3, 3, 1), 99), "过期实例被接受")
    local p = test:GetPlacements("rig")[1]
    assert(test:MoveMaterial("gold_ssd", "rig", "rig", Position(p.compartment, p.column, p.row), 1), "原位重叠自身失败")
    local previous = test:GetSnapshot()
    test.storageEnabled, test.storageBlocked = true, true
    assert(not test:MoveMaterial("gold_ssd", "rig", "rig", Position(3, 3, 1), 1)
        and Equal(previous, test:GetSnapshot()), "写入失败仍改变位置")
    test.storageEnabled, test.storageBlocked = false, false
    previous.carryLayout = nil
    assert(test:Restore(previous) and #test:GetPlacements("rig") == 4, "旧无位置存档迁移失败")
    local checkpoint = test:GetSnapshot()
    assert(not test:ReceiveLoot("red_radar", "rig", Position(5, 1, 4))
        and Equal(checkpoint, test:GetSnapshot()), "大件错误放入胸挂")
    local grid = Inventory.New(1000000)
    local gridFixture = grid:GetSnapshot()
    gridFixture.counts.pack_gt5, gridFixture.equipped.backpack = 1, "pack_gt5"
    gridFixture.counts.gold_phone_satellite, gridFixture.counts.gold_ssd = 1, 1
    assert(grid:Restore(gridFixture))
    assert(grid:MoveMaterial("gold_ssd", "warehouse", "backpack", Position(1, 3, 3)))
    local bag = { props = { dropPocket = grid:GetCompartments("backpack")[1],
        dropCategory = "backpack", dropCompartment = 1, dropCellSize = 40 },
        GetAbsoluteLayoutForHitTest = function() return { x = 0, y = 0, w = 200, h = 240 } end }
    local unchanged = grid:GetSnapshot()
    for column = 1, 5 do
        for row = 1, 6 do
            for _, fraction in ipairs({ 0, 0.2, 0.7, 0.99 }) do
                for _, turn in ipairs({ false, true }) do
                    local pointer = { rotated = turn, grabFractionX = fraction, grabFractionY = fraction }
                    local function CanPlace(p)
                        return grid:CanMoveMaterial("gold_phone_satellite", "warehouse", "backpack", p)
                    end
                    local x, y = (column - 0.8) * 40, (row - 0.8) * 40
                    local first, _, _, valid = Interaction.Resolve(bag, "gold_phone_satellite", x, y, pointer, CanPlace)
                    pointer.previewRotated = first.rotated
                    local second, _, _, stable = Interaction.Resolve(bag, "gold_phone_satellite", x, y, pointer, CanPlace)
                    assert(Equal(first, second) and valid == stable, "重复判向导致松手位置或方向改变")
                    if valid then assert(CanPlace(second), "绿框落点不能实际提交") end
                    assert(Equal(unchanged, grid:GetSnapshot()), "方向预检改动了账户")
                end
            end
        end
    end
    print("[携行格位验证] 指定袋格、同类实例、内部重摆、自动判向稳定性、旧存档迁移和失败原子性通过")
end

V.atFrame(10, function()
    Inventory.storageEnabled = false
    DataTests()
    local fixture = Inventory.New(1000000):GetSnapshot()
    fixture.counts.rig_gir, fixture.equipped.rig = 1, "rig_gir"
    fixture.counts.pack_gt5, fixture.equipped.backpack = 1, "pack_gt5"
    fixture.counts.gold_ssd, fixture.counts.gold, fixture.counts.documents = 3, 1, 1
    assert(Inventory:Restore(fixture))
    Deployment.Hide(); Loadout.Show()
    CheckCompartmentGaps("loadoutGrid_rig", Trade.CompartmentGap)
    CheckCompartmentGaps("loadoutGrid_pockets", Trade.CompartmentGap)
    CheckCompartmentGaps("loadoutGrid_backpack", Trade.CompartmentGap)
    CheckBlankScroll("loadoutCarryScroll")
    Drag("loadoutWarehouse_gold_ssd", "loadoutCell_rig_3_2_1", true, true)
    CheckPosition("rig", "gold_ssd", 3, 3, 2)
    CheckBackground("loadoutCarry_rig_1", "gold_ssd")
    CheckBackground("loadoutWarehouse_gold_ssd", "gold_ssd")
    Drag("loadoutCarry_rig_1", "loadoutCell_rig_2_3_1", false, true)
    CheckPosition("rig", "gold_ssd", 2, 2, 3)
    Click("loadoutWarehouse_gold_ssd"); Click("loadoutCell_rig_5_1_1")
    CheckPosition("rig", "gold_ssd", 5, 1, 4)
    local original = Inventory:GetSnapshot()
    Drag("loadoutWarehouse_documents", "loadoutCell_rig_1_1_1", true, false)
    assert(Equal(original, Inventory:GetSnapshot()), "跨袋失败仍移走仓库物资")
    Drag("loadoutWarehouse_gold_ssd", "loadoutCell_rig_5_1_1", false, false)
    assert(Equal(original, Inventory:GetSnapshot()), "已占格移动改变账户")
    Drag("loadoutWarehouse_gold_ssd", "loadoutSlot_rig", true)
    assert(Equal(original, Inventory:GetSnapshot()), "物资被装备图接受")
    Drag("loadoutWarehouse_gold", "loadoutCell_rig_1_2_1", true, true)
    CheckPosition("rig", "gold", 1, 1, 2)
    local after = Inventory:GetSnapshot()
    Loadout.Hide(); Loadout.Show()
    assert(Equal(after, Inventory:GetSnapshot()), "关闭重开自动重排")
    assert(Inventory:MoveMaterial("gold", "rig", "backpack", Position(1, 5, 1, true), 3))
    Loadout.Refresh()
    ScrollInto("loadoutGrid_backpack", "loadoutCarryScroll")
    Click("loadoutCarry_backpack_1"); Click("loadoutCell_backpack_1_3_5")
    local rotatedGold = CheckPosition("backpack", "gold", 1, 5, 3)
    assert(rotatedGold.width == 1 and rotatedGold.height == 2, "点击末列空位丢失旋转方向")
    Drag("loadoutCarry_backpack_1", "loadoutCell_backpack_1_6_3", false, true, { 2, 1, false })
    assert(CheckPosition("backpack", "gold", 1, 3, 6).width == 2, "触摸底行没有自动横放")
    Drag("loadoutCarry_backpack_1", "loadoutCell_backpack_1_5_5", true, true, { 1, 2, true }, {
        { id = "loadoutCell_backpack_1_6_3", shape = { 2, 1, false } },
        { id = "loadoutCell_backpack_1_5_5", shape = { 1, 2, true } },
    })
    assert(CheckPosition("backpack", "gold", 1, 5, 5).height == 2, "末列没有自动竖放")
    local art = Widget("loadoutCarry_backpack_1"):FindById("carryRotatedArt")
    assert(art, "物品图片未跟随占格旋转")
    art:Update(0); UI.Layout()
    assert(art:GetChildren()[1].props.rotate == 90, "图片旋转角度不正确")
    ScrollInto("loadoutGrid_pockets", "loadoutCarryScroll")
    assert(#Widget("loadoutGrid_pockets"):GetChildren() == 5, "口袋界面仍为一个连通袋")
    DropInPocketGap("loadoutWarehouse_gold_ssd", "loadout", true)
    DropInPocketGap("loadoutWarehouse_gold_ssd", "loadout", false)
    Click("loadoutWarehouse_gold_ssd"); Click("loadoutCell_pockets_5_1_1")
    CheckPosition("pockets", "gold_ssd", 5, 5, 1)
    Drag("loadoutCarry_pockets_1", "loadoutCell_pockets_2_1_1", false, true)
    CheckPosition("pockets", "gold_ssd", 2, 2, 1)
    assert(Inventory:MoveMaterial("gold_ssd", "pockets", "warehouse", nil, 1))
    local extra = Inventory:GetSnapshot(); extra.counts.gold_phone_satellite = 1
    assert(Inventory:Restore(extra)); Loadout.Refresh()
    local beforeFailure = Inventory:GetSnapshot()
    Drag("loadoutWarehouse_gold_phone_satellite", "loadoutCell_pockets_3_1_1", true, false)
    assert(Equal(beforeFailure, Inventory:GetSnapshot()), "双向都放不下时仍移动物资")
    ScrollInto("loadoutGrid_backpack", "loadoutCarryScroll")
    Click("loadoutCell_backpack_1_6_3")
    assert(CheckPosition("backpack", "gold_phone_satellite", 1, 3, 6).width == 2,
        "失败后点击空格没有重新自动判向")
    assert(Inventory:MoveMaterial("gold_phone_satellite", "backpack", "warehouse", nil, 2))
    assert(Inventory:MoveMaterial("gold_ssd", "warehouse", "backpack", Position(1, 3, 3)))
    Loadout.Refresh()
    ScrollInto("loadoutGrid_backpack", "loadoutCarryScroll")
    -- [电话电话] / [SSD 空]：竖放撞到 SSD，横向空隙可放；不能只检查袋型尺寸。
    Drag("loadoutWarehouse_gold_phone_satellite", "loadoutCell_backpack_1_2_3", true, true, { 2, 1, true })
    assert(CheckPosition("backpack", "gold_phone_satellite", 1, 3, 2).width == 2,
        "物资占格阻挡没有触发自动横放")
    Drag("loadoutCarry_backpack_3", "loadoutCell_backpack_1_5_4", false, true, { 1, 2, false })
    assert(CheckPosition("backpack", "gold_phone_satellite", 1, 4, 5).height == 2,
        "横放遇到右侧金条没有自动竖放")
    assert(Inventory:MoveMaterial("gold_phone_satellite", "backpack", "warehouse", nil, 3))
    assert(Inventory:MoveMaterial("gold_ssd", "backpack", "warehouse", nil, 2))
    Loadout.Refresh()
    assert(not UI.GetRoot():FindById("loadoutRotate"), "整备界面仍显示手动旋转按钮")
    ScrollInto("loadoutGrid_rig", "loadoutCarryScroll")
    print("[携行格位验证] 整备鼠标/触摸自动横竖、阻挡换向、失败点击重试和独立口袋通过")
end)

V.atFrame(20, function()
    Loadout.Hide()
    Session.Begin("鹰嘴坝区", "普通", 45)
    local chest = Session.GetLoot(1)
    chest.entries = {
        { token = "carry-test-one", id = "gold_ssd", column = 1, row = 1, width = 1, height = 1,
            taken = false, found = true, searchProgress = 1 },
        { token = "carry-test-two", id = "documents", column = 3, row = 1, width = 2, height = 2,
            taken = false, found = true, searchProgress = 1 },
        { token = "carry-test-three", id = "gold", column = 6, row = 1, width = 2, height = 1,
            taken = false, found = true, searchProgress = 1 },
        { token = "carry-test-four", id = "gold", column = 1, row = 4, width = 2, height = 1,
            taken = false, found = true, searchProgress = 1 },
        { token = "carry-test-five", id = "gold_phone_satellite", column = 4, row = 4, width = 1, height = 2,
            taken = false, found = true, searchProgress = 1 },
        { token = "carry-test-six", id = "gold_phone_satellite", column = 6, row = 4, width = 1, height = 2,
            taken = false, found = true, searchProgress = 1 },
    }
    assert(Loot.Show(1))
    CheckCompartmentGaps("lootCarryGrid_rig", Trade.CompartmentGap)
    CheckCompartmentGaps("lootCarryGrid_pockets", Trade.CompartmentGap)
    CheckCompartmentGaps("lootCarryGrid_backpack", Trade.CompartmentGap)
    DropInPocketGap("lootEntry_carry-test-one", "loot", true)
    DropInPocketGap("lootEntry_carry-test-one", "loot", false)
    print("[分袋间隙验证] 整备与搜刮独立袋间隔、袋内连通、鼠标/触摸缝隙松手保护通过")
    CheckBlankScroll("lootCarryScroll")
    ScrollInto("lootCarryGrid_rig", "lootCarryScroll")
    for _, id in ipairs({ "lootTarget_backpack_1", "lootTarget_rig_3", "lootCarryCell_rig_3_1_1" }) do
        local r = Widget(id):GetAbsoluteLayoutForHitTest()
        print("[格位边界] " .. id .. " " .. r.x .. "," .. r.y .. "," .. r.w .. "," .. r.h)
    end
    Drag("lootEntry_carry-test-one", "lootCarryCell_rig_3_1_1", false, true)
    Loot.Update(0)
    assert(chest.entries[1].taken, "指定胸挂空格没有收取箱内实物")
    CheckPosition("rig", "gold_ssd", 3, 3, 1)
    ScrollInto("lootCarryGrid_rig", "lootCarryScroll")
    local sourceIndex = 0
    for index, p in ipairs(Inventory:GetPlacements("rig")) do
        if p.id == "gold_ssd" and p.compartment == 3 then sourceIndex = index end
    end
    local oldCard = "lootCarryItem_rig_" .. sourceIndex
    Drag(oldCard, "lootCarryCell_rig_5_2_2", true, true)
    local pendingSnapshot = Inventory:GetSnapshot()
    Click(oldCard)
    assert(Equal(pendingSnapshot, Inventory:GetSnapshot()), "刷新前旧同类卡片误移动另一件")
    Loot.Update(0)
    CheckPosition("rig", "gold_ssd", 5, 2, 5)
    ScrollInto("lootCarryGrid_rig", "lootCarryScroll")
    local before = Inventory:GetSnapshot()
    Drag("lootEntry_carry-test-two", "lootCarryCell_rig_1_1_1", true, false)
    Loot.Update(0)
    assert(not chest.entries[2].taken and Equal(before, Inventory:GetSnapshot()), "不可放置仍扣箱内实物")
    -- 失败拖拽仍保留选中，下一次独立点空格应能直接重试。
    Click("lootCarryCell_rig_6_1_1")
    Loot.Update(0)
    assert(chest.entries[2].taken)
    CheckPosition("rig", "documents", 6, 3, 4)
    ScrollInto("lootCarryGrid_rig", "lootCarryScroll")
    Loot.Select("carry-test-four")
    Drag("lootEntry_carry-test-three", "lootCarryCell_rig_4_1_1", false, true, { 1, 2, true })
    Loot.Update(0)
    assert(chest.entries[3].taken and not chest.entries[4].taken
        and CheckPosition("rig", "gold", 4, 4, 1).height == 2,
        "搜刮触摸没有自动竖放，或扣除了同类其他实物")
    local index = #Inventory:GetPlacements("rig")
    assert(Inventory:MoveMaterial("gold", "rig", "backpack", Position(1, 1, 1, true), index))
    Loot.Update(0)
    ScrollInto("lootCarryGrid_backpack", "lootCarryScroll")
    Drag("lootCarryItem_backpack_2", "lootCarryCell_backpack_1_6_3", true, true, { 2, 1, false })
    Loot.Update(0)
    assert(CheckPosition("backpack", "gold", 1, 3, 6).width == 2, "行动背包没有自动横放")
    local beforeFailure = Inventory:GetSnapshot()
    ScrollInto("lootCarryGrid_pockets", "lootCarryScroll")
    Drag("lootEntry_carry-test-five", "lootCarryCell_pockets_3_1_1", false, false)
    Loot.Update(0)
    assert(not chest.entries[5].taken and Equal(beforeFailure, Inventory:GetSnapshot()),
        "双向放不下时改变账户或扣除了箱内物资")
    ScrollInto("lootCarryGrid_backpack", "lootCarryScroll")
    Click("lootCarryCell_backpack_1_6_1"); Loot.Update(0)
    assert(chest.entries[5].taken and not chest.entries[6].taken
        and CheckPosition("backpack", "gold_phone_satellite", 1, 1, 6).width == 2,
        "失败后点击底行没有自动横放，或同类token串用")
    ScrollInto("lootCarryGrid_backpack", "lootCarryScroll")
    Drag("lootEntry_carry-test-six", "lootCarryCell_backpack_1_3_5", true, true, { 1, 2, false })
    Loot.Update(0)
    assert(chest.entries[6].taken and CheckPosition("backpack", "gold_phone_satellite", 1, 5, 3).height == 2,
        "另一件同类物资继承旧token方向或最终落点变化")
    assert(not UI.GetRoot():FindById("lootRotate"), "搜刮界面仍显示手动旋转按钮")
    print("[携行格位验证] 搜刮自动横竖、内部移动、失败不扣箱和同类token隔离通过")
end)

V.atFrame(35, function()
    Loot.Hide(); Session.Extract()
    local fixture = Inventory.New(123456):GetSnapshot()
    fixture.counts.pack_gt5, fixture.equipped.backpack = 1, "pack_gt5"
    fixture.counts.red_gpu, fixture.counts.gold_phone_satellite, fixture.counts.gold_ssd = 2, 1, 1
    assert(Inventory:Restore(fixture))
    assert(Inventory:MoveMaterial("red_gpu", "warehouse", "backpack", Position(1, 1, 1)))
    assert(Inventory:MoveMaterial("red_gpu", "warehouse", "backpack", Position(1, 3, 1)))
    assert(Inventory:MoveMaterial("gold_phone_satellite", "warehouse", "backpack", Position(1, 5, 1)))
    assert(Inventory:MoveMaterial("gold_ssd", "warehouse", "pockets", Position(1, 1, 1)))
    Session.Begin("鹰嘴坝区", "普通", 66)
    local chest = Session.GetLoot(1)
    chest.entries = { { token = "put-unknown", id = "gold_ssd", column = 7, row = 2, width = 1, height = 1,
        taken = false, found = false, searchProgress = 0 } }
    assert(Loot.Show(1))
    CheckBackground("lootCarryItem_backpack_1", "red_gpu")
    CheckBackground("lootCarryItem_backpack_2", "red_gpu")
    local before, count = Inventory:GetSnapshot(), #chest.entries
    assert(not Session.CanPutLoot(1, "red_gpu", "backpack", 1, Position(1, 7, 2)))
    assert(not Session.PutLoot(1, "red_gpu", "warehouse", nil, Position(1, 1, 4)))
    Inventory.storageEnabled, Inventory.storageBlocked = true, true
    assert(not Session.PutLoot(1, "red_gpu", "backpack", 1, Position(1, 1, 4)))
    assert(Equal(before, Inventory:GetSnapshot()) and #chest.entries == count, "退回失败提前扣了物资或追加箱内实物")
    Inventory.storageEnabled, Inventory.storageBlocked = false, false
    ReturnStorageTests(chest)
    local originalEntries = chest.entries
    chest.entries = {}
    for row = 1, chest.rows do
        for column = 1, chest.columns do
            chest.entries[#chest.entries + 1] = { token = "full_" .. row .. "_" .. column, id = "gold_ssd",
                column = column, row = row, width = 1, height = 1, taken = false, found = false, searchProgress = 0 }
        end
    end
    assert(not Session.PutLoot(1, "red_gpu", "backpack", 1) and Equal(before, Inventory:GetSnapshot())
        and #chest.entries == chest.rows * chest.columns, "满箱退回仍扣物或覆盖未知实物")
    chest.entries = originalEntries
    -- 松手前库存变更：旧 A 卡片的 index 1 此时指向 B，必须拒绝旧卡片点击。
    ScrollInto("lootCarryGrid_backpack", "lootCarryScroll")
    UI.Layout(); Gesture.Reset()
    local oldCard = Widget("lootCarryItem_backpack_1"):GetAbsoluteLayoutForHitTest()
    local scale = UI.GetScale()
    local x, y = (oldCard.x + oldCard.w / 2) * scale, (oldCard.y + oldCard.h / 2) * scale
    UI.HandleMouseDown(x, y, MOUSEB_LEFT)
    assert(Inventory:MoveMaterial("red_gpu", "backpack", "backpack", Position(1, 1, 3), 1))
    local changed = Inventory:GetSnapshot()
    UI.HandleMouseUp(x, y, MOUSEB_LEFT)
    ScrollInto("lootChestCell_4_1", "lootChestScroll")
    Click("lootChestCell_4_1")
    assert(Equal(changed, Inventory:GetSnapshot()) and #chest.entries == count,
        "过期卡片单击退回了另一件同类物资")
    assert(Inventory:Restore(before)); Loot.Refresh()
    ScrollInto("lootCarryGrid_backpack", "lootCarryScroll")
    -- 二指松开不得提交主指针；取消主拖拽必须保留源物资和场景箱。
    UI.Layout(); Gesture.Reset()
    local card = Widget("lootCarryItem_backpack_2"):GetAbsoluteLayoutForHitTest()
    ScrollInto("lootChestCell_8_1", "lootChestScroll")
    local target = Widget("lootChestCell_8_1"):GetAbsoluteLayoutForHitTest()
    x, y = (card.x + card.w * 0.2) * scale, (card.y + card.h * 0.2) * scale
    local tx, ty = (target.x + target.w * 0.2) * scale, (target.y + target.h * 0.2) * scale
    UI.HandleTouchBegin(81, x, y, 1); UI.HandleTouchMove(81, tx, ty, 1)
    UI.HandleTouchBegin(82, tx, ty, 1); UI.HandleTouchEnd(82, tx, ty)
    assert(Equal(before, Inventory:GetSnapshot()) and #chest.entries == count, "副指针提前提交了退回")
    Loot.HandleKey(KEY_ESCAPE); UI.HandleTouchEnd(81, tx, ty)
    assert(Equal(before, Inventory:GetSnapshot()) and #chest.entries == count, "取消退回仍转移物资")
    ScrollInto("lootCarryGrid_backpack", "lootCarryScroll")
    ScrollInto("lootChestCell_8_1", "lootChestScroll")
    Drag("lootCarryItem_backpack_2", "lootChestCell_8_1", true, true, { 2, 1, false })
    Loot.Update(0)
    assert(Inventory:GetCount("red_gpu") == 1 and Inventory:GetBalance() == 123456 and #chest.entries == count + 1)
    assert(CheckPosition("backpack", "red_gpu", 1, 1, 1), "退回第二件挪走了第一件")
    local deposited = chest.entries[#chest.entries]
    assert(deposited.id == "red_gpu" and deposited.column == 1 and deposited.row == 8 and deposited.found)
    CheckBackground("lootEntry_" .. deposited.token, "red_gpu")
    local stale = Inventory:GetRevision() - 1
    before = Inventory:GetSnapshot()
    assert(not Session.PutLoot(1, "red_gpu", "backpack", 1, Position(1, 4, 4), stale)
        and Equal(before, Inventory:GetSnapshot()), "过期拖拽错误移除了另一件同类物资")
    -- 触摸退回到箱底行自动横放；原仓库数量始终不变。
    ScrollInto("lootChestCell_8_4", "lootChestScroll")
    Drag("lootCarryItem_backpack_2", "lootChestCell_8_4", false, true, { 2, 1, true })
    Loot.Update(0)
    local phone = chest.entries[#chest.entries]
    assert(phone.id == "gold_phone_satellite" and phone.width == 2 and phone.height == 1 and phone.row == 8)
    assert(Inventory:GetCount(phone.id) == 0 and Inventory:GetWarehouseCount(phone.id) == 0)
    -- 先选再点空位也支持退回，未知实物仍占格。
    ScrollInto("lootCarryGrid_pockets", "lootCarryScroll")
    Click("lootCarryItem_pockets_1")
    ScrollInto("lootChestCell_3_5", "lootChestScroll")
    Click("lootChestCell_3_5"); Loot.Update(0)
    assert(Inventory:GetCount("gold_ssd") == 0 and chest.entries[#chest.entries].row == 3)
    local returnedSsd = chest.entries[#chest.entries].token
    Loot.Hide(); assert(Loot.Show(1))
    assert(Session.GetLoot(1) == chest and #chest.entries == count + 3, "重开保险箱丢失退回位置")
    -- 旧携带物资放回再取不产生本局收益；循环不会刷数量和结算价值。
    assert(Session.TakeLoot(1, deposited.token, "backpack", Position(1, 3, 1)))
    assert(not Session.TakeLoot(1, deposited.token, "backpack"))
    assert(Session.PutLoot(1, "red_gpu", "backpack", 2, Position(1, 1, 4)))
    local retry = chest.entries[#chest.entries]
    assert(retry.token ~= deposited.token and Session.TakeLoot(1, retry.token, "backpack", Position(1, 3, 1)))
    local other = Session.GetLoot(2)
    other.entries = { { token = "net-earned", id = "gold_ssd", column = 1, row = 1, width = 1, height = 1,
        taken = false, found = true, searchProgress = 1 } }
    assert(Session.TakeLoot(2, "net-earned", "pockets", Position(2, 2, 1)))
    assert(Session.PutLoot(2, "gold_ssd", "pockets", 1, Position(1, 3, 3)))
    assert(not Session.TakeLoot(2, "net-earned", "pockets"))
    assert(Session.TakeLoot(2, other.entries[#other.entries].token, "pockets", Position(2, 2, 1)))
    -- SSD 出发自带一件且已放回；先取回旧资产抵消 -1，再检查新搜获的净收益 +1。
    assert(Session.TakeLoot(1, returnedSsd, "pockets", Position(1, 1, 1)))
    local report = Session.Extract()
    assert(report.materialValue == Inventory:GetItem("gold_ssd").price and Inventory:GetCount("red_gpu") == 2,
        "新搜获/旧物资拿放循环虚增数量或收益")
    Loot.Hide()
    print("[箱内退回] 鼠标/触摸、同类第二件、自动横放、未知占格、失败原子性、重开和净收益通过")
end)

V.atFrame(60, function()
    local fixture = Inventory.New(123456):GetSnapshot()
    fixture.counts.red_gpu, fixture.counts.gold_phone_satellite, fixture.counts.gold_ssd = 2, 1, 1
    assert(Inventory:Restore(fixture))
    Trade.Show(); Trade.SelectTab("sell"); UI.Layout()
    CheckBackground("tradeItem_red_gpu", "red_gpu")
    CheckBackground("tradeItem_gold_ssd", "gold_ssd")
    local function EdgeScroll(steps, dt)
        local scroll = Widget("tradeList") --[[@as ScrollView]]
        scroll:SetScroll(0, 0); UI.Layout(); Gesture.Reset()
        local card = Widget("tradeItem_red_gpu"):GetAbsoluteLayoutForHitTest()
        local view = scroll:GetAbsoluteLayoutForHitTest()
        local scale = UI.GetScale()
        local x, y = (card.x + card.w * 0.2) * scale, (card.y + card.h * 0.2) * scale
        local tx, ty = (view.x + view.w / 2) * scale, (view.y + view.h - 8) * scale
        local before = Inventory:GetSnapshot()
        UI.HandleMouseDown(x, y, MOUSEB_LEFT); UI.HandleMouseMove(tx, ty)
        for _ = 1, steps do Trade.Update(dt) end
        local _, offset = scroll:GetScroll()
        Trade.HandleKey(KEY_ESCAPE); UI.HandleMouseUp(tx, ty, MOUSEB_LEFT)
        assert(Equal(before, Inventory:GetSnapshot()), "取消仓库边缘滚动仍保存了物资位置")
        scroll:SetScroll(0, 0); UI.Layout()
        return offset
    end
    local slow, fast = EdgeScroll(4, 1 / 32), EdgeScroll(16, 1 / 128)
    assert(slow > 0 and math.abs(slow - fast) < 1, "仓库边缘滚动速度仍随帧率变化")
    local function WarehouseDrag(id, row, column, mouse)
        local card = Widget("tradeItem_" .. id)
        local cell = Widget("tradeWarehouseCell_" .. row .. "_" .. column)
        UI.Layout(); Gesture.Reset()
        local a, b = card:GetAbsoluteLayoutForHitTest(), cell:GetAbsoluteLayoutForHitTest()
        local scale = UI.GetScale()
        local x, y = (a.x + a.w * 0.2) * scale, (a.y + a.h * 0.2) * scale
        local tx, ty = (b.x + b.w * 0.2) * scale, (b.y + b.h * 0.2) * scale
        if mouse then UI.HandleMouseDown(x, y, MOUSEB_LEFT) else UI.HandleTouchBegin(75, x, y, 1) end
        for i = 1, 6 do
            local px, py = x + (tx - x) * i / 6, y + (ty - y) * i / 6
            if mouse then UI.HandleMouseMove(px, py) else UI.HandleTouchMove(75, px, py, 1) end
        end
        assert(Widget("tradeWarehouseCarryPreview"):IsVisible(), "交易仓库拖拽没有落点预览")
        assert(Widget("tradeWarehouseCarryPreview").props.borderColor[1] == 72)
        if mouse then UI.HandleMouseUp(tx, ty, MOUSEB_LEFT) else UI.HandleTouchEnd(75, tx, ty) end
        Trade.Update(); UI.Layout()
        local position = Inventory:GetMaterialWarehouseLayout()[id]
        assert(position.column == column and position.row == row, "交易仓库未保存拖拽指定位置")
        CheckBackground("tradeItem_" .. id, id)
    end
    WarehouseDrag("red_gpu", 6, 3, true)
    WarehouseDrag("red_gpu", 8, 4, false)
    local before = Inventory:GetSnapshot()
    Trade.Back(); Trade.Show()
    assert(Equal(before, Inventory:GetSnapshot()) and Inventory:GetMaterialWarehouseLayout().red_gpu.row == 8,
        "交易仓库重开丢失自由摆放")
    Click("tradeWarehouseSort"); Trade.Update()
    assert(Equal(before.counts, Inventory:GetSnapshot().counts) and before.balance == Inventory:GetBalance(),
        "仓库整理改变数量或余额")
    assert(Inventory:GetMaterialWarehouseLayout().red_gpu.row == 1, "整理按钮未实际保存排序")
    Trade.Back()
    print("[交易仓库交互] 鼠标/触摸自由摆放、品质底色、重开位置和一键整理通过")
end)

V.atFrame(85, function()
    Trade.Back(); Loot.Hide(); Loadout.Hide()
    local fixture = Inventory.New(123456):GetSnapshot()
    fixture.counts.pack_gt5, fixture.equipped.backpack = 1, "pack_gt5"
    fixture.counts.gold_ssd, fixture.counts.red_gpu, fixture.counts.gold_phone_satellite = 2, 1, 1
    fixture.counts.red_radar, fixture.counts.red_disk_array, fixture.counts.red_blade_server = 1, 1, 1
    fixture.warehouseLayout = { gold_ssd = { column = 1, row = 1 }, red_gpu = { column = 2, row = 1 },
        gold_phone_satellite = { column = 4, row = 1 }, red_radar = { column = 1, row = 3 },
        red_disk_array = { column = 4, row = 3 }, red_blade_server = { column = 1, row = 6 } }
    assert(Inventory:Restore(fixture)); Loadout.Show(); Loadout.SetFilter("material"); UI.Layout()
    local cell = Widget("loadoutWarehouseCell_1_1").props.width
    for id, position in pairs(Inventory:GetWarehouseLayout()) do
        local w, h = Inventory:GetWarehouseFootprint(id)
        local card = Widget("loadoutWarehouse_" .. id)
        assert(card.props.width == (position.rotated and h or w) * cell - 2
            and card.props.height == (position.rotated and w or h) * cell - 2, "整备仓库卡片没有实际占格：" .. id)
        CheckBackground("loadoutWarehouse_" .. id, id)
    end
    local function Move(from, row, column, mouse, valid, shape)
        ScrollInto(from, from:find("loadoutCarry_", 1, true) == 1 and "loadoutCarryScroll" or "loadoutWarehouseScroll")
        UI.Layout(); Gesture.Reset()
        local a = Widget(from):GetAbsoluteLayoutForHitTest()
        local scale = UI.GetScale()
        local x, y = (a.x + a.w * 0.2) * scale, (a.y + a.h * 0.2) * scale
        if mouse then UI.HandleMouseDown(x, y, MOUSEB_LEFT) else UI.HandleTouchBegin(91, x, y, 1) end
        -- 受控滚动暴露边界行；抓取比例保持不变，落点必须使用滚动后的内容原点。
        ScrollInto("loadoutWarehouseCell_" .. row .. "_" .. column, "loadoutWarehouseScroll")
        local b = Widget("loadoutWarehouseCell_" .. row .. "_" .. column):GetAbsoluteLayoutForHitTest()
        local tx, ty = (b.x + b.w * 0.2) * scale, (b.y + b.h * 0.2) * scale
        for step = 1, 6 do
            local px, py = x + (tx - x) * step / 6, y + (ty - y) * step / 6
            if mouse then UI.HandleMouseMove(px, py) else UI.HandleTouchMove(91, px, py, 1) end
        end
        local preview = Widget("loadoutWarehousePreview")
        assert(preview:IsVisible() and preview.props.borderColor[1] == (valid and 72 or 255))
        assert(preview.props.width == shape[1] * cell and preview.props.height == shape[2] * cell,
            "真实物资仓库预览仍为固定2×2")
        if mouse then UI.HandleMouseUp(tx, ty, MOUSEB_LEFT) else UI.HandleTouchEnd(91, tx, ty) end
    end
    -- 仓库随视口高度增减行数，边界旋转用实际末行，不硬编码为第十一行。
    local lastRow = math.floor(Widget("loadoutWarehouseGrid").props.height / cell)
    Move("loadoutWarehouse_gold_phone_satellite", lastRow, 6, true, true, { 2, 1 })
    local phone = Inventory:GetWarehouseLayout().gold_phone_satellite
    assert(phone.column == 6 and phone.row == lastRow and phone.rotated, "仓库末行没有自动横放并保存")
    local card = Widget("loadoutWarehouse_gold_phone_satellite")
    assert(card.props.width == 2 * cell - 2 and card.props.height == cell - 2 and card:FindById("carryRotatedArt"))
    Move("loadoutWarehouse_red_gpu", 9, 8, false, true, { 1, 2 })
    local gpu = Inventory:GetWarehouseLayout().red_gpu
    assert(gpu.column == 8 and gpu.row == 9 and gpu.rotated, "仓库末列没有自动竖放")
    local before = Inventory:GetSnapshot()
    Move("loadoutWarehouse_gold_ssd", 4, 2, true, false, { 1, 1 })
    assert(Equal(before, Inventory:GetSnapshot()), "占用落点移动了单格物资")
    assert(Inventory:MoveMaterial("gold_ssd", "warehouse", "backpack", Position(1, 1, 1)))
    Loadout.Refresh(); ScrollInto("loadoutGrid_backpack", "loadoutCarryScroll")
    Move("loadoutCarry_backpack_1", 10, 6, false, true, { 1, 1 })
    assert(Inventory:GetWarehouseCount("gold_ssd") == 2 and Inventory:GetWarehouseLayout().gold_ssd.column == 6
        and Inventory:GetWarehouseLayout().gold_ssd.row == 10, "随身回库没有保存真实预览落点")
    Loadout.Hide(); Loadout.Show(); Loadout.SetFilter("material")
    assert(Inventory:GetWarehouseLayout().red_gpu.rotated and Inventory:GetWarehouseLayout().gold_phone_satellite.rotated)
    print("[整备真实占格交互] 卡片尺寸、鼠标/触摸自动转向、红绿预览、回库和重开方向通过")
end)

V.atFrame(100, function()
    Loot.Hide(); Loadout.Hide(); Session.Extract()
    local fixture = Inventory.New(123456):GetSnapshot()
    fixture.counts.pack_ga, fixture.equipped.backpack = 1, "pack_ga"
    fixture.counts.gold_phone_satellite, fixture.counts.gold_ssd, fixture.counts.red_gpu = 2, 2, 1
    assert(Inventory:Restore(fixture))
    assert(Inventory:MoveMaterial("gold_phone_satellite", "warehouse", "backpack", Position(1, 1, 1, true)))
    assert(Inventory:MoveMaterial("gold_phone_satellite", "warehouse", "backpack", Position(1, 4, 1, false)))
    assert(Inventory:MoveMaterial("gold_ssd", "warehouse", "pockets", Position(1, 1, 1)))
    assert(Inventory:MoveMaterial("gold_ssd", "warehouse", "pockets", Position(3, 3, 1)))
    assert(Inventory:MoveMaterial("red_gpu", "warehouse", "backpack", Position(1, 1, 3)))
    Session.Begin("鹰嘴坝区", "普通", 45)
    assert(Loot.ShowInventory())
    UI.Layout()
    local first, last
    for i = 1, 5 do
        local pocket = Widget("lootTarget_pockets_" .. i):GetAbsoluteLayoutForHitTest()
        if last then assert(pocket.x > last, "口袋单格之间没有分隔") end
        first, last = first or pocket.x, pocket.x + pocket.w
    end
    assert(not UI.GetRoot():FindById("lootRotate"), "行动背包仍要求手动旋转")
    local w, h = UI.GetViewportSize()
    assert(first >= 0 and last <= w and h > 0, "五个独立口袋超出画面")
    print("[自动摆放画面] 卫星电话横放/竖放，五个独立口袋，无手动旋转按钮")
end)

V.atFrame(125, function()
    Loot.Hide(); Loadout.Hide(); Session.Extract()
    local fixture = Inventory.New(123456):GetSnapshot()
    fixture.counts.pack_gt5, fixture.equipped.backpack = 1, "pack_gt5"
    fixture.counts.gold_ssd, fixture.counts.red_gpu, fixture.counts.gold_phone_satellite = 2, 1, 1
    fixture.counts.red_radar, fixture.counts.red_disk_array, fixture.counts.red_blade_server = 1, 1, 1
    fixture.warehouseLayout = { gold_ssd = { column = 1, row = 1 }, red_gpu = { column = 2, row = 1 },
        gold_phone_satellite = { column = 4, row = 1 }, red_radar = { column = 1, row = 3 },
        red_disk_array = { column = 4, row = 3 }, red_blade_server = { column = 1, row = 6 } }
    assert(Inventory:Restore(fixture)); Loadout.Show(); Loadout.SetFilter("material")
    local scroll = Widget("loadoutWarehouseScroll") --[[@as ScrollView]]
    scroll:ScrollToTop(); UI.Layout()
    print("[真实占格截图] SSD 1×1、显卡 2×1、电话 1×2、雷达 3×3、磁盘 4×3、服务器 3×4")
end)

V.atFrame(135, function()
    local scroll = Widget("loadoutWarehouseScroll") --[[@as ScrollView]]
    scroll:ScrollToBottom(); UI.Layout()
end)

V.atFrame(150, function()
    Loot.Hide(); Loadout.Hide(); Session.Extract()
    Inventory.storageEnabled = false
    assert(Inventory:Restore(saved)); Inventory.storageEnabled = storage
    print("[携行格位验证] 全部通过，已恢复玩家原账户")
    V.finish()
end)
