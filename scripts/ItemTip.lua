-- 物资浮层详情：全项目共用，单击物品卡片弹出。
-- 自己绘制而不用 ItemTooltip：内置版本按空格分词换行，中文整句没有空格会整块溢出。
-- 这里统一用 nvgTextBox + nvgTextBoxBounds 逐个文本块测量与断行，宽高都由实测结果决定。
local UI = require("urhox-libs/UI")
local Money = require("DeploymentConfig")
local Inventory = require("TradeInventory")

---@class ItemTipModule
---@field Show fun(item: TradeItem, bounds: {x: number, y: number, w: number, h: number}?)
---@field ShowNear fun(item: TradeItem, widget: any)
---@field Attach fun(card: Panel, item: TradeItem)
---@field Hide fun()
---@field IsVisible fun(): boolean
---@field Build fun(item: TradeItem): table
local ItemTip = {}

local MAX_WIDTH = 300       -- 浮层最大宽度（基础像素）
local PADDING = 12
local RADIUS = 8

local C = {
    bg = { 16, 24, 27, 246 },
    border = { 96, 122, 118, 255 },
    name = { 236, 242, 239, 255 },
    value = { 255, 216, 84, 255 },   -- 价值高亮，和交易行的金色一致
    statKey = { 148, 168, 165, 255 },
    statValue = { 210, 224, 221, 255 },
    desc = { 168, 184, 182, 255 },
    dim = { 120, 140, 138, 255 },
}

-- 品质色：project 用中文品质名，这里映射到展示色。
local RARITY_COLORS = {
    red = { 231, 80, 85, 255 }, gold = { 239, 197, 107, 255 },
    purple = { 181, 137, 220, 255 }, blue = { 90, 154, 224, 255 },
    green = { 108, 174, 133, 255 }, white = { 168, 178, 181, 255 },
    ["红色"] = { 231, 80, 85, 255 }, ["金色"] = { 239, 197, 107, 255 },
    ["紫色"] = { 181, 137, 220, 255 }, ["蓝色"] = { 90, 154, 224, 255 },
    ["绿色"] = { 108, 174, 133, 255 }, ["白色"] = { 168, 178, 181, 255 },
}

local CATEGORY_NAMES = { rig = "胸挂", backpack = "背包", material = "物资", safe = "安全箱",
    cardpack = "卡包", item = "门禁卡" }

local state_ = {
    visible = false, item = nil, bounds = nil, opacity = 0, registered = false,
    anchor = nil,        -- 触发显示的那张卡片，用于再次点击同一张时收起
    dismissWired = false, -- 全局"点外部收起"只注册一次
}

local function RarityColor(item)
    return RARITY_COLORS[item.rarity] or RARITY_COLORS[item.grade] or C.border
end

local function EnsureRegistered()
    if state_.registered then return end
    if UI.RegisterGlobalComponent then
        UI.RegisterGlobalComponent("ItemTip", ItemTip)
        state_.registered = true
    end
    -- 手游没有鼠标离开事件，点卡片以外任何位置都要能收起浮层。
    if UI.Input and UI.Input.On and not state_.dismissWired then
        UI.Input.On("PointerDown", function(event)
            if not state_.visible then return end
            local anchor = state_.anchor
            if not anchor then ItemTip.Hide(); return end
            local r = anchor:GetAbsoluteLayoutForHitTest()
            if not r or r.w <= 0 then ItemTip.Hide(); return end
            local inside = event.x >= r.x and event.x <= r.x + r.w
                and event.y >= r.y and event.y <= r.y + r.h
            if not inside then ItemTip.Hide() end
        end, 60)
        state_.dismissWired = true
    end
end

