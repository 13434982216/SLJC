-- 独立物资点掉落配置：项目暂定的非官方概率，不声称来自正式游戏核实数据。
-- 不依赖 ActionMapUI/UI，不修改 Catalog.DropProfiles，也不接入旧 LootRoll 默认保险箱抽池。
local Catalog = require("LootCatalog")
local Config = {}

---@class SupplyLootProfile
---@field rollsMin integer 每箱最少抽签次数（含空签，不是保底物品数）。
---@field rollsMax integer 每箱最多抽签次数。
---@field weights table<string, number> 每次品质/空签相对权重；本配置总和为 100。
---@field itemWeights table<string, number> 同品质单件相对权重白名单；缺失 ID 不得回退到默认池。
---@field columns integer
---@field rows integer

---@class SupplyLootPoint
---@field name string
---@field profiles table<string, SupplyLootProfile> 模式 ID 到独立配置；safe 另有 topSecret。

---@class SupplyLootSpec
---@field id string
---@field name string
---@field pools string[] 可组合的主题模板。
---@field normal number[] 顺序：empty/green/blue/purple/gold/red。
---@field confidential number[] 顺序同上。
---@field rolls integer[] 顺序：普通 min/max、机密 min/max。
---@field items table<string, number> 此点的单件权重覆盖。

-- 顺序严格对应 ActionMapUI.SupplyPoints；safe 不在此数组中。
---@type string[]
Config.PointOrder = {
    "server", "computer", "computer_case", "weapon_case", "large_weapon_case", "ammo_case",
    "tool_cabinet", "toolbox", "clothing", "medical_bag", "medical_pile", "travel_bag", "briefcase",
    "storage_locker", "advanced_storage", "drawer_cabinet", "mountain_bag", "courier_box",
    "aviation_storage", "trash_bin", "mixer_truck", "field_supplies",
}

-- 地图和模式共同选择配置：鹰嘴坝区普通/机密，碧流能源站与苍穹发射场机密/绝密；其他地图未开放。
local MAP_IDS = {
    dam = "dam", ["鹰嘴坝区"] = "dam",
    nuclear = "nuclear", ["碧流能源站"] = "nuclear",
    space = "space", ["苍穹发射场"] = "space",
    valley = "valley", ["青溪峡谷"] = "valley",
    alcatraz = "alcatraz", ["孤屿要塞"] = "alcatraz",
}
local MODE_IDS = {
    normal = "normal", ["普通"] = "normal",
    confidential = "confidential", ["机密"] = "confidential",
    topSecret = "topSecret", ["绝密"] = "topSecret",
}
local QUALITY_KEYS = { "empty", "green", "blue", "purple", "gold", "red" }

