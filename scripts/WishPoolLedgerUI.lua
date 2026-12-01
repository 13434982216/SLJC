-- 八哥许愿池盈亏表界面：许愿池面板上常驻一条「本局总盈亏」，
-- 点「明细」打开抽屉，逐条列出每次投放的单次盈亏，并附历史各局汇总。
-- 数据全部来自 WishPoolLedger，界面不自己做加减，避免与账本口径不一致。
local UI = require("urhox-libs/UI")
local Inventory = require("TradeInventory")
local Money = require("DeploymentConfig")
local Ledger = require("WishPoolLedger")

local View = {}

local TZ_OFFSET = 8 * 3600

local C = {
    panel = { 10, 17, 22, 250 },
    line = { 48, 68, 66, 255 },
    tile = { 16, 26, 29, 220 },
    white = { 232, 242, 238, 255 },
    muted = { 136, 158, 156, 255 },
    dim = { 88, 110, 108, 255 },
    green = { 72, 225, 172, 255 },
    amber = { 240, 196, 108, 255 },
    red = { 240, 120, 112, 255 },
}

local OUTCOME_TEXT = {
    higher = "升值",
    lower = "贬值",
    steal = "被叼走",
    rolling = "结算中…",
}

local OUTCOME_COLOR = {
    higher = C.green,
    lower = C.red,
    steal = C.amber,
    rolling = C.amber,
}

---@type Panel?
local barAccent_ = nil
---@type Label?
local barNet_ = nil
---@type Label?
local barFlow_ = nil
---@type Label?
local barPlays_ = nil

---@type Panel?
local overlay_ = nil
---@type Panel?
local drawer_ = nil
---@type Label?
local drawerTitle_ = nil
---@type ScrollView?
local listScroll_ = nil
---@type Panel?
local listContent_ = nil
---@type Label?
local tileNet_ = nil
---@type Label?
local tileInvested_ = nil
---@type Label?
local tileReturned_ = nil
---@type Label?
local tilePlays_ = nil
local listDirty_ = true

local function Signed(value)
    local n = math.floor(tonumber(value) or 0)
    if n > 0 then return "+" .. Money.FormatMoney(n) end
    if n < 0 then return "-" .. Money.FormatMoney(-n) end
    return "0"
end

--- 带正负号的金额文本，供外部（如许愿池反馈行）复用同一套写法。
---@param value number
---@return string
function View.SignedText(value)
    return Signed(value)
end

local function NetColor(value)
    if value > 0 then return C.green end
    if value < 0 then return C.red end
    return C.muted
end

local function Text(id, text, size, color, props)
    local p = props or {}
    p.id, p.text, p.fontSize, p.fontColor = id, text, size, color or C.white
    return UI.Label(p)
end

local function Clear(panel)
    local children = {}
    for index, child in ipairs(panel:GetChildren()) do children[index] = child end
    for _, child in ipairs(children) do child:Destroy() end
end

local function ClockText(timestamp)
    local value = math.floor(tonumber(timestamp) or 0)
    if value <= 0 then return "--:--" end
    return os.date("!%m-%d %H:%M", value + TZ_OFFSET)
end

local function ItemName(id)
    local item = id and Inventory:GetItem(id) or nil
    return item and item.name or "未知物资"
end

-- ============================================================================
-- 常驻总盈亏条
-- ============================================================================

--- 许愿池面板里的总盈亏条：任何时刻都能看到本局投入、回收与净盈亏。
---@return Panel
function View.BuildBar()
    barNet_ = Text("wishPoolLedgerNet", "0", 16, C.muted, { fontWeight = "bold" })
    barFlow_ = Text("wishPoolLedgerFlow", "", 9, C.muted, { maxLines = 1 })
    barPlays_ = Text("wishPoolLedgerPlays", "", 9, C.dim, { maxLines = 1 })
    barAccent_ = UI.Panel { width = 3, height = 26, backgroundColor = C.green }
    local bar = UI.Panel {
        id = "wishPoolLedgerBar", width = "100%", height = 46, flexShrink = 0,
        paddingHorizontal = 9, flexDirection = "row", alignItems = "center", gap = 8,
        borderWidth = 1, borderColor = C.line, backgroundColor = C.tile,
        children = {
            barAccent_,
            UI.Panel { gap = 1, flexShrink = 1, minWidth = 0, children = {
                Text(nil, "本局总盈亏", 8, C.dim),
                barNet_,
            } },
            UI.Spacer(),
            UI.Panel { gap = 1, alignItems = "flex-end", flexShrink = 1, minWidth = 0, children = {
                barFlow_, barPlays_,
            } },
            UI.Button {
                id = "wishPoolLedgerOpen", text = "明细", fontSize = 10, fontWeight = "bold",
                width = 54, height = 28, borderRadius = 0, borderWidth = 1,
                borderColor = C.line, backgroundColor = { 20, 32, 34, 255 },
                hoverBackgroundColor = { 34, 52, 52, 255 }, pressedBackgroundColor = { 13, 24, 26, 255 },
                textColor = C.white, boxShadow = false,
                onClick = function() View.Open() end,
            },
        },
    }
    View.Refresh()
    return bar
