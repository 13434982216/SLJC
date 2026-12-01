-- 仅通过 -validate-test 加载：物资图鉴的左侧分类、网格卡片与详情联动。
-- 建议 -validate-frames=140；纯 UI 验证，不写玩家存档、不发广告。
local UI = require("urhox-libs/UI")
local Catalog = require("LootCatalog")
local Inventory = require("TradeInventory")
local Trade = require("TradeUI")
local Codex = require("CodexUI")
local Preloader = require("ResourcePreloader")
---@type {atFrame: fun(frame: integer, callback: function), finish: fun()}
local V = _G["V"]
assert(V and V.atFrame and V.finish, "[图鉴验证] 必须通过 -validate-test 加载")

local saved, storage = Inventory:GetSnapshot(), Inventory.storageEnabled

local function Widget(id)
    local widget = UI.GetRoot():FindById(id)
    assert(widget, "缺少控件：" .. id)
    return widget
end

local function HasWidget(id)
    return UI.GetRoot():FindById(id) ~= nil
end

local function Click(id)
    UI.Layout()
    local r = Widget(id):GetAbsoluteLayoutForHitTest()
    local scale = UI.GetScale()
    assert(r.w > 0 and r.h > 0, "点击区域为空：" .. id)
    local x, y = (r.x + r.w / 2) * scale, (r.y + r.h / 2) * scale
    UI.HandleTouchBegin(9, x, y, 1)
    UI.HandleTouchEnd(9, x, y)
end

---@param root Panel
---@param prefix string
---@return number
local function CountWidgets(root, prefix)
    ---@type number
    local count = root.props.id and root.props.id:find(prefix, 1, true) == 1 and 1 or 0
    for _, child in ipairs(root:GetChildren()) do count = count + CountWidgets(child, prefix) end
    return count
end

-- 单独的计数入口，避免计数器在调用处被推断成 0|1。
local function CountCodexCards()
    return CountWidgets(Widget("codexScreen"), "codexItem_")
end

