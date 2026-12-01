-- 电子物资目录：名称与参考价为本项目配置，不接实时市场。
-- 占格按本项目物资规格表定义，不是官方爆率数据。
local Catalog = {}

---@class LootGrade
---@field key string
---@field name string
---@field color number[]

---@type table<string, LootGrade>
Catalog.Grades = {
    red = { key = "red", name = "红色", color = { 231, 80, 85, 255 } },
    gold = { key = "gold", name = "金色", color = { 239, 197, 107, 255 } },
    purple = { key = "purple", name = "紫色", color = { 181, 137, 220, 255 } },
    blue = { key = "blue", name = "蓝色", color = { 90, 154, 224, 255 } },
    green = { key = "green", name = "绿色", color = { 108, 174, 133, 255 } },
}
Catalog.GradeOrder = { "red", "gold", "purple", "blue", "green" }
Catalog.GradeNames = { red = "红色", gold = "金色", purple = "紫色", blue = "蓝色", green = "绿色" }
Catalog.GradeColors = {
    red = Catalog.Grades.red.color, gold = Catalog.Grades.gold.color,
    purple = Catalog.Grades.purple.color, blue = Catalog.Grades.blue.color, green = Catalog.Grades.green.color,
}

-- 保险箱必出物资，件数按难度递增：普通 2、机密 3、绝密 4 次抽签，每次必中不空签。
-- 品质概率保持原有比例，不因奖池扩容而调整。
---@class LootDropProfile
---@field rollsMin integer
---@field rollsMax integer
---@field weights {empty: number, gold: number, red: number}
---@type table<string, LootDropProfile>
Catalog.DropProfiles = {
    normal = { rollsMin = 2, rollsMax = 2, weights = { empty = 0, gold = 67, red = 3 } },
    confidential = { rollsMin = 3, rollsMax = 3, weights = { empty = 0, gold = 73, red = 12 } },
    topSecret = { rollsMin = 4, rollsMax = 4, weights = { empty = 0, gold = 73, red = 22 } },
}
-- 同品质内再按单件权重抽取；高价值大件更少见，全部 30 件均有非零权重。
local DROP_WEIGHTS = {
    red_radar = 2, red_supercomputer = 2, red_disk_array = 3, red_blade_server = 3,
    red_flight_recorder = 2, red_laptop = 1, red_info_terminal = 4, red_radio = 4,
    red_video_camera = 5, red_drone = 5, red_control_terminal = 7, red_gpu = 8,
    red_ankle_monitor = 4, red_receiver = 10, red_sensor = 10,
    gold_large_radio = 3, gold_headset = 5, gold_satellite = 3, gold_slr = 6,
    gold_glasses = 8, gold_lens = 3, gold_binoculars = 10, gold_ballistics = 10,
    gold_phone_satellite = 11, gold_ssd = 12, gold_camera = 12, gold_processor = 12,
    gold_cpu = 14, gold_phone = 14, gold_network = 12,
}
Catalog.DROP_WEIGHTS = DROP_WEIGHTS

-- 保险箱红色奖池：电子大件沿用原 DROP_WEIGHTS，收藏类大红沿用各自的掉落权重。
-- 只扩容候选，不调整任何单件或整体爆率；在 SupplyItems 定义之后组装。
---@type table<string, number>
Catalog.SafeRedWeights = {}

-- 每项保留本项目规格编号，便于回溯占格定义。
local FOOTPRINT_SOURCES = {
    red_radar = 788, red_supercomputer = 783, red_disk_array = 785, red_blade_server = 778,
    red_flight_recorder = 782, red_laptop = 789, red_info_terminal = 784, red_radio = 777,
    red_video_camera = 779, red_drone = 786, red_control_terminal = 781, red_gpu = 787,
    red_ankle_monitor = 1199, red_receiver = 1200, red_sensor = 1255,
    gold_large_radio = 790, gold_headset = 1258, gold_satellite = 780, gold_slr = 791,
    gold_glasses = 1321, gold_lens = 805, gold_binoculars = 798, gold_ballistics = 806,
    gold_phone_satellite = 799, gold_ssd = 802, gold_camera = 800, gold_processor = 794,
    gold_cpu = 803, gold_phone = 793, gold_network = 1201,
}

