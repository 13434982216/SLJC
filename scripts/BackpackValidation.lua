-- 仅通过 -validate-test 加载：12 款背包的容量、透明图资源、交易、装配及旧存档兼容。
local UI = require("urhox-libs/UI")
local Inventory = require("TradeInventory")
local Catalog = require("BackpackCatalog")
local Trade = require("TradeUI")
local Loadout = require("LoadoutUI")
local Deployment = require("DeploymentUI")
---@type {atFrame: fun(frame: integer, callback: function), finish: fun()}
local V = _G["V"]
local saved, storage = Inventory:GetSnapshot(), Inventory.storageEnabled
local expected = {
    { "heavy", "重型登山包", 40, 691412 }, { "gt5", "GT5野战背包", 30, 180000 },
    { "d3", "D3战术登山包", 28, 102850 }, { "hls2", "HLS-2重型背包", 28, 102990 },
    { "als", "ALS背负系统", 28, 77910 }, { "survival", "生存战术背包", 28, 64450 },
    { "gt1", "GT1户外登山包", 25, 57750 }, { "d2", "D2战术登山包", 24, 59040 },
    { "hiking", "野战徒步背包", 24, 42690 }, { "map", "MAP侦察背包", 24, 41898 },
    { "jungle", "雨林猎手背包", 21, 23940 }, { "ga", "GA野战背包", 20, 24000 },
}

local function Equal(a, b)
    if type(a) ~= type(b) then return false end
    if type(a) ~= "table" then return a == b end
    for key, value in pairs(a) do if not Equal(value, b[key]) then return false end end
    for key in pairs(b) do if a[key] == nil then return false end end
    return true
end

local function Widget(id)
    local widget = UI.GetRoot():FindById(id)
    assert(widget, "缺少控件：" .. id)
    return widget
end

local function Click(id)
    UI.Layout()
    local r = Widget(id):GetAbsoluteLayoutForHitTest()
    local scale = UI.GetScale()
    assert(r.w > 0 and r.h > 0, "点击区域为空：" .. id)
    local x, y = (r.x + r.w / 2) * scale, (r.y + r.h / 2) * scale
    UI.HandleTouchBegin(9, x, y, 1); UI.HandleTouchEnd(9, x, y)
end

local function CountCells(widget, prefix)
    ---@type number
    local count = widget.props.id and widget.props.id:find(prefix, 1, true) == 1 and 1 or 0
    for _, child in ipairs(widget:GetChildren()) do count = count + CountCells(child, prefix) end
    return count
end

local function HasImage(widget, path)
    if widget.props.backgroundImage == path then return true end
    for _, child in ipairs(widget:GetChildren()) do if HasImage(child, path) then return true end end
    return false
end

