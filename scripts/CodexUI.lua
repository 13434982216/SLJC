-- 物资图鉴：左侧按物资类型分类，中间网格浏览全部在册物资，右侧展示选中物资详情。
-- 只读取 LootCatalog.CodexItems 与本地库存，不改动任何经济数据。
local UI = require("urhox-libs/UI")
local LootCatalog = require("LootCatalog")
local Inventory = require("TradeInventory")
local Money = require("DeploymentConfig")
local TradeUI = require("TradeUI")

local Page = {}

local C = {
    bg = { 9, 17, 20, 255 }, surface = { 17, 29, 32, 255 },
    border = { 48, 68, 70, 255 }, white = { 232, 239, 235, 255 },
    muted = { 136, 158, 156, 255 }, dim = { 87, 113, 111, 255 },
    green = { 72, 225, 172, 255 }, gold = { 255, 216, 84, 255 }, red = { 255, 104, 100, 255 },
    selected = { 24, 69, 56, 255 }, hover = { 38, 60, 58, 255 }, pressed = { 12, 25, 27, 255 },
}

-- 品质顺序：图鉴默认按红 → 绿排列，同品质内价高者靠前。
local GRADE_RANK = {}
for index, key in ipairs(LootCatalog.GradeOrder) do GRADE_RANK[key] = index end

---@type Panel?
local root_ = nil
---@type Panel?
local sidebar_ = nil
---@type Panel?
local grid_ = nil
---@type Panel?
local detail_ = nil
---@type Panel[]
local cards_ = {}
---@type table<string, Panel>
local kindRows_ = {}

local onBack_ = function() end
local selectedKind_ = "all"
local selectedId_ = ""
local width_, height_ = -1, -1
local compact_ = false

local function Text(id, text, size, color, props)
    local p = props or {}
    p.id, p.text, p.fontSize, p.fontColor = id, text, size, color or C.white
    return UI.Label(p)
end

local function DestroyChildren(widget)
    local children = widget:GetChildren()
    local copy = {}
    for index, child in ipairs(children) do copy[index] = child end
    for _, child in ipairs(copy) do child:Destroy() end
end

