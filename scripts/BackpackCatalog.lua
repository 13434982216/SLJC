-- 本项目 15 款背包，图标为本项目原创素材，价格固定。
-- GT5 按 5×6 规格定为 30 格，不推断版本改动。
-- 单主仓的矩形规格与独立袋型分开配置；没有完整分区证据的型号明确标为临时容量区。
local Catalog = {}
local COLORS = {
    red = { 231, 80, 85, 255 },
    orange = { 239, 174, 93, 255 }, purple = { 181, 137, 220, 255 },
    blue = { 90, 154, 224, 255 }, green = { 108, 174, 133, 255 },
}

local GRADE_NAMES = { red = "红色", orange = "金色", purple = "紫色", blue = "蓝色", green = "绿色" }

-- 每款背包的动物皮肤：同一容量与分袋，仅外观不同。
-- redex 系列（85/90 格红级背包）的皮肤默认不可购买，只能完整观看激励视频后限时解锁。
local SKINS = {
    white80 = { key = "panda", name = "熊猫", image = "white80_panda" },
    heavy = { key = "bear", name = "棕熊", image = "heavy_bear" },
    gt5 = { key = "shiba", name = "柴犬", image = "gt5_shiba" },
    d3 = { key = "bunny", name = "垂耳兔", image = "d3_bunny" },
    hls2 = { key = "bee", name = "小蜜蜂", image = "hls2_bee" },
    als = { key = "fox", name = "小狐狸", image = "als_fox" },
    survival = { key = "raccoon", name = "浣熊", image = "survival_raccoon" },
    gt1 = { key = "mouse", name = "鼠鼠", image = "gt1_mouse" },
    d2 = { key = "piggy", name = "猪猪", image = "d2_piggy" },
    hiking = { key = "frog", name = "青蛙", image = "hiking_frog" },
    map = { key = "penguin", name = "小企鹅", image = "map_penguin" },
    jungle = { key = "koala", name = "考拉", image = "jungle_koala" },
    ga = { key = "corgi", name = "柯基", image = "ga_corgi" },
    -- 红级背包专属：每款只出一套皮肤，只能看广告解锁。
    redex85 = { key = "bunny", name = "粉兔", image = "redex85_bunny", adUnlock = true, pink = true },
    redex90 = { key = "capybara", name = "水豚", image = "redex90_capybara", adUnlock = true },
}

local function Bag(column, row, width, height)
    return { column = column, row = row, width = width, height = height }
end

-- 红级背包与它的皮肤都只保留 12 小时：从看完广告到手时起算 12 小时，到期自动卸下并移出背包。
local AD_SECONDS = 12 * 60 * 60

local function Pack(id, name, price, slots, grade, bags, note, pending, adUnlock)
    return { id = "pack_" .. id, name = name, category = "backpack",
        image = "image/loadout/backpacks/" .. id .. ".png", price = price, slots = slots,
        grade = grade == "orange" and "gold" or grade, rarity = GRADE_NAMES[grade], gridWidth = 2, gridHeight = 2,
        color = COLORS[grade], weight = "待核实", code = "PACK / " .. id:upper(), compartments = bags,
        layoutPending = pending == true, layoutNote = note,
        adUnlock = adUnlock == true, adSeconds = adUnlock == true and AD_SECONDS or nil,
        purchasable = adUnlock ~= true,
        description = note .. (adUnlock == true
            and "。只能完整观看一次激励视频后获得，不消耗信用点；从到手时起 12 小时内有效，到期自动卸下并移出背包。"
            or "。价格为本项目的本地固定参考价；卸下或换装放不下时，内容物全部回库。") }
end

