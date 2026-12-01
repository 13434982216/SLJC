-- 八哥许愿池回归：结算守恒、三种结局、写入失败回滚、拖动投入与布局边界。
-- 仅通过 -validate-test 运行；内存账户，不触碰玩家存档。
local UI = require("urhox-libs/UI")
local Inventory = require("TradeInventory")
local Config = require("WishPoolConfig")
local Service = require("WishPoolService")
local Page = require("WishPoolUI")
local Preloader = require("ResourcePreloader")
local Money = require("DeploymentConfig")
---@type {atFrame: fun(frame: integer, callback: function), finish: fun(),
---  assert: fun(condition: any, message: string?)}
local V = _G["V"]

local saved = Inventory:GetSnapshot()
local storage = Inventory.storageEnabled
local originalRoll = Config.RollOutcome
local originalCommit = Inventory.Commit

local function Widget(id)
    local result = UI.GetRoot():FindById(id)
    assert(result, "控件不存在：" .. id)
    return result
end

local function Click(id)
    UI.Layout()
    local r = Widget(id):GetAbsoluteLayoutForHitTest()
    local scale = UI.GetScale()
    UI.HandleTouchBegin(15, (r.x + r.w / 2) * scale, (r.y + r.h / 2) * scale, 1)
    UI.HandleTouchEnd(15, (r.x + r.w / 2) * scale, (r.y + r.h / 2) * scale)
end

local function TotalMaterialCount()
    local total = 0
    for id, count in pairs(Inventory:GetSnapshot().counts) do
        local item = Inventory:GetItem(id)
        if item and item.category == "material" then total = total + count end
    end
    return total
end

--- 触摸拖拽：仓库卡要按住不动够久才升级为拖拽（轻扫留给滚动），
--- 所以先原地按下并推进若干帧，再分段移动，最后松手。
---@param touchId number
---@param fromX number 起手点（基准像素）
---@param fromY number
---@param toX number 落点（基准像素）
---@param toY number
local function TouchDrag(touchId, fromX, fromY, toX, toY)
    local scale = UI.GetScale()
    UI.HandleTouchBegin(touchId, fromX * scale, fromY * scale, 1)
    -- 按住不动超过长按阈值：每帧 1/60 秒，推进到足够的帧数。
    for _ = 1, math.ceil(0.3 * 60) do Page.Update(1 / 60) end
    UI.HandleTouchMove(touchId, (fromX + (toX - fromX) * 0.5) * scale, (fromY + (toY - fromY) * 0.5) * scale, 1)
    UI.HandleTouchMove(touchId, toX * scale, toY * scale, 1)
    UI.HandleTouchEnd(touchId, toX * scale, toY * scale)
end

--- 固定结算结局，避免依赖权重取样的具体位置。
local function ForceOutcome(key)
    Config.RollOutcome = function() return assert(Config.GetOutcome(key)) end
end

--- 固定仓库夹具：覆盖最贵、最便宜、中间价值与多件同 ID 四种情况。
--- 新账户默认装备基础安全箱，夹具覆盖 counts 时必须补回这一件，否则 Restore 校验会失败。
local function BaseSnapshot()
    local base = Inventory.New(0):GetSnapshot()
    -- 覆盖最贵、可投入品质中最低价、多格大件与中间价值四种情况。
    base.counts = { red_laptop = 1, green_mouse = 2, gold_ssd = 3, red_sensor = 1, red_radar = 2,
        gold_asara_wine_jug = 1, blue_relay = 1, purple_ssd = 1 }
    for _, id in ipairs({ base.equipped.rig, base.equipped.backpack, base.equipped.safe }) do
        if id and id ~= "" then base.counts[id] = math.max(base.counts[id] or 0, 1) end
    end
    base.carry = { rig = {}, backpack = {}, pockets = {}, safe = {} }
    base.carryLayout = { rig = {}, backpack = {}, pockets = {}, safe = {} }
    return base
end

