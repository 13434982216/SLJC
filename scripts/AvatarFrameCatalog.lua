-- 玩家头像框目录：叠加在头像外圈的装饰框，默认无框，其余需完整观看激励广告解锁。
---@class AvatarFrameDefinition
---@field id string
---@field name string
---@field path string 透明 PNG，中心镂空；无框为空串
---@field tip string
---@field color number[] 强调色，用于选中描边与状态文案
---@field adViews integer 解锁需要的完整观看次数

local Frames = {}

---@type AvatarFrameDefinition[]
Frames.List = {
    { id = "none", name = "无框", path = "", tip = "保持简洁，专注开箱",
        color = { 130, 148, 146, 255 }, adViews = 0 },
    { id = "gold_gear", name = "金色刻度", path = "image/frames/avatar_frame_gold_gear.png",
        tip = "刻度对齐，开箱不差分毫", color = { 246, 198, 92, 255 }, adViews = 1 },
    { id = "neon_power", name = "青轨", path = "image/frames/avatar_frame_neon_power.png",
        tip = "双轨并行，快慢自己定", color = { 60, 220, 255, 255 }, adViews = 1 },
    { id = "jade_vine", name = "素环", path = "image/frames/avatar_frame_jade_vine.png",
        tip = "留白一圈，干净利落", color = { 216, 238, 234, 255 }, adViews = 1 },
    { id = "lava_crack", name = "熔尘", path = "image/frames/avatar_frame_lava_crack.png",
        tip = "微光聚散，出手要快", color = { 255, 150, 80, 255 }, adViews = 1 },
    { id = "violet_arc", name = "紫弧", path = "image/frames/avatar_frame_violet_arc.png",
        tip = "一道弧光，划破夜色", color = { 178, 140, 255, 255 }, adViews = 1 },
    { id = "crown_diamond", name = "冰晕", path = "image/frames/avatar_frame_crown_diamond.png",
        tip = "冷光一圈，静水无波", color = { 150, 232, 255, 255 }, adViews = 1 },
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
