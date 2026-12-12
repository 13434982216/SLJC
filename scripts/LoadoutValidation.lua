-- 仅通过 -validate-test 运行，使用内存账户，结束时恢复玩家数据。
local UI = require("urhox-libs/UI")
local Inventory = require("TradeInventory")
local Deployment = require("DeploymentUI")
local Loadout = require("LoadoutUI")
local Trade = require("TradeUI")
local Money = require("DeploymentConfig")
---@type {atFrame: fun(frame: integer, callback: function), finish: fun()}
local V = _G["V"]
local saved = Inventory:GetSnapshot()
local storage = Inventory.storageEnabled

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
    UI.HandleTouchBegin(9, (r.x + r.w / 2) * scale, (r.y + r.h / 2) * scale, 1)
    UI.HandleTouchEnd(9, (r.x + r.w / 2) * scale, (r.y + r.h / 2) * scale)
end

local function Drag(from, target, mouse)
    UI.Layout()
    local r, t = Widget(from):GetAbsoluteLayoutForHitTest(), Widget(target):GetAbsoluteLayoutForHitTest()
    local scale = UI.GetScale()
    local x, y = (r.x + r.w / 2) * scale, (r.y + r.h / 2) * scale
    local tx, ty = (t.x + t.w / 2) * scale, (t.y + t.h / 2) * scale
    if mouse then UI.HandleMouseDown(x, y, MOUSEB_LEFT) else UI.HandleTouchBegin(6, x, y, 1) end
    for step = 1, 8 do
        local px, py = x + (tx - x) * step / 8, y + (ty - y) * step / 8
        if mouse then UI.HandleMouseMove(px, py) else UI.HandleTouchMove(6, px, py, 1) end
    end
    if mouse then UI.HandleMouseUp(tx, ty, MOUSEB_LEFT) else UI.HandleTouchEnd(6, tx, ty) end
end

local function SnapshotEqual(a, b)
    if type(a) ~= type(b) then return false end
    if type(a) ~= "table" then return a == b end
    for key, value in pairs(a) do if not SnapshotEqual(value, b[key]) then return false end end
    for key in pairs(b) do if a[key] == nil then return false end end
    return true
end

local function EconomicSnapshot(snapshot)
    local result = {}
    for key, value in pairs(snapshot) do
        if key ~= "warehouseLayout" then result[key] = value end
    end
    return result
end

local function CheckWarehouseLayers()
    local grid = Widget("loadoutWarehouseGrid")
    local sawCard, sawPreview = false, false
    for _, child in ipairs(grid:GetRenderChildren()) do
        local id = child.props.id or ""
        if id:find("loadoutWarehouseCell_", 1, true) == 1 then
            assert(not sawCard and not sawPreview, "半透明格子绘制在物品上方，图片会被盖暗")
        elseif id == "loadoutWarehousePreview" then sawPreview = true
        elseif id:find("loadoutWarehouse_", 1, true) == 1 then
            assert(not sawPreview and (child.props.zIndex or 0) > 0, "仓库物品没有独立前景层")
            sawCard = true
        end
    end
end

local function DragWarehouse(id, column, row, mouse, fraction, cancel)
    UI.Layout()
    CheckWarehouseLayers()
    local r = Widget("loadoutWarehouse_" .. id):GetAbsoluteLayoutForHitTest()
    local grid = Widget("loadoutWarehouseGrid"):GetAbsoluteLayoutForHitTest()
    local cellWidget = Widget("loadoutWarehouseCell_1_1")
    local cell = { w = cellWidget.props.width, h = cellWidget.props.height }
    local viewport = Widget("loadoutWarehouseScroll"):GetAbsoluteLayoutForHitTest()
    local f = fraction or 0.5
    local offsetX, offsetY = r.w * f + 1, r.h * f + 1
    local scale = UI.GetScale()
    local x, y = (r.x + offsetX - 1) * scale, (r.y + offsetY - 1) * scale
    local material = Inventory:GetItem(id).category == "material"
    local position = Inventory:GetWarehouseLayout()[id]
    local w, h = Inventory:GetWarehouseFootprint(id)
    local width, height = position.rotated and h or w, position.rotated and w or h
    local tx, ty = (grid.x + (column - 1) * cell.w + (material and (math.floor(f * width) + 0.2) * cell.w or offsetX)) * scale,
        (grid.y + (row - 1) * cell.h + (material and (math.floor(f * height) + 0.2) * cell.h or offsetY)) * scale
    assert(x / scale >= viewport.x and x / scale <= viewport.x + viewport.w, "仓库拖拽源不在水平可视区")
    assert(tx / scale >= viewport.x and tx / scale <= viewport.x + viewport.w, "仓库落点不在水平可视区")
    assert(y / scale >= viewport.y and y / scale <= viewport.y + viewport.h, "仓库拖拽源不在可视区")
    assert(ty / scale >= viewport.y and ty / scale <= viewport.y + viewport.h, "仓库落点不在可视区")
    if mouse then UI.HandleMouseDown(x, y, MOUSEB_LEFT) else UI.HandleTouchBegin(6, x, y, 1) end
    for step = 1, 8 do
        local px, py = x + (tx - x) * step / 8, y + (ty - y) * step / 8
        if mouse then UI.HandleMouseMove(px, py) else UI.HandleTouchMove(6, px, py, 1) end
    end
    local preview = Widget("loadoutWarehousePreview")
    assert(preview:IsVisible(), "没有仓库落点预览")
    local p = { column = math.floor(preview.props.left / cell.w + 0.5) + 1,
        row = math.floor(preview.props.top / cell.h + 0.5) + 1,
        rotated = preview.props.width / cell.w ~= w }
    local valid = Inventory:CanPlaceWarehouseItem(id, p.column, p.row, p.rotated)
    assert(preview.props.borderColor[1] == (valid and 72 or 255), "落点预览没有反映占用/越界")
    assert(preview.props.width == (p.rotated and h or w) * cell.w
        and preview.props.height == (p.rotated and w or h) * cell.h, "仓库预览不是真实占格")
    if mouse then
        local before = Inventory:GetSnapshot()
        UI.HandleMouseDown(tx, ty, MOUSEB_RIGHT); UI.HandleMouseUp(tx, ty, MOUSEB_RIGHT)
        assert(Widget("loadoutDragGhost"):IsVisible() and SnapshotEqual(Inventory:GetSnapshot(), before),
            "右键松开提交了左键拖拽")
    end
    if cancel then Loadout.HandleKey(KEY_ESCAPE) end
    if mouse then UI.HandleMouseUp(tx, ty, MOUSEB_LEFT) else UI.HandleTouchEnd(6, tx, ty) end
    assert(not Widget("loadoutDragGhost"):IsVisible() and not Widget("loadoutWarehousePreview"):IsVisible(), "拖拽影像未收尾")
end

