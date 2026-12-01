-- 沿用 scaffold-2d 的声明式控件与生命周期；电脑授权结果不复用搜刮网格。
local UI = require("urhox-libs/UI")
local Inventory = require("TradeInventory")
local Session = require("ActionSession")
local GameAudio = require("GameAudio")
local Rewards = {}
local C = {
    white = { 214, 226, 225, 255 }, muted = { 136, 157, 162, 255 },
    border = { 103, 127, 137, 255 }, dim = { 58, 78, 86, 255 },
    green = { 47, 190, 145, 255 }, red = { 255, 104, 100, 255 },
}
---@type Panel?
local root_ = nil
---@type Panel?
local panel_ = nil
---@type Panel?
local strip_ = nil
---@type ScrollView?
local scroll_ = nil
---@type Label?
local feedback_ = nil
---@type Label?
local empty_ = nil
---@type LootContainer?
local loot_ = nil
---@class ComputerRewardCard
---@field entry LootEntry
---@field panel Panel
---@field icon Panel
---@field name Label
---@field button Button
---@type ComputerRewardCard[]
local cards_ = {}
local chest_, width_, height_, revision_ = 0, -1, -1, -1
local onClose_ = function() end

local function Label(id, text, size, color, props)
    local p = props or {}
    p.id, p.text, p.fontSize, p.fontColor = id, text, size, color or C.white
    p.fontWeight = "normal"
    return UI.Label(p)
end

local function Button(id, text, action, props)
    local p = props or {}
    p.id, p.text, p.fontSize = id, text, p.fontSize or 15
    p.borderRadius, p.borderWidth, p.borderColor = 0, 1, C.green
    p.backgroundColor, p.hoverBackgroundColor = { 12, 32, 36, 160 }, { 24, 67, 59, 255 }
    p.pressedBackgroundColor, p.textColor, p.boxShadow = { 10, 24, 29, 255 }, C.green, false
    p.disabledBackgroundColor, p.disabledTextColor = { 18, 30, 35, 150 }, C.muted
    p.fontWeight, p.paddingHorizontal = "normal", 0
    p.onClick = function(_, event)
        if event and not event:IsPrimaryAction() then return end
        if Rewards.IsVisible() then action() end
    end
    return UI.Button(p)
end

function Rewards.IsVisible()
    return root_ ~= nil and root_:IsVisible()
end

function Rewards.Hide()
    if root_ then root_:Hide() end
    loot_, chest_, revision_ = nil, 0, -1
end

function Rewards.Refresh()
    if not Rewards.IsVisible() then return end
    for _, card in ipairs(cards_) do
        card.button:SetDisabled(card.entry.taken)
        card.button:SetText(card.entry.taken and "已下载" or "下载")
        card.icon:SetStyle({ opacity = card.entry.taken and 0.4 or 1 })
        card.name:SetFontColor(card.entry.taken and C.muted or C.white)
    end
    revision_ = Inventory:GetRevision()
end

function Rewards.Download(token)
    if not Rewards.IsVisible() or not loot_ then return false end
    local entry = Session.GetEntry(chest_, token)
    if not entry or entry.taken then return false end
    local ok, message = false, "随身空间不足，请关闭终端并整理背包后重试"
    -- 先找完整空位，再提交一次；不把下载物资送往仓库，不靠试错提交跨容器兜底。
    local names = { backpack = "背包", rig = "胸挂", pockets = "口袋", safe = "玩家安全箱" }
    for _, target in ipairs({ "backpack", "rig", "pockets", "safe" }) do
        if Inventory:CanReceiveLoot(entry.id, target) then
            ok, message = Session.TakeLoot(chest_, token, target)
            if ok then
                message = "下载完成：" .. Inventory:GetItem(entry.id).name .. " ×1 已放入" .. names[target]
                GameAudio.PlayLoot(entry.id, entry.width, entry.height, 0.82)
            end
            break
        end
    end
    if feedback_ then
        feedback_:SetText(message)
        feedback_:SetFontColor(ok and C.green or C.red)
    end
    Rewards.Refresh()
    print("[电脑下载] " .. entry.id .. "：" .. message)
    return ok
