-- 玩家头像目录：8 个抽象动物头像，供个人主页选择与排行榜卡片展示。
---@class AvatarDefinition
---@field id string
---@field name string
---@field path string
---@field tip string
---@field color number[] 头像强调色，用于选中描边与卡片底光

local Avatars = {}

---@type AvatarDefinition[]
Avatars.List = {
    { id = "runner_rat", name = "跑刀鼠", path = "image/avatars/avatar_runner_rat.png",
        tip = "轻装跑刀，见好就收", color = { 72, 225, 172, 255 } },
    { id = "haji_cat", name = "哈吉峰", path = "image/avatars/avatar_haji_cat.png",
        tip = "红巾一系，谁都不服", color = { 255, 96, 92, 255 } },
    { id = "gold_mole", name = "暴富鼹鼠", path = "image/avatars/avatar_gold_mole.png",
        tip = "金币在爪，笑到最后", color = { 255, 216, 84, 255 } },
    { id = "vault_raccoon", name = "金库浣熊", path = "image/avatars/avatar_vault_raccoon.png",
        tip = "一把钥匙，专开金库", color = { 96, 208, 230, 255 } },
    { id = "scrap_fox", name = "拾荒狐狸", path = "image/avatars/avatar_scrap_fox.png",
        tip = "补丁布袋，捡漏成瘾", color = { 255, 146, 64, 255 } },
    { id = "safe_penguin", name = "保险箱企鹅", path = "image/avatars/avatar_safe_penguin.png",
        tip = "稳字当头，从不空手", color = { 140, 220, 255, 255 } },
    { id = "night_owl", name = "夜巡枭", path = "image/avatars/avatar_night_owl.png",
        tip = "夜视一开，暗处无藏", color = { 178, 150, 255, 255 } },
    { id = "iron_badger", name = "铁头獾", path = "image/avatars/avatar_iron_badger.png",
        tip = "钢盔一扣，硬闯到底", color = { 196, 208, 214, 255 } },
}

Avatars.DEFAULT_ID = "runner_rat"

--- 按 id 取头像定义；未知 id 返回 nil。
---@param id string?
---@return AvatarDefinition?
function Avatars.Get(id)
    if type(id) ~= "string" then return nil end
    for _, avatar in ipairs(Avatars.List) do
        if avatar.id == id then return avatar end
    end
    return nil
end

--- 头像图片路径；未知 id 回退到默认头像。
---@param id string?
---@return string
function Avatars.PathOf(id)
    local avatar = Avatars.Get(id) or Avatars.Get(Avatars.DEFAULT_ID)
    return avatar and avatar.path or ""
end

--- 头像强调色；未知 id 回退到默认头像颜色。
---@param id string?
---@return number[]
function Avatars.ColorOf(id)
    local avatar = Avatars.Get(id) or Avatars.Get(Avatars.DEFAULT_ID)
    return avatar and avatar.color or { 72, 225, 172, 255 }
end

return Avatars
