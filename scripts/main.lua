-- 横屏保险箱交互，基于 scaffold-2d 的 UI 生命周期与事件结构。
-- 原有保险箱保留落地大箱和滚轮解码；仅指定联锁行动点位使用柜墙信号同步终端。
local UI = require("urhox-libs/UI")
local LockGame = require("LockGame")
local DamSafeUI = require("DamSafeUI")
local DeploymentUI = require("DeploymentUI")
local TradeUI = require("TradeUI")
local CodexUI = require("CodexUI")
local LoadoutUI = require("LoadoutUI")
local Inventory = require("TradeInventory")
local ActionMapUI = require("ActionMapUI")
local ActionSession = require("ActionSession")
local ExtractionUI = require("ExtractionUI")
local LootUI = require("LootUI")
local ComputerUI = require("ComputerUI")
local ResourcePreloader = require("ResourcePreloader")
local DeploymentConfig = require("DeploymentConfig")
local SafeCaseUI = require("SafeCaseUI")
local SafeCaseService = require("SafeCaseService")
local SafeCaseConfig = require("SafeCaseConfig")
local LeaderboardUI = require("LeaderboardUI")
local LeaderboardService = require("LeaderboardService")
local ProfileUI = require("ProfileUI")
local ProfileService = require("ProfileService")
local WishPoolUI = require("WishPoolUI")
local TreasureVaultUI = require("TreasureVaultUI")
local NicknameService = require("NicknameService")
local NicknameUI = require("NicknameUI")
local GameAudio = require("GameAudio")
local AchievementService = require("AchievementService")
local RoomView = require("RoomView")

local CONFIG = {
    Title = "箱中物",
    ChestImage = "image/edited_透明背景保险箱无白边_交付版.png",
    ImageSize = { 1366, 1024 },
    ImageBounds = { 452, 186, 903, 857 },
}
local COLORS = {
    green = { 47, 239, 160, 255 },
    white = { 224, 237, 235, 255 },
    muted = { 119, 146, 146, 255 },
    border = { 84, 110, 114, 255 },
    red = { 255, 104, 100, 255 },
}

---@type Panel?
local uiRoot_ = nil
---@type Panel?
local overlay_ = nil
---@type Panel?
local decoder_ = nil
---@type Panel?
local board_ = nil
---@type Panel?
local centerBand_ = nil
---@type Panel?
local result_ = nil
---@type Button?
local selectButton_ = nil
---@type Label?
local feedback_ = nil
---@type Label?
local status_ = nil
---@type Label?
local timeLabel_ = nil
---@type Label?
local hintLabel_ = nil
---@type ProgressBar?
local progress_ = nil
---@type SafeAreaView?
local chestViewport_ = nil
---@type Panel[]
local columnPanels_ = {}
---@type Panel[]
local selectionBoxes_ = {}
---@type Label[][]
local glyphLabels_ = {}
---@type Label[]
local digitLabels_ = {}
---@type LockSession?
local session_ = nil
---@type table<number, LockSession>
local sessions_ = {}
local containerIndex_ = 1
local overlayOpen_ = false
-- 破解/搜刮由 3D 经理室发起：结束后回到经理室，而不是平面箱体页。
local roomFlow_ = false
local viewportWidth_ = 0
local viewportHeight_ = 0
local chestPointerStarts_ = {}
local flashTime_ = 0
local lastStage_ = ""
---@type Panel?
local chestImage_ = nil
local chestPulse_ = 0
local safeCaseOrigin_ = "deployment"
-- 藏宝阁返回目标：从交易行进入时回到交易仓库页，其余回到部署页。
local vaultOrigin_ = "deployment"
---@type SafeAreaView?
local raidHud_ = nil
---@type Label?
local raidTimeLabel_ = nil
local raidHudVisible_ = false
local raidSecondsShown_ = -1

function OpenDailySafeCases(origin)
    safeCaseOrigin_ = origin or "deployment"
    DeploymentUI.Hide()
    LoadoutUI.Hide()
    SafeCaseUI.Show()
end

-- 限时广告奖励（红级背包本体与皮肤）每秒检查一次：到点自动卸下、移出背包并回库，
-- 无论玩家当前在哪个界面都能准时失效，不在交易页时才用 Toast 告知。
local adRewardTick_ = 0
local function UpdateAdRewards(dt)
    adRewardTick_ = adRewardTick_ + dt
    if adRewardTick_ < 1 then return end
    adRewardTick_ = 0
    local ok, message = Inventory:EnsureAdRewards()
    if ok and message then UI.Toast.Show(message, { duration = 4, variant = "info" }) end
end

local function UpdateSafeHighlight(dt)
    if not chestImage_ then return end
    local enabled = ActionSession.IsActive() and chestViewport_ and chestViewport_:IsVisible()
        and not overlayOpen_ and not LootUI.IsVisible() and not ActionMapUI.IsVisible()
        and not DamSafeUI.IsVisible() and not ComputerUI.IsVisible() and not DeploymentUI.IsVisible()
        and not TradeUI.IsVisible() and not LoadoutUI.IsVisible() and ActionSession.HasLootRemaining(containerIndex_)
    if enabled then
        chestPulse_ = (chestPulse_ + dt) % 1.2
        chestImage_:SetOpacity(0.62 + 0.38 * (0.5 + 0.5 * math.cos(chestPulse_ * math.pi / 0.6)))
    else
        chestPulse_ = 0
        chestImage_:SetOpacity(1)
    end
end

local function MakeLabel(text, size, color, props)
    local options = props or {}
    options.text = text
    options.fontSize = size
    options.fontColor = color or COLORS.white
    options.fontWeight = "bold"
    return UI.Label(options)
end

local function MakeButton(text, onClick, props)
    local options = props or {}
    options.text = text
    options.onClick = function(widget, event)
        if event and not event:IsPrimaryAction() then return end
        onClick(widget, event)
    end
    options.variant = "secondary"
    options.fontSize = options.fontSize or 11
    options.height = options.height or 42
    options.borderRadius = options.borderRadius or 0
    options.borderWidth = options.borderWidth or 1
    options.borderColor = options.borderColor or COLORS.border
    options.backgroundColor = options.backgroundColor or { 22, 35, 38, 255 }
    options.hoverBackgroundColor = options.hoverBackgroundColor or { 37, 61, 62, 255 }
    options.pressedBackgroundColor = options.pressedBackgroundColor or { 15, 28, 30, 255 }
    options.textColor = options.textColor or COLORS.white
    options.boxShadow = false
    return UI.Button(options)
