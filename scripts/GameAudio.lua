-- 保险箱与搜刮共用的音效资源；沿用 scaffold-2d 的 Start/Stop 生命周期。
local GameAudio = {}
local EFFECTS = {
    -- 三段保险箱素材：破解期间循环、普通密码命中、最后一位密码命中。
    safe_unlock = { path = "audio/开保险音效bgm.mp3", gain = 0.42, looped = true },
    safe_select = { path = "audio/点击密码时音效.mp3", gain = 0.65, looped = false },
    safe_open = { path = "audio/选中最后一个密码时音效.mp3", gain = 0.75, looped = false },
    loot_search = { path = "audio/sfx/loot_search_loop.wav", gain = 0.48, looped = true },
    loot_pickup = { path = "audio/sfx/loot_pickup.wav", gain = 0.65, looped = false },
    -- 物资专属播报：名称能直接对应的图标物资，在搜索揭晓时播放。
    loot_rocket_fuel = { path = "audio/物资音效/火箭燃料音效.mp3", gain = 0.82, looped = false },
    loot_claudius_bust = { path = "audio/物资音效/半身像音效.mp3", gain = 0.82, looped = false },
    loot_gpu = { path = "audio/物资音效/显卡音效.mp3", gain = 0.82, looped = false },
    loot_bullion = { path = "audio/物资音效/金条音效.mp3", gain = 0.82, looped = false },
    loot_watch = { path = "audio/物资音效/劳力士.mp3", gain = 0.82, looped = false },
    loot_small_red = { path = "audio/物资音效/一格小红音效.mp3", gain = 0.82, looped = false },
    loot_four_slot_red = { path = "audio/物资音效/4格大红音效.mp3", gain = 0.82, looped = false },
    loot_six_slot_red = { path = "audio/物资音效/六格大红音效.mp3", gain = 0.82, looped = false },
    loot_small_gold = { path = "audio/物资音效/小金.mp3", gain = 0.82, looped = false },
    -- 交易行卖出结算时的金币到手声。
    coin_sell = { path = "audio/sfx/coin_sell.wav", gain = 0.55, looped = false },
    -- 经理室门禁刷卡成功的“滴”声。
    card_beep = { path = "audio/sfx/card_beep.wav", gain = 0.7, looped = false },
    -- 八哥许愿池语音：投入被拒、贬值、三档升值与被叼走。
    wish_worthless = { path = "audio/BaGe/一文不值.mp3", gain = 0.85, looped = false },
    wish_unlucky = { path = "audio/BaGe/倒霉蛋.mp3", gain = 0.85, looped = false },
    wish_congrats = { path = "audio/BaGe/恭喜发财.mp3", gain = 0.85, looped = false },
    wish_rich = { path = "audio/BaGe/发大财.mp3", gain = 0.85, looped = false },
    wish_jackpot = { path = "audio/BaGe/咕咕嘎嘎-发财咯.mp3", gain = 0.85, looped = false },
    wish_wait = { path = "audio/BaGe/等我回来.mp3", gain = 0.85, looped = false },
}

-- 纯 UI 游戏也需保活声音场景，不能只保留节点而让局部 Scene 被回收。
---@type Scene?
local scene_ = nil
---@type table<string, Sound>
local sounds_ = {}
---@type table<string, SoundSource>
local sources_ = {}
---@type table<string, boolean>
local loops_ = {}
local generation_ = 0

local Catalog = require("LootCatalog")

---@type table<string, string>
local LOOT_GRADE_BY_ITEM = {}
for _, item in ipairs(Catalog.Items) do LOOT_GRADE_BY_ITEM[item.id] = item.grade end
for _, item in ipairs(Catalog.SupplyItems) do LOOT_GRADE_BY_ITEM[item.id] = item.grade end