local function Run()
    Inventory.storageEnabled = false
    local base = BaseSnapshot()
    local okRestore = Inventory:Restore(base)
    if not okRestore then
        -- 断言脚本在独立沙箱里 require，拿到的模块实例常与游戏主流程不同，
        -- 这时 Restore 连全新快照也会失败。打印关键字段便于判断是夹具问题还是实例隔离。
        print("[许愿池验证] Restore 失败：version=" .. tostring(base.version)
            .. " footprint=" .. tostring(base.footprintVersion)
            .. " pocket=" .. tostring(base.pocketVersion)
            .. " safe=" .. tostring(base.defaultSafeVersion))
    end
    assert(okRestore, "测试账户初始化失败")

    -- 只有仓库中的物资可以投入：装备、未知物品、纯随身物资一律拒绝。
    assert(not Service.CanOffer("rig_light"), "装备被允许投入")
    assert(not Service.CanOffer("not_exists"), "未知物品被允许投入")
    local carried = Inventory:GetSnapshot()
    carried.counts.gold_ssd = 1
    -- 新账户默认没有背包；随身物资夹具必须先装上一只容量足够的背包，否则 Restore 校验失败。
    carried.counts.pack_field = math.max(carried.counts.pack_field or 0, 1)
    carried.equipped.backpack = "pack_field"
    carried.carry.backpack.gold_ssd = 1
    assert(Inventory:Restore(carried), "随身物资夹具初始化失败")
    assert(not Service.CanOffer("gold_ssd"), "随身物资被允许投入")

    -- 蓝色及以下八哥看不上：拒绝兑换，并返回"一文不值"语音；紫色及以上可以投入。
    assert(Inventory:Restore(BaseSnapshot()))
    for _, id in ipairs({ "green_mouse", "blue_relay" }) do
        local item = assert(Inventory:GetItem(id))
        assert(not Config.IsOfferableGrade(item.grade), "测试物资品质不应可投入：" .. id)
        local ok, _, voice = Service.CanOffer(id)
        assert(not ok and voice == "wish_worthless", "低品质物资没有返回'一文不值'语音：" .. id)
    end
    local rejected, _, rejectedVoice = Service.Offer("green_mouse")
    assert(not rejected and rejectedVoice == "wish_worthless", "低品质物资仍可兑换")
    assert(Inventory:GetWarehouseCount("green_mouse") == 2, "被拒绝的投入扣掉了物资")

    -- 紫色必须能投：门槛提升后玩家仓库最常见的可投档位。
    do
        local purpleItem = assert(Inventory:GetItem("purple_ssd"))
        assert(Config.IsOfferableGrade(purpleItem.grade), "紫色物资被错误排除")
        local purpleOk, purpleMessage = Service.CanOffer("purple_ssd")
        assert(purpleOk, "紫色物资被拒绝：" .. tostring(purpleMessage))
    end
    Service.ClearPending()
    assert(Inventory:Restore(BaseSnapshot()))

    -- 升值三档语音按奖品价值/投入价值划分。
    assert(Config.ResolveVoice("higher", 100, 140) == "wish_congrats", "小幅升值语音错误")
    assert(Config.ResolveVoice("higher", 100, 200) == "wish_rich", "中等升值语音错误")
    assert(Config.ResolveVoice("higher", 100, 500) == "wish_jackpot", "大幅升值语音错误")
    assert(Config.ResolveVoice("lower", 100, 60) == "wish_unlucky", "贬值语音错误")
    assert(Config.ResolveVoice("steal", 100, nil) == "wish_wait", "被叼走语音错误")

    assert(Inventory:Restore(BaseSnapshot()))
    local balance = Inventory:GetBalance()

    -- 三种结局各结算一次：被叼走减一件；兑换则是替换，
    -- 但奖励只进"待领取"，不会自动进仓库。
    for _, key in ipairs({ "higher", "lower", "steal" }) do
        local before = TotalMaterialCount()
        Service.ClearPending()
        ForceOutcome(key)
        local result = assert(Service.Offer("gold_ssd"))
        assert(result.outcome.key == key, "结算结局与请求不符：" .. key)
        if key == "steal" then
            assert(result.reward == nil, "被叼走却给出了物资")
            assert(result.pendingUid == nil, "被叼走却生成待领取奖品")
            assert(TotalMaterialCount() == before - 1, "被叼走后数量没有扣减")
        else
            assert(result.reward, "兑换结果缺少物资：" .. key)
            if key == "higher" then
                assert(result.reward.price > result.source.price, "升值给出了更便宜的物资")
            else
                assert(result.reward.price < result.source.price, "贬值给出了更贵的物资")
            end
            -- 关键：奖励不自动入库，仓库总件数应比投入前少 1。
            assert(TotalMaterialCount() == before - 1, "兑换所得直接进了仓库：" .. key)
            assert(result.pendingUid, "兑换所得没有生成待领取奖品")
            local pending = Service.GetPending()
            assert(#pending == 1 and pending[1].id == result.reward.id, "待领取奖品记录不正确")
        end
        assert(Inventory:GetBalance() == balance, "许愿改动了信用点余额")
    end

    -- 领取：只有手动收取才会进仓库，且重复领取被拒绝。
    Service.ClearPending()
    assert(Inventory:Restore(BaseSnapshot()))
    ForceOutcome("higher")
    local rewardResult = assert(Service.Offer("gold_ssd"))
    local rewardId = assert(rewardResult.reward).id
    local claimUid = assert(rewardResult.pendingUid)
    local beforeClaim = TotalMaterialCount()
    local claimedOk, claimedMessage = Service.Claim(claimUid)
    assert(claimedOk, "手动领取失败：" .. tostring(claimedMessage))
    assert(TotalMaterialCount() == beforeClaim + 1, "领取后仓库没有增加奖品")
    assert(Inventory:GetWarehouseCount(rewardId) >= 1, "奖品没有进入仓库")
    assert(#Service.GetPending() == 0, "领取后待领取记录没有清空")
    assert(not Service.Claim(claimUid), "同一件奖品被重复领取")

    -- 领取失败必须保留奖品：模拟仓库提交失败。
    Service.ClearPending()
    assert(Inventory:Restore(BaseSnapshot()))
    ForceOutcome("higher")
    local retryResult = assert(Service.Offer("gold_ssd"))
    local retryUid = assert(retryResult.pendingUid)
    Inventory.Commit = function() return false, "测试写入失败" end
    local claimFailed = Service.Claim(retryUid)
    Inventory.Commit = originalCommit
    assert(not claimFailed, "仓库写入失败仍领取成功")
    assert(#Service.GetPending() == 1, "领取失败后奖品丢失")

    -- 最贵物资升值没有候选，必须回退成贬值，不能凭空生成物资。
    -- 目录会新增更贵的物资，这里按当前目录动态取极值，避免断言随目录更新过期。
    local function ExtremeOfferable(mostExpensive)
        local bestId, bestPrice = nil, nil
        for _, item in ipairs(Inventory.Items) do
            if item.category == "material" and Config.IsOfferableGrade(item.grade) and item.price then
                local better = bestPrice == nil
                    or (mostExpensive and item.price > bestPrice)
                    or (not mostExpensive and item.price < bestPrice)
                if better then bestId, bestPrice = item.id, item.price end
            end
        end
        return bestId
    end
    local mostExpensiveId = assert(ExtremeOfferable(true), "目录里没有可投入物资")
    local cheapestId = assert(ExtremeOfferable(false), "目录里没有可投入物资")
    do
        Inventory:Restore(BaseSnapshot())
        local fixture = Inventory:GetSnapshot()
        fixture.counts[mostExpensiveId] = math.max(fixture.counts[mostExpensiveId] or 0, 1)
        fixture.counts[cheapestId] = math.max(fixture.counts[cheapestId] or 0, 1)
        assert(Inventory:Restore(fixture))
    end
    ForceOutcome("higher")
    local clampedHigh = assert(Service.Offer(mostExpensiveId))
    assert(clampedHigh.outcome.key == "lower" and clampedHigh.reward
        and clampedHigh.reward.price < clampedHigh.source.price, "最贵物资升值未回退为贬值")

    -- 最便宜物资贬值同理回退为升值。
    do
        local fixture = Inventory:GetSnapshot()
        fixture.counts[cheapestId] = math.max(fixture.counts[cheapestId] or 0, 1)
        assert(Inventory:Restore(fixture))
    end
    ForceOutcome("lower")
    local clampedLow = assert(Service.Offer(cheapestId))
    assert(clampedLow.outcome.key == "higher" and clampedLow.reward
        and clampedLow.reward.price > clampedLow.source.price, "最便宜物资贬值未回退为升值")

    -- 存档写入失败：整笔结算回滚，物资与仓库位置都不能变化。
    assert(Inventory:Restore(BaseSnapshot()))
    local beforeFail = TotalMaterialCount()
    local layoutBefore = Inventory:GetMaterialWarehouseLayout().gold_ssd
    Inventory.Commit = function() return false, "测试写入失败" end
    local failed, failureMessage = Service.Offer("gold_ssd")
    Inventory.Commit = originalCommit
    assert(not failed and type(failureMessage) == "string", "写入失败仍返回成功")
    assert(TotalMaterialCount() == beforeFail, "写入失败仍扣减了物资")
    local layoutAfter = Inventory:GetMaterialWarehouseLayout().gold_ssd
    assert(layoutBefore and layoutAfter and layoutBefore.column == layoutAfter.column
        and layoutBefore.row == layoutAfter.row, "写入失败改动了仓库摆放")

    -- 界面：部署页入口 → 左仓库 / 右许愿池 → 点选后点池子投入。
    local NicknameUI = require("NicknameUI")
    if NicknameUI.IsVisible() then NicknameUI.Hide() end
    local DeploymentUI = require("DeploymentUI")
    DeploymentUI.Show()
    Click("openWishPool")
    assert(Page.IsVisible(), "部署页入口没有打开许愿池")
    assert(not DeploymentUI.IsVisible(), "打开许愿池后部署页仍然可见")

    local w, h = UI.GetViewportSize()
    for _, id in ipairs({ "wishPoolScreen", "wishWarehouse", "wishWarehouseScroll", "wishPoolPanel",
        "wishPoolGrid", "wishPoolMyna", "wishPoolBack" }) do
        local r = Widget(id):GetAbsoluteLayout()
        assert(r.w > 0 and r.h > 0, "布局为空：" .. id)
        assert(r.x >= -1 and r.y >= -1 and r.x + r.w <= w + 2 and r.y + r.h <= h + 2, "超出屏幕：" .. id)
    end

    local warehouse = Widget("wishWarehouse"):GetAbsoluteLayout()
    local pool = Widget("wishPoolPanel"):GetAbsoluteLayout()
    assert(warehouse.x + warehouse.w <= pool.x + 1, "仓库与许愿池重叠")

    -- 许愿池网格 4×4：格子等大、不重叠、不越界。
    local poolCells = {}
    for row = 1, 4 do
        for column = 1, 4 do
            local found = UI.GetRoot():FindById("wishPoolCellBg" .. column .. "_" .. row)
            if found then poolCells[#poolCells + 1] = found end
        end
    end
    assert(#poolCells > 0, "许愿池没有渲染任何格子")
    local poolSide = poolCells[1]:GetAbsoluteLayout().w
    for index, cellWidget in ipairs(poolCells) do
        local cell = cellWidget:GetAbsoluteLayout()
        assert(math.abs(cell.w - poolSide) <= 1 and math.abs(cell.h - poolSide) <= 1,
            string.format("许愿池格子不是等大方格：%d", index))
        assert(cell.x >= pool.x - 1 and cell.y >= pool.y - 1, "池格超出许愿池：" .. index)
        assert(cell.x + cell.w <= pool.x + pool.w + 1 and cell.y + cell.h <= pool.y + pool.h + 1,
            "池格越过许愿池右/下边界：" .. index)
        for other = 1, index - 1 do
            local prev = poolCells[other]:GetAbsoluteLayout()
            local overlapX = math.min(cell.x + cell.w, prev.x + prev.w) - math.max(cell.x, prev.x)
            local overlapY = math.min(cell.y + cell.h, prev.y + prev.h) - math.max(cell.y, prev.y)
            assert(overlapX <= 1 or overlapY <= 1, "池格互相重叠：" .. index)
        end
    end

    -- 仓库复刻交易行物资仓库：12 列真实占格，卡片宽度 = 占格数 × 格子 − 4。
    local warehouseCell = Widget("wishWarehouseCell_1_1"):GetAbsoluteLayout()
    local warehouseColumns = 0
    while UI.GetRoot():FindById("wishWarehouseCell_" .. (warehouseColumns + 1) .. "_1") do
        warehouseColumns = warehouseColumns + 1
    end
    assert(warehouseColumns == 12, "仓库不是 12 列：" .. warehouseColumns)

    -- 拖拽投入：3×3 的红色大件必须按真实占格铺开，而不是缩成 1 格。
    local bigCard = UI.GetRoot():FindById("wishCard_red_radar")
    assert(bigCard, "仓库没有 3×3 物资卡")
    local bigW, bigH = Inventory:GetMaterialFootprint("red_radar")
    assert(bigW >= 2 and bigH >= 2, "测试物资不是多格大件")
    local bigLayout = bigCard:GetAbsoluteLayout()
    assert(math.abs(bigLayout.w - (bigW * warehouseCell.w - 4)) <= 3,
        "仓库大件没有按真实占格渲染：" .. bigLayout.w .. " vs " .. (bigW * warehouseCell.w - 4))
    assert(math.abs(bigLayout.h - (bigH * warehouseCell.h - 4)) <= 3,
        "仓库大件高度没有按真实占格渲染：" .. bigLayout.h .. " vs " .. (bigH * warehouseCell.h - 4))

    -- 界面流程前先固定结算为"升值"，避免随机抽到被叼走导致没有奖品可拖。
    ForceOutcome("higher")
    Service.ClearPending()
    local beforeUiOffer = TotalMaterialCount()
    local target = poolCells[1]:GetAbsoluteLayoutForHitTest()
    local scale = UI.GetScale()
    local bigBefore = Inventory:GetWarehouseCount("red_radar")
    TouchDrag(31, bigLayout.x + bigLayout.w / 2, bigLayout.y + bigLayout.h / 2,
        target.x + target.w / 2, target.y + target.h / 2)
    Page.Update(0.016)
    assert(Inventory:GetWarehouseCount("red_radar") == bigBefore - 1, "拖到许愿池没有扣掉大件物资")

    -- 找到刚投入的实例：占格必须与目录定义一致（旋转时宽高互换）。
    local poolItem = nil
    for uid = 1, 8 do
        local candidate = UI.GetRoot():FindById("wishPoolItem" .. uid)
        if candidate then poolItem = candidate break end
    end
    assert(poolItem, "投入后许愿池没有出现物资卡")
    local placed = poolItem:GetAbsoluteLayout()
    -- 占位框仍按原物资真实占格铺开（旋转时宽高互换），不能缩成一个格子。
    local cellSide = target.w
    local expectedArea = bigW * bigH * cellSide * cellSide
    assert(math.abs(placed.w * placed.h - expectedArea) <= expectedArea * 0.15,
        string.format("许愿池占位框占格不对：%dx%d，期望约 %d", placed.w, placed.h, expectedArea))

    -- 兑换中：投入的物资必须已经从格子里消失，只剩占位框。
    local sawRolling = false
    for _, child in ipairs(poolItem:GetChildren()) do
        if child.GetText and child:GetText() == "兑换中…" then sawRolling = true end
    end
    assert(sawRolling, "目标格没有进入兑换状态")
    local stillShowsSource = false
    for _, child in ipairs(poolItem:GetChildren()) do
        local image = child.props and child.props.backgroundImage
        if type(image) == "string" and image ~= "" then stillShowsSource = true end
    end
    assert(not stillShowsSource, "被投入的物资仍显示在许愿池格子里，应当已经消失")

    -- 兑换计时结束后，格子必须显示"兑换后的物资"，而不是继续显示投入的那件。
    for _ = 1, math.ceil(Config.RollSeconds / 0.1) + 3 do Page.Update(0.1) end
    local pending = Service.GetPending()
    assert(#pending >= 1, "兑换结束后没有待领取奖品")
    local expectedImage = Inventory:GetItem(pending[1].id).image
    -- 卡片上不再有"拖回仓库"角标，直接找那张显示兑换所得图标的卡。
    local revealedUid, revealedImage = nil, nil
    for uid = 1, 8 do
        local candidate = UI.GetRoot():FindById("wishPoolItem" .. uid)
        if candidate then
            for _, child in ipairs(candidate:GetChildren()) do
                local image = child.props and child.props.backgroundImage
                if type(image) == "string" and image == expectedImage then
                    revealedUid, revealedImage = uid, image
                end
            end
        end
    end
    assert(revealedUid, "许愿池没有显示兑换后的物资")
    assert(revealedImage == expectedImage,
        "许愿池格子显示的不是兑换后的物资：" .. tostring(revealedImage) .. " vs " .. tostring(expectedImage))
    -- 关键：没有自动入库，仓库件数仍比投入前少 1。
    assert(TotalMaterialCount() == beforeUiOffer, "兑换所得自动进了仓库，应等待玩家拖回")

    -- 把奖品从许愿池拖回左侧仓库，才会真正入库。
    local prizeCard = UI.GetRoot():FindById("wishPoolItem" .. revealedUid)
    local prizeLayout = prizeCard:GetAbsoluteLayoutForHitTest()
    local warehouseTarget = Widget("wishWarehouseScroll"):GetAbsoluteLayoutForHitTest()
    local dropX = (warehouseTarget.x + math.min(warehouseTarget.w - 8, 40)) * scale
    local dropY = (warehouseTarget.y + math.min(warehouseTarget.h - 8, 40)) * scale
    -- 许愿池奖品卡不可滚动，按下即拖，无需长按。
    local prizeStartX, prizeStartY = prizeLayout.x + prizeLayout.w / 2, prizeLayout.y + prizeLayout.h / 2
    local dropLocalX, dropLocalY = dropX / scale, dropY / scale
    UI.HandleTouchBegin(41, prizeStartX * scale, prizeStartY * scale, 1)
    UI.HandleTouchMove(41, (prizeStartX + dropLocalX) / 2 * scale, (prizeStartY + dropLocalY) / 2 * scale, 1)
    UI.HandleTouchMove(41, dropX, dropY, 1)
    UI.HandleTouchEnd(41, dropX, dropY)
    Page.Update(0.016)
    assert(TotalMaterialCount() == beforeUiOffer + 1, "把奖品拖回仓库后没有入库")

    -- 空选状态直接点网格不消耗任何物资。
    local emptyCount = TotalMaterialCount()
    Click("wishPoolGrid")
    assert(TotalMaterialCount() == emptyCount, "空选状态点击许愿池仍消耗物资")

    -- 一次只能放一件：池里还有奖品时，再放入必须被拒绝。
    ForceOutcome("higher")
    Page.Offer("gold_ssd", 1, 1)
    local pendingAfterFirst = #Service.GetPending()
    local afterFirst = TotalMaterialCount()
    Page.Offer("red_sensor", 1, 1)
    assert(#Service.GetPending() == pendingAfterFirst, "池里已有物资时仍允许再放一件")
    assert(TotalMaterialCount() == afterFirst, "被拒绝的投放仍然扣掉了物资")
    -- 让这一件走完流程并领回仓库，恢复可投放状态。
    for _ = 1, math.ceil(Config.RollSeconds / 0.1) + 3 do Page.Update(0.1) end
    local pendingList = Service.GetPending()
    if #pendingList > 0 then
        local ok = Service.Claim(pendingList[#pendingList].uid)
        assert(ok, "收尾领取失败")
    end
    Service.ClearPending()
    Page.RefreshPool()
    Page.RefreshWarehouse()

    -- 仓库内拖动整理：把一件物资拖到另一个空位，坐标应被保存且总数不变。
    local moveId = nil
    local moveCard = nil
    for _, item in ipairs(Inventory.Items) do
        if item.category == "material" then
            local candidate = UI.GetRoot():FindById("wishCard_" .. item.id)
            if candidate and Inventory:GetWarehouseCount(item.id) > 0 then
                moveId, moveCard = item.id, candidate
                break
            end
        end
    end
    assert(moveId and moveCard, "仓库里没有可拖动整理的物资")
    local beforeLayout = Inventory:GetMaterialWarehouseLayout()[moveId]
    assert(beforeLayout, "物资缺少仓库坐标")
    local beforeTotal = TotalMaterialCount()
    local moveLayout = moveCard:GetAbsoluteLayoutForHitTest()
    -- 拖到当前卡片右下方两格处，找一块空白区域。
    local targetX = moveLayout.x + moveLayout.w + warehouseCell.w * 1.5
    local targetY = moveLayout.y + moveLayout.h + warehouseCell.h * 1.5
    TouchDrag(51, moveLayout.x + moveLayout.w / 2, moveLayout.y + moveLayout.h / 2, targetX, targetY)
    Page.Update(0.016)
    local afterLayout = Inventory:GetMaterialWarehouseLayout()[moveId]
    assert(afterLayout, "整理后物资丢失了仓库坐标")
    assert(TotalMaterialCount() == beforeTotal, "仓库内整理改变了物资总数")
    assert(afterLayout.column ~= beforeLayout.column or afterLayout.row ~= beforeLayout.row,
        "仓库内拖动没有改变摆放位置")
    assert(afterLayout.column >= 1 and afterLayout.row >= 1, "整理后坐标越界")

    -- 过期坐标：物资彻底离开仓库后，旧位置必须立刻可放，不能因为残留坐标被判红。
    do
        local probe = Inventory.New(0)
        local fixture = probe:GetSnapshot()
        fixture.counts.gold, fixture.materialWarehouseLayout.gold = 2, { column = 1, row = 1, rotated = false }
        assert(probe:Restore(fixture))
        assert(probe:CanPlaceMaterialWarehouseItem("gold", 3, 1, false), "两格金条在空位放不下")
        -- 把金条全部移出仓库后，原位置必须重新可用。
        assert(probe:MoveMaterial("gold", "warehouse", "pockets"))
        assert(probe:GetWarehouseCount("gold") == 0)
        assert(probe:CanPlaceMaterialWarehouseItem("gold", 1, 1, false) or probe:GetItem("gold") ~= nil,
            "离开仓库后查询不应崩溃")
        -- 换一件物资验证原位置确实空出来了。
        local snapshot = probe:GetSnapshot()
        snapshot.counts.red_radar = 1
        assert(probe:Restore(snapshot))
        assert(probe:CanPlaceMaterialWarehouseItem("red_radar", 1, 1, false),
            "物资离开仓库后旧坐标仍在占格，空位被误判放不下")
        print("[许愿池验证] 仓库过期坐标不再占格通过")
    end

    -- 用一件非正方形物资，先摆成旋转态，再拖到一块足够大的空白区域。
    local rotatedId, rotatedCard = nil, nil
    for _, item in ipairs(Inventory.Items) do
        if item.category == "material" and Inventory:GetWarehouseCount(item.id) > 0 then
            local fw, fh = Inventory:GetMaterialFootprint(item.id)
            local card = UI.GetRoot():FindById("wishCard_" .. item.id)
            if card and fw ~= fh and card.props.warehouseRotated == true then
                rotatedId, rotatedCard = item.id, card
                break
            end
        end
    end
    if rotatedId and rotatedCard then
        local layoutBefore = Inventory:GetMaterialWarehouseLayout()[rotatedId]
        local r = rotatedCard:GetAbsoluteLayoutForHitTest()
        -- 抓在旋转卡片的右下角附近：偏移量最大，最容易越界触发吸附。
        local grabX, grabY = r.x + r.w * 0.85, r.y + r.h * 0.85
        -- 目标贴近仓库右下边界：与整备一致的吸附逻辑应把落点向内收，而不是判红。
        local grid = UI.GetRoot():FindById("wishWarehouseGrid")
        local targetX, targetY = grabX + warehouseCell.w * 2, grabY + warehouseCell.h * 2
        if grid then
            local g = grid:GetAbsoluteLayoutForHitTest()
            targetX = math.min(targetX, g.x + g.w - warehouseCell.w * 0.5)
            targetY = math.min(targetY, g.y + g.h - warehouseCell.h * 0.5)
        end
        TouchDrag(52, grabX, grabY, targetX, targetY)
        Page.Update(0.016)
        local layoutAfter = Inventory:GetMaterialWarehouseLayout()[rotatedId]
        assert(layoutAfter, "旋转卡片整理后丢失坐标")
        assert(layoutAfter.column >= 1 and layoutAfter.row >= 1, "旋转整理后坐标越界")
        assert(layoutAfter.column ~= layoutBefore.column or layoutAfter.row ~= layoutBefore.row,
            "旋转卡片拖到空白处被判为放不下")
        print("[许愿池验证] 旋转卡片拖拽落点换算通过")
    end

    -- 在空格处抓多格物资：落点必须按真实格子边界换算，而不是按卡片宽比例。
    -- 卡片宽是「格子数×格子−2」，按比例折算会在格子分界线附近差一格，表现为"有空间却放不下"。
    do
        local cellW = warehouseCell.w
        local multiId, multiCard = nil, nil
        for _, item in ipairs(Inventory.Items) do
            if item.category == "material" and Inventory:GetWarehouseCount(item.id) > 0 then
                local fw, fh = Inventory:GetMaterialFootprint(item.id)
                local card = UI.GetRoot():FindById("wishCard_" .. item.id)
                if card and (fw > 1 or fh > 1) then multiId, multiCard = item.id, card; break end
            end
        end
        if multiId and multiCard then
            local r = multiCard:GetAbsoluteLayoutForHitTest()
            -- 抓在第二格分界线后 1px：旧实现会算成第三格，落点整体偏一格。
            local grabX = r.x + cellW + 1
            local grabY = r.y + 1
            local targetX, targetY = grabX + cellW * 3, grabY + cellW * 3
            UI.HandleTouchBegin(53, grabX * scale, grabY * scale, 1)
            -- 仓库卡要长按才升级为拖拽，先原地按住若干帧。
            for _ = 1, math.ceil(0.3 * 60) do Page.Update(1 / 60) end
            UI.HandleTouchMove(53, (grabX + targetX) / 2 * scale, (grabY + targetY) / 2 * scale, 1)
            UI.HandleTouchMove(53, targetX * scale, targetY * scale, 1)
            -- 拖拽中幽灵图必须贴在指针附近；坐标基准不一致时它会飞到面板外。
            local ghost = UI.GetRoot():FindById("wishPoolGhost")
            if ghost and ghost:IsVisible() then
                local g = ghost:GetAbsoluteLayoutForHitTest()
                assert(math.abs(g.x - targetX) <= cellW * 2 and math.abs(g.y - targetY) <= cellW * 2,
                    string.format("幽灵图脱离指针：幽灵(%.0f,%.0f) 指针(%.0f,%.0f)",
                        g.x, g.y, targetX, targetY))
            end
            UI.HandleTouchEnd(53, targetX * scale, targetY * scale)
            Page.Update(0.016)
            local moved = Inventory:GetMaterialWarehouseLayout()[multiId]
            assert(moved and moved.column >= 1 and moved.row >= 1, "多格物资落点换算后坐标非法")
            print("[许愿池验证] 多格物资格子边界抓取不偏移通过")
        end
    end

    -- 仓库可滚动时，手指从物资卡上轻扫必须滚动列表，不能把物资拖走。
    -- 回归：卡片 OnPanStart 抢手势 + GuardScroll 见按下即拦截，会让整片仓库无法滑动；
    -- 仓库铺满物资时整片区域都是卡片，玩家会以为「根本滑不动」。
    do
        local scroll = Widget("wishWarehouseScroll") --[[@as ScrollView]]
        local grid = Widget("wishWarehouseGrid")
        -- 先把列表滚到有可滚动余量的位置，确保这组用例真的在验证滚动；
        -- 内容不足一屏时直接跳过，避免给出无意义的通过。
        local function Scrollable()
            local view, content = scroll:GetAbsoluteLayoutForHitTest(), grid:GetAbsoluteLayoutForHitTest()
            return content.h > view.h + 1
        end
        if Scrollable() then
            scroll:ScrollToTop()
            UI.Layout()
            -- 从一张真实物资卡上起手：整片仓库都是卡片时正是玩家点不到空白的地方。
            local card = nil
            for _, entry in ipairs(Inventory.Items) do
                local found = UI.GetRoot():FindById("wishCard_" .. entry.id)
                if found and found:IsVisible() then card = found break end
            end
            assert(card, "仓库里没有可见物资卡")
            local r = card:GetAbsoluteLayoutForHitTest()
            local startX, startY = r.x + r.w / 2, r.y + r.h / 2
            local before = Inventory:GetMaterialWarehouseLayout()
            local scrollBefore = select(2, scroll:GetScroll())
            UI.HandleTouchBegin(61, startX * scale, startY * scale, 1)
            UI.HandleTouchMove(61, startX * scale, (startY - 12) * scale, 1)
            UI.HandleTouchMove(61, startX * scale, (startY - 40) * scale, 1)
            UI.HandleTouchEnd(61, startX * scale, (startY - 40) * scale)
            Page.Update(0.016)
            local scrollAfter = select(2, scroll:GetScroll())
            assert(scrollAfter > scrollBefore + 1, "在物资卡上轻扫没有滚动仓库")
            local after = Inventory:GetMaterialWarehouseLayout()
            for id, position in pairs(before) do
                local now = after[id]
                assert(now and now.column == position.column and now.row == position.row,
                    "轻扫滚动时物资被拖动了：" .. id)
            end
            scroll:ScrollToTop()
            UI.Layout()
            print("[许愿池验证] 仓库可滚动时轻扫只滚动不拖物资通过")
        else
            print("[许愿池验证] 仓库内容不足一屏，跳过轻扫滚动用例")
        end
    end

    -- 被叼走的大件留下的 ✕ 标记不得让下一件奖品落进它的格子，标记本身也必须按时清掉。
    -- 回归：标记曾靠一个全局定时器清理，连续被叼走时后一批会覆盖前一批，先前的 ✕ 永久
    -- 残留；且标记被当作空格参与落位，奖品会被排进标记下面，点击/拖拽都取不出来。
    do
        local function CardList()
            UI.Layout()
            local grid = Widget("wishPoolGrid")
            local g = grid:GetAbsoluteLayoutForHitTest()
            local unit = g.w / 4
            local list = {}
            for _, child in ipairs(grid:GetRenderChildren()) do
                local id = child.props and child.props.id
                if id and id:find("^wishPoolItem") then
                    local r = child:GetAbsoluteLayoutForHitTest()
                    local mark = false
                    for _, grandchild in ipairs(child:GetChildren()) do
                        if grandchild.GetText and grandchild:GetText() == "被叼走" then mark = true end
                    end
                    list[#list + 1] = {
                        id = id, mark = mark, z = child.props.zIndex or 0,
                        column = math.floor((r.x - g.x) / unit + 0.5) + 1,
                        row = math.floor((r.y - g.y) / unit + 0.5) + 1,
                        width = math.floor((r.w + 1) / unit + 0.5),
                        height = math.floor((r.h + 1) / unit + 0.5),
                    }
                end
            end
            return list
        end
        local function Overlap(a, b)
            return a.column < b.column + b.width and b.column < a.column + a.width
                and a.row < b.row + b.height and b.row < a.row + a.height
        end
        -- 大件被叼走后立刻再投一件，奖品不得与仍显示的 ✕ 标记重叠。
        assert(Inventory:Restore(BaseSnapshot()))
        Service.ClearPending()
        ForceOutcome("steal")
        Page.Offer("red_radar", 1, 1)  -- 3×3
        for _ = 1, math.ceil(Config.RollSeconds / 0.1) + 2 do Page.Update(0.1) end
        ForceOutcome("higher")
        Page.Offer("gold_ssd", 1, 1)
        for _ = 1, math.ceil(Config.RollSeconds / 0.1) + 2 do Page.Update(0.1) end
        local marks, prizes = 0, 0
        for _, card in ipairs(CardList()) do
            if card.mark then marks = marks + 1 else prizes = prizes + 1 end
        end
        assert(marks >= 1 and prizes >= 1, "夹具没有形成「✕ 标记 + 奖品」并存：" .. marks .. "/" .. prizes)
        local list = CardList()
        for _, prize in ipairs(list) do
            if not prize.mark then
                for _, mark in ipairs(list) do
                    if mark.mark then
                        assert(not Overlap(prize, mark),
                            string.format("奖品 %s 落进了 ✕ 标记 %s 里", prize.id, mark.id))
                    end
                end
                assert(prize.z > 1, "奖品卡层级没有高于 ✕ 标记：" .. prize.z)
            end
        end

        -- 标记到期后必须全部清掉，奖品留在网格里并能被点中。
        for _ = 1, math.ceil(Config.StolenDisplaySeconds / 0.1) + 5 do Page.Update(0.1) end
        local after = CardList()
        local leftMarks, prize = 0, nil
        for _, card in ipairs(after) do
            if card.mark then leftMarks = leftMarks + 1 else prize = card end
        end
        assert(leftMarks == 0, "✕ 标记到点后仍有残留：" .. leftMarks)
        assert(prize, "标记清空后奖品卡不见了")
        local card = Widget("wishPoolGrid"):FindById(prize.id)
        local rect = card:GetAbsoluteLayoutForHitTest()
        local hit = UI.FindWidgetAt(rect.x + rect.w / 2, rect.y + rect.h / 2)
        assert(hit and hit.props.id == prize.id,
            "奖品卡被遮挡，点不到：" .. tostring(hit and hit.props.id))

        -- 连续两次被叼走：两个标记各自计时，不能有任何一个永久残留。
        assert(Inventory:Restore(BaseSnapshot()))
        Service.ClearPending()
        ForceOutcome("steal")
        Page.Offer("red_sensor", 1, 1)
        for _ = 1, math.ceil(Config.RollSeconds / 0.1) + 2 do Page.Update(0.1) end
        Page.Offer("red_radar", 1, 1)
        for _ = 1, math.ceil(Config.RollSeconds / 0.1) + 2 do Page.Update(0.1) end
        for _ = 1, math.ceil(Config.StolenDisplaySeconds / 0.1) + 5 do Page.Update(0.1) end
        local lingering = 0
        for _, card in ipairs(CardList()) do if card.mark then lingering = lingering + 1 end end
        assert(lingering == 0, "连续被叼走后 ✕ 标记残留：" .. lingering)
        print("[许愿池验证] 被叼走标记不占用奖品落点、到点清理通过")
    end

    -- 盈亏表：每投一件记一条单次盈亏，本局总盈亏 = 各条之和；每次进入页面开新局。
    do
        local Ledger = require("WishPoolLedger")
        Ledger.Clear()
        assert(Inventory:Restore(BaseSnapshot()))
        Service.ClearPending()
        -- 关掉再打开：点进许愿池就应开一局新的。
        Page.Hide()
        Page.Show()
        assert(Ledger.CurrentRound(), "进入许愿池没有开新局")
        assert(#Ledger.Entries() == 0, "新局一开始就有条目")
        local zero = Ledger.Summary()
        assert(zero.net == 0 and zero.invested == 0 and zero.plays == 0, "新局统计不为零")

        -- 升值、贬值、叼走各记一笔，逐条核对单次盈亏。
        -- Page.Offer 内部已经调用 Service.Offer，这里不能再重复结算一次。
        local cases = {
            { key = "higher", id = "gold_ssd" },
            { key = "lower", id = "red_laptop" },
            { key = "steal", id = "red_sensor" },
        }
        local expectedNet, expectedInvested, expectedReturned = 0, 0, 0
        for _, case in ipairs(cases) do
            ForceOutcome(case.key)
            Service.ClearPending()
            -- 每笔都补足库存，避免上一笔把物资投空。
            local fixture = Inventory:GetSnapshot()
            fixture.counts[case.id] = 2
            assert(Inventory:Restore(fixture))
            local before = #Ledger.Entries()
            Page.Offer(case.id, 1, 1)
            assert(#Ledger.Entries() == before + 1, "投入没有记账：" .. case.id)
            -- 揭晓前不该标记已结算，总盈亏也不能提前变化。
            local pendingEntry = Ledger.Entries()[#Ledger.Entries()]
            assert(not pendingEntry.settled, "投入瞬间就被标记为已揭晓")
            assert(Ledger.Summary().plays <= before, "未揭晓时次数提前增加")
            for _ = 1, math.ceil(Config.RollSeconds / 0.1) + 3 do Page.Update(0.1) end
            local entry = nil
            for _, candidate in ipairs(Ledger.Entries()) do
                if candidate.sourceId == case.id then entry = candidate end
            end
            assert(entry and entry.settled, "揭晓后条目仍未结算：" .. case.id)
            expectedInvested = expectedInvested + entry.sourcePrice
            expectedReturned = expectedReturned + entry.rewardPrice
            expectedNet = expectedReturned - expectedInvested
            assert(entry.outcome == case.key, "账本结局与预期不符：" .. case.id)
            -- 收走许愿池里的奖品，让下一笔能继续投放。
            local prize = Service.GetPending()
            for _, pending in ipairs(prize) do Service.Claim(pending.uid) end
            Page.RefreshPool()
            Page.Update(0.016)
        end

        local summary = Ledger.Summary()
        assert(summary.invested == expectedInvested,
            string.format("本局投入累计不对：%d vs %d", summary.invested, expectedInvested))
        assert(summary.returned == expectedReturned,
            string.format("本局回收累计不对：%d vs %d", summary.returned, expectedReturned))
        assert(summary.net == expectedNet, string.format("本局总盈亏不对：%d vs %d", summary.net, expectedNet))
        assert(summary.plays == #cases, "已结算次数不对：" .. summary.plays)
        assert(summary.steals == 1, "被叼走次数不对：" .. summary.steals)

        -- 界面必须把总盈亏显示出来，且与账本一致。
        local netLabel = Widget("wishPoolLedgerNet")
        assert(netLabel:GetText() ~= "", "总盈亏条没有显示数值")
        local signed = (expectedNet > 0 and "+" or expectedNet < 0 and "-" or "")
        assert(netLabel:GetText() == signed .. Money.FormatMoney(math.abs(expectedNet)),
            "总盈亏条与账本不一致：" .. netLabel:GetText())

        -- 明细抽屉：打开后逐条列出本局投放，关闭按钮能收起。
        Click("wishPoolLedgerOpen")
        local overlay = Widget("wishPoolLedgerOverlay")
        assert(overlay:IsVisible(), "点明细没有打开抽屉")
        for _, entry in ipairs(Ledger.Entries()) do
            assert(UI.GetRoot():FindById("wishLedgerRow" .. entry.seq), "明细缺少条目：" .. entry.seq)
        end
        Click("wishPoolLedgerClose")
        assert(not overlay:IsVisible(), "关闭按钮没有收起抽屉")

        -- ESC 只关抽屉，不离开许愿池。
        Click("wishPoolLedgerOpen")
        assert(overlay:IsVisible(), "再次打开抽屉失败")
        Page.HandleKey(KEY_ESCAPE)
        assert(not overlay:IsVisible() and Page.IsVisible(), "ESC 应只关抽屉，不离开许愿池")

        -- 关掉再进：历史里应能看到上一局，且新局从零开始。
        local finishedId = summary.id
        Page.Hide()
        Page.Show()
        local round2 = assert(Ledger.CurrentRound(), "重进没有开新局")
        assert(round2.id ~= finishedId, "重进复用了上一局的编号")
        assert(#Ledger.Entries() == 0, "新局沿用了上一局的条目")
        assert(Ledger.Summary().net == 0, "新局总盈亏不是 0")
        local foundHistory = false
        for _, round in ipairs(Ledger.History()) do
            if round.id == finishedId then foundHistory = true end
        end
        assert(foundHistory, "历史里找不到刚结束的那一局")

        -- 一局都没投放就关掉：不该在历史里留下空记录。
        local historyCount = #Ledger.History()
        Page.Hide()
        assert(#Ledger.History() == historyCount, "空局被写进了历史")

        -- 清空后账本与界面都回到零，不影响后续用例。
        Ledger.Clear()
        assert(#Ledger.Rounds() == 0, "Clear 没有清空账本")
        print("[许愿池验证] 盈亏表总盈亏、单次盈亏、跨局隔离与持久化通过")
    end

    Page.HandleKey(KEY_ESCAPE)
    assert(not Page.IsVisible() and DeploymentUI.IsVisible(), "返回键没有回到部署页")
    print("[许愿池验证] 结局守恒、升降回退、写入失败回滚、真实占格、手动领取与仓库整理全部通过")
end

local function Restore()
    Config.RollOutcome = originalRoll
    Inventory:Restore(saved)
    Inventory.storageEnabled = storage
    Page.Hide()
end

-- 断言脚本在独立沙箱里 require，拿到的 ResourcePreloader 与游戏主流程不是同一实例
-- （实测 state 恒为 idle、total=0），因此不能用 IsReady() 判断预热是否完成。
-- 改为按帧数等待：主流程的预热日志实测约 205 帧完成，这里留足余量。
local START_FRAME = 200
local READY_DEADLINE = 900

local function Wait(frame)
    if frame > START_FRAME + 6000 then
        V.assert(false, "许愿池验证未能在帧预算内执行：" .. tostring(frame))
        V.finish()
        return
    end
    V.atFrame(frame, function()
        if not Preloader.IsReady() and frame < START_FRAME + READY_DEADLINE then
            Wait(frame + 40)
            return
        end
        local ok, reason = pcall(Run)
        Restore()
        if not ok then
            -- atFrame 回调里直接 error 会被引擎吞掉，断言数一直是 0；显式记一条失败。
            print("[许愿池验证] 失败：" .. tostring(reason))
            V.assert(false, tostring(reason))
            V.finish()
            return
        end
        V.finish()
    end)
end
Wait(200)