local function CheckWarehousePosition(id, column, row)
    local position = Inventory:GetWarehouseLayout()[id]
    assert(position and position.column == column and position.row == row,
        "仓库位置没有保存：" .. id .. "，预期 " .. column .. "," .. row .. "，实际 "
            .. (position and position.column .. "," .. position.row or "无位置"))
    UI.Layout()
    CheckWarehouseLayers()
    local r = Widget("loadoutWarehouse_" .. id):GetAbsoluteLayoutForHitTest()
    -- Yoga 按物理像素对齐每个边界，不能将首格的取整宽高累乘为整行/整列坐标。
    local targetCell = Widget("loadoutWarehouseCell_" .. row .. "_" .. column):GetAbsoluteLayoutForHitTest()
    local tolerance = 2 / UI.GetScale()
    assert(math.abs(r.x - targetCell.x - 1) <= tolerance
        and math.abs(r.y - targetCell.y - 1) <= tolerance, "显示位置与账户坐标不一致")
end

local function CheckWarehouseData()
    local test = Inventory.New(123)
    for version = 1, 3 do
        local fixture = Inventory.New(123):GetSnapshot()
        fixture.version, fixture.warehouseLayout = version, nil
        fixture.equipped.safe = ""
        fixture.counts.documents, fixture.counts.gold, fixture.counts.rig_drc = 2, 2, 1
        if version == 1 then fixture.equipped.safe = nil end
        assert(test:Restore(fixture) and test:GetSnapshot().version == 5, "旧账户仓库位置迁移失败")
        assert(test:GetWarehouseLayout().documents and not test:GetEquipped("safe"))
    end
    assert(test:MoveWarehouseItem("gold", 7, 3) and test:MoveWarehouseItem("documents", 1, 5))
    assert(test:MoveWarehouseItem("gold", 7, 4), "与自身旧位置重叠应允许")
    local original = test:GetSnapshot()
    for _, target in ipairs({ { 8, 64 }, { 0, 1 }, { 1, 65 }, { 1.5, 3 }, { 1, -1 }, { 1, 5 } }) do
        assert(not test:MoveWarehouseItem("gold", target[1], target[2])
            and SnapshotEqual(test:GetSnapshot(), original), "非法落点改变账户")
    end
    assert(not test:MoveWarehouseItem("gold", 0 / 0, 2) and not test:MoveWarehouseItem("gold", 1, math.huge))
    assert(not test:MoveWarehouseItem("unknown", 1, 1))
    local missingCarry = test:GetSnapshot(); missingCarry.carry = nil
    local unchanged = test:GetSnapshot()
    assert(not test:Restore(missingCarry) and not test:Commit(missingCarry, "无效携行数据")
        and SnapshotEqual(test:GetSnapshot(), unchanged), "v4缺少携行字段却被接受")
    local copy = test:GetWarehouseLayout(); copy.gold.column = 1
    local snapshot = test:GetSnapshot(); snapshot.warehouseLayout.gold.row = 1
    assert(test:GetWarehouseLayout().gold.column == 7 and test:GetWarehouseLayout().gold.row == 4, "仓库快照未深拷贝")
    assert(test:Restore(cjson.decode(cjson.encode(original))) and SnapshotEqual(test:GetSnapshot(), original),
        "JSON 往返恢复改变了账户数据")
    assert(test:Sell("gold", 1) and test:GetWarehouseLayout().gold.row == 4, "减量重新排列了物资")
    assert(test:Sell("gold", 1) and not test:GetWarehouseLayout().gold, "售罄卡片位置未清理")
    assert(test:CollectSafeReward() and test:GetWarehouseLayout().gold and test:GetWarehouseLayout().documents.row == 5,
        "新入库物资挤走了原位置")
    local pocketItem = test:GetSnapshot(); pocketItem.counts.gold_ssd = 1
    assert(test:Restore(pocketItem))
    assert(not test:MoveMaterial("gold", "warehouse", "pockets"), "多格物资被独立口袋接受")
    assert(test:MoveMaterial("gold_ssd", "warehouse", "pockets") and not test:GetWarehouseLayout().gold_ssd)
    assert(test:MoveMaterial("gold_ssd", "pockets", "warehouse") and test:GetWarehouseLayout().gold_ssd,
        "内容物回库未补充位置")
    assert(test:Equip("rig_drc") and not test:GetWarehouseLayout().rig_drc)
    assert(test:Unequip("rig") and test:GetWarehouseLayout().rig_drc, "卸下装备回库位置缺失")
    local before = EconomicSnapshot(test:GetSnapshot())
    assert(test:SortWarehouse() and SnapshotEqual(EconomicSnapshot(test:GetSnapshot()), before), "整理改变数量、余额或装配")
    assert(test:MoveWarehouseItem("gold", 7, 7) and test:GetWarehouseLayout().gold.row == 7, "整理后仍强制自动排序")
    local broken = test:GetSnapshot()
    broken.warehouseLayout = { gold = { column = 999, row = math.huge }, documents = { column = 1, row = 1 },
        rig_drc = { column = 1, row = 1 }, unknown = { column = 1, row = 1 } }
    assert(test:Restore(broken) and not test:GetWarehouseLayout().unknown and test:GetBalance() == broken.balance,
        "异常布局未修复或破坏经济数据")
    local repaired = test:GetWarehouseLayout()
    for id, position in pairs(repaired) do assert(test:CanPlaceWarehouseItem(id, position.column, position.row)) end
    assert(broken.warehouseLayout.gold.column == 999, "布局修复修改了输入快照")
    -- 内存文件替身：成功写入规范化布局，失败保持位置、余额、数量及上一份有效存档。
    local oldFile, oldFileSystem = File, fileSystem
    local files, failWrite = {}, false
    _G["fileSystem"] = { FileExists = function(_, path) return files[path] ~= nil end }
    _G["File"] = function(path, mode)
        return { IsOpen = function() return mode == FILE_WRITE or files[path] ~= nil end,
            ReadString = function() return files[path] end,
            WriteString = function(_, text) files[path] = failWrite and "损坏" or text; return not failWrite end,
            Dispose = function() end }
    end
    local ok, message = pcall(function()
        local old = Inventory.New(123):GetSnapshot()
        old.defaultSafeVersion, old.counts.safe_basic, old.equipped.safe = nil, nil, ""
        files["trade_inventory_v1.json"] = cjson.encode(old)
        local disk = Inventory.New(123)
        disk:Load()
        assert(disk:GetEquipped("safe").id == "safe_basic" and disk:GetCount("safe_basic") == 1,
            "从磁盘读取旧账户未补发默认两格安全箱")
        assert(disk:CollectSafeReward())
        local data = cjson.decode(files["trade_inventory_a.json"])
        assert(data.snapshot.version == 5 and data.snapshot.warehouseLayout.gold, "存档未写入规范化仓库位置")
        assert(disk:MoveWarehouseItem("gold", 7, 3))
        local stored = files["trade_inventory_b.json"]
        local state = disk:GetSnapshot()
        failWrite = true
        assert(not disk:MoveWarehouseItem("gold", 7, 5) and SnapshotEqual(disk:GetSnapshot(), state),
            "写入失败仍改变仓库位置")
        assert(files["trade_inventory_b.json"] == stored)
        local restored = Inventory.New(0); restored:Load()
        assert(SnapshotEqual(restored:GetSnapshot(), state), "双槽回退没有恢复仓库位置")
    end)
    _G["File"], _G["fileSystem"] = oldFile, oldFileSystem
    assert(ok, message)
    print("[整备验证] 仓库坐标迁移、深拷贝、边界、减量/售罄/回库、异常布局修复及双槽写失败保护通过")
end

