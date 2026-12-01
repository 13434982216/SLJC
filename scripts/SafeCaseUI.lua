-- 每日安全箱：左侧当前装备展示 + 右侧分级列表的双栏布局。
-- 页面只做渲染与交互，领取与广告事务交给 SafeCaseService。
local UI = require("urhox-libs/UI")
local Inventory = require("TradeInventory")
local Config = require("SafeCaseConfig")
local Service = require("SafeCaseService")

local Page = {}

-- ============================================================================
-- 配色：深色底 + 单色强调，避免多色卡片互相抢眼
-- ============================================================================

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
    trackBg = { 34, 46, 46, 255 },
}

-- ============================================================================
-- 模块状态
-- ============================================================================

---@type Panel?
local root_ = nil
---@type Panel?
local list_ = nil
---@type Panel?
local detailImage_ = nil
---@type Label?
local detailName_ = nil
---@type Label?
local detailTag_ = nil
---@type Label?
local detailSlots_ = nil
---@type Label?
local detailGrid_ = nil
---@type Label?
local feedback_ = nil
---@type Label?
local countdown_ = nil
---@type Label?
local storage_ = nil
---@type Panel?
local detailCard_ = nil
---@type Panel?
local summary_ = nil

---@class SafeCaseRow
---@field row Panel
---@field level Label
---@field name Label
---@field status Label
---@field bar ProgressBar
---@field action Button
---@field dot Panel

---@type SafeCaseRow[]
local rows_ = {}
local onBack_ = function() end
local selected_ = 1
local revision_ = -1
local layoutKey_ = ""
local lastSecond_, lastBusy_, lastStorage_ = -1, false, ""

local function Text(id, text, size, color, props)
    local p = props or {}
    p.id, p.text, p.fontSize, p.fontColor = id, text, size, color or C.text
    return UI.Label(p)
end

--- 规则条目：短横线 + 说明文字。
---@param text string
---@param color number[]
---@return Panel
local function Rule(text, color)
    return UI.Panel { width = "100%", flexDirection = "row", alignItems = "flex-start", gap = 8,
        flexShrink = 0, children = {
        UI.Panel { width = 10, height = 1, backgroundColor = color, marginTop = 8, flexShrink = 0 },
        Text(nil, text, 10, color, { flexGrow = 1, flexBasis = 0, minWidth = 0,
            whiteSpace = "normal", maxLines = 2 }),
    } }
end

-- ============================================================================
-- 状态渲染
-- ============================================================================

function Page.IsVisible()
    return root_ ~= nil and root_:IsVisible()
end

--- 当前进度下按钮应显示的文案。
---@param tier SafeCaseTier
---@param active boolean
---@param watched number
---@return string
local function ActionText(tier, active, watched)
    if active then return "有效期内" end
    if tier.ads == 0 then return "免费领取" end
    if watched >= tier.ads then return "立即领取" end
    return string.format("看广告 +1  %d/%d", watched, tier.ads)
end

-- 把剩余秒数格式化为 HH:MM:SS。
---@param seconds number
---@return string
local function Clock(seconds)
    seconds = math.max(0, math.floor(seconds))
    return string.format("%02d:%02d:%02d", math.floor(seconds / 3600), math.floor(seconds / 60) % 60, seconds % 60)
end

--- 右侧进度说明。
---@param tier SafeCaseTier
---@param active boolean
---@param watched number
---@param remaining number
---@return string
local function StatusText(tier, active, watched, remaining)
    if active then return "剩余 " .. Clock(remaining) end
    if tier.ads == 0 then return "未领取 · 可立即获取" end
    if watched >= tier.ads then return "广告已完成 · 可领取" end
    return string.format("广告进度 %d / %d", watched, tier.ads)
end

--- 把当前选中的等级同步到左侧展示区。
---@param current TradeItem?
local function RefreshDetail(current)
    local level = math.min(math.max(1, selected_), Config.Count())
    local tier = Config.Tiers[level]
    if not tier or not detailCard_ then return end
    local active = current ~= nil and current.id == tier.id
    detailCard_:SetStyle({ borderColor = active and C.accent or C.line,
        borderTopWidth = active and 2 or 1, borderTopColor = active and C.accent or C.line })
    if detailImage_ then detailImage_:SetBackgroundImage(tier.image) end
    if detailName_ then detailName_:SetText(tier.name) end
    if detailTag_ then detailTag_:SetText(tier.tag) end
    if detailSlots_ then detailSlots_:SetText(tostring(tier.slots)) end
    if detailGrid_ then
        detailGrid_:SetText(string.format("%d × %d 收纳区", tier.columns, tier.rows))
    end
