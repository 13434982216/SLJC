-- 临时预览：检查交易行房卡卡片与详情，验证后删除。
local UI = require("urhox-libs/UI")
local Inventory = require("TradeInventory")
local TradeUI = require("TradeUI")

function Start()
    UI.Init({ theme = "default-dark", scale = UI.Scale.DEFAULT })
    Inventory:Load()
    local panel = TradeUI.Build(function() end, function() end, function() end)
    UI.SetRoot(UI.Panel {
        width = "100%", height = "100%",
        children = { panel },
    })
    TradeUI.Show("buy")
    TradeUI.SelectCategory("item")
    TradeUI.SelectItem("reactor_room_card")
    TradeUI.UpdateLayout(true)
    print("[预览] 交易行房卡已显示")
end
