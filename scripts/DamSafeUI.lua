-- 基于 scaffold-2d 的声明式 UI；整片柜墙共用一个倒计时，每个柜门独立破解。
local UI = require("urhox-libs/UI")
local Session = require("ActionSession")
local Game = require("DamSafeGame")
local Maps = require("ActionMapConfig")
local Loot = require("LootUI")
local GameAudio = require("GameAudio")
local AchievementService = require("AchievementService")
local DamSafeUI = {}
DamSafeUI.Images = { "image/dam-safe/drawer.png" }
local C = {
    white = { 207, 219, 219, 255 }, muted = { 129, 151, 153, 255 },
    dim = { 66, 89, 91, 255 }, line = { 107, 131, 132, 255 },
    green = { 47, 239, 160, 255 }, red = { 244, 103, 103, 255 },
}
-- 柜墙为 10 列 × 5 行；只有中间一排可开启，其余四排保持装饰。
local DOOR_COLUMNS = 10
local DOOR_ROW = 3
local DOOR_FIRST_INDEX = (DOOR_ROW - 1) * DOOR_COLUMNS + 1
-- 柜门序号 1–10 各自对应一个独立物资容器，紧跟在原 26 个点位之后。
local DOOR_CHEST_BASE = 26
DamSafeUI.DoorColumns = DOOR_COLUMNS
DamSafeUI.DoorRow = DOOR_ROW
DamSafeUI.DoorFirstIndex = DOOR_FIRST_INDEX
DamSafeUI.DoorChestBase = DOOR_CHEST_BASE

---@type Panel?
local root_ = nil
---@type Panel?
local preview_ = nil
---@type Panel?
local overlay_ = nil
---@type Panel?
local terminal_ = nil
---@type DamWallSession?
local wall_ = nil
---@type DamLockerSession?
local state_ = nil
---@type Panel[]
local bands_ = {}
---@type Panel[]
local meters_ = {}
---@type Panel[][]
local bars_ = {}
---@type Label[]
local numbers_ = {}
---@type Panel[]
local segments_ = {}
---@type Panel[]
local doors_ = {}
---@type table<number, Panel>
local doorHighlights_ = {}
---@type table<number, Panel>
local doorCovers_ = {}
---@type table<number, Label>
local doorCoverLabels_ = {}
---@type table<number, string>
local doorStates_ = {}
---@type Panel?
local scanner_ = nil
---@type Button?
local unlock_ = nil
---@type Label?
local feedback_ = nil
---@type Label?
local percent_ = nil
---@type Label?
local remaining_ = nil
---@type Label?
local terminalTime_ = nil
---@type Label?
local openedLabel_ = nil
---@type Label?
local context_ = nil
local chest_, round_ = 0, -1
local width_, height_, signature_ = -1, -1, ""
local onReturn_ = function() end
local onLoot_ = function(index) return false end
local starts_ = {}
local doorOpen_ = false
local pulseTime_ = 0
---@type Label?
local hitCount_ = nil
---@type Label?
local wallHint_ = nil

local function Label(text, size, color, props)
    local p = props or {}
    p.text, p.fontSize, p.fontColor = text, size, color or C.white
    p.fontWeight = p.fontWeight or "normal"
    return UI.Label(p)
end

local function Button(text, action, props)
    local p = props or {}
    p.text, p.variant, p.onClick = text, "secondary", function(_, event)
        if event and not event:IsPrimaryAction() then return end
        action()
    end
    p.borderRadius = p.borderRadius or 0
    p.borderWidth, p.borderColor = p.borderWidth or 1, p.borderColor or C.dim
    p.backgroundColor = p.backgroundColor or { 15, 31, 34, 235 }
    p.hoverBackgroundColor = p.hoverBackgroundColor or { 37, 62, 64, 255 }
    p.pressedBackgroundColor = p.pressedBackgroundColor or { 10, 25, 27, 255 }
    p.textColor, p.boxShadow = p.textColor or C.white, false
    p.fontSize, p.padding = p.fontSize or 11, 0
    return UI.Button(p)
end

