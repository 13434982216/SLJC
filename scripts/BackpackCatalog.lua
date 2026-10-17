-- 用户截图中的 12 款背包，生成图标保存在本地，价格沿用截图的固定参考价。
-- 容量来源：deltaforce.th.gl/zh-CN/db/gear 与 news.qq.com/rain/a/20251007A019M500 交叉核对。
-- GT5 有攻略写 35 格；此处按物品数据库及 5×6 攻略一致的 30 格，不推断版本改动。
-- 主仓规格：view.inews.qq.com/k/20250326A08MAB00；徒步分袋：cg.163.com/static/content/699e6b13ff3ad32f97d9fa36（社区攻略）。
-- 单主仓的矩形规格与独立袋型分开配置；没有完整分区证据的型号明确标为临时容量区。
local Catalog = {}
local COLORS = {
    orange = { 239, 174, 93, 255 }, purple = { 181, 137, 220, 255 },
    blue = { 90, 154, 224, 255 }, green = { 108, 174, 133, 255 },
}

local GRADE_NAMES = { orange = "金色", purple = "紫色", blue = "蓝色", green = "绿色" }

local function Bag(column, row, width, height)
    return { column = column, row = row, width = width, height = height }
end

local function Pack(id, name, price, slots, grade, bags, note, pending)
    return { id = "pack_" .. id, name = name, category = "backpack",
        image = "image/loadout/backpacks/" .. id .. ".png", price = price, slots = slots,
        grade = grade == "orange" and "gold" or grade, rarity = GRADE_NAMES[grade], gridWidth = 2, gridHeight = 2,
        color = COLORS[grade], weight = "待核实", code = "PACK / " .. id:upper(), compartments = bags,
        layoutPending = pending == true, layoutNote = note,
        description = note .. "。价格为截图的本地固定参考价；卸下或换装放不下时，内容物全部回库。" }
end

---@type TradeItem[]
Catalog.Items = {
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
    }, "24 格：4×5 主仓、两个 1×2 袋；社区攻略分袋，展示排列待校准"),
    Pack("map", "MAP侦察背包", 41898, 24, "blue", { Bag(1, 1, 4, 6) },
        "24 格已核对；临时容量区，真实分袋待核实", true),
    Pack("jungle", "雨林猎手背包", 23940, 21, "blue", { Bag(1, 1, 3, 7) },
        "21 格，3×7 主仓；本地展示采用三列七行"),
    Pack("ga", "GA野战背包", 24000, 20, "blue", { Bag(1, 1, 5, 4) },
        "20 格，5×4 主仓；本地展示采用五列四行"),
}

return Catalog