local function CheckData()
    assert(#Catalog.Items == 12, "背包型号数不是 12")
    local seen = {}
    for index, spec in ipairs(expected) do
        local item = Catalog.Items[index]
        assert(item.id == "pack_" .. spec[1] and item.name == spec[2]
            and item.slots == spec[3] and item.price == spec[4], "型号数据不符：" .. item.id)
        assert(not seen[item.id] and item.category == "backpack" and item.purchasable ~= false)
        seen[item.id] = true
        assert(item.image == "image/loadout/backpacks/" .. spec[1] .. ".png")
        local texture = cache:GetResource("Texture2D", item.image)
        assert(texture and texture:GetWidth() == 512 and texture:GetHeight() == 512, "本地图资源无效：" .. item.id)
        local cells, area = {}, 0
        assert(item.compartments, "缺少容量分区：" .. item.id)
        for _, bag in ipairs(item.compartments or {}) do
            for _, value in ipairs({ bag.column, bag.row, bag.width, bag.height }) do
                assert(value >= 1 and value == math.floor(value), "非整数袋区：" .. item.id)
            end
            area = area + bag.width * bag.height
            for row = bag.row, bag.row + bag.height - 1 do
                for column = bag.column, bag.column + bag.width - 1 do
                    local key = row .. ":" .. column
                    assert(not cells[key], "袋区重叠：" .. item.id); cells[key] = true
                end
            end
        end
        local test = Inventory.New(item.price)
        assert(test:Buy(item.id, 1) and test:GetBalance() == 0 and test:GetCount(item.id) == 1)
        assert(test:GetEquipped("backpack").id == item.id and test:GetContainerCapacity("backpack") == area
            and area == item.slots, "有效格数与标注不一致：" .. item.id)
        local fixture = test:GetSnapshot(); fixture.counts.gold = 22
        assert(test:Restore(fixture))
        local maxGold = math.floor(item.slots / 2)
        for copy = 1, maxGold do assert(test:MoveMaterial("gold", "warehouse", "backpack"), "容量不足：" .. item.id) end
        local before = test:GetSnapshot()
        assert(not test:MoveMaterial("gold", "warehouse", "backpack") and Equal(test:GetSnapshot(), before),
            "满包继续装入或失败修改账户：" .. item.id)
        assert(test:Unequip("backpack") and test:GetWarehouseCount("gold") == 22, "卸下丢失内容物")
        assert(test:Restore(cjson.decode(cjson.encode(test:GetSnapshot()))), "新背包 JSON 恢复失败")
    end
    -- 独立袋边界：徒步包 [4×5 主仓] [1×2][1×2]，文件 2×2 不可借用相邻小袋。
    -- 主仓放四份文件后仅剩一行，小袋不能拼接为 2×2；两根金条可旋转进入小袋，第五份文件拒绝。
    local split = Inventory.New(42690)
    assert(split:Buy("pack_hiking", 1))
    local splitFixture = split:GetSnapshot(); splitFixture.counts.documents, splitFixture.counts.gold = 5, 2
    assert(split:Restore(splitFixture))
    for copy = 1, 4 do assert(split:MoveMaterial("documents", "warehouse", "backpack")) end
    local splitBefore = split:GetSnapshot()
    assert(not split:MoveMaterial("documents", "warehouse", "backpack") and Equal(split:GetSnapshot(), splitBefore),
        "文件跨小袋放入或失败改变账户")
    assert(split:MoveMaterial("gold", "warehouse", "backpack") and split:MoveMaterial("gold", "warehouse", "backpack"))
    for _, placement in ipairs(split:GetPlacements("backpack")) do
        if placement.id == "gold" then assert(placement.width == 1 and placement.height == 2, "小袋金条未旋转") end
    end
    for _, id in ipairs({ "pack_field", "pack_tactical", "pack_expedition" }) do
        local item = Inventory:GetItem(id)
        assert(item and item.purchasable == false, "旧背包未保留或仍在新购列表")
        for version = 1, 4 do
            local test = Inventory.New(123)
            local fixture = test:GetSnapshot()
            fixture.version, fixture.counts[id], fixture.equipped.backpack = version, 1, id
            fixture.counts.documents, fixture.counts.gold = 1, 1
            fixture.carry.backpack = { documents = 1, gold = 1 }
            if version == 1 then fixture.equipped.safe = nil end
            assert(test:Restore(cjson.decode(cjson.encode(fixture))) and test:GetEquipped("backpack").id == id
                and test.carry.backpack.documents == 1 and test:GetContainerCapacity("backpack") == item.slots,
                "旧背包存档不兼容：" .. id .. "/v" .. version)
            assert(not test:Buy(id, 1) and test:Unequip("backpack") and test:Equip(id), "旧资产无法继续装配")
        end
    end
    local test = Inventory.New(2000000)
    assert(test:Buy("pack_ga", 1) and test:Buy("pack_heavy", 1))
    local fixture = test:GetSnapshot(); fixture.counts.gold = 12; fixture.carry.backpack.gold = 10
    assert(test:Restore(fixture) and test:Equip("pack_heavy") and test.carry.backpack.gold == 10,
        "换大包没有保留内容物")
    assert(test:MoveMaterial("gold", "warehouse", "backpack") and test:Equip("pack_ga"))
    assert(test:GetWarehouseCount("gold") == 12 and test:GetCount("gold") == 12, "换小包未全部回库")
    assert(test:Sell("gold", 12) and test:GetCount("gold") == 0, "回库出售数量不守恒")
    print("[背包验证] 12 款图资源、精确容量、满包保护、旧 v1-v4 存档、换包回库和数量守恒通过")
end

V.atFrame(10, function()
    CheckData()
    Inventory.storageEnabled = false
    assert(Inventory:Restore(Inventory.New(2000000):GetSnapshot()))
    Deployment.Hide(); Trade.Show(); Trade.SelectTab("buy"); Trade.SelectCategory("backpack")
    local count = 0
    for _, item in ipairs(Inventory.Items) do
        if item.category == "backpack" then
            local card = UI.GetRoot():FindById("tradeItem_" .. item.id)
            if item.purchasable == false then assert(not card) else
                assert(card and HasImage(card, item.image), "交易卡片没有新图：" .. item.id); count = count + 1
            end
        end
    end
    assert(count == 12)
    for _, item in ipairs(Catalog.Items) do
        Trade.SelectItem(item.id); UI.Layout()
        local preview = Widget("tradeCompartmentPreview")
        assert(preview:GetAbsoluteLayout().h > 0 and CountCells(preview, "tradePreviewCell_") == item.slots,
            "背包预览类别或格数错误：" .. item.id)
    end
    local scroll = Widget("tradeList") --[[@as ScrollView]]
    scroll:ScrollToBottom(); Click("tradeItem_pack_ga")
    local name = Widget("tradeDetailName") --[[@as Label]]
    assert(name:GetText() == "GA野战背包", "末款背包滚动选择失败")
    Click("tradeAction"); Click("tradeCancel")
    assert(Inventory:GetCount("pack_ga") == 0 and Inventory:GetBalance() == 2000000)
    Click("tradeAction"); Click("tradeConfirmButton")
    assert(Inventory:GetCount("pack_ga") == 1 and Inventory:GetBalance() == 1976000, "末款背包触摸购买失败")
    Trade.SelectItem("pack_heavy"); scroll:ScrollToTop()
    print("[背包验证] 12 款交易卡片、逐款预览格子、末项滚动触摸购买和取消通过")
end)

V.atFrame(85, function()
    Trade.Back(); Deployment.Hide()
    local fixture = Inventory.New(2000000):GetSnapshot()
    fixture.counts.rig_gir, fixture.equipped.rig = 1, "rig_gir"
    for _, item in ipairs(Catalog.Items) do fixture.counts[item.id] = 1 end
    fixture.equipped.backpack = "pack_heavy"
    assert(Inventory:Restore(fixture)); Loadout.Show()
    for _, item in ipairs(Catalog.Items) do
        assert(Inventory:Equip(item.id) or Inventory:GetEquipped("backpack").id == item.id)
        Loadout.Refresh(); Loadout.UpdateLayout(true); UI.Layout()
        local grid = Widget("loadoutGrid_backpack")
        assert(CountCells(grid, "loadoutCell_backpack_") == item.slots, "整备有效格数错误：" .. item.id)
        assert(HasImage(Widget("loadoutSlot_backpack"), item.image), "装备槽没有新图：" .. item.id)
        local bounds = grid:GetAbsoluteLayout()
        local container = Widget("loadoutContainers"):GetAbsoluteLayout()
        assert(bounds.w > 0 and bounds.x >= container.x - 1 and bounds.x + bounds.w <= container.x + container.w + 1,
            "背包网格横向溢出：" .. item.id)
        local warehouse = UI.GetRoot():FindById("loadoutWarehouse_pack_heavy")
        if warehouse then assert(HasImage(warehouse, Catalog.Items[1].image)) end
    end
    assert(Inventory:Equip("pack_heavy")); Loadout.Refresh(); UI.Layout()
    local scroll = Widget("loadoutCarryScroll") --[[@as ScrollView]]
    scroll:ScrollToBottom(); UI.Layout()
    local grid = Widget("loadoutGrid_backpack"):GetAbsoluteLayoutForHitTest()
    local viewport = scroll:GetAbsoluteLayoutForHitTest()
    assert(grid.y + grid.h <= viewport.y + viewport.h + 1, "40 格背包底部无法滚到")
    print("[背包验证] 12 款逐款装配、本地图片、实际收纳格与 40 格大包自适应及滚动通过")
end)

V.atFrame(145, function()
    local scroll = Widget("loadoutCarryScroll") --[[@as ScrollView]]
    scroll:ScrollToBottom(); UI.Layout()
    local button = Widget("loadoutUnequip_backpack"):GetAbsoluteLayoutForHitTest()
    local viewport = scroll:GetAbsoluteLayoutForHitTest()
    local sx, sy = scroll:GetScroll()
    scroll:SetScroll(sx, sy + button.y - viewport.y)
    Click("loadoutUnequip_backpack")
    assert(not Inventory:GetEquipped("backpack") and Inventory:GetWarehouseCount("pack_heavy") == 1)
    Loadout.SelectItem("pack_ga", "warehouse"); Loadout.MoveSelected("backpack")
    assert(Inventory:GetEquipped("backpack").id == "pack_ga", "仓库新背包装配失败")
    assert(Inventory:GetCount("pack_heavy") == 1 and Inventory:GetCount("pack_ga") == 1)
    Loadout.Hide(); assert(Inventory:Restore(saved)); Inventory.storageEnabled = storage
    Deployment.UseInventoryBalance(); Deployment.Show()
    print("[背包验证] 全部通过，恢复玩家账户，不写入测试背包")
    V.finish()
end)
