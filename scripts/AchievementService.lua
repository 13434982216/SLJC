-- 成就上报层：把游戏事件翻译成 TapTap 成就写入。
-- 成就 ID 与后台定义严格一致，改名会导致找不到成就，不要随手改动。
-- 宿主 SDK 可能晚于本模块就绪，上报接口在调用时读取全局 sdk。
local Inventory = require("TradeInventory")
local WishConfig = require("WishPoolConfig")

local Service = {}

-- 与 TapTap 后台成就定义一一对应。
local ID = {
    firstExtract = "first_extract",
    extract10 = "extract_10",
    extract25 = "extract_25",
    open100 = "open_100",
    firstRed = "first_red",
    bigHaul = "big_haul",
    wallDoors = "wall_doors",
    safeNoMiss = "safe_no_miss",
    firstWish = "first_wish",
    wish20 = "wish_20",
    wishJackpot = "wish_jackpot",
    wishStolen5 = "wish_stolen_5",
    wishRedDupe = "wish_red_dupe",
}

-- 与成就简介里写的 500 万保持一致。
local BIG_HAUL_VALUE = 5000000

-- 后台把 wish_20 / wish_stolen_5 都建成了 totalSteps = 1，已发布后又不能改步数，
-- 因此这两个累计目标在本地计数，达标后再用 UnlockAchievement 解锁。
local LOCAL_COUNTERS = {
    [ID.wish20] = { goal = 20, file = "achievement_wish_count.json" },
    [ID.wishStolen5] = { goal = 5, file = "achievement_wish_stolen_count.json" },
}

local registered_ = false
-- 一次性成就只在本局内去重；已解锁事实由平台维护，重启后重复调用是安全的。
---@type table<string, boolean>
local unlocked_ = {}

---@return table?
local function ResolveSdk()
    local host = sdk
    if type(host) ~= "table" then return nil end
    if type(host.UnlockAchievement) ~= "function" then return nil end
    return host
end

---@param id string
---@return boolean
local function Unlock(id)
    local host = ResolveSdk()
    if not host then return false end
    if unlocked_[id] then return false end
    unlocked_[id] = true
    local ok, err = pcall(function() host:UnlockAchievement(id) end)
    if not ok then
        -- 调用异常时撤销去重标记，让后续同类事件还能重试。
        unlocked_[id] = nil
        print("[成就] 解锁调用异常 id=" .. id .. " err=" .. tostring(err))
        return false
    end
    print("[成就] 请求解锁 " .. id)
    return true
end

---@param id string
---@param steps integer
---@return boolean
local function Increment(id, steps)
    local host = ResolveSdk()
    if not host then return false end
    if type(steps) ~= "number" or steps < 1 then return false end
    local ok, err = pcall(function() host:IncrementAchievement(id, steps) end)
    if not ok then
        print("[成就] 累加调用异常 id=" .. id .. " err=" .. tostring(err))
        return false
    end
    print("[成就] 请求累加 " .. id .. " +" .. steps)
    return true
end

---@param path string
---@return integer
local function ReadCount(path)
    if not fileSystem:FileExists(path) then return 0 end
    local file = File(path, FILE_READ)
    if not file or not file:IsOpen() then
        if file then file:Dispose() end
        return 0
    end
    local text = file:ReadString()
    file:Dispose()
    local ok, data = pcall(cjson.decode, text)
    if not ok or type(data) ~= "table" or type(data.count) ~= "number" then return 0 end
    return math.max(0, math.floor(data.count))
end

---@param path string
---@param count integer
---@return boolean
local function WriteCount(path, count)
    local encoded, text = pcall(cjson.encode, { count = count })
    if not encoded then return false end
    local file = File(path, FILE_WRITE)
    if not file or not file:IsOpen() then
        if file then file:Dispose() end
        return false
    end
    local written = file:WriteString(text)
    file:Dispose()
    return written == true
end

-- wish_20 / wish_stolen_5 是 totalSteps = 1 的成就，平台侧无法累加，只能在本地记进度。
-- 达标后调用 Unlock 解锁；平台已解锁时重复调用是安全的。
---@param id string
local function AdvanceLocalCounter(id)
    local config = LOCAL_COUNTERS[id]
    if not config then return end
    local count = ReadCount(config.file) + 1
    if not WriteCount(config.file, count) then
        print("[成就] 本地进度写入失败 id=" .. id .. " count=" .. count)
        return
    end
    print("[成就] 本地进度 " .. id .. " = " .. count .. "/" .. config.goal)
    if count >= config.goal then Unlock(id) end
end

