-- 仅通过 -validate-test 运行：地图专属模式、免费部署和滚动选择验证。
local UI = require("urhox-libs/UI")
local DeploymentUI = require("DeploymentUI")
local Data = require("DeploymentConfig")
local Inventory = require("TradeInventory")
local originalSnapshot = Inventory:GetSnapshot()
local originalStorage = Inventory.storageEnabled
Inventory.storageEnabled = false
local ready = Inventory.New(Data.Balance):GetSnapshot()
ready.counts.rig_light, ready.counts.pack_field = 1, 1
ready.equipped.rig, ready.equipped.backpack = "rig_light", "pack_field"
assert(Inventory:Restore(ready))
DeploymentUI.UseInventoryBalance()
---@type {atFrame: fun(frame: integer, callback: function), finish: fun()}
local V = _G["V"]

local function Label(id)
    local label = UI.GetRoot():FindById(id) --[[@as Label]]
    assert(label, "控件不存在：" .. id)
    return label
end

local function Click(id)
    UI.Layout()
    local widget = UI.GetRoot():FindById(id)
    assert(widget, "点击目标不存在：" .. id)
    local r = widget:GetAbsoluteLayoutForHitTest()
    local scale = UI.GetScale()
    local x, y = (r.x + r.w / 2) * scale, (r.y + r.h / 2) * scale
    UI.HandleTouchBegin(8, x, y, 1)
    UI.HandleTouchEnd(8, x, y)
end

local function CheckSelection(index, modeIndex, tag)
    local map, mode = Data.Maps[index], Data.GetMode(index, modeIndex)
    ---@type number[]
    local fees = map.fees
    local fee = fees[modeIndex]
    assert(Label("heroName"):GetText() == map.name, "地图名称未联动：" .. map.name)
    assert(Label("heroCoordinates"):GetText() == map.coordinates, "地图坐标未联动")
    assert(Label("heroTerrain"):GetText() == map.terrain, "地图地形未联动")
    assert(not UI.GetRoot():FindById("totalFee"), "费用金额区域未替换")
    assert(not UI.GetRoot():FindById("feeUnit"), "费用单位区域未替换")
    assert(not UI.GetRoot():FindById("feeSummary"), "旧行动费用区域未移除")
    assert(Label("headerBalance"):GetText() == Data.FormatMoney(Data.Balance), "切换模式不应改变顶部余额")
    assert(not UI.GetRoot():FindById("balance"), "重复余额文字未移除")
    assert(not UI.GetRoot():FindById("remaining"), "预计剩余文字未移除")
    assert(not UI.GetRoot():FindById("modeWarning"), "底部撤离提示未移除")
    for _, id in ipairs({ "modeIntel", "risk", "reward", "costNote", "mapDescription", "modeDescription1", "modeDescription2" }) do
        local widget = UI.GetRoot():FindById(id)
        assert(widget and widget:IsVisible(), "原有文字不应隐藏：" .. id)
    end
    assert(Label("risk"):GetText() == "威胁  " .. map.risk[modeIndex], "威胁文字未联动")
    assert(Label("reward"):GetText() == mode.reward, "奖励文字未联动")
    assert(Label("mapDescription"):GetText() == map.description, "地图介绍未保留")
    -- 说明文案按模式与余额区分：免费模式讲免费，付费模式讲扣费。
    local note = Label("costNote"):GetText()
    if fee == 0 then
        assert(note:find("免费", 1, true) ~= nil, "免费模式未提示免费进入")
    else
        assert(note:find("扣除对应费用", 1, true) ~= nil, "付费模式未提示扣除费用")
    end
    local deploy = UI.GetRoot():FindById("deployButton") --[[@as Button]]
    assert(deploy and deploy.props.text == "开始行动  →", "主按钮文案未更新")
    for _, id in ipairs({ "safePreview", "inspectSafe", "cancelDeploy", "confirmSelection", "confirmFee" }) do
        assert(not UI.GetRoot():FindById(id), "旧演示入口或确认弹层未移除：" .. id)
    end
    for i, modeId in ipairs(map.modes) do
        local cardMode = Data.Modes[modeId]
        assert(Label("modeName" .. i):GetText() == cardMode.name, "地图模式名称未更新")
        assert(Label("modeEnglish" .. i):GetText() == cardMode.english, "地图模式英文未更新")
        assert(Label("modeDescription" .. i):GetText() == cardMode.description, "地图模式说明未更新")
        assert(Label("modeFee" .. i):GetText() == Data.FormatFee(fees[i]) .. " / 次", "模式卡片费用错误")
        assert(Label("modeCheck" .. i):GetText() == (i == modeIndex and "◆" or "◇"), "模式选中状态错误")
    end
    for i, target in ipairs(Data.Maps) do
        local previewIndex = Data.ResolveModeIndex(i, map.modes[modeIndex])
        local previewMode = Data.GetMode(i, previewIndex)
        assert(Label("mapFee" .. i):GetText() == Data.FormatFee(target.fees[previewIndex]) .. " / " .. previewMode.name,
            "地图列表费用与可选模式不一致")
    end
    local hero = UI.GetRoot():FindById("mapHero")
    assert(hero.props.backgroundImage == map.image, "地图场景图未联动")
    UI.Layout()
    local list = UI.GetRoot():FindById("mapList")
    local card = UI.GetRoot():FindById("mapCard" .. index)
    local l, c = list:GetAbsoluteLayoutForHitTest(), card:GetAbsoluteLayoutForHitTest()
    assert(c.y >= l.y - 1 and c.y + c.h <= l.y + l.h + 1, "选中的地图卡片未滚入可视区")
    local options = UI.GetRoot():FindById("deploymentOptions"):GetAbsoluteLayout()
    local footer = UI.GetRoot():FindById("deploymentFooter"):GetAbsoluteLayout()
    for _, id in ipairs({ "actionSection", "deployButton", "deployAdFreeButton", "modeIntel", "costNote" }) do
        local bounds = UI.GetRoot():FindById(id):GetAbsoluteLayout()
        assert(bounds.y >= options.y and bounds.y + bounds.h <= options.y + options.h + 1,
            "右侧控件超出面板：" .. id)
        assert(bounds.y + bounds.h <= footer.y + 1, "右侧控件与底部栏重叠：" .. id)
    end
