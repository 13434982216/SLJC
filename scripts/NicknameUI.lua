-- 昵称设置弹窗：首次进入强制设置，之后可从财富榜再次修改。
-- 只负责界面与交互；校验、存档与云同步交给 NicknameService。
local UI = require("urhox-libs/UI")
local Service = require("NicknameService")

local Page = {}

local C = {
    text = { 236, 242, 240, 255 },
    dim = { 130, 148, 146, 255 },
    faint = { 88, 104, 102, 255 },
    line = { 42, 58, 58, 255 },
    surface = { 20, 28, 30, 255 },
    accent = { 86, 226, 178, 255 },
    warn = { 240, 130, 120, 255 },
}

---@type Modal?
local modal_ = nil
---@type TextField?
local field_ = nil
---@type Label?
local hint_ = nil
---@type Label?
local error_ = nil
---@type Button?
local confirm_ = nil
---@type Button?
local close_ = nil
-- 强制模式下不显示关闭/取消，必须成功设置昵称才能继续。
local forced_ = false
local onDone_ = function() end

local function Text(id, text, size, color, props)
    local p = props or {}
    p.id, p.text, p.fontSize, p.fontColor = id, text, size, color or C.text
    return UI.Label(p)
end

local function Button(id, text, callback, props)
    local p = props or {}
    p.id, p.text = id, text
    p.fontSize = p.fontSize or 12
    p.height = p.height or 40
    p.borderRadius = 0
    p.boxShadow = false
    p.borderWidth = p.borderWidth or 1
    p.borderColor = p.borderColor or C.line
    p.backgroundColor = p.backgroundColor or C.surface
    p.hoverBackgroundColor = p.hoverBackgroundColor or { 34, 48, 50, 255 }
    p.pressedBackgroundColor = p.pressedBackgroundColor or { 14, 22, 24, 255 }
    p.textColor = p.textColor or C.text
    p.disabledBackgroundColor, p.disabledTextColor = { 26, 34, 36, 255 }, C.faint
    p.onClick = function(_, event)
        if event and not event:IsPrimaryAction() then return end
        callback()
    end
    return UI.Button(p)
end

local function SetError(message)
    if error_ then
        error_:SetText(message or "")
        error_:SetFontColor(C.warn)
    end
end

-- 校验并提交；成功则关闭弹窗，失败在弹窗内提示，不关闭。
local function Submit()
    local value = field_ and field_:GetValue() or ""
    local ok, message = Service.Set(value)
    if not ok then SetError(message); return end
    Page.Hide()
    onDone_(true, message)
end

function Page.IsVisible()
    return modal_ ~= nil and modal_:IsOpen()
end

function Page.IsForced()
    return forced_
end

-- 以文本提交当前弹窗（供脚本化设置与自动化测试；等价于点确认按钮）。
---@param text string
---@return boolean ok
---@return string? message
function Page.SubmitValue(text)
    if field_ then field_:SetValue(text or "") end
    local ok, message = Service.Set(text or "")
    if not ok then SetError(message); return false, message end
    Page.Hide()
    onDone_(true, message)
    return true, message
end

-- 打开弹窗；force 为真时强制设置（隐藏取消与关闭）。
---@param force boolean?
---@param onDone fun(ok: boolean, message: string)?
function Page.Open(force, onDone)
    print("[调试] NicknameUI.Open 调用，modal_=" .. tostring(modal_ ~= nil) .. " isOpen=" .. tostring(modal_ and modal_:IsOpen()))
    forced_ = force == true
    onDone_ = onDone or function() end
    if not modal_ then
        SetError(nil)
        field_ = UI.TextField {
            id = "nicknameField", width = "100%", height = 44, fontSize = 16, maxLength = Service.MaxLength() * 4,
            placeholder = "输入昵称（最多 " .. Service.MaxLength() .. " 个字）",
            borderColor = C.line, borderWidth = 1, focusedBorderColor = C.accent,
            focusedBorderWidth = 2, textColor = C.text, placeholderColor = C.faint,
            onChange = function() SetError(nil) end,
            onSubmit = function() Submit() end,
        }
        hint_ = Text("nicknameHint", "", 10, C.dim, { width = "100%", whiteSpace = "normal", maxLines = 2 })
        error_ = Text("nicknameError", "", 10, C.warn, { width = "100%", whiteSpace = "normal", maxLines = 2 })
        confirm_ = Button("nicknameConfirm", "确认", function() Submit() end, {
            flexGrow = 1, flexBasis = 0, width = 0,
            backgroundColor = C.accent, textColor = { 8, 30, 26, 255 }, borderColor = C.accent,
        })
        close_ = Button("nicknameCancel", "取消", function()
            Page.Hide()
            onDone_(false, "已取消设置昵称")
        end, { flexGrow = 1, flexBasis = 0, width = 0 })
        modal_ = UI.Modal {
            id = "nicknameModal", title = "设置昵称", size = "sm",
            closeOnOverlay = false, closeOnEscape = false, showCloseButton = false,
            onClose = function()
                print("[昵称] modal onClose 触发，forced_=" .. tostring(forced_))
                -- 强制模式下不允许通过任何途径关闭。
                if forced_ then modal_:Open() end
            end,
        }
        modal_:AddContent(field_)
        modal_:AddContent(hint_)
        modal_:AddContent(error_)
        modal_:SetFooter(UI.Panel { width = "100%", flexDirection = "row", gap = 10,
            children = { close_, confirm_ } })
    end
    local current = Service.Get()
    if current and not forced_ then field_:SetValue(current) else field_:Clear() end
    SetError(nil)
    if hint_ then
        hint_:SetText(forced_ and "首次进入需要先设置昵称，设置后才能开始游戏。昵称可随时在财富榜修改。"
            or "昵称最多 " .. Service.MaxLength() .. " 个字符，保存后同步到全服排行榜。")
    end
    if close_ then close_:SetVisible(not forced_) end
    modal_:SetTitle(forced_ and "设置昵称" or "修改昵称")
    modal_:Open()
    -- 弹窗打开后聚焦输入框，移动端弹出软键盘。
    if field_ then field_:OnFocus() end
end

function Page.Hide()
    -- 关闭前清掉强制标记：Modal:Close 会回调 onClose，若此时仍为强制态会把弹窗重新打开，
    -- 导致遮罩残留、整个画面点不了。
    forced_ = false
    if modal_ and modal_:IsOpen() then modal_:Close() end
end

function Page.HandleKey(key)
    if not Page.IsVisible() then return false end
    -- 强制模式下吞掉所有按键（TextField 已由 UI 库先行处理文本输入）。
    if key == KEY_ESCAPE then
        if not forced_ then Page.Hide() end
        return true
    elseif key == KEY_RETURN and not forced_ then
        Submit()
        return true
    end
    return forced_
end

return Page
