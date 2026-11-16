-- 基于 scaffold-2d 的声明式控件与生命周期，电脑解密覆盖地图而不改变地图视角。
local UI = require("urhox-libs/UI")
local Session = require("ActionSession")
local MorseGame = require("MorseGame")
local Rewards = require("ComputerRewardsUI")
local ComputerUI = {}
local C = {
    white = { 214, 226, 225, 255 }, muted = { 136, 157, 162, 255 },
    dim = { 78, 102, 110, 255 }, green = { 47, 239, 160, 255 },
    border = { 103, 127, 137, 255 }, red = { 255, 104, 100, 255 },
}
---@type Panel?
local root_ = nil
---@type Panel?
local terminal_ = nil
---@type MorseSession?
local state_ = nil
---@type Panel[]
local codes_ = {}
---@type Panel[]
local slots_ = {}
---@type Label[]
local digits_ = {}
---@type Button[]
local keys_ = {}
---@type Panel[]
local segments_ = {}
---@type {widget: Panel, dot: boolean}[]
local marks_ = {}
---@type {widget: Panel, dot: boolean}[]
local clueMarks_ = {}
---@type Label[]
local texts_ = {}
---@type Label?
local feedback_ = nil
---@type Label?
local progressLabel_ = nil
---@type Label?
local percent_ = nil
---@type Label?
local inputTitle_ = nil
---@type Label?
local context_ = nil
---@type Panel?
local success_ = nil
local chest_ = 0
local width_, height_, lastSignature_ = -1, -1, ""
local onClose_ = function() end
local onSuccess_ = function() return false end

