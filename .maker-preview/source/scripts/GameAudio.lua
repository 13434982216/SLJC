-- 保险箱与搜刮共用的音效资源；沿用 scaffold-2d 的 Start/Stop 生命周期。
local GameAudio = {}
local EFFECTS = {
    safe_unlock = { path = "audio/sfx/safe_unlock_loop.wav", gain = 0.42, looped = true },
    safe_open = { path = "audio/sfx/safe_open.wav", gain = 0.75, looped = false },
    loot_search = { path = "audio/sfx/loot_search_loop.wav", gain = 0.48, looped = true },
    loot_pickup = { path = "audio/sfx/loot_pickup.wav", gain = 0.65, looped = false },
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
        audio:RemoveSoundSource(source)
        source:Dispose()
    end
    if scene_ then scene_:RemoveAllChildren(); scene_:Dispose(); scene_ = nil end
    sounds_, sources_, loops_ = {}, {}, {}
    print("[音效] 已释放全部声源")
end

return GameAudio