end

-- 图片有透明留白：按 contain 后的实际箱体边界命中，不把留白当保险箱。
local function IsChestHit(widget, event)
    if not event then return true end
    local layout = widget:GetAbsoluteLayout()
    local imageSize = CONFIG.ImageSize
    local bounds = CONFIG.ImageBounds
    local fit = math.min(layout.w / imageSize[1], layout.h / imageSize[2])
    local originX = layout.x + (layout.w - imageSize[1] * fit) / 2
    local originY = layout.y + (layout.h - imageSize[2] * fit) / 2
    local imageX, imageY = (event.x - originX) / fit, (event.y - originY) / fit
    if imageX < bounds[1] or imageX > bounds[3] or imageY < bounds[2] or imageY > bounds[4] then return false end
    return true
end

-- 页面切换时清掉旧按压，避免返回保险箱后松手误开破解面板。
local function ResetChestPointers()
    chestPointerStarts_ = {}
end

function Start()
    graphics.windowTitle = CONFIG.Title
    input.mouseMode = MM_ABSOLUTE
    input.mouseVisible = true
    -- BrawlForge 的直角 HUD、状态色与集中主题，改为参考图的低饱和灰绿。
    local tacticalTheme = UI.Theme.ExtendTheme(UI.Theme.defaultTheme, {
        colors = {
            background = { 8, 9, 10, 255 },
            surface = { 19, 32, 37, 255 },
            primary = COLORS.green,
            secondary = { 31, 51, 54, 255 },
            text = COLORS.white,
            textSecondary = COLORS.muted,
            border = COLORS.border,
            success = COLORS.green,
            error = COLORS.red,
        },
        componentDefaults = { borderRadius = 0, fontWeight = "bold" },
        components = {
            Panel = { borderRadius = 0, borderWidth = 0 },
            Label = { fontWeight = "bold" },
            Button = { borderRadius = 0, fontWeight = "bold", boxShadow = false },
            ProgressBar = { borderRadius = 0, height = 5 },
        },
    })
    UI.Init({
        theme = tacticalTheme,
        fonts = { { family = "sans", weights = {
            normal = "Fonts/MiSans-Regular.ttf",
            bold = "Fonts/MiSans-Bold.ttf",
        } } },
        scale = UI.Scale.DEFAULT,
    })
    Inventory:Load()
    -- 旧存档里已持有的限时红背包没有到期记录，在这里统一开始计时，不追溯历史。
    Inventory:EnsureAdRewards()
    GameAudio.Start()
    SafeCaseService.Start()
    LeaderboardService.Start()
    ProfileService.Start()
    NicknameService.Start()
    AchievementService.Start()
    ResourcePreloader.Start(CONFIG.Title, {
        DeploymentConfig.Maps, { CONFIG.ChestImage }, DamSafeUI.Images, ActionMapUI.Images, ActionMapUI.Outlines, LoadoutUI.Images, Inventory.Items, SafeCaseConfig.Images, LeaderboardUI.Images, ProfileUI.Images, WishPoolUI.Images,
    }, function() CreateUI() end)
    SubscribeToEvent("Update", "HandleUpdate")
    SubscribeToEvent("KeyDown", "HandleKeyDown")
    print("[保险箱] 界面启动：原保险箱滚轮破解，坝顶联锁行动柜墙同步解锁；F 交互、空格开锁、Esc 退出")
end

-- 行动倒计时 HUD：独立于地图/搜刮/破解界面，整局持续显示，结算时隐藏。
local function CreateRaidHud()
    raidTimeLabel_ = UI.Label { id = "raidTimeValue", text = "04:00", fontSize = 19,
        fontColor = COLORS.green, fontWeight = "bold", pointerEvents = "none" }
    return UI.SafeAreaView {
        id = "raidHud", position = "absolute", top = 0, left = 0, right = 0, bottom = 0,
        -- 倒计时是纯展示元素，不吃安全区/原生胶囊内边距，固定贴屏幕最顶端居中。
        edges = "none", nativeMenuInset = false,
        pointerEvents = "box-none", visible = false, zIndex = 140,
        children = {
            UI.Panel { width = "100%", paddingTop = 6, alignItems = "center",
                pointerEvents = "box-none", children = {
                    UI.Panel { id = "raidTimePanel", flexDirection = "row", alignItems = "center", gap = 8,
                        paddingHorizontal = 14, paddingVertical = 6, borderWidth = 1,
                        borderColor = { 62, 92, 87, 255 }, backgroundColor = { 10, 22, 25, 225 },
                        pointerEvents = "none", children = {
                            UI.Label { text = "撤离剩余", fontSize = 10, fontColor = COLORS.muted,
                                pointerEvents = "none" },
                            raidTimeLabel_,
                        } },
                } },
        },
    }
end

local function UpdateRaidHud()
    if not raidHud_ then return end
    -- 行动中的各个画面都保留顶部居中倒计时；部署、交易、整备等菜单页不显示。
    local visible = ActionSession.IsActive() and not ExtractionUI.IsVisible()
        and not DeploymentUI.IsVisible() and not TradeUI.IsVisible() and not LoadoutUI.IsVisible()
        and not SafeCaseUI.IsVisible() and not LeaderboardUI.IsVisible() and not WishPoolUI.IsVisible()
    if visible ~= raidHudVisible_ then
        raidHudVisible_ = visible
        raidHud_:SetVisible(visible)
        if visible then raidSecondsShown_ = -1 end
    end
    if not visible then return end
    local seconds = math.max(0, math.ceil(ActionSession.GetRemainingTime() - 0.0001))
    if seconds == raidSecondsShown_ then return end
    raidSecondsShown_ = seconds
    if raidTimeLabel_ then
        raidTimeLabel_:SetText(string.format("%02d:%02d", math.floor(seconds / 60), seconds % 60))
        raidTimeLabel_:SetFontColor(seconds <= 30 and COLORS.red
            or seconds <= 60 and { 241, 184, 91, 255 } or COLORS.green)
    end
end

