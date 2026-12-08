-- 临时预览：检查服务器机柜与折出屏幕，验证后删除。
local UI = require("urhox-libs/UI")
local RoomView = require("RoomView")

function Start()
    UI.Init({ theme = "default-dark", scale = UI.Scale.DEFAULT })
    local panel = RoomView.Build(function() end, {
        isLootOpened = function(chest) return chest == 47 end,
    })
    UI.SetRoot(UI.Panel {
        width = "100%", height = "100%",
        children = { panel },
    })
    RoomView.Configure({
        key = "reactor",
        title = "碧流能源站 · 反应堆总控制中心",
        label = "总控中心",
        safeChests = { 42, 43 },
        computerChest = 44,
        weaponChest = 45,
        coatChest = 46,
        serverChest = 47,
    })
    RoomView.Show()
    print("[预览] 总控中心服务器已请求显示")
end

function HandleUpdate(eventType, eventData)
    RoomView.Update(eventData["TimeStep"]:GetFloat())
end

SubscribeToEvent("Update", "HandleUpdate")
