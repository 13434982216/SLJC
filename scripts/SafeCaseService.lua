-- 每日权益和广告事务独立于页面，关闭页面不会把回调写到错误控件。
local Inventory = require("TradeInventory")
local Config = require("SafeCaseConfig")
local Service = {}
-- 广告接口在 Watch 时读取，兼容宿主稍后初始化 SDK。
local CLOUD_KEY = "daily_safe_cases_v1"
local generation_ = 0
local running_ = false
local pending_ = false
local elapsed_, tick_ = 0, 0
local finish_ = function() end
local notify_ = function(_, _) end
local cloudReading_, cloudWriting_, cloudDirty_ = false, false, false
local cloudAvailable_ = false
local cloudMessage_ = "本地保存"
local cloudWait_ = 0

function Service.IsBusy()
    return pending_ or cloudReading_
end

function Service.SetListener(listener)
    notify_ = listener or function(_, _) end
end

local function Notify(message, success)
    print("[每日安全箱] " .. message)
    notify_(message, success)
end

function Service.GetStorageMessage()
    return cloudMessage_
end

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
        cloudMessage_ = success and "今日记录已同步" or "本地已保存 · 云同步失败"
        -- dirty 只代表在途期间新增的记录，失败的旧请求不自动重试。
    end
    local ok = pcall(function()
        clientCloud:Set(CLOUD_KEY, snapshot, {
            ok = function() Finished(true) end,
            error = function() Finished(false) end,
            timeout = function() Finished(false) end,
        })
    end)
    if not ok then Finished(false) end
end

function Service.Start()
    running_ = true
    generation_ = generation_ + 1
    pending_, cloudReading_, cloudWriting_, cloudDirty_ = false, false, false, false
    tick_, elapsed_, cloudWait_ = 0, 0, 0
    local ok, message = Inventory:EnsureDailySafe(Config.Now())
    if not ok then
        Notify(message, false)
        cloudAvailable_ = false
        cloudMessage_ = "本地存档未就绪"
        return
    end
    -- File 在手机端持久化；账号云变量补足预览刷新后的当天记录。
    cloudAvailable_ = clientCloud ~= nil and tostring(clientCloud.userId or "0") ~= "0"
        and tostring(clientCloud.userId or "") ~= ""
    cloudMessage_ = "本地保存"
    if not cloudAvailable_ then return end
    cloudReading_ = true
    cloudMessage_ = "同步今日领取记录…"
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
            ok = function(values)
                if token ~= generation_ or not cloudReading_ then return end
                local remote = values and values[CLOUD_KEY]
                if type(remote) == "string" then
                    local decoded, value = pcall(cjson.decode, remote)
                    remote = decoded and value or nil
                end
                if remote ~= nil and not Config.IsValid(remote) then Failed(); return end
                local merged, reason = Inventory:MergeDailySafe(remote, Config.Now())
                if not merged then Failed(); Notify(reason, false); return end
                cloudReading_ = false
                cloudMessage_ = "今日记录已同步"
                -- 合并后回写，补传上一次失败留在本地的较新进度。
                SaveCloud()
            end,
            error = Failed, timeout = Failed,
        })
    end)
    if not started then Failed() end
end

function Service.Claim(level)
    if Service.IsBusy() then return false end
    local ok, message = Inventory:ClaimDailySafe(level, Config.Now())
    if ok then SaveCloud() end
    Notify(message, ok)
    return ok
end

---@param requestAd? fun(callback: function): boolean 验证时注入 SDK 替身，正式入口省略
function Service.Watch(level, requestAd)
    if Service.IsBusy() then return false end
    local tier = Config.Tiers[level]
    if not tier or tier.ads == 0 then return false end
    local ok, message = Inventory:EnsureDailySafe(Config.Now())
    if not ok then Notify(message, false); return false end
    local state = Inventory:GetDailySafe()
    if state.claimed[level] or state.ads[level] >= tier.ads then return false end
    pending_, elapsed_ = true, 0
    local token, requestDay = generation_, state.day
    local completed, callbackFired = false, false
    local function Finish(result)
        if completed or token ~= generation_ then return end
        completed, pending_ = true, false
        finish_ = function() end
        if type(result) ~= "table" or result.success ~= true then
            local cancelled = type(result) == "table" and result.msg == "embed manual close"
            Notify(cancelled and "需完整观看广告才能增加进度" or "广告暂不可用或未完成，次数未增加，请稍后重试", false)
            return
        end
        local recorded, reason = Inventory:RecordDailySafeAd(level, requestDay, Config.Now())
        if recorded then SaveCloud() end
        Notify(reason, recorded)
        -- 最后一次成功后直接领取；保存失败时保留满进度，允许单独重试领取。
        if recorded and Inventory:GetDailySafe().ads[level] == tier.ads then Service.Claim(level) end
    end
    finish_ = Finish
    Notify("正在请求广告，完整观看后增加 1 次进度", true)
    local called, accepted = pcall(function()
        local function Callback(result)
            callbackFired = true
            Finish(result)
        end
        if requestAd then return requestAd(Callback) end
        local adSDK = sdk --[[@as {ShowRewardVideoAd: fun(self: table, callback: function): boolean}]]
        return adSDK:ShowRewardVideoAd(Callback)
    end)
    if (not called or accepted ~= true) and not callbackFired then Finish({ success = false }) end
    return called and accepted == true
end

function Service.Update(dt)
    if not running_ then return end
    dt = math.max(0, dt)
    if pending_ then
        elapsed_ = elapsed_ + dt
        if elapsed_ >= 180 then finish_({ success = false, msg = "timeout" }) end
    end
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
    local oldDay = Inventory:GetDailySafe().day
    local now = Config.Now()
    if Inventory.dailySafe == nil or oldDay ~= Config.Day(now) then
        -- 先失效正在播放的旧日请求，再原子回库内容物并重置权益。
        if pending_ then finish_({ success = false, msg = "expired" }) end
        local ok, reason = Inventory:EnsureDailySafe(now)
        Notify(reason, ok)
        if ok then SaveCloud() end
    elseif cloudDirty_ and not cloudWriting_ and not cloudReading_ then
        -- 即使旧请求失败，新产生但尚未发送的快照也提交一次。
        SaveCloud()
    end
end

function Service.Stop()
    running_ = false
    generation_ = generation_ + 1
    pending_, cloudReading_, cloudWriting_ = false, false, false
    finish_, notify_ = function() end, function(_, _) end
end

return Service
