-- 仅通过 -validate-test 运行：行动入场费用扣除的纯逻辑回归。
-- 使用内存账户与 V.assert，不写玩家真实存档。
local Inventory = require("TradeInventory")
local Data = require("DeploymentConfig")
---@type {atFrame: fun(frame: integer, callback: function), finish: fun(), assert: fun(value: any, message: string?)}
local V = _G["V"]

local Check = V.assert

V.atFrame(30, function()
    Inventory.storageEnabled = false

    -- 扣费成功、余额不足、零费用与非法金额。
    local account = Inventory.New(100000)
    local before = account:GetSnapshot()
    Check(account:Spend(35000, "入场测试"), "余额充足时扣费失败")
    Check(account:GetBalance() == 65000, "扣费金额错误")
    Check(cjson.encode(before.counts) == cjson.encode(account:GetSnapshot().counts)
        and cjson.encode(before.carry) == cjson.encode(account:GetSnapshot().carry)
        and cjson.encode(before.equipped) == cjson.encode(account:GetSnapshot().equipped),
        "入场扣费改变了库存内容")

    local afterSpend = cjson.encode(account:GetSnapshot())
    Check(not account:Spend(70000), "余额不足仍扣费")
    Check(cjson.encode(account:GetSnapshot()) == afterSpend, "失败的扣费改变了账户")
    Check(account:Spend(0) and account:GetBalance() == 65000, "零费用处理错误")
    Check(not account:Spend(-1) and not account:Spend(1.5), "非法费用金额被接受")

    -- 所有已开放地图模式的费用都是非负整数，余额恰好等于费用时必须可支付。
    for index, map in ipairs(Data.Maps) do
        if Data.IsImplemented(index) then
            for modeIndex, fee in ipairs(map.fees) do
                Check(type(fee) == "number" and fee >= 0 and fee == math.floor(fee),
                    "地图费用不是非负整数：" .. map.name .. " / " .. tostring(modeIndex))
                local exact = Inventory.New(fee)
                Check(exact:Spend(fee) and exact:GetBalance() == 0,
                    "余额恰好等于费用时无法入场：" .. map.name)
            end
        end
    end

    local poor = Inventory.New(19999)
    Check(not poor:Spend(20000) and poor:GetBalance() == 19999, "差 1 信用点时仍可入场")
    print("[入场费用] 扣费、余额不足、零费用、非法金额与费用边界通过")
    V.finish()
end)
