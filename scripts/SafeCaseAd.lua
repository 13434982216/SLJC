---@class SafeCaseAdResult
---@field success boolean? 是否完整观看并满足发奖条件
---@field msg string? 平台结果或错误描述

---@class SafeCaseAdRequest
---@field Finish fun(self: SafeCaseAdRequest, result: SafeCaseAdResult?)
---@field IsCompleted fun(self: SafeCaseAdRequest): boolean
---@field Update fun(self: SafeCaseAdRequest, dt: number)
---@field RaiseOverlay fun(self: SafeCaseAdRequest)
---@field callback_ fun(result: SafeCaseAdResult)
---@field completed_ boolean
---@field elapsed_ number
---@field startedAt_ integer
---@field overlayBefore_ Widget?

-- 激励视频广告的唯一封装层。
-- 契约来自 engine-docs/recipes/sdk.md：只有 result.success == true 才算完整观看。
-- 引擎已内置 3 秒防抖与服务端冷却，这里只负责一次性完成、超时收口和状态复位。
local UI = require("urhox-libs/UI")
local Ad = {}

-- 广告回调可能永远不来（切后台、宿主异常），超过该时长按失败收口并释放锁。
local TIMEOUT_SECONDS = 180

local Request = {}
Request.__index = Request

---@param callback fun(result: SafeCaseAdResult)
---@return SafeCaseAdRequest
function Ad.New(callback)
    local self = setmetatable({}, Request)
    self.callback_ = callback
    self.completed_ = false
    self.elapsed_ = 0
    self.startedAt_ = os.time()
    self.overlayBefore_ = UI.GetTopOverlay()
    return self
end

--- 预览广告与游戏共用 UI 树，PushOverlay 只提升命中优先级，不改变绘制顺序。
--- 将本次 SDK 新建的根级浮层置于所有游戏页面之上，不能禁用整个 UI 系统。
function Request:RaiseOverlay()
    if self.completed_ then return end
    local root, overlay = UI.GetRoot(), UI.GetTopOverlay()
    if not root or not overlay or overlay == self.overlayBefore_ or overlay.parent ~= root then return end
    local highest = 0
    for _, child in ipairs(root:GetChildren()) do
        if child ~= overlay then highest = math.max(highest, child.props.zIndex or 0) end
    end
    if (overlay.props.zIndex or 0) <= highest then
        overlay:SetZIndex(highest + 1)
        print("[安全箱广告] 广告浮层已置顶，画面与关闭按钮保持可见")
    end
end

--- 一次性收口：正常回调、同步拒绝、超时三条路径共用，先到者生效。
---@param result SafeCaseAdResult?
function Request:Finish(result)
    if self.completed_ then return end
    self.completed_ = true
    self.callback_(result or { success = false, msg = "广告未返回结果" })
end

---@return boolean
function Request:IsCompleted()
    return self.completed_
end

---@param dt number
function Request:Update(dt)
    if self.completed_ then return end
    self:RaiseOverlay()
    self.elapsed_ = math.max(self.elapsed_ + math.max(0, dt), os.time() - self.startedAt_)
    if self.elapsed_ >= TIMEOUT_SECONDS then
        print("[安全箱广告] 等待回调超时，按失败收口")
        self:Finish({ success = false, msg = "广告响应超时，请稍后重试" })
    end
end

-- 验证时注入 SDK 替身；正式入口省略该参数，运行时读取全局 sdk。
---@type {ShowRewardVideoAd: fun(self: table, callback: function): boolean}?
local sdkOverride_ = nil

---@param stub {ShowRewardVideoAd: fun(self: table, callback: function): boolean}?
function Ad.SetSdk(stub)
    sdkOverride_ = stub
end

---@return {ShowRewardVideoAd: fun(self: table, callback: function): boolean}?
local function ResolveSdk()
    if sdkOverride_ then return sdkOverride_ end
    -- 广告接口在调用时读取，兼容宿主稍后初始化 SDK。
    return sdk --[[@as {ShowRewardVideoAd: fun(self: table, callback: function): boolean}?]]
end

--- 请求一次激励视频。返回本次请求对象，调用方据此在 Update 里驱动超时。
---@param callback fun(result: SafeCaseAdResult)
---@return SafeCaseAdRequest
function Ad.Show(callback)
    local request = Ad.New(callback)
    local host = ResolveSdk()
    if not host or type(host.ShowRewardVideoAd) ~= "function" then
        request:Finish({ success = false, msg = "当前环境不支持广告" })
        return request
    end
    local callbackFired = false
    local called, accepted = pcall(function()
        return host:ShowRewardVideoAd(function(result)
            callbackFired = true
            request:Finish(result)
        end)
    end)
    request:RaiseOverlay()
    if not called then
        print("[安全箱广告] SDK 调用异常：" .. tostring(accepted))
    end
    -- 返回 false 表示请求未被受理；此时回调可能已同步触发，也可能永不触发。
    if not called or accepted ~= true then
        if not callbackFired then request:Finish({ success = false, msg = "广告暂不可用，请稍后重试" }) end
    end
    return request
end

--- 把 SDK 的失败信息翻译成玩家可读的提示。
---@param result SafeCaseAdResult?
---@return string
function Ad.Describe(result)
    if result and result.success == true then return "广告已完整观看" end
    local reason = type(result) == "table" and result.msg or nil
    if reason == "embed manual close" then return "需完整观看广告才能增加进度" end
    if type(reason) == "string" and reason ~= "" and reason ~= "timeout" then return reason end
    return "广告未完成，进度未增加，请稍后重试"
end

return Ad
