-- 仅通过 -validate-test 运行：装备回收与仓库扩容的纯逻辑回归。
-- 用 V.assert 计入断言；不触碰玩家真实存档，全部使用内存账户。
local Inventory = require("TradeInventory")
local Data = require("DeploymentConfig")
---@type {atFrame: fun(frame: integer, callback: function), finish: fun(), assert: fun(value: any, message: string?)}
local V = _G["V"]

local Check = V.assert
local originalStorage = Inventory.storageEnabled

local function SnapshotEqual(a, b)
    return cjson.encode(a) == cjson.encode(b)
end

V.atFrame(30, function()
    Inventory.storageEnabled = false
    Inventory:Restore(Inventory.New(Data.Balance):GetSnapshot())

    -- 装备可售：回收价 = 原价一半；安全箱等仍不可交易。
    local rig = Inventory:GetItem("rig_gir")
    Check(rig ~= nil, "缺少用于验证的胸挂")
    Check(Inventory:GetSellPrice("rig_gir") == math.floor(rig.price * 0.5), "胸挂回收价应为原价一半")
    Check(Inventory:IsSellable("rig_gir"), "胸挂应可出售")
    Check(Inventory:GetSellPrice("pack_map") == math.floor(Inventory:GetItem("pack_map").price * 0.5),
        "背包回收价应为原价一半")
    Check(Inventory:IsSellable("pack_map"), "背包应可出售")
    Check(not Inventory:IsSellable("safe_basic") and not Inventory:IsSellable("safe_standard"), "安全箱不应可出售")
    Check(not Inventory:IsSellable("gold") == false, "物资应可出售")
    Check(Inventory:GetSellPrice("gold") == Inventory:GetItem("gold").price, "物资应按原价回收")

    -- 出售非装备位装备不影响装备位；售罄才卸下。
    local account = Inventory.New(1000000)
    Check(account:Buy("rig_gir", 3), "购入三件胸挂失败")
    Check(account:GetEquipped("rig").id == "rig_gir", "首件胸挂未自动装备")
    local before = account:GetBalance()
    local price = account:GetSellPrice("rig_gir")
    Check(account:Sell("rig_gir", 2) and account:GetCount("rig_gir") == 1
        and account:GetBalance() == before + price * 2, "批量出售装备结算错误")
    Check(account:GetEquipped("rig").id == "rig_gir", "仍持有同名装备时不应卸下装备位")
    Check(account:Sell("rig_gir", 1) and account:GetCount("rig_gir") == 0 and not account:GetEquipped("rig"),
        "售罄装备后应清空装备位")

    -- 出售带内容物的当前背包：内容物随持有量回库，不丢失。
    local carrier = Inventory.New(1000000)
    Check(carrier:Buy("pack_map", 1), "购入背包失败")
    Check(carrier:GetEquipped("backpack").id == "pack_map", "背包未自动装备")
    local lootSnapshot = carrier:GetSnapshot()
    lootSnapshot.counts.gold = 2
    Check(carrier:Restore(lootSnapshot), "写入内容物失败")
    Check(carrier:MoveMaterial("gold", "warehouse", "backpack") and (carrier.carry.backpack.gold or 0) == 1,
        "把金条放入背包失败")
    Check(carrier:Sell("pack_map", 1) and not carrier:GetEquipped("backpack"), "出售当前背包失败")
    Check(carrier:GetWarehouseCount("gold") == 2, "出售背包后内容物未回库")

    -- 出售超过持有量被拒绝，快照不变。
    local guard = Inventory.New(1000000)
    Check(guard:Buy("rig_gir", 1), "购入胸挂失败")
    local guardBefore = guard:GetSnapshot()
    Check(not guard:Sell("rig_gir", 2), "超量出售装备未拒绝")
    Check(not guard:Sell("rig_gir", 0) and not guard:Sell("rig_gir", -1), "非法数量出售未拒绝")
    Check(SnapshotEqual(guardBefore, guard:GetSnapshot()), "被拒绝的出售改变了账户")

    print("[经济验证] 装备回收价、售罄卸下、内容物回库与非法出售拒绝通过")
end)

