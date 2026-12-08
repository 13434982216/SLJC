-- 玩家头像框目录：叠加在头像外圈的装饰框，默认无框；
-- 其余为会员头像框，看一次激励广告租用 7 天，可重复观看续租。
---@class AvatarFrameDefinition
---@field id string
---@field name string
---@field path string 透明 PNG，中心镂空；无框为空串
---@field tip string
---@field color number[] 强调色，用于选中描边与状态文案
---@field adViews integer 一次周租需要的完整观看次数
---@field rentDays integer 会员租期（天）；无框为 0

local Frames = {}

---@type AvatarFrameDefinition[]
Frames.List = {
    { id = "none", name = "无框", path = "", tip = "保持简洁，专注开箱",
        color = { 130, 148, 146, 255 }, adViews = 0, rentDays = 0 },
    { id = "gold_gear", name = "小富甲冠", path = "image/frames/avatar_frame_gold_gear.png",
        tip = "小皇冠一戴，开箱都带喜气", color = { 255, 206, 84, 255 }, adViews = 1, rentDays = 7 },
    { id = "neon_power", name = "夜巡耳机", path = "image/frames/avatar_frame_neon_power.png",
        tip = "耳机一开，夜路都有节奏", color = { 255, 158, 72, 255 }, adViews = 1, rentDays = 7 },
    { id = "jade_vine", name = "招财兔耳", path = "image/frames/avatar_frame_jade_vine.png",
        tip = "兔耳一竖，金币跟着走", color = { 255, 170, 198, 255 }, adViews = 1, rentDays = 7 },
    { id = "lava_crack", name = "拾荒探险帽", path = "image/frames/avatar_frame_lava_crack.png",
        tip = "帽檐一压，脏活累活都敢接", color = { 214, 184, 128, 255 }, adViews = 1, rentDays = 7 },
    { id = "violet_arc", name = "星轨发饰", path = "image/frames/avatar_frame_violet_arc.png",
        tip = "星星一挂，整晚都是好梦", color = { 156, 138, 255, 255 }, adViews = 1, rentDays = 7 },
    { id = "crown_diamond", name = "春樱发饰", path = "image/frames/avatar_frame_crown_diamond.png",
        tip = "樱花一开，运气也开花", color = { 255, 150, 190, 255 }, adViews = 1, rentDays = 7 },
}

Frames.DEFAULT_ID = "none"

--- 按 id 取头像框定义；未知 id 返回 nil。
---@param id string?
---@return AvatarFrameDefinition?
function Frames.Get(id)
    if type(id) ~= "string" then return nil end
    for _, frame in ipairs(Frames.List) do
        if frame.id == id then return frame end
    end
    return nil
end

--- 头像框图片路径；无框或未知 id 返回空串。
---@param id string?
---@return string
function Frames.PathOf(id)
    local frame = Frames.Get(id)
    return frame and frame.path or ""
end

--- 头像框强调色；未知 id 回退到默认颜色。
---@param id string?
---@return number[]
function Frames.ColorOf(id)
    local frame = Frames.Get(id) or Frames.Get(Frames.DEFAULT_ID)
    return frame and frame.color or { 130, 148, 146, 255 }
end

return Frames
