-- 八哥许愿池：左侧仓库复刻交易行出售页的物资仓库（12 列真实占格、滚动加载、可拖拽整理），
-- 物资按真实占格摆放。
-- 左侧是仓库，右侧是许愿池。把仓库物资拖进许愿池后它会消失、短暂等待后换成兑换结果；
-- 结果不会自动入库，需要玩家像搜刮一样把它从许愿池拖回左侧仓库才会真正收入。
-- 结算与待领取奖品由 WishPoolService 负责，界面不直接改仓库。
local UI = require("urhox-libs/UI")
local Inventory = require("TradeInventory")
local TradeUI = require("TradeUI")
local Money = require("DeploymentConfig")
local Config = require("WishPoolConfig")
local Service = require("WishPoolService")
local CarryInteraction = require("CarryInteraction")
local ItemTip = require("ItemTip")
local GameAudio = require("GameAudio")
local AchievementService = require("AchievementService")
local Ledger = require("WishPoolLedger")
local LedgerView = require("WishPoolLedgerUI")

local Page = {}
Page.Images = Config.Images

local C = {
    bg = { 9, 14, 16, 255 },
    panel = { 10, 17, 22, 240 },
    line = { 48, 68, 66, 255 },
    white = { 232, 242, 238, 255 },
    muted = { 136, 158, 156, 255 },
    dim = { 88, 110, 108, 255 },
    green = { 72, 225, 172, 255 },
    amber = { 240, 196, 108, 255 },
    red = { 240, 120, 112, 255 },
    -- 与 LoadoutUI 仓库格子一致
    cellBorder = { 54, 67, 73, 200 },
    cellBg = { 26, 34, 40, 165 },
    badgeBg = { 10, 17, 22, 255 },
}

---@class OutcomeStyle
---@field color number[]
---@field caption string

---@type table<string, OutcomeStyle>
local OUTCOME_STYLE = {
    higher = { color = C.green, caption = "升值" },
    lower = { color = C.red, caption = "贬值" },
    steal = { color = C.amber, caption = "被叼走" },
}

-- 与交易行物资仓库同源：列数由数据层提供，按目录真实占格摆放。
local warehouseColumns_ = 12
-- 交易行按「滚动到底再补 12 行」渐进加载，这里沿用同一节奏与最小行数。
local WAREHOUSE_MIN_ROWS = 12
local WAREHOUSE_CELL_MIN, WAREHOUSE_CELL_MAX = 30, 54
-- 许愿池固定 4×4：一次只处理一件物资，最大 4×3 / 3×4 / 2×4 都能完整放下。
local POOL_COLUMNS, POOL_ROWS = 4, 4
local OCCUPY_STRIDE = 100

---@type Panel?
local root_ = nil
---@type Panel?
local warehousePanel_ = nil
---@type ScrollView?
local warehouseScroll_ = nil
---@type Panel?
local warehouseGrid_ = nil
---@type Panel?
local poolPanel_ = nil
---@type Panel?
local poolGrid_ = nil
---@type Panel?
local mynaPanel_ = nil
---@type Label?
local feedback_ = nil
---@type Label?
local mynaLine_ = nil
---@type Panel?
local dragGhost_ = nil
---@type DragDropContext?
local drag_ = nil
---@type Label?
local balanceLabel_ = nil
---@type Label?
local warehouseInfo_ = nil
---@type Label?
local poolInfo_ = nil

--- 许愿池里的一件物资实例。
---@class PoolPlacement
---@field uid number
---@field itemId string
---@field column number
---@field row number
---@field width number
---@field height number
---@field state string "rolling" | "ready" | "stolen"
---@field outcome string?
---@field pendingUid number? 待领取奖品编号（ready 状态才有）
---@field voice string? 结算语音，兑换揭晓时播放
---@field sourceId string? 投入时的物资 id（揭晓后 itemId 会变成奖品，成就判定要用原始物资）
---@field elapsed number
---@field markTimer number? 被叼走标记的剩余显示时长；每件实例各自计时，
---  不能共用一个全局定时器，否则连续被叼走时后一批会覆盖前一批，先前的 ✕ 标记永久残留。

---@type PoolPlacement[]
local placements_ = {}
local nextPlacementUid_ = 1

---@class WishPoolPressBase
---@field id string
---@field from string "warehouse" | "pool"
---@field poolUid number?
---@field panel Panel
---@field pointerId number
---@field x number
---@field y number
---@field lastX number
---@field lastY number
---@field grabFractionX number
---@field grabFractionY number
---@field grabLocalX number
---@field grabLocalY number
---@field poolRotated boolean?

--- 已接管手势的拖拽状态。
---@class WishPoolPointer : WishPoolPressBase
---@field dragging boolean

--- 触屏仓库卡的「按下候选」：还没够长按时只记这里，不建 pointer_。
--- 仓库能滚动时先不接管手势，轻扫直接交给 ScrollView；按住不动够久才升级成拖拽。
--- 仓库铺满物资时整片区域都是卡片，没有这一步玩家没有任何地方可以滑动。
---@class WishPoolPress : WishPoolPressBase
---@field heldTime number 按住累计时长（秒），到 TOUCH_DRAG_HOLD 就升级为拖拽

---@type WishPoolPointer?
local pointer_ = nil
---@type WishPoolPress?
local press_ = nil

local selectedId_ = ""
local suppressClick_ = false
local revision_ = -1
local width_, height_ = -1, -1
local cellSize_ = 44
-- 仓库与许愿池的格子尺寸必须分开：两者受各自面板宽高约束，数值通常不同，
-- 共用一个变量会让仓库按许愿池的格子换算坐标，多格物资落点整体错位。
local warehouseCell_ = 44
local poolSize_ = 44
local poolColumns_, poolRows_ = POOL_COLUMNS, POOL_ROWS
-- 仓库可渲染行数：随滚动逐步增长到持久化上限，避免一开始就铺满 64 行。
local warehouseRows_ = WAREHOUSE_MIN_ROWS
local warehouseMaxRows_ = WAREHOUSE_MIN_ROWS
-- 仓库内拖动整理后只改布局，刷新留到 Update，避免在 PointerUp 分发时销毁源卡片。
local warehouseLayoutDirty_ = false

-- 仓库卡片与格子底纹的当前实例；滚动扩行与选中态都直接复用它们。
---@class WishWarehouseEntry
---@field item TradeItem
---@field count number
---@field columns number
---@field rows number
---@field column number
---@field row number
---@field rotated boolean
---@field card Panel

---@type WishWarehouseEntry[]
local warehouseEntries_ = {}
---@type Panel[]
local warehouseCells_ = {}
local warehouseCellsSize_ = 0
local hoverColumn_, hoverRow_ = 0, 0
local hoverWarehouse_ = false
local overflowPending_ = false
local onBack_ = function() end

local function Text(id, text, size, color, props)
    local p = props or {}
    p.id, p.text, p.fontSize, p.fontColor = id, text, size, color or C.white
    return UI.Label(p)
end

local function Button(id, text, action, props)
    local p = props or {}
    p.id, p.text, p.fontSize = id, text, p.fontSize or 11
    p.fontWeight = "bold"
    p.height, p.borderRadius, p.borderWidth = p.height or 38, 0, 1
    p.borderColor, p.backgroundColor = p.borderColor or C.line, p.backgroundColor or { 20, 32, 34, 255 }
    p.hoverBackgroundColor, p.pressedBackgroundColor = { 34, 52, 52, 255 }, { 13, 24, 26, 255 }
    p.textColor, p.boxShadow = p.textColor or C.white, false
    p.disabledBackgroundColor, p.disabledTextColor = { 28, 38, 40, 255 }, C.dim
    p.onClick = function(_, event)
        if event and not event:IsPrimaryAction() then return end
        action()
    end
    return UI.Button(p)
end

local function Clear(panel)
    local children = {}
    for i, child in ipairs(panel:GetChildren()) do children[i] = child end
    for _, child in ipairs(children) do child:Destroy() end
end

local function SetFeedback(text, color)
    if not feedback_ then return end
    feedback_:SetText(text)
    feedback_:SetFontColor(color or C.muted)
end

local function RefreshBalance()
    if balanceLabel_ then balanceLabel_:SetText(Money.FormatMoney(Inventory:GetBalance())) end
end

-- ============================================================================
-- 网格底纹与物资卡（与 LoadoutUI 仓库同一画法）
-- ============================================================================

---@param grid Panel
---@param columns number
---@param rows number
---@param size number
---@param prefix string
local function DrawCells(grid, columns, rows, size, prefix)
    for row = 1, rows do
        for column = 1, columns do
            grid:AddChild(UI.Panel {
                id = prefix .. column .. "_" .. row,
                position = "absolute", left = (column - 1) * size, top = (row - 1) * size,
                width = size, height = size, borderWidth = 1, borderColor = C.cellBorder,
                backgroundColor = C.cellBg, pointerEvents = "none",
            })
        end
    end
end

