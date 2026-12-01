-- 仅供 -validate-test 使用；隔离库存，不发送广告、不写玩家存档。
local UI = require("urhox-libs/UI")
local Audio = require("GameAudio")
local Lock = require("LockGame")
local Inventory = require("TradeInventory")
local Session = require("ActionSession")
local Loot = require("LootUI")
local Dam = require("DamSafeUI")
local Deployment = require("DeploymentUI")
local Preloader = require("ResourcePreloader")
local Catalog = require("LootCatalog")
local Service = require("SafeCaseService")
---@type {atFrame: fun(frame: integer, callback: function), finish: fun(), assert: fun(value: any, message: string?)}
local V = _G["V"]
local Check = V.assert
local saved = Inventory:GetSnapshot()
local storage = Inventory.storageEnabled
local originalPlay = Audio.Play
local originalPlayLoot = Audio.PlayLoot
local calls = { safe_open = 0, safe_select = 0, loot_pickup = 0 }
local lootCalls = {}
local firstPosition = 0

local function Source(name)
    for _, source in ipairs(audio:GetSoundSources()) do
        if source.node.name == "SFX_" .. name then return source end
    end
    error("没有声源：" .. name)
end

local function CheckPlaying(name, expected, message)
    if audio:IsInitialized() then Check(Source(name):IsPlaying() == expected, message) end
end