end

function Page.Refresh()
    if not root_ then return end
    local state = Inventory:GetDailySafe()
    local current = Inventory:GetEquipped("safe")
    if storage_ then storage_:SetText(Service.GetStorageMessage()) end
    local now = Config.Now()
    -- 顶部倒计时显示最近一次到期的箱体，各级独立计时。
    local nearest = 0
    for level = 1, Config.Count() do
        local remaining = Inventory:GetSafeRemaining(level, now)
        if remaining > 0 and (nearest == 0 or remaining < nearest) then nearest = remaining end
    end
    if countdown_ then countdown_:SetText(nearest > 0 and Clock(nearest) or "--:--:--") end

    for level, row in ipairs(rows_) do
        local tier = Config.Tiers[level]
        local remaining = Inventory:GetSafeRemaining(level, now)
        local active = remaining > 0
        local watched = state.ads[level]
        local equipped = current ~= nil and current.id == tier.id
        local picked = level == selected_
        -- 选中行高亮左边框，装备中行点亮状态点，两者独立表达。
        row.row:SetStyle({
            backgroundColor = picked and C.surfaceHi or C.surface,
            borderLeftWidth = 2,
            borderLeftColor = picked and C.accent or (equipped and C.accentDim or C.line),
            borderColor = picked and C.line or { 0, 0, 0, 0 },
        })
        row.dot:SetBackgroundColor(equipped and C.accent or (active and C.faint or C.line))
        row.level:SetFontColor(picked and C.accent or C.faint)
        row.name:SetFontColor(active and C.dim or C.text)
        row.status:SetText(StatusText(tier, active, watched, remaining))
        row.status:SetFontColor(active and C.faint or (watched >= tier.ads and C.accent or C.dim))
        row.bar:SetValue(tier.ads == 0 and (active and 1 or 0) or watched / tier.ads)
        row.action:SetText(ActionText(tier, active, watched))
        row.action:SetDisabled(active or Service.IsBusy())
        row.action:SetStyle({
            borderColor = active and C.line or (watched >= tier.ads or tier.ads == 0) and C.accent or C.accentDim,
            textColor = active and C.faint or (watched >= tier.ads or tier.ads == 0) and C.accent or C.dim,
        })
    end
    RefreshDetail(current)
    revision_ = Inventory:GetRevision()
    lastSecond_, lastBusy_, lastStorage_ = Config.Now(), Service.IsBusy(), Service.GetStorageMessage()
end

---@param level number
function Page.Select(level)
    if selected_ == level then return end
    selected_ = level
    Page.Refresh()
end

---@param level number
function Page.Activate(level)
    if Service.IsBusy() then return end
    selected_ = level
    Service.Activate(level)
    Page.Refresh()
end

-- ============================================================================
-- 布局：宽屏双栏，窄屏上下堆叠
-- ============================================================================