V.atFrame(45, function()
    -- 批量出售：多条目一次性结算，收入为各条回收价之和。
    local batch = Inventory.New(2000000)
    Check(batch:Buy("rig_gir", 2) and batch:Buy("pack_map", 2), "批量出售准备装备失败")
    local snapshot = batch:GetSnapshot()
    snapshot.counts.gold, snapshot.counts.documents = 3, 2
    Check(batch:Restore(snapshot), "批量出售准备物资失败")
    local before = batch:GetBalance()
    local expected = batch:GetSellPrice("rig_gir") * 2 + batch:GetSellPrice("pack_map") * 2
        + batch:GetSellPrice("gold") * 3 + batch:GetSellPrice("documents") * 2
    Check(batch:SellMany({ { id = "rig_gir", quantity = 2 }, { id = "pack_map", quantity = 2 },
        { id = "gold", quantity = 3 }, { id = "documents", quantity = 2 } }), "批量出售失败")
    Check(batch:GetBalance() == before + expected, "批量出售收入不等于各条之和")
    Check(batch:GetCount("rig_gir") == 0 and batch:GetCount("gold") == 0 and batch:GetCount("documents") == 0,
        "批量出售未清空持有量")
    Check(not batch:GetEquipped("rig") and not batch:GetEquipped("backpack"), "批量售罄装备后应卸下")

    -- 批量出售：任一条目非法则整体拒绝，账户不变。
    local guard = Inventory.New(1000000)
    Check(guard:Buy("rig_gir", 1), "批量原子性准备失败")
    local guardBefore = guard:GetSnapshot()
    Check(not guard:SellMany({ { id = "rig_gir", quantity = 1 }, { id = "gold", quantity = 1 } }),
        "含非法条目的批量出售未拒绝")
    Check(SnapshotEqual(guardBefore, guard:GetSnapshot()), "被拒绝的批量出售改变了账户")
    Check(not guard:SellMany({}), "空批量出售未拒绝")

    -- 批量回库：把随身容器里的物资一次性放回仓库。
    local carry = Inventory.New(2000000)
    Check(carry:Buy("pack_map", 1), "批量回库准备背包失败")
    local loaded = carry:GetSnapshot()
    loaded.counts.gold, loaded.counts.documents = 2, 1
    Check(carry:Restore(loaded), "批量回库准备物资失败")
    Check(carry:MoveMaterial("gold", "warehouse", "backpack") and carry:MoveMaterial("gold", "warehouse", "backpack")
        and carry:MoveMaterial("documents", "warehouse", "backpack"), "把物资放入背包失败")
    Check((carry.carry.backpack.gold or 0) == 2 and (carry.carry.backpack.documents or 0) == 1,
        "背包内容物数量错误")
    Check(carry:MoveMaterialsToWarehouse("backpack"), "批量回库失败")
    Check((carry.carry.backpack.gold or 0) == 0 and (carry.carry.backpack.documents or 0) == 0,
        "批量回库未清空背包")
    Check(carry:GetWarehouseCount("gold") == 2 and carry:GetWarehouseCount("documents") == 1,
        "批量回库后仓库持有量错误")
    Check(not carry:MoveMaterialsToWarehouse("backpack"), "空容器批量回库未拒绝")
    Check(not carry:MoveMaterialsToWarehouse("unknown"), "未知容器批量回库未拒绝")

    -- 一键回库：遍历背包/胸挂/口袋/安全箱，把所有物资一次性放回仓库（UI 按钮行为）。
    local all = Inventory.New(2000000)
    Check(all:Buy("pack_map", 1) and all:Buy("rig_gir", 1), "一键回库准备容器失败")
    local multi = all:GetSnapshot()
    multi.counts.gold, multi.counts.documents = 2, 1
    Check(all:Restore(multi), "一键回库准备物资失败")
    Check(all:MoveMaterial("gold", "warehouse", "backpack") and all:MoveMaterial("documents", "warehouse", "backpack")
        and all:MoveMaterial("gold", "warehouse", "rig"), "把物资分散到多个容器失败")
    local moved = false
    for _, from in ipairs({ "backpack", "rig", "pockets", "safe" }) do
        if all:MoveMaterialsToWarehouse(from) then moved = true end
    end
    Check(moved, "一键回库未处理任何容器")
    Check((all.carry.backpack.gold or 0) == 0 and (all.carry.rig.gold or 0) == 0
        and (all.carry.backpack.documents or 0) == 0, "一键回库未清空随身容器")
    Check(all:GetWarehouseCount("gold") == 2 and all:GetWarehouseCount("documents") == 1,
        "一键回库后仓库持有量错误")

    print("[经济验证] 批量出售原子结算与随身物资批量回库通过")
end)

