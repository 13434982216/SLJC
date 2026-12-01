-- 仅通过 -validate-test 运行：按模式区分的行动倒计时与超时失败结算的纯逻辑回归。
-- 使用内存账户与 V.assert，不写玩家真实存档。
local Inventory = require("TradeInventory")
local Session = require("ActionSession")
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

-- 纯逻辑：时间推进、超时判负、随身物资丢失、安全箱保留、装备位不变、报告冻结。
-- 界面部分用截图验证：-validate-test 的 require 与主脚本模块缓存相互隔离，不在此驱动主会话。
V.atFrame(30, function()
    PrepareAccount()
    local gold = Inventory:GetItem("gold")
    local documents = Inventory:GetItem("documents")
    local sensor = Inventory:GetItem("red_sensor")
    Check(Session.Begin("鹰嘴坝区", "普通", 424242), "无法开始测试行动")
    Check(Session.GetRaidDuration() == 240 and Session.GetRemainingTime() == 240, "普通行动时限不是 4 分钟")
    Check(not Session.IsTimeUp(), "刚开局就判定超时")
    Session.Update(220)
    Check(math.abs(Session.GetRemainingTime() - 20) < 1e-6 and not Session.IsTimeUp(), "剩余时间扣减错误")
    Session.Update(19.5)
    Check(math.abs(Session.GetRemainingTime() - 0.5) < 1e-6 and not Session.IsTimeUp(), "临近归零提前超时")
    Session.Update(0.6)
    Check(Session.IsTimeUp(), "超过 240 秒仍未判定撤离失败")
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

    -- 时限按模式区分：普通 4 分钟、机密 5 分钟、绝密 6 分钟。
    local durations = { { "普通", 240 }, { "机密", 300 }, { "绝密", 360 }, { "confidential", 300 }, { "topSecret", 360 } }
    for _, case in ipairs(durations) do
        Check(Session.Begin("鹰嘴坝区", case[1], 424243), "无法按模式开始行动：" .. case[1])
        Check(Session.GetRaidDuration() == case[2], case[1] .. " 行动时限不是 " .. case[2] .. " 秒")
        Session.Update(case[2] - 1)
        Check(not Session.IsTimeUp(), case[1] .. " 提前判定超时")
        Session.Update(1)
        Check(Session.IsTimeUp(), case[1] .. " 到达时限仍未判定超时")
        Session.Fail("行动超时")
    end

    print("[行动倒计时] 普通 240 秒归零、随身物资丢失、安全箱保留与报告冻结通过")
    V.finish()
end)