---@param item TradeItem
---@return {name: string, rarity: string, value: string?, rows: {key: string, value: string}[], description: string}
function ItemTip.Build(item)
    local rows = {}
    rows[#rows + 1] = { key = "类型", value = CATEGORY_NAMES[item.category] or "物资" }
    if item.slots and item.slots > 0 then
        rows[#rows + 1] = { key = "容量", value = item.slots .. " 格" }
    elseif item.gridWidth and item.gridHeight then
        rows[#rows + 1] = { key = "占格", value = item.gridWidth .. " × " .. item.gridHeight }
    end
    if item.weight and item.weight ~= "" and item.weight ~= "待核实" then
        rows[#rows + 1] = { key = "重量", value = item.weight }
    end
    if item.skinKey then rows[#rows + 1] = { key = "外观", value = item.pink and "皮肤·粉色" or "皮肤" } end
    if item.cardMaxUses then
        local uses = Inventory:GetCardUses(item.id) or 0
        rows[#rows + 1] = { key = "使用", value = "每张 " .. item.cardMaxUses .. " 次 · 剩余 " .. uses .. " 次" }
    end
    if item.cardPackPerMap then
        rows[#rows + 1] = { key = "卡位", value = "每张地图 " .. item.cardPackPerMap .. " 张房卡" }
    end
    -- 广告解锁装备不消耗也不回收信用点，标价只用于价值展示会误导玩家，改为说明获取方式。
    if item.adUnlock then
        local hours = item.adSeconds and math.floor(item.adSeconds / 3600 + 0.5)
        rows[#rows + 1] = { key = "获取", value = hours and ("看广告获得（" .. hours .. " 小时）") or "看广告解锁" }
    end
    -- 价值单独成行并放大显示，这是玩家最关心的信息。
    local value
    if not item.adUnlock and item.price and item.price > 0 then
        value = Money.FormatMoney(item.price) .. " 信用点"
    end
    return { name = item.name or item.id, rarity = item.rarity or item.grade or "",
        value = value, rows = rows, description = item.description or "" }
end

-- 用实测量宽：超宽时逐次收窄断行宽度，直到文本不再越过可用区域。
-- nvgTextBoxBounds 返回 {xmin, ymin, xmax, ymax}，宽高必须用差值，不能直接用 xmax。
---@return number width
---@return number height
local function Measure(nvg, text, maxWidth)
    if text == nil or text == "" then return 0, 0 end
    -- 测量前必须固定左对齐 + 顶部基线，否则包围盒会随上一次绘制状态漂移。
    nvgFontFace(nvg, "sans")
    nvgTextAlign(nvg, NVG_ALIGN_LEFT + NVG_ALIGN_TOP)
    local breakWidth = maxWidth
    local bounds = nvgTextBoxBounds(nvg, 0, 0, breakWidth, text)
    -- 字形左右溢出时收窄，最多修正两次，避免无限逼近。
    for _ = 1, 2 do
        if not bounds or not bounds[1] or not bounds[3] then break end
        local leftOver = math.max(0, -bounds[1])
        local rightOver = math.max(0, bounds[3] - breakWidth)
        if leftOver <= 0 and rightOver <= 0 then break end
        breakWidth = math.max(1, breakWidth - leftOver - rightOver - 2)
        bounds = nvgTextBoxBounds(nvg, 0, 0, breakWidth, text)
    end
    if not bounds or not bounds[1] or not bounds[2] or not bounds[3] or not bounds[4] then
        return breakWidth, 0
    end
    local width = math.max(0, bounds[3] - bounds[1])
    local height = math.max(0, bounds[4] - bounds[2])
    return math.min(maxWidth, math.max(width, 1)), height
end

-- 按字符（不是字节）截掉末尾若干个字，中文不会被切成半个字；已无可截时返回 nil。
---@param text string
---@param removeCount integer
---@return string?
local function TrimTail(text, removeCount)
    local count = utf8.len(text)
    if not count or count <= 1 then return nil end
    local keep = count - removeCount
    if keep < 1 then return "…" end
    local byteEnd = utf8.offset(text, keep + 1)
    if not byteEnd then return nil end
    return string.sub(text, 1, byteEnd - 1) .. "…"
end

local function DrawText(nvg, text, x, y, width, color, alpha)
    if text == nil or text == "" then return end
    nvgTextAlign(nvg, NVG_ALIGN_LEFT + NVG_ALIGN_TOP)
    nvgFillColor(nvg, nvgRGBA(color[1], color[2], color[3], math.floor((color[4] or 255) * alpha)))
    nvgTextBox(nvg, x, y, width, text)
end

function ItemTip.Show(item, bounds)
    if not item then return end
    EnsureRegistered()
    state_.visible, state_.item, state_.bounds = true, item, bounds
end

-- 定位信息缺失时也要能正常显示，只是退回屏幕居中，绝不因取坐标报错。
function ItemTip.ShowNear(item, widget)
    if not item then return end
    local bounds = nil
    if widget and widget.GetAbsoluteLayoutForHitTest then
        local r = widget:GetAbsoluteLayoutForHitTest()
        if r and r.w and r.w > 0 then bounds = { x = r.x, y = r.y, w = r.w, h = r.h } end
    end
    ItemTip.Show(item, bounds)
end

function ItemTip.Hide()
    state_.visible = false
    state_.anchor = nil
end

---@return boolean
function ItemTip.IsVisible()
    return state_.visible
end

-- 绑卡片：单击显示详情，再点一次或点别处收起。
-- 手游没有鼠标悬停，所以只挂点击；不覆盖卡片已有的 onClick（选中/拖拽选择仍照常）。
-- 引擎签名差异：props.onClick(self, event)，而 props.onPointerEnter(event, widget)。
---@param card Panel
---@param item TradeItem
function ItemTip.Attach(card, item)
    if not card or not item then return end
    local click = card.props.onClick
    card.props.onClick = function(widget, event)
        if click then click(widget, event) end
        if event and event.StopPropagation then event:StopPropagation() end
        -- 同一条目重复点击即收起，切换条目则换成新内容。
        if state_.visible and state_.item == item and state_.anchor == widget then
            ItemTip.Hide()
        else
            state_.anchor = widget
            ItemTip.ShowNear(item, widget)
        end
    end
end

function ItemTip:Update(dt)
    local target = state_.visible and 1 or 0
    local speed = 14
    if state_.opacity < target then
        state_.opacity = math.min(target, state_.opacity + dt * speed)
    elseif state_.opacity > target then
        state_.opacity = math.max(target, state_.opacity - dt * speed)
    end
    if state_.opacity <= 0 and not state_.visible then state_.item = nil end
end

function ItemTip:HitTest()
    return false   -- 浮层不吃点击，不挡操作
end

function ItemTip:Render(nvg)
    local item = state_.item
    if not item or state_.opacity <= 0 then return end
    local alpha = state_.opacity
    local data = ItemTip.Build(item)
    local rarityColor = RarityColor(item)

    local contentWidth = MAX_WIDTH - PADDING * 2
    nvgFontFace(nvg, "sans")

    -- 逐块测量：名称、价值、属性、说明，全部按同一可用宽度断行。
    nvgFontSize(nvg, 15)
    local nameW, nameH = Measure(nvg, data.name, contentWidth)
    nvgFontSize(nvg, 19)
    local valueW, valueH = Measure(nvg, data.value or "", contentWidth)
    nvgFontSize(nvg, 11)
    local rowLines = {} ---@type {text: string, w: number?, h: number}[]
    local rowsW, rowsH = 0, 0
    for _, row in ipairs(data.rows) do
        local line = row.key .. "  " .. row.value
        local w, h = Measure(nvg, line, contentWidth)
        rowLines[#rowLines + 1] = { text = line, w = w, h = h }
        rowsW = math.max(rowsW, w)
        rowsH = rowsH + h + 2
    end
    local descW, descH = 0, 0
    if data.description ~= "" then
        descW, descH = Measure(nvg, data.description, contentWidth)
    end

    local gapAfterName, gapAfterValue, gapAfterRows = 6, 6, 8
    local screenW = UI.GetWidth() or 800
    local screenH = UI.GetHeight() or 600
    -- 宽度取所有文本块的实测最大宽度，再加左右内边距；同时不得超过屏幕可用宽度。
    local bodyWidth = math.max(nameW, valueW, rowsW, descW, 90)
    local width = math.min(MAX_WIDTH, screenW - 16, bodyWidth + PADDING * 2)
    width = math.max(width, 120)
    local textWidth = width - PADDING * 2

    -- 面板可能比测量时更窄（屏幕限制），按最终宽度重测一次，避免文字超框。
    if textWidth < contentWidth - 0.5 then
        nvgFontSize(nvg, 15)
        nameW, nameH = Measure(nvg, data.name, textWidth)
        nvgFontSize(nvg, 19)
        valueW, valueH = Measure(nvg, data.value or "", textWidth)
        nvgFontSize(nvg, 11)
        rowsW, rowsH = 0, 0
        for _, row in ipairs(rowLines) do
            local w, h = Measure(nvg, row.text, textWidth)
            row.w, row.h = w, h
            rowsW = math.max(rowsW, w)
            rowsH = rowsH + h + 2
        end
        if data.description ~= "" then
            descW, descH = Measure(nvg, data.description, textWidth)
        end
    end

    local height = PADDING * 2 + nameH
    if valueH > 0 then height = height + gapAfterValue + valueH end
    if #rowLines > 0 then height = height + gapAfterRows + rowsH end
    if descH > 0 then height = height + gapAfterRows + descH end
    -- 极高描述也不能顶出屏幕：按可用高度逐次砍掉末尾文字，保证任何情况下都不裁字、不溢出。
    local maxHeight = screenH - 16
    while height > maxHeight do
        local shorter = TrimTail(data.description, 4)
        if shorter == nil then break end
        data.description = shorter
        nvgFontSize(nvg, 11)
        descW, descH = Measure(nvg, data.description, textWidth)
        height = PADDING * 2 + nameH
        if valueH > 0 then height = height + gapAfterValue + valueH end
        if #rowLines > 0 then height = height + gapAfterRows + rowsH end
        if descH > 0 then height = height + gapAfterRows + descH end
    end

    -- 定位：优先卡片下方，越界翻到上方，最后夹在屏幕内。
    local x, y = 8, 8
    local bounds = state_.bounds
    if bounds then
        x = bounds.x
        y = bounds.y + bounds.h + 6
        if x + width > screenW - 8 then x = screenW - width - 8 end
        if x < 8 then x = 8 end
        if y + height > screenH - 8 then y = bounds.y - height - 6 end
        if y < 8 then y = 8 end
    else
        x, y = (screenW - width) / 2, (screenH - height) / 2
    end

    -- 面板
    nvgBeginPath(nvg)
    nvgRoundedRect(nvg, x + 1, y + 2, width, height, RADIUS)
    nvgFillColor(nvg, nvgRGBA(0, 0, 0, math.floor(90 * alpha)))
    nvgFill(nvg)
    nvgBeginPath(nvg)
    nvgRoundedRect(nvg, x, y, width, height, RADIUS)
    nvgFillColor(nvg, nvgRGBA(C.bg[1], C.bg[2], C.bg[3], math.floor(C.bg[4] * alpha)))
    nvgFill(nvg)
    nvgStrokeColor(nvg, nvgRGBA(rarityColor[1], rarityColor[2], rarityColor[3], math.floor(200 * alpha)))
    nvgStrokeWidth(nvg, 1.5)
    nvgStroke(nvg)
    -- 顶部品质色条
    nvgBeginPath(nvg)
    nvgRoundedRect(nvg, x + 4, y + 4, width - 8, 3, 1.5)
    nvgFillColor(nvg, nvgRGBA(rarityColor[1], rarityColor[2], rarityColor[3], math.floor(220 * alpha)))
    nvgFill(nvg)

    local left = x + PADDING
    local cursor = y + PADDING + 4

    nvgFontFace(nvg, "sans")
    nvgFontSize(nvg, 15)
    DrawText(nvg, data.name, left, cursor, textWidth, C.name, alpha)
    cursor = cursor + nameH

    if valueH > 0 then
        cursor = cursor + gapAfterValue
        nvgFontSize(nvg, 19)
        DrawText(nvg, data.value, left, cursor, textWidth, C.value, alpha)
        cursor = cursor + valueH
    end

    if #rowLines > 0 then
        cursor = cursor + gapAfterRows
        nvgFontSize(nvg, 11)
        for _, row in ipairs(rowLines) do
            DrawText(nvg, row.text, left, cursor, textWidth, C.statValue, alpha)
            cursor = cursor + row.h + 2
        end
    end

    if descH > 0 then
        cursor = cursor + gapAfterRows
        nvgFontSize(nvg, 11)
        DrawText(nvg, data.description, left, cursor, textWidth, C.desc, alpha)
    end
end

return ItemTip
