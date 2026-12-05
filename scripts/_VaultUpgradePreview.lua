-- 临时预览：藏宝阁升级模块与广告升级流程，用完即删。
local UI = require("urhox-libs/UI")
local Inventory = require("TradeInventory")
local TreasureVaultUI = require("TreasureVaultUI")
local Ad = require("SafeCaseAd")

local COLORS = {
    background = { 8, 13, 16, 255 }, surface = { 17, 29, 32, 255 },
    primary = { 72, 225, 172, 255 }, secondary = { 31, 51, 54, 255 },
    white = { 232, 239, 235, 255 }, muted = { 136, 158, 156, 255 },
    border = { 48, 68, 70, 255 },
}
local theme = {
    colors = {
        background = COLORS.background, surface = COLORS.surface,
        primary = COLORS.primary, secondary = COLORS.secondary,
        text = COLORS.white, textSecondary = COLORS.muted,
        border = COLORS.border, success = COLORS.primary,
        error = { 255, 104, 100, 255 },
    },
    componentDefaults = { borderRadius = 0, fontWeight = "bold" },
    components = {
        Panel = { borderRadius = 0, borderWidth = 0 },
        Label = { fontWeight = "bold" },
        Button = { borderRadius = 0, fontWeight = "bold", boxShadow = false },
        ProgressBar = { borderRadius = 0, height = 5 },
    },
}

local function Click(id)
    local widget = _G.__vaultRoot and _G.__vaultRoot:FindById(id)
    if widget and widget.props and widget.props.onClick then
        widget.props.onClick(widget, nil)
        return true
    end
    print("[UpgradePreview] 未找到按钮：" .. id)
    return false
end

function Start()
    UI.Init({
        theme = theme,
        fonts = { { family = "sans", weights = {
            normal = "Fonts/MiSans-Regular.ttf",
            bold = "Fonts/MiSans-Bold.ttf",
        } } },
        scale = UI.Scale.DEFAULT,
    })
    Inventory.storageEnabled = false
    Inventory:Restore(Inventory.New(300000000):GetSnapshot())
    local vault = Inventory.vault
    vault:Activate()
    local granted = 0
    for _, item in ipairs(Inventory.Items) do
        if item.category == "material" and granted < 9 then
            local snapshot = Inventory:GetSnapshot()
            snapshot.counts[item.id] = 3
            Inventory:Commit(snapshot, "预览注入")
            if vault:Deposit(item.id) then granted = granted + 1 end
        end
    end
    Ad.SetSdk({ ShowRewardVideoAd = function(_, callback)
        callback({ success = true })
        return true
    end })
    local uiRoot = UI.Panel { width = "100%", height = "100%" }
    _G.__vaultRoot = uiRoot
    uiRoot:AddChild(TreasureVaultUI.Build(function() end))
    UI.SetRoot(uiRoot)
    TreasureVaultUI.Show()
    print(string.format("[UpgradePreview] 起始 Lv.%d · %d 行 · 余额 %d",
        vault:GetLevel(), vault:GetRows(), Inventory:GetBalance()))
    SubscribeToEvent("Update", "HandleUpdate")
end

local frame_ = 0

function HandleUpdate(_, event)
    local dt = event and event["TimeStep"] and event["TimeStep"]:GetFloat() or 0.016
    TreasureVaultUI.Update(dt)
    UI.Update(dt)
    frame_ = frame_ + 1
    if frame_ == 40 then
        print("[UpgradePreview] 点击广告升级：" .. tostring(Click("vaultUpgradeAd")))
    elseif frame_ == 60 then
        local vault = Inventory.vault
        print(string.format("[UpgradePreview] 广告后 Lv.%d · %d 行 · 余额 %d",
            vault:GetLevel(), vault:GetRows(), Inventory:GetBalance()))
        print("[UpgradePreview] 点击付费升级：" .. tostring(Click("vaultUpgrade")))
    elseif frame_ == 80 then
        local vault = Inventory.vault
        print(string.format("[UpgradePreview] 付费后 Lv.%d · %d 行 · 余额 %d",
            vault:GetLevel(), vault:GetRows(), Inventory:GetBalance()))
        local grid = _G.__vaultRoot:FindById("vaultGrid")
        local r = grid and grid:GetAbsoluteLayoutForHitTest()
        print(string.format("[UpgradePreview] 网格 %.0fx%.0f", r and r.w or -1, r and r.h or -1))
    end
end