-- 图形装饰在 Widget 层绘制；文字、命中和按钮仍由 UI 组件负责。
local Graphic = UI.Widget:Extend("DamSafeGraphic")
function Graphic:Render(vg)
    local r = self:GetAbsoluteLayout()
    local kind = self.props.kind
    nvgSave(vg)
    nvgIntersectScissor(vg, r.x - 2, r.y - 2, r.w + 4, r.h + 4)
    local function Line(x1, y1, x2, y2, color, thickness)
        nvgBeginPath(vg); nvgMoveTo(vg, x1, y1); nvgLineTo(vg, x2, y2)
        nvgStrokeColor(vg, color); nvgStrokeWidth(vg, thickness or 1); nvgStroke(vg)
    end
    local function Rect(x, y, w, h, color)
        nvgBeginPath(vg); nvgRect(vg, x, y, w, h); nvgFillColor(vg, color); nvgFill(vg)
    end
    if kind == "frame" then
        for y = r.y, r.y + r.h, 4 do
            Line(r.x, y, r.x + r.w, y, nvgRGBA(136, 168, 164, 6))
        end
        for x = r.x + 12, r.x + r.w, 36 do
            for y = r.y + 12, r.y + r.h, 36 do
                Line(x - 3, y, x + 3, y, nvgRGBA(60, 135, 128, 24))
                Line(x, y - 3, x, y + 3, nvgRGBA(60, 135, 128, 24))
            end
        end
        for _, x in ipairs({ r.x, r.x + r.w }) do
            for _, y in ipairs({ r.y, r.y + r.h }) do
                local dx, dy = x == r.x and 1 or -1, y == r.y and 1 or -1
                Line(x, y, x + dx * 18, y, nvgRGBA(220, 230, 228, 235), 2)
                Line(x, y, x, y + dy * 18, nvgRGBA(220, 230, 228, 235), 2)
            end
        end
    elseif kind == "ring" then
        local cx, cy = r.x + r.w / 2, r.y + r.h / 2
        local radius = math.min(r.w, r.h) * 0.46
        nvgBeginPath(vg); nvgCircle(vg, cx, cy, radius)
        nvgFillPaint(vg, nvgRadialGradient(vg, cx, cy, 0, radius,
            nvgRGBA(22, 116, 77, 60), nvgRGBA(16, 71, 52, 5))); nvgFill(vg)
        for i = 1, 64 do
            if i % 16 > 2 then
                local a, b = i * math.pi / 32, (i + 1) * math.pi / 32
                Line(cx + math.cos(a) * radius, cy + math.sin(a) * radius,
                    cx + math.cos(b) * radius, cy + math.sin(b) * radius, nvgRGBA(40, 218, 145, 135), 1.5)
            end
        end
    elseif kind == "circuit" then
        local x, y, w, h = r.x, r.y, r.w, r.h
        for i = 0, 2 do
            local inset = 6 + i * 5
            nvgBeginPath(vg); nvgRect(vg, x + inset, y + inset, w - inset * 2, h - inset * 2)
            nvgStrokeColor(vg, nvgRGBA(126, 158, 151, 65)); nvgStrokeWidth(vg, 1); nvgStroke(vg)
        end
        for row = 1, 3 do
            for col = 1, 6 do
                Rect(x + w * (0.19 + col * 0.08), y + h * (0.25 + row * 0.11), w * 0.042, h * 0.065,
                    nvgRGBA(149, 175, 165, (row + col) % 3 == 0 and 140 or 38))
            end
        end
        Line(x + w * 0.19, y + h * 0.75, x + w * 0.75, y + h * 0.75, nvgRGBA(115, 154, 145, 85))
        Line(x + w * 0.75, y + h * 0.75, x + w * 0.75, y + h * 0.36, nvgRGBA(115, 154, 145, 85))
    elseif kind == "room" then
        Rect(r.x, r.y, r.w, r.h, nvgRGBA(40, 66, 67, 255))
        nvgBeginPath(vg); nvgRect(vg, r.x, r.y, r.w, r.h * 0.77)
        nvgFillPaint(vg, nvgLinearGradient(vg, r.x, r.y, r.x + r.w, r.y + r.h * 0.7,
            nvgRGBA(55, 92, 93, 255), nvgRGBA(18, 36, 40, 255))); nvgFill(vg)
        for i = 1, 160 do
            local x = r.x + ((i * 127) % 997) / 997 * r.w
            local y = r.y + ((i * 73) % 941) / 941 * r.h * 0.77
            Rect(x, y, 1 + i % 3, 1 + i % 2, nvgRGBA(165, 186, 175, 10))
        end
        Rect(r.x, r.y + r.h * 0.77, r.w, r.h * 0.23, nvgRGBA(65, 83, 80, 255))
        for i = -5, 15 do
            Line(r.x + r.w * 0.5 + i * r.w * 0.08, r.y + r.h * 0.77,
                r.x + r.w * 0.5 + i * r.w * 0.15, r.y + r.h, nvgRGBA(25, 40, 39, 155))
        end
        for i = 1, 4 do
            local y = r.y + r.h * (0.77 + i * i * 0.014)
            Line(r.x, y, r.x + r.w, y, nvgRGBA(27, 42, 40, 155))
        end
        Rect(r.x, r.y + r.h * 0.755, r.w, r.h * 0.02, nvgRGBA(10, 25, 26, 255))
        Rect(r.x + r.w * 0.06, r.y, r.w * 0.055, r.h * 0.77, nvgRGBA(55, 83, 80, 255))
        Rect(r.x + r.w * 0.88, r.y, r.w * 0.055, r.h * 0.77, nvgRGBA(22, 43, 43, 255))
    end
    nvgRestore(vg)
