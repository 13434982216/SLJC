-- 联锁保管区：整片柜墙共用一个倒计时，每个柜门独立破解；超时后未开启的柜门全部锁死。
---@class DamLockerSession
---@field Update fun(self: DamLockerSession, dt: number)
---@field Select fun(self: DamLockerSession): string
---@field Expire fun(self: DamLockerSession): boolean
---@field IsAligned fun(self: DamLockerSession): boolean
---@field GetProgress fun(self: DamLockerSession): number
---@field modules integer[]
---@field widths number[]
---@field verified boolean[]
---@field hits integer
---@field requiredHits integer
---@field scanner number
---@field speed number
---@field active integer
---@field stage string cracking / opening / success / expired
---@field cooldown number
---@field feedbackTime number
---@field openingTime number
---@field mistakes integer
---@field feedback string

---@class DamWallSession
---@field Update fun(self: DamWallSession, dt: number)
---@field Expire fun(self: DamWallSession)
---@field GetLocker fun(self: DamWallSession, door: integer): DamLockerSession
---@field IsOpenable fun(self: DamWallSession, door: integer): boolean
---@field CountOpened fun(self: DamWallSession): integer
---@field doors integer
---@field duration number
---@field remaining number
---@field expired boolean
---@field seed number
---@field lockers table<integer, DamLockerSession>

local DamSafeGame = {}
local DamLocker = {}
DamLocker.__index = DamLocker
local DamWall = {}
DamWall.__index = DamWall

DamLocker.RequiredHits = 3
DamWall.DefaultDuration = 108
DamSafeGame.RequiredHits = DamLocker.RequiredHits
DamSafeGame.Locker = DamLocker
DamSafeGame.Wall = DamWall

---@param seed number?
---@return DamLockerSession
function DamLocker.New(seed)
    local self = setmetatable({}, DamLocker)
    self:Init(seed or 1)
    return self
end

function DamLocker:Init(seed)
    self.modules = { 1, 4, 6, 7, 10 }
    self.widths = { 0.040, 0.040, 0.023, 0.076, 0.040 }
    self.verified = { false, false, false, false, false }
    self.hits = 0
    self.requiredHits = DamLocker.RequiredHits
    self.scanner = ((seed * 37) % 100) / 100
    self.speed = 0.24
    self.active = 1
    self.stage = "cracking"
    self.cooldown = 0
    self.feedbackTime = 0
    self.openingTime = 0
    self.mistakes = 0
    self.feedback = "命中任意 3 个白色信号区即可开锁"
end

-- 信号条 [0 ------------------------------------------------ 1]
--             [白色频带]        | 扫描线 →
-- 五个频带均可命中，边界含等号；累计三个不同频带即可开锁。
-- 已同步频带不重复计数，冷却、长按与成功后输入不重复提交。
function DamLocker:GetAlignedModule()
    for i, module in ipairs(self.modules) do
        local center = (module - 0.5) / 10
        if math.abs(self.scanner - center) <= self.widths[i] / 2 then return i end
    end
    return nil
end

function DamLocker:IsAligned()
    if self.stage ~= "cracking" then return false end
    local index = self:GetAlignedModule()
    return index ~= nil and not self.verified[index]
end

function DamLocker:GetProgress()
    if self.stage == "success" or self.stage == "opening" then return 1 end
    return math.min(1, self.hits / self.requiredHits)
end

function DamLocker:BeginOpening()
    self.active = #self.modules + 1
    self.stage = "opening"
    self.openingTime = 0
    self.feedback = "3 个信号已命中，正在释放锁栓"
    print("[鹰嘴坝区保险柜] " .. self.feedback)
end

-- 超时只锁死尚未破解的柜门；已开启柜门与箱内物资不受影响。
---@return boolean
function DamLocker:Expire()
    if self.stage ~= "cracking" then return false end
    self.stage = "expired"
    self.feedback = "保管区已超时，柜门锁定"
    return true
end

function DamLocker:Update(dt)
    if type(dt) ~= "number" or dt ~= dt or dt < 0 or dt == math.huge then return end
    if self.stage == "success" or self.stage == "expired" then return end
    self.cooldown = math.max(0, self.cooldown - dt)
    self.feedbackTime = math.max(0, self.feedbackTime - dt)
    if self.stage == "cracking" then
        self.scanner = (self.scanner + self.speed * dt) % 1
        return
    end
    if self.stage == "opening" then
        self.openingTime = self.openingTime + dt
        if self.openingTime >= 0.9 then
            self.stage = "success"
            self.feedback = "保险柜已开启"
            print("[鹰嘴坝区保险柜] 柜门已释放，开放单件物资搜刮")
        end
    end
end

---@return string
function DamLocker:Select()
    if self.stage ~= "cracking" or self.cooldown > 0 then return "ignored" end
    local index = self:GetAlignedModule()
    if index and self.verified[index] then return "ignored" end
    if not index then
        self.mistakes = self.mistakes + 1
        self.cooldown, self.feedbackTime = 0.45, 0.8
        self.feedback = "信号未对齐，已命中次数保留"
        print("[鹰嘴坝区保险柜] 信号未命中，保留已同步模块和倒计时")
        return "miss"
    end
    self.verified[index] = true
    self.hits = self.hits + 1
    self.active = #self.modules + 1
    for i = 1, #self.modules do
        if not self.verified[i] then self.active = i; break end
    end
    self.cooldown, self.feedbackTime = 0.22, 0
    self.feedback = string.format("模块 [ %02d ] 已同步  ·  命中 %d / %d", self.modules[index], self.hits, self.requiredHits)
    print("[鹰嘴坝区保险柜] " .. self.feedback)
    if self.hits >= self.requiredHits then self:BeginOpening() end
    return "hit"
end

---@param seed number?
---@param doors integer
---@return DamWallSession
function DamWall.New(seed, doors)
    local self = setmetatable({}, DamWall)
    self.seed = seed or 1
    self.doors = doors or 10
    self.duration = DamWall.DefaultDuration
    self.remaining = self.duration
    self.expired = false
    self.lockers = {}
    print("[鹰嘴坝区保险柜] 保管区信号终端已连接：可开 " .. self.doors
        .. " 个柜门，共用倒计时 " .. self.duration .. " 秒，命中 3 个不同频带开启")
    return self
end

---@param door integer
---@return DamLockerSession
function DamWall:GetLocker(door)
    local locker = self.lockers[door]
    if not locker then
        locker = DamLocker.New(self.seed + door * 17)
        self.lockers[door] = locker
    end
    return locker
end

function DamWall:IsOpenable(door)
    if self.expired then return false end
    return self:GetLocker(door).stage == "cracking"
end

function DamWall:CountOpened()
    local opened = 0
    for _, locker in pairs(self.lockers) do
        if locker.stage == "success" then opened = opened + 1 end
    end
    return opened
end

function DamWall:Expire()
    if self.expired then return end
    self.expired = true
    self.remaining = 0
    local locked = 0
    for _, locker in pairs(self.lockers) do
        if locker:Expire() then locked = locked + 1 end
    end
    print("[鹰嘴坝区保险柜] 保管区倒计时归零，锁死 " .. locked .. " 个未开启柜门")
end

function DamWall:Update(dt)
    if self.expired then return end
    if type(dt) ~= "number" or dt ~= dt or dt < 0 or dt == math.huge then return end
    self.remaining = math.max(0, self.remaining - dt)
    if self.remaining <= 0 then self:Expire() end
end

return DamSafeGame
