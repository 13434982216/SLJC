-- 仅验收用：固定图标动效相位，多次离屏截图检验呼吸、扩散与旋转轨迹。
local UI = require("urhox-libs/UI")
local Inventory = require("TradeInventory")
local Deployment = require("DeploymentUI")
local Map = require("ActionMapUI")
---@type {atFrame: fun(frame: integer, callback: function), finish: fun()}
local V = _G["V"]
local originalUpdate = Map.Update
local saved, storage = Inventory:GetSnapshot(), Inventory.storageEnabled
local phase = 0.0

V.atFrame(10, function()
    Inventory.storageEnabled = false
    local fixture = Inventory.New(286500):GetSnapshot()
    fixture.counts.rig_gir, fixture.counts.pack_ga = 1, 1
    fixture.equipped.rig, fixture.equipped.backpack = "rig_gir", "pack_ga"
    assert(Inventory:Restore(fixture)); Deployment.UseInventoryBalance(); Deployment.StartAction()
    originalUpdate(phase)
    Map.Update = function() end
    UI.Layout()
end)

V.atFrame(130, function() originalUpdate(0.5); UI.Layout() end)
V.atFrame(160, function() originalUpdate(0.5); UI.Layout() end)

V.atFrame(200, function()
    Map.Update = originalUpdate
    assert(Inventory:Restore(saved)); Inventory.storageEnabled = storage
    V.finish()
end)