function CreateUI()
    local chest = UI.Panel {
        id = "chestSlide1",
        position = "absolute", top = "6%", left = "14%",
        width = "72%", height = "88%",
        backgroundImage = CONFIG.ChestImage, backgroundFit = "contain",
        zIndex = 5,
        onPointerDown = function(event)
            chestPointerStarts_[event.pointerId] = { x = event.x, y = event.y }
        end,
        onPointerCancel = function(event)
            chestPointerStarts_[event.pointerId] = nil
        end,
        onClick = function(widget, event)
            if event and not event:IsPrimaryAction() then return end
            if event then
                local start = chestPointerStarts_[event.pointerId]
                chestPointerStarts_[event.pointerId] = nil
                if not start or math.abs(event.x - start.x) > 12 or math.abs(event.y - start.y) > 12 then return end
            end
            if not overlayOpen_ and IsChestHit(widget, event) then OpenSafe() end
        end,
    }
    chestImage_ = chest
    hintLabel_ = MakeLabel("闪烁保险箱可开启  ·  点击 / F 交互", 10, COLORS.muted, {
        position = "absolute", bottom = 18, left = 0, width = "100%", textAlign = "center",
    })
    chestViewport_ = UI.SafeAreaView {
        id = "chestViewport", width = "100%", height = "100%",
        pointerEvents = "box-none", overflow = "hidden", visible = false,
        children = { chest, hintLabel_ },
    }
    overlay_ = CreateDecoderOverlay()
    uiRoot_ = UI.Panel {
        width = "100%", height = "100%", backgroundColor = { 8, 9, 10, 255 },
        pointerEvents = "box-none",
        children = { chestViewport_, overlay_ },
    }
    chestViewport_:AddChild(MakeButton("‹ 返回地图", function() ReturnToActionMap() end, {
        id = "backToActionMap", position = "absolute", top = 18, left = 18, width = 128, zIndex = 20,
    }))
    chestViewport_:AddChild(MakeButton("行动部署", function()
        CloseSafe()
        ResetChestPointers()
        chestViewport_:Hide()
        ActionMapUI.Hide()
        DeploymentUI.Show()
    end, { id = "backToDeployment", position = "absolute", top = 18, right = 18, width = 128, zIndex = 20 }))
    local inventoryButton = LootUI.InventoryButton("chestInventoryButton", function() OpenInventory() end)
    inventoryButton:SetStyle({ position = "absolute", top = 72, right = 18, zIndex = 20 })
    chestViewport_:AddChild(inventoryButton)
    uiRoot_:AddChild(ActionMapUI.Build(function(index)
        local info = ActionSession.GetContainerInfo(index)
        if not info then return end
        if info.locked then ShowSafePreview(index)
        elseif ActionSession.RequiresComputerDecode(index) then
            session_ = nil
            ActionMapUI.CancelPointers()
            ComputerUI.Show(index)
        elseif ActionMapUI.IsVisible() and not LootUI.IsVisible() then
            session_ = nil
            if LootUI.Show(index) then ActionMapUI.Hide() end
        end
    end, function() ExtractAction() end, function() OpenInventory() end, function()
        DropPackExtractAction()
    end, function()
        local room = ActionSession.GetRoomInfo()
        if not room or not ActionSession.IsActive() or ActionSession.HasEnded() then return end
        local cardId = room.cardId or "room_card"
        local card = Inventory:GetItem(cardId)
        local cardName = card and card.name or "房卡"
        local cardImage = (card and card.image) or "image/room_card.png"
        local uses = Inventory:GetRaidCardUses(cardId) or 0
        local function EnterRoom()
            RoomView.Configure({
                key = room.layout or "office",
                title = room.title,
                label = room.label or "经理室",
                safeChests = { room.chest, room.safe2 or (room.chest + 1) },
                computerChest = room.computer or (room.chest + 2),
                weaponChest = room.weaponCase or (room.chest + 3),
                coatChest = room.coat or (room.chest + 4),
                serverChest = room.server,
            })
            ActionMapUI.Hide()
            RoomView.Show()
        end
        -- 本局已刷开过这扇门：直接回到房间，不再重复消耗房卡。
        if ActionSession.IsRoomUnlocked() then
            EnterRoom()
            return
        end
        if uses < 1 then
            UI.Toast.Show("「" .. (room.label or "房间") .. "」门禁需要「" .. cardName
                .. "」· 卡包内没有可用房卡，请在行动整备装入", { duration = 4, variant = "error" })
            return
        end
        RoomView.Configure({
            key = room.layout or "office",
            title = room.title,
            label = room.label or "经理室",
            safeChests = { room.chest, room.safe2 or (room.chest + 1) },
            computerChest = room.computer or (room.chest + 2),
            weaponChest = room.weaponCase or (room.chest + 3),
            coatChest = room.coat or (room.chest + 4),
            serverChest = room.server,
        })
        ActionMapUI.Hide()
        RoomView.ShowEntry({
            cardImage = cardImage,
            remaining = uses,
            onSwipe = function()
                local ok, _, left = Inventory:UseRoomCard(cardId)
                if ok then ActionSession.MarkRoomUnlocked() end
                return ok, left
            end,
            onCancel = function() ActionMapUI.Show() end,
            onEnter = function() RoomView.Show() end,
        })
    end))
    uiRoot_:AddChild(ComputerUI.Build(function()
        if not FinishRoomFlow() then ActionMapUI.Show() end
    end, function(index)
        return ComputerUI.ShowRewards(index)
    end))
    uiRoot_:AddChild(DamSafeUI.Build(function()
        ReturnToActionMap()
    end, function(index)
        if not ActionSession.IsActive() then return false end
        if not LootUI.Show(index) then return false end
        DamSafeUI.CloseDecoder()
        return true
    end, function() OpenInventory() end))
    uiRoot_:AddChild(LootUI.Build(function()
        if DamSafeUI.IsVisible() then
            DamSafeUI.CloseDecoder()
        elseif overlayOpen_ or roomFlow_ then CloseSafe() else ReturnToActionMap() end
    end))
    uiRoot_:AddChild(ExtractionUI.Build(function()
        DeploymentUI.UseInventoryBalance()
        DeploymentUI.Show()
    end))
    uiRoot_:AddChild(TradeUI.Build(function()
        DeploymentUI.UseInventoryBalance()
        if not LoadoutUI.ResumeAfterTrade() then DeploymentUI.Show() end
    end, function()
        TradeUI.Hide()
        CodexUI.Show()
    end, function()
        TradeUI.Hide()
        vaultOrigin_ = "trade"
        TreasureVaultUI.Show()
    end))
    uiRoot_:AddChild(LoadoutUI.Build(function()
        DeploymentUI.Show()
    end, function()
        -- 回到同一地图/模式再走统一入口，重新校验余额与装备。
        DeploymentUI.UseInventoryBalance()
        DeploymentUI.Show()
        DeploymentUI.StartAction()
    end, function()
        TradeUI.Show("buy")
    end, function() OpenDailySafeCases("loadout") end))
    uiRoot_:AddChild(DeploymentUI.Build(function(map, mode)
        CloseSafe()
        if not ActionSession.IsActive() and not ActionMapUI.SupportsMap(map) then
            DeploymentUI.Show()
            UI.Toast.Show("当前可探索地图为鹰嘴坝区、碧流能源站、苍穹发射场，其他地图暂仅提供部署预览", { duration = 3, variant = "info" })
            print("[行动] 当前地图未实现，保留部署预览，不替换为其他地图底图")
            return
        end
        -- 进入行动时按每个地图的上限从仓库自动补满卡包，行动中只消耗包内房卡。
        local filled, fillMessage = Inventory:AutoFillCardPack()
        if fillMessage then print("[卡包] " .. fillMessage) end
        if not filled then print("[卡包] 自动装入失败，沿用当前卡包内容") end
        if ActionSession.Begin(map, mode) then
            sessions_ = {}
            session_ = nil
            containerIndex_ = 1
        end
        ResetChestPointers()
        chestViewport_:Hide()
        ActionMapUI.Show()
        print("[行动] 已进入行动地图，点击橙色高价值点位查看保险箱")
    end, function()
        CloseSafe()
        ResetChestPointers()
        DeploymentUI.Hide()
        TradeUI.Show()
    end, function()
        CloseSafe()
        ResetChestPointers()
        LoadoutUI.Show()
    end, function() OpenDailySafeCases("deployment") end, function()
        DeploymentUI.Hide()
        LeaderboardUI.Show()
    end, function()
        -- 已有进行中的行动时，从部署页返回只是继续本局，不重复扣费。
        return ActionSession.IsActive()
    end, function()
        DeploymentUI.Hide()
        WishPoolUI.Show()
    end, function()
        DeploymentUI.Hide()
        vaultOrigin_ = "deployment"
        TreasureVaultUI.Show()
    end))
    uiRoot_:AddChild(SafeCaseUI.Build(function()
        if safeCaseOrigin_ == "loadout" then LoadoutUI.Show() else DeploymentUI.Show() end
    end))
    uiRoot_:AddChild(LeaderboardUI.Build(function()
        DeploymentUI.Show()
    end))
    uiRoot_:AddChild(ProfileUI.Build(function()
        -- 主页挂在财富榜之上，返回时只收起主页。
    end, function()
        LeaderboardUI.OnProfileChanged()
    end))
    uiRoot_:AddChild(WishPoolUI.Build(function()
        DeploymentUI.Show()
    end))
    uiRoot_:AddChild(TreasureVaultUI.Build(function()
        if vaultOrigin_ == "trade" then
            vaultOrigin_ = "deployment"
            TradeUI.Show("sell")
        else
            DeploymentUI.Show()
        end
    end))
    uiRoot_:AddChild(CodexUI.Build(function()
        TradeUI.Show()
    end))
    -- 经理室：主保险箱、副保险箱各一个容器，电脑终端复用游戏原有的摩斯解密流程。
    local roomInfo = ActionSession.GetRoomInfo()
    local roomSafes = { 37, 38 }
    local roomComputer = 39
    local roomWeapon = 40
    local roomCoat = 41
    if roomInfo then
        roomSafes = { roomInfo.chest, roomInfo.safe2 or roomInfo.chest + 1 }
        roomComputer = roomInfo.computer or roomInfo.chest + 2
        roomWeapon = roomInfo.weaponCase or roomInfo.chest + 3
        roomCoat = roomInfo.coat or roomInfo.chest + 4
    end
    uiRoot_:AddChild(RoomView.Build(function()
        if ActionSession.HasEnded() then return end
        ActionMapUI.Show()
    end, {
        title = "鹰嘴坝区 · 行政楼经理室",
        safeChests = roomSafes,
        computerChest = roomComputer,
        weaponChest = roomWeapon,
        coatChest = roomCoat,
        -- 房间里的实体保险箱走和地图保险箱相同的密码破解/搜刮流程。
        onOpenSafe = function(chest)
            if not ActionSession.IsActive() or ActionSession.HasEnded() then return end
            containerIndex_ = chest
            -- 已经破解过：直接回到搜刮界面，不再重开密码面板。
            local crack = sessions_[chest]
            if crack and crack.stage == "success" then
                if LootUI.Show(chest) then
                    roomFlow_ = true
                    ActionMapUI.Hide()
                    RoomView.Hide(true)
                end
                return
            end
            -- 未破解：点击后立即进入密码面板，不再先显示平面箱体图片。
            if StartSafeDecode(chest) then
                roomFlow_ = true
                RoomView.Hide(true)
            end
        end,
        -- 桌面笔记本：直接进入游戏已有的电脑摩斯解密与资料下载界面。
        onOpenComputer = function(chest)
            if not ActionSession.IsActive() or ActionSession.HasEnded() then return end
            if not ComputerUI.Show(chest) then return end
            roomFlow_ = true
            ActionMapUI.Hide()
            RoomView.Hide(true)
        end,
        -- 大型武器箱：普通搜刮容器，打开后直接进入搜刮界面。
        onOpenLoot = function(chest)
            if not ActionSession.IsActive() or ActionSession.HasEnded() then return end
            if not LootUI.Show(chest) then return end
            roomFlow_ = true
            ActionMapUI.Hide()
            RoomView.Hide(true)
        end,
        isSafeCleared = function(chest)
            return ActionSession.IsLootCleared(chest)
        end,
        isSafeSearched = function(chest)
            return ActionSession.IsLootSearched(chest)
        end,
        isSafeOpened = function(chest)
            local crack = sessions_[chest]
            return crack ~= nil and crack.stage == "success"
        end,
        isComputerUnlocked = function(chest)
            return ActionSession.IsComputerUnlocked(chest)
        end,
        isLootOpened = function(chest)
            return ActionSession.IsContainerOpened(chest)
        end,
    }))
    raidHud_ = CreateRaidHud()
    uiRoot_:AddChild(raidHud_)
    -- 换加载页但保留同一个 UI context，复用已预热图片。
    UI.SetRoot(uiRoot_, true)
    -- 新玩家不再强制自定义昵称：先尝试云端恢复历史昵称，没有则分配随机默认昵称直接开始游戏；
    -- 想改名的仍可在财富榜里修改。
    if NicknameService.HasNickname() then
        NicknameService.PullCloud()
    else
        NicknameService.PullCloud(function(restored)
            if restored then return end
            local name = NicknameService.EnsureDefault()
            UI.Toast.Show("已为你分配昵称：" .. name, { variant = "success" })
        end)
    end
    -- 头像同样尽力从云端恢复：换设备且本地无档案时沿用上次选择。
    ProfileService.PullCloud()
