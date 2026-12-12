-- 交易行：基于 2D 脚手架控件树，沿用首页的战术 HUD 样式。
local UI = require("urhox-libs/UI")
local Money = require("DeploymentConfig")
local Inventory = require("TradeInventory")
local ItemTip = require("ItemTip")
local TreasureVault = require("TreasureVault")
local Ad = require("SafeCaseAd")
local GameAudio = require("GameAudio")
local TradeUI = {}
local C = {
    bg = { 9, 17, 20, 255 }, surface = { 17, 29, 32, 255 },
    border = { 48, 68, 70, 255 }, white = { 232, 239, 235, 255 },
    muted = { 136, 158, 156, 255 }, dim = { 87, 113, 111, 255 },
    green = { 72, 225, 172, 255 }, gold = { 255, 216, 84, 255 }, red = { 255, 104, 100, 255 },
}
---@type Panel?
local root_ = nil
---@type Panel?
local grid_ = nil
---@type Panel?
local detail_ = nil
---@type Panel?
local confirm_ = nil
---@type Panel?
local sidebar_ = nil
---@type ScrollView?
local list_ = nil
---@type ScrollView?
local detailScroll_ = nil
---@type Button?
local action_ = nil
---@type Button?
local equip_ = nil
---@type Button?
local adAction_ = nil
---@type Button?
local minus_ = nil
---@type Button?
local plus_ = nil
---@type Panel[]
local cards_ = {}
---@type Panel[]
local warehouseCells_ = {}
---@class TradeWarehouseEntry
---@field item TradeItem
---@field quantity number
---@field columns number
---@field rows number
---@field column number
---@field row number
---@field rotated boolean
---@field card Panel
---@type TradeWarehouseEntry[]
local warehouseEntries_ = {}
local warehouseColumns_, warehouseRows_, warehouseCellSize_ = 12, 12, 0
local warehouseMaxRows_ = 64
---@type Panel?
local warehouseGhost_ = nil
---@class TradeWarehousePointer
---@field id string
---@field panel Panel
---@field pointerId number
---@field pointerType string
---@field x number
---@field y number
---@field lastX number
---@field lastY number
---@field grabFractionX number
---@field grabFractionY number
---@field rotated boolean
---@field previewRotated boolean?
---@field dragging boolean
---@type TradeWarehousePointer?
local warehousePointer_ = nil
---@type table<string, number>
local warehouseListeners_ = {}
local warehouseSuppressClick_, warehouseLayoutDirty_ = false, false
-- 物资占格与搜刮、携行容器共用同一份定义，同类物资在交易仓库合并计数。
---@type string
local selectedId_ = ""
---@type string
local category_ = "rig"
---@type string
local tab_ = "buy"
---@type number
local quantity_ = 1
local width_, height_ = -1, -1
local revision_ = -1
local compact_ = false
local onBack_ = function() end
-- 图鉴入口：由 main 注入，避免交易行与图鉴模块互相 require 造成循环依赖。
local onCodex_ = function() end
-- 藏宝阁入口：仓库物资的拖拽落点，点击进入藏宝阁页面。
local onVault_ = function() end
---@type TreasureVault
local vault = Inventory.vault
---@type Panel?
local vaultDrop_ = nil
local vaultZoneHot_ = false

-- 藏宝阁落点：拖拽悬停时高亮；未激活时仍可点击进入激活页。
local function SetVaultZoneHot(hot)
    if not vaultDrop_ then return end
    vaultZoneHot_ = hot == true
    vaultDrop_:SetStyle({ borderColor = vaultZoneHot_ and C.gold or C.border,
        backgroundColor = vaultZoneHot_ and { 46, 38, 16, 255 } or { 16, 26, 29, 255 } })
end
---@class TradeTransaction
---@field id string
---@field quantity number
---@field tab string
---@field batch {id: string, quantity: number}[]? 一键卖出的多条目；有值时忽略 id/quantity
---@type TradeTransaction?
local pending_ = nil

-- 只有出售页的物资分类使用真实占格仓库网格；出售装备与购买页共用卡片网格。
local function IsWarehouseView()
    return tab_ == "sell" and category_ == "material"
end

-- 一键卖出：点「批量出售」进入批量模式后才显示勾选框，避免日常出售界面被勾选框干扰。
---@type table<string, boolean>
local checked_ = {}
-- 批量出售模式：为真时物品卡片显示勾选框，可多选后一次性出售。
local sellBatch_ = false

-- 广告解锁：一次只允许一个请求在飞，超时由 Update 驱动收口。
---@type SafeCaseAdRequest?
local adRequest_ = nil
---@type string?
local adPendingId_ = nil

-- 批量勾选选中态：亮绿描边 + 柔光 + 轻染色；未选中只保留品质色描边。
local CHECK_TINT = { 72, 225, 172, 30 }
local CHECK_GLOW = { { x = 0, y = 0, blur = 10, spread = 1, color = { 72, 225, 172, 110 } } }

-- 矢量勾选框：字体缺少 ☐/☑ 字形时会显示成方框乱码，改用控件库绘制。
local function BatchCheckbox(id, checked, size, top, right)
    return UI.Checkbox {
        id = id, checked = checked == true, size = size,
        position = "absolute", top = top or 4, right = right or 4, width = size, height = size,
        pointerEvents = "none", borderWidth = 1.5,
        borderRadius = math.max(2, math.floor(size * 0.22)),
        checkedBgColor = C.green, checkedBorderColor = C.green, checkmarkColor = { 6, 26, 21, 255 },
        uncheckedBgColor = { 7, 15, 17, 215 }, uncheckedBorderColor = { 108, 134, 132, 255 },
        uncheckedHoverBgColor = { 7, 15, 17, 215 }, uncheckedHoverBorderColor = { 108, 134, 132, 255 },
        checkedHoverBgColor = C.green, checkedHoverBorderColor = C.green,
    }
end

-- 未选中时悬停只提亮品质色，避免和选中态的亮绿混淆。
local function BatchHoverBorder(item)
    local color = item.category == "material" and item.color or C.border
    return { math.min(255, math.floor(color[1] * 1.5)), math.min(255, math.floor(color[2] * 1.5)),
        math.min(255, math.floor(color[3] * 1.5)), 255 }
end