end

local function Decoration(kind, props)
    local p = props or {}
    p.kind, p.pointerEvents = kind, "none"
    return Graphic(p)
end

-- 只有配置里标记为 wall 的柜墙点位可进入；柜门容器 id 是点位 id 之后的连续区间。
---@param ordinal integer
---@return number chest
---@return number index
local function DoorOf(ordinal)
    return DOOR_CHEST_BASE + ordinal, DOOR_FIRST_INDEX + ordinal - 1
end

function DamSafeUI.IsVisible()
    return root_ ~= nil and root_:IsVisible()
end
function DamSafeUI.IsDecoding()
    return DamSafeUI.IsVisible() and overlay_ ~= nil and overlay_:IsVisible()
end
---@return DamLockerSession?
function DamSafeUI.GetState()
    return state_
end
---@return DamWallSession?
function DamSafeUI.GetWall()
    return wall_
end

function DamSafeUI.CancelPointers()
    starts_ = {}
end

-- 每个未开启柜门各自脉动；已开启、已锁死或搜刮中都停止闪烁。
function DamSafeUI.UpdateHighlight(dt)
    if not wall_ then return end
    local busy = DamSafeUI.IsDecoding() or Loot.IsVisible()
    local pulsing = false
    for ordinal = 1, DOOR_COLUMNS do
        local chest, index = DoorOf(ordinal)
        local highlight = doorHighlights_[index]
        if highlight then
            local enabled = DamSafeUI.IsVisible() and Session.IsActive() and not busy
                and wall_:IsOpenable(chest) and Session.HasLootRemaining(chest)
            highlight:SetVisible(enabled)
            if enabled then
                pulsing = true
                pulseTime_ = (pulseTime_ + dt) % 1.2
                highlight:SetOpacity(0.15 + 0.85 * (0.5 + 0.5 * math.cos(pulseTime_ * math.pi / 0.6)))
            else
                highlight:SetOpacity(0)
            end
        end
    end
    -- 没有任何柜门在闪烁时清零相位，重新进入保管区从同一相位起步。
    if not pulsing then pulseTime_ = 0 end
end

function DamSafeUI.CloseDecoder()
    GameAudio.SetLoop("safe_unlock", false)
    if overlay_ then overlay_:Hide() end
    if terminal_ then terminal_:StopAnimation() end
    starts_ = {}
    DamSafeUI.UpdateHighlight(0)
end
-- 只关闭柜墙视图：倒计时和已开/已锁状态属于本局，返回地图后依然保留。
function DamSafeUI.Hide()
    DamSafeUI.CloseDecoder()
    if root_ then root_:Hide() end
    state_, chest_ = nil, 0
    DamSafeUI.UpdateHighlight(0)
end
function DamSafeUI.Return()
    DamSafeUI.Hide()
    onReturn_()
end

