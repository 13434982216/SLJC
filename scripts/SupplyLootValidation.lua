-- 独立 -validate-test 验证：只加载本文件，不叠加旧 LootDropValidation 或 UI 保底 fixtures。
-- 运行入口仍是 main.lua；末次 atFrame 为 90，建议 -validate-frames=100。
-- 44 套分布采用分层中点枚举与边界抽签，不跑数十万次统计，不向磁盘写库存。
-- 拿放部分明确使用小件 fixtures；概率/生产生成部分始终调用真实 RollProfile。
local Config = require("SupplyLootConfig")
local Roll = require("LootRoll")
local Session = require("ActionSession")
local Catalog = require("LootCatalog")
local Inventory = require("TradeInventory")
---@type {atFrame: fun(frame: integer, callback: function), finish: fun()}
local V = _G["V"]
assert(V and V.atFrame and V.finish, "[物资验证] 必须通过 -validate-test 加载")

local originalGenerate, originalProfile, originalRandom = Roll.Generate, Roll.RollProfile, Roll.NewRandom
local originalMathRandom = math.random
local GRADES = { "empty", "green", "blue", "purple", "gold", "red" }
local EPSILON = 1e-8
local SEED = 24681357
---@class SupplyValidationSpec
---@field id string
---@field normal number[]
---@field confidential number[]
---@field rolls integer[]
-- 独立固定期望，顺序为空/绿/蓝/紫/金/红；不能拿生成配置字段自证配置正确。
---@type SupplyValidationSpec[]
local EXPECTED = {
    { id = "server", normal = {18,12,27,28,13,2}, confidential = {8,6,20,34,24,8}, rolls = {2,4,3,5} },
    { id = "computer", normal = {22,15,30,22,10,1}, confidential = {10,8,26,28,23,5}, rolls = {1,3,2,4} },
    { id = "computer_case", normal = {20,25,30,18,6,1}, confidential = {10,14,31,28,12,5}, rolls = {2,3,3,4} },
    { id = "weapon_case", normal = {20,36,32,10,2,0}, confidential = {12,20,38,24,6,0}, rolls = {2,4,3,5} },
    { id = "large_weapon_case", normal = {15,25,34,18,7,1}, confidential = {7,12,30,30,16,5}, rolls = {3,5,4,7} },
    { id = "ammo_case", normal = {24,42,28,6,0,0}, confidential = {13,26,40,21,0,0}, rolls = {3,5,4,6} },
    { id = "tool_cabinet", normal = {18,32,32,14,4,0}, confidential = {8,19,35,28,10,0}, rolls = {3,5,4,6} },
    { id = "toolbox", normal = {28,40,24,8,0,0}, confidential = {15,28,35,22,0,0}, rolls = {1,3,2,4} },
    { id = "clothing", normal = {32,46,18,4,0,0}, confidential = {20,34,31,15,0,0}, rolls = {1,2,2,3} },
    { id = "medical_bag", normal = {21,45,27,7,0,0}, confidential = {10,31,37,22,0,0}, rolls = {1,3,2,4} },
    { id = "medical_pile", normal = {14,36,34,16,0,0}, confidential = {6,20,40,34,0,0}, rolls = {3,5,4,7} },
    { id = "travel_bag", normal = {25,37,25,10,3,0}, confidential = {13,23,34,23,7,0}, rolls = {2,4,3,5} },
    { id = "briefcase", normal = {19,10,35,27,8,1}, confidential = {9,5,28,36,17,5}, rolls = {1,3,2,4} },
    { id = "storage_locker", normal = {23,33,27,12,4,1}, confidential = {11,21,31,24,8,5}, rolls = {2,4,3,6} },
    { id = "advanced_storage", normal = {10,17,29,28,13,3}, confidential = {4,8,24,34,20,10}, rolls = {3,6,4,8} },
    { id = "drawer_cabinet", normal = {27,18,33,18,4,0}, confidential = {14,10,33,30,13,0}, rolls = {2,3,3,5} },
    { id = "mountain_bag", normal = {26,39,24,9,2,0}, confidential = {12,26,35,21,6,0}, rolls = {2,4,3,6} },
    { id = "courier_box", normal = {30,35,25,8,2,0}, confidential = {18,22,34,20,6,0}, rolls = {1,4,2,5} },
    { id = "aviation_storage", normal = {12,19,26,26,14,3}, confidential = {5,9,23,32,21,10}, rolls = {3,5,4,7} },
    { id = "trash_bin", normal = {48,35,13,4,0,0}, confidential = {35,29,24,12,0,0}, rolls = {1,2,2,3} },
    { id = "mixer_truck", normal = {29,35,25,10,1,0}, confidential = {17,23,33,23,4,0}, rolls = {2,4,3,5} },
    { id = "field_supplies", normal = {17,40,29,12,2,0}, confidential = {8,25,36,25,6,0}, rolls = {3,5,4,6} },
}
---@type TradeItem[]
local allItems = {}
---@type table<string, TradeItem>
local itemsById = {}
for _, list in ipairs({ Catalog.Items, Catalog.SupplyItems }) do
    for _, item in ipairs(list) do
        assert(not itemsById[item.id], "[物资验证] 目录出现重复 ID：" .. item.id)
        allItems[#allItems + 1], itemsById[item.id] = item, item
    end
end
---@class SupplyValidationState
---@field saved table?
---@field settings table?
---@field baseline table?
---@field definitions table?
---@field containers table<number, LootContainer>
---@field copies table<number, LootContainer>
---@field oldTokens table<string, number>
---@field infos ActionContainerInfo[]
---@field safeIds number[]
---@field calls table<number, number>
---@field completed number
---@field draws number
---@field ownsSession boolean
---@field failed boolean
---@field round number
local state = {
    containers = {}, copies = {}, oldTokens = {}, infos = {}, safeIds = {}, calls = {},
    completed = 0, draws = 0, ownsSession = false, failed = false, round = 0,
} --[[@as SupplyValidationState]]

local function Copy(value)
    if type(value) ~= "table" then return value end
    local result = {}
    for key, child in pairs(value) do result[key] = Copy(child) end
    return result
end

local function Equal(a, b)
    if type(a) ~= type(b) then return false end
    if type(a) ~= "table" then return a == b end
    for key, value in pairs(a) do if not Equal(value, b[key]) then return false end end
    for key in pairs(b) do if a[key] == nil then return false end end
    return true
end

local function ResetHooks()
    Roll.Generate, Roll.RollProfile, Roll.NewRandom = originalGenerate, originalProfile, originalRandom
    math.random = originalMathRandom
end

local function Cleanup()
    ResetHooks()
    -- 不接管加载前已经存在的行动；只结束本验证自己创建的测试 Session。
    if state.ownsSession and Session.IsActive() then Session.Extract() end
    state.ownsSession = false
    if state.saved then
        Inventory.storageEnabled = false
        local restored = Inventory:Restore(state.saved)
        local settings = assert(state.settings)
        Inventory.storageEnabled, Inventory.storageBlocked = settings.storageEnabled, settings.storageBlocked
        Inventory.lastTrade, Inventory.revision = settings.lastTrade, settings.revision
        Inventory.activeSlot, Inventory.generation = settings.activeSlot, settings.generation
        assert(restored, "[物资验证] 无法恢复原库存快照")
        assert(Equal(state.saved, Inventory:GetSnapshot()), "[物资验证] 恢复后的原库存快照不一致")
    end
end

local function Checked(callback)
    if state.failed then return end -- 首次失败后后续定时回调不得再碰已恢复的账户。
    local ok, message = pcall(callback)
    if not ok then
        state.failed = true
        local restored, restoreMessage = pcall(Cleanup)
        print("[物资验证] 断言失败，已尝试结束测试行动并恢复账户：" .. tostring(message))
        if not restored then error(tostring(message) .. "；清理失败：" .. tostring(restoreMessage)) end
        error(message)
    end
end

---@param profile SupplyLootProfile
---@param values number[]
---@return TradeItem?
local function Draw(profile, values)
    local calls = 0
    local item = originalProfile(profile, function()
        calls = calls + 1
        assert(calls <= #values, "[物资验证] 抽签额外消耗随机数或发生重抽")
        local value = values[calls]
        assert(type(value) == "number" and value == value and value >= 0 and value < 1,
            "[物资验证] 测试 rng 必须严格属于 [0,1)")
        return value
    end)
    state.draws = state.draws + 1
    assert(calls == #values, "[物资验证] 空签一次、实物两次的随机数消耗不一致")
    if item then
        assert(itemsById[item.id] == item and (profile.itemWeights[item.id] or 0) > 0,
            "[物资验证] 抽到白名单以外、复制品或未知物品")
    end
    return item
end

---@param profile SupplyLootProfile
---@param values number[]
---@param minimum integer
---@param maximum integer
---@param reason string
local function CheckDistribution(profile, values, minimum, maximum, reason)
    assert(profile.rollsMin == minimum and profile.rollsMax == maximum
        and profile.columns == 8 and profile.rows == 8, reason .. "抽数或尺寸错误")
    ---@type number
    local cumulative = 0
    local gradeCounts = {}
    local emptyWeight = assert(values[1], reason .. "缺少空签概率")
    for index, grade in ipairs(GRADES) do
        assert((profile.weights[grade] or 0) == values[index], reason .. "配置品质权重错误：" .. grade)
        gradeCounts[grade] = 0
    end
    -- 普通供给点仍为100整数百分比；保险箱删除empty后按原gold:red总权重归一化。
    local totalWeight = 0
    for _, weight in ipairs(values) do totalWeight = totalWeight + weight end
    assert(totalWeight > 0, reason .. "总权重必须为正")
    for index = 1, totalWeight do
        local q = (index - 0.5) / totalWeight
        local item = Draw(profile, q < emptyWeight / totalWeight and { q } or { q, 0.5 })
        local grade = item and item.grade or "empty"
        gradeCounts[grade] = (gradeCounts[grade] or 0) + 1
    end
    for index, grade in ipairs(GRADES) do
        local weight = assert(values[index], reason .. "缺少品质概率：" .. grade)
        assert(gradeCounts[grade] == weight, reason .. "真实 RollProfile 的品质概率与生成配置不一致：" .. grade)
        if weight > 0 then
            local lower, upper = cumulative / totalWeight, (cumulative + weight) / totalWeight
            if grade == "empty" then
                assert(not Draw(profile, { 0 }) and not Draw(profile, { upper - EPSILON }), reason .. "空签被保底补物")
            else
                local first = Draw(profile, { lower + EPSILON, 0 })
                local last = Draw(profile, { upper - EPSILON, 1 - EPSILON })
                assert(first and last and first.grade == grade and last.grade == grade, reason .. "品质边界错位：" .. grade)
                local candidates = {}
                ---@type number
                local total = 0
                for _, item in ipairs(allItems) do
                    local iw = profile.itemWeights[item.id] or 0
                    if item.grade == grade and iw > 0 then
                        assert(iw == math.floor(iw) and iw < 1000, reason .. "单件权重不适合有限枚举")
                        candidates[#candidates + 1] = { item = item, weight = iw }
                        total = total + iw
                    end
                end
                assert(total > 0 and total <= 1000, reason .. "白名单缺品质或计算量超限")
                local q, counts, before = (lower + upper) / 2, {}, 0
                -- 同品质以一个权重单位为一格枚举所有中点：精确核对实际单件概率，所有白名单件都可选。
                for drawIndex = 1, total do
                    local item = Draw(profile, { q, (drawIndex - 0.5) / total })
                    assert(item and item.grade == grade, reason .. "单件枚举变成空签或其他品质")
                    counts[item.id] = (counts[item.id] or 0) + 1
                end
                for _, candidate in ipairs(candidates) do
                    local id, iw = candidate.item.id, candidate.weight
                    assert(counts[id] == iw, reason .. "真实单件概率与 itemWeights 不一致：" .. id)
                    assert(Draw(profile, { q, (before + iw / 2) / total }) == candidate.item,
                        reason .. "白名单候选无法选中：" .. id)
                    assert(Draw(profile, { q, before / total + EPSILON }) == candidate.item
                        and Draw(profile, { q, (before + iw) / total - EPSILON }) == candidate.item,
                        reason .. "单件权重区间边界错误：" .. id)
                    before = before + iw
                end
            end
        end
        cumulative = cumulative + weight
    end
    assert(cumulative == totalWeight, reason .. "累积品质权重与总权重不一致")
    for id, weight in pairs(profile.itemWeights) do
        local item = itemsById[id]
        assert(item and item.category == "material" and Inventory:GetItem(id) == item
            and type(weight) == "number" and weight > 0 and weight < math.huge
            and (profile.weights[item.grade] or 0) > 0, reason .. "白名单含非法候选或零概率品质：" .. id)
    end
end

---@param container LootContainer
---@param chest number
---@param round number
---@param profile SupplyLootProfile
local function CheckContainer(container, chest, round, profile)
    assert(container.columns == 8 and container.rows == 8 and #container.entries <= profile.rollsMax,
        "[物资验证] 生产容器尺寸或数量超限")
    local occupied, tokens = {}, {}
    for index, entry in ipairs(container.entries) do
        local item = assert(itemsById[entry.id], "[物资验证] 生产生成未知 ID")
        assert((profile.itemWeights[entry.id] or 0) > 0, "[物资验证] 生产 Generate 绕过严格白名单")
        assert(entry.token == "round_" .. round .. "_chest_" .. chest .. "_entry_" .. index
            and not tokens[entry.token], "[物资验证] 生产 token 归属或唯一性错误")
        tokens[entry.token] = true
        assert(not entry.found and not entry.taken and entry.searchProgress == 0, "[物资验证] 新容器继承旧搜索状态")
        assert(entry.column >= 1 and entry.row >= 1 and entry.column == math.floor(entry.column)
            and entry.row == math.floor(entry.row) and entry.column + entry.width - 1 <= container.columns
            and entry.row + entry.height - 1 <= container.rows, "[物资验证] 生产矩形越界")
        assert((entry.width == item.gridWidth and entry.height == item.gridHeight)
            or (entry.width == item.gridHeight and entry.height == item.gridWidth), "[物资验证] 生产矩形被裁切")
        for y = entry.row, entry.row + entry.height - 1 do
            for x = entry.column, entry.column + entry.width - 1 do
                local key = y .. ":" .. x
                assert(not occupied[key], "[物资验证] 生产矩形重叠")
                occupied[key] = true
            end
        end
    end
end

---@param spec SupplyValidationSpec
local function CheckPoint(spec)
    local before = Inventory:GetSnapshot()
    local normal = assert(Config.GetProfile("dam", "normal", spec.id))
    local confidential = assert(Config.GetProfile("鹰嘴坝区", "机密", spec.id))
    assert(not Equal(normal.weights, confidential.weights) and normal ~= confidential
        and normal.weights ~= confidential.weights and normal.itemWeights ~= confidential.itemWeights,
        "[物资验证] 普通/机密只是改文案或共享可变配置：" .. spec.id)
    for index, mode in ipairs({ "normal", "confidential" }) do
        local profile = mode == "normal" and normal or confidential
        local expected = mode == "normal" and spec.normal or spec.confidential
        local minimum = assert(mode == "normal" and spec.rolls[1] or spec.rolls[3])
        local maximum = assert(mode == "normal" and spec.rolls[2] or spec.rolls[4])
        CheckDistribution(profile, expected, minimum, maximum, "[物资验证] " .. spec.id .. "/" .. mode .. "：")
        assert(Equal(profile, Config.GetProfile("鹰嘴坝区", index == 1 and "普通" or "机密", spec.id)), "[物资验证] 中文配置别名不一致")
        local chest = assert(Session.GetSupplyContainer(spec.id))
        local rolls = 0
        Roll.RollProfile = function(p, rng)
            rolls = rolls + 1
            assert(Equal(profile, p), "[物资验证] Generate 没有使用对应点位/模式的生成配置")
            return originalProfile(p, rng)
        end
        local container = assert(originalGenerate(chest, 19, mode, SEED, "dam", spec.id))
        assert(rolls >= profile.rollsMin and rolls <= profile.rollsMax and #container.entries <= rolls,
            "[物资验证] Generate 实际抽数超范围或额外补物")
        CheckContainer(container, chest, 19, profile)
        Roll.RollProfile = originalProfile
        local again = assert(originalGenerate(chest, 19, index == 1 and "普通" or "机密", SEED, "鹰嘴坝区", spec.id))
        assert(Equal(container, again) and container ~= again and container.entries ~= again.entries,
            "[物资验证] 固定种子/中文别名不可复现或新生成共享表")
        if #again.entries > 0 then
            again.entries[1].searchProgress = 0.5
            assert(assert(container.entries[1]).searchProgress == 0, "[物资验证] 独立 Generate 共享搜索条目")
        end
        state.completed = state.completed + 1
    end
    local snapshot = Copy(normal)
    normal.weights.empty, normal.itemWeights.green_circuit_board, normal.rows = 999, 999, 1
    local point = assert(Config.GetPoint(spec.id))
    point.profiles.normal.weights.empty, point.profiles.normal.itemWeights.green_circuit_board = 999, 999
    assert(Equal(snapshot, Config.GetProfile("dam", "normal", spec.id)), "[物资验证] 返回的嵌套配置能污染下一次读取")
    assert(Equal(before, Inventory:GetSnapshot()), "[物资验证] 概率/生成测试改变库存")
    print("[物资验证] " .. spec.id .. "：普通/机密实际品质与单件概率、白名单可选、生成抽数及配置隔离通过")
end

local function CheckContextsAndStrictPool()
    local invalid = {
        { "未知地图", "normal", "server" }, { "dam", "未知模式", "server" }, { "dam", "normal", "未知点" },
        { "nuclear", "normal", "server" }, { "space", "normal", "server" },
        { "dam", "topSecret", "server" }, { "未知地图", "normal", "safe" }, { "dam", "未知模式", "safe" },
    }
    for _, context in ipairs(invalid) do
        assert(not Config.GetProfile(context[1], context[2], context[3]), "[物资验证] 未知或未开放上下文静默回退")
        assert(not originalGenerate(5, 19, context[2], SEED, context[1], context[3]), "[物资验证] 显式物资上下文 Generate 静默回退")
    end
    assert(not Config.GetProfile(nil, "normal", "server") and not Config.GetProfile("dam", nil, "server")
        and not Config.GetProfile("dam", "normal", nil) and not Config.GetPoint("未知点")
        and not Config.ResolveMap("未知地图") and not Config.ResolveMode("未知模式"), "[物资验证] 缺失/未知上下文未拒绝")
    -- 白名单缺候选时允许空签，但绝不能借原目录 dropWeight 或另一点位补候选。
    local strict = assert(Config.GetProfile("dam", "normal", "server"))
    strict.weights = { empty = 0, green = 0, blue = 0, purple = 0, gold = 100, red = 0 }
    strict.itemWeights = { gold_phone = 7 }
    for _, value in ipairs({ 0, 0.5, 1 - EPSILON }) do
        assert(Draw(strict, { value, value }) == itemsById.gold_phone, "[物资验证] 单件严格白名单混入其他金物资")
    end
    strict.itemWeights = { red_receiver = 9, gold_phone = 0, gold = 100, unknown_material = 100 }
    assert(not Draw(strict, { 0.5 }), "[物资验证] 零权重/未知 ID/错品质触发默认池回退")
    strict.itemWeights = {}
    assert(not Draw(strict, { 1 - EPSILON }), "[物资验证] 空白名单触发默认目录回退")
    strict.weights = { empty = 100 }
    assert(not Draw(strict, { 0 }), "[物资验证] 空签触发保底")
    local defaultCalls = 0
    math.random = function() defaultCalls = defaultCalls + 1; return 0 end
    assert(not originalProfile(strict) and defaultCalls == 1, "[物资验证] 省略 rng 没有使用默认函数")
    math.random = originalMathRandom
    for _, seed in ipairs({ 1, SEED, -1234 }) do
        local a, b = originalRandom(seed), originalRandom(seed)
        for _ = 1, 32 do
            local av, bv = a(), b()
            assert(av == bv and av >= 0 and av < 1, "[物资验证] 独立 RNG 越界或种子不可复现")
        end
    end
    local safeExpected = {
        { mode = "normal", values = {0,0,0,0,67,3}, min = 2, max = 2 },
        { mode = "confidential", values = {0,0,0,0,73,12}, min = 3, max = 3 },
        { mode = "topSecret", values = {0,0,0,0,73,22}, min = 4, max = 4 },
    }
    for _, expected in ipairs(safeExpected) do
        local profile = assert(Config.GetProfile("dam", expected.mode, "safe"))
        CheckDistribution(profile, expected.values, expected.min, expected.max, "[物资验证] 兼容保险箱：")
        local count = 0
        for id, weight in pairs(profile.itemWeights) do
            local item = assert(itemsById[id])
            -- 保险箱白名单：金色用 dropWeight、红色用 SafeRedWeights（含收藏类大红）。
            local expectedWeight = item.grade == "gold" and item.dropWeight or Catalog.SafeRedWeights[item.id]
            assert((item.grade == "gold" or item.grade == "red") and weight == expectedWeight,
                "[物资验证] 兼容保险箱混入普通补给或修改单件权重")
            count = count + 1
        end
        local expectedCount = 0
        for _, items in ipairs({ Catalog.Items, Catalog.SupplyItems }) do
            for _, item in ipairs(items) do
                local w = item.grade == "gold" and item.dropWeight or Catalog.SafeRedWeights[item.id]
                if w and w > 0 then expectedCount = expectedCount + 1 end
            end
        end
        assert(count == expectedCount, "[物资验证] 兼容保险箱白名单件数不符")
        for _, map in ipairs({ "dam", "nuclear", "space", "valley", "alcatraz" }) do
            assert(Equal(profile, Config.GetProfile(map, expected.mode, "safe")), "[物资验证] 已知地图保险箱兼容丢失")
            local safe = assert(originalGenerate(1, 19, expected.mode, SEED, map, "safe"))
            assert(#safe.entries == expected.max, "[物资验证] 显式地图保险箱件数不等于该难度抽数")
            CheckContainer(safe, 1, 19, profile)
        end
    end
    assert(Equal(state.definitions, { points = Config.Points, profiles = Catalog.DropProfiles, items = allItems }),
        "[物资验证] 分布测试污染公开配置或旧目录")
    print("[物资验证] 未知/未开放上下文拒绝、严格白名单无回退、RNG 区间和三模式旧保险箱兼容通过")
end

local function Begin(map, mode)
    assert(not Session.IsActive(), "[物资验证] 上一测试行动尚未结束")
    assert(Session.Begin(map, mode, SEED), "[物资验证] 无法开始测试行动")
    state.ownsSession = true
end

local function InstallCounter()
    state.calls = {}
    Roll.Generate = function(chest, round, mode, seed, map, pointId)
        state.calls[chest] = (state.calls[chest] or 0) + 1
        assert(seed == SEED, "[物资验证] 点位没有共享固定局种子")
        local info = assert(Session.GetContainerInfo(chest))
        assert(info.id == chest, "[物资验证] 容器信息错误地复用其他点位 ID")
        if not info.locked then
            assert(map == "鹰嘴坝区" and pointId == info.pointId, "[物资验证] 普通点位未传地图及点位上下文")
        end
        return originalGenerate(chest, round, mode, seed, map, pointId)
    end
end

local function CacheFirstRound()
    assert(not Session.IsActive(), "[物资验证] 必须独立运行，不能叠加已有行动/UI 测试")
    state.baseline = Inventory:GetSnapshot()
    Begin("鹰嘴坝区", "普通")
    state.round = Session.GetContext().round
    InstallCounter()
    for _, id in ipairs({ 0, -1, 1.5, math.huge, 0 / 0, 37 }) do
        assert(not Session.GetLoot(id) and not Session.GetContainerInfo(id), "[物资验证] 非法容器编号被接收")
    end
    local modified = 0
    for _, info in ipairs(state.infos) do
        assert(Session.HasLootRemaining(info.id) and not state.calls[info.id], "[物资验证] 未生成剩余查询触发roll")
        local container = assert(Session.GetLoot(info.id), "[物资验证] 点位没有独立容器：" .. info.pointId)
        local profile = assert(Config.GetProfile("鹰嘴坝区", "普通", info.pointId))
        CheckContainer(container, info.id, state.round, profile)
        if info.locked then assert(#container.entries == 2, "[物资验证] 保险箱首次生成不是普通模式 2 件") end
        state.containers[info.id] = container
        for _, entry in ipairs(container.entries) do
            assert(not state.oldTokens[entry.token], "[物资验证] 同局跨点 token 重复")
            state.oldTokens[entry.token] = info.id
        end
        if #container.entries > 0 then
            container.entries[1].searchProgress = 0.375
            if #container.entries > 1 then container.entries[2].found = true; container.entries[2].searchProgress = 1 end
            modified = modified + 1
        end
        state.copies[info.id] = Copy(container)
        assert(Session.HasLootRemaining(info.id) == (#container.entries > 0)
            and state.calls[info.id] == 1 and Equal(state.copies[info.id], container),
            "[物资验证] 剩余查询与未taken实物不一致或修改缓存")
        for _, other in pairs(state.containers) do
            if other ~= container then
                assert(other.entries ~= container.entries, "[物资验证] 点位共享条目数组")
                for _, entry in ipairs(container.entries) do
                    for _, otherEntry in ipairs(other.entries) do
                        assert(entry ~= otherEntry, "[物资验证] 点位共享可变搜索条目")
                    end
                end
            end
        end
    end
    assert(modified >= 4, "[物资验证] 固定种子没有足够非空点位验证搜索保持")
    for _, safeId in ipairs(state.safeIds) do
        for _, otherId in ipairs(state.safeIds) do
            if safeId ~= otherId then
                assert(state.containers[safeId] ~= state.containers[otherId]
                    and state.containers[safeId].entries ~= state.containers[otherId].entries,
                    "[物资验证] 保险箱容器复用了其他容器账本")
            end
        end
    end
    assert(Equal(state.baseline, Inventory:GetSnapshot()), "[物资验证] 打开全部点位暗发物资或现金")
    print("[物资验证] 四保险箱、十个柜门和 22 物资点首次打开均独立、token 唯一，已留下部分搜索状态")
end

local function CheckCacheAcrossFrames()
    local context = Copy(Session.GetContext())
    assert(not Session.Begin("苍穹发射场", "绝密", 999), "[物资验证] 活跃局允许更换上下文/种子")
    assert(Equal(context, Session.GetContext()), "[物资验证] 重入改变本局上下文")
    Session.Update(3)
    for index = #state.infos, 1, -1 do
        local id = state.infos[index].id
        assert(Session.GetLoot(id) == state.containers[id] and state.calls[id] == 1
            and Equal(state.copies[id], state.containers[id]), "[物资验证] 跨帧/逆序重开重新生成或丢失搜索状态")
    end
    local firstId, secondId = assert(state.infos[1]).id, assert(state.infos[2]).id
    for token, source in pairs(state.oldTokens) do
        local other = source == firstId and secondId or firstId
        assert(not Session.GetEntry(other, token) and not Session.TakeLoot(other, token, "pockets"),
            "[物资验证] 本局 token 可跨点领取")
    end
    assert(Equal(state.baseline, Inventory:GetSnapshot()), "[物资验证] 重开/跨点 token 拒绝改变账户")
    local report = assert(Session.Extract())
    assert(report.cash == 0 and report.total == 0 and report.opened == 0 and #report.items == 0,
        "[物资验证] 仅搜索产生收益")
    print("[物资验证] 跨帧单局缓存、部分/完成搜索保持、顺序隔离和跨点 token 拒绝通过")
end

local function CheckNextRound()
    Begin("鹰嘴坝区", "普通")
    assert(Session.GetContext().round == state.round + 1, "[物资验证] 下一局没有递增 round")
    for index = #state.infos, 1, -1 do
        local info = state.infos[index]
        local container = assert(Session.GetLoot(info.id))
        assert(container ~= state.containers[info.id] and state.calls[info.id] == 2,
            "[物资验证] 下一局沿用旧容器或没有重新生成")
        CheckContainer(container, info.id, Session.GetContext().round, assert(Config.GetProfile("dam", "normal", info.pointId)))
        if info.locked then assert(#container.entries == 2, "[物资验证] 新局保险箱初始数量不是普通模式 2 件") end
        ---@type LootContainer?
        local expected = nil
        if info.locked then expected = originalGenerate(info.id, Session.GetContext().round, "普通", SEED)
        else expected = originalGenerate(info.id, Session.GetContext().round, "普通", SEED, "鹰嘴坝区", info.pointId) end
        assert(Equal(container, expected), "[物资验证] 逆序打开影响生产种子结果")
        for _, entry in ipairs(container.entries) do assert(not state.oldTokens[entry.token], "[物资验证] 下一局复用旧 token") end
    end
    local firstId, secondId = assert(state.infos[1]).id, assert(state.infos[2]).id
    for token, source in pairs(state.oldTokens) do
        assert(not Session.GetEntry(source, token) and not Session.TakeLoot(source, token, "pockets"),
            "[物资验证] 旧 token 可在下一局同点领取")
        local other = source == firstId and secondId or firstId
        assert(not Session.GetEntry(other, token) and not Session.TakeLoot(other, token, "pockets"),
            "[物资验证] 旧 token 可在下一局跨点领取")
    end
    assert(Equal(state.baseline, Inventory:GetSnapshot()), "[物资验证] 下一局或旧 token 拒绝改变账户")
    Session.Extract()
    Roll.Generate = originalGenerate
    -- 未知/未开放地图模式的普通物资点必须拒绝，不能通过 Session 回退到普通点位配置。
    -- 保险箱仍走无 pointId 的历史兼容接口，不把该接口的默认模式行为误当新点位规则。
    for _, context in ipairs({ {"未知地图","普通"}, {"鹰嘴坝区","未知模式"}, {"碧流能源站","普通"}, {"鹰嘴坝区","绝密"} }) do
        Begin(context[1], context[2])
        for _, spec in ipairs(EXPECTED) do
            assert(not Session.GetLoot(assert(Session.GetSupplyContainer(spec.id))), "[物资验证] Session 未拒绝非法普通点位上下文")
        end
        Session.Extract()
    end
    print("[物资验证] 下一局 27 容器重置、全体旧 token 失效及 Session 普通点位未知上下文拒绝通过")
end

local function CheckEmptyCache()
    Begin("鹰嘴坝区", "机密")
    local calls = 0
    -- 只替换独立 RNG：真实 RollProfile 仍走空签分支；同时验证最小抽数与全空无保底。
    Roll.NewRandom = function() return function() return 0 end end
    Roll.Generate = function(chest, round, mode, seed, map, pointId)
        calls = calls + 1
        return originalGenerate(chest, round, mode, seed, map, pointId)
    end
    for _, spec in ipairs(EXPECTED) do
        local id = assert(Session.GetSupplyContainer(spec.id))
        local container = assert(Session.GetLoot(id))
        assert(#container.entries == 0 and Session.GetLoot(id) == container and not Session.HasLootRemaining(id),
            "[物资验证] 全空供给点未缓存、被补物或剩余查询错误")
    end
    assert(calls == 22, "[物资验证] 重开空点位重新生成")
    local report = assert(Session.Extract())
    assert(report.total == 0 and report.cash == 0 and report.opened == 0, "[物资验证] 空点位暗发收益")
    ResetHooks()
    -- 最大抽数端点同样使用合法 rng；仅首个值选抽数，后续 0 走真实空签。
    for _, mode in ipairs({ "normal", "confidential" }) do
        local profile = assert(Config.GetProfile("dam", mode, "advanced_storage"))
        local count, draws = 0, 0
        Roll.NewRandom = function()
            return function() draws = draws + 1; return draws == 1 and 1 - EPSILON or 0 end
        end
        Roll.RollProfile = function(p, rng) count = count + 1; return originalProfile(p, rng) end
        local container = assert(originalGenerate(assert(Session.GetSupplyContainer("advanced_storage")), 19, mode, SEED, "dam", "advanced_storage"))
        assert(count == profile.rollsMax and draws == profile.rollsMax + 1 and #container.entries == 0,
            "[物资验证] 最大抽数端点错误或全空重抽")
    end
    ResetHooks()
    print("[物资验证] 22 全空容器独立缓存、真实空签无保底、最大抽数合法 RNG 端点通过")
end

---@param chest number
---@param round number
---@param id string
---@param count integer
---@return LootContainer
local function Fixture(chest, round, id, count)
    local entries = {}
    for index = 1, count do
        entries[index] = { token = "round_" .. round .. "_chest_" .. chest .. "_entry_" .. index,
            id = id, column = (index - 1) % 8 + 1, row = math.floor((index - 1) / 8) + 1,
            width = 1, height = 1, found = false, taken = false, searchProgress = 0 }
    end
    return { entries = entries, columns = 8, rows = 8 }
end

local function CheckAtomicTransfers()
    local initial = Inventory.New(432100):GetSnapshot()
    initial.counts.pack_gt5, initial.counts.rig_gir, initial.counts.green_circuit_board = 1, 1, 3
    initial.equipped.backpack, initial.equipped.rig = "pack_gt5", "rig_gir"
    initial.carry.pockets.green_circuit_board = 2 -- 两件旧携行 + 一件仓库，与新拾取实例区分。
    assert(Inventory:Restore(initial))
    Begin("鹰嘴坝区", "普通")
    local source = assert(Session.GetSupplyContainer("toolbox"))
    local other = assert(Session.GetSupplyContainer("medical_bag"))
    Roll.Generate = function(chest, round, mode, seed, map, pointId)
        if chest == source then return Fixture(chest, round, "green_circuit_board", 2) end
        if chest == other then return Fixture(chest, round, "green_phone_battery", 64) end
        local info = assert(Session.GetContainerInfo(chest))
        if info.locked then return Fixture(chest, round, "red_sensor", 2) end
        return originalGenerate(chest, round, mode, seed, map, pointId)
    end
    local box, fullBox = assert(Session.GetLoot(source)), assert(Session.GetLoot(other))
    local entry = assert(box.entries[1], "[物资验证] 小件 fixture 缺少首件")
    local function Reject(callback, reason)
        local before, revision, trade = Inventory:GetSnapshot(), Inventory:GetRevision(), Inventory.lastTrade
        local boxBefore, fullBefore = Copy(box), Copy(fullBox)
        assert(not callback(), "[物资验证] 应拒绝的拿放成功：" .. reason)
        assert(Equal(before, Inventory:GetSnapshot()) and revision == Inventory:GetRevision() and trade == Inventory.lastTrade
            and Equal(boxBefore, box) and Equal(fullBefore, fullBox), "[物资验证] 失败拿放非原子：" .. reason)
    end
    Reject(function() return Session.TakeLoot(source, entry.token, "pockets") end, "未搜索")
    entry.found, entry.searchProgress = true, 1
    Reject(function() return Session.TakeLoot(other, entry.token, "pockets") end, "跨点 token")
    Reject(function() return Session.TakeLoot(source, entry.token, "warehouse") end, "直接仓库")
    Reject(function() return Session.TakeLoot(source, entry.token, "未知容器") end, "未知目标")
    Reject(function() return Session.TakeLoot(source, entry.token, "pockets", { compartment = 3, column = 0, row = 1 }) end, "非法坐标")
    local base = Inventory:GetSnapshot()
    local full = Copy(base)
    full.counts.green_circuit_board, full.carry.pockets.green_circuit_board, full.carryLayout.pockets = 6, 5, {}
    assert(Inventory:Restore(full))
    Reject(function() return Session.TakeLoot(source, entry.token, "pockets") end, "满口袋不得自动转仓库")
    assert(Inventory:Restore(base))
    Inventory.storageEnabled, Inventory.storageBlocked = true, true -- Commit 在写盘前拒绝，绝不触碰 File。
    Reject(function() return Session.TakeLoot(source, entry.token, "pockets") end, "库存存储提交失败")
    Inventory.storageEnabled, Inventory.storageBlocked = false, false
    local before = Inventory:GetSnapshot()
    local position = { compartment = 3, column = 3, row = 1 }
    assert(Session.TakeLoot(source, entry.token, "pockets", position), "[物资验证] 确定小件 fixture 收取失败")
    local after = Inventory:GetSnapshot()
    assert(entry.taken and after.counts.green_circuit_board == before.counts.green_circuit_board + 1
        and after.carry.pockets.green_circuit_board == before.carry.pockets.green_circuit_board + 1
        and Inventory:GetWarehouseCount("green_circuit_board") == 1 and before.balance == after.balance
        and Equal(before.carryLayout.backpack, after.carryLayout.backpack)
        and #after.carryLayout.pockets == 3 and Equal(before.carryLayout.pockets[1], after.carryLayout.pockets[1])
        and Equal(before.carryLayout.pockets[2], after.carryLayout.pockets[2]), "[物资验证] 收取没有仅增加指定携行实例")
    Reject(function() return Session.TakeLoot(source, entry.token, "pockets") end, "重复收取")
    local revision = Inventory:GetRevision()
    Reject(function() return Session.PutLoot(source, entry.id, "warehouse") end, "仓库不能直接投放")
    Reject(function() return Session.PutLoot(0, entry.id, "pockets", 3) end, "非法点位")
    Reject(function() return Session.PutLoot(assert(Session.GetSupplyContainer("computer")), entry.id, "pockets", 3) end, "未打开点位")
    Reject(function() return Session.PutLoot(source, entry.id, "pockets", 3, nil, revision + 1) end, "过期 revision")
    Reject(function() return Session.PutLoot(source, entry.id, "pockets", 0) end, "非法源实例")
    Reject(function() return Session.PutLoot(source, "green_phone_battery", "pockets", 3) end, "源 ID 不匹配")
    Reject(function() return Session.PutLoot(source, entry.id, "pockets", 3, { compartment = 1, column = 9, row = 1 }) end, "箱内越界")
    -- 箱格 [取走][未发现]......：取走历史 token 不占格，未发现的物品仍然占格。
    Reject(function() return Session.PutLoot(source, entry.id, "pockets", 3, { compartment = 1, column = 2, row = 1 }) end, "与未发现实物重叠")
    Reject(function() return Session.PutLoot(other, entry.id, "pockets", 3) end, "64 格已满的独立点位")
    local canBefore = Inventory:GetSnapshot()
    assert(Session.CanPutLoot(source, entry.id, "pockets", 3, { compartment = 1, column = 1, row = 1 }, revision)
        and Equal(canBefore, Inventory:GetSnapshot()) and #box.entries == 2, "[物资验证] 预检提前扣库存或追加条目")
    Inventory.storageEnabled, Inventory.storageBlocked = true, true
    Reject(function() return Session.PutLoot(source, entry.id, "pockets", 3) end, "放回库存提交失败")
    Inventory.storageEnabled, Inventory.storageBlocked = false, false
    assert(Session.PutLoot(source, entry.id, "pockets", 3, { compartment = 1, column = 1, row = 1 }, revision), "[物资验证] 合法放回失败")
    local deposit = box.entries[3]
    local returned = Inventory:GetSnapshot()
    assert(#box.entries == 3 and entry.taken and deposit and deposit.token ~= entry.token
        and deposit.id == entry.id and deposit.found and not deposit.taken and deposit.searchProgress == 1
        and returned.counts.green_circuit_board == before.counts.green_circuit_board
        and returned.carry.pockets.green_circuit_board == before.carry.pockets.green_circuit_board
        and Equal(before.carryLayout, returned.carryLayout) and before.balance == returned.balance
        and Inventory:GetWarehouseCount("green_circuit_board") == 1, "[物资验证] 放回扣错实例、挤走原物或改变仓库/现金")
    Reject(function() return Session.PutLoot(source, entry.id, "pockets", 3) end, "重复源实例放回")
    Reject(function() return Session.TakeLoot(other, deposit.token, "pockets") end, "新投放 token 跨点")
    assert(Session.TakeLoot(source, deposit.token, "pockets", position))
    Reject(function() return Session.TakeLoot(source, deposit.token, "pockets") end, "新投放 token 重复拿取")
    assert(Session.PutLoot(source, entry.id, "pockets", 3))
    box.entries[2].found, box.entries[2].searchProgress = true, 1
    assert(Session.TakeLoot(source, box.entries[2].token), "[物资验证] 省略目标没有使用背包")
    assert(Inventory.carry.backpack.green_circuit_board == 1 and Inventory:GetWarehouseCount(entry.id) == 1)
    assert(Session.PutLoot(source, entry.id, "backpack", 1))
    -- 保险箱独立性不仅比较表地址：单独拿放第三箱，其余箱状态必须逐字段不变。
    local safeCopies = {}
    for _, id in ipairs(state.safeIds) do safeCopies[id] = Copy(assert(Session.GetLoot(id))) end
    local safeId = assert(state.safeIds[3], "[物资验证] 缺少第三个独立保险箱")
    local safe = assert(Session.GetLoot(safeId))
    local safeEntry = assert(safe.entries[1])
    safeEntry.found, safeEntry.searchProgress = true, 1
    assert(Session.TakeLoot(safeId, safeEntry.token, "pockets", position))
    assert(Session.PutLoot(safeId, "red_sensor", "pockets", 3))
    assert(Session.HasLootRemaining(safeId) and #safe.entries == 3, "[物资验证] 放回保险箱未恢复剩余状态")
    assert(Session.PutLoot(safeId, "green_circuit_board", "pockets", 1), "[物资验证] 初始件数规则限制玩家追加物资")
    local added = safe.entries[4]
    assert(#safe.entries == 4 and added.id == "green_circuit_board" and not added.taken and not safe.entries[3].taken,
        "[物资验证] 保险箱不能同时保留两件放回物资")
    assert(Session.TakeLoot(safeId, added.token, "pockets", { compartment = 1, column = 1, row = 1 }),
        "[物资验证] 追加保险箱物资不能重新领取")
    for _, id in ipairs(state.safeIds) do
        if id ~= safeId then assert(Equal(safeCopies[id], Session.GetLoot(id)), "[物资验证] 第三保险箱拿放污染其他保险箱") end
    end
    local report = assert(Session.Extract())
    assert(report.total == 0 and report.cash == 0 and report.materialValue == 0 and #report.items == 0
        and report.opened == 2, "[物资验证] 失败操作/拿放循环重复计收益或四箱账本计数错误")
    local settled = Inventory:GetSnapshot()
    assert(not Session.TakeLoot(source, deposit.token, "pockets")
        and not Session.PutLoot(source, entry.id, "pockets", 1)
        and Equal(settled, Inventory:GetSnapshot()), "[物资验证] 结束后仍能拿放")
    Begin("鹰嘴坝区", "普通")
    for _, prior in ipairs({ deposit, safe.entries[#safe.entries] }) do
        assert(not Session.GetEntry(source, prior.token) and not Session.GetEntry(safeId, prior.token)
            and not Session.TakeLoot(source, prior.token, "pockets")
            and not Session.TakeLoot(safeId, prior.token, "pockets"), "[物资验证] 投放 token 能跨局领取")
    end
    assert(Equal(settled, Inventory:GetSnapshot()), "[物资验证] 旧投放 token 拒绝改变账户")
    Session.Extract()
    ResetHooks()
    print("[物资验证] 小件 fixtures 的拿放、满容器/存储失败原子性、指定实例、净收益和第三保险箱独立性通过")
end

local function CheckUserMaterials()
    local expected = {
        gold_brain_terminal = { "脑机控制端子", 65954 },
        purple_thermal_imager = { "军用热像仪", 68121 }, purple_damaged_thermal = { "已损坏的热像仪", 47704 },
        purple_wide_lens = { "广角镜头", 52662 }, purple_motherboard = { "ASOS电脑主板", 48121 },
        purple_ssd = { "固态硬盘", 34223 }, purple_sound_card = { "专业声卡", 33021 },
        purple_gs5_controller = { "GS5 手柄", 29009 }, purple_speaker = { "便携音响", 27327 },
        purple_ram = { "内存条", 28356 }, purple_hifi_card = { "HIFI声卡", 25425 },
        purple_radio = { "收音机", 26040 }, purple_spy_pen = { "间谍笔", 21331 }, purple_interferer = { "电子干扰器", 13025 },
        blue_solar_panel = { "太阳能板", 27220 }, blue_relay = { "继电器", 8941 },
        blue_memory_card = { "存储卡", 7961 }, blue_audio_player = { "音频播放器", 10723 },
        green_power_supply = { "电源", 5991 }, green_dvd_drive = { "DVD光驱", 3861 }, green_keyboard = { "键盘", 2929 },
        green_air_cooler = { "风冷散热器", 2721 }, green_uhf_reader = { "超高频读卡器", 2562 },
        green_capacitor = { "电容", 2519 }, green_hard_drive = { "机械硬盘", 2332 },
        green_circuit_board = { "印刷电路板", 2596 }, green_phone_battery = { "手机电池", 0 }, green_mouse = { "鼠标", 922 },
    }
    -- 2026-10-12 逐项读取资料页 itemWidth/itemLength 的固定期望，不用目录自证。
    local footprints = {
        gold_brain_terminal = { 1, 1, 795 }, purple_thermal_imager = { 2, 3, 797 }, purple_damaged_thermal = { 1, 1, 804 },
        purple_wide_lens = { 2, 1, 796 }, purple_motherboard = { 2, 2, 792 }, purple_ssd = { 1, 1, 801 },
        purple_sound_card = { 2, 1, 807 }, purple_gs5_controller = { 1, 1, 808 }, purple_speaker = { 2, 1, 810 },
        purple_ram = { 1, 1, 815 }, purple_hifi_card = { 2, 1, 816 }, purple_radio = { 2, 1, 821 },
        purple_spy_pen = { 1, 1, 817 }, purple_interferer = { 1, 1, 811 }, blue_solar_panel = { 4, 2, 818 },
        blue_relay = { 1, 1, 820 }, blue_memory_card = { 1, 1, 824 }, blue_audio_player = { 1, 1, 832 },
        green_power_supply = { 2, 2, 828 }, green_dvd_drive = { 1, 1, 826 }, green_keyboard = { 2, 1, 822 },
        green_air_cooler = { 1, 1, 830 }, green_uhf_reader = { 1, 1, 829 }, green_capacitor = { 1, 1, 823 },
        green_hard_drive = { 1, 1, 825 }, green_circuit_board = { 1, 1, 831 }, green_phone_battery = { 1, 1, 833 }, green_mouse = { 1, 1, 827 },
    }
    -- 当前用户物资的独立期望：名称、参考价、横宽、纵高、资料页 ID。
    local collectibles = {
        red_africa_heart = { "巨型钻石原石", 13798384, 1, 1, 1044 },
        red_blood_diamond = { "血钻原石", 50000000, 2, 2, 1356 },
        red_ocean_tear = { "深海蓝宝石", 32099233, 1, 1, 1204 },
        red_tank_model = { "主战坦克模型", 2142119, 3, 3, 1041 },
        red_chess_board = { "奢华棋盘", 3435702, 3, 3, 1047 },
        red_impressionist_painting = { "印象派名画", 2105569, 3, 3, 1203 },
        red_tear_crown = { "宝石泪冠", 3294707, 3, 3, 1048 },
        red_fine_porcelain = { "名窑瓷器", 1495216, 2, 4, 1226 },
        red_ifv_model = { "步战车模型", 1386437, 3, 2, 1045 },
        red_reis_gramophone = { "古董留声机", 1282036, 2, 3, 1050 },
        red_claudius_bust = { "古代大理石半身像", 1392878, 2, 3, 1042 },
        red_fishmoon_scepter = { "黄金权杖首", 7322738, 2, 3, 1353 },
        red_life_support = { "便携式生命支持系统", 648781, 2, 2, 1256 },
        red_rocket_fuel = { "火箭燃料", 684000, 3, 4, 1355 },
        red_musket_display = { "滑膛枪展品", 736050, 4, 1, 1046 },
        red_gold_crocodile = { "黄金鳄鱼头雕像", 521227, 2, 2, 1227 },
        red_celestial_globe = { "古代天体仪", 578433, 2, 2, 1040 },
        gold_gazelle = { "黄金瞪羚", 432780, 2, 2, 1043 },
        gold_spinosaur_claw = { "棘龙爪化石", 350040, 2, 1, 1049 },
        gold_bullion = { "万足金条", 333903, 1, 2, 948 },
        gold_saeed_watch = { "古董怀表", 216831, 1, 1, 950 },
        gold_luxury_watch = { "劳力士", 212469, 1, 1, 949 },
        gold_gilded_card = { "鎏金卡牌", 197787, 1, 1, 1217 },
        gold_local_jewelry = { "本地特色首饰", 398896, 3, 2, 947 },
        gold_mantel_clock = { "座钟", 199972, 2, 2, 951 },
        gold_jeweled_crown = { "珠宝头冠", 145282, 3, 1, 946 },
        gold_hummel_figurine = { "古典陶瓷人偶", 91550, 1, 2, 957 },
        gold_laurel_crown = { "金枝桂冠", 85856, 2, 1, 952 },
        gold_dancing_lady = { "起舞的女郎挂饰", 84443, 1, 2, 1354 },
        gold_saeed_crossbow = { "精致手弩", 83934, 2, 1, 961 },
        gold_reis_music_book = { "古董乐谱本", 90955, 1, 2, 959 },
        gold_merit_medal = { "功绩勋章", 82213, 1, 1, 960 },
        gold_guard_ring = { "卫队金扳指", 171197, 1, 1, 953 },
        gold_employee_award = { "优秀雇员奖杯", 68458, 1, 1, 958 },
        gold_gathros_judgment = { "审判徽记", 64141, 1, 1, 1205 },
        gold_telepathy_cube = { "心灵感应.魔方", 76771, 1, 1, 954 },
        gold_asara_goblet = { "古典金属酒杯", 63296, 1, 1, 963 },
        gold_pen = { "金笔", 62567, 1, 1, 1206 },
        gold_raven_pendant = { "渡鸦项坠", 63471, 1, 1, 955 },
        gold_clockwork_music_box = { "发条八音盒", 59277, 1, 1, 962 },
        gold_pirate_coin = { "亮闪闪的海盗金币", 58234, 1, 1, 956 },
        gold_clam_pearls = { "三角蚌小珍珠", 56760, 1, 1, 964 },
        gold_mosaic_lamp = { "马赛克灯台", 129208, 2, 3, 976 },
        gold_ceremonial_dagger = { "仪典匕首", 99634, 3, 2, 973 },
        gold_asara_lantern = { "民族风提灯", 36440, 1, 2, 971 },
        gold_asara_water_jug = { "民族风水壶", 34712, 1, 2, 969 },
        gold_asara_wine_jug = { "民族风酒壶", 25044, 1, 2, 965 },
        purple_pirate_cutlass = { "海盗弯刀", 36322, 1, 1, 966 },
        purple_gold_badge = { "黄金饰章", 22060, 1, 2, 967 },
        purple_horn_wall_decor = { "犄角墙饰", 18508, 2, 1, 975 },
        purple_coffee_cup = { "典雅咖啡杯", 15108, 1, 1, 1230 },
        purple_totem_arrow = { "图腾箭矢", 14792, 1, 1, 978 },
        purple_consort_earrings = { "后妃耳环", 13331, 1, 1, 970 },
        blue_ammo_production_parts = { "初级子弹生产零件", 21598, 1, 2, 974 },
        blue_pirate_spyglass = { "古老的海盗望远镜", 11515, 1, 2, 968 },
        blue_bird_sculpture = { "鸟雕", 10963, 1, 1, 1263 },
        blue_dancing_lady = { "“起舞的女郎”挂饰", 14782, 1, 2, 972 },
        blue_wristband = { "腕带", 10395, 1, 1, 1264 },
        blue_pirate_silver_coin = { "古怪的海盗银币", 8885, 1, 1, 977 },
        green_asara_ceramics = { "民族风陶瓷", 5858, 2, 2, 983 },
        green_sun_disc = { "太阳碟", 5235, 2, 2, 981 },
        green_sphinx_statue = { "古老的斯芬克斯像", 5058, 2, 2, 979 },
    }
    local newCount = 0
    for id, entry in pairs(collectibles) do
        assert(not expected[id] and not footprints[id], "[物资验证] 新品覆盖旧物资期望")
        expected[id] = { entry[1], entry[2] }
        footprints[id] = { entry[3], entry[4], entry[5] }
        newCount = newCount + 1
    end
    assert(newCount == 62 and #Catalog.SupplyItems == 90 and #Catalog.LegacySupplyItems == 14,
        "[物资验证] 用户物资或旧 ID 兼容数量错误")
    local available = {}
    for _, pointId in ipairs(Config.PointOrder) do
        for _, mode in ipairs({ "normal", "confidential" }) do
            local profile = assert(Config.GetProfile("dam", mode, pointId))
            for id in pairs(profile.itemWeights) do
                local item = assert(itemsById[id], "[物资验证] 掉落包含旧概念物资：" .. id)
                assert(item.image and item.image:match("^image/loot/.+%.png$"), "[物资验证] 掉落仍使用点位图：" .. id)
                available[id] = true
            end
        end
    end
    for _, item in ipairs(Catalog.SupplyItems) do
        local source = assert(expected[item.id], "[物资验证] 物资不是用户截图中的物品：" .. item.id)
        assert(item.name == source[1] and item.price == source[2], "[物资验证] 物资名称/参考价与截图不符：" .. item.id)
        assert(item.image == "image/loot/" .. item.id .. ".png" and cache:Exists(item.image), "[物资验证] 用户物资裁切图片缺失")
        local image = assert(cache:GetResource("Image", item.image))
        assert(image.components == 4, "[物资验证] 物资图缺少透明通道：" .. item.id)
        assert(image:GetPixel(0, 0).a == 0 and image:GetPixel(image.width - 1, image.height - 1).a == 0,
            "[物资验证] 物资图仍保留截图矩形背景：" .. item.id)
        assert(available[item.id], "[物资验证] 用户物资未接入任何可抽取池：" .. item.id)
        local size = assert(footprints[item.id])
        assert(Inventory:GetItem(item.id) == item and item.footprintVerified == true
            and item.gridWidth == size[1] and item.gridHeight == size[2]
            and item.footprintSource == "project://footprint/" .. size[3],
            "[物资验证] 物资真实占格或资料来源不一致：" .. item.id)
        local test = Inventory.New(0)
        local fixture = test:GetSnapshot()
        fixture.counts.pack_field, fixture.equipped.backpack, fixture.counts[item.id] = 1, "pack_field", 1
        assert(test:Restore(fixture) and test:MoveMaterial(item.id, "warehouse", "backpack"), "[物资验证] 实际尺寸不能入包：" .. item.id)
        local placement = assert(test:GetPlacements("backpack")[1])
        assert(placement.width == size[1] and placement.height == size[2], "[物资验证] 背包矩形不是实际占格：" .. item.id)
        local warehouseWidth, warehouseHeight = test:GetWarehouseFootprint(item.id)
        assert(warehouseWidth == size[1] and warehouseHeight == size[2], "[物资验证] 仓库未沿用实际占格：" .. item.id)
        if size[1] ~= 1 or size[2] ~= 1 then
            local unchanged = test:GetSnapshot()
            assert(not test:MoveMaterial(item.id, "backpack", "pockets") and Equal(unchanged, test:GetSnapshot()),
                "[物资验证] 多格物资被缩成单格口袋：" .. item.id)
        end
        if collectibles[item.id] then
            assert(not test:Buy(item.id, 1), "[物资验证] 新物资错误开放购买：" .. item.id)
            assert(test:MoveMaterial(item.id, "backpack", "warehouse"), "[物资验证] 新物资不能回库")
            assert(test:MoveMaterial(item.id, "warehouse", "backpack", { compartment = 1, column = 1, row = 1, rotated = true }),
                "[物资验证] 新物资旋转后不能放入背包：" .. item.id)
            local rotated = assert(test:GetPlacements("backpack")[1])
            assert(rotated.width == size[2] and rotated.height == size[1], "[物资验证] 旋转占格没有交换宽高")
            local balance = test:GetBalance()
            assert(test:Sell(item.id, 1) and test:GetBalance() == balance + item.price and test:GetCount(item.id) == 0
                and #test:GetPlacements("backpack") == 0, "[物资验证] 新物资出售未正确结算或清理占格")
        end
        assert(item.pricePending == (item.id == "green_phone_battery"), "[物资验证] 缺失价格未标记待确认")
        if item.id == "gold_bullion" or item.id == "gold_luxury_watch" then
            assert(item.grade == "red", "[物资验证] 金条/劳力士没有使用红色品质兼容旧存档 ID")
        end
    end
    for _, item in ipairs(Catalog.LegacySupplyItems) do
        assert(Inventory:GetItem(item.id) == item and not available[item.id] and item.dropWeight == nil
            and item.footprintVerified == false and item.footprintSource == nil,
            "[物资验证] 旧 ID 不兼容或仍进入新掉落池")
        assert(item.image and item.image:match("^image/loot/.+%.png$") and cache:Exists(item.image),
            "[物资验证] 旧存档仍显示物资点图片")
    end
    print("[物资验证] 90 件用户物资（含本轮62件）名称/参考价、真实占格/背包矩形、透明图片及14个旧ID兼容通过")
end

V.atFrame(10, function()
    Checked(function()
        CheckUserMaterials()
        assert(not Session.IsActive(), "[物资验证] 请独立运行，不得结束或覆盖现有玩家行动")
        state.saved = Inventory:GetSnapshot()
        state.settings = { storageEnabled = Inventory.storageEnabled, storageBlocked = Inventory.storageBlocked,
            lastTrade = Inventory.lastTrade, revision = Inventory.revision, activeSlot = Inventory.activeSlot, generation = Inventory.generation }
        state.definitions = Copy({ points = Config.Points, profiles = Catalog.DropProfiles, items = allItems })
        Inventory.storageEnabled, Inventory.storageBlocked = false, false
        assert(#Config.PointOrder == 22 and #EXPECTED == 22, "[物资验证] 应为 22 点位、44 套分布")
        local seen = {}
        for index, spec in ipairs(EXPECTED) do
            assert(Config.PointOrder[index] == spec.id and not seen[spec.id], "[物资验证] 点位顺序/唯一性错误")
            seen[spec.id] = true
        end
        -- 从新版公开容器信息枚举，不读取任何 UI 旧两箱 count 或用两箱取模。
        for id = 1, 64 do
            local info = Session.GetContainerInfo(id)
            if not info then break end
            state.infos[#state.infos + 1] = info
            if info.locked then
                assert(info.pointId == "safe", "[物资验证] 锁定点不是保险箱")
                state.safeIds[#state.safeIds + 1] = info.id
            else
                assert(seen[info.pointId] and Session.GetSupplyContainer(info.pointId) == id,
                    "[物资验证] 物资点未一对一映射独立容器")
            end
        end
        -- 4 个原保险箱 + 联锁行动柜墙一排 10 个柜门 + 22 个普通物资点 = 36 个容器。
        assert(#state.safeIds == 14 and #state.infos == 36 and not Session.GetSupplyContainer("safe")
            and not Session.GetSupplyContainer("未知点"), "[物资验证] 容器编号不是四个原保险箱、十个柜门加 22 普通物资点")
        assert(state.safeIds[5] == 27 and Session.GetContainerInfo(27).lockStyle == "wall",
            "[物资验证] 联锁行动柜墙挤占原保险箱或物资容器编号")
        for ordinal = 1, 10 do
            local chest = 26 + ordinal
            assert(state.safeIds[4 + ordinal] == chest and Session.GetContainerInfo(chest).lockStyle == "wall",
                "[物资验证] 柜墙第 " .. ordinal .. " 个柜门不是独立容器")
        end
        assert(not Session.GetContainerInfo(37), "[物资验证] 柜墙容器编号越界")
        print("[物资验证] 初始化完成；分 22 帧验证 44 分布，末次断言/清理位于第 90 帧")
    end)
end)

for index, spec in ipairs(EXPECTED) do
    V.atFrame(10 + index * 2, function() Checked(function() CheckPoint(spec) end) end)
end
V.atFrame(56, function() Checked(CheckContextsAndStrictPool) end)
V.atFrame(60, function() Checked(CacheFirstRound) end)
V.atFrame(64, function() Checked(CheckCacheAcrossFrames) end)
V.atFrame(68, function() Checked(CheckNextRound) end)
V.atFrame(72, function() Checked(CheckEmptyCache) end)
V.atFrame(76, function() Checked(CheckAtomicTransfers) end)
V.atFrame(90, function()
    Checked(function()
        assert(state.completed == 44, "[物资验证] 未完成全部 44 套真实分布验证")
        assert(Equal(state.definitions, { points = Config.Points, profiles = Catalog.DropProfiles, items = allItems }),
            "[物资验证] 验证污染生产配置/目录")
        Cleanup()
        assert(not Session.IsActive(), "[物资验证] 最终残留测试 Session")
        print("[物资验证] 全部通过：44 分布、严格白名单、上下文、27 点位缓存/token 和拿放原子性；实际抽签 "
            .. state.draws .. " 次，已恢复原库存、storageEnabled 及临时函数")
        V.finish()
    end)
end)
