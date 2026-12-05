-- 临时预览：财富榜卡片一行 4 个。用完即删。
local UI = require("urhox-libs/UI")
local LeaderboardUI = require("LeaderboardUI")
local LeaderboardService = require("LeaderboardService")
local Avatars = require("AvatarCatalog")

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

local NAMES = { "跑刀阿鼠", "哈吉峰本峰", "金库大亨", "拾荒小队", "夜巡猫头鹰", "铁头老獾",
    "保险箱总管", "补丁狐狸", "摸金校尉", "撤离之王", "信用点猎人", "跑刀一哥",
    "搬砖侠", "金条收藏家", "空投猎手", "黑市常客" }

function Start()
    UI.Init({
        theme = theme,
        fonts = { { family = "sans", weights = {
            normal = "Fonts/MiSans-Regular.ttf",
            bold = "Fonts/MiSans-Bold.ttf",
        } } },
        scale = UI.Scale.DEFAULT,
    })
    LeaderboardService.IsAvailable = function() return true end
    LeaderboardService.Fetch = function(onSuccess)
        local entries = {}
        for i = 1, 16 do
            local avatar = Avatars.List[(i - 1) % #Avatars.List + 1]
            entries[i] = { userId = 880000 + i, nickname = NAMES[i], balance = 98000000 - i * 4800000,
                avatar = avatar.id, isMe = i == 3 }
        end
        onSuccess({ entries = entries, myRank = 3, myBalance = 83600000, total = 168 })
    end
    local uiRoot = UI.Panel { width = "100%", height = "100%" }
    uiRoot:AddChild(LeaderboardUI.Build(function() end))
    UI.SetRoot(uiRoot)
    LeaderboardUI.Show()
    SubscribeToEvent("Update", "HandleUpdate")
end

function HandleUpdate(_, event)
    local dt = event and event["TimeStep"] and event["TimeStep"]:GetFloat() or 0.016
    LeaderboardUI.Update()
    UI.Update(dt)
end