end

-- ============================================================================
-- 明细抽屉
-- ============================================================================

---@param label string
---@param valueColor number[]
---@return Panel tile
---@return Label valueLabel
local function Tile(label, valueColor)
    local value = Text(nil, "0", 13, valueColor, { fontWeight = "bold", maxLines = 1 })
    local panel = UI.Panel {
        flexGrow = 1, flexBasis = 0, minWidth = 0, paddingHorizontal = 7, paddingVertical = 5,
        gap = 1, borderWidth = 1, borderColor = C.line, backgroundColor = C.tile,
        children = { Text(nil, label, 8, C.dim), value },
    }
    return panel, value
end

--- 单次投放一行：物资 → 奖品，右侧单次盈亏。
---@param entry WishLedgerEntry
---@return Panel
local function EntryRow(entry)
    local settled = entry.settled
    -- 未揭晓时用中性色，避免从颜色提前看出结局。
    local color = settled and (OUTCOME_COLOR[entry.outcome] or C.muted) or C.muted
    local delta = settled and (entry.rewardPrice - entry.sourcePrice) or 0
    local rewardText
    if not settled then
        rewardText = "等待八哥估价"
    elseif entry.outcome == "steal" then
        rewardText = "被八哥叼走"
    else
        rewardText = ItemName(entry.rewardId)
    end
    local flow = string.format("投入 %s · 回收 %s", Money.FormatMoney(entry.sourcePrice),
        settled and Money.FormatMoney(entry.rewardPrice) or "待定")
    return UI.Panel {
        id = "wishLedgerRow" .. entry.seq, width = "100%", height = 40, flexShrink = 0,
        flexDirection = "row", alignItems = "center", gap = 7,
        paddingHorizontal = 7, borderWidth = 1, borderColor = { 39, 55, 58, 255 },
        backgroundColor = { 14, 23, 26, 220 },
        children = {
            UI.Panel { width = 3, height = 28, backgroundColor = color },
            UI.Panel { flexGrow = 1, flexBasis = 0, minWidth = 0, gap = 1, children = {
                UI.Panel { flexDirection = "row", gap = 4, minWidth = 0, children = {
                    Text(nil, ItemName(entry.sourceId), 9, C.white, { maxLines = 1, flexShrink = 1, minWidth = 0 }),
                    Text(nil, "→", 8, C.dim, { flexShrink = 0 }),
                    Text(nil, rewardText, 9, color, { maxLines = 1, flexShrink = 1, minWidth = 0 }),
                } },
                Text(nil, flow, 8, C.dim, { maxLines = 1 }),
            } },
            Text(nil, settled and Signed(delta) or "…", 11, settled and NetColor(delta) or C.amber,
                { width = 74, textAlign = "right", fontWeight = "bold", maxLines = 1 }),
        },
    }
end

--- 历史某一局：局号、时间、次数与净盈亏。
---@param round WishLedgerRound
---@return Panel
local function HistoryRow(round)
    return UI.Panel {
        id = "wishLedgerHistory" .. round.id, width = "100%", height = 30, flexShrink = 0,
        flexDirection = "row", alignItems = "center", gap = 7, paddingHorizontal = 7,
        borderWidth = 1, borderColor = { 34, 48, 51, 255 }, backgroundColor = { 12, 20, 23, 200 },
        children = {
            Text(nil, "第 " .. round.id .. " 局", 9, C.white, { width = 46, maxLines = 1 }),
            Text(nil, ClockText(round.startedAt), 8, C.dim, { width = 74, maxLines = 1 }),
            Text(nil, string.format("%d 次 · 叼走 %d", round.plays, round.steals), 8, C.muted,
                { flexGrow = 1, flexBasis = 0, minWidth = 0, maxLines = 1 }),
            Text(nil, Signed(round.net), 10, NetColor(round.net),
                { width = 74, textAlign = "right", fontWeight = "bold", maxLines = 1 }),
        },
    }
