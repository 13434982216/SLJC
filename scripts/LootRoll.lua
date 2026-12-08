-- 保险箱随机掉落：先抽空槽/品质，再按单件权重抽物资；概率是本项目配置，不是官方爆率。
local Catalog = require("LootCatalog")
local SupplyConfig = require("SupplyLootConfig")
local LootRoll = {}
local MODULUS = 2147483647

---@param seed number
---@return fun(): number
function LootRoll.NewRandom(seed)
    local state = math.floor(seed) % (MODULUS - 1) + 1
    return function()
        state = (state * 48271) % MODULUS
        return (state - 1) / (MODULUS - 1)
    end
end

---@param mode string?
---@return string
function LootRoll.ResolveMode(mode)
    if mode == "机密" or mode == "confidential" then return "confidential" end
    if mode == "绝密" or mode == "topSecret" then return "topSecret" end
    return "normal"
end

-- 每次调用消耗一次品质抽签；非空时再消耗一次物品抽签，允许同类物资重复出现。
-- 红色走保险箱专属奖池 SafeRedWeights（含收藏类大红），金色仍按原 DROP_WEIGHTS。
---@param mode string?
---@param rng (fun(): number)?
---@param profile table?
---@return TradeItem?
function LootRoll.Roll(mode, rng, profile)
    rng = rng or math.random
    profile = profile or Catalog.DropProfiles[LootRoll.ResolveMode(mode)]
    local weights = profile.weights
    local total = weights.empty + weights.gold + weights.red
    local roll = rng() * total
    if roll < weights.empty then return nil end
    local grade = roll < weights.empty + weights.gold and "gold" or "red"
    ---@type table<string, number>
    local gradeWeight = grade == "gold" and Catalog.DROP_WEIGHTS or Catalog.SafeRedWeights
    -- 收藏类大红登记在 SupplyItems，电子类在 Items；两表同序遍历，保证固定种子可复现。
    local itemTotal = 0
    for _, items in ipairs({ Catalog.Items, Catalog.SupplyItems }) do
        for _, item in ipairs(items) do
            if item.grade == grade then itemTotal = itemTotal + (gradeWeight[item.id] or 0) end
        end
    end
    if itemTotal <= 0 then return nil end
    local choice = rng() * itemTotal
    for _, items in ipairs({ Catalog.Items, Catalog.SupplyItems }) do
        for _, item in ipairs(items) do
            if item.grade == grade then
                local weight = gradeWeight[item.id] or 0
                if weight > 0 then
                    if choice < weight then return item end
                    choice = choice - weight
                end
            end
        end
    end
    return nil
end