-- 模板只决定物资主题/白名单；品质概率和抽数由下面每个点的明确参数决定。
-- 所有主题只引用已有实物；医疗/弹药点也搜出现有物资，不再编造补给或使用容器图。
-- 同一物品在多个主题中出现时权重累加，再应用点位覆盖，均不是官方单件概率。
---@type table<string, table<string, number>>
local POOLS = {
    electronics = {
        green_power_supply = 10, green_dvd_drive = 12, green_keyboard = 12,
        green_air_cooler = 12, green_uhf_reader = 14, green_capacitor = 16,
        green_hard_drive = 14, green_circuit_board = 16, green_phone_battery = 14, green_mouse = 18,
        blue_relay = 14, blue_memory_card = 16, blue_audio_player = 12, blue_solar_panel = 10,
        purple_motherboard = 12, purple_ssd = 14, purple_sound_card = 12,
        purple_gs5_controller = 12, purple_ram = 16, purple_hifi_card = 14,
        gold_cpu = 14, gold_processor = 12, gold_ssd = 12, gold_network = 10, gold_brain_terminal = 8,
        red_supercomputer = 2, red_disk_array = 3, red_blade_server = 3,
        red_laptop = 1, red_info_terminal = 4, red_control_terminal = 7, red_gpu = 8,
    },
    communications = {
        green_phone_battery = 14, green_uhf_reader = 14,
        blue_audio_player = 12, blue_memory_card = 12, blue_relay = 10,
        purple_radio = 12, purple_speaker = 12, purple_interferer = 14,
        gold_large_radio = 3, gold_headset = 5, gold_satellite = 3,
        gold_phone_satellite = 11, gold_phone = 14,
        red_radio = 4, red_receiver = 10, red_ankle_monitor = 4,
    },
    optics = {
        purple_thermal_imager = 6, purple_damaged_thermal = 10, purple_wide_lens = 8,
        gold_slr = 6, gold_glasses = 8, gold_lens = 3, gold_binoculars = 10,
        gold_ballistics = 10, gold_camera = 12, red_video_camera = 5, red_drone = 5,
    },
    avionics = {
        blue_solar_panel = 10, blue_relay = 12, purple_interferer = 14, purple_thermal_imager = 6,
        gold_satellite = 3, gold_network = 12, gold_ballistics = 10,
        red_radar = 2, red_flight_recorder = 2, red_drone = 5, red_sensor = 10,
    },
    tools = {
        green_circuit_board = 16, green_capacitor = 16, green_power_supply = 10, green_air_cooler = 12,
        blue_relay = 14, blue_solar_panel = 10, purple_motherboard = 12, purple_hifi_card = 14,
    },
    medical = {
        red_life_support = 4,
        green_phone_battery = 14, green_capacitor = 16, green_circuit_board = 12,
        blue_audio_player = 12, blue_relay = 14, purple_thermal_imager = 6, purple_damaged_thermal = 10,
    },
    ammunition = {
        blue_ammo_production_parts = 10,
        green_capacitor = 16, green_circuit_board = 14, green_uhf_reader = 12,
        blue_relay = 14, blue_memory_card = 12, purple_damaged_thermal = 10, purple_interferer = 14,
    },
    daily = {
        green_mouse = 18, green_phone_battery = 14, green_keyboard = 12,
        blue_audio_player = 12, blue_memory_card = 16, purple_gs5_controller = 12, purple_speaker = 12,
        blue_wristband = 14,
    },
    documents = {
        gold_reis_music_book = 8,
        blue_memory_card = 16, purple_spy_pen = 14, purple_ssd = 14,
        gold_ssd = 12, gold_phone = 14, red_info_terminal = 4,
    },
    collectibles = {
        red_africa_heart = 1, red_blood_diamond = 1, red_ocean_tear = 1, red_tank_model = 2, red_chess_board = 1,
        red_impressionist_painting = 2, red_tear_crown = 1, red_fine_porcelain = 3,
        red_ifv_model = 3, red_reis_gramophone = 3, red_claudius_bust = 3,
        red_fishmoon_scepter = 1, red_musket_display = 4, red_gold_crocodile = 5, red_celestial_globe = 5,
        gold_gazelle = 3, gold_spinosaur_claw = 4, gold_bullion = 4,
        gold_saeed_watch = 6, gold_luxury_watch = 6, gold_gilded_card = 6, gold_local_jewelry = 3,
        gold_mantel_clock = 6, gold_jeweled_crown = 7, gold_hummel_figurine = 8, gold_laurel_crown = 8,
        gold_dancing_lady = 8, gold_saeed_crossbow = 8, gold_merit_medal = 8,
        gold_guard_ring = 6, gold_employee_award = 10, gold_gathros_judgment = 10,
        gold_telepathy_cube = 8, gold_asara_goblet = 10, gold_pen = 10,
        gold_raven_pendant = 10, gold_clockwork_music_box = 10, gold_pirate_coin = 10,
        gold_clam_pearls = 10, gold_mosaic_lamp = 7, gold_ceremonial_dagger = 8,
        gold_asara_lantern = 12, gold_asara_water_jug = 12, gold_asara_wine_jug = 14,
        purple_pirate_cutlass = 12, purple_gold_badge = 14, purple_horn_wall_decor = 14,
        purple_coffee_cup = 16, purple_totem_arrow = 16, purple_consort_earrings = 16,
        blue_pirate_spyglass = 14, blue_bird_sculpture = 14, blue_dancing_lady = 12, blue_pirate_silver_coin = 16,
        green_asara_ceramics = 10, green_sun_disc = 10, green_sphinx_statue = 10,
    },
    industrial = {
        green_power_supply = 10, green_circuit_board = 16, blue_relay = 14, blue_solar_panel = 10,
        purple_motherboard = 12, purple_interferer = 14,
        gold_processor = 12, gold_network = 8, red_control_terminal = 7,
    },
}

