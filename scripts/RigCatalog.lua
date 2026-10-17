-- 用户截图中的 15 款胸挂。本地图标来自截图裁剪，价格按截图固定，不是实时市场价。
-- 容量交叉核对：deltaforce.th.gl/zh-CN/db/gear、orzice.com/v/info。
-- 袋型规格：news.qq.com/rain/a/20250403A034C500、20251005A01P9N00。
-- 攻略没有可靠的上下左右排列及全部长袋朝向；已知袋型采用紧凑展示，未知袋型明确标为临时容量区。
local Catalog = {}
local COLORS = {
    purple = { 181, 137, 220, 255 }, blue = { 90, 154, 224, 255 },
    green = { 108, 174, 133, 255 }, white = { 168, 178, 181, 255 },
}

local GRADE_NAMES = { purple = "紫色", blue = "蓝色", green = "绿色", white = "白色" }

local function Bag(column, row, width, height)
    return { column = column, row = row, width = width, height = height }
end

local function Rig(id, name, image, price, slots, grade, bags, note, pending)
    return { id = "rig_" .. id, name = name, category = "rig", image = "image/loadout/rigs/" .. image .. ".png",
        price = price, slots = slots, grade = grade, rarity = GRADE_NAMES[grade], gridWidth = 2, gridHeight = 2,
        color = COLORS[grade], weight = "待核实", code = "RIG / " .. id:upper(), compartments = bags,
        layoutPending = pending == true, layoutNote = note,
        description = note .. "。价格为参考截图的本地固定价格；卸下或换装放不下时，内容物全部回库。" }
end

---@type TradeItem[]
Catalog.Items = {
    Rig("gir", "GIR野战胸挂", "gir", 129433, 20, "purple", {
        Bag(1, 1, 1, 3), Bag(2, 1, 1, 3), Bag(3, 1, 1, 3), Bag(4, 1, 1, 3),
        Bag(1, 4, 2, 2), Bag(3, 4, 2, 2),
    }, "4 个三格长袋、2 个 2×2 袋；展示排列待校准"),
    Rig("drc", "DRC先进侦察胸挂", "drc", 103360, 17, "purple", {
        Bag(1, 1, 1, 3), Bag(2, 1, 1, 3), Bag(3, 1, 1, 3),
        Bag(1, 4, 2, 2), Bag(3, 4, 2, 2),
    }, "2 个 2×2 袋、3 个三格长袋；攻略交叉推导，排列待校准"),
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
    }, "攻略推导 4 个单格、3 个 1×2；分区及排列待校准"),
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

return Catalog
