-- 仅通过 -validate-test 运行：3 分钟行动倒计时、超时失败结算与失败界面回归。
-- 使用内存账户与 V.assert，不写玩家真实存档。
local Inventory = require("TradeInventory")
local Session = require("ActionSession")
local Results = require("ExtractionUI")
local Deployment = require("DeploymentUI")
local UI = require("urhox-libs/UI")
---@type {atFrame: fun(frame: integer, callback: function), finish: fun(), assert: fun(value: any, message: string?)}
local V = _G["V"]

local Check = V.assert

local function PrepareAccount()
    Inventory.storageEnabled = false
    local account = Inventory.New(1000000)
    local snapshot = account:GetSnapshot()
    snapshot.counts.rig_gir, snapshot.counts.pack_gt5 = 1, 1
    snapshot.equipped.rig, snapshot.equipped.backpack = "rig_gir", "pack_gt5"
    snapshot.counts.gold = 6
    snapshot.counts.documents = 1
    snapshot.counts.red_sensor = 1
    snapshot.carry.backpack.gold = 2
    snapshot.carry.rig.documents = 1
    snapshot.carry.pockets.red_sensor = 1
    snapshot.carry.safe.gold = 1
    Check(account:Restore(snapshot), "测试账户还原失败")
    Check(Inventory:Restore(account:GetSnapshot()), "测试账户载入全局库存失败")
    return account
end

local function Widget(id)
    local root = UI.GetRoot()
    return root and root:FindById(id)
end

-- 纯逻辑：时间推进、超时判负、随身物资丢失、安全箱保留、装备位不变、报告冻结。
V.atFrame(30, function()
    PrepareAccount()
    local gold = Inventory:GetItem("gold")
    local documents = Inventory:GetItem("documents")
    local sensor = Inventory:GetItem("red_sensor")
    Check(Session.Begin("鹰嘴坝区", "普通", 424242), "无法开始测试行动")
    Check(Session.GetRaidDuration() == 180 and Session.GetRemainingTime() == 180, "行动时限不是 3 分钟")
    Check(not Session.IsTimeUp(), "刚开局就判定超时")
    Session.Update(160)
    Check(math.abs(Session.GetRemainingTime() - 20) < 1e-6 and not Session.IsTimeUp(), "剩余时间扣减错误")
    Session.Update(19.5)
    Check(math.abs(Session.GetRemainingTime() - 0.5) < 1e-6 and not Session.IsTimeUp(), "临近归零提前超时")
    Session.Update(0.6)
    Check(Session.IsTimeUp(), "超过 180 秒仍未判定撤离失败")
    local report = Session.Fail("行动超时")
    Check(report ~= nil and report.failed == true and report.reason == "行动超时", "超时没有生成失败报告")
    Check(report.cash == 0 and report.opened == 0, "失败报告不应带现金或开启数")
    Check(report.lostValue == gold.price * 2 + documents.price + sensor.price, "丢失物资参考价值计算错误")
    Check(report.keptValue == gold.price and report.total == gold.price, "安全箱保留价值计算错误")
    Check(#report.lostItems == 3 and #report.keptItems == 1 and report.keptItems[1].id == "gold"
        and report.keptItems[1].count == 1, "失败报告物资清单错误")
    Check(not Session.IsActive(), "失败后本局仍在进行")
    Check(Inventory.carry.backpack.gold == nil and Inventory.carry.rig.documents == nil
        and Inventory.carry.pockets.red_sensor == nil, "胸挂/背包/口袋物资未清空")
    Check(Inventory.carry.safe.gold == 1, "安全箱物资被误删")
    Check(Inventory:GetCount("gold") == 4 and Inventory:GetCount("documents") == 0
        and Inventory:GetCount("red_sensor") == 0, "丢失数量没有同步扣减")
    Check(Inventory:GetWarehouseCount("gold") == 3, "仓库物资被误删")
    Check(Inventory:GetEquipped("rig").id == "rig_gir" and Inventory:GetEquipped("backpack").id == "pack_gt5"
        and Inventory:GetEquipped("safe").id == "safe_basic", "撤离失败错误地卸下装备")
    local original = report.lostItems[1].count
    report.lostItems[1].count = 99
    Check(Session.GetReport().lostItems[1].count == original, "失败报告不是冻结副本")
    Check(Session.Fail("行动超时") == nil, "重复失败结算")
    print("[行动倒计时] 180 秒归零、随身物资丢失、安全箱保留与报告冻结通过")
end)

