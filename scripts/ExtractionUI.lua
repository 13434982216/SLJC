-- 撤离结算：统计本局账本，不再次发奖；保留行动地图的简洁界面。
local UI = require("urhox-libs/UI")
local Money = require("DeploymentConfig")
local Inventory = require("TradeInventory")
local TradeUI = require("TradeUI")
local ItemTip = require("ItemTip") --[[@as ItemTipModule]]
local Results = {}
local C = { green = { 47, 239, 160, 255 }, white = { 224, 237, 235, 255 },
    muted = { 119, 146, 146, 255 }, border = { 54, 81, 83, 255 }, gold = { 239, 197, 107, 255 },
    red = { 255, 104, 100, 255 } }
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

-- 结算行：单击查看物资详情，和其他界面的物资卡片保持一致。
local function ItemRow(definition, id, label, value, color)
    local row = UI.Panel { id = id, width = "100%", flexDirection = "row", height = 32,
        alignItems = "center", paddingHorizontal = 8,
        backgroundGradient = definition and TradeUI.ItemBackground(definition) or nil, children = {
            Text(nil, label, 11, C.white), UI.Spacer(), Text(nil, value, 11, color),
        } }
    if definition then ItemTip.Attach(row, definition) end
    return row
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
    local failed = report.failed == true
    local dropped = report.dropped == true
    local endedWithLoss = failed or dropped
    local seconds = math.floor(report.elapsed)
    content_:AddChild(Text("extractionMeta", report.map .. " / " .. report.mode .. "   ·   第 " .. report.round
        .. " 局   ·   " .. string.format("%02d:%02d", math.floor(seconds / 60), seconds % 60), 11, C.muted,
        { width = "100%", whiteSpace = "normal" }))
    local title = root_:FindById("extractionTitle") --[[@as Label?]]
    if title then
        title:SetText(failed and "撤离失败" or (dropped and "丢包撤离" or "撤离成功"))
        title:SetFontColor(failed and C.red or (dropped and C.gold or C.green))
    end
    if card_ then card_:SetStyle({ borderTopColor = failed and C.red or (dropped and C.gold or C.green) }) end
    if endedWithLoss then
        local lossColor = dropped and C.gold or C.red
        local reasonText
        if failed then
            reasonText = report.reason == "行动超时" and "行动超时 · 未能抵达撤离点"
                or (report.reason or "撤离失败")
        else
            reasonText = "丢包撤离 · 背包物资已丢弃"
        end
        content_:AddChild(UI.Panel { width = "100%", padding = 16, gap = 6, borderWidth = 1,
            borderColor = dropped and { 239, 197, 107, 110 } or { 255, 104, 100, 110 },
            backgroundColor = dropped and { 42, 34, 15, 255 } or { 45, 16, 18, 255 }, children = {
                Text("extractionFailReason", reasonText, 15, lossColor,
                    { fontWeight = "bold", width = "100%", whiteSpace = "normal" }),
                Text(nil, failed and "胸挂 / 背包 / 口袋中的物资已全部丢失；安全箱内物资已保留。"
                    or "背包内物资已丢弃；胸挂、口袋与安全箱内物资已保留。", 11, C.muted,
                    { width = "100%", whiteSpace = "normal" }),
            } })
        content_:AddChild(UI.Panel { width = "100%", flexDirection = "row", gap = 10, children = {
            Stat("extractionLostValue", dropped and "丢弃物资参考价值" or "丢失物资参考价值",
                Money.FormatMoney(report.lostValue or 0), lossColor),
            Stat("extractionKeptValue", dropped and "保留物资参考价值" or "安全箱保住价值",
                Money.FormatMoney(report.keptValue or 0), C.green),
        } })
        local lost = report.lostItems or {}
        if #lost == 0 then
            content_:AddChild(Text("extractionLostEmpty", dropped and "背包内没有物资，本次没有损失。"
                or "随身容器中没有物资，本次没有损失。", 11, C.muted,
                { width = "100%", whiteSpace = "normal" }))
        else
            content_:AddChild(Text("extractionLostHeader", dropped and "已丢弃物资" or "已丢失物资", 11, lossColor))
            for _, item in ipairs(lost) do
                local definition = Inventory:GetItem(item.id)
                content_:AddChild(ItemRow(definition, "extractionLostItem_" .. item.id,
                    item.name .. "  ×" .. item.count, "-" .. Money.FormatMoney(item.value), lossColor))
            end
        end
        local kept = report.keptItems or {}
        if #kept == 0 then
            content_:AddChild(Text("extractionKeptEmpty", dropped and "胸挂、口袋与安全箱内没有物资。"
                or "安全箱内没有物资。", 11, C.muted,
                { width = "100%", whiteSpace = "normal" }))
        else
            content_:AddChild(Text("extractionKeptHeader", dropped and "保留物资" or "安全箱保留物资", 11, C.green))
            for _, item in ipairs(kept) do
                local definition = Inventory:GetItem(item.id)
                content_:AddChild(ItemRow(definition, "extractionKeptItem_" .. item.id,
                    item.name .. "  ×" .. item.count, Money.FormatMoney(item.value), C.green))
            end
        end
        local note
        if report.saved == false then
            note = dropped and "丢包撤离结算未能写入本地存档，请返回部署后确认随身物资。"
                or "撤离失败结算未能写入本地存档，请返回部署后确认随身物资。"
        else
            note = dropped and "本局已结束：背包物资已丢弃，胸挂、口袋与安全箱物资保留。参考价值不等同于已出售现金。"
                or "本局已结束：安全箱物资已保留，其余随身物资已丢失。参考价值不等同于已出售现金。"
        end
        content_:AddChild(Text("extractionNote", note, 10, C.muted, { width = "100%", whiteSpace = "normal" }))
    else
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
                content_:AddChild(ItemRow(definition, "extractionItem_" .. item.id,
                    item.name .. "  ×" .. item.count, Money.FormatMoney(item.value), C.gold))
            end
        end
        content_:AddChild(Text("extractionNote", "本局已结束。物资已在搜刮时放入随身容器；此页不重复发奖，参考价值不等于已出售现金。",
            10, C.muted, { width = "100%", whiteSpace = "normal" }))
    end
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
