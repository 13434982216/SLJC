-- 行动底图与点位数据共用归一化坐标；部署卡片的展示图片不作为可探索底图。
local Config = {}

---@class ActionSupplyMarker
---@field id string
---@field name string
---@field x number
---@field y number

---@class ActionSafeMarker
---@field name string
---@field x number
---@field y number
---@field chest integer
---@field lockStyle string? wall 为联锁行动柜墙，未设置时保留原保险箱
---@field doors integer? 柜墙可开启柜门数；占用 chest 起的连续容器编号

---@class ActionRoomMarker
---@field name string 3D 房间内保险箱名称
---@field title string 3D 房间标题（驾驶舱/经理室）
---@field layout string? 3D 房间布局：office（经理室）| reactor（反应堆总控中心）
---@field label string? 加载页/日志使用的短名称，如「经理室」「总控中心」
---@field prefix string? 房间内次要容器的名称前缀，默认「经理室」
---@field computerName string? 电脑终端显示名
---@field weaponCaseName string? 大型武器箱显示名
---@field coatName string? 衣物类容器显示名（白大褂/防辐射服）
---@field x number
---@field y number
---@field chest integer 独立容器编号，不占用 safes 与补给点位
---@field safe2 integer? 房间内第二个保险箱容器编号
---@field computer integer? 房间内电脑终端容器编号
---@field weaponCase integer? 房间内大型武器箱容器编号
---@field coat integer? 房间内白大褂容器编号
---@field server integer? 房间内服务器机柜容器编号
---@field serverName string? 服务器机柜显示名
---@field cardId string? 进入房间需要刷的门禁卡物品 id

---@class ActionMapDefinition
---@field id string
---@field name string
---@field image string
---@field width integer
---@field height integer
---@field supplies ActionSupplyMarker[]
---@field safes ActionSafeMarker[]
---@field exit {x: number, y: number, name: string}
---@field dropExit {x: number, y: number, name: string}
---@field room ActionRoomMarker? 需刷房卡进入的 3D 房间入口，仅部分地图提供

