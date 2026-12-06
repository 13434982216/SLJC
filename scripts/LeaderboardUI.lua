-- 财富榜页面：按信用点余额排序，展示全服玩家与自己的排名。
-- 只做渲染与交互，余额同步与榜单读取交给 LeaderboardService。
local UI = require("urhox-libs/UI")
local Inventory = require("TradeInventory")
local Money = require("DeploymentConfig")
local Service = require("LeaderboardService")
local NicknameService = require("NicknameService")
local NicknameUI = require("NicknameUI")
local ProfileService = require("ProfileService")
local ProfileUI = require("ProfileUI")
local Avatars = require("AvatarCatalog")
local Frames = require("AvatarFrameCatalog")

local Page = {}

-- 榜首专属勋章；加入预加载清单，避免首次打开榜单时才解码。
Page.Images = {
    medal = "image/runner_king_medal.png",
}
for _, frame in ipairs(Frames.List) do
    if frame.path ~= "" then Page.Images[#Page.Images + 1] = frame.path end
end

local C = {
    text = { 236, 242, 240, 255 },
    dim = { 130, 148, 146, 255 },
    faint = { 88, 104, 102, 255 },
    line = { 42, 58, 58, 255 },
    surface = { 20, 28, 30, 255 },
    surfaceHi = { 28, 40, 42, 255 },
    accent = { 86, 226, 178, 255 },
    accentDim = { 46, 120, 96, 255 },
    gold = { 232, 196, 120, 255 },
    warn = { 240, 130, 120, 255 },
}

local MEDALS = {
    { 232, 196, 120, 255 },
    { 200, 210, 214, 255 },
    { 206, 152, 106, 255 },
}

--- 卡片头像统一按「内圈头像 + 外圈框」两层更新：有框时头像收小到框内。
---@param card { avatarImg: Panel, frameImg: Panel }
---@param avatarId string?
---@param frameId string?
function Page.ApplyAvatarVisual(card, avatarId, frameId)
    local framePath = Frames.PathOf(frameId)
    local hasFrame = framePath ~= ""
    local inner = hasFrame and 42 or 52
    card.avatarImg:SetStyle({ width = inner, height = inner, borderRadius = inner / 2,
        backgroundImage = Avatars.PathOf(avatarId), borderColor = Avatars.ColorOf(avatarId) })
    card.frameImg:SetStyle({ backgroundImage = framePath })
    card.frameImg:SetVisible(hasFrame)
end

---@type Panel?
local root_ = nil
---@type Panel?
local list_ = nil
---@type Panel?
local cardsWrap_ = nil
---@type Panel?
local listHeader_ = nil
---@type Toggle?
local viewToggle_ = nil
---@type Label?
local feedback_ = nil
---@type Label?
local myRank_ = nil
---@type Label?
local myBalance_ = nil
---@type Label?
local total_ = nil
---@type Panel?
local myTitleRow_ = nil

---@type LeaderboardRow[]
local rows_ = {}
---@type LeaderboardCard[]
local cards_ = {}
local onBack_ = function() end
local loading_ = false
local loaded_ = false
local pendingReload_ = false
local selfIndex_ = nil
local layoutKey_ = ""
local scroll_ = nil

local cardMode_ = true

---@class LeaderboardRow
---@field rank Label
---@field name Label
---@field money Label
---@field medal Panel
---@field titleBadge Label
---@field bar Panel
---@field row Panel
---@field wrap Panel
---@field entry LeaderboardEntry?

---@class LeaderboardCard
---@field card Panel
---@field avatar Panel
---@field rank Label
---@field name Label
---@field money Label
---@field bar Panel
---@field entry LeaderboardEntry?

local function Text(id, text, size, color, props)
    local p = props or {}
    p.id, p.text, p.fontSize, p.fontColor = id, text, size, color or C.text
    return UI.Label(p)
end

function Page.IsVisible()
    return root_ ~= nil and root_:IsVisible()
end

-- ============================================================================
-- 渲染
-- ============================================================================

local Load

local function OpenEntryProfile(entry, rank)
    if not entry then return end
    ProfileUI.Show({ userId = entry.userId, nickname = entry.nickname, balance = entry.balance,
        avatar = entry.avatar, frame = entry.frame, profile = entry.profile,
        isMe = entry.isMe, rank = rank })
end

local function ApplyViewMode()
    if cardsWrap_ then cardsWrap_:SetVisible(cardMode_) end
    if list_ then list_:SetVisible(not cardMode_) end
    if listHeader_ then listHeader_:SetVisible(not cardMode_) end
    if viewToggle_ then viewToggle_:SetValue(not cardMode_) end
end

local function RatioOf(balance, maxBalance)
    -- 云端脏值可能让比例算出 inf/nan，进而在 UI 样式里产生巨大宽度撑爆布局，
    -- 这里把比例夹在合理区间，异常一律按最小宽度处理。
    local ratio = maxBalance > 0 and balance / maxBalance or 0
    if ratio ~= ratio or ratio == math.huge or ratio < 0 then ratio = 0 end
    return math.min(1, ratio)
end

local function ApplyResult(result)
    loaded_ = true
    loading_ = false
    selfIndex_ = nil
    if total_ then total_:SetText(tostring(result.total or 0)) end
    -- 余额以本地权威值展示，未同步时也不会落后于实际账户。
    if myBalance_ then myBalance_:SetText(Money.FormatMoney(Inventory:GetBalance())) end
    if myRank_ then
        if result.myRank then
            myRank_:SetText("#" .. tostring(result.myRank))
            myRank_:SetFontColor(C.gold)
        else
            myRank_:SetText("未上榜")
            myRank_:SetFontColor(C.faint)
        end
    end
    if myTitleRow_ then myTitleRow_:SetVisible(result.myRank == 1) end
    if feedback_ then
        feedback_:SetText(#result.entries > 0 and "榜首获得「跑刀王」称号 · 榜单每局结束自动更新"
            or "榜单暂无数据，完成一局行动后即可上榜")
        feedback_:SetFontColor(#result.entries > 0 and C.dim or C.faint)
    end
    local maxBalance = 1
    for _, item in ipairs(result.entries) do
        if item.balance > maxBalance then maxBalance = item.balance end
    end
    for index, row in ipairs(rows_) do
        local entry = result.entries[index]
        row.entry = entry
        if entry then
            -- 名次按行号显示：entries 已在 Service 里按清洗后的余额重排，
            -- 不能再依赖云端原始顺序。
            local rank = index
            row.wrap:SetVisible(true)
            if entry.isMe then selfIndex_ = index end
            -- 榜首佩戴「跑刀王」称号与专属勋章，排名变化时随名次自动转移。
            row.medal:SetVisible(rank == 1)
            row.titleBadge:SetVisible(rank == 1)
            local color = MEDALS[rank] or (entry.isMe and C.accent or C.dim)
            row.rank:SetText(tostring(rank))
            row.rank:SetFontColor(color)
            row.name:SetText(entry.nickname .. (entry.isMe and "  (我)" or ""))
            row.name:SetFontColor(entry.isMe and C.accent or C.text)
            row.money:SetText(Money.FormatMoney(entry.balance))
            row.money:SetFontColor(rank <= 3 and C.gold or C.text)
            local ratio = RatioOf(entry.balance, maxBalance)
            row.bar:SetStyle({ width = string.format("%.0f%%", math.max(3, ratio * 100)),
                backgroundColor = entry.isMe and C.accent or (MEDALS[rank] or C.accentDim) })
            row.row:SetStyle({ borderColor = entry.isMe and C.accent or { 0, 0, 0, 0 },
                backgroundColor = entry.isMe and C.surfaceHi or C.surface })
        else
            row.wrap:SetVisible(false)
        end
    end
    for index, card in ipairs(cards_) do
        local entry = result.entries[index]
        card.entry = entry
        if entry then
            local rank = index
            if entry.isMe then selfIndex_ = index end
            card.card:SetVisible(true)
            card.rank:SetText(tostring(rank))
            card.rank:SetFontColor(MEDALS[rank] or (entry.isMe and C.accent or C.dim))
            card.name:SetText(entry.nickname .. (entry.isMe and "（我）" or ""))
            card.name:SetFontColor(entry.isMe and C.accent or C.text)
            card.money:SetText(Money.FormatMoney(entry.balance))
            card.money:SetFontColor(rank <= 3 and C.gold or C.text)
            Page.ApplyAvatarVisual(card, entry.avatar, entry.frame)
            local ratio = RatioOf(entry.balance, maxBalance)
            card.bar:SetStyle({ width = string.format("%.0f%%", math.max(3, ratio * 100)),
                backgroundColor = entry.isMe and C.accent or (MEDALS[rank] or C.accentDim) })
            card.card:SetStyle({ borderColor = entry.isMe and C.accent
                or (rank == 1 and MEDALS[1] or { 0, 0, 0, 0 }),
                backgroundColor = entry.isMe and C.surfaceHi or C.surface })
        else
            card.card:SetVisible(false)
        end
    end
    -- 渲染期间又请求了刷新（例如刚改完昵称），补发一次，避免被 loading 状态吞掉。
    if pendingReload_ then
        pendingReload_ = false
        Load()
    end
end

function Load()
    if loading_ then pendingReload_ = true; return end
    loading_ = true
    if feedback_ then
        feedback_:SetText("正在读取榜单…")
        feedback_:SetFontColor(C.dim)
    end
    Service.Fetch(ApplyResult, function(reason)
        loading_ = false
        if feedback_ then
            feedback_:SetText("榜单读取失败：" .. tostring(reason))
            feedback_:SetFontColor(C.warn)
        end
        if not loaded_ then
            for _, row in ipairs(rows_) do row.wrap:SetVisible(false) end
        end
        if pendingReload_ then
            pendingReload_ = false
            Load()
        end
    end)
end

function Page.Refresh()
    if not root_ then return end
    if Service.IsAvailable() then
        -- 未加载过时主动拉一次；已加载则不重复请求。
        if not loaded_ and not loading_ then Load() end
        return
    end
    -- 离线环境：隐藏空行，只留提示，避免出现一排没有内容的行号。
    if feedback_ then
        feedback_:SetText("云变量不可用，无法读取全服榜单")
        feedback_:SetFontColor(C.warn)
    end
    for _, row in ipairs(rows_) do row.wrap:SetVisible(false) end
end

-- ============================================================================
-- 布局
-- ============================================================================

function Page.UpdateLayout(force)
    if not root_ then return end
    local w, h = UI.GetViewportSize()
    local insets = UI.GetSafeAreaInsets()
    local key = table.concat({ w, h, insets.left, insets.right, insets.top, insets.bottom }, ":")
    if not force and key == layoutKey_ then return end
    layoutKey_ = key
    local compact = h - insets.top - insets.bottom < 640
    local pad = compact and 12 or 20
    local area = root_:FindById("leaderboardContent")
    if area then
        area:SetStyle({ paddingLeft = insets.left + pad, paddingRight = insets.right + pad,
            paddingTop = insets.top + pad, paddingBottom = insets.bottom + pad })
    end
    for _, row in ipairs(rows_) do row.row:SetHeight(compact and 46 or 54) end
    -- 卡片模式按可用宽度自适应列数：宽屏 4 列、平板 3 / 2 列、手机 1 列。
    local inner = w - insets.left - insets.right - pad * 2 - 8
    local columns = inner >= 1080 and 4 or (inner >= 760 and 3 or (inner >= 480 and 2 or 1))
    local cardWidth = math.max(180, math.floor((inner - (columns - 1) * 10) / columns))
    local cardHeight = compact and 82 or 92
    -- 头像容器固定 60，内圈尺寸由是否有头像框在 ApplyAvatarVisual 里决定。
    for _, card in ipairs(cards_) do
        card.card:SetStyle({ width = cardWidth, height = cardHeight })
    end
end

-- ============================================================================
-- 生命周期
-- ============================================================================

function Page.Show()
    if not root_ then return end
    root_:Show()
    if myBalance_ then myBalance_:SetText(Money.FormatMoney(Inventory:GetBalance())) end
    Page.UpdateLayout(true)
    -- 每次打开都拉一次，避免看到上一次会话的旧排名。
    loaded_ = false
    Page.Refresh()
end

function Page.Hide()
    if root_ then root_:Hide() end
    -- 主页挂在榜单之上，榜单收起时一并收起，避免浮在其它页面上。
    ProfileUI.Hide()
end

-- 昵称 / 头像变更后：先就地更新自己那行与卡片，再重拉榜单同步其他玩家。
function Page.OnProfileChanged()
    local nickname = NicknameService.Get()
    local avatar = ProfileService.GetAvatar()
    local index = selfIndex_
    if index then
        local row = rows_[index]
        if row and nickname and nickname ~= "" then row.name:SetText(nickname .. "  (我)") end
        local card = cards_[index]
        if card then
            if nickname and nickname ~= "" then card.name:SetText(nickname .. "（我）") end
            Page.ApplyAvatarVisual(card, avatar, ProfileService.GetFrame())
        end
    end
    loaded_ = false
    if Page.IsVisible() then Load() end
end

function Page.Back()
    Page.Hide()
    onBack_()
end

function Page.HandleKey(key)
    if not Page.IsVisible() then return false end
    if UI.GetTopOverlay() then return true end
    if key == KEY_ESCAPE then Page.Back()
    elseif key == KEY_R then Load() end
    return true
end

function Page.Update()
    if not Page.IsVisible() then return end
    Page.UpdateLayout(false)
end

-- ============================================================================
-- 构建
-- ============================================================================

---@param index number
---@return Panel
local function Row(index)
    local rank = Text("leaderboardRank" .. index, tostring(index), 14, C.dim,
        { width = 30, flexShrink = 0, fontWeight = "bold", textAlign = "center" })
    local name = Text("leaderboardName" .. index, "", 13, C.text,
        { flexShrink = 1, minWidth = 0, maxLines = 1 })
    local money = Text("leaderboardMoney" .. index, "", 14, C.text,
        { flexShrink = 0, fontWeight = "bold", textAlign = "right", minWidth = 96 })
    local medal = UI.Panel { id = "leaderboardMedal" .. index, width = 18, height = 18, flexShrink = 0,
        backgroundImage = Page.Images.medal, backgroundFit = "contain", pointerEvents = "none" }
    local titleBadge = Text("leaderboardTitleBadge" .. index, "跑刀王", 9, C.gold,
        { flexShrink = 0, fontWeight = "bold", height = 18, lineHeight = 1.2, verticalAlign = "middle",
            paddingHorizontal = 5, borderRadius = 2, letterSpacing = 1,
            backgroundColor = { 64, 50, 20, 255 }, borderWidth = 1, borderColor = C.gold })
    medal:Hide()
    titleBadge:Hide()
    -- 名字与称号同组，避免称号被 flexGrow 推到金额列旁边。
    local identity = UI.Panel { id = "leaderboardIdentity" .. index, flexGrow = 1, flexBasis = 0,
        minWidth = 0, flexDirection = "row", alignItems = "center", gap = 8,
        children = { medal, name, titleBadge } }
    local bar = UI.Panel { width = "3%", height = 3, backgroundColor = C.accentDim, borderRadius = 0 }
    local row = UI.Panel { id = "leaderboardRow" .. index, width = "100%", height = 54, paddingHorizontal = 12,
        flexShrink = 0, flexDirection = "row", alignItems = "center", gap = 12,
        backgroundColor = C.surface, borderWidth = 1, borderColor = { 0, 0, 0, 0 },
        onClick = function(_, event)
            if event and not event:IsPrimaryAction() then return end
            local entry = rows_[index] and rows_[index].entry
            if entry then OpenEntryProfile(entry, index) end
        end, children = {
            rank, identity, money,
        } }
    -- 进度条贴在行底部，直观反映与榜首的差距。
    local wrap = UI.Panel { id = "leaderboardWrap" .. index, width = "100%", flexShrink = 0,
        children = { row, bar } }
    bar:SetStyle({ position = "absolute", left = 0, bottom = 0 })
    rows_[index] = { row = row, wrap = wrap, rank = rank, name = name, money = money,
        medal = medal, titleBadge = titleBadge, bar = bar }
    return wrap
end

-- 卡片模式：头像 + 昵称 + 余额 + 与榜首差距条，点击打开玩家主页。
---@param index number
---@return Panel
local function Card(index)
    local avatarImg = UI.Panel { id = "leaderboardCardAvatar" .. index, width = 52, height = 52,
        borderRadius = 26, flexShrink = 0, backgroundImage = Avatars.PathOf(nil), backgroundFit = "cover",
        borderWidth = 2, borderColor = C.line, pointerEvents = "none" }
    local frameImg = UI.Panel { id = "leaderboardCardFrame" .. index, position = "absolute",
        left = 0, top = 0, width = 60, height = 60, backgroundImage = "", backgroundFit = "contain",
        pointerEvents = "none", visible = false }
    local avatar = UI.Panel { width = 60, height = 60, flexShrink = 0, justifyContent = "center",
        alignItems = "center", pointerEvents = "none", children = { avatarImg, frameImg } }
    local rank = Text("leaderboardCardRank" .. index, tostring(index), 15, C.dim,
        { flexShrink = 0, fontWeight = "bold" })
    local name = Text("leaderboardCardName" .. index, "", 13, C.text,
        { flexShrink = 1, minWidth = 0, maxLines = 1 })
    local money = Text("leaderboardCardMoney" .. index, "", 16, C.text,
        { fontWeight = "bold", maxLines = 1 })
    local bar = UI.Panel { width = "3%", height = 3, backgroundColor = C.accentDim }
    local card = UI.Panel { id = "leaderboardCard" .. index, width = 220, height = 92, flexShrink = 0,
        padding = 10, gap = 10, flexDirection = "row", alignItems = "center",
        borderWidth = 1, borderColor = { 0, 0, 0, 0 }, backgroundColor = C.surface,
        onClick = function(_, event)
            if event and not event:IsPrimaryAction() then return end
            local entry = cards_[index] and cards_[index].entry
            if entry then OpenEntryProfile(entry, index) end
        end, children = {
            avatar,
            UI.Panel { flexGrow = 1, flexBasis = 0, minWidth = 0, gap = 4, children = {
                UI.Panel { width = "100%", flexDirection = "row", alignItems = "center", gap = 8,
                    children = { rank, name } },
                money,
                bar,
            } },
        } }
    cards_[index] = { card = card, avatar = avatar, avatarImg = avatarImg, frameImg = frameImg,
        rank = rank, name = name, money = money, bar = bar }
    return card
end

function Page.Build(onBack)
    onBack_ = onBack
    rows_, cards_ = {}, {}
    loading_, loaded_, pendingReload_, selfIndex_, layoutKey_ = false, false, false, nil, ""
    cardMode_ = true

    feedback_ = Text("leaderboardFeedback", "", 10, C.dim,
        { width = "100%", whiteSpace = "normal", maxLines = 2, height = 26, flexShrink = 0 })

    myRank_ = Text("leaderboardMyRank", "--", 24, C.gold,
        { fontWeight = "bold", height = 30, lineHeight = 1.1, verticalAlign = "middle" })
    myBalance_ = Text("leaderboardMyBalance", "0", 18, C.text,
        { fontWeight = "bold", height = 24, verticalAlign = "middle" })
    total_ = Text("leaderboardTotal", "0", 16, C.dim, { fontWeight = "bold" })
    -- 只有当前榜首才在摘要卡展示称号，其余玩家保持隐藏。
    myTitleRow_ = UI.Panel { id = "leaderboardMyTitle", flexDirection = "row", alignItems = "center",
        gap = 5, height = 18, visible = false, children = {
            UI.Panel { width = 16, height = 16, flexShrink = 0, backgroundImage = Page.Images.medal,
                backgroundFit = "contain", pointerEvents = "none" },
            Text(nil, "跑刀王", 9, C.gold, { fontWeight = "bold", letterSpacing = 1 }),
        } }

    viewToggle_ = UI.Toggle { id = "leaderboardViewToggle", label = "列表模式", value = not cardMode_,
        labelFontSize = 10, trackWidth = 38, trackHeight = 20, thumbSize = 16, gap = 6,
        labelTextColor = C.dim, flexShrink = 0,
        trackBg = { 31, 51, 54, 255 }, trackBorderColor = C.line,
        thumbColor = { 206, 220, 216, 255 }, trackCheckedBgColor = C.accent,
        thumbCheckedColor = { 8, 30, 26, 255 },
        onChange = function(_, value)
            cardMode_ = value ~= true
            ApplyViewMode()
            Page.UpdateLayout(true)
        end }
    local header = UI.Panel { id = "leaderboardHeader", width = "100%", height = 60, flexShrink = 0,
        flexDirection = "row", alignItems = "center", gap = 14, children = {
        UI.Button { id = "leaderboardBack", text = "‹", variant = "secondary",
            width = 36, height = 36, fontSize = 18, borderRadius = 0, boxShadow = false,
            borderWidth = 1, borderColor = C.line, backgroundColor = C.surface,
            hoverBackgroundColor = C.surfaceHi, pressedBackgroundColor = { 14, 20, 21, 255 },
            textColor = C.dim, flexShrink = 0,
            onClick = function(_, event)
                if event and not event:IsPrimaryAction() then return end
                Page.Back()
            end },
        UI.Panel { flexGrow = 1, flexBasis = 0, minWidth = 0, gap = 2, children = {
            Text("leaderboardTitle", "财富榜", 22, C.text,
                { fontWeight = "bold", letterSpacing = 4, height = 36, lineHeight = 1.1, verticalAlign = "middle" }),
            Text("leaderboardSubtitle",
                "CREDIT LEADERBOARD / 全服信用点排行 · 本周 " .. Service.WeekRangeText() .. " 重置",
                8, C.faint, { letterSpacing = 2, height = 14 }),
        } },
        viewToggle_,
        UI.Button { id = "leaderboardNickname", text = "修改昵称", variant = "secondary",
            width = 96, height = 34, fontSize = 10, borderRadius = 0, boxShadow = false,
            borderWidth = 1, borderColor = C.line, backgroundColor = C.surface,
            hoverBackgroundColor = C.surfaceHi, pressedBackgroundColor = { 14, 20, 21, 255 },
            textColor = C.text, flexShrink = 0,
            onClick = function(_, event)
                if event and not event:IsPrimaryAction() then return end
                NicknameUI.Open(false, function(ok, message)
                    if ok then
                        UI.Toast.Show(message or "昵称已更新", { variant = "success" })
                        Page.OnProfileChanged()
                    end
                end)
            end },
        UI.Button { id = "leaderboardProfile", text = "我的主页", variant = "secondary",
            width = 84, height = 34, fontSize = 10, borderRadius = 0, boxShadow = false,
            borderWidth = 1, borderColor = C.accentDim, backgroundColor = { 18, 30, 28, 255 },
            hoverBackgroundColor = { 30, 52, 48, 255 }, pressedBackgroundColor = { 14, 24, 22, 255 },
            textColor = C.accent, flexShrink = 0,
            onClick = function(_, event)
                if event and not event:IsPrimaryAction() then return end
                ProfileUI.Show(nil)
            end },
        UI.Button { id = "leaderboardRefresh", text = "刷新", variant = "secondary",
            width = 74, height = 34, fontSize = 10, borderRadius = 0, boxShadow = false,
            borderWidth = 1, borderColor = C.accentDim, backgroundColor = { 18, 30, 28, 255 },
            hoverBackgroundColor = { 30, 52, 48, 255 }, pressedBackgroundColor = { 14, 24, 22, 255 },
            textColor = C.accent, flexShrink = 0,
            onClick = function(_, event)
                if event and not event:IsPrimaryAction() then return end
                Load()
            end },
    } }

    local summary = UI.Panel { id = "leaderboardSummary", width = "100%", flexShrink = 0,
        flexDirection = "row", gap = 12, children = {
        UI.Panel { flexGrow = 1, flexBasis = 0, padding = 14, gap = 2, borderWidth = 1, borderColor = C.line,
            backgroundColor = C.surface, children = {
            Text(nil, "我的排名", 9, C.faint),
            myRank_,
            myTitleRow_,
        } },
        UI.Panel { flexGrow = 1, flexBasis = 0, padding = 14, gap = 2, borderWidth = 1, borderColor = C.line,
            backgroundColor = C.surface, children = {
            Text(nil, "当前余额", 9, C.faint),
            myBalance_,
            Text(nil, "信用点", 8, C.dim),
        } },
        UI.Panel { flexGrow = 1, flexBasis = 0, padding = 14, gap = 2, borderWidth = 1, borderColor = C.line,
            backgroundColor = C.surface, children = {
            Text(nil, "上榜人数", 9, C.faint),
            total_,
        } },
    } }

    local items = {}
    for i = 1, 30 do
        items[i] = Row(i)
        rows_[i].wrap:Hide()
    end
    list_ = UI.Panel { id = "leaderboardList", width = "100%", gap = 6, flexShrink = 0, children = items }

    local cardItems = {}
    for i = 1, 30 do
        cardItems[i] = Card(i)
        cards_[i].card:Hide()
    end
    cardsWrap_ = UI.Panel { id = "leaderboardCards", width = "100%", flexShrink = 0,
        flexDirection = "row", flexWrap = "wrap", gap = 10, children = cardItems }

    scroll_ = UI.ScrollView { id = "leaderboardScroll", width = "100%", flexGrow = 1, flexBasis = 0,
        flexShrink = 1, minHeight = 0, scrollY = true, scrollX = false, bounces = false,
        showScrollbar = true, children = { UI.Panel { id = "leaderboardScrollContent",
            width = "100%", minHeight = "100%", paddingRight = 8, gap = 6, flexShrink = 0,
            children = { cardsWrap_, list_ } } } }

    listHeader_ = UI.Panel { id = "leaderboardListHeader", width = "100%", flexDirection = "row",
        paddingHorizontal = 12, gap = 12, flexShrink = 0, children = {
            Text(nil, "#", 9, C.faint, { width = 30, textAlign = "center" }),
            Text(nil, "玩家", 9, C.faint, { flexGrow = 1, flexBasis = 0 }),
            Text(nil, "信用点余额", 9, C.faint, { minWidth = 96, textAlign = "right" }),
        } }

    root_ = UI.Panel { id = "leaderboardScreen", position = "absolute", left = 0, top = 0, right = 0, bottom = 0,
        visible = false, zIndex = 115, pointerEvents = "auto", backgroundColor = { 11, 16, 17, 255 },
        children = {
            UI.SafeAreaView { id = "leaderboardSafeArea", edges = "none", width = "100%", height = "100%",
                children = {
                UI.Panel { id = "leaderboardContent", width = "100%", flexGrow = 1, flexBasis = 0, minHeight = 0,
                    padding = 20, gap = 14, children = {
                    header,
                    summary,
                    listHeader_,
                    scroll_,
                    feedback_,
                } },
            } },
        } }

    ApplyViewMode()
    Page.UpdateLayout(true)
    print("[财富榜] 页面已创建：默认卡片模式，可切换列表")
    -- 跨周后榜单换成新键：清掉已加载标记并立即重拉，打开着也不会残留上周名次。
    Service.OnWeekChange(function()
        loaded_ = false
        if root_ then
            local subtitle = root_:FindById("leaderboardSubtitle") --[[@as Label?]]
            if subtitle then
                subtitle:SetText("CREDIT LEADERBOARD / 全服信用点排行 · 本周 "
                    .. Service.WeekRangeText() .. " 重置")
            end
            if root_:IsVisible() then Load() end
        end
    end)
    return root_
end

return Page
