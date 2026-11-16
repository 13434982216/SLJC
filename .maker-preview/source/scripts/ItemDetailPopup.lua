-- 物品详情浮层：短按只负责选中，长按约 0.5 秒才显示完整信息，避免误触弹窗。
-- 搜刮、整备、交易行共用同一份展示，位置随物品卡片自动避开屏幕边缘。
local UI = require("urhox-libs/UI")
local Inventory = require("TradeInventory")
local Money = require("DeploymentConfig")

local ItemDetailPopup = {}

local C = {
    panel = { 14, 25, 29, 246 }, border = { 62, 88, 88, 255 },
    white = { 233, 241, 238, 255 }, muted = { 142, 163, 161, 255 },
    dim = { 92, 117, 115, 255 }, green = { 72, 225, 172, 255 },
    gold = { 255, 216, 84, 255 },
}
local WIDTH = 248
local CATEGORY_NAMES = { material = "物资", rig = "胸挂", backpack = "背包", safe = "安全箱" }

---@type Panel?
local root_ = nil
---@type Panel?
local content_ = nil
---@type string
local shownId_ = ""
local linger_ = 0

local function Text(id, text, size, color, props)
    local p = props or {}
    p.id, p.text, p.fontSize = id, text, size
    p.fontColor = color or C.white
    return UI.Label(p)
end

local function DestroyChildren(widget)
    local copy = {}
    for i, child in ipairs(widget:GetChildren()) do copy[i] = child end
    for _, child in ipairs(copy) do child:Destroy() end
end

local function Footprint(item)
    if item.category == "material" then return Inventory:GetMaterialFootprint(item.id) end
    return item.gridWidth or 1, item.gridHeight or 1
end

local function EnsureBuilt()
    if root_ then return end
    content_ = UI.Panel { id = "itemDetailContent", width = "100%", gap = 8 }
    root_ = UI.Panel { id = "itemDetailPopup", position = "absolute", left = 0, top = 0, width = WIDTH,
        padding = 12, gap = 8, zIndex = 420, visible = false, pointerEvents = "none",
        backgroundColor = C.panel, borderWidth = 1, borderColor = C.green, borderTopWidth = 3,
        boxShadow = { { x = 0, y = 8, blur = 22, spread = 0, color = { 0, 0, 0, 150 } } },
        children = { content_ } }
    UI.GetRoot():AddChild(root_)
end

local function BuildContent(item)
    DestroyChildren(content_)
    content_:AddChild(UI.Panel { width = "100%", height = 18, flexDirection = "row", alignItems = "center", children = {
        Text("itemDetailCode", item.code or "", 8, C.dim), UI.Spacer(),
        Text("itemDetailRarity", item.rarity or "", 8, item.color or C.muted, { textAlign = "right" }),
    } })
    if item.image then
        content_:AddChild(UI.Panel { width = "100%", height = 96, pointerEvents = "none",
            children = { UI.Panel { width = "100%", height = "100%", backgroundImage = item.image,
                backgroundFit = "contain", backgroundColor = false, boxShadow = false, pointerEvents = "none" } } })
    else
        content_:AddChild(UI.Panel { width = "100%", height = 72, justifyContent = "center", alignItems = "center",
            backgroundColor = { 21, 34, 38, 255 }, borderWidth = 1, borderColor = C.border, children = {
                Text("itemDetailGlyph", string.sub(item.name or "?", 1, 1), 26, item.color or C.white),
            } })
    end
    content_:AddChild(Text("itemDetailName", item.name or "", 15, C.white,
        { fontWeight = "bold", width = "100%", whiteSpace = "normal", maxLines = 2 }))
    local slotText = item.slots and item.slots > 0 and ("   /   容量 " .. item.slots .. " 格") or ""
    content_:AddChild(Text("itemDetailCategory", (CATEGORY_NAMES[item.category] or "物品") .. slotText, 9, C.muted,
        { width = "100%", whiteSpace = "normal" }))
    if item.description and item.description ~= "" then
        content_:AddChild(Text("itemDetailDesc", item.description, 9, C.muted,
            { width = "100%", whiteSpace = "normal", maxLines = 5 }))
    end
    local columns, rows = Footprint(item)
    content_:AddChild(Text("itemDetailSize", "占格 " .. columns .. " × " .. rows .. "   /   重量 " .. tostring(item.weight or "待核实"),
        9, C.white, { width = "100%", whiteSpace = "normal" }))
    local owned = Inventory:GetCount(item.id)
    local warehouse = Inventory:GetWarehouseCount(item.id)
    content_:AddChild(UI.Panel { width = "100%", height = 18, flexDirection = "row", alignItems = "center", children = {
        Text("itemDetailPrice", "单价 " .. Money.FormatMoney(item.price or 0), 9, C.gold),
        UI.Spacer(),
        Text("itemDetailOwned", "持有 " .. owned .. "   /   仓库 " .. warehouse, 9, C.muted),
    } })
end

-- 卡片右侧优先；贴边时翻到左侧，垂直方向始终收在安全区内。
local function Place(rect)
    local vw, vh = UI.GetViewportSize()
    local layout = root_:GetAbsoluteLayout()
    local h = layout and layout.h or 0
    if h <= 0 then h = 300 end
    local x = rect.x + rect.w + 12
    if x + WIDTH > vw - 10 then x = rect.x - WIDTH - 12 end
    if x < 10 then x = math.max(10, math.min(vw - WIDTH - 10, (vw - WIDTH) / 2)) end
    local y = rect.y + rect.h / 2 - h / 2
    if y + h > vh - 10 then y = vh - h - 10 end
    if y < 10 then y = 10 end
    root_:SetStyle({ left = x, top = y })
end

--- 展示某个物品的详情浮层；rect 为触发卡片在屏幕上的逻辑坐标。
---@param item table?
---@param rect table?
function ItemDetailPopup.Show(item, rect)
    if not item then return end
    EnsureBuilt()
    BuildContent(item)
    shownId_ = item.id or ""
    linger_ = 9
    root_:Show()
    UI.Layout()
    Place(rect or { x = 0, y = 0, w = 0, h = 0 })
    UI.Layout()
end

--- 长按松手后短暂保留，避免玩家来不及看。
function ItemDetailPopup.Release()
    if shownId_ ~= "" then linger_ = 1.8 end
end

function ItemDetailPopup.Hide()
    linger_, shownId_ = 0, ""
    if root_ then root_:Hide() end
end

function ItemDetailPopup.IsVisible()
    return root_ ~= nil and root_:IsVisible()
end

--- 长按是否刚接管过卡片：各界面用它跳过随后的 click，避免又刷新一次选中详情。
function ItemDetailPopup.Consumed(id)
    return shownId_ ~= "" and (id == nil or shownId_ == id)
end

function ItemDetailPopup.Update(dt)
    if linger_ <= 0 or not root_ or not root_:IsVisible() then return end
    linger_ = math.max(0, linger_ - math.max(0, dt or 0))
    if linger_ == 0 then ItemDetailPopup.Hide() end
end

return ItemDetailPopup