---@type table<string, ActionMapDefinition>
local maps = {
    dam = {
        id = "dam", name = "鹰嘴坝区", image = "image/action_map_clean.png", width = 1920, height = 1080,
        supplies = {
            { id = "server", name = "服务器", x = 0.483, y = 0.238 },
            { id = "computer", name = "电脑", x = 0.536, y = 0.240 },
            { id = "computer_case", name = "电脑机箱", x = 0.592, y = 0.246 },
            { id = "weapon_case", name = "武器箱", x = 0.350, y = 0.280 },
            { id = "large_weapon_case", name = "大武器箱", x = 0.405, y = 0.238 },
            { id = "ammo_case", name = "弹药箱", x = 0.320, y = 0.224 },
            { id = "tool_cabinet", name = "工具柜", x = 0.326, y = 0.407 },
            { id = "toolbox", name = "工具箱", x = 0.383, y = 0.409 },
            { id = "clothing", name = "衣物", x = 0.710, y = 0.656 },
            { id = "medical_bag", name = "医疗包", x = 0.650, y = 0.648 },
            { id = "medical_pile", name = "医疗物资堆", x = 0.631, y = 0.335 },
            { id = "travel_bag", name = "旅行包", x = 0.687, y = 0.731 },
            { id = "briefcase", name = "手提箱", x = 0.582, y = 0.369 },
            { id = "storage_locker", name = "储物柜", x = 0.517, y = 0.362 },
            { id = "advanced_storage", name = "高级储物箱", x = 0.643, y = 0.264 },
            { id = "drawer_cabinet", name = "抽屉柜", x = 0.460, y = 0.335 },
            { id = "mountain_bag", name = "登山包", x = 0.601, y = 0.718 },
            { id = "courier_box", name = "快递箱", x = 0.529, y = 0.499 },
            { id = "aviation_storage", name = "航空储物箱", x = 0.587, y = 0.494 },
            { id = "trash_bin", name = "垃圾桶", x = 0.312, y = 0.510 },
            { id = "mixer_truck", name = "搅拌车", x = 0.362, y = 0.559 },
            { id = "field_supplies", name = "野外物资箱", x = 0.564, y = 0.655 },
        },
        safes = {
            { name = "行政辖区 · 西侧保险箱", x = 0.524, y = 0.296, chest = 1 },
            { name = "行政辖区 · 东侧保险箱", x = 0.566, y = 0.302, chest = 2 },
            { name = "水泥厂 · 保险箱", x = 0.357, y = 0.456, chest = 3 },
            { name = "主变电站 · 保险箱", x = 0.568, y = 0.575, chest = 4 },
            -- 坝顶联锁保管区独立于下方行政辖区两箱；原点位不挪动。
            -- 保管区一排 10 个柜门各自一个容器：27–36，整墙共用一个倒计时。
            { name = "坝顶 · 联锁保管区", x = 0.562, y = 0.170, chest = 27, lockStyle = "wall", doors = 10 },
        },
        -- 经理室入口放在东侧办公楼屋顶，避免与坝顶保管区/普通保险箱图标重叠。
        room = { name = "行政楼 · 经理室保险箱", title = "鹰嘴坝区 · 行政楼经理室",
            layout = "office", label = "经理室", prefix = "经理室",
            x = 0.694, y = 0.253, chest = 37, safe2 = 38, computer = 39, weaponCase = 40, coat = 41,
            cardId = "room_card" },
        exit = { x = 0.2607, y = 0.5722, name = "水泥厂西南 · 固定撤离点" },
        dropExit = { x = 0.845, y = 0.185, name = "坝区东北 · 丢包撤离点" },
    },
    space = {
        id = "space", name = "苍穹发射场", image = "image/space_map_clean.png", width = 1920, height = 1080,
        -- 点位按本地底图建筑位置配置：总装大楼/发射工位/储罐区/铁轨区分列；同类只放一处，容器不共享。
        supplies = {
            { id = "server", name = "服务器", x = 0.410, y = 0.150 },
            { id = "computer", name = "电脑", x = 0.700, y = 0.210 },
            { id = "computer_case", name = "电脑机箱", x = 0.560, y = 0.135 },
            { id = "weapon_case", name = "武器箱", x = 0.180, y = 0.360 },
            { id = "large_weapon_case", name = "大武器箱", x = 0.720, y = 0.480 },
            { id = "ammo_case", name = "弹药箱", x = 0.640, y = 0.320 },
            { id = "tool_cabinet", name = "工具柜", x = 0.360, y = 0.330 },
            { id = "toolbox", name = "工具箱", x = 0.640, y = 0.130 },
            { id = "clothing", name = "衣物", x = 0.230, y = 0.205 },
            { id = "medical_bag", name = "医疗包", x = 0.210, y = 0.300 },
            { id = "medical_pile", name = "医疗物资堆", x = 0.355, y = 0.500 },
            { id = "travel_bag", name = "旅行包", x = 0.350, y = 0.930 },
            { id = "briefcase", name = "手提箱", x = 0.560, y = 0.465 },
            { id = "storage_locker", name = "储物柜", x = 0.455, y = 0.525 },
            { id = "advanced_storage", name = "高级储物箱", x = 0.455, y = 0.315 },
            { id = "drawer_cabinet", name = "抽屉柜", x = 0.555, y = 0.305 },
            { id = "mountain_bag", name = "登山包", x = 0.640, y = 0.680 },
            { id = "courier_box", name = "快递箱", x = 0.645, y = 0.585 },
            { id = "aviation_storage", name = "航空储物箱", x = 0.585, y = 0.590 },
            { id = "trash_bin", name = "垃圾桶", x = 0.285, y = 0.415 },
            { id = "mixer_truck", name = "搅拌车", x = 0.525, y = 0.740 },
            { id = "field_supplies", name = "野外物资箱", x = 0.290, y = 0.630 },
        },
        safes = {
            { name = "燃料区 · 保险箱", x = 0.290, y = 0.650, chest = 1 },
            { name = "总装厂房 · 保险箱", x = 0.420, y = 0.120, chest = 2 },
            { name = "发射工位 · 保险箱", x = 0.510, y = 0.420, chest = 3 },
            { name = "检修库区 · 保险箱", x = 0.680, y = 0.780, chest = 4 },
        },
        -- 发射指挥舱：位于发射工位东侧的控制楼，需专用红卡刷卡进入。
        room = { name = "发射指挥舱 · 主控保险箱", title = "苍穹发射场 · 发射指挥舱",
            layout = "launch", label = "指挥舱", prefix = "指挥舱",
            computerName = "指挥舱 · 发射控制终端",
            weaponCaseName = "指挥舱 · 应急武器箱",
            coatName = "指挥舱 · 航天服",
            serverName = "指挥舱 · 遥测服务器",
            x = 0.600, y = 0.240, chest = 48, safe2 = 49, computer = 50, weaponCase = 51, coat = 52, server = 53,
            cardId = "space_room_card" },
        exit = { x = 0.830, y = 0.520, name = "试车场东侧 · 固定撤离点" },
        dropExit = { x = 0.095, y = 0.855, name = "试车场西南 · 丢包撤离点" },
    },
    nuclear = {
        id = "nuclear", name = "碧流能源站", image = "image/nuclear_map_clean.png", width = 1920, height = 1080,
        -- 点位按本地底图建筑位置配置：冷却塔/反应堆安全壳/汽轮机厂房/变电站/宿舍区。
        supplies = {
            { id = "server", name = "服务器", x = 0.400, y = 0.430 },
            { id = "computer", name = "电脑", x = 0.470, y = 0.410 },
            { id = "computer_case", name = "电脑机箱", x = 0.140, y = 0.630 },
            { id = "weapon_case", name = "武器箱", x = 0.265, y = 0.560 },
            { id = "large_weapon_case", name = "大武器箱", x = 0.365, y = 0.595 },
            { id = "ammo_case", name = "弹药箱", x = 0.190, y = 0.565 },
            { id = "tool_cabinet", name = "工具柜", x = 0.085, y = 0.400 },
            { id = "toolbox", name = "工具箱", x = 0.445, y = 0.290 },
            { id = "clothing", name = "衣物", x = 0.075, y = 0.835 },
            { id = "medical_bag", name = "医疗包", x = 0.165, y = 0.425 },
            { id = "medical_pile", name = "医疗物资堆", x = 0.200, y = 0.755 },
            { id = "travel_bag", name = "旅行包", x = 0.545, y = 0.740 },
            { id = "briefcase", name = "手提箱", x = 0.520, y = 0.700 },
            { id = "storage_locker", name = "储物柜", x = 0.235, y = 0.440 },
            { id = "advanced_storage", name = "高级储物箱", x = 0.385, y = 0.115 },
            { id = "drawer_cabinet", name = "抽屉柜", x = 0.475, y = 0.090 },
            { id = "mountain_bag", name = "登山包", x = 0.035, y = 0.615 },
            { id = "courier_box", name = "快递箱", x = 0.265, y = 0.780 },
            { id = "aviation_storage", name = "航空储物箱", x = 0.275, y = 0.870 },
            { id = "trash_bin", name = "垃圾桶", x = 0.155, y = 0.255 },
            { id = "mixer_truck", name = "搅拌车", x = 0.140, y = 0.875 },
            { id = "field_supplies", name = "野外物资箱", x = 0.545, y = 0.535 },
        },
        safes = {
            { name = "反应堆厂房 · 保险箱", x = 0.290, y = 0.405, chest = 1 },
            { name = "冷却塔 · 保险箱", x = 0.505, y = 0.220, chest = 2 },
            { name = "汽轮机厂房 · 保险箱", x = 0.470, y = 0.370, chest = 3 },
            { name = "宿舍区 · 保险箱", x = 0.160, y = 0.720, chest = 4 },
        },
        -- 反应堆总控制中心：位于厂区核心反应堆厂房旁，需专用房卡刷卡进入。
        room = { name = "反应堆总控制中心 · 主控保险箱", title = "碧流能源站 · 反应堆总控制中心",
            layout = "reactor", label = "总控中心", prefix = "总控中心",
            computerName = "总控中心 · 主控终端",
            weaponCaseName = "总控中心 · 应急武器箱",
            coatName = "总控中心 · 防辐射服",
            serverName = "总控中心 · 服务器",
            x = 0.345, y = 0.235, chest = 42, safe2 = 43, computer = 44, weaponCase = 45, coat = 46, server = 47,
            cardId = "reactor_room_card" },
        exit = { x = 0.040, y = 0.505, name = "厂区西门 · 固定撤离点" },
        dropExit = { x = 0.910, y = 0.820, name = "厂区东南 · 丢包撤离点" },
    },
}
local aliases = {
    dam = "dam", ["鹰嘴坝区"] = "dam", space = "space", ["苍穹发射场"] = "space",
    nuclear = "nuclear", ["碧流能源站"] = "nuclear",
}

---@param map string?
---@return ActionMapDefinition?
function Config.Get(map)
    return maps[aliases[map or ""] or ""]
end

return Config
