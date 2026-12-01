-- 独立 -validate-test 专项：生产爆率/占格/单局缓存；不能与 UI fixture 验证同一次 run。
-- 不运行构建、不写磁盘、不调用旧 CollectSafeReward，不用 UI 回归的保底候选。
local Catalog = require("LootCatalog")
local LootRoll = require("LootRoll")
local Inventory = require("TradeInventory")
local Session = require("ActionSession")
local UI = require("urhox-libs/UI")
local Deployment = require("DeploymentUI")
local Map = require("ActionMapUI")
local LootUI = require("LootUI")
local Lock = require("LockGame")
---@type {atFrame: fun(frame: integer, callback: function), finish: fun()}
local V = _G["V"]
local originalGenerate, originalRoll, originalRandom = LootRoll.Generate, LootRoll.Roll, LootRoll.NewRandom
local originalMathRandom, originalMathSeed = math.random, math.randomseed
local originalBegin, originalNew, originalUpdate = Session.Begin, Lock.New, LootUI.Update
---@type LockSession?
local captured = nil
---@type LootContainer?
local emptyUIChest = nil
---@type LootContainer?
local productionUIChest = nil
local emptyUICalls = 0
local uiBaseline = {}
local saved = Inventory:GetSnapshot()
local storage, storageBlocked, lastTrade = Inventory.storageEnabled, Inventory.storageBlocked, Inventory.lastTrade
local PROFILES = {
    { key = "normal", name = "普通", min = 2, max = 2, empty = 0, gold = 67, red = 3 },
    { key = "confidential", name = "机密", min = 3, max = 3, empty = 0, gold = 73, red = 12 },
    { key = "topSecret", name = "绝密", min = 4, max = 4, empty = 0, gold = 73, red = 22 },
}
-- 独立固定期望，不能仅拿目录校验自身。
local EXPECTED_FOOTPRINTS = {
    red_radar = { 3, 3 }, red_supercomputer = { 3, 3 }, red_disk_array = { 4, 3 },
    red_blade_server = { 3, 4 }, red_flight_recorder = { 3, 2 }, red_laptop = { 3, 2 },
    red_info_terminal = { 3, 2 }, red_radio = { 2, 2 }, red_video_camera = { 2, 2 },
    red_drone = { 2, 2 }, red_control_terminal = { 2, 1 }, red_gpu = { 2, 1 },
    red_ankle_monitor = { 1, 1 }, red_receiver = { 1, 1 }, red_sensor = { 1, 1 },
    gold_large_radio = { 3, 2 }, gold_headset = { 2, 2 }, gold_satellite = { 2, 2 },
    gold_slr = { 2, 2 }, gold_glasses = { 2, 1 }, gold_lens = { 1, 1 },
    gold_binoculars = { 2, 2 }, gold_ballistics = { 2, 1 }, gold_phone_satellite = { 1, 2 },
    gold_ssd = { 1, 1 }, gold_camera = { 1, 1 }, gold_processor = { 1, 1 },
    gold_cpu = { 1, 1 }, gold_phone = { 1, 1 }, gold_network = { 1, 1 },
    red_blood_diamond = { 2, 2 },
}

local function Equal(a, b)
    if type(a) ~= type(b) then return false end
    if type(a) ~= "table" then return a == b end
    for key, value in pairs(a) do if not Equal(value, b[key]) then return false end end
    for key in pairs(b) do if a[key] == nil then return false end end
    return true
end

local function Clone(source)
    local result = {}
    for key, value in pairs(source) do result[key] = value end
    return result
end

local function CheckUnchanged(before, reason)
    assert(Equal(before, Inventory:GetSnapshot()), reason .. "改变库存、携行、仓库或现金")
end