---@type table<string, string>
local LOOT_EFFECT_BY_ITEM = {
    red_rocket_fuel = "loot_rocket_fuel",
    red_claudius_bust = "loot_claudius_bust",
    red_gpu = "loot_gpu",
    gold_bullion = "loot_bullion",
    gold_luxury_watch = "loot_watch",
}

---@param itemId string
---@param gridWidth number
---@param gridHeight number
---@return string?
function GameAudio.GetLootEffect(itemId, gridWidth, gridHeight)
    local grade = LOOT_GRADE_BY_ITEM[itemId] or (itemId == "gold" and "gold") or itemId:match("^([^_]+)_")
    local named = LOOT_EFFECT_BY_ITEM[itemId]
    if named ~= nil and grade == "red" then return named end
    if grade == "gold" then return "loot_small_gold" end
    local area = gridWidth * gridHeight
    if area == 1 and grade == "red" then return "loot_small_red" end
    if area == 4 and grade == "red" then return "loot_four_slot_red" end
    if area == 6 and grade == "red" then return "loot_six_slot_red" end
    return nil
end

function GameAudio.PlayLoot(itemId, gridWidth, gridHeight, volume)
    local effect = GameAudio.GetLootEffect(itemId, gridWidth, gridHeight)
    return effect and GameAudio.Play(effect, volume) or false
end

function GameAudio.Start()
    if scene_ then return end
    scene_ = Scene()
    generation_ = generation_ + 1
    local token = generation_
    for name, effect in pairs(EFFECTS) do
        local node = scene_:CreateChild("SFX_" .. name)
        local source = node:CreateComponent("SoundSource")
        source:SetSoundType(SOUND_EFFECT)
        sources_[name], loops_[name] = source, false
        -- 音频属于 DWP 媒体，必须等真实资源，不能把两秒静音占位当成加载成功。
        cache:GetResourceAsync("Sound", effect.path, function(resource)
            if generation_ ~= token or not scene_ then return end
            local sound = resource --[[@as Sound?]]
            if sound and sound:GetLength() > 0 then
                sound:SetLooped(effect.looped)
                sounds_[name] = sound
                if loops_[name] then source:Play(sound, 0, effect.gain) end
                print(string.format("[音效] 已加载 %s，%.2f 秒，%.0f Hz，循环 %s",
                    name, sound:GetLength(), sound:GetFrequency(), tostring(effect.looped)))
            else
                print("[音效] 加载失败，跳过播放：" .. effect.path)
            end
        end)
    end
end

-- 同一音效复用一个声源，连续操作不无限叠加；每次明确恢复素材采样率。
---@param name string
---@param volume number? 相对于该音效默认音量的倍率
---@return boolean
function GameAudio.Play(name, volume)
    local effect, sound, source = EFFECTS[name], sounds_[name], sources_[name]
    if not effect or effect.looped or not sound or not source then return false end
    local gain = effect.gain * math.max(0, math.min(1, volume or 1))
    source:Play(sound, 0, gain)
    print("[音效] 播放 " .. name)
    return true
end

-- 调用方可逐帧同步，但只有启停变化才操作声源，避免每帧重播循环开头。
---@param name string
---@param enabled boolean
function GameAudio.SetLoop(name, enabled)
    local effect, sound, source = EFFECTS[name], sounds_[name], sources_[name]
    if not effect or not effect.looped or not source or loops_[name] == enabled then return end
    loops_[name] = enabled
    if not sound then return end
    if enabled then source:Play(sound, 0, effect.gain) else source:Stop() end
    print("[音效] " .. (enabled and "开始循环 " or "停止循环 ") .. name)
end

function GameAudio.Stop()
    generation_ = generation_ + 1
    for _, source in pairs(sources_) do
        source:StopImmediate()
        source:Dispose()
    end
    if scene_ then scene_:RemoveAllChildren(); scene_:Dispose(); scene_ = nil end
    sounds_, sources_, loops_ = {}, {}, {}
    print("[音效] 已释放全部声源")
end

return GameAudio
