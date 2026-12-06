-- 财富榜事务层：把本地信用点余额同步到云变量，并提供榜单读取。
-- 与界面解耦：页面只负责渲染；回调可能来自上一次请求，用 generation 丢弃过期结果。
local Inventory = require("TradeInventory")
local NicknameService = require("NicknameService")
local ProfileService = require("ProfileService")
local Avatars = require("AvatarCatalog")
local Frames = require("AvatarFrameCatalog")

local Service = {}

-- 键名带 v3：v2 里混有历史脏数据（回绕负数、unit 变更前的旧值），榜单已重做，
-- 直接换新键让所有玩家按当前余额重新上榜，不再兼容旧记录。
local RANK_KEY_PREFIX = "credit_balance_k_v3"
-- 周以北京时间（UTC+8）为界，与游戏内其他周期性玩法保持一致。
local WEEK_TZ_OFFSET = 8 * 3600
local DAY_SECONDS = 86400
-- 玩家自定义昵称 / 头像的云变量 key，作为排行榜附加字段一并取回。
local NICK_KEY = "player_nickname_v1"
local AVATAR_KEY = "player_avatar_v1"
local FRAME_KEY = "player_frame_v1"
local PROFILE_KEY = "player_profile_v1"
local PUSH_DELAY = 1.5
local FETCH_COUNT = 30

-- 云变量 iscore 是 32 位有符号整数（上限约 21 亿），而本地余额上限是 1e12。
-- 以「千信用点」为单位写入，可表示到 2.1 万亿，是余额上限的两倍多，且不再回绕成负数。
-- 榜单只用于比较大小，展示仍用本地真实余额，千位取整不影响名次。
local UNIT = 1000
local INT32_MAX = 2147483647

-- 不变式：余额上限换算成云变量单位后必须落在 int32 内，否则榜单会再次溢出回绕。
-- 有人调高余额上限却忘了同步 UNIT 时，这里会立即报出来，而不是等玩家余额涨上去才炸。
assert(
    type(Inventory.MaxBalance) ~= "number" or math.floor(Inventory.MaxBalance / UNIT) <= INT32_MAX,
    "财富榜单位过小：余额上限换算后超出 int32，请调大 UNIT")

--- 写入云变量前的余额（千信用点）：非负、且不超过 int32 上限。
---@param balance number
---@return integer
local function ClampForCloud(balance)
    local value = math.floor((tonumber(balance) or 0) / UNIT)
    if value < 0 then return 0 end
    if value > INT32_MAX then return INT32_MAX end
    return value
end

--- 读取榜单时的余额：云变量存的是千信用点，这里还原成真实信用点。
--- 负数与 NaN 都是溢出残留，按 0 处理，不参与排序。
---@param value any
---@return integer
local function SanitizeScore(value)
    local score = tonumber(value)
    if not score or score ~= score or score == math.huge or score == -math.huge then return 0 end
    if score < 0 then return 0 end
    return math.floor(score) * UNIT
end

-- 榜单按自然周（北京时间周一 00:00 切换）分桶：每周用一个独立的云变量键，
-- 新的一周从空榜开始，玩家下次写入余额时自动重新上榜，旧周数据不再参与任何读取。
-- 这样即使没有服务端清扫权限，也能实现「清空排行榜」的效果。
--- 优先使用服务器时间，避免设备时钟被改动后跳周；离线时退回设备时间。
---@return integer
local function Now()
    local clock = common --[[@as {get_server_time: (fun(): integer)?}?]]
    if clock and type(clock.get_server_time) == "function" then
        local ok, value = pcall(clock.get_server_time)
        if ok and type(value) == "number" and value > 0 then return math.floor(value) end
    end
    return os.time()
end

---@param now integer
---@return integer week 自 1970-01-01 起、以周一为界的周序号
local function WeekOf(now)
    local day = math.floor((now + WEEK_TZ_OFFSET) / DAY_SECONDS)
    -- 1970-01-01 是周四，+3 后除以 7 可让周一成为每周边界。
    return math.floor((day + 3) / 7)
end

---@return integer
local function CurrentWeek()
    return WeekOf(Now())
