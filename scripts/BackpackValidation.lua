-- 仅通过 -validate-test 加载：15 款背包（含 2 款看广告获得的红级背包）的容量、图资源、交易、装配及旧存档兼容。
local UI = require("urhox-libs/UI")
local Inventory = require("TradeInventory")
local Catalog = require("BackpackCatalog")
local Trade = require("TradeUI")
local Loadout = require("LoadoutUI")
local Deployment = require("DeploymentUI")
local Preloader = require("ResourcePreloader")
---@type {atFrame: fun(frame: integer, callback: function), finish: fun()}
local V = _G["V"]
local saved, storage = Inventory:GetSnapshot(), Inventory.storageEnabled
local expected = {
    -- 红级背包排在最前，作为顶级商品展示。
    { "redex85", "REX-85 重型登山包", 85, 1600000 },
    { "redex90", "REX-90 远征背包", 90, 1900000 },
    { "white80", "白色重型登山包", 80, 1150000 },
    { "heavy", "重型登山包", 40, 691412 }, { "gt5", "GT5野战背包", 30, 180000 },
    { "d3", "D3战术登山包", 28, 102850 }, { "hls2", "HLS-2重型背包", 28, 102990 },
    { "als", "ALS背负系统", 28, 77910 }, { "survival", "生存战术背包", 28, 64450 },
    { "gt1", "GT1户外登山包", 25, 57750 }, { "d2", "D2战术登山包", 24, 59040 },
    { "hiking", "野战徒步背包", 24, 42690 }, { "map", "MAP侦察背包", 24, 41898 },
    { "jungle", "雨林猎手背包", 21, 23940 }, { "ga", "GA野战背包", 20, 24000 },
}

local function Equal(a, b)
    if type(a) ~= type(b) then return false end
    if type(a) ~= "table" then return a == b end
    for key, value in pairs(a) do if not Equal(value, b[key]) then return false end end
    for key in pairs(b) do if a[key] == nil then return false end end
    return true
end

local function Widget(id)
    local widget = UI.GetRoot():FindById(id)
    assert(widget, "缺少控件：" .. id)
    return widget
end

local function Click(id)
    UI.Layout()
    local r = Widget(id):GetAbsoluteLayoutForHitTest()
    local scale = UI.GetScale()
    assert(r.w > 0 and r.h > 0, "点击区域为空：" .. id)
    local x, y = (r.x + r.w / 2) * scale, (r.y + r.h / 2) * scale
    UI.HandleTouchBegin(9, x, y, 1); UI.HandleTouchEnd(9, x, y)
end

local function CountCells(widget, prefix)
    ---@type number
    local count = widget.props.id and widget.props.id:find(prefix, 1, true) == 1 and 1 or 0
    for _, child in ipairs(widget:GetChildren()) do count = count + CountCells(child, prefix) end
    return count
end

local function HasImage(widget, path)
    if widget.props.backgroundImage == path then return true end
    for _, child in ipairs(widget:GetChildren()) do if HasImage(child, path) then return true end end
    return false
end