-- 界面：行动中显示倒计时 HUD，归零后自动弹出撤离失败结算并隐藏 HUD。
V.atFrame(400, function()
    PrepareAccount()
    Check(not Session.IsActive(), "界面回归开始前仍有进行中的行动")
    local hud = Widget("raidHud")
    Check(hud ~= nil, "缺少行动倒计时 HUD")
    Check(not hud:IsVisible(), "未开局就显示倒计时 HUD")
    _G["RAID_DEBUG_TICK"] = true
    _G["RAID_SESSION_REF"] = Session
    Check(Session.Begin("鹰嘴坝区", "普通", 515151), "无法开始界面回归行动")
end)

V.atFrame(410, function()
    local hud = Widget("raidHud")
    local label = Widget("raidTimeValue") --[[@as Label?]]
    local root = UI.GetRoot()
    print("[行动倒计时调试] active=" .. tostring(Session.IsActive())
        .. " remaining=" .. tostring(Session.GetRemainingTime())
        .. " results=" .. tostring(Results.IsVisible())
        .. " hudVisible=" .. tostring(hud and hud:IsVisible())
        .. " hudProp=" .. tostring(hud and hud.props.visible)
        .. " rootVisible=" .. tostring(root and root:IsVisible()))
    Check(hud and hud:IsVisible(), "行动中没有显示倒计时 HUD")
    Check(label ~= nil and (label:GetText() == "03:00" or label:GetText() == "02:59"),
        "倒计时初始文本错误：" .. tostring(label and label:GetText()))
    Check(not Session.IsTimeUp(), "界面回归提前超时")
    Session.Update(179.7)
end)

V.atFrame(418, function()
    Check(not Session.IsTimeUp(), "界面回归提前超时")
    Session.Update(0.6)
end)

V.atFrame(430, function()
    local title = Widget("extractionTitle") --[[@as Label?]]
    local reason = Widget("extractionFailReason") --[[@as Label?]]
    Check(Results.IsVisible(), "超时后没有弹出结算页")
    Check(title ~= nil and title:GetText() == "撤离失败", "结算页标题不是撤离失败")
    Check(reason ~= nil and reason:GetText():find("行动超时", 1, true), "结算页没有说明超时原因")
    Check(Widget("extractionLostValue") ~= nil and Widget("extractionKeptValue") ~= nil, "缺少丢失/保留价值统计")
    Check(Widget("extractionLostItem_gold") ~= nil and Widget("extractionLostItem_documents") ~= nil
        and Widget("extractionLostItem_red_sensor") ~= nil, "缺失丢失物资明细")
    Check(Widget("extractionKeptItem_gold") ~= nil, "缺失安全箱保留物资明细")
    local hud = Widget("raidHud")
    Check(hud ~= nil and not hud:IsVisible(), "结算页仍显示倒计时 HUD")
    Check(not Session.IsActive(), "超时结算后本局仍在进行")
    Check(Inventory.carry.backpack.gold == nil and Inventory.carry.safe.gold == 1
        and Inventory:GetCount("gold") == 4, "界面回归的库存结算错误")
    print("[行动倒计时] 倒计时 HUD、超时自动结算与失败界面明细通过")
end)

V.atFrame(445, function()
    Results.Back()
    Check(Deployment.IsVisible() and not Results.IsVisible(), "失败结算返回部署失败")
    V.finish()
end)