---@type TradeItem[]
Catalog.Items = {
    -- 顶级红级背包：容量高于原有 80 格白色包，只能通过完整观看激励视频获得 12 小时使用权。
    -- 85 = 8×8 主仓 64 + 两个 4×3/3×3 底部袋 12+9；90 = 9×8 主仓 72 + 三个 3×2 底部袋 18。
    Pack("redex85", "REX-85 重型登山包", 1600000, 85, "red", {
        Bag(1, 1, 8, 8), Bag(1, 9, 4, 3), Bag(5, 9, 3, 3),
    }, "85 格：8×8 主仓加两个底部袋（4×3 与 3×3）；外观为绯红色", false, true),
    Pack("redex90", "REX-90 远征背包", 1900000, 90, "red", {
        Bag(1, 1, 9, 8), Bag(1, 9, 3, 2), Bag(4, 9, 3, 2), Bag(7, 9, 3, 2),
    }, "90 格：9×8 主仓加三个 3×2 底部袋；外观为深红色，容量为全项目最高", false, true),
    Pack("white80", "白色重型登山包", 1150000, 80, "red", {
        Bag(1, 1, 8, 8), Bag(1, 9, 8, 2),
    }, "80 格：8×8 主仓加一条 8×2 底部副仓；外观为白色，红色品质"),
    Pack("heavy", "重型登山包", 691412, 40, "orange", {
        Bag(1, 1, 5, 6), Bag(6, 1, 1, 2), Bag(7, 1, 1, 2), Bag(6, 3, 2, 3),
    }, "40 格：30 格主仓、两个 2 格袋、一个 6 格袋；附仓形状未核实，暂按 1×2 和 2×3 展示", true),
    Pack("gt5", "GT5野战背包", 180000, 30, "orange", { Bag(1, 1, 5, 6) },
        "30 格，5×6 主仓；本地展示采用五列六行"),
    Pack("d3", "D3战术登山包", 102850, 28, "purple", { Bag(1, 1, 4, 7) },
        "28 格，4×7 主仓；本地展示采用四列七行"),
    Pack("hls2", "HLS-2重型背包", 102990, 28, "orange", { Bag(1, 1, 4, 7) },
        "28 格已核对；临时容量区，真实分袋待核实", true),
    Pack("als", "ALS背负系统", 77910, 28, "orange", { Bag(1, 1, 4, 7) },
        "28 格已核对；临时容量区，真实分袋待核实", true),
    Pack("survival", "生存战术背包", 64450, 28, "purple", { Bag(1, 1, 4, 7) },
        "28 格已核对；临时容量区，真实分袋待核实", true),
    Pack("gt1", "GT1户外登山包", 57750, 25, "purple", { Bag(1, 1, 5, 5) },
        "25 格，5×5 主仓"),
    Pack("d2", "D2战术登山包", 59040, 24, "purple", { Bag(1, 1, 4, 6) },
        "24 格，4×6 主仓；本地展示采用四列六行"),
    Pack("hiking", "野战徒步背包", 42690, 24, "blue", {
        Bag(1, 1, 4, 5), Bag(5, 1, 1, 2), Bag(5, 3, 1, 2),
    }, "24 格：4×5 主仓、两个 1×2 袋；按规格分袋，展示排列待校准"),
    Pack("map", "MAP侦察背包", 41898, 24, "blue", { Bag(1, 1, 4, 6) },
        "24 格已核对；临时容量区，真实分袋待核实", true),
    Pack("jungle", "雨林猎手背包", 23940, 21, "blue", { Bag(1, 1, 3, 7) },
        "21 格，3×7 主仓；本地展示采用三列七行"),
    Pack("ga", "GA野战背包", 24000, 20, "blue", { Bag(1, 1, 5, 4) },
        "20 格，5×4 主仓；本地展示采用五列四行"),
}

-- 每款背包各生成皮肤变体：沿用原容量、分袋与品质，只换外观。
-- 普通皮肤售价为原版两倍；adUnlock 皮肤不可用信用点购买，只能看广告限时获得。
---@type TradeItem[]
Catalog.SkinItems = {}
for _, base in ipairs(Catalog.Items) do
    local slug = base.id:sub(6)
    local entry = SKINS[slug]
    if entry then
        -- 单套写法是 table，多套写法是数组；统一成数组遍历。
        local variants = entry.key and { entry } or entry
        for _, skin in ipairs(variants) do
            local adUnlock = skin.adUnlock == true
            ---@type TradeItem
            local variant = {
                id = base.id .. "_" .. skin.key,
                name = "皮肤·" .. base.name,
                category = "backpack",
                image = "image/loadout/skins/" .. skin.image .. ".png",
                price = base.price * 2,
                slots = base.slots,
                grade = base.grade,
                rarity = base.rarity,
                gridWidth = base.gridWidth,
                gridHeight = base.gridHeight,
                color = base.color,
                weight = base.weight,
                code = base.code .. " / SKIN",
                compartments = base.compartments,
                layoutPending = base.layoutPending,
                layoutNote = base.layoutNote,
                baseId = base.id,
                skinKey = skin.key,
                skinName = skin.name,
                pink = skin.pink == true,
                adUnlock = adUnlock,
                -- 皮肤的限时与本体一致：同样从到手时起算 12 小时。
                adSeconds = adUnlock and AD_SECONDS or nil,
                purchasable = not adUnlock,
                description = adUnlock
                    and ("动物主题皮肤，外观为" .. (skin.pink and "粉色" or "") .. skin.name
                        .. "造型，容量与分袋同 " .. base.name
                        .. "。只能完整观看一次激励视频后获得，不消耗信用点；从到手时起 12 小时内有效，"
                        .. "到期自动卸下并移出背包，可在原版与本皮肤之间自由切换。")
                    or ("动物主题皮肤，外观为" .. skin.name .. "造型，容量与分袋同 "
                        .. base.name .. "，售价为原价两倍。"),
            }
            Catalog.SkinItems[#Catalog.SkinItems + 1] = variant
        end
    end
end

Catalog.Skins = SKINS

return Catalog