---@param item TradeItem
---@param count number
---@param columns number
---@param rows number
---@param size number
---@param id string?
---@param rotated boolean?
---@param extra table?
---@return Panel
local function BuildItemCard(item, count, columns, rows, size, id, rotated, extra)
    -- 卡片上只显示物品图与数量；名称等详情交给点击时的悬浮提示（ItemTip）。
    local children = {
        TradeUI.ItemArt(item, "100%", true, rotated),
        Text(nil, "×" .. tostring(count), 9, C.white,
            { position = "absolute", right = 5, bottom = 4, backgroundColor = C.badgeBg, paddingHorizontal = 3 }),
    }
    if extra then children[#children + 1] = extra end
    return UI.Panel {
        id = id, position = "absolute", zIndex = 2, overflow = "hidden",
        left = 0, top = 0, width = size * columns - 2, height = size * rows - 2,
        borderWidth = 1, borderColor = item.color,
        backgroundGradient = TradeUI.ItemBackground(item),
        children = children,
    }
end

-- ============================================================================
-- 烟雾特效：物资消失时在格子上冒一团烟
-- ============================================================================

--- 烟雾粒子控件。挂在许愿池网格上，自带生命周期，播完自动移除。
local Smoke = UI.Widget:Extend("WishPoolSmoke")

function Smoke:Init(props)
    UI.Widget.Init(self, props)
    self.elapsed_ = 0
    -- 每个烟团随机方向与相位，避免多次触发时看起来一模一样。
    ---@type {angle: number, dist: number, radius: number, delay: number, rise: number}[]
    self.puffs_ = {}
    local count = props.puffs or 9
    for index = 1, count do
        self.puffs_[index] = {
            angle = math.random() * math.pi * 2,
            dist = 0.18 + math.random() * 0.34,
            radius = 0.16 + math.random() * 0.16,
            delay = math.random() * 0.22,
            rise = 0.1 + math.random() * 0.16,
        }
    end
end

function Smoke:Update(dt)
    if self.removing_ then
        -- 上一帧已停止绘制，这一帧再真正摘除，避开遍历子节点时的改动。
        if self.parent then self:Remove() end
        self:Destroy()
        return
    end
    self.elapsed_ = self.elapsed_ + dt
    local life = self.props.life or 0.75
    if self.elapsed_ >= life then
        self.removing_ = true
        self:SetVisible(false)
    end
end

function Smoke:Render(vg)
    local r = self:GetAbsoluteLayout()
    if not r or r.w <= 0 then return end
    local life = self.props.life or 0.75
    local progress = math.min(1, self.elapsed_ / life)
    local base = self.props.tint or { 214, 226, 222 }
    local cx, cy = r.x + r.w / 2, r.y + r.h / 2
    local unit = math.min(r.w, r.h)
    nvgSave(vg)
    nvgIntersectScissor(vg, r.x, r.y, r.w, r.h)
    for _, puff in ipairs(self.puffs_) do
        local t = progress - puff.delay
        if t > 0 then
            local p = math.min(1, t / math.max(0.001, 1 - puff.delay))
            -- 先快速膨胀、再缓慢变淡：烟雾消散的常见节奏。
            local expand = 1 - (1 - p) * (1 - p)
            local distance = puff.dist * unit * expand
            local radius = puff.radius * unit * (0.5 + expand * 1.1)
            local x = cx + math.cos(puff.angle) * distance
            local y = cy + math.sin(puff.angle) * distance - puff.rise * unit * expand
            local alpha = (1 - p) * 150 * (p < 0.15 and p / 0.15 or 1)
            nvgBeginPath(vg)
            nvgCircle(vg, x, y, radius)
            nvgFillPaint(vg, nvgRadialGradient(vg, x, y, 0, radius,
                nvgRGBA(base[1], base[2], base[3], math.floor(alpha)),
                nvgRGBA(base[1], base[2], base[3], 0)))
            nvgFill(vg)
        end
    end
    nvgRestore(vg)
end

--- 在一格上播一次烟雾。
---@param column number
---@param row number
---@param columns number 占格列数
---@param rows number 占格行数
---@param tint number[]?
local function SpawnSmoke(column, row, columns, rows, tint)
    if not poolGrid_ then return end
    local smoke = Smoke {
        id = "wishPoolSmoke", position = "absolute", zIndex = 20, pointerEvents = "none",
        left = (column - 1) * cellSize_, top = (row - 1) * cellSize_,
        width = cellSize_ * columns, height = cellSize_ * rows,
        life = 0.75, tint = tint,
    }
    poolGrid_:AddChild(smoke)
end

--- 兑换中的占位框：物资已经消失，只留一个空格等结果。
---@param columns number
---@param rows number
---@param size number
---@param caption string
---@param color number[]
---@param id string?
---@return Panel
local function BuildPendingCard(columns, rows, size, caption, color, id)
    return UI.Panel {
        id = id, position = "absolute", zIndex = 2, overflow = "hidden",
        left = 0, top = 0, width = size * columns - 2, height = size * rows - 2,
        borderWidth = 1, borderColor = { color[1], color[2], color[3], 150 },
        backgroundColor = { 24, 26, 22, 120 },
        children = {
            Text(nil, "···", 18, { color[1], color[2], color[3], 190 }, { width = "100%", height = "100%",
                textAlign = "center", verticalAlign = "middle", pointerEvents = "none" }),
            Text(nil, caption, 8, color, { position = "absolute", left = 2, right = 2, bottom = 3,
                textAlign = "center", maxLines = 1, pointerEvents = "none" }),
        },
    }
end

---@param columns number
---@param rows number
---@param size number
---@param color number[]
---@param caption string
---@param id string?
---@return Panel
local function BuildMarkCard(columns, rows, size, color, caption, id)
    return UI.Panel {
        -- ✕ 标记层级低于奖品卡（zIndex=2）：万一两者位置重叠，奖品也必须还能被点到、拖走。
        id = id, position = "absolute", zIndex = 1, overflow = "hidden",
        left = 0, top = 0, width = size * columns - 2, height = size * rows - 2,
        borderWidth = 1, borderColor = color, backgroundColor = { 14, 22, 24, 200 },
        children = {
            Text(nil, "✕", 20, color, { width = "100%", height = "100%",
                textAlign = "center", verticalAlign = "middle", pointerEvents = "none" }),
            Text(nil, caption, 8, color, { position = "absolute", left = 2, right = 2, bottom = 3,
                textAlign = "center", maxLines = 1, pointerEvents = "none" }),
        },
    }
end

-- ============================================================================
-- 许愿池占格计算
-- ============================================================================

local function Footprint(id, rotated)
    local w, h = Inventory:GetMaterialFootprint(id)
    if rotated then return h, w end
    return w, h
end

--- 许愿池是否已有物资（兑换中或待收取）。一次只允许处理一件。
---@return boolean
local function HasOccupant()
    for _, p in ipairs(placements_) do
        if p.state == "rolling" or p.state == "ready" then return true end
    end
    return false
end

--- 已被占用的格子。
--- 被叼走的 ✕ 标记在显示期间同样占格：它是一块盖在网格上的实体，若判为空格，
--- 下一件奖品会被排到它下面、被压住取不出来；标记到点消失后格子才真正空出来。
---@param ignoreUid number?
---@return table<number, boolean>
local function OccupiedMap(ignoreUid)
    local map = {}
    for _, p in ipairs(placements_) do
        local counts = p.uid ~= ignoreUid
        -- stolen 只有在倒计时结束后才不占格；仍在显示的标记必须挡住这块区域。
        if counts and p.state == "stolen" and (p.markTimer or 0) <= 0 then counts = false end
        if counts then
            for row = p.row, p.row + p.height - 1 do
                for column = p.column, p.column + p.width - 1 do
                    map[row * OCCUPY_STRIDE + column] = true
                end
            end
        end
    end
    return map
end

---@param occupied table<number, boolean>
---@param column number
---@param row number
---@param w number
---@param h number
---@return boolean
local function Fits(occupied, column, row, w, h)
    if column < 1 or row < 1 or column + w - 1 > poolColumns_ or row + h - 1 > poolRows_ then
        return false
    end
    for r = row, row + h - 1 do
        for c = column, column + w - 1 do
            if occupied[r * OCCUPY_STRIDE + c] then return false end
        end
    end
    return true
end

---@param id string
---@param preferenceColumn? number
---@param preferenceRow? number
---@param ignoreUid? number
---@return number? column
---@return number? row
---@return boolean rotated
local function FindSpot(id, preferenceColumn, preferenceRow, ignoreUid)
    local occupied = OccupiedMap(ignoreUid)
    local w, h = Inventory:GetMaterialFootprint(id)
    local square = w == h
    if preferenceColumn and preferenceRow then
        for turn = 1, square and 1 or 2 do
            local rotated = turn == 2
            local fw, fh = Footprint(id, rotated)
            if Fits(occupied, preferenceColumn, preferenceRow, fw, fh) then
                return preferenceColumn, preferenceRow, rotated
            end
        end
        for turn = 1, square and 1 or 2 do
            local rotated = turn == 2
            local fw, fh = Footprint(id, rotated)
            local column = preferenceColumn - math.floor((fw - 1) / 2)
            local row = preferenceRow - math.floor((fh - 1) / 2)
            if Fits(occupied, column, row, fw, fh) then return column, row, rotated end
        end
    end
    for turn = 1, square and 1 or 2 do
        local rotated = turn == 2
        local fw, fh = Footprint(id, rotated)
        for row = 1, poolRows_ - fh + 1 do
            for column = 1, poolColumns_ - fw + 1 do
                if Fits(occupied, column, row, fw, fh) then return column, row, rotated end
            end
        end
    end
    return nil, nil, false
end

-- ============================================================================
-- 指针与拖拽
-- ============================================================================

local function Contains(widget, x, y)
    local r = widget:GetAbsoluteLayoutForHitTest()
    return x >= r.x and x <= r.x + r.w and y >= r.y and y <= r.y + r.h
end

---@param x number
---@param y number
---@return number column
---@return number row
local function CellAt(x, y)
    if not poolGrid_ or not Contains(poolGrid_, x, y) then return 0, 0 end
    local r = poolGrid_:GetAbsoluteLayoutForHitTest()
    local column = math.floor((x - r.x) / cellSize_) + 1
    local row = math.floor((y - r.y) / cellSize_) + 1
    if column < 1 or column > poolColumns_ or row < 1 or row > poolRows_ then return 0, 0 end
    return column, row
end

local function OverWarehouse(x, y)
    return warehouseScroll_ ~= nil and warehouseGrid_ ~= nil
        and Contains(warehouseScroll_, x, y) and Contains(warehouseGrid_, x, y)
end

---@class WarehouseDropTarget
---@field column number
---@field row number
---@field rotated boolean
---@field width number
---@field height number

-- 复刻整备仓库的落点算法（CarryInteraction.Resolve）：先按当前朝向，再换朝向，
-- 都放不下时向袋内吸附边缘再试。手写简化版没有吸附，抓在卡片右下角或贴近边界
-- 时落点会越界，空位也被判红。
---@param id string
---@param x number
---@param y number
---@return WarehouseDropTarget?
---@return boolean valid
local function WarehouseTarget(id, x, y)
    if not warehouseGrid_ or not warehouseRows_ then return nil, false end
    local pointer = pointer_
    -- 整块物资仓库就是一个袋。落点换算依赖网格上的 dropPocket/dropCellSize，
    -- 这里按当前尺寸补齐一次，避免布局尚未刷新时读到旧值或 nil。
    local gridProps = warehouseGrid_.props --[[@as table]]
    if not gridProps.dropPocket
        or gridProps.dropPocket.height ~= warehouseMaxRows_
        or gridProps.dropCellSize ~= warehouseCell_ then
        CarryInteraction.Configure(warehouseGrid_, "materialWarehouse", 1,
            { column = 1, row = 1, width = warehouseColumns_, height = warehouseMaxRows_ }, warehouseCell_)
    end
    local rotated = pointer ~= nil and pointer.poolRotated == true
    -- 抓取格必须按「局部像素 ÷ 格子尺寸」算，不能按卡片宽比例：
    -- 卡片宽是「格子数×格子−2」，比例折算会在格子边缘差一格，多格物资落点整体偏一格。
    local grabColumn, grabRow = 0, 0
    if pointer then
        local fw, fh = Inventory:GetMaterialFootprint(id)
        local gx, gy = pointer.grabLocalX or 0, pointer.grabLocalY or 0
        local w, h = rotated and fh or fw, rotated and fw or fh
        grabColumn = math.min(w - 1, math.floor(gx / math.max(1, warehouseCell_)))
        grabRow = math.min(h - 1, math.floor(gy / math.max(1, warehouseCell_)))
    end
    ---@type {rotated: boolean?, grabColumn: number?, grabRow: number?}
    local context = {
        rotated = rotated,
        grabColumn = grabColumn,
        grabRow = grabRow,
    }
    local position, width, height, valid = CarryInteraction.Resolve(warehouseGrid_, id, x, y, context,
        function(candidate)
            -- 与交易行一致的越界保护：行数超出持久化仓库容量直接拒绝。
            local w, h = Inventory:GetMaterialFootprint(id)
            if candidate.row + (candidate.rotated and w or h) - 1 > warehouseMaxRows_ then return false end
            return Inventory:CanPlaceMaterialWarehouseItem(id, candidate.column, candidate.row,
                candidate.rotated == true)
        end)
    if not position then return nil, false end
    ---@type WarehouseDropTarget
    local result = {
        column = position.column, row = position.row, rotated = position.rotated == true,
        width = width, height = height,
    }
    return result, valid
end

--- 高亮投放预览：
---  - 仓库物资拖到许愿池 → 显示许愿池落点
---  - 仓库物资拖回仓库 → 显示仓库内的新位置
---  - 奖品拖到仓库 → 高亮仓库
local function SetHover(column, row, overWarehouse, x, y)
    local changed = column ~= hoverColumn_ or row ~= hoverRow_ or overWarehouse ~= hoverWarehouse_
    hoverColumn_, hoverRow_, hoverWarehouse_ = column, row, overWarehouse
    local poolPreview = poolGrid_ and poolGrid_:FindById("wishPoolHover")
    local warehousePreview = warehouseGrid_ and warehouseGrid_:FindById("wishWarehouseHover")
    if overWarehouse then
        if poolPreview then poolPreview:Hide() end
        if warehousePreview then
            if pointer_ and pointer_.from == "warehouse" and x and y then
                local position, valid = WarehouseTarget(pointer_.id, x, y)
                if position then
                    warehousePreview:SetStyle({
                        left = (position.column - 1) * warehouseCell_, top = (position.row - 1) * warehouseCell_,
                        width = warehouseCell_ * position.width - 2, height = warehouseCell_ * position.height - 2,
                        borderColor = valid and C.green or C.red,
                        backgroundColor = valid and { 72, 225, 172, 50 } or { 255, 104, 100, 50 },
                    })
                    warehousePreview:Show()
                else
                    warehousePreview:Hide()
                end
            else
                -- 奖品拖回仓库：只高亮仓库区域，具体落点由仓库自己分配。
                warehousePreview:SetStyle({ left = 0, top = 0, width = warehouseCell_, height = warehouseCell_,
                    borderColor = C.green, backgroundColor = { 72, 225, 172, 50 } })
                warehousePreview:Show()
            end
        end
        return
    end
    if warehousePreview then warehousePreview:Hide() end
    if not poolPreview then return end
    if column == 0 or row == 0 or not pointer_ or pointer_.from ~= "warehouse" then
        poolPreview:Hide()
        return
    end
    if not changed and poolPreview:IsVisible() then return end
    -- 一次只放一件：池里有物资时任何位置都不可投放。
    if HasOccupant() then
        poolPreview:SetStyle({ left = 0, top = 0, width = POOL_COLUMNS * cellSize_,
            height = POOL_ROWS * cellSize_, borderColor = C.red,
            backgroundColor = { 255, 104, 100, 35 } })
        poolPreview:Show()
        return
    end
    local targetColumn, targetRow, rotated = FindSpot(pointer_.id, column, row)
    if not targetColumn then
        local w, h = Footprint(pointer_.id, false)
        poolPreview:SetStyle({ left = (column - 1) * cellSize_, top = (row - 1) * cellSize_,
            width = cellSize_ * w, height = cellSize_ * h,
            borderColor = C.red, backgroundColor = { 255, 104, 100, 45 } })
    else
        local w, h = Footprint(pointer_.id, rotated)
        poolPreview:SetStyle({ left = (targetColumn - 1) * cellSize_, top = (targetRow - 1) * cellSize_,
            width = cellSize_ * w, height = cellSize_ * h,
            borderColor = C.green, backgroundColor = { 72, 225, 172, 45 } })
    end
    poolPreview:Show()
end

-- 拖动超过这个位移才算真正开始拖拽（基准像素）。
local DRAG_THRESHOLD = 10
-- 触屏仓库卡：手指按住不动超过这个时长才升级为拖拽；之前滑动一律交给 ScrollView。
-- 仓库铺满物资时整片区域都是卡片，没有长按门槛的话玩家根本没法滑下看后面的物资。
local TOUCH_DRAG_HOLD = 0.25

local function ResetPointer()
    if pointer_ then pointer_.panel.state.isDragging = false end
    pointer_ = nil
    press_ = nil
    if dragGhost_ then dragGhost_:Hide() end
    SetHover(0, 0, false)
end

--- 记录一份「按下候选」。
---@param card any
---@param id string
---@param from string "warehouse" | "pool"
---@param poolUid number?
---@param event PointerEvent
---@return WishPoolPress
local function CapturePress(card, id, from, poolUid, event)
    local r = card:GetAbsoluteLayoutForHitTest()
    -- event.x/y 是基准像素的绝对坐标（引擎只做屏幕→基准换算，不减去控件位置）。
    local absX, absY = math.max(0, event.x), math.max(0, event.y)
    local localX, localY = absX - r.x, absY - r.y
    ---@type WishPoolPress
    local press = {
        id = id, from = from, poolUid = poolUid, panel = card, pointerId = event.pointerId,
        -- 统一存基准像素的绝对坐标：全局 PointerMove 给出的也是基准像素，两边可直接相减。
        x = absX, y = absY, lastX = absX, lastY = absY,
        grabFractionX = math.max(0, math.min(1, localX / math.max(1, r.w))),
        grabFractionY = math.max(0, math.min(1, localY / math.max(1, r.h))),
        -- 抓取格按「局部像素 ÷ 格子尺寸」算，避免按卡片宽比例折算在格子边缘差一格。
        grabLocalX = math.max(0, localX),
        grabLocalY = math.max(0, localY),
        -- 沿用卡片原有朝向，拖动整理时不会突然转向。
        poolRotated = card.props.warehouseRotated == true,
        heldTime = 0,
    }
    return press
end

--- 候选人升级为真正的拖拽：转成 pointer_ 并接管后续移动。
---@param press WishPoolPress
local function ArmPress(press)
    ---@type WishPoolPointer
    local pointer = {
        id = press.id, from = press.from, poolUid = press.poolUid, panel = press.panel,
        pointerId = press.pointerId, x = press.x, y = press.y, lastX = press.lastX, lastY = press.lastY,
        grabFractionX = press.grabFractionX, grabFractionY = press.grabFractionY,
        grabLocalX = press.grabLocalX, grabLocalY = press.grabLocalY,
        poolRotated = press.poolRotated, dragging = false,
    }
    pointer_ = pointer
    press_ = nil
end

local function UpdateGhost(x, y)
    if not dragGhost_ or not pointer_ then return end
    local item = Inventory:GetItem(pointer_.id)
    if not item then return end
    local w, h = Inventory:GetMaterialFootprint(pointer_.id)
    -- 幽灵图用「局部像素」定位（与落点判定的抓取格同一套基准），
    -- 不能用卡片宽比例：卡片宽是「格子×列数−2」，比例与格子边界最多差一整格。
    local grid = pointer_.from == "warehouse" and warehouseCell_ or cellSize_
    local ghostW, ghostH = w * grid, h * grid
    if dragGhost_.props.wishArtId ~= pointer_.id then
        local children = {}
        for i, child in ipairs(dragGhost_:GetChildren()) do children[i] = child end
        for _, child in ipairs(children) do child:Destroy() end
        dragGhost_:AddChild(TradeUI.ItemArt(item, "100%", true))
        dragGhost_.props.wishArtId = pointer_.id
    end
    dragGhost_:SetStyle({ left = x - (pointer_.grabLocalX or 0), top = y - (pointer_.grabLocalY or 0),
        width = ghostW, height = ghostH })
    dragGhost_:Show()
end

--- 仓库当前是否真的能滚动（内容高于视口）。
--- 装得下时滑动没有可滚动的内容，按下即拖更顺手；只有在能滚的时候才需要区分轻扫与长按。
--- 布局尚未刷新（尺寸为 0）时按「能滚动」处理：先记候选最坏只是需要按住不动，
--- 反过来判成不能滚动则会让玩家在铺满的仓库里彻底滑不动。
---@return boolean
local function WarehouseScrollable()
    if not warehouseScroll_ or not warehouseGrid_ then return false end
    local view = warehouseScroll_:GetAbsoluteLayoutForHitTest()
    local content = warehouseGrid_:GetAbsoluteLayoutForHitTest()
    if view.w <= 0 or view.h <= 0 or content.h <= 0 then return true end
    return content.h > view.h + 1
end

--- 与 LoadoutUI 一致：形参不标注具体类型，以便覆盖 Widget 的手势方法。
---@param card any
---@param id string
---@param from string "warehouse" | "pool"
---@param poolUid number?
local function MakeDraggable(card, id, from, poolUid)
    card.props.onPointerDown = function(event)
        if pointer_ or press_ or not event:IsPrimaryAction() then return end
        suppressClick_ = false
        local press = CapturePress(card, id, from, poolUid, event)
        -- 触屏仓库卡且仓库确实能滚动时，先只记候选：轻扫交给 ScrollView 滚动，
        -- 按住不动够久（见 UpdateWarehouseScroll）才升级成拖拽。仓库铺满物资时
        -- 整片区域都是卡片，没有这一步玩家没有任何地方可以滑动。
        if from == "warehouse" and event.pointerType == "touch" and WarehouseScrollable() then
            press_ = press
            return
        end
        ArmPress(press)
    end
    -- 覆盖 Widget 的方法（与 LoadoutUI 同款）：返回 true 表示这张卡接管了本次拖拽。
    -- 只有已建 pointer_ 的按下才接管；候选阶段一律放行，让 ScrollView 正常滚动。
    card.OnPanStart = function(self)
        if pointer_ and pointer_.panel == self then
            self.state.isDragging = true
            return true
        end
        return false
    end
    card.OnPanMove = function() end
    card.OnPanEnd = function(self) self.state.isDragging = false end
    -- 轻扫滚动时 ScrollView 会取消按下指针；同步丢弃候选与拖拽，否则残留状态
    -- 会让后续卡片按不下去、仓库也不刷新。
    card.props.onPointerCancel = function(event)
        if pointer_ and pointer_.pointerId == event.pointerId then ResetPointer() end
        if press_ and press_.pointerId == event.pointerId then press_ = nil end
    end
    -- 双击奖品卡直接收回仓库，省去拖拽；仓库卡不启用（那里双击没有明确语义）。
    -- 注意参数顺序：onDoubleTap(event, widget)，与 onClick(widget, event) 相反。
    if from == "pool" then
        card.props.onDoubleTap = function(event)
            if event and event.StopPropagation then event:StopPropagation() end
            if not poolUid then return end
            -- 双击是明确意图，不受 suppressClick_ 影响（它只在拖拽后置位）。
            ItemTip.Hide()
            Page.Claim(poolUid)
        end
    end
    card.props.onClick = function(_, event)
        if event and not event:IsPrimaryAction() then return end
        if event then event:StopPropagation() end
        -- 这次按下发生过拖拽时，松手不应再当作点击选中。
        if suppressClick_ then
            suppressClick_ = false
            return
        end
        -- 点击卡片弹出详情浮层：卡片本身不显示名称，信息都在这里看。
        if from == "warehouse" then Page.SelectItem(id) end
    end
    -- Attach 会包一层 onClick 显示详情；必须放在本卡自己的 onClick 之后，否则会被覆盖。
    local tip = Inventory:GetItem(id)
    if tip then ItemTip.Attach(card, tip) end
end

-- 全局 Input 通道在原样派发时给的是屏幕像素（UI 内部才除以 scale），
-- 这里统一换算成基准像素，才能和 pointer_ 里存的绝对坐标直接比较。
local function GlobalPoint(event)
    return event.x / UI.GetScale(), event.y / UI.GetScale()
end

local function PointerMove(event)
    -- 候选阶段：只跟踪位置，轻扫时立刻丢弃候选把手势完全让给 ScrollView。
    local press = press_
    if press and press.pointerId == event.pointerId then
        local px, py = GlobalPoint(event)
        press.lastX, press.lastY = px, py
        if math.abs(px - press.x) + math.abs(py - press.y) > DRAG_THRESHOLD then
            press_ = nil
            press.panel.state.isDragging = false
        end
        return
    end
    local pointer = pointer_
    if not pointer or pointer.pointerId ~= event.pointerId or not drag_ then return end
    local x, y = GlobalPoint(event)
    -- pointer.x/y 保留按下点用于判断拖拽阈值；lastX/lastY 记录最新位置供仓库自动滚屏。
    pointer.lastX, pointer.lastY = x, y
    if not pointer.dragging and math.abs(x - pointer.x) + math.abs(y - pointer.y) > DRAG_THRESHOLD then
        drag_:StartDrag({ id = pointer.id, from = pointer.from }, pointer.panel, "", x, y)
        pointer.panel.state.isDragging = true
        pointer.dragging = true
        suppressClick_ = true
        -- 不能在这里调用 SelectItem：它会重建仓库网格，把正在拖的那张卡销毁，
        -- 后续 PointerUp 就找不到落点，表现为"只能拖一次"。选中态等松手后再定。
    end
    if not pointer.dragging then return end
    drag_:UpdateDragPosition(x, y)
    UpdateGhost(x, y)
    if pointer.from == "warehouse" then
        -- 仓库物资既可能拖进许愿池，也可能只是在仓库内整理位置。
        local column, row = CellAt(x, y)
        SetHover(column, row, column == 0 and OverWarehouse(x, y), x, y)
    else
        SetHover(0, 0, OverWarehouse(x, y), x, y)
    end
end

local function PointerUp(event)
    -- 候选阶段松手：没升级成拖拽就只是一次普通点击，丢弃候选让 onClick 正常生效。
    if press_ and press_.pointerId == event.pointerId then
        press_ = nil
        return
    end
    if not pointer_ or pointer_.pointerId ~= event.pointerId then return end
    if not event:IsPrimaryAction() then event:StopPropagation(); return end
    if drag_ and drag_:IsDragging() then
        local x, y = GlobalPoint(event)
        local from, itemId, poolUid = pointer_.from, pointer_.id, pointer_.poolUid
        local column, row = CellAt(x, y)
        local ontoWarehouse = OverWarehouse(x, y)
        -- 松手瞬间判定落点，必须在 ResetPointer 之前算（它依赖抓取比例）。
        local warehousePosition, warehouseValid = nil, false
        if from == "warehouse" and column == 0 and ontoWarehouse then
            warehousePosition, warehouseValid = WarehouseTarget(itemId, x, y)
        end
        ResetPointer()
        if from == "warehouse" then
            if column > 0 then
                drag_:EndDrag(poolGrid_)
                Page.Offer(itemId, column, row)
            elseif warehousePosition then
                drag_:EndDrag(warehouseValid and warehouseGrid_ or nil)
                if warehouseValid then
                    Page.RepositionWarehouse(itemId, warehousePosition)
                else
                    SetFeedback("这里放不下，物资保持原位", C.amber)
                end
            else
                drag_:EndDrag(nil)
                SetFeedback("物资已放回原位，拖到许愿池可投入，拖到仓库空格可整理", C.muted)
            end
        else
            drag_:EndDrag(ontoWarehouse and warehouseGrid_ or nil)
            if ontoWarehouse and poolUid then
                Page.Claim(poolUid)
            else
                SetFeedback("奖品还在许愿池里，拖到左侧仓库才会收取", C.muted)
            end
        end
        event:StopPropagation()
        return
    end
    ResetPointer()
end

--- 仓库内拖动整理：把物资移动到新的格子位置。
---@param id string
---@param position {column: number, row: number, rotated: boolean?}
function Page.RepositionWarehouse(id, position)
    local item = Inventory:GetItem(id)
    if not item then return end
    local ok, message = Inventory:MoveMaterialWarehouseItem(id, position.column, position.row,
        position.rotated == true)
    if not ok then
        SetFeedback(message or "位置无效，物资保持原位", C.amber)
        return
    end
    SetFeedback("已移动 " .. item.name, C.muted)
    warehouseLayoutDirty_ = true
end

-- ============================================================================
-- 许愿流程
-- ============================================================================

--- 重建许愿池：格子底纹 + 按真实占格摆放的物资卡。
function Page.RefreshPool()
    if not poolGrid_ then return end
    Clear(poolGrid_)
    DrawCells(poolGrid_, poolColumns_, poolRows_, cellSize_, "wishPoolCellBg")
    overflowPending_ = false
    -- 先把已领取的本地实例与持久化的待领取奖品对齐。
    local pendingList = Service.GetPending()
    local livePending = {}
    for _, entry in ipairs(pendingList) do livePending[entry.uid] = true end
    -- 本地实例只要带 pendingUid 就算持有这件奖品（兑换中或待领取都算），
    -- 否则兑换中的那一件会在下次刷新时被当成"缺失"重复补一份。
    local claimed = {}
    for index = #placements_, 1, -1 do
        local p = placements_[index]
        if p.pendingUid then
            -- 同一件奖品只保留一个实例：多出来的（历史重复）一并清掉。
            if not livePending[p.pendingUid] or claimed[p.pendingUid] then
                table.remove(placements_, index)
            else
                claimed[p.pendingUid] = true
            end
        end
    end
    for _, entry in ipairs(pendingList) do
        if not claimed[entry.uid] then
            -- 一次只展示一件：多出来的奖品留在待领取列表，等这一件取走后自动补上。
            if HasOccupant() then
                overflowPending_ = true
            else
                local column, row, rotated = FindSpot(entry.id)
                if column then
                    local w, h = Footprint(entry.id, rotated)
                    ---@type PoolPlacement
                    local placement = {
                        uid = nextPlacementUid_, itemId = entry.id, column = column, row = row,
                        width = w, height = h, state = "ready", pendingUid = entry.uid, elapsed = 0,
                    }
                    placements_[#placements_ + 1] = placement
                    nextPlacementUid_ = nextPlacementUid_ + 1
                else
                    overflowPending_ = true
                end
            end
        end
    end
    for _, p in ipairs(placements_) do
        local item = Inventory:GetItem(p.itemId)
        -- 兑换中的格子不放物品图：投入的东西已经消失，只留一个占位框等结果。
        if p.state == "rolling" or not item then
            local slot = BuildPendingCard(p.width, p.height, cellSize_,
                p.state == "rolling" and "兑换中…" or "", C.amber, "wishPoolItem" .. p.uid)
            slot:SetStyle({ left = (p.column - 1) * cellSize_ + 1, top = (p.row - 1) * cellSize_ + 1 })
            poolGrid_:AddChild(slot)
        else
            local rotated = p.width ~= item.gridWidth
            local card
            if p.state == "ready" then
                -- 奖品卡只显示物品图与数量，不加"拖回仓库"角标，靠左上角的提示文字说明操作。
                card = BuildItemCard(item, 1, p.width, p.height, cellSize_, "wishPoolItem" .. p.uid, rotated)
                MakeDraggable(card, p.itemId, "pool", p.uid)
            else
                local style = OUTCOME_STYLE.steal --[[@as OutcomeStyle]]
                card = BuildMarkCard(p.width, p.height, cellSize_, style.color, style.caption,
                    "wishPoolItem" .. p.uid)
            end
            card:SetStyle({ left = (p.column - 1) * cellSize_ + 1, top = (p.row - 1) * cellSize_ + 1 })
            poolGrid_:AddChild(card)
        end
    end
    local preview = UI.Panel { id = "wishPoolHover", position = "absolute", left = 0, top = 0,
        width = cellSize_, height = cellSize_, borderWidth = 2, borderColor = C.green,
        backgroundColor = { 72, 225, 172, 45 }, pointerEvents = "none", visible = false, zIndex = 5 }
    poolGrid_:AddChild(preview)
    if poolInfo_ then
        local ready, rolling = 0, 0
        for _, p in ipairs(placements_) do
            if p.state == "ready" then ready = ready + 1
            elseif p.state == "rolling" then rolling = rolling + 1 end
        end
        -- 一次只处理一件：这里始终只提示"当前这一件"该做什么。
        if ready > 0 then
            poolInfo_:SetText("拖回左侧仓库即可收取")
            poolInfo_:SetFontColor(C.green)
        elseif rolling > 0 then
            poolInfo_:SetText("八哥正在估价…")
            poolInfo_:SetFontColor(C.amber)
        elseif overflowPending_ then
            poolInfo_:SetText("还有奖品等空位")
            poolInfo_:SetFontColor(C.amber)
        else
            poolInfo_:SetText("")
        end
    end
end

--- 投放仓库物资：结算已落库，按真实占格放进许愿池并进入兑换中。
---@param itemId string
---@param column? number
---@param row? number
function Page.Offer(itemId, column, row)
    if itemId == "" then
        SetFeedback("先拖拽一件仓库物资到许愿池里", C.amber)
        return
    end
    -- 一次只处理一件：池里还有兑换中或待收取的物资时，必须先拖回仓库。
    if HasOccupant() then
        SetFeedback("先把手上的物资拖回仓库，才能再放一件", C.amber)
        return
    end
    local targetColumn, targetRow, rotated = FindSpot(itemId, column, row)
    if not targetColumn then
        SetFeedback("许愿池放不下这件物资，先等旁边腾出空位", C.amber)
        return
    end
    local result, failure, failureVoice = Service.Offer(itemId)
    if not result then
        -- 蓝色及以下被八哥嫌弃：播"一文不值"，其余失败（池子占用、空间不足）保持静音。
        if failureVoice then GameAudio.Play(failureVoice) end
        SetFeedback(failure or "许愿失败，物资已退回", C.red)
        return
    end
    -- 账本先记投入：结局在 Offer 返回时已确定，先存下但保持未揭晓，避免剧透。
    Ledger.RecordOffer(result.source, result.outcome.key, result.reward and result.reward.id or nil)
    LedgerView.Refresh()
    local w, h = Footprint(itemId, rotated)
    ---@type PoolPlacement
    local placement = {
        uid = nextPlacementUid_, itemId = itemId, column = targetColumn, row = targetRow,
        width = w, height = h, state = "rolling", elapsed = 0,
        outcome = result.outcome.key, pendingUid = result.pendingUid, voice = result.voice,
        sourceId = itemId,
    }
    nextPlacementUid_ = nextPlacementUid_ + 1
    placements_[#placements_ + 1] = placement
    selectedId_ = ""
    Page.RefreshPool()
    -- 物资被“吞掉”的瞬间在落点上冒烟，明确表示东西已经消失。
    -- 必须放在 RefreshPool 之后：刷新会清空网格子节点，先加会被一起清掉。
    SpawnSmoke(placement.column, placement.row, placement.width, placement.height)
    local card = poolGrid_:FindById("wishPoolItem" .. placement.uid)
    if card then
        card:Animate({ keyframes = {
            [0] = { opacity = 0.2, scale = 0.8 }, [1] = { opacity = 1, scale = 1 },
        }, duration = 0.18, fillMode = "forwards" })
    end
    SetFeedback("物资已投入，八哥正在估价…", C.green)
    if mynaLine_ then mynaLine_:SetText("「让我看看这个值多少～」") end
    if mynaPanel_ then
        mynaPanel_:Animate({ keyframes = {
            [0] = { translateY = 0, rotate = 0 }, [0.5] = { translateY = -8, rotate = -3 },
            [1] = { translateY = 0, rotate = 0 },
        }, duration = Config.RollSeconds, fillMode = "forwards" })
    end
    Page.RefreshWarehouse()
end

--- 把许愿池里的奖品拖回仓库。
---@param poolUid number
function Page.Claim(poolUid)
    local placement = nil
    for _, p in ipairs(placements_) do
        if p.uid == poolUid then placement = p; break end
    end
    if not placement or placement.state ~= "ready" or not placement.pendingUid then
        SetFeedback("这件奖品还不能收取", C.amber)
        return
    end
    local ok, message = Service.Claim(placement.pendingUid)
    if not ok then
        SetFeedback(message or "收取失败", C.red)
        return
    end
    for index = #placements_, 1, -1 do
        if placements_[index] == placement then table.remove(placements_, index) end
    end
    SetFeedback(message or "已收入仓库", C.green)
    if mynaLine_ then mynaLine_:SetText("「拿好，别弄丢啦。」") end
    Page.RefreshPool()
    Page.RefreshWarehouse()
end

--- 揭晓后上报许愿池成就；prize 是本次真正拿到的奖品，为 nil 表示被叼走。
--- 不能只看 p.state：奖品在池内放不下时 state 也会是 stolen，但奖品仍在待领取列表里。
---@param p PoolPlacement
---@param prize WishPendingEntry?
---@return WishLedgerEntry? 本次记账条目；未投放或无法定位物资时为 nil
local function ReportWishAchievement(p, prize)
    -- 从存档恢复的待领取奖品没有 sourceId，它不算一次新的许愿，不参与上报。
    if not p.sourceId then return nil end
    local source = Inventory:GetItem(p.sourceId)
    if not source then return nil end
    local reward = prize and Inventory:GetItem(prize.id) or nil
    AchievementService.OnWishSettled(source.grade, reward and reward.grade or nil,
        reward and (p.outcome or "lower") or "steal",
        source.price, reward and reward.price or nil)
    -- 盈亏账本与成就同源：只有真的投放过、走到揭晓这一步才标记结算。
    local entry = Ledger.Settle(p.sourceId, reward and (p.outcome or "lower") or "steal",
        prize and prize.id or nil)
    LedgerView.Refresh()
    LedgerView.Pulse()
    return entry
end

--- 兑换计时：到点后把格子换成兑换所得的物资。
---@param dt number
local function AdvanceCells(dt)
    local revealed = false
    ---@type string?
    local revealedVoice = nil
    local stale = nil
    local smokeQueue = nil
    for _, p in ipairs(placements_) do
        if p.state == "rolling" then
            p.elapsed = p.elapsed + dt
            if p.elapsed >= Config.RollSeconds then
                p.elapsed = 0
                local prize = p.pendingUid and Service.FindPending(p.pendingUid) or nil
                local placed = false
                if prize and Inventory:GetItem(prize.id) then
                    -- 关键：结果占格可能和投入的物资不同，先找能放下的位置。
                    local w, h = Inventory:GetMaterialFootprint(prize.id)
                    local rotated = false
                    local column, row = p.column, p.row
                    local found = Fits(OccupiedMap(p.uid), column, row, w, h)
                    if not found and w ~= h and Fits(OccupiedMap(p.uid), column, row, h, w) then
                        rotated, w, h, found = true, h, w, true
                    end
                    if not found then
                        local fitColumn, fitRow, fitRotated = FindSpot(prize.id, column, row, p.uid)
                        if fitColumn then
                            column, row, rotated = fitColumn, fitRow, fitRotated
                            local fw, fh = Footprint(prize.id, rotated)
                            w, h, found = fw, fh, true
                        end
                    end
                    if found then
                        p.itemId = prize.id
                        p.column, p.row = column, row
                        p.width, p.height = w, h
                        p.state = "ready"
                        placed = true
                    else
                        -- 池内放不下更大件的奖品：保留在待领取列表，清出空位后自动出现。
                        print("[许愿池] 兑换结果 " .. prize.id .. " 在池内放不下，留待空位")
                    end
                end
                if not placed then
                    -- 被八哥叼走：物资彻底消失，位置冒烟后留一个短暂的 ✕ 标记。
                    p.state = "stolen"
                    p.pendingUid = nil
                    stale = stale or {}
                    stale[#stale + 1] = p
                    smokeQueue = smokeQueue or {}
                    smokeQueue[#smokeQueue + 1] = p
                end
                -- 揭晓时播八哥语音：叼走 / 贬值 / 升值三档。一次只处理一件，直接覆盖。
                revealedVoice = p.voice
                revealed = true
                -- 成就必须等到这一刻才上报：投入瞬间就解锁会让弹窗剧透结局。
                local ledgerEntry = ReportWishAchievement(p, prize)
                if ledgerEntry then
                    local delta = ledgerEntry.rewardPrice - ledgerEntry.sourcePrice
                    local tone = delta > 0 and C.green or delta < 0 and C.red or C.muted
                    local sourceName = Inventory:GetItem(ledgerEntry.sourceId)
                    SetFeedback(string.format("%s　单次 %s · 本局总盈亏 %s",
                        sourceName and sourceName.name or "物资",
                        LedgerView.SignedText(delta), LedgerView.SignedText(Ledger.Summary().net)), tone)
                end
            end
        end
    end
    if not revealed then return end
    -- 标记的计时必须在任何 RefreshPool 之前写好：RefreshPool 里的 FindSpot 会把
    -- markTimer 为 nil 的 stolen 实例当成已过期、不占格，下一件奖品就会落进 ✕ 标记里。
    if stale and #stale > 0 then
        for _, p in ipairs(stale) do p.markTimer = Config.StolenDisplaySeconds end
    end
    Page.RefreshPool()
    if revealedVoice then GameAudio.Play(revealedVoice) end
    -- 必须等刷新完再加粒子：RefreshPool 会清空网格子节点。
    if smokeQueue then
        for _, p in ipairs(smokeQueue) do
            SpawnSmoke(p.column, p.row, p.width, p.height, { 196, 206, 202 })
        end
    end
    for _, p in ipairs(placements_) do
        if p.state == "ready" then
            local card = poolGrid_:FindById("wishPoolItem" .. p.uid)
            if card then
                card:Animate({ keyframes = {
                    [0] = { scale = 0.7, opacity = 0.3 },
                    [0.6] = { scale = 1.08, opacity = 1 }, [1] = { scale = 1 },
                }, duration = 0.3, fillMode = "forwards" })
                break
            end
        end
    end
    RefreshBalance()
    Page.RefreshWarehouse()
end

---@param id string
function Page.SelectItem(id)
    selectedId_ = selectedId_ == id and "" or id
    local item = Inventory:GetItem(selectedId_)
    if item then
        SetFeedback(string.format("已选中 %s，拖到右侧许愿池里投入", item.name), C.white)
    else
        SetFeedback("把仓库物资拖进右侧许愿池的格子里", C.muted)
    end
    -- 只更新边框，不重建网格：点击回调正在分发时销毁卡片会中断事件。
    for _, entry in ipairs(warehouseEntries_) do
        entry.card:SetStyle({ borderColor = entry.item.id == selectedId_ and C.green or entry.item.color })
    end
end

-- ============================================================================
-- 仓库网格（复刻交易行出售页的物资仓库：12 列真实占格、滚动扩行、可拖拽整理）
-- ============================================================================

---@return WishWarehouseEntry[]
local function WarehouseItems()
    local layout = Inventory:GetMaterialWarehouseLayout()
    local list = {}
    for _, item in ipairs(Inventory.Items) do
        local position = layout[item.id]
        if position and item.category == "material" then
            local count = Inventory:GetWarehouseCount(item.id)
            if count > 0 then
                local w, h = Inventory:GetMaterialFootprint(item.id)
                local rotated = position.rotated == true
                list[#list + 1] = {
                    item = item, count = count,
                    columns = rotated and h or w, rows = rotated and w or h,
                    column = position.column, row = position.row, rotated = rotated,
                } --[[@as WishWarehouseEntry]]
            end
        end
    end
    table.sort(list, function(a, b)
        if a.row ~= b.row then return a.row < b.row end
        return a.column < b.column
    end)
    return list
end

-- 与交易行仓库卡片同款：品质色渐变底、左侧色条、名称、品质与合并计数。
---@param item TradeItem
---@param quantity number
---@param rotated boolean
---@return Panel
local function WarehouseCard(item, quantity, rotated)
    local color = item.color
    return UI.Panel {
        id = "wishCard_" .. item.id, position = "absolute", width = 120, height = 120,
        borderWidth = 1, borderColor = color, zIndex = 2, overflow = "hidden",
        backgroundGradient = TradeUI.ItemBackground(item),
        onPointerEnter = function(_, widget)
            if pointer_ then return end
            widget:SetStyle({ borderColor = C.green })
        end,
        onPointerLeave = function(_, widget)
            if pointer_ then return end
            widget:SetStyle({ borderColor = selectedId_ == item.id and C.green or color })
        end,
        children = {
            UI.Panel {
                id = "wishWarehouseArt_" .. item.id,
                position = "absolute", left = 5, top = 4, right = 5, bottom = 4,
                pointerEvents = "none", children = { TradeUI.ItemArt(item, "100%", true, rotated) },
            },
            UI.Panel { position = "absolute", left = 0, top = 0, bottom = 0, width = 3,
                backgroundColor = color, pointerEvents = "none" },
            Text("wishItemName_" .. item.id, item.name, 9, C.white, {
                position = "absolute", top = 3, left = 8, right = 8, height = 14, maxLines = 1,
            }),
            Text("wishOwned_" .. item.id, "×" .. quantity, 8, C.white, {
                position = "absolute", right = 4, bottom = 3, height = 12, paddingHorizontal = 4,
                backgroundColor = { 7, 15, 17, 230 }, fontWeight = "bold", verticalAlign = "middle",
            }),
            Text(nil, item.rarity, 8, color, {
                position = "absolute", bottom = 3, left = 8, height = 12, verticalAlign = "middle",
            }),
        },
    }
end

-- 格子底纹只在尺寸/行数变化时重建，滚动扩行与拖动刷新都复用已有格子。
---@param columns number
---@param rows number
---@param size number
local function LayoutWarehouseCells(columns, rows, size)
    if not warehouseGrid_ then return end
    if warehouseCellsSize_ == size and #warehouseCells_ == columns * rows then return end
    warehouseCellsSize_ = size
    for _, cell in ipairs(warehouseCells_) do cell:Destroy() end
    warehouseCells_ = {}
    for row = 1, rows do
        for column = 1, columns do
            local cell = UI.Panel {
                id = "wishWarehouseCell_" .. row .. "_" .. column,
                position = "absolute", left = (column - 1) * size, top = (row - 1) * size,
                width = size, height = size, borderWidth = 1, borderColor = { 39, 55, 58, 255 },
                backgroundColor = (row + column) % 2 == 0 and { 18, 28, 31, 255 } or { 15, 25, 28, 255 },
                pointerEvents = "none",
            }
            warehouseCells_[#warehouseCells_ + 1] = cell
            warehouseGrid_:AddChild(cell)
        end
    end
end

function Page.RefreshWarehouse()
    if not warehouseGrid_ or not warehouseScroll_ then return end
    local size = warehouseCell_
    local columns, maxRows = Inventory:GetMaterialWarehouseSize()
    warehouseColumns_ = columns
    warehouseMaxRows_ = math.max(WAREHOUSE_MIN_ROWS, maxRows)
    warehouseRows_ = math.max(WAREHOUSE_MIN_ROWS, math.min(warehouseMaxRows_, warehouseRows_))
    local items = WarehouseItems()
    -- 先按物资实际最低行数确定高度：格子底纹必须早于卡片加入，否则会盖在卡片上。
    for _, entry in ipairs(items) do
        warehouseRows_ = math.min(warehouseMaxRows_,
            math.max(warehouseRows_, entry.row + entry.rows - 1 + 6))
    end
    Clear(warehouseGrid_)
    warehouseCells_, warehouseEntries_ = {}, {}
    warehouseCellsSize_ = 0
    warehouseGrid_:SetStyle({ flexDirection = "column", flexWrap = "no-wrap", gap = 0, padding = 0,
        overflow = "hidden", backgroundColor = { 12, 22, 25, 255 },
        width = columns * size, minWidth = columns * size, height = warehouseRows_ * size, alignSelf = "flex-start" })
    LayoutWarehouseCells(columns, warehouseRows_, size)
    for _, entry in ipairs(items) do
        local card = WarehouseCard(entry.item, entry.count, entry.rotated)
        entry.card = card
        MakeDraggable(card, entry.item.id, "warehouse")
        -- 记住卡片当前朝向，拖动整理时沿用它，不会突然转向。
        card.props.warehouseRotated = entry.rotated
        warehouseEntries_[#warehouseEntries_ + 1] = entry
        warehouseGrid_:AddChild(card)
    end
    Page.LayoutWarehouseCards(size)
    local warehousePreview = UI.Panel { id = "wishWarehouseHover", position = "absolute",
        left = 0, top = 0, width = size, height = size, borderWidth = 2, borderColor = C.green,
        backgroundColor = { 72, 225, 172, 50 }, pointerEvents = "none", visible = false, zIndex = 5 }
    warehouseGrid_:AddChild(warehousePreview)
    if warehouseInfo_ then
        warehouseInfo_:SetText(#warehouseEntries_ == 0 and "仓库暂无物资"
            or (string.format("%d 类物资 · %d/%d 行", #warehouseEntries_, warehouseRows_, warehouseMaxRows_)))
    end
    revision_ = Inventory:GetRevision()
    RefreshBalance()
    UI.Layout()
    warehouseScroll_:UpdateContentSize()
end

--- 按格子尺寸重排仓库卡片；抓取与落点都以此为准，尺寸变化时不必重建卡片。
---@param size number
function Page.LayoutWarehouseCards(size)
    if not warehouseGrid_ then return end
    for _, entry in ipairs(warehouseEntries_) do
        entry.card:SetStyle({ left = (entry.column - 1) * size + 2, top = (entry.row - 1) * size + 2,
            width = entry.columns * size - 4, height = entry.rows * size - 4 })
        -- 一列宽的小卡放不下名字，只保留图标、品质与数量。
        local name = entry.card:FindById("wishItemName_" .. entry.item.id)
        if name then name:SetVisible(entry.columns > 1) end
    end
    -- 延迟 require：CarryInteraction 引用 TradeUI，不能在本模块顶部加载。
    local interaction = require("CarryInteraction")
    interaction.Configure(warehouseGrid_, "materialWarehouse", 1,
        { column = 1, row = 1, width = warehouseColumns_, height = warehouseMaxRows_ }, size)
end

-- 滚动接近底部时再补 12 行，与交易行一致；内容高度随行数增长。
---@param dt number
local function UpdateWarehouseScroll(dt)
    if not warehouseScroll_ or not warehouseGrid_ or not Page.IsVisible() then return end
    if warehouseRows_ < warehouseMaxRows_ then
        local _, sy = warehouseScroll_:GetScroll()
        local r = warehouseScroll_:GetAbsoluteLayoutForHitTest()
        -- 必须真的往下滚过才扩行：内容本来就比视口高时不算「滚到底」，
        -- 否则一进页面就直接补到上限，玩家会以为仓库已经满了。
        if sy > 0 and sy + r.h >= warehouseRows_ * warehouseCell_ - warehouseCell_ then
            warehouseRows_ = math.min(warehouseMaxRows_, warehouseRows_ + 12)
            warehouseGrid_:SetStyle({ height = warehouseRows_ * warehouseCell_ })
            LayoutWarehouseCells(warehouseColumns_, warehouseRows_, warehouseCell_)
            Page.LayoutWarehouseCards(warehouseCell_)
            if warehouseInfo_ then
                warehouseInfo_:SetText(string.format("%d 类物资 · %d/%d 行",
                    #warehouseEntries_, warehouseRows_, warehouseMaxRows_))
            end
            UI.Layout()
            warehouseScroll_:UpdateContentSize()
        end
    end
    -- 触屏长按升级：候选按住不动够久才转成拖拽，中途 ScrollView 一旦接管就放弃候选。
    local press = press_
    if press then
        local scrollState = warehouseScroll_ and warehouseScroll_.state
        if scrollState and scrollState.isDragging then
            press_ = nil
            press.panel.state.isDragging = false
        else
            press.heldTime = press.heldTime + math.max(0, math.min(dt or 0, 0.1))
            if press.heldTime >= TOUCH_DRAG_HOLD then
                -- 长按成立立即起拖并给出跟手幽灵图，不必等手指再次移动。
                ArmPress(press)
                local armed = pointer_
                if armed and drag_ and not drag_:IsDragging() then
                    drag_:StartDrag({ id = armed.id, from = armed.from }, armed.panel, "",
                        armed.lastX, armed.lastY)
                    armed.panel.state.isDragging = true
                    armed.dragging = true
                    suppressClick_ = true
                    UpdateGhost(armed.lastX, armed.lastY)
                    SetHover(0, 0, false)
                end
            end
        end
    end
    local pointer = pointer_
    if not pointer or not pointer.dragging then return end
    -- 拖到视口边缘时自动横纵滚动；内容原点自带滚动偏移，不叠加第二遍。
    local x, y = pointer.lastX or pointer.x, pointer.lastY or pointer.y
    if not Contains(warehouseScroll_, x, y) then return end
    local r = warehouseScroll_:GetAbsoluteLayoutForHitTest()
    local edge = math.min(24, r.w / 4, r.h / 4)
    local step = warehouseCell_ * 7.2 * math.max(0, math.min(dt or 1 / 60, 0.1))
    local dx = x < r.x + edge and -step or x > r.x + r.w - edge and step or 0
    local dy = y < r.y + edge and -step or y > r.y + r.h - edge and step or 0
    if dx ~= 0 or dy ~= 0 then warehouseScroll_:ScrollBy(dx, dy) end
end

-- ============================================================================
-- 布局
-- ============================================================================

function Page.UpdateLayout(force)
    if not root_ then return end
    local w, h = UI.GetViewportSize()
    if not force and w == width_ and h == height_ then return end
    width_, height_ = w, h
    local compact = w < 1100 or h < 590
    -- 与 SafeAreaView 的逐边内边距保持一致：左右各 18、上下各 16。
    -- 面板宽度必须按"去掉安全留白后的内容宽"算，否则两个面板加间距会撑出屏幕。
    local padX, padY = 18, 16
    local contentWidth = math.max(200, w - padX * 2)
    -- 仓库是 12 列真实占格，占比太小时格子会被压到 30px 下限、图标看不清；
    -- 这里给左侧更高占比，许愿池固定 4×4 仍有足够宽度。
    local leftWidth = math.floor(contentWidth * (compact and 0.52 or 0.50))
    if warehousePanel_ then warehousePanel_:SetStyle({ width = leftWidth }) end

    -- 仓库列数由数据层提供：格子按左面板内宽均分，撑满面板。
    local warehouseColumns = select(1, Inventory:GetMaterialWarehouseSize())
    warehouseColumns_ = warehouseColumns
    local inner = leftWidth - 24 - 8
    local warehouseSize = math.max(WAREHOUSE_CELL_MIN,
        math.min(WAREHOUSE_CELL_MAX, math.floor(inner / warehouseColumns)))
    local warehouseSizeChanged = warehouseSize ~= warehouseCell_
    warehouseCell_ = warehouseSize

    -- 许愿池固定 4×4：一次只处理一件物资，最大 4×3 / 3×4 / 2×4 都能完整放下。
    -- 宽度扣掉：面板间距 14、右面板边框 2、右面板左右内边距 24。
    local poolWidth = contentWidth - leftWidth - 14 - 26
    local mynaHeight = compact and 92 or 124
    -- 高度扣掉：页头 52、页头间距 12、右面板上下内边距 20、边框 2、
    -- 标题 18、语音行 14、提示行 13、反馈行 26、盈亏条 46 与它的间距。
    local availH = math.max(80, h - padY * 2 - 205 - mynaHeight)
    local byWidth = math.floor(poolWidth / POOL_COLUMNS)
    local byHeight = math.floor(availH / POOL_ROWS)
    -- 许愿池格子只受自身面板约束，不能跟着 12 列仓库一起缩小。
    local size = math.max(22, math.min(64, byWidth, byHeight))
    local poolSizeChanged = size ~= cellSize_
    cellSize_ = size
    local poolChanged = poolSizeChanged or poolColumns_ ~= POOL_COLUMNS or poolRows_ ~= POOL_ROWS
    poolColumns_, poolRows_, poolSize_ = POOL_COLUMNS, POOL_ROWS, size
    if poolGrid_ then
        poolGrid_:SetStyle({ width = POOL_COLUMNS * size, height = POOL_ROWS * size })
    end
    -- 仓库与许愿池的格子尺寸互不影响，任何一边变化都要各自重排。
    if warehouseSizeChanged then Page.RefreshWarehouse() end
    if poolSizeChanged then
        -- 缩小格子后原先的摆位可能越界，重新检查一遍。
        for _, p in ipairs(placements_) do
            if p.column + p.width - 1 > poolColumns_ or p.row + p.height - 1 > poolRows_ then
                local column, row = FindSpot(p.itemId, p.column, p.row, p.uid)
                if column then p.column, p.row = column, row end
            end
        end
    end
    if poolChanged then Page.RefreshPool() end
    LedgerView.UpdateLayout(w)
    if mynaPanel_ then
        mynaPanel_:SetStyle({ height = mynaHeight,
            maxHeight = math.max(76, math.floor((h - 280) * 0.3)) })
    end
    -- 仓库与许愿池格子尺寸通常不同，日志分开打印，便于核对落点换算。
    print(string.format("[许愿池] 布局 %.0f×%.0f，仓库 %d 列 × %d px（%d/%d 行），许愿池 %d×%d × %d px",
        w, h, warehouseColumns_, warehouseCell_, warehouseRows_, warehouseMaxRows_,
        poolColumns_, poolRows_, cellSize_))
end

-- ============================================================================
-- 生命周期
-- ============================================================================

function Page.IsVisible()
    return root_ ~= nil and root_:IsVisible()
end

function Page.Show()
    if not root_ then return end
    selectedId_ = ""
    Service.Load()
    -- 每次点进许愿池开一局新的盈亏记录，上一局就此封账。
    Ledger.BeginSession()
    LedgerView.Reset()
    root_:Show()
    Page.UpdateLayout(true)
    Page.RefreshWarehouse()
    Page.RefreshPool()
    LedgerView.Refresh()
    revision_ = Inventory:GetRevision()
    SetFeedback("把仓库物资拖进右侧许愿池的格子里", C.muted)
    if mynaLine_ then mynaLine_:SetText("「想要好运？先拿出点诚意。」") end
end

function Page.Hide()
    ResetPointer()
    if drag_ and drag_:IsDragging() then drag_:CancelDrag() end
    -- 被叼走的 ✕ 只是短暂的展示标记：离场时直接丢弃，重进页面不该再看到上一局的残留。
    for index = #placements_, 1, -1 do
        if placements_[index].state == "stolen" then table.remove(placements_, index) end
    end
    LedgerView.Reset()
    -- 一局都没投放就关掉时，这条空记录会被丢弃，不占历史。
    Ledger.EndSession()
    if root_ then root_:Hide() end
end

function Page.Back()
    Page.Hide()
    onBack_()
end

function Page.Update(dt)
    if not Page.IsVisible() then return end
    Page.UpdateLayout(false)
    AdvanceCells(dt)
    -- 被叼走的 ✕ 标记逐个倒计时并清理：多个标记互不影响，不会互相覆盖计时。
    local expired = false
    for index = #placements_, 1, -1 do
        local p = placements_[index]
        if p.state == "stolen" then
            p.markTimer = (p.markTimer or Config.StolenDisplaySeconds) - dt
            if p.markTimer <= 0 then
                table.remove(placements_, index)
                expired = true
            end
        end
    end
    if expired then Page.RefreshPool() end
    if warehouseLayoutDirty_ then
        warehouseLayoutDirty_ = false
        Page.RefreshWarehouse()
    elseif revision_ ~= Inventory:GetRevision() and not pointer_ and not press_ then
        -- 拖拽/按住候选进行中不重建仓库网格：会把正在拖的卡片销毁，导致后续松手找不到落点。
        revision_ = Inventory:GetRevision()
        Page.RefreshWarehouse()
    end
    UpdateWarehouseScroll(dt)
end

function Page.HandleKey(key)
    if not Page.IsVisible() then return false end
    if LedgerView.IsOpen() then
        if key == KEY_ESCAPE then LedgerView.Close() end
        return true
    end
    if UI.GetTopOverlay() then return true end
    if key == KEY_ESCAPE then Page.Back() end
    return true
end

-- ============================================================================
-- 构建
-- ============================================================================

---@param onBack function
---@return Panel
function Page.Build(onBack)
    onBack_ = onBack
    placements_ = {}
    nextPlacementUid_ = 1
    Service.Load()

    poolGrid_ = UI.Panel {
        id = "wishPoolGrid", flexShrink = 0, alignSelf = "center",
        width = poolColumns_ * cellSize_, height = poolRows_ * cellSize_,
        onClick = function(_, event)
            if event and not event:IsPrimaryAction() then return end
            if selectedId_ ~= "" then Page.Offer(selectedId_) end
        end,
    }

    mynaPanel_ = UI.Panel { id = "wishPoolMyna", width = "100%", height = 124,
        pointerEvents = "none", children = {
        UI.Panel { width = "100%", height = "100%", backgroundImage = Config.Images.myna,
            backgroundFit = "contain", pointerEvents = "none" },
    } }
    mynaLine_ = Text("wishPoolMynaLine", "", 10, C.green, { width = "100%", textAlign = "center",
        maxLines = 1, pointerEvents = "none" })
    poolInfo_ = Text("wishPoolInfo", "", 9, C.green, { width = "100%", textAlign = "center",
        maxLines = 1, pointerEvents = "none" })
    feedback_ = Text("wishPoolFeedback", "", 10, C.muted, { width = "100%", textAlign = "center",
        maxLines = 2, whiteSpace = "normal", height = 26, pointerEvents = "none" })

    poolPanel_ = UI.Panel {
        id = "wishPoolPanel", flexGrow = 1, flexBasis = 0, minWidth = 0, height = "100%",
        borderWidth = 1, borderColor = C.line, overflow = "hidden", backgroundColor = C.panel,
        backgroundImage = Config.Images.altar, backgroundFit = "cover",
        children = {
            UI.Panel { position = "absolute", left = 0, right = 0, top = 0, bottom = 0,
                pointerEvents = "none", backgroundGradient = { direction = "to-bottom",
                    from = { 6, 14, 14, 150 }, to = { 6, 12, 12, 240 } } },
            UI.Panel { position = "absolute", left = 0, right = 0, top = 0, bottom = 0,
                paddingHorizontal = 12, paddingTop = 10, paddingBottom = 10,
                alignItems = "center", pointerEvents = "box-none", children = {
                    Text(nil, "八哥许愿池", 13, C.green, { letterSpacing = 3, fontWeight = "bold" }),
                    mynaPanel_,
                    mynaLine_,
                    UI.Spacer(),
                    poolGrid_,
                    poolInfo_,
                    feedback_,
                    -- 本局总盈亏常驻在池子下方：每次投放、每次揭晓都会即时刷新。
                    LedgerView.BuildBar(),
                } },
        },
    }

    warehouseGrid_ = UI.Panel { id = "wishWarehouseGrid", width = "100%", height = 400 }
    warehouseInfo_ = Text("wishWarehouseInfo", "", 9, C.dim, { maxLines = 1 })
    -- 12 列在小屏上会超出左面板，横向与纵向都要能滚动，与交易行同一套交互。
    warehouseScroll_ = UI.ScrollView {
        id = "wishWarehouseScroll", width = "100%", flexGrow = 1, flexBasis = 0, minHeight = 0,
        scrollY = true, scrollX = true, bounces = false, showScrollbar = true, paddingRight = 6,
        children = { warehouseGrid_ },
    }
    warehousePanel_ = UI.Panel {
        id = "wishWarehouse", width = "38%", height = "100%", paddingHorizontal = 12, paddingVertical = 10, gap = 8,
        backgroundColor = C.panel, borderWidth = 1, borderColor = C.line,
        children = {
            UI.Panel { width = "100%", height = 26, flexDirection = "row", alignItems = "center", gap = 8,
                children = {
                    Text(nil, "仓库物资", 12, C.white, { fontWeight = "bold", letterSpacing = 1 }),
                    UI.Spacer(), warehouseInfo_,
                } },
            warehouseScroll_,
            Text(nil, "拖物资到许愿池投入 · 把许愿池里的奖品拖回这里收取", 9, C.dim,
                { width = "100%", maxLines = 2, whiteSpace = "normal" }),
        },
    }

    balanceLabel_ = Text("wishPoolBalance", "", 15, C.white, { fontWeight = "bold" })
    dragGhost_ = UI.Panel { id = "wishPoolGhost", position = "absolute", left = 0, top = 0,
        width = 72, height = 72, zIndex = 220, pointerEvents = "none", visible = false,
        borderWidth = 1, borderColor = C.green, backgroundColor = { 30, 48, 46, 200 } }
    root_ = UI.Panel {
        id = "wishPoolScreen", position = "absolute", left = 0, top = 0, right = 0, bottom = 0,
        visible = false, zIndex = 95, pointerEvents = "auto", backgroundColor = C.bg,
        children = {
            -- SafeAreaView 只会累加 paddingLeft/Top/Right/Bottom，padding 简写会被它先写成 0，
            -- 桌面等安全区为 0 的平台会让整页失去留白。这里必须逐边写，安全区在基础上叠加。
            UI.SafeAreaView { id = "wishPoolSafeArea", width = "100%", height = "100%",
                paddingLeft = 18, paddingRight = 18, paddingTop = 16, paddingBottom = 16, gap = 12, children = {
                    UI.Panel { id = "wishPoolHeader", width = "100%", height = 52, flexShrink = 0,
                        flexDirection = "row", alignItems = "center", gap = 12, children = {
                            Button("wishPoolBack", "‹ 返回", function() Page.Back() end, { width = 76, height = 36 }),
                            UI.Panel { width = 3, height = 30, backgroundColor = C.green },
                            UI.Panel { gap = 2, children = {
                                Text(nil, "八哥许愿池", 20, C.white, { fontWeight = "bold", letterSpacing = 3 }),
                                Text(nil, "MYNA WISHING WELL / 一掷定输赢", 8, C.dim, { letterSpacing = 2 }),
                            } },
                            UI.Spacer(),
                            UI.Panel { gap = 2, alignItems = "flex-end", children = {
                                balanceLabel_, Text(nil, "信用点 · 可用余额", 9, C.muted) } },
                        } },
                    UI.Panel { id = "wishPoolBody", width = "100%", flexGrow = 1, flexBasis = 0, minHeight = 0,
                        flexDirection = "row", gap = 14, children = { warehousePanel_, poolPanel_ } },
                } },
            dragGhost_,
            -- 盈亏明细抽屉：整页浮在最上层，点「明细」才显示。
            LedgerView.BuildDrawer(),
        },
    }

    drag_ = UI.DragDropContext {
        pointerEvents = "none",
        canDrop = function(_, _, target)
            if target == poolGrid_ then return true end
            if target == warehouseGrid_ then return true end
            return false
        end,
        onDragEnd = function() end,
    }
    if drag_.dragIcon_ then drag_.dragIcon_.Render = function() end end
    root_:AddChild(drag_)
    -- 触摸候选（press_）阶段不建 pointer_，滚动照常可用；只有升级成真正拖拽后才拦截滚动。
    CarryInteraction.GuardScroll(warehouseScroll_, function() return pointer_ ~= nil end)

    Page.UpdateLayout(true)
    -- 抽屉是最后才挂到根节点上的，UpdateLayout 此时已跑过；这里按当前窗口补算一次宽度。
    LedgerView.UpdateLayout(UI.GetViewportSize())
    UI.Input.On("PointerMove", PointerMove, 100)
    UI.Input.On("PointerUp", PointerUp, 100)
    UI.Input.On("PointerCancel", function(event)
        if pointer_ and pointer_.pointerId == event.pointerId then ResetPointer() end
        if press_ and press_.pointerId == event.pointerId then press_ = nil end
    end, 100)

    print("[许愿池] 界面已创建：仓库物资拖入许愿池兑换，奖品需手动拖回仓库领取")
    return root_
end

return Page
