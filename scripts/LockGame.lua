-- 保险箱破解状态：滚动、命中判定与界面使用同一份字符相位。
local LockGame = {}
LockGame.__index = LockGame
LockGame.RequiredHits = 4

---@class SafeColumn
---@field phase number
---@field speed number
---@field target integer
---@field locked boolean
---@field glyphs string[]

---@class LockSession
---@field Update fun(self: LockSession, dt: number)
---@field Select fun(self: LockSession): string
---@field Reset fun(self: LockSession)
---@field IsAligned fun(self: LockSession): boolean
---@field GetPassword fun(self: LockSession): string
---@field columns SafeColumn[]
---@field active integer
---@field stage string
---@field remaining number
---@field mistakes integer
---@field totalMistakes integer 本局累计失误，跨重试不清零，供成就判定
---@field cooldown number
---@field openingTime number
---@field feedback string
---@field collected boolean
---@field duration number
---@field maxMistakes integer
---@field tolerance number

local SYMBOLS = "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ@#$%&+"

---@return LockSession
function LockGame.New()
    local self = setmetatable({}, LockGame)
    self:Init()
    return self
end

function LockGame:Init()
    self.columns = {}
    self.active = 1
    self.stage = "cracking"
    self.duration = 40
    self.remaining = self.duration
    self.mistakes = 0
    self.totalMistakes = 0
    self.maxMistakes = 3
    self.tolerance = 0.42
    self.cooldown = 0
    self.openingTime = 0
    self.feedback = "等待绿色字符进入中央判定框"
    self.collected = false
    self:Reset()
end

function LockGame:Reset()
    self.columns = {}
    self.active = 1
    self.stage = "cracking"
    self.remaining = self.duration
    self.mistakes = 0
    self.cooldown = 0
    self.openingTime = 0
    self.feedback = "等待绿色字符进入中央判定框"
    self.collected = false
    for i = 1, LockGame.RequiredHits do
        local glyphs = {}
        for j = 1, 12 do
            local index = math.random(1, #SYMBOLS)
            glyphs[j] = string.sub(SYMBOLS, index, index)
        end
        local target = math.random(1, 12)
        self.columns[i] = {
            glyphs = glyphs,
            target = target,
            -- 相位减小时字符向下滚动；目标从中央线上方进入，速度单位为行/秒。
            phase = (target - 1 + math.random(3, 7)) % 12,
            speed = 3.3 + (i - 1) * 0.44,
            locked = false,
        }
    end
    print(string.format("[保险箱] 新密码生成：%d 列向下滚动，命中 %d 次开启，限时 %.0f 秒，允许 %d 次失误",
        LockGame.RequiredHits, LockGame.RequiredHits, self.duration, self.maxMistakes))
end

-- 判定设计（以字符行高为单位）：
--        绿色字符中心
--               ↓
--   ┌───────────────┐
--   │ 中央线 ±0.42行 │  仅当前列可锁定，其余列不受点击影响。
--   └───────────────┘
-- 循环首尾以最短距离计算；等于边界算命中。
-- 长按键重复、冷却期连点、失败后输入，都不会重复提交。
function LockGame:IsAligned()
    if self.stage ~= "cracking" or self.active > #self.columns then
        return false
    end
    local column = self.columns[self.active]
    local count = #column.glyphs
    local distance = (column.phase - (column.target - 1) + count / 2) % count - count / 2
    return math.abs(distance) <= self.tolerance
end

---@param dt number
function LockGame:Update(dt)
    if self.stage == "opening" then
        self.openingTime = self.openingTime + dt
        if self.openingTime >= 0.9 then
            self.stage = "success"
            self.feedback = "验证通过，保险箱已开启"
            print("[保险箱] 锁栓释放，开箱成功")
        end
        return
    end
    if self.stage ~= "cracking" then return end
    self.cooldown = math.max(0, self.cooldown - dt)
    self.remaining = math.max(0, self.remaining - dt)
    if self.remaining <= 0 then
        self.stage = "failed"
        self.feedback = "解码超时，请重新破解"
        print("[保险箱] 破解失败：超时")
        return
    end
    for _, column in ipairs(self.columns) do
        if not column.locked then
            column.phase = (column.phase - column.speed * dt) % #column.glyphs
        end
    end
end

---@return string
function LockGame:Select()
    if self.stage ~= "cracking" or self.cooldown > 0 then return "ignored" end
    if self:IsAligned() then
        local column = self.columns[self.active]
        column.locked = true
        column.phase = column.target - 1
        self.active = self.active + 1
        self.cooldown = 0.26
        self.feedback = string.format("密码已锁定  %d / %d", self.active - 1, LockGame.RequiredHits)
        print("[保险箱] 命中第 " .. tostring(self.active - 1) .. " 列")
        if self.active > #self.columns then
            self.stage = "opening"
            self.openingTime = 0
            self.feedback = "密码验证通过，正在释放锁栓…"
        end
        return "hit"
    end
    self.mistakes = self.mistakes + 1
    self.totalMistakes = self.totalMistakes + 1
    self.cooldown = 0.65
    self.remaining = math.max(0, self.remaining - 2)
    self.feedback = "未对准绿色字符，解码时间 -2 秒"
    print("[保险箱] 未命中，失误 " .. tostring(self.mistakes) .. "/3")
    if self.mistakes >= self.maxMistakes or self.remaining <= 0 then
        self.stage = "failed"
        self.feedback = self.mistakes >= self.maxMistakes and "连续失误，解码连接已中断" or "解码超时，请重新破解"
        print("[保险箱] 破解失败：" .. self.feedback)
    end
    return "miss"
end

function LockGame:GetPassword()
    local code = {}
    for i, column in ipairs(self.columns) do
        code[i] = column.locked and column.glyphs[column.target] or "_"
    end
    return table.concat(code, " ")
end

return LockGame
