-- 卡包目录与规则：卡包是背包与安全箱之间的独立装备位，只收纳门禁房卡。
-- 一级卡包默认配备，每个地图最多带 5 张卡；二、三级需要完整观看激励视频租用。
-- 本文件只描述数据与规则，不涉及界面和广告调用。
local SafeConfig = require("SafeCaseConfig")
local Config = {}

Config.MAX_TIMESTAMP = SafeConfig.MAX_TIMESTAMP
Config.AD_SECONDS_24H = 24 * 60 * 60
Config.AD_SECONDS_48H = 48 * 60 * 60

-- 房卡按地图分组计算卡位：一个地图的卡位独立，互不挤占。
-- 新增房卡只要在 TradeInventory 中声明 cardMaxUses，就会落到对应地图或“其他房卡”。
---@class CardPackMap
---@field key string
---@field name string
---@field cardId string?

---@type CardPackMap[]
Config.Maps = {
    { key = "yingzui", name = "鹰嘴坝区", cardId = "room_card" },
    { key = "biliu", name = "碧流能源站", cardId = "reactor_room_card" },
    { key = "cangqiong", name = "苍穹发射场", cardId = "space_room_card" },
}

Config.OTHER_KEY = "other"
Config.OTHER_NAME = "其他房卡"

-- 展示用地图顺序；未命中的房卡统一归入“其他房卡”。
---@return CardPackMap[]
function Config.MapList()
    local list = {}
    for _, map in ipairs(Config.Maps) do list[#list + 1] = map end
    list[#list + 1] = { key = Config.OTHER_KEY, name = Config.OTHER_NAME }
    return list
end

---@param cardId string
---@return CardPackMap
function Config.MapOf(cardId)
    for _, map in ipairs(Config.Maps) do
        if map.cardId == cardId then return map end
    end
    return { key = Config.OTHER_KEY, name = Config.OTHER_NAME }
end

---@class CardPackTier
---@field id string 物品目录 id，同时用于仓库与装备
---@field level number 等级
---@field name string 展示名称
---@field tag string 一句话定位
---@field perMap number 每个地图可携带的房卡张数
---@field ads number 租用前需完整观看的广告次数，0 表示默认免费
---@field adSeconds number 租用有效期秒数，0 表示长期持有
---@field price number 参考价，仅用于展示价值
---@field grade string 品质颜色键
---@field color number[] 卡片主色
---@field image string 卡包贴图资源路径

---@type CardPackTier[]
Config.Tiers = {
    { id = "cardpack_basic", level = 1, name = "基础卡包", tag = "默认配备", perMap = 5, ads = 0, adSeconds = 0,
        price = 60000, grade = "green", color = { 108, 174, 133, 255 },
        image = "image/card-packs/basic-hd.png" },
    { id = "cardpack_tactical", level = 2, name = "战术卡包", tag = "广告租用", perMap = 8, ads = 1,
        adSeconds = Config.AD_SECONDS_24H, price = 220000, grade = "purple", color = { 181, 137, 220, 255 },
        image = "image/card-packs/tactical-hd.png" },
    { id = "cardpack_heavy", level = 3, name = "重型卡包", tag = "广告租用", perMap = 12, ads = 1,
        adSeconds = Config.AD_SECONDS_48H, price = 480000, grade = "gold", color = { 239, 197, 115, 255 },
        image = "image/card-packs/heavy-hd.png" },
}

---@param id string
---@return CardPackTier?
function Config.Tier(id)
    for _, tier in ipairs(Config.Tiers) do
        if tier.id == id then return tier end
    end
    return nil
end

---@param level number
---@return CardPackTier?
function Config.TierOfLevel(level)
    for _, tier in ipairs(Config.Tiers) do
        if tier.level == level then return tier end
    end
    return nil
end

function Config.Count()
    return #Config.Tiers
end

---@param seconds number
---@return string
function Config.DurationLabel(seconds)
    if not seconds or seconds <= 0 then return "" end
    local hours = math.floor(seconds / 3600 + 0.5)
    return hours .. " 小时"
end

---@param timestamp number
---@return string
function Config.FormatTime(timestamp)
    return SafeConfig.FormatTime(timestamp)
end

-- 卡包物品目录：沿用 TradeItem 字段，交给 TradeInventory 合并进统一物品表。
---@type TradeItem[]
Config.Items = {}
for _, tier in ipairs(Config.Tiers) do
    local adUnlock = tier.ads > 0
    local capacity = 0
    for _, _ in ipairs(Config.Maps) do capacity = capacity + tier.perMap end
    local rental = adUnlock
        and ("完整观看一次激励视频即可租用 " .. Config.DurationLabel(tier.adSeconds)
            .. "，不消耗信用点；到期自动卸下，包内房卡安全回到仓库。")
        or "默认配备，不消耗信用点，可自由卸下或更换。"
    local pool = {}
    for _, map in ipairs(Config.Maps) do pool[#pool + 1] = map.name end
    Config.Items[#Config.Items + 1] = {
        id = tier.id,
        name = tier.name,
        category = "cardpack",
        grade = tier.grade,
        rarity = tier.grade == "gold" and "金色" or tier.grade == "purple" and "紫色" or "绿色",
        gridWidth = 2, gridHeight = 2,
        color = tier.color,
        price = tier.price,
        -- slots 仅供展示“总计卡位”，实际按地图分别计算。
        slots = capacity,
        weight = adUnlock and ("租用 " .. Config.DurationLabel(tier.adSeconds)) or "默认配备",
        code = "CARD PACK / 0" .. tier.level,
        image = tier.image,
        -- 一级默认配备，不做商品；二三级以看广告租用形式上架。
        purchasable = false,
        adUnlock = adUnlock,
        adSeconds = adUnlock and tier.adSeconds or nil,
        cardPackLevel = tier.level,
        cardPackPerMap = tier.perMap,
        description = "插在背包与安全箱之间的专用卡包，只收纳门禁房卡。每个地图独立计算卡位："
            .. table.concat(pool, "、") .. "各可携带 " .. tier.perMap .. " 张房卡，合计 "
            .. capacity .. " 张，每张房卡占 1 格。进入行动时自动从仓库按上限装入，撤离失败或丢包都不会丢失包内房卡。"
            .. rental,
    }
end

return Config