local function CheckLayout()
    UI.Layout()
    local rig = Widget("loadoutTitle_rig"):GetAbsoluteLayout()
    local pockets = Widget("loadoutTitle_pockets"):GetAbsoluteLayout()
    local backpack = Widget("loadoutTitle_backpack"):GetAbsoluteLayout()
    assert(rig.y < pockets.y and pockets.y < backpack.y, "整备页顺序不是胸挂 → 口袋 → 背包")
    local w, h = UI.GetViewportSize()
    for _, id in ipairs({ "loadoutEquipment", "loadoutEquipment_armor", "loadoutEquipment_pistol", "loadoutPrimary1", "loadoutPrimary2", "loadoutFilter_safe", "loadoutSort", "loadoutContainers", "loadoutWarehouse", "loadoutWarehouseScroll", "loadoutContinue", "loadoutBack", "loadoutFooter" }) do
        local r = Widget(id):GetAbsoluteLayout()
        assert(r.w > 0 and r.h > 0, "布局为空：" .. id)
        assert(r.x >= -1 and r.y >= -1 and r.x + r.w <= w + 2 and r.y + r.h <= h + 2,
            "超出屏幕：" .. id .. " " .. r.x .. "," .. r.y .. "," .. r.w .. "," .. r.h .. " 视口 " .. w .. "," .. h)
    end
    local cellWidget = Widget("loadoutWarehouseCell_1_1")
    local cell = cellWidget:GetAbsoluteLayout()
    local pocketWidget = Widget("loadoutCell_pockets_1_1_1")
    local pocketCell = pocketWidget:GetAbsoluteLayout()
    local tolerance = 2 / UI.GetScale()
    assert(cellWidget.props.width == pocketWidget.props.width and cellWidget.props.height == pocketWidget.props.height,
        "左右单元格的逻辑尺寸不一致")
    assert(math.abs(cell.w - pocketCell.w) <= tolerance and math.abs(cell.h - pocketCell.h) <= tolerance,
        "右侧仓库与左侧口袋单元格大小不一致")
    local backpackCell = UI.GetRoot():FindById("loadoutCell_backpack_1_1_1")
    if backpackCell then
        local r = backpackCell:GetAbsoluteLayout()
        assert(math.abs(cell.w - r.w) <= tolerance and math.abs(cell.h - r.h) <= tolerance,
            "右侧仓库与左侧背包单元格大小不一致")
    end
    local grid = Widget("loadoutWarehouseGrid")
    local gridBounds = grid:GetAbsoluteLayout()
    local logicalWidth = cellWidget.props.width * 8
    assert(grid.props.width == logicalWidth and math.abs(gridBounds.w - logicalWidth) <= tolerance,
        "仓库仍按栏宽拉伸格子")
    local lastCell = Widget("loadoutWarehouseCell_1_8"):GetAbsoluteLayout()
    assert(math.abs(lastCell.x + lastCell.w - gridBounds.x - gridBounds.w) <= tolerance,
        "仓库第八列未对齐内容边界")
    print(string.format("[整备验证] 等尺寸：逻辑格 %.0f，仓库首格 %.3f，口袋 %.3f，八列 %.3f，缩放 %.3f",
        cellWidget.props.width, cell.w, pocketCell.w, gridBounds.w, UI.GetScale()))
    CheckWarehouseLayers()
    local equipment = Widget("loadoutEquipment"):GetAbsoluteLayout()
    local middle = Widget("loadoutContainers"):GetAbsoluteLayout()
    local warehouse = Widget("loadoutWarehouse"):GetAbsoluteLayout()
    assert(equipment.x + equipment.w <= middle.x + 1 and middle.x + middle.w <= warehouse.x + 1, "三列重叠")
    for _, id in ipairs({ "loadoutCharacter", "loadoutCharacter_helmet", "loadoutCharacter_knife", "loadoutTitle_keys" }) do
        assert(not UI.GetRoot():FindById(id), "不需要的展示仍存在：" .. id)
    end
    local function CheckImages(widget)
        local image = widget.props.backgroundImage
        if type(image) == "string" then
            for _, name in ipairs({ "operator.png", "helmet.png", "knife.png", "keycase.png", "accesscard.png", "safecase.png" }) do
                assert(not image:find(name, 1, true), "不需要的图片仍在显示：" .. image)
            end
        end
        for _, child in ipairs(widget:GetChildren()) do CheckImages(child) end
    end
    CheckImages(Widget("loadoutScreen"))
    local safe = Widget("loadoutSafeSection")
    local function CheckSafeImages(widget)
        assert(not widget.props.backgroundImage, "安全箱提前添加了图片")
        for _, child in ipairs(widget:GetChildren()) do CheckSafeImages(child) end
    end
    CheckSafeImages(safe)
end

