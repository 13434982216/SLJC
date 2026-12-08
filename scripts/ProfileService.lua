-- 玩家档案服务：头像与个人战绩。
-- 本地 JSON 存档为主；头像和公开战绩（含最近战绩、藏宝阁与仓库估值）同步到云变量，
-- 其他玩家从财富榜读取后即可查看完整主页。
local Inventory = require("TradeInventory")
local Avatars = require("AvatarCatalog")
local Frames = require("AvatarFrameCatalog")

local Service = {}

local SAVE_PATH = "player_profile.json"
local CLOUD_KEY = "player_avatar_v1"
local CLOUD_FRAME_KEY = "player_frame_v1"
local CLOUD_PROFILE_KEY = "player_profile_v1"
local MAX_RECORDS = 12
local MAX_COUNT = 1000000000000000

---@class ProfileStats
---@field runs number 完成的局数（成功 + 失败）
---@field success number 成功撤离（含丢包）
---@field fail number 撤离失败
---@field drop number 丢包撤离
---@field totalEarned number 累计收益（现金 + 物资参考价值）
---@field totalCash number 累计现金收益
---@field totalLoot number 累计物资参考价值
---@field bestRun number 最佳单局收益
---@field bestBalance number 历史最高余额
---@field opened number 累计开启保险箱

---@class ProfileRecord
---@field t number 记录时间
---@field map string
---@field mode string
---@field result string "success" | "drop" | "fail"
---@field total number 本局收益（失败为保留价值）
---@field lost number 丢失 / 丢弃物资参考价值
---@field opened number
---@field elapsed number 秒

local function NewStats()
    ---@type ProfileStats
    return { runs = 0, success = 0, fail = 0, drop = 0, totalEarned = 0, totalCash = 0,
        totalLoot = 0, bestRun = 0, bestBalance = 0, opened = 0 }
end

---@type string
local avatar_ = Avatars.DEFAULT_ID
---@type string
local frame_ = Frames.DEFAULT_ID
---@type table<string, integer> 各会员头像框的到期时间戳（秒）
local frameExpiry_ = {}
local FRAME_DEFAULT_RENT_DAYS = 7
---@type ProfileStats
local stats_ = NewStats()
---@type ProfileRecord[]
local records_ = {}

local running_ = false
local generation_ = 0
local writing_ = false
local dirty_ = false
local profileWriting_ = false
local profileDirty_ = false
local cloudAvailable_ = false
local localSaveExisted_ = false

local function IsCount(value)
    return type(value) == "number" and value == value and value >= 0
        and value <= MAX_COUNT and value == math.floor(value)
end

local function ClampCount(value)
    value = tonumber(value) or 0
    if value ~= value or value < 0 then return 0 end
    value = math.floor(value)
    if value > MAX_COUNT then return MAX_COUNT end
    return value
end

---@param definition AvatarFrameDefinition
---@return integer
local function FrameRentSeconds(definition)
    local days = definition.rentDays or FRAME_DEFAULT_RENT_DAYS
    return math.max(0, math.floor(days)) * 24 * 60 * 60
end

local function CloudReady()
    return clientCloud ~= nil
        and tostring(clientCloud.userId or "0") ~= "0"
        and tostring(clientCloud.userId or "") ~= ""
end

-- ============================================================================
-- 本地存档
-- ============================================================================