local function Label(text, size, color, props)
    local p = props or {}
    p.text, p.fontSize, p.fontColor, p.fontWeight = text, size, color or C.white, "normal"
    local widget = UI.Label(p)
    texts_[#texts_ + 1] = widget
    return widget
end

local function Button(text, action, props)
    local p = props or {}
    p.text, p.variant, p.onClick = text, "secondary", function(_, event)
        if event and not event:IsPrimaryAction() then return end
        if ComputerUI.IsVisible() then action() end
    end
    p.borderRadius, p.borderWidth, p.borderColor = 0, 1, C.dim
    p.backgroundColor, p.hoverBackgroundColor = { 32, 48, 55, 255 }, { 53, 78, 84, 255 }
    p.pressedBackgroundColor, p.textColor, p.boxShadow = { 16, 36, 40, 255 }, C.white, false
    p.fontWeight, p.fontSize, p.paddingHorizontal = "normal", p.fontSize or 17, 0
    return UI.Button(p)
end

local function AddMarks(panel, code)
    local previous = {}
    for _, child in ipairs(panel:GetChildren()) do previous[#previous + 1] = child end
    for _, child in ipairs(previous) do child:Destroy() end
    for i = 1, 5 do
        local dot = code:sub(i, i) == "."
        local mark = UI.Panel { width = dot and 7 or 22, height = dot and 7 or 3,
            borderRadius = dot and 4 or 0, backgroundColor = C.white, pointerEvents = "none" }
        marks_[#marks_ + 1] = { widget = mark, dot = dot }
        panel:AddChild(UI.Panel { flexGrow = 1, flexBasis = 0, height = "100%", alignItems = "center",
            justifyContent = "center", pointerEvents = "none", children = { mark } })
    end
end

local function CodeBox(id, code)
    local panel = UI.Panel { id = id, flexGrow = 1, flexBasis = 0, flexShrink = 1, height = "100%",
        flexDirection = "row", alignItems = "center", paddingHorizontal = 12, pointerEvents = "none" }
    if code then AddMarks(panel, code) end
    return panel
end

function ComputerUI.IsVisible()
    return root_ ~= nil and root_:IsVisible()
end

local function IsDecoding()
    return ComputerUI.IsVisible() and state_ ~= nil and not Rewards.IsVisible()
end

function ComputerUI.IsRewardsVisible()
    return ComputerUI.IsVisible() and Rewards.IsVisible()
end

function ComputerUI.Hide()
    Rewards.Hide()
    if root_ then root_:Hide() end
    if terminal_ then terminal_:StopAnimation() end
    state_, chest_ = nil, 0
    lastSignature_ = ""
end

function ComputerUI.Close()
    if not ComputerUI.IsVisible() then return end
    local rewards = Rewards.IsVisible()
    ComputerUI.Hide()
    onClose_()
    print(rewards and "[电脑下载] 已关闭，下载记录与未领取资料保留" or
        "[电脑解密] 已退出，本局密码、已验证位与自动进度保留；离开时暂停")
end

function ComputerUI.Refresh()
    if not IsDecoding() or not state_ then return end
    local state = state_
    local error = state.feedbackTime > 0
    local signature = state.stage .. ":" .. state.active .. ":" .. tostring(error) .. ":" .. state.mistakes
    if signature ~= lastSignature_ then
        lastSignature_ = signature
        for i = 1, 3 do
            local verified, active = state.entered[i] ~= nil, i == state.active
            codes_[i]:SetStyle({ opacity = (verified or active) and 1 or 0.35,
                borderWidth = (active or verified) and 1 or 0,
                borderColor = verified and C.green or error and active and C.red or C.white,
                backgroundColor = active and { 119, 145, 152, 24 } or { 10, 22, 29, 90 } })
            slots_[i]:SetStyle({ borderWidth = active and 2 or 1,
                borderColor = verified and C.green or error and active and C.red or active and C.white or C.dim,
                backgroundColor = verified and { 25, 68, 58, 130 } or { 8, 21, 28, 180 } })
            digits_[i]:SetText(state.entered[i] or "")
            digits_[i]:SetFontColor(verified and C.green or C.white)
        end
        for _, key in ipairs(keys_) do key:SetDisabled(state.stage ~= "cracking") end
        if inputTitle_ then inputTitle_:SetText(state.stage == "cracking" and "请输入密码___" or "访问已授权") end
        if feedback_ then
            feedback_:SetText(error and state.feedback or state.stage == "cracking"
                and "对照点划码，依次输入数字" or state.feedback)
            feedback_:SetFontColor(error and C.red or C.muted)
        end
        if success_ then success_:SetVisible(state.stage ~= "cracking") end
    end
    local progress = state:GetProgress()
    if percent_ then percent_:SetText(string.format("%d%%", math.floor(progress * 100))) end
    if progressLabel_ then progressLabel_:SetText(state.stage == "cracking"
        and ">> 自动解锁同步进行中___" or ">> 密码验证通过，正在连接物资终端___") end
    local filled = math.floor(progress * #segments_)
    for i, segment in ipairs(segments_) do
        segment:SetStyle({ backgroundColor = i <= filled and (state.stage == "cracking" and C.white or C.green)
            or { 42, 61, 69, 255 } })
    end
end

function ComputerUI.Input(digit)
    if not IsDecoding() or not state_ then return "ignored" end
    local outcome = state_:Input(digit)
    if outcome == "miss" and terminal_ then
        terminal_:Animate({ keyframes = { [0] = { translateX = 0 }, [0.25] = { translateX = -4 },
            [0.75] = { translateX = 4 }, [1] = { translateX = 0 } }, duration = 0.16, fillMode = "forwards" })
    end
    ComputerUI.Refresh()
    return outcome
end

function ComputerUI.Delete(clearAll)
    if not IsDecoding() or not state_ then return end
    state_:Delete(clearAll)
    lastSignature_ = ""
    ComputerUI.Refresh()
end

function ComputerUI.UpdateLayout(force)
    if not root_ or not terminal_ or not IsDecoding() then return end
    local w, h = UI.GetViewportSize()
    if not force and w == width_ and h == height_ then return end
    width_, height_ = w, h
    local insets = UI.GetSafeAreaInsets()
    local availableW, availableH = w - insets.left - insets.right, h - insets.top - insets.bottom
    local panelW, panelH = math.min(1000, availableW - 32), math.min(620, availableH - 64)
    local compact = panelH < 550 or panelW < 900
    local short = panelH < 430
    terminal_:SetStyle({ width = panelW, height = panelH, padding = compact and 12 or 20, gap = compact and 8 or 12 })
    for _, text in ipairs(texts_) do
        text:SetFontSize(compact and 10 or 13)
    end
    local title = root_:FindById("computerTitle") --[[@as Label?]]
    if title then title:SetFontSize(compact and 14 or 17) end
    local header = root_:FindById("computerHeader")
    if header then header:SetStyle({ height = compact and 44 or 58, paddingHorizontal = compact and 10 or 16 }) end
    local codeArea = root_:FindById("computerCodeArea")
    if codeArea then codeArea:SetStyle({ height = short and 58 or compact and 70 or 100, padding = compact and 9 or 14 }) end
    local clues = root_:FindById("computerClues")
    if clues then clues:SetStyle({ gap = short and 4 or 6 }) end
    for row = 1, 5 do
        local clue = root_:FindById("computerClueRow" .. row)
        if clue then clue:SetStyle({ minHeight = short and 18 or 22 }) end
    end
    for row = 1, 4 do
        local keys = root_:FindById("computerKeypadRow" .. row)
        if keys then keys:SetStyle({ minHeight = short and 28 or 32 }) end
    end
    local keyRows = root_:FindById("computerKeypadRows")
    if keyRows then keyRows:SetStyle({ gap = short and 4 or 6 }) end
    local left = root_:FindById("computerCodeSide")
    if left then left:SetStyle({ padding = short and 6 or 10, gap = short and 6 or 8 }) end
    local caption = root_:FindById("computerClueCaption")
    if caption then caption:SetHeight(short and 20 or 26) end
    local keypad = root_:FindById("computerKeypadArea")
    if keypad then keypad:SetStyle({ padding = short and 8 or 14, gap = short and 6 or 8 }) end
    local hint = root_:FindById("computerFeedback")
    if hint then hint:SetHeight(compact and 20 or 28) end
    local inputs = root_:FindById("computerInputSlots")
    if inputs then inputs:SetHeight(short and 40 or compact and 51 or 75) end
    local entryTitle = root_:FindById("computerInputTitle")
    if entryTitle then entryTitle:SetStyle({ height = compact and 25 or 35, fontSize = compact and 11 or 14 }) end
    for _, digit in ipairs(digits_) do digit:SetFontSize(compact and 22 or 30) end
    for _, key in ipairs(keys_) do
        local utility = key.props.text == "退格" or key.props.text == "清除"
        key:SetStyle({ fontSize = utility and (compact and 10 or 12) or (compact and 18 or 23) })
    end
    for _, mark in ipairs(marks_) do
        mark.widget:SetStyle({ width = mark.dot and (compact and 5 or 7) or (compact and 14 or 22),
            height = mark.dot and (compact and 5 or 7) or 3 })
    end
end

function ComputerUI.ShowRewards(chest)
    if not root_ or not terminal_ or not Session.CanSearch(chest) then return false end
    if not Rewards.Show(chest) then return false end
    terminal_:Hide()
    terminal_:StopAnimation()
    local footer = root_:FindById("computerDecoderFooter")
    if footer then footer:Hide() end
    state_, chest_, lastSignature_ = nil, 0, ""
    root_:Show()
    return true
end

function ComputerUI.Show(chest)
    if not root_ or not terminal_ or ComputerUI.IsVisible() then return false end
    local state = Session.GetComputerDecode(chest)
    if not state then return false end
    if state.stage == "success" then return onSuccess_(chest) end
    state_, chest_, lastSignature_ = state, chest, ""
    -- 重开只替换动态密码，不重建键盘或摩斯对照表。
    marks_ = {}
    for _, mark in ipairs(clueMarks_) do marks_[#marks_ + 1] = mark end
    for i = 1, 3 do AddMarks(codes_[i], MorseGame.Codes[state.digits[i]]) end
    if context_ then context_:SetText("电脑物资终端  /  " .. Session.GetContext().map) end
    root_:Show()
    terminal_:Show()
    local footer = root_:FindById("computerDecoderFooter")
    if footer then footer:Show() end
    ComputerUI.UpdateLayout(true)
    ComputerUI.Refresh()
    terminal_:Animate({ keyframes = { [0] = { opacity = 0, translateY = 10, translateX = 0 },
        [1] = { opacity = 1, translateY = 0, translateX = 0 } }, duration = 0.18, fillMode = "forwards" })
    print("[电脑解密] 打开容器 " .. chest .. "，已验证 " .. (state.active - 1) .. "/3")
    return true
end

function ComputerUI.Update(dt)
    if not ComputerUI.IsVisible() then return end
    if Rewards.IsVisible() then
        Rewards.Update()
        if not Rewards.IsVisible() then ComputerUI.Hide() end
        return
    end
    if not Session.IsActive() or not state_ or state_ ~= Session.GetComputerDecode(chest_) then ComputerUI.Hide(); return end
    ComputerUI.UpdateLayout(false)
    state_:Update(dt)
    ComputerUI.Refresh()
    if state_.stage == "success" then
        local chest = chest_
        onSuccess_(chest)
    end
end

function ComputerUI.HandleKey(key)
    if not ComputerUI.IsVisible() then return false end
    if Rewards.HandleKey(key) then return true end
    if key == KEY_ESCAPE then ComputerUI.Close()
    elseif key == KEY_BACKSPACE then ComputerUI.Delete(false)
    elseif key == KEY_DELETE then ComputerUI.Delete(true)
    else
        local normal = { KEY_0, KEY_1, KEY_2, KEY_3, KEY_4, KEY_5, KEY_6, KEY_7, KEY_8, KEY_9 }
        local keypad = { KEY_KP_0, KEY_KP_1, KEY_KP_2, KEY_KP_3, KEY_KP_4, KEY_KP_5, KEY_KP_6, KEY_KP_7, KEY_KP_8, KEY_KP_9 }
        for i = 1, 10 do
            if key == normal[i] or key == keypad[i] then ComputerUI.Input(tostring(i - 1)); break end
        end
    end
    -- 包括 B/F/空格在内的其他键全部消费，避免穿透地图/保险箱/背包。
    return true
end

function ComputerUI.Build(onClose, onSuccess)
    codes_, slots_, digits_, keys_, segments_, marks_, clueMarks_, texts_ = {}, {}, {}, {}, {}, {}, {}, {}
    width_, height_, lastSignature_ = -1, -1, ""
    onClose_, onSuccess_ = onClose, onSuccess
    local codeRow, clueRows, keypadRows = {}, {}, {}
    for i = 1, 3 do
        codes_[i] = CodeBox("computerCode" .. i)
        codeRow[i] = codes_[i]
        digits_[i] = Label("", 30, C.white, { width = "100%", height = "100%", textAlign = "center", verticalAlign = "middle" })
        slots_[i] = UI.Panel { id = "computerSlot" .. i, flexGrow = 1, flexBasis = 0, height = "100%", children = { digits_[i] } }
    end
    for row = 1, 5 do
        local clues = {}
        for column = 1, 2 do
            local digit = MorseGame.Order[(row - 1) * 2 + column]
            clues[column] = UI.Panel { flexGrow = 1, flexBasis = 0, height = "100%", flexDirection = "row",
                alignItems = "center", backgroundColor = { 39, 57, 65, 150 }, paddingRight = 12, pointerEvents = "none",
                children = { CodeBox("computerClue" .. digit, MorseGame.Codes[digit]),
                    Label(digit, 16, C.muted, { width = 28, height = "100%", verticalAlign = "middle", textAlign = "right" }) } }
        end
        clueRows[row] = UI.Panel { id = "computerClueRow" .. row, flexGrow = 1, flexBasis = 0, minHeight = 22, width = "100%", flexDirection = "row",
            gap = 8, pointerEvents = "none", children = clues }
    end
    for _, mark in ipairs(marks_) do clueMarks_[#clueMarks_ + 1] = mark end
    local keyOrder = { { "7", "8", "9" }, { "4", "5", "6" }, { "1", "2", "3" }, { "退格", "0", "清除" } }
    for row, values in ipairs(keyOrder) do
        local buttons = {}
        for column, value in ipairs(values) do
            local digit = value
            local action = function() ComputerUI.Input(digit) end
            if value == "退格" then action = function() ComputerUI.Delete(false) end
            elseif value == "清除" then action = function() ComputerUI.Delete(true) end end
            local button = Button(value, action, { id = "computerKey_" .. value, flexGrow = 1, flexBasis = 0,
                height = "100%", fontSize = row == 4 and column ~= 2 and 12 or 23 })
            keys_[#keys_ + 1], buttons[column] = button, button
        end
        keypadRows[row] = UI.Panel { id = "computerKeypadRow" .. row, flexGrow = 1, flexBasis = 0, minHeight = 32, width = "100%",
            flexDirection = "row", gap = 6, children = buttons }
    end
    for i = 1, 72 do
        segments_[i] = UI.Panel { flexGrow = 1, flexBasis = 0, height = "100%", pointerEvents = "none" }
    end
    feedback_ = Label("", 11, C.muted, { id = "computerFeedback", width = "100%", height = 28, verticalAlign = "middle" })
    inputTitle_ = Label("请输入密码___", 14, { 27, 42, 47, 255 }, { id = "computerInputTitle",
        width = "100%", height = 35, backgroundColor = { 163, 178, 181, 255 }, paddingLeft = 12, verticalAlign = "middle" })
    progressLabel_ = Label(">> 自动解锁同步进行中___", 11, C.muted, { flexGrow = 1, flexShrink = 1, height = "100%", verticalAlign = "middle" })
    percent_ = Label("0%", 14, C.muted, { width = 60, height = "100%", verticalAlign = "middle", textAlign = "right" })
    context_ = Label("电脑物资终端", 10, C.dim, { flexShrink = 1, textAlign = "right" })
    success_ = UI.Panel { id = "computerSuccess", position = "absolute", left = 0, right = 0, top = 0, bottom = 0,
        backgroundColor = { 11, 28, 34, 246 }, visible = false, justifyContent = "center", alignItems = "center", gap = 12,
        children = { Label("密码验证通过", 19, C.green), Label("正在连接物资终端…", 12, C.muted) } }
    terminal_ = UI.Panel { id = "computerTerminal", width = 1000, height = 620, padding = 20, gap = 12,
        backgroundGradient = { direction = "to-bottom", from = { 16, 34, 43, 248 }, to = { 9, 24, 32, 250 } },
        borderWidth = 2, borderColor = C.border, borderRadius = 1,
        boxShadow = { { x = 0, y = 10, blur = 30, color = { 0, 0, 0, 160 } } },
        children = {
            UI.Panel { id = "computerHeader", width = "100%", height = 58, flexDirection = "row", alignItems = "center",
                paddingHorizontal = 16, gap = 12, backgroundColor = { 47, 64, 73, 100 },
                children = { Label("请找到摩斯密码对应的数字", 17, C.white, { id = "computerTitle", flexGrow = 1, flexShrink = 1 }),
                    context_, Button("×", function() ComputerUI.Close() end, { id = "computerClose", width = 32, height = 32 }) } },
            UI.Panel { id = "computerMain", flexGrow = 1, flexBasis = 0, width = "100%", flexDirection = "row", gap = 12,
                children = {
                    UI.Panel { id = "computerCodeSide", flexGrow = 2, flexBasis = 0, height = "100%", borderWidth = 1, borderColor = C.dim, padding = 10, gap = 8,
                        children = {
                            UI.Panel { id = "computerCodeArea", width = "100%", height = 100, padding = 14, gap = 8,
                                backgroundColor = { 64, 83, 90, 50 }, children = { Label(">> 已获取的密码___", 13, C.muted),
                                    UI.Panel { flexGrow = 1, flexBasis = 0, width = "100%", flexDirection = "row", gap = 8, children = codeRow } } },
                            Label(">> 密码破译线索", 13, C.muted, { id = "computerClueCaption", height = 26, verticalAlign = "middle" }),
                            UI.Panel { id = "computerClues", flexGrow = 1, flexBasis = 0, width = "100%", gap = 6, children = clueRows },
                        } },
                    UI.Panel { flexGrow = 1, flexBasis = 0, height = "100%", borderWidth = 1, borderColor = C.border,
                        children = { inputTitle_, UI.Panel { id = "computerKeypadArea", flexGrow = 1, flexBasis = 0, width = "100%", padding = 14, gap = 8,
                            children = { UI.Panel { id = "computerInputSlots", height = 75, width = "100%", flexDirection = "row", gap = 6, children = slots_ },
                                UI.Panel { id = "computerKeypadRows", flexGrow = 1, flexBasis = 0, width = "100%", gap = 6, children = keypadRows } } } } },
                    success_,
                } },
            feedback_,
            UI.Panel { width = "100%", height = 21, flexDirection = "row", alignItems = "center", children = { progressLabel_, percent_ } },
            UI.Panel { id = "computerAutoProgress", width = "100%", height = 9, flexDirection = "row", gap = 3,
                borderWidth = 1, borderColor = C.dim, pointerEvents = "none", children = segments_ },
            UI.Panel { position = "absolute", left = "37%", top = -2, width = "26%", height = 4, backgroundColor = C.white, pointerEvents = "none" },
            UI.Panel { position = "absolute", left = "28%", bottom = -2, width = "44%", height = 4, backgroundColor = C.white, pointerEvents = "none" },
        } }
    root_ = UI.Panel { id = "computerDecoderOverlay", position = "absolute", top = 0, left = 0, right = 0, bottom = 0,
        backgroundColor = { 0, 8, 13, 175 }, pointerEvents = "auto", visible = false, zIndex = 120,
        children = { UI.SafeAreaView { width = "100%", height = "100%", justifyContent = "center", alignItems = "center", gap = 8,
            children = { terminal_, UI.Panel { id = "computerDecoderFooter", width = "92%", maxWidth = 1000, height = 28, flexDirection = "row", alignItems = "center", gap = 12,
                children = { Button("Esc 退出", function() ComputerUI.Close() end, { id = "computerExit", width = 82, height = 28, fontSize = 11 }),
                    Label("数字键 / 点击输入   ·   退格修改", 10, C.muted, { flexGrow = 1, flexShrink = 1 }) } } } } } }
    root_:AddChild(Rewards.Build(function() ComputerUI.Close() end))
    return root_
end

return ComputerUI