local function CheckedIds()
    local ids = {}
    if not sellBatch_ then return ids end
    for _, item in ipairs(Inventory.Items) do
        if checked_[item.id] and Inventory:IsSellable(item.id) and Inventory:GetCount(item.id) > 0 then
            ids[#ids + 1] = item.id
        end
    end
    return ids
end

local function CheckedTotals()
    local entries, total = {}, 0
    for _, id in ipairs(CheckedIds()) do
        local quantity = Inventory:GetCount(id)
        entries[#entries + 1] = { id = id, quantity = quantity }
        total = total + Inventory:GetSellPrice(id) * quantity
    end
    return entries, total
end

-- 当前分类下所有可出售且持有的物品，供「全选」使用；已勾选的其他分类不受影响。
local function SellableIds()
    local ids = {}
    for _, item in ipairs(Inventory.Items) do
        if item.category == category_ and Inventory:IsSellable(item.id) and Inventory:GetCount(item.id) > 0 then
            ids[#ids + 1] = item.id
        end
    end
    return ids
end

local function ToggleCheck(id)
    if pending_ or not sellBatch_ then return end
    checked_[id] = not checked_[id] or nil
    TradeUI.Refresh()
end

TradeUI.ToggleCheck = ToggleCheck

-- 全选/取消全选：只作用于当前分类下可出售的物品，避免误把别的分类一并勾上。
function TradeUI.ToggleSelectAll()
    if pending_ or not sellBatch_ then return end
    local ids = SellableIds()
    if #ids == 0 then return end
    local allChecked = true
    for _, id in ipairs(ids) do
        if not checked_[id] then allChecked = false; break end
    end
    for _, id in ipairs(ids) do checked_[id] = (not allChecked) or nil end
    TradeUI.Refresh()
end

---@return boolean
local function IsAllChecked()
    local ids = SellableIds()
    if #ids == 0 then return false end
    for _, id in ipairs(ids) do
        if not checked_[id] then return false end
    end
    return true
end

local function ClearChecked()
    checked_ = {}
end

local function StopScroll(scroll)
    if not scroll then return end
    scroll.state.isDragging = false
    scroll.state.velocityX, scroll.state.velocityY = 0, 0
    scroll:CancelSnap_()
end

local function ResetWarehousePointer(cancelPress)
    local pointer = warehousePointer_
    warehousePointer_ = nil
    SetVaultZoneHot(false)
    if pointer then
        pointer.panel.state.isDragging = false
        pointer.panel:SetStyle({ opacity = 1 })
        if cancelPress then
            warehouseSuppressClick_ = true
            UI.CancelPointer(pointer.pointerId, pointer.pointerType)
        end
    end
    if warehouseGhost_ then warehouseGhost_:Hide() end
    local preview = grid_ and grid_:FindById("tradeWarehouseCarryPreview")
    if preview then preview:Hide() end
end

local function TradeScroll(props)
    local scroll = UI.ScrollView(props)
    ---@type fun(self: ScrollView, event: GestureEvent): boolean
    local panStart = scroll.OnPanStart
    ---@type fun(self: ScrollView, event: GestureEvent)
    local panMove = scroll.OnPanMove
    ---@type fun(self: ScrollView, dt: number)
    local update = scroll.Update
    local function WarehousePress() return scroll == list_ and warehousePointer_ ~= nil end
    scroll.OnWheel = function(self, dx, dy)
        if pending_ then return end
        if WarehousePress() then
            -- 默认 OnWheel 会 CancelPointer；拖物资时只滚动目标，不取消仍按住的鼠标。
            local amount = GetPlatform and GetPlatform() == "Web" and 0.4 or 40
            self:ScrollBy(self.props.scrollX and -dx * amount or 0, self.props.scrollY and -dy * amount or 0)
            self.scrollbarOpacity_, self.scrollbarFadeTimer_ = 1, 1
            return
        end
        UI.ScrollView.OnWheel(self, dx, dy)
    end
    scroll.OnPanStart = function(self, event)
        if pending_ or WarehousePress() then return false end
        return panStart(scroll, event)
    end
    scroll.OnPanMove = function(_, event)
        if pending_ or WarehousePress() then StopScroll(scroll); return end
        panMove(scroll, event)
    end
    scroll.Update = function(_, dt)
        if pending_ or WarehousePress() then
            StopScroll(scroll)
            scroll:UpdateContentSize()
            return
        end
        update(scroll, dt)
    end
    return scroll
end

local function Text(id, text, size, color, props)
    local p = props or {}
    p.id, p.text, p.fontSize = id, text, size
    p.fontColor = color or C.white
    return UI.Label(p)
end

local function Button(id, text, callback, props)
    local p = props or {}
    p.id, p.text, p.onClick = id, text, function(_, event)
        if event and not event:IsPrimaryAction() then return end
        callback()
    end
    p.fontSize, p.fontWeight = p.fontSize or 11, "bold"
    p.height = p.height or 40
    p.borderRadius, p.borderWidth = 0, p.borderWidth or 1
    p.borderColor = p.borderColor or C.border
    p.backgroundColor = p.backgroundColor or { 22, 37, 39, 255 }
    p.hoverBackgroundColor = p.hoverBackgroundColor or { 38, 60, 58, 255 }
    p.pressedBackgroundColor = p.pressedBackgroundColor or { 12, 25, 27, 255 }
    p.disabledBackgroundColor, p.disabledTextColor = { 29, 40, 42, 255 }, C.dim
    p.textColor, p.boxShadow = p.textColor or C.white, false
    return UI.Button(p)
end

-- 剩余有效期压缩成「11 小时 40 分」这种短文案，避免详情行被撑爆。
---@param seconds number
---@return string
local function FormatRemaining(seconds)
    local total = math.max(0, math.floor(seconds))
    if total >= 3600 then
        return math.floor(total / 3600) .. " 小时 " .. math.floor(total % 3600 / 60) .. " 分"
    end
    return math.max(1, math.floor(total / 60)) .. " 分钟"
end

-- 广告租用/解锁时长文案，避免把卡包的 24/48 小时写成固定 12 小时。
---@param item TradeItem
---@return string?
local function AdDuration(item)
    if not item.adSeconds then return nil end
    return math.floor(item.adSeconds / 3600 + 0.5) .. " 小时"
end

local function SetText(id, text, color)
    if not root_ then return end
    local label = root_:FindById(id) --[[@as Label?]]
    if label then
        label:SetText(text)
        if color then label:SetFontColor(color) end
    end
end

local function RefreshVaultStrip()
    if not vaultDrop_ then return end
    local visible = IsWarehouseView()
    vaultDrop_:SetVisible(visible)
    if not visible then return end
    local activated = vault:IsActivated()
    SetText("tradeVaultHint", activated and "拖拽仓库物资到这里即可存入；点击打开藏宝阁"
        or "未激活 · 点击查看激活方式（1,000 万信用点）", activated and C.dim or C.gold)
    SetText("tradeVaultCount", activated and ("已收藏 " .. vault:GetTotal() .. " 件") or "")
end

local function DestroyChildren(widget)
    local copy = {}
    for i, child in ipairs(widget:GetChildren()) do copy[i] = child end
    for _, child in ipairs(copy) do child:Destroy() end
end

local function GetSelectedItem()
    local item = Inventory:GetItem(selectedId_)
    -- 广告解锁装备 purchasable=false，但要能一直显示详情直到解锁。
    local buyable = item ~= nil and (item.purchasable ~= false or item.adUnlock == true)
    if not item or item.category ~= category_ or (tab_ == "buy" and not buyable)
        or (tab_ == "sell" and (not Inventory:IsSellable(selectedId_) or Inventory:GetCount(selectedId_) < 1)) then
        selectedId_ = ""
        return nil
    end
    return item
end

-- 皮肤变体与原版共用容量和分袋，只是外观不同；按原版 ID 找到全部皮肤。
---@param baseId string
---@return TradeItem[]
local function SkinVariantsOf(baseId)
    local variants = {}
    for _, entry in ipairs(Inventory.Items) do
        if entry.baseId == baseId then variants[#variants + 1] = entry end
    end
    return variants
end

-- 品质色贯穿整张物资卡片；暗化同一色相保留图片与文字对比，选中状态只改变边框。
function TradeUI.ItemBackground(item)
    local color = item.color
    return { direction = "to-bottom-right",
        from = { math.floor(color[1] * 0.52), math.floor(color[2] * 0.52), math.floor(color[3] * 0.52), 255 },
        to = { math.floor(color[1] * 0.24), math.floor(color[2] * 0.24), math.floor(color[3] * 0.24), 255 } }
end

-- 优先使用用户提供的本地图片，未提供图片的旧装备和物资仍使用控件示意。
local function UprightItemArt(item, height, transparent)
    if item.image then
        return UI.Panel { width = "100%", height = height, pointerEvents = "none", padding = 3,
            backgroundColor = false, backgroundGradient = item.cardGradient, boxShadow = false,
            children = { UI.Panel { width = "100%", height = "100%", backgroundImage = item.image,
                backgroundFit = "contain", backgroundColor = false, boxShadow = false, pointerEvents = "none" } } }
    end
    local pieces = {}
    local function Shape(left, top, width, h, color, border)
        pieces[#pieces + 1] = UI.Panel {
            position = "absolute", left = left, top = top, width = width, height = h,
            backgroundColor = color, borderWidth = border and 1 or 0,
            borderColor = { 143, 159, 141, 180 }, pointerEvents = "none",
        }
    end
    local fabric = item.category == "backpack" and { 68, 82, 66, 255 } or { 91, 96, 71, 255 }
    if item.category == "rig" then
        Shape("28%", "12%", "12%", "38%", fabric, true)
        Shape("60%", "12%", "12%", "38%", fabric, true)
        Shape("24%", "39%", "52%", "48%", fabric, true)
        Shape("47%", "39%", "6%", "48%", { 33, 45, 38, 255 })
        for i = 1, 4 do
            Shape((25 + (i - 1) * 13) .. "%", "57%", "11%", "26%", { 58, 67, 50, 255 }, true)
            Shape((27 + (i - 1) * 13) .. "%", "60%", "7%", "5%", { 146, 151, 119, 255 })
        end
        Shape("27%", "43%", "16%", "8%", { 43, 54, 45, 255 })
        Shape("57%", "43%", "16%", "8%", { 43, 54, 45, 255 })
    elseif item.category == "backpack" then
        Shape("39%", "7%", "22%", "14%", { 33, 46, 38, 255 }, true)
        Shape("30%", "17%", "40%", "73%", fabric, true)
        Shape("25%", "42%", "8%", "35%", { 48, 62, 48, 255 }, true)
        Shape("67%", "42%", "8%", "35%", { 48, 62, 48, 255 }, true)
        Shape("34%", "47%", "32%", "36%", { 49, 66, 50, 255 }, true)
        Shape("35%", "48%", "30%", "4%", { 119, 134, 108, 255 })
        Shape("38%", "20%", "5%", "65%", { 32, 44, 35, 255 })
        Shape("57%", "20%", "5%", "65%", { 32, 44, 35, 255 })
    elseif item.category == "safe" then
        -- 安全箱外观尚未设计，只展示文字，不绘制箱体或使用图片。
        pieces[#pieces + 1] = Text(nil, "外观待设计", 9, C.dim, {
            width = "100%", height = "100%", textAlign = "center", verticalAlign = "middle", pointerEvents = "none",
        })
    elseif item.id == "documents" then
        Shape("28%", "24%", "48%", "61%", { 125, 119, 92, 255 }, true)
        Shape("24%", "17%", "48%", "61%", { 179, 172, 141, 255 }, true)
        Shape("29%", "26%", "26%", "5%", { 67, 79, 70, 255 })
        for i = 1, 4 do Shape("29%", (36 + i * 7) .. "%", "33%", "2%", { 100, 112, 92, 255 }) end
        Shape("49%", "60%", "18%", "11%", { 146, 68, 51, 255 })
    else
        Shape("23%", "59%", "53%", "19%", { 128, 93, 38, 255 }, true)
        Shape("29%", "40%", "41%", "23%", { 215, 164, 64, 255 }, true)
        Shape("35%", "23%", "29%", "20%", { 244, 204, 105, 255 }, true)
        Shape("38%", "27%", "23%", "4%", { 255, 230, 168, 255 })
    end
    return UI.Panel {
        width = "100%", height = height, pointerEvents = "none",
        backgroundGradient = not transparent and { direction = "to-bottom", from = { 27, 44, 43, 255 }, to = { 12, 24, 26, 255 } } or nil,
        overflow = "hidden", children = pieces,
    }
end

-- 旋转仅作用于物品图，文字与卡片边框保持正向；先交换图层宽高再绕中心转动，避免被裁剪。
local function ItemArt(item, height, transparent, rotated)
    local art = UprightItemArt(item, rotated and "100%" or height, transparent)
    if not rotated then
        if item.category == "material" and not transparent then art:SetStyle({ backgroundGradient = TradeUI.ItemBackground(item) }) end
        return art
    end
    local frame = UI.Panel { id = "carryRotatedArt", width = "100%", height = height,
        pointerEvents = "none", overflow = "hidden", children = { art } }
    local previousWidth, previousHeight = -1, -1
    frame.Update = function(self)
        local r = self:GetLayout()
        if r.w ~= previousWidth or r.h ~= previousHeight then
            previousWidth, previousHeight = r.w, r.h
            art:SetStyle({ position = "absolute", width = r.h, height = r.w,
                left = (r.w - r.h) / 2, top = (r.h - r.w) / 2, rotate = 90, transformOrigin = "center" })
        end
    end
    return frame
end

TradeUI.ItemArt = ItemArt

-- 独立袋之间留出明显空隙，袋内格子仍保持连通。
TradeUI.CompartmentGap = 8

-- 交易仓库和行动整备共用基础格子尺寸，不依赖另一个页面是否已打开。
function TradeUI.GetInventoryCellSize(w, h)
    local compact = w < 1100 or h < 590
    local middleWidth = w < 850 and 235 or compact and 295 or math.min(430, w * 0.31)
    return math.max(30, math.min(54, math.floor((middleWidth - 24 - 4 * TradeUI.CompartmentGap) / 5)))
end

local function CompartmentPreview(item)
    local pockets = item.compartments
    if not pockets then return nil end
    local columns, rows = Inventory:GetContainerSize(item.category, { [item.category] = item.id })
    local gap = #pockets > 1 and 6 or 0
    local size = math.min(16, math.floor((150 - math.max(0, columns - 1) * gap) / math.max(1, columns)))
    local panel = UI.Panel { id = "tradeCompartmentPreview", width = "100%",
        height = rows * (size + gap), pointerEvents = "none" }
    for index, pocket in ipairs(pockets) do
        local bag = UI.Panel { position = "absolute", left = (pocket.column - 1) * (size + gap),
            top = (pocket.row - 1) * (size + gap), width = pocket.width * size, height = pocket.height * size }
        for row = 1, pocket.height do
            for column = 1, pocket.width do
                bag:AddChild(UI.Panel { id = "tradePreviewCell_" .. index .. "_" .. row .. "_" .. column,
                    position = "absolute", left = (column - 1) * size, top = (row - 1) * size,
                    width = size, height = size, backgroundColor = { 26, 44, 46, 255 },
                    borderWidth = 1, borderColor = C.border })
            end
        end
        panel:AddChild(bag)
    end
    return panel
end

local function WarehouseCard(item, quantity, rotated)
    local color = item.color
    local isChecked = sellBatch_ and checked_[item.id] == true
    local card = UI.Panel {
        id = "tradeItem_" .. item.id, position = "absolute", width = 120, height = 120,
        borderWidth = isChecked and 2 or 1, borderColor = isChecked and C.green or color,
        boxShadow = isChecked and CHECK_GLOW or false,
        zIndex = 2, overflow = "hidden",
        backgroundGradient = TradeUI.ItemBackground(item),
        onClick = function(widget, event)
            if event and not event:IsPrimaryAction() then return end
            if warehouseSuppressClick_ or warehousePointer_ and warehousePointer_.dragging then return end
            -- 批量模式整卡点击即勾选/取消，不再依赖角落的小按钮。
            if sellBatch_ then ToggleCheck(item.id) else TradeUI.SelectItem(item.id) end
            -- 手游单击即弹详情；右侧常驻面板同时更新，两者内容一致。
            if not sellBatch_ then ItemTip.ShowNear(item, widget) end
        end,
        onPointerEnter = function(_, widget)
            if pending_ then return end
            if sellBatch_ then
                widget:SetStyle({ borderColor = checked_[item.id] and C.green or BatchHoverBorder(item) })
            else
                widget:SetStyle({ borderColor = C.green })
            end
        end,
        onPointerLeave = function(_, widget)
            if sellBatch_ then
                widget:SetStyle({ borderColor = checked_[item.id] and C.green or color })
            else
                widget:SetStyle({ borderColor = selectedId_ == item.id and C.green or color })
            end
        end,
    }
    card.props.onPointerDown = function(event)
        if not TradeUI.IsVisible() or tab_ ~= "sell" or pending_ or warehousePointer_
            or not event:IsPrimaryAction() then return end
        local r = card:GetAbsoluteLayoutForHitTest()
        if r.w <= 0 or r.h <= 0 then return end
        warehouseSuppressClick_ = false
        -- 按完整占格区域取抓取比例（卡片每边内缩 2px），旋转时按新宽高重算抓取格。
        warehousePointer_ = { id = item.id, panel = card, pointerId = event.pointerId,
            pointerType = event.pointerType, x = event.x, y = event.y, lastX = event.x, lastY = event.y,
            grabFractionX = math.max(0, math.min(0.999999, (event.x - r.x + 2) / (r.w + 4))),
            grabFractionY = math.max(0, math.min(0.999999, (event.y - r.y + 2) / (r.h + 4))),
            rotated = rotated == true, dragging = false }
        StopScroll(list_)
    end
    card.props.onPointerCancel = function(event)
        if warehousePointer_ and warehousePointer_.pointerId == event.pointerId then ResetWarehousePointer(false) end
    end
    card.props.onPanStart = function()
        if warehousePointer_ and warehousePointer_.panel == card then card.state.isDragging = true end
    end
    card.OnPanMove = function() end
    card.OnPanEnd = function() card.state.isDragging = false end
    card:AddChild(UI.Panel {
        id = "tradeWarehouseArt_" .. item.id,
        position = "absolute", left = 5, top = 4, right = 5, bottom = 4,
        pointerEvents = "none", children = { ItemArt(item, "100%", true, rotated) },
    })
    card:AddChild(UI.Panel { position = "absolute", left = 0, top = 0, bottom = 0, width = 3,
        backgroundColor = color, pointerEvents = "none" })
    card:AddChild(Text("tradeItemName_" .. item.id, item.name, 9, C.white, {
        position = "absolute", top = 3, left = 8, right = sellBatch_ and 24 or 8, height = 14, maxLines = 1,
    }))
    card:AddChild(Text("tradeOwned_" .. item.id, "×" .. quantity, 8, C.white, {
        position = "absolute", right = 4, bottom = 3, height = 12, paddingHorizontal = 4,
        backgroundColor = { 7, 15, 17, 230 }, fontWeight = "bold", verticalAlign = "middle",
    }))
    card:AddChild(Text(nil, item.rarity, 8, color, {
        position = "absolute", bottom = 3, left = 8, height = 12, verticalAlign = "middle",
    }))
    -- 批量出售：选中时整卡加一层呼吸感绿光与轻染色，右上角矢量勾选框标示状态。
    if sellBatch_ then
        card:AddChild(UI.Panel { id = "tradeCheckTint_" .. item.id, position = "absolute",
            left = 0, top = 0, right = 0, bottom = 0, backgroundColor = CHECK_TINT,
            pointerEvents = "none", visible = isChecked })
        card:AddChild(BatchCheckbox("tradeCheck_" .. item.id, isChecked, 16))
    end
    return card
end

local function RefreshWarehouse()
    if not grid_ then return end
    warehouseColumns_, warehouseMaxRows_ = Inventory:GetMaterialWarehouseSize()
    warehouseRows_ = math.max(12, math.min(warehouseMaxRows_, warehouseRows_))
    local layout = Inventory:GetMaterialWarehouseLayout()
    grid_:SetStyle({ flexDirection = "column", flexWrap = "no-wrap", gap = 0,
        padding = 0, overflow = "hidden", backgroundColor = { 12, 22, 25, 255 } })
    for _, item in ipairs(Inventory.Items) do
        local quantity = Inventory:GetCount(item.id)
        local position = layout[item.id]
        if item.category == "material" and quantity > 0 and position then
            local w, h = Inventory:GetMaterialFootprint(item.id)
            local columns, rows = position.rotated and h or w, position.rotated and w or h
            local card = WarehouseCard(item, quantity, position.rotated)
            warehouseEntries_[#warehouseEntries_ + 1] = {
                item = item, quantity = quantity, columns = columns, rows = rows,
                column = position.column, row = position.row, rotated = position.rotated == true, card = card,
            } --[[@as TradeWarehouseEntry]]
            warehouseRows_ = math.min(warehouseMaxRows_, math.max(warehouseRows_, position.row + rows - 1 + 6))
            cards_[#cards_ + 1] = card
            grid_:AddChild(card)
        end
    end
    print("[交易仓库] 真实布局刷新，物资种类：" .. #warehouseEntries_ .. "，同类合并计数")
end

local function LayoutWarehouse(cellSize)
    if not grid_ then return end
    local columns, rows = warehouseColumns_, warehouseRows_
    grid_:SetStyle({ width = columns * cellSize, minWidth = columns * cellSize,
        height = rows * cellSize, flexShrink = 0 })
    if warehouseCellSize_ ~= cellSize or #warehouseCells_ ~= columns * rows then
        for _, cell in ipairs(warehouseCells_) do cell:Destroy() end
        warehouseCells_ = {}
        warehouseCellSize_ = cellSize
        for row = 1, rows do
            for column = 1, columns do
                local cell = UI.Panel {
                    id = "tradeWarehouseCell_" .. row .. "_" .. column,
                    position = "absolute", left = (column - 1) * cellSize, top = (row - 1) * cellSize,
                    width = cellSize, height = cellSize, borderWidth = 1, borderColor = { 39, 55, 58, 255 },
                    backgroundColor = (row + column) % 2 == 0 and { 18, 28, 31, 255 } or { 15, 25, 28, 255 },
                    pointerEvents = "none",
                }
                warehouseCells_[#warehouseCells_ + 1] = cell
                grid_:AddChild(cell)
            end
        end
    end
    -- [1..12] 固定逻辑列；64 行为持久化上限，不因视口宽度重新装箱。
    -- 真实矩形由 Inventory 校验：擦边不算重叠，旋转交换宽高，预览与提交共享同一落点。
    for _, entry in ipairs(warehouseEntries_) do
        local cardWidth, cardHeight = entry.columns * cellSize - 4, entry.rows * cellSize - 4
        entry.card:SetStyle({ left = (entry.column - 1) * cellSize + 2, top = (entry.row - 1) * cellSize + 2,
            width = cardWidth, height = cardHeight })
        -- 勾选框随卡片尺寸缩放，避免 1×1 小格上盖住物资图标。
        local badge = entry.card:FindById("tradeCheck_" .. entry.item.id) --[[@as Checkbox?]]
        if badge then
            local size = math.max(12, math.min(20, math.floor(math.min(cardWidth, cardHeight) * 0.34)))
            badge.props.size = size
            badge:SetStyle({ width = size, height = size, top = 3, right = 3,
                borderRadius = math.max(2, math.floor(size * 0.22)) })
        end
        -- 批量模式下一列宽的小卡放不下名字和勾选框，隐藏名字只保留图标、品质与数量。
        local name = entry.card:FindById("tradeItemName_" .. entry.item.id)
        if name then name:SetVisible(not sellBatch_ or entry.columns > 1) end
    end
    -- 延迟 require：CarryInteraction 引用 TradeUI，不能在本模块顶部加载。
    local interaction = require("CarryInteraction")
    interaction.Configure(grid_, "materialWarehouse", 1,
        { column = 1, row = 1, width = columns, height = warehouseMaxRows_ }, cellSize)
end

local function Contains(widget, x, y)
    local r = widget:GetAbsoluteLayoutForHitTest()
    return x >= r.x and x < r.x + r.w and y >= r.y and y < r.y + r.h
end

local function VaultHover(x, y)
    return vaultDrop_ ~= nil and vaultDrop_:IsVisible() and Contains(vaultDrop_, x, y)
end

local function WarehouseDrop(pointer, x, y)
    if not grid_ or not list_ or not Contains(list_, x, y) or not Contains(grid_, x, y) then return nil end
    local interaction = require("CarryInteraction")
    return interaction.Resolve(grid_, pointer.id, x, y, pointer, function(candidate)
        return Inventory:CanPlaceMaterialWarehouseItem(pointer.id, candidate.column, candidate.row, candidate.rotated)
    end)
end

local function UpdateWarehouseDrag(pointer)
    if not grid_ or not warehouseGhost_ or not root_ then return end
    local x, y = pointer.lastX, pointer.lastY
    local interaction = require("CarryInteraction")
    local preview = grid_:FindById("tradeWarehouseCarryPreview")
    if preview then preview:Hide() end
    local overVault = VaultHover(x, y)
    if vaultZoneHot_ ~= overVault then SetVaultZoneHot(overVault) end
    local position, width, height, valid = nil, nil, nil, false
    if not overVault then position, width, height, valid = WarehouseDrop(pointer, x, y) end
    if position then
        pointer.previewRotated = position.rotated
        interaction.Preview(grid_, position, width, height, valid, "tradeWarehouse")
    end
    local rotation = pointer.previewRotated
    if rotation == nil then rotation = pointer.rotated end
    local w, h = Inventory:GetMaterialFootprint(pointer.id)
    local ghostWidth, ghostHeight = (rotation and h or w) * warehouseCellSize_, (rotation and w or h) * warehouseCellSize_
    if warehouseGhost_.props.carryArtId ~= pointer.id or warehouseGhost_.props.carryArtRotated ~= rotation then
        DestroyChildren(warehouseGhost_)
        local item = Inventory:GetItem(pointer.id)
        if item then
            warehouseGhost_:AddChild(ItemArt(item, "100%", true, rotation))
            warehouseGhost_:SetStyle({ backgroundGradient = TradeUI.ItemBackground(item) })
        end
        warehouseGhost_.props.carryArtId, warehouseGhost_.props.carryArtRotated = pointer.id, rotation
    end
    local r = root_:GetAbsoluteLayoutForHitTest()
    -- 浮影保持真实占格宽高，不使用 CarryInteraction 的 160px 缩略限制；整个子树不可命中。
    warehouseGhost_:SetStyle({ left = x - r.x - ghostWidth * pointer.grabFractionX,
        top = y - r.y - ghostHeight * pointer.grabFractionY, width = ghostWidth, height = ghostHeight,
        borderColor = overVault and C.gold or (position and valid and C.green or C.red) })
    warehouseGhost_:Show()
end

---@param event PointerEvent
local function WarehousePointerMove(event)
    local pointer = warehousePointer_
    if not pointer or pointer.pointerId ~= event.pointerId then return end
    if not TradeUI.IsVisible() or tab_ ~= "sell" or pending_ then ResetWarehousePointer(true); return end
    -- 全局 Input Listener 使用物理像素，控件回调及 GetAbsoluteLayoutForHitTest 使用基准像素。
    pointer.lastX, pointer.lastY = event.x / UI.GetScale(), event.y / UI.GetScale()
    if not pointer.dragging and math.abs(pointer.lastX - pointer.x) + math.abs(pointer.lastY - pointer.y) > 10 then
        pointer.dragging, warehouseSuppressClick_ = true, true
        pointer.panel.state.isDragging = true
        pointer.panel:SetStyle({ opacity = 0.45 })
        print("[交易仓库] 开始拖拽：" .. pointer.id)
    end
    if pointer.dragging then UpdateWarehouseDrag(pointer) end
end

---@param event PointerEvent
local function WarehousePointerUp(event)
    local pointer = warehousePointer_
    if not pointer or pointer.pointerId ~= event.pointerId or not event:IsPrimaryAction() then return end
    if not TradeUI.IsVisible() or tab_ ~= "sell" or pending_ then ResetWarehousePointer(true); return end
    if not pointer.dragging then ResetWarehousePointer(false); return end
    local x, y = event.x / UI.GetScale(), event.y / UI.GetScale()
    UI.Layout()
    local id = pointer.id
    local overVault = VaultHover(x, y)
    local position, _, _, valid = nil, nil, nil, false
    if not overVault then position, _, _, valid = WarehouseDrop(pointer, x, y) end
    ResetWarehousePointer(true)
    local ok, message = false, "已取消拖拽，物资保留原位"
    if overVault then
        ok, message = vault:Deposit(id)
    elseif position and valid then
        ok, message = Inventory:MoveMaterialWarehouseItem(id, position.column, position.row, position.rotated)
    elseif position then message = "物资重叠或超出仓库边界，保留原位" end
    if ok then warehouseLayoutDirty_ = true end
    SetText("tradeStatus", message, ok and C.green or C.red)
    print("[交易仓库] " .. message)
    -- 仅改布局，不改选中/数量；刷新留到 Update，避免 PointerUp 分发时销毁源卡片。
end

local function UpdateWarehouseScroll(dt)
    local pointer = warehousePointer_
    if not list_ or not IsWarehouseView() or pending_ then return end
    local _, sy = list_:GetScroll()
    local r = list_:GetAbsoluteLayoutForHitTest()
    if warehouseRows_ < warehouseMaxRows_ and sy + r.h >= warehouseRows_ * warehouseCellSize_ - warehouseCellSize_ then
        warehouseRows_ = math.min(warehouseMaxRows_, warehouseRows_ + 12)
        LayoutWarehouse(warehouseCellSize_)
        UI.Layout()
        list_:UpdateContentSize()
    end
    if not pointer or not pointer.dragging then return end
    -- 触摸/鼠标拖到视口边缘可自动横纵滚动；内容原点自带滚动偏移，不叠加第二遍。
    local x, y = pointer.lastX, pointer.lastY
    if Contains(list_, x, y) then
        local edge = math.min(24, r.w / 4, r.h / 4)
        local step = warehouseCellSize_ * 7.2 * math.max(0, math.min(dt or 1 / 60, 0.1))
        local dx = x < r.x + edge and -step or x > r.x + r.w - edge and step or 0
        local dy = y < r.y + edge and -step or y > r.y + r.h - edge and step or 0
        if dx ~= 0 or dy ~= 0 then list_:ScrollBy(dx, dy) end
    end
    UpdateWarehouseDrag(pointer)
end

local function GetLimit()
    if tab_ == "sell" then return math.max(1, math.min(99, Inventory:GetCount(selectedId_))) end
    local item = Inventory:GetItem(selectedId_)
    -- 广告解锁装备不走信用点，数量固定 1 件，避免出现买多件的入口。
    if item and item.adUnlock then return 1 end
    return item and math.max(1, math.min(99, math.floor(Inventory:GetBalance() / item.price))) or 1
end

local function RefreshGrid()
    if not grid_ then return end
    ResetWarehousePointer(true)
    DestroyChildren(grid_)
    cards_, warehouseCells_, warehouseEntries_ = {}, {}, {}
    warehouseCellSize_ = 0
    -- 只有物资仓库使用真实占格网格；出售装备与购买页共用卡片网格。
    if IsWarehouseView() then RefreshWarehouse(); return end
    grid_:SetStyle({ width = "100%", minWidth = 0, flexDirection = "row", flexWrap = "wrap", gap = 12,
        overflow = "visible", height = "auto", backgroundColor = { 0, 0, 0, 0 } })
    local count = 0
    local batchMode = tab_ == "sell" and sellBatch_
    for _, item in ipairs(Inventory.Items) do
        local owned = Inventory:GetCount(item.id)
        local sellable = tab_ == "sell" and Inventory:IsSellable(item.id) and owned > 0
        -- 购买页的皮肤通过详情里的选择器购买，不单独占卡片；出售页已持有的皮肤照常显示。
        -- 广告解锁的装备（红级背包本体与皮肤）purchasable=false，但要能出现在购买页里解锁。
        if (not item.skinKey or tab_ == "sell") and item.category == category_
            and (sellable or tab_ == "buy" and (item.purchasable ~= false or item.adUnlock == true)) then
            count = count + 1
            local unit = tab_ == "sell" and Inventory:GetSellPrice(item.id) or item.price
            local adLocked = tab_ == "buy" and item.adUnlock == true and owned < 1
            local checked = batchMode and checked_[item.id] == true
            local card = UI.Panel {
                id = "tradeItem_" .. item.id, height = compact_ and 216 or 240, minWidth = 0,
                borderWidth = checked and 2 or 1,
                borderColor = checked and C.green or (item.cardGradient and { 198, 64, 64, 255 } or C.border),
                boxShadow = checked and CHECK_GLOW or false,
                backgroundColor = item.cardGradient and false or C.surface,
                backgroundGradient = item.cardGradient,
                padding = 10, gap = 7, overflow = "hidden",
                onClick = function(_, event)
                    if event and not event:IsPrimaryAction() then return end
                    -- 批量模式整卡点击即勾选/取消，不再依赖角落的小按钮。
                    if batchMode then ToggleCheck(item.id) else TradeUI.SelectItem(item.id) end
                end,
                children = {
                    UI.Panel { height = 19, paddingRight = batchMode and 24 or 0, flexDirection = "row", pointerEvents = "none", children = {
                        Text(nil, item.rarity, 9, item.color), UI.Spacer(), Text(nil, item.code, 7, C.dim) } },
                    ItemArt(item, compact_ and 94 or 114),
                    Text(nil, item.name, 11, C.white, { width = "100%", maxLines = 1 }),
                    Text(nil, (tab_ == "sell" or item.category == "material") and "可售数量  " .. owned
                        or item.cardMaxUses and ("每张 " .. item.cardMaxUses .. " 次 · 剩余 "
                            .. (Inventory:GetCardUses(item.id) or 0) .. " 次")
                        or item.cardPackPerMap and ("每地图 " .. item.cardPackPerMap .. " 张房卡")
                        or "容量  " .. item.slots .. " 格", 9, C.muted),
                    UI.Panel { flexDirection = "row", height = 23, alignItems = "center", pointerEvents = "none", children = {
                        -- 广告解锁装备不标信用点价格，改成获取方式，避免玩家以为要花钱买。
                        Text(nil, adLocked and (item.category == "cardpack" and "看广告租用" or "看广告解锁")
                            or Money.FormatMoney(unit), 12, C.gold,
                            { fontWeight = "bold" }), UI.Spacer(),
                        Text("tradeOwned_" .. item.id, owned > 0 and "持有 " .. owned or "未持有", 8, C.dim),
                    } },
                },
            }
            -- 批量出售：选中时整卡绿光染色，右上角矢量勾选框标示状态。
            if batchMode then
                card:AddChild(UI.Panel { id = "tradeCheckTint_" .. item.id, position = "absolute",
                    left = 0, top = 0, right = 0, bottom = 0, backgroundColor = CHECK_TINT,
                    pointerEvents = "none", visible = checked })
                card:AddChild(BatchCheckbox("tradeCheck_" .. item.id, checked, 18, 8, 8))
            end
            cards_[count] = card
            grid_:AddChild(card)
        end
    end
end

local function RefreshDetail()
    if not detail_ then return end
    if detailScroll_ then detailScroll_:ScrollToTop() end
    DestroyChildren(detail_)
    equip_ = nil
    local item = GetSelectedItem()
    detail_:AddChild(UI.Panel { flexDirection = "row", height = 22, children = {
        Text("tradeDetailTitle", "物品详情", 10, C.white), UI.Spacer(), Text(nil, item and item.code or "", 8, C.dim),
    } })
    -- 皮肤切换占用「数量」那一行：不挤占详情高度，背包大图始终完整可见。
    -- 红级背包有多套皮肤，容器允许换行，避免横向溢出。
    local skinRow = root_ and root_:FindById("tradeSkinRow")
    local quantityRow = root_ and root_:FindById("tradeQuantityRow")
    ---@type TradeItem[]
    local variants = {}
    ---@type TradeItem?
    local baseItem = nil
    if item and tab_ == "buy" and (item.category == "backpack" or item.category == "rig") then
        if item.skinKey then
            variants = SkinVariantsOf(item.baseId)
            baseItem = Inventory:GetItem(item.baseId)
        else
            baseItem = item
            variants = SkinVariantsOf(item.id)
        end
    end
    local showSkin = baseItem ~= nil and #variants > 0
    if quantityRow then quantityRow:SetVisible(not showSkin) end
    if skinRow then
        DestroyChildren(skinRow)
        skinRow:SetVisible(showSkin)
        if showSkin then
            skinRow:AddChild(Text(nil, "外观", 9, C.muted, { height = 28, verticalAlign = "middle" }))
            skinRow:AddChild(UI.Spacer())
            -- 原版按钮：当前正在看原版时高亮。
            local onSkin = item.skinKey ~= nil
            skinRow:AddChild(UI.Button { id = "tradeSkinBase", text = "原版", width = 68, height = 28,
                fontSize = 9, fontWeight = "bold", borderWidth = onSkin and 1 or 2,
                borderColor = onSkin and C.border or C.green,
                backgroundColor = onSkin and { 22, 37, 39, 255 } or { 24, 69, 56, 255 },
                textColor = onSkin and C.muted or C.green,
                onClick = function() TradeUI.SelectItem(baseItem.id) end })
            -- 皮肤按钮统一显示「皮肤」；是否已解锁、看广告解锁都放在下方详情与动作按钮里说明。
            for _, variant in ipairs(variants) do
                local selected = item.id == variant.id
                local unlocked = not variant.adUnlock or Inventory:IsAdUnlocked(variant.id)
                local label = "皮肤"
                skinRow:AddChild(UI.Button {
                    id = "tradeSkin_" .. variant.skinKey, text = label, width = variant.adUnlock and 96 or 84,
                    height = 28, fontSize = 9, fontWeight = "bold", borderWidth = selected and 2 or 1,
                    borderColor = selected and C.green or (unlocked and C.border or C.gold),
                    backgroundColor = selected and { 24, 69, 56, 255 } or { 22, 37, 39, 255 },
                    textColor = selected and C.green or (unlocked and C.gold or C.gold),
                    onClick = function()
                        -- 未解锁的广告皮肤也允许进入详情，这样底部「看广告解锁」按钮
                        -- 才能明确指向玩家正在看的这一套皮肤。
                        if variant.adUnlock and not Inventory:IsAdUnlocked(variant.id) then
                            TradeUI.SelectItem(variant.id)
                            SetText("tradeStatus", "点击「看广告解锁」完整观看一次广告即可获得 12 小时使用权", C.gold)
                        else
                            TradeUI.SelectItem(variant.id)
                        end
                    end })
            end
        end
    end
    if not item then
        detail_:AddChild(UI.Panel { id = "tradeDetailEmpty", width = "100%", height = 160,
            justifyContent = "center", alignItems = "center", gap = 10, paddingHorizontal = 8,
            pointerEvents = "none", children = {
                Text("tradeDetailEmptyTitle", "请选择物资", 14, C.muted, { width = "100%", textAlign = "center" }),
                Text(nil, sellBatch_ and "点击物品卡片即可勾选或取消" or "点击仓库中的物资查看详情", 10, C.dim, {
                    width = "100%", textAlign = "center", whiteSpace = "normal" }),
            } })
        print("[交易UI] 未选中物资，显示详情空状态")
        return
    end
    detail_:AddChild(ItemArt(item, compact_ and 102 or 140))
    detail_:AddChild(Text("tradeDetailName", item.name, 17, C.white, { fontWeight = "bold", width = "100%", maxLines = 2 }))
    detail_:AddChild(Text(nil, item.rarity .. "  /  " .. (item.category == "rig" and "胸挂"
        or item.category == "backpack" and "背包" or item.category == "cardpack" and "卡包"
        or item.category == "item" and "门禁卡" or "可售物资"), 9, item.color))
    if item.category ~= "material" then
        detail_:AddChild(Text(nil, item.description, 10, C.muted, {
            width = "100%", whiteSpace = "normal", maxLines = item.cardMaxUses and 6 or 4 }))
    end
    if item.category == "cardpack" then
        local maps = item.cardPackPerMap and item.cardPackPerMap > 0
            and math.floor(item.slots / item.cardPackPerMap) or 0
        detail_:AddChild(Text(nil, "每个地图可携带 " .. item.cardPackPerMap .. " 张房卡"
            .. (maps > 0 and ("，共 " .. maps .. " 个地图独立计算") or ""), 10, C.white))
        detail_:AddChild(Text(nil, "只收纳门禁房卡，背包物资不能放入；撤离失败或丢包都不会丢失包内房卡。",
            9, C.muted, { width = "100%", whiteSpace = "normal", maxLines = 3 }))
    elseif item.slots > 0 then
        detail_:AddChild(Text(nil, "收纳容量  " .. item.slots .. " 格   /   重量  " .. item.weight, 10, C.white))
        local preview = CompartmentPreview(item)
        if preview then
            detail_:AddChild(Text(nil, item.layoutPending and "临时容量区 · 真实分袋待核实" or item.category == "backpack" and item.layoutNote or "独立袋分区 · 展示排列待校准", 9, C.muted,
                { width = "100%", whiteSpace = "normal", maxLines = 2 }))
            detail_:AddChild(preview)
        end
    elseif tab_ == "sell" then
        local columns, rows = Inventory:GetMaterialFootprint(item.id)
        detail_:AddChild(Text(nil, "物资占格  " .. columns .. " × " .. rows .. "   /   重量  " .. item.weight, 10, C.white))
    end
    if item.cardMaxUses then
        local uses = Inventory:GetCardUses(item.id) or 0
        detail_:AddChild(Text("tradeCardUses", "每张可使用 " .. item.cardMaxUses
            .. " 次 · 当前剩余 " .. uses .. " 次", 10, C.gold))
    end
    detail_:AddChild(Text("tradeDetailOwned", "", 10, C.green))
    -- 广告解锁装备（红级背包本体与皮肤）不走信用点交易，这里展示解锁状态与获取方式。
    if item.adUnlock then
        local unlocked = Inventory:IsAdUnlocked(item.id)
        local state
        if unlocked then
            local remaining = Inventory:GetAdRemaining(item.id)
            state = remaining
                and ("已获得 · 剩余 " .. FormatRemaining(remaining) .. "，到期自动卸下")
                or "已解锁 · 可直接切换使用"
        elseif item.adSeconds then
            state = "未解锁 · 完整观看一次广告即可" .. (item.category == "cardpack" and "租用 " or "获得 ")
                .. (AdDuration(item) or "") .. "使用权"
        else
            state = "未解锁 · 完整观看一次广告即可获得"
        end
        detail_:AddChild(Text("tradeAdState", state,
            10, unlocked and C.green or C.gold, { width = "100%", whiteSpace = "normal", maxLines = 2 }))
    else
        local sellPrice = Inventory:GetSellPrice(item.id)
        local unitPrice = tab_ == "sell" and sellPrice or item.price
        detail_:AddChild(Text("tradeUnitPrice", (tab_ == "sell" and "回收单价  " or "购买单价  ") .. Money.FormatMoney(unitPrice) .. " 信用点", 10, C.gold))
    end
    if tab_ == "sell" and item.category ~= "material" then
        detail_:AddChild(Text("tradeSellNote", "原价 " .. Money.FormatMoney(item.price) .. " · 按 50% 回收"
            .. (Inventory:GetEquipped(item.category) and Inventory:GetEquipped(item.category).id == item.id
                and "；售出后自动卸下，内容物回库" or ""), 9, C.muted,
            { width = "100%", whiteSpace = "normal", maxLines = 2 }))
    end
    equip_ = Button("tradeEquip", "装备此物品", function()
        local ok, message = Inventory:Equip(selectedId_)
        TradeUI.Refresh()
        SetText("tradeStatus", message, ok and C.green or C.red)
    end, { width = "100%", height = 34, textColor = C.green })
    detail_:AddChild(equip_)
    equip_:SetVisible(tab_ == "buy" and item.category ~= "item")
end

function TradeUI.Refresh()
    if not root_ then return end
    revision_ = Inventory:GetRevision()
    quantity_ = math.min(quantity_, GetLimit())
    SetText("tradeBalance", Money.FormatMoney(Inventory:GetBalance()))
    if sellBatch_ then
        local entries, total = CheckedTotals()
        local count = 0
        for _, entry in ipairs(entries) do count = count + entry.quantity end
        SetText("tradeStatus", #entries == 0 and "批量出售：点「全选」或逐张勾选物品，再点「确认出售」"
            or ("已勾选 " .. #entries .. " 类 / 共 " .. count .. " 件，预计收入 " .. Money.FormatMoney(total) .. " 信用点"),
            #entries == 0 and C.gold or C.green)
    else
        SetText("tradeStatus", Inventory:GetLastTrade(), C.muted)
    end
    local item = GetSelectedItem()
    local owned = item and Inventory:GetCount(selectedId_) or 0
    local equipped = item and Inventory:GetEquipped(item.category)
    local isEquipped = equipped and equipped.id == selectedId_
    local controls = root_:FindById("tradeTransactionControls")
    if controls then controls:SetVisible(item ~= nil) end
    -- 广告解锁装备固定 1 件且不花钱：数量行与总额行没有意义，避免与「看广告解锁」入口混淆。
    -- 皮肤切换栏占用数量行位置，这里必须与 RefreshDetail 的显隐保持一致。
    local adOnly = item ~= nil and item.adUnlock == true and Inventory:GetCount(item.id) < 1
    local skinRow = root_:FindById("tradeSkinRow")
    local showSkin = skinRow ~= nil and skinRow:IsVisible()
    local quantityRow = root_:FindById("tradeQuantityRow")
    local totalRow = root_:FindById("tradeTotalRow")
    if quantityRow then quantityRow:SetVisible(not adOnly and not showSkin) end
    if totalRow then totalRow:SetVisible(not adOnly) end
    if not item and not root_:FindById("tradeDetailEmpty") then RefreshDetail() end
    SetText("tradeDetailOwned", (tab_ == "sell" and "可售数量  " or "仓库持有  ") .. owned .. (isEquipped and "   /   当前装备" or ""))
    SetText("tradeQuantity", tostring(quantity_))
    local unit = item and (tab_ == "sell" and Inventory:GetSellPrice(item.id) or item.price) or 0
    SetText("tradeTotal", item and Money.FormatMoney(unit * quantity_) .. " 信用点" or "")
    SetText("tradeTotalTitle", tab_ == "sell" and "预计收入" or "支付总额")
    SetText("tradeListTitle", category_ == "rig" and "胸挂专区" or category_ == "backpack" and "背包专区"
        or category_ == "cardpack" and "卡包专区" or category_ == "item" and "门禁房卡" or "仓库物资")
    SetText("tradeListNote", tab_ ~= "sell"
        and (category_ == "item" and "购买后存入仓库，行动前装入卡包后才能在房间门禁使用"
            or category_ == "cardpack" and "一级默认配备；二、三级看广告租用，只收纳门禁房卡"
            or "购买后入库，首件自动装备")
        or category_ == "material" and "" or "装备按原价 50% 回收")
    local listHeader = root_:FindById("tradeListHeader")
    -- 出售页平时隐藏标题行以让网格占满高度；批量模式需要露出「全选」入口。
    if listHeader then listHeader:SetVisible(tab_ == "buy" or (tab_ == "sell" and sellBatch_)) end
    local sort = root_:FindById("tradeWarehouseSort") --[[@as Button?]]
    if sort then sort:SetVisible(IsWarehouseView()); sort:SetDisabled(pending_ ~= nil) end
    local sellChecked = root_:FindById("tradeSellChecked") --[[@as Button?]]
    if sellChecked then
        sellChecked:SetVisible(tab_ == "sell")
        if not sellBatch_ then
            sellChecked:SetDisabled(pending_ ~= nil)
            sellChecked:SetText("批量出售")
        else
            local entries, total = CheckedTotals()
            local count = 0
            for _, entry in ipairs(entries) do count = count + entry.quantity end
            -- 未勾选时按钮保持可点，点击即退出批量模式。
            sellChecked:SetDisabled(pending_ ~= nil)
            sellChecked:SetText(#entries == 0 and "退出批量"
                or ("确认出售 (" .. count .. ")  " .. Money.FormatMoney(total)))
        end
    end
    -- 全选只在批量模式出现：已全选时按钮变成「取消全选」，当前分类无货则禁用。
    local selectAll = root_:FindById("tradeSelectAll") --[[@as Button?]]
    if selectAll then
        local visible = tab_ == "sell" and sellBatch_
        selectAll:SetVisible(visible)
        selectAll:SetDisabled(pending_ ~= nil or (visible and #SellableIds() == 0))
        selectAll:SetText(IsAllChecked() and "取消全选" or "全选")
    end
    local upgrade = root_:FindById("tradeWarehouseUpgrade") --[[@as Button?]]
    if upgrade then
        upgrade:SetVisible(tab_ == "sell")
        local cost, nextRows = Inventory:GetWarehouseUpgradeCost()
        upgrade:SetDisabled(pending_ ~= nil or cost == nil)
        upgrade:SetText(cost == nil and "仓库已满级" or ("扩容仓库  " .. Money.FormatMoney(cost)))
    end
    local warehouseInfo = root_:FindById("tradeWarehouseInfo") --[[@as Label?]]
    if warehouseInfo then
        local rows = Inventory:GetWarehouseRows()
        local maxLevel = Inventory:GetWarehouseLevelCount()
        local level = Inventory:GetWarehouseLevel()
        warehouseInfo:SetVisible(tab_ == "sell")
        warehouseInfo:SetText("仓库容量  " .. rows .. " 行   /   等级 " .. level .. " / " .. maxLevel)
    end
    RefreshVaultStrip()
    for _, card in ipairs(cards_) do
        -- 选中皮肤变体时，原版卡片仍保持高亮，因为皮肤是从该卡片详情里选出来的。
        local active = card.props.id == "tradeItem_" .. selectedId_
        local cardItem = Inventory:GetItem(card.props.id:sub(11))
        if cardItem and selectedId_ ~= "" then
            local current = Inventory:GetItem(selectedId_)
            if current and current.baseId == cardItem.id then active = true end
        end
        if cardItem then
            if tab_ == "sell" and sellBatch_ then
                -- 批量模式：勾选态优先于普通详情选中态，亮绿描边 + 柔光 + 轻染色。
                local on = checked_[cardItem.id] == true
                local idle = cardItem.category == "material" and cardItem.color or C.border
                card:SetStyle({ borderColor = on and C.green or idle, borderWidth = on and 2 or 1,
                    boxShadow = on and CHECK_GLOW or false })
                local badge = card:FindById("tradeCheck_" .. cardItem.id) --[[@as Checkbox?]]
                if badge then badge.props.checked = on end
                local tint = card:FindById("tradeCheckTint_" .. cardItem.id)
                if tint then tint:SetVisible(on) end
            else
                local border = tab_ == "sell" and cardItem.color or C.border
                card:SetStyle({ borderColor = active and C.green or border, borderWidth = active and 2 or 1,
                    boxShadow = false })
            end
        end
    end
    for _, key in ipairs({ "buy", "sell" }) do
        local button = root_:FindById("tradeTab_" .. key)
        if button then button:SetStyle({ backgroundColor = tab_ == key and { 24, 69, 56, 255 } or C.surface,
            borderColor = tab_ == key and C.green or C.border, textColor = tab_ == key and C.green or C.muted }) end
    end
    -- 购买页显示胸挂/背包/卡包/道具；出售页显示三种分类（物资 + 可回收装备）。
    for _, key in ipairs({ "rig", "backpack", "cardpack", "item", "material" }) do
        local button = root_:FindById("tradeCategory_" .. key)
        if button then
            local visible
            if tab_ == "sell" then
                visible = key == "material" or key == "rig" or key == "backpack"
            else
                visible = key ~= "material"
            end
            button:SetVisible(visible)
            button:SetStyle({ borderColor = category_ == key and C.green or C.border,
                textColor = category_ == key and C.green or C.muted })
        end
    end
    for _, key in ipairs({ "rig", "backpack" }) do
        local current = Inventory:GetEquipped(key)
        SetText("tradeLoadout_" .. key, current and current.name or "未装备")
    end
    if equip_ then
        equip_:SetDisabled(owned < 1 or isEquipped == true)
        equip_:SetText(isEquipped and "当前已装备" or "装备此物品")
    end
    if adAction_ then
        local canAd = item ~= nil and item.adGrant == true and tab_ == "buy"
        adAction_:SetVisible(canAd)
        adAction_:SetDisabled(not canAd or adRequest_ ~= nil)
        adAction_:SetText(adRequest_ and "广告播放中…" or "看广告免费获取 1 张房卡")
    end
    if minus_ then minus_:SetDisabled(quantity_ <= 1) end
    if plus_ then plus_:SetDisabled(quantity_ >= GetLimit()) end
    if action_ then
        local owned = item and Inventory:GetCount(item.id) or 0
        -- 到期回收由库存定时处理，界面在这里直接按“当前是否可用”判断，避免出现已过期仍显示使用中的空档。
        local adItem = item ~= nil and item.adUnlock == true
        local adUnlocked = adItem and Inventory:IsAdUnlocked(item.id)
        local adLocked = adItem and not adUnlocked
        local adOwned = adUnlocked
        local canTrade
        if adLocked then
            canTrade = true
        elseif adOwned then
            -- 已解锁的广告装备不再需要交易；用下方「装备此物品」按钮切换。
            canTrade = false
        else
            canTrade = item ~= nil and (tab_ == "sell" and owned >= quantity_
                or tab_ == "buy" and item.purchasable ~= false and Inventory:GetBalance() >= item.price * quantity_)
        end
        local label
        if not item then label = "请选择物品"
        elseif adLocked then
            label = adRequest_ and "广告播放中…" or (item.adSeconds
                and ("看广告" .. (item.category == "cardpack" and "租用 " or "获得 ")
                    .. (AdDuration(item) or "") .. "  →")
                or "看广告解锁  →")
        elseif adOwned then
            local remaining = item.adSeconds and Inventory:GetAdRemaining(item.id)
            label = remaining and ("使用中 · 剩余 " .. FormatRemaining(remaining)) or "已解锁 · 使用下方装备按钮"
        elseif not canTrade then label = tab_ == "sell" and "暂无可售物品" or "信用点不足"
        elseif tab_ == "sell" then label = item.category == "material" and "出售物资  →" or "出售装备  →"
        else label = item.category == "item" and "购买房卡  →" or "购买装备  →" end
        action_:SetText(label)
        action_:SetDisabled(not canTrade or (adLocked and adRequest_ ~= nil))
    end
end

function TradeUI.SelectItem(id)
    local item = Inventory:GetItem(id)
    -- 广告解锁装备 purchasable=false，但允许选中查看与解锁，不能当作下架商品拒绝。
    local buyable = item ~= nil and (item.purchasable ~= false or item.adUnlock == true)
    if not item or item.category ~= category_ or pending_ or (tab_ == "buy" and not buyable)
        or (tab_ == "sell" and (not Inventory:IsSellable(id) or Inventory:GetCount(id) < 1)) then return end
    selectedId_, quantity_ = id, 1
    RefreshDetail()
    TradeUI.Refresh()
    TradeUI.UpdateLayout(true)
end

function TradeUI.SelectCategory(category)
    if pending_ or (tab_ == "sell" and category ~= "material" and category ~= "rig" and category ~= "backpack")
        or (tab_ == "buy" and category ~= "rig" and category ~= "backpack"
            and category ~= "cardpack" and category ~= "item") then return end
    category_ = category
    selectedId_, quantity_ = "", 1
    if tab_ == "buy" then
        for _, item in ipairs(Inventory.Items) do
            if item.category == category and (item.purchasable ~= false or item.adUnlock == true) then
                selectedId_ = item.id; break
            end
        end
    end
    RefreshGrid()
    RefreshDetail()
    TradeUI.Refresh()
    TradeUI.UpdateLayout(true)
    if list_ then list_:ScrollToTop() end
end

function TradeUI.SelectTab(tab)
    if pending_ or (tab ~= "buy" and tab ~= "sell") then return end
    if tab ~= tab_ then sellBatch_, checked_ = false, {} end
    tab_ = tab
    TradeUI.SelectCategory(tab == "sell" and "material" or "rig")
end

function TradeUI.SortWarehouse()
    if not TradeUI.IsVisible() or pending_ or tab_ ~= "sell" then return end
    ResetWarehousePointer(true)
    local ok, message = Inventory:SortMaterialWarehouse()
    if ok then
        RefreshGrid()
        TradeUI.Refresh()
        TradeUI.UpdateLayout(true)
        if list_ then list_:SetScroll(0, 0) end
    end
    SetText("tradeStatus", message, ok and C.green or C.red)
end

function TradeUI.UpgradeWarehouse()
    if not TradeUI.IsVisible() or pending_ then return end
    ResetWarehousePointer(true)
    local ok, message = Inventory:UpgradeWarehouse()
    if ok then
        RefreshGrid()
        TradeUI.Refresh()
        TradeUI.UpdateLayout(true)
    end
    SetText("tradeStatus", message, ok and C.green or C.red)
end

function TradeUI.SetQuantity(quantity)
    if pending_ then return end
    quantity_ = math.max(1, math.min(GetLimit(), math.floor(quantity)))
    TradeUI.Refresh()
end

function TradeUI.CancelConfirm()
    ResetWarehousePointer(true)
    pending_ = nil
    if confirm_ then confirm_:Hide() end
    local sort = root_ and root_:FindById("tradeWarehouseSort") --[[@as Button?]]
    if sort then sort:SetDisabled(false) end
end

function TradeUI.RequestTrade()
    if not TradeUI.IsVisible() or pending_ or not action_ or action_:IsDisabled() then return end
    local item = GetSelectedItem()
    if not item then return end
    -- 广告解锁装备不走信用点结算，直接请求激励视频。
    if item.adUnlock and Inventory:GetCount(item.id) < 1 then
        TradeUI.RequestAdUnlock(item.id)
        return
    end
    ResetWarehousePointer(true)
    pending_ = { id = selectedId_, quantity = quantity_, tab = tab_ } --[[@as TradeTransaction]]
    local sort = root_ and root_:FindById("tradeWarehouseSort") --[[@as Button?]]
    if sort then sort:SetDisabled(true) end
    StopScroll(list_)
    StopScroll(detailScroll_)
    local total = (tab_ == "sell" and Inventory:GetSellPrice(selectedId_) or item.price) * quantity_
    SetText("tradeConfirmTitle", tab_ == "sell" and "确认出售" or "确认购买")
    SetText("tradeConfirmItem", item.name .. " ×" .. quantity_)
    SetText("tradeConfirmTotal", (tab_ == "sell" and "收入  +" or "支付  −") .. Money.FormatMoney(total) .. " 信用点", C.gold)
    SetText("tradeConfirmBalance", "结算后余额  " .. Money.FormatMoney(Inventory:GetBalance() + (tab_ == "sell" and total or -total)))
    SetText("tradeConfirmNote", tab_ == "sell" and (item.category == "material"
        and "确认后扣除对应物资，立即结算，无手续费。"
        or "装备按原价 50% 回收；若正装备会先卸下，内容物回库。") or (item.category == "item"
        and ("确认后扣除信用点，房卡存入仓库，每张可使用 " .. (item.cardMaxUses or 1) .. " 次。")
        or "确认后扣除信用点，装备存入仓库。"))
    if confirm_ then confirm_:Show() end
end

function TradeUI.ConfirmTrade()
    if not pending_ then return end
    local transaction = pending_
    TradeUI.CancelConfirm()
    local ok, message
    if transaction.batch then
        ok, message = Inventory:SellMany(transaction.batch)
        -- 批量出售结算后退出批量模式，回到普通出售界面。
        if ok then sellBatch_ = false end
        ClearChecked()
    elseif transaction.tab == "buy" then ok, message = Inventory:Buy(transaction.id, transaction.quantity)
    else ok, message = Inventory:Sell(transaction.id, transaction.quantity) end
    -- 卖出成功才响金币声；购买扣钱不播。
    if ok and transaction.tab ~= "buy" then GameAudio.Play("coin_sell") end
    RefreshGrid()
    RefreshDetail()
    TradeUI.Refresh()
    TradeUI.UpdateLayout(true)
    SetText("tradeStatus", message, ok and C.green or C.red)
end

-- 批量出售入口：未进入批量模式时先进入并显示勾选框；已进入且已勾选时执行批量出售。
function TradeUI.ToggleSellBatch()
    if not TradeUI.IsVisible() or pending_ or tab_ ~= "sell" then return end
    if not sellBatch_ then
        sellBatch_ = true
        checked_ = {}
        ResetWarehousePointer(true)
        RefreshGrid()
        RefreshDetail()
        TradeUI.Refresh()
        TradeUI.UpdateLayout(true)
        SetText("tradeStatus", "批量出售：点击物品卡片勾选，再点「确认出售」", C.gold)
        return
    end
    TradeUI.RequestSellChecked()
end

-- 退出批量出售模式，清除勾选。
function TradeUI.ExitSellBatch()
    if not sellBatch_ then return false end
    sellBatch_ = false
    checked_ = {}
    ResetWarehousePointer(true)
    RefreshGrid()
    RefreshDetail()
    TradeUI.Refresh()
    TradeUI.UpdateLayout(true)
    return true
end

-- 一键卖出：确认框展示勾选数量与预计总收入，确认后一次性结算。
function TradeUI.RequestSellChecked()
    if not TradeUI.IsVisible() or pending_ or tab_ ~= "sell" or not sellBatch_ then return end
    local entries, total = CheckedTotals()
    if #entries == 0 then
        SetText("tradeStatus", "请先勾选要出售的物品", C.red)
        return
    end
    ResetWarehousePointer(true)
    local count = 0
    for _, entry in ipairs(entries) do count = count + entry.quantity end
    pending_ = { id = "", quantity = count, tab = "sell", batch = entries } --[[@as TradeTransaction]]
    local sort = root_ and root_:FindById("tradeWarehouseSort") --[[@as Button?]]
    if sort then sort:SetDisabled(true) end
    StopScroll(list_)
    StopScroll(detailScroll_)
    SetText("tradeConfirmTitle", "确认批量出售")
    SetText("tradeConfirmItem", #entries .. " 类物品，共 ×" .. count)
    SetText("tradeConfirmTotal", "收入  +" .. Money.FormatMoney(total) .. " 信用点", C.gold)
    SetText("tradeConfirmBalance", "结算后余额  " .. Money.FormatMoney(Inventory:GetBalance() + total))
    SetText("tradeConfirmNote", "物资按原价回收，装备按原价 50% 回收；正装备的装备会先卸下，内容物回库。")
    if confirm_ then confirm_:Show() end
end

function TradeUI.Back()
    TradeUI.CancelConfirm()
    if root_ then root_:Hide() end
    onBack_()
end

-- 外部强制关闭（例如行动超时）：不触发返回回调，由调用方接管后续界面。
function TradeUI.Hide()
    TradeUI.CancelConfirm()
    ItemTip.Hide()
    if root_ then root_:Hide() end
end

function TradeUI.Show(tab)
    TradeUI.CancelConfirm()
    sellBatch_ = false
    ClearChecked()
    -- 从整备进入购买页时先切状态，统一在下方构建一次，不再 SelectTab + Show 双重刷新。
    if tab == "buy" or tab == "sell" then
        tab_ = tab
        category_ = tab == "sell" and "material" or "rig"
        selectedId_, quantity_ = "", 1
        if tab == "buy" then
            for _, item in ipairs(Inventory.Items) do
                if item.category == category_ and item.purchasable ~= false then selectedId_ = item.id; break end
            end
        end
    end
    if tab_ == "sell" then selectedId_, quantity_ = "", 1 end
    if root_ then root_:Show() end
    RefreshGrid()
    RefreshDetail()
    TradeUI.Refresh()
    TradeUI.UpdateLayout(true)
    print("[交易UI] 打开交易行：本地库存、即时结算")
end

function TradeUI.IsVisible()
    return root_ ~= nil and root_:IsVisible()
end

function TradeUI.UpdateLayout(force)
    if not root_ then return end
    local w, h = UI.GetViewportSize()
    if not force and w == width_ and h == height_ then return end
    width_, height_ = w, h
    local changed = root_ and root_:IsVisible() and compact_ ~= (w < 1100 or h < 590)
    compact_ = w < 1100 or h < 590
    if changed then RefreshGrid(); RefreshDetail(); TradeUI.Refresh() end
    local narrow = w < 760
    if sidebar_ then
        sidebar_:SetWidth(narrow and 125 or compact_ and 145 or 168)
        sidebar_:SetVisible(tab_ ~= "sell" or w >= 950)
    end
    local options = root_:FindById("tradeOptions")
    if options then options:SetWidth(narrow and 220 or compact_ and 255 or 290) end
    local header = root_:FindById("tradeHeader")
    if header then header:SetHeight(compact_ and 48 or 64) end
    local content = root_:FindById("tradeContent")
    if content then content:SetStyle({ gap = compact_ and 12 or 18 }) end
    local title = root_:FindById("tradeTitle") --[[@as Label?]]
    if title then title:SetFontSize(compact_ and 20 or 24) end
    -- 顶栏多了一个图鉴入口，窄屏时把页签与图鉴按钮一起收窄，避免挤出可视区域。
    local codex = root_:FindById("tradeCodex") --[[@as Button?]]
    if codex then codex:SetWidth(narrow and 76 or 96) end
    for _, key in ipairs({ "buy", "sell" }) do
        local tabButton = root_:FindById("tradeTab_" .. key) --[[@as Button?]]
        if tabButton then tabButton:SetWidth(narrow and 104 or 142) end
    end
    local selectAll = root_:FindById("tradeSelectAll") --[[@as Button?]]
    if selectAll then selectAll:SetWidth(narrow and 64 or 76) end
    local cellSize = TradeUI.GetInventoryCellSize(w, h)
    if grid_ then grid_:SetStyle({ width = IsWarehouseView() and cellSize * warehouseColumns_ or "100%",
        minWidth = IsWarehouseView() and cellSize * warehouseColumns_ or 0 }) end
    if list_ then UI.Widget.SetStyle(list_, { scrollX = IsWarehouseView() }) end
    UI.Layout()
    local gridWidth = grid_ and grid_:GetAbsoluteLayout().w or 0
    if IsWarehouseView() then
        LayoutWarehouse(cellSize)
    else
        local columns = gridWidth >= 550 and 3 or gridWidth >= 340 and 2 or 1
        local pixelPadding = 2 / UI.GetScale() -- 留出物理像素取整余量，避免小屏卡片意外换行。
        for _, card in ipairs(cards_) do card:SetStyle({ width = math.max(120, (gridWidth - (columns - 1) * 12) / columns - pixelPadding),
            height = compact_ and 216 or 240 }) end
    end
    UI.Layout()
    if list_ then
        list_:UpdateContentSize()
        local x, y = list_:GetScroll()
        list_:SetScroll(x, y)
    end
end

-- 广告解锁：完整观看后入库；限时物品从到手时开始计时，未完整观看不发奖，可重试。
-- 回调可能在 Ad.Show 内同步触发，此时 adRequest_ 还没赋上，收口用局部变量判断。
---@param id string
---@return boolean
function TradeUI.RequestAdUnlock(id)
    if not TradeUI.IsVisible() or adRequest_ then return false end
    local item = Inventory:GetItem(id)
    if not item or item.adUnlock ~= true then return false end
    if Inventory:IsAdUnlocked(id) then
        SetText("tradeStatus", "该物品正在使用期内，到期后可再观看广告", C.green)
        return false
    end
    SetText("tradeStatus", item.adSeconds
        and ("正在请求广告，完整观看后" .. (item.category == "cardpack" and "租用" or "获得")
            .. "「" .. item.name .. "」" .. (AdDuration(item) or "") .. "使用权")
        or ("正在请求广告，完整观看后解锁「" .. item.name .. "」"), C.gold)
    local request
    request = Ad.Show(function(result)
        if adRequest_ == request then adRequest_, adPendingId_ = nil, nil end
        if not (result and result.success == true) then
            SetText("tradeStatus", Ad.Describe(result), C.red)
            return
        end
        local ok, message = Inventory:GrantAdReward(id)
        SetText("tradeStatus", message, ok and C.green or C.red)
        if ok then
            -- 解锁成功后立即切到该物品详情，玩家能马上看到外观与装备按钮。
            TradeUI.SelectItem(id)
        end
    end)
    adRequest_, adPendingId_ = request, id
    if request:IsCompleted() then adRequest_, adPendingId_ = nil, nil end
    return true
end

---@return boolean
function TradeUI.IsAdPending()
    return adRequest_ ~= nil
end

-- 看广告一键获取房卡：完整观看后直接获得 1 张（4 次），可重复，不占购买数量限制。
---@param id string
---@return boolean
function TradeUI.RequestAdGrant(id)
    if not TradeUI.IsVisible() or adRequest_ then return false end
    local item = Inventory:GetItem(id)
    if not item or item.adGrant ~= true then return false end
    SetText("tradeStatus", "正在请求广告，完整观看后获得「" .. item.name .. "」1 张", C.gold)
    local request
    request = Ad.Show(function(result)
        if adRequest_ == request then adRequest_, adPendingId_ = nil, nil end
        if not (result and result.success == true) then
            SetText("tradeStatus", Ad.Describe(result), C.red)
            TradeUI.Refresh()
            return
        end
        local ok, message = Inventory:GrantAdItem(id)
        SetText("tradeStatus", message, ok and C.green or C.red)
        if ok then TradeUI.SelectItem(id) else TradeUI.Refresh() end
    end)
    adRequest_, adPendingId_ = request, id
    if request:IsCompleted() then adRequest_, adPendingId_ = nil, nil end
    TradeUI.Refresh()
    return true
end

-- 限时广告奖励的剩余时间每秒刷新一次；只改文案，不重建详情树，避免滚动位置被重置。
local adTimer_ = 0
local function RefreshAdTimer()
    local item = GetSelectedItem()
    if not item or item.adSeconds == nil then return end
    local remaining = Inventory:GetAdRemaining(item.id)
    -- 归零这一帧交给到期回收 + 版本号刷新处理，避免界面上闪出「剩余 0 分」。
    if remaining == nil or remaining <= 0 then return end
    local unlocked = Inventory:IsAdUnlocked(item.id)
    local verb = item.category == "cardpack" and "租用 " or "获得 "
    local duration = AdDuration(item) or ""
    SetText("tradeAdState", unlocked
        and ("已获得 · 剩余 " .. FormatRemaining(remaining) .. "，到期自动卸下")
        or ("未解锁 · 完整观看一次广告即可" .. verb .. duration .. "使用权"), unlocked and C.green or C.gold)
    if action_ then
        if not unlocked then action_:SetText("看广告" .. verb .. duration .. "  →")
        else action_:SetText("使用中 · 剩余 " .. FormatRemaining(remaining)) end
    end
end

function TradeUI.Update(dt)
    if not TradeUI.IsVisible() then
        -- 页面关闭时广告仍在飞也要继续驱动超时，不能把请求锁永远留着。
        if adRequest_ then adRequest_:Update(dt or 0) end
        ResetWarehousePointer(true)
        return
    end
    if adRequest_ then adRequest_:Update(dt or 0) end
    TradeUI.UpdateLayout(false)
    adTimer_ = adTimer_ + (dt or 0)
    if adTimer_ >= 1 then
        adTimer_ = 0
        RefreshAdTimer()
    end
    if warehouseLayoutDirty_ then
        warehouseLayoutDirty_ = false
        RefreshGrid()
        TradeUI.Refresh()
        TradeUI.UpdateLayout(true)
    elseif revision_ ~= Inventory:GetRevision() then
        RefreshGrid()
        RefreshDetail()
        TradeUI.Refresh()
        TradeUI.UpdateLayout(true)
    end
    UpdateWarehouseScroll(dt)
end

function TradeUI.HandleKey(key)
    if not TradeUI.IsVisible() then return false end
    if key == KEY_ESCAPE then
        if warehousePointer_ then ResetWarehousePointer(true)
        elseif pending_ then TradeUI.CancelConfirm()
        elseif TradeUI.ExitSellBatch() then -- 批量模式下先退出，再按一次才返回。
        else TradeUI.Back() end
    elseif key == KEY_RETURN then
        if pending_ then TradeUI.ConfirmTrade() else TradeUI.RequestTrade() end
    elseif not pending_ then
        if key == KEY_1 then TradeUI.SelectTab("buy")
        elseif key == KEY_2 then TradeUI.SelectTab("sell") end
    end
    return true
end

---@param onVault? function
function TradeUI.Build(onBack, onCodex, onVault)
    ResetWarehousePointer(true)
    for event, id in pairs(warehouseListeners_) do UI.Input.Off(event, id) end
    warehouseListeners_ = {}
    onBack_ = onBack
    onCodex_ = onCodex or function() end
    onVault_ = onVault or function() end
    grid_ = UI.Panel { id = "tradeGrid", width = "100%", flexDirection = "row", flexWrap = "wrap", gap = 12 }
    list_ = TradeScroll { id = "tradeList", width = "100%", flexGrow = 1, flexBasis = 0,
        scrollY = true, scrollX = false, bounces = false, paddingRight = 6, children = { grid_ } }
    -- 仓库页底部的藏宝阁落点：拖入即存入，点击打开藏宝阁。
    vaultDrop_ = UI.Panel {
        id = "tradeVaultDrop", width = "100%", height = 54, flexShrink = 0,
        flexDirection = "row", alignItems = "center", gap = 10, paddingHorizontal = 12,
        borderWidth = 1, borderColor = C.border, backgroundColor = { 16, 26, 29, 255 }, visible = false,
        onClick = function(_, event)
            if event and not event:IsPrimaryAction() then return end
            if warehouseSuppressClick_ or warehousePointer_ then return end
            onVault_()
        end,
        children = {
            UI.Panel { width = 3, height = 26, backgroundColor = C.gold, pointerEvents = "none" },
            UI.Panel { flexGrow = 1, flexBasis = 0, gap = 2, pointerEvents = "none", children = {
                Text("tradeVaultTitle", "藏宝阁", 11, C.white, { fontWeight = "bold", pointerEvents = "none" }),
                Text("tradeVaultHint", "拖拽仓库物资到这里即可存入", 9, C.dim, { pointerEvents = "none" }),
            } },
            Text("tradeVaultCount", "", 9, C.muted, { pointerEvents = "none" }),
        },
    }
    detail_ = UI.Panel { width = "100%", gap = 12 }
    detailScroll_ = TradeScroll { id = "tradeDetailScroll", width = "100%", flexGrow = 1, flexBasis = 0,
        scrollY = true, bounces = false, paddingRight = 4, children = { detail_ } }
    minus_ = Button("tradeMinus", "−", function() TradeUI.SetQuantity(quantity_ - 1) end, { width = 36, height = 34 })
    plus_ = Button("tradePlus", "+", function() TradeUI.SetQuantity(quantity_ + 1) end, { width = 36, height = 34 })
    action_ = Button("tradeAction", "购买装备  →", function() TradeUI.RequestTrade() end, {
        width = "100%", height = 46, fontSize = 13, backgroundColor = C.green,
        hoverBackgroundColor = { 109, 242, 193, 255 }, textColor = { 9, 32, 27, 255 }, borderWidth = 0,
    })
    adAction_ = Button("tradeAdAction", "看广告免费获取 1 张房卡", function()
        TradeUI.RequestAdGrant(selectedId_)
    end, { width = "100%", height = 38, fontSize = 12, textColor = C.gold, borderColor = C.gold })
    sidebar_ = UI.Panel { width = 168, height = "100%", padding = 12, gap = 10,
        backgroundColor = C.surface, borderWidth = 1, borderColor = C.border, children = {
            Text(nil, "交易分类", 10, C.muted, { height = 26 }),
            Button("tradeCategory_rig", "胸挂", function() TradeUI.SelectCategory("rig") end, { width = "100%" }),
            Button("tradeCategory_backpack", "背包", function() TradeUI.SelectCategory("backpack") end, { width = "100%" }),
            Button("tradeCategory_cardpack", "卡包", function() TradeUI.SelectCategory("cardpack") end, { width = "100%" }),
            Button("tradeCategory_item", "门禁卡", function() TradeUI.SelectCategory("item") end, { width = "100%" }),
            Button("tradeCategory_material", "仓库物资", function() TradeUI.SelectCategory("material") end, { width = "100%", visible = false }),
            UI.Spacer(),
            Text(nil, "当前装配", 10, C.muted),
            Text(nil, "胸挂", 8, C.dim), Text("tradeLoadout_rig", "未装备", 9, C.white, { width = "100%", whiteSpace = "normal" }),
            Text(nil, "背包", 8, C.dim), Text("tradeLoadout_backpack", "未装备", 9, C.white, { width = "100%", whiteSpace = "normal" }),
            Text(nil, "仓库独立存放\n装备可随时切换", 8, C.dim, { width = "100%", whiteSpace = "normal", marginTop = 8 }),
        } }
    confirm_ = UI.Panel { id = "tradeConfirm", position = "absolute", top = 0, left = 0, right = 0, bottom = 0,
        backgroundColor = { 0, 7, 9, 210 }, visible = false, zIndex = 150, pointerEvents = "auto",
        justifyContent = "center", alignItems = "center", children = {
            UI.Panel { width = "80%", maxWidth = 450, padding = 24, gap = 16, backgroundColor = C.surface,
                borderWidth = 1, borderColor = C.green, borderTopWidth = 3, children = {
                    Text("tradeConfirmTitle", "确认购买", 20, C.white, { fontWeight = "bold" }),
                    Text("tradeConfirmItem", "", 13, C.white), Text("tradeConfirmTotal", "", 17, C.gold),
                    Text("tradeConfirmBalance", "", 11, C.muted),
                    Text("tradeConfirmNote", "", 10, C.dim, { width = "100%", whiteSpace = "normal" }),
                    UI.Panel { flexDirection = "row", gap = 12, width = "100%", children = {
                        Button("tradeCancel", "取消", function() TradeUI.CancelConfirm() end, { flexGrow = 1, flexBasis = 0, width = 0 }),
                        Button("tradeConfirmButton", "确认交易", function() TradeUI.ConfirmTrade() end, {
                            flexGrow = 1, flexBasis = 0, width = 0, backgroundColor = C.green, textColor = { 9, 32, 27, 255 } }),
                    } },
                } },
        } }
    warehouseGhost_ = UI.Panel { id = "tradeWarehouseGhost", position = "absolute", left = 0, top = 0,
        width = 48, height = 48, zIndex = 140, pointerEvents = "none", visible = false,
        borderWidth = 2, borderColor = C.green, opacity = 0.9, overflow = "hidden" }
    root_ = UI.Panel { id = "tradeScreen", position = "absolute", top = 0, left = 0, right = 0, bottom = 0,
        backgroundColor = C.bg, visible = false, zIndex = 80, pointerEvents = "auto", children = {
            UI.SafeAreaView { width = "100%", height = "100%", paddingLeft = 28, paddingRight = 28, paddingTop = 16, paddingBottom = 10,
                gap = 14, children = {
                    UI.Panel { id = "tradeHeader", height = 64, flexDirection = "row", gap = 16, alignItems = "center", children = {
                        Button("tradeBack", "‹ 返回", function() TradeUI.Back() end, { width = 84, height = 36 }),
                        UI.Panel { width = 3, height = 32, backgroundColor = C.green },
                        UI.Panel { gap = 3, children = { Text("tradeTitle", "交易行", 24, C.white, { fontWeight = "bold", letterSpacing = 3 }),
                            Text(nil, "TRADING POST / 物资流通", 8, C.dim, { letterSpacing = 1 }) } },
                        UI.Spacer(), Text(nil, "● 即时结算", 9, C.green),
                        UI.Panel { gap = 4, alignItems = "flex-end", children = {
                            Text(nil, "信用点 · 可用余额", 9, C.muted), Text("tradeBalance", "", 19, C.white, { fontWeight = "bold" }) } },
                    } },
                    UI.Panel { height = 40, flexDirection = "row", gap = 10, alignItems = "center", children = {
                        Button("tradeTab_buy", "购买装备", function() TradeUI.SelectTab("buy") end, { width = 142 }),
                        Button("tradeTab_sell", "出售物品", function() TradeUI.SelectTab("sell") end, { width = 142 }),
                        Button("tradeCodex", "物资图鉴", function()
                            if onCodex_ then onCodex_() end
                        end, { width = 96, height = 40, textColor = C.green }),
                        Text("tradeWarehouseInfo", "", 9, C.muted, { height = 40, verticalAlign = "middle" }),
                        UI.Spacer(),
                        Button("tradeSellChecked", "批量出售", function() TradeUI.ToggleSellBatch() end,
                            { width = 176, height = 40, visible = false, textColor = C.gold }),
                        Button("tradeWarehouseSort", "整理仓库", function() TradeUI.SortWarehouse() end,
                            { width = 96, height = 40, visible = false, textColor = C.green }),
                        Button("tradeWarehouseUpgrade", "扩容仓库", function() TradeUI.UpgradeWarehouse() end,
                            { width = 140, height = 40, visible = false, textColor = C.gold }),
                    } },
                    UI.Panel { id = "tradeContent", width = "100%", flexGrow = 1, flexBasis = 0, minHeight = 0,
                        flexDirection = "row", gap = 18, children = { sidebar_,
                            UI.Panel { id = "tradeListColumn", flexGrow = 1, flexBasis = 0, minWidth = 0, height = "100%", gap = 12, children = {
                                -- 出售页只保留网格，让滚动区域占满中间列；购买页保留专区标题。
                                UI.Panel { id = "tradeListHeader", height = 26, flexDirection = "row", alignItems = "center", gap = 8, children = {
                                    Text("tradeListTitle", "胸挂专区", 12, C.white), UI.Spacer(), Text("tradeListNote", "", 8, C.muted),
                                    Button("tradeSelectAll", "全选", function() TradeUI.ToggleSelectAll() end,
                                        { width = 76, height = 26, fontSize = 10, visible = false, textColor = C.green }) } },
                                list_,
                                vaultDrop_,
                            } },
                            UI.Panel { id = "tradeOptions", width = 290, height = "100%", padding = 14, gap = 12,
                                backgroundColor = C.surface, borderWidth = 1, borderColor = C.border, children = {
                                    detailScroll_,
                                    UI.Panel { id = "tradeTransactionControls", width = "100%", gap = 10, paddingTop = 12, borderTopWidth = 1, borderTopColor = C.border, children = {
                                        UI.Panel { id = "tradeSkinRow", width = "100%", height = "auto",
                                            flexDirection = "row", flexWrap = "wrap",
                                            gap = 8, alignItems = "center", visible = false },
                                        UI.Panel { id = "tradeQuantityRow", flexDirection = "row", height = 34, gap = 8, alignItems = "center", children = {
                                            Text(nil, "数量", 10, C.muted), UI.Spacer(), minus_,
                                            Text("tradeQuantity", "1", 12, C.white, { width = 32, textAlign = "center" }), plus_ } },
                                        UI.Panel { id = "tradeTotalRow", flexDirection = "row", height = 26, alignItems = "center", children = {
                                            Text("tradeTotalTitle", "支付总额", 9, C.muted), UI.Spacer(), Text("tradeTotal", "", 12, C.gold) } },
                                        action_,
                                        adAction_,
                                    } },
                                } },
                        } },
                    Text("tradeStatus", "暂无交易记录", 9, C.muted, { width = "100%", height = 28, maxLines = 1,
                        verticalAlign = "middle", borderTopWidth = 1, borderTopColor = C.border }),
                } },
            warehouseGhost_, confirm_,
        } }
    warehouseListeners_.PointerMove = UI.Input.On("PointerMove", WarehousePointerMove, 120)
    warehouseListeners_.PointerUp = UI.Input.On("PointerUp", WarehousePointerUp, 120)
    warehouseListeners_.PointerCancel = UI.Input.On("PointerCancel", function(event)
        if warehousePointer_ and warehousePointer_.pointerId == event.pointerId then ResetWarehousePointer(true) end
    end, 120)
    local item = Inventory:GetItem(selectedId_)
    local buyable = item ~= nil and (item.purchasable ~= false or item.adUnlock == true)
    if tab_ == "buy" and (not item or not buyable) then
        for _, entry in ipairs(Inventory.Items) do
            if entry.category == category_ and (entry.purchasable ~= false or entry.adUnlock == true) then
                selectedId_ = entry.id; break
            end
        end
    end
    RefreshGrid()
    RefreshDetail()
    TradeUI.Refresh()
    print("[交易UI] 交易行已创建，商品使用本地胸挂素材和分隔收纳定义")
    return root_
end

return TradeUI
