-- 临时校验：白大褂单格掉落池、经理室加成与房卡价格。验证后删除。
local Session = require("ActionSession")
local Inventory = require("TradeInventory")
local Catalog = require("LootCatalog")
local card = assert(Inventory:GetItem("room_card"))
V.assert(card.price == 4750000, "房卡价格不是 475 万")
V.assert(Session.Begin("鹰嘴坝区", "普通", 777), "开始行动失败")
local coatInfo = Session.GetContainerInfo(41)
V.assert(coatInfo ~= nil and coatInfo.lootKind == "single_slot", "白大褂没有单格掉落池")
V.assert(not Session.RequiresComputerDecode(41), "白大褂误走电脑解密")
V.assert(Session.CanSearch(41), "白大褂无法搜刮")
local coat = Session.GetLoot(41)
V.assert(coat ~= nil and #coat.entries > 0, "白大褂没有生成物资")
local function FindItem(id)
    for _, list in ipairs({ Catalog.Items, Catalog.SupplyItems }) do
        for _, item in ipairs(list) do if item.id == id then return item end end
    end
    return nil
end
for _, entry in ipairs(coat.entries) do
    local item = FindItem(entry.id)
    V.assert(item and item.gridWidth == 1 and item.gridHeight == 1, "白大褂掉出了非 1 格物资：" .. entry.id)
end
local safe = Session.GetLoot(37)
V.assert(safe ~= nil and #safe.entries >= 5, "经理室保险箱没有获得加成抽数")
local weapon = Session.GetLoot(40)
V.assert(weapon ~= nil and #weapon.entries > 0, "经理室武器箱没有生成物资")
