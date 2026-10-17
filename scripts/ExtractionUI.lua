-- 撤离结算：统计本局账本，不再次发奖；保留行动地图的简洁界面。
local UI = require("urhox-libs/UI")
local Money = require("DeploymentConfig")
local Inventory = require("TradeInventory")
local TradeUI = require("TradeUI")
local Results = {}
local C = { green = { 47, 239, 160, 255 }, white = { 224, 237, 235, 255 },
    muted = { 119, 146, 146, 255 }, border = { 54, 81, 83, 255 }, gold = { 239, 197, 107, 255 } }
---@type Panel?
local root_ = nil
---@type Panel?
local card_ = nil
---@type Panel?
local content_ = nil
local onBack_ = function() end

local function Text(id, text, size, color, props)
    local options = props or {}
    options.id, options.text, options.fontSize, options.fontColor = id, text, size, color
    return UI.Label(options)
end

local function Stat(id, title, value, color)
    return UI.Panel { flexGrow = 1, flexBasis = 0, minWidth = 0, padding = 12, gap = 7,
        backgroundColor = { 18, 37, 40, 255 }, borderWidth = 1, borderColor = C.border, children = {
            Text(nil, title, 10, C.muted), Text(id, value, 21, color, { fontWeight = "bold", width = "100%" }),
        } }
end

function Results.Build(onBack)
    onBack_ = onBack
    content_ = UI.Panel { width = "100%", gap = 12 }
    local scroll = UI.ScrollView { id = "extractionScroll", width = "100%", flexGrow = 1, flexBasis = 0,
        scrollY = true, bounces = false, paddingRight = 12, children = { content_ } }
    card_ = UI.Panel { id = "extractionCard", width = "90%", maxWidth = 730, height = 510,
        padding = 22, gap = 16, borderWidth = 1, borderColor = C.border, borderTopWidth = 4,
        borderTopColor = C.green, backgroundColor = { 10, 25, 29, 252 }, children = {
            UI.Panel { width = "100%", gap = 6, children = {
                Text(nil, "EXTRACTION / 行动结算", 10, C.muted),
                Text("extractionTitle", "撤离成功", 30, C.green, { fontWeight = "bold" }),
            } }, scroll,
            UI.Button { id = "extractionBack", text = "返回部署  →", width = "100%", height = 44,
                borderRadius = 0, fontSize = 13, backgroundColor = C.green,
                textColor = { 8, 25, 22, 255 }, hoverBackgroundColor = { 85, 255, 189, 255 }, boxShadow = false,
                onClick = function(_, event)
                    if event and not event:IsPrimaryAction() then return end
                    Results.Back()
                end },
        } }
    root_ = UI.Panel { id = "extractionScreen", position = "absolute", top = 0, left = 0, right = 0, bottom = 0,
        backgroundColor = { 0, 9, 12, 242 }, zIndex = 150, visible = false, pointerEvents = "auto",
        children = { UI.SafeAreaView { width = "100%", height = "100%", alignItems = "center",
            justifyContent = "center", children = { card_ } } } }
    return root_
end

---@param report ActionReport
function Results.Show(report)
    if not root_ or not card_ or not content_ then return end
    local old = {}
    for i, child in ipairs(content_:GetChildren()) do old[i] = child end
    for _, child in ipairs(old) do child:Destroy() end
    local seconds = math.floor(report.elapsed)
    content_:AddChild(Text("extractionMeta", report.map .. " / " .. report.mode .. "   ·   第 " .. report.round
        .. " 局   ·   " .. string.format("%02d:%02d", math.floor(seconds / 60), seconds % 60), 11, C.muted,
        { width = "100%", whiteSpace = "normal" }))
    content_:AddChild(UI.Panel { width = "100%", padding = 16, gap = 5, borderWidth = 1,
        borderColor = { 47, 239, 160, 100 }, backgroundColor = { 15, 47, 38, 255 }, children = {
            Text(nil, "本局总收益（现金 + 物资参考价值）", 11, C.muted),
            Text("extractionTotal", Money.FormatMoney(report.total), 38, C.green, { fontWeight = "bold" }),
        } })
    content_:AddChild(UI.Panel { width = "100%", flexDirection = "row", gap = 10, children = {
        Stat("extractionCash", "本局现金", Money.FormatMoney(report.cash), C.white),
        Stat("extractionMaterialValue", "物资参考价值", Money.FormatMoney(report.materialValue), C.gold),
    } })
    content_:AddChild(Text("extractionOpened", "本局收取保险箱  " .. report.opened .. " 个", 11, C.white))
    if #report.items == 0 then
        content_:AddChild(Text("extractionEmpty", "本局未收取物资，已安全撤离。", 12, C.muted,
            { width = "100%", whiteSpace = "normal" }))
    else
        for _, item in ipairs(report.items) do
            local definition = Inventory:GetItem(item.id)
            content_:AddChild(UI.Panel { width = "100%", flexDirection = "row", height = 32,
                alignItems = "center", paddingHorizontal = 8,
                backgroundGradient = definition and TradeUI.ItemBackground(definition) or nil, children = {
                    Text("extractionItem_" .. item.id, item.name .. "  ×" .. item.count, 11, C.white), UI.Spacer(),
                    Text(nil, Money.FormatMoney(item.value), 11, C.gold),
                } })
        end
    end
    content_:AddChild(Text("extractionNote", "本局已结束。物资已在搜刮时放入随身容器；此页不重复发奖，参考价值不等于已出售现金。",
        10, C.muted, { width = "100%", whiteSpace = "normal" }))
    root_:Show()
    Results.UpdateLayout()
    local scroll = root_:FindById("extractionScroll") --[[@as ScrollView?]]
    if scroll then scroll:ScrollToTop() end
    card_:Animate({ keyframes = { [0] = { opacity = 0, translateY = 18 },
        [1] = { opacity = 1, translateY = 0 } }, duration = 0.28, fillMode = "forwards" })
end

function Results.UpdateLayout()
    if not card_ or not Results.IsVisible() then return end
    local _, height = UI.GetViewportSize()
    local insets = UI.GetSafeAreaInsets()
    card_:SetStyle({ height = math.min(670, math.max(220, height - insets.top - insets.bottom - 24)),
        padding = height < 590 and 14 or 22, gap = height < 590 and 10 or 16 })
end

function Results.IsVisible()
    return root_ ~= nil and root_:IsVisible()
end

function Results.Back()
    if not Results.IsVisible() then return end
    root_:Hide()
    if card_ then card_:StopAnimation() end
    onBack_()
end

function Results.HandleKey(key)
    if not Results.IsVisible() then return false end
    if key == KEY_ESCAPE or key == KEY_RETURN then Results.Back() end
    return true
end

return Results
