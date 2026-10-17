-- 仅通过 -validate-test 运行；内存账户与 SDK 替身，不发真实广告或修改玩家存档。
local UI = require("urhox-libs/UI")
local Inventory = require("TradeInventory")
local Config = require("SafeCaseConfig")
local Service = require("SafeCaseService")
local Page = require("SafeCaseUI")
local Preloader = require("ResourcePreloader")
---@type {atFrame: fun(frame: integer, callback: function), finish: fun()}
local V = _G["V"]
local saved = Inventory:GetSnapshot()
local storage = Inventory.storageEnabled
local clock = Config.Now
local sdkObject = { ShowRewardVideoAd = function() return false end }
local show = sdkObject.ShowRewardVideoAd
local function Watch(level)
    return Service.Watch(level, function(cb) return sdkObject:ShowRewardVideoAd(cb) end)
end
local now = 1792227600
local assertions = 0
local function Check(value, message)
    assertions = assertions + 1
    assert(value, message)
end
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

local function Run()
    Inventory.storageEnabled = false
    Config.Now = function() return now end
    Inventory:Restore(Inventory.New(123456):GetSnapshot())
    Service.Stop()
    Service.Start()
    Click("openSafeCases")
    Check(Page.IsVisible(), "部署入口没有打开领取页")
    Click("safeCaseClaim1")
    Check(Inventory:GetDailySafe().claimed[1], "免费领取失败")
    Check(Inventory:GetContainerCapacity("safe") == 2, "一级不是两格")
    Check(not Inventory:ClaimDailySafe(1, now), "重复领取被接受")
    Check(not Inventory:ClaimDailySafe(2, now), "未看广告获得二级")
    local callback = function() end
    local calls = 0
    sdkObject["ShowRewardVideoAd"] = function(_, cb) calls = calls + 1; callback = cb; return true end
    Watch(3)
    Watch(3)
    Check(calls == 1, "广告连点发起多个请求")
    callback({ success = false, msg = "embed manual close" })
    Check(Inventory:GetDailySafe().ads[3] == 0 and not Service.IsBusy(), "提前关闭计次或锁未释放")
    callback({ success = true })
    Check(Inventory:GetDailySafe().ads[3] == 0, "重复迟到回调发奖")
    Watch(3)
    callback({ success = true })
    callback({ success = true })
    Check(Inventory:GetDailySafe().ads[3] == 1, "同一广告重复计次")
    Check(not Inventory:GetDailySafe().claimed[3], "三级一次就解锁")
    Watch(3)
    callback({ success = true })
    Check(Inventory:GetDailySafe().claimed[3] and Inventory:GetContainerCapacity("safe") == 6, "三级两次未领取六格")
    for _ = 1, 4 do Watch(4); callback({ success = true }) end
    Check(Inventory:GetDailySafe().claimed[4] and Inventory:GetContainerCapacity("safe") == 9, "四级四次未领取九格")
    Watch(2); callback({ success = true })
    Check(Inventory:GetDailySafe().claimed[2], "二级一次未领取")
    Check(Inventory:GetContainerCapacity("safe") == 9, "后领低级使当前箱降级")
    Check(Inventory:ReceiveLoot("gold", "safe"), "测试物资未放入安全箱")
    local gold, balance = Inventory:GetCount("gold"), Inventory:GetBalance()
    local state = Inventory:GetSnapshot()
    local restored = Inventory.New(0)
    Check(restored:Restore(state), "新字段无法恢复")
    Check(restored:GetDailySafe().claimed[4] and restored:GetContainerCapacity("safe") == 9, "同日重载丢记录或容量")
    local detached = Inventory:GetDailySafe(); detached.ads[4] = 0
    Check(Inventory:GetDailySafe().ads[4] == 4, "快照不是深拷贝")
    now = (Config.Day(now) + 1) * Config.DAY_SECONDS - Config.UTC_OFFSET
    Service.Update(1)
    Check(not Inventory:GetEquipped("safe") and Inventory:GetContainerCapacity("safe") == 0, "午夜仍有过期箱")
    Check(Inventory:GetCount("gold") == gold and Inventory:GetWarehouseCount("gold") == gold and Inventory:GetBalance() == balance,
        "重置丢物资或改余额")
    for level, tier in ipairs(Config.Tiers) do
        Check(not Inventory:GetDailySafe().claimed[level] and Inventory:GetDailySafe().ads[level] == 0
            and Inventory:GetCount(tier.id) == 0, "重置后仍持有箱体或进度")
    end
    sdkObject["ShowRewardVideoAd"] = function() return false end
    Watch(2)
    Check(not Service.IsBusy() and Inventory:GetDailySafe().ads[2] == 0, "无回调拒绝导致永久锁")
    sdkObject["ShowRewardVideoAd"] = function(_, cb) cb({ success = false }); return false end
    Watch(2)
    Check(not Service.IsBusy() and Inventory:GetDailySafe().ads[2] == 0, "同步失败计次")
    sdkObject["ShowRewardVideoAd"] = function(_, cb) callback = cb; return true end
    Watch(2)
    Service.Update(181)
    callback({ success = true })
    Check(not Service.IsBusy() and Inventory:GetDailySafe().ads[2] == 0, "超时后成功回调仍发奖")
    Watch(2)
    now = now + Config.DAY_SECONDS
    callback({ success = true })
    Check(not Inventory:GetDailySafe().claimed[2], "跨午夜广告计入新日")
    Check(Inventory:EnsureDailySafe(now), "次日初始化失败")
    local remote = Config.NewState(now)
    remote.ads[4], remote.claimed[4] = 4, true
    Check(Inventory:MergeDailySafe(remote, now) and Inventory:GetContainerCapacity("safe") == 9, "云记录恢复失败")
    local old = Config.NewState(now - Config.DAY_SECONDS)
    old.claimed[1] = true
    Check(Inventory:MergeDailySafe(old, now) and not Inventory:GetDailySafe().claimed[1], "旧云记录复活")
    local originalCommit = Inventory.Commit
    Inventory.Commit = function() return false, "测试存储失败" end
    local before = Inventory:GetDailySafe().day
    Check(not Inventory:EnsureDailySafe(now + Config.DAY_SECONDS), "存储失败仍重置")
    Check(Inventory:GetDailySafe().day == before and Inventory:GetContainerCapacity("safe") == 9, "失败事务改动内存")
    Inventory.Commit = originalCommit
    Inventory:Restore(Inventory.New(123456):GetSnapshot())
    Inventory.Commit = function() return false, "测试首次初始化失败" end
    Service.Start()
    Check(Inventory.dailySafe == nil, "初始化失败仍写入日状态")
    Inventory.Commit = originalCommit
    Service.Update(1)
    Check(Inventory.dailySafe ~= nil and not Inventory:GetEquipped("safe"), "首次初始化失败后未恢复重置")
    Inventory:EnsureDailySafe(now + Config.DAY_SECONDS)
    now = now + Config.DAY_SECONDS
    Page.Refresh()
    Page.Show()
    print("[安全箱验证] PASS / " .. assertions .. " 项，包含四级容量、广告回调、跨日与物资守恒")
    Config.Now = clock
    sdkObject["ShowRewardVideoAd"] = show
    Inventory:Restore(saved)
    Inventory.storageEnabled = storage
    Service.Stop()
    Page.Show()
    V.finish()
end

local function Wait(frame)
    V.atFrame(frame, function()
        if not Preloader.IsReady() then
            Check(frame < 600, "资源预热没有完成")
            Wait(frame + 20)
            return
        end
        local ok, reason = pcall(Run)
        Config.Now = clock
        sdkObject["ShowRewardVideoAd"] = show
        Inventory.Commit = Inventory.New(0).Commit
        Inventory:Restore(saved)
        Inventory.storageEnabled = storage
        if not ok then error(reason) end
    end)
end
Wait(200)
