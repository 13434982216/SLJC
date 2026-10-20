-- 临时探针（不参与正式构建）：确认 GetRankList 的附加字段对 Set/SetInt 的返回位置。
local V = _G["V"]

local BAL_KEY = "probe_balance_v1"
local NICK_KEY = "probe_nick_v1"
local INT_KEY = "probe_extra_int_v1"

local finished = false

local function Finish(reason)
    if finished then return end
    finished = true
    print("[排行探针] 结束：" .. tostring(reason))
    V.finish()
end

local function Ready()
    return clientCloud ~= nil and tostring(clientCloud.userId or "0") ~= "0"
end

local function DumpItem(item)
    local iscores = {}
    for k, v in pairs(item.iscore or {}) do
        iscores[#iscores + 1] = tostring(k) .. "=" .. tostring(v)
    end
    table.sort(iscores)
    local scores = {}
    for k, v in pairs(item.score or {}) do
        scores[#scores + 1] = tostring(k) .. "=" .. tostring(v)
    end
    table.sort(scores)
    print(string.format("[排行探针] uid=%s iscore={%s} score={%s}", tostring(item.userId),
        table.concat(iscores, ","), table.concat(scores, ",")))
end

local function ReadRank()
    clientCloud:GetRankList(BAL_KEY, 0, 30, {
        ok = function(list)
            print("[排行探针] 榜单条目数=" .. tostring(#list))
            for _, item in ipairs(list) do DumpItem(item) end
            clientCloud:BatchSet()
                :Delete(BAL_KEY)
                :Delete(NICK_KEY)
                :Delete(INT_KEY)
                :Save("rank probe cleanup", {
                    ok = function() Finish("已清理探针数据") end,
                    error = function(code, reason)
                        Finish("清理失败 " .. tostring(code) .. " " .. tostring(reason))
                    end,
                })
        end,
        error = function(code, reason)
            Finish("读取失败 " .. tostring(code) .. " " .. tostring(reason))
        end,
        timeout = function() Finish("读取超时") end,
    }, NICK_KEY, INT_KEY)
end

local function WriteThenRead()
    clientCloud:BatchSet()
        :Set(NICK_KEY, "探针昵称甲")
        :SetInt(BAL_KEY, 987654)
        :SetInt(INT_KEY, 42)
        :Save("rank probe write", {
            ok = function()
                print("[排行探针] 写入完成，等待榜单刷新")
                V.atFrame(480, function()
                    if not finished then ReadRank() end
                end)
            end,
            error = function(code, reason)
                Finish("写入失败 " .. tostring(code) .. " " .. tostring(reason))
            end,
            timeout = function() Finish("写入超时") end,
        })
end

local function TryStart()
    if not Ready() then
        print("[排行探针] 云变量尚未就绪，稍后重试")
        V.atFrame(600, TryStart)
        return
    end
    print("[排行探针] 云变量就绪，userId=" .. tostring(clientCloud.userId))
    WriteThenRead()
end

V.atFrame(120, TryStart)

-- 兜底：网络异常时也要结束，避免验证超时。
V.atFrame(1500, function()
    if not finished then Finish("兜底超时") end
end)