-- 物资点使用严格的物品白名单；品质概率包含空槽，同品质内再按该点的权重抽取。
-- 遍历目录固定顺序，不依赖 pairs 顺序，保证相同种子不受点位打开顺序影响。
function LootRoll.RollProfile(profile, rng)
    rng = rng or math.random
    local grades = { "empty", "green", "blue", "purple", "gold", "red" }
    local total = 0
    for _, grade in ipairs(grades) do total = total + (profile.weights[grade] or 0) end
    if total <= 0 then return nil end
    local draw = rng() * total
    local selected = "empty"
    for _, grade in ipairs(grades) do
        local weight = profile.weights[grade] or 0
        if draw < weight then selected = grade; break end
        draw = draw - weight
    end
    if selected == "empty" then return nil end
    local candidates, itemTotal = {}, 0
    for _, items in ipairs({ Catalog.Items, Catalog.SupplyItems }) do
        for _, item in ipairs(items) do
            local weight = profile.itemWeights[item.id] or 0
            if item.grade == selected and weight > 0 then
                candidates[#candidates + 1] = { item = item, weight = weight }
                itemTotal = itemTotal + weight
            end
        end
    end
    if itemTotal <= 0 then return nil end
    local choice = rng() * itemTotal
    for _, candidate in ipairs(candidates) do
        if choice < candidate.weight then return candidate.item end
        choice = choice - candidate.weight
    end
    return nil
end

-- 箱格示意：[AAA.BB..]：完整矩形按行找空位；可旋转但不能越界/重叠。
-- 玩家背包容量不参与抽签。箱内放不下也不重抽小件，避免空间条件提高特定物品爆率。
local function Place(container, item, round, chest, occupied)
    for turn = 1, item.gridWidth == item.gridHeight and 1 or 2 do
        local width = turn == 1 and item.gridWidth or item.gridHeight
        local height = turn == 1 and item.gridHeight or item.gridWidth
        for row = 1, container.rows - height + 1 do
            for column = 1, container.columns - width + 1 do
                local fits = true
                for y = row, row + height - 1 do
                    for x = column, column + width - 1 do
                        if occupied[(y - 1) * container.columns + x] then fits = false end
                    end
                end
                if fits then
                    for y = row, row + height - 1 do
                        for x = column, column + width - 1 do occupied[(y - 1) * container.columns + x] = true end
                    end
                    container.entries[#container.entries + 1] = {
                        token = "round_" .. round .. "_chest_" .. chest .. "_entry_" .. (#container.entries + 1),
                        id = item.id, column = column, row = row, width = width, height = height,
                        taken = false, found = false, searchProgress = 0,
                    }
                    return true
                end
            end
        end
    end
    return false
end

-- 独立局种子+箱编号：相同局/箱不受开箱顺序、破解字符或其他 math.random 调用影响。
-- 经理室等高价值房间的掉落加成：增加抽签次数，并把低价值/空签权重移向高价值。
---@param profile table
---@param boost integer
---@param pointProfile boolean
---@return table
local function BoostProfile(profile, boost, pointProfile)
    local weights = {}
    for key, value in pairs(profile.weights) do weights[key] = value end
    local itemWeights
    if pointProfile then
        itemWeights = {}
        for key, value in pairs(profile.itemWeights) do itemWeights[key] = value end
    end
    if boost > 0 then
        if pointProfile then
            local take = math.min(weights.empty or 0, boost * 3)
            weights.empty = (weights.empty or 0) - take
            local target = (weights.red or 0) > 0 and "red" or (weights.gold or 0) > 0 and "gold" or "purple"
            weights[target] = (weights[target] or 0) + take
        else
            local shift = math.min(weights.gold or 0, boost * 4)
            weights.gold = (weights.gold or 0) - shift
            weights.red = (weights.red or 0) + shift
        end
    elseif boost < 0 then
        -- 负向运势：最高品质权重转入空签，同时减少抽数，可能出现亏本。
        local from = (weights.red or 0) > 0 and "red" or (weights.gold or 0) > 0 and "gold" or "purple"
        local moved = math.min(weights[from] or 0, -boost * 4)
        weights[from] = (weights[from] or 0) - moved
        weights.empty = (weights.empty or 0) + moved
    end
    local rollsMin = math.max(1, profile.rollsMin + boost)
    local rollsMax = math.max(rollsMin, profile.rollsMax + boost)
    return { rollsMin = rollsMin, rollsMax = rollsMax,
        weights = weights, itemWeights = itemWeights, columns = profile.columns, rows = profile.rows }
end

---@param chest number
---@param round number
---@param mode string?
---@param seed number
---@param map string?
---@param pointId string?
---@param boost integer?
---@return LootContainer?
function LootRoll.Generate(chest, round, mode, seed, map, pointId, boost)
    local rng = LootRoll.NewRandom(seed + chest * 104729 + round * 7919)
    local profile
    if pointId then
        profile = SupplyConfig.GetProfile(map, mode, pointId)
    else
        profile = Catalog.DropProfiles[LootRoll.ResolveMode(mode)]
    end
    if not profile then return nil end
    if boost and boost ~= 0 then
        profile = BoostProfile(profile, boost, pointId ~= nil) --[[@as LootDropProfile|SupplyLootProfile]]
    end
    local rolls = profile.rollsMin + math.floor(rng() * (profile.rollsMax - profile.rollsMin + 1))
    ---@type LootContainer
    local container = { entries = {}, columns = 8, rows = 8 }
    local occupied = {}
    for _ = 1, rolls do
        local item = pointId and LootRoll.RollProfile(profile, rng) or not pointId and LootRoll.Roll(mode, rng, profile)
        if item then Place(container, item, round, chest, occupied) end
    end
    print("[点位爆率] " .. (map or "兼容保险箱") .. " / " .. LootRoll.ResolveMode(mode) .. " / " .. (pointId or "safe")
        .. "，容器 " .. chest .. " 抽取 " .. rolls .. " 次，生成 " .. #container.entries .. " 件；"
        .. (pointId and pointId ~= "safe" and "补给空槽不保底、不重抽" or "保险箱按难度必出多件，本局重开不刷新"))
    return container
end

-- 白大褂等“只出 1 格物资”的容器：只从 1×1 物资池抽取，红品质对应稀有单格收藏品。
local ONE_SLOT_WEIGHTS = {
    normal = { green = 24, blue = 34, purple = 27, gold = 14, red = 1 },
    confidential = { green = 16, blue = 30, purple = 30, gold = 20, red = 4 },
    topSecret = { green = 10, blue = 26, purple = 30, gold = 26, red = 8 },
}
local ONE_SLOT_ROLLS = { normal = { 3, 4 }, confidential = { 4, 5 }, topSecret = { 5, 6 } }

---@param chest number
---@param round number
---@param mode string?
---@param seed number
---@param boost integer?
---@return LootContainer
function LootRoll.GenerateSingleSlot(chest, round, mode, seed, boost)
    local rng = LootRoll.NewRandom(seed + chest * 104729 + round * 7919)
    local modeId = LootRoll.ResolveMode(mode)
    local source = ONE_SLOT_WEIGHTS[modeId] or ONE_SLOT_WEIGHTS.normal
    local weights = {}
    for key, value in pairs(source) do weights[key] = value end
    local extra = boost or 0
    if extra > 0 then
        local take = math.min(weights.green or 0, extra * 3)
        weights.green = weights.green - take
        weights.gold = weights.gold + take
    elseif extra < 0 then
        -- 负向运势：金色权重下移到绿色，抽数减少。
        local take = math.min(weights.gold or 0, -extra * 3)
        weights.gold = (weights.gold or 0) - take
        weights.green = (weights.green or 0) + take
    end
    local range = ONE_SLOT_ROLLS[modeId] or ONE_SLOT_ROLLS.normal
    local rolls = math.max(1, range[1] + math.floor(rng() * (range[2] - range[1] + 1)) + extra)
    ---@type LootContainer
    local container = { entries = {}, columns = 8, rows = 8 }
    local occupied = {}
    local grades = { "green", "blue", "purple", "gold", "red" }
    for _ = 1, rolls do
        local total = 0
        for _, grade in ipairs(grades) do total = total + (weights[grade] or 0) end
        local draw, selected = rng() * total, "green"
        for _, grade in ipairs(grades) do
            local weight = weights[grade] or 0
            if draw < weight then selected = grade; break end
            draw = draw - weight
        end
        local candidates, itemTotal = {}, 0
        for _, items in ipairs({ Catalog.Items, Catalog.SupplyItems }) do
            for _, item in ipairs(items) do
                if item.grade == selected and item.gridWidth == 1 and item.gridHeight == 1 then
                    local weight = item.dropWeight or 1
                    candidates[#candidates + 1] = { item = item, weight = weight }
                    itemTotal = itemTotal + weight
                end
            end
        end
        if itemTotal > 0 then
            local choice = rng() * itemTotal
            for _, candidate in ipairs(candidates) do
                if choice < candidate.weight then
                    Place(container, candidate.item, round, chest, occupied)
                    break
                end
                choice = choice - candidate.weight
            end
        end
    end
    print("[点位爆率] " .. modeId .. " / 单格池，容器 " .. chest .. " 抽取 " .. rolls
        .. " 次，生成 " .. #container.entries .. " 件")
    return container
end

return LootRoll