local function Run()
    if audio:IsInitialized() and audio:IsPlaying() then
        Check(Source("safe_unlock"):GetTimePosition() > firstPosition, "循环声源播放位置真实推进")
    else
        print("[音效验证] 当前运行时没有可用音频输出，跳过混音状态断言")
    end
    Audio.SetLoop("safe_unlock", false)
    CheckPlaying("safe_unlock", false, "循环停止后声源不再播放")
    Service.Stop()
    Inventory.storageEnabled = false
    local fresh = Inventory.New(123456)
    fresh.counts.pack_field = 1
    fresh.equipped.backpack = "pack_field"
    Check(Inventory:Restore(fresh:GetSnapshot()), "测试库存已隔离")
    Audio.Play = function(name, volume)
        local ok = originalPlay(name, volume)
        if ok then calls[name] = (calls[name] or 0) + 1 end
        return ok
    end
    local wrappedPlayLoot = Audio.PlayLoot
    Audio.PlayLoot = function(itemId, gridWidth, gridHeight, volume)
        local effect = Audio.GetLootEffect(itemId, gridWidth, gridHeight)
        if effect then lootCalls[effect] = (lootCalls[effect] or 0) + 1 end
        return wrappedPlayLoot(itemId, gridWidth, gridHeight, volume)
    end
    Deployment.Hide()
    Session.Begin("鹰嘴坝区", "普通", 12345)

    local originalNew = Lock.New
    local normal = Lock.New()
    Lock.New = function() return normal end
    ShowSafePreview(1)
    OpenSafe()
    Lock.New = originalNew
    Check(Lock.RequiredHits == 4 and #normal.columns == 4, "大保险箱生成四位密码")
    local board = UI.GetRoot():FindById("cipherBoard")
    assert(board, "普通保险箱字符面板缺失")
    Check(#board:GetChildren()[2]:GetChildren() == 4, "大保险箱界面显示四列密码")
    CheckPlaying("safe_unlock", true, "普通保险箱破解启动循环")
    CloseSafe()
    CheckPlaying("safe_unlock", false, "关闭普通破解立即停音")
    OpenSafe()
    local data = VariantMap()
    data["TimeStep"] = Variant(41.0)
    HandleUpdate("Update", data --[[@as UpdateEventData]])
    CheckPlaying("safe_unlock", false, "普通破解超时停止循环")
    Check(calls.safe_open == 0, "失败不播放开箱成功音")
    RetrySafe()
    CheckPlaying("safe_unlock", true, "重试恢复开锁循环")
    local columns = normal.columns
    for index = 1, 4 do
        local column = columns[index]
        column.phase = column.target - 1
        normal.cooldown = 0
        SelectPassword()
        Check(column.locked, "大保险箱密码列正确锁定")
        if index == 3 then
            Check(normal.stage == "cracking" and normal.active == 4 and not Loot.IsVisible(), "第三次命中仍须破解第四位")
            Check(calls.safe_open == 0, "前三位命中不播放开保险高潮声")
        end
    end
    Check(calls.safe_select == 3 and calls.safe_open == 1, "普通保险箱前三位播放点击声，最后一位播放高潮声")
    Check(normal.stage == "opening" and not Loot.IsVisible(), "第四次命中才释放锁栓")
    data["TimeStep"] = Variant(1.0)
    HandleUpdate("Update", data --[[@as UpdateEventData]])
    Check(normal.stage == "success" and Loot.IsVisible(), "四位破解完成后才能搜刮")
    Check(calls.safe_open == 1, "开门完成不重复播放高潮音效")
    CloseSafe()
    OpenSafe()
    Check(calls.safe_open == 1, "重开已破解的大保险箱不重复播成功音")
    CloseSafe()
    ReturnToActionMap()
    local openedBeforeWall = calls.safe_open

    Check(Dam.Show(27) and Dam.OpenDoor(21), "柜墙终端已打开")
    CheckPlaying("safe_unlock", true, "柜墙开锁启动循环")
    local locker = Dam.GetState() --[[@as DamLockerSession?]]
    assert(locker, "柜墙状态缺失")
    for _, center in ipairs({ 0.05, 0.35, 0.55 }) do
        locker.scanner = center
        locker.cooldown = 0
        Check(Dam.Select() == "hit", "柜墙命中不同频带")
    end
    Dam.Update(0.9)
    Check(calls.safe_open == openedBeforeWall + 1 and calls.safe_select == 5, "柜墙三次命中播放点击声，最后一次播放高潮音")
    CheckPlaying("safe_open", true, "最后密码高潮音正在播放")
    CheckPlaying("safe_unlock", false, "解锁成功停止开锁循环")
    Loot.Close()
    Check(Dam.OpenDoor(21), "已开柜门可重新搜刮")
    Check(calls.safe_open == openedBeforeWall + 1, "重开已解锁柜门不重复播成功音")
    Loot.Hide()
    Dam.Hide()

    local container = Session.GetLoot(5)
    assert(container, "测试容器缺失")
    container.entries = {
        { token = "audio_test1", id = "gold_ssd", column = 1, row = 1, width = 1, height = 1,
            found = false, taken = false, searchProgress = 0 },
        { token = "audio_test2", id = "gold_ssd", column = 2, row = 1, width = 1, height = 1,
            found = false, taken = false, searchProgress = 0 },
    }
    Check(Loot.Show(5), "物资容器已打开")
    CheckPlaying("loot_search", true, "搜索启动真实翻找声源")
    Loot.HandleKey(KEY_SPACE)
    CheckPlaying("loot_search", false, "暂停搜索立即停音")
    Loot.ToggleSearch()
    CheckPlaying("loot_search", true, "继续搜索恢复音效")
    local before = calls.loot_pickup
    Loot.Update(10)
    Check(calls.loot_pickup == before + 1, "发现一件物资播放轻量反馈")
    Check(lootCalls.loot_small_gold == 1, "发现一格金色物资播放专属音效")
    for _, list in ipairs({ Catalog.Items, Catalog.SupplyItems }) do
        for _, item in ipairs(list) do
            if item.grade == "gold" then
                Check(Audio.GetLootEffect(item.id, item.gridWidth, item.gridHeight) == "loot_small_gold",
                    "所有金色物资统一播放小金音效：" .. item.id)
            end
        end
    end
    Check(Audio.GetLootEffect("gold", 2, 1) == "loot_small_gold", "旧版金条兼容音效使用小金")
    Check(Audio.GetLootEffect("gold_bullion", 1, 2) == "loot_bullion", "红色万足金条播放金条专属音效")
    Check(Audio.GetLootEffect("gold_luxury_watch", 1, 1) == "loot_watch", "红色劳力士播放专属音效")
    Check(Audio.GetLootEffect("red_rocket_fuel", 3, 4) == "loot_rocket_fuel", "火箭燃料映射到专属音效")
    Loot.Update(10)
    CheckPlaying("loot_search", false, "搜索全部完成立即停音")
    before = calls.loot_pickup
    Check(Loot.Take("audio_test1", "backpack"), "成功收取测试物资")
    Check(calls.loot_pickup == before + 1, "真实入包只播放一次反馈")
    CheckPlaying("loot_pickup", true, "物资入包反馈声源正在播放")
    Check(not Session.TakeLoot(5, "audio_test1", "backpack"), "拒绝重复收取")
    Check(calls.loot_pickup == before + 1, "收取失败不播放成功反馈")
    Loot.Close()
    CheckPlaying("loot_search", false, "关闭搜刮停止循环")
    Check(Loot.ShowInventory(), "随身背包已打开")
    CheckPlaying("loot_search", false, "单独翻背包不启动搜索音")
    Loot.Hide()
    Audio.Stop()
    for _, source in ipairs(audio:GetSoundSources()) do
        Check(string.sub(source.node.name, 1, 4) ~= "SFX_", "退出释放音效声源")
    end
end

local started_ = false
local function Wait(frame)
    V.atFrame(frame, function()
        if not Preloader.IsReady() then
            if frame >= 1400 then
                V.assert(false, string.format("资源预热未完成：%s", Preloader.GetStatus().state))
                V.finish()
                return
            end
            Wait(frame + 50)
            return
        end
        if started_ then return end
        started_ = true
        for _, pair in ipairs({
            { "audio/开保险音效bgm.mp3", 3.761625 },
            { "audio/点击密码时音效.mp3", 0.417958 },
            { "audio/选中最后一个密码时音效.mp3", 1.828542 },
            { "audio/sfx/loot_search_loop.wav", 3 }, { "audio/sfx/loot_pickup.wav", 0.6 },
        }) do
            local sound = cache:GetResource("Sound", pair[1])
            Check(sound ~= nil and math.abs(sound:GetLength() - pair[2]) < 0.01, "加载真实音频而非静音占位：" .. pair[1])
        end
        Audio.SetLoop("safe_unlock", true)
        firstPosition = Source("safe_unlock"):GetTimePosition()
        V.atFrame(frame + 8, function()
            local ok, reason = pcall(Run)
            Audio.Play = originalPlay
            Audio.PlayLoot = originalPlayLoot
            Loot.Hide()
            Dam.Hide()
            CloseSafe()
            if Session.IsActive() then Session.Extract() end
            Inventory:Restore(saved)
            Inventory.storageEnabled = storage
            Audio.Stop()
            if not ok then error(reason) end
            print("[音效验证] 资源、播放推进、开箱防重、搜刮暂停与入包反馈验证完成")
            V.finish()
        end)
    end)
end
Wait(250)