local function CheckData()
    -- 归类必须覆盖且只覆盖当前掉落池：旧版兼容物品不进入图鉴。
    assert(#Catalog.CodexItems == #Catalog.Items + #Catalog.SupplyItems,
        "图鉴条目数与目录不一致：" .. #Catalog.CodexItems)
    local seen, perKind = {}, {}
    for _, item in ipairs(Catalog.CodexItems) do
        assert(not seen[item.id], "图鉴出现重复物资：" .. item.id)
        seen[item.id] = true
        local kind = Catalog.Kinds[item.kind]
        assert(kind, "物资类型未在 KindList 中登记：" .. item.id)
        assert(item.category == "material", "图鉴收录了非物资：" .. item.id)
        assert(item.image, "图鉴物资缺少图标：" .. item.id)
        perKind[item.kind] = (perKind[item.kind] or 0) + 1
    end
    for _, item in ipairs(Catalog.Items) do assert(seen[item.id], "目录物资未进入图鉴：" .. item.id) end
    for _, item in ipairs(Catalog.SupplyItems) do assert(seen[item.id], "物资未进入图鉴：" .. item.id) end
    for _, item in ipairs(Catalog.LegacySupplyItems) do
        assert(not seen[item.id], "旧版兼容物品混入图鉴：" .. item.id)
    end
    local total = 0
    for _, kind in ipairs(Catalog.KindList) do
        assert((perKind[kind.key] or 0) > 0, "分类下没有物资：" .. kind.key)
        assert(Catalog.KindCounts[kind.key] == perKind[kind.key], "分类计数不一致：" .. kind.key)
        assert(Catalog.KindOf(Catalog.CodexItems[1].id) ~= nil)
        total = total + perKind[kind.key]
    end
    assert(total == #Catalog.CodexItems, "分类计数合计与图鉴条目不符")
    -- 必须是完整 5 个类型，与设计一致。
    assert(#Catalog.KindList == 5, "分类数量不是 5")
    print(string.format("[图鉴验证] %d 件物资已归入 %d 类", total, #Catalog.KindList))
end

local baseFrame_ = 0

local function AfterReady(frame, callback)
    V.atFrame(frame, function()
        if not Preloader.IsReady() then AfterReady(frame + 20, callback); return end
        baseFrame_ = frame
        callback()
    end)
end

AfterReady(200, function()
    CheckData()
    Inventory.storageEnabled = false
    assert(Inventory:Restore(Inventory.New(2000000):GetSnapshot()))

    -- 1) 从交易行点「物资图鉴」进入：交易行隐藏、图鉴显示。
    Trade.Show("buy")
    assert(HasWidget("tradeCodex"), "交易行缺少图鉴入口")
    Click("tradeCodex")
    assert(Codex.IsVisible(), "点击图鉴入口后图鉴未打开")
    assert(not Trade.IsVisible(), "进入图鉴后交易行未隐藏")
    UI.Layout()

    -- 2) 左侧分类：全部 + 5 类都在，且每类可点击并切换网格。
    assert(HasWidget("codexKind_all"), "缺少全部物资分类")
    for _, kind in ipairs(Catalog.KindList) do
        assert(HasWidget("codexKind_" .. kind.key), "缺少分类入口：" .. kind.key)
    end
    local allCards = CountCodexCards()
    assert(allCards == #Catalog.CodexItems, "全部物资卡片数不符：" .. allCards)

    for _, kind in ipairs(Catalog.KindList) do
        Click("codexKind_" .. kind.key)
        UI.Layout()
        local cards = CountCodexCards()
        assert(cards == Catalog.KindCounts[kind.key],
            "分类卡片数与目录不符：" .. kind.key .. " " .. cards .. "/" .. Catalog.KindCounts[kind.key])
        assert(Widget("codexListTitle"):GetText() == kind.name, "分类标题未切换：" .. kind.key)
        -- 该分类下每件物资都要有卡片，且都能点开详情。
        for _, item in ipairs(Catalog.CodexItems) do
            if item.kind == kind.key then
                assert(HasWidget("codexItem_" .. item.id), "分类内缺少物资卡片：" .. item.id)
            end
        end
    end

    -- 3) 详情联动：点分类内一张当前可见的卡片，右侧详情显示该物资名称。
    Click("codexKind_jewelry"); UI.Layout()
    local function FirstVisibleCard(kind)
        for _, item in ipairs(Catalog.CodexItems) do
            if item.kind == kind then
                local widget = UI.GetRoot():FindById("codexItem_" .. item.id)
                if widget then
                    local r = widget:GetAbsoluteLayoutForHitTest()
                    if r and r.w > 0 and r.h > 0 then return item end
                end
            end
        end
        return nil
    end
    local visibleItem = FirstVisibleCard("jewelry")
    assert(visibleItem, "珠宝贵金属分类没有可见卡片")
    Click("codexItem_" .. visibleItem.id); UI.Layout()
    assert(Widget("codexDetailName"):GetText() == visibleItem.name, "详情未显示选中物资：" .. visibleItem.id)
    local nameRect = Widget("codexDetailName"):GetAbsoluteLayout()
    assert(nameRect.w > 0 and nameRect.h > 0, "详情名称不可见")

    -- 4) 详情栏必须完整落在屏幕内，分类栏可见且不与详情栏重叠。
    local w = UI.GetViewportSize()
    local screen = Widget("codexScreen"):GetAbsoluteLayoutForHitTest()
    assert(screen.w > 0 and screen.h > 0, "图鉴未铺开")
    local options = Widget("codexOptions"):GetAbsoluteLayoutForHitTest()
    assert(options.w > 0 and options.x >= -1 and options.x + options.w <= w + 1, "详情栏横向溢出屏幕")
    local sidebar = Widget("codexSidebar"):GetAbsoluteLayoutForHitTest()
    assert(sidebar.w > 0 and sidebar.x >= -1, "分类栏位置异常")
    assert(sidebar.x + sidebar.w <= options.x + 1, "分类栏与详情栏重叠")

    -- 5) 返回：图鉴关闭并回到交易行。
    Click("codexBack")
    assert(not Codex.IsVisible(), "点击返回后图鉴未关闭")
    assert(Trade.IsVisible(), "从图鉴返回后未回到交易行")

    -- 6) Esc 同样能返回。
    Click("tradeCodex")
    assert(Codex.IsVisible(), "二次进入图鉴失败")
    assert(Codex.HandleKey(KEY_ESCAPE), "图鉴未处理 Esc")
    assert(not Codex.IsVisible() and Trade.IsVisible(), "Esc 未返回交易行")

    print("[图鉴验证] 入口、5 类分类切换、卡片数量、详情联动、边界与返回全部通过")
    Trade.Hide(); Inventory:Restore(saved); Inventory.storageEnabled = storage
    V.finish()
end)