local function CheckData()
    assert(#Catalog.Items == 15, "背包型号数不是 15")
    local seen = {}
    for index, spec in ipairs(expected) do
        local item = Catalog.Items[index]
        assert(item.id == "pack_" .. spec[1] and item.name == spec[2]
            and item.slots == spec[3] and item.price == spec[4], "型号数据不符：" .. item.id)
        assert(not seen[item.id] and item.category == "backpack")
        seen[item.id] = true
        -- REX-85 / REX-90 改为看广告获得：不可用信用点购买，且必须走广告解锁（限时 24 小时）。
        if item.id == "pack_redex85" or item.id == "pack_redex90" then
            assert(item.adUnlock == true and item.purchasable == false, "红级背包未改为看广告获得：" .. item.id)
            assert(item.adSeconds == 86400, "红级背包未设置 24 小时有效期：" .. item.id)
            local paid = Inventory.New(item.price)
            assert(not paid:Buy(item.id, 1) and paid:GetCount(item.id) == 0, "红级背包仍可用信用点购买：" .. item.id)
            assert(paid:GrantAdReward(item.id) and paid:GetCount(item.id) == 1
                and paid:IsAdUnlocked(item.id), "红级背包广告解锁失败：" .. item.id)
            -- 到手即开始计时：到期前仍有效，到点自动回收。
            local expiry = paid:GetAdExpiry(item.id)
            local remaining = paid:GetAdRemaining(item.id)
            assert(expiry > 0 and remaining ~= nil and remaining > 86390 and remaining <= 86400,
                "红级背包到手后未开始 24 小时计时：" .. item.id)
            assert(paid:EnsureAdRewards(expiry - 1) and paid:GetCount(item.id) == 1, "未到期就回收了红级背包：" .. item.id)
            assert(paid:EnsureAdRewards(expiry) and paid:GetCount(item.id) == 0
                and not paid:IsAdUnlocked(item.id), "红级背包到期后未回收：" .. item.id)
        else
            assert(item.purchasable ~= false and not item.adUnlock, "普通背包不应走广告解锁：" .. item.id)
        end
        assert(item.image == "image/loadout/backpacks/" .. spec[1] .. ".png")
        local texture = cache:GetResource("Texture2D", item.image)
        assert(texture and texture:GetWidth() == 256 and texture:GetHeight() == 256, "本地图资源无效：" .. item.id)
        local cells, area = {}, 0
        assert(item.compartments, "缺少容量分区：" .. item.id)
        for _, bag in ipairs(item.compartments or {}) do
            for _, value in ipairs({ bag.column, bag.row, bag.width, bag.height }) do
                assert(value >= 1 and value == math.floor(value), "非整数袋区：" .. item.id)
            end
            area = area + bag.width * bag.height
            for row = bag.row, bag.row + bag.height - 1 do
                for column = bag.column, bag.column + bag.width - 1 do
                    local key = row .. ":" .. column
                    assert(not cells[key], "袋区重叠：" .. item.id); cells[key] = true
                end
            end
        end
        local test = Inventory.New(item.price)
        if item.adUnlock then
            assert(test:GrantAdReward(item.id), "看广告获得背包失败：" .. item.id)
        else
            assert(test:Buy(item.id, 1) and test:GetBalance() == 0, "购买背包失败：" .. item.id)
        end
        assert(test:GetCount(item.id) == 1)
        assert(test:GetEquipped("backpack").id == item.id and test:GetContainerCapacity("backpack") == area
            and area == item.slots, "有效格数与标注不一致：" .. item.id)
        local fixture = test:GetSnapshot()
        local maxGold = math.floor(item.slots / 2)
        -- 80 格新包需要 40 根金条才能填满，仓库备货跟着容量走，不能写死 22。
        fixture.counts.gold = math.max(22, maxGold)
        assert(test:Restore(fixture))
        for copy = 1, maxGold do assert(test:MoveMaterial("gold", "warehouse", "backpack"), "容量不足：" .. item.id) end
        local before = test:GetSnapshot()
        assert(not test:MoveMaterial("gold", "warehouse", "backpack") and Equal(test:GetSnapshot(), before),
            "满包继续装入或失败修改账户：" .. item.id)
        assert(test:Unequip("backpack") and test:GetWarehouseCount("gold") == math.max(22, maxGold), "卸下丢失内容物")
        assert(test:Restore(cjson.decode(cjson.encode(test:GetSnapshot()))), "新背包 JSON 恢复失败")
    end
    -- 独立袋边界：徒步包 [4×5 主仓] [1×2][1×2]，文件 2×2 不可借用相邻小袋。
    -- 主仓放四份文件后仅剩一行，小袋不能拼接为 2×2；两根金条可旋转进入小袋，第五份文件拒绝。
    local split = Inventory.New(42690)
    assert(split:Buy("pack_hiking", 1))
    local splitFixture = split:GetSnapshot(); splitFixture.counts.documents, splitFixture.counts.gold = 5, 2
    assert(split:Restore(splitFixture))
    for copy = 1, 4 do assert(split:MoveMaterial("documents", "warehouse", "backpack")) end
    local splitBefore = split:GetSnapshot()
    assert(not split:MoveMaterial("documents", "warehouse", "backpack") and Equal(split:GetSnapshot(), splitBefore),
        "文件跨小袋放入或失败改变账户")
    assert(split:MoveMaterial("gold", "warehouse", "backpack") and split:MoveMaterial("gold", "warehouse", "backpack"))
    for _, placement in ipairs(split:GetPlacements("backpack")) do
        if placement.id == "gold" then assert(placement.width == 1 and placement.height == 2, "小袋金条未旋转") end
    end
    for _, id in ipairs({ "pack_field", "pack_tactical", "pack_expedition" }) do
        local item = Inventory:GetItem(id)
        assert(item and item.purchasable == false, "旧背包未保留或仍在新购列表")
        for version = 1, 4 do
            local test = Inventory.New(123)
            local fixture = test:GetSnapshot()
            fixture.version, fixture.counts[id], fixture.equipped.backpack = version, 1, id
            fixture.counts.documents, fixture.counts.gold = 1, 1
            fixture.carry.backpack = { documents = 1, gold = 1 }
            if version == 1 then fixture.equipped.safe = nil end
            assert(test:Restore(cjson.decode(cjson.encode(fixture))) and test:GetEquipped("backpack").id == id
                and test.carry.backpack.documents == 1 and test:GetContainerCapacity("backpack") == item.slots,
                "旧背包存档不兼容：" .. id .. "/v" .. version)
            assert(not test:Buy(id, 1) and test:Unequip("backpack") and test:Equip(id), "旧资产无法继续装配")
        end
    end
    local test = Inventory.New(2000000)
    assert(test:Buy("pack_ga", 1) and test:Buy("pack_heavy", 1))
    local fixture = test:GetSnapshot(); fixture.counts.gold = 12; fixture.carry.backpack.gold = 10
    assert(test:Restore(fixture) and test:Equip("pack_heavy") and test.carry.backpack.gold == 10,
        "换大包没有保留内容物")
    assert(test:MoveMaterial("gold", "warehouse", "backpack") and test:Equip("pack_ga"))
    assert(test:GetWarehouseCount("gold") == 12 and test:GetCount("gold") == 12, "换小包未全部回库")
    assert(test:Sell("gold", 12) and test:GetCount("gold") == 0, "回库出售数量不守恒")
    -- 皮肤变体：13 款普通皮肤售价翻倍可用信用点购买；红级背包 2 套皮肤只能看广告解锁。
    local paidSkins, adSkins = 0, 0
    assert(#Catalog.SkinItems == 15, "皮肤总数不是 15")
    for _, skin in ipairs(Catalog.SkinItems) do
        local base = Inventory:GetItem(skin.baseId)
        assert(base and base.skinKey == nil, "皮肤找不到原版：" .. skin.id)
        assert(skin.slots == base.slots and Equal(skin.compartments, base.compartments), "皮肤容量或分袋不符：" .. skin.id)
        local texture = cache:GetResource("Texture2D", skin.image)
        assert(texture and texture:GetWidth() == 256 and texture:GetHeight() == 256, "皮肤图资源无效：" .. skin.id)
        if skin.adUnlock then
            adSkins = adSkins + 1
            assert(skin.purchasable == false, "广告皮肤不应允许信用点购买：" .. skin.id)
            -- 信用点购买必须失败，广告发放入库必须成功且只成功一次。
            local account = Inventory.New(skin.price)
            assert(not account:Buy(skin.id, 1) and account:GetCount(skin.id) == 0, "广告皮肤可用信用点购买：" .. skin.id)
            assert(not account:IsAdUnlocked(skin.id), "未解锁即判定已解锁：" .. skin.id)
            assert(account:GrantAdReward(skin.id) and account:GetCount(skin.id) == 1
                and account:IsAdUnlocked(skin.id), "广告解锁发放失败：" .. skin.id)
            assert(account:GetContainerCapacity("backpack") == base.slots, "广告皮肤容量不符：" .. skin.id)
            assert(not account:GrantAdReward(skin.id) and account:GetCount(skin.id) == 1, "重复解锁叠加了多件：" .. skin.id)
            -- 到期回收后可以再次完整观看广告重新获得，仍然只保留一件。
            assert(account:EnsureAdRewards(account:GetAdExpiry(skin.id) + 86400)
                and account:GetCount(skin.id) == 0, "限时广告皮肤到期后未回收：" .. skin.id)
            assert(account:GrantAdReward(skin.id) and account:GetCount(skin.id) == 1
                and account:IsAdUnlocked(skin.id), "到期后无法再次看广告获得：" .. skin.id)
            assert(account:Restore(cjson.decode(cjson.encode(account:GetSnapshot())))
                and account:IsAdUnlocked(skin.id), "广告解锁状态未能持久化：" .. skin.id)
        else
            paidSkins = paidSkins + 1
            assert(skin.price == base.price * 2, "皮肤价格不是原版两倍：" .. skin.id)
            local account = Inventory.New(skin.price)
            assert(account:Buy(skin.id, 1) and account:GetContainerCapacity("backpack") == base.slots,
                "皮肤无法购买或容量不符：" .. skin.id)
        end
    end
    assert(paidSkins == 13 and adSkins == 2, "普通/广告皮肤数量不符：" .. paidSkins .. "/" .. adSkins)
    -- 红级背包必须是红色品质且容量高于原有最高的 80 格。
    for _, id in ipairs({ "pack_redex85", "pack_redex90" }) do
        local item = Inventory:GetItem(id)
        assert(item and item.grade == "red" and item.rarity == "红色", "红级背包品质不符：" .. id)
        assert(item.slots > 80, "红级背包容量未超过 80 格：" .. id)
        local textures = 0
        for _, skin in ipairs(Catalog.SkinItems) do if skin.baseId == id then textures = textures + 1 end end
        assert(textures == 1, "红级背包皮肤不是一套：" .. id)
    end
    local pinks = 0
    for _, skin in ipairs(Catalog.SkinItems) do if skin.pink then pinks = pinks + 1 end end
    assert(pinks == 1, "粉色款皮肤数量不是 1：" .. pinks)
    -- 红级背包本体也是广告解锁：不可出售，否则看一次广告就能按原价套现。
    for _, id in ipairs({ "pack_redex85", "pack_redex90" }) do
        local account = Inventory.New(0)
        assert(account:GrantAdReward(id), "红级背包无法看广告获得：" .. id)
        assert(account:GetSellPrice(id) == nil and not account:Sell(id, 1) and account:GetBalance() == 0,
            "看广告获得的红级背包可出售套现：" .. id)
        -- 到期后重新看广告可以获得，且不会叠加成两件。
        assert(account:EnsureAdRewards(account:GetAdExpiry(id) + 86400) and account:GetCount(id) == 0,
            "红级背包到期后未回收：" .. id)
        assert(account:GrantAdReward(id) and account:GetCount(id) == 1, "红级背包到期后无法再次获得：" .. id)
    end
    -- 广告皮肤解锁后必须能正常装备、不可出售，否则等于白送信用点。
    local adAccount = Inventory.New(0)
    assert(adAccount:GrantAdReward("pack_redex85_bunny"))
    -- 首件装备会自动上装，这里断言的是解锁后确实处于可用状态，而不是再手动装备一次。
    assert(adAccount:GetEquipped("backpack") and adAccount:GetEquipped("backpack").id == "pack_redex85_bunny"
        and adAccount:GetContainerCapacity("backpack") == 85, "广告皮肤解锁后无法装备")
    assert(adAccount:GetSellPrice("pack_redex85_bunny") == nil
        and not adAccount:Sell("pack_redex85_bunny", 1) and adAccount:GetBalance() == 0,
        "广告皮肤可出售套现")
    -- 胸挂皮肤与背包同规则：17 套（15 套可购买 + 2 套红级看广告）、价格两倍、容量分袋一致。
    local RigCatalog = require("RigCatalog")
    assert(#RigCatalog.SkinItems == 17, "胸挂皮肤数量不是 17")
    local paidRigSkins, adRigSkins = 0, 0
    for _, skin in ipairs(RigCatalog.SkinItems) do
        local base = Inventory:GetItem(skin.baseId)
        assert(base and base.skinKey == nil, "胸挂皮肤找不到原版：" .. skin.id)
        assert(skin.price == base.price * 2, "胸挂皮肤价格不是原版两倍：" .. skin.id)
        assert(skin.slots == base.slots and Equal(skin.compartments, base.compartments),
            "胸挂皮肤容量或分袋不符：" .. skin.id)
        local texture = cache:GetResource("Texture2D", skin.image)
        assert(texture and texture:GetWidth() == 256 and texture:GetHeight() == 256,
            "胸挂皮肤图资源无效：" .. skin.id)
        if skin.adUnlock then
            adRigSkins = adRigSkins + 1
            assert(skin.purchasable == false and skin.adSeconds == 86400, "红级胸挂皮肤未设为广告限时：" .. skin.id)
            local account = Inventory.New(skin.price)
            assert(not account:Buy(skin.id, 1) and account:GetCount(skin.id) == 0, "红级胸挂皮肤可用信用点购买：" .. skin.id)
            assert(account:GrantAdReward(skin.id) and account:IsAdUnlocked(skin.id)
                and account:GetContainerCapacity("rig") == base.slots, "红级胸挂皮肤广告解锁失败：" .. skin.id)
            assert(account:EnsureAdRewards(account:GetAdExpiry(skin.id)) and account:GetCount(skin.id) == 0,
                "红级胸挂皮肤到期后未回收：" .. skin.id)
        else
            paidRigSkins = paidRigSkins + 1
            local account = Inventory.New(skin.price)
            assert(account:Buy(skin.id, 1) and account:GetContainerCapacity("rig") == base.slots,
                "胸挂皮肤无法购买或容量不符：" .. skin.id)
        end
    end
    assert(paidRigSkins == 15 and adRigSkins == 2, "胸挂普通/广告皮肤数量不符：" .. paidRigSkins .. "/" .. adRigSkins)
    -- 红级胸挂（REX-30A / REX-30B）只能看广告获得，限时 24 小时，到期自动卸下并移出仓库。
    local redRigs = 0
    for _, item in ipairs(RigCatalog.Items) do
        local texture = cache:GetResource("Texture2D", item.image)
        assert(texture and texture:GetWidth() == 256 and texture:GetHeight() == 256, "胸挂图资源无效：" .. item.id)
        if item.adUnlock then
            redRigs = redRigs + 1
            assert(item.grade == "red" and item.purchasable == false and item.adSeconds == 86400,
                "红级胸挂未设置为看广告获得的 24 小时限时装备：" .. item.id)
            assert(item.slots == 30, "红级胸挂容量应为 30 格：" .. item.id)
            local account = Inventory.New(item.price)
            assert(not account:Buy(item.id, 1) and account:GetCount(item.id) == 0, "红级胸挂仍可用信用点购买：" .. item.id)
            assert(account:GrantAdReward(item.id) and account:GetCount(item.id) == 1
                and account:IsAdUnlocked(item.id), "红级胸挂广告解锁失败：" .. item.id)
            assert(account:GetEquipped("rig").id == item.id and account:GetContainerCapacity("rig") == item.slots,
                "红级胸挂容量不符：" .. item.id)
            local expiry = account:GetAdExpiry(item.id)
            assert(expiry > 0 and (account:GetAdRemaining(item.id) or 0) > 86390, "红级胸挂未开始 24 小时计时：" .. item.id)
            assert(account:EnsureAdRewards(expiry - 1) and account:GetCount(item.id) == 1, "未到期就回收了红级胸挂：" .. item.id)
            assert(account:EnsureAdRewards(expiry) and account:GetCount(item.id) == 0
                and not account:IsAdUnlocked(item.id) and not account:GetEquipped("rig"), "红级胸挂到期后未回收：" .. item.id)
            assert(account:GetSellPrice(item.id) == nil and not account:Sell(item.id, 1), "红级胸挂可出售套现：" .. item.id)
            -- 到期后可以再次完整观看广告重新获得。
            assert(account:GrantAdReward(item.id) and account:IsAdUnlocked(item.id), "红级胸挂到期后无法再次获得：" .. item.id)
        else
            assert(item.purchasable ~= false and item.adSeconds == nil and item.grade ~= "red",
                "普通胸挂不应走广告解锁：" .. item.id)
        end
    end
    assert(#RigCatalog.Items == 17 and redRigs == 2, "胸挂应为 17 款（其中红级 2 款）")
    print("[背包验证] 15 款图资源、精确容量、满包保护、旧 v1-v4 存档、换包回库和数量守恒通过")
    return RigCatalog
end

-- 预热耗时随图片数量变化，固定帧会撞上尚未构建好的界面；统一在预热完成后再排期。
local baseFrame_ = 0
---@type fun()?
local RunLoadoutPhase = nil
---@type fun()?
local RunFinishPhase = nil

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
    Deployment.Hide(); Trade.Show(); Trade.SelectTab("buy"); Trade.SelectCategory("backpack")
    local count = 0
    for _, item in ipairs(Inventory.Items) do
        -- 购买页只列原版背包，皮肤在详情里选择，所以这里跳过皮肤变体。
        if item.category == "backpack" and not item.skinKey then
            local card = UI.GetRoot():FindById("tradeItem_" .. item.id)
            -- 旧型号（purchasable=false 且非广告解锁）不出现在购买页；红级背包改为看广告获得后仍要能选到。
            if item.purchasable == false and not item.adUnlock then assert(not card) else
                assert(card and HasImage(card, item.image), "交易卡片没有新图：" .. item.id); count = count + 1
            end
        end
    end
    assert(count == 15, "购买页原版背包卡片数不是 15")
    for _, item in ipairs(Catalog.Items) do
        Trade.SelectItem(item.id); UI.Layout()
        local preview = Widget("tradeCompartmentPreview")
        assert(preview:GetAbsoluteLayout().h > 0 and CountCells(preview, "tradePreviewCell_") == item.slots,
            "背包预览类别或格数错误：" .. item.id)
        -- 皮肤切换在数量行位置，必须可见且能来回切换。
        local base = Widget("tradeSkinBase")
        assert(base:GetAbsoluteLayout().h > 0, "皮肤切换入口不可见：" .. item.id)
        local skinItems = {}
        for _, skin in ipairs(Catalog.SkinItems) do
            if skin.baseId == item.id then skinItems[#skinItems + 1] = skin end
        end
        assert(#skinItems > 0, "缺少皮肤变体：" .. item.id)
        for _, skinItem in ipairs(skinItems) do
            assert(skinItem, "缺少皮肤变体：" .. item.id)
            local cell = Widget("tradeSkin_" .. skinItem.skinKey)
            assert(cell:GetAbsoluteLayout().h > 0, "皮肤按钮不可见：" .. item.id .. "/" .. skinItem.skinKey)
            if not skinItem.adUnlock then
                Click("tradeSkin_" .. skinItem.skinKey)
                assert(Widget("tradeDetailName"):GetText() == skinItem.name, "点击皮肤未切换：" .. item.id)
                Click("tradeSkinBase")
                assert(Widget("tradeDetailName"):GetText() == item.name, "点击原版未切回：" .. item.id)
            else
                -- 广告皮肤未解锁时点按钮切到该皮肤详情，底部动作按钮变成看广告入口。
                Click("tradeSkin_" .. skinItem.skinKey)
                assert(Widget("tradeDetailName"):GetText() == skinItem.name,
                    "未解锁广告皮肤未切到详情：" .. item.id)
                assert(Widget("tradeAction"):GetText():find("看广告", 1, true) ~= nil,
                    "未解锁广告皮肤未提示看广告：" .. item.id)
                Click("tradeSkinBase")
                assert(Widget("tradeDetailName"):GetText() == item.name, "看广告继承到原版详情：" .. item.id)
            end
        end
    end
    local scroll = Widget("tradeList") --[[@as ScrollView]]
    scroll:ScrollToBottom(); Click("tradeItem_pack_ga")
    local name = Widget("tradeDetailName") --[[@as Label]]
    assert(name:GetText() == "GA野战背包", "末款背包滚动选择失败")
    Click("tradeAction"); Click("tradeCancel")
    assert(Inventory:GetCount("pack_ga") == 0 and Inventory:GetBalance() == 2000000)
    Click("tradeAction"); Click("tradeConfirmButton")
    assert(Inventory:GetCount("pack_ga") == 1 and Inventory:GetBalance() == 1976000, "末款背包触摸购买失败")
    Trade.SelectItem("pack_heavy"); scroll:ScrollToTop()
    print("[背包验证] 15 款交易卡片、逐款预览格子、末项滚动触摸购买和取消通过")
    -- 广告解锁：拒绝播放不发奖，完整观看后永久入库并可切换装备；全程不扣信用点。
    local Ad = require("SafeCaseAd")
    local balanceBefore = Inventory:GetBalance()
    local stub = { ShowRewardVideoAd = function(_, callback) callback({ success = false, msg = "timeout" }) return true end }
    Ad.SetSdk(stub)
    Trade.SelectItem("pack_redex85")
    -- 先点未解锁的皮肤按钮切到皮肤详情，底部按钮才是「看广告解锁」。
    Click("tradeSkin_bunny")
    assert(Widget("tradeAction"):GetText():find("看广告", 1, true) ~= nil, "未解锁皮肤缺少看广告入口")
    Click("tradeAction")
    assert(Inventory:GetCount("pack_redex85_bunny") == 0, "广告未完成却发放了皮肤")
    assert(Inventory:GetBalance() == balanceBefore, "看广告扣除了信用点")
    assert(Widget("tradeStatus"):GetText():find("广告", 1, true) ~= nil, "广告失败缺少提示")
    stub.ShowRewardVideoAd = function(_, callback) callback({ success = true }) return true end
    Click("tradeAction")
    assert(Inventory:GetCount("pack_redex85_bunny") == 1 and Inventory:IsAdUnlocked("pack_redex85_bunny"),
        "完整观看广告后未解锁皮肤")
    assert(Inventory:GetBalance() == balanceBefore, "广告解锁改变了信用点")
    assert(Widget("tradeDetailName"):GetText() == "皮肤·REX-85 重型登山包",
        "广告解锁后未切到皮肤详情")
    assert(Widget("tradeDetailOwned"):GetText():find("持有", 1, true) ~= nil, "广告解锁后未标记持有")
    Click("tradeSkin_bunny")
    assert(Widget("tradeDetailName"):GetText() == "皮肤·REX-85 重型登山包",
        "已解锁皮肤无法再次进入详情")
    -- 背包本体本身也要能看广告获得：从原版详情直接点动作按钮即可，先验证失败分支。
    Ad.SetSdk({ ShowRewardVideoAd = function(_, callback) callback({ success = false }) return true end })
    Trade.SelectItem("pack_redex85")
    assert(Widget("tradeAction"):GetText():find("看广告", 1, true) ~= nil, "红级背包本体缺少看广告入口")
    assert(Widget("tradeQuantityRow"):IsVisible() == false, "看广告装备仍显示数量控件")
    Click("tradeAction")
    assert(Inventory:GetCount("pack_redex85") == 0, "广告未完成却发放了背包本体")
    Ad.SetSdk({ ShowRewardVideoAd = function(_, callback) callback({ success = true }) return true end })
    Click("tradeAction")
    assert(Inventory:GetCount("pack_redex85") == 1 and Inventory:IsAdUnlocked("pack_redex85"),
        "完整观看广告后未获得背包本体")
    assert(Inventory:GetBalance() == balanceBefore, "看广告获得背包扣除了信用点")
    Ad.SetSdk(nil)
    -- 悬浮详情：所有物资都能生成完整数据，且价值与属性都不为空。
    local ItemTip = require("ItemTip")
    local tipped, valued = 0, 0
    for _, entry in ipairs(Inventory.Items) do
        local tip = ItemTip.Build(entry)
        assert(tip.name and tip.name ~= "" and tip.rarity, "悬浮详情缺少名称或品质：" .. entry.id)
        assert(type(tip.rows) == "table" and #tip.rows > 0, "悬浮详情缺少属性行：" .. entry.id)
        assert(tip.rows[1].key == "类型", "悬浮详情首行不是类型：" .. entry.id)
        if entry.adUnlock then
            -- 广告皮肤不显示信用点价格，改为显示获取方式，避免误导玩家可以买卖。
            assert(tip.value == nil, "广告皮肤不应显示信用点价值：" .. entry.id)
            local found = false
            for _, row in ipairs(tip.rows) do
                if row.key == "获取" and (row.value == "看广告解锁" or row.value == "看广告获得（24 小时）") then found = true end
            end
            assert(found, "广告皮肤详情缺少获取方式：" .. entry.id)
        elseif entry.price and entry.price > 0 then
            assert(tip.value and tip.value ~= "", "悬浮详情缺少价值：" .. entry.id)
            valued = valued + 1
        end
        tipped = tipped + 1
    end
    assert(tipped > 60, "悬浮详情覆盖物资过少：" .. tipped)
    assert(valued > 60, "有价值物资过少：" .. valued)
    print("[悬浮验证] " .. tipped .. " 件物资详情完整，其中 " .. valued .. " 件带价值")
    -- 胸挂详情：有皮肤的 15 款要有皮肤切换入口并能往返；红级 2 款无皮肤，显示看广告拿 24 小时。
    Trade.SelectCategory("rig")
    local RigCatalog = require("RigCatalog")
    local rigCardCount, redCardCount = 0, 0
    for _, item in ipairs(Inventory.Items) do
        if item.category == "rig" and not item.skinKey then
            assert(UI.GetRoot():FindById("tradeItem_" .. item.id), "胸挂卡片缺失：" .. item.id)
            if item.adUnlock then redCardCount = redCardCount + 1 else rigCardCount = rigCardCount + 1 end
        end
    end
    assert(rigCardCount == 15 and redCardCount == 2, "购买页胸挂卡片数不是 15 + 2 款红级")
    for _, item in ipairs(RigCatalog.Items) do
        Trade.SelectItem(item.id); UI.Layout()
        if item.adUnlock then
            assert(Widget("tradeDetailName"):GetText() == item.name, "红级胸挂详情未打开：" .. item.id)
            -- 红级胸挂自带一套广告皮肤，皮肤行必须与本体一样可见并能切到皮肤详情。
            local skinCell = Widget("tradeSkin_" .. RigCatalog.Skins[item.id:sub(5)].key)
            assert(Widget("tradeSkinRow"):IsVisible() and skinCell:GetAbsoluteLayout().h > 0,
                "红级胸挂皮肤切换入口不可见：" .. item.id)
            assert(Widget("tradeQuantityRow"):IsVisible() == false, "看广告胸挂仍显示数量控件：" .. item.id)
            local state = Widget("tradeAdState"):GetText()
            assert(state:find("未解锁", 1, true) ~= nil and state:find("24 小时", 1, true) ~= nil,
                "红级胸挂详情缺少 24 小时获取说明：" .. item.id)
            assert(Widget("tradeAction"):GetText():find("看广告", 1, true) ~= nil, "红级胸挂缺少看广告入口：" .. item.id)
        else
            local base = Widget("tradeSkinBase")
            local skinCell = Widget("tradeSkin_" .. RigCatalog.Skins[item.id:sub(5)].key)
            assert(base:GetAbsoluteLayout().h > 0 and skinCell:GetAbsoluteLayout().h > 0,
                "胸挂皮肤切换入口不可见：" .. item.id)
            Click("tradeSkin_" .. RigCatalog.Skins[item.id:sub(5)].key)
            assert(Widget("tradeDetailName"):GetText() == "皮肤·" .. item.name, "胸挂点击皮肤未切换：" .. item.id)
            Click("tradeSkinBase")
            assert(Widget("tradeDetailName"):GetText() == item.name, "胸挂点击原版未切回：" .. item.id)
        end
    end
    -- 红级胸挂不能靠信用点购买，必须完整观看广告才入库，并立刻进入 24 小时倒计时。
    local Ad = require("SafeCaseAd")
    local balanceBefore, rigBefore = Inventory:GetBalance(), Inventory:GetCount("rig_rex30b")
    Trade.SelectItem("rig_rex30b")
    Ad.SetSdk({ ShowRewardVideoAd = function(_, callback) callback({ success = false }) return true end })
    Click("tradeAction")
    assert(Inventory:GetCount("rig_rex30b") == rigBefore, "广告未完成却发放了红级胸挂")
    Ad.SetSdk({ ShowRewardVideoAd = function(_, callback) callback({ success = true }) return true end })
    Click("tradeAction")
    assert(Inventory:GetCount("rig_rex30b") == rigBefore + 1 and Inventory:IsAdUnlocked("rig_rex30b"),
        "完整观看广告后未获得红级胸挂")
    assert(Inventory:GetBalance() == balanceBefore, "看广告获得胸挂扣除了信用点")
    assert((Inventory:GetAdRemaining("rig_rex30b") or 0) > 86390, "红级胸挂到手后未开始 24 小时计时")
    Ad.SetSdk(nil)
    Trade.SelectCategory("backpack")
    print("[胸挂验证] 15 款胸挂卡片、皮肤切换往返与 2 款红级看广告获得通过")
    -- 后续两个阶段依赖本阶段结束时的账户状态，按预热完成帧顺延排期。
    V.atFrame(baseFrame_ + 75, function()
        if RunLoadoutPhase then RunLoadoutPhase() end
    end)
    V.atFrame(baseFrame_ + 135, function()
        if RunFinishPhase then RunFinishPhase() end
    end)
end)

function RunLoadoutPhase()
    Trade.Back(); Deployment.Hide()
    local fixture = Inventory.New(2000000):GetSnapshot()
    fixture.counts.rig_gir, fixture.equipped.rig = 1, "rig_gir"
    for _, item in ipairs(Catalog.Items) do fixture.counts[item.id] = 1 end
    fixture.equipped.backpack = "pack_heavy"
    assert(Inventory:Restore(fixture)); Loadout.Show()
    for _, item in ipairs(Catalog.Items) do
        assert(Inventory:Equip(item.id) or Inventory:GetEquipped("backpack").id == item.id)
        Loadout.Refresh(); Loadout.UpdateLayout(true); UI.Layout()
        local grid = Widget("loadoutGrid_backpack")
        assert(CountCells(grid, "loadoutCell_backpack_") == item.slots, "整备有效格数错误：" .. item.id)
        assert(HasImage(Widget("loadoutSlot_backpack"), item.image), "装备槽没有新图：" .. item.id)
        local bounds = grid:GetAbsoluteLayout()
        local container = Widget("loadoutContainers"):GetAbsoluteLayout()
        assert(bounds.w > 0 and bounds.x >= container.x - 1 and bounds.x + bounds.w <= container.x + container.w + 1,
            "背包网格横向溢出：" .. item.id)
        local warehouse = UI.GetRoot():FindById("loadoutWarehouse_pack_heavy")
        if warehouse then assert(HasImage(warehouse, Catalog.Items[1].image)) end
    end
    -- 最宽的 90 格包必须能横向塞进容器、纵向滚到底，这是全项目最高容量。
    assert(Inventory:Equip("pack_redex90")); Loadout.Refresh(); UI.Layout()
    local scroll = Widget("loadoutCarryScroll") --[[@as ScrollView]]
    scroll:ScrollToBottom(); UI.Layout()
    local grid = Widget("loadoutGrid_backpack"):GetAbsoluteLayoutForHitTest()
    local viewport = scroll:GetAbsoluteLayoutForHitTest()
    assert(grid.y + grid.h <= viewport.y + viewport.h + 1, "90 格背包底部无法滚到")
    print("[背包验证] 15 款逐款装配、本地图片、实际收纳格与 85/90 格大包自适应及滚动通过")
end

function RunFinishPhase()
    local scroll = Widget("loadoutCarryScroll") --[[@as ScrollView]]
    scroll:ScrollToBottom(); UI.Layout()
    local button = Widget("loadoutUnequip_backpack"):GetAbsoluteLayoutForHitTest()
    local viewport = scroll:GetAbsoluteLayoutForHitTest()
    local sx, sy = scroll:GetScroll()
    scroll:SetScroll(sx, sy + button.y - viewport.y)
    Click("loadoutUnequip_backpack")
    assert(not Inventory:GetEquipped("backpack") and Inventory:GetWarehouseCount("pack_heavy") == 1)
    Loadout.SelectItem("pack_ga", "warehouse"); Loadout.MoveSelected("backpack")
    assert(Inventory:GetEquipped("backpack").id == "pack_ga", "仓库新背包装配失败")
    assert(Inventory:GetCount("pack_heavy") == 1 and Inventory:GetCount("pack_ga") == 1)
    Loadout.Hide(); assert(Inventory:Restore(saved)); Inventory.storageEnabled = storage
    Deployment.UseInventoryBalance(); Deployment.Show()
    print("[背包验证] 全部通过，恢复玩家账户，不写入测试背包")
    V.finish()
end
