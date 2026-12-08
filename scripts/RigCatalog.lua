-- 本项目 17 款胸挂（含 2 款看广告获得的红级胸挂）。图标为本项目原创素材，价格固定，不是实时市场价。
-- 分袋排列依据有限；已知袋型采用紧凑展示，未知袋型明确标为临时容量区。
local Catalog = {}
local COLORS = {
    red = { 231, 80, 85, 255 },
    purple = { 181, 137, 220, 255 }, blue = { 90, 154, 224, 255 },
    green = { 108, 174, 133, 255 }, white = { 168, 178, 181, 255 },
}

local GRADE_NAMES = { red = "红色", purple = "紫色", blue = "蓝色", green = "绿色", white = "白色" }

-- 红级胸挂只能完整观看激励视频后获得：从到手时起算 12 小时，到期自动卸下并移出仓库。
local AD_SECONDS = 12 * 60 * 60

-- 每款胸挂一整套动物皮肤：同一容量与分袋，仅外观不同，售价为原价两倍。
-- 红级胸挂的皮肤同样只能看广告获得，跟随本体限时 12 小时。
local SKINS = {
    rex30a = { key = "bee", name = "小蜜蜂", image = "rex30a_bee", adUnlock = true },
    rex30b = { key = "owl", name = "小猫头鹰", image = "rex30b_owl", adUnlock = true },
    gir = { key = "lion", name = "小狮子", image = "gir_lion" },
    drc = { key = "tiger", name = "小老虎", image = "drc_tiger" },
    striker = { key = "wolf", name = "小狼", image = "striker_wolf" },
    storm = { key = "cat", name = "小花猫", image = "storm_cat" },
    g01 = { key = "hamster", name = "小仓鼠", image = "g01_hamster" },
    dsa = { key = "panda", name = "熊猫", image = "dsa_panda" },
    hd3 = { key = "hedgehog", name = "小刺猬", image = "hd3_hedgehog" },
    simple_ammo = { key = "duck", name = "小黄鸭", image = "simple_ammo_duck" },
    general = { key = "bear", name = "小熊", image = "general_bear" },
    d01 = { key = "puppy", name = "小奶狗", image = "d01_puppy" },
    hk3 = { key = "penguin", name = "小企鹅", image = "hk3_penguin" },
    nylon = { key = "squirrel", name = "小松鼠", image = "nylon_squirrel" },
    simple_sling = { key = "chick", name = "小鸡", image = "simple_sling_chick" },
    light_tactical = { key = "redpanda", name = "小熊猫", image = "light_redpanda" },
    quick = { key = "owl", name = "小猫头鹰", image = "quick_owl" },
}

local function Bag(column, row, width, height)
    return { column = column, row = row, width = width, height = height }
end

local function Rig(id, name, image, price, slots, grade, bags, note, pending, adUnlock)
    return { id = "rig_" .. id, name = name, category = "rig", image = "image/loadout/rigs/" .. image .. ".png",
        price = price, slots = slots, grade = grade, rarity = GRADE_NAMES[grade], gridWidth = 2, gridHeight = 2,
        color = COLORS[grade], weight = "待核实", code = "RIG / " .. id:upper(), compartments = bags,
        layoutPending = pending == true, layoutNote = note,
        adUnlock = adUnlock == true, adSeconds = adUnlock == true and AD_SECONDS or nil,
        purchasable = adUnlock ~= true,
        description = note .. (adUnlock == true
            and "。只能完整观看一次激励视频后获得，不消耗信用点；从到手时起算 12 小时内有效，到期自动卸下并移出仓库。"
            or "。价格为参考截图的本地固定价格；卸下或换装放不下时，内容物全部回库。") }
end

