-- 八哥许愿池：投入一件仓库物资，随机兑换成更高或更低价值的物资，
-- 也可能被八哥直接叼走。概率与倍率只在这里维护，界面不写死数值。
local Config = {}

Config.Images = {
    altar = "image/wishpool_altar.png",
    myna = "image/wishpool_myna.png",
}

-- 投入后格子先显示物资并等待这段时间，到点在同一格揭晓兑换结果。
Config.RollSeconds = 0.9
-- "被叼走"的空标记停留时长；之后清出网格，保持可投放空间。
Config.StolenDisplaySeconds = 1.6
-- 候选池取价值最接近目标倍率的前 N 件，避免总是抽到极值。
-- 放宽到 14 件：同一档位有多种可能，连续兑换不容易重复抽到同一件。
Config.CandidateWindow = 14

-- 三种结局的权重，合计 100。整体偏正向：许愿池是玩家愿意反复用的玩法，
-- 而不是每次固定亏本的陷阱。想调难度改这里即可，三项之和不用等于 100。
---@class WishOutcome
---@field key string
---@field weight number
---@field label string

---@type WishOutcome[]
Config.Outcomes = {
    { key = "higher", weight = 55, label = "升值" },
    { key = "lower", weight = 30, label = "贬值" },
    { key = "steal", weight = 15, label = "叼走" },
}

-- 目标价值倍率：升值取明显更高的区间，贬值只小幅回落，避免一次赔光。
Config.HigherMultiplier = 1.8
Config.LowerMultiplier = 0.55

-- 投入门槛：蓝色及以下（blue / green / white）八哥看不上，直接拒绝兑换。
-- 这里是"可投入"的品质白名单，新增品质时按此表维护。
Config.OfferableGrades = { red = true, gold = true, purple = true }

-- 升值分档（奖品价值 ÷ 投入价值）：八哥按涨幅换不同语音。
-- 低于 RichRatio 播放"恭喜发财"，低于 JackpotRatio 播放"发大财"，再高播放"咕咕嘎嘎-发财咯"。
Config.RichRatio = 1.5
Config.JackpotRatio = 3.0

--- 该品质能否投入许愿池。
---@param grade string?
---@return boolean
function Config.IsOfferableGrade(grade)
    return grade ~= nil and Config.OfferableGrades[grade] == true
end

--- 结算语音：被叼走 / 贬值 / 升值的三档涨幅各对应一段八哥语音。
---@param outcomeKey string
---@param sourcePrice number
---@param rewardPrice number?
---@return string GameAudio 的 effect key
function Config.ResolveVoice(outcomeKey, sourcePrice, rewardPrice)
    if outcomeKey == "steal" or not rewardPrice then return "wish_wait" end
    if outcomeKey == "lower" then return "wish_unlucky" end
    local ratio = sourcePrice > 0 and rewardPrice / sourcePrice or 0
    if ratio < Config.RichRatio then return "wish_congrats" end
    if ratio < Config.JackpotRatio then return "wish_rich" end
    return "wish_jackpot"
end

--- 按权重抽取结局。
---@return WishOutcome
function Config.RollOutcome()
    local total = 0
    for _, outcome in ipairs(Config.Outcomes) do total = total + outcome.weight end
    local roll = math.random() * total
    for _, outcome in ipairs(Config.Outcomes) do
        roll = roll - outcome.weight
        if roll <= 0 then return outcome end
    end
    return Config.Outcomes[#Config.Outcomes]
end

---@param key string
---@return WishOutcome?
function Config.GetOutcome(key)
    for _, outcome in ipairs(Config.Outcomes) do
        if outcome.key == key then return outcome end
    end
    return nil
end

return Config
