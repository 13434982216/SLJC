-- 限时安全箱目录：四款箱体的容量、广告门槛与展示元数据。
-- 本文件只描述数据与规则，不涉及界面和广告调用。
local Config = {}

Config.DAY_SECONDS = 86400 -- 自然日长度，仅用于旧版按自然日快照的迁移
Config.VALID_SECONDS = 12 * 60 * 60 -- 有效期：从领取时刻起算 12 小时
Config.STATE_VERSION = 2 -- v2 起保证到期后广告进度归零
Config.UTC_OFFSET = 8 * 3600
Config.MAX_TIMESTAMP = 4102444800 -- 2100-01-01，用于校验云快照中的时间戳

---@class SafeCaseState
---@field version integer? 状态结构版本，旧存档没有该字段
---@field expiresAt number[] 各等级到期时间戳，0 表示当前没有有效箱体
---@field ads number[] 各等级本轮已完成的广告次数

---@class SafeCaseTier
---@field id string 物品目录 id，同时用于仓库与装备
---@field name string 展示名称
---@field tag string 一句话定位
---@field slots number 总格数
---@field columns number 收纳区列数
---@field rows number 收纳区行数
---@field ads number 领取前需完整观看的广告次数，0 表示免费
---@field image string 箱体贴图资源路径
---@field accent number[] 卡片主色，用于等级标签与按钮

---@type SafeCaseTier[]
Config.Tiers = {
    { id = "safe_basic", name = "基础安全箱", tag = "新手入门", slots = 2, columns = 2, rows = 1, ads = 0,
        image = "image/safe-cases/basic-hd.png", accent = { 72, 225, 172, 255 } },
    { id = "safe_standard", name = "进阶安全箱", tag = "轻装行动", slots = 4, columns = 2, rows = 2, ads = 1,
        image = "image/safe-cases/standard-hd.png", accent = { 90, 180, 235, 255 } },
    { id = "safe_advanced", name = "高级安全箱", tag = "标准配置", slots = 6, columns = 3, rows = 2, ads = 2,
        image = "image/safe-cases/advanced-hd.png", accent = { 181, 137, 220, 255 } },
    { id = "safe_top", name = "顶级安全箱", tag = "满配收纳", slots = 9, columns = 3, rows = 3, ads = 4,
        image = "image/safe-cases/top-hd.png", accent = { 237, 196, 115, 255 } },
}

---@type string[]
Config.Images = {}
for _, tier in ipairs(Config.Tiers) do Config.Images[#Config.Images + 1] = tier.image end

function Config.Count()
    return #Config.Tiers
end

function Config.Now()
    -- 权威时间优先；离线预览没有服务器时间时退回设备时间。
    local clock = common --[[@as {get_server_time: (fun(): integer)?}?]]
    if clock and type(clock.get_server_time) == "function" then
        local ok, value = pcall(clock.get_server_time)
        if ok and type(value) == "number" and value > 0 then return math.floor(value) end
    end
    return os.time()
end

-- 仅用于旧版按自然日快照的迁移。
function Config.Day(now)
    return math.floor((now + Config.UTC_OFFSET) / Config.DAY_SECONDS)
end

---@return SafeCaseState
function Config.NewState()
    local expiresAt, ads = {}, {}
    for level = 1, Config.Count() do expiresAt[level], ads[level] = 0, 0 end
    return { version = Config.STATE_VERSION, expiresAt = expiresAt, ads = ads }
end

---@param state SafeCaseState
---@return SafeCaseState
function Config.Copy(state)
    local expiresAt, ads = {}, {}
    for level = 1, Config.Count() do
        expiresAt[level], ads[level] = state.expiresAt[level], state.ads[level]
    end
    return { version = state.version, expiresAt = expiresAt, ads = ads }
end

-- v1 漏掉了到期后广告进度的重置：云端上一轮的满额次数会被合并进新一轮，
-- 玩家到期后不用再看广告就能领取，且脏数据会一直写回云端。
-- 只清「未领取却已满额」的进度：那是被错误带进来的，玩家不可能合法达成
-- （满额后 Service.Watch 会直接领取）。真实的部分进度和生效中的箱体都不动。
---@param state SafeCaseState
---@param now number
---@return boolean 是否有改动
function Config.ResanitizeAds(state, now)
    if state.version == Config.STATE_VERSION then return false end
    state.version = Config.STATE_VERSION
    local changed = false
    for level, tier in ipairs(Config.Tiers) do
        if tier.ads > 0 and (state.expiresAt[level] or 0) <= now and (state.ads[level] or 0) >= tier.ads then
            state.ads[level] = 0
            changed = true
        end
    end
    if changed then print("[每日安全箱] 已清理到期后遗留的广告满额进度") end
    return changed
end

local function IsTimestamp(value)
    return type(value) == "number" and value == value and value >= 0
        and value <= Config.MAX_TIMESTAMP and value == math.floor(value)
end

---@param state any
function Config.IsValid(state)
    if type(state) ~= "table" or type(state.expiresAt) ~= "table" or type(state.ads) ~= "table" then
        return false
    end
    if state.version ~= nil and (state.version ~= 1 and state.version ~= Config.STATE_VERSION) then return false end
    for level, tier in ipairs(Config.Tiers) do
        local expiresAt, watched = state.expiresAt[level], state.ads[level]
        if not IsTimestamp(expiresAt) or type(watched) ~= "number" or watched < 0 or watched > tier.ads
            or watched ~= math.floor(watched) then return false end
        -- 有效箱体必然已经凑满本等级广告次数。
        if expiresAt > 0 and watched ~= tier.ads then return false end
    end
    return true
end

-- 旧版按自然日重置的状态；只用于读取历史快照，不再产生新数据。
---@class LegacySafeCaseState
---@field day number 自然日序号
---@field claimed boolean[] 各等级当天是否已领取
---@field ads number[] 各等级当天已完成的广告次数

---@param state any
function Config.IsValidLegacy(state)
    if type(state) ~= "table" or type(state.day) ~= "number" or state.day < 0
        or state.day ~= math.floor(state.day) or state.day > 1000000
        or type(state.claimed) ~= "table" or type(state.ads) ~= "table" then return false end
    for level, tier in ipairs(Config.Tiers) do
        local watched = state.ads[level]
        if type(state.claimed[level]) ~= "boolean" or type(watched) ~= "number"
            or watched < 0 or watched > tier.ads or watched ~= math.floor(watched)
            or state.claimed[level] and watched < tier.ads then return false end
    end
    return true
end

-- 旧版承诺“领取当天有效到次日 00:00”，换算成同一时刻的到期时间，玩家手中箱体不受迁移影响。
---@param legacy LegacySafeCaseState
---@return SafeCaseState
function Config.MigrateLegacy(legacy)
    local state = Config.NewState()
    for level, tier in ipairs(Config.Tiers) do
        if legacy.claimed[level] then
            state.expiresAt[level] = math.min(Config.MAX_TIMESTAMP,
                (legacy.day + 1) * Config.DAY_SECONDS - Config.UTC_OFFSET)
            state.ads[level] = tier.ads
        else
            state.ads[level] = legacy.ads[level]
        end
    end
    return state
end

-- 北京时间，用于领取提示与详情展示。
---@param timestamp number
---@return string
function Config.FormatTime(timestamp)
    return os.date("!%m-%d %H:%M", math.floor(timestamp) + Config.UTC_OFFSET)
end

---@param id string
---@return number 等级序号，未收录返回 0
function Config.Level(id)
    for level, tier in ipairs(Config.Tiers) do if tier.id == id then return level end end
    return 0
end

return Config