end

function CreateDecoderOverlay()
    status_ = MakeLabel("安全终端  /  密码破解", 13, COLORS.white)
    timeLabel_ = MakeLabel("40.0 s", 12, COLORS.green, { width = 75, textAlign = "right" })
    feedback_ = MakeLabel("等待绿色字符进入中央判定框", 10, COLORS.muted, {
        flexGrow = 1, flexShrink = 1,
    })
    progress_ = UI.ProgressBar {
        value = 0, max = 1, height = 5, width = "100%", fillColor = COLORS.green,
        backgroundColor = { 47, 65, 66, 255 }, borderRadius = 0,
    }

    local digits = {}
    for i = 1, LockGame.RequiredHits do
        digitLabels_[i] = MakeLabel("_", 15, COLORS.muted, {
            width = 36, height = 30, textAlign = "center", verticalAlign = "middle",
            borderWidth = 1, borderColor = { 63, 85, 87, 255 },
            backgroundColor = { 13, 24, 28, 255 },
        })
        digits[i] = digitLabels_[i]
    end

    local columns = {}
    for i = 1, LockGame.RequiredHits do
        local labels = {}
        glyphLabels_[i] = {}
        for row = 1, 7 do
            local glyph = MakeLabel("", 21, COLORS.white, {
                position = "absolute", top = "50%", left = 0, width = "100%",
                height = 42, marginTop = -21, textAlign = "center", verticalAlign = "middle",
            })
            glyphLabels_[i][row] = glyph
            labels[row] = glyph
        end
        selectionBoxes_[i] = UI.Panel {
            position = "absolute", top = "50%", left = 2, right = 2,
            height = 40, marginTop = -20, borderWidth = 2,
            borderColor = { 224, 237, 235, 210 }, backgroundColor = { 172, 196, 195, 24 },
            pointerEvents = "none", visible = i == 1, zIndex = 4,
        }
        labels[#labels + 1] = selectionBoxes_[i]
        columnPanels_[i] = UI.Panel {
            flexGrow = 1, flexBasis = 0, height = "100%", overflow = "hidden",
            borderRightWidth = 1, borderRightColor = { 84, 110, 114, 50 },
            pointerEvents = "none", children = labels,
        }
        columns[i] = columnPanels_[i]
    end

    centerBand_ = UI.Panel {
        position = "absolute", top = "50%", left = 0, right = 0,
        height = 40, marginTop = -20, pointerEvents = "none",
        backgroundColor = { 165, 185, 183, 35 },
        borderTopWidth = 1, borderBottomWidth = 1,
        borderTopColor = { 208, 224, 220, 100 }, borderBottomColor = { 208, 224, 220, 100 },
    }
    board_ = UI.Panel {
        id = "cipherBoard", flexGrow = 1, flexBasis = 0, height = "100%",
        backgroundGradient = { direction = "to-bottom",
            from = { 21, 43, 51, 255 }, to = { 11, 24, 29, 255 } },
        borderWidth = 1, borderColor = COLORS.border, overflow = "hidden", pointerEvents = "none",
        children = {
            centerBand_,
            UI.Panel { width = "100%", height = "100%", flexDirection = "row",
                pointerEvents = "none", children = columns },
        },
    }
    selectButton_ = MakeButton("选定密码", function() SelectPassword() end, {
        id = "selectPassword", width = 126, height = 126, fontSize = 14, borderRadius = 63,
        backgroundColor = { 20, 64, 49, 255 }, hoverBackgroundColor = { 29, 91, 65, 255 },
        pressedBackgroundColor = { 14, 45, 37, 255 }, borderColor = { 47, 174, 124, 255 },
        textColor = COLORS.green,
    })
    -- 按下即判定，避免按住按钮时字符滚走、松开才提交。
    selectButton_.OnPointerDown = function(button, event)
        UI.Button.OnPointerDown(button, event)
        if event:IsPrimaryAction() and not button:IsDisabled() then SelectPassword() end
    end
    selectButton_.OnClick = function() end
    local actionPanel = UI.Panel {
        width = "25%", maxWidth = 190, minWidth = 104, height = "100%",
        justifyContent = "center", alignItems = "center", paddingHorizontal = 14, gap = 13,
        children = {
            MakeLabel(string.format("命中 %02d 次开启", LockGame.RequiredHits), 9, COLORS.muted, { textAlign = "center" }),
            selectButton_,
            MakeLabel("SPACE / 点击\n锁定当前列", 10, COLORS.muted, {
                textAlign = "center", whiteSpace = "normal", width = "100%",
            }),
        },
    }
    result_ = UI.Panel {
        position = "absolute", top = 0, left = 0, right = 0, bottom = 0,
        backgroundColor = { 13, 24, 29, 250 }, visible = false, zIndex = 10,
        justifyContent = "center", alignItems = "center", padding = 20, gap = 12,
    }
    decoder_ = UI.Panel {
        id = "decoder", width = "90%", maxWidth = 880, height = 450,
        backgroundColor = { 18, 31, 37, 246 }, borderRadius = 0,
        borderWidth = 2, borderColor = { 182, 196, 190, 255 },
        borderTopWidth = 5, borderTopColor = { 222, 222, 208, 255 },
        boxShadow = { { x = 6, y = 6, blur = 0, color = { 0, 0, 0, 110 } } },
        padding = 16, gap = 12,
        children = {
            UI.Panel {
                height = 34, flexDirection = "row", alignItems = "center", gap = 12,
                children = {
                    UI.Panel { width = 4, height = 18, backgroundColor = COLORS.green },
                    status_, UI.Spacer(), timeLabel_,
                    MakeButton("×", function() CloseSafe() end, { width = 34, height = 32, fontSize = 17 }),
                },
            },
            MakeLabel("破解方法：当绿色字符进入中央判定框时，按空格或点击「选定密码」。", 11, COLORS.white, {
                whiteSpace = "normal", width = "100%", maxLines = 2,
            }),
            UI.Panel { height = 32, flexDirection = "row", alignItems = "center", gap = 8,
                children = { MakeLabel("密码序列", 10, COLORS.muted), UI.Spacer(), table.unpack(digits) } },
            UI.Panel {
                id = "decodeArea", flexGrow = 1, flexBasis = 0, minHeight = 90,
                flexDirection = "row", gap = 10,
                children = { board_, actionPanel, result_ },
            },
            UI.Panel {
                height = 50, gap = 8,
                children = {
                    UI.Panel { height = 20, flexDirection = "row", gap = 8, alignItems = "center",
                        children = { feedback_, MakeLabel("ESC 退出", 9, COLORS.muted) } },
                    progress_,
                },
            },
        },
    }
    return UI.Panel {
        id = "decoderOverlay",
        position = "absolute", top = 0, left = 0, right = 0, bottom = 0,
        backgroundColor = { 0, 7, 9, 183 }, visible = false, zIndex = 100,
        pointerEvents = "auto",
        children = {
            UI.SafeAreaView {
                width = "100%", height = "100%", justifyContent = "center", alignItems = "center",
                children = { decoder_ },
            },
        },
    }
end

function OpenInventory()
    if not ActionSession.IsActive() or ExtractionUI.IsVisible() or overlayOpen_ or DamSafeUI.IsDecoding() or ComputerUI.IsVisible()
        or LootUI.IsVisible() or DeploymentUI.IsVisible() or TradeUI.IsVisible() or LoadoutUI.IsVisible() then return false end
    if not ActionMapUI.IsVisible() and not DamSafeUI.IsVisible() and not (chestViewport_ and chestViewport_:IsVisible()) then return false end
    ResetChestPointers()
    DamSafeUI.CancelPointers()
    ActionMapUI.CancelPointers()
    return LootUI.ShowInventory()
end

function ExtractAction()
    if not ActionMapUI.IsVisible() or LootUI.IsVisible() or ExtractionUI.IsVisible() or ComputerUI.IsVisible()
        or not ActionSession.IsActive() then return false end
    -- 倒计时归零的同一帧禁止再走成功撤离，统一由超时失败结案。
    if ActionSession.IsTimeUp() then
        FailAction()
        return false
    end
    local report = ActionSession.Extract()
    if not report then return false end
    CloseSafe()
    ActionMapUI.Hide()
    if chestViewport_ then chestViewport_:Hide() end
    ResetChestPointers()
    session_ = nil
    sessions_ = {}
    ExtractionUI.Show(report)
    print("[撤离] 本局结束，显示收益结算；不重复发放奖励")
    return true
end

-- 丢包撤离：丢弃背包物资，胸挂/口袋/安全箱保留，立即结束本局。
function DropPackExtractAction()
    if not ActionMapUI.IsVisible() or LootUI.IsVisible() or ExtractionUI.IsVisible() or ComputerUI.IsVisible()
        or not ActionSession.IsActive() then return false end
    if ActionSession.IsTimeUp() then
        FailAction()
        return false
    end
    local report, message = ActionSession.ExtractDropPack()
    if not report then
        print("[撤离] 丢包撤离未完成：" .. tostring(message))
        return false
    end
    CloseSafe()
    ActionMapUI.Hide()
    if chestViewport_ then chestViewport_:Hide() end
    ResetChestPointers()
    session_ = nil
    sessions_ = {}
    ExtractionUI.Show(report)
    print("[撤离] 丢包撤离完成：背包物资已丢弃，其余随身与安全箱物资保留")
    return true
end

-- 行动超时：强制关闭所有行动界面，结算随身物资丢失（安全箱保留）。
function FailAction()
    if not ActionSession.IsActive() then return false end
    local report = ActionSession.Fail("行动超时")
    if not report then return false end
    CloseSafe()
    ActionMapUI.Hide()
    if chestViewport_ then chestViewport_:Hide() end
    DeploymentUI.Hide()
    TradeUI.Hide()
    LoadoutUI.Hide()
    SafeCaseUI.Hide()
    LeaderboardUI.Hide()
    WishPoolUI.Hide()
    ResetChestPointers()
    session_ = nil
    sessions_ = {}
    ExtractionUI.Show(report)
    print("[撤离] 行动超时，撤离失败：胸挂/背包/口袋物资丢失，安全箱物资保留")
    return true
end

function ShowSafePreview(index)
    if ExtractionUI.IsVisible() or LootUI.IsVisible() or ComputerUI.IsVisible() or ActionSession.HasEnded() then return end
    if DeploymentUI.IsVisible() or TradeUI.IsVisible() or LoadoutUI.IsVisible() or not chestViewport_ then return end
    local info = ActionSession.GetContainerInfo(index)
    if not info or not info.locked then return end
    CloseSafe()
    containerIndex_ = index
    ResetChestPointers()
    ActionMapUI.Hide()
    if info.lockStyle == "wall" then
        session_ = nil
        chestViewport_:Hide()
        DamSafeUI.Show(index)
        return
    end
    chestViewport_:Show()
    chestPulse_ = 0
    UpdateSafeHighlight(0)
    print("[保险箱] 显示第 " .. tostring(index) .. " 个保险箱，点击箱体开始破解")
end

function ReturnToActionMap()
    if ExtractionUI.IsVisible() or ActionSession.HasEnded() then return end
    if DeploymentUI.IsVisible() or TradeUI.IsVisible() or LoadoutUI.IsVisible() then return end
    roomFlow_ = false
    CloseSafe()
    ResetChestPointers()
    if chestViewport_ then chestViewport_:Hide() end
    ActionMapUI.Show()
end

-- 直接进入密码破解面板：3D 经理室跳过平面箱体预览，地图保险箱仍先展示箱体。
---@param index number
---@return boolean
function StartSafeDecode(index)
    if overlayOpen_ or not ActionSession.IsActive() or ActionSession.HasEnded() then return false end
    local info = ActionSession.GetContainerInfo(index)
    if not info or not info.locked then return false end
    containerIndex_ = index
    if not sessions_[containerIndex_] then sessions_[containerIndex_] = LockGame.New() end
    session_ = sessions_[containerIndex_]
    overlayOpen_ = true
    UpdateSafeHighlight(0)
    ResetChestPointers()
    flashTime_ = 0
    lastStage_ = ""
    if overlay_ then overlay_:Show() end
    if hintLabel_ then hintLabel_:Hide() end
    if decoder_ then
        decoder_:Animate({ keyframes = {
            [0] = { opacity = 0, translateY = 12 }, [1] = { opacity = 1, translateY = 0 },
        }, duration = 0.18, fillMode = "forwards" })
    end
    UpdateDecoder()
    print("[保险箱] 打开第 " .. tostring(containerIndex_) .. " 个保险箱，状态：" .. session_.stage)
    return true
end

function OpenSafe()
    if LootUI.IsVisible() or DeploymentUI.IsVisible() or TradeUI.IsVisible() or LoadoutUI.IsVisible() then return end
    if DamSafeUI.IsVisible() then DamSafeUI.Open(); return end
    if not chestViewport_ or not chestViewport_:IsVisible() or ActionMapUI.IsVisible() then return end
    StartSafeDecode(containerIndex_)
end

-- 从经理室发起的界面结束后回到经理室；行动已结束时交给调用方收尾。
---@return boolean
function FinishRoomFlow()
    if not roomFlow_ then return false end
    roomFlow_ = false
    -- 返回房间时保留玩家站位，不要拉回出生点
    if ActionSession.IsActive() and not ActionSession.HasEnded() then RoomView.Show(true) end
    return true
end

function CloseSafe()
    GameAudio.SetLoop("safe_unlock", false)
    DamSafeUI.Hide()
    ComputerUI.Hide()
    LootUI.Hide()
    overlayOpen_ = false
    ResetChestPointers()
    if overlay_ then overlay_:Hide() end
    if hintLabel_ then hintLabel_:Show() end
    FinishRoomFlow()
    print("[保险箱] 关闭破解面板，保留当前进度")
end

function SelectPassword()
    if DamSafeUI.IsDecoding() then DamSafeUI.Select(); return end
    if not overlayOpen_ or not session_ then return end
    local outcome = session_:Select()
    if outcome == "hit" then
        -- 普通密码命中播放点击声，最后一位切换为开保险高潮声。
        if session_.stage == "opening" then
            GameAudio.SetLoop("safe_unlock", false)
            GameAudio.Play("safe_open")
        else
            GameAudio.Play("safe_select")
        end
    elseif outcome == "miss" then
        GameAudio.Play("safe_select")
        flashTime_ = 0.6
        if decoder_ then decoder_:Animate({ keyframes = {
            [0] = { translateX = 0 }, [0.25] = { translateX = -5 },
            [0.75] = { translateX = 5 }, [1] = { translateX = 0 },
        }, duration = 0.18, fillMode = "forwards" }) end
    end
    UpdateDecoder()
end

function RetrySafe()
    if not session_ or session_.stage ~= "failed" or session_.collected
        or ActionSession.IsActive() and not ActionSession.CanCollect(containerIndex_) then return end
    session_:Reset()
    flashTime_ = 0
    lastStage_ = ""
    UpdateDecoder()
end

function ShowResult()
    if not result_ or not session_ then return end
    -- 仅阶段变化时更换结果内容，逐帧更新不重新构建控件树。
    local previousChildren = result_:GetChildren()
    local oldChildren = {}
    for i, child in ipairs(previousChildren) do oldChildren[i] = child end
    for _, child in ipairs(oldChildren) do child:Destroy() end
    if session_.stage == "cracking" then result_:Hide(); return end
    result_:Show()
    if session_.stage == "opening" then
        result_:AddChild(MakeLabel("密码验证通过", 19, COLORS.green))
        result_:AddChild(MakeLabel("正在释放锁栓…", 11, COLORS.muted))
        return
    end
    if session_.stage == "failed" then
        result_:AddChild(MakeLabel("破解中断", 21, COLORS.red))
        result_:AddChild(MakeLabel(session_.feedback, 11, COLORS.muted))
        result_:AddChild(MakeButton("重新破解", function() RetrySafe() end, { width = 156 }))
        return
    end
    result_:Hide()
    if overlay_ then overlay_:Hide() end
    LootUI.Show(containerIndex_)
end

function UpdateDecoder()
    if not overlayOpen_ or not session_ then return end
    local state = session_
    GameAudio.SetLoop("safe_unlock", state.stage == "cracking")
    if state.stage ~= lastStage_ then
        lastStage_ = state.stage
        ShowResult()
    end
    if LootUI.IsVisible() then return end
    if timeLabel_ then
        timeLabel_:SetText(string.format("%.1f s", state.remaining))
        timeLabel_:SetFontColor(state.remaining <= 10 and COLORS.red or COLORS.green)
    end
    if status_ then status_:SetText("安全终端  /  " .. (state.stage == "success" and "解锁完成" or "密码破解")) end
    if feedback_ then
        feedback_:SetText(state.feedback .. string.format("  ·  失误 %d/3", state.mistakes))
        feedback_:SetFontColor(flashTime_ > 0 and COLORS.red or COLORS.muted)
    end
    if progress_ then progress_:SetValue(math.min(1, (state.active - 1) / LockGame.RequiredHits)) end
    if selectButton_ then
        selectButton_:SetDisabled(state.stage ~= "cracking" or state.cooldown > 0)
        selectButton_:SetStyle({
            borderColor = flashTime_ > 0 and COLORS.red or state:IsAligned() and COLORS.green or { 47, 174, 124, 255 },
        })
    end
    if board_ then board_:SetStyle({ borderColor = flashTime_ > 0 and COLORS.red or COLORS.border }) end
    for i, column in ipairs(state.columns) do
        digitLabels_[i]:SetText(column.locked and column.glyphs[column.target] or "_")
        digitLabels_[i]:SetFontColor(column.locked and COLORS.green or COLORS.muted)
        local layout = columnPanels_[i]:GetAbsoluteLayout()
        local rowHeight = math.max(24, math.min(45, layout.h / 5))
        if centerBand_ then centerBand_:SetStyle({ height = rowHeight * 0.84, marginTop = -rowHeight * 0.42 }) end
        local nearest = math.floor(column.phase + 0.5)
        selectionBoxes_[i]:SetVisible(i == state.active or column.locked)
        selectionBoxes_[i]:SetStyle({ height = rowHeight * 0.84, marginTop = -rowHeight * 0.42,
            borderColor = column.locked and COLORS.green or COLORS.white,
            backgroundColor = column.locked and { 47, 239, 160, 24 } or { 172, 196, 195, 24 },
        })
        local columnGlyphs = glyphLabels_[i] or {}
        for row, glyph in ipairs(columnGlyphs) do
            local offset = row - 4
            local index = ((nearest + offset) % #column.glyphs) + 1
            glyph:SetVisible(not column.locked or offset == 0)
            glyph:SetText(column.glyphs[index])
            glyph:SetFontColor(index == column.target and COLORS.green or COLORS.white)
            glyph:SetStyle({
                height = rowHeight, marginTop = -rowHeight / 2,
                translateY = (nearest + offset - column.phase) * rowHeight,
                opacity = column.locked and 1 or math.max(0.2, 1 - math.abs(offset) * 0.22),
                fontSize = math.min(21, rowHeight * 0.52),
            })
        end
    end
end

---@param eventType string
---@param eventData UpdateEventData
function HandleUpdate(eventType, eventData)
    local dt = eventData:GetFloat("TimeStep")
    SafeCaseService.Update(dt)
    UpdateAdRewards(dt)
    LeaderboardService.Update(dt)
    ProfileService.Update()
    ProfileUI.Update(dt)
    NicknameService.Update()
    if not ResourcePreloader.IsReady() then
        ResourcePreloader.Update(dt)
        return
    end
    flashTime_ = math.max(0, flashTime_ - dt)
    SafeCaseUI.Update()
    LeaderboardUI.Update()
    CodexUI.UpdateLayout(false)
    DeploymentUI.Update(dt)
    DeploymentUI.UpdateLayout()
    TradeUI.Update(dt)
    LoadoutUI.Update()
    ActionMapUI.Update(dt)
    -- 行动一旦开始就按真实时间扣减，返回部署/交易也不能暂停；归零立即判撤离失败。
    if ActionSession.IsActive() then
        ActionSession.Update(dt)
        if ActionSession.IsTimeUp() then FailAction() end
    end
    -- 行动结束（超时/撤离）时释放 3D 房间会话，避免场景盖住结算界面并继续占显存。
    if ActionSession.HasEnded() then RoomView.EndSession() end
    UpdateRaidHud()
    ExtractionUI.UpdateLayout()
    ComputerUI.Update(dt)
    WishPoolUI.Update(dt)
    TreasureVaultUI.Update(dt)
    RoomView.Update(dt)
    local wasLootVisible = LootUI.IsVisible()
    -- 保管区倒计时属于整片柜墙：搜刮、背包期间照常走动，超时立即锁死剩余柜门。
    DamSafeUI.Update(dt)
    UpdateSafeHighlight(dt)
    -- 解锁这一帧的时间已用于同步，不再给刚打开的搜刮页重复推进搜索。
    if wasLootVisible then LootUI.Update(dt) end
    if LootUI.IsLootVisible() and session_ then session_.collected = LootUI.IsEmpty() end
    local width, height = UI.GetViewportSize()
    if width ~= viewportWidth_ or height ~= viewportHeight_ then
        viewportWidth_, viewportHeight_ = width, height
        local insets = UI.GetSafeAreaInsets()
        if decoder_ then decoder_:SetHeight(math.min(470, math.max(260, height - insets.top - insets.bottom - 32))) end
    end
    if overlayOpen_ and session_ then
        if selectButton_ and board_ then
            local boardLayout = board_:GetAbsoluteLayout()
            local diameter = math.max(50, math.min(126, width * 0.14, boardLayout.h * 0.52))
            selectButton_:SetStyle({ width = diameter, height = diameter, borderRadius = diameter / 2,
                fontSize = math.min(14, diameter / 8) })
        end
        local previousStage = session_.stage
        session_:Update(dt)
        if previousStage == "opening" and session_.stage == "success" then
            GameAudio.SetLoop("safe_unlock", false)
            -- 最后一位密码命中时已经播放高潮声，这里只负责收尾和成就判定。
            -- 全程零失误才解锁；失败重试会清零 mistakes，必须看本局累计失误。
            if session_.totalMistakes == 0 then AchievementService.OnSafeCrackedClean() end
        end
        UpdateDecoder()
    end
end

---@param eventType string
---@param eventData KeyDownEventData
function HandleKeyDown(eventType, eventData)
    -- 昵称弹窗优先级最高：强制设置时吞掉所有按键，避免穿透到下层界面。
    if NicknameUI.HandleKey(eventData:GetInt("Key")) then return end
    if not ResourcePreloader.IsReady() then return end
    if eventData:GetBool("Repeat") then return end
    local key = eventData:GetInt("Key")
    -- 3D 经理室门禁 / 场景独占输入：Esc 返回，E 靠近保险箱或电脑时直接交互。
    if RoomView.IsEntryActive() then
        if key == KEY_ESCAPE then RoomView.CancelEntry() end
        return
    end
    if RoomView.IsVisible() then
        if key == KEY_ESCAPE then RoomView.Hide()
        elseif key == KEY_E then RoomView.Interact() end
        return
    end
    -- 丢包撤离弹窗优先吞掉按键：Esc 只关弹窗，不退出地图。
    if ActionMapUI.HandleKey(key) then return end
    if ProfileUI.HandleKey(key) then return end
    if LeaderboardUI.HandleKey(key) then return end
    if WishPoolUI.HandleKey(key) then return end
    if SafeCaseUI.HandleKey(key) then return end
    if ComputerUI.HandleKey(key) then return end
    if ExtractionUI.HandleKey(key) then return end
    if LootUI.HandleKey(key) then return end
    if LoadoutUI.HandleKey(key) then return end
    if CodexUI.HandleKey(key) then return end
    if TradeUI.HandleKey(key) then return end
    if DeploymentUI.HandleKey(key) then return end
    if DamSafeUI.HandleKey(key) then return end
    if key == KEY_B then OpenInventory(); return end
    if ActionMapUI.IsVisible() then
        if key == KEY_ESCAPE then ActionMapUI.Hide(); DeploymentUI.Show() end
        return
    end
    if ExtractionUI.IsVisible() or ActionSession.HasEnded() then return end
    if key == KEY_ESCAPE then
        if overlayOpen_ then CloseSafe() else ReturnToActionMap() end
        return
    end
    if overlayOpen_ then
        if key == KEY_SPACE then SelectPassword()
        elseif key == KEY_R and session_ and session_.stage == "failed" then RetrySafe() end
    elseif key == KEY_F or key == KEY_RETURN then OpenSafe() end
end

function Stop()
    SafeCaseService.Stop()
    LeaderboardService.Stop()
    ProfileService.Stop()
    NicknameService.Stop()
    AchievementService.Stop()
    ResourcePreloader.Stop()
    GameAudio.Stop()
    UI.Shutdown()
end

function GetScreenJoystickPatchString()
    return "<patch><add sel=\"/element/element[./attribute[@name='Name' and @value='Hat0']]\">"
        .. "<attribute name=\"Is Visible\" value=\"false\" /></add></patch>"
end
