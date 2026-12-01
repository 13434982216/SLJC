-- 地图、模式与费用均为 UI 概念演示值，不连接正式经济系统。
-- implemented 表示已有行动底图与点位；未实现的地图只在列表展示，不能选中进入。

---@class DeploymentMap
---@field id string
---@field name string
---@field english string
---@field code string
---@field implemented boolean? 缺省视为未实现
---@field image string
---@field coordinates string
---@field terrain string
---@field weather string
---@field description string
---@field loot string
---@field modes string[]
---@field fees number[]
---@field risk string[]
---@field points { name: string, x: number, y: number, type: string }[]

---@class DeploymentMode
---@field name string
---@field english string
---@field clearance string
---@field color number[]
---@field dark number[]
---@field description string
---@field reward string
---@field patrol string
---@field badge string
---@field warning string

---@class DeploymentConfigModule
---@field Balance number
---@field Maps DeploymentMap[]
---@field Modes table<string, DeploymentMode>
---@field FormatMoney fun(value: number): string
---@field FormatFee fun(value: number): string
---@field GetMode fun(mapIndex: number, modeIndex: number): DeploymentMode
---@field GetModeId fun(mapIndex: number, modeIndex: number): string
---@field FormatDuration fun(modeId: string?): string
---@field IsImplemented fun(mapIndex: number): boolean
---@field ResolveModeIndex fun(mapIndex: number, modeId: string): number

---@type DeploymentConfigModule
local DeploymentConfig = {
    Balance = 286500,
    Maps = {
        {
            id = "dam", name = "鹰嘴坝区", english = "EAGLE DAM", code = "A-01", implemented = true,
            image = "image/行动部署_鹰嘴坝区_20261009030616.png",
            coordinates = "35° 42′ N / 51° 23′ E",
            terrain = "峡谷 / 水电设施", weather = "黄昏 · 晴",
            description = "沿峡谷潜入鹰嘴坝区与水电设施。搜寻工业物资与机密文件，规划你的撤离路线。",
            loot = "工业物资 / 机密文件",
            modes = { "normal", "confidential" },
            fees = { 0, 20000 }, risk = { "低", "中等" },
            points = {
                { name = "水电站", x = 27, y = 43, type = "hot" },
                { name = "军用仓库", x = 75, y = 64, type = "hot" },
                { name = "峡谷撤离点", x = 47, y = 74, type = "exit" },
            },
        },
        {
            id = "nuclear", name = "碧流能源站", english = "BILIU ENERGY STATION", code = "A-02", implemented = true,
            image = "image/行动部署_碧流能源站_20261010062712.png",
            coordinates = "24° 18′ N / 58° 06′ E",
            terrain = "能源设施 / 工业管廊", weather = "阴天 · 薄雾",
            description = "穿过冷却塔与工业管廊。探索反应堆厂房和检修仓库，搜集精密设备与能源资料。",
            loot = "精密零件 / 能源资料",
            modes = { "confidential", "topSecret" },
            fees = { 35000, 90000 }, risk = { "较高", "极高" },
            points = {
                { name = "反应堆厂房", x = 47, y = 40, type = "hot" },
                { name = "检修仓库", x = 75, y = 56, type = "hot" },
                { name = "厂区撤离点", x = 46, y = 70, type = "exit" },
            },
        },
        {
            id = "space", name = "苍穹发射场", english = "SKYVAULT LAUNCH SITE", code = "A-03", implemented = true,
            image = "image/行动部署_苍穹发射场_20261010062710.png",
            coordinates = "31° 56′ N / 46° 12′ E",
            terrain = "发射设施 / 高戒备", weather = "日暮 · 薄雾",
            description = "进入封锁的苍穹发射场。探索发射塔与总装中心，高等级安保守护着航天数据和稀有设备。",
            loot = "航天数据 / 稀有设备",
            modes = { "confidential", "topSecret" },
            fees = { 50000, 150000 }, risk = { "高", "极限" },
            points = {
                { name = "发射塔", x = 24, y = 40, type = "hot" },
                { name = "总装中心", x = 47, y = 36, type = "hot" },
                { name = "公路撤离点", x = 72, y = 67, type = "exit" },
            },
        },
        {
            id = "valley", name = "青溪峡谷", english = "GREEN CREEK VALLEY", code = "A-04",
            image = "image/行动部署_青溪峡谷_20261010062713.png",
            coordinates = "34° 27′ N / 49° 15′ E",
            terrain = "山林 / 溪流村落", weather = "清晨 · 山雾",
            description = "沿溪流穿行林间村落。探索山村与隐蔽营地，利用石桥和山路规划撤离路线。",
            loot = "野外补给 / 贵重物资",
            modes = { "normal", "confidential" },
            fees = { 0, 20000 }, risk = { "低", "中等" },
            points = {
                { name = "溪边村落", x = 27, y = 40, type = "hot" },
                { name = "林间营地", x = 75, y = 48, type = "hot" },
                { name = "溪流撤离点", x = 47, y = 68, type = "exit" },
            },
        },
        {
            id = "alcatraz", name = "孤屿要塞", english = "LONE ISLE FORTRESS", code = "A-05",
            image = "image/行动部署_孤屿要塞_20261010062706.png",
            coordinates = "37° 49′ N / 122° 25′ W",
            terrain = "海岛要塞 / 封锁禁区", weather = "阴天 · 海雾",
            description = "登上被海雾笼罩的孤岛要塞。深入营房与旧发电房搜集机密档案，留意码头撤离路线。",
            loot = "机密档案 / 贵重物资",
            modes = { "confidential", "topSecret" },
            fees = { 40000, 120000 }, risk = { "高", "极高" },
            points = {
                { name = "要塞主楼", x = 43, y = 32, type = "hot" },
                { name = "旧发电房", x = 69, y = 46, type = "hot" },
                { name = "码头撤离点", x = 81, y = 65, type = "exit" },
            },
        },
    },
    Modes = {
        normal = {
            name = "普通", english = "NORMAL", clearance = "LEVEL 01",
            color = { 72, 225, 172, 255 }, dark = { 22, 67, 57, 255 },
            description = "免费进入，轻装探索与搜集。\n适合熟悉地图、积累基础物资。",
            reward = "基础物资", patrol = "常规巡逻", badge = "常规行动",
            warning = "普通模式免费进入，仍需留意撤离时间。",
        },
        confidential = {
            name = "机密", english = "CONFIDENTIAL", clearance = "LEVEL 02",
            color = { 255, 216, 84, 255 }, dark = { 76, 62, 24, 255 },
            description = "较低投入，探索与搜集并重。\n适合熟悉地图、积累物资。",
            reward = "进阶物资", patrol = "标准巡逻", badge = "战术侦察",
            warning = "请留意撤离时间，安全带出才算收益。",
        },
        topSecret = {
            name = "绝密", english = "TOP SECRET", clearance = "LEVEL 03",
            color = { 178, 34, 34, 255 }, dark = { 62, 18, 18, 255 },
            description = "高风险、高投入，争夺稀有资源。\n适合装备充足的熟练玩家。",
            reward = "稀有物资", patrol = "强化安保", badge = "高危行动",
            warning = "高危区域：更高费用不保证撤离或收益。",
        },
    },
}

