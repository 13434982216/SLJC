-- 玩家昵称服务：本地存档 + 云变量同步，供全服排行榜展示自定义昵称。
-- 未设置时返回 nil，由界面强制引导设置；修改后立即落盘并尽力同步云端。
local Service = {}

local SAVE_PATH = "player_nickname.json"
local CLOUD_KEY = "player_nickname_v1"

local MIN_LEN = 1
local MAX_LEN = 12

local running_ = false
local nickname_ = nil
local generation_ = 0
local writing_ = false
local dirty_ = false
local cloudAvailable_ = false
local randomSeeded_ = false

-- 去掉首尾空白，昵称内部保留；空白包含 ASCII 空白与全角空格（U+3000）。
local function Trim(text)
    -- 全角空格 UTF-8 为 E3 80 80，Lua 的 %s 不覆盖，需单独剥离。
    local trimmed = text:gsub("^\u{3000}+", ""):gsub("\u{3000}+$", "")
    return (trimmed:gsub("^[%s]+", ""):gsub("[%s]+$", ""))
end

-- 按 UTF-8 字符数计长，中文与 emoji 都算一个字符（与 TextField 的计数一致）。
local function CharCount(text)
    local len, i = 0, 1
    local size = #text
    while i <= size do
        local byte = string.byte(text, i)
        if byte < 128 then i = i + 1
        elseif byte < 224 then i = i + 2
        elseif byte < 240 then i = i + 3
        else i = i + 4 end
        len = len + 1
    end
    return len
end

-- 校验并规范化昵称：返回规范化文本，或 nil 与错误原因。
---@param text any
---@return string? nickname
---@return string? message
function Service.Validate(text)
    if type(text) ~= "string" then return nil, "昵称格式无效" end
    local trimmed = Trim(text)
    if trimmed == "" then return nil, "昵称不能为空" end
    local count = CharCount(trimmed)
    if count < MIN_LEN then return nil, "昵称不能为空" end
    if count > MAX_LEN then return nil, "昵称最多 " .. MAX_LEN .. " 个字符" end
    -- 拒绝控制字符（换行、制表等），避免破坏排行榜排版。
    if trimmed:find("[%c]") then return nil, "昵称不能包含控制字符" end
    return trimmed
end

function Service.MinLength()
    return MIN_LEN
end

function Service.MaxLength()
    return MAX_LEN
end

---@return string?
function Service.Get()
    return nickname_
end

function Service.HasNickname()
    return nickname_ ~= nil and nickname_ ~= ""
end

local function CloudReady()
    return clientCloud ~= nil
        and tostring(clientCloud.userId or "0") ~= "0"
        and tostring(clientCloud.userId or "") ~= ""
end

function Service.IsCloudAvailable()
    cloudAvailable_ = CloudReady()
    return cloudAvailable_
end

-- ============================================================================
-- 本地存档：单文件写入，读取失败视为未设置
-- ============================================================================

local function ReadSave()
    -- 文件不存在时直接返回，避免引擎在 File(FILE_READ) 阶段打出打不开文件的 ERROR。
    if not fileSystem:FileExists(SAVE_PATH) then return nil end
    local file = File(SAVE_PATH, FILE_READ)
    if not file or not file:IsOpen() then
        if file then file:Dispose() end
        return nil
    end
    local text = file:ReadString()
    file:Dispose()
    local ok, data = pcall(cjson.decode, text)
    if not ok or type(data) ~= "table" then return nil end
    local valid = Service.Validate(data.nickname)
    return valid
end

local function WriteSave(nickname)
    local ok, text = pcall(cjson.encode, { version = 1, nickname = nickname })
    if not ok then return false end
    local file = File(SAVE_PATH, FILE_WRITE)
    if not file or not file:IsOpen() then
        if file then file:Dispose() end
        return false
    end
    local written = file:WriteString(text)
    file:Dispose()
    if not written then return false end
    -- 回读校验，避免损坏存档被当成有效昵称。
    return ReadSave() == nickname