end

---@param week integer
---@return string
local function RankKeyOf(week)
    return RANK_KEY_PREFIX .. "_w" .. tostring(week)
end

local currentWeek_ = CurrentWeek()
local weekTimer_ = 0

---@type fun(week: integer)[]
local weekListeners_ = {}

---@return string 当前周的榜单键
function Service.RankKey()
    return RankKeyOf(currentWeek_)
end

---@return integer 当前周序号
function Service.Week()
    return currentWeek_
end

---@return string 本周日期范围文案，例如 "11-10 ~ 11-16"
function Service.WeekRangeText()
    local day = math.floor((Now() + WEEK_TZ_OFFSET) / DAY_SECONDS)
    local mondayDay = (day + 3) - ((day + 3) % 7)
    local function Stamp(offset)
        return os.date("!%m-%d", (mondayDay + offset) * DAY_SECONDS - WEEK_TZ_OFFSET)
    end
    return Stamp(0) .. " ~ " .. Stamp(6)
end

--- 跨周时回调，页面据此重新拉取新榜。
---@param fn fun(week: integer)
function Service.OnWeekChange(fn)
    weekListeners_[#weekListeners_ + 1] = fn
end

local running_ = false
local available_ = false
local lastPushed_ = -1
local dirty_ = false
local timer_ = 0
local writing_ = false
local generation_ = 0

-- 账号信息可能晚于 Start 就绪，每次查询都重新判定一次。
local function CloudReady()
    return clientCloud ~= nil
        and tostring(clientCloud.userId or "0") ~= "0"
        and tostring(clientCloud.userId or "") ~= ""
end

function Service.IsAvailable()
    available_ = CloudReady()
    return available_
end

--- 切换到新一周：榜单键换成新的空键，并清空上传状态，
--- 让玩家立刻把当前余额写进新键（也就完成了「重新录入」）。
---@param week integer
local function SwitchWeek(week)
    currentWeek_ = week
    lastPushed_, dirty_, timer_, writing_ = -1, true, 0, false
    print("[财富榜] 进入第 " .. tostring(week) .. " 周（" .. Service.WeekRangeText() .. "），榜单已重置为新的一周")
    for _, fn in ipairs(weekListeners_) do
        local ok, err = pcall(fn, week)
        if not ok then print("[财富榜] 周切换回调异常：" .. tostring(err)) end
    end
end

function Service.Start()
    running_ = true
    generation_ = generation_ + 1
    available_ = CloudReady()
    lastPushed_, dirty_, timer_, writing_ = -1, true, 0, false
    weekTimer_ = 0
    currentWeek_ = CurrentWeek()
    print("[财富榜] 云变量" .. (available_ and "可用，余额将自动同步" or "不可用，仅本地展示")
        .. "，本周 " .. Service.WeekRangeText() .. "（第 " .. tostring(currentWeek_) .. " 周）")
end

function Service.Stop()
    running_ = false
    generation_ = generation_ + 1
end

-- ============================================================================
-- TapTap 平台榜上报
-- 只负责把余额提交给 TapTap，玩家在 TapTap App 内查看该榜。
-- 游戏内榜单仍然完全由云变量驱动，这里不读取、不渲染、不影响任何 UI。
-- ============================================================================

-- 后台为当前应用创建的排行榜 ID。
local TAPTAP_LEADERBOARD_ID = "ir8f44grz3m162khm1"

-- 平台榜 score 同样是受限整数，几百亿的真实余额直接提交会溢出/被拒。
-- 与云变量用同一套「千信用点」换算并夹取到 int32，保证排名单调且不会回绕成负数。
local function ScoreForPlatform(balance)
    return ClampForCloud(balance)
end

local taptapLastSubmitted_ = -1
local taptapInFlight_ = false

--- 宿主是否提供平台榜上报能力；旧版运行时没有这些方法。
---@return table?
local function ResolveTapTapSdk()
    local host = sdk --[[@as table?]]
    if type(host) ~= "table" then return nil end
    if type(host.SubmitScores) ~= "function" then return nil end
    return host
end

---@param score number 真实信用点余额
local function SubmitToTapTap(score)
    local host = ResolveTapTapSdk()
    if not host then return end
    if score == taptapLastSubmitted_ or taptapInFlight_ then return end
    taptapInFlight_ = true
    taptapLastSubmitted_ = score
    -- 提交换算后的受限分数，不能用原始余额。
    local payload = ScoreForPlatform(score)
    -- 平台榜回调也由宿主异步触发，必须自带兜底，避免异常直接闪退。
    local function SafeSettle(ok, code, message)
        local handled, err = pcall(function()
            taptapInFlight_ = false
            if not ok then
                -- 失败时撤销记录，余额下次变化还能重试。
                taptapLastSubmitted_ = -1
                print("[平台榜] 上报失败 code=" .. tostring(code) .. " msg=" .. tostring(message))
            end
        end)
        if not handled then print("[平台榜] 回调异常：" .. tostring(err)) end
    end
    local ok, err = pcall(function()
        host:SubmitScores({
            { leaderboardId = TAPTAP_LEADERBOARD_ID, score = payload },
        }, {
            onSuccess = function() SafeSettle(true) end,
            onFailure = function(code, message) SafeSettle(false, code, message) end,
        })
    end)
    if not ok then
        taptapInFlight_ = false
        taptapLastSubmitted_ = -1
        print("[平台榜] 上报调用异常：" .. tostring(err))
    end
end

-- ============================================================================
-- 余额上传：轮询余额变化，防抖后写入云变量
-- ============================================================================

local function Push()
    if not available_ or writing_ then return end
    -- lastPushed_ 记真实余额，避免余额在 int32 上限之上波动时被误判成"没变化"而停止上传。
    local target = math.floor(Inventory:GetBalance())
    if target == lastPushed_ then dirty_ = false; return end
    local payload = ClampForCloud(target)
    writing_ = true
    local completed = false
    local function Done(ok)
        if completed then return end
        completed = true
        writing_ = false
        if ok then
            lastPushed_, dirty_ = target, false
        else
            print("[财富榜] 余额同步失败，稍后重试")
        end
    end
    -- 写入回调同样由宿主异步触发，异常不能抛进引擎。
    local function SafeDone(ok)
        local handled, err = pcall(Done, ok)
        if not handled then print("[财富榜] 写入回调异常：" .. tostring(err)) end
    end
    local called = pcall(function()
        clientCloud:SetInt(Service.RankKey(), payload, {
            ok = function() SafeDone(true) end,
            error = function() SafeDone(false) end,
            timeout = function() SafeDone(false) end,
        })
    end)
    if not called then SafeDone(false) end
end

-- 平台上报独立于云变量：即便云变量不可用也要提交，且带独立节流，
-- 避免宿主拒绝时每帧重试。游戏内榜单不读取这里的结果。
local taptapTimer_ = 0

function Service.Update(dt)
    if not running_ then return end
    -- 每秒检查一次是否跨周（跨零点时不会每帧都去取服务器时间）。
    weekTimer_ = weekTimer_ + math.max(0, dt)
    if weekTimer_ >= 1 then
        weekTimer_ = 0
        local week = CurrentWeek()
        if week ~= currentWeek_ then SwitchWeek(week) end
    end
    -- 平台榜：余额变化后延迟提交，与云变量写入互不影响。
    if ResolveTapTapSdk() then
        local balance = math.floor(Inventory:GetBalance())
        if balance ~= taptapLastSubmitted_ and not taptapInFlight_ then
            taptapTimer_ = taptapTimer_ + math.max(0, dt)
            if taptapTimer_ >= PUSH_DELAY then
                taptapTimer_ = 0
                SubmitToTapTap(balance)
            end
        else
            taptapTimer_ = 0
        end
    end

    if writing_ then return end
    if not available_ then
        available_ = CloudReady()
        if not available_ then return end
    end
    if math.floor(Inventory:GetBalance()) ~= lastPushed_ then dirty_ = true end
    if not dirty_ then return end
    timer_ = timer_ + math.max(0, dt)
    if timer_ >= PUSH_DELAY then
        timer_ = 0
        Push()
    end
end

-- ============================================================================
-- 榜单读取：并发拉取列表、我的排名、总人数，再补齐昵称
-- ============================================================================

---@class LeaderboardEntry
---@field userId number
---@field balance number
---@field nickname string
---@field avatar string? 头像 id，未知或未同步时为 nil
---@field frame string? 头像框 id，未知或未同步时为 nil
---@field profile ProfilePublic? 公开战绩与资产估值
---@field isMe boolean

---@class LeaderboardResult
---@field entries LeaderboardEntry[]
---@field myRank number?
---@field myBalance number
---@field total number

---@param onSuccess fun(result: LeaderboardResult)
---@param onError fun(reason: string)
function Service.Fetch(onSuccess, onError)
    if not Service.IsAvailable() then onError("云变量不可用"); return end
    local token = generation_
    -- userId 在云端可能是数字或字符串，统一成字符串比较，避免自己那行识别不到。
    local rawId = clientCloud.userId
    local myId = rawId and tostring(rawId) or nil
    -- GetUserRank 声明为 number：字符串形式的订阅 ID 会触发类型错误，这里用原始非 nil 值。
    ---@type number
    local myIdNum = tonumber(rawId) or 0
    -- 本次请求绑定当前周的键：即使回调来得晚，也不会跨周串读到新一周的空榜。
    local rankKey = Service.RankKey()
    local list, myRank, myScore, total = nil, nil, nil, nil
    local pending, failed = 3, false

    local function Fail(reason)
        if failed or token ~= generation_ then return end
        failed = true
        onError(reason or "读取失败")
    end

    local function Step()
        if failed or token ~= generation_ then return end
        pending = pending - 1
        if pending > 0 then return end
        local ids = {}
        for _, item in ipairs(list or {}) do ids[#ids + 1] = item.userId end
        local function Finish(nickMap)
            nickMap = nickMap or {}
            if token ~= generation_ then return end
            local entries = {}
            -- 本机昵称是即时生效的权威值：云写入是异步的，榜单读取可能先于写入完成，
            -- 直接用本地昵称覆盖自己的行，避免改完昵称仍显示旧名字。
            local selfNickname = NicknameService.Get()
            local customHits = 0
            for _, item in ipairs(list or {}) do
                local balance = 0
                if type(item.iscore) == "table" then balance = SanitizeScore(item.iscore[rankKey]) end
                -- 自定义昵称优先（Set 写入的字符串），其次平台昵称，最后兜底占位。
                local custom = nil
                if type(item.score) == "table" and type(item.score[NICK_KEY]) == "string" then
                    custom = item.score[NICK_KEY]
                end
                if custom then customHits = customHits + 1 end
                local isMe = myId ~= nil and tostring(item.userId) == myId
                local nickname
                if isMe and selfNickname and selfNickname ~= "" then
                    nickname = selfNickname
                else
                    nickname = custom or nickMap[tostring(item.userId)] or ("玩家" .. tostring(item.userId))
                end
                -- 头像同样优先用本地权威值（自己的），其他玩家读附加字段；未知 id 交给界面回退默认头像。
                ---@type string?
                local avatar
                ---@type string?
                local frame
                ---@type ProfilePublic?
                local profile
                if isMe then
                    avatar = ProfileService.GetAvatar()
                    frame = ProfileService.GetFrame()
                    -- 自己的战绩以本地为准，云端可能还没拿到最新一局。
                    profile = ProfileService.GetPublicSnapshot()
                else
                    if type(item.score) == "table" and type(item.score[AVATAR_KEY]) == "string"
                        and Avatars.Get(item.score[AVATAR_KEY]) then
                        avatar = item.score[AVATAR_KEY]
                    end
                    if type(item.score) == "table" and type(item.score[FRAME_KEY]) == "string"
                        and Frames.Get(item.score[FRAME_KEY]) then
                        frame = item.score[FRAME_KEY]
                    end
                    if type(item.score) == "table" then
                        profile = ProfileService.ParsePublic(item.score[PROFILE_KEY])
                    end
                end
                entries[#entries + 1] = {
                    userId = item.userId,
                    balance = balance,
                    nickname = nickname,
                    avatar = avatar,
                    frame = frame,
                    profile = profile,
                    isMe = isMe,
                }
            end
            -- 云端按回绕后的整数排序，历史数据里已有负数与溢出值，顺序不可信。
            -- 这里按清洗后的余额重排，并对同分保持稳定顺序。
            table.sort(entries, function(a, b)
                if a.balance ~= b.balance then return a.balance > b.balance end
                return tostring(a.userId) < tostring(b.userId)
            end)
            -- 重排会让自己那行的显示名次与云端返回的 myRank 不一致，用本地计算覆盖，
            -- 保证页面上的「我的排名」和列表里的行号一致。
            local localRank = nil
            for index, entry in ipairs(entries) do
                if entry.isMe then localRank = index; break end
            end
            print(string.format("[财富榜] 读取 %d 条，自定义昵称命中 %d 条", #entries, customHits))
            onSuccess({ entries = entries, myRank = localRank or myRank, myBalance = myScore or 0,
                total = total or #entries })
        end
        if #ids == 0 then Finish({}); return end
        -- 昵称查询回调由宿主异步触发，外层 pcall 兜不住；异常必须在此收口，
        -- 否则会直接抛到引擎闪退。任何异常都退化为「没有昵称」继续渲染。
        local function SafeFinish(map)
            local handled, err = pcall(Finish, map)
            if not handled then
                print("[财富榜] 榜单渲染回调异常：" .. tostring(err))
                pcall(Fail, "榜单渲染失败")
            end
        end
        local called = pcall(function()
            GetUserNickname({
                userIds = ids,
                onSuccess = function(nicks)
                    if type(nicks) ~= "table" then SafeFinish({}); return end
                    local map = {}
                    for _, info in ipairs(nicks) do
                        if type(info) == "table" and info.userId ~= nil then
                            map[tostring(info.userId)] = info.nickname
                        end
                    end
                    SafeFinish(map)
                end,
                onError = function() SafeFinish({}) end,
            })
        end)
        if not called then SafeFinish({}) end
    end

    -- 云回调都是宿主异步触发，外层 pcall 兜不住；统一包一层兜底，
    -- 任何异常都按「本次请求失败」收口，绝不把错误抛进引擎。
    local function Guarded(fn)
        return function(...)
            local handled, err = pcall(fn, ...)
            if not handled then
                print("[财富榜] 云端回调异常：" .. tostring(err))
                pcall(Fail, "榜单读取异常")
            end
        end
    end

    local ok1 = pcall(function()
        -- 附加字段 player_nickname_v1：同时取回各玩家用 Set() 写入的自定义昵称。
        clientCloud:GetRankList(rankKey, 0, FETCH_COUNT, {
            ok = Guarded(function(rankList)
                -- 防御脏返回：非数组按空榜处理，条目里缺 userId 的行跳过。
                local clean = {}
                if type(rankList) == "table" then
                    for _, item in ipairs(rankList) do
                        if type(item) == "table" and item.userId ~= nil then clean[#clean + 1] = item end
                    end
                end
                list = clean
                Step()
            end),
            error = Guarded(function(_, reason) Fail(reason or "读取失败") end),
            timeout = Guarded(function() Fail("读取超时") end),
        }, NICK_KEY, AVATAR_KEY, FRAME_KEY, PROFILE_KEY)
    end)
    if not ok1 then Fail("读取失败") end

    local ok2 = pcall(function()
        clientCloud:GetUserRank(myIdNum, rankKey, {
            ok = Guarded(function(rank, score) myRank, myScore = rank, score; Step() end),
            error = Guarded(function() Step() end),
            timeout = Guarded(function() Step() end),
        })
    end)
    if not ok2 then Step() end

    local ok3 = pcall(function()
        clientCloud:GetRankTotal(rankKey, {
            ok = Guarded(function(count) total = count; Step() end),
            error = Guarded(function() Step() end),
            timeout = Guarded(function() Step() end),
        })
    end)
    if not ok3 then Step() end
end

return Service