-- 各列品质权重含空签，共 100；机密中原本可出红的点位从金色转移权重，提高出红率。
-- 普通模式、空签、抽数和各点主题白名单不变；零概率品质不会绕过该点限制。
---@type SupplyLootSpec[]
local SPECS = {
    { id = "server", name = "服务器", pools = { "electronics", "communications" },
        normal = { 18, 12, 27, 28, 13, 2 }, confidential = { 8, 6, 20, 34, 24, 8 }, rolls = { 2, 4, 3, 5 },
        items = { red_blade_server = 12, red_disk_array = 10, gold_network = 22, purple_hifi_card = 24 } },
    -- 解密结果只出电子物资；不混入 documents 的乐谱本等非电子收藏物。
    { id = "computer", name = "电脑", pools = { "electronics" },
        normal = { 22, 15, 30, 22, 10, 1 }, confidential = { 10, 8, 26, 28, 23, 5 }, rolls = { 1, 3, 2, 4 },
        items = { gold_ssd = 24, gold_cpu = 20, red_laptop = 4, blue_memory_card = 18 } },
    { id = "computer_case", name = "电脑机箱", pools = { "electronics", "tools" },
        normal = { 20, 25, 30, 18, 6, 1 }, confidential = { 10, 14, 31, 28, 12, 5 }, rolls = { 2, 3, 3, 4 },
        items = { gold_cpu = 25, red_gpu = 20, green_circuit_board = 25, purple_motherboard = 24 } },
    { id = "weapon_case", name = "武器箱", pools = { "ammunition", "tools", "optics" },
        normal = { 20, 36, 32, 10, 2, 0 }, confidential = { 12, 20, 38, 24, 6, 0 }, rolls = { 2, 4, 3, 5 },
        items = { purple_damaged_thermal = 22, blue_relay = 24, gold_ballistics = 25 } },
    { id = "large_weapon_case", name = "大武器箱", pools = { "ammunition", "tools", "optics", "avionics" },
        normal = { 15, 25, 34, 18, 7, 1 }, confidential = { 7, 12, 30, 30, 16, 5 }, rolls = { 3, 5, 4, 7 },
        items = { purple_damaged_thermal = 28, gold_binoculars = 22, red_drone = 12 } },
    { id = "ammo_case", name = "弹药箱", pools = { "ammunition" },
        normal = { 24, 42, 28, 6, 0, 0 }, confidential = { 13, 26, 40, 21, 0, 0 }, rolls = { 3, 5, 4, 6 },
        items = { green_capacitor = 30, blue_relay = 24 } },
    { id = "tool_cabinet", name = "工具柜", pools = { "tools", "industrial" },
        normal = { 18, 32, 32, 14, 4, 0 }, confidential = { 8, 19, 35, 28, 10, 0 }, rolls = { 3, 5, 4, 6 },
        items = { blue_relay = 24, purple_motherboard = 16, gold_processor = 18 } },
    { id = "toolbox", name = "工具箱", pools = { "tools" },
        normal = { 28, 40, 24, 8, 0, 0 }, confidential = { 15, 28, 35, 22, 0, 0 }, rolls = { 1, 3, 2, 4 },
        items = { green_circuit_board = 28, blue_relay = 16 } },
    { id = "clothing", name = "衣物", pools = { "daily", "documents" },
        normal = { 32, 46, 18, 4, 0, 0 }, confidential = { 20, 34, 31, 15, 0, 0 }, rolls = { 1, 2, 2, 3 },
        items = { green_mouse = 32, blue_audio_player = 20, purple_spy_pen = 3 } },
    { id = "medical_bag", name = "医疗包", pools = { "medical" },
        normal = { 21, 45, 27, 7, 0, 0 }, confidential = { 10, 31, 37, 22, 0, 0 }, rolls = { 1, 3, 2, 4 },
        items = { green_phone_battery = 30, blue_audio_player = 18 } },
    { id = "medical_pile", name = "医疗物资堆", pools = { "medical" },
        normal = { 14, 36, 34, 16, 0, 0 }, confidential = { 6, 20, 40, 34, 0, 0 }, rolls = { 3, 5, 4, 7 },
        items = { blue_audio_player = 24, purple_thermal_imager = 18 } },
    { id = "travel_bag", name = "旅行包", pools = { "daily", "medical", "documents", "optics" },
        normal = { 25, 37, 25, 10, 3, 0 }, confidential = { 13, 23, 34, 23, 7, 0 }, rolls = { 2, 4, 3, 5 },
        items = { green_mouse = 25, blue_audio_player = 24, gold_camera = 22 } },
    { id = "briefcase", name = "手提箱", pools = { "documents", "daily", "communications", "collectibles" },
        normal = { 19, 10, 35, 27, 8, 1 }, confidential = { 9, 5, 28, 36, 17, 5 }, rolls = { 1, 3, 2, 4 },
        items = { blue_memory_card = 30, purple_spy_pen = 25, gold_ssd = 22 } },
    { id = "storage_locker", name = "储物柜", pools = { "daily", "tools", "documents", "communications", "collectibles" },
        normal = { 23, 33, 27, 12, 4, 1 }, confidential = { 11, 21, 31, 24, 8, 5 }, rolls = { 2, 4, 3, 6 },
        items = { green_mouse = 24, blue_relay = 18, gold_phone = 24 } },
    { id = "advanced_storage", name = "高级储物箱", pools = { "tools", "medical", "daily", "electronics", "communications", "optics", "avionics", "documents", "collectibles" },
        normal = { 10, 17, 29, 28, 13, 3 }, confidential = { 4, 8, 24, 34, 20, 10 }, rolls = { 3, 6, 4, 8 },
        items = { purple_motherboard = 18, gold_headset = 14, red_supercomputer = 5 } },
    { id = "drawer_cabinet", name = "抽屉柜", pools = { "documents", "daily", "electronics", "collectibles" },
        normal = { 27, 18, 33, 18, 4, 0 }, confidential = { 14, 10, 33, 30, 13, 0 }, rolls = { 2, 3, 3, 5 },
        items = { blue_memory_card = 35, purple_spy_pen = 20, gold_phone = 20 } },
    { id = "mountain_bag", name = "登山包", pools = { "daily", "medical", "tools", "optics" },
        normal = { 26, 39, 24, 9, 2, 0 }, confidential = { 12, 26, 35, 21, 6, 0 }, rolls = { 2, 4, 3, 6 },
        items = { blue_audio_player = 30, blue_relay = 20, gold_binoculars = 25 } },
    { id = "courier_box", name = "快递箱", pools = { "daily", "tools", "documents" },
        normal = { 30, 35, 25, 8, 2, 0 }, confidential = { 18, 22, 34, 20, 6, 0 }, rolls = { 1, 4, 2, 5 },
        items = { green_mouse = 26, blue_relay = 16, purple_spy_pen = 12 } },
    { id = "aviation_storage", name = "航空储物箱", pools = { "tools", "electronics", "avionics" },
        normal = { 12, 19, 26, 26, 14, 3 }, confidential = { 5, 9, 23, 32, 21, 10 }, rolls = { 3, 5, 4, 7 },
        items = { red_flight_recorder = 12, red_sensor = 22, red_rocket_fuel = 16, gold_satellite = 15, purple_hifi_card = 22 } },
    { id = "trash_bin", name = "垃圾桶", pools = { "daily", "tools", "documents" },
        normal = { 48, 35, 13, 4, 0, 0 }, confidential = { 35, 29, 24, 12, 0, 0 }, rolls = { 1, 2, 2, 3 },
        items = { green_mouse = 40, green_circuit_board = 18, purple_spy_pen = 2 } },
    { id = "mixer_truck", name = "搅拌车", pools = { "tools", "industrial" },
        normal = { 29, 35, 25, 10, 1, 0 }, confidential = { 17, 23, 33, 23, 4, 0 }, rolls = { 2, 4, 3, 5 },
        items = { green_circuit_board = 32, purple_motherboard = 25, gold_processor = 14 } },
    { id = "field_supplies", name = "野外物资箱", pools = { "daily", "medical", "ammunition", "tools", "optics" },
        normal = { 17, 40, 29, 12, 2, 0 }, confidential = { 8, 25, 36, 25, 6, 0 }, rolls = { 3, 5, 4, 6 },
        items = { blue_audio_player = 26, blue_relay = 22, green_phone_battery = 22, gold_binoculars = 20 } },
}

