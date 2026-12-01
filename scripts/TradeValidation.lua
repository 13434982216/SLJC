-- 仅通过 -validate-test 运行：交易结算、真实触摸、奖励入库与页面隔离。
local UI = require("urhox-libs/UI")
local Gesture = require("urhox-libs/UI/Core/Gesture")
local TradeUI = require("TradeUI")
local LoadoutUI = require("LoadoutUI")
local Inventory = require("TradeInventory")
local DeploymentUI = require("DeploymentUI")
local LockGame = require("LockGame")
local Session = require("ActionSession")
local LootUI = require("LootUI")
local Catalog = require("LootCatalog")
local LootRoll = require("LootRoll")
local Data = require("DeploymentConfig")
---@type {atFrame: fun(frame: integer, callback: function), finish: fun()}
local V = _G["V"]
local purchaseId = "rig_gir"
local purchasePrice = Inventory:GetItem(purchaseId).price
local batchBalance = 100000 - Inventory:GetItem("pack_map").price * 2
local afterEquipment = Data.Balance - purchasePrice - Inventory:GetItem("pack_map").price
local afterReward = afterEquipment
local afterSale = afterReward + Inventory:GetItem("gold").price
local afterBatch = afterSale - Inventory:GetItem("pack_d2").price * 2
local originalSnapshot = Inventory:GetSnapshot()
local originalStorage = Inventory.storageEnabled
local originalStorageBlocked = Inventory.storageBlocked
local originalLastTrade = Inventory.lastTrade
local originalNew = LockGame.New
local originalGenerate = LootRoll.Generate
local warehouseSnapshot = {}
---@type table<string, string>
local rewardTokens = {}
---@type LockSession?
local captured = nil