V.atFrame(50, function()
    -- 仓库扩容：等级 1 起步，花费提升行数，两仓库同步，满级拒绝。
    local vault = Inventory.New(1000000)
    local maxLevel = vault:GetWarehouseLevelCount()
    Check(maxLevel >= 2, "仓库应至少有两级")
    Check(vault:GetWarehouseLevel() == 1, "仓库初始等级应为 1")
    local baseRows = vault:GetWarehouseRows()
    Check(baseRows >= 1, "初始仓库行数应至少为 1")
    local cost, nextRows = vault:GetWarehouseUpgradeCost()
    Check(cost ~= nil and nextRows > baseRows, "首级扩容费用或行数无效")

    local balance = vault:GetBalance()
    Check(vault:UpgradeWarehouse() and vault:GetWarehouseLevel() == 2, "仓库扩容未升级")
    Check(vault:GetBalance() == balance - cost, "仓库扩容扣费错误")
    Check(vault:GetWarehouseRows() == nextRows, "扩容后行数未更新")
    local _, materialRows = vault:GetMaterialWarehouseSize()
    Check(materialRows == nextRows, "物资仓库未随等级同步扩容")
    local _, equipRows = vault:GetWarehouseSize()
    Check(equipRows == nextRows, "整备仓库未随等级同步扩容")

    -- 等级写入存档并可恢复。
    Check(vault:GetSnapshot().warehouseLevel == 2, "仓库等级未写入快照")
    local restored = Inventory.New(0)
    Check(restored:Restore(vault:GetSnapshot()) and restored:GetWarehouseLevel() == 2, "仓库等级存档恢复失败")

    -- 余额不足拒绝扩容。
    local poor = Inventory.New(0)
    Check(not poor:UpgradeWarehouse() and poor:GetWarehouseLevel() == 1, "余额不足仍可扩容")

    -- 逐级升到满级后拒绝继续，费用返回 nil。
    for _ = vault:GetWarehouseLevel() + 1, maxLevel do
        Check(vault:UpgradeWarehouse(), "逐级扩容失败")
    end
    Check(vault:GetWarehouseLevel() == maxLevel, "未升到满级")
    Check(vault:GetWarehouseUpgradeCost() == nil, "满级仍返回扩容费用")
    Check(not vault:UpgradeWarehouse(), "满级仓库不应再次扩容")

    -- 非法等级存档被拒绝。
    local broken = vault:GetSnapshot()
    broken.warehouseLevel = 999
    Check(not Inventory.New(0):Restore(broken), "非法仓库等级未被拒绝")
    broken.warehouseLevel = 0
    Check(not Inventory.New(0):Restore(broken), "零仓库等级未被拒绝")

    print("[经济验证] 仓库扩容扣费、双仓库同步、满级与非法等级拒绝通过")
end)

V.atFrame(70, function()
    -- 旧存档（无 warehouseLevel）按内容自动给足容量，不丢物。
    local legacy = Inventory.New(2000000)
    Check(legacy:Buy("rig_gir", 2) and legacy:Buy("pack_map", 2), "旧存档准备装备失败")
    local legacySnapshot = legacy:GetSnapshot()
    legacySnapshot.warehouseLevel = nil -- 模拟旧版存档没有等级字段
    local migrated = Inventory.New(0)
    Check(migrated:Restore(legacySnapshot), "旧存档迁移失败")
    Check(migrated:GetWarehouseLevel() >= 1, "旧存档迁移后等级非法")
    Check(migrated:GetCount("rig_gir") == 2 and migrated:GetCount("pack_map") == 2, "旧存档迁移丢装备")
    Check(SnapshotEqual(legacySnapshot.counts, migrated:GetSnapshot().counts), "旧存档迁移改变了持有量")

    Inventory.storageEnabled = originalStorage
    print("[经济验证] 旧存档无等级字段迁移不丢物通过")
    V.finish()
end)