---@type table<string, TradeItem>
local itemsById = {}
for _, item in ipairs(Catalog.Items) do itemsById[item.id] = item end
for _, item in ipairs(Catalog.SupplyItems) do
    assert(not itemsById[item.id], "[物资点配置] 重复物资 ID：" .. item.id)
    itemsById[item.id] = item
end

---@param weights table<string, number>
---@return table<string, number>
local function CopyWeights(weights)
    local copy = {}
    for key, value in pairs(weights) do copy[key] = value end
    return copy
end

---@param profile SupplyLootProfile
---@return SupplyLootProfile
local function CopyProfile(profile)
    return { rollsMin = profile.rollsMin, rollsMax = profile.rollsMax,
        weights = CopyWeights(profile.weights), itemWeights = CopyWeights(profile.itemWeights),
        columns = profile.columns, rows = profile.rows }
end

---@param point SupplyLootPoint
---@return SupplyLootPoint
local function CopyPoint(point)
    ---@type table<string, SupplyLootProfile>
    local profiles = {}
    for mode, profile in pairs(point.profiles) do profiles[mode] = CopyProfile(profile) end
    return { name = point.name, profiles = profiles }
end

---@param spec SupplyLootSpec
---@param mode string
---@return SupplyLootProfile
local function BuildProfile(spec, mode)
    local values = mode == "normal" and spec.normal or spec.confidential
    ---@type table<string, number>
    local weights = {}
    ---@type number
    local total = 0
    for index, grade in ipairs(QUALITY_KEYS) do
        local weight = values[index]
        assert(type(weight) == "number" and weight >= 0, "[物资点配置] 非法品质权重：" .. spec.id)
        weights[grade] = weight
        total = total + weight
    end
    assert(total == 100, "[物资点配置] 品质权重总和不是 100：" .. spec.id)
    ---@type table<string, number>
    local itemWeights = {}
    for _, poolId in ipairs(spec.pools) do
        local pool = POOLS[poolId]
        for id, weight in pairs(pool) do itemWeights[id] = (itemWeights[id] or 0) + weight end
    end
    for id, weight in pairs(spec.items) do itemWeights[id] = weight end
    local gradeTotals = {}
    -- 品质为零的候选不留在白名单；缺品质候选直接报配置错误，不静默降级/重抽。
    for id, weight in pairs(itemWeights) do
        local item = itemsById[id]
        assert(item and item.category == "material" and weight > 0, "[物资点配置] 非法候选：" .. id)
        if (weights[item.grade] or 0) <= 0 then itemWeights[id] = nil
        else gradeTotals[item.grade] = (gradeTotals[item.grade] or 0) + weight end
    end
    for grade, weight in pairs(weights) do
        assert(grade == "empty" or weight == 0 or (gradeTotals[grade] or 0) > 0,
            "[物资点配置] 非零品质没有候选：" .. spec.id .. "/" .. mode .. "/" .. grade)
    end
    local rollsMin = assert(mode == "normal" and spec.rolls[1] or spec.rolls[3], "[物资点配置] 缺少最小抽数")
    local rollsMax = assert(mode == "normal" and spec.rolls[2] or spec.rolls[4], "[物资点配置] 缺少最大抽数")
    assert(rollsMin >= 1 and rollsMin <= rollsMax, "[物资点配置] 非法抽数：" .. spec.id)
    return { rollsMin = rollsMin, rollsMax = rollsMax,
        weights = weights, itemWeights = itemWeights, columns = 8, rows = 8 }