end

V.atFrame(15, function()
    assert(DeploymentUI.IsVisible(), "部署界面不是默认界面")
    assert(#Data.Maps == 5, "地图总数不是五张")
    CheckSelection(1, 1)
    local balanceLabel = Label("headerBalance")
    local balancePanel = balanceLabel.parent
    assert(balancePanel and balancePanel:GetChildAt(1) == balanceLabel, "首页金额应显示在说明文字上方")
    local balanceCaption = balancePanel:GetChildAt(2) --[[@as Label]]
    assert(balanceCaption:GetText() == "信用点 · 可用余额", "首页余额说明文字未保留")
    local moneyCases = {
        { value = 0, text = "0" },
        { value = 286500, text = "286,500" },
        { value = 999999, text = "999,999" },
        { value = 1000000, text = "1,000,000" },
        { value = 1000001, text = "1000k" },
        { value = 1234567, text = "1234.6k" },
        { value = 1500000, text = "1500k" },
        { value = 10000000, text = "10000k" },
    }
    local actualBalance = Inventory:GetBalance()
    for _, sample in ipairs(moneyCases) do
        assert(Data.FormatMoney(sample.value) == sample.text, "金额单位格式错误：" .. sample.value)
        DeploymentUI.SetPreviewBalance(sample.value)
        assert(balanceLabel:GetText() == sample.text, "首页余额刷新格式错误：" .. sample.value)
        UI.Layout()
        local amountBounds = balanceLabel:GetAbsoluteLayout()
        local captionBounds = balanceCaption:GetAbsoluteLayout()
        assert(amountBounds.y + amountBounds.h <= captionBounds.y + 1, "首页金额与下方说明文字重叠")
        assert(Inventory:GetBalance() == actualBalance, "格式化显示不应修改实际余额")
    end
    DeploymentUI.UseInventoryBalance()
    assert(balanceLabel:GetText() == Data.FormatMoney(actualBalance), "首页未恢复实际余额")
    print("[部署验证] 首页金额与说明位置对调、一百万边界及 k 单位刷新通过")
    local names = { "鹰嘴坝区", "碧流能源站", "苍穹发射场", "青溪峡谷", "孤屿要塞" }
    local expectedFees = { { 0, 20000 }, { 35000, 90000 }, { 50000, 150000 }, { 0, 20000 }, { 40000, 120000 } }
    -- 只有前三张有行动底图，青溪峡谷与孤屿要塞尚未开放。
    local implemented = { true, true, true, false, false }
    local seen = {}
    for i, map in ipairs(Data.Maps) do
        assert(map.name == names[i], "地图名称或顺序错误")
        assert(not seen[map.id], "地图 ID 重复")
        seen[map.id] = true
        assert(#map.points == 3 and map.points[3].type == "exit", "地图热点与撤离点不完整")
        assert(Label("mapName" .. i):GetText() == names[i], "地图卡片名称不一致")
        assert(#map.modes == 2, "每张地图应只有两种模式")
        local freeMap = i == 1 or i == 4
        assert(map.modes[1] == (freeMap and "normal" or "confidential"), "首个模式配置错误")
        assert(map.modes[2] == (freeMap and "confidential" or "topSecret"), "第二个模式配置错误")
        assert(Data.IsImplemented(i) == implemented[i], "已实现标记与预期不符：" .. names[i])
        -- 未开放地图：卡片带压暗层与「尚未开放」角标，选中被拒绝。
        local dim = UI.GetRoot():FindById("mapDim" .. i)
        local lock = Label("mapLock" .. i)
        assert(dim and dim:IsVisible() == (not implemented[i]), "地图压暗层未按实现状态显示：" .. names[i])
        assert(lock:IsVisible() == (not implemented[i]), "地图未开放角标显示错误：" .. names[i])
        if not implemented[i] then
            -- 记录切换前的战区，未开放地图被拒绝后应保持不变。
            local before = Label("heroName"):GetText()
            DeploymentUI.SelectMap(i)
            assert(Label("heroName"):GetText() == before, "未开放地图仍可切换详情：" .. names[i])
            goto continue
        end
        DeploymentUI.SelectMap(i)
        for modeIndex = 1, #map.modes do
            assert(map.fees[modeIndex] == expectedFees[i][modeIndex], "普通费用或原有机密费用被改变")
            Click("modeCard" .. modeIndex)
            Click("mapCard" .. i)
            CheckSelection(i, modeIndex)
        end
        ::continue::
    end
    DeploymentUI.SelectMap(1)
    CheckSelection(1, 1, "A:SelectMap(1)")
    DeploymentUI.HandleKey(KEY_2)
    CheckSelection(1, 2, "B:KEY_2")
    DeploymentUI.SelectMap(2)
    CheckSelection(2, 1, "C:SelectMap(2)")
    DeploymentUI.SelectMode(2)
    -- 核电当前是绝密，鹰嘴坝区没有绝密，切回后回退到首个模式（普通）。
    DeploymentUI.SelectMap(1)
    CheckSelection(1, 1, "D:SelectMap(1) 从核电绝密")
    -- 键盘左右只在已实现地图之间循环，不会停在未开放的青溪峡谷/孤屿要塞上。
    -- 鹰嘴坝区(普通) → 航天/核电：两者都没有普通，回退到各自首个模式（机密）。
    DeploymentUI.HandleKey(KEY_LEFT)
    CheckSelection(3, 1, "E:LEFT->航天")
    DeploymentUI.HandleKey(KEY_LEFT)
    CheckSelection(2, 1, "F:LEFT->核电")
    DeploymentUI.HandleKey(KEY_RIGHT)
    CheckSelection(3, 1, "G:RIGHT->航天")
    -- 航天是机密，鹰嘴坝区也有机密，切回时保留同模式。
    DeploymentUI.HandleKey(KEY_RIGHT)
    CheckSelection(1, 2, "H:RIGHT->鹰嘴坝区")
    DeploymentUI.SelectMap(0)
    DeploymentUI.SelectMap(6)
    DeploymentUI.SelectMap(4)
    DeploymentUI.SelectMap(5)
    DeploymentUI.SelectMode(0)
    DeploymentUI.SelectMode(3)
    CheckSelection(1, 2, "I:末尾")
    print("[部署验证] 十组地图模式、费用联动、同模式保留、未开放地图禁用与不可用模式回退通过")
end)

V.atFrame(40, function()
    local deploy = UI.GetRoot():FindById("deployButton") --[[@as Button]]
    for _, index in ipairs({ 1, 4 }) do
        DeploymentUI.SelectMap(index)
        DeploymentUI.SelectMode(1)
        DeploymentUI.SetPreviewBalance(0)
        assert(Label("modeFee1"):GetText() == "免费 / 次", "模式卡片免费文字不应删除")
        assert(Label("headerBalance"):GetText() == "0", "免费模式不应改变顶部余额")
        assert(not deploy:IsDisabled(), "零余额仍应允许普通模式部署")
        Click("deployButton")
        assert(not DeploymentUI.IsVisible(), "免费模式点击开始行动后未进入保险箱交互")
        assert(not UI.GetRoot():FindById("decoderOverlay"):IsVisible(), "开始行动不应自动打开破解弹层")
        assert(Label("headerBalance"):GetText() == "0", "免费行动改变了余额")
        -- 上一段已经开始了一局，先撤离结束，才能验证新开局的费用分支。
        require("ActionSession").Extract()
        require("ActionMapUI").Hide()
        DeploymentUI.Show()
        Click("modeCard2")
        -- 余额不足时主按钮不允许直接付费，免费路线交给常驻的广告入口。
        local adFreeButton = UI.GetRoot():FindById("deployAdFreeButton") --[[@as Button]]
        assert(deploy:IsDisabled(), "余额不足时主按钮不应直接开始行动")
        assert(adFreeButton and adFreeButton:IsVisible(), "余额不足时缺少广告免费入口")
        assert(tostring(adFreeButton.props.text):find("看广告", 1, true) ~= nil, "广告入口文案缺失")
        assert(Label("costNote"):GetText():find("广告", 1, true) ~= nil, "余额不足时缺少广告说明")
        local Ad = require("SafeCaseAd")
        Ad.SetSdk({ ShowRewardVideoAd = function(_, callback) callback({ success = false }) return true end })
        Click("deployAdFreeButton")
        assert(DeploymentUI.IsVisible(), "广告未完成时不应进入行动")
        assert(Label("headerBalance"):GetText() == "0", "观看失败的广告改变了余额")
        Ad.SetSdk({ ShowRewardVideoAd = function(_, callback) callback({ success = true }) return true end })
        Click("deployAdFreeButton")
        Ad.SetSdk(nil)
        assert(not DeploymentUI.IsVisible(), "完整观看广告后未免费进入行动")
        -- 广告成功后预览余额会被清空并回到真实余额，断言真实余额未变。
        assert(Inventory:GetBalance() == Data.Balance, "看广告进入行动扣除了信用点")
        DeploymentUI.Show()
        DeploymentUI.SetPreviewBalance(20000)
        assert(not deploy:IsDisabled(), "余额恰好等于机密费用时应允许部署")
        assert(Label("headerBalance"):GetText() == "20,000", "顶部余额显示错误")
        DeploymentUI.SetPreviewBalance(Data.Balance)
    end
    -- 有钱也能主动选免费：余额充足时广告入口仍然常驻可点。
    do
        require("ActionSession").Extract()
        require("ActionMapUI").Hide()
        DeploymentUI.Show()
        DeploymentUI.SelectMap(1)
        DeploymentUI.SelectMode(2)
        DeploymentUI.SetPreviewBalance(Data.Balance)
        local richDeploy = UI.GetRoot():FindById("deployButton") --[[@as Button]]
        local richAdFree = UI.GetRoot():FindById("deployAdFreeButton") --[[@as Button]]
        assert(not richDeploy:IsDisabled(), "余额充足时主按钮应可用")
        assert(richAdFree:IsVisible() and not richAdFree:IsDisabled(), "余额充足时广告入口应仍可选")
        local Ad = require("SafeCaseAd")
        Ad.SetSdk({ ShowRewardVideoAd = function(_, callback) callback({ success = true }) return true end })
        Click("deployAdFreeButton")
        Ad.SetSdk(nil)
        assert(not DeploymentUI.IsVisible(), "余额充足时选择看广告未进入行动")
        assert(Inventory:GetBalance() == Data.Balance, "余额充足时看广告进入仍扣除了信用点")
    end
    -- 免费进入已开始一局，先撤离结束，才能验证新开局的余额不足分支。
    require("ActionSession").Extract()
    require("ActionMapUI").Hide()
    DeploymentUI.Show()
    -- 免费模式本来就不收费，不应出现看广告入口。
    DeploymentUI.SelectMap(1)
    DeploymentUI.SelectMode(1)
    DeploymentUI.SetPreviewBalance(0)
    local freeAd = UI.GetRoot():FindById("deployAdFreeButton") --[[@as Button]]
    assert(freeAd == nil or not freeAd:IsVisible(), "免费模式不应显示看广告入口")
    assert(Label("costNote"):GetText():find("免费", 1, true) ~= nil, "免费模式缺少免费说明")
    DeploymentUI.SelectMap(3)
    DeploymentUI.SelectMode(2)
    DeploymentUI.SetPreviewBalance(100000)
    local skyDeploy = UI.GetRoot():FindById("deployButton") --[[@as Button]]
    local skyAdFree = UI.GetRoot():FindById("deployAdFreeButton") --[[@as Button]]
    assert(skyDeploy:IsDisabled(), "绝密模式余额不足时主按钮应禁用")
    assert(skyAdFree:IsVisible() and not skyAdFree:IsDisabled(), "绝密模式余额不足时应可选看广告")
    DeploymentUI.SetPreviewBalance(Data.Balance)
    DeploymentUI.SelectMap(1)
    DeploymentUI.SelectMode(1)
    print("[部署验证] 鹰嘴坝区免费模式、零余额确认和机密费用边界通过")
end)

V.atFrame(60, function()
    local list = UI.GetRoot():FindById("mapList") --[[@as ScrollView]]
    list:UpdateContentSize()
    list:ScrollToBottom()
    -- 上一段结束时鹰嘴坝区停在普通；点未开放的孤屿要塞/青溪峡谷只弹提示，战区与模式都不变。
    Click("mapCard5")
    Click("mapCard4")
    list:ScrollToTop()
    CheckSelection(1, 1)
    -- 点已开放的航天：鹰嘴坝区普通在航天不存在，回退到航天首个模式（机密）。
    Click("mapCard3")
    CheckSelection(3, 1)
    -- 航天是机密，鹰嘴坝区也有机密，切回时保留同模式。
    Click("mapCard1")
    CheckSelection(1, 2)
    DeploymentUI.HandleKey(KEY_1)
    CheckSelection(1, 1)
    print("[部署验证] 滚动点击、未开放地图拦截与数字快捷键选择地图专属模式通过")
end)

V.atFrame(90, function()
    DeploymentUI.SelectMap(3)
    DeploymentUI.SelectMode(1)
    CheckSelection(3, 1)
end)

V.atFrame(130, function()
    -- 未开放地图不能选中：详情仍停在上一个可用地图，直接部署也不会用错底图。
    DeploymentUI.SelectMap(5)
    DeploymentUI.SelectMode(2)
    CheckSelection(3, 2)
    local options = UI.GetRoot():FindById("deploymentOptions")
    local button = UI.GetRoot():FindById("deployButton")
    local o, b = options:GetAbsoluteLayout(), button:GetAbsoluteLayout()
    assert(b.y >= o.y and b.y + b.h <= o.y + o.h + 1, "部署按钮超出面板")
    require("ActionSession").Extract()
    require("ActionMapUI").Hide()
    DeploymentUI.SelectMap(1)
    DeploymentUI.SelectMode(2)
    Click("deployButton")
    assert(not DeploymentUI.IsVisible(), "鹰嘴坝区机密没有进入行动")
    assert(Label("headerBalance"):GetText() == Data.FormatMoney(Data.Balance - Data.Maps[1].fees[2]),
        "鹰嘴坝区机密没有按费用扣币")
    assert(UI.GetRoot():FindById("actionMapScreen"):IsVisible(), "开始行动未显示地图")
    assert(not UI.GetRoot():FindById("chestViewport"):IsVisible(), "未点击点位时不应显示保险箱")
    Click("supplyPoint_medical_bag")
    assert(require("LootUI").IsLootVisible(), "鹰嘴坝区机密医疗包未进入搜刮")
    local context = require("ActionSession").GetContext()
    assert(context.map == "鹰嘴坝区" and context.mode == "机密", "同图机密模式没有传递到行动")
    for _, id in ipairs({ "lootPointContext", "lootDropProfile", "lootInteractionHint" }) do
        assert(not UI.GetRoot():FindById(id), "机密搜刮仍显示爆率或说明文字")
    end
    Click("lootClose")
    Click("highValuePoint1")
    OpenSafe()
    assert(UI.GetRoot():FindById("decoderOverlay"):IsVisible(), "行动中无法打开保险箱")
    CloseSafe()
    DeploymentUI.Show()
    CheckSelection(1, 2)
    DeploymentUI.HandleKey(KEY_RETURN)
    assert(not DeploymentUI.IsVisible(), "回车快捷键未开始行动")
    DeploymentUI.Show()
    CheckSelection(1, 2)
    assert(Inventory:Restore(originalSnapshot))
    Inventory.storageEnabled = originalStorage
    DeploymentUI.UseInventoryBalance()
    print("[部署验证] 主按钮点击、回车开始行动、保险箱交互和返回部署验证通过")
    V.finish()
end)
