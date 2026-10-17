-- 每日安全箱目录：直接使用用户上传图片裁剪出的本地箱体。
local Config = {}
Config.DAY_SECONDS = 86400
Config.UTC_OFFSET = 8 * 3600
---@class DailySafeState
---@field day number
---@field claimed boolean[]
---@field ads number[]
---@class DailySafeTier
---@field id string
---@field name string
---@field slots number
---@field columns number
---@field rows number
---@field ads number
---@field image string
---@type DailySafeTier[]
Config.Tiers = {
    { id = "safe_basic", name = "基础安全箱", slots = 2, columns = 2, rows = 1, ads = 0, image = "image/safe-cases/basic.png" },
    { id = "safe_standard", name = "进阶安全箱", slots = 4, columns = 2, rows = 2, ads = 1, image = "image/safe-cases/standard.png" },
    { id = "safe_advanced", name = "高级安全箱", slots = 6, columns = 3, rows = 2, ads = 2, image = "image/safe-cases/advanced.png" },
    { id = "safe_top", name = "顶级安全箱", slots = 9, columns = 3, rows = 3, ads = 4, image = "image/safe-cases/top.png" },
}
Config.Images = {}
for _, tier in ipairs(Config.Tiers) do Config.Images[#Config.Images + 1] = tier.image end

function Config.Now()
    -- 权威时间优先；未提供服务器时间的离线预览使用设备时间。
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
    return { day = Config.Day(now), claimed = { false, false, false, false }, ads = { 0, 0, 0, 0 } }
end

---@param state DailySafeState
---@return DailySafeState
function Config.Copy(state)
    return { day = state.day, claimed = { state.claimed[1], state.claimed[2], state.claimed[3], state.claimed[4] },
        ads = { state.ads[1], state.ads[2], state.ads[3], state.ads[4] } }
end

function Config.IsValid(state)
    if type(state) ~= "table" or type(state.day) ~= "number" or state.day < 0
        or state.day ~= math.floor(state.day) or state.day > 1000000
        or type(state.claimed) ~= "table" or type(state.ads) ~= "table" then return false end
    for i, tier in ipairs(Config.Tiers) do
        local watched = state.ads[i]
        if type(state.claimed[i]) ~= "boolean" or type(watched) ~= "number"
            or watched < 0 or watched > tier.ads or watched ~= math.floor(watched)
            or state.claimed[i] and watched < tier.ads then return false end
    end
    return true
end

function Config.Level(id)
    for level, tier in ipairs(Config.Tiers) do if tier.id == id then return level end end
    return 0
end

return Config