---@return { avatar: string, frame: string, frameExpiry: table<string, integer>, stats: ProfileStats, records: ProfileRecord[] }?
local function ReadSave()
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
    local avatar = Avatars.Get(data.avatar) and data.avatar or Avatars.DEFAULT_ID
    local frame = Frames.Get(data.frame) and data.frame or Frames.DEFAULT_ID
    local now = os.time()
    local frameExpiry = {}
    if type(data.frameExpiry) == "table" then
        for _, definition in ipairs(Frames.List) do
            if definition.rentDays and definition.rentDays > 0 then
                local value = data.frameExpiry[definition.id]
                if IsCount(value) and value > now then
                    frameExpiry[definition.id] = math.floor(value)
                end
            end
        end
    elseif type(data.frameProgress) == "table" then
        -- 旧存档的永久解锁迁移为从当前时间起 7 天会员，避免现有玩家直接失效。
        for _, definition in ipairs(Frames.List) do
            if definition.adViews > 0 then
                local value = data.frameProgress[definition.id]
                if IsCount(value) and value >= definition.adViews then
                    frameExpiry[definition.id] = now + FrameRentSeconds(definition)
                end
            end
        end
    end
    -- 已装备的会员框到期后回到无框。
    if frame ~= Frames.DEFAULT_ID and not frameExpiry[frame] then frame = Frames.DEFAULT_ID end
    local stats = NewStats()
    if type(data.stats) == "table" then
        for key in pairs(stats) do
            if IsCount(data.stats[key]) then stats[key] = data.stats[key] end
        end
    end
    local records = {}
    if type(data.records) == "table" then
        for _, record in ipairs(data.records) do
            if #records >= MAX_RECORDS then break end
            if type(record) == "table" and type(record.map) == "string" and type(record.mode) == "string"
                and (record.result == "success" or record.result == "drop" or record.result == "fail")
                and IsCount(record.t) and IsCount(record.total) and IsCount(record.lost)
                and IsCount(record.opened) and IsCount(record.elapsed) then
                records[#records + 1] = { t = record.t, map = record.map, mode = record.mode,
                    result = record.result, total = record.total, lost = record.lost,
                    opened = record.opened, elapsed = record.elapsed }
            end
        end
    end
    return { avatar = avatar, frame = frame, frameExpiry = frameExpiry,
        stats = stats, records = records }
end

---@return boolean
local function Save()
    local ok, text = pcall(cjson.encode, { version = 3, avatar = avatar_, frame = frame_,
        frameExpiry = frameExpiry_, stats = stats_, records = records_ })
    if not ok then return false end
    local file = File(SAVE_PATH, FILE_WRITE)
    if not file or not file:IsOpen() then
        if file then file:Dispose() end
        return false
    end
    local written = file:WriteString(text)
    file:Dispose()
    return written == true
end

-- ============================================================================
-- 云变量：只同步头像 id；失败不影响本地已保存的头像
-- ============================================================================

---@param id string
local function PushCloud(id)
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
            print("[玩家档案] 头像云端同步失败，稍后重试")
        end
    end
    local called = pcall(function()
        clientCloud:Set(CLOUD_KEY, id, {
            ok = function() Done(true) end,
            error = function() Done(false) end,
            timeout = function() Done(false) end,
        })
    end)
    if not called then Done(false) end
end

-- ============================================================================
-- 云变量：头像框 id 同步，供排行榜与其他玩家主页展示
-- ============================================================================

---@param id string
local function PushFrame(id)
    if not CloudReady() then return end
    local called = pcall(function()
        clientCloud:Set(CLOUD_FRAME_KEY, id, {
            ok = function() end,
            error = function() print("[玩家档案] 头像框云端同步失败，稍后重试") end,
            timeout = function() print("[玩家档案] 头像框云端同步超时") end,
        })
    end)
    if not called then print("[玩家档案] 头像框云端同步调用异常") end
end

-- ============================================================================
-- 公开档案：战绩 + 资产估值，写入云变量供其他玩家查看主页
-- ============================================================================

---@return number
local function VaultValue()
    return ClampCount(Inventory.vault:GetValue())
end

---@return number
local function WarehouseValue()
    local value = 0
    for _, item in ipairs(Inventory.Items) do
        if item.category == "material" then
            local count = Inventory:GetWarehouseCount(item.id)
            if count > 0 then value = value + count * item.price end
        end
    end
    return ClampCount(value)
end

local function CopyStats(source)
    local copy = NewStats()
    copy.runs, copy.success, copy.fail, copy.drop = source.runs, source.success, source.fail, source.drop
    copy.totalEarned, copy.totalCash, copy.totalLoot = source.totalEarned, source.totalCash, source.totalLoot
    copy.bestRun, copy.bestBalance, copy.opened = source.bestRun, source.bestBalance, source.opened
    return copy
end

