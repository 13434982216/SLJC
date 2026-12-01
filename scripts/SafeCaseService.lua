-- 每日安全箱的事务层：领取、广告进度与云同步。
-- 与界面解耦：页面关闭不会把回调写到失效控件，重新打开只需换一个 listener。
local Inventory = require("TradeInventory")
local Config = require("SafeCaseConfig")
local Ad = require("SafeCaseAd")
local Service = {}

-- 状态结构由“按自然日”改为“按到期时间”，使用新的键避免旧格式被误读。
local CLOUD_KEY = "daily_safe_cases_v2"

local generation_ = 0
local running_ = false
---@type SafeCaseAdRequest?
local pendingAd_ = nil
local tick_ = 0
local notify_ = function(_, _) end

local cloudReading_, cloudWriting_, cloudDirty_ = false, false, false
local cloudAvailable_ = false
local cloudMessage_ = "本地保存"
local cloudWait_ = 0

---@param listener fun(message: string, success: boolean)?
function Service.SetListener(listener)
    notify_ = listener or function(_, _) end
end

local function Notify(message, success)
    print("[每日安全箱] " .. message)
    notify_(message, success)
end

function Service.IsBusy()
    return pendingAd_ ~= nil or cloudReading_
end

function Service.GetStorageMessage()
    return cloudMessage_
end

-- ============================================================================
-- 云同步
-- ============================================================================

local function SaveCloud()
    if not cloudAvailable_ then return end
    cloudDirty_ = true
    if cloudWriting_ or cloudReading_ then return end
    cloudDirty_, cloudWriting_, cloudWait_ = false, true, 0
    local token = generation_
    local completed = false
    local snapshot = Inventory:GetDailySafe()
    local function Finished(success)
        if completed or token ~= generation_ or not cloudWriting_ then return end
        completed = true
        cloudWriting_ = false
        cloudMessage_ = success and "安全箱记录已同步" or "本地已保存 · 云同步失败"
    end
    local function SafeFinished(success)
        local handled, err = pcall(Finished, success)
        if not handled then print("[每日安全箱] 写入回调异常：" .. tostring(err)) end
    end
    local ok = pcall(function()
        clientCloud:Set(CLOUD_KEY, snapshot, {
            ok = function() SafeFinished(true) end,
            error = function() SafeFinished(false) end,
            timeout = function() SafeFinished(false) end,
        })
    end)
    if not ok then SafeFinished(false) end
end

function Service.Start()
    running_ = true
    generation_ = generation_ + 1
    pendingAd_, cloudReading_, cloudWriting_, cloudDirty_ = nil, false, false, false
    tick_, cloudWait_ = 0, 0
    local ok, message = Inventory:EnsureDailySafe(Config.Now())
    if not ok then
        Notify(message, false)
        cloudAvailable_ = false
        cloudMessage_ = "本地存档未就绪"
        return
    end
    -- File 在手机端持久化；账号云变量补足预览刷新或换设备后的领取记录。
    cloudAvailable_ = clientCloud ~= nil and tostring(clientCloud.userId or "0") ~= "0"
        and tostring(clientCloud.userId or "") ~= ""
    cloudMessage_ = "本地保存"
    if not cloudAvailable_ then return end
    cloudReading_ = true
    cloudMessage_ = "同步安全箱记录…"
    local token = generation_
    local function Failed()
        if token ~= generation_ or not cloudReading_ then return end
        cloudReading_ = false
        cloudMessage_ = "云端读取失败 · 暂用本地记录"
        -- 读取失败不写空快照覆盖已有云记录。
        cloudAvailable_ = false
    end
    local started = pcall(function()
        clientCloud:Get(CLOUD_KEY, {
            -- 回调查阅真机由原生层异步触发，无法被外层 pcall 捕获：
            -- 回调体内任何异常都会直接抛到引擎导致闪退，这里必须自带兜底。
            ok = function(values)
                local handled, err = pcall(function()
                    if token ~= generation_ or not cloudReading_ then return end
                    local remote = type(values) == "table" and values[CLOUD_KEY] or nil
                    if type(remote) == "string" then
                        local decoded, value = pcall(cjson.decode, remote)
                        remote = decoded and value or nil
                    end
                    if remote ~= nil and not Config.IsValid(remote) then Failed(); return end
                    local merged, reason = Inventory:MergeDailySafe(remote, Config.Now())
                    if not merged then Failed(); Notify(reason, false); return end
                    cloudReading_ = false
                    cloudMessage_ = "安全箱记录已同步"
                    -- 合并后回写，补传上一次失败留在本地的较新进度。
                    SaveCloud()
                end)
                if not handled then
                    print("[每日安全箱] 云端回调异常，已忽略本次记录：" .. tostring(err))
                    Failed()
                end
            end,
            error = Failed, timeout = Failed,
        })
    end)
    if not started then Failed() end
