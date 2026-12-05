-- 玩家主页：展示头像、昵称、财富榜名次、个人战绩与最近行动记录。
-- 自己打开时可更换头像 / 修改昵称；从财富榜点其他玩家时只展示公开信息。
local UI = require("urhox-libs/UI")
local Money = require("DeploymentConfig")
local Inventory = require("TradeInventory")
local NicknameService = require("NicknameService")
local NicknameUI = require("NicknameUI")
local ProfileService = require("ProfileService")
local Avatars = require("AvatarCatalog")

local Page = {}

Page.Images = {}
for _, avatar in ipairs(Avatars.List) do Page.Images[#Page.Images + 1] = avatar.path end

local C = {
    bg = { 9, 14, 16, 255 },
    surface = { 19, 28, 30, 255 },
    surfaceHi = { 27, 39, 41, 255 },
    line = { 44, 60, 60, 255 },
    text = { 236, 242, 240, 255 },
    dim = { 130, 148, 146, 255 },
    faint = { 88, 104, 102, 255 },
    accent = { 86, 226, 178, 255 },
    gold = { 232, 196, 120, 255 },
    red = { 240, 130, 120, 255 },
}

---@type Panel?
local root_ = nil
---@type Panel?
local content_ = nil
---@type Panel?
local picker_ = nil
---@type Panel?
local pickerGrid_ = nil
---@type Panel[]
local statCards_ = {}
---@type Panel[]
local pickerTiles_ = {}
---@type string[]
local pickerTileIds_ = {}
local onBack_ = function() end
local onProfileChanged_ = function() end
local viewingSelf_ = true
---@type table?
local currentEntry_ = nil
local layoutKey_ = ""

local function Text(id, text, size, color, props)
    local p = props or {}
    p.id, p.text, p.fontSize, p.fontColor = id, text, size, color or C.text
    return UI.Label(p)
end

local function Button(id, text, callback, props)
    local p = props or {}
    p.id, p.text = id, text
    p.fontSize = p.fontSize or 11
    p.height = p.height or 38
    p.borderRadius, p.boxShadow = 0, false
    p.borderWidth = p.borderWidth or 1
    p.borderColor = p.borderColor or C.line
    p.backgroundColor = p.backgroundColor or C.surface
    p.hoverBackgroundColor = p.hoverBackgroundColor or C.surfaceHi
    p.pressedBackgroundColor = p.pressedBackgroundColor or { 13, 20, 21, 255 }
    p.textColor = p.textColor or C.text
    p.onClick = function(_, event)
        if event and not event:IsPrimaryAction() then return end
        callback()
    end
    return UI.Button(p)
end

---@param path string
---@param size number
---@param color number[]
---@return Panel
local function AvatarCircle(path, size, color)
    return UI.Panel { width = size, height = size, borderRadius = size / 2, flexShrink = 0,
        backgroundImage = path, backgroundFit = "cover", borderWidth = 2, borderColor = color,
        pointerEvents = "none" }
end

local function FormatMoney(value)
    return Money.FormatMoney(value)
end

local function DateText(timestamp)
    local ok, text = pcall(os.date, "%m-%d %H:%M", timestamp)
    return ok and text or "--"
end

-- ============================================================================
-- 头像选择
-- ============================================================================

local Refresh

local function SelectAvatar(id)
    local ok, message = ProfileService.SetAvatar(id)
    UI.Toast.Show(message or (ok and "头像已更换" or "头像更换失败"),
        { duration = 2.5, variant = ok and "success" or "error" })
    if not ok then return end
    if picker_ then picker_:Hide() end
    Refresh()
    onProfileChanged_()
end

local function OpenPicker()
    if not picker_ then return end
    picker_:Show()
    Page.UpdateLayout(true)
end

local function ClosePicker()
    if picker_ then picker_:Hide() end
end

-- 选中态在每次打开选择器时刷新一次，切换头像后也能立即看到高亮。
local function RefreshPicker()
    local selected = ProfileService.GetAvatar()
    for index, tile in ipairs(pickerTiles_) do
        local id = pickerTileIds_[index]
        local active = id == selected
        tile:SetStyle({ borderColor = active and Avatars.ColorOf(id) or C.line,
            backgroundColor = active and C.surfaceHi or C.surface })
    end
end

-- ============================================================================
-- 渲染
-- ============================================================================

---@param label string
---@param value string
---@param sub string
---@param color number[]
---@return Panel
local function StatCard(label, value, sub, color)
    return UI.Panel { flexShrink = 0, padding = 12, gap = 3, borderWidth = 1, borderColor = C.line,
        backgroundColor = C.surface, children = {
            Text(nil, label, 9, C.faint),
            Text(nil, value, 20, color, { fontWeight = "bold" }),
            Text(nil, sub, 8, C.dim, { width = "100%", whiteSpace = "normal", maxLines = 2 }),
        } }
end

---@param record ProfileRecord
---@return Panel
local function RecordRow(record)
    local color = record.result == "fail" and C.red or (record.result == "drop" and C.gold or C.accent)
    local label = record.result == "fail" and "撤离失败"
        or (record.result == "drop" and "丢包撤离" or "撤离成功")
    local amount
    if record.result == "fail" then
        amount = "-" .. FormatMoney(record.lost)
    else
        amount = "+" .. FormatMoney(record.total)
    end
    return UI.Panel { width = "100%", flexShrink = 0, padding = 10, gap = 8, flexDirection = "row",
        alignItems = "center", borderWidth = 1, borderColor = C.line, backgroundColor = C.surface, children = {
            UI.Panel { flexGrow = 1, flexBasis = 0, minWidth = 0, gap = 2, children = {
                Text(nil, record.map .. " · " .. record.mode, 12, C.text, { maxLines = 1 }),
                Text(nil, DateText(record.t) .. "   ·   保险箱 " .. tostring(record.opened) .. " 个", 9, C.faint),
            } },
            Text(nil, label, 10, color, { flexShrink = 0, fontWeight = "bold" }),
            Text(nil, amount, 14, color, { minWidth = 92, flexShrink = 0,
                fontWeight = "bold", textAlign = "right" }),
        } }
end

local function WarehouseValue()
    local value = 0
    for _, item in ipairs(Inventory.Items) do
        if item.category == "material" then
            local count = Inventory:GetWarehouseCount(item.id)
            if count > 0 then value = value + count * item.price end
        end
    end
    return value
end

local function AddSelfStats()
    local stats = ProfileService.GetStats()
    local rate = ProfileService.GetSuccessRate()
    local cards = {
        StatCard("完成行动", tostring(stats.runs),
            string.format("成功 %d / 失败 %d", stats.success, stats.fail), C.text),
        StatCard("撤离成功率", string.format("%.0f%%", rate), "含丢包撤离", C.accent),
        StatCard("累计收益", FormatMoney(stats.totalEarned), "现金 + 物资参考价值", C.gold),
        StatCard("最佳单局", FormatMoney(stats.bestRun), "单局收益峰值", C.gold),
        StatCard("历史最高余额", FormatMoney(stats.bestBalance), "账户余额峰值", C.gold),
        StatCard("保险箱开启", tostring(stats.opened), "累计收取容器", C.text),
        StatCard("藏宝阁资产", FormatMoney(Inventory.vault:GetValue()), "独立仓储估值", C.accent),
        StatCard("仓库物资估值", FormatMoney(WarehouseValue()), "常规仓库持有", C.text),
    }
    statCards_ = cards
    local statsSection = UI.Panel { id = "profileStats", width = "100%", flexShrink = 0, gap = 8, children = {
        UI.Panel { width = "100%", flexDirection = "row", alignItems = "center", children = {
            Text(nil, "个人战绩", 14, C.text, { fontWeight = "bold" }),
            UI.Spacer(),
            Text(nil, "累计现金 " .. FormatMoney(stats.totalCash) .. " · 物资 " .. FormatMoney(stats.totalLoot),
                8, C.faint, { flexShrink = 1, minWidth = 0, maxLines = 1, textAlign = "right" }),
        } },
        UI.Panel { id = "profileStatsGrid", width = "100%", flexShrink = 0,
            flexDirection = "row", flexWrap = "wrap", gap = 10, children = cards },
    } }
    content_:AddChild(statsSection)

    local records = ProfileService.GetRecords()
    ---@type Panel[]
    local section = {
        UI.Panel { width = "100%", flexDirection = "row", alignItems = "center", children = {
            Text(nil, "最近战绩", 14, C.text, { fontWeight = "bold" }),
            UI.Spacer(),
            Text("profileRecordCount", string.format("最近 %d 局", #records), 9, C.faint),
        } },
    }
    if #records == 0 then
        section[#section + 1] = Text("profileRecordEmpty", "还没有行动记录，去部署一局吧。", 11, C.dim,
            { width = "100%", whiteSpace = "normal" })
    else
        ---@type Panel[]
        local rows = {}
        for index, record in ipairs(records) do rows[index] = RecordRow(record) end
        section[#section + 1] = UI.Panel { id = "profileRecordList", width = "100%", flexShrink = 0,
            gap = 6, children = rows }
    end
    content_:AddChild(UI.Panel { width = "100%", flexShrink = 0, gap = 8, children = section })
end

local function Identity()
    local avatarId, nickname, balance, rank
    if viewingSelf_ then
        avatarId = ProfileService.GetAvatar()
        nickname = NicknameService.Get() or "未设置昵称"
        balance = Inventory:GetBalance()
        rank = currentEntry_ and currentEntry_.rank or nil
    else
        avatarId = currentEntry_ and currentEntry_.avatar or Avatars.DEFAULT_ID
        nickname = currentEntry_ and currentEntry_.nickname or "玩家"
        balance = currentEntry_ and currentEntry_.balance or 0
        rank = currentEntry_ and currentEntry_.rank or nil
    end
    local definition = Avatars.Get(avatarId) or Avatars.Get(Avatars.DEFAULT_ID) --[[@as AvatarDefinition]]
    local actions = UI.Panel { id = "profileActions", flexDirection = "row", gap = 8, flexShrink = 0,
        visible = viewingSelf_, children = {
            Button("profileChangeAvatar", "更换头像", function() OpenPicker() end,
                { width = 96, height = 34, fontSize = 10, borderColor = C.accent, textColor = C.accent }),
            Button("profileEditNickname", "修改昵称", function()
                NicknameUI.Open(false, function(ok, message)
                    if not ok then return end
                    UI.Toast.Show(message or "昵称已更新", { variant = "success" })
                    Refresh()
                    onProfileChanged_()
                end)
            end, { width = 96, height = 34, fontSize = 10 }),
        } }
    local identity = UI.Panel { id = "profileIdentity", width = "100%", flexShrink = 0, padding = 18, gap = 16,
        flexDirection = "row", alignItems = "center", borderWidth = 1, borderColor = C.line,
        backgroundColor = C.surface, children = {
            AvatarCircle(definition.path, 86, definition.color),
            UI.Panel { flexGrow = 1, flexBasis = 0, minWidth = 0, gap = 4, children = {
                UI.Panel { flexDirection = "row", alignItems = "center", gap = 10, children = {
                    Text("profileNickname", nickname, 22, C.text, { fontWeight = "bold", maxLines = 1 }),
                    Text(nil, viewingSelf_ and "我" or "玩家", 9,
                        viewingSelf_ and C.accent or C.dim, { fontWeight = "bold", letterSpacing = 1 }),
                } },
                Text("profileMeta", rank and ("财富榜  #" .. tostring(rank)) or "暂未上榜", 10,
                    rank and C.gold or C.faint),
                UI.Panel { flexDirection = "row", alignItems = "baseline", gap = 6, children = {
                    Text("profileBalance", FormatMoney(balance), 22, C.gold,
                        { fontWeight = "bold", height = 28, verticalAlign = "middle" }),
                    Text(nil, "信用点", 9, C.dim, { height = 28, verticalAlign = "middle" }),
                } },
                Text(nil, viewingSelf_ and definition.tip or "只展示公开信息", 9, C.faint,
                    { width = "100%", whiteSpace = "normal" }),
            } },
            actions,
        } }
    content_:AddChild(identity)
end

Refresh = function()
    if not content_ then return end
    local keep = {}
    for index, child in ipairs(content_:GetChildren()) do keep[index] = child end
    for _, child in ipairs(keep) do child:Destroy() end
    statCards_ = {}
    Identity()
    if viewingSelf_ then
        AddSelfStats()
    else
        content_:AddChild(UI.Panel { width = "100%", flexShrink = 0, padding = 16, gap = 4,
            borderWidth = 1, borderColor = C.line, backgroundColor = C.surface, children = {
                Text(nil, "个人战绩与资产仅本人可见", 11, C.dim, { fontWeight = "bold" }),
                Text(nil, "对方可在自己的玩家主页查看完成行动、撤离成功率与最近战绩。", 9, C.faint,
                    { width = "100%", whiteSpace = "normal" }),
            } })
    end
    RefreshPicker()
    Page.UpdateLayout(true)
end

-- ============================================================================
-- 生命周期
-- ============================================================================

function Page.IsVisible()
    return root_ ~= nil and root_:IsVisible()
end

--- entry 为空表示查看自己的主页；传入财富榜条目时展示该玩家的公开信息。
---@param entry table?
function Page.Show(entry)
    if not root_ then return end
    currentEntry_ = entry
    viewingSelf_ = entry == nil or entry.isMe == true
    if viewingSelf_ then ProfileService.RefreshBestBalance() end
    root_:Show()
    Refresh()
end

function Page.Hide()
    ClosePicker()
    if root_ then root_:Hide() end
end

function Page.Back()
    if not Page.IsVisible() then return end
    if picker_ and picker_:IsVisible() then ClosePicker(); return end
    Page.Hide()
    onBack_()
end

function Page.HandleKey(key)
    if not Page.IsVisible() then return false end
    if picker_ and picker_:IsVisible() then
        if key == KEY_ESCAPE then ClosePicker() end
        return true
    end
    if key == KEY_ESCAPE then Page.Back() end
    return true
end

function Page.Update()
    if Page.IsVisible() then Page.UpdateLayout(false) end
end

-- ============================================================================
-- 布局
-- ============================================================================

function Page.UpdateLayout(force)
    if not root_ then return end
    local w, h = UI.GetViewportSize()
    local insets = UI.GetSafeAreaInsets()
    local key = table.concat({ math.floor(w), math.floor(h), insets.left, insets.right,
        viewingSelf_ and "self" or "other" }, ":")
    if not force and key == layoutKey_ then return end
    layoutKey_ = key
    local compact = h - insets.top - insets.bottom < 640
    local pad = compact and 12 or 20
    local area = root_:FindById("profileContent") --[[@as Panel?]]
    if area then
        area:SetStyle({ paddingLeft = insets.left + pad, paddingRight = insets.right + pad,
            paddingTop = insets.top + pad, paddingBottom = insets.bottom + pad })
    end
    -- 减去滚动条留白与取整余量，避免最后一列被挤到下一行。
    local inner = w - insets.left - insets.right - pad * 2 - 12
    local columns = inner >= 980 and 4 or (inner >= 620 and 2 or 1)
    local cardWidth = math.max(160, math.floor((inner - (columns - 1) * 10) / columns) - 2)
    for _, card in ipairs(statCards_) do card:SetWidth(cardWidth) end
    -- 头像选择器：窄屏两列，宽屏四列。
    if pickerGrid_ then
        local pickerWidth = math.min(760, math.max(300, inner - 24))
        local cols = pickerWidth >= 620 and 4 or 2
        local tileWidth = math.floor((pickerWidth - (cols - 1) * 10) / cols)
        for _, tile in ipairs(pickerTiles_) do tile:SetWidth(tileWidth) end
        pickerGrid_:SetStyle({ width = pickerWidth })
    end
end

-- ============================================================================
-- 构建
-- ============================================================================

function Page.Build(onBack, onProfileChanged)
    onBack_ = onBack or function() end
    onProfileChanged_ = onProfileChanged or function() end
    layoutKey_ = ""
    statCards_, pickerTiles_ = {}, {}

    local header = UI.Panel { id = "profileHeader", width = "100%", height = 60, flexShrink = 0,
        flexDirection = "row", alignItems = "center", gap = 14, children = {
            Button("profileBack", "‹ 返回", function() Page.Back() end,
                { width = 84, height = 36, fontSize = 11, textColor = C.dim }),
            UI.Panel { width = 3, height = 32, backgroundColor = C.gold, flexShrink = 0 },
            UI.Panel { flexGrow = 1, flexBasis = 0, minWidth = 0, gap = 2, children = {
                Text("profileTitle", "玩家主页", 24, C.text,
                    { fontWeight = "bold", letterSpacing = 3, height = 36, lineHeight = 1.1,
                        verticalAlign = "middle" }),
                Text(nil, "PLAYER PROFILE / 个人信息与战绩", 8, C.faint, { letterSpacing = 1 }),
            } },
        } }
    content_ = UI.Panel { id = "profileBody", width = "100%", gap = 12, flexShrink = 0 }
    local scroll = UI.ScrollView { id = "profileScroll", width = "100%", flexGrow = 1, flexBasis = 0,
        minHeight = 0, scrollY = true, bounces = false, paddingRight = 8, children = { content_ } }

    -- 头像选择器：全屏遮罩 + 居中卡片。
    pickerTiles_, pickerTileIds_ = {}, {}
    local tiles = {}
    for _, avatar in ipairs(Avatars.List) do
        local tile = UI.Panel { id = "profileAvatar_" .. avatar.id, flexShrink = 0, padding = 10, gap = 6,
            alignItems = "center", borderWidth = 2, borderColor = C.line, backgroundColor = C.surface,
            onClick = function(_, event)
                if event and not event:IsPrimaryAction() then return end
                SelectAvatar(avatar.id)
            end, children = {
                AvatarCircle(avatar.path, 84, avatar.color),
                Text(nil, avatar.name, 12, C.text, { fontWeight = "bold", textAlign = "center" }),
                Text(nil, avatar.tip, 8, C.dim, { textAlign = "center", whiteSpace = "normal", maxLines = 2 }),
            } }
        tiles[#tiles + 1] = tile
        pickerTiles_[#pickerTiles_ + 1] = tile
        pickerTileIds_[#pickerTileIds_ + 1] = avatar.id
    end
    pickerGrid_ = UI.Panel { id = "profileAvatarGrid", flexShrink = 0, flexDirection = "row", flexWrap = "wrap",
        gap = 10, justifyContent = "center", children = tiles }
    picker_ = UI.Panel { id = "profileAvatarPicker", position = "absolute", left = 0, top = 0, right = 0,
        bottom = 0, visible = false, zIndex = 5, pointerEvents = "auto", backgroundColor = { 0, 6, 8, 220 },
        alignItems = "center", justifyContent = "center", children = {
            UI.Panel { width = "92%", maxWidth = 800, padding = 18, gap = 14, borderWidth = 1,
                borderColor = C.line, backgroundColor = { 12, 20, 22, 255 }, children = {
                    UI.Panel { width = "100%", flexDirection = "row", alignItems = "center", children = {
                        Text(nil, "选择头像", 16, C.text, { fontWeight = "bold" }),
                        UI.Spacer(),
                        Text(nil, "选择后自动保存并同步到财富榜", 9, C.dim),
                    } },
                    pickerGrid_,
                    Button("profileAvatarClose", "完成", function() ClosePicker() end,
                        { width = "100%", height = 38, fontSize = 11, borderColor = C.accent, textColor = C.accent }),
                } },
        } }

    root_ = UI.Panel { id = "profileScreen", position = "absolute", left = 0, top = 0, right = 0, bottom = 0,
        visible = false, zIndex = 116, pointerEvents = "auto", backgroundColor = C.bg, children = {
            UI.SafeAreaView { id = "profileSafeArea", edges = "none", width = "100%", height = "100%",
                children = {
                    UI.Panel { id = "profileContent", width = "100%", height = "100%", padding = 20, gap = 14,
                        children = { header, scroll } },
                } },
            picker_,
        } }
    print("[玩家主页] 页面已创建")
    return root_
end

return Page