end

function Rewards.UpdateLayout(force)
    if not Rewards.IsVisible() or not root_ or not panel_ or not strip_ then return end
    local w, h = UI.GetViewportSize()
    if not force and width_ == w and height_ == h then return end
    width_, height_ = w, h
    local insets = UI.GetSafeAreaInsets()
    local availableW, availableH = w - insets.left - insets.right, h - insets.top - insets.bottom
    -- 窗口两侧各预留 64 像素，包含外置关闭按钮和安全边距。
    local panelW = math.max(160, math.min(1000, availableW - 128))
    local panelH = math.max(180, math.min(620, availableH - 56))
    local compact = panelH < 480 or panelW < 800
    local headerH = compact and 50 or 76
    local cardH = math.max(100, panelH - headerH - 28)
    local cardW = math.min(compact and 190 or 224, panelW - 28)
    local iconSize = math.min(compact and 80 or 110, cardH * 0.3)
    local contentW = panelW - 28
    local stripW = math.max(contentW, #cards_ * (cardW + 18) - 18)
    panel_:SetStyle({ width = panelW, height = panelH })
    strip_:SetStyle({ width = stripW, height = cardH, gap = 18 })
    local header = root_:FindById("computerRewardsHeader")
    if header then header:SetStyle({ height = headerH, paddingHorizontal = compact and 16 or 32 }) end
    local title = root_:FindById("computerRewardsTitle") --[[@as Label?]]
    if title then title:SetFontSize(compact and 11 or 14) end
    if feedback_ then feedback_:SetFontSize(compact and 9 or 10) end
    for _, card in ipairs(cards_) do
        card.panel:SetStyle({ width = cardW, height = cardH, paddingTop = compact and 24 or 50,
            paddingHorizontal = compact and 14 or 20, paddingBottom = compact and 14 or 20 })
        card.icon:SetStyle({ width = iconSize, height = iconSize })
        card.name:SetStyle({ marginTop = cardH * 0.16, fontSize = compact and 11 or 14 })
        card.button:SetStyle({ height = compact and 38 or 44, fontSize = compact and 12 or 15 })
    end
    print(string.format("[电脑下载] 结果窗口 %.0f×%.0f，授权物资 %d 件", panelW, panelH, #cards_))
end

function Rewards.Show(chest)
    if not root_ or not strip_ then return false end
    local loot = Session.GetComputerRewards(chest)
    if not loot then return false end
    local previous = {}
    for _, child in ipairs(strip_:GetChildren()) do previous[#previous + 1] = child end
    for _, child in ipairs(previous) do child:Destroy() end
    cards_, chest_, loot_ = {}, chest, loot
    for index, entry in ipairs(loot.entries) do
        local item = Inventory:GetItem(entry.id)
        if item then
            local token = entry.token
            local color = item.color or C.dim
            local icon = UI.Panel { id = "computerRewardIcon" .. index, width = 110, height = 110,
                borderWidth = 1, borderColor = { color[1], color[2], color[3], 90 },
                backgroundColor = { color[1], color[2], color[3], 30 }, padding = 8, pointerEvents = "none",
                children = { UI.Panel { width = "100%", height = "100%", backgroundImage = item.image,
                    backgroundFit = "contain", pointerEvents = "none" } } }
            local name = Label("computerRewardName" .. index, "资料：" .. item.name, 14, C.white,
                { width = "100%", textAlign = "center", whiteSpace = "normal", maxLines = 2 })
            local button = Button("computerDownload" .. index, "下载", function() Rewards.Download(token) end,
                { width = "100%", height = 44 })
            local card = UI.Panel { id = "computerRewardCard" .. index, width = 224, height = 520,
                borderWidth = 1, borderColor = { 103, 127, 137, 75 },
                backgroundColor = { 56, 74, 82, 25 }, alignItems = "center",
                children = { icon, name, UI.Spacer(), button } }
            strip_:AddChild(card)
            cards_[#cards_ + 1] = { entry = entry, panel = card, icon = icon, name = name, button = button }
        end
    end
    if empty_ then empty_:SetVisible(#cards_ == 0) end
    if feedback_ then feedback_:SetText("") end
    root_:Show()
    if scroll_ then scroll_:SetScroll(0, 0) end
    Rewards.UpdateLayout(true)
    Rewards.Refresh()
    print("[电脑下载] 破译完成，已获取物资下载权限；仅展示本局既有物资，不重新抽取")
    return true
end

function Rewards.Update()
    if not Rewards.IsVisible() then return end
    if not Session.IsActive() or Session.GetLoot(chest_) ~= loot_ then Rewards.Hide(); return end
    Rewards.UpdateLayout(false)
    if revision_ ~= Inventory:GetRevision() then Rewards.Refresh() end
end

function Rewards.HandleKey(key)
    if not Rewards.IsVisible() then return false end
    if key == KEY_ESCAPE then onClose_() end
    return true
end

function Rewards.Build(onClose)
    onClose_ = onClose
    cards_, width_, height_ = {}, -1, -1
    strip_ = UI.Panel { id = "computerRewardsStrip", width = 972, height = 520,
        flexDirection = "row", justifyContent = "center", alignItems = "center", gap = 18 }
    scroll_ = UI.ScrollView { id = "computerRewardsScroll", width = "100%", flexGrow = 1, flexBasis = 0,
        minHeight = 0, scrollX = true, scrollY = false, bounces = false, children = { strip_ } }
    empty_ = Label("computerRewardsEmpty", "此终端暂无可下载资料", 14, C.muted,
        { position = "absolute", top = "45%", left = 0, right = 0, textAlign = "center", visible = false })
    feedback_ = Label("computerDownloadFeedback", "", 10, C.muted,
        { width = "100%", height = 28, textAlign = "center", maxLines = 1 })
    panel_ = UI.Panel { id = "computerRewardsPanel", width = 1000, height = 620,
        borderRadius = 0, borderWidth = 2, borderColor = C.border,
        backgroundGradient = { direction = "to-bottom", from = { 18, 34, 42, 252 }, to = { 10, 25, 33, 252 } },
        boxShadow = { { x = 0, y = 10, blur = 30, color = { 0, 0, 0, 160 } } }, children = {
            UI.Panel { id = "computerRewardsHeader", width = "100%", height = 76, paddingHorizontal = 32,
                backgroundColor = { 56, 74, 82, 65 }, justifyContent = "center",
                children = { Label("computerRewardsTitle", "破译完成，已获取如下权限", 14, C.white) } },
            UI.Panel { width = "100%", flexGrow = 1, flexBasis = 0, minHeight = 0, padding = 12,
                children = { scroll_, empty_ } },
            UI.Panel { position = "absolute", top = -2, left = "37%", width = "26%", height = 4,
                backgroundColor = C.white, pointerEvents = "none" },
            UI.Panel { position = "absolute", bottom = -2, left = "27%", width = "46%", height = 4,
                backgroundColor = C.white, pointerEvents = "none" },
            Button("computerRewardsClose", "×", onClose_, { position = "absolute", top = 4, right = -54,
                width = 44, height = 44, fontSize = 24 }),
        } }
    root_ = UI.Panel { id = "computerRewardsOverlay", position = "absolute", top = 0, left = 0, right = 0, bottom = 0,
        visible = false, pointerEvents = "auto", children = {
            UI.SafeAreaView { width = "100%", height = "100%", alignItems = "center", justifyContent = "center", gap = 6,
                children = { panel_, feedback_ } },
        } }
    return root_
end

return Rewards