---@param value number
---@return string
function DeploymentConfig.FormatMoney(value)
    -- 负数/NaN/inf 只可能来自历史溢出数据或账目异常，统一显示为 0，避免出现 -1,005,069,154 这类噪声。
    value = tonumber(value) or 0
    if value ~= value or value < 0 then value = 0 end
    if value == math.huge then return "∞" end
    -- 超出账目上限的数值只可能来自云端脏数据/溢出残留：真实余额由 MAX_BALANCE 约束，
    -- 这里夹到同一上限，既保留「极大值」的语义，又不会渲染出几百字符的巨串撑爆布局。
    if value > 1000000000000 then value = 1000000000000 end
    -- 以「k / 亿 / 万亿」分级，保证任何量级都保持在 90 字符以内。
    -- 之前只做 k 换算，几百亿会渲染成 30000000k，云端脏值甚至能刷出几百字符撑爆布局。
    -- gsub 返回「结果, 替换次数」两个值，作为实参末尾会把次数当成颜色等参数传下去，必须用括号截成单值。
    if value >= 1000000000000 then
        return (string.format("%.2f万亿", value / 1000000000000):gsub("%.?0+万亿$", "万亿"))
    end
    if value >= 100000000 then
        return (string.format("%.2f亿", value / 100000000):gsub("%.?0+亿$", "亿"))
    end
    if value >= 1000000 then
        return (string.format("%.1fk", value / 1000):gsub("%.?0+k$", "k"))
    end
    local result = tostring(math.floor(value))
    while true do
        local updated, count = string.gsub(result, "^(%d+)(%d%d%d)", "%1,%2")
        result = updated
        if count == 0 then break end
    end
    return result
end

-- 模式索引是当前地图中的卡片位置，不是全局模式编号。
function DeploymentConfig.GetMode(mapIndex, modeIndex)
    return DeploymentConfig.Modes[DeploymentConfig.Maps[mapIndex].modes[modeIndex]]
end

---@param mapIndex number
---@param modeIndex number
---@return string 模式 id：normal / confidential / topSecret
function DeploymentConfig.GetModeId(mapIndex, modeIndex)
    return DeploymentConfig.Maps[mapIndex].modes[modeIndex] --[[@as string]]
end

-- 行动时限按模式区分：普通 4 分钟，机密 5 分钟，绝密 6 分钟。
---@param modeId string?
---@return string
function DeploymentConfig.FormatDuration(modeId)
    if modeId == "confidential" then return "5 分钟" end
    if modeId == "topSecret" then return "6 分钟" end
    return "4 分钟"
end

---@param mapIndex number
---@return boolean
function DeploymentConfig.IsImplemented(mapIndex)
    local map = DeploymentConfig.Maps[mapIndex]
    return map ~= nil and map.implemented == true
end

-- 切图保留相同模式；目标地图不支持时回到该地图第一种模式。
function DeploymentConfig.ResolveModeIndex(mapIndex, modeId)
    for i, id in ipairs(DeploymentConfig.Maps[mapIndex].modes) do
        if id == modeId then return i end
    end
    return 1
end

---@param value number
---@return string
function DeploymentConfig.FormatFee(value)
    if value == 0 then return "免费" end
    return DeploymentConfig.FormatMoney(value) .. " 信用点"
end

return DeploymentConfig
