-- 临时探针（不参与正式构建）：验证改昵称后，紧接着读取财富榜也能拿到新昵称。
local V = _G["V"]
local Service = require("LeaderboardService")
local NicknameService = require("NicknameService")

local finished = false

local function Finish(reason)
    if finished then return end
    finished = true
    print("[昵称榜单探针] 结束：" .. tostring(reason))
    V.finish()
end

local function Ready()
    return clientCloud ~= nil and tostring(clientCloud.userId or "0") ~= "0"
end

local function SelfEntry(entries)
    for _, entry in ipairs(entries) do
        if entry.isMe then return entry end
    end
    return nil
end

local function FetchAndCheck(expected, label, onDone)
    Service.Fetch(function(result)
        local me = SelfEntry(result.entries)
        if not me then
            print("[昵称榜单探针] " .. label .. "：自己不在前 30 名（total=" .. tostring(result.total) .. "）")
        else
            print(string.format("[昵称榜单探针] %s：榜单显示=%s 期望=%s", label, me.nickname, expected))
            V.assert(me.nickname == expected, label .. " 榜单昵称未更新")
        end
        if onDone then onDone() end
    end, function(reason)
        print("[昵称榜单探针] " .. label .. "：读取失败 " .. tostring(reason))
        if onDone then onDone() end
    end)
end

local function Step3()
    -- 模拟界面：保存成功后立刻刷新榜单（此时云端写入大概率还没回包）。
    NicknameService.Set("榜单新名")
    FetchAndCheck("榜单新名", "改名后立即刷新")
end

local function Step2()
    FetchAndCheck("榜单旧名", "改名前", function()
        V.atFrame(420, Step3)
    end)
end

local function Step1()
    if not Ready() then
        V.atFrame(420, Step1)
        return
    end
    NicknameService.Set("榜单旧名")
    -- 等余额与昵称的云写入落库，再开始断言。
    V.atFrame(300, Step2)
end

V.atFrame(240, Step1)

V.atFrame(900, function()
    if not finished then Finish("兜底超时") end
end)
