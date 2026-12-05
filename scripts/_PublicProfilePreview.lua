-- 临时预览：其他玩家的公开主页。用完即删。
local UI = require("urhox-libs/UI")
local ProfileUI = require("ProfileUI")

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

local PUBLIC = {
    stats = { runs = 42, success = 31, fail = 9, drop = 2, totalEarned = 128600000,
        totalCash = 52000000, totalLoot = 76600000, bestRun = 12500000,
        bestBalance = 98000000, opened = 188 },
    records = {
        { t = 1796450000, map = "碧流能源站", mode = "机密", result = "success", total = 5120000,
            lost = 0, opened = 6, elapsed = 268 },
        { t = 1796440000, map = "鹰嘴坝区", mode = "普通", result = "drop", total = 640000,
            lost = 380000, opened = 4, elapsed = 188 },
        { t = 1796430000, map = "苍穹发射场", mode = "普通", result = "fail", total = 0,
            lost = 1240000, opened = 2, elapsed = 240 },
        { t = 1796420000, map = "鹰嘴坝区", mode = "机密", result = "success", total = 3260000,
            lost = 0, opened = 5, elapsed = 214 },
    },
    vaultValue = 36000000,
    warehouseValue = 21400000,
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
    local uiRoot = UI.Panel { width = "100%", height = "100%" }
    uiRoot:AddChild(ProfileUI.Build(function() end, function() end))
    UI.SetRoot(uiRoot)
    ProfileUI.Show({ userId = 880002, nickname = "金库大亨", balance = 98000000, rank = 2,
        avatar = "vault_raccoon", profile = PUBLIC, isMe = false })
    SubscribeToEvent("Update", "HandleUpdate")
end

function HandleUpdate(_, event)
    local dt = event and event["TimeStep"] and event["TimeStep"]:GetFloat() or 0.016
    ProfileUI.Update()
    UI.Update(dt)
end