---@param seconds number
---@return string
local function FormatClock(seconds)
    local total = math.max(0, math.ceil(seconds))
    return string.format("%02d:%02d", total // 60, total % 60)
end

function DamSafeUI.Refresh()
    if not DamSafeUI.IsVisible() then return end
    if wall_ then
        local left = wall_.remaining
        local text = FormatClock(left)
        local urgent = wall_.expired or left <= 30
        if remaining_ then
            remaining_:SetText(text)
            remaining_:SetFontColor(urgent and C.red or C.white)
        end
        if terminalTime_ then
            terminalTime_:SetText(wall_.expired and "已超时" or "剩余 " .. text)
            terminalTime_:SetFontColor(urgent and C.red or C.green)
        end
        if openedLabel_ then
            openedLabel_:SetText(string.format("已开启 %d / %d", wall_:CountOpened(), DOOR_COLUMNS))
        end
        -- 一局内开满全部柜门即解锁；CountOpened 只在门阶段变 success 时增长，重复刷新不会重复触发。
        if wall_:CountOpened() >= DOOR_COLUMNS then AchievementService.OnWallAllDoors() end
        for ordinal = 1, DOOR_COLUMNS do
            local chest, index = DoorOf(ordinal)
            local stage = wall_:GetLocker(chest).stage
            if doorStates_[index] ~= stage then
                doorStates_[index] = stage
                local opened, locked = stage == "success", stage == "expired"
                local door = doors_[index]
                if door then
                    door:SetStyle({ borderColor = opened and C.green or (locked and C.red or { 113, 103, 58, 255 }) })
                end
                local cover, coverLabel = doorCovers_[index], doorCoverLabels_[index]
                if cover then
                    cover:SetVisible(opened or locked)
                    cover:SetStyle({ borderColor = opened and C.green or C.red })
                end
                if coverLabel then
                    coverLabel:SetText(opened and "已开启" or "已锁定")
                    coverLabel:SetFontColor(opened and C.green or C.red)
                end
            end
        end
    end
    if state_ then
        local progress = state_:GetProgress()
        if hitCount_ then hitCount_:SetText(string.format("命中 %d / %d", state_.hits, state_.requiredHits)) end
        if percent_ then percent_:SetText(string.format("[ %d%% ]", math.floor(progress * 100))) end
        if scanner_ then scanner_:SetStyle({ left = string.format("%.4f%%", state_.scanner * 100) }) end
        if feedback_ then
            feedback_:SetText(state_.feedbackTime > 0 and ">> " .. state_.feedback
                or state_.stage == "cracking" and ">> 扫描线经过白色信号区时按开锁，命中 3 个不同频带即可" or ">> " .. state_.feedback)
            feedback_:SetFontColor(state_.feedbackTime > 0 and C.red or C.muted)
        end
        if unlock_ then
            unlock_:SetDisabled(state_.stage ~= "cracking" or state_.cooldown > 0)
            unlock_:SetText(state_.stage == "cracking" and "开锁"
                or (state_.stage == "expired" and "已锁定" or "已同步"))
        end
        local nextSignature = state_.stage .. ":" .. state_.hits .. ":" .. math.floor(progress * #segments_)
            .. ":" .. tostring(state_.feedbackTime > 0)
        if nextSignature ~= signature_ then
            signature_ = nextSignature
            for i, band in ipairs(bands_) do
                local verified = state_.verified[i]
                band:SetStyle({ backgroundColor = verified and C.green or C.white })
                meters_[i]:SetStyle({ borderColor = verified and C.green or C.dim })
                numbers_[i]:SetFontColor(verified and C.green or C.muted)
                for _, bar in ipairs(bars_[i] or {}) do
                    bar:SetStyle({ backgroundColor = verified and { 47, 177, 132, 170 } or { 126, 150, 149, 125 } })
                end
            end
            for i, segment in ipairs(segments_) do
                segment:SetStyle({ backgroundColor = i <= math.floor(progress * #segments_)
                    and (state_.stage == "cracking" and C.white or C.green) or { 39, 59, 60, 255 } })
            end
        end
    elseif remaining_ then
        remaining_:SetText(FormatClock(Game.Wall.DefaultDuration))
    end
    -- 柜墙复用控件，但开门状态属于点位；未连接的新点位不能沿用上一柜的已开启视觉。
    if wallHint_ then
        wallHint_:SetText(wall_ and wall_.expired and "保管区任务已结束 · 所有柜门锁定，无法再搜刮"
            or "闪烁柜门可开启 · 点击柜门或按 F 连接终端")
        wallHint_:SetFontColor(wall_ and wall_.expired and C.red or C.white)
    end
    DamSafeUI.UpdateHighlight(0)
end

function DamSafeUI.UpdateLayout(force)
    if not root_ or not terminal_ then return end
    local w, h = UI.GetViewportSize()
    if not force and w == width_ and h == height_ then return end
    width_, height_ = w, h
    local inset = UI.GetSafeAreaInsets()
    local aw, ah = w - inset.left - inset.right, h - inset.top - inset.bottom
    local panelW = math.min(880, aw - 76, (ah - 60) * 1.48)
    local panelH = panelW / 1.48
    terminal_:SetStyle({ width = panelW, height = panelH })
    local compact = panelW < 650
    if feedback_ then feedback_:SetFontSize(compact and 8 or 10) end
    if percent_ then percent_:SetFontSize(compact and 10 or 13) end
    if hitCount_ then hitCount_:SetFontSize(compact and 9 or 12) end
    if terminalTime_ then terminalTime_:SetFontSize(compact and 9 or 12) end
    if unlock_ then unlock_:SetStyle({ fontSize = compact and 14 or 18 }) end
    for _, number in ipairs(numbers_) do number:SetFontSize(compact and 8 or 10) end
    if preview_ then
        local wall = preview_:FindById("damSafeWall")
        if wall then wall:SetStyle({ width = math.min(aw * 0.73, 1080), height = math.min(ah * 0.44, 430) }) end
    end
end

---@param index number 柜门在柜墙中的序号（21–30）
---@return boolean
function DamSafeUI.OpenDoor(index)
    if not DamSafeUI.IsVisible() or DamSafeUI.IsDecoding() or Loot.IsVisible() or not wall_ then return false end
    if not Session.IsActive() or wall_.expired then return false end
    local ordinal = index - DOOR_FIRST_INDEX + 1
    if ordinal < 1 or ordinal > DOOR_COLUMNS then return false end
    local chest = DOOR_CHEST_BASE + ordinal
    local locker = wall_:GetLocker(chest)
    if locker.stage == "expired" then
        DamSafeUI.Refresh()
        print("[鹰嘴坝区保险柜] 第 " .. ordinal .. " 号柜门已超时锁定，无法开启")
        return false
    end
    if locker.stage == "success" then
        return onLoot_(chest)
    end
    chest_, state_, signature_ = chest, locker, ""
    starts_ = {}
    if overlay_ then overlay_:Show() end
    DamSafeUI.UpdateLayout(true)
    DamSafeUI.Refresh()
    GameAudio.SetLoop("safe_unlock", locker.stage == "cracking")
    if terminal_ then terminal_:Animate({ keyframes = { [0] = { opacity = 0, translateY = 8 },
        [1] = { opacity = 1, translateY = 0 } }, duration = 0.18, fillMode = "forwards" }) end
    print("[鹰嘴坝区保险柜] 连接第 " .. ordinal .. " 号柜门终端，进度保留")
    return true
end

---@return boolean
function DamSafeUI.Open()
    if not wall_ or DamSafeUI.IsDecoding() or Loot.IsVisible() then return false end
    for ordinal = 1, DOOR_COLUMNS do
        local chest, index = DoorOf(ordinal)
        if wall_:GetLocker(chest).stage == "cracking" then return DamSafeUI.OpenDoor(index) end
    end
    for ordinal = 1, DOOR_COLUMNS do
        local chest, index = DoorOf(ordinal)
        if wall_:GetLocker(chest).stage == "success" and Session.HasLootRemaining(chest) then
            return DamSafeUI.OpenDoor(index)
        end
    end
    print("[鹰嘴坝区保险柜] 保管区没有可开启的柜门")
    return false
end

---@return string
function DamSafeUI.Select()
    if not DamSafeUI.IsDecoding() or not state_ then return "ignored" end
    local result = state_:Select()
    if result == "hit" then
        -- 普通频带命中播放点击声，最后一个频带命中播放开保险高潮声。
        if state_.stage == "opening" then
            GameAudio.SetLoop("safe_unlock", false)
            GameAudio.Play("safe_open")
        else
            GameAudio.Play("safe_select")
        end
    elseif result == "miss" then
        GameAudio.Play("safe_select")
    end
    DamSafeUI.Refresh()
    return result
end

---@param index number 柜墙点位 id（配置中的 wall 点位）
---@return boolean
function DamSafeUI.Show(index)
    if not root_ or not Session.IsActive() then return false end
    local info = Session.GetContainerInfo(index) --[[@as ActionContainerInfo?]]
    if not info or not info.locked or info.lockStyle ~= "wall" then return false end
    local definition = Maps.Get(Session.GetContext().map)
    local marker
    if definition then
        for _, safe in ipairs(definition.safes) do
            if safe.lockStyle == "wall" and safe.chest == index then marker = safe end
        end
    end
    if not marker then return false end
    local round = Session.GetContext().round
    if round_ ~= round then
        wall_, state_, chest_, round_ = nil, nil, 0, round
        doorStates_ = {}
    end
    if not wall_ then wall_ = Game.Wall.New(round * 127 + index * 71, DOOR_COLUMNS) end
    chest_, state_, signature_ = 0, nil, ""
    DamSafeUI.CloseDecoder()
    if context_ then context_:SetText(marker.name .. "  /  联锁保管区") end
    root_:Show()
    DamSafeUI.UpdateLayout(true)
    DamSafeUI.Refresh()
    print("[鹰嘴坝区保险柜] 显示嵌墙式柜群，点位 " .. index .. "，可开 " .. DOOR_COLUMNS .. " 个柜门")
    return true
end

function DamSafeUI.Update(dt)
    -- 倒计时属于本局整片柜墙：切到搜刮/背包页或退出柜墙界面仍照常走动，行动结束才停止。
    if not Session.IsActive() then
        if DamSafeUI.IsVisible() then DamSafeUI.Hide() end
        return
    end
    if wall_ then
        local wasExpired = wall_.expired
        wall_:Update(dt)
        if wall_.expired and not wasExpired then
            if DamSafeUI.IsDecoding() then DamSafeUI.CloseDecoder() end
            if Loot.IsLootVisible() then Loot.Close() end
            state_ = nil
        end
    end
    if not DamSafeUI.IsVisible() then return end
    DamSafeUI.UpdateLayout(false)
    if state_ and DamSafeUI.IsDecoding() then
        local previousStage = state_.stage
        state_:Update(dt)
        GameAudio.SetLoop("safe_unlock", state_.stage == "cracking")
        if previousStage == "opening" and state_.stage == "success" then
            GameAudio.SetLoop("safe_unlock", false)
            if state_.mistakes == 0 then AchievementService.OnSafeCrackedClean() end
        end
    end
    DamSafeUI.UpdateHighlight(dt)
    DamSafeUI.Refresh()
    if state_ and state_.stage == "success" and DamSafeUI.IsDecoding() then
        local chest = chest_
        state_ = nil
        if onLoot_(chest) then DamSafeUI.CloseDecoder() end
    end
end

---@param key number
---@return boolean
function DamSafeUI.HandleKey(key)
    if not DamSafeUI.IsVisible() then return false end
    if key == KEY_ESCAPE then
        if DamSafeUI.IsDecoding() then DamSafeUI.CloseDecoder() else DamSafeUI.Return() end
    elseif DamSafeUI.IsDecoding() and key == KEY_SPACE then DamSafeUI.Select()
    elseif not DamSafeUI.IsDecoding() and (key == KEY_F or key == KEY_RETURN) then DamSafeUI.Open()
    elseif key == KEY_B and not DamSafeUI.IsDecoding() then return false end
    return true
end

local function BuildTerminal()
    local children = {}
    bands_, meters_, bars_, numbers_, segments_ = {}, {}, {}, {}, {}
    local signal = UI.Panel { id = "damSafeSignal", position = "absolute", top = "5%", left = "4%", width = "92%", height = "43%",
        borderWidth = 1, borderColor = C.dim, pointerEvents = "none" }
    signal:AddChild(UI.Panel { position = "absolute", left = "4%", top = "13%", width = "92%", height = "11%",
        backgroundColor = { 86, 110, 111, 65 }, borderWidth = 1, borderColor = C.dim, pointerEvents = "none" })
    local rail = UI.Panel { position = "absolute", left = "4%", top = "13%", width = "92%", height = "11%", pointerEvents = "none" }
    for i, module in ipairs({ 1, 4, 6, 7, 10 }) do
        local center = (module - 0.5) * 10
        local widths = { 4, 4, 2.3, 7.6, 4 }
        bands_[i] = UI.Panel { position = "absolute", left = (center - widths[i] / 2) .. "%", top = 0,
            width = widths[i] .. "%", height = "100%", backgroundColor = C.white, pointerEvents = "none" }
        rail:AddChild(bands_[i])
        local barChildren = {}
        bars_[i] = {}
        for j = 1, 11 do
            local bar = UI.Panel { width = "100%", flexGrow = 1, flexBasis = 0, backgroundColor = { 126, 150, 149, 125 }, pointerEvents = "none" }
            bars_[i][j], barChildren[j] = bar, bar
        end
        meters_[i] = UI.Panel { id = "damSafeModule" .. module, position = "absolute", left = (4 + (center - 3.5) * 0.92) .. "%",
            top = "31%", width = "7%", height = "50%", padding = 3, gap = 3,
            borderWidth = 1, borderColor = C.dim, pointerEvents = "none", children = barChildren }
        signal:AddChild(meters_[i])
        numbers_[i] = Label(string.format("[ %02d ]", module), 10, C.muted, { position = "absolute",
            left = (4 + (center - 4) * 0.92) .. "%", top = "85%", width = "8%", height = "11%", textAlign = "center", verticalAlign = "middle" })
        signal:AddChild(numbers_[i])
    end
    scanner_ = UI.Panel { id = "damSafeScanner", position = "absolute", left = "1%", top = -6, width = 3, bottom = -6,
        backgroundColor = C.white, pointerEvents = "none", zIndex = 3 }
    rail:AddChild(scanner_)
    signal:AddChild(rail)
    children[#children + 1] = signal
    children[#children + 1] = Decoration("circuit", { position = "absolute", left = "25%", top = "59%", width = "24%", height = "22%" })
    for i, module in ipairs({ 1, 4, 6, 7, 10 }) do
        children[#children + 1] = Label(string.format("[ %02d ]", module), 10, C.dim, { position = "absolute",
            left = i <= 2 and "13%" or "53%", top = (i <= 2 and 58 + (i - 1) * 15 or 58 + (i - 3) * 8) .. "%",
            width = "10%", height = "7%", verticalAlign = "middle" })
    end
    local ring = UI.Panel { position = "absolute", left = "68%", top = "54%", width = "24%", height = "34%",
        pointerEvents = "box-none", justifyContent = "center", alignItems = "center", children = {
            Decoration("ring", { position = "absolute", left = 0, top = 0, width = "100%", height = "100%" }) } }
    unlock_ = Button("开锁", function() DamSafeUI.Select() end, { id = "damSafeUnlock", width = "86%", height = "86%",
        borderRadius = 100, borderWidth = 0, fontSize = 18, fontWeight = "bold", textColor = C.green,
        disabledTextColor = C.muted, backgroundColor = { 10, 48, 34, 12 },
        hoverBackgroundColor = { 20, 93, 61, 75 }, pressedBackgroundColor = { 20, 132, 82, 95 } })
    -- 和扫描相位在按下的同一帧判定；松手不再提交，右键也不参与。
    unlock_.OnPointerDown = function(button, event)
        UI.Button.OnPointerDown(button, event)
        if event:IsPrimaryAction() and not button:IsDisabled() then DamSafeUI.Select() end
    end
    unlock_.OnClick = function() end
    ring:AddChild(unlock_)
    hitCount_ = Label(string.format("命中 0 / %d", Game.RequiredHits), 12, C.green, { id = "damSafeHitCount", position = "absolute",
        left = 0, top = "100%", width = "100%", height = 20, textAlign = "center", verticalAlign = "middle" })
    ring:AddChild(hitCount_)
    children[#children + 1] = ring
    feedback_ = Label(">> 扫描线经过白色信号区时按开锁___", 10, C.muted, { position = "absolute", left = "3%", top = "89%", width = "76%", height = "5%", verticalAlign = "middle" })
    percent_ = Label("[ 0% ]", 13, C.muted, { position = "absolute", right = "3%", top = "89%", width = "18%", height = "5%", textAlign = "right", verticalAlign = "middle" })
    children[#children + 1], children[#children + 2] = feedback_, percent_
    for i = 1, 64 do segments_[i] = UI.Panel { flexGrow = 1, flexBasis = 0, height = "100%", pointerEvents = "none" } end
    children[#children + 1] = UI.Panel { id = "damSafeAutoProgress", position = "absolute", left = "3%", bottom = "4%", width = "94%", height = "1.8%",
        flexDirection = "row", gap = 2, borderWidth = 1, borderColor = C.dim, pointerEvents = "none", children = segments_ }
    terminalTime_ = Label("剩余 01:48", 12, C.green, { id = "damSafeTerminalTime", position = "absolute",
        right = "3%", top = 0, width = "30%", height = 5, textAlign = "right" })
    children[#children + 1] = terminalTime_
    children[#children + 1] = Decoration("frame", { position = "absolute", left = 0, top = 0, width = "100%", height = "100%", zIndex = 5 })
    children[#children + 1] = Button("×", function() DamSafeUI.CloseDecoder() end, { id = "damSafeDecoderClose",
        position = "absolute", left = "100%", marginLeft = 10, top = 0, width = 36, height = 36, fontSize = 25 })
    terminal_ = UI.Panel { id = "damSafeTerminal", width = 880, height = 594, borderWidth = 1, borderColor = C.line,
        backgroundGradient = { direction = "to-bottom", from = { 19, 39, 44, 250 }, to = { 12, 29, 32, 250 } },
        boxShadow = { { x = 0, y = 8, blur = 28, color = { 0, 0, 0, 160 } } }, children = children }
    return UI.Panel { id = "damSafeDecoderOverlay", position = "absolute", left = 0, top = 0, right = 0, bottom = 0,
        backgroundColor = { 4, 12, 17, 225 }, pointerEvents = "auto", visible = false, zIndex = 100,
        children = { UI.SafeAreaView { width = "100%", height = "100%", justifyContent = "center", alignItems = "center",
            children = { terminal_, Label("SPACE / 点击开锁    ·    命中 3 个不同白色信号区即开启    ·    ESC 退出", 10, C.muted,
                { position = "absolute", bottom = 10, left = 0, width = "100%", textAlign = "center" }) } } } }
end

function DamSafeUI.Build(onReturn, onLoot, onInventory)
    onReturn_, onLoot_ = onReturn, onLoot
    doors_, doorOpen_ = {}, false
    doorHighlights_, doorCovers_, doorCoverLabels_, doorStates_ = {}, {}, {}, {}
    pulseTime_ = 0
    local columns = {}
    for col = 1, DOOR_COLUMNS do
        local cells = {}
        for row = 1, 5 do
            local index = (row - 1) * DOOR_COLUMNS + col
            local door = UI.Panel { id = "damSafeDoor" .. index, width = "100%", flexGrow = 1, flexBasis = 0,
                backgroundImage = DamSafeUI.Images[1], backgroundFit = "fill", borderWidth = 1,
                borderColor = { 113, 103, 58, 255 }, pointerEvents = "none" }
            if row == 2 or row == 4 then door:AddChild(UI.Panel { position = "absolute", left = "7%", top = "7%",
                width = "22%", height = 2, backgroundColor = C.white, pointerEvents = "none" }) end
            local ordinal = row == DOOR_ROW and col or nil
            if ordinal then
                door:SetStyle({ pointerEvents = "auto" })
                door.props.onPointerDown = function(event) starts_[event.pointerId] = { x = event.x, y = event.y } end
                door.props.onPointerCancel = function(event) starts_[event.pointerId] = nil end
                door.props.onClick = function(_, event)
                    if event and not event:IsPrimaryAction() then return end
                    if event then
                        local start = starts_[event.pointerId]
                        starts_[event.pointerId] = nil
                        if not start or math.abs(event.x - start.x) > 12 or math.abs(event.y - start.y) > 12 then return end
                    end
                    DamSafeUI.OpenDoor(index)
                end
                doorHighlights_[index] = UI.Panel { id = "damSafeDoorHighlight" .. index, position = "absolute",
                    left = 0, top = 0, right = 0, bottom = 0, borderWidth = 2, borderColor = C.green,
                    backgroundColor = { 47, 239, 160, 66 }, opacity = 0, visible = false, pointerEvents = "none", zIndex = 3 }
                door:AddChild(doorHighlights_[index])
                local coverLabel = Label("已开启", 9, C.green, { id = "damSafeDoorStateLabel" .. index, width = "100%",
                    height = "100%", textAlign = "center", verticalAlign = "middle", pointerEvents = "none" })
                doorCoverLabels_[index] = coverLabel
                doorCovers_[index] = UI.Panel { id = "damSafeDoorState" .. index, position = "absolute", left = "3%", top = "8%",
                    right = "3%", bottom = "8%", backgroundColor = { 5, 14, 14, 250 }, borderWidth = 1, borderColor = C.green,
                    visible = false, pointerEvents = "none", children = { coverLabel } }
                door:AddChild(doorCovers_[index])
            end
            doors_[index], cells[row] = door, door
        end
        columns[col] = UI.Panel { flexGrow = 1, flexBasis = 0, height = "100%", gap = 3, pointerEvents = "box-none", children = cells }
    end
    local wall = UI.Panel { id = "damSafeWall", width = 1000, height = 340, position = "absolute", top = "30%", alignSelf = "center",
        padding = 8, flexDirection = "row", gap = 6, borderWidth = 5, borderColor = { 49, 51, 32, 255 },
        backgroundColor = { 12, 22, 20, 255 }, boxShadow = { { x = 0, y = 12, blur = 18, color = { 0, 0, 0, 170 } } },
        pointerEvents = "box-none", children = columns }
    wallHint_ = Label("闪烁柜门可开启 · 点击柜门或按 F 连接终端", 12, C.white,
        { position = "absolute", top = "79%", width = "100%", textAlign = "center" })
    remaining_ = Label(FormatClock(Game.Wall.DefaultDuration), 25, C.red, { id = "damSafeCountdown", width = "100%", height = 39,
        verticalAlign = "middle", textAlign = "center" })
    openedLabel_ = Label("已开启 0 / " .. DOOR_COLUMNS, 10, C.muted, { id = "damSafeOpenedCount", width = "100%", height = 20,
        verticalAlign = "middle", textAlign = "center" })
    context_ = Label("联锁保管区", 11, C.muted, { position = "absolute", bottom = 16, left = 16, width = "72%" })
    preview_ = UI.Panel { width = "100%", height = "100%", children = {
        Decoration("room", { position = "absolute", left = 0, top = 0, width = "100%", height = "100%" }),
        UI.SafeAreaView { width = "100%", height = "100%", alignItems = "center", pointerEvents = "box-none", children = {
            wall,
            UI.Panel { position = "absolute", top = "10%", width = 188, height = 96, borderWidth = 1, borderColor = { 146, 60, 59, 255 },
                backgroundColor = { 21, 26, 26, 230 }, pointerEvents = "none", children = {
                    Label("保管区倒计时", 11, { 218, 88, 84, 255 }, { width = "100%", height = 32, textAlign = "center",
                        verticalAlign = "middle", backgroundColor = { 59, 24, 25, 220 } }), remaining_, openedLabel_ } },
            Button("‹ 返回地图", function() DamSafeUI.Return() end, { id = "damSafeBack", position = "absolute", left = 16, top = 16, width = 120, height = 38 }),
            Button("背包  /  B", function() starts_ = {}; onInventory() end, { id = "damSafeInventory", position = "absolute", right = 16, bottom = 16, width = 106, height = 38 }),
            Label("鹰嘴坝区  /  联锁行动", 11, C.white, { position = "absolute", top = 23, right = 20, textAlign = "right" }),
            wallHint_, context_,
        } },
    } }
    overlay_ = BuildTerminal()
    root_ = UI.Panel { id = "damSafeScreen", position = "absolute", left = 0, top = 0, right = 0, bottom = 0,
        visible = false, zIndex = 30, pointerEvents = "auto", children = { preview_, overlay_ } }
    return root_
end

return DamSafeUI