local function CopyRecords(source)
    local copy = {}
    for index = 1, math.min(#source, MAX_RECORDS) do
        local record = source[index]
        copy[index] = { t = record.t, map = record.map, mode = record.mode, result = record.result,
            total = record.total, lost = record.lost, opened = record.opened, elapsed = record.elapsed }
    end
    return copy
end

---@class ProfilePublic
---@field stats ProfileStats
---@field records ProfileRecord[]
---@field vaultValue number
---@field warehouseValue number

---@return ProfilePublic
local function BuildPublic()
    return { stats = CopyStats(stats_), records = CopyRecords(records_),
        vaultValue = VaultValue(), warehouseValue = WarehouseValue() }
end

local function PushProfile()
    if not CloudReady() then return end
    if profileWriting_ then profileDirty_ = true; return end
    local token = generation_
    profileWriting_ = true
    local completed = false
    local function Done(ok)
        if completed or token ~= generation_ then return end
        completed = true
        profileWriting_ = false
        if ok then
            profileDirty_ = false
        else
            print("[玩家档案] 公开战绩同步失败，稍后重试")
        end
    end
    -- 云端会自动把 table 做 JSON 编解码，直接传结构即可。
    local called = pcall(function()
        clientCloud:Set(CLOUD_PROFILE_KEY, BuildPublic(), {
            ok = function() Done(true) end,
            error = function() Done(false) end,
            timeout = function() Done(false) end,
        })
    end)
    if not called then Done(false) end
end

-- 主动发布一次当前档案（打开主页时刷新藏宝阁 / 仓库估值）。
function Service.Publish()
    profileDirty_ = true
    PushProfile()
end

---@return ProfilePublic
function Service.GetPublicSnapshot()
    return BuildPublic()
end

--- 其他玩家还没公开战绩时的空档案。
---@return ProfilePublic
function Service.EmptyPublic()
    return { stats = NewStats(), records = {}, vaultValue = 0, warehouseValue = 0 }
end

-- 校验其他玩家从排行榜取回的战绩结构；脏数据只丢弃字段，不整体报错。
---@param value any
---@return ProfilePublic?
function Service.ParsePublic(value)
    -- 云变量通常自动把 table 编解码；兼容宿主返回 JSON 字符串的情况。
    if type(value) == "string" then
        local ok, decoded = pcall(cjson.decode, value)
        if not ok or type(decoded) ~= "table" then return nil end
        value = decoded
    end
    if type(value) ~= "table" then return nil end
    local stats = NewStats()
    if type(value.stats) == "table" then
        for key in pairs(stats) do
            if IsCount(value.stats[key]) then stats[key] = value.stats[key] end
        end
    end
    local records = {}
    if type(value.records) == "table" then
        for _, record in ipairs(value.records) do
            if #records >= MAX_RECORDS then break end
            if type(record) == "table" and type(record.map) == "string" and type(record.mode) == "string"
                and (record.result == "success" or record.result == "drop" or record.result == "fail")
                and IsCount(record.t) and IsCount(record.total) and IsCount(record.lost)
                and IsCount(record.opened) and IsCount(record.elapsed) then
                records[#records + 1] = { t = record.t, map = record.map, mode = record.mode,
                    result = record.result, total = record.total, lost = record.lost,
                    opened = record.opened, elapsed = record.elapsed }
            end
        end
    end
    return { stats = stats, records = records,
        vaultValue = ClampCount(value.vaultValue), warehouseValue = ClampCount(value.warehouseValue) }
end

-- ============================================================================
-- 生命周期
-- ============================================================================

function Service.Start()
    running_ = true
    generation_ = generation_ + 1
    writing_, dirty_ = false, true
    profileWriting_, profileDirty_ = false, true
    cloudAvailable_ = CloudReady()
    local saved = ReadSave()
    localSaveExisted_ = saved ~= nil
    if saved then
        avatar_, frame_, frameExpiry_ = saved.avatar, saved.frame, saved.frameExpiry
        stats_, records_ = saved.stats, saved.records
    else
        avatar_, frame_, frameExpiry_ = Avatars.DEFAULT_ID, Frames.DEFAULT_ID, {}
        stats_, records_ = NewStats(), {}
    end
    -- 首次使用时用当前余额作为历史最高余额，避免主页显示 0。
    local balance = ClampCount(Inventory and Inventory:GetBalance() or 0)
    if balance > stats_.bestBalance then stats_.bestBalance = balance end
    print("[玩家档案] 已载入：头像 " .. avatar_ .. "，头像框 " .. frame_
        .. "，完成行动 " .. tostring(stats_.runs) .. " 局")
    PushFrame(frame_)
end

function Service.Stop()
    running_ = false
    generation_ = generation_ + 1
    if dirty_ then Save() end
end

function Service.Update()
    if not running_ then return end
    if dirty_ and not writing_ then PushCloud(avatar_) end
    if profileDirty_ and not profileWriting_ then PushProfile() end
end

-- ============================================================================
-- 头像
-- ============================================================================

---@return string
function Service.GetAvatar()
    return avatar_
end

---@return AvatarDefinition
function Service.GetAvatarDefinition()
    return Avatars.Get(avatar_) or Avatars.Get(Avatars.DEFAULT_ID) --[[@as AvatarDefinition]]
end

---@param id string
---@return boolean ok
---@return string message
function Service.SetAvatar(id)
    local definition = Avatars.Get(id)
    if not definition then return false, "未知头像" end
    if id == avatar_ then return true, "头像未变化" end
    local previous = avatar_
    avatar_ = id
    if not Save() then
        avatar_ = previous
        return false, "本地存档写入失败，头像未保存"
    end
    dirty_ = true
    PushCloud(id)
    return true, "已更换头像：" .. definition.name
end

-- ============================================================================
-- 会员头像框：看一次广告周租 7 天，可续租；到期自动回到无框
-- ============================================================================

---@param id string
---@return integer 剩余秒数，0 表示未开通或已到期
function Service.GetFrameRemainingSeconds(id)
    local definition = Frames.Get(id)
    if not definition or definition.id == Frames.DEFAULT_ID then return 0 end
    return math.max(0, (frameExpiry_[id] or 0) - os.time())
end

---@param id string
---@return integer 剩余天数，0 表示未开通或已到期
function Service.GetFrameRemainingDays(id)
    local seconds = Service.GetFrameRemainingSeconds(id)
    if seconds <= 0 then return 0 end
    return math.ceil(seconds / 86400)
end

---@return string
function Service.GetFrame()
    -- 会员到期后自动回到无框，并同步云端展示。
    if frame_ ~= Frames.DEFAULT_ID and Service.GetFrameRemainingSeconds(frame_) <= 0 then
        frame_ = Frames.DEFAULT_ID
        Save()
        PushFrame(frame_)
    end
    return frame_
end

---@return AvatarFrameDefinition
function Service.GetFrameDefinition()
    return Frames.Get(frame_) or Frames.Get(Frames.DEFAULT_ID) --[[@as AvatarFrameDefinition]]
end

--- 是否处于会员有效期内：广告次数为 0 的默认框始终可用。
---@param id string
---@return boolean
function Service.IsFrameUnlocked(id)
    local definition = Frames.Get(id)
    if not definition then return false end
    if definition.adViews <= 0 then return true end
    return Service.GetFrameRemainingSeconds(id) > 0
end

---@param id string
---@return boolean ok
---@return string message
function Service.SetFrame(id)
    local definition = Frames.Get(id)
    if not definition then return false, "未知头像框" end
    if not Service.IsFrameUnlocked(id) then return false, "会员头像框已到期，看广告续租 7 天" end
    if id == frame_ then return true, "头像框未变化" end
    local previous = frame_
    frame_ = id
    if not Save() then
        frame_ = previous
        return false, "本地存档写入失败，头像框未保存"
    end
    PushFrame(id)
    return true, definition.id == Frames.DEFAULT_ID and "已取消头像框" or ("已装备会员头像框：" .. definition.name)
end

--- 完整观看一次激励广告：开通或续租 7 天，并自动装备。
---@param id string
---@return boolean ok
---@return string message
function Service.WatchFrameAd(id)
    local definition = Frames.Get(id)
    if not definition or definition.id == Frames.DEFAULT_ID then return false, "该头像框无需解锁" end
    local now = os.time()
    local previousExpiry = frameExpiry_[id]
    local previousFrame = frame_
    local base = math.max(now, previousExpiry or 0)
    frameExpiry_[id] = base + FrameRentSeconds(definition)
    frame_ = id
    if not Save() then
        frameExpiry_[id] = previousExpiry
        frame_ = previousFrame
        return false, "本地存档写入失败，头像框未保存"
    end
    PushFrame(frame_)
    local days = Service.GetFrameRemainingDays(id)
    if previousExpiry and previousExpiry > now then
        return true, string.format("已续租会员头像框「%s」，剩余 %d 天", definition.name, days)
    end
    return true, string.format("已开通会员头像框「%s」，有效期 %d 天", definition.name, days)
end

-- 首次进入时从云端恢复头像；本地已有档案则以本地为准，避免覆盖战绩。
---@param onDone fun(restored: boolean)?
function Service.PullCloud(onDone)
    local finished = false
    local function Finish(restored)
        if finished then return end
        finished = true
        if onDone then onDone(restored == true) end
    end
    if not CloudReady() or localSaveExisted_ then Finish(false); return end
    local token = generation_
    local called = pcall(function()
        clientCloud:Get(CLOUD_KEY, {
            ok = function(values)
                local restored = false
                local handled, err = pcall(function()
                    if token ~= generation_ then return end
                    local remote = type(values) == "table" and values[CLOUD_KEY] or nil
                    if type(remote) ~= "string" or not Avatars.Get(remote) then return end
                    if remote == avatar_ then return end
                    avatar_ = remote
                    Save()
                    restored = true
                    print("[玩家档案] 已从云端恢复头像：" .. remote)
                end)
                if not handled then print("[玩家档案] 云端回调异常，已忽略：" .. tostring(err)) end
                if token == generation_ then Finish(restored) end
            end,
            error = function() if token == generation_ then Finish(false) end end,
            timeout = function() if token == generation_ then Finish(false) end end,
        })
    end)
    if not called then Finish(false) end
end

-- ============================================================================
-- 战绩
-- ============================================================================

--- 记录一局结算；失败局只统计局数与丢失价值，不计入收益。
---@param report table? 行动结算报告（ActionReport 字段）
function Service.RecordRun(report)
    if type(report) ~= "table" then return end
    local failed = report.failed == true
    local dropped = report.dropped == true
    local total = ClampCount(report.total)
    local cash = ClampCount(report.cash)
    local loot = ClampCount(report.materialValue)
    local lost = ClampCount(report.lostValue)
    stats_.runs = stats_.runs + 1
    if failed then
        stats_.fail = stats_.fail + 1
    else
        stats_.success = stats_.success + 1
        if dropped then stats_.drop = stats_.drop + 1 end
        stats_.totalEarned = stats_.totalEarned + total
        stats_.totalCash = stats_.totalCash + cash
        stats_.totalLoot = stats_.totalLoot + loot
        if total > stats_.bestRun then stats_.bestRun = total end
    end
    stats_.opened = stats_.opened + ClampCount(report.opened)
    local balance = ClampCount(Inventory:GetBalance())
    if balance > stats_.bestBalance then stats_.bestBalance = balance end
    ---@type ProfileRecord
    local record = {
        t = os.time(), map = tostring(report.map or "未知区域"), mode = tostring(report.mode or "行动"),
        result = failed and "fail" or (dropped and "drop" or "success"),
        total = total, lost = lost, opened = ClampCount(report.opened), elapsed = ClampCount(report.elapsed),
    }
    table.insert(records_, 1, record)
    while #records_ > MAX_RECORDS do table.remove(records_) end
    if not Save() then print("[玩家档案] 战绩写入本地存档失败") end
    profileDirty_ = true
    PushProfile()
end

---@return ProfileStats
function Service.GetStats()
    return CopyStats(stats_)
end

---@return ProfileRecord[]
function Service.GetRecords()
    local copy = {}
    for index, record in ipairs(records_) do copy[index] = record end
    return copy
end

--- 成功率：成功撤离（含丢包）占已完成局数的百分比。
---@return number
function Service.GetSuccessRate()
    if stats_.runs < 1 then return 0 end
    return stats_.success / stats_.runs * 100
end

--- 打开主页时刷新一次历史最高余额，避免只在结算时采样。
function Service.RefreshBestBalance()
    local balance = ClampCount(Inventory:GetBalance())
    if balance > stats_.bestBalance then
        stats_.bestBalance = balance
        Save()
        profileDirty_ = true
        PushProfile()
    end
end

return Service