local function CheckSafeData()
    local test = Inventory.New(0)
    local columns, rows = test:GetContainerSize("safe")
    assert(test:GetEquipped("safe").id == "safe_basic" and test:GetCount("safe_basic") == 1
        and columns == 2 and rows == 1 and test:GetContainerCapacity("safe") == 2,
        "新账户未默认配备 2×1 两格安全箱")
    assert(test:GetCount("safe_standard") == 0, "默认发放了旧四格箱")
    assert(not test:Buy("safe_basic", 1) and not test:Sell("safe_basic", 1), "基础安全箱不得自行开放交易")
    assert(not test:Buy("safe_standard", 1) and not test:Sell("safe_standard", 1), "安全箱不得自行开放交易")
    local basic = test:GetSnapshot()
    basic.counts.gold, basic.counts.documents, basic.counts.gold_ssd = 2, 1, 1
    assert(test:Restore(basic) and test:MoveMaterial("gold", "warehouse", "safe"))
    local full = test:GetSnapshot()
    assert(not test:MoveMaterial("gold", "warehouse", "safe") and not test:MoveMaterial("gold_ssd", "warehouse", "safe")
        and SnapshotEqual(test:GetSnapshot(), full), "两格基础箱满箱后仍能放入物资")
    assert(test:Unequip("safe") and test:GetWarehouseCount("gold") == 2 and test:GetWarehouseCount("safe_basic") == 1)
    assert(test:Restore(test:GetSnapshot()) and not test:GetEquipped("safe") and test:GetCount("safe_basic") == 1,
        "基础箱卸下后被重新发放或装备")
    assert(test:Equip("safe_basic") and not test:MoveMaterial("documents", "warehouse", "safe"),
        "2×2 物资被两格基础箱接受")
    local legacy = { version = 1, balance = 123, counts = { documents = 1, gold = 1 },
        equipped = { rig = "", backpack = "" }, carry = { safe = { documents = 1 } } }
    assert(test:Restore(legacy) and test:GetWarehouseCount("documents") == 1 and test:GetEquipped("safe").id == "safe_basic",
        "旧版物资未回库或没有补发基础安全箱")
    assert(test:GetCount("safe_standard") == 0 and test:GetCount("safe_basic") == 1 and test:GetBalance() == 123)
    assert(legacy.equipped.safe == nil and legacy.counts.safe_basic == nil, "迁移修改了原快照")
    assert(test:Restore(test:GetSnapshot()) and test:GetCount("safe_basic") == 1, "恢复存档重复赠送基础箱")
    local owned = test:GetSnapshot()
    owned.counts.safe_standard, owned.equipped.safe = 1, ""
    assert(test:Restore(owned) and not test:GetEquipped("safe"), "仅持有安全箱不应显示容量")
    assert(test:Equip("safe_standard") and test:MoveMaterial("documents", "warehouse", "safe"))
    local configured = test:GetSnapshot()
    assert(test:Restore(configured) and test:GetEquipped("safe").id == "safe_standard", "玩家设置未保存")
    local previous = test:GetSnapshot(); previous.version = 2
    assert(test:Restore(previous) and not test:GetEquipped("safe") and test:GetWarehouseCount("documents") == 1,
        "上一版自动装备的占位安全箱未恢复为空槽")
    assert(test:Restore(configured))
    assert(test:Unequip("safe") and test:GetWarehouseCount("documents") == 1)
    local unequipped = test:GetSnapshot()
    assert(test:Restore(unequipped) and not test:GetEquipped("safe"), "新版存档卸下状态被覆盖")
    assert(test:GetContainerSize("safe") == 0 and not test:MoveMaterial("gold", "warehouse", "safe"))
    local invalid = test:GetSnapshot()
    invalid.carry.safe.gold = 1
    assert(not test:Restore(invalid), "未装备安全箱却持有箱内物资")
    invalid = test:GetSnapshot(); invalid.equipped.safe = "rig_gir"
    assert(not test:Restore(invalid), "安全箱类型校验失效")
    invalid = test:GetSnapshot(); invalid.counts.safe_standard = 0; invalid.equipped.safe = "safe_standard"
    assert(not test:Restore(invalid), "未持有的安全箱被装备")
    invalid = test:GetSnapshot(); invalid.equipped.safe = nil
    assert(not test:Restore(invalid), "新版缺少安全箱字段被当成旧存档")
    assert(test:Equip("safe_standard") and test:MoveMaterial("documents", "warehouse", "safe"))
    -- 只在内存测试中定义替换件，不向游戏新增型号、售价或获取渠道。
    local items = Inventory.Items
    items[#items + 1] = { id = "validation_safe_large", name = "验收大箱", category = "safe", rarity = "测试", color = { 139, 166, 151, 255 },
        price = 0, slots = 6, columns = 3, rows = 2, weight = "测试", code = "TEST", description = "仅验收", purchasable = false }
    items[#items + 1] = { id = "validation_safe_small", name = "验收小箱", category = "safe", rarity = "测试", color = { 139, 166, 151, 255 },
        price = 0, slots = 2, columns = 2, rows = 1, weight = "测试", code = "TEST", description = "仅验收", purchasable = false }
    local withCases = test:GetSnapshot()
    withCases.counts.validation_safe_large, withCases.counts.validation_safe_small = 1, 1
    assert(test:Restore(withCases))
    assert(test:Equip("validation_safe_large") and test.carry.safe.documents == 1, "更换大箱未保留内容")
    columns, rows = test:GetContainerSize("safe")
    assert(columns == 3 and rows == 2 and test:GetWarehouseCount("safe_standard") == 1)
    assert(test:Equip("validation_safe_small"))
    assert(test:GetWarehouseCount("documents") == 1 and test:GetCount("documents") == 1, "换小箱丢失物资")
    assert(test:MoveMaterial("gold", "warehouse", "safe") and test:Sell("gold", 1))
    assert(test.carry.safe.gold == 0 and test:GetCount("gold") == 0, "出售箱内物资未同步扣除")
    assert(test:Unequip("safe") and test:GetWarehouseCount("validation_safe_small") == 1)
    table.remove(items); table.remove(items)
    legacy.carry = nil
    assert(test:Restore(legacy) and test:GetEquipped("safe").id == "safe_basic", "无携行字段的旧版存档未补发基础箱")
    for version = 2, 4 do
        local old = { version = version, balance = 123, counts = { documents = 1 },
            equipped = { rig = "", backpack = "", safe = "" }, carry = { safe = {} } }
        assert(test:Restore(old) and test:GetEquipped("safe").id == "safe_basic" and test:GetCount("safe_basic") == 1,
            "旧空槽没有补发两格基础箱")
        assert(old.counts.safe_basic == nil and old.equipped.safe == "", "迁移修改旧存档输入")
        assert(test:Unequip("safe") and test:CollectSafeReward() and not test:GetEquipped("safe")
            and test:GetCount("safe_basic") == 1, "提交交易覆盖卸下状态或重复补发")
        local upgraded = configured
        upgraded.version, upgraded.defaultSafeVersion = version, nil
        assert(test:Restore(upgraded) and test:GetCount("safe_basic") == 1 and test:GetCount("documents") == 1)
        if version == 2 then
            assert(test:GetEquipped("safe").id == "safe_basic" and test:GetWarehouseCount("documents") == 1)
        else
            assert(test:GetEquipped("safe").id == "safe_standard" and test.carry.safe.documents == 1,
                "基础箱补发覆盖已有四格箱或丢失内容物")
        end
    end
    print("[整备验证] 默认两格安全箱、旧存档一次性补发、容量限制、物资守恒与卸下状态保存通过")
end