local function Material(id, name, price, width, height, referencePending)
    local grade = id:match("^([^_]+)_")
    local definition = Catalog.Grades[grade]
    local priceNote = referencePending and "价格为暂定参考价，完整价格待确认。"
        or "价格为本项目的本地固定参考价，不是实时市场报价。"
    return { id = id, name = name, category = "material", price = price, slots = 0,
        grade = grade, rarity = definition.name, color = definition.color,
        gridWidth = width, gridHeight = height, image = "image/loot/" .. id .. ".png",
        weight = "待核实", code = "LOOT / " .. id:upper(), purchasable = false,
        pricePending = referencePending == true, dropWeight = DROP_WEIGHTS[id],
        footprintVerified = true, footprintSource = "project://footprint/" .. FOOTPRINT_SOURCES[id],
        description = priceNote .. "占格 " .. width .. "×" .. height .. "（" .. width * height
            .. "格），已按本项目规格表核对。爆率为本项目配置。搜刮后进入所选随身容器，可在交易行出售。" }
end

---@type TradeItem[]
Catalog.Items = {
    Material("red_radar", "便携军用雷达", 2262505, 3, 3),
    Material("red_supercomputer", "军用超算单元", 2029029, 3, 3),
    Material("red_disk_array", "高速磁盘阵列", 1637299, 4, 3),
    Material("red_blade_server", "刀片服务器", 1516045, 3, 4),
    Material("red_flight_recorder", "飞行记录仪", 2257180, 3, 2),
    Material("red_laptop", "笔记本电脑", 3681111, 3, 2),
    Material("red_info_terminal", "军用信息终端", 905135, 3, 2),
    Material("red_radio", "军用电台", 1063816, 2, 2),
    Material("red_video_camera", "摄影机", 685228, 2, 2),
    Material("red_drone", "军用无人机", 578800, 2, 2),
    Material("red_control_terminal", "军用控制终端", 388595, 2, 1),
    Material("red_gpu", "显卡", 335213, 2, 1),
    Material("red_ankle_monitor", "电子脚镣", 820398, 1, 1),
    Material("red_receiver", "定位接收器", 185124, 1, 1),
    Material("red_sensor", "恒星敏感器", 183303, 1, 1),
    Material("gold_large_radio", "大型电台", 420452, 3, 2),
    Material("gold_headset", "脑机头戴设备", 207076, 2, 2),
    Material("gold_satellite", "军用卫星通讯仪", 396162, 2, 2),
    Material("gold_slr", "单反相机", 152215, 2, 2),
    Material("gold_glasses", "特工信息装备", 121959, 2, 1),
    Material("gold_lens", "镜头", 390856, 1, 1),
    Material("gold_binoculars", "军用望远镜", 99546, 2, 2),
    Material("gold_ballistics", "军用弹道计算机", 97196, 2, 1),
    Material("gold_phone_satellite", "卫星电话", 85088, 1, 2),
    Material("gold_ssd", "高速固态硬盘", 75568, 1, 1),
    Material("gold_camera", "数码相机", 74682, 1, 1),
    Material("gold_processor", "可编程处理器", 79449, 1, 1),
    -- 完整价格待确认：明确保留暂定状态，不当作精确价格。
    Material("gold_cpu", "CPU", 65000, 1, 1, true),
    Material("gold_phone", "手机", 60000, 1, 1, true),
    Material("gold_network", "军用网络模块", 70000, 1, 1, true),
}