end

--- 重建明细列表：本局条目最新在上，其后附历史各局。
local function RebuildList()
    if not listContent_ then return end
    Clear(listContent_)
    local summary = Ledger.Summary()
    if drawerTitle_ then
        drawerTitle_:SetText(string.format("盈亏表 · 第 %d 局", summary.id))
    end
    if tileNet_ then
        tileNet_:SetText(Signed(summary.net))
        tileNet_:SetFontColor(NetColor(summary.net))
    end
    if tileInvested_ then tileInvested_:SetText(Money.FormatMoney(summary.invested)) end
    if tileReturned_ then tileReturned_:SetText(Money.FormatMoney(summary.returned)) end
    if tilePlays_ then
        tilePlays_:SetText(string.format("%d / %d", summary.plays, summary.steals))
    end

    local entries = Ledger.Entries()
    if #entries == 0 then
        listContent_:AddChild(UI.Panel {
            width = "100%", height = 44, alignItems = "center", justifyContent = "center",
            children = { Text(nil, "本局还没有投放记录", 9, C.dim) },
        })
    else
        for index = #entries, 1, -1 do
            listContent_:AddChild(EntryRow(entries[index]))
        end
    end

    local history = Ledger.History()
    if #history > 0 then
        listContent_:AddChild(UI.Panel {
            width = "100%", height = 26, flexShrink = 0, marginTop = 6,
            flexDirection = "row", alignItems = "center", gap = 6,
            children = {
                Text(nil, "历史各局", 9, C.muted, { fontWeight = "bold" }),
                UI.Panel { flexGrow = 1, flexBasis = 0, height = 1, backgroundColor = C.line },
            },
        })
        for _, round in ipairs(history) do
            listContent_:AddChild(HistoryRow(round))
        end
    end
    listDirty_ = false
    if listScroll_ then
        UI.Layout()
        listScroll_:UpdateContentSize()
    end
end

---@param show boolean
local function SetDrawerVisible(show)
    if not overlay_ then return end
    if show then
        if listDirty_ then RebuildList() end
        overlay_:Show()
        if drawer_ then
            drawer_:Animate({ keyframes = {
                [0] = { opacity = 0, translateX = 24 }, [1] = { opacity = 1, translateX = 0 },
            }, duration = 0.16, fillMode = "forwards" })
        end
    else
        overlay_:Hide()
    end
end

---@return boolean
function View.IsOpen()
    return overlay_ ~= nil and overlay_:IsVisible()
end

function View.Open()
    listDirty_ = true
    SetDrawerVisible(true)
end

function View.Close()
    SetDrawerVisible(false)
end

function View.Toggle()
    if View.IsOpen() then View.Close() else View.Open() end
end

