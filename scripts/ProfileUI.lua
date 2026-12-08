-- 玩家主页：展示头像、昵称、财富榜名次、个人战绩与最近行动记录。
-- 自己打开时可更换头像 / 修改昵称；从财富榜点其他玩家时只展示公开信息。
local UI = require("urhox-libs/UI")
local Money = require("DeploymentConfig")
local Inventory = require("TradeInventory")
local NicknameService = require("NicknameService")
local NicknameUI = require("NicknameUI")
local ProfileService = require("ProfileService")
local Avatars = require("AvatarCatalog")
local Frames = require("AvatarFrameCatalog")
local Ad = require("SafeCaseAd")

local Page = {}

Page.Images = {}
for _, avatar in ipairs(Avatars.List) do Page.Images[#Page.Images + 1] = avatar.path end
for _, frame in ipairs(Frames.List) do
    if frame.path ~= "" then Page.Images[#Page.Images + 1] = frame.path end
end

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
---@type Panel?
local framesGrid_ = nil
---@type Panel?
local tabAvatars_ = nil
---@type Label?
local tabAvatarsLabel_ = nil
---@type Panel?
local tabFrames_ = nil
---@type Label?
local tabFramesLabel_ = nil
local pickerTab_ = "avatars"
---@type SafeCaseAdRequest?
local adRequest_ = nil
---@type string?
local adPendingFrame_ = nil
---@type Panel[]
local statCards_ = {}
---@type Panel[]
local pickerTiles_ = {}
---@type string[]
local pickerTileIds_ = {}
---@type { id: string, tile: Panel, status: Label, circle: Panel, layer: Panel, size: number }[]
local frameTiles_ = {}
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

--- 头像叠加头像框：有框时头像收进框内，框作为覆盖层按 contain 缩放，中心镂空透出头像。
---@param path string
---@param size number
---@param color number[]
---@param framePath string?
---@return Panel
local function AvatarStack(path, size, color, framePath)
    local hasFrame = framePath ~= nil and framePath ~= ""
    local inner = hasFrame and math.floor(size * 0.78) or size
    local circle = AvatarCircle(path, inner, color)
    local layer = UI.Panel { position = "absolute", left = 0, top = 0, width = size, height = size,
        backgroundImage = framePath or "", backgroundFit = "contain", pointerEvents = "none",
        visible = hasFrame }
    return UI.Panel { width = size, height = size, flexShrink = 0, justifyContent = "center",
        alignItems = "center", pointerEvents = "none", children = { circle, layer } }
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

local function ClosePicker()
    if picker_ then picker_:Hide() end
end

local function ApplyPickerTab()
    if pickerGrid_ then pickerGrid_:SetVisible(pickerTab_ == "avatars") end
    if framesGrid_ then framesGrid_:SetVisible(pickerTab_ == "frames") end
    local function Style(tab, label, active)
        if tab then
            tab:SetStyle({ borderColor = active and C.accent or C.line,
                backgroundColor = active and C.surfaceHi or C.surface })
        end
        if label then label:SetFontColor(active and C.accent or C.dim) end
    end
    Style(tabAvatars_, tabAvatarsLabel_, pickerTab_ == "avatars")
    Style(tabFrames_, tabFramesLabel_, pickerTab_ == "frames")
end

--- 框格预览跟随当前头像刷新；未解锁的框降低透明度，但外形仍可预览。
local function RefreshFramePicker()
    local equipped = ProfileService.GetFrame()
    local avatarPath = Avatars.PathOf(ProfileService.GetAvatar())
    local avatarColor = Avatars.ColorOf(ProfileService.GetAvatar())
    for _, item in ipairs(frameTiles_) do
        local definition = Frames.Get(item.id)
        if definition then
            local remainingDays = ProfileService.GetFrameRemainingDays(item.id)
            local unlocked = ProfileService.IsFrameUnlocked(item.id)
            local active = equipped == item.id
            local busy = adRequest_ ~= nil and adPendingFrame_ == item.id
            item.tile:SetStyle({ borderColor = active and definition.color or C.line,
                backgroundColor = active and C.surfaceHi or C.surface })
            if busy then
                item.status:SetText("广告播放中…")
                item.status:SetFontColor(C.gold)
            elseif active then
                item.status:SetText(remainingDays > 0 and ("使用中 · 剩 " .. remainingDays .. " 天") or "使用中")
                item.status:SetFontColor(C.accent)
            elseif unlocked then
                item.status:SetText("点击装备 · 剩 " .. remainingDays .. " 天")
                item.status:SetFontColor(C.dim)
            else
                item.status:SetText("看广告周租 " .. (definition.rentDays or 7) .. " 天")
                item.status:SetFontColor(definition.color)
            end
            local hasFrame = definition.path ~= ""
            local inner = hasFrame and math.floor(item.size * 0.78) or item.size
            local opacity = unlocked and 1 or 0.55
            item.circle:SetStyle({ width = inner, height = inner, borderRadius = inner / 2,
                backgroundImage = avatarPath, borderColor = avatarColor, opacity = opacity })
            item.layer:SetStyle({ backgroundImage = definition.path, opacity = opacity })
            item.layer:SetVisible(hasFrame)
        end
    end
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
    RefreshFramePicker()
end

--- 看一次激励广告开通/续租会员头像框：完整观看后增加 7 天并自动装备。
---@param id string
local function StartFrameAd(id)
    if adRequest_ then
        UI.Toast.Show("广告播放中，请稍候", { duration = 2, variant = "info" })
        return
    end
    local request
    adPendingFrame_ = id
    local function Finish(result)
        -- 回调可能在同一帧同步触发，此时 adRequest_ 还没赋值，按 request 与 id 收口。
        if adRequest_ == request then adRequest_ = nil end
        if adPendingFrame_ == id then adPendingFrame_ = nil end
        RefreshFramePicker()
        if result and result.success == true then
            local ok, message = ProfileService.WatchFrameAd(id)
            UI.Toast.Show(message, { duration = 3, variant = ok and "success" or "error" })
            if ok then
                Refresh()
                onProfileChanged_()
            end
        else
            UI.Toast.Show(Ad.Describe(result), { duration = 3, variant = "error" })
        end
    end
    request = Ad.Show(Finish)
    if request:IsCompleted() then
        adRequest_, adPendingFrame_ = nil, nil
    else
        adRequest_ = request
    end
    RefreshFramePicker()
end

local function OpenPicker()
    if not picker_ then return end
    RefreshPicker()
    ApplyPickerTab()
    picker_:Show()
    Page.UpdateLayout(true)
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

--- 自己的与别人的主页共用同一套战绩布局，数据来自公开档案。
---@param data ProfilePublic
local function AddStats(data)
    local stats = data.stats
    local rate = stats.runs > 0 and stats.success / stats.runs * 100 or 0
    local cards = {
        StatCard("完成行动", tostring(stats.runs),
            string.format("成功 %d / 失败 %d", stats.success, stats.fail), C.text),
        StatCard("撤离成功率", string.format("%.0f%%", rate), "含丢包撤离", C.accent),
        StatCard("累计收益", FormatMoney(stats.totalEarned), "现金 + 物资参考价值", C.gold),
        StatCard("最佳单局", FormatMoney(stats.bestRun), "单局收益峰值", C.gold),
        StatCard("历史最高余额", FormatMoney(stats.bestBalance), "账户余额峰值", C.gold),
        StatCard("保险箱开启", tostring(stats.opened), "累计收取容器", C.text),
        StatCard("藏宝阁资产", FormatMoney(data.vaultValue), "独立仓储估值", C.accent),
        StatCard("仓库物资估值", FormatMoney(data.warehouseValue), "常规仓库持有", C.text),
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

    local records = data.records
    ---@type Panel[]
    local section = {
        UI.Panel { width = "100%", flexDirection = "row", alignItems = "center", children = {
            Text(nil, "最近战绩", 14, C.text, { fontWeight = "bold" }),
            UI.Spacer(),
            Text("profileRecordCount", string.format("最近 %d 局", #records), 9, C.faint),
        } },
    }
    if #records == 0 then
        section[#section + 1] = Text("profileRecordEmpty",
            viewingSelf_ and "还没有行动记录，去部署一局吧。"
                or "对方还没有公开的战绩记录。", 11, C.dim,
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
    local frameId = viewingSelf_ and ProfileService.GetFrame()
        or (currentEntry_ and currentEntry_.frame) or Frames.DEFAULT_ID
    local frameDefinition = Frames.Get(frameId) or Frames.Get(Frames.DEFAULT_ID) --[[@as AvatarFrameDefinition]]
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
            AvatarStack(definition.path, 100, definition.color, frameDefinition.path),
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
                Text(nil, definition.tip, 9, C.faint,
                    { width = "100%", whiteSpace = "normal" }),
                Text(nil, frameDefinition.id == Frames.DEFAULT_ID and "未佩戴会员头像框"
                    or (viewingSelf_ and string.format("会员头像框 · %s · 剩 %d 天",
                        frameDefinition.name, ProfileService.GetFrameRemainingDays(frameDefinition.id))
                        or ("会员头像框 · " .. frameDefinition.name)), 9, frameDefinition.color,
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
    -- 自己的资料以本地为准；其他玩家用财富榜取回的公开档案，未同步时展示空战绩。
    ---@type ProfilePublic
    local data
    if viewingSelf_ then
        data = ProfileService.GetPublicSnapshot()
    else
        data = currentEntry_ and currentEntry_.profile or ProfileService.EmptyPublic()
    end
    Identity()
    AddStats(data)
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
    if viewingSelf_ then
        ProfileService.RefreshBestBalance()
        -- 打开自己的主页时把最新资产估值发布出去，其他玩家看到的是当前数值。
        ProfileService.Publish()
    end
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

---@param dt number?
function Page.Update(dt)
    -- 广告回调可能永不返回，这里每帧驱动超时收口。
    if adRequest_ then
        adRequest_:Update(dt or 0)
        if adRequest_:IsCompleted() then
            adRequest_, adPendingFrame_ = nil, nil
            RefreshFramePicker()
        end
    end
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
    -- 头像选择器：窄屏两列，宽屏四列；头像框三列或两列。
    if pickerGrid_ then
        local pickerWidth = math.min(760, math.max(300, inner - 24))
        local cols = pickerWidth >= 620 and 4 or 2
        local tileWidth = math.floor((pickerWidth - (cols - 1) * 10) / cols)
        for _, tile in ipairs(pickerTiles_) do tile:SetWidth(tileWidth) end
        pickerGrid_:SetStyle({ width = pickerWidth })
        if framesGrid_ then
            local frameCols = pickerWidth >= 620 and 3 or 2
            local frameWidth = math.floor((pickerWidth - (frameCols - 1) * 10) / frameCols)
            for _, item in ipairs(frameTiles_) do item.tile:SetWidth(frameWidth) end
            framesGrid_:SetStyle({ width = pickerWidth })
        end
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

    -- 头像选择器：全屏遮罩 + 居中卡片，分「头像」与「头像框」两个标签页。
    pickerTiles_, pickerTileIds_, frameTiles_ = {}, {}, {}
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

    -- 头像框标签页：每格用「当前头像 + 该框」实时预览，锁定的框同样可看外观。
    local frameTileList = {}
    for _, frame in ipairs(Frames.List) do
        local hasFrame = frame.path ~= ""
        local size = 78
        local inner = hasFrame and math.floor(size * 0.78) or size
        local circle = AvatarCircle(Avatars.PathOf(ProfileService.GetAvatar()), inner,
            Avatars.ColorOf(ProfileService.GetAvatar()))
        local layer = UI.Panel { position = "absolute", left = 0, top = 0, width = size, height = size,
            backgroundImage = frame.path, backgroundFit = "contain", pointerEvents = "none",
            visible = hasFrame }
        local preview = UI.Panel { width = size, height = size, flexShrink = 0,
            justifyContent = "center", alignItems = "center", pointerEvents = "none",
            children = { circle, layer } }
        local status = Text(nil, "", 9, C.dim, { textAlign = "center", whiteSpace = "normal" })
        local tile = UI.Panel { id = "profileFrame_" .. frame.id, flexShrink = 0, padding = 10, gap = 6,
            alignItems = "center", borderWidth = 2, borderColor = C.line, backgroundColor = C.surface,
            onClick = function(_, event)
                if event and not event:IsPrimaryAction() then return end
                if adRequest_ then
                    UI.Toast.Show("广告播放中，请稍候", { duration = 2, variant = "info" })
                    return
                end
                if ProfileService.IsFrameUnlocked(frame.id) then
                    local ok, message = ProfileService.SetFrame(frame.id)
                    UI.Toast.Show(message or (ok and "头像框已更换" or "头像框更换失败"),
                        { duration = 2.5, variant = ok and "success" or "error" })
                    if not ok then return end
                    Refresh()
                    onProfileChanged_()
                else
                    StartFrameAd(frame.id)
                end
            end, children = {
                preview,
                Text(nil, frame.name, 12, C.text, { fontWeight = "bold", textAlign = "center" }),
                status,
            } }
        frameTileList[#frameTileList + 1] = tile
        frameTiles_[#frameTiles_ + 1] = { id = frame.id, tile = tile, status = status,
            circle = circle, layer = layer, size = size }
    end
    framesGrid_ = UI.Panel { id = "profileFrameGrid", flexShrink = 0, flexDirection = "row",
        flexWrap = "wrap", gap = 10, justifyContent = "center", visible = false,
        children = frameTileList }

    local function PickerTab(id, text, tab)
        local label = Text(nil, text, 12, C.dim, { fontWeight = "bold", pointerEvents = "none" })
        local panel = UI.Panel { id = id, flexShrink = 0, height = 34, paddingHorizontal = 18,
            justifyContent = "center", alignItems = "center", borderWidth = 1, borderColor = C.line,
            backgroundColor = C.surface, children = { label },
            onClick = function(_, event)
                if event and not event:IsPrimaryAction() then return end
                pickerTab_ = tab
                ApplyPickerTab()
                Page.UpdateLayout(true)
            end }
        return panel, label
    end
    tabAvatars_, tabAvatarsLabel_ = PickerTab("profileTabAvatars", "头像", "avatars")
    tabFrames_, tabFramesLabel_ = PickerTab("profileTabFrames", "会员头像框", "frames")
    local tabs = UI.Panel { flexDirection = "row", gap = 8, flexShrink = 0,
        children = { tabAvatars_, tabFrames_ } }

    picker_ = UI.Panel { id = "profileAvatarPicker", position = "absolute", left = 0, top = 0, right = 0,
        bottom = 0, visible = false, zIndex = 5, pointerEvents = "auto", backgroundColor = { 0, 6, 8, 220 },
        alignItems = "center", justifyContent = "center", children = {
            UI.Panel { width = "92%", maxWidth = 800, maxHeight = "88%", padding = 18, gap = 14,
                borderWidth = 1, borderColor = C.line, backgroundColor = { 12, 20, 22, 255 }, children = {
                    UI.Panel { width = "100%", flexDirection = "row", alignItems = "center", children = {
                        Text(nil, "形象搭配", 16, C.text, { fontWeight = "bold" }),
                        UI.Spacer(),
                        Text(nil, "会员头像框 · 看广告周租 7 天，可续费", 9, C.dim),
                    } },
                    tabs,
                    UI.ScrollView { id = "profilePickerScroll", width = "100%", flexShrink = 1, minHeight = 0,
                        scrollY = true, bounces = false, paddingRight = 6, children = {
                            UI.Panel { width = "100%", gap = 10, flexShrink = 0,
                                alignItems = "center", children = { pickerGrid_, framesGrid_ } },
                        } },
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