-- 新增物资使用本项目原创图标，不借用地图点位图标。
-- 独立数组保持 Items 的原 30 件、原顺序和旧保险箱同品质抽池完全不变。
-- 占格按本项目规格表定义，不按图片比例估算。
local SUPPLY_FOOTPRINT_SOURCES = {
    gold_brain_terminal = 795, purple_thermal_imager = 797, purple_damaged_thermal = 804,
    purple_wide_lens = 796, purple_motherboard = 792, purple_ssd = 801, purple_sound_card = 807,
    purple_gs5_controller = 808, purple_speaker = 810, purple_ram = 815, purple_hifi_card = 816,
    purple_radio = 821, purple_spy_pen = 817, purple_interferer = 811, blue_solar_panel = 818,
    blue_relay = 820, blue_memory_card = 824, blue_audio_player = 832, green_power_supply = 828,
    green_dvd_drive = 826, green_keyboard = 822, green_air_cooler = 830, green_uhf_reader = 829,
    green_capacitor = 823, green_hard_drive = 825, green_circuit_board = 831,
    green_phone_battery = 833, green_mouse = 827,
    red_africa_heart = 1044, red_blood_diamond = 1356, red_ocean_tear = 1204, red_tank_model = 1041,
    red_chess_board = 1047, red_impressionist_painting = 1203, red_tear_crown = 1048,
    red_fine_porcelain = 1226, red_ifv_model = 1045, red_reis_gramophone = 1050,
    red_claudius_bust = 1042, red_fishmoon_scepter = 1353, red_life_support = 1256,
    red_musket_display = 1046, red_gold_crocodile = 1227, red_celestial_globe = 1040,
    red_rocket_fuel = 1355,
    gold_gazelle = 1043, gold_spinosaur_claw = 1049, gold_bullion = 948,
    gold_saeed_watch = 950, gold_luxury_watch = 949, gold_gilded_card = 1217,
    gold_local_jewelry = 947, gold_mantel_clock = 951, gold_jeweled_crown = 946,
    gold_hummel_figurine = 957, gold_laurel_crown = 952, gold_dancing_lady = 1354,
    gold_saeed_crossbow = 961, gold_reis_music_book = 959, gold_merit_medal = 960,
    gold_guard_ring = 953, gold_employee_award = 958, gold_gathros_judgment = 1205,
    gold_telepathy_cube = 954, gold_asara_goblet = 963, gold_pen = 1206,
    gold_raven_pendant = 955, gold_clockwork_music_box = 962, gold_pirate_coin = 956,
    gold_clam_pearls = 964, gold_mosaic_lamp = 976, gold_ceremonial_dagger = 973,
    gold_asara_lantern = 971, gold_asara_water_jug = 969, gold_asara_wine_jug = 965,
    purple_pirate_cutlass = 966, purple_gold_badge = 967, purple_horn_wall_decor = 975,
    purple_coffee_cup = 1230, purple_totem_arrow = 978, purple_consort_earrings = 970,
    blue_ammo_production_parts = 974, blue_pirate_spyglass = 968, blue_bird_sculpture = 1263,
    blue_dancing_lady = 972, blue_wristband = 1264, blue_pirate_silver_coin = 977,
    green_asara_ceramics = 983, green_sun_disc = 981, green_sphinx_statue = 979,
}
---@param id string
---@param name string
---@param price number
---@param width integer
---@param height integer
---@param dropWeight number
---@param pricePending boolean?
---@param gradeOverride string? 品质覆盖，用于旧 ID 改品质时保持存档兼容
---@return TradeItem
local function SupplyMaterial(id, name, price, width, height, dropWeight, pricePending, gradeOverride)
    local grade = gradeOverride or assert(id:match("^([^_]+)_"), "[普通物资目录] ID 缺少品质前缀：" .. id)
    local definition = assert(Catalog.Grades[grade], "[普通物资目录] 未知品质：" .. grade)
    local priceNote = pricePending and "价格待确认，暂不计参考价值。"
        or "价格为本项目的本地固定参考价，不是实时市场报价。"
    return { id = id, name = name, category = "material", price = price, slots = 0,
        grade = grade, rarity = definition.name, color = definition.color,
        gridWidth = width, gridHeight = height, image = "image/loot/" .. id .. ".png",
        weight = "待核实", code = "SUPPLY / " .. id:upper(), purchasable = false,
        pricePending = pricePending == true, dropWeight = dropWeight, footprintVerified = true,
        footprintSource = "project://footprint/" .. assert(SUPPLY_FOOTPRINT_SOURCES[id]),
        description = priceNote .. "名称、品质和物品图片为本项目原创素材。"
            .. "占格 " .. width .. "×" .. height .. "（" .. width * height
            .. "格），已按本项目规格表核对。" }
