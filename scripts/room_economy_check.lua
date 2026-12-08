-- 临时经济自检：统计房间整房收益分布，验证存在亏本局，验证后删除。
local LootRoll = require("LootRoll")
local Inventory = require("TradeInventory")

local function LuckFor(seed)
    local x = seed % 2147483647
    x = (x * 48271) % 2147483647
    x = (x * 48271) % 2147483647
    local roll = math.floor(x * 100 / 2147483647)
    if roll < 22 then return -2, "bad" end
    if roll < 67 then return 0, "normal" end
    if roll < 94 then return 2, "good" end
    return 4, "jackpot"
end

local function PriceOf(id)
    local item = Inventory:GetItem(id)
    return item and item.price or 0
end

local function Sum(container)
    local total = 0
    for _, entry in ipairs(container.entries) do total = total + PriceOf(entry.id) end
    return total
end

function Start()
    local cost = 5200000 / 3
    local stats = {}
    local all = {}
    for seed = 1, 300 do
        local boost, key = LuckFor(seed)
        local total = 0
        total = total + Sum(LootRoll.Generate(42, 1, "机密", seed, nil, nil, boost))
        total = total + Sum(LootRoll.Generate(43, 1, "机密", seed, nil, nil, boost))
        total = total + Sum(LootRoll.Generate(44, 1, "机密", seed, "nuclear", "computer", boost))
        total = total + Sum(LootRoll.Generate(45, 1, "机密", seed, "nuclear", "large_weapon_case", boost))
        total = total + Sum(LootRoll.Generate(46, 1, "机密", seed, "nuclear", "server", boost))
        total = total + Sum(LootRoll.GenerateSingleSlot(47, 1, "机密", seed, boost))
        all[#all + 1] = total
        local s = stats[key] or { count = 0, sum = 0, min = math.huge, max = -math.huge, loss = 0 }
        s.count = s.count + 1
        s.sum = s.sum + total
        s.min = math.min(s.min, total)
        s.max = math.max(s.max, total)
        if total < cost then s.loss = s.loss + 1 end
        stats[key] = s
    end
    local below, minV, maxV, sumV = 0, math.huge, -math.huge, 0
    for _, value in ipairs(all) do
        sumV = sumV + value
        minV = math.min(minV, value)
        maxV = math.max(maxV, value)
        if value < cost then below = below + 1 end
    end
    print(string.format("[经济] 单次入房成本=%.0f 局数=%d 亏损局=%d 最低=%.0f 最高=%.0f 平均=%.0f",
        cost, #all, below, minV, maxV, sumV / #all))
    for _, key in ipairs({ "bad", "normal", "good", "jackpot" }) do
        local s = stats[key]
        if s then
            print(string.format("[经济] %s 局数=%d 亏损=%d 平均=%.0f 最低=%.0f 最高=%.0f",
                key, s.count, s.loss, s.sum / s.count, s.min, s.max))
        end
    end
end