-- 成就回调由宿主异步触发，异常会直接抛进引擎；每个回调都必须自带兜底。
---@param fn function
---@return function
local function Guard(fn)
    return function(...)
        local ok, err = pcall(fn, ...)
        if not ok then print("[成就] 回调异常：" .. tostring(err)) end
    end
end

local listener = {
    ---@param result AchievementResult
    onSuccess = Guard(function(result)
        if type(result) ~= "table" then return end
        if result.operation == "increment" then
            print("[成就] 进度 " .. tostring(result.achievementId) .. " = " .. tostring(result.currentStep))
        else
            print("[成就] 已解锁 " .. tostring(result.achievementName) .. " (" .. tostring(result.achievementId) .. ")")
        end
    end),
    ---@param code integer
    ---@param error AchievementError
    onFailure = Guard(function(code, error)
        local detail = error --[[@as table|nil]]
        print("[成就] 写入失败 id=" .. tostring(detail and detail.achievementId) .. " code=" .. tostring(code)
            .. " msg=" .. tostring(detail and detail.message))
    end),
}

function Service.Start()
    unlocked_ = {}
    local host = ResolveSdk()
    if not host then
        print("[成就] 当前环境没有成就 SDK，上报将跳过（仅 TapTap 手机端与 PC 客户端生效）")
        return
    end
    if type(host.SetAchievementToastEnabled) == "function" then
        pcall(function() host:SetAchievementToastEnabled(true) end)
    end
    if type(host.RegisterAchievementListener) == "function" then
        local ok, err = pcall(function() host:RegisterAchievementListener(listener) end)
        if ok then
            registered_ = true
            print("[成就] listener 已注册")
        else
            print("[成就] listener 注册失败：" .. tostring(err))
        end
    end
end

function Service.Stop()
    local host = ResolveSdk()
    if host and registered_ and type(host.UnregisterAchievementListener) == "function" then
        pcall(function() host:UnregisterAchievementListener() end)
    end
    registered_ = false
end

---@return boolean
function Service.IsSupported()
    return ResolveSdk() ~= nil
end

--- 成功撤离结束一局时调用；结算界面展示前上报一次，重复调用不会重复计数。
---@param report ActionReport?
function Service.OnExtract(report)
    if type(report) ~= "table" then return end
    Unlock(ID.firstExtract)
    -- 两个累计成就各自维护进度，每次成功撤离各加一步。
    Increment(ID.extract10, 1)
    Increment(ID.extract25, 1)
    for _, item in ipairs(report.items or {}) do
        local definition = Inventory:GetItem(item.id)
        if definition and definition.grade == "red" then
            Unlock(ID.firstRed)
            break
        end
    end
    if (report.total or 0) >= BIG_HAUL_VALUE then Unlock(ID.bigHaul) end
end

--- 每成功开启一个容器调用一次，由行动账本在去重后通知。
function Service.OnContainerOpened()
    Increment(ID.open100, 1)
end

--- 坝顶保管区一局内开满全部柜门时调用。
function Service.OnWallAllDoors()
    Unlock(ID.wallDoors)
end

--- 零失误破解并开启保险箱时调用。
function Service.OnSafeCrackedClean()
    Unlock(ID.safeNoMiss)
end

--- 八哥许愿池结算揭晓时调用，class 为 "higher" / "lower" / "steal"。
--- 必须等结果揭晓后再上报，投进去的一瞬间就解锁会让成就弹窗剧透结局。
---@param sourceGrade string? 投入物资的品质键
---@param rewardGrade string? 兑换所得品质键；被叼走时为 nil
---@param outcomeKey string 结算结局键
---@param sourcePrice number
---@param rewardPrice number?
function Service.OnWishSettled(sourceGrade, rewardGrade, outcomeKey, sourcePrice, rewardPrice)
    Unlock(ID.firstWish)
    -- wish_20 是累进成就：无论升值、贬值还是被叼走，都算许了一次愿。
    AdvanceLocalCounter(ID.wish20)
    if outcomeKey == "steal" then
        AdvanceLocalCounter(ID.wishStolen5)
        return
    end
    if not rewardPrice or sourcePrice <= 0 then return end
    -- 三倍门槛直接读配置：后台调 JackpotRatio 时成就判定同步跟着变。
    if rewardPrice / sourcePrice >= WishConfig.JackpotRatio then
        Unlock(ID.wishJackpot)
    end
    -- 紫色或金色物资换回红色物资：以小博大。
    if rewardGrade == "red" and sourceGrade ~= nil and sourceGrade ~= "red" then
        Unlock(ID.wishRedDupe)
    end
end

return Service