end

-- ============================================================================
-- 云变量：尽力同步，失败不影响本地已保存的昵称
-- ============================================================================

local function PushCloud(nickname)
    if not CloudReady() then return end
    local token = generation_
    writing_ = true
    local completed = false
    local function Done(ok)
        if completed or token ~= generation_ then return end
        completed = true
        writing_ = false
        if ok then
            dirty_ = false
        else
            print("[昵称] 云端同步失败，稍后重试")
        end
    end
    local called = pcall(function()
        clientCloud:Set(CLOUD_KEY, nickname, {
            ok = function() Done(true) end,
            error = function() Done(false) end,
            timeout = function() Done(false) end,
        })
    end)
    if not called then Done(false) end
end

-- ============================================================================
-- 生命周期
-- ============================================================================

function Service.Start()
    running_ = true
    generation_ = generation_ + 1
    writing_, dirty_ = false, false
    cloudAvailable_ = CloudReady()
    nickname_ = ReadSave()
    print("[昵称] " .. (nickname_ and ("已载入本地昵称：" .. nickname_) or "尚未设置昵称，进入后需设置"))
end

function Service.Stop()
    running_ = false
    generation_ = generation_ + 1
end

-- 提交新昵称：校验通过后先落盘，再尽力同步云端。失败不修改当前昵称。
---@param text string
---@return boolean ok
---@return string message
function Service.Set(text)
    local nickname, message = Service.Validate(text)
    if not nickname then return false, message or "昵称无效" end
    if nickname == nickname_ then return true, "昵称未变化" end
    if not WriteSave(nickname) then return false, "本地存档写入失败，昵称未保存" end
    nickname_ = nickname
    dirty_ = true
    if CloudReady() then
        PushCloud(nickname)
        return true, "昵称已更新：" .. nickname
    end
    return true, "昵称已保存：" .. nickname .. "（离线，未同步云端）"
end

-- ============================================================================
-- 文本审核：昵称会同步到全服排行榜，提交前必须经 CheckText 做敏感词检测。
-- CheckText 只在客户端运行时存在，且会挂起协程，因此用 coroutine.start 包裹。
-- ============================================================================

-- 归一化审核码：兼容大小写与空白差异，避免内容违规被误判成服务故障。
local function NormalizeReason(reason)
    return (tostring(reason or ""):lower():gsub("%s+", ""))
end

-- 审核服务明确判定为内容不合规的码：reject / review 及常见同义写法。
local function IsContentRejection(r)
    if r == "reject" or r == "rejected" or r == "review" or r == "reviewing" then return true end
    return r:find("reject", 1, true) ~= nil
        or r:find("review", 1, true) ~= nil
        or r:find("sensitive", 1, true) ~= nil
        or r:find("forbidden", 1, true) ~= nil
        or r:find("illegal", 1, true) ~= nil
        or r:find("violat", 1, true) ~= nil
end

local function ModerationMessage(reason)
    local r = NormalizeReason(reason)
    if IsContentRejection(r) then
        return "昵称不符合规范，请修改后再试"
    elseif r == "busy" then
        return "正在审核上一个昵称，请稍候"
    elseif r == "rate_limited" then
        return "操作过于频繁，请稍后再试"
    elseif r == "empty_text" or r == "invalid_text" then
        return "昵称不符合规范，请修改后再试"
    elseif r == "text_too_large" then
        return "昵称过长，请缩短后再试"
    elseif r == "not_logged_in" or r == "no_project_id" or r == "unauthorized" then
        return "登录状态异常，请重新登录后再试"
    elseif r == "unsupported_environment" then
        return "当前环境不支持文本审核，暂时无法设置昵称"
    elseif r == "unavailable" or r == "timeout"
        or r == "network_error" or r == "invalid_response" then
        return "昵称审核服务暂时不可用，请稍后重试"
    end
    return "昵称审核失败，请稍后重试"
