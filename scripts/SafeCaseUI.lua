-- 基于 scaffold-2d 的声明式 UI：四款限时箱、真实领取状态与广告进度。
local UI = require("urhox-libs/UI")
local Inventory = require("TradeInventory")
local Config = require("SafeCaseConfig")
local Service = require("SafeCaseService")
local Page = {}
local C = {
    white = { 228, 239, 235, 255 }, muted = { 134, 155, 151, 255 },
    green = { 72, 225, 172, 255 }, gold = { 237, 196, 115, 255 },
    border = { 48, 70, 66, 255 }, red = { 255, 104, 100, 255 },
}
---@type Panel?
local root_ = nil
---@type Panel?
local wrap_ = nil
---@type Label?
local feedback_ = nil
---@type Label?
local equipped_ = nil
---@type Label?
local countdown_ = nil
---@type Label?
local storage_ = nil
---@class SafeCaseCard
---@field panel Panel
---@field button Button
---@field badge Label
---@field progress Label
---@field bar ProgressBar
---@type SafeCaseCard[]
local cards_ = {}
local onBack_ = function() end
local width_, height_, revision_ = -1, -1, -1
local lastSecond_, lastBusy_, lastStorage_ = -1, false, ""

local function Text(id, text, size, color, props)
    local p = props or {}
    p.id, p.text, p.fontSize, p.fontColor = id, text, size, color or C.white
    return UI.Label(p)
end

local function Button(id, text, action, props)
    local p = props or {}
    p.id, p.text, p.onClick = id, text, function(_, event)
        if event and not event:IsPrimaryAction() then return end
        action()
    end
    p.height, p.fontSize, p.borderRadius = p.height or 44, p.fontSize or 12, 0
    p.borderWidth, p.borderColor, p.boxShadow = 1, C.green, false
    p.backgroundColor, p.hoverBackgroundColor = { 16, 44, 35, 255 }, { 29, 78, 60, 255 }
    p.pressedBackgroundColor, p.textColor = { 12, 32, 26, 255 }, C.green
    p.disabledBackgroundColor, p.disabledTextColor = { 22, 34, 31, 255 }, C.muted
    return UI.Button(p)
end

function Page.IsVisible()
    return root_ ~= nil and root_:IsVisible()
end

function Page.Refresh()
    if not root_ then return end
    local state = Inventory:GetDailySafe()
    local current = Inventory:GetEquipped("safe")
    if equipped_ then equipped_:SetText(current and current.name .. "  /  " .. current.slots .. " 格" or "尚未领取 · 选择今日安全箱") end
    if storage_ then storage_:SetText(Service.GetStorageMessage()) end
    local seconds = math.max(0, (state.day + 1) * Config.DAY_SECONDS - Config.UTC_OFFSET - Config.Now())
    if countdown_ then countdown_:SetText(string.format("%02d:%02d:%02d", math.floor(seconds / 3600), math.floor(seconds / 60) % 60, seconds % 60)) end
    for level, card in ipairs(cards_) do
        local tier = Config.Tiers[level]
        local claimed, watched = state.claimed[level], state.ads[level]
        local active = current and current.id == tier.id
        card.panel:SetStyle({ borderColor = active and C.green or C.border,
            borderTopWidth = active and 3 or 1, borderTopColor = active and C.green or C.border })
        card.badge:SetText(active and "使用中" or claimed and "已领取" or "今日可领")
        card.badge:SetFontColor(active and C.green or claimed and C.muted or C.white)
        card.progress:SetText(tier.ads == 0 and "无需广告 · 每日免费" or "完整观看广告  " .. watched .. " / " .. tier.ads)
        card.bar:SetValue(tier.ads == 0 and (claimed and 1 or 0) or watched / tier.ads)
        card.button:SetText(claimed and "今日已领取" or tier.ads == 0 and "免费领取  →"
            or watched >= tier.ads and "领取安全箱  →" or "看广告领取  ·  " .. watched .. "/" .. tier.ads)
        card.button:SetDisabled(claimed or Service.IsBusy())
    end
    revision_ = Inventory:GetRevision()
    lastSecond_, lastBusy_, lastStorage_ = Config.Now(), Service.IsBusy(), Service.GetStorageMessage()
end

function Page.Activate(level)
    if not Page.IsVisible() or Service.IsBusy() then return end
    local tier, state = Config.Tiers[level], Inventory:GetDailySafe()
    if not tier or state.claimed[level] then return end
    if state.ads[level] >= tier.ads then Service.Claim(level) else Service.Watch(level) end
    Page.Refresh()
end

