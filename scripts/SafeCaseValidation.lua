-- 仅通过 -validate-test 运行；内存账户与 SDK 替身，不发真实广告或修改玩家存档。
local UI = require("urhox-libs/UI")
local Inventory = require("TradeInventory")
local Config = require("SafeCaseConfig")
local Ad = require("SafeCaseAd")
local Service = require("SafeCaseService")
local Page = require("SafeCaseUI")
local Preloader = require("ResourcePreloader")
---@type {atFrame: fun(frame: integer, callback: function), finish: fun(), assert: fun(value: any, message: string?)}
local V = _G["V"]

local saved = Inventory:GetSnapshot()
local storage = Inventory.storageEnabled
local clock = Config.Now

-- SDK 替身：默认拒绝，用例按需替换。
local stub = { ShowRewardVideoAd = function() return false end }
Ad.SetSdk(stub)

local now = 1792227600
---@type fun(value: any, message: string?)
local Check = V.assert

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

-- 记录下一次广告回调，供用例手动触发；保留引用以便验证迟到回调。
local pendingCallback = nil
local adCalls = 0
local function AcceptAd()
    stub.ShowRewardVideoAd = function(_, cb) adCalls = adCalls + 1; pendingCallback = cb; return true end
end
local function RejectAd()
    stub.ShowRewardVideoAd = function() return false end
end
local function TakeCallback()
    local cb = pendingCallback
    pendingCallback = nil
    assert(cb, "没有待触发的广告回调")
    return cb
end
local function Complete()
    TakeCallback()({ success = true })
end

