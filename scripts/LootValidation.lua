-- 仅 -validate-test：真实鼠标/触摸、逐件搜索、矩形占格与失败原子性；只用内存账户。
-- 与主入口共享 V.atFrame，所有取物后跨帧查树，避免 PointerUp 中刷新销毁控件。
local UI = require("urhox-libs/UI")
local Gesture = require("urhox-libs/UI/Core/Gesture")
local Inventory = require("TradeInventory")
local Deployment = require("DeploymentUI")
local Map = require("ActionMapUI")
local Session = require("ActionSession")
local Loot = require("LootUI")
local Catalog = require("LootCatalog")
local LootRoll = require("LootRoll")
local Lock = require("LockGame")
---@type {atFrame: fun(frame: integer, callback: function), finish: fun()}
local V = _G["V"]
local saved = Inventory:GetSnapshot()
local storage, storageBlocked, lastTrade = Inventory.storageEnabled, Inventory.storageBlocked, Inventory.lastTrade
local originalNew, originalUpdate = Lock.New, Loot.Update
local originalGenerate = LootRoll.Generate
---@type LockSession?
local captured = nil
---@type LootContainer?
local chest = nil
---@type LootContainer?
local oldChest = nil
---@type LootEntry?
local documents = nil
---@type LootEntry?
local gold = nil
---@type LootEntry?
local dragEntry = nil
---@type LootEntry?
local blockedEntry = nil
local takenSnapshot = {}
local beforeDrag = {}
local fixtureBalance = 700000