-- 交易回归需要旧物资测试出售兼容；仅临时替换 Generate，不给生产随机池保底。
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
    assert(#ids > 2, "交易fixture缺少单格金色物资")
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
        assert(placed, "真实占格无法放入交易fixture：" .. id)
    end
    return result
end

local function Widget(id)
    local widget = UI.GetRoot():FindById(id)
    assert(widget, "控件不存在：" .. id)
    return widget
end

local function Click(id)
    UI.Layout()
    local r = Widget(id):GetAbsoluteLayoutForHitTest()
    assert(r.w > 0 and r.h > 0, "点击区域为空：" .. id)
    local scale = UI.GetScale()
    local x, y = (r.x + r.w / 2) * scale, (r.y + r.h / 2) * scale
    UI.HandleTouchBegin(9, x, y, 1)
    UI.HandleTouchEnd(9, x, y)
end

local function LabelText(id)
    local label = Widget(id) --[[@as Label]]
    return label:GetText()
end

local function SnapshotEqual(a, b)
    if type(a) ~= type(b) then return false end
    if type(a) ~= "table" then return a == b end
    for key, value in pairs(a) do if not SnapshotEqual(value, b[key]) then return false end end
    for key in pairs(b) do if a[key] == nil then return false end end
    return true
end

local function CheckFootprintMigration()
    local legacy = Inventory.New(123456):GetSnapshot()
    assert(legacy.version == 4 and legacy.footprintVersion == 3, "占格版本应独立为3，经济存档主版本仍为4")
    legacy.counts.pack_field, legacy.counts.red_supercomputer = 1, 4
    legacy.counts.gold, legacy.counts.documents = 2, 1
    legacy.equipped.backpack = "pack_field"
    legacy.pocketVersion = nil
    legacy.carry.backpack.red_supercomputer, legacy.carry.pockets.gold = 4, 2
    -- 旧4×4包：[SSSS]×4，四件旧2×2超算刚好16格；新3×3共36格必须整袋安全回库。
    -- 旧口袋长条金条迁移回库，不丢失数量或影响其他合法容器。
    local original = cjson.decode(cjson.encode(legacy))
    local migrated = Inventory.New(0)
    for _, footprintVersion in ipairs({ false, 1 }) do
        local source = cjson.decode(cjson.encode(original))
        source.footprintVersion = footprintVersion or nil
        local unchanged = cjson.decode(cjson.encode(source))
        assert(migrated:Restore(source), "旧占格有效布局无法迁移")
        assert(migrated:GetBalance() == 123456 and migrated:GetCount("red_supercomputer") == 4
            and migrated:GetWarehouseCount("red_supercomputer") == 4 and next(migrated.carry.backpack) == nil
            and (migrated.carry.pockets.gold or 0) == 0 and migrated:GetCount("gold") == 2
            and migrated:GetWarehouseCount("gold") == 2
            and migrated:GetWarehouseCount("documents") == 1 and migrated:GetEquipped("backpack").id == "pack_field",
            "扩大的真实占格未整袋回库，或迁移丢物/改钱/影响其他容器")
        assert(migrated:GetSnapshot().version == 4 and migrated:GetSnapshot().footprintVersion == 3
            and SnapshotEqual(source, unchanged), "迁移未写新版占格标记或改动输入快照")
    end
    local stable = migrated:GetSnapshot()
    -- 新占格快照不享受旧迁移兜底；未知版本、总数不足、旧本来就超袋均需原子拒绝。
    assert(not migrated:Restore(original) and SnapshotEqual(stable, migrated:GetSnapshot()), "新版满包被当旧布局放宽")
    for _, version in ipairs({ 0, 4, "3" }) do
        local invalid = cjson.decode(cjson.encode(stable)); invalid.footprintVersion = version
        assert(not migrated:Restore(invalid) and SnapshotEqual(stable, migrated:GetSnapshot()), "非法占格版本未原子拒绝")
    end
    local invalid = cjson.decode(cjson.encode(original))
    invalid.footprintVersion = nil; invalid.counts.red_supercomputer = 3
    assert(not migrated:Restore(invalid) and SnapshotEqual(stable, migrated:GetSnapshot()), "旧携行数量超过持有量仍迁移")
    invalid.counts.red_supercomputer, invalid.carry.backpack.red_supercomputer = 5, 5
    assert(not migrated:Restore(invalid) and SnapshotEqual(stable, migrated:GetSnapshot()), "旧2×2五件本来超4×4包仍回库放宽")
    local valid = cjson.decode(cjson.encode(original))
    valid.footprintVersion = 1; valid.counts.red_supercomputer, valid.carry.backpack.red_supercomputer = 1, 1
    assert(migrated:Restore(valid) and migrated.carry.backpack.red_supercomputer == 1
        and migrated:GetWarehouseCount("red_supercomputer") == 0, "仍可排入新尺寸的旧布局也被错误清袋")
    local modern = migrated:GetSnapshot()
    assert(modern.footprintVersion == 3 and migrated:Restore(cjson.decode(cjson.encode(modern)))
        and SnapshotEqual(modern, migrated:GetSnapshot()), "迁移后新版往返不稳定")
    -- 版本2旧包：[太阳][太阳][太阳][太阳]，每件旧2×1；新4×2共32格，16格包必须安全回库。
    local supply = Inventory.New(654321):GetSnapshot()
    supply.footprintVersion = 2
    supply.counts.pack_field, supply.equipped.backpack = 1, "pack_field"
    supply.counts.blue_solar_panel, supply.carry.backpack.blue_solar_panel = 4, 4
    supply.counts.green_circuit_board, supply.carry.pockets.green_circuit_board = 1, 1
    supply.carryLayout.pockets = { { id = "green_circuit_board", column = 3, row = 1, width = 1, height = 1, compartment = 3 } }
    local originalSupply = cjson.decode(cjson.encode(supply))
    assert(migrated:Restore(supply) and migrated:GetBalance() == 654321
        and migrated:GetCount("blue_solar_panel") == 4 and migrated:GetWarehouseCount("blue_solar_panel") == 4
        and next(migrated.carry.backpack) == nil and migrated:GetPlacements("pockets")[1].column == 3
        and SnapshotEqual(supply, originalSupply), "版本2扩大的物资未安全回库、改变其他袋位或改动输入")
    local supplyStable = migrated:GetSnapshot()
    local badSupply = cjson.decode(cjson.encode(originalSupply))
    badSupply.counts.blue_solar_panel, badSupply.carry.backpack.blue_solar_panel = 9, 9
    assert(not migrated:Restore(badSupply) and SnapshotEqual(supplyStable, migrated:GetSnapshot()), "旧2×1太阳能板原本超过包容量仍被迁移")
    badSupply = cjson.decode(cjson.encode(originalSupply)); badSupply.counts.blue_solar_panel = 3
    assert(not migrated:Restore(badSupply) and SnapshotEqual(supplyStable, migrated:GetSnapshot()), "版本2迁移接受未持有物资")
    badSupply = cjson.decode(cjson.encode(originalSupply)); badSupply.footprintVersion = 3
    assert(not migrated:Restore(badSupply) and SnapshotEqual(supplyStable, migrated:GetSnapshot()), "新版超容量账户借旧占格回库兜底")
    -- 仍能放下的旧物资保留持有量和合法位置；新4×2太阳能板与旧SSD重叠时重新装箱。
    supply.counts.blue_solar_panel, supply.carry.backpack.blue_solar_panel = 1, 1
    supply.counts.gold_ssd, supply.carry.backpack.gold_ssd = 1, 1
    supply.carryLayout.backpack = {
        { id = "blue_solar_panel", column = 1, row = 1, width = 2, height = 1, compartment = 1 },
        { id = "gold_ssd", column = 3, row = 1, width = 1, height = 1, compartment = 1 },
    }
    assert(migrated:Restore(supply) and migrated.carry.backpack.blue_solar_panel == 1
        and migrated.carry.backpack.gold_ssd == 1 and migrated:GetWarehouseCount("blue_solar_panel") == 0,
        "仍有空间的版本2物资被错误清空或丢失")
    local area, ssdStayed = 0, false
    for _, p in ipairs(migrated:GetPlacements("backpack")) do
        area = area + p.width * p.height
        if p.id == "gold_ssd" then ssdStayed = p.column == 3 and p.row == 1 end
    end
    assert(area == 9 and ssdStayed, "版本2迁移仍用暂定尺寸或扩大物资挤走无关物品")
    modern = migrated:GetSnapshot()
    assert(migrated:Restore(cjson.decode(cjson.encode(modern))) and SnapshotEqual(modern, migrated:GetSnapshot()), "版本2迁移后新版往返不幂等")
    -- 旧1×2热像仪可放两格安全箱；真实2×3必须回库，不能缩小或挤入口袋。
    local thermal = Inventory.New(12345):GetSnapshot()
    thermal.footprintVersion = 2
    thermal.counts.purple_thermal_imager, thermal.carry.safe.purple_thermal_imager = 1, 1
    thermal.counts.purple_damaged_thermal, thermal.carry.safe.purple_damaged_thermal = 1, 0
    assert(migrated:Restore(thermal) and migrated:GetWarehouseCount("purple_thermal_imager") == 1
        and next(migrated.carry.safe) == nil and migrated:GetBalance() == 12345, "旧安全箱中的热像仪扩大后丢失")
    assert(migrated:MoveMaterial("purple_damaged_thermal", "warehouse", "pockets"), "真实单格损坏热像仪不能收入独立口袋")
    badSupply = cjson.decode(cjson.encode(thermal))
    badSupply.carry.safe = {}; badSupply.carry.pockets.purple_thermal_imager = 1
    supplyStable = migrated:GetSnapshot()
    assert(not migrated:Restore(badSupply) and SnapshotEqual(supplyStable, migrated:GetSnapshot()), "旧多格热像仪非法口袋被迁移放宽")
    -- 版本2物品缩小后可沿用朝向；旧同类单格位置不移动，兼容ID仍保留旧尺寸。
    local smaller = Inventory.New(54321):GetSnapshot()
    smaller.footprintVersion = 2
    smaller.counts.pack_field, smaller.equipped.backpack = 1, "pack_field"
    smaller.counts.green_dvd_drive, smaller.carry.backpack.green_dvd_drive = 1, 1
    smaller.counts.green_circuit_board, smaller.carry.pockets.green_circuit_board = 1, 1
    smaller.carryLayout.backpack = { { id = "green_dvd_drive", column = 3, row = 3, width = 2, height = 1, compartment = 1 } }
    smaller.carryLayout.pockets = { { id = "green_circuit_board", column = 5, row = 1, width = 1, height = 1, compartment = 5 } }
    assert(migrated:Restore(smaller) and migrated.carry.backpack.green_dvd_drive == 1
        and migrated:GetPlacements("backpack")[1].width == 1 and migrated:GetPlacements("backpack")[1].column == 3
        and migrated:GetPlacements("backpack")[1].row == 3 and migrated:GetPlacements("pockets")[1].column == 5,
        "缩小物资未更新矩形或无关口袋位置被重排")
    smaller.counts.blue_medical_supplies = 1
    assert(migrated:Restore(smaller) and migrated:GetMaterialFootprint("blue_medical_supplies") == 1,
        "旧兼容ID被误转换或失去兼容")
    local _, oldHeight = migrated:GetMaterialFootprint("blue_medical_supplies")
    assert(oldHeight == 2, "旧兼容物资被错误标成新物资占格")
    -- D2主仓4×6，两件3×4服务器手动转为4×3叠放；自动贪心装箱失败不代表存档非法。
    local manual = Inventory.New(98765):GetSnapshot()
    manual.footprintVersion = 2
    manual.counts.pack_d2, manual.equipped.backpack = 1, "pack_d2"
    manual.counts.red_blade_server, manual.carry.backpack.red_blade_server = 2, 2
    manual.carryLayout.backpack = {
        { id = "red_blade_server", column = 1, row = 1, width = 4, height = 3, compartment = 1 },
        { id = "red_blade_server", column = 1, row = 4, width = 4, height = 3, compartment = 1 },
    }
    local manualInput = cjson.decode(cjson.encode(manual))
    assert(migrated:Restore(manual) and SnapshotEqual(manual.carryLayout.backpack, migrated:GetPlacements("backpack"))
        and SnapshotEqual(manualInput, manual) and migrated:GetBalance() == 98765, "合法旧旋转布局被贪心校验误拒绝或重排")
    local turned = Inventory.New(87654):GetSnapshot()
    turned.footprintVersion = 2
    turned.counts.pack_field, turned.equipped.backpack = 1, "pack_field"
    turned.counts.purple_thermal_imager, turned.carry.backpack.purple_thermal_imager = 1, 1
    turned.carryLayout.backpack = { { id = "purple_thermal_imager", column = 1, row = 1, width = 2, height = 1, compartment = 1 } }
    assert(migrated:Restore(turned) and migrated:GetPlacements("backpack")[1].width == 3
        and migrated:GetPlacements("backpack")[1].height == 2, "扩大后的热像仪丢失原有旋转方向")
    -- GA主仓5×4：4×3阵列和新4×2太阳能板需共同旋转为3×4、2×4，不能错误全袋回库。
    local repack = Inventory.New(112233):GetSnapshot()
    repack.footprintVersion = 2
    repack.counts.pack_ga, repack.equipped.backpack = 1, "pack_ga"
    repack.counts.red_disk_array, repack.carry.backpack.red_disk_array = 1, 1
    repack.counts.blue_solar_panel, repack.carry.backpack.blue_solar_panel = 1, 1
    repack.carryLayout.backpack = {
        { id = "red_disk_array", column = 1, row = 1, width = 4, height = 3, compartment = 1 },
        { id = "blue_solar_panel", column = 1, row = 4, width = 2, height = 1, compartment = 1 },
    }
    assert(migrated:Restore(repack) and #migrated:GetPlacements("backpack") == 2
        and migrated:GetWarehouseCount("blue_solar_panel") == 0 and migrated:GetWarehouseCount("red_disk_array") == 0,
        "可旋转排入的旧物资被错误整袋回库")
    -- GT1主仓5×5：四件新2×3热像仪必须混合旋转成风车，两种贪心均失败时继续精确重排。
    local pinwheel = Inventory.New(334455):GetSnapshot()
    pinwheel.footprintVersion = 2
    pinwheel.counts.pack_gt1, pinwheel.equipped.backpack = 1, "pack_gt1"
    pinwheel.counts.purple_thermal_imager, pinwheel.carry.backpack.purple_thermal_imager = 4, 4
    for i = 1, 4 do
        pinwheel.carryLayout.backpack[i] = { id = "purple_thermal_imager", column = i, row = 1, width = 1, height = 2, compartment = 1 }
    end
    assert(migrated:Restore(pinwheel) and #migrated:GetPlacements("backpack") == 4
        and migrated:GetWarehouseCount("purple_thermal_imager") == 0, "混合旋转可放下的四热像仪被错误回库")
    modern = migrated:GetSnapshot()
    assert(migrated:Restore(cjson.decode(cjson.encode(modern))) and SnapshotEqual(modern, migrated:GetSnapshot()), "精确重排后新版往返不幂等")
    print("[交易验证] 占格版本1/2→3、扩大回库、重排、缩小、位置保持及原子拒绝通过")
end

local function TakeByDoubleTouch(id)
    local cardId = "lootEntry_" .. rewardTokens[id]
    local scroll = Widget("lootChestScroll") --[[@as ScrollView]]
    UI.Layout(); scroll:UpdateContentSize()
    local r, viewport = Widget(cardId):GetAbsoluteLayoutForHitTest(), scroll:GetAbsoluteLayoutForHitTest()
    local sx, sy = scroll:GetScroll()
    local dx = r.x < viewport.x and r.x - viewport.x
        or r.x + r.w > viewport.x + viewport.w and r.x + r.w - viewport.x - viewport.w or 0
    local dy = r.y < viewport.y and r.y - viewport.y
        or r.y + r.h > viewport.y + viewport.h and r.y + r.h - viewport.y - viewport.h or 0
    scroll:SetScroll(sx + dx, sy + dy); UI.Layout()
    -- 清除之前按钮的点击历史，两个真实触摸仍完整经过指针/手势/点击分发。
    Gesture.Reset()
    local before = Inventory:GetSnapshot()
    Click(cardId)
    assert(SnapshotEqual(before, Inventory:GetSnapshot()), "触摸单击提前搜刮：" .. id)
    local event = VariantMap(); event["Repeat"] = Variant(false)
    event["Key"] = Variant(KEY_F); HandleKeyDown("KeyDown", event --[[@as KeyDownEventData]])
    event["Key"] = Variant(KEY_RETURN); HandleKeyDown("KeyDown", event --[[@as KeyDownEventData]])
    assert(LootUI.IsVisible() and SnapshotEqual(before, Inventory:GetSnapshot()), "已选物资被F/Enter搜刮：" .. id)
    Click(cardId)
end

local function CheckLayout()
    UI.Layout()
    local viewportW, viewportH = UI.GetViewportSize()
    for _, id in ipairs({ "tradeBack", "tradeTab_buy", "tradeTab_sell", "tradeContent", "tradeOptions" }) do
        local r = Widget(id):GetAbsoluteLayout()
        assert(r.w > 0 and r.h > 0, "布局为空：" .. id)
        assert(r.x >= -1 and r.y >= -1 and r.x + r.w <= viewportW + 1 and r.y + r.h <= viewportH + 1,
            "控件超出屏幕：" .. id)
    end
    if Widget("tradeTransactionControls"):IsVisible() then
        local r = Widget("tradeOptions"):GetAbsoluteLayout()
        local action = Widget("tradeAction"):GetAbsoluteLayout()
        assert(action.w > 0 and action.h > 0, "交易按钮布局为空")
        assert(action.x >= r.x - 1 and action.y >= r.y - 1
            and action.x + action.w <= r.x + r.w + 1 and action.y + action.h <= r.y + r.h + 1,
            "交易按钮超出详情面板")
    end
end

local function CheckUnselected()
    CheckLayout()
    assert(LabelText("tradeDetailTitle") == "物品详情" and LabelText("tradeDetailEmptyTitle") == "请选择物资",
        "未选中时详情提示错误")
    assert(not Widget("tradeTransactionControls"):IsVisible(), "未选中仍显示数量或交易操作")
    local action = Widget("tradeAction") --[[@as Button]]
    assert(action:IsDisabled(), "未选中仍可交易")
    assert(not UI.GetRoot():FindById("tradeDetailName") and not UI.GetRoot():FindById("tradeUnitPrice"),
        "未选中仍显示具体物品或单价")
    for _, id in ipairs({ "documents", "gold" }) do
        local check = UI.GetRoot():FindById("tradeWarehouseCheck_" .. id)
        assert(not check or not check:IsVisible(), "未选中仍显示物资选中标记")
    end
    local before = cjson.encode(Inventory:GetSnapshot())
    TradeUI.HandleKey(KEY_RETURN)
    assert(not Widget("tradeConfirm"):IsVisible() and cjson.encode(Inventory:GetSnapshot()) == before,
        "未选中按回车仍发起交易")
end

local function CheckWarehouseViewport()
    UI.Layout()
    for _, id in ipairs({ "tradeWarehouseBar", "tradeWarehouseCount", "tradeWarehouseValue",
        "tradeEmpty", "tradeWarehouseFooter", "tradeWarehouseSpace", "tradeWarehouseSize" }) do
        assert(not UI.GetRoot():FindById(id), "仓库说明模块未移除：" .. id)
    end
    assert(not Widget("tradeListHeader"):IsVisible(), "出售页仍显示仓库标题")
    local column = Widget("tradeListColumn"):GetAbsoluteLayout()
    local list = Widget("tradeList"):GetAbsoluteLayout()
    local tolerance = 2 / UI.GetScale()
    assert(list.h > 0 and math.abs(list.y - column.y) < tolerance
        and math.abs(list.h - column.h) < tolerance, "仓库网格未占满中间列高度")
end

local function CheckWarehouse()
    CheckWarehouseViewport()
    local grid = Widget("tradeGrid"):GetAbsoluteLayout()
    local cellWidget = Widget("tradeWarehouseCell_1_1")
    local cell = cellWidget:GetAbsoluteLayout()
    local w, h = UI.GetViewportSize()
    local size = TradeUI.GetInventoryCellSize(w, h)
    local files = Widget("tradeItem_documents"):GetAbsoluteLayout()
    local gold = Widget("tradeItem_gold"):GetAbsoluteLayout()
    local tolerance = 2 / UI.GetScale() -- 布局按物理像素取整，允许两像素的边界误差。
    assert(cellWidget.props.width == size and cellWidget.props.height == size
        and math.abs(cell.w - size) < tolerance and math.abs(cell.h - size) < tolerance,
        "交易仓库未使用整备基础格子尺寸")
    assert(cell.w > 0 and math.abs(cell.w - cell.h) < tolerance,
        "仓库格子不是正方形：" .. cell.w .. "×" .. cell.h)
    assert(math.abs(files.w + 4 - size * 2) < tolerance and math.abs(files.h + 4 - size * 2) < tolerance,
        "机密文件应占 2×2 格")
    assert(math.abs(gold.w + 4 - size * 2) < tolerance and math.abs(gold.h + 4 - size) < tolerance,
        "金条应占 2×1 格")
    local art = Widget("tradeWarehouseArt_gold"):GetAbsoluteLayout()
    assert(art.w > 0 and art.h >= size / 2, "金条图片被缩小格子的上下留白挤没了")
    assert(files.x + files.w <= gold.x or gold.x + gold.w <= files.x
        or files.y + files.h <= gold.y or gold.y + gold.h <= files.y, "仓库物资占格重叠")
    for _, r in ipairs({ files, gold }) do
        assert(r.x >= grid.x and r.y >= grid.y and r.x + r.w <= grid.x + grid.w + 1
            and r.y + r.h <= grid.y + grid.h + 1, "仓库物资超出格子区域")
    end
    local scroll = Widget("tradeList") --[[@as ScrollView]]
    scroll:UpdateContentSize()
    local _, contentHeight = scroll:GetContentSize()
    assert(contentHeight >= grid.h - tolerance, "仓库内容高度未覆盖全部格子")
    if grid.h > scroll:GetAbsoluteLayout().h + tolerance then
        assert(contentHeight > scroll:GetAbsoluteLayout().h, "仓库格子没有滚动空间")
    end
end

V.atFrame(10, function()
    LootRoll.Generate = GenerateUIFixture
    CheckFootprintMigration()
    local test = Inventory.New(purchasePrice)
    assert(not test:Buy(purchaseId, 0), "零数量购买未拒绝")
    assert(not test:Buy(purchaseId, -1), "负数量购买未拒绝")
    assert(not test:Buy(purchaseId, 0.5), "小数数量购买未拒绝")
    assert(not test:Buy(purchaseId, 0 / 0), "NaN 数量未拒绝")
    assert(not test:Buy("invalid", 1), "未知物品未拒绝")
    assert(not test:Buy("documents", 1), "物资不应允许购买")
    assert(not test:Sell("gold", 1), "空库存仍然出售")
    assert(test:Buy(purchaseId, 1), "余额等于价格应允许购买")
    assert(test:GetBalance() == 0 and test:GetCount(purchaseId) == 1, "购买未正确扣款入库")
    assert(test:GetEquipped("rig").id == purchaseId, "首件装备未自动装备")
    assert(not test:Buy(purchaseId, 1), "不足余额允许购买")
    -- 装备现在可按原价一半回收；安全箱等仍不可交易，用独立账户验证不影响主流程余额。
    local gear = Inventory.New(1000000)
    assert(not gear:Sell("safe_basic", 1), "安全箱不应可出售")
    assert(gear:Buy(purchaseId, 2), "装备回收测试购入失败")
    assert(gear:GetEquipped("rig").id == purchaseId, "首件装备未自动装备")
    assert(gear:IsSellable(purchaseId)
        and gear:GetSellPrice(purchaseId) == math.floor(gear:GetItem(purchaseId).price * 0.5), "装备回收价应为原价一半")
    local rigSellPrice = gear:GetSellPrice(purchaseId)
    local gearBalance = gear:GetBalance()
    assert(gear:Sell(purchaseId, 1) and gear:GetBalance() == gearBalance + rigSellPrice
        and gear:GetCount(purchaseId) == 1, "装备出售结算错误")
    assert(gear:GetEquipped("rig").id == purchaseId, "仍持有同名装备时不应卸下当前装备")
    assert(gear:Sell(purchaseId, 1) and gear:GetCount(purchaseId) == 0 and not gear:GetEquipped("rig"),
        "出售最后一件装备后应清空装备位")
    assert(test:CollectSafeReward(), "奖励入库失败")
    assert(test:GetBalance() == 20000 and test:GetCount("documents") == 1 and test:GetCount("gold") == 1,
        "保险箱奖励数量错误")
    assert(not test:Sell("gold", 2), "超量出售未拒绝")
    assert(test:Sell("gold", 1) and test:GetBalance() == 100000 and test:GetCount("gold") == 0, "出售结算错误")
    assert(not test:Sell("gold", 1), "已售完物资重复出售")
    -- 仓库扩容：初始等级 1，花费提升行数，两仓库同步；满级后拒绝并提示。
    local vault = Inventory.New(1000000)
    local maxLevel = vault:GetWarehouseLevelCount()
    assert(maxLevel >= 2 and vault:GetWarehouseLevel() == 1, "仓库初始等级应为 1 且存在升级空间")
    local baseRows = vault:GetWarehouseRows()
    local upgradeCost, nextRows = vault:GetWarehouseUpgradeCost()
    assert(upgradeCost ~= nil and nextRows > baseRows, "首级扩容费用或行数无效")
    local vaultBalance = vault:GetBalance()
    assert(vault:UpgradeWarehouse() and vault:GetWarehouseLevel() == 2 and vault:GetBalance() == vaultBalance - upgradeCost,
        "仓库扩容未正确扣费或升级")
    assert(vault:GetWarehouseRows() == nextRows and vault:GetWarehouseRows(vault:GetWarehouseLevel()) == nextRows,
        "扩容后仓库行数未更新")
    local _, materialRows = vault:GetMaterialWarehouseSize()
    assert(materialRows == nextRows, "物资仓库应随等级同步扩容")
    assert(vault:GetSnapshot().warehouseLevel == 2, "仓库等级未写入快照")
    local vaultRestored = Inventory.New(0)
    assert(vaultRestored:Restore(vault:GetSnapshot()) and vaultRestored:GetWarehouseLevel() == 2,
        "仓库等级存档恢复失败")
    local poor = Inventory.New(0)
    assert(not poor:UpgradeWarehouse(), "余额不足仍可扩容仓库")
    for _ = vault:GetWarehouseLevel() + 1, maxLevel do assert(vault:UpgradeWarehouse(), "逐级扩容失败") end
    assert(vault:GetWarehouseLevel() == maxLevel and not vault:GetWarehouseUpgradeCost(), "满级后仍可继续扩容")
    assert(not vault:UpgradeWarehouse(), "满级仓库不应再次扩容")
    assert(test:Buy("pack_map", 2) and test:GetBalance() == batchBalance, "批量购买结算错误")
    assert(test:GetCount("pack_map") == 2, "批量装备数量错误")
    local snapshot = test:GetSnapshot()
    local restored = Inventory.New(0)
    assert(restored:Restore(cjson.decode(cjson.encode(snapshot))), "存档序列化恢复失败")
    assert(restored:GetBalance() == batchBalance and restored:GetCount("pack_map") == 2, "恢复后的经济数据错误")
    snapshot.balance = -1
    assert(not restored:Restore(snapshot), "非法存档未拒绝")
    assert(restored:GetBalance() == batchBalance, "非法存档破坏了原账户")
    -- 用内存文件替身验证双槽写入和损坏回退，不触碰玩家真实存档。
    local originalFile, originalFileSystem = File, fileSystem
    local files = {}
    local failWrite = false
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
    local disk = Inventory.New(300000)
    disk:Load()
    local success = disk:Buy(purchaseId, 1)
    local saved = files["trade_inventory_a.json"]
    failWrite = true
    local failed = not disk:Buy(purchaseId, 1)
    local preserved = files["trade_inventory_a.json"] == saved and disk:GetBalance() == 300000 - purchasePrice
    local fallback = Inventory.New(0)
    fallback:Load()
    local recovered = fallback:GetBalance() == 300000 - purchasePrice and fallback:GetCount(purchaseId) == 1
    files["trade_inventory_a.json"] = "损坏"
    local broken = Inventory.New(100000)
    broken:Load()
    local blocked = not broken:Buy(purchaseId, 1) and broken.storageBlocked
    _G["File"], _G["fileSystem"] = originalFile, originalFileSystem
    assert(success and failed and preserved and recovered and blocked, "双槽存档、写入失败保护或损坏暂停错误")
    Inventory.storageEnabled = false
    assert(Inventory:Restore(Inventory.New(Data.Balance):GetSnapshot()))
    DeploymentUI.UseInventoryBalance()
    assert(DeploymentUI.IsVisible(), "首页初始状态错误")
    Click("openTrade")
    assert(TradeUI.IsVisible() and not DeploymentUI.IsVisible(), "首页入口未切换到交易行")
    CheckLayout()
    local count = 0
    for _, item in ipairs(Inventory.Items) do
        -- 皮肤在详情里切换，不单独占列表卡片。
        if item.category == "rig" and not item.skinKey then
            local card = UI.GetRoot():FindById("tradeItem_" .. item.id)
            if item.purchasable == false then assert(not card, "旧型号出现在购买列表")
            else assert(card, "新型号未出现在购买列表"); count = count + 1 end
        end
    end
    assert(count == 15 and LabelText("tradeDetailName") == "GIR野战胸挂")
    TradeUI.SelectItem("rig_light")
    assert(LabelText("tradeDetailName") == "GIR野战胸挂", "旧型号仍可选中购买")
    local list = Widget("tradeList") --[[@as ScrollView]]
    list:ScrollToBottom(); UI.Layout()
    Click("tradeItem_rig_quick")
    assert(LabelText("tradeDetailName") == "快速侦察胸挂", "购买列表末项无法选中")
    TradeUI.SelectCategory("rig")
    OpenSafe()
    assert(not Widget("decoderOverlay"):IsVisible(), "交易行穿透打开保险箱")
    print("[交易验证] 数据边界、批量结算、序列化、空库存和首页入口通过")
end)

V.atFrame(20, function()
    Click("tradeAction")
    assert(Widget("tradeConfirm"):IsVisible(), "购买未弹出确认框")
    assert(Inventory:GetBalance() == Data.Balance, "确认前提前扣款")
    local list = Widget("tradeList") --[[@as ScrollView]]
    local _, beforeScroll = list:GetScroll()
    list:OnWheel(0, -10)
    local _, afterScroll = list:GetScroll()
    assert(beforeScroll == afterScroll, "确认框期间滚轮穿透背景列表")
    local detailScroll = Widget("tradeDetailScroll") --[[@as ScrollView]]
    local _, beforeDetail = detailScroll:GetScroll()
    detailScroll:OnWheel(0, -10)
    local _, afterDetail = detailScroll:GetScroll()
    assert(beforeDetail == afterDetail, "确认框期间滚轮穿透详情")
    Click("tradeCancel")
    assert(not Widget("tradeConfirm"):IsVisible(), "取消后确认框未关闭")
    assert(Inventory:GetCount(purchaseId) == 0, "取消购买仍然入库")
    Click("tradeAction")
    Click("tradeConfirmButton")
    assert(Inventory:GetBalance() == Data.Balance - purchasePrice and Inventory:GetCount(purchaseId) == 1,
        "真实触摸购买未正确结算")
    TradeUI.ConfirmTrade()
    assert(Inventory:GetCount(purchaseId) == 1, "确认连点导致重复购买")
    assert(LabelText("tradeBalance") == Data.FormatMoney(Data.Balance - purchasePrice), "交易余额未更新")
    Click("tradeCategory_backpack")
    assert(Widget("tradeListHeader"):IsVisible() and LabelText("tradeListTitle") == "背包专区", "购买页背包专区标题未显示")
    TradeUI.SelectItem("pack_map")
    Click("tradeAction")
    Click("tradeConfirmButton")
    assert(Inventory:GetCount("pack_map") == 1 and Inventory:GetBalance() == afterEquipment, "背包购买失败")
    assert(Inventory:GetEquipped("backpack").id == "pack_map", "背包装备状态错误")
    Click("tradeBack")
    assert(DeploymentUI.IsVisible() and not TradeUI.IsVisible(), "返回首页失败")
    assert(LabelText("headerBalance") == Data.FormatMoney(afterEquipment), "首页余额未同步")
    print("[交易验证] 触摸购买、取消、确认防重、背包入库与首页余额同步通过")
end)

V.atFrame(35, function()
    Click("openTrade")
    Click("tradeTab_sell")
    local action = Widget("tradeAction") --[[@as Button]]
    assert(action:IsDisabled(), "无物资时出售按钮未禁用")
    CheckUnselected()
    CheckWarehouseViewport()
    assert(not UI.GetRoot():FindById("tradeItem_documents") and not UI.GetRoot():FindById("tradeItem_gold"),
        "零库存物资不应占用仓库格子")
    assert(Widget("tradeWarehouseCell_1_1"):GetAbsoluteLayout().w > 0, "空仓库仍应显示格子")
    Click("tradeBack")
    Click("deployButton")
    LockGame.New = function()
        captured = originalNew()
        return captured
    end
    Click("highValuePoint1")
    OpenSafe()
    assert(captured, "未创建保险箱会话")
    for i = 1, #captured.columns do
        captured.cooldown = 0
        captured.columns[i].phase = captured.columns[i].target - 1
        SelectPassword()
    end
    captured:Update(1)
    UpdateDecoder()
    assert(captured.stage == "success" and LootUI.IsVisible() and not Widget("decoderOverlay"):IsVisible(),
        "保险箱成功后未切换到搜刮界面")
    LootUI.HandleKey(KEY_SPACE) -- 暂停自动搜索，仅领取此次交易回归需要的两件旧物资。
    local loot = Session.GetLoot(1)
    assert(loot, "成功箱体没有本局物资")
    for _, entry in ipairs(loot.entries) do
        if entry.id == "documents" or entry.id == "gold" then
            entry.found = true
            rewardTokens[entry.id] = entry.token
        end
    end
    assert(rewardTokens.documents and rewardTokens.gold, "首箱缺少文件/金条回归物资")
    LootUI.Refresh()
    for _, id in ipairs({ "lootFooter", "lootSelectedName", "lootSelectedDetail", "lootStatus", "collectSafeLoot",
        "lootMove_backpack", "lootMove_rig", "lootMove_pockets", "lootMove_safe" }) do
        assert(not UI.GetRoot():FindById(id), "交易回归仍依赖已删除的搜刮UI：" .. id)
    end
end)

V.atFrame(38, function()
    TakeByDoubleTouch("documents")
    assert(Inventory:GetCount("documents") == 1 and Inventory.carry.backpack.documents == 1
        and Inventory:GetWarehouseCount("documents") == 0, "真实触摸收取文件未同时增加库存和背包")
    assert(Inventory:GetBalance() == afterReward, "真实开箱不应赠送旧版现金")
end)

V.atFrame(41, function()
    TakeByDoubleTouch("gold")
    assert(Inventory:GetCount("gold") == 1 and Inventory.carry.backpack.gold == 1
        and Inventory:GetWarehouseCount("gold") == 0, "真实触摸收取金条未同时增加库存和背包")
    assert(Inventory:GetBalance() == afterReward, "搜刮额外发放了现金")
end)

V.atFrame(44, function()
    local before = Inventory:GetSnapshot()
    assert(not LootUI.Take(rewardTokens.documents, "backpack") and not LootUI.Take(rewardTokens.gold, "backpack")
        and SnapshotEqual(before, Inventory:GetSnapshot()), "同一物资 token 重复领取")
    local loot = Session.GetLoot(1)
    for _, entry in ipairs(loot.entries) do
        if entry.id ~= "documents" and entry.id ~= "gold" then
            assert(not entry.taken and not entry.found, "交易回归意外收取或搜索了其他物资")
        end
    end
    CloseSafe()
    DeploymentUI.Show()
    Click("openTrade")
    Click("tradeTab_sell")
    CheckUnselected()
    CheckWarehouse()
    local beforeSort = Inventory:GetSnapshot()
    TradeUI.SortWarehouse()
    local afterSort = Inventory:GetSnapshot()
    -- 整理现在会保存真实布局；仅允许物资仓库坐标变化，经济数据和携行布局必须不变。
    beforeSort.materialWarehouseLayout = afterSort.materialWarehouseLayout
    assert(SnapshotEqual(beforeSort, afterSort), "整理仓库改变了经济数据")
    local gold = Widget("tradeItem_gold"):GetAbsoluteLayout()
    local files = Widget("tradeItem_documents"):GetAbsoluteLayout()
    assert(gold.y <= files.y and gold.x <= files.x, "整理后高价值物资未优先排列")
    CheckUnselected()
    warehouseSnapshot = Inventory:GetSnapshot()
    print("[交易验证] 实际破解、逐件触摸搜刮、背包入库防重、占格、空仓过滤和整理功能通过")
end)

V.atFrame(55, function()
    Click("tradeItem_gold")
    assert(LabelText("tradeDetailName") == "金条" and Widget("tradeTransactionControls"):IsVisible(),
        "点击物资未恢复详情与交易操作")
    Click("tradeAction")
    assert(LabelText("tradeConfirmTotal") == "收入  +80,000 信用点", "出售预览金额错误")
    Click("tradeCancel")
    assert(Inventory:GetCount("gold") == 1, "取消出售扣除了库存")
    Click("tradeAction")
    Click("tradeConfirmButton")
    assert(Inventory:GetCount("gold") == 0 and Inventory:GetBalance() == afterSale
        and (Inventory.carry.backpack.gold or 0) == 0, "出售随身金条结算或背包扣减错误")
    local action = Widget("tradeAction") --[[@as Button]]
    assert(action:IsDisabled(), "售完仍可出售")
    assert(not UI.GetRoot():FindById("tradeItem_gold"), "售完物资未从仓库格子移除")
    CheckUnselected()
    CheckWarehouseViewport()
    assert(LabelText("tradeOwned_documents") == "×1", "出售后剩余物资数量角标错误")
    Click("tradeItem_documents")
    CheckLayout()
    print("[交易验证] 出售确认、取消、即时结算与售完禁用通过")
end)

V.atFrame(95, function()
    Click("tradeBack")
    Click("openTrade")
    CheckUnselected()
    CheckWarehouseViewport()
    print("[交易验证] 重新进入仓库保持未选中，详情空状态与回车防误操作通过")
end)

V.atFrame(110, function()
    local snapshot = Inventory:GetSnapshot()
    local tradeCell = Widget("tradeWarehouseCell_1_1")
    local tradeBounds = tradeCell:GetAbsoluteLayout()
    Widget("tradeScreen"):Hide()
    LoadoutUI.Show(); UI.Layout()
    local size = tradeCell.props.width
    local tolerance = 2 / UI.GetScale()
    for _, id in ipairs({ "loadoutCell_pockets_1_1_1", "loadoutCell_backpack_1_1_1", "loadoutWarehouseCell_1_1" }) do
        local widget = Widget(id)
        local r = widget:GetAbsoluteLayout()
        assert(widget.props.width == size and widget.props.height == size
            and math.abs(r.w - tradeBounds.w) <= tolerance and math.abs(r.h - tradeBounds.h) <= tolerance,
            "交易仓库与整备格子尺寸不一致：" .. id)
    end
    LoadoutUI.Hide(); TradeUI.Show()
    assert(SnapshotEqual(Inventory:GetSnapshot(), snapshot), "跨界面尺寸检查改变了仓库位置或经济数据")
    CheckUnselected()
    print("[交易验证] 交易仓库与整备口袋、背包、右仓格子尺寸一致，页面往返不改账户")
end)

V.atFrame(120, function()
    local original = Inventory:GetSnapshot()
    assert(Inventory:Restore(warehouseSnapshot))
    TradeUI.Update()
    local snapshot = Inventory:GetSnapshot()
    local list = Widget("tradeList") --[[@as ScrollView]]
    local w, h = UI.GetViewportSize()
    local size = TradeUI.GetInventoryCellSize(w, h)
    local oldGrow, oldBasis = list.props.flexGrow, list.props.flexBasis
    local oldHeight = list.props.height or "auto"
    local ok, message = pcall(function()
        UI.Widget.SetStyle(list, { height = size * 2, flexGrow = 0, flexBasis = "auto" })
        TradeUI.UpdateLayout(true)
        list:SetScroll(0, size / 4)
        local _, before = list:GetScroll()
        assert(before > 0, "测试未产生非零仓库滚动")
        Click("tradeItem_gold")
        assert(LabelText("tradeDetailName") == "金条", "滚动后点击选错物资")
        local _, after = list:GetScroll()
        assert(math.abs(before - after) < 1, "选中物资后仓库跳回顶部")
        local marker = Widget("tradeWarehouseCheck_gold"):GetAbsoluteLayout()
        local count = Widget("tradeOwned_gold"):GetAbsoluteLayout()
        assert(Widget("tradeWarehouseCheck_gold"):IsVisible() and marker.y + marker.h <= count.y,
            "小格子内选中标记与数量角标重叠")
    end)
    UI.Widget.SetStyle(list, { height = oldHeight, flexGrow = oldGrow, flexBasis = oldBasis })
    TradeUI.UpdateLayout(true); list:SetScroll(0, 0)
    local unchanged = SnapshotEqual(Inventory:GetSnapshot(), snapshot)
    if ok then CheckWarehouse() end
    assert(Inventory:Restore(original)); TradeUI.Update()
    assert(ok, message)
    assert(unchanged, "仓库滚动选择改变了账户")
    print("[交易验证] 非零滚动下触摸选择、重布局保持滚动及紧凑角标通过")
end)

V.atFrame(140, function()
    Click("tradeTab_buy")
    Click("tradeCategory_backpack")
    UI.Layout()
    local list = Widget("tradeList") --[[@as ScrollView]]
    local card = Widget("tradeItem_pack_d2"):GetAbsoluteLayoutForHitTest()
    local viewport = list:GetAbsoluteLayoutForHitTest()
    local sx, sy = list:GetScroll()
    list:SetScroll(sx, sy + card.y - viewport.y)
    Click("tradeItem_pack_d2")
    Click("tradePlus")
    assert(LabelText("tradeQuantity") == "2", "数量加号未生效")
    Click("tradeAction")
    Click("tradeConfirmButton")
    assert(Inventory:GetCount("pack_d2") == 2 and Inventory:GetBalance() == afterBatch, "批量背包购买失败")
    local detailScroll = Widget("tradeOptions"):GetChildren()[1] --[[@as ScrollView]]
    detailScroll:UpdateContentSize()
    detailScroll:ScrollToBottom()
    Click("tradeEquip")
    assert(Inventory:GetEquipped("backpack").id == "pack_d2", "替换装备失败")
    TradeUI.HandleKey(KEY_ESCAPE)
    assert(DeploymentUI.IsVisible() and LabelText("headerBalance") == Data.FormatMoney(afterBatch), "Esc 返回或余额同步错误")
    Click("openTrade")
    Click("tradeCategory_backpack")
    CheckLayout()
    print("[交易验证] 批量购买、装备切换、Esc 返回和输入隔离通过")
end)

V.atFrame(175, function()
    assert(Inventory:Restore(warehouseSnapshot))
    TradeUI.SelectTab("sell")
    CheckWarehouse()
    Click("tradeItem_gold")
    Click("tradeAction")
    local gold = Widget("tradeItem_gold"):GetAbsoluteLayout()
    TradeUI.SortWarehouse()
    local after = Widget("tradeItem_gold"):GetAbsoluteLayout()
    assert(gold.x == after.x and gold.y == after.y, "确认框期间仍可整理仓库")
    Click("tradeCancel")
    print("[交易验证] 仓库选中高亮、出售确认与整理输入隔离通过")
end)

V.atFrame(210, function()
    local partial = Inventory:GetSnapshot()
    partial.counts.gold = 2
    assert(Inventory:Restore(partial))
    TradeUI.Update()
    Click("tradeItem_gold")
    Click("tradeAction")
    Click("tradeConfirmButton")
    assert(Inventory:GetCount("gold") == 1 and LabelText("tradeDetailName") == "金条"
        and Widget("tradeTransactionControls"):IsVisible(), "部分出售后选中详情未保留")
    assert(Inventory:Restore(warehouseSnapshot))
    TradeUI.Update()
    print("[交易验证] 部分出售保留选中与详情通过")
end)

V.atFrame(240, function()
    TradeUI.Back()
    assert(Inventory:Restore(originalSnapshot))
    Inventory.storageEnabled = originalStorage
    Inventory.storageBlocked = originalStorageBlocked
    Inventory.lastTrade = originalLastTrade
    LockGame.New = originalNew
    LootRoll.Generate = originalGenerate
    DeploymentUI.UseInventoryBalance()
    print("[交易验证] 全部通过，恢复原账户，不写入测试商品")
    V.finish()
end)