local function CheckRigData()
    local test = Inventory.New(1000000)
    local total = 0
    for _, item in ipairs(Inventory.Items) do
        -- 旧版胸挂只有存档兼容，没有本地图与分袋；红级胸挂有图有分袋，必须一起校验。
        if item.category == "rig" and not item.skinKey
            and (item.purchasable ~= false or item.adUnlock == true) then
            total = total + 1
            assert(item.image and cache:GetResource("Texture2D", item.image), "胸挂本地图片未加载：" .. item.id)
            assert(item.compartments and #item.compartments > 0)
            local occupied, capacity = {}, 0
            for _, bag in ipairs(item.compartments) do
                assert(bag.column >= 1 and bag.row >= 1 and bag.width >= 1 and bag.height >= 1)
                for y = bag.row, bag.row + bag.height - 1 do
                    for x = bag.column, bag.column + bag.width - 1 do
                        local key = y .. ":" .. x
                        assert(not occupied[key], "袋区重叠：" .. item.id)
                        occupied[key], capacity = true, capacity + 1
                    end
                end
            end
            assert(capacity == item.slots and test:GetContainerCapacity("rig", { rig = item.id }) == capacity,
                "实际格数与容量不一致：" .. item.id)
            local equipped = { rig = item.id }
            for documents = 0, 4 do
                for gold = 0, 12 do
                    local placements = test:GetPlacements("rig", { documents = documents, gold = gold }, equipped)
                    -- 当前目录仅包含小矩形袋：按每袋可放文件数枚举，再验证剩余金条容量。
                    local function CanFit(bagIndex, remainingDocuments, goldCapacity)
                        if bagIndex > #item.compartments then return remainingDocuments == 0 and goldCapacity >= gold end
                        local bag = item.compartments[bagIndex]
                        local maxDocuments = math.min(remainingDocuments, math.floor(bag.width / 2) * math.floor(bag.height / 2))
                        for count = 0, maxDocuments do
                            local availableGold = math.floor((bag.width * bag.height - count * 4) / 2)
                            if CanFit(bagIndex + 1, remainingDocuments - count, goldCapacity + availableGold) then return true end
                        end
                        return false
                    end
                    assert((placements ~= nil) == CanFit(1, documents, 0), "自动装箱误拒绝或超容量：" .. item.id)
                    if placements then
                        local taken = {}
                        assert(#placements == documents + gold)
                        for _, p in ipairs(placements) do
                            local bag = item.compartments[p.compartment]
                            assert(p.column >= bag.column and p.row >= bag.row
                                and p.column + p.width <= bag.column + bag.width
                                and p.row + p.height <= bag.row + bag.height, "物品跨袋：" .. item.id)
                            for y = p.row, p.row + p.height - 1 do
                                for x = p.column, p.column + p.width - 1 do
                                    local key = y .. ":" .. x
                                    assert(not taken[key], "携行物品重叠")
                                    taken[key] = true
                                end
                            end
                        end
                    end
                end
            end
        end
    end
    assert(total == 17, "完整图片应对应 17 种胸挂")
    -- 旧型号仍可恢复并装备，退市不改变旧资产或原矩形容量。
    for _, id in ipairs({ "rig_light", "rig_assault", "rig_heavy" }) do
        assert(not test:Buy(id, 1), "旧型号仍可购买")
        for version = 1, 3 do
            local fixture = Inventory.New(123):GetSnapshot()
            fixture.version, fixture.counts[id], fixture.counts.documents = version, 1, 1
            fixture.counts.rig_gir = 0
            fixture.equipped.rig, fixture.carry.rig.documents = id, 1
            if version == 1 then fixture.equipped.safe = nil end
            assert(test:Restore(fixture) and test:GetCount(id) == 1 and test:GetCount("documents") == 1)
            assert(test:Unequip("rig") and test:GetWarehouseCount("documents") == 1 and test:Equip(id))
        end
    end
    -- 测试专用袋区：[X/X][X/X]。四格不能拼成文件袋，金条可转为竖向。
    local items = Inventory.Items
    items[#items + 1] = { id = "validation_rig_split", name = "验收分隔胸挂", category = "rig", rarity = "测试",
        color = { 139, 166, 151, 255 }, price = 0, slots = 4, weight = "测试", code = "TEST", description = "仅验收",
        purchasable = false, compartments = {
            { column = 1, row = 1, width = 1, height = 2 }, { column = 2, row = 1, width = 1, height = 2 } } }
    local fixture = Inventory.New(0):GetSnapshot()
    fixture.counts.validation_rig_split, fixture.counts.documents, fixture.counts.gold = 1, 1, 3
    fixture.equipped.rig = "validation_rig_split"
    assert(test:Restore(fixture))
    local before = test:GetSnapshot()
    assert(not test:MoveMaterial("documents", "warehouse", "rig") and SnapshotEqual(test:GetSnapshot(), before),
        "文件跨袋放入或失败改变账户")
    assert(test:MoveMaterial("gold", "warehouse", "rig") and test:MoveMaterial("gold", "warehouse", "rig"))
    for _, p in ipairs(test:GetPlacements("rig")) do assert(p.width == 1 and p.height == 2, "金条没有旋转入窄袋") end
    before = test:GetSnapshot()
    assert(not test:MoveMaterial("gold", "warehouse", "rig") and SnapshotEqual(test:GetSnapshot(), before), "满胸挂继续入库")
    fixture = test:GetSnapshot()
    fixture.counts.rig_gir, fixture.counts.rig_light = 1, 1
    fixture.equipped.rig, fixture.carry.rig = "rig_light", { documents = 1 }
    assert(test:Restore(fixture) and test:Equip("validation_rig_split"))
    assert(test:GetWarehouseCount("documents") == 1 and test:GetCount("documents") == 1, "换袋型不兼容的胸挂丢物")
    table.remove(items)
    print("[整备验证] 17 种胸挂本地图、分袋容量、边界、金条旋转、旧存档兼容与换装守恒通过")
end

V.atFrame(15, function()
    CheckSafeData()
    CheckRigData()
    CheckWarehouseData()
    local test = Inventory.New(500000)
    local fixture = test:GetSnapshot(); fixture.counts.safe_standard = 1
    assert(test:Restore(fixture) and test:Equip("safe_standard"))
    assert(not test:IsReady())
    assert(test:Buy("rig_gir", 1) and test:Buy("pack_map", 1))
    assert(test:IsReady())
    assert(test:GetWarehouseCount("rig_gir") == 0, "已装备件不应重复出现在仓库")
    assert(test:Unequip("rig") and not test:IsReady() and test:GetWarehouseCount("rig_gir") == 1)
    assert(test:Equip("rig_gir") and test:GetCount("rig_gir") == 1)
    assert(test:CollectSafeReward())
    assert(not test:MoveMaterial("documents", "warehouse", "pockets"), "2×2 文件不能放入单行口袋")
    assert(test:MoveMaterial("documents", "warehouse", "safe"))
    assert(test:GetWarehouseCount("documents") == 0 and test:GetCount("documents") == 1)
    assert(not test:MoveMaterial("gold", "warehouse", "safe"), "满安全箱不应允许塞入物品")
    assert(test:MoveMaterial("documents", "safe", "warehouse"))
    assert(test:MoveMaterial("gold", "warehouse", "rig"))
    assert(test:Unequip("rig") and test:GetWarehouseCount("gold") == 1, "卸下容器后内容物未回库")
    local invalid = test:GetSnapshot()
    invalid.carry.safe.documents = 100000
    assert(not test:Restore(invalid), "非法超量存档被接受")
    invalid = test:GetSnapshot()
    invalid.carry.rig.gold = 1
    assert(not test:Restore(invalid), "未装备的容器仍可恢复内容物")
    assert(test:Equip("rig_gir"))
    assert(test:MoveMaterial("gold", "warehouse", "backpack"))
    assert(test:Sell("gold", 1) and test.carry.backpack.gold == 0, "出售已携带物资未同步扣除")
    Inventory.storageEnabled = false
    assert(Inventory:Restore(Inventory.New(Money.Balance):GetSnapshot()))
    Deployment.UseInventoryBalance(); Deployment.Show()
    -- 未装备胸挂/背包也能直接进入行动：不再被拦到整备页。
    assert(not Inventory:IsReady(), "空账户不应判定为装备齐全")
    Click("deployButton")
    assert(not Loadout.IsVisible() and not Deployment.IsVisible(), "缺装备时被拦在部署页")
    assert(UI.GetRoot():FindById("actionMapImage"), "缺装备时没有进入行动地图")
    ReturnToActionMap()
    Deployment.Show()
    -- 手动进入整备页时，继续按钮保持可用，只给提示。
    Click("openLoadout")
    assert(Loadout.IsVisible() and not Deployment.IsVisible(), "手动整备入口不可用")
    assert(not Widget("decoderOverlay"):IsVisible())
    OpenSafe()
    assert(not Widget("decoderOverlay"):IsVisible(), "整备页穿透打开保险箱")
    local button = Widget("loadoutContinue") --[[@as Button]]
    assert(not button:IsDisabled(), "缺装备时继续按钮被禁用")
    assert(button.props.text == "开始行动  →", "缺装备时按钮文案未改为可继续")
    assert(Widget("loadoutReadiness").props.text:find("仍可开始行动", 1, true), "缺装备提示未说明仍可行动")
    Loadout.HandleKey(KEY_RETURN)
    assert(not Loadout.IsVisible(), "缺装备时回车没有继续行动")
    assert(UI.GetRoot():FindById("actionMapImage"), "缺装备继续后没有进入行动地图")
    ReturnToActionMap()
    Deployment.Show()
    Click("openLoadout")
    assert(Loadout.IsVisible())
    assert(not UI.GetRoot():FindById("loadoutWarehouse_rig_gir"), "空账户不应显示虚假装备")
    assert(UI.GetRoot():FindById("loadoutGrid_safe") and #Widget("loadoutCompartment_safe_1"):GetChildren() == 2,
        "默认两格安全箱没有渲染 2×1 收纳区")
    assert(UI.GetRoot():FindById("loadoutUnequip_safe"), "默认安全箱缺少卸下操作")
    assert(#Widget("loadoutSlot_safe"):GetChildren() == 0, "安全箱图片预留位置不为空")
    local title = Widget("loadoutTitle_safe") --[[@as Label]]
    assert(title:GetText() == "安全箱：0/2", "默认安全箱容量文本不是两格")
    CheckLayout()
    print("[整备验证] 无装备可进行动、仓库数量、容器边界、存档校验与输入隔离通过")
end)

V.atFrame(35, function()
    Click("loadoutTrade")
    assert(Trade.IsVisible() and not Loadout.IsVisible())
    Click("tradeAction"); Click("tradeConfirmButton")
    Click("tradeCategory_backpack"); Trade.SelectItem("pack_map"); Click("tradeAction"); Click("tradeConfirmButton")
    Click("tradeBack")
    assert(Loadout.IsVisible() and not Deployment.IsVisible(), "补购后没有返回整备页")
    assert(Inventory:IsReady())
    local button = Widget("loadoutContinue") --[[@as Button]]
    assert(not button:IsDisabled())
    Click("loadoutUnequip_rig")
    assert(not Inventory:IsReady() and Inventory:GetWarehouseCount("rig_gir") == 1)
    Click("loadoutWarehouse_rig_gir")
    Click("loadoutMove_rig")
    assert(Inventory:IsReady(), "仓库选中装备操作失败")
    assert(Inventory:GetCount("rig_gir") == 1 and Inventory:GetWarehouseCount("rig_gir") == 0)
    assert(Inventory:Buy("rig_drc", 1))
    assert(Inventory:CollectSafeReward())
    local fixture = Inventory:GetSnapshot(); fixture.counts.safe_standard, fixture.counts.gold_ssd = 1, 1
    assert(Inventory:Restore(fixture))
    Loadout.Update()
    assert(Inventory:Unequip("safe"))
    Loadout.Update()
    assert(not UI.GetRoot():FindById("loadoutGrid_safe"), "持有但未设置安全箱时显示了单元格")
    local scroll = Widget("loadoutCarryScroll") --[[@as ScrollView]]
    scroll:ScrollToBottom()
    Click("loadoutWarehouse_safe_standard"); Click("loadoutSlot_safe")
    assert(Inventory:GetEquipped("safe") and UI.GetRoot():FindById("loadoutGrid_safe"), "设置安全箱后没有显示单元格")
    scroll:ScrollToTop()
    Loadout.SelectItem("documents", "warehouse"); Loadout.MoveSelected("safe")
    assert(Inventory.carry.safe.documents == 1)
    Loadout.SelectItem("gold", "warehouse"); Loadout.MoveSelected("pockets")
    assert((Inventory.carry.pockets.gold or 0) == 0 and Inventory:GetWarehouseCount("gold") == 1,
        "长条金条被独立口袋接受")
    Loadout.SelectItem("gold_ssd", "warehouse"); Loadout.MoveSelected("pockets")
    assert(Inventory.carry.pockets.gold_ssd == 1)
    Loadout.SelectItem("gold_ssd", "pockets"); Loadout.MoveSelected("warehouse")
    assert(Inventory:GetWarehouseCount("gold_ssd") == 1)
    Loadout.SelectItem("gold", "warehouse"); Loadout.MoveSelected("rig")
    Loadout.SelectItem("gold", "rig")
    Click("loadoutUnequip_rig")
    assert(not Widget("loadoutItemActions"):IsVisible(), "卸下后仍保留失效物资来源")
    assert(Inventory:GetWarehouseCount("gold") == 1)
    Click("loadoutWarehouse_rig_gir"); Click("loadoutMove_rig")
    CheckLayout()
    print("[整备验证] 补购返回、装备卸下、点击装配、物资容器转移通过")
end)

V.atFrame(65, function()
    Click("loadoutBack")
    assert(Deployment.IsVisible())
    Click("openLoadout")
    assert(Loadout.IsVisible(), "装齐后手动整备入口不可用")
    CheckLayout()
    Click("loadoutBack")
    Deployment.StartAction()
    assert(not Loadout.IsVisible() and not Deployment.IsVisible(), "装齐后没有直接进入行动")
    assert(UI.GetRoot():FindById("actionMapImage"), "装齐后没有进入行动地图")
    -- 只缺背包：不再进整备页，直接进行动地图。
    ReturnToActionMap()
    Deployment.Show()
    assert(Inventory:Unequip("backpack"))
    Deployment.HandleKey(KEY_RETURN)
    assert(not Loadout.IsVisible() and UI.GetRoot():FindById("actionMapImage"), "只缺背包时未直接进入行动")
    -- 装回背包、卸下胸挂，只缺胸挂时同样直接进行动。
    ReturnToActionMap()
    Deployment.Show()
    assert(Inventory:Equip("pack_map") and Inventory:Unequip("rig"))
    Deployment.StartAction()
    assert(not Loadout.IsVisible() and UI.GetRoot():FindById("actionMapImage"), "只缺胸挂时未直接进入行动")
    Click("highValuePoint1")
    OpenSafe(); assert(Widget("decoderOverlay"):IsVisible()); CloseSafe()
    -- 后续帧沿用与原流程相同的收尾状态：整备页可见、仅缺胸挂。
    ReturnToActionMap()
    Deployment.Show()
    Click("openLoadout")
    assert(Loadout.IsVisible() and not Inventory:GetEquipped("rig") and Inventory:GetEquipped("backpack"))
    -- 恢复原始滚动位置，避免影响后续帧的拖拽落点。
    local scroll = Widget("loadoutCarryScroll") --[[@as ScrollView]]
    scroll:ScrollToTop()
    UI.Layout()
    print("[整备验证] 缺胸挂/背包仍可直接行动、手动整备与保险箱交互通过")
end)

V.atFrame(90, function()
    local before = Inventory:GetSnapshot()
    Click("loadoutSort")
    assert(SnapshotEqual(EconomicSnapshot(before), EconomicSnapshot(Inventory:GetSnapshot())), "整理仓库改变经济或装配数据")
    local sorted = Inventory:GetWarehouseLayout()
    Loadout.Refresh()
    assert(SnapshotEqual(Inventory:GetWarehouseLayout(), sorted), "整理位置未保存")
    Click("loadoutFilter_rig")
    assert(not UI.GetRoot():FindById("loadoutWarehouse_pack_map"), "分类筛选未生效")
    Click("loadoutFilter_all")
    CheckLayout()
    print("[整备验证] 仓库筛选、整理与布局检查通过")
end)

V.atFrame(95, function()
    local scroll = Widget("loadoutCarryScroll") --[[@as ScrollView]]
    scroll:ScrollToBottom()
    Click("loadoutReplace_safe")
    assert(not UI.GetRoot():FindById("loadoutWarehouse_rig_gir"), "更换安全箱未切换仓库分类")
    Click("loadoutUnequip_safe")
    assert(not Inventory:GetEquipped("safe") and Inventory:GetWarehouseCount("safe_standard") == 1)
    assert(Inventory:GetWarehouseCount("documents") == 1, "卸下安全箱未将内容物回库")
    assert(not UI.GetRoot():FindById("loadoutGrid_safe"), "未装备安全箱却保留可用格子")
    Click("loadoutWarehouse_safe_standard"); Click("loadoutMove_safe")
    assert(Inventory:GetEquipped("safe").id == "safe_standard" and Inventory:GetWarehouseCount("safe_standard") == 0)
    assert(#Widget("loadoutCompartment_safe_1"):GetChildren() == 4, "安全箱容量渲染错误")
    scroll:ScrollToBottom()
    Drag("loadoutSlot_safe", "loadoutWarehouseScroll", true)
    assert(not Inventory:GetEquipped("safe"), "安全箱拖拽卸下失败")
    scroll:ScrollToBottom()
    Drag("loadoutWarehouse_safe_standard", "loadoutSlot_safe", false)
    assert(Inventory:GetEquipped("safe"), "安全箱拖拽装备失败")
    Click("loadoutFilter_all")
    scroll:ScrollToTop()
    CheckLayout()
    print("[整备验证] 安全箱更换分类、卸下回库、点击及拖拽装配通过")
end)

V.atFrame(105, function()
    local scroll = Widget("loadoutCarryScroll") --[[@as ScrollView]]
    scroll:ScrollToTop()
    Drag("loadoutWarehouse_rig_drc", "loadoutSlot_rig", false)
    assert(Inventory:GetEquipped("rig") and Inventory:GetEquipped("rig").id == "rig_drc", "触摸拖拽装配失败")
    scroll:ScrollToTop()
    Drag("loadoutSlot_rig", "loadoutWarehouseScroll", true)
    assert(not Inventory:GetEquipped("rig"), "鼠标拖拽卸下回库失败")
    assert(Inventory:GetCount("rig_drc") == 1 and Inventory:GetWarehouseCount("rig_drc") == 1)
    print("[整备验证] 真实触摸拖拽装配和鼠标拖拽回库通过")
end)

V.atFrame(115, function()
    local fixture = Inventory.New(Money.Balance):GetSnapshot()
    for _, item in ipairs(Inventory.Items) do
        -- 红级胸挂只能看广告获得，验收时按已解锁状态直接入库。
        if item.category == "rig" and (item.purchasable ~= false or item.adUnlock == true) then
            fixture.counts[item.id] = 1
            if item.adSeconds then
                fixture.adExpires = fixture.adExpires or {}
                fixture.adExpires[item.id] = 4000000000
            end
        end
    end
    fixture.counts.pack_field, fixture.equipped.backpack = 1, "pack_field"
    fixture.equipped.rig = "rig_gir"
    assert(Inventory:Restore(fixture))
    Loadout.Show()
    assert(UI.GetRoot():FindById("loadoutGrid_safe") and #Widget("loadoutSlot_safe"):GetChildren() == 0
        and #Widget("loadoutCompartment_safe_1"):GetChildren() == 2,
        "默认两格安全箱缺失或提前添加了外观图片")
    local scroll = Widget("loadoutCarryScroll") --[[@as ScrollView]]
    scroll:ScrollToTop()
    local warehouse = Widget("loadoutWarehouseScroll") --[[@as ScrollView]]
    warehouse:ScrollToBottom()
    UI.Layout()
    local last = Widget("loadoutWarehouse_rig_quick"):GetAbsoluteLayoutForHitTest()
    local viewport = warehouse:GetAbsoluteLayoutForHitTest()
    assert(last.y >= viewport.y - 1 and last.y + last.h <= viewport.y + viewport.h + 1, "仓库最后一款胸挂无法滚到")
    Click("loadoutWarehouse_rig_quick")
    Click("loadoutMove_rig")
    assert(Inventory:GetEquipped("rig").id == "rig_quick", "最后一款胸挂无法选中装配")
    assert(Inventory:Equip("rig_gir"))
    Loadout.Refresh()
    warehouse:ScrollToTop(); scroll:ScrollToTop()
    local cells = 0
    for _, bag in ipairs(Widget("loadoutGrid_rig"):GetChildren()) do
        for _, cell in ipairs(bag:GetChildren()) do
            if cell.props.id and cell.props.id:find("loadoutCell_", 1, true) then cells = cells + 1 end
        end
    end
    assert(cells == 20 and #Widget("loadoutGrid_rig"):GetChildren() == 6, "GIR 未按 20 格 6 袋渲染")
    CheckLayout()
    print("[整备验证] 全部型号仓库滚动、最后一款装配、20 格分袋渲染与空安全箱通过")
end)

V.atFrame(120, function()
    for _, item in ipairs(Inventory.Items) do
        if item.category == "rig" and (item.purchasable ~= false or item.adUnlock == true) then
            assert(Inventory:Equip(item.id) or Inventory:GetEquipped("rig").id == item.id)
            Loadout.Refresh(); UI.Layout()
            local cells = 0
            local grid = Widget("loadoutGrid_rig")
            local bounds = grid:GetAbsoluteLayout()
            local container = Widget("loadoutContainers"):GetAbsoluteLayout()
            local tile = Widget("loadoutSlot_rig"):GetAbsoluteLayout()
            assert(bounds.x >= tile.x + tile.w + 5 and math.abs(bounds.y - tile.y) <= 1,
                "胸挂单元格未移动到图片右侧：" .. item.id)
            local row = Widget("loadoutEquipmentRow_rig")
            assert(#row:GetChildren() == 2, "胸挂仍保留额外说明区")
            local function CheckNoDescription(widget)
                assert(not widget.props.text or widget.props.id == "loadoutUnequip_rig", "胸挂图片右侧仍显示说明")
                for _, child in ipairs(widget:GetChildren()) do CheckNoDescription(child) end
            end
            CheckNoDescription(row)
            assert(bounds.x + bounds.w <= container.x + container.w + 1, "胸挂网格横向溢出：" .. item.id)
            for _, bag in ipairs(grid:GetChildren()) do
                for _, cell in ipairs(bag:GetChildren()) do
                    if cell.props.id and cell.props.id:find("loadoutCell_", 1, true) then cells = cells + 1 end
                end
            end
            assert(cells == item.slots and #grid:GetChildren() == #item.compartments, "型号格子渲染不一致：" .. item.id)
        end
    end
    assert(Inventory:Equip("rig_gir")); Loadout.Refresh()
    local scroll = Widget("loadoutCarryScroll") --[[@as ScrollView]]
    scroll:ScrollToTop()
    print("[整备验证] 17 种胸挂逐款装备、真实有效格数量及横向布局通过")
end)

V.atFrame(130, function()
    local fixture = Inventory.New(Money.Balance):GetSnapshot()
    fixture.counts.rig_gir, fixture.counts.rig_drc, fixture.counts.pack_field = 1, 1, 1
    fixture.counts.documents, fixture.counts.gold = 3, 2
    fixture.equipped.rig, fixture.equipped.backpack = "rig_gir", "pack_field"
    fixture.warehouseLayout = { documents = { column = 1, row = 1 }, gold = { column = 3, row = 1 },
        rig_drc = { column = 7, row = 1 } }
    assert(Inventory:Restore(fixture))
    Loadout.Show()
    local scroll = Widget("loadoutWarehouseScroll") --[[@as ScrollView]]
    scroll:ScrollToTop()
    local economy = EconomicSnapshot(Inventory:GetSnapshot())
    DragWarehouse("documents", 1, 3, false, 0.2)
    CheckWarehousePosition("documents", 1, 3)
    DragWarehouse("gold", 5, 1, true, 0.7)
    CheckWarehousePosition("gold", 5, 1)
    local before = Inventory:GetSnapshot()
    DragWarehouse("gold", 1, 3, false, 0.2)
    assert(SnapshotEqual(Inventory:GetSnapshot(), before), "占用落点仍移动物资")
    -- 第八列在装备卡旁仍不可放置；单独空末列可以自动竖放，不再按旧 2×2 判越界。
    DragWarehouse("gold", 8, 1, true, 0.2)
    assert(SnapshotEqual(Inventory:GetSnapshot(), before), "两方向均被占用仍移动物资")
    Loadout.SetFilter("material")
    assert(not UI.GetRoot():FindById("loadoutWarehouse_rig_drc"))
    CheckWarehousePosition("documents", 1, 3)
    DragWarehouse("gold", 7, 1, false, 0.2)
    assert(SnapshotEqual(Inventory:GetSnapshot(), before), "隐藏卡片占格被忽略")
    DragWarehouse("gold", 3, 1, true, 0.2, true)
    assert(SnapshotEqual(Inventory:GetSnapshot(), before) and Loadout.IsVisible(), "Esc 取消仍改变位置或关闭整备")
    Loadout.SetFilter("all")
    Loadout.UpdateLayout(true)
    CheckWarehousePosition("gold", 5, 1)
    Loadout.Hide(); Loadout.Show()
    CheckWarehousePosition("documents", 1, 3)
    assert(SnapshotEqual(EconomicSnapshot(Inventory:GetSnapshot()), economy), "仓库重摆修改数量、余额或携行物资")
    print("[整备验证] 鼠标/触摸重摆、不同抓取偏移、占用/越界/隐藏占格、取消、筛选和重开保持位置通过")
end)

V.atFrame(140, function()
    assert(Inventory:MoveWarehouseItem("documents", 1, 11) and Inventory:MoveWarehouseItem("gold", 5, 11))
    Loadout.Refresh()
    local scroll = Widget("loadoutWarehouseScroll") --[[@as ScrollView]]
    scroll:ScrollToBottom(); UI.Layout()
    DragWarehouse("documents", 3, 11, false, 0.2)
    CheckWarehousePosition("documents", 3, 11)
    DragWarehouse("gold", 5, 12, true, 0.2)
    CheckWarehousePosition("gold", 5, 12)
    local snap = Inventory:GetSnapshot()
    assert(Inventory:Restore(cjson.decode(cjson.encode(snap))))
    Loadout.Refresh()
    CheckWarehousePosition("documents", 3, 11)
    -- 账户变化与筛选在拖拽中发生时，必须取消并清理旧控件引用；另一根手指不能结束当前拖拽。
    local r = Widget("loadoutWarehouse_documents"):GetAbsoluteLayoutForHitTest()
    local scale = UI.GetScale()
    local x, y = (r.x + r.w * 0.2) * scale, (r.y + r.h * 0.2) * scale
    UI.HandleTouchBegin(6, x, y, 1); UI.HandleTouchMove(6, x + 30, y, 1)
    UI.HandleTouchBegin(7, x + 60, y, 1); UI.HandleTouchEnd(7, x + 60, y)
    assert(Widget("loadoutDragGhost"):IsVisible(), "其他手指结束了正在进行的拖拽")
    UI.HandleTouchBegin(7, x + 60, y, 1); UI.HandleTouchCancel(7)
    assert(Widget("loadoutDragGhost"):IsVisible(), "其他手指取消终止了当前拖拽")
    UI.HandleTouchCancel(6)
    assert(not Widget("loadoutDragGhost"):IsVisible() and SnapshotEqual(Inventory:GetSnapshot(), snap),
        "源手指取消没有清理拖拽或改变了账户")
    UI.HandleTouchBegin(6, x, y, 1); UI.HandleTouchMove(6, x + 30, y, 1)
    Loadout.SetFilter("material")
    UI.HandleTouchEnd(6, x + 30, y)
    assert(not Widget("loadoutDragGhost"):IsVisible() and SnapshotEqual(Inventory:GetSnapshot(), snap))
    Loadout.SetFilter("all")
    assert(Inventory:MoveWarehouseItem("documents", 1, 3) and Inventory:MoveWarehouseItem("gold", 5, 1))
    Loadout.Refresh(); scroll:ScrollToTop()
    CheckLayout()
    print("[整备验证] 滚动后按内容行列摆放、快照恢复、多指隔离与刷新取消通过")
end)

V.atFrame(150, function()
    -- 缩窄仓库视口，实际触发横向溢出；逻辑八列和账户位置仍保持不变。
    local snapshot = Inventory:GetSnapshot()
    local scroll = Widget("loadoutWarehouseScroll") --[[@as ScrollView]]
    local oldWidth, oldGrow, oldBasis = scroll.props.width, scroll.props.flexGrow, scroll.props.flexBasis
    local ok, message = pcall(function()
        UI.Widget.SetStyle(scroll, { width = 180, flexGrow = 0, flexBasis = "auto" })
        UI.Layout(); scroll:UpdateContentSize(); scroll:SetScroll(10000, 0)
        local sx = scroll:GetScroll()
        assert(sx > 0 and scroll.props.scrollX, "窄仓库没有开启横向滚动")
        DragWarehouse("gold", 7, 3, true, 0.7)
        CheckWarehousePosition("gold", 7, 3)
        DragWarehouse("gold", 6, 3, false, 0.2)
        CheckWarehousePosition("gold", 6, 3)
        assert(SnapshotEqual(EconomicSnapshot(Inventory:GetSnapshot()), EconomicSnapshot(snapshot)),
            "横向滚动后拖拽改变了经济数据")
    end)
    UI.Widget.SetStyle(scroll, { width = oldWidth, flexGrow = oldGrow, flexBasis = oldBasis })
    assert(Inventory:Restore(snapshot))
    Loadout.Refresh(); scroll:SetScroll(0, 0)
    assert(ok, message)
    CheckLayout()
    print("[整备验证] 窄视口横向滚动、右侧列鼠标/触摸重摆及逻辑坐标保持通过")
end)

V.atFrame(170, function()
    Loadout.Back()
    assert(Inventory:Restore(saved))
    Inventory.storageEnabled = storage
    Deployment.UseInventoryBalance()
    print("[整备验证] 全部通过，已恢复玩家原账户")
    V.finish()
end)
