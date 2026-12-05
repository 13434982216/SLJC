-- 临时预览：藏宝阁布局截图，用完即删。
local UI = require("urhox-libs/UI")
local Inventory = require("TradeInventory")
local TreasureVaultUI = require("TreasureVaultUI")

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
    Inventory:Restore(Inventory.New(20000000):GetSnapshot())
    Inventory.vault:Activate()
    local granted = 0
    for _, item in ipairs(Inventory.Items) do
        if item.category == "material" and granted < 26 then
            local snapshot = Inventory:GetSnapshot()
            snapshot.counts[item.id] = (snapshot.counts[item.id] or 0) + 3
            Inventory:Commit(snapshot, "预览注入")
            granted = granted + 1
        end
    end
    local uiRoot = UI.Panel { width = "100%", height = "100%" }
    _G.__vaultRoot = uiRoot
    uiRoot:AddChild(TreasureVaultUI.Build(function() end))
    UI.SetRoot(uiRoot)
    TreasureVaultUI.Show()
    local w, h = UI.GetViewportSize()
    print(string.format("[VaultPreview] viewport %.0f x %.0f scale %.3f", w, h, UI.GetScale()))
    SubscribeToEvent("Update", "HandleUpdate")
end

function HandleUpdate()
    UI.Update(0.016)
    if not _G.__vaultLogged and _G.__vaultRoot then
        _G.__vaultLogged = true
        local function Rect(id)
            local wgt = _G.__vaultRoot:FindById(id)
            local r = wgt and wgt:GetAbsoluteLayoutForHitTest()
            if r then return string.format("%s=%.0f,%.0f %.0fx%.0f", id, r.x, r.y, r.w, r.h) end
            return id .. "=nil"
        end
        local w, h = UI.GetViewportSize()
        print("[VaultPreview] " .. Rect("vaultColumn") .. " | " .. Rect("vaultWarehouseColumn")
            .. " | " .. Rect("vaultDetailColumn") .. " | " .. Rect("vaultGrid")
            .. " | " .. Rect("vaultGridScroll") .. " | " .. Rect("vaultWarehouseGrid")
            .. string.format(" viewport=%.0fx%.0f", w, h))
    end
end
