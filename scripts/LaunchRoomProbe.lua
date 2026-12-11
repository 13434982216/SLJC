-- 临时探针：直接进入发射指挥舱 3D 场景并截图，验收后删除。
local V = _G["V"]
local Session = require("ActionSession")
local RoomView = require("RoomView")
local Deployment = require("DeploymentUI")

V.atFrame(420, function()
    assert(Session.Begin("苍穹发射场", "机密", 73129))
    local room = assert(Session.GetRoomInfo())
    assert(room.layout == "launch", "指挥舱布局未接通")
    RoomView.Configure({
        key = room.layout,
        title = room.title,
        label = room.label,
        safeChests = { room.chest, room.safe2 },
        computerChest = room.computer,
        weaponChest = room.weaponCase,
        coatChest = room.coat,
        serverChest = room.server,
    })
    Deployment.Hide()
    RoomView.Show()
    print("[ROOMPROBE] 进入指挥舱，容器：" .. tostring(room.chest) .. "/" .. tostring(room.safe2)
        .. "/" .. tostring(room.computer) .. "/" .. tostring(room.weaponCase)
        .. "/" .. tostring(room.coat) .. "/" .. tostring(room.server))
end)

V.atFrame(520, function()
    print("[ROOMPROBE] 房间可见：" .. tostring(RoomView.IsVisible()))
end)
