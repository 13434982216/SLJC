-- 电脑终端解密：标准数字摩斯码，逐位验证与自动解锁共用一个本局状态。
local MorseGame = {}
MorseGame.__index = MorseGame

MorseGame.Codes = { ["0"] = "-----", ["1"] = ".----", ["2"] = "..---", ["3"] = "...--",
    ["4"] = "....-", ["5"] = ".....", ["6"] = "-....", ["7"] = "--...", ["8"] = "---..", ["9"] = "----." }
MorseGame.Order = { "1", "2", "3", "4", "5", "6", "7", "8", "9", "0" }

---@class MorseSession
---@field digits string[]
---@field entered string[]
---@field active integer
---@field stage string
---@field elapsed number
---@field autoDuration number
---@field openingTime number
---@field cooldown number
---@field mistakes integer
---@field feedback string
---@field feedbackTime number
---@field automatic boolean
---@field Input fun(self: MorseSession, digit: string): string
---@field Delete fun(self: MorseSession, clearAll: boolean?): boolean
---@field Update fun(self: MorseSession, dt: number)
---@field GetProgress fun(self: MorseSession): number

---@param seed number
---@return MorseSession
function MorseGame.New(seed)
    local self = setmetatable({}, MorseGame)
    self:Init(seed)
    return self
end

function MorseGame:Init(seed)
    self.digits, self.entered = {}, {}
    self.active, self.stage = 1, "cracking"
    self.elapsed, self.autoDuration, self.openingTime = 0, 45, 0
    self.cooldown, self.mistakes, self.feedbackTime = 0, 0, 0
    self.feedback, self.automatic = "对照左侧点划码，依次输入三位数字", false
    -- 独立伪随机序列，不改变保险箱字符或物资掉落随机数；允许 0 和重复数字。
    local value = math.floor(math.abs(seed)) % 2147483647
    for i = 1, 3 do
        value = (value * 48271 + 1) % 2147483647
        self.digits[i] = tostring(math.floor(value % 10))
    end
    print("[电脑解密] 三组摩斯码已生成，手动逐位验证，自动解锁需要 45 秒")
end

---@param digit string
---@return string
function MorseGame:Input(digit)
    if self.stage ~= "cracking" or self.cooldown > 0 or not MorseGame.Codes[digit] then return "ignored" end
    if digit ~= self.digits[self.active] then
        self.mistakes = self.mistakes + 1
        self.cooldown, self.feedbackTime = 0.35, 0.9
        self.feedback = "数字不匹配，请重新对照当前摩斯码"
        print("[电脑解密] 第 " .. self.active .. " 位不匹配，保留已验证密码和自动进度")
        return "miss"
    end
    self.entered[self.active] = digit
    self.active = self.active + 1
    self.feedbackTime = 0
    self.feedback = string.format("密码已验证  %d / 3", self.active - 1)
    print("[电脑解密] 已验证第 " .. tostring(self.active - 1) .. " 位")
    if self.active > #self.digits then
        self.stage, self.openingTime = "opening", 0
        self.feedback = "密码验证通过，正在解除终端访问限制…"
    end
    return "hit"
end

---@param clearAll boolean?
function MorseGame:Delete(clearAll)
    if self.stage ~= "cracking" then return false end
    if clearAll then
        self.entered, self.active = {}, 1
    elseif self.active > 1 then
        local previous = self.active - 1
        self.entered[previous], self.active = nil, previous
    end
    self.feedbackTime = 0
    self.feedback = "对照左侧点划码，依次输入三位数字"
    return true
end

---@param dt number
function MorseGame:Update(dt)
    if type(dt) ~= "number" or dt ~= dt or dt < 0 or dt == math.huge then return end
    self.cooldown = math.max(0, self.cooldown - dt)
    self.feedbackTime = math.max(0, self.feedbackTime - dt)
    if self.stage == "success" then return end
    if self.stage == "cracking" then
        local left = math.max(0, self.autoDuration - self.elapsed)
        self.elapsed = math.min(self.autoDuration, self.elapsed + dt)
        if self.elapsed < self.autoDuration then return end
        for i, digit in ipairs(self.digits) do self.entered[i] = digit end
        self.active, self.stage, self.automatic = #self.digits + 1, "opening", true
        self.feedback = "自动解锁完成，正在解除终端访问限制…"
        dt = math.max(0, dt - left)
        print("[电脑解密] 自动解锁进度已满")
    end
    if self.stage == "opening" then
        self.openingTime = self.openingTime + dt
        if self.openingTime + 1e-9 >= 0.65 then
            self.stage, self.feedback = "success", "访问已授权，电脑资料可下载"
            print("[电脑解密] 终端已解锁")
        end
    end
end

function MorseGame:GetProgress()
    return self.stage ~= "cracking" and 1 or math.min(1, self.elapsed / self.autoDuration)
end

return MorseGame
