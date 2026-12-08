-- 临时预览脚本：仅用于截图验证反应堆总控制中心，验证完删除。
local UI = require("urhox-libs/UI")
local RoomView = require("RoomView")

function Start()
    UI.Init({ theme = "default-dark", scale = UI.Scale.DEFAULT })
    local panel = RoomView.Build(function() end, {})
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
    })
    RoomView.Show()
    print("[预览] 总控中心已请求显示")
end

function HandleUpdate(eventType, eventData)
    local dt = eventData["TimeStep"]:GetFloat()
    RoomView.Update(dt)
end

SubscribeToEvent("Update", "HandleUpdate")