---@param mode string
---@param values number[]
---@return TradeItem?
local function ScriptedRoll(mode, values)
    local count = 0
    local item = LootRoll.Roll(mode, function()
        count = count + 1
        assert(count <= #values, "Roll消耗额外随机数/重抽候选")
        local value = values[count]
        assert(value >= 0 and value < 1, "测试rng超出[0,1)")
        return value
    end)
    assert(count == #values, "Roll没有按空槽1次/实物2次消耗随机数")
    return item
end

local function CheckCatalogAndBoundaries()
    assert(#Catalog.Items == 30, "随机池不是30项电子物资")
    local ids = {}
    for _, item in ipairs(Catalog.Items) do
        assert(not ids[item.id] and item.id ~= "documents" and item.id ~= "gold", "随机池重复或含旧保底物资")
        ids[item.id] = true
        assert(item.grade == "gold" or item.grade == "red", "随机池混入非红金物资")
        assert(type(item.dropWeight) == "number" and item.dropWeight == item.dropWeight
            and item.dropWeight > 0 and item.dropWeight < math.huge, "dropWeight不为有限正数：" .. item.id)
        assert(item.category == "material" and Inventory:GetItem(item.id) == item, "随机物资与真实库存目录脱节")
        local w, h = Inventory:GetMaterialFootprint(item.id)
        local expected = EXPECTED_FOOTPRINTS[item.id]
        assert(expected and w == expected[1] and h == expected[2]
            and w == item.gridWidth and h == item.gridHeight and w >= 1 and h >= 1
            and w <= 8 and h <= 8 and w == math.floor(w) and h == math.floor(h), "物资不符合已交叉核实的真实占格：" .. item.id)
        assert(item.footprintVerified == true and type(item.footprintSource) == "string"
            and item.footprintSource:match("^project://footprint/%d+$"), "真实占格缺少已核实标记/项目规格来源：" .. item.id)
    end
    -- 保险箱奖池：金色用 DROP_WEIGHTS，红色用 SafeRedWeights（含收藏类大红），两者合并成实际抽签总和。
    local totals = { gold = 0, red = 0 }
    for _, items in ipairs({ Catalog.Items, Catalog.SupplyItems }) do
        for _, item in ipairs(items) do
            local weight = item.grade == "gold" and item.dropWeight or Catalog.SafeRedWeights[item.id]
            if weight and weight > 0 then totals[item.grade] = totals[item.grade] + weight end
        end
    end
    assert(totals.gold > 0 and totals.red > 0)
    -- 收藏类大红必须全部进入保险箱奖池，且奖池不得混入金件或非大红。
    local redInPools = 0
    for _, item in ipairs(Catalog.SupplyItems) do
        if item.grade == "red" then
            redInPools = redInPools + 1
            assert(Catalog.SafeRedWeights[item.id] and Catalog.SafeRedWeights[item.id] > 0,
                "收藏类大红未进入保险箱奖池：" .. item.id)
        end
    end
    assert(redInPools == 19, "收藏类大红数量不是 19")
    for id, weight in pairs(Catalog.SafeRedWeights) do
        ---@type TradeItem?
        local entry = Inventory:GetItem(id)
        assert(entry and entry.grade == "red" and weight > 0, "保险箱奖池混入非大红或零权重：" .. id)
    end
    for id in pairs(EXPECTED_FOOTPRINTS) do assert(ids[id], "已核实目录缺少物资：" .. id) end
    assert(Inventory:GetItem("documents").price == 45000 and Inventory:GetItem("gold").price == 80000,
        "旧文件/金条展示价格兼容丢失")
    for _, expected in ipairs(PROFILES) do
        local profile = Catalog.DropProfiles[expected.key]
        assert(profile and profile.rollsMin == expected.min and profile.rollsMax == expected.max
            and profile.weights.empty == expected.empty and profile.weights.gold == expected.gold
            and profile.weights.red == expected.red, "模式爆率/抽取范围配置错误：" .. expected.key)
        assert(LootRoll.ResolveMode(expected.key) == expected.key and LootRoll.ResolveMode(expected.name) == expected.key,
            "中文/英文模式解析不一致")
        local total = expected.empty + expected.gold + expected.red
        local redEdge = expected.gold / total
        for _, mode in ipairs({ expected.key, expected.name }) do
            local goldStart = ScriptedRoll(mode, { 0, 0 })
            local goldEnd = ScriptedRoll(mode, { redEdge - 1e-9, 1 - 1e-9 })
            local redStart = ScriptedRoll(mode, { redEdge + 1e-9, 0 })
            local redEnd = ScriptedRoll(mode, { 1 - 1e-9, 1 - 1e-9 })
            assert(goldStart and goldEnd and goldStart.grade == "gold" and goldEnd.grade == "gold"
                and redStart and redEnd and redStart.grade == "red" and redEnd.grade == "red",
                "品质边界没有按原gold:red比值归一化，或仍生成空签：" .. mode)
            ---@type table<string, number>
            local cumulative = { gold = 0, red = 0 }
            -- 金色按 DROP_WEIGHTS、红色按保险箱奖池 SafeRedWeights（含收藏类大红）累加。
            for _, items in ipairs({ Catalog.Items, Catalog.SupplyItems }) do
                for _, item in ipairs(items) do
                    local entry = item --[[@as TradeItem]]
                    local weight = entry.grade == "gold" and entry.dropWeight or Catalog.SafeRedWeights[entry.id]
                    if weight and weight > 0 then
                        local gradeDraw = entry.grade == "gold" and redEdge / 2 or (redEdge + 1) / 2
                        local itemDraw = (cumulative[entry.grade] + weight / 2) / totals[entry.grade]
                        assert(ScriptedRoll(mode, { gradeDraw, itemDraw }) == entry,
                            "保险箱奖池存在无法按单件权重选中的物资：" .. entry.id .. "/" .. mode)
                        cumulative[entry.grade] = cumulative[entry.grade] + weight
                    end
                end
            end
        end
    end
    print("[爆率验证] 三模式配置、中英文边界、30项有限正权重可选及旧物资不入池通过")
end

---@param container LootContainer
---@param chest number
---@param round number
---@param maximum number 生产保险箱抽数上限，也等于必出件数
---@param allowEmpty boolean? 只供注入nil/超大候选的故障fixture；生产必须满件
local function CheckContainer(container, chest, round, maximum, allowEmpty)
    assert(container.columns == 8 and container.rows == 8
        and (allowEmpty and #container.entries <= maximum or #container.entries == maximum),
        "箱体尺寸错误，或生产初始保险箱件数不等于抽数上限")
    local occupied, tokens, area = {}, {}, 0
    for index, entry in ipairs(container.entries) do
        local item = Inventory:GetItem(entry.id)
        assert(item and entry.id ~= "documents" and entry.id ~= "gold", "生成含旧保底/未知物资")
        assert(entry.token == "round_" .. round .. "_chest_" .. chest .. "_entry_" .. index
            and not tokens[entry.token], "箱内token格式或唯一性错误")
        tokens[entry.token] = true
        assert(not entry.found and not entry.taken and entry.searchProgress == 0, "生成带旧搜索/收取状态")
        assert(entry.column == math.floor(entry.column) and entry.row == math.floor(entry.row)
            and entry.width == math.floor(entry.width) and entry.height == math.floor(entry.height)
            and entry.column >= 1 and entry.row >= 1 and entry.width >= 1 and entry.height >= 1
            and entry.column + entry.width - 1 <= 8 and entry.row + entry.height - 1 <= 8, "箱内完整矩形越界")
        assert((entry.width == item.gridWidth and entry.height == item.gridHeight)
            or (entry.width == item.gridHeight and entry.height == item.gridWidth), "生成矩形不是目录尺寸或旋转")
        local entryArea = 0
        for y = entry.row, entry.row + entry.height - 1 do
            for x = entry.column, entry.column + entry.width - 1 do
                local key = y .. ":" .. x
                assert(not occupied[key], "箱内矩形重叠")
                occupied[key] = true
                entryArea = entryArea + 1
            end
        end
        assert(entryArea == item.gridWidth * item.gridHeight, "旋转/铺格改变面积")
        area = area + entryArea
    end
    assert(area <= 64, "8×8箱体占用面积超64")
end

local function ContentSignature(container)
    local result = {}
    for _, entry in ipairs(container.entries) do
        result[#result + 1] = table.concat({ entry.id, entry.column, entry.row, entry.width, entry.height }, ":")
    end
    return table.concat(result, "|") -- 排除token，不能用箱号不同伪造随机内容差异。
end

local function CheckSeedAndGeometry()
    local before = Inventory:GetSnapshot()
    local fallbackCalls = 0
    math.random = function() fallbackCalls = fallbackCalls + 1; return 0 end
    for _, expected in ipairs(PROFILES) do
        local item = assert(LootRoll.Roll(expected.key), "Roll省略rng仍走空签")
        assert(item.grade == "gold", "默认rng下界没有选中金色物资")
    end
    math.random = originalMathRandom
    assert(fallbackCalls == #PROFILES * 2, "无空签时Roll应消耗品质和单件两次默认随机数")
    -- 在相同局种子下额外调用/替换全局random都不应参与箱内生成，也不许randomseed污染。
    math.random = function() error("Generate/显式rng的Roll使用了全局math.random") end
    math.randomseed = function() error("Generate重置了全局math.randomseed") end
    local calls = 0
    LootRoll.Roll = function(mode, rng) calls = calls + 1; return originalRoll(mode, rng) end
    for _, expected in ipairs(PROFILES) do
        local seedDiversity, chestDiversity = false, false
        local firstSignature = ""
        for seedIndex = 1, 24 do
            local seed, round = 1729 + seedIndex * 99991, 11
            calls = 0
            local first = LootRoll.Generate(1, round, expected.key, seed)
            local firstCalls = calls
            assert(firstCalls == expected.max and #first.entries == expected.max,
                "生产保险箱没有按难度抽满并生成等量物资")
            calls = 0
            local second = LootRoll.Generate(2, round, expected.key, seed)
            assert(calls >= expected.min and calls <= expected.max and #second.entries <= calls)
            CheckContainer(first, 1, round, expected.max); CheckContainer(second, 2, round, expected.max)
            local seen = {}
            for _, entry in ipairs(first.entries) do seen[entry.token] = true end
            for _, entry in ipairs(second.entries) do assert(not seen[entry.token], "同局跨箱token重复") end
            local signature = ContentSignature(first)
            if seedIndex == 1 then firstSignature = signature
            elseif signature ~= firstSignature then seedDiversity = true end
            if ContentSignature(second) ~= signature then chestDiversity = true end
            if seedIndex == 1 then
                -- 反向重开顺序：先箱2后箱1，同seed、中英文别名输出应一致且表不共享。
                local againSecond = LootRoll.Generate(2, round, expected.name, seed)
                local againFirst = LootRoll.Generate(1, round, expected.name, seed)
                assert(Equal(second, againSecond) and Equal(first, againFirst)
                    and first ~= againFirst and second ~= againSecond, "固定seed/模式别名/开箱顺序改变输出或共享可变表")
                if #againFirst.entries > 0 then
                    againFirst.entries[1].found = true
                    assert(not first.entries[1].found, "Generate不同调用共享entry状态")
                end
            end
        end
        assert(seedDiversity and chestDiversity, "不同seed或不同箱未产生随机内容差异：" .. expected.key)
    end
    LootRoll.Roll = originalRoll
    math.random, math.randomseed = originalMathRandom, originalMathSeed
    local a, b, c = originalRandom(998877), originalRandom(998877), originalRandom(998878)
    local different = false
    for _ = 1, 64 do
        local av, bv, cv = a(), b(), c()
        assert(av >= 0 and av < 1 and av == bv and cv >= 0 and cv < 1, "独立seedPRNG越界或不稳定")
        if av ~= cv then different = true end
    end
    assert(different, "独立PRNG忽略seed")
    CheckUnchanged(before, "随机生成")
    print("[爆率验证] 固定seed可复现、顺序/全局random隔离、不同seed/箱差异、按难度满件与矩形面积/token通过")
end

local function CheckInitialAndFaults()
    local before = Inventory:GetSnapshot()
    for _, expected in ipairs(PROFILES) do
        for _, edge in ipairs({ 0, 1 - 1e-9 }) do
            LootRoll.NewRandom = function() return function() return edge end end
            local count = 0
            LootRoll.Roll = function(mode, rng) count = count + 1; return originalRoll(mode, rng) end
            local container = assert(LootRoll.Generate(1, 19, expected.key, 1024))
            assert(count == expected.max and #container.entries == expected.max, "合法rng端点没有按难度生成等量初始物资")
            CheckContainer(container, 1, 19, expected.max)
        end
        -- 仅注入异常nil候选验证不重抽；这不是生产空签概率，也不是允许初始空箱。
        local count = 0
        LootRoll.Roll = function() count = count + 1; return nil end
        local fault = assert(LootRoll.Generate(2, 19, expected.key, 2048))
        assert(count == expected.max and #fault.entries == 0, "异常nil候选触发额外重抽")
        CheckContainer(fault, 2, 19, expected.max, true)
    end
    LootRoll.NewRandom = function() return function() return 0 end end
    local fullItem = Clone(Catalog.Items[1]) --[[@as TradeItem]]
    fullItem.gridWidth, fullItem.gridHeight = 8, 8
    local count = 0
    -- 8×8与9×9仅为尺寸故障fixture；正常目录最大矩形均可放入初始空箱。
    -- 普通模式抽 2 次：8×8 首件占满整箱，第二件放不下且不重抽，故只落 1 件。
    LootRoll.Roll = function() count = count + 1; return fullItem end
    local full = assert(LootRoll.Generate(1, 19, "normal", 1024))
    assert(count == 2 and #full.entries == 1 and full.entries[1].width == 8 and full.entries[1].height == 8,
        "单件大矩形被截断或额外抽取")
    count = 0
    fullItem.gridWidth, fullItem.gridHeight = 9, 9
    local oversized = assert(LootRoll.Generate(1, 19, "normal", 1024))
    assert(count == 2 and #oversized.entries == 0, "超大异常候选被重抽或裁成可用尺寸")
    CheckContainer(oversized, 1, 19, 2, true)
    LootRoll.Roll, LootRoll.NewRandom = originalRoll, originalRandom
    CheckUnchanged(before, "初始满件/异常候选生成")
    print("[爆率验证] 合法rng端点按难度满件，nil/超大故障fixture不重抽不裁切通过")
end

local function CheckFrequencies()
    local before = Inventory:GetSnapshot()
    local samples = 60000
    local totals = { gold = 0, red = 0 }
    for _, item in ipairs(Catalog.Items) do totals[item.grade] = totals[item.grade] + item.dropWeight end
    for modeIndex, expected in ipairs(PROFILES) do
        local rng = originalRandom(123456789 + modeIndex * 456789)
        local grades, items = { empty = 0, gold = 0, red = 0 }, {}
        for _ = 1, samples do
            local item = originalRoll(expected.key, rng)
            local grade = item and item.grade or "empty"
            grades[grade] = grades[grade] + 1
            if item then
                assert(item.id ~= "documents" and item.id ~= "gold", "统计抽签出现旧保底物资")
                items[item.id] = (items[item.id] or 0) + 1
            end
        end
        assert(grades.empty == 0, "保险箱生产Roll仍能抽到空签")
        for _, grade in ipairs({ "empty", "gold", "red" }) do
            local probability = expected[grade] / (expected.empty + expected.gold + expected.red)
            local tolerance = math.max(0.006, 6 * math.sqrt(probability * (1 - probability) / samples))
            assert(math.abs(grades[grade] / samples - probability) <= tolerance,
                "六万次Roll品质频率超容差：" .. expected.key .. "/" .. grade)
        end
        for _, item in ipairs(Catalog.Items) do
            local probability = expected[item.grade] / (expected.empty + expected.gold + expected.red)
                * item.dropWeight / totals[item.grade]
            local tolerance = 6 * math.sqrt(probability * (1 - probability) / samples) + 3 / samples
            assert(math.abs((items[item.id] or 0) / samples - probability) <= tolerance,
                "六万次Roll单件权重频率超容差：" .. expected.key .. "/" .. item.id)
        end
        print(string.format("[爆率验证] %s %d次：空 %.2f%% / 金 %.2f%% / 红 %.2f%%，品质及单件权重频率通过",
            expected.key, samples, grades.empty / samples * 100, grades.gold / samples * 100, grades.red / samples * 100))
    end
    CheckUnchanged(before, "18万次Roll")
end

local function CheckSessionCache()
    assert(not Session.IsActive(), "LootDropValidation须独立run，不能叠加正在运行的UI fixture")
    local before = Inventory:GetSnapshot()
    local calls, recorded = 0, {}
    LootRoll.Generate = function(chest, round, mode, seed)
        calls = calls + 1
        recorded[#recorded + 1] = { chest = chest, round = round, mode = mode, seed = seed }
        return originalGenerate(chest, round, mode, seed)
    end
    assert(Session.Begin("鹰嘴坝区", "普通", 24681357))
    assert(calls == 0 and not Session.GetLoot(0) and not Session.GetLoot(37)
        and not Session.GetLoot(-1) and not Session.GetLoot(1.5) and not Session.GetLoot(0 / 0), "新局/非法箱提前roll")
    for _, chest in ipairs({ 1, 2, 27 }) do
        assert(Session.HasLootRemaining(chest) and calls == 0, "未生成剩余查询没有返回true或提前生成物资")
    end
    local first, second = Session.GetLoot(1), Session.GetLoot(2)
    assert(first and second and #first.entries == 2 and #second.entries == 2 and calls == 2
        and recorded[1].seed == 24681357 and recorded[2].seed == 24681357
        and recorded[1].round == recorded[2].round,
        "同局两箱不是普通模式 2 件或没有共享局seed")
    local firstState, oldTokens = {}, {}
    for _, entry in ipairs(first.entries) do oldTokens[entry.token] = true end
    first.entries[1].found, first.entries[1].searchProgress = true, 0.5
    firstState = cjson.decode(cjson.encode(first))
    assert(Session.HasLootRemaining(1) and calls == 2 and Equal(firstState, first), "只读查询改变已生成缓存")
    for _, entry in ipairs(first.entries) do entry.taken = true end
    local exhaustedState = cjson.decode(cjson.encode(first))
    assert(not Session.HasLootRemaining(1) and calls == 2 and Equal(exhaustedState, first),
        "全部taken未返回false或剩余查询改动缓存")
    for _, entry in ipairs(first.entries) do entry.taken = false end
    assert(not Session.Begin("苍穹发射场", "绝密", 987654) and Session.GetLoot(1) == first and Session.GetLoot(2) == second
        and calls == 2 and Equal(firstState, first), "同局重开/返回重新roll或替换缓存表")
    if #first.entries > 0 then
        assert(first.entries[1].found and first.entries[1].searchProgress == 0.5, "同局缓存丢搜索状态")
    end
    CheckUnchanged(before, "开始/读取/重开两箱")
    local report = Session.Extract()
    assert(report and report.cash == 0 and report.opened == 0 and report.total == 0 and #report.items == 0,
        "未取物的箱生成暗发收益")
    assert(not Session.GetLoot(1), "结局后仍可取箱")
    assert(Session.Begin("鹰嘴坝区", "confidential", 13579246))
    local nextFirst = Session.GetLoot(1)
    assert(nextFirst and nextFirst ~= first and calls == 3 and recorded[3].seed == 13579246
        and recorded[3].round == recorded[1].round + 1, "新局没有重新roll/换seed/递增round")
    for _, entry in ipairs(nextFirst.entries) do
        assert(not oldTokens[entry.token] and not entry.found and not entry.taken and entry.searchProgress == 0,
            "新局复用token/搜索状态")
    end
    for token in pairs(oldTokens) do assert(not Session.TakeLoot(1, token, "backpack"), "下一局可以取旧token") end
    Session.Extract()
    -- 注入nil候选只检查异常空容器缓存；生产真实Roll没有空签概率。
    LootRoll.Roll = function() return nil end
    assert(Session.Begin("鹰嘴坝区", "topSecret", 112233))
    local emptyFirst, emptySecond = Session.GetLoot(1), Session.GetLoot(2)
    assert(emptyFirst and emptySecond and #emptyFirst.entries == 0 and #emptySecond.entries == 0
        and Session.GetLoot(1) == emptyFirst and calls == 5, "故障空容器未缓存或发生额外重抽")
    local emptyState = cjson.decode(cjson.encode(emptyFirst))
    assert(not Session.HasLootRemaining(1) and not Session.HasLootRemaining(2)
        and calls == 5 and Equal(emptyState, emptyFirst), "空缓存查询非只读或没有返回false")
    report = Session.Extract()
    assert(report and report.cash == 0 and report.total == 0 and report.opened == 0 and #report.items == 0,
        "全空局暗发现金/物资/收益")
    LootRoll.Roll = originalRoll
    local seedCalls = 0
    math.random = function(low, high)
        assert(low == 1 and high == 2147483646, "默认局seed不使用约定整数范围")
        seedCalls = seedCalls + 1
        return 7654321
    end
    assert(Session.Begin("鹰嘴坝区", "normal"))
    assert(not Session.Begin("鹰嘴坝区", "normal"))
    Session.GetLoot(2); Session.GetLoot(1); Session.GetLoot(2)
    assert(seedCalls == 1 and recorded[6].seed == 7654321 and recorded[7].seed == 7654321,
        "默认局seed在重开/每箱重新生成")
    Session.Extract()
    math.random = originalMathRandom
    LootRoll.Generate = originalGenerate
    CheckUnchanged(before, "所有缓存/新局/全空/默认seed流程")
    print("[爆率验证] 同局/空箱缓存、新局重roll/token/seed、默认seed仅一次、生成无库存/现金暗发通过")
end

local function Widget(id)
    local widget = UI.GetRoot():FindById(id)
    assert(widget, "爆率UI验收缺少控件：" .. id)
    return widget
end

local function Text(id)
    local label = Widget(id) --[[@as Label]]
    return label:GetText()
end

local function Click(id, touch)
    UI.Layout()
    local bounds = Widget(id):GetAbsoluteLayoutForHitTest()
    assert(bounds.w > 0 and bounds.h > 0, "爆率UI点击区域为空：" .. id)
    local scale = UI.GetScale()
    local x, y = (bounds.x + bounds.w / 2) * scale, (bounds.y + bounds.h / 2) * scale
    if touch then UI.HandleTouchBegin(6, x, y, 1); UI.HandleTouchEnd(6, x, y)
    else UI.HandleMouseDown(x, y, MOUSEB_LEFT); UI.HandleMouseUp(x, y, MOUSEB_LEFT) end
end

local function SolveForUI()
    local session = assert(captured) --[[@as LockSession]]
    assert(session.stage == "cracking" and Lock.RequiredHits == 4 and #session.columns == Lock.RequiredHits,
        "真实开箱未创建四列破解会话")
    for _, column in ipairs(session.columns) do
        session.cooldown = 0
        column.phase = column.target - 1
        SelectPassword()
    end
    session:Update(0.9); UpdateDecoder()
    assert(captured.stage == "success" and LootUI.IsVisible() and not Widget("decoderOverlay"):IsVisible(),
        "真实破解成功未进入独立搜刮页面")
end

local function RestoreTestState()
    LootRoll.Generate, LootRoll.Roll, LootRoll.NewRandom = originalGenerate, originalRoll, originalRandom
    math.random, math.randomseed = originalMathRandom, originalMathSeed
    Session.Begin, Lock.New, LootUI.Update = originalBegin, originalNew, originalUpdate
    assert(Inventory:Restore(saved))
    Inventory.storageEnabled, Inventory.storageBlocked, Inventory.lastTrade = storage, storageBlocked, lastTrade
    Deployment.UseInventoryBalance()
end

local function Checked(callback)
    local ok, message = pcall(callback)
    if not ok then
        if Session.IsActive() then Session.Extract() end
        RestoreTestState()
        error(message)
    end
end

V.atFrame(10, function()
    Checked(function()
        Inventory.storageEnabled = false
        local fixture = Inventory.New(543210):GetSnapshot()
        fixture.counts.pack_gt5, fixture.counts.rig_gir = 1, 1
        fixture.equipped.backpack, fixture.equipped.rig = "pack_gt5", "rig_gir"
        assert(Inventory:Restore(fixture))
        CheckCatalogAndBoundaries()
        CheckSeedAndGeometry()
        CheckInitialAndFaults()
        CheckFrequencies()
        CheckSessionCache()
        uiBaseline = Inventory:GetSnapshot()
        -- 故障空容器只覆盖搜空UI和缓存；明确注入nil候选，不代表生产有空签概率。
        LootRoll.Roll = function() return nil end
        LootRoll.Generate = function(chest, round, mode, seed)
            emptyUICalls = emptyUICalls + 1
            return originalGenerate(chest, round, mode, seed)
        end
        Session.Begin = function(map, mode, seed) return originalBegin(map, "普通", 123456) end
        Lock.New = function() captured = originalNew(); return captured end
        LootUI.Update = function() originalUpdate(0) end
        Deployment.UseInventoryBalance()
        Click("deployButton", true)
        assert(Session.IsActive() and Map.IsVisible())
        Click("highValuePoint1"); OpenSafe(); SolveForUI()
        emptyUIChest = Session.GetLoot(1)
        assert(emptyUIChest and #emptyUIChest.entries == 0 and emptyUICalls == 1,
            "真实开空箱被保底或没有单局缓存")
        originalUpdate(100)
        local toggle = Widget("lootSearchToggle") --[[@as Button]]
        assert(LootUI.IsEmpty() and Text("lootSearchState") == "物资点已搜空" and toggle:IsDisabled()
            and #Widget("lootChestGrid"):GetChildren() == 64, "空箱搜索状态/禁用按钮/64个网格错误")
        for row = 1, 8 do
            for column = 1, 8 do assert(Widget("lootChestCell_" .. row .. "_" .. column)) end
        end
        Click("lootSearchToggle", true)
        LootUI.HandleKey(KEY_F); LootUI.HandleKey(KEY_RETURN)
        assert(not LootUI.Take("round_0_chest_1_entry_1", "backpack") and #emptyUIChest.entries == 0,
            "空箱无需收取但仍可领取/生成物资")
        CheckUnchanged(uiBaseline, "真实空箱显示/搜索/输入")
        Click("lootClose", true)
        print("[爆率验证] 真实破解后的空箱64格、搜空状态、暂停禁用与无需收取通过")
    end)
end)

V.atFrame(35, function()
    Checked(function()
        OpenSafe()
        assert(LootUI.IsVisible() and Session.GetLoot(1) == emptyUIChest and emptyUICalls == 1,
            "真实空箱关闭重开重新roll或更换对象")
        assert(Text("lootSearchState") == "物资点已搜空")
        ReturnToActionMap(); Click("fixedExitPoint1", true)
        local emptyReport = Session.GetReport()
        assert(emptyReport and emptyReport.opened == 0 and emptyReport.cash == 0 and emptyReport.total == 0
            and #emptyReport.items == 0, "真实空箱撤离暗发收益")
        CheckUnchanged(uiBaseline, "真实空箱重开/撤离")
        Click("extractionBack", true)
        -- 新局恢复生产Generate/Roll，仅固定局seed供截图复现，不固定任何掉落物。
        LootRoll.Generate, LootRoll.Roll = originalGenerate, originalRoll
        Click("deployButton"); Click("highValuePoint1", true); OpenSafe(); SolveForUI()
        productionUIChest = Session.GetLoot(1)
        assert(productionUIChest and #productionUIChest.entries == 2,
            "固定seed没有生成普通模式 2 件生产保险箱物资")
        local round = tonumber(productionUIChest.entries[1].token:match("^round_(%d+)_"))
        assert(round)
        local reportMode = "普通"
        assert(Equal(productionUIChest, originalGenerate(1, round, reportMode, 123456)),
            "真实UI新局随机箱未使用固定seed/普通模式")
        for _ = 1, #productionUIChest.entries do originalUpdate(100) end
        for _, entry in ipairs(productionUIChest.entries) do
            assert(entry.found and not entry.taken and Widget("lootEntry_" .. entry.token),
                "生产随机UI搜索未逐件发现或未经收取已taken")
        end
        CheckUnchanged(uiBaseline, "真实生产随机开箱/逐件搜索")
        print("[爆率验证] 生产随机箱截图准备完成：局seed123456，全搜索未取，35-179帧保留页面")
    end)
end)

V.atFrame(150, function()
    Checked(function()
        assert(productionUIChest and LootUI.IsVisible() and Session.GetLoot(1) == productionUIChest)
        UI.Layout()
        local w, h = UI.GetViewportSize()
        local tolerance = 2 / UI.GetScale()
        for _, id in ipairs({ "lootHeader", "lootClose", "lootBody", "lootPlayerSide", "lootChestSide", "lootSearchToggle" }) do
            local bounds = Widget(id):GetAbsoluteLayout()
            assert(bounds.w > 0 and bounds.h > 0 and bounds.x >= -tolerance and bounds.y >= -tolerance
                and bounds.x + bounds.w <= w + tolerance and bounds.y + bounds.h <= h + tolerance,
                "生产随机UI布局空白/超视口：" .. id)
        end
        local carry = Widget("lootCarryScroll") --[[@as ScrollView]]
        local chest = Widget("lootChestScroll") --[[@as ScrollView]]
        carry:ScrollToTop(); chest:ScrollToTop(); UI.Layout()
        CheckUnchanged(uiBaseline, "生产随机截图页面")
        print("[爆率验证] frame150截图就绪：生产随机红金物资与真实占格，无docs/gold保底；180帧恢复")
    end)
end)

V.atFrame(180, function()
    Checked(function()
        CheckUnchanged(uiBaseline, "截图等待")
        RestoreTestState()
        print("[爆率验证] 独立概率、真实占格、单局缓存及真实空箱/生产随机UI全部断言通过；已恢复hooks和原账户")
        V.finish()
    end)
end)