-- 只给 UI 回归提供固定候选，不把旧文件/金条或满目录保底塞回生产随机池。
-- 所有尺寸读取真实目录：按行 first-fit，先完整矩形、再旋转，不能沿用旧布局坐标。
---@param chestIndex number
---@param round number
---@param mode string?
---@param seed number
---@return LootContainer
local function GenerateUIFixture(chestIndex, round, mode, seed)
    ---@type string[]
    local ids = { "documents", "gold" }
    for _, item in ipairs(Catalog.Items) do
        local w, h = Inventory:GetMaterialFootprint(item.id)
        if item.grade == "gold" and w == 1 and h == 1 then ids[#ids + 1] = item.id end
        if #ids == 6 then break end
    end
    assert(#ids > 2, "UI fixture缺少单格金色物资")
    while #ids < 6 do ids[#ids + 1] = ids[3] end
    for _, id in ipairs({ "red_radar", "red_laptop", "gold_headset" }) do ids[#ids + 1] = id end
    ---@type LootContainer
    local result = { entries = {}, columns = 8, rows = 8 }
    local occupied = {}
    for index, id in ipairs(ids) do
        local w, h = Inventory:GetMaterialFootprint(id)
        local placed = false
        for turn = 1, w == h and 1 or 2 do
            if placed then break end
            local width, height = turn == 1 and w or h, turn == 1 and h or w
            for row = 1, result.rows - height + 1 do
                if placed then break end
                for column = 1, result.columns - width + 1 do
                    local fits = true
                    for y = row, row + height - 1 do
                        for x = column, column + width - 1 do
                            if occupied[y .. ":" .. x] then fits = false end
                        end
                    end
                    if fits then
                        for y = row, row + height - 1 do
                            for x = column, column + width - 1 do occupied[y .. ":" .. x] = true end
                        end
                        result.entries[#result.entries + 1] = {
                            id = id, token = "round_" .. round .. "_chest_" .. chestIndex .. "_entry_" .. index,
                            column = column, row = row, width = width, height = height,
                            found = false, taken = false, searchProgress = 0,
                        } --[[@as LootEntry]]
                        placed = true
                        break
                    end
                end
            end
        end
        assert(placed, "真实占格无法放入UI fixture：" .. id)
    end
    return result
end

local function Widget(id)
    local widget = UI.GetRoot():FindById(id)
    assert(widget, "缺少控件：" .. id)
    return widget
end

local function Equal(a, b)
    if type(a) ~= type(b) then return false end
    if type(a) ~= "table" then return a == b end
    for key, value in pairs(a) do if not Equal(value, b[key]) then return false end end
    for key in pairs(b) do if a[key] == nil then return false end end
    return true
end

local function Position(id)
    UI.Layout()
    local r = Widget(id):GetAbsoluteLayoutForHitTest()
    assert(r.w > 0 and r.h > 0, "输入区域为空：" .. id)
    local scale = UI.GetScale()
    return (r.x + r.w / 2) * scale, (r.y + r.h / 2) * scale
end

local function Click(id, touch, button)
    local x, y = Position(id)
    if touch then UI.HandleTouchBegin(6, x, y, 1); UI.HandleTouchEnd(6, x, y)
    else
        UI.HandleMouseDown(x, y, button or MOUSEB_LEFT)
        UI.HandleMouseUp(x, y, button or MOUSEB_LEFT)
    end
end

-- 每次独立手势前清历史，避免之前的搜索按钮在300ms内被误算成首击；不调用控件回调。
local function DoubleClick(id, touch, button)
    Gesture.Reset()
    local before = Inventory:GetSnapshot()
    Click(id, touch, button)
    assert(Equal(before, Inventory:GetSnapshot()), "单击/单次触摸提前搜刮：" .. id)
    Click(id, touch, button)
end

local function Key(key, repeated)
    local event = VariantMap()
    event["Key"], event["Repeat"] = key, Variant(repeated == true)
    HandleKeyDown("KeyDown", event --[[@as KeyDownEventData]])
end

local function ScrollInto(id, scrollId)
    local scroll = Widget(scrollId) --[[@as ScrollView]]
    UI.Layout(); scroll:UpdateContentSize()
    local r, viewport = Widget(id):GetAbsoluteLayoutForHitTest(), scroll:GetAbsoluteLayoutForHitTest()
    local x, y = scroll:GetScroll()
    local dx = r.x < viewport.x and r.x - viewport.x
        or r.x + r.w > viewport.x + viewport.w and r.x + r.w - viewport.x - viewport.w or 0
    local dy = r.y < viewport.y and r.y - viewport.y
        or r.y + r.h > viewport.y + viewport.h and r.y + r.h - viewport.y - viewport.h or 0
    scroll:SetScroll(x + dx, y + dy); UI.Layout()
end

local function DragToBackpack(entry, touch)
    ScrollInto("lootEntry_" .. entry.token, "lootChestScroll")
    ScrollInto("lootTarget_backpack_1", "lootCarryScroll")
    Gesture.Reset()
    local x, y = Position("lootEntry_" .. entry.token)
    local tx, ty = Position("lootCarryCell_backpack_1_1_1")
    if touch then UI.HandleTouchBegin(6, x, y, 1) else UI.HandleMouseDown(x, y, MOUSEB_LEFT) end
    for step = 1, 8 do
        local px, py = x + (tx - x) * step / 8, y + (ty - y) * step / 8
        if touch then UI.HandleTouchMove(6, px, py, 1) else UI.HandleMouseMove(px, py) end
    end
    assert(Widget("lootDragGhost"):IsVisible(), "真实拖拽未出现浮动影像")
    if touch then UI.HandleTouchEnd(6, tx, ty) else UI.HandleMouseUp(tx, ty, MOUSEB_LEFT) end
    assert(not Widget("lootDragGhost"):IsVisible(), "真实拖拽结束后影像残留")
end

local function Text(id)
    local label = Widget(id) --[[@as Label]]
    return label:GetText()
end

local function Entry(id)
    assert(chest)
    for _, entry in ipairs(chest.entries) do if entry.id == id then return entry end end
    error("箱中缺少测试物资：" .. id)
end

local function FoundCount()
    local n = 0
    for _, entry in ipairs(chest.entries) do if entry.found then n = n + 1 end end
    return n
end

local function SearchState()
    local result = {}
    for _, entry in ipairs(chest.entries) do
        result[entry.token] = { found = entry.found, taken = entry.taken, progress = entry.searchProgress or 0 }
    end
    return result
end

local function CheckSearchVisual()
    local function Check(widget)
        assert(widget._className ~= "ProgressBar", "搜刮物资仍使用进度条")
        for _, child in ipairs(widget:GetChildren()) do Check(child) end
    end
    Check(Widget("lootScreen"))
    local visible = 0
    for _, entry in ipairs(chest.entries) do
        local indicator = UI.GetRoot():FindById("lootSearchIndicator_" .. entry.token)
        if entry.found or entry.taken then
            assert(not indicator, "搜索完成或已取物资仍保留放大镜")
        else
            assert(indicator and indicator.props.pointerEvents == "none", "未发现物资缺少放大镜或遮挡点击")
            if indicator:IsVisible() then visible = visible + 1 end
        end
    end
    assert(visible <= 1, "多件物资同时显示搜索放大镜")
end

local function Remaining()
    local n, area = 0, 0
    for _, entry in ipairs(chest.entries) do
        if not entry.taken then n, area = n + 1, area + entry.width * entry.height end
    end
    return n, area
end

local function CarryArea()
    local area, count = 0, 0
    for _, category in ipairs({ "backpack", "rig", "pockets", "safe" }) do
        local placements = Inventory:GetPlacements(category)
        assert(placements, "携行布局不可恢复：" .. category)
        local occupied, amount = {}, {}
        local bags = Inventory:GetCompartments(category)
        for _, p in ipairs(placements) do
            local bag = bags[p.compartment]
            assert(bag and p.column >= bag.column and p.row >= bag.row
                and p.column + p.width <= bag.column + bag.width and p.row + p.height <= bag.row + bag.height,
                "携行矩形跨袋或越界")
            local w, h = Inventory:GetMaterialFootprint(p.id)
            assert(p.width * p.height == w * h, "旋转改变物品面积")
            amount[p.id] = (amount[p.id] or 0) + 1
            for y = p.row, p.row + p.height - 1 do
                for x = p.column, p.column + p.width - 1 do
                    local key = y .. ":" .. x
                    assert(not occupied[key], "携行格子重叠")
                    occupied[key] = true
                    area = area + 1
                end
            end
            count = count + 1
        end
        for id, n in pairs(Inventory.carry[category]) do assert((amount[id] or 0) == n, "显示实例数与携行数量不同") end
        assert(area >= 0 and #placements <= Inventory:GetContainerCapacity(category))
    end
    return area, count
end

local function CheckChest()
    UI.Layout()
    local occupied, tokens = {}, {}
    local grid = Widget("lootChestGrid"):GetAbsoluteLayout()
    local tolerance = 2 / UI.GetScale()
    assert(chest.columns == 8 and chest.rows == 8 and #chest.entries > 2, "箱体不是非空8×8网格")
    for _, entry in ipairs(chest.entries) do
        assert(type(entry.token) == "string" and entry.token ~= "" and not tokens[entry.token], "token重复或为空")
        tokens[entry.token] = true
        local w, h = Inventory:GetMaterialFootprint(entry.id)
        assert(entry.width * entry.height == w * h and entry.column >= 1 and entry.row >= 1
            and entry.column + entry.width - 1 <= chest.columns and entry.row + entry.height - 1 <= chest.rows,
            "箱内矩形越界或定义不符")
        if not entry.taken then
            for y = entry.row, entry.row + entry.height - 1 do
                for x = entry.column, entry.column + entry.width - 1 do
                    local key = y .. ":" .. x
                    assert(not occupied[key], "箱内物资重叠")
                    occupied[key] = true
                end
            end
            local r = Widget("lootEntry_" .. entry.token):GetAbsoluteLayout()
            assert(r.w > 0 and r.h > 0 and r.x >= grid.x - tolerance and r.y >= grid.y - tolerance
                and r.x + r.w <= grid.x + grid.w + tolerance and r.y + r.h <= grid.y + grid.h + tolerance,
                "箱内卡片超出网格")
        else assert(not UI.GetRoot():FindById("lootEntry_" .. entry.token), "已取物资仍占箱内展示格") end
    end
end

local function CheckLayout()
    UI.Layout()
    local w, h = UI.GetViewportSize()
    local tolerance = 2 / UI.GetScale()
    for _, id in ipairs({ "lootHeader", "lootClose", "lootBody", "lootPlayerSide", "lootChestSide",
        "lootCarryScroll", "lootChestScroll", "lootSearchToggle" }) do
        local r = Widget(id):GetAbsoluteLayout()
        assert(r.w > 0 and r.h > 0, "布局为空：" .. id)
        assert(r.x >= -tolerance and r.y >= -tolerance and r.x + r.w <= w + tolerance
            and r.y + r.h <= h + tolerance, "布局超视口：" .. id)
    end
    local playerWidget = Widget("lootPlayerSide")
    local player = playerWidget:GetAbsoluteLayout()
    local right = Widget("lootChestSide"):GetAbsoluteLayout()
    assert(playerWidget.props.paddingLeft == 60, "搜刮左栏未按要求右移")
    local contentLeft = player.x + YGNodeLayoutGetPadding(playerWidget.node, YGEdgeLeft)
        + YGNodeLayoutGetBorder(playerWidget.node, YGEdgeLeft)
    for _, id in ipairs({ "lootPlayerTitle", "lootCarryValue", "lootSection_rig", "lootSection_pockets" }) do
        assert(math.abs(Widget(id):GetAbsoluteLayout().x - contentLeft) <= tolerance,
            "背包标题、装备和口袋未同步右移：" .. id)
    end
    assert(player.x + player.w <= right.x + tolerance, "左玩家与右保险箱面板重叠/反向")
    local leftGrid = Widget("lootCarryGrid_backpack"):GetAbsoluteLayout()
    local rightGrid = Widget("lootChestGrid"):GetAbsoluteLayout()
    assert(leftGrid.w > 0 and leftGrid.h > 0 and rightGrid.w > 0 and rightGrid.h > 0
        and leftGrid.x + leftGrid.w <= rightGrid.x + tolerance, "左右网格为空或相互重叠")
    for _, id in ipairs({ "lootFooter", "lootSelectedName", "lootSelectedDetail", "lootStatus", "collectSafeLoot",
        "lootMove_backpack", "lootMove_rig", "lootMove_pockets", "lootMove_safe" }) do
        assert(not UI.GetRoot():FindById(id), "旧搜刮详情/状态/按钮仍在控件树：" .. id)
    end
    for name in pairs(Loot) do assert(name ~= "CollectAll", "旧整批搜刮模块入口未删除") end
    assert(type(_G["CollectSafeLoot"]) == "nil", "旧整批搜刮全局入口未删除")
    local header, body = Widget("lootHeader"):GetAbsoluteLayout(), Widget("lootBody"):GetAbsoluteLayout()
    local safe = Widget("lootSafeArea")
    local safeBounds = safe:GetAbsoluteLayout()
    local safeBottom = safeBounds.y + safeBounds.h - YGNodeLayoutGetPadding(safe.node, YGEdgeBottom)
        - YGNodeLayoutGetBorder(safe.node, YGEdgeBottom)
    assert(#safe:GetChildren() == 2 and header.y + header.h <= body.y + tolerance,
        "搜刮主布局不再是顶部+内容，或顶部与内容重叠")
    assert(math.abs(body.y + body.h - safeBottom) <= tolerance and math.abs(player.h - body.h) <= tolerance
        and math.abs(right.h - body.h) <= tolerance, "移除底栏后主格子区域未扩高填满剩余高度")
    local chestScroll = Widget("lootChestScroll"):GetAbsoluteLayout()
    local rightWidget = Widget("lootChestSide")
    local rightBottom = right.y + right.h - YGNodeLayoutGetPadding(rightWidget.node, YGEdgeBottom)
        - YGNodeLayoutGetBorder(rightWidget.node, YGEdgeBottom)
    assert(math.abs(chestScroll.y + chestScroll.h - rightBottom) <= tolerance,
        "移除整批按钮后保险箱滚动格子未延伸到底部")
    assert(#Widget("lootTarget_backpack_1"):GetChildren() > 0 and #Widget("lootChestGrid"):GetChildren() >= 64,
        "玩家或保险箱没有实际网格")
    local function CheckLabels(widget)
        local text = widget.props.text
        if type(text) == "string" then
            for _, forbidden in ipairs({ "传说", "史诗", "稀有", "legendary", "epic", "common" }) do
                assert(not text:find(forbidden, 1, true), "搜刮界面出现RPG品质：" .. text)
            end
        end
        for _, child in ipairs(widget:GetChildren()) do CheckLabels(child) end
    end
    CheckLabels(Widget("lootScreen"))
end

local function CheckCatalog()
    assert(#Catalog.Items == 30, "本地物资目录不是30项")
    local kinds, valuable, ids = {}, 0, {}
    local allowed = { red = "红色", gold = "金色", purple = "紫色", blue = "蓝色", green = "绿色" }
    assert(Equal(Catalog.GradeOrder, { "red", "gold", "purple", "blue", "green" }), "品质顺序不是红金紫蓝绿")
    for _, item in ipairs(Catalog.Items) do
        assert(not ids[item.id] and Inventory:GetItem(item.id) == item and item.category == "material", "图库未加入真实库存目录")
        ids[item.id] = true
        assert(allowed[item.grade] == item.rarity and item.color and item.price > 0, "物资品质/参考价格无效")
        assert(item.footprintVerified == true and type(item.footprintSource) == "string"
            and item.footprintSource:find("project://footprint/", 1, true), "真实占格缺少核实来源：" .. item.id)
        if item.grade == "red" or item.grade == "gold" then valuable = valuable + 1 end
        local width, height = Inventory:GetMaterialFootprint(item.id)
        assert(width and height and width >= 1 and height >= 1 and width == math.floor(width) and height == math.floor(height))
        kinds[width .. "x" .. height] = true
        assert(type(item.image) == "string" and not item.image:find("^assets/")
            and cache:GetResource("Image", item.image), "本地物资图标缺失：" .. item.id)
    end
    local count = 0
    for _ in pairs(kinds) do count = count + 1 end
    assert(valuable > #Catalog.Items / 2 and count >= 4, "没有多数红金或多种矩形占格")
    local dw, dh = Inventory:GetMaterialFootprint("documents")
    local gw, gh = Inventory:GetMaterialFootprint("gold")
    assert(dw == 2 and dh == 2 and gw == 2 and gh == 1, "旧文件/金条尺寸兼容丢失")
end

local function Solve()
    assert(captured and captured.stage == "cracking")
    -- 破解输入由 LockValidation 独立覆盖；这里绕过入场动画的同帧命中区域，只准备搜刮前置状态。
    for column = 1, #captured.columns do
        captured.cooldown = 0
        captured.columns[column].phase = captured.columns[column].target - 1
        SelectPassword()
    end
    captured:Update(1); UpdateDecoder()
    assert(captured.stage == "success" and Loot.IsVisible() and not Widget("decoderOverlay"):IsVisible(),
        "四列破解后未进入独立搜刮页")
end

local function DiscoverOne()
    local before = FoundCount()
    Click("lootSearchToggle") -- 暂停 -> 继续。
    originalUpdate(100)
    assert(FoundCount() == before + 1, "单次大dt未恰好揭示一件，或一次揭示多件")
    Click("lootSearchToggle", true)
end

---@param entry LootEntry
---@param before table
---@param target string
local function CheckTake(entry, before, target)
    assert(entry.taken and Inventory:GetCount(entry.id) == (before.counts[entry.id] or 0) + 1
        and (Inventory.carry[target][entry.id] or 0) == (before.carry[target][entry.id] or 0) + 1,
        "取物未同时增加真实库存和目标容器")
    assert(Inventory:GetWarehouseCount(entry.id) == 0 and Inventory:GetBalance() == fixtureBalance,
        "新收物资直接入仓或发放20000现金")
end

local function CheckNonCollectingInput(entry, touch)
    local before, state = Inventory:GetSnapshot(), SearchState()
    ScrollInto("lootEntry_" .. entry.token, "lootChestScroll")
    Gesture.Reset()
    Click("lootEntry_" .. entry.token, touch)
    assert(Equal(before, Inventory:GetSnapshot()) and Equal(state, SearchState()), "单击/单次触摸改变箱体或库存")
    assert(Widget("lootEntry_" .. entry.token).props.borderWidth == 2, "单击没有选中物资卡片")
    Key(KEY_F); Key(KEY_RETURN); Key(KEY_F, true); Key(KEY_RETURN, true)
    assert(Loot.IsVisible() and Equal(before, Inventory:GetSnapshot()) and Equal(state, SearchState()),
        "F/Enter/重复键仍可收取已选物资，或穿透关闭搜刮页")
end

V.atFrame(10, function()
    Inventory.storageEnabled = false
    LootRoll.Generate = GenerateUIFixture
    local fixture = Inventory.New(fixtureBalance):GetSnapshot()
    fixture.counts.pack_gt5, fixture.counts.rig_gir = 1, 1
    fixture.equipped.backpack, fixture.equipped.rig = "pack_gt5", "rig_gir"
    assert(Inventory:Restore(fixture)); Deployment.UseInventoryBalance()
    Lock.New = function() captured = originalNew(); return captured end
    -- 游戏帧仍走真实刷新，但搜索dt由验证显式推进，结果不受平台帧率影响。
    Loot.Update = function() originalUpdate(0) end
    Click("deployButton", true)
    assert(Session.IsActive() and Map.IsVisible())
    Click("highValuePoint1"); OpenSafe(); Solve()
    chest = Session.GetLoot(1); assert(chest)
    documents, gold = Entry("documents"), Entry("gold")
    for _, entry in ipairs(chest.entries) do
        assert(not entry.found and not entry.taken and (entry.searchProgress or 0) == 0, "首次箱内不是全未搜索")
    end
    Click("lootSearchToggle", true)
    local before, state = Inventory:GetSnapshot(), SearchState()
    DoubleClick("lootEntry_" .. documents.token)
    DoubleClick("lootEntry_" .. documents.token, true)
    assert(not Loot.Take(documents.token, "backpack") and not Session.TakeLoot(1, documents.token, "backpack")
        and Equal(before, Inventory:GetSnapshot()) and Equal(state, SearchState()), "未搜索物资仍可领取")
    assert(not Loot.MoveSelected("backpack"), "未选中可执行移动")
    CheckCatalog(); CheckLayout(); CheckChest(); CarryArea()
    print("[搜刮验证] 单机内存装备、真实破解、左右布局、30本地图标、颜色等级及未搜拒绝通过")
end)

local function CheckSearchTiming()
    local items = {}
    for _, item in ipairs(Catalog.Items) do items[#items + 1] = item end
    table.sort(items, function(a, b) return a.price < b.price end)
    local lastPrice, lastDuration = -1, 0
    for _, item in ipairs(items) do
        local duration = Loot.GetSearchDuration(item.id)
        assert(duration > 0 and duration < math.huge, "搜索时长无效：" .. item.id)
        assert(item.price <= lastPrice or duration > lastDuration, "更贵物资没有更长搜索时间：" .. item.id)
        lastPrice, lastDuration = item.price, duration
    end
    assert(Loot.GetSearchDuration("red_ankle_monitor") > Loot.GetSearchDuration("red_gpu"),
        "单格高价物资仍比多格便宜物资更快")
    local before = Inventory:GetSnapshot()
    local oldId, oldProgress = documents.id, documents.searchProgress
    for _, id in ipairs({ "gold_slr", "red_radio" }) do
        documents.id, documents.searchProgress, documents.found = id, 0, false
        Loot.Refresh()
        Click("lootSearchToggle")
        local duration = Loot.GetSearchDuration(id)
        originalUpdate(0.5)
        assert(not documents.found and math.abs(documents.searchProgress - 0.5 / duration) < 1e-9,
            "搜索实际推进没有使用价格时长")
        originalUpdate(duration - 0.51)
        assert(not documents.found and Widget("lootSearchIndicator_" .. documents.token):IsVisible(),
            "贵重物资没有等待完整时长")
        originalUpdate(0.02)
        assert(documents.found and documents.searchProgress == 1 and not gold.found,
            "搜索完成边界或逐件推进错误")
        Click("lootSearchToggle", true)
    end
    documents.id, documents.searchProgress, documents.found = oldId, oldProgress, false
    Loot.Refresh()
    assert(Equal(before, Inventory:GetSnapshot()), "搜索计时改变了物资数量或余额")
    print(string.format("[价值搜索计时] 全目录价格递增、单格高价更慢、完成边界和守恒通过；SSD %.2f秒，显卡 %.2f秒，笔记本 %.2f秒",
        Loot.GetSearchDuration("gold_ssd"), Loot.GetSearchDuration("red_gpu"), Loot.GetSearchDuration("red_laptop")))
end

V.atFrame(20, function()
    local state, before = SearchState(), Inventory:GetSnapshot()
    originalUpdate(100)
    Click("lootSearchToggle", false, MOUSEB_RIGHT)
    originalUpdate(100)
    Key(KEY_SPACE, true)
    originalUpdate(100)
    assert(Equal(state, SearchState()) and Equal(before, Inventory:GetSnapshot()), "暂停/右键/重复键使搜索继续或发奖")
    CheckSearchTiming()
    CheckSearchVisual()
    local indicator = Widget("lootSearchIndicator_" .. documents.token)
    Click("lootSearchToggle")
    originalUpdate(0.1)
    assert(indicator:IsVisible() and documents.searchProgress > 0 and not documents.found, "首件未显示放大镜搜索")
    local x = indicator.props.translateX
    originalUpdate(0.1)
    assert(math.abs(x - indicator.props.translateX) > 0.01, "放大镜没有动态扫动")
    local angle, radius = 0.2 * math.pi * 1.5, indicator.props.width * 0.1
    assert(math.abs(indicator.props.translateX - math.sin(angle) * radius) < 1e-9
        and math.abs(indicator.props.translateY - math.sin(angle * 2) * radius * 0.5) < 1e-9,
        "放大镜未减为原扫动速度的一半")
    Click("lootSearchToggle", true)
    local paused, px, py = SearchState(), indicator.props.translateX, indicator.props.translateY
    originalUpdate(5)
    assert(Equal(paused, SearchState()) and px == indicator.props.translateX and py == indicator.props.translateY,
        "搜索暂停后放大镜或搜索数据仍推进")
    local beforeRefresh = Inventory:GetSnapshot()
    Loot.Refresh()
    indicator = Widget("lootSearchIndicator_" .. documents.token)
    assert(indicator:IsVisible() and indicator.props.translateX == px and indicator.props.translateY == py
        and Equal(beforeRefresh, Inventory:GetSnapshot()), "刷新丢失放大镜位置或改变物资")
    DiscoverOne()
    assert(documents.found and not gold.found, "首件搜索状态没有逐件推进")
    CheckSearchVisual()
    CheckChest()
    print("[搜刮放大镜] 无进度条、单件动画、暂停定格、刷新恢复和完成切换通过")
end)

V.atFrame(25, function()
    DiscoverOne()
    assert(gold.found and FoundCount() == 2)
    local before = Inventory:GetSnapshot()
    CheckNonCollectingInput(documents, false)
    local state = SearchState()
    DoubleClick("lootEntry_" .. documents.token, false, MOUSEB_RIGHT)
    DoubleClick("lootEntry_" .. documents.token, false, MOUSEB_MIDDLE)
    assert(Equal(before, Inventory:GetSnapshot()) and Equal(state, SearchState()), "右键/中键双击仍搜刮已发现物资")
    DoubleClick("lootEntry_" .. documents.token)
    CheckTake(documents, before, "backpack")
    local once = Inventory:GetSnapshot()
    Click("lootEntry_" .. documents.token)
    assert(Equal(once, Inventory:GetSnapshot()), "双击后当帧第三击重复收取")
    assert(UI.GetRoot():FindById("lootEntry_" .. documents.token), "PointerUp当帧销毁取物源树")
    print("[搜刮验证] 暂停、逐项搜索、鼠标单击/F/Enter不领取和真实鼠标双击防重通过")
end)

V.atFrame(30, function()
    originalUpdate(0)
    assert(not UI.GetRoot():FindById("lootEntry_" .. documents.token), "下帧未刷新已取物资")
    local before = Inventory:GetSnapshot()
    CheckNonCollectingInput(gold, true)
    DoubleClick("lootEntry_" .. gold.token, true)
    CheckTake(gold, before, "backpack")
    local once = Inventory:GetSnapshot()
    Click("lootEntry_" .. gold.token, true)
    assert(Equal(once, Inventory:GetSnapshot()), "触摸双击后当帧第三击重复收取")
    print("[搜刮验证] 触摸单击/F/Enter不领取和真实触摸双击防重通过")
end)

V.atFrame(35, function()
    originalUpdate(0)
    CheckChest()
    local before = Inventory:GetSnapshot()
    assert(not Loot.Take(documents.token) and not Loot.Take(gold.token)
        and not Session.TakeLoot(1, documents.token, "rig") and Equal(before, Inventory:GetSnapshot()), "重复token跨容器领取")
    local initialArea, takenArea = 0, 0
    for _, entry in ipairs(chest.entries) do
        initialArea = initialArea + entry.width * entry.height
        if entry.taken then takenArea = takenArea + entry.width * entry.height end
    end
    local _, remainingArea = Remaining()
    assert(CarryArea() == takenArea and takenArea + remainingArea == initialArea, "箱与携行格子面积不守恒")
    takenSnapshot = SearchState()
    Click("lootClose", true)
    originalUpdate(100)
    assert(not Loot.IsVisible() and Equal(takenSnapshot, SearchState()), "关闭后搜索或taken仍变化")
end)

V.atFrame(45, function()
    OpenSafe()
    assert(Loot.IsVisible() and Session.GetLoot(1) == chest and captured.stage == "success"
        and Equal(takenSnapshot, SearchState()), "部分箱体重开重置物资表/状态")
    RetrySafe(); assert(captured.stage == "success", "success重试重置破解")
    Click("lootSearchToggle", true)
    -- 显式推进余下搜索，验证每次至多一件；paused -> active -> paused 循环保持固定帧率结果。
    for _ = 1, #chest.entries - FoundCount() do DiscoverOne() end
    assert(FoundCount() == #chest.entries and Remaining() > 0)
    CheckChest(); CheckLayout()
    for _, entry in ipairs(chest.entries) do
        if not entry.taken and entry.width * entry.height == 1 then dragEntry = entry; break end
    end
    assert(dragEntry, "首箱缺少可用于真实跨栏拖拽的单格物资")
    ScrollInto("lootEntry_" .. dragEntry.token, "lootChestScroll")
    ScrollInto("lootTarget_backpack_1", "lootCarryScroll")
    beforeDrag = Inventory:GetSnapshot()
end)

V.atFrame(47, function()
    -- 理包拖拽不暂停搜索：进度照常推进，箱体只在松手后重建。
    originalUpdate(0); CheckChest()
    ---@type LootEntry?
    local card = nil
    ---@type LootEntry?
    local pending = nil
    -- 避开后续跨栏拖拽用例要用的物资，避免本用例把它的搜索状态改回未发现。
    for _, entry in ipairs(chest.entries) do
        if not entry.taken and entry ~= dragEntry then
            if not card then card = entry
            elseif not pending then pending = entry end
        end
    end
    assert(card and pending, "拖拽搜索回归缺少两件已发现物资")
    -- 复现最后一件正在识别的状态：进度只剩 0.05 秒，拖拽期间应当照常完成。
    pending.found, pending.searchProgress = false, 1 - 0.05 / Loot.GetSearchDuration(pending.id)
    Loot.Refresh()
    local before = Inventory:GetSnapshot()
    local toggle = Widget("lootSearchToggle")
    assert(toggle.props.text == "继续搜索" or toggle.props.text == "暂停搜索")
    if toggle.props.text ~= "暂停搜索" then Click("lootSearchToggle") end
    ScrollInto("lootEntry_" .. card.token, "lootChestScroll")
    ScrollInto("lootTarget_backpack_1", "lootCarryScroll")
    local x, y = Position("lootEntry_" .. card.token)
    local tx, ty = Position("lootTarget_backpack_1")
    UI.HandleMouseDown(x, y, MOUSEB_LEFT)
    for step = 1, 4 do UI.HandleMouseMove(x + (tx - x) * step / 4, y + (ty - y) * step / 4) end
    assert(Widget("lootDragGhost"):IsVisible(), "拖拽搜索回归未进入拖拽")
    originalUpdate(0.2)
    assert(pending.found and pending.searchProgress == 1, "理包拖拽期间搜索被暂停")
    assert(Widget("lootEntry_" .. card.token) and Widget("lootSearchIndicator_" .. pending.token),
        "拖拽中重建箱体销毁了正在拖动的卡片")
    assert(Equal(before, Inventory:GetSnapshot()), "拖拽搜索推进改变物资")
    Key(KEY_ESCAPE)
    assert(not Widget("lootDragGhost"):IsVisible(), "拖拽未取消")
    originalUpdate(0)
    assert(not UI.GetRoot():FindById("lootSearchIndicator_" .. pending.token), "松手后未重建箱体显示新发现物资")
    assert(Equal(before, Inventory:GetSnapshot()), "取消拖拽改变物资")
    CheckChest()
    print("[搜刮验证] 理包拖拽期间搜索持续推进、箱体延后重建、松手刷新通过")
end)

V.atFrame(50, function()
    local x, y = Position("lootEntry_" .. dragEntry.token)
    local tx, ty = Position("lootCarryCell_backpack_1_3_1")
    UI.HandleMouseDown(x, y, MOUSEB_LEFT)
    for step = 1, 8 do UI.HandleMouseMove(x + (tx - x) * step / 8, y + (ty - y) * step / 8) end
    assert(Widget("lootDragGhost"):IsVisible(), "右箱到左包拖拽没有浮动影像")
    UI.HandleMouseDown(tx, ty, MOUSEB_RIGHT); UI.HandleMouseUp(tx, ty, MOUSEB_RIGHT)
    assert(Widget("lootDragGhost"):IsVisible() and Equal(beforeDrag, Inventory:GetSnapshot()), "右键松开提交左键拖拽")
    UI.HandleMouseUp(tx, ty, MOUSEB_LEFT)
    assert(not Widget("lootDragGhost"):IsVisible())
    CheckTake(dragEntry, beforeDrag, "backpack")
end)

V.atFrame(60, function()
    originalUpdate(0); CheckChest(); CarryArea()
    -- 真触摸跨栏搬运另一件1格/2格物资；不同手指不能结束主拖拽。
    for _, entry in ipairs(chest.entries) do
        if not entry.taken and entry.width * entry.height <= 2 then dragEntry = entry; break end
    end
    assert(dragEntry and not dragEntry.taken)
    ScrollInto("lootEntry_" .. dragEntry.token, "lootChestScroll")
    local x, y = Position("lootEntry_" .. dragEntry.token)
    local tx, ty = Position("lootCarryCell_backpack_1_3_2")
    beforeDrag = Inventory:GetSnapshot()
    UI.HandleTouchBegin(6, x, y, 1)
    for step = 1, 8 do UI.HandleTouchMove(6, x + (tx - x) * step / 8, y + (ty - y) * step / 8, 1) end
    assert(Widget("lootDragGhost"):IsVisible(), "触摸跨栏未进入拖拽")
    UI.HandleTouchBegin(7, tx, ty, 1); UI.HandleTouchEnd(7, tx, ty)
    assert(Widget("lootDragGhost"):IsVisible() and Equal(beforeDrag, Inventory:GetSnapshot()), "另一指提前提交拖拽")
    UI.HandleTouchEnd(6, tx, ty)
    CheckTake(dragEntry, beforeDrag, "backpack")
    print("[搜刮验证] token防重、格子守恒、关闭重开、鼠标/触摸跨栏拖拽与多指隔离通过")
end)

V.atFrame(70, function()
    originalUpdate(0)
    local original, entries = Inventory:GetSnapshot(), chest.entries
    local single = "gold_ssd"
    local w, h = Inventory:GetMaterialFootprint(single)
    assert(w == 1 and h == 1, "自动收纳测试需要单格物资")
    local cases = {
        { target = "backpack", id = "documents" },
        { target = "rig", id = "documents", full = { "backpack" } },
        { target = "pockets", id = "gold_ssd", full = { "backpack", "rig" } },
        { target = "safe", id = "gold", full = { "backpack", "rig", "pockets" } },
        { target = "safe", id = "documents", backpack = "", rig = "rig_dsa", safe = "safe_standard" },
        { target = "pockets", id = "gold_ssd", backpack = "", rig = "", safe = "" },
        { target = false, id = "documents", full = { "backpack" }, rig = "rig_dsa" },
    }
    for index, case in ipairs(cases) do
        for _, touch in ipairs({ false, true }) do
            local fixture = Inventory.New(fixtureBalance):GetSnapshot()
            fixture.equipped.backpack = case.backpack or "pack_gt5"
            fixture.equipped.rig = case.rig or "rig_gir"
            fixture.equipped.safe = case.safe or "safe_basic"
            for _, id in pairs(fixture.equipped) do if id ~= "" then fixture.counts[id] = 1 end end
            for _, category in ipairs(case.full or {}) do
                local count = Inventory:GetContainerCapacity(category, fixture.equipped)
                fixture.counts[single] = (fixture.counts[single] or 0) + count
                fixture.carry[category][single] = count
            end
            assert(Inventory:Restore(fixture))
            local width, height = Inventory:GetMaterialFootprint(case.id)
            local entry = { id = case.id, token = "auto_storage_" .. index .. "_" .. tostring(touch),
                column = 1, row = 1, width = width, height = height, found = true, taken = false, searchProgress = 1 }
            chest.entries = { entry }
            Loot.Refresh()
            local before = Inventory:GetSnapshot()
            ScrollInto("lootEntry_" .. entry.token, "lootChestScroll")
            DoubleClick("lootEntry_" .. entry.token, touch)
            if case.target then
                CheckTake(entry, before, case.target)
                for _, category in ipairs({ "backpack", "rig", "pockets", "safe" }) do
                    if category ~= case.target then
                        assert(Equal(before.carry[category], Inventory.carry[category])
                            and Equal(before.carryLayout[category], Inventory:GetPlacements(category)),
                            "自动收纳改变其他容器或挤走既有物资")
                    end
                end
                local once = Inventory:GetSnapshot()
                Click("lootEntry_" .. entry.token, touch)
                assert(Equal(once, Inventory:GetSnapshot()), "自动收纳第三击重复取物")
                assert(Session.PutLoot(1, entry.id, case.target), "测试物资未退回，临时收益没有抵消")
            else
                assert(not entry.taken and Equal(before, Inventory:GetSnapshot()),
                    "容器有零碎空格却塞入跨袋/超尺寸物资")
            end
        end
    end
    chest.entries = entries
    assert(Inventory:Restore(original)); Loot.Refresh()
    print("[自动收纳验证] 鼠标/触摸双击四容器、满包兜底、未装备跳过、分袋限制和单件防重通过")
end)

V.atFrame(75, function()
    originalUpdate(0); CheckChest()
    for _, entry in ipairs(chest.entries) do if not entry.taken then blockedEntry = entry; break end end
    assert(blockedEntry)
    local original = Inventory:GetSnapshot()
    -- 5×6主仓：[GGGGG]×6；15件2格金条恰好30格，任何矩形新增都必须拒绝。
    local full = Inventory.New(fixtureBalance):GetSnapshot()
    full.counts.pack_gt5, full.counts.rig_gir, full.counts.gold = 1, 1, 15
    full.equipped.backpack, full.equipped.rig = "pack_gt5", "rig_gir"
    full.carry.backpack.gold = 15
    for _, category in ipairs({ "rig", "pockets", "safe" }) do
        local count = Inventory:GetContainerCapacity(category, full.equipped)
        full.counts.gold_ssd = (full.counts.gold_ssd or 0) + count
        full.carry[category].gold_ssd = count
    end
    assert(Inventory:Restore(full)); Loot.Refresh()
    local before, state = Inventory:GetSnapshot(), SearchState()
    local bodyBefore = Widget("lootBody"):GetAbsoluteLayout()
    local scrollBefore = Widget("lootChestScroll"):GetAbsoluteLayout()
    ScrollInto("lootEntry_" .. blockedEntry.token, "lootChestScroll")
    DoubleClick("lootEntry_" .. blockedEntry.token)
    assert(Equal(before, Inventory:GetSnapshot()) and Equal(state, SearchState()), "满背包鼠标双击仍扣箱/改库存")
    assert(Text("lootSearchState"):find("空间不足", 1, true), "满包失败未在现有搜索行反馈")
    CheckLayout()
    assert(Widget("lootBody"):GetAbsoluteLayout().h == bodyBefore.h
        and Widget("lootChestScroll"):GetAbsoluteLayout().h == scrollBefore.h, "失败反馈重新挤占主格子高度")
    DoubleClick("lootEntry_" .. blockedEntry.token, true)
    DragToBackpack(blockedEntry, false); DragToBackpack(blockedEntry, true)
    Loot.Select(blockedEntry.token)
    assert(not Loot.MoveSelected("backpack") and not Loot.Take(blockedEntry.token, "backpack")
        and Equal(before, Inventory:GetSnapshot()) and Equal(state, SearchState()),
        "满背包双击/拖拽/数据入口失败仍扣箱/挤物或改库存")
    local capacity = 0
    for _, category in ipairs({ "backpack", "rig", "pockets", "safe" }) do
        capacity = capacity + Inventory:GetContainerCapacity(category)
    end
    assert(CarryArea() == capacity, "失败fixture没有占满四种随身容器")
    assert(Inventory:Restore(original)); Loot.Refresh()
    -- 新账户默认有基础箱；此用例显式卸下，验证未装备目标的拒绝逻辑。
    assert(Inventory:Unequip("safe")); Loot.Refresh()
    -- 无容器、仓库和非法目标均禁止新收物资；未知token不得操作其他已选物资。
    before, state = Inventory:GetSnapshot(), SearchState()
    for _, target in ipairs({ "warehouse", "undefined", "", "safe" }) do
        assert(not Loot.Take(blockedEntry.token, target) and not Session.TakeLoot(1, blockedEntry.token, target),
            "非法/未装备目标未拒绝：" .. target)
    end
    assert(not Loot.Take("undefined", "backpack") and not Session.TakeLoot(1, "undefined", "backpack")
        and Equal(before, Inventory:GetSnapshot()) and Equal(state, SearchState()), "无效token/目标破坏账户或箱体")
    -- storageBlocked短路真实Commit，不调用File、不触碰玩家磁盘。
    Inventory.storageEnabled, Inventory.storageBlocked = true, true
    local ok, message = pcall(function()
        ScrollInto("lootEntry_" .. blockedEntry.token, "lootChestScroll")
        DoubleClick("lootEntry_" .. blockedEntry.token)
        assert(Text("lootSearchState"):find("存档", 1, true), "Commit失败未在现有搜索行反馈")
        DoubleClick("lootEntry_" .. blockedEntry.token, true)
        DragToBackpack(blockedEntry, false); DragToBackpack(blockedEntry, true)
        assert(not Loot.Take(blockedEntry.token, "backpack") and not Session.TakeLoot(1, blockedEntry.token, "backpack"))
        assert(Equal(before, Inventory:GetSnapshot()) and Equal(state, SearchState()), "Commit失败仍标taken/扣箱")
    end)
    Inventory.storageEnabled, Inventory.storageBlocked = false, storageBlocked
    assert(ok, message)
    Loot.Refresh(); CheckChest()
    originalUpdate(1)
    assert(Text("lootSearchState"):find("存档", 1, true), "失败反馈在3秒内提前消失")
    originalUpdate(2.1)
    assert(Text("lootSearchState"):find("搜索完成", 1, true), "失败反馈超时后未恢复搜索状态")
    CheckLayout()
    print("[搜刮验证] 满包鼠标/触摸双击和拖拽拒绝、失败行反馈、未知目标/token、未装备与Commit失败原子性通过")
end)

V.atFrame(90, function()
    -- 只容纳1格：大矩形双击应原子拒绝，另一次小物双击只领取该token，绝不顺便收整箱。
    local original = Inventory:GetSnapshot()
    ---@type string?
    local single = nil
    for _, item in ipairs(Catalog.Items) do
        local w, h = Inventory:GetMaterialFootprint(item.id)
        if w == 1 and h == 1 then single = item.id; break end
    end
    assert(single)
    ---@type LootEntry?
    local largeEntry = nil
    ---@type LootEntry?
    local smallEntry = nil
    for _, entry in ipairs(chest.entries) do
        if not entry.taken and entry.width * entry.height > 1 and not largeEntry then largeEntry = entry end
        if not entry.taken and entry.width * entry.height == 1 and not smallEntry then smallEntry = entry end
    end
    assert(largeEntry and smallEntry, "容量回归缺少未取的大物资或单格小物")
    local almost = Inventory.New(fixtureBalance):GetSnapshot()
    almost.counts.pack_gt5, almost.counts[single] = 1, 29
    almost.equipped.backpack, almost.equipped.rig, almost.equipped.safe = "pack_gt5", "", ""
    almost.carry.backpack[single] = 29
    assert(Inventory:Restore(almost)); Loot.Refresh()
    local n, area = Remaining()
    local before, state = Inventory:GetSnapshot(), SearchState()
    ScrollInto("lootEntry_" .. largeEntry.token, "lootChestScroll")
    DoubleClick("lootEntry_" .. largeEntry.token)
    assert(Equal(before, Inventory:GetSnapshot()) and Equal(state, SearchState()), "只剩1格仍塞入大矩形或改箱体")
    ScrollInto("lootEntry_" .. smallEntry.token, "lootChestScroll")
    DoubleClick("lootEntry_" .. smallEntry.token, true)
    CheckTake(smallEntry, before, "backpack")
    local afterN, afterArea = Remaining()
    assert(afterN == n - 1 and afterArea == area - 1 and CarryArea() == 30, "单件双击未按完整矩形保留其他物资")
    for _, entry in ipairs(chest.entries) do
        assert(entry.taken == (state[entry.token].taken or entry == smallEntry), "单件双击意外收取其他token")
    end
    assert(Inventory:GetBalance() == before.balance)
    -- 移除临时29格填充，保留本次真正取到的一件实物，让箱内taken与玩家库存继续守恒。
    original.counts[smallEntry.id] = (original.counts[smallEntry.id] or 0) + 1
    original.carry.backpack[smallEntry.id] = (original.carry.backpack[smallEntry.id] or 0) + 1
    assert(Inventory:Restore(original)); Loot.Refresh(); CheckChest()
    assert(Remaining() > 0, "单件双击错误清空超容量箱体")
end)

V.atFrame(110, function()
    -- 测试取消手势和隐藏输入，未found/无选择不能利用旧selected上下文取其他token。
    for _, entry in ipairs(chest.entries) do if not entry.taken then blockedEntry = entry; break end end
    local before = Inventory:GetSnapshot()
    ScrollInto("lootEntry_" .. blockedEntry.token, "lootChestScroll")
    local x, y = Position("lootEntry_" .. blockedEntry.token)
    UI.HandleTouchBegin(6, x, y, 1); UI.HandleTouchMove(6, x + 30 * UI.GetScale(), y, 1)
    assert(Widget("lootDragGhost"):IsVisible())
    UI.HandleTouchCancel(6)
    assert(not Widget("lootDragGhost"):IsVisible() and Equal(before, Inventory:GetSnapshot()), "取消拖拽改变物资")
    Click("lootClose")
    assert(not Loot.Take(blockedEntry.token, "backpack") and not Loot.MoveSelected("backpack")
        and Equal(before, Inventory:GetSnapshot()), "隐藏搜刮页还能输入取物")
    assert(not Loot.HandleKey(KEY_F) and not Loot.HandleKey(KEY_RETURN)
        and not Loot.IsVisible() and Equal(before, Inventory:GetSnapshot()), "隐藏搜刮页按F/Enter仍搜刮")
    ReturnToActionMap()
    Click("fixedExitPoint1", true)
    local report = Session.GetReport()
    assert(report and report.cash == 0 and report.opened == 1, "一箱逐件收取被重复计opened或发现金")
    oldChest = chest
    Click("extractionBack", true)
end)

V.atFrame(140, function()
    Click("deployButton")
    assert(Session.IsActive() and not Session.GetReport())
    chest = Session.GetLoot(1)
    assert(chest and chest ~= oldChest, "新局没有新箱体表")
    local oldTokens = {}
    for _, entry in ipairs(oldChest.entries) do oldTokens[entry.token] = true end
    for _, entry in ipairs(chest.entries) do
        assert(not entry.found and not entry.taken and (entry.searchProgress or 0) == 0 and not oldTokens[entry.token],
            "新局沿用旧搜索、taken或token")
    end
    Click("highValuePoint1", true); OpenSafe()
    assert(captured.stage == "cracking" and not captured.collected, "新局破解未reset")
    Solve()
    Click("lootSearchToggle", true)
    assert(not Session.TakeLoot(1, oldChest.entries[1].token, "backpack"), "新局可领取旧token")
    print("[搜刮验证] 取消/隐藏隔离、每箱opened仅一次、新局物资/搜索/破解/token重置通过")
end)

V.atFrame(150, function()
    Click("lootSearchToggle")
    originalUpdate(100)
    originalUpdate(100)
    documents = Entry("documents")
    assert(documents.found and Entry("gold").found)
    local current = chest.entries[3]
    originalUpdate(0.15)
    assert(not current.found and Widget("lootSearchIndicator_" .. current.token):IsVisible())
    Click("lootSearchToggle", true)
    CheckSearchVisual(); CheckChest()
    local scroll = Widget("lootChestScroll") --[[@as ScrollView]]
    scroll:ScrollToTop(); UI.Layout()
    print("[搜刮放大镜截图] 前两件已显示物品，当前单格搜索显示放大镜，余下待识别")
end)

V.atFrame(160, function()
    Click("lootSearchToggle")
    originalUpdate(0.15)
    Click("lootSearchToggle", true)
    CheckSearchVisual()
end)

V.atFrame(180, function()
    -- 最后留一屏全发现但部分未取，供主代理宽屏/移动端统一截图；不领取全部。
    Click("lootSearchToggle")
    for _ = 1, #chest.entries do
        local before = FoundCount()
        originalUpdate(100)
        assert(FoundCount() - before <= 1, "截图前逐件搜索一次揭示多件")
    end
    assert(FoundCount() == #chest.entries)
    documents = Entry("documents")
    ScrollInto("lootEntry_" .. documents.token, "lootChestScroll")
    DoubleClick("lootEntry_" .. documents.token, true)
end)

V.atFrame(200, function()
    originalUpdate(0)
    assert(FoundCount() == #chest.entries and Remaining() > 0 and Entry("documents").taken)
    CheckChest(); CheckLayout(); CarryArea()
    local carry = Widget("lootCarryScroll") --[[@as ScrollView]]
    local right = Widget("lootChestScroll") --[[@as ScrollView]]
    carry:ScrollToTop(); right:ScrollToTop(); UI.Layout()
    print("[搜刮验证] 截图就绪：全已发现、部分未取、左真实背包/右箱网格；200-259帧可截图")
end)

V.atFrame(260, function()
    Loot.Update = originalUpdate
    LootRoll.Generate = originalGenerate
    Lock.New = originalNew
    assert(Inventory:Restore(saved))
    Inventory.storageEnabled, Inventory.storageBlocked, Inventory.lastTrade = storage, storageBlocked, lastTrade
    Deployment.UseInventoryBalance()
    -- 保持搜刮页面供主代理截图；这里只恢复原账户与hooks，不写磁盘、不新增资源。
    print("[搜刮验证] 全部断言完成，已恢复原账户、存储开关与函数hooks；未执行构建/测试")
    V.finish()
end)