end

---@type TradeItem[]
Catalog.SupplyItems = {
    SupplyMaterial("gold_brain_terminal", "脑机控制端子", 65954, 1, 1, 8),
    SupplyMaterial("purple_thermal_imager", "军用热像仪", 68121, 2, 3, 6),
    SupplyMaterial("purple_damaged_thermal", "已损坏的热像仪", 47704, 1, 1, 10),
    SupplyMaterial("purple_wide_lens", "广角镜头", 52662, 2, 1, 8),
    SupplyMaterial("purple_motherboard", "ASOS电脑主板", 48121, 2, 2, 12),
    SupplyMaterial("purple_ssd", "固态硬盘", 34223, 1, 1, 14),
    SupplyMaterial("purple_sound_card", "专业声卡", 33021, 2, 1, 12),
    SupplyMaterial("purple_gs5_controller", "GS5 手柄", 29009, 1, 1, 12),
    SupplyMaterial("purple_speaker", "便携音响", 27327, 2, 1, 12),
    SupplyMaterial("purple_ram", "内存条", 28356, 1, 1, 16),
    SupplyMaterial("purple_hifi_card", "HIFI声卡", 25425, 2, 1, 14),
    SupplyMaterial("purple_radio", "收音机", 26040, 2, 1, 12),
    SupplyMaterial("purple_spy_pen", "间谍笔", 21331, 1, 1, 14),
    SupplyMaterial("purple_interferer", "电子干扰器", 13025, 1, 1, 14),
    SupplyMaterial("blue_solar_panel", "太阳能板", 27220, 4, 2, 10),
    SupplyMaterial("blue_relay", "继电器", 8941, 1, 1, 14),
    SupplyMaterial("blue_memory_card", "存储卡", 7961, 1, 1, 16),
    SupplyMaterial("blue_audio_player", "音频播放器", 10723, 1, 1, 12),
    SupplyMaterial("green_power_supply", "电源", 5991, 2, 2, 10),
    SupplyMaterial("green_dvd_drive", "DVD光驱", 3861, 1, 1, 12),
    SupplyMaterial("green_keyboard", "键盘", 2929, 2, 1, 12),
    SupplyMaterial("green_air_cooler", "风冷散热器", 2721, 1, 1, 12),
    SupplyMaterial("green_uhf_reader", "超高频读卡器", 2562, 1, 1, 14),
    SupplyMaterial("green_capacitor", "电容", 2519, 1, 1, 16),
    SupplyMaterial("green_hard_drive", "机械硬盘", 2332, 1, 1, 14),
    SupplyMaterial("green_circuit_board", "印刷电路板", 2596, 1, 1, 16),
    SupplyMaterial("green_phone_battery", "手机电池", 0, 1, 1, 14, true),
    SupplyMaterial("green_mouse", "鼠标", 922, 1, 1, 18),
    -- 本轮新增实物保留存档 ID 与规格；已升级为大红的旧金类物资保留 gold_* ID。
    SupplyMaterial("red_rocket_fuel", "火箭燃料", 684000, 3, 4, 2),
    SupplyMaterial("red_africa_heart", "巨型钻石原石", 13798384, 1, 1, 1),
    SupplyMaterial("red_ocean_tear", "深海蓝宝石", 32099233, 1, 1, 1),
    SupplyMaterial("red_tank_model", "主战坦克模型", 2142119, 3, 3, 2),
    SupplyMaterial("red_chess_board", "奢华棋盘", 3435702, 3, 3, 1),
    SupplyMaterial("red_impressionist_painting", "印象派名画", 2105569, 3, 3, 2),
    SupplyMaterial("red_tear_crown", "宝石泪冠", 3294707, 3, 3, 1),
    SupplyMaterial("red_fine_porcelain", "名窑瓷器", 1495216, 2, 4, 3),
    SupplyMaterial("red_ifv_model", "步战车模型", 1386437, 3, 2, 3),
    SupplyMaterial("red_reis_gramophone", "古董留声机", 1282036, 2, 3, 3),
    SupplyMaterial("red_claudius_bust", "古代大理石半身像", 1392878, 2, 3, 3),
    SupplyMaterial("red_fishmoon_scepter", "黄金权杖首", 7322738, 2, 3, 1),
    SupplyMaterial("red_life_support", "便携式生命支持系统", 648781, 2, 2, 4),
    SupplyMaterial("red_musket_display", "滑膛枪展品", 736050, 4, 1, 4),
    SupplyMaterial("red_gold_crocodile", "黄金鳄鱼头雕像", 521227, 2, 2, 5),
    SupplyMaterial("red_celestial_globe", "古代天体仪", 578433, 2, 2, 5),
    SupplyMaterial("gold_gazelle", "黄金瞪羚", 432780, 2, 2, 3),
    SupplyMaterial("gold_spinosaur_claw", "棘龙爪化石", 350040, 2, 1, 4),
    SupplyMaterial("gold_bullion", "万足金条", 333903, 1, 2, 4, false, "red"),
    SupplyMaterial("gold_saeed_watch", "古董怀表", 216831, 1, 1, 6),
    SupplyMaterial("gold_luxury_watch", "劳力士", 212469, 1, 1, 6, false, "red"),
    SupplyMaterial("gold_gilded_card", "鎏金卡牌", 197787, 1, 1, 6),
    SupplyMaterial("gold_local_jewelry", "本地特色首饰", 398896, 3, 2, 3),
    SupplyMaterial("gold_mantel_clock", "座钟", 199972, 2, 2, 6),
    SupplyMaterial("gold_jeweled_crown", "珠宝头冠", 145282, 3, 1, 7),
    SupplyMaterial("gold_hummel_figurine", "古典陶瓷人偶", 91550, 1, 2, 8),
    SupplyMaterial("gold_laurel_crown", "金枝桂冠", 85856, 2, 1, 8),
    -- 金、蓝两版女郎挂饰有不同 ID、图标、价格及品质，不能合并。
    SupplyMaterial("gold_dancing_lady", "起舞的女郎挂饰", 84443, 1, 2, 8),
    SupplyMaterial("gold_saeed_crossbow", "精致手弩", 83934, 2, 1, 8),
    SupplyMaterial("gold_reis_music_book", "古董乐谱本", 90955, 1, 2, 8),
    SupplyMaterial("gold_merit_medal", "功绩勋章", 82213, 1, 1, 8),
    SupplyMaterial("gold_guard_ring", "卫队金扳指", 171197, 1, 1, 6),
    SupplyMaterial("gold_employee_award", "优秀雇员奖杯", 68458, 1, 1, 10),
    SupplyMaterial("gold_gathros_judgment", "审判徽记", 64141, 1, 1, 10),
    SupplyMaterial("gold_telepathy_cube", "心灵感应.魔方", 76771, 1, 1, 8),
    SupplyMaterial("gold_asara_goblet", "古典金属酒杯", 63296, 1, 1, 10),
    SupplyMaterial("gold_pen", "金笔", 62567, 1, 1, 10),
    SupplyMaterial("gold_raven_pendant", "渡鸦项坠", 63471, 1, 1, 10),
    SupplyMaterial("gold_clockwork_music_box", "发条八音盒", 59277, 1, 1, 10),
    SupplyMaterial("gold_pirate_coin", "亮闪闪的海盗金币", 58234, 1, 1, 10),
    SupplyMaterial("gold_clam_pearls", "三角蚌小珍珠", 56760, 1, 1, 10),
    SupplyMaterial("gold_mosaic_lamp", "马赛克灯台", 129208, 2, 3, 7),
    SupplyMaterial("gold_ceremonial_dagger", "仪典匕首", 99634, 3, 2, 8),
    SupplyMaterial("gold_asara_lantern", "民族风提灯", 36440, 1, 2, 12),
    SupplyMaterial("gold_asara_water_jug", "民族风水壶", 34712, 1, 2, 12),
    SupplyMaterial("gold_asara_wine_jug", "民族风酒壶", 25044, 1, 2, 14),
    SupplyMaterial("purple_pirate_cutlass", "海盗弯刀", 36322, 1, 1, 12),
    SupplyMaterial("purple_gold_badge", "黄金饰章", 22060, 1, 2, 14),
    SupplyMaterial("purple_horn_wall_decor", "犄角墙饰", 18508, 2, 1, 14),
    SupplyMaterial("purple_coffee_cup", "典雅咖啡杯", 15108, 1, 1, 16),
    SupplyMaterial("purple_totem_arrow", "图腾箭矢", 14792, 1, 1, 16),
    SupplyMaterial("purple_consort_earrings", "后妃耳环", 13331, 1, 1, 16),
    SupplyMaterial("blue_ammo_production_parts", "初级子弹生产零件", 21598, 1, 2, 10),
    SupplyMaterial("blue_pirate_spyglass", "古老的海盗望远镜", 11515, 1, 2, 14),
    SupplyMaterial("blue_bird_sculpture", "鸟雕", 10963, 1, 1, 14),
    SupplyMaterial("blue_dancing_lady", "“起舞的女郎”挂饰", 14782, 1, 2, 12),
    SupplyMaterial("blue_wristband", "腕带", 10395, 1, 1, 14),
    SupplyMaterial("blue_pirate_silver_coin", "古怪的海盗银币", 8885, 1, 1, 16),
    SupplyMaterial("green_asara_ceramics", "民族风陶瓷", 5858, 2, 2, 10),
    SupplyMaterial("green_sun_disc", "太阳碟", 5235, 2, 2, 10),
    SupplyMaterial("green_sphinx_statue", "古老的斯芬克斯像", 5058, 2, 2, 10),
    -- 追加在末尾：前面的累计权重边界不变，仅新增这一件候选。
    SupplyMaterial("red_blood_diamond", "血钻原石", 50000000, 2, 2, 1),
}