---@return Panel
function View.BuildDrawer()
    drawerTitle_ = Text("wishPoolLedgerTitle", "盈亏表", 15, C.white, { fontWeight = "bold", letterSpacing = 2 })
    tileNet_ = nil
    local netTile, netValue = Tile("本局总盈亏", C.muted)
    tileNet_ = netValue
    local investedTile, investedValue = Tile("累计投入", C.white)
    tileInvested_ = investedValue
    local returnedTile, returnedValue = Tile("累计回收", C.white)
    tileReturned_ = returnedValue
    local playsTile, playsValue = Tile("已结算 / 叼走", C.white)
    tilePlays_ = playsValue

    listContent_ = UI.Panel { id = "wishLedgerList", width = "100%", gap = 4, flexShrink = 0, paddingRight = 6 }
    listScroll_ = UI.ScrollView {
        id = "wishLedgerScroll", width = "100%", flexGrow = 1, flexBasis = 0, minHeight = 0,
        scrollY = true, scrollX = false, bounces = false, showScrollbar = true,
        children = { listContent_ },
    }

    drawer_ = UI.Panel {
        id = "wishPoolLedgerDrawer", position = "absolute", right = 0, top = 0, bottom = 0, width = 460,
        padding = 14, gap = 10, borderWidth = 1, borderColor = C.line, backgroundColor = C.panel,
        -- 空 onClick 拦住冒泡：否则点抽屉任意位置都会冒到遮罩上把抽屉关掉。
        onClick = function() end,
        children = {
            UI.Panel { width = "100%", height = 34, flexShrink = 0, flexDirection = "row",
                alignItems = "center", gap = 8, children = {
                drawerTitle_,
                UI.Spacer(),
                UI.Button {
                    id = "wishPoolLedgerClose", text = "关闭", fontSize = 10, fontWeight = "bold",
                    width = 58, height = 28, borderRadius = 0, borderWidth = 1,
                    borderColor = C.line, backgroundColor = { 20, 32, 34, 255 },
                    hoverBackgroundColor = { 34, 52, 52, 255 },
                    pressedBackgroundColor = { 13, 24, 26, 255 },
                    textColor = C.white, boxShadow = false,
                    onClick = function() View.Close() end,
                },
            } },
            UI.Panel { width = "100%", height = 52, flexShrink = 0, flexDirection = "row", gap = 6,
                children = { netTile, investedTile, returnedTile, playsTile } },
            UI.Panel { width = "100%", height = 18, flexShrink = 0, flexDirection = "row",
                alignItems = "center", gap = 6, paddingHorizontal = 7, children = {
                Text(nil, "投放物资 / 结果", 8, C.dim, { flexGrow = 1, flexBasis = 0, minWidth = 0 }),
                Text(nil, "单次盈亏", 8, C.dim, { width = 74, textAlign = "right" }),
            } },
            listScroll_,
            Text(nil, "单次盈亏 = 奖品目录价 − 投入目录价；被叼走按回收 0 计。每次进入许愿池记一局。",
                8, C.dim, { width = "100%", maxLines = 2, whiteSpace = "normal", flexShrink = 0 }),
        },
    }

    overlay_ = UI.Panel {
        id = "wishPoolLedgerOverlay", position = "absolute", left = 0, top = 0, right = 0, bottom = 0,
        zIndex = 300, visible = false, pointerEvents = "auto", backgroundColor = { 0, 0, 0, 150 },
        onClick = function() View.Close() end,
        children = { drawer_ },
    }
    return overlay_
end

-- ============================================================================
-- 刷新
-- ============================================================================

--- 本局数据变化后调用：总盈亏条立即更新，抽屉开着时同步刷新明细。
function View.Refresh()
    Ledger.Load()
    local summary = Ledger.Summary()
    if barNet_ then
        barNet_:SetText(Signed(summary.net))
        barNet_:SetFontColor(NetColor(summary.net))
    end
    if barFlow_ then
        barFlow_:SetText(string.format("投入 %s · 回收 %s",
            Money.FormatMoney(summary.invested), Money.FormatMoney(summary.returned)))
    end
    if barPlays_ then
        barPlays_:SetText(string.format("已结算 %d 次 · 叼走 %d", summary.plays, summary.steals))
    end
    if barAccent_ then barAccent_:SetStyle({ backgroundColor = NetColor(summary.net) }) end
    listDirty_ = true
    if View.IsOpen() then RebuildList() end
end

--- 总盈亏数字弹一下，让玩家注意到本次结算已经记账。
function View.Pulse()
    if barNet_ then
        barNet_:Animate({ keyframes = {
            [0] = { scale = 1 }, [0.4] = { scale = 1.14 }, [1] = { scale = 1 },
        }, duration = 0.28, fillMode = "forwards" })
    end
end

--- 窗口尺寸变化时调整抽屉宽度，窄屏也能留出可读的列表宽度。
---@param width number
function View.UpdateLayout(width)
    if not drawer_ then return end
    -- 抽屉只做侧边栏：占屏 1/3 左右即可，太宽会整块盖住许愿池，看不到投放与揭晓。
    local drawerWidth = math.floor(math.max(300, math.min(420, width * 0.30)))
    drawer_:SetStyle({ width = drawerWidth })
end

--- 离开页面时收起抽屉并清掉可见性，下次进入是新的局。
function View.Reset()
    SetDrawerVisible(false)
    listDirty_ = true
end

return View