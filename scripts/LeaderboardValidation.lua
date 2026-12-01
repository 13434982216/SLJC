-- 财富榜验证：页面构建完成后打开，断言关键控件、脏数据清洗与按周重置。
local UI = require("urhox-libs/UI")
local Service = require("LeaderboardService")
local Inventory = require("TradeInventory")

---@type {atFrame: fun(frame: integer, callback: function), assert: fun(cond: any, msg: string?), finish: fun()}
local V = _G["V"]

-- runtime 会把 -validate-test 脚本加载两次；第二次会覆盖第一次注册的同一帧回调。
-- 用全局标记保证只注册一轮，第二遍直接跳过。
local GUARD = "__leaderboard_validation_registered"
if _G[GUARD] then return end
_G[GUARD] = true

-- ============================================================================
-- 脏数据回归：云变量 iscore 是 int32，历史记录里存在回绕产生的负数。
-- 用桩替掉 clientCloud，喂入负余额与超 int32 的余额，验证清洗与重排。
-- ============================================================================
local CLAMP = 2147483647
-- 云变量以千信用点为单位存储，桩数据必须按同样的单位构造。
-- key 按周生成，必须取当前周的键，否则桩数据取不到分数、回归会失真。
local function K(credits) return math.floor(credits / 1000) end

local function CheckDirtyData()
    local originalCloud = _G["clientCloud"]
    local originalNickname = GetUserNickname
    local written = {}
    local originalBalance = Inventory.balance
    -- 当前周的榜单键：桩数据的 iscore 必须用同一个键，Service 才会读到分数。
    local rankKey = Service.RankKey()
    _G["clientCloud"] = {
        userId = 999,
        SetInt = function(_, _, value, events)
            written[#written + 1] = value
            if events and events.ok then events.ok() end
        end,
        GetRankList = function(_, _, _, _, events)
            -- 模拟云端按回绕后的整数排序：负数排到了最前面
            events.ok({
                { userId = 2, iscore = { [rankKey] = -1005069 } },
                { userId = 1, iscore = { [rankKey] = K(45985300) } },
                { userId = 3, iscore = { [rankKey] = K(1198326200) } },
                { userId = 999, iscore = { [rankKey] = K(136330100) } },
            })
        end,
        GetUserRank = function(_, _, _, events) events.ok(2, K(136330100)) end,
        GetRankTotal = function(_, _, events) events.ok(4) end,
    }
    GetUserNickname = function(opts) opts.onSuccess({}) end

    local result = nil
    Service.Fetch(function(r) result = r end, function() error("脏数据回归：读取不应失败") end)

    assert(result, "脏数据回归：必须拿到结果")
    assert(result.entries[1].userId == 3, "溢出数据未重排：第 1 名应为余额最高者")
    assert(result.entries[2].userId == 999, "重排后第 2 名错误")
    assert(result.entries[3].userId == 1, "重排后第 3 名错误")
    assert(result.entries[4].userId == 2, "负余额应被清洗并排到最后")
    for _, entry in ipairs(result.entries) do
        assert(entry.balance >= 0, "榜单余额不应为负：" .. tostring(entry.balance))
    end
    assert(result.entries[4].balance == 0, "负余额必须按 0 处理")
    -- 读取端必须把千单位还原成真实信用点，否则榜单金额会缩小 1000 倍。
    assert(result.entries[3].balance == 45985000,
        "千单位未还原，实际 " .. tostring(result.entries[3].balance))
    assert(result.myRank == 2, "我的排名应与重排后的行号一致，实际 " .. tostring(result.myRank))

    -- 写入侧：余额必须按千单位换算，且不因超 int32 而回绕成负数。
    Service.Start()
    Inventory.balance = 5000000000000
    Service.Update(2.0)
    assert(written[1] == CLAMP, "超上限余额未夹取，实际写入 " .. tostring(written[1]))
    Inventory.balance = 136330100
    Service.Update(2.0)
    assert(written[2] == K(136330100), "千单位换算错误，实际写入 " .. tostring(written[2]))
    -- 余额上限 1e12 换算后仍远低于 int32 上限，不会再有回绕。
    Inventory.balance = 1000000000000
    Service.Update(2.0)
    assert(written[3] == 1000000000, "余额上限换算错误，实际写入 " .. tostring(written[3]))
    assert(written[3] < CLAMP, "余额上限换算后不应触及 int32 上限")

    Service.Stop()
    Inventory.balance = originalBalance
    _G["clientCloud"], GetUserNickname = originalCloud, originalNickname
    print("[财富榜验证] 脏数据回归通过：负数清零、千单位换算、名次重排")
end

-- 与其它验证脚本一致：单个 Wait 循环等预热完成，所有用例一次跑完再 finish。
-- 不用多个固定帧号，避免 Open 递归注册的帧号与手写用例撞车。
local function Run()
    local root = UI.GetRoot()
    assert(root, "根控件存在")
    -- 验证脚本与 main.lua 各自 require 了 LeaderboardUI，Page.root_ 在验证实例里是 nil，
    -- Page.Show() 会直接返回。这里直接操作 UI 树上的可见性。
    local screen = root:FindById("leaderboardScreen") --[[@as Panel?]]
    assert(screen, "财富榜页面已显示")
    assert(root:FindById("leaderboardTitle"), "标题控件存在")
    assert(root:FindById("leaderboardBack"), "返回按钮存在")
    assert(root:FindById("leaderboardRow1"), "榜首行存在")
    assert(root:FindById("leaderboardMyRank"), "我的排名控件存在")
    local medal = root:FindById("leaderboardMedal1")
    local badge = root:FindById("leaderboardTitleBadge1")
    assert(medal, "榜首勋章控件存在")
    assert(medal.props.backgroundImage == "image/runner_king_medal.png", "榜首勋章图标已配置")
    assert(badge, "榜首称号控件存在")
    assert(badge.props.text == "跑刀王", "榜首称号为跑刀王")
    assert(root:FindById("leaderboardMyTitle"), "我的称号展示控件存在")
    print("[财富榜验证] 页面存在，云变量=" .. tostring(Service.IsAvailable()))

    CheckDirtyData()

    local week = Service.Week()
    local key = Service.RankKey()
    assert(type(key) == "string" and #key > 0, "榜单键必须是非空字符串")
    assert(key == Service.RankKey(), "同一周内榜单键必须稳定")
    assert(key:find(tostring(week), 1, true) ~= nil, "榜单键必须包含当前周序号")
    assert(#Service.WeekRangeText() > 0, "本周日期文案不能为空")
    print("[财富榜验证] 周重置通过：第 " .. tostring(week) .. " 周，键=" .. key
        .. "，区间=" .. Service.WeekRangeText())

    -- 收尾验证隐藏：直接操作 UI 树（Page 实例不同，Page.Hide 无效）。
    screen:Hide()
    assert(screen:IsVisible() == false, "隐藏后页面不可见")
    print("[财富榜验证] 完成")
end

local function Wait(frame)
    V.atFrame(frame, function()
        local root = UI.GetRoot()
        if not root or not root:FindById("leaderboardRow1") then
            assert(frame < 900, "榜单页面没有构建完成")
            Wait(frame + 20)
            return
        end
        local screen = root:FindById("leaderboardScreen") --[[@as Panel?]]
        if screen then screen:Show() end
        local ok, reason = pcall(Run)
        if not ok then error(reason) end
        V.finish()
    end)
end

Wait(200)
