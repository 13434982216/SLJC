-- 每日安全箱目录：四款限时箱体的容量、广告门槛与展示元数据。
-- 本文件只描述数据与规则，不涉及界面和广告调用。
local Config = {}

Config.DAY_SECONDS = 86400
Config.UTC_OFFSET = 8 * 3600

---@class DailySafeState
---@field day number 当天序号（北京时间）
---@field claimed boolean[] 各等级当天是否已领取
---@field ads number[] 各等级当天已完成的广告次数

---@class DailySafeTier
---@field id string 物品目录 id，同时用于仓库与装备
---@field name string 展示名称
---@field tag string 一句话定位
---@field slots number 总格数
---@field columns number 收纳区列数
---@field rows number 收纳区行数
---@field ads number 领取前需完整观看的广告次数，0 表示免费
---@field image string 箱体贴图资源路径
---@field accent number[] 卡片主色，用于等级标签与按钮

---@type DailySafeTier[]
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

function Config.Day(now)
    return math.floor((now + Config.UTC_OFFSET) / Config.DAY_SECONDS)
end

---@return DailySafeState
function Config.NewState(now)
    local claimed, ads = {}, {}
    for level = 1, Config.Count() do claimed[level], ads[level] = false, 0 end
    return { day = Config.Day(now), claimed = claimed, ads = ads }
end

---@param state DailySafeState
---@return DailySafeState
function Config.Copy(state)
    local claimed, ads = {}, {}
    for level = 1, Config.Count() do claimed[level], ads[level] = state.claimed[level], state.ads[level] end
    return { day = state.day, claimed = claimed, ads = ads }
end

---@param state any
function Config.IsValid(state)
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

---@param id string
---@return number 等级序号，未收录返回 0
function Config.Level(id)
    for level, tier in ipairs(Config.Tiers) do if tier.id == id then return level end end
    return 0
end

return Config
