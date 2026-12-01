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
---@return TradeItem?
function LootRoll.Roll(mode, rng)
    rng = rng or math.random
    local profile = Catalog.DropProfiles[LootRoll.ResolveMode(mode)]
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
---@param chest number
---@param round number
---@param mode string?
---@param seed number
---@param map string?
---@param pointId string?
---@return LootContainer?
function LootRoll.Generate(chest, round, mode, seed, map, pointId)
    local rng = LootRoll.NewRandom(seed + chest * 104729 + round * 7919)
    local profile = pointId and SupplyConfig.GetProfile(map, mode, pointId)
        or not pointId and Catalog.DropProfiles[LootRoll.ResolveMode(mode)]
    if not profile then return nil end
    local rolls = profile.rollsMin + math.floor(rng() * (profile.rollsMax - profile.rollsMin + 1))
    ---@type LootContainer
    local container = { entries = {}, columns = 8, rows = 8 }
    local occupied = {}
    for _ = 1, rolls do
        local item = pointId and LootRoll.RollProfile(profile, rng) or not pointId and LootRoll.Roll(mode, rng)
        if item then Place(container, item, round, chest, occupied) end
    end
    print("[点位爆率] " .. (map or "兼容保险箱") .. " / " .. LootRoll.ResolveMode(mode) .. " / " .. (pointId or "safe")
        .. "，容器 " .. chest .. " 抽取 " .. rolls .. " 次，生成 " .. #container.entries .. " 件；"
        .. (pointId and pointId ~= "safe" and "补给空槽不保底、不重抽" or "保险箱按难度必出多件，本局重开不刷新"))
    return container
end

return LootRoll
