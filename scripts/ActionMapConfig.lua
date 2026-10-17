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
---@field lockStyle string? wall 为破壁行动柜墙，未设置时保留原保险箱
---@field doors integer? 柜墙可开启柜门数；占用 chest 起的连续容器编号

---@class ActionMapDefinition
---@field id string
---@field name string
---@field image string
---@field width integer
---@field height integer
---@field supplies ActionSupplyMarker[]
---@field safes ActionSafeMarker[]
---@field exit {x: number, y: number, name: string}

---@type table<string, ActionMapDefinition>
local maps = {
    dam = {
        id = "dam", name = "大坝", image = "image/action_map_clean.png", width = 1920, height = 1080,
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
            -- 上传截图红箭头指向坝顶建筑，独立于下方行政辖区两箱；原点位不挪动。
            -- 保管区一排 10 个柜门各自一个容器：27–36，整墙共用一个倒计时。
            { name = "坝顶 · 破壁行动保管区", x = 0.562, y = 0.170, chest = 27, lockStyle = "wall", doors = 10 },
        },
        exit = { x = 0.2607, y = 0.5722, name = "水泥厂西南 · 固定撤离点" },
    },
    space = {
        id = "space", name = "航天基地", image = "image/space_map_clean.png", width = 1280, height = 1080,
        -- 本地清理图裁掉原图左侧 340 像素，保持基地形状不拉伸。
        -- 点位按原图建筑位置转换，宿舍/总装/发射/试车区分别配置；同类只放一处，容器不共享。
        supplies = {
            { id = "server", name = "服务器", x = (940 - 340) / 1280, y = 154 / 1080 },
            { id = "computer", name = "电脑", x = (1320 - 340) / 1280, y = 217 / 1080 },
            { id = "computer_case", name = "电脑机箱", x = (1060 - 340) / 1280, y = 139 / 1080 },
            { id = "weapon_case", name = "武器箱", x = (563 - 340) / 1280, y = 377 / 1080 },
            { id = "large_weapon_case", name = "大武器箱", x = (1335 - 340) / 1280, y = 504 / 1080 },
            { id = "ammo_case", name = "弹药箱", x = (1190 - 340) / 1280, y = 337 / 1080 },
            { id = "tool_cabinet", name = "工具柜", x = (805 - 340) / 1280, y = 345 / 1080 },
            { id = "toolbox", name = "工具箱", x = (1190 - 340) / 1280, y = 135 / 1080 },
            { id = "clothing", name = "衣物", x = (615 - 340) / 1280, y = 215 / 1080 },
            { id = "medical_bag", name = "医疗包", x = (592 - 340) / 1280, y = 317 / 1080 },
            { id = "medical_pile", name = "医疗物资堆", x = (795 - 340) / 1280, y = 530 / 1080 },
            { id = "travel_bag", name = "旅行包", x = (790 - 340) / 1280, y = 1010 / 1080 },
            { id = "briefcase", name = "手提箱", x = (1075 - 340) / 1280, y = 488 / 1080 },
            { id = "storage_locker", name = "储物柜", x = (920 - 340) / 1280, y = 550 / 1080 },
            { id = "advanced_storage", name = "高级储物箱", x = (920 - 340) / 1280, y = 327 / 1080 },
            { id = "drawer_cabinet", name = "抽屉柜", x = (1065 - 340) / 1280, y = 320 / 1080 },
            { id = "mountain_bag", name = "登山包", x = (1190 - 340) / 1280, y = 710 / 1080 },
            { id = "courier_box", name = "快递箱", x = (1195 - 340) / 1280, y = 615 / 1080 },
            { id = "aviation_storage", name = "航空储物箱", x = (1090 - 340) / 1280, y = 620 / 1080 },
            { id = "trash_bin", name = "垃圾桶", x = (687 - 340) / 1280, y = 433 / 1080 },
            { id = "mixer_truck", name = "搅拌车", x = (1000 - 340) / 1280, y = 774 / 1080 },
            { id = "field_supplies", name = "野外物资箱", x = (690 - 340) / 1280, y = 662 / 1080 },
        },
        safes = {
            { name = "浮力室 · 保险箱", x = (850 - 340) / 1280, y = 434 / 1080, chest = 1 },
            { name = "总装室 · 保险箱", x = (965 - 340) / 1280, y = 447 / 1080, chest = 2 },
            { name = "蓝室 · 保险箱", x = (1080 - 340) / 1280, y = 415 / 1080, chest = 3 },
            { name = "发射区 · 保险箱", x = (900 - 340) / 1280, y = 930 / 1080, chest = 4 },
        },
        exit = { x = (1370 - 340) / 1280, y = 827 / 1080, name = "水平试车间东侧 · 固定撤离点" },
    },
    nuclear = {
        id = "nuclear", name = "核电站", image = "image/nuclear_map_clean.png", width = 1248, height = 968,
        -- 上传截图为 1920×1080；本地清理 HUD/旧标记后裁剪 (320,55)–(1568,1023)。
        -- 点位按保留的厂房、学院、研究所与仓库配置，不代表原游戏官方物资位置。
        supplies = {
            { id = "server", name = "服务器", x = 925 / 1248, y = 425 / 968 },
            { id = "computer", name = "电脑", x = 1040 / 1248, y = 405 / 968 },
            { id = "computer_case", name = "电脑机箱", x = 310 / 1248, y = 615 / 968 },
            { id = "weapon_case", name = "武器箱", x = 540 / 1248, y = 545 / 968 },
            { id = "large_weapon_case", name = "大武器箱", x = 745 / 1248, y = 580 / 968 },
            { id = "ammo_case", name = "弹药箱", x = 390 / 1248, y = 550 / 968 },
            { id = "tool_cabinet", name = "工具柜", x = 180 / 1248, y = 390 / 968 },
            { id = "toolbox", name = "工具箱", x = 970 / 1248, y = 280 / 968 },
            { id = "clothing", name = "衣物", x = 155 / 1248, y = 815 / 968 },
            { id = "medical_bag", name = "医疗包", x = 340 / 1248, y = 415 / 968 },
            { id = "medical_pile", name = "医疗物资堆", x = 415 / 1248, y = 735 / 968 },
            { id = "travel_bag", name = "旅行包", x = 1155 / 1248, y = 720 / 968 },
            { id = "briefcase", name = "手提箱", x = 1095 / 1248, y = 680 / 968 },
            { id = "storage_locker", name = "储物柜", x = 480 / 1248, y = 430 / 968 },
            { id = "advanced_storage", name = "高级储物箱", x = 800 / 1248, y = 110 / 968 },
            { id = "drawer_cabinet", name = "抽屉柜", x = 985 / 1248, y = 85 / 968 },
            { id = "mountain_bag", name = "登山包", x = 75 / 1248, y = 600 / 968 },
            { id = "courier_box", name = "快递箱", x = 540 / 1248, y = 760 / 968 },
            { id = "aviation_storage", name = "航空储物箱", x = 560 / 1248, y = 850 / 968 },
            { id = "trash_bin", name = "垃圾桶", x = 320 / 1248, y = 245 / 968 },
            { id = "mixer_truck", name = "搅拌车", x = 285 / 1248, y = 855 / 968 },
            { id = "field_supplies", name = "野外物资箱", x = 1160 / 1248, y = 520 / 968 },
        },
        safes = {
            { name = "核心反应区 · 保险箱", x = 600 / 1248, y = 395 / 968, chest = 1 },
            { name = "压水堆 · 保险箱", x = 1045 / 1248, y = 215 / 968, chest = 2 },
            { name = "仿星器研究所 · 保险箱", x = 975 / 1248, y = 360 / 968, chest = 3 },
            { name = "老科学院 · 保险箱", x = 330 / 1248, y = 700 / 968, chest = 4 },
        },
        exit = { x = 85 / 1248, y = 490 / 968, name = "应急火电站西侧 · 固定撤离点" },
    },
}
local aliases = {
    dam = "dam", ["大坝"] = "dam", space = "space", ["航天基地"] = "space",
    nuclear = "nuclear", ["核电站"] = "nuclear",
}

---@param map string?
---@return ActionMapDefinition?
function Config.Get(map)
    return maps[aliases[map or ""] or ""]
end

return Config