-- 取某分类下的物资；"all" 返回全部在册物资。
---@param kind string
---@return LootCodexItem[]
local function ItemsOf(kind)
    if kind == "all" then return LootCatalog.CodexItems end
    local list = {}
    for _, item in ipairs(LootCatalog.CodexItems) do
        if item.kind == kind then list[#list + 1] = item end
    end
    return list
end

---@param kind string
---@return number
local function CountOf(kind)
    if kind == "all" then return #LootCatalog.CodexItems end
    return LootCatalog.KindCounts[kind] or 0
end

local function SortItems(items)
    local list = {}
    for index, item in ipairs(items) do list[index] = item end
    table.sort(list, function(a, b)
        local ga, gb = GRADE_RANK[a.grade] or 99, GRADE_RANK[b.grade] or 99
        if ga ~= gb then return ga < gb end
        if a.price ~= b.price then return a.price > b.price end
        return a.id < b.id
    end)
    return list
end

local function GetSelected()
    if selectedId_ == "" then return nil end
    return Inventory:GetItem(selectedId_)
end

-- ============================================================================
-- 左侧分类
-- ============================================================================

local function KindRow(key, name)
    local row = UI.Panel {
        id = "codexKind_" .. key, width = "100%", height = 34, flexShrink = 0,
        flexDirection = "row", alignItems = "center", paddingLeft = 10, paddingRight = 10, gap = 6,
        borderWidth = 1, borderColor = C.border, backgroundColor = C.surface,
        onClick = function(_, event)
            if event and not event:IsPrimaryAction() then return end
            Page.SelectKind(key)
        end,
        -- 悬停只做轻微提亮；选中态由 RefreshSidebar 统一覆盖，避免两种状态打架。
        onPointerEnter = function(_, widget)
            if selectedKind_ ~= key then widget:SetBackgroundColor(C.hover) end
        end,
        onPointerLeave = function(_, widget)
            if selectedKind_ ~= key then widget:SetBackgroundColor(C.surface) end
        end,
        children = {
            UI.Panel { width = 3, height = 14, backgroundColor = C.border, id = "codexKindBar_" .. key, flexShrink = 0 },
            -- 分类名必须单行：小屏下宁可缩字号，也不要折成两行把分类栏撑乱。
            Text("codexKindName_" .. key, name, 9, C.muted,
                { flexGrow = 1, flexBasis = 0, minWidth = 0, maxLines = 1, whiteSpace = "nowrap" }),
            Text("codexKindCount_" .. key, tostring(CountOf(key)), 8, C.dim, { flexShrink = 0 }),
        },
    }
    kindRows_[key] = row
    return row
end

local function RefreshSidebar()
    for key, row in pairs(kindRows_) do
        local on = selectedKind_ == key
        row:SetStyle({ backgroundColor = on and C.selected or C.surface,
            borderColor = on and C.green or C.border })
        local name = row:FindById("codexKindName_" .. key) --[[@as Label?]]
        if name then name:SetFontColor(on and C.green or C.muted) end
        local count = row:FindById("codexKindCount_" .. key) --[[@as Label?]]
        if count then count:SetFontColor(on and C.green or C.dim) end
        local bar = row:FindById("codexKindBar_" .. key) --[[@as Panel?]]
        if bar then bar:SetBackgroundColor(on and C.green or C.border) end
    end
end

-- ============================================================================
-- 物资网格与详情
-- ============================================================================

local function PriceLabel(item)
    if item.pricePending then return "暂定 " .. Money.FormatMoney(item.price) end
    return Money.FormatMoney(item.price)
end

local function Card(item)
    local owned = Inventory:GetCount(item.id)
    -- 卡片只放识别信息；价值、占格、说明统一在右侧详情里看，避免底部价格被卡片高度裁掉。
    return UI.Panel {
        id = "codexItem_" .. item.id, height = compact_ and 180 or 198, minWidth = 0,
        borderWidth = selectedId_ == item.id and 2 or 1,
        borderColor = selectedId_ == item.id and C.green or C.border,
        backgroundColor = C.surface, padding = 10, gap = 6, overflow = "hidden",
        onClick = function(_, event)
            if event and not event:IsPrimaryAction() then return end
            Page.SelectItem(item.id)
        end,
        children = {
            UI.Panel { height = 16, flexDirection = "row", pointerEvents = "none", children = {
                Text(nil, item.rarity, 9, item.color),
                UI.Spacer(),
                Text(nil, owned > 0 and ("持有 " .. owned) or "", 8, owned > 0 and C.green or C.dim) } },
            TradeUI.ItemArt(item, compact_ and 84 or 98),
            Text(nil, item.name, 11, C.white, { width = "100%", maxLines = 1 }),
            Text(nil, LootCatalog.Kinds[item.kind] and LootCatalog.Kinds[item.kind].name or "",
                8, C.muted, { width = "100%", maxLines = 1 }),
        },
    }
end

local function RefreshGrid()
    if not grid_ then return end
    DestroyChildren(grid_)
    cards_ = {}
    local items = SortItems(ItemsOf(selectedKind_))
    -- 选中项必须属于当前分类，否则自动落到第一件，避免详情显示别的分类的物资。
    local keep = false
    for _, item in ipairs(items) do
        if item.id == selectedId_ then keep = true; break end
    end
    selectedId_ = keep and selectedId_ or (items[1] and items[1].id or "")
    for index, item in ipairs(items) do
        local card = Card(item)
        cards_[index] = card
        grid_:AddChild(card)
    end
end

local function RefreshDetail()
    if not detail_ then return end
    DestroyChildren(detail_)
    local item = GetSelected()
    -- 标题与编码同处一行：标题单行不折字，编码过长时自己截断。
    detail_:AddChild(UI.Panel { flexDirection = "row", height = 20, gap = 6, alignItems = "center", children = {
        Text(nil, "物资详情", 10, C.white, { flexShrink = 0, maxLines = 1, whiteSpace = "nowrap" }),
        UI.Spacer(),
        Text(nil, item and item.code or "", 8, C.dim, { maxLines = 1, whiteSpace = "nowrap" }) } })
    if not item then
        detail_:AddChild(Text(nil, "从左侧选择分类，再点选物资查看详情", 10, C.dim,
            { width = "100%", whiteSpace = "normal", marginTop = 12 }))
        return
    end
    detail_:AddChild(TradeUI.ItemArt(item, compact_ and 104 or 128))
    detail_:AddChild(Text("codexDetailName", item.name, 16, C.white,
        { fontWeight = "bold", width = "100%", maxLines = 2 }))
    local kind = LootCatalog.Kinds[item.kind]
    detail_:AddChild(Text(nil, item.rarity .. "  /  " .. (kind and kind.name or "物资"), 9, item.color,
        { width = "100%", maxLines = 1, whiteSpace = "nowrap" }))
    detail_:AddChild(Text(nil, "参考单价  " .. PriceLabel(item) .. " 信用点", 11, C.gold,
        { width = "100%", whiteSpace = "normal", maxLines = 2 }))
    detail_:AddChild(Text(nil, "占格  " .. item.gridWidth .. " × " .. item.gridHeight
        .. "   /   持有  " .. Inventory:GetCount(item.id), 10, C.white,
        { width = "100%", maxLines = 1 }))
    if item.pricePending then
        detail_:AddChild(Text(nil, "价格为暂定参考值，完整价格待确认", 9, C.muted,
            { width = "100%", whiteSpace = "normal", maxLines = 2 }))
    end
    detail_:AddChild(UI.Panel { width = "100%", height = 1, backgroundColor = C.border, marginTop = 4, marginBottom = 4 })
    detail_:AddChild(Text(nil, item.description, 9, C.muted,
        { width = "100%", whiteSpace = "normal", maxLines = 8 }))
end

-- ============================================================================
-- 交互
-- ============================================================================

---@param kind string
function Page.SelectKind(kind)
    if selectedKind_ == kind then return end
    selectedKind_ = kind
    selectedId_ = ""
    RefreshSidebar()
    local title = root_ and root_:FindById("codexListTitle") --[[@as Label?]]
    if title then
        local label = kind == "all" and "全部物资" or (LootCatalog.Kinds[kind] and LootCatalog.Kinds[kind].name or "")
        title:SetText(label)
    end
    local note = root_ and root_:FindById("codexListNote") --[[@as Label?]]
    if note then
        local k = LootCatalog.Kinds[kind]
        note:SetText(k and k.note or "按品质从高到低排列")
    end
    RefreshGrid()
    RefreshDetail()
    Page.UpdateLayout(true)
    -- 切换分类后回到顶部，否则会落在上一类的中段位置。
    local scroll = root_ and root_:FindById("codexListScroll") --[[@as ScrollView?]]
    if scroll then
        scroll:UpdateContentSize()
        scroll:SetScroll(0, 0)
    end
end

---@param id string
function Page.SelectItem(id)
    if selectedId_ == id then return end
    selectedId_ = id
    RefreshGrid()
    RefreshDetail()
    Page.UpdateLayout(true)
end

function Page.IsVisible()
    return root_ ~= nil and root_:IsVisible()
end

function Page.Show()
    if not root_ then return end
    root_:Show()
    -- 每次打开都回到「全部物资」，避免上次停留的分类让玩家以为图鉴缺内容。
    selectedKind_, selectedId_ = "all", ""
    local title = root_:FindById("codexListTitle") --[[@as Label?]]
    if title then title:SetText("全部物资") end
    local note = root_:FindById("codexListNote") --[[@as Label?]]
    if note then note:SetText("按品质从高到低排列") end
    -- 强制重排，保证从别的页面切进来时卡片宽度按当前窗口重新计算。
    width_, height_ = -1, -1
    RefreshSidebar()
    RefreshGrid()
    RefreshDetail()
    Page.UpdateLayout(true)
    local scroll = root_:FindById("codexListScroll") --[[@as ScrollView?]]
    if scroll then
        scroll:UpdateContentSize()
        scroll:SetScroll(0, 0)
    end
    print("[物资图鉴] 打开图鉴，共 " .. #LootCatalog.CodexItems .. " 件在册物资")
end

function Page.Hide()
    if root_ then root_:Hide() end
end

function Page.Back()
    Page.Hide()
    onBack_()
end

---@param key integer
---@return boolean
function Page.HandleKey(key)
    if not Page.IsVisible() then return false end
    if key == KEY_ESCAPE then Page.Back() end
    return true
end

-- ============================================================================
-- 布局
-- ============================================================================

function Page.UpdateLayout(force)
    if not root_ or not root_:IsVisible() then return end
    local w, h = UI.GetViewportSize()
    if not force and w == width_ and h == height_ then return end
    width_, height_ = w, h
    local wasCompact = compact_
    compact_ = w < 1100 or h < 590
    if not force and wasCompact ~= compact_ and grid_ then
        -- 卡片尺寸随紧凑模式变化，需要按新高度重建一次。
        RefreshGrid()
        RefreshDetail()
    end
    local narrow = w < 860
    if sidebar_ then sidebar_:SetWidth(narrow and 104 or compact_ and 118 or 134) end
    local options = root_:FindById("codexOptions")
    if options then options:SetWidth(narrow and 208 or compact_ and 240 or 288) end
    local header = root_:FindById("codexHeader")
    if header then header:SetHeight(compact_ and 48 or 62) end
    local title = root_:FindById("codexTitle") --[[@as Label?]]
    if title then title:SetFontSize(compact_ and 19 or 23) end
    local content = root_:FindById("codexContent")
    if content then content:SetStyle({ gap = compact_ and 12 or 18 }) end
    -- 紧凑屏高度有限，分类栏底部说明会被挤掉，直接隐藏而不是压扁分类按钮。
    local sidebarNote = root_:FindById("codexSidebarNote") --[[@as Label?]]
    if sidebarNote then sidebarNote:SetVisible(not compact_) end
    -- 窄屏优先保住分类栏与网格，详情栏收窄而不是隐藏，避免功能缺一块。
    UI.Layout()
    local gridWidth = grid_ and grid_:GetAbsoluteLayout().w or 0
    local columns = gridWidth >= 620 and 4 or gridWidth >= 460 and 3 or gridWidth >= 300 and 2 or 1
    local pixelPadding = 2 / UI.GetScale()
    for _, card in ipairs(cards_) do
        card:SetStyle({ width = math.max(108, (gridWidth - (columns - 1) * 10) / columns - pixelPadding),
            height = compact_ and 180 or 198 })
    end
    UI.Layout()
    local scroll = root_:FindById("codexListScroll") --[[@as ScrollView?]]
    if scroll then scroll:UpdateContentSize() end
end

-- ============================================================================
-- 构建
-- ============================================================================

---@param callback fun()
---@return Panel
function Page.Build(callback)
    onBack_ = callback or function() end
    selectedKind_, selectedId_ = "all", ""
    cards_, kindRows_ = {}, {}

    grid_ = UI.Panel { id = "codexGrid", width = "100%", flexDirection = "row", flexWrap = "wrap",
        gap = 10, overflow = "visible", height = "auto" }
    local list = UI.ScrollView { id = "codexListScroll", width = "100%", flexGrow = 1, flexBasis = 0,
        minHeight = 0, scrollY = true, scrollX = false, bounces = false, paddingRight = 6,
        children = { grid_ } }

    detail_ = UI.Panel { width = "100%", gap = 10 }

    sidebar_ = UI.Panel { id = "codexSidebar", width = 156, height = "100%", padding = 10, gap = 8,
        backgroundColor = C.surface, borderWidth = 1, borderColor = C.border, flexShrink = 0, children = {
            Text(nil, "物资分类", 10, C.muted, { height = 22 }),
            KindRow("all", "全部物资"),
        } }
    for _, kind in ipairs(LootCatalog.KindList) do sidebar_:AddChild(KindRow(kind.key, kind.name)) end
    sidebar_:AddChild(UI.Spacer())
    sidebar_:AddChild(Text("codexSidebarNote", "图鉴仅收录当前掉落池物资，旧版存档兼容物品不在此列出", 8, C.dim,
        { width = "100%", whiteSpace = "normal", maxLines = 4 }))

    root_ = UI.Panel { id = "codexScreen", position = "absolute", top = 0, left = 0, right = 0, bottom = 0,
        backgroundColor = C.bg, visible = false, zIndex = 95, pointerEvents = "auto", children = {
            UI.SafeAreaView { width = "100%", height = "100%", paddingLeft = 28, paddingRight = 28,
                paddingTop = 16, paddingBottom = 10, gap = 14, children = {
                UI.Panel { id = "codexHeader", height = 62, flexDirection = "row", gap = 16, alignItems = "center", children = {
                    UI.Button { id = "codexBack", text = "‹ 返回", width = 84, height = 36, fontSize = 11,
                        fontWeight = "bold", borderRadius = 0, borderWidth = 1, borderColor = C.border,
                        backgroundColor = C.surface, hoverBackgroundColor = C.hover,
                        pressedBackgroundColor = C.pressed, textColor = C.white, boxShadow = false,
                        onClick = function(_, event)
                            if event and not event:IsPrimaryAction() then return end
                            Page.Back()
                        end },
                    UI.Panel { width = 3, height = 32, backgroundColor = C.green },
                    UI.Panel { gap = 3, children = {
                        Text("codexTitle", "物资图鉴", 23, C.white, { fontWeight = "bold", letterSpacing = 3 }),
                        Text(nil, "ITEM CODEX / 全部在册物资", 8, C.dim, { letterSpacing = 1 }) } },
                    UI.Spacer(),
                    Text("codexTotal", "共 " .. #LootCatalog.CodexItems .. " 件", 9, C.green),
                } },
                UI.Panel { id = "codexContent", width = "100%", flexGrow = 1, flexBasis = 0, minHeight = 0,
                    flexDirection = "row", gap = 18, children = {
                        sidebar_,
                        UI.Panel { id = "codexListColumn", flexGrow = 1, flexBasis = 0, minWidth = 0,
                            height = "100%", gap = 10, children = {
                            UI.Panel { height = 24, flexDirection = "row", alignItems = "center", gap = 8, children = {
                                Text("codexListTitle", "全部物资", 12, C.white), UI.Spacer(),
                                Text("codexListNote", "按品质从高到低排列", 8, C.muted) } },
                            list,
                        } },
                        UI.Panel { id = "codexOptions", width = 288, height = "100%", padding = 14,
                            backgroundColor = C.surface, borderWidth = 1, borderColor = C.border,
                            flexShrink = 0, children = {
                                UI.ScrollView { id = "codexDetailScroll", width = "100%", flexGrow = 1, flexBasis = 0,
                                    minHeight = 0, scrollY = true, bounces = false, paddingRight = 4,
                                    children = { detail_ } } } },
                    } },
            } },
        } }

    RefreshSidebar()
    RefreshGrid()
    RefreshDetail()
    print("[物资图鉴] 页面已创建，左侧 " .. (#LootCatalog.KindList + 1) .. " 个分类")
    return root_
end

return Page