end

---@type table<string, SupplyLootPoint>
local points = {}
assert(#SPECS == #Config.PointOrder, "[物资点配置] 点位数量不一致")
for index, spec in ipairs(SPECS) do
    assert(spec.id == Config.PointOrder[index], "[物资点配置] 顺序不一致：" .. spec.id)
    points[spec.id] = { name = spec.name, profiles = {
        normal = BuildProfile(spec, "normal"), confidential = BuildProfile(spec, "confidential"),
    } }
end

-- safe 是兼容例外：所有已知地图、全部三模式沿用保险箱品质概率/抽数。
-- 即使鹰嘴坝区直接请求 topSecret 也保留旧接口兼容；正常鹰嘴坝区部署入口仍只有普通/机密。
-- 白名单与 LootRoll.Roll 一致：金色用 DROP_WEIGHTS，红色用 SafeRedWeights（含收藏类大红）。
---@type table<string, number>
local safeItems = {}
for _, items in ipairs({ Catalog.Items, Catalog.SupplyItems }) do
    for _, item in ipairs(items) do
        local weight = item.grade == "gold" and item.dropWeight or Catalog.SafeRedWeights[item.id]
        if weight and weight > 0 then safeItems[item.id] = weight end
    end
end
---@type table<string, SupplyLootProfile>
local safeProfiles = {}
for mode, profile in pairs(Catalog.DropProfiles) do
    safeProfiles[mode] = { rollsMin = profile.rollsMin, rollsMax = profile.rollsMax,
        weights = { empty = profile.weights.empty, gold = profile.weights.gold, red = profile.weights.red },
        itemWeights = CopyWeights(safeItems), columns = 8, rows = 8 }
end
points.safe = { name = "保险箱", profiles = safeProfiles }

-- 苍穹发射场为独立配置副本：机密沿用各容器主题，电子/航空点增加航电候选权重；
-- 绝密将部分空签/绿色权重转入蓝紫及已有金红池，不让零概率品质凭空开放。
-- 保留鹰嘴坝区原概率、原抽数和保险箱旧池；这些仍是项目暂定概率，不是官方地图数据。
---@type table<string, SupplyLootPoint>
local spacePoints = {}
for _, spec in ipairs(SPECS) do
    local confidential = CopyProfile(points[spec.id].profiles.confidential)
    if spec.id == "server" or spec.id == "computer" or spec.id == "computer_case"
        or spec.id == "advanced_storage" or spec.id == "aviation_storage" then
        for id, weight in pairs(POOLS.avionics) do
            local item = itemsById[id]
            if (confidential.weights[item.grade] or 0) > 0 then
                confidential.itemWeights[id] = (confidential.itemWeights[id] or 0) + weight
            end
        end
    end
    local topSecret = CopyProfile(confidential)
    local emptyDelta = math.min(4, topSecret.weights.empty)
    local greenDelta = math.min(6, topSecret.weights.green)
    topSecret.weights.empty = topSecret.weights.empty - emptyDelta
    topSecret.weights.green = topSecret.weights.green - greenDelta
    topSecret.weights.blue = topSecret.weights.blue + emptyDelta
    if topSecret.weights.red > 0 then
        topSecret.weights.red = topSecret.weights.red + greenDelta
    elseif topSecret.weights.gold > 0 then
        topSecret.weights.gold = topSecret.weights.gold + greenDelta
    else
        topSecret.weights.purple = topSecret.weights.purple + greenDelta
    end
    topSecret.rollsMin, topSecret.rollsMax = topSecret.rollsMin + 1, topSecret.rollsMax + 1
    spacePoints[spec.id] = { name = spec.name, profiles = {
        confidential = confidential, topSecret = topSecret,
    } }
end

-- 碧流能源站独立主题副本：电子/检修容器强化工业控制与精密设备，白名单只使用已有实物。
-- 绝密仅转移空签/低品质权重，不开放原本为零的金红品质；鹰嘴坝区/航天与旧保险箱池不变。
---@type table<string, SupplyLootPoint>
local nuclearPoints = {}
for _, spec in ipairs(SPECS) do
    local confidential = CopyProfile(points[spec.id].profiles.confidential)
    if spec.id == "server" or spec.id == "computer" or spec.id == "computer_case"
        or spec.id == "advanced_storage" or spec.id == "aviation_storage"
        or spec.id == "tool_cabinet" or spec.id == "mixer_truck" then
        for id, weight in pairs(POOLS.industrial) do
            local item = itemsById[id]
            if (confidential.weights[item.grade] or 0) > 0 then
                confidential.itemWeights[id] = (confidential.itemWeights[id] or 0) + weight
            end
        end
    end
    if spec.id == "server" or spec.id == "computer" or spec.id == "advanced_storage" then
        for id, weight in pairs({ red_control_terminal = 14, red_sensor = 10, gold_processor = 18, gold_cpu = 12 }) do
            local item = itemsById[id]
            if (confidential.weights[item.grade] or 0) > 0 then
                confidential.itemWeights[id] = (confidential.itemWeights[id] or 0) + weight
            end
        end
    end
    local topSecret = CopyProfile(confidential)
    local emptyDelta = math.min(3, topSecret.weights.empty)
    local greenDelta = math.min(5, topSecret.weights.green)
    topSecret.weights.empty = topSecret.weights.empty - emptyDelta
    topSecret.weights.green = topSecret.weights.green - greenDelta
    topSecret.weights.blue = topSecret.weights.blue + emptyDelta
    if topSecret.weights.red > 0 then
        topSecret.weights.red = topSecret.weights.red + greenDelta
    elseif topSecret.weights.gold > 0 then
        topSecret.weights.gold = topSecret.weights.gold + greenDelta
    else
        topSecret.weights.purple = topSecret.weights.purple + greenDelta
    end
    topSecret.rollsMin, topSecret.rollsMax = topSecret.rollsMin + 1, topSecret.rollsMax + 1
    nuclearPoints[spec.id] = { name = spec.name, profiles = {
        confidential = confidential, topSecret = topSecret,
    } }
end

-- 公开 Points 是独立展示快照；GetPoint/GetProfile 使用内部定义并返回新的嵌套表。
-- 修改任意返回值或公开快照，不会污染其他点、后续调用、模板或 Catalog.DropProfiles。
---@type table<string, SupplyLootPoint>
Config.Points = {}
for id, point in pairs(points) do Config.Points[id] = CopyPoint(point) end

---@param map string?
---@return string?
function Config.ResolveMap(map)
    return map and MAP_IDS[map] or nil
end

---@param mode string?
---@return string?
function Config.ResolveMode(mode)
    return mode and MODE_IDS[mode] or nil
end

---@param pointId string?
---@return SupplyLootPoint?
function Config.GetPoint(pointId)
    local point = pointId and points[pointId]
    return point and CopyPoint(point) or nil
end

---@param map string?
---@param mode string?
---@param pointId string?
---@return SupplyLootProfile?
function Config.GetProfile(map, mode, pointId)
    local mapId, modeId = Config.ResolveMap(map), Config.ResolveMode(mode)
    if not mapId or not modeId then return nil end
    if pointId ~= "safe" then
        if mapId == "space" or mapId == "nuclear" then
            local source = mapId == "nuclear" and nuclearPoints or spacePoints
            local point = pointId and source[pointId]
            local profile = point and point.profiles[modeId]
            return profile and CopyProfile(profile) or nil
        end
        if mapId ~= "dam" or modeId == "topSecret" then return nil end
    end
    local point = pointId and points[pointId]
    local profile = point and point.profiles[modeId]
    return profile and CopyProfile(profile) or nil
end

return Config
