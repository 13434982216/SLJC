-- 仅通过 -validate-test 运行：白色重型登山包（80 格）的纯逻辑回归。
-- 用 V.assert 计入断言；全部使用内存账户，不读写玩家真实存档，也不依赖 UI 时序。
local Inventory = require("TradeInventory")
local Catalog = require("BackpackCatalog")
---@type {atFrame: fun(frame: integer, callback: function), finish: fun(), assert: fun(value: any, message: string?)}
local V = _G["V"]

local Check = V.assert
local originalStorage = Inventory.storageEnabled

local function FindPack(id)
    for _, item in ipairs(Catalog.Items) do
        if item.id == id then return item end
    end
    return nil
end

V.atFrame(30, function()
    Inventory.storageEnabled = false

    local pack = FindPack("pack_white80")
    Check(pack ~= nil, "背包目录缺少 pack_white80")
    if not pack then V.finish(); return end
    Check(pack.name == "白色重型登山包" and pack.category == "backpack" and pack.grade == "red"
        and pack.rarity == "红色", "白色重型登山包的名称/分类/红色品质不符")
    Check(pack.slots == 80 and pack.purchasable ~= false, "白色重型登山包容量或可购买状态不符")
    Check(pack.image == "image/loadout/backpacks/white80.png", "白色重型登山包图标路径不符")

    -- 分区面积必须等于标注容量，且互不重叠。
    local area, cells = 0, {}
    for _, bag in ipairs(pack.compartments or {}) do
        area = area + bag.width * bag.height
        for row = bag.row, bag.row + bag.height - 1 do
            for column = bag.column, bag.column + bag.width - 1 do
                local key = row .. ":" .. column
                Check(not cells[key], "白色重型登山包分区重叠：" .. key)
                cells[key] = true
            end
        end
    end
    Check(area == 80 and pack.slots == 80, "分区面积与标注容量不一致")

    -- 装配后有效格数是 80，而不是旧上限 40。
    local account = Inventory.New(pack.price)
    Check(account:Buy("pack_white80", 1), "购入白色重型登山包失败")
    Check(account:GetEquipped("backpack").id == "pack_white80", "白色重型登山包未自动装备")
    Check(account:GetContainerCapacity("backpack") == 80, "装备后有效格数不是 80")
    local columns, rows = account:GetContainerSize("backpack")
    Check(columns == 8 and rows == 10, "背包网格不是 8 列 10 行，实际 " .. columns .. "×" .. rows)

    -- 40 根金条（各 2 格）刚好填满；第 41 根必须被拒绝且不改账户。
    local fixture = account:GetSnapshot()
    fixture.counts.gold = 41
    Check(account:Restore(fixture), "写入 41 根金条失败")
    for copy = 1, 40 do
        Check(account:MoveMaterial("gold", "warehouse", "backpack"), "第 " .. copy .. " 根金条放入失败")
    end
    Check((account.carry.backpack.gold or 0) == 40, "背包内金条数量不是 40")
    local before = account:GetSnapshot()
    Check(not account:MoveMaterial("gold", "warehouse", "backpack"), "满包仍能继续装入")
    Check(cjson.encode(before) == cjson.encode(account:GetSnapshot()), "满包失败后账户被修改")

    -- 卸下后内容物全部回库，数量守恒。
    Check(account:Unequip("backpack") and account:GetWarehouseCount("gold") == 41, "卸下 80 格背包后数量不守恒")

    -- 同格物资数量上限随最大容量放宽到 80，单容器可放满 80 件 1×1。
    local singles = Inventory.New(pack.price)
    Check(singles:Buy("pack_white80", 1), "购入第二只 80 格背包失败")
    local single = singles:GetSnapshot()
    single.counts.pack_white80 = 1
    single.counts.gold_ssd = 80
    Check(singles:Restore(single), "写入 80 件单格物资失败")
    local placed = 0
    for _ = 1, 80 do
        if singles:MoveMaterial("gold_ssd", "warehouse", "backpack") then placed = placed + 1 end
    end
    Check(placed == 80, "80 格背包无法容纳 80 件单格物资，实际 " .. placed)

    Check(cjson.encode(singles:GetSnapshot()) ~= "", "80 格背包快照无法序列化")
    Inventory.storageEnabled = originalStorage
    print("[80 格背包验证] 红色品质、80 格分区、满包保护、卸下守恒与单格上限通过")
    V.finish()
end)