end

-- 提交昵称：先本地校验，再经 CheckText 审核，通过后落盘并同步云端。
-- 审核异步返回，结果通过 callback(ok, message, reason) 通知一次；reason 为原始审核码。
---@param text string
---@param callback fun(ok: boolean, message: string, reason: string?)
function Service.Submit(text, callback)
    callback = callback or function() end
    local nickname, message = Service.Validate(text)
    if not nickname then callback(false, message or "昵称无效", "INVALID_TEXT"); return end
    -- 没有审核能力的离线/验证环境退回本地校验，否则玩家将无法设置昵称。
    if type(CheckText) ~= "function" then
        print("[昵称] 当前环境无 CheckText，跳过文本审核")
        local ok, msg = Service.Set(nickname)
        callback(ok, msg or "", nil)
        return
    end
    coroutine.start(function()
        local allowed, reason = CheckText(nickname)
        if allowed then
            local ok, msg = Service.Set(nickname)
            callback(ok, msg or "", nil)
        else
            print("[昵称] 文本审核未通过：" .. tostring(reason))
            callback(false, ModerationMessage(reason), reason)
        end
    end)
end

-- 新玩家不再强制自定义昵称：本地没有昵称时分配一个随机默认昵称并落盘/尽力同步云端。
---@return string nickname
function Service.EnsureDefault()
    if Service.HasNickname() and nickname_ then return nickname_ end
    if not randomSeeded_ then
        math.randomseed(os.time())
        randomSeeded_ = true
    end
    local name = "见习法师" .. string.format("%04d", math.random(0, 9999))
    local ok = Service.Set(name)
    if not ok then
        -- 落盘失败也保证本次会话有可用昵称，避免玩家卡在无昵称状态。
        nickname_ = name
        dirty_ = true
        if CloudReady() then PushCloud(name) end
    end
    print("[昵称] 已为玩家分配默认昵称：" .. tostring(nickname_))
    return nickname_ or name
end

-- 首次进入时从云端拉取昵称（换设备/清缓存后恢复），本地已有则不覆盖。
-- onDone(restored) 在拉取结束后回调一次：restored 表示是否采用了云端昵称。
---@param onDone fun(restored: boolean)?
function Service.PullCloud(onDone)
    local finished = false
    local function Finish(restored)
        if finished then return end
        finished = true
        if onDone then onDone(restored == true) end
    end
    if not CloudReady() then Finish(false); return end
    local token = generation_
    local called = pcall(function()
        clientCloud:Get(CLOUD_KEY, {
            -- 真机回调由原生层异步触发，外层 pcall 兜不住；回调体自身异常会直接闪退。
            ok = function(values)
                local restored = false
                local handled, err = pcall(function()
                    if token ~= generation_ then return end
                    local remote = type(values) == "table" and values[CLOUD_KEY] or nil
                    if type(remote) ~= "string" then return end
                    local nickname = Service.Validate(remote)
                    if not nickname or nickname == nickname_ then return end
                    -- 本地未设置时才采用云端昵称；已有本地昵称以本地为准。
                    if not Service.HasNickname() then
                        nickname_ = nickname
                        WriteSave(nickname)
                        restored = true
                        print("[昵称] 已从云端恢复昵称：" .. nickname)
                    end
                end)
                if not handled then print("[昵称] 云端回调异常，已忽略：" .. tostring(err)) end
                if token == generation_ then Finish(restored) end
            end,
            error = function() if token == generation_ then Finish(false) end end,
            timeout = function() if token == generation_ then Finish(false) end end,
        })
    end)
    if not called then Finish(false) end
end

function Service.Update()
    -- 同步失败重试：仅在脏且未在写时补传一次。
    if not running_ or writing_ or not dirty_ then return end
    if not nickname_ or not CloudReady() then return end
    PushCloud(nickname_)
end

return Service
