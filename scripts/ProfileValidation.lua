-- 仅通过 -validate-test 运行：校验头像目录与玩家档案（战绩 / 头像 / 存档往返）。
-- 运行前备份 player_profile.json，结束后原样恢复，不污染玩家数据。
local Avatars = require("AvatarCatalog")
local Frames = require("AvatarFrameCatalog")
local ProfileService = require("ProfileService")

---@type { atFrame: fun(frame: integer, callback: function), finish: fun(), assert: fun(value: any, message: string?) }
local V = _G["V"]
local SAVE_PATH = "player_profile.json"

local backup_ = nil
if fileSystem:FileExists(SAVE_PATH) then
    local file = File(SAVE_PATH, FILE_READ)
    if file and file:IsOpen() then
        backup_ = file:ReadString()
        file:Dispose()
    end
end

local function RestoreSave()
    if backup_ then
        local file = File(SAVE_PATH, FILE_WRITE)
        if file and file:IsOpen() then
            file:WriteString(backup_)
            file:Dispose()
        end
    else
        fileSystem:Delete(SAVE_PATH)
    end
    ProfileService.Start()
end

local function Run()
    -- 头像目录：8 个唯一头像，路径与颜色可用，未知 id 回退默认。
    V.assert(#Avatars.List == 8, "应恰好提供 8 个头像")
    local seen = {}
    for _, avatar in ipairs(Avatars.List) do
        V.assert(not seen[avatar.id], "头像 id 不能重复：" .. tostring(avatar.id))
        seen[avatar.id] = true
        V.assert(type(avatar.path) == "string" and avatar.path ~= "", "头像缺少图片路径")
        V.assert(type(avatar.name) == "string" and avatar.name ~= "", "头像缺少名称")
        V.assert(type(avatar.color) == "table", "头像缺少强调色")
    end
    V.assert(Avatars.Get("unknown") == nil, "未知头像 id 应返回 nil")
    V.assert(Avatars.PathOf("unknown") == Avatars.PathOf(Avatars.DEFAULT_ID), "未知 id 应回退默认头像")
    V.assert(Avatars.Get("gold_mole") ~= nil, "暴富鼹鼠应存在")

    -- 从空档案开始，避免受玩家真实战绩影响。
    if fileSystem:FileExists(SAVE_PATH) then fileSystem:Delete(SAVE_PATH) end
    ProfileService.Start()
    local stats = ProfileService.GetStats()
    V.assert(stats.runs == 0 and stats.success == 0, "空档案应从 0 局开始")
    V.assert(#ProfileService.GetRecords() == 0, "空档案不应有战绩记录")

    -- 头像选择：非法 id 被拒绝，合法 id 落盘。
    V.assert(ProfileService.SetAvatar("gold_mole") == true, "合法头像应可保存")
    V.assert(ProfileService.GetAvatar() == "gold_mole", "头像应立即生效")
    V.assert(ProfileService.SetAvatar("not_exists") == false, "未知头像应被拒绝")
    V.assert(ProfileService.GetAvatar() == "gold_mole", "拒绝后头像不应变化")

    -- 会员头像框：目录唯一、默认无框、看一次广告周租 7 天、可续租、到期回收。
    V.assert(Frames.Get(Frames.DEFAULT_ID) ~= nil, "默认头像框应存在")
    V.assert(ProfileService.GetFrame() == Frames.DEFAULT_ID, "新档案应默认无框")
    V.assert(#Frames.List >= 7, "应提供至少 6 个会员头像框")
    local frameSeen = {}
    for _, frame in ipairs(Frames.List) do
        V.assert(not frameSeen[frame.id], "头像框 id 不能重复：" .. tostring(frame.id))
        frameSeen[frame.id] = true
        V.assert(type(frame.name) == "string" and frame.name ~= "", "头像框缺少名称")
        V.assert(type(frame.color) == "table", "头像框缺少强调色")
        V.assert(type(frame.adViews) == "number" and frame.adViews >= 0, "头像框广告次数非法")
        V.assert(type(frame.rentDays) == "number" and frame.rentDays >= 0, "头像框租期非法")
        if frame.id ~= Frames.DEFAULT_ID then
            V.assert(frame.path ~= "", "装饰头像框缺少图片路径")
            V.assert(frame.rentDays > 0, "会员头像框缺少租期")
        end
    end
    V.assert(Frames.Get("unknown_frame") == nil, "未知头像框 id 应返回 nil")
    local targetFrame = "gold_gear"
    V.assert(ProfileService.IsFrameUnlocked(targetFrame) == false, "未开通的会员框不应可用")
    V.assert(ProfileService.GetFrameRemainingDays(targetFrame) == 0, "未开通时剩余天数应为 0")
    V.assert(ProfileService.SetFrame(targetFrame) == false, "未开通的会员框应拒绝装备")
    V.assert(ProfileService.GetFrame() == Frames.DEFAULT_ID, "拒绝后不应改变头像框")
    local watched, watchMessage = ProfileService.WatchFrameAd(targetFrame)
    V.assert(watched == true, "看广告后应开通会员头像框：" .. tostring(watchMessage))
    V.assert(ProfileService.IsFrameUnlocked(targetFrame) == true, "广告后应处于会员有效期")
    V.assert(ProfileService.GetFrameRemainingDays(targetFrame) >= 6, "开通后应剩余约 7 天")
    V.assert(ProfileService.GetFrame() == targetFrame, "开通后应自动装备")
    local beforeRenew = ProfileService.GetFrameRemainingSeconds(targetFrame)
    V.assert(ProfileService.WatchFrameAd(targetFrame) == true, "重复观看应可续租")
    V.assert(ProfileService.GetFrameRemainingSeconds(targetFrame) >= beforeRenew + 6 * 86400,
        "续租后剩余时间应增加约 7 天")
    ProfileService.Stop()
    ProfileService.Start()
    V.assert(ProfileService.GetFrame() == targetFrame, "会员头像框应随存档恢复")
    V.assert(ProfileService.IsFrameUnlocked(targetFrame) == true, "重启后会员应继续有效")
    V.assert(ProfileService.SetFrame(Frames.DEFAULT_ID) == true, "应可取消头像框")
    V.assert(ProfileService.GetFrame() == Frames.DEFAULT_ID, "取消后应回到无框")
    V.assert(ProfileService.SetFrame(targetFrame) == true, "有效期内的框应可再次装备")

    -- 战绩：成功 / 丢包 / 失败三种结算各记一次。
    ProfileService.RecordRun({ map = "鹰嘴坝区", mode = "机密", total = 1000, cash = 400,
        materialValue = 600, opened = 2, elapsed = 100 })
    ProfileService.RecordRun({ map = "碧流能源站", mode = "普通", dropped = true, total = 500,
        cash = 0, materialValue = 500, lostValue = 100, opened = 1, elapsed = 80 })
    ProfileService.RecordRun({ map = "苍穹发射场", mode = "普通", failed = true, lostValue = 300,
        total = 0, opened = 1, elapsed = 240 })
    stats = ProfileService.GetStats()
    V.assert(stats.runs == 3, "完成行动应累计 3 局")
    V.assert(stats.success == 2 and stats.drop == 1 and stats.fail == 1, "成功/丢包/失败计数应正确")
    V.assert(stats.totalEarned == 1500, "累计收益只统计成功撤离")
    V.assert(stats.totalCash == 400 and stats.totalLoot == 1100, "现金与物资收益应分别累计")
    V.assert(stats.bestRun == 1000, "最佳单局应取最高收益")
    V.assert(stats.opened == 4, "保险箱开启数应累计")
    V.assert(math.abs(ProfileService.GetSuccessRate() - 66.6667) < 0.01, "成功率应按成功/总局数计算")
    local records = ProfileService.GetRecords()
    V.assert(#records == 3, "应有 3 条战绩记录")
    V.assert(records[1].result == "fail", "最新一条应排在最前")
    V.assert(records[2].result == "drop" and records[2].total == 500, "丢包记录收益应为保留价值")
    V.assert(records[1].lost == 300, "失败记录应保留丢失价值")

    -- 存档往返：等级（局数）与头像都应保留。
    ProfileService.Stop()
    ProfileService.Start()
    stats = ProfileService.GetStats()
    V.assert(stats.runs == 3, "重启后完成局数应保留")
    V.assert(ProfileService.GetAvatar() == "gold_mole", "重启后头像应保留")
    V.assert(ProfileService.GetStats().totalEarned == 1500, "重启后累计收益应保留")

    -- 公开档案：快照可被序列化结构直接解析，脏数据被安全清洗。
    local public = ProfileService.GetPublicSnapshot()
    V.assert(public.stats.runs == 3 and public.stats.totalEarned == 1500, "公开档案应包含战绩统计")
    V.assert(#public.records == 3 and public.records[1].result == "fail", "公开档案应包含最近战绩")
    local parsed = ProfileService.ParsePublic(public)
    V.assert(parsed ~= nil, "公开档案应可解析")
    if parsed then
        V.assert(parsed.stats.runs == 3 and parsed.stats.bestRun == 1000, "解析后统计应保持一致")
        V.assert(#parsed.records == 3 and parsed.records[2].result == "drop", "解析后记录应保持一致")
        V.assert(parsed.vaultValue == public.vaultValue, "解析后藏宝阁估值应保持一致")
    end
    V.assert(ProfileService.ParsePublic("bad") == nil, "非表结构应被拒绝")
    local encoded = cjson.encode(public)
    local decoded = ProfileService.ParsePublic(encoded)
    V.assert(decoded ~= nil and decoded.stats.runs == 3, "JSON 字符串形式的公开档案应可解析")
    local dirty = ProfileService.ParsePublic({ stats = { runs = -1, success = "x" },
        records = { { map = 1, mode = "普通", result = "success" } }, vaultValue = "x" })
    V.assert(dirty ~= nil and dirty.stats.runs == 0 and #dirty.records == 0,
        "脏字段应被清洗为 0 / 丢弃")
    local empty = ProfileService.EmptyPublic()
    V.assert(empty.stats.runs == 0 and #empty.records == 0, "空公开档案应为零战绩")

    -- 记录上限：超过 12 局只保留最近 12 条。
    for i = 1, 14 do
        ProfileService.RecordRun({ map = "测试区", mode = "普通", total = i, cash = i,
            materialValue = 0, opened = 0, elapsed = 10 })
    end
    records = ProfileService.GetRecords()
    V.assert(#records == 12, "战绩记录应最多保留 12 条")
    V.assert(records[1].total == 14, "记录应按时间倒序保留最新一条")

    local function WriteSave(data)
        local file = File(SAVE_PATH, FILE_WRITE)
        V.assert(file ~= nil and file:IsOpen(), "应可写入测试存档")
        file:WriteString(cjson.encode(data))
        file:Dispose()
    end

    -- 到期回收：已过期的会员框在重启后应自动回到无框。
    ProfileService.Stop()
    WriteSave({ version = 3, avatar = "gold_mole", frame = targetFrame,
        frameExpiry = { [targetFrame] = 1 }, stats = {}, records = {} })
    ProfileService.Start()
    V.assert(ProfileService.GetFrame() == Frames.DEFAULT_ID, "到期会员框应自动回到无框")
    V.assert(ProfileService.IsFrameUnlocked(targetFrame) == false, "到期会员框不应再可用")

    -- 旧存档迁移：旧的永久解锁应转成从当前时间起 7 天会员。
    ProfileService.Stop()
    WriteSave({ version = 2, avatar = "gold_mole", frame = targetFrame,
        frameProgress = { [targetFrame] = 1 }, stats = {}, records = {} })
    ProfileService.Start()
    V.assert(ProfileService.IsFrameUnlocked(targetFrame) == true, "旧永久解锁应迁移为会员")
    V.assert(ProfileService.GetFrameRemainingDays(targetFrame) >= 6, "迁移后应剩余约 7 天")

    print("[玩家档案自检] 头像与战绩数据全部通过")
end

V.atFrame(30, function()
    local ok, reason = pcall(Run)
    RestoreSave()
    if not ok then error(reason) end
    V.finish()
end)
