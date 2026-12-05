-- 临时预览：财富榜卡片/列表、玩家主页、头像选择器。用完即删。
local UI = require("urhox-libs/UI")
local Inventory = require("TradeInventory")
local LeaderboardUI = require("LeaderboardUI")
local ProfileUI = require("ProfileUI")
local ProfileService = require("ProfileService")
local NicknameService = require("NicknameService")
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
    "保险箱总管", "补丁狐狸", "摸金校尉", "撤离之王", "信用点猎人", "跑刀一哥" }

local function MockResult()
    local entries = {}
    for i = 1, 12 do
        local avatar = Avatars.List[(i - 1) % #Avatars.List + 1]
        entries[i] = { userId = 880000 + i, nickname = NAMES[i], balance = 98000000 - i * 6100000,
            avatar = avatar.id, isMe = i == 3 }
    end
    return { entries = entries, myRank = 3, myBalance = 79700000, total = 137 }
end

local function ReadMode()
    if not fileSystem:FileExists("preview_mode.txt") then return "cards" end
    local file = File("preview_mode.txt", FILE_READ)
    if not file or not file:IsOpen() then
        if file then file:Dispose() end
        return "cards"
    end
    local text = file:ReadString()
    file:Dispose()
    return (text or "cards"):gsub("%s+", "")
end

local mode_ = "cards"
local frame_ = 0
local selfEntry_ = nil

local function Click(id)
    local widget = _G.__previewRoot and _G.__previewRoot:FindById(id)
    if widget and widget.props and widget.props.onClick then
        widget.props.onClick(widget, nil)
        return true
    end
    print("[ProfilePreview] 未找到按钮：" .. id)
    return false
end

function Start()
    mode_ = ReadMode()
    UI.Init({
        theme = theme,
        fonts = { { family = "sans", weights = {
            normal = "Fonts/MiSans-Regular.ttf",
            bold = "Fonts/MiSans-Bold.ttf",
        } } },
        scale = UI.Scale.DEFAULT,
    })
    Inventory.storageEnabled = false
    Inventory:Restore(Inventory.New(96000000):GetSnapshot())
    Inventory.vault:Activate()
    -- 只覆盖显示用昵称，不写玩家的昵称存档。
    NicknameService.Get = function() return "跑刀阿鼠" end
    ProfileService.Start()
    local granted = 0
    for _, item in ipairs(Inventory.Items) do
        if item.category == "material" and granted < 6 then
            local snapshot = Inventory:GetSnapshot()
            snapshot.counts[item.id] = 2
            Inventory:Commit(snapshot, "预览注入")
            Inventory.vault:Deposit(item.id)
            granted = granted + 1
        end
    end
    ProfileService.SetAvatar("gold_mole")
    ProfileService.RecordRun({ map = "鹰嘴坝区", mode = "机密", total = 3260000, cash = 1200000,
        materialValue = 2060000, opened = 5, elapsed = 214 })
    ProfileService.RecordRun({ map = "碧流能源站", mode = "普通", total = 890000, cash = 200000,
        materialValue = 690000, opened = 3, elapsed = 156 })
    ProfileService.RecordRun({ map = "苍穹发射场", mode = "普通", failed = true, reason = "行动超时",
        total = 0, lostValue = 1240000, opened = 2, elapsed = 240 })
    ProfileService.RecordRun({ map = "鹰嘴坝区", mode = "普通", dropped = true, total = 640000,
        cash = 0, materialValue = 640000, lostValue = 380000, opened = 4, elapsed = 188 })
    ProfileService.RecordRun({ map = "碧流能源站", mode = "机密", total = 5120000, cash = 2000000,
        materialValue = 3120000, opened = 6, elapsed = 268 })
    -- 榜单用本地假数据，避免离线环境空列表。
    LeaderboardService.IsAvailable = function() return true end
    LeaderboardService.Fetch = function(onSuccess)
        onSuccess(MockResult())
    end
    selfEntry_ = { isMe = true, rank = 3, nickname = "跑刀阿鼠", balance = Inventory:GetBalance(),
        avatar = ProfileService.GetAvatar() }
    local uiRoot = UI.Panel { width = "100%", height = "100%" }
    _G.__previewRoot = uiRoot
    uiRoot:AddChild(LeaderboardUI.Build(function() end))
    uiRoot:AddChild(ProfileUI.Build(function() end, function() end))
    UI.SetRoot(uiRoot)
    LeaderboardUI.Show()
    print("[ProfilePreview] 模式：" .. mode_)
    SubscribeToEvent("Update", "HandleUpdate")
end

function HandleUpdate(_, event)
    local dt = event and event["TimeStep"] and event["TimeStep"]:GetFloat() or 0.016
    LeaderboardUI.Update()
    ProfileUI.Update()
    UI.Update(dt)
    frame_ = frame_ + 1
    if frame_ == 30 then
        if mode_ == "list" then
            local toggle = _G.__previewRoot:FindById("leaderboardViewToggle")
            if toggle then toggle:Toggle() end
        elseif mode_ == "self" then
            ProfileUI.Show(selfEntry_)
        elseif mode_ == "other" then
            local result = MockResult()
            local entry = result.entries[1]
            ProfileUI.Show({ userId = entry.userId, nickname = entry.nickname, balance = entry.balance,
                avatar = entry.avatar, isMe = false, rank = 1 })
        elseif mode_ == "picker" then
            ProfileUI.Show(selfEntry_)
            Click("profileChangeAvatar")
        end
    end
end