function Page.UpdateLayout(force)
    if not root_ or not wrap_ then return end
    local w, h = UI.GetViewportSize()
    if not force and w == width_ and h == height_ then return end
    width_, height_ = w, h
    local insets = UI.GetSafeAreaInsets()
    local available = w - insets.left - insets.right - 48
    local columns = available >= 1040 and 4 or available >= 530 and 2 or 1
    local cardW = (available - (columns - 1) * 16) / columns
    for _, card in ipairs(cards_) do card.panel:SetWidth(cardW) end
    local area = root_:FindById("safeCaseContent")
    if area then area:SetStyle({ paddingHorizontal = 24, paddingTop = h < 550 and 12 or 20, gap = h < 550 and 10 or 16 }) end
    local title = root_:FindById("safeCaseTitle") --[[@as Label?]]
    if title then title:SetFontSize(w < 650 and 20 or 26) end
    print(string.format("[安全箱页面] 布局 %.0f×%.0f，%d 列，卡片宽 %.0f", w, h, columns, cardW))
end

function Page.Show()
    if not root_ then return end
    root_:Show()
    if feedback_ then
        feedback_:SetText("各等级广告次数独立累计，领取后自动装备更高等级安全箱。")
        feedback_:SetFontColor(C.muted)
    end
    Page.UpdateLayout(true)
    Page.Refresh()
end

function Page.Hide()
    if root_ then root_:Hide() end
end

function Page.Back()
    Page.Hide()
    onBack_()
end

function Page.HandleKey(key)
    if not Page.IsVisible() then return false end
    if key == KEY_ESCAPE then Page.Back() end
    return true
end

function Page.Update()
    if not Page.IsVisible() then return end
    Page.UpdateLayout(false)
    -- 倒计时每秒刷新；权益和广告锁改变时立即刷新，不逐帧使布局失效。
    if revision_ ~= Inventory:GetRevision() or lastSecond_ ~= Config.Now()
        or lastBusy_ ~= Service.IsBusy() or lastStorage_ ~= Service.GetStorageMessage() then Page.Refresh() end
end

local function Card(level)
    local tier = Config.Tiers[level]
    local badge = Text("safeCaseBadge" .. level, "今日可领", 9, C.white, { textAlign = "right" })
    local progress = Text("safeCaseProgress" .. level, "", 10, C.muted, { width = "100%" })
    local bar = UI.ProgressBar { id = "safeCaseBar" .. level, width = "100%", height = 3,
        value = 0, max = 1, fillColor = C.green, backgroundColor = { 40, 57, 49, 255 }, borderRadius = 0 }
    local button = Button("safeCaseClaim" .. level, "", function() Page.Activate(level) end, { width = "100%", height = 44 })
    local grid = UI.Panel { flexDirection = "column", gap = 4, alignSelf = "center", pointerEvents = "none" }
    for row = 1, tier.rows do
        local cells = UI.Panel { flexDirection = "row", gap = 4 }
        for column = 1, tier.columns do
            cells:AddChild(UI.Panel { id = "safeCaseCell_" .. level .. "_" .. row .. "_" .. column,
                width = 22, height = 22, borderWidth = 1, borderColor = { 71, 132, 103, 255 },
                backgroundColor = { 26, 54, 41, 255 }, pointerEvents = "none" })
        end
        grid:AddChild(cells)
    end
    local panel = UI.Panel { id = "safeCaseCard" .. level, width = 280, height = 442, padding = 18, gap = 8,
        flexShrink = 0, borderWidth = 1, borderColor = C.border, backgroundGradient = {
            direction = "to-bottom", from = { 23, 36, 31, 255 }, to = { 12, 23, 20, 255 } }, children = {
            UI.Panel { width = "100%", height = 23, flexDirection = "row", alignItems = "center", children = {
                Text(nil, "LV.0" .. level, 10, C.green, { letterSpacing = 2, fontWeight = "bold" }), UI.Spacer(), badge } },
            Text(nil, tier.name, 18, C.white, { fontWeight = "bold", width = "100%" }),
            UI.Panel { width = "100%", height = 125, justifyContent = "center", alignItems = "center", pointerEvents = "none",
                children = { UI.Panel { width = 180, height = 125, backgroundImage = tier.image, backgroundFit = "contain",
                    pointerEvents = "none" } } },
            UI.Panel { width = "100%", height = 86, flexDirection = "row", alignItems = "center", justifyContent = "space-between",
                borderTopWidth = 1, borderTopColor = C.border, borderBottomWidth = 1, borderBottomColor = C.border,
                children = {
                    UI.Panel { gap = 1, children = { Text(nil, tostring(tier.slots) .. " 格", 23, C.white, { fontWeight = "bold" }),
                        Text(nil, tier.columns .. " × " .. tier.rows .. " 收纳空间", 9, C.muted) } }, grid,
                } },
            Text(nil, "当天有效 / 次日 00:00 到期", 9, C.gold, { width = "100%" }),
            UI.Spacer(), progress, bar, button,
        } }
    cards_[level] = { panel = panel, button = button, badge = badge, progress = progress, bar = bar }
    return panel