local function Run()
    Inventory.storageEnabled = false
    Config.Now = function() return now end
    Inventory:Restore(Inventory.New(123456):GetSnapshot())
    Service.Stop()
    Service.Start()
    -- 无头验证没有昵称，强制设置弹窗会盖住部署页，先跳过它。
    local NicknameUI = require("NicknameUI")
    if NicknameUI.IsVisible() then NicknameUI.Hide() end
    local DeploymentUI = require("DeploymentUI")
    DeploymentUI.Show()
    Click("openSafeCases")
    Check(Page.IsVisible(), "部署入口没有打开领取页")

    -- 默认账号自带基础箱：首次启用时从当前时刻起算 12 小时。
    Check(Inventory:GetSafeRemaining(1, now) == Config.VALID_SECONDS, "初始基础箱未开始计时")
    Check(Inventory:GetContainerCapacity("safe") == 2, "初始基础箱容量异常")
    Check(not Inventory:ClaimDailySafe(1, now), "初始基础箱有效期内重复领取被接受")
    Check(not Inventory:ClaimDailySafe(2, now), "未看广告获得二级")

    -- 广告锁：连点只发起一次请求。
    adCalls = 0
    AcceptAd()
    Service.Watch(3)
    Service.Watch(3)
    Check(adCalls == 1, "广告连点发起多个请求")
    Check(Service.IsBusy(), "广告在途时未上锁")

    -- 提前关闭不计次，且迟到的成功回调也不能补发。
    local first = TakeCallback()
    first({ success = false, msg = "embed manual close" })
    Check(Inventory:GetDailySafe().ads[3] == 0 and not Service.IsBusy(), "提前关闭计次或锁未释放")
    first({ success = true })
    Check(Inventory:GetDailySafe().ads[3] == 0, "迟到回调重复计次")

    -- 预览广告在同一 UI 树中新建默认 zIndex 浮层，必须盖过安全箱页。
    local root = UI.GetRoot()
    assert(root, "缺少游戏 UI 根节点")
    local overlay = UI.Panel { position = "absolute", top = 0, left = 0,
        width = "100%", height = "100%", backgroundColor = { 0, 0, 0, 255 } }
    overlay:AddChild(UI.Button { id = "safeCaseTestAdClose", text = "关闭测试广告",
        width = 160, height = 44, onClick = function()
            UI.PopOverlay(overlay)
            overlay:Remove()
            overlay:Destroy()
            TakeCallback()({ success = false, msg = "embed manual close" })
        end })
    AcceptAd()
    Service.Watch(3)
    -- 模拟宿主异步创建：下一次业务更新也必须抬升浮层。
    root:AddChild(overlay)
    UI.PushOverlay(overlay)
    Service.Update(0)
    local renderOrder = root:GetRenderChildren()
    Check(renderOrder[#renderOrder] == overlay, "广告画面被游戏页面遮住")
    Check(UI.IsEnabled() and Page.IsVisible(), "广告期间关闭了整个 UI 或丢失原页面")
    Page.HandleKey(KEY_ESCAPE)
    Check(Page.IsVisible(), "广告期间返回键关闭了底层安全箱页")
    Click("safeCaseTestAdClose")
    Check(UI.GetTopOverlay() ~= overlay and not Service.IsBusy(), "广告关闭后浮层或业务锁未释放")
    Check(Inventory:GetDailySafe().ads[3] == 0, "关闭测试广告错误计次")

    -- 挂起期间没有游戏 dt，恢复后仍须按现实时间解除过期请求。
    local timedOut = false
    local suspended = Ad.New(function(result) timedOut = result.success == false end)
    suspended.startedAt_ = os.time() - 181
    suspended:Update(0)
    Check(timedOut and suspended:IsCompleted(), "挂起恢复后零 dt 无法触发超时")

    -- 一次完整观看 = 一次进度；三级需两次。
    AcceptAd()
    Service.Watch(3)
    local second = TakeCallback()
    second({ success = true })
    second({ success = true })
    Check(Inventory:GetDailySafe().ads[3] == 1, "同一广告重复计次")
    Check(Inventory:GetDailySafe().expiresAt[3] == 0, "三级一次就解锁")
    Service.Watch(3); Complete()
    Check(Inventory:GetDailySafe().expiresAt[3] > now and Inventory:GetContainerCapacity("safe") == 6, "三级两次未领取六格")

    -- 四级需四次，且后领低级不降级。
    for _ = 1, 4 do Service.Watch(4); Complete() end
    Check(Inventory:GetDailySafe().expiresAt[4] > now and Inventory:GetContainerCapacity("safe") == 9, "四级四次未领取九格")
    Service.Watch(2); Complete()
    Check(Inventory:GetDailySafe().expiresAt[2] > now, "二级一次未领取")
    Check(Inventory:GetContainerCapacity("safe") == 9, "后领低级使当前箱降级")

    -- 存档往返与深拷贝。
    Check(Inventory:ReceiveLoot("gold", "safe"), "测试物资未放入安全箱")
    local gold, balance = Inventory:GetCount("gold"), Inventory:GetBalance()
    local restored = Inventory.New(0)
    Check(restored:Restore(Inventory:GetSnapshot()), "新字段无法恢复")
    Check(restored:GetDailySafe().expiresAt[4] > now and restored:GetContainerCapacity("safe") == 9, "重载丢记录或容量")
    local detached = Inventory:GetDailySafe(); detached.ads[4] = 0
    Check(Inventory:GetDailySafe().ads[4] == 4, "快照不是深拷贝")

    -- 到期回收：物资回库，权益清零。
    now = now + Config.VALID_SECONDS
    Service.Update(1)
    Check(Inventory:GetContainerCapacity("safe") == 0, "到期后仍装备过期箱")
    Check(Inventory:GetCount("gold") == gold and Inventory:GetWarehouseCount("gold") == gold
        and Inventory:GetBalance() == balance, "到期回收丢物资或改余额")
    for level, tier in ipairs(Config.Tiers) do
        Check(Inventory:GetSafeRemaining(level, now) == 0 and Inventory:GetDailySafe().ads[level] == 0
            and Inventory:GetCount(tier.id) == 0, "到期后仍持有箱体或进度")
    end

    -- 各级独立计时：先领的箱子先到期，不影响后领的高级箱。
    Check(Inventory:ClaimDailySafe(1, now), "到期后无法重新领取")
    now = now + Config.VALID_SECONDS / 2
    for _ = 1, 4 do Service.Watch(4); Complete() end
    Check(Inventory:GetContainerCapacity("safe") == 9, "重新领取高级箱失败")
    -- 一级先到期时只回收一级，四级仍有效并保持装备。
    now = now + Config.VALID_SECONDS / 2 + 1
    Service.Update(1)
    Check(Inventory:GetSafeRemaining(1, now) == 0, "一级到期后未回收")
    Check(Inventory:GetSafeRemaining(4, now) > 0, "四级被一并回收")
    Check(Inventory:GetEquipped("safe") and Inventory:GetEquipped("safe").id == "safe_top", "过期低级箱连带卸下高级箱")
    Check(Inventory:GetCount("safe_basic") == 0 and Inventory:GetCount("safe_top") == 1, "回收了未到期的箱体")

    -- 二级此时尚未领取，可继续验证失败路径。
    -- 失败路径不锁死：无回调、同步失败、超时、跨期。
    RejectAd()
    Service.Watch(2)
    Check(not Service.IsBusy() and Inventory:GetDailySafe().ads[2] == 0, "无回调拒绝导致永久锁")
    stub.ShowRewardVideoAd = function(_, cb) cb({ success = false }); return false end
    Service.Watch(2)
    Check(not Service.IsBusy() and Inventory:GetDailySafe().ads[2] == 0, "同步失败计次")

    -- 超时后锁必须释放，且迟到成功回调不再发奖。
    AcceptAd()
    Service.Watch(2)
    Check(Service.IsBusy(), "超时用例前置条件不成立")
    local late = TakeCallback()
    Service.Update(181)
    Check(not Service.IsBusy() and Inventory:GetDailySafe().ads[2] == 0, "超时后未释放锁")
    late({ success = true })
    Check(Inventory:GetDailySafe().ads[2] == 0, "超时后成功回调仍发奖")

    -- 广告在途期间该等级被云端记录判为已领取，迟到回调不能改写进度。
    AcceptAd()
    Service.Watch(3)
    local stale = TakeCallback()
    local remote = Config.NewState()
    remote.expiresAt[3], remote.ads[3] = now + 1000, Config.Tiers[3].ads
    Check(Inventory:MergeDailySafe(remote, now), "在途广告用例前置合并失败")
    stale({ success = true })
    Check(Inventory:GetDailySafe().ads[3] == Config.Tiers[3].ads
        and Inventory:GetSafeRemaining(3, now) > 0, "状态变化后的迟到回调改写了进度")

    -- 云记录合并：有效期内的记录恢复，已过期的记录不复活。
    Check(Inventory:EnsureDailySafe(now), "过期清理失败")
    local older = Config.NewState()
    older.expiresAt[1], older.ads[1] = now - 1, 0
    Check(Inventory:MergeDailySafe(older, now) and Inventory:GetSafeRemaining(1, now) == 0, "过期云记录复活")

    -- 上一轮已领取的云端快照携带满额广告次数，不能把这份进度带进新一轮。
    local staleFull = Config.NewState()
    staleFull.expiresAt[2], staleFull.ads[2] = now - 1, Config.Tiers[2].ads
    Check(Inventory:MergeDailySafe(staleFull, now), "过期满额云记录合并被拒")
    Check(Inventory:GetSafeRemaining(2, now) == 0 and Inventory:GetDailySafe().ads[2] == 0,
        "过期云记录的广告次数复活成满额")
    Check(not Inventory:ClaimDailySafe(2, now), "过期云记录让新一轮免看广告直接领取")

    -- 旧版遗留的本地/云端快照：到期且满额、且没有版本标记，必须一次性纠正。
    local staleV1 = Config.NewState()
    staleV1.version = nil
    staleV1.expiresAt[2], staleV1.ads[2] = now - 1, Config.Tiers[2].ads
    Check(Inventory:MergeDailySafe(staleV1, now), "旧版云快照合并被拒")
    Check(Inventory:GetDailySafe().ads[2] == 0, "旧版云快照的满额进度未被清理")
    Check(not Inventory:ClaimDailySafe(2, now), "旧版云快照让新一轮免看广告直接领取")

    -- 清理只针对到期满额：生效中的箱体和真实的部分进度必须保留。
    local keep = Config.NewState()
    keep.version = nil
    keep.expiresAt[1], keep.ads[1] = now + 1000, Config.Tiers[1].ads
    keep.ads[4] = 2
    Check(Config.ResanitizeAds(keep, now) == false, "误清了合法进度")
    Check(keep.ads[4] == 2 and keep.expiresAt[1] == now + 1000, "合法进度或生效箱体被改动")
    Check(keep.version == Config.STATE_VERSION and Config.ResanitizeAds(keep, now) == false,
        "版本号未升级或重复清理")

    -- 存储失败不能产生半截状态。
    local originalCommit = Inventory.Commit
    Inventory.Commit = function() return false, "测试存储失败" end
    local before = Inventory:GetDailySafe().expiresAt[4]
    Check(not Inventory:EnsureDailySafe(before + 1), "存储失败仍回收")
    Check(Inventory:GetDailySafe().expiresAt[4] == before and Inventory:GetContainerCapacity("safe") == 9, "失败事务改动内存")
    Inventory.Commit = originalCommit

    Inventory:Restore(Inventory.New(123456):GetSnapshot())
    Inventory.Commit = function() return false, "测试首次初始化失败" end
    Service.Start()
    Check(Inventory.dailySafe == nil, "初始化失败仍写入状态")
    Inventory.Commit = originalCommit
    Service.Update(1)
    Check(Inventory.dailySafe ~= nil and Inventory:GetSafeRemaining(1, now + 1) > 0,
        "首次初始化失败后未按当前持有重新开始计时")

    Page.Refresh()
    Page.Show()
    print("[安全箱验证] 四级容量、广告回调、限时到期与物资守恒全部通过")
end

local function Restore()
    Config.Now = clock
    Ad.SetSdk(nil)
    Inventory:Restore(saved)
    Inventory.storageEnabled = storage
    Service.Stop()
    Service.Start()
    Page.Show()
end

local function Wait(frame)
    V.atFrame(frame, function()
        if not Preloader.IsReady() then
            assert(frame < 600, "资源预热没有完成")
            Wait(frame + 20)
            return
        end
        local ok, reason = pcall(Run)
        Restore()
        if not ok then error(reason) end
        V.finish()
    end)
end
Wait(200)