---@type TradeItem[]
Catalog.Items = {
    -- 顶级红级胸挂：容量高于原有紫色 20 格 GIR，只能通过完整观看激励视频获得 12 小时使用权。
    -- 30 格统一按 5×6 布局：上半部 5×3 插板仓 15，下半部 5×2 弹夹仓 10，底部 5×1 横袋 5。
    Rig("rex30a", "REX-30A 重型突击胸挂", "rex30a", 0, 30, "red", {
        Bag(1, 1, 5, 3), Bag(1, 4, 5, 2), Bag(1, 6, 5, 1),
    }, "30 格：5×3 插板仓、5×2 弹夹仓与 5×1 底部横袋；沙棕色外观，参考图同款正面造型", false, true),
    Rig("rex30b", "REX-30B 远征胸挂", "rex30b", 0, 30, "red", {
        Bag(1, 1, 3, 4), Bag(4, 1, 2, 4), Bag(1, 5, 5, 2),
    }, "30 格：3×4 主仓、2×4 侧仓与 5×2 底部副仓；橄榄绿外观，参考图同款大侧袋造型", false, true),
    Rig("gir", "GIR野战胸挂", "gir", 129433, 20, "purple", {
        Bag(1, 1, 1, 3), Bag(2, 1, 1, 3), Bag(3, 1, 1, 3), Bag(4, 1, 1, 3),
        Bag(1, 4, 2, 2), Bag(3, 4, 2, 2),
    }, "4 个三格长袋、2 个 2×2 袋；展示排列待校准"),
    Rig("drc", "DRC先进侦察胸挂", "drc", 103360, 17, "purple", {
        Bag(1, 1, 1, 3), Bag(2, 1, 1, 3), Bag(3, 1, 1, 3),
        Bag(1, 4, 2, 2), Bag(3, 4, 2, 2),
    }, "2 个 2×2 袋、3 个三格长袋；按规格推导，排列待校准"),
    Rig("striker", "突击者战术背心", "assault", 68611, 16, "purple", {
        Bag(1, 1, 1, 2), Bag(2, 1, 1, 2), Bag(3, 1, 1, 2),
        Bag(1, 3, 1, 3), Bag(2, 3, 1, 3), Bag(3, 3, 2, 2),
    }, "3 个 1×2、2 个三格长袋、1 个 2×2；展示排列待校准"),
    Rig("storm", "强袭战术背心", "storm", 30100, 14, "purple", {
        Bag(1, 1, 1, 1), Bag(2, 1, 1, 1),
        Bag(1, 2, 1, 2), Bag(2, 2, 1, 2), Bag(3, 2, 1, 2),
        Bag(1, 4, 1, 3), Bag(2, 4, 1, 3),
    }, "2 个单格、3 个 1×2、2 个三格长袋；展示排列待校准"),
    Rig("g01", "G01战术弹挂", "g01", 9817, 13, "blue", {
        Bag(1, 1, 1, 2), Bag(2, 1, 1, 2), Bag(3, 1, 1, 2),
        Bag(1, 3, 1, 2), Bag(2, 3, 1, 2), Bag(3, 3, 1, 3),
    }, "5 个 1×2、1 个三格长袋；展示排列待校准"),
    Rig("dsa", "DSA战术胸挂", "dsa", 4727, 12, "blue", {
        Bag(1, 1, 1, 2), Bag(2, 1, 1, 2), Bag(3, 1, 1, 2),
        Bag(1, 3, 1, 2), Bag(2, 3, 1, 2), Bag(3, 3, 1, 2),
    }, "6 个独立 1×2 袋；展示排列待校准"),
    Rig("hd3", "HD3战术胸挂", "hd3", 4394, 12, "blue", {
        Bag(1, 1, 1, 1), Bag(2, 1, 1, 1), Bag(3, 1, 1, 1), Bag(4, 1, 1, 1),
        Bag(1, 2, 1, 2), Bag(2, 2, 1, 2), Bag(3, 2, 1, 2), Bag(4, 2, 1, 2),
    }, "4 个单格、4 个 1×2 袋；展示排列待校准"),
    Rig("simple_ammo", "简易携行弹挂", "simple_ammo", 3915, 10, "blue", {
        Bag(1, 1, 1, 1), Bag(2, 1, 1, 1), Bag(3, 1, 1, 1), Bag(4, 1, 1, 1),
        Bag(1, 2, 1, 2), Bag(2, 2, 1, 2), Bag(3, 2, 1, 2),
    }, "按规格推导 4 个单格、3 个 1×2；分区及排列待校准"),
    -- 以下仅确认总容量，不虚构真实袋型；临时连续容量区与已核实独立袋明显区分。
    Rig("general", "通用战术胸挂", "general", 4890, 9, "blue", { Bag(1, 1, 3, 3) },
        "容量已核对，临时容量区；真实分袋待核实", true),
    Rig("d01", "D01轻型胸挂", "d01", 3925, 8, "green", { Bag(1, 1, 2, 4) },
        "容量已核对，临时容量区；真实分袋待核实", true),
    Rig("hk3", "HK3便携胸挂", "hk3", 3750, 8, "green", { Bag(1, 1, 2, 4) },
        "容量已核对，临时容量区；真实分袋待核实", true),
    Rig("nylon", "尼龙挎包", "nylon", 3455, 8, "green", { Bag(1, 1, 2, 4) },
        "容量已核对，临时容量区；真实分袋待核实", true),
    Rig("simple_sling", "简易挂载包", "simple_sling", 2065, 6, "white", { Bag(1, 1, 3, 2) },
        "容量已核对，临时容量区；真实分袋待核实", true),
    Rig("light_tactical", "轻型战术胸挂", "light", 2065, 6, "white", { Bag(1, 1, 3, 2) },
        "容量已核对，临时容量区；真实分袋待核实", true),
    Rig("quick", "快速侦察胸挂", "quick", 1930, 6, "white", { Bag(1, 1, 3, 2) },
        "容量已核对，临时容量区；真实分袋待核实", true),
}

-- 每款胸挂各生成一款动物皮肤变体：沿用原容量、分袋与品质，只换外观。
-- 普通皮肤售价为原版两倍；adUnlock 皮肤不可用信用点购买，只能看广告限时获得。
---@type TradeItem[]
Catalog.SkinItems = {}
for _, base in ipairs(Catalog.Items) do
    local slug = base.id:sub(5)
    local skin = SKINS[slug]
    if skin then
        local adUnlock = skin.adUnlock == true
        ---@type TradeItem
        local variant = {
            id = base.id .. "_" .. skin.key,
            name = "皮肤·" .. base.name,
            category = "rig",
            image = "image/loadout/rig_skins/" .. skin.image .. ".png",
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
            adUnlock = adUnlock,
            -- 皮肤的限时与本体一致：同样从到手时起算 12 小时。
            adSeconds = adUnlock and AD_SECONDS or nil,
            purchasable = not adUnlock,
            description = adUnlock
                and ("动物主题皮肤，外观为" .. skin.name .. "造型，容量与分袋同 " .. base.name
                    .. "。只能完整观看一次激励视频后获得，不消耗信用点；从到手时起 12 小时内有效，"
                    .. "到期自动卸下并移出仓库，可在原版与本皮肤之间自由切换。")
                or ("动物主题皮肤，外观为" .. skin.name .. "造型，容量与分袋同 "
                    .. base.name .. "，售价为原价两倍。"),
        }
        Catalog.SkinItems[#Catalog.SkinItems + 1] = variant
    end
end

Catalog.Skins = SKINS

return Catalog
