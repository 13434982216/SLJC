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
    { id = "gold_gear", name = "鎏金齿轮", path = "image/frames/avatar_frame_gold_gear.png",
        tip = "黄铜上膛，开箱必响", color = { 255, 206, 84, 255 }, adViews = 1 },
    { id = "neon_power", name = "霓虹电闸", path = "image/frames/avatar_frame_neon_power.png",
        tip = "电光一闪，保险箱全开", color = { 86, 232, 255, 255 }, adViews = 1 },
    { id = "jade_vine", name = "翡翠藤蔓", path = "image/frames/avatar_frame_jade_vine.png",
        tip = "翡翠成串，运气拉满", color = { 86, 226, 150, 255 }, adViews = 1 },
    { id = "lava_crack", name = "熔岩裂痕", path = "image/frames/avatar_frame_lava_crack.png",
        tip = "熔炉淬火，硬闯到底", color = { 255, 120, 60, 255 }, adViews = 1 },
    { id = "violet_arc", name = "紫电星轨", path = "image/frames/avatar_frame_violet_arc.png",
        tip = "紫电环绕，夜路无灯", color = { 178, 140, 255, 255 }, adViews = 1 },
    { id = "crown_diamond", name = "血钻王冠", path = "image/frames/avatar_frame_crown_diamond.png",
        tip = "血钻加冕，全服仰望", color = { 255, 86, 92, 255 }, adViews = 1 },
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