end

function Service.Stop()
    running_ = false
    generation_ = generation_ + 1
    pendingAd_, cloudReading_, cloudWriting_ = nil, false, false
    notify_ = function(_, _) end
end

-- ============================================================================
-- 领取与广告
-- ============================================================================

function Service.Claim(level)
    if Service.IsBusy() then return false end
    local ok, message = Inventory:ClaimDailySafe(level, Config.Now())
    if ok then SaveCloud() end
    Notify(message, ok)
    return ok
end

--- 请求观看一次广告；完整观看后累计一次进度，凑满即自动领取。
---@param level number
function Service.Watch(level)
    if Service.IsBusy() then return false end
    local tier = Config.Tiers[level]
    if not tier or tier.ads == 0 then return false end
    local ok, message = Inventory:EnsureDailySafe(Config.Now())
    if not ok then Notify(message, false); return false end
    local state = Inventory:GetDailySafe()
    local now = Config.Now()
    if state.expiresAt[level] > now or state.ads[level] >= tier.ads then return false end

    local token, requestExpires = generation_, state.expiresAt[level]
    Notify("正在请求广告，完整观看后增加 1 次进度", true)
    -- 回调可能在 Ad.Show 内同步触发：此时 pendingAd_ 还没赋上，必须等赋值后再补一次收口，
    -- 否则同步拒绝会把锁永久留在已完成的请求上。
    local request
    request = Ad.Show(function(result)
        if token ~= generation_ then return end
        if pendingAd_ == request then pendingAd_ = nil end
        if not (result and result.success == true) then
            Notify(Ad.Describe(result), false)
            return
        end
        local recorded, reason = Inventory:RecordDailySafeAd(level, requestExpires, Config.Now())
        if recorded then SaveCloud() end
        Notify(reason, recorded)
        -- 最后一次成功后直接领取；保存失败时保留满进度，允许单独重试领取。
        if recorded and Inventory:GetDailySafe().ads[level] == tier.ads then Service.Claim(level) end
    end)
    pendingAd_ = request
    if request:IsCompleted() then pendingAd_ = nil end
    return true
end

--- 根据当前进度决定按钮行为：免费/已凑满则领取，否则请求广告。
---@param level number
function Service.Activate(level)
    if Service.IsBusy() then return end
    local tier, state = Config.Tiers[level], Inventory:GetDailySafe()
    if not tier or state.expiresAt[level] > Config.Now() then return end
    if state.ads[level] >= tier.ads then Service.Claim(level) else Service.Watch(level) end
end

function Service.Update(dt)
    if not running_ then return end
    dt = math.max(0, dt)
    local ad = pendingAd_
    if ad then ad:Update(dt) end
    if cloudReading_ or cloudWriting_ then
        cloudWait_ = cloudWait_ + dt
        if cloudWait_ >= 20 then
            cloudReading_, cloudWriting_, cloudAvailable_ = false, false, false
            cloudMessage_ = "云同步超时 · 本地已保存"
        end
    end
    tick_ = tick_ + dt
    if tick_ < 1 then return end
    tick_ = 0
    local now = Config.Now()
    local expired = false
    if Inventory.dailySafe ~= nil then
        for level = 1, Config.Count() do
            local expiresAt = Inventory.dailySafe.expiresAt[level] or 0
            if expiresAt > 0 and expiresAt <= now then expired = true; break end
        end
    end
    if Inventory.dailySafe == nil or expired then
        -- 先失效正在播放的旧请求，再原子回库到期箱体内容物。
        if pendingAd_ then
            local stale = pendingAd_ --[[@as SafeCaseAdRequest]]
            stale:Finish({ success = false, msg = "安全箱已到期" })
        end
        local ok, reason = Inventory:EnsureDailySafe(now)
        if ok then
            if reason then Notify(reason, true) end
            SaveCloud()
        end
    elseif cloudDirty_ and not cloudWriting_ and not cloudReading_ then
        -- 即使旧请求失败，新产生但尚未发送的快照也提交一次。
        SaveCloud()
    end
end

return Service
