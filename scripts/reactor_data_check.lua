-- 临时数据自检：验证碧流能源站总控中心容器与房卡配置，验证后删除。
local ActionSession = require("ActionSession")
local Inventory = require("TradeInventory")

function Start()
    local ok = ActionSession.Begin("nuclear", "普通", 12345)
    print("[CHECK] begin=" .. tostring(ok))
    local room = ActionSession.GetRoomInfo()
    print("[CHECK] room=" .. tostring(room and room.title) .. " card=" .. tostring(room and room.cardId))
    for _, id in ipairs({ 42, 43, 44, 45, 46 }) do
        local info = ActionSession.GetContainerInfo(id)
        local container = ActionSession.GetLoot(id)
        print(string.format("[CHECK] chest=%d name=%s point=%s locked=%s loot=%s entries=%s",
            id, info and info.name or "nil", info and info.pointId or "-",
            tostring(info and info.locked), tostring(info and info.lootKind),
            tostring(container and #container.entries)))
    end
    local card = Inventory:GetItem("reactor_room_card")
    print("[CHECK] card=" .. tostring(card and card.name) .. " uses=" .. tostring(card and card.cardMaxUses)
        .. " image=" .. tostring(card and card.image))
end
