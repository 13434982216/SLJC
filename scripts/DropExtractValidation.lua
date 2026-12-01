-- 丢包撤离验证：弹窗确认、取消、背包丢弃、其余容器保留与结算展示。
local UI = require("urhox-libs/UI")
local Inventory = require("TradeInventory")
local Deployment = require("DeploymentUI")
local Map = require("ActionMapUI")
local Session = require("ActionSession")
local Results = require("ExtractionUI")
local Money = require("DeploymentConfig")
---@type {atFrame: fun(frame: integer, callback: function), finish: fun()}
local V = _G["V"]
local saved, storage = Inventory:GetSnapshot(), Inventory.storageEnabled
local goldPrice, documentPrice, sensorPrice = 0, 0, 0
local expectedLost, expectedKept = 0, 0

local function Widget(id)
    local widget = UI.GetRoot():FindById(id)
    assert(widget, "缺少控件：" .. id)
    return widget
end

local function Text(id)
    return Widget(id) --[[@as Label]]:GetText()
end

local function Position(id)
    UI.Layout()
    local r = Widget(id):GetAbsoluteLayoutForHitTest()
    assert(r.w > 0 and r.h > 0, "点击区域为空：" .. id)
    local s = UI.GetScale()
    return (r.x + r.w / 2) * s, (r.y + r.h / 2) * s
end

local function Click(id)
    local x, y = Position(id)
    UI.HandleMouseDown(x, y, MOUSEB_LEFT)
    UI.HandleMouseUp(x, y, MOUSEB_LEFT)
end

local function Key(key)
    local event = VariantMap()
    event["Key"], event["Repeat"] = key, Variant(false)
    HandleKeyDown("KeyDown", event --[[@as KeyDownEventData]])
end

V.atFrame(10, function()
    Inventory.storageEnabled = false
    local fixture = Inventory.New(300000):GetSnapshot()
    fixture.counts.rig_light, fixture.counts.pack_field = 1, 1
    fixture.equipped.rig, fixture.equipped.backpack = "rig_light", "pack_field"
    assert(Inventory:Restore(fixture))
    Deployment.UseInventoryBalance()
    -- 背包放两件金条 SSD 与一件机密文件；胸挂、口袋、安全箱各放一件作为保留对照。
    assert(Inventory:ReceiveLoot("gold_ssd", "backpack"))
    assert(Inventory:ReceiveLoot("gold_ssd", "backpack"))
    assert(Inventory:ReceiveLoot("documents", "backpack"))
    assert(Inventory:ReceiveLoot("gold_ssd", "rig"))
    assert(Inventory:ReceiveLoot("red_sensor", "pockets"))
    assert(Inventory:ReceiveLoot("gold_ssd", "safe"))
    goldPrice = assert(Inventory:GetItem("gold_ssd")).price
    documentPrice = assert(Inventory:GetItem("documents")).price
    sensorPrice = assert(Inventory:GetItem("red_sensor")).price
    expectedLost = goldPrice * 2 + documentPrice
    expectedKept = goldPrice + sensorPrice + goldPrice
    Click("deployButton")
    assert(Map.IsVisible() and Session.IsActive(), "开始行动后未进入地图")
    assert(Widget("dropExitIcon1").props.backgroundImage == "image/map_drop_exit.png",
        "丢包撤离点未使用专属图标")
    Click("dropExitPoint1")
    assert(Widget("dropExtractPrompt"):IsVisible(), "点击丢包撤离点未弹出提示")
    local summary = Text("dropExtractSummary")
    assert(summary:find("背包内有", 1, true) and summary:find("3 件", 1, true)
        and summary:find(Money.FormatMoney(expectedLost), 1, true), "弹窗未展示背包损失摘要")
    Key(KEY_ESCAPE)
    assert(not Widget("dropExtractPrompt"):IsVisible() and Session.IsActive() and Map.IsVisible(),
        "Esc 未取消丢包撤离或误结束本局")
    Click("dropExitPoint1")
    Click("dropExtractCancel")
    assert(not Widget("dropExtractPrompt"):IsVisible() and Session.IsActive(), "取消按钮未关闭提示")
end)

V.atFrame(30, function()
    Click("dropExitPoint1")
    assert(Widget("dropExtractPrompt"):IsVisible(), "再次点击未弹出确认")
    Click("dropExtractConfirm")
    assert(not Session.IsActive() and Results.IsVisible() and not Map.IsVisible(), "确认后未结束本局并显示结算")
    local report = Session.GetReport()
    assert(report and report.dropped == true and not report.failed, "结算报告未标记丢包撤离")
    assert(report.lostValue == expectedLost and report.keptValue == expectedKept
        and report.materialValue == expectedKept and report.total == expectedKept and report.cash == 0,
        "丢包撤离价值统计错误")
    local lost, kept = {}, {}
    for _, item in ipairs(report.lostItems or {}) do lost[item.id] = item.count end
    for _, item in ipairs(report.keptItems or {}) do kept[item.id] = item.count end
    assert(lost.gold_ssd == 2 and lost.documents == 1 and #report.lostItems == 2,
        "丢弃清单应只包含背包物资")
    assert(kept.gold_ssd == 2 and kept.red_sensor == 1 and #report.keptItems == 2,
        "保留清单缺少胸挂/口袋/安全箱物资")
    local after = Inventory:GetSnapshot()
    assert(next(after.carry.backpack) == nil, "背包物资未清空")
    assert(after.carry.rig.gold_ssd == 1 and after.carry.pockets.red_sensor == 1
        and after.carry.safe.gold_ssd == 1, "胸挂/口袋/安全箱物资被误删")
    assert((after.counts.gold_ssd or 0) == 2 and (after.counts.documents or 0) == 0
        and after.counts.red_sensor == 1, "丢弃物资未从总持有量扣减")
    assert(Text("extractionTitle") == "丢包撤离", "结算标题未显示丢包撤离")
    assert(Text("extractionFailReason") == "丢包撤离 · 背包物资已丢弃", "结算原因文案错误")
    assert(Text("extractionLostHeader") == "已丢弃物资" and Text("extractionKeptHeader") == "保留物资",
        "结算清单标题错误")
    assert(Text("extractionLostItem_gold_ssd") == "高速固态硬盘  ×2"
        and Text("extractionKeptItem_red_sensor") == "恒星敏感器  ×1", "结算清单明细错误")
    assert(Text("extractionLostValue") == Money.FormatMoney(expectedLost)
        and Text("extractionKeptValue") == Money.FormatMoney(expectedKept), "结算金额展示错误")
    assert(Text("extractionNote"):find("背包物资已丢弃", 1, true), "结算说明未提示背包丢弃")
    Click("extractionBack")
    assert(Deployment.IsVisible() and not Results.IsVisible(), "结算返回部署失败")
    print("[丢包撤离验证] 弹窗确认、取消、背包丢弃、容器保留与结算展示通过")
end)

V.atFrame(50, function()
    assert(Inventory:Restore(saved))
    Inventory.storageEnabled = storage
    Deployment.UseInventoryBalance()
    print("[丢包撤离验证] 完成")
    V.finish()
end)
