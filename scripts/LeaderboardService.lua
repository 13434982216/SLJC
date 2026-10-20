-- 财富榜事务层：把本地信用点余额同步到云变量，并提供榜单读取。
-- 与界面解耦：页面只负责渲染；回调可能来自上一次请求，用 generation 丢弃过期结果。
local Inventory = require("TradeInventory")
local NicknameService = require("NicknameService")

local Service = {}

local RANK_KEY = "credit_balance_v1"
-- 玩家自定义昵称的云变量 key（由 NicknameService 写入），作为排行榜附加字段取回。
local NICK_KEY = "player_nickname_v1"
local PUSH_DELAY = 1.5
local FETCH_COUNT = 30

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

function Service.Start()
    running_ = true
    generation_ = generation_ + 1
    available_ = CloudReady()
    lastPushed_, dirty_, timer_, writing_ = -1, true, 0, false
    print("[财富榜] 云变量" .. (available_ and "可用，余额将自动同步" or "不可用，仅本地展示"))
end

function Service.Stop()
    running_ = false
    generation_ = generation_ + 1
end

-- ============================================================================
-- 余额上传：轮询余额变化，防抖后写入云变量
-- ============================================================================

local function Push()
    if not available_ or writing_ then return end
    local target = math.floor(Inventory:GetBalance())
    if target == lastPushed_ then dirty_ = false; return end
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
    local called = pcall(function()
        clientCloud:SetInt(RANK_KEY, target, {
            ok = function() Done(true) end,
            error = function() Done(false) end,
            timeout = function() Done(false) end,
        })
    end)
    if not called then Done(false) end
end

function Service.Update(dt)
    if not running_ or writing_ then return end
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
    local myId = clientCloud.userId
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
                if type(item.iscore) == "table" then balance = item.iscore[RANK_KEY] or 0 end
                -- 自定义昵称优先（Set 写入的字符串），其次平台昵称，最后兜底占位。
                local custom = nil
                if type(item.score) == "table" and type(item.score[NICK_KEY]) == "string" then
                    custom = item.score[NICK_KEY]
                end
                if custom then customHits = customHits + 1 end
                local isMe = item.userId == myId
                local nickname
                if isMe and selfNickname and selfNickname ~= "" then
                    nickname = selfNickname
                else
                    nickname = custom or nickMap[tostring(item.userId)] or ("玩家" .. tostring(item.userId))
                end
                entries[#entries + 1] = {
                    userId = item.userId,
                    balance = balance,
                    nickname = nickname,
                    isMe = isMe,
                }
            end
            print(string.format("[财富榜] 读取 %d 条，自定义昵称命中 %d 条", #entries, customHits))
            onSuccess({ entries = entries, myRank = myRank, myBalance = myScore or 0,
                total = total or #entries })
        end
        if #ids == 0 then Finish({}); return end
        local called = pcall(function()
            GetUserNickname({
                userIds = ids,
                onSuccess = function(nicks)
                    local map = {}
                    for _, info in ipairs(nicks or {}) do map[tostring(info.userId)] = info.nickname end
                    Finish(map)
                end,
                onError = function() Finish({}) end,
            })
        end)
        if not called then Finish({}) end
    end

    local ok1 = pcall(function()
        -- 附加字段 player_nickname_v1：同时取回各玩家用 Set() 写入的自定义昵称。
        clientCloud:GetRankList(RANK_KEY, 0, FETCH_COUNT, {
            ok = function(rankList) list = rankList or {}; Step() end,
            error = function(_, reason) Fail(reason) end,
            timeout = function() Fail("读取超时") end,
        }, NICK_KEY)
    end)
    if not ok1 then Fail("读取失败") end

    local ok2 = pcall(function()
        clientCloud:GetUserRank(myId, RANK_KEY, {
            ok = function(rank, score) myRank, myScore = rank, score; Step() end,
            error = function() Step() end,
            timeout = function() Step() end,
        })
    end)
    if not ok2 then Step() end

    local ok3 = pcall(function()
        clientCloud:GetRankTotal(RANK_KEY, {
            ok = function(count) total = count; Step() end,
            error = function() Step() end,
            timeout = function() Step() end,
        })
    end)
    if not ok3 then Step() end
end

return Service