function Page.UpdateLayout(force)
    if not root_ or not list_ then return end
    local w, h = UI.GetViewportSize()
    local insets = UI.GetSafeAreaInsets()
    local host = sdk --[[@as {GetNativeExitMenuRect: (fun(self: table): {left: number, top: number, right: number, bottom: number}?)?}?]]
    local menu = host and host.GetNativeExitMenuRect and host:GetNativeExitMenuRect() or nil
    local left, right = insets.left, insets.right
    -- 部分横屏宿主未上报刘海 inset；有胶囊时至少留出黑色刘海条的宽度。
    if menu and w / h >= 1.8 then
        local notch = 44 / UI.GetScale()
        left, right = math.max(left, notch), math.max(right, notch)
    end
    local key = table.concat({ w, h, left, right, insets.top, insets.bottom,
        menu and menu.left or 1, menu and menu.bottom or 0, selected_ }, ":")
    if not force and key == layoutKey_ then return end
    layoutKey_ = key

    local usableH = math.max(1, h - insets.top - insets.bottom)
    local compact = usableH < 640
    local pad = compact and 12 or 20
    local gap = compact and 10 or 14
    local headerH = compact and 48 or 60
    local footerH = compact and 22 or 26
    -- 左右分栏阈值：够宽才并排，否则把展示区折到列表上方。
    local detailW = compact and 220 or 280
    local sideBySide = (w - left - right - pad * 2) >= detailW + 380 + gap

    local area = root_:FindById("safeCaseContent")
    if area then
        area:SetStyle({ paddingLeft = left + pad, paddingRight = right + pad,
            paddingTop = insets.top + pad, paddingBottom = insets.bottom + pad, gap = gap })
    end
    local header = root_:FindById("safeCaseHeader")
    -- 仅页头横向避让胶囊，避免整页让出胶囊高度。
    local reserve = menu and math.max(0, w - menu.left * w - right - pad + 12) or 0
    if header then header:SetStyle({ height = headerH, paddingRight = reserve }) end
    local title = root_:FindById("safeCaseTitle") --[[@as Label?]]
    if title then
        title:SetStyle({ fontSize = compact and 17 or (w < 700 and 19 or 22),
            height = compact and 30 or 36, lineHeight = 1.1, verticalAlign = "middle" })
    end
    local body = root_:FindById("safeCaseBody")
    if body then
        body:SetStyle({ flexDirection = sideBySide and "row" or "column", gap = gap })
    end
    local detail = root_:FindById("safeCaseDetail")
    if detail then
        detail:SetStyle({ width = sideBySide and detailW or "100%",
            height = sideBySide and "100%" or (compact and 92 or 118) })
    end
    if detailImage_ then
        -- 双栏时图片吃掉剩余高度，让箱体图在左栏里居中放大。
        detailImage_:SetStyle(sideBySide and { height = nil, flexGrow = 1, flexBasis = 0, minHeight = 80 }
            or { height = compact and 56 or 74, flexGrow = 0 })
    end
    local detailText = root_:FindById("safeCaseDetailText")
    if detailText then detailText:SetStyle({ display = sideBySide and "flex" or "none" }) end
    if feedback_ then feedback_:SetHeight(footerH) end
    if countdown_ then countdown_:SetFontSize(compact and 14 or 16) end
    if storage_ then storage_:SetVisible(not compact) end
    if detailSlots_ then detailSlots_:SetStyle({ fontSize = compact and 22 or 30 }) end

    -- 行高固定，剩余高度由规则面板吸收，避免行被拉成松散大块。
    local rowH = compact and 52 or 60
    for _, row in ipairs(rows_) do
        row.row:SetStyle({ height = rowH })
        row.level:SetFontSize(compact and 9 or 10)
        row.name:SetStyle({ fontSize = compact and 12 or 14 })
        row.status:SetStyle({ fontSize = compact and 9 or 10 })
        row.action:SetStyle({ width = compact and 88 or 108, height = compact and 32 or 36,
            fontSize = compact and 10 or 11 })
    end
    local scroll = root_:FindById("safeCaseScroll") --[[@as ScrollView?]]
    if scroll then scroll:SetScroll(0, 0) end
    print(string.format("[安全箱] 布局 %.0f×%.0f %s，%d 行", w, h,
        sideBySide and "双栏" or "堆叠", #rows_))
end

-- ============================================================================
-- 生命周期
-- ============================================================================

function Page.Show()
    if not root_ then return end
    root_:Show()
    if feedback_ then
        feedback_:SetText("各等级广告次数独立累计，领取后有效期 24 小时，到期需重新领取")
        feedback_:SetFontColor(C.dim)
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
    -- SDK 广告浮层接管输入时，不能让隐藏在其下的页面响应返回或领取按键。
    if UI.GetTopOverlay() then return true end
    if key == KEY_ESCAPE then
        Page.Back()
    elseif key == KEY_UP then
        Page.Select(math.max(1, selected_ - 1))
    elseif key == KEY_DOWN then
        Page.Select(math.min(Config.Count(), selected_ + 1))
    elseif key == KEY_SPACE or key == KEY_RETURN then
        Page.Activate(selected_)
    end
    return true
end

function Page.Update()
    if not Page.IsVisible() then return end
    Page.UpdateLayout(false)
    -- 倒计时每秒刷新；权益或广告锁变化时立即刷新，不逐帧使布局失效。
    if revision_ ~= Inventory:GetRevision() or lastSecond_ ~= Config.Now()
        or lastBusy_ ~= Service.IsBusy() or lastStorage_ ~= Service.GetStorageMessage() then
        Page.Refresh()
    end
end

-- ============================================================================
-- 构建
-- ============================================================================

--- 一个等级行：状态点 + 等级/名称/进度 + 进度条 + 操作按钮。
---@param level number
---@return Panel
local function Row(level)
    local tier = Config.Tiers[level]
    local dot = UI.Panel { width = 6, height = 6, borderRadius = 3, backgroundColor = C.line, flexShrink = 0 }
    local levelLabel = Text("safeCaseLv" .. level, string.format("%02d", level), 10, C.faint,
        { width = 22, flexShrink = 0, fontWeight = "bold", letterSpacing = 1 })
    local name = Text("safeCaseName" .. level, tier.name, 14, C.text,
        { flexGrow = 1, flexBasis = 0, minWidth = 0, maxLines = 1, fontWeight = "bold" })
    local status = Text("safeCaseStatus" .. level, "", 10, C.dim,
        { flexGrow = 1, flexBasis = 0, minWidth = 0, maxLines = 1 })
    local bar = UI.ProgressBar { id = "safeCaseBar" .. level, width = "100%", height = 3,
        value = 0, max = 1, fillColor = C.accent, backgroundColor = C.trackBg, borderRadius = 0, flexShrink = 0 }
    local action = UI.Button { id = "safeCaseClaim" .. level, text = "", variant = "secondary",
        width = 108, height = 36, fontSize = 11, borderRadius = 0, boxShadow = false,
        borderWidth = 1, borderColor = C.accentDim, backgroundColor = { 18, 30, 28, 255 },
        hoverBackgroundColor = { 30, 52, 48, 255 }, pressedBackgroundColor = { 14, 24, 22, 255 },
        disabledBackgroundColor = { 22, 28, 28, 255 }, disabledTextColor = C.faint, textColor = C.accent,
        flexShrink = 0,
        onClick = function(_, event)
            if event and not event:IsPrimaryAction() then return end
            Page.Activate(level)
        end }

    local row = UI.Panel { id = "safeCaseRow" .. level, width = "100%", height = 60, paddingHorizontal = 12,
        flexShrink = 0, flexDirection = "row", alignItems = "center", gap = 10,
        backgroundColor = C.surface, borderWidth = 1, borderColor = { 0, 0, 0, 0 },
        borderLeftWidth = 2, borderLeftColor = C.line,
        onClick = function(_, event)
            if event and not event:IsPrimaryAction() then return end
            Page.Select(level)
        end,
        children = {
            dot, levelLabel,
            UI.Panel { flexGrow = 1, flexBasis = 0, minWidth = 0, gap = 3, children = {
                UI.Panel { flexDirection = "row", alignItems = "center", gap = 8, children = { name, status } },
                bar,
            } },
            action,
        } }

    rows_[level] = { row = row, level = levelLabel, name = name, status = status,
        bar = bar, action = action, dot = dot }
    return row
end

function Page.Build(onBack)
    onBack_ = onBack
    rows_, revision_, layoutKey_, selected_ = {}, -1, "", 1

    feedback_ = Text("safeCaseFeedback", "", 10, C.dim,
        { width = "100%", whiteSpace = "normal", maxLines = 2, height = 26, flexShrink = 0 })
    countdown_ = Text("safeCaseCountdown", "00:00:00", 16, C.gold,
        { fontWeight = "bold", letterSpacing = 1, height = 22, lineHeight = 1.1, verticalAlign = "middle" })
    storage_ = Text("safeCaseStorage", "本地保存", 9, C.faint, { height = 14, maxLines = 1 })

    -- 左栏：当前选中箱体的大图与参数。
    detailImage_ = UI.Panel { width = "100%", height = 150, backgroundFit = "contain",
        pointerEvents = "none", flexShrink = 0 }
    detailName_ = Text("safeCaseDetailName", "", 17, C.text,
        { width = "100%", maxLines = 1, fontWeight = "bold" })
    detailTag_ = Text("safeCaseDetailTag", "", 10, C.dim, { width = "100%", maxLines = 1 })
    detailSlots_ = Text("safeCaseDetailSlots", "0", 30, C.accent,
        { fontWeight = "bold", lineHeight = 1.0, height = 34, verticalAlign = "middle" })
    detailGrid_ = Text("safeCaseDetailGrid", "", 9, C.faint, { width = "100%", maxLines = 1 })
    detailCard_ = UI.Panel { id = "safeCaseDetail", width = 280, height = "100%", flexShrink = 0,
        padding = 16, gap = 8, borderWidth = 1, borderColor = C.line, borderTopWidth = 1,
        backgroundColor = C.surface, justifyContent = "center", children = {
            detailImage_,
            UI.Panel { id = "safeCaseDetailText", flexDirection = "column", gap = 2, flexShrink = 0,
                children = {
                detailName_, detailTag_,
                UI.Panel { flexDirection = "row", alignItems = "flex-end", gap = 6, children = {
                    detailSlots_, Text(nil, "格", 11, C.dim, { height = 20 }) } },
                detailGrid_,
            } },
        } }

    -- 右栏：等级列表 + 领取规则汇总。
    list_ = UI.Panel { id = "safeCaseList", width = "100%", gap = 8, flexShrink = 0,
        children = { Row(1), Row(2), Row(3), Row(4) } }

    summary_ = UI.Panel { id = "safeCaseSummary", width = "100%", flexGrow = 1, flexBasis = 0,
        minHeight = 0, flexShrink = 1, padding = 16, gap = 10, borderWidth = 1, borderColor = C.line,
        backgroundColor = C.surface, justifyContent = "center", children = {
            Text(nil, "领取规则", 11, C.text, { fontWeight = "bold", height = 18, letterSpacing = 1 }),
            Rule("广告次数按等级独立累计，互不占用", C.dim),
            Rule("完整观看才计次；提前关闭不计入进度", C.dim),
            Rule("有效期从领取时刻起算 24 小时，到期后可再次领取", C.gold),
            Rule("到期箱内物资自动回库，数量与信用点不会丢失", C.gold),
        } }

    -- 滚动内容至少撑满视口，规则面板再吃掉剩余高度，窄屏时随列表一起滚动。
    local scroll = UI.ScrollView { id = "safeCaseScroll", width = "100%", flexGrow = 1, flexBasis = 0,
        flexShrink = 1, minHeight = 0, scrollY = true, scrollX = false, bounces = false,
        showScrollbar = true, children = { UI.Panel { id = "safeCaseScrollContent",
            width = "100%", minHeight = "100%", paddingRight = 8, gap = 8, flexShrink = 0,
            children = { list_, summary_ } } } }

    local body = UI.Panel { id = "safeCaseBody", width = "100%", flexGrow = 1, flexBasis = 0,
        minHeight = 0, flexDirection = "row", gap = 14, children = { detailCard_, scroll } }

    root_ = UI.Panel { id = "safeCaseScreen", position = "absolute", left = 0, top = 0, right = 0, bottom = 0,
        visible = false, zIndex = 110, pointerEvents = "auto", backgroundColor = { 11, 16, 17, 255 },
        children = {
            UI.SafeAreaView { id = "safeCaseSafeArea", edges = "none", width = "100%", height = "100%",
                children = {
                UI.Panel { id = "safeCaseContent", width = "100%", flexGrow = 1, flexBasis = 0, minHeight = 0,
                    padding = 20, gap = 14, children = {
                    -- 页头：返回 + 标题 + 倒计时
                    UI.Panel { id = "safeCaseHeader", width = "100%", height = 60, flexShrink = 0,
                        flexDirection = "row", alignItems = "center", gap = 14, children = {
                        UI.Button { id = "safeCaseBack", text = "‹", variant = "secondary",
                            width = 36, height = 36, fontSize = 18, borderRadius = 0, boxShadow = false,
                            borderWidth = 1, borderColor = C.line, backgroundColor = C.surface,
                            hoverBackgroundColor = C.surfaceHi, pressedBackgroundColor = { 14, 20, 21, 255 },
                            textColor = C.dim, flexShrink = 0,
                            onClick = function(_, event)
                                if event and not event:IsPrimaryAction() then return end
                                Page.Back()
                            end },
                        UI.Panel { flexGrow = 1, flexBasis = 0, minWidth = 0, gap = 2, children = {
                            Text("safeCaseTitle", "安全箱", 22, C.text,
                                { fontWeight = "bold", letterSpacing = 4, height = 36, lineHeight = 1.1,
                                    verticalAlign = "middle" }),
                            UI.Panel { flexDirection = "row", alignItems = "center", gap = 8, children = {
                                Text(nil, "限时安全箱", 8, C.faint, { letterSpacing = 2, height = 14 }),
                                storage_,
                            } },
                        } },
                        UI.Panel { alignItems = "flex-end", gap = 1, flexShrink = 0, children = {
                            Text(nil, "最近到期", 9, C.faint), countdown_ } },
                    } },
                    body,
                    feedback_,
                } },
            } },
        } }

    Service.SetListener(function(message, success)
        if feedback_ and Page.IsVisible() then
            feedback_:SetText(message)
            feedback_:SetFontColor(success and C.accent or C.warn)
        end
        Page.Refresh()
    end)
    print("[安全箱] 双栏页面已创建")
    return root_
end

return Page