end

function Page.Build(onBack)
    onBack_ = onBack
    cards_, width_, height_, revision_ = {}, -1, -1, -1
    equipped_ = Text("safeCaseEquipped", "", 13, C.white, { width = "100%", maxLines = 1, fontWeight = "bold" })
    countdown_ = Text("safeCaseCountdown", "00:00:00", 19, C.gold, { fontWeight = "bold", letterSpacing = 2 })
    storage_ = Text("safeCaseStorage", "本地保存", 8, C.muted, { width = "100%", maxLines = 1 })
    feedback_ = Text("safeCaseFeedback", "", 10, C.muted, { width = "100%", whiteSpace = "normal", maxLines = 2, height = 32 })
    wrap_ = UI.Panel { id = "safeCaseCards", width = "100%", flexDirection = "row", flexWrap = "wrap", gap = 16,
        children = { Card(1), Card(2), Card(3), Card(4) } }
    local content = UI.Panel { width = "100%", gap = 18, paddingBottom = 18, children = {
        UI.Panel { width = "100%", height = 76, paddingHorizontal = 18, flexDirection = "row", gap = 14,
            alignItems = "center", borderWidth = 1, borderColor = C.border, backgroundColor = { 16, 30, 25, 255 }, children = {
                UI.Panel { flexGrow = 1, flexBasis = 0, minWidth = 0, gap = 4, children = {
                    Text(nil, "当前安全箱", 9, C.muted), equipped_, storage_ } },
                UI.Panel { alignItems = "flex-end", gap = 4, children = { Text(nil, "距离每日重置", 9, C.muted), countdown_ } },
            } },
        wrap_,
        Text(nil, "领取规则", 12, C.white, { fontWeight = "bold" }),
        Text(nil, "1 级免费；2 / 3 / 4 级分别完整观看 1 / 2 / 4 次广告。每个等级每天只能领取一次，广告进度按等级独立累计。", 10, C.muted,
            { width = "100%", whiteSpace = "normal", maxLines = 3 }),
        Text(nil, "有效期至次日北京时间 00:00，到期后箱体和广告进度重置，箱内物资自动回库，不会丢失。", 10, C.muted,
            { width = "100%", whiteSpace = "normal", maxLines = 3 }),
    } }
    root_ = UI.Panel { id = "safeCaseScreen", position = "absolute", left = 0, top = 0, right = 0, bottom = 0,
        visible = false, zIndex = 110, pointerEvents = "auto", backgroundGradient = {
            direction = "to-bottom-right", from = { 9, 20, 17, 255 }, to = { 5, 12, 11, 255 } }, children = {
            UI.SafeAreaView { id = "safeCaseSafeArea", width = "100%", height = "100%",
                nativeMenuInset = true, children = {
                UI.Panel { id = "safeCaseContent", width = "100%", height = "100%", padding = 24, gap = 16, children = {
                    UI.Panel { width = "100%", height = 74, flexDirection = "row", alignItems = "center", gap = 16, children = {
                        Button("safeCaseBack", "‹ 返回", function() Page.Back() end, { width = 76, height = 38, fontSize = 10 }),
                        UI.Panel { flexGrow = 1, flexBasis = 0, minWidth = 0, gap = 3, children = {
                            Text("safeCaseTitle", "每日安全箱", 26, C.white, { fontWeight = "bold", letterSpacing = 3 }),
                            Text(nil, "DAILY SECURE CASE / 限时领取", 8, C.muted, { letterSpacing = 1 }) } },
                    } },
                    UI.ScrollView { id = "safeCaseScroll", width = "100%", flexGrow = 1, flexBasis = 0, minHeight = 0,
                        scrollY = true, scrollX = false, bounces = false, showScrollbar = false, children = { content } },
                    feedback_,
                } },
                } },
        } }
    Service.SetListener(function(message, success)
        if feedback_ and Page.IsVisible() then
            feedback_:SetText(message)
            feedback_:SetFontColor(success and C.green or C.red)
        end
        Page.Refresh()
    end)
    print("[安全箱页面] 四等级领取页面已创建，本地箱体素材已接入")
    return root_
end

return Page