-- 旧存档可能持有此前的概念补给 ID：只兼容读档，不进入新掉落池。
-- 保留旧占格/价格，避免恢复账户时物品越界或资产丢失；显示对应用户物资，不再显示点位图片。
---@type TradeItem[]
Catalog.LegacySupplyItems = {}
---@class LegacySupplyEntry
---@field id string
---@field replacement string
---@field price number
---@field width integer
---@field height integer
---@type LegacySupplyEntry[]
local legacy = {
    { id = "green_tool_parts", replacement = "green_circuit_board", price = 6500, width = 1, height = 1 },
    { id = "blue_toolkit", replacement = "blue_relay", price = 18500, width = 2, height = 1 },
    { id = "purple_precision_parts", replacement = "purple_motherboard", price = 46500, width = 2, height = 2 },
    { id = "green_bandage_pack", replacement = "green_phone_battery", price = 4500, width = 1, height = 1 },
    { id = "blue_medical_supplies", replacement = "blue_audio_player", price = 16500, width = 1, height = 2 },
    { id = "purple_surgical_supplies", replacement = "purple_thermal_imager", price = 42000, width = 2, height = 2 },
    { id = "green_ammo_supplies", replacement = "green_capacitor", price = 5200, width = 1, height = 1 },
    { id = "blue_ammo_supplies", replacement = "blue_relay", price = 16000, width = 2, height = 1 },
    { id = "purple_maintenance_supplies", replacement = "purple_damaged_thermal", price = 39000, width = 2, height = 2 },
    { id = "green_daily_supplies", replacement = "green_mouse", price = 3800, width = 1, height = 1 },
    { id = "blue_field_rations", replacement = "blue_audio_player", price = 14000, width = 1, height = 2 },
    { id = "blue_office_documents", replacement = "blue_memory_card", price = 12500, width = 1, height = 1 },
    { id = "purple_technical_documents", replacement = "purple_spy_pen", price = 48000, width = 2, height = 1 },
    { id = "purple_circuit_module", replacement = "purple_hifi_card", price = 51000, width = 2, height = 1 },
}
for _, entry in ipairs(legacy) do
    for _, source in ipairs(Catalog.SupplyItems) do
        if source.id == entry.replacement then
            local item = {} --[[@as TradeItem]]
            for key, value in pairs(source) do item[key] = value end
            item.id, item.name, item.price = entry.id, source.name .. "（旧版）", entry.price
            item.gridWidth, item.gridHeight, item.dropWeight = entry.width, entry.height, nil
            item.code, item.pricePending = "LEGACY / " .. item.id:upper(), true
            item.footprintVerified, item.footprintSource = false, nil
            item.description = "旧版概念补给的存档兼容物品，现使用用户素材中的" .. source.name
                .. "显示；保留旧参考价和占格，不进入新掉落池。"
            Catalog.LegacySupplyItems[#Catalog.LegacySupplyItems + 1] = item
            break
        end
    end
end

-- ============================================================================
-- 物资类型：仅用于交易行物资图鉴的左侧分类，不影响掉落、占格或价格。
-- 每件在册物资都必须归入且只归入一类，漏标会在加载时报错，避免图鉴里出现无名分类。
-- ============================================================================

---@class LootKind
---@field key string
---@field name string
---@field note string 一句话说明该类型收录什么

-- 顺序即图鉴左侧的展示顺序：先实用物资，再收藏与装饰。
---@type LootKind[]
Catalog.KindList = {
    { key = "electronics", name = "电子设备", note = "电脑、电台、影像与各类电子元件" },
    { key = "weapons", name = "军械模型", note = "枪械展品、冷兵器与军械模型" },
    { key = "jewelry", name = "珠宝贵金属", note = "宝石、首饰、金条与纪念铸币" },
    { key = "art", name = "艺术品古董", note = "绘画、瓷器、雕塑与古董摆件" },
    { key = "daily", name = "日用杂项", note = "酒具、灯具、文具等生活器物" },
}

---@type table<string, LootKind>
Catalog.Kinds = {}
for _, kind in ipairs(Catalog.KindList) do Catalog.Kinds[kind.key] = kind end

-- id → 类型。按类型分组书写，便于核对同一批物资是否归类一致。
local KIND_IDS = {
    electronics = {
        -- 原电子物资目录 30 件
        "red_radar", "red_supercomputer", "red_disk_array", "red_blade_server", "red_flight_recorder",
        "red_laptop", "red_info_terminal", "red_radio", "red_video_camera", "red_drone",
        "red_control_terminal", "red_gpu", "red_ankle_monitor", "red_receiver", "red_sensor",
        "gold_large_radio", "gold_headset", "gold_satellite", "gold_slr", "gold_glasses",
        "gold_lens", "gold_binoculars", "gold_ballistics", "gold_phone_satellite", "gold_ssd",
        "gold_camera", "gold_processor", "gold_cpu", "gold_phone", "gold_network",
        -- 用户截图物资中的电子件
        "gold_brain_terminal", "purple_thermal_imager", "purple_damaged_thermal", "purple_wide_lens",
        "purple_motherboard", "purple_ssd", "purple_sound_card", "purple_gs5_controller", "purple_speaker",
        "purple_ram", "purple_hifi_card", "purple_radio", "purple_spy_pen", "purple_interferer",
        "blue_solar_panel", "blue_relay", "blue_memory_card", "blue_audio_player",
        "green_power_supply", "green_dvd_drive", "green_keyboard", "green_air_cooler", "green_uhf_reader",
        "green_capacitor", "green_hard_drive", "green_circuit_board", "green_phone_battery", "green_mouse",
        "red_life_support",
        "red_rocket_fuel",
    },
    weapons = {
        "red_tank_model", "red_ifv_model", "red_musket_display", "gold_saeed_crossbow",
        "gold_ceremonial_dagger", "purple_pirate_cutlass", "purple_totem_arrow", "blue_ammo_production_parts",
    },
    jewelry = {
        "red_africa_heart", "red_blood_diamond", "red_ocean_tear", "red_tear_crown", "red_fishmoon_scepter",
        "gold_bullion", "gold_luxury_watch", "gold_local_jewelry", "gold_jeweled_crown", "gold_laurel_crown", "gold_dancing_lady", "gold_merit_medal",
        "gold_saeed_watch", "gold_guard_ring", "gold_gathros_judgment", "gold_raven_pendant", "gold_pirate_coin",
        "gold_clam_pearls", "purple_gold_badge", "purple_consort_earrings",
        "blue_dancing_lady", "blue_pirate_silver_coin",
    },
    art = {
        "red_chess_board", "red_impressionist_painting", "red_fine_porcelain", "red_reis_gramophone",
        "red_claudius_bust", "red_gold_crocodile", "red_celestial_globe", "gold_gazelle",
        "gold_spinosaur_claw", "gold_gilded_card", "gold_mantel_clock", "gold_hummel_figurine",
        "gold_reis_music_book", "gold_employee_award", "gold_telepathy_cube", "gold_clockwork_music_box",
        "purple_horn_wall_decor", "blue_pirate_spyglass", "blue_bird_sculpture",
        "green_asara_ceramics", "green_sun_disc", "green_sphinx_statue",
    },
    daily = {
        "gold_asara_goblet", "gold_pen", "gold_mosaic_lamp", "gold_asara_lantern",
        "gold_asara_water_jug", "gold_asara_wine_jug", "purple_coffee_cup", "blue_wristband",
    },
}

-- 回填类型并核对：图鉴只收录当前掉落池，旧版兼容物品不参与分类。
---@type table<string, string>
local KIND_OF = {}
for kind, ids in pairs(KIND_IDS) do
    for _, id in ipairs(ids) do
        assert(not KIND_OF[id], "[物资图鉴] 物资重复归类：" .. id)
        KIND_OF[id] = kind
    end
end

-- 图鉴条目：在通用物品结构上补一个必填的类型键。
---@class LootCodexItem : TradeItem
---@field kind string

---@type LootCodexItem[]
Catalog.CodexItems = {}
local function RegisterCodex(items)
    for _, item in ipairs(items) do
        local kind = assert(KIND_OF[item.id], "[物资图鉴] 物资未归类：" .. item.id)
        ---@cast item LootCodexItem
        item.kind = kind
        Catalog.CodexItems[#Catalog.CodexItems + 1] = item
    end
end
RegisterCodex(Catalog.Items)
RegisterCodex(Catalog.SupplyItems)

-- 归类表里写了但目录中不存在的 id，说明改名或删除后忘了同步，直接报错。
local inCodex = {}
for _, item in ipairs(Catalog.CodexItems) do inCodex[item.id] = true end
for id in pairs(KIND_OF) do
    assert(inCodex[id], "[物资图鉴] 归类表中的物资不存在：" .. id)
end

-- 每个类型至少收录一件，空分类不应出现在左侧列表。
local kindCounts = {}
for _, item in ipairs(Catalog.CodexItems) do
    kindCounts[item.kind] = (kindCounts[item.kind] or 0) + 1
end
for _, kind in ipairs(Catalog.KindList) do
    assert(kindCounts[kind.key], "[物资图鉴] 类型下没有物资：" .. kind.key)
end
Catalog.KindCounts = kindCounts

---@param id string
---@return string? 类型键
function Catalog.KindOf(id)
    for _, item in ipairs(Catalog.CodexItems) do
        if item.id == id then return item.kind end
    end
    return nil
end

-- 保险箱红色奖池组装：电子类取原 DROP_WEIGHTS，收藏类取 SupplyMaterial 自带的 dropWeight。
-- 只扩展候选范围，不改任何单件权重，因此各件相对稀有度与原设计一致。
for _, item in ipairs(Catalog.Items) do
    if item.grade == "red" then Catalog.SafeRedWeights[item.id] = item.dropWeight end
end
for _, item in ipairs(Catalog.SupplyItems) do
    if item.grade == "red" then Catalog.SafeRedWeights[item.id] = item.dropWeight end
end

return Catalog
