-- 行动部署 UI：沿用 2D 脚手架的声明式控件树，地图 / 模式切换只更新引用。
local UI = require("urhox-libs/UI")
local Data = require("DeploymentConfig")
local Inventory = require("TradeInventory")
local DeploymentUI = {}

local C = {
    bg = { 11, 18, 21, 255 }, surface = { 19, 29, 32, 240 },
    border = { 58, 76, 79, 255 }, white = { 231, 238, 233, 255 },
    muted = { 139, 158, 158, 255 }, dim = { 89, 112, 112, 255 },
    green = { 72, 225, 172, 255 }, amber = { 241, 184, 91, 255 },
}

---@type Panel?
local root_ = nil
---@type Panel?
local backdrop_ = nil
---@type Panel?
local content_ = nil
---@type Panel?
local left_ = nil
---@type ScrollView?
local mapList_ = nil
---@type Panel?
local right_ = nil
---@type Panel?
local hero_ = nil
---@type Panel?
local heroCaption_ = nil
---@type Panel?
local info_ = nil
---@type Panel?
local footer_ = nil
---@type Button?
local deploy_ = nil
---@type Panel[]
local mapCards_ = {}
---@type Panel[]
local modeCards_ = {}
---@type Panel[]
local markers_ = {}
---@type Label[]
local markerNames_ = {}
---@type Label[]
local mapFeeLabels_ = {}
---@type Label[]
local modeFeeLabels_ = {}
local mapIndex_ = 1
local modeIndex_ = 1
local balance_ = Inventory:GetBalance()
---@type number?
local previewBalance_ = nil
local width_ = -1
local height_ = -1
local compact_ = false
local startAction_ = function() end
local prepareAction_ = function() end

local function Text(id, text, size, color, props)
    local p = props or {}
    p.id, p.text, p.fontSize = id, text, size
    p.fontColor = color or C.white
    p.fontWeight = p.fontWeight or "normal"
    return UI.Label(p)
end

local function Button(id, text, callback, props)
    local p = props or {}
    p.id, p.text = id, text
    p.fontSize = p.fontSize or 11
    p.fontWeight = "bold"
    p.height = p.height or 42
    p.borderRadius = 0
    p.borderWidth = p.borderWidth or 1
    p.borderColor = p.borderColor or C.border
    p.backgroundColor = p.backgroundColor or { 22, 34, 36, 255 }
    p.hoverBackgroundColor = p.hoverBackgroundColor or { 38, 55, 57, 255 }
    p.pressedBackgroundColor = p.pressedBackgroundColor or { 12, 24, 27, 255 }
    p.textColor = p.textColor or C.white
    p.boxShadow = false
    p.onClick = function(widget, event)
        if event and not event:IsPrimaryAction() then return end
        callback(widget)
    end
    return UI.Button(p)
end

local function SetText(id, text, color)
    if not root_ then return end
    local label = root_:FindById(id) --[[@as Label?]]
    if label then
        label:SetText(text)
        if color then label:SetFontColor(color) end
    end
end

local function Tag(text, color)
    return Text(nil, text, 8, color, {
        paddingHorizontal = 8, height = 23, verticalAlign = "middle",
        borderWidth = 1, borderColor = color, backgroundColor = { 11, 23, 25, 190 },
        fontWeight = "bold", letterSpacing = 1,
    })
end

local function SectionTitle(left, right)
    return UI.Panel {
        height = 30, flexDirection = "row", alignItems = "center", gap = 8,
        children = { Text(nil, left, 10, C.white, { fontWeight = "bold" }),
            UI.Spacer(), Text(nil, right, 8, C.dim, { letterSpacing = 1 }) },
    }
end

local function CreateMapList()
    local cards = {}
    for i, map in ipairs(Data.Maps) do
        local implemented = Data.IsImplemented(i)
        mapFeeLabels_[i] = Text("mapFee" .. i, "", 9, implemented and C.green or C.dim, { fontWeight = "bold" })
        local card = UI.Panel {
            id = "mapCard" .. i, width = "100%", height = 108, flexShrink = 0,
            overflow = "hidden",
            backgroundImage = map.image, backgroundFit = "cover", borderWidth = 1,
            borderColor = C.border, pointerEvents = "auto",
            onClick = function(_, event)
                if event and not event:IsPrimaryAction() then return end
                if not implemented then
                    UI.Toast.Show(map.name .. "尚未开放，敬请期待", { duration = 2, variant = "info" })
                    return
                end
                DeploymentUI.SelectMap(i)
            end,
            children = {
                UI.Panel { position = "absolute", top = 0, left = 0, right = 0, bottom = 0,
                    pointerEvents = "none", backgroundGradient = { direction = "to-bottom",
                        from = { 8, 17, 18, 100 }, to = { 8, 17, 18, 245 } } },
                -- 未实现地图整体压暗并去饱和，视觉上明确不可选。
                UI.Panel { id = "mapDim" .. i, position = "absolute", top = 0, left = 0, right = 0, bottom = 0,
                    backgroundColor = { 8, 17, 18, 168 }, visible = not implemented, pointerEvents = "none" },
                Text(nil, map.code, 8, C.muted, { position = "absolute", top = 10, left = 12, letterSpacing = 2 }),
                Text("mapLock" .. i, "尚未开放", 8, C.amber, {
                    position = "absolute", top = 10, right = 10, fontWeight = "bold", visible = not implemented,
                }),
                Text("mapCheck" .. i, "已选择", 8, C.green, {
                    position = "absolute", top = 10, right = 10, fontWeight = "bold", visible = i == 1,
                }),
                UI.Panel { position = "absolute", left = 12, right = 10, bottom = 10, gap = 4,
                    pointerEvents = "none", children = {
                        Text("mapName" .. i, map.name, 14, implemented and C.white or C.muted, {
                            fontWeight = "bold", width = "100%", whiteSpace = "normal", maxLines = 2,
                        }),
                        mapFeeLabels_[i],
                    } },
            },
        }
        mapCards_[i], cards[i] = card, card
    end
    mapList_ = UI.ScrollView {
        id = "mapList", width = "100%", flexGrow = 1, flexBasis = 0, minHeight = 0,
        gap = 10, scrollY = true, scrollX = false, bounces = false,
        showScrollbar = true, paddingRight = 6, children = cards,
    }
    left_ = UI.Panel {
        width = 222, height = "100%", gap = 9,
        children = {
            SectionTitle("选择战区", string.format("%02d / SECTORS", #Data.Maps)),
            mapList_,
            Text(nil, "上下滑动选择地图", 9, C.muted, { height = 20, verticalAlign = "middle" }),
        },
    }
    return left_
end

local function CreateHero()
    local markerWidgets = {}
    for i = 1, 3 do
        markerNames_[i] = Text(nil, "", 9, C.white, {
            backgroundColor = { 8, 21, 24, 205 }, paddingHorizontal = 7,
            height = 23, verticalAlign = "middle", fontWeight = "bold",
        })
        local diamond = UI.Panel { width = 11, height = 11, rotate = 45,
            backgroundColor = i == 3 and C.green or C.amber,
            borderWidth = 2, borderColor = { 13, 26, 27, 255 }, pointerEvents = "none" }
        markers_[i] = UI.Panel {
            position = "absolute", left = "30%", top = "40%", gap = 5,
            alignItems = "center", pointerEvents = "none", children = { diamond, markerNames_[i] },
        }
        markerWidgets[i] = markers_[i]
    end
    heroCaption_ = UI.Panel {
        position = "absolute", left = 22, right = 18, bottom = 22, gap = 6,
        pointerEvents = "none", children = {
            Text("heroEnglish", Data.Maps[1].english .. " / " .. Data.Maps[1].code, 9, C.green, {
                letterSpacing = 3, fontWeight = "bold", width = "100%", maxLines = 1,
            }),
            Text("heroName", Data.Maps[1].name, 30, C.white, {
                fontWeight = "bold", letterSpacing = 3, width = "100%", whiteSpace = "normal", maxLines = 2,
            }),
            Text("heroTerrain", Data.Maps[1].terrain, 10, C.muted),
        },
    }
    hero_ = UI.Panel {
        id = "mapHero", flexGrow = 1, flexBasis = 0, width = "100%", minHeight = 120,
        backgroundImage = Data.Maps[1].image, backgroundFit = "cover",
        borderWidth = 1, borderColor = C.border, overflow = "hidden", pointerEvents = "none",
        children = {
            UI.Panel { position = "absolute", top = 0, left = 0, right = 0, bottom = 0,
                pointerEvents = "none", backgroundGradient = { direction = "to-bottom",
                    from = { 5, 15, 18, 10 }, to = { 6, 15, 19, 233 } } },
            UI.Panel { position = "absolute", top = 14, left = 16, right = 16,
                flexDirection = "row", alignItems = "center", pointerEvents = "none",
                children = { Tag("区域情报", C.green), UI.Spacer(),
                    Text("heroCoordinates", Data.Maps[1].coordinates, 8, C.white, { letterSpacing = 1 }) } },
            UI.Panel { position = "absolute", top = 0, left = 0, right = 0, bottom = 0,
                pointerEvents = "none", children = markerWidgets },
            heroCaption_,
            UI.Panel { position = "absolute", right = 16, bottom = 22, gap = 5, alignItems = "flex-end",
                pointerEvents = "none", children = {
                    Text(nil, "◆ 高价值区   ◆ 撤离点", 8, C.muted),
                    Text(nil, "概念场景 · 非实战地图", 8, C.dim),
                } },
        },
    }
    info_ = UI.Panel {
        id = "mapInfo", height = 110, paddingHorizontal = 16, paddingVertical = 12,
        backgroundColor = C.surface, borderWidth = 1, borderColor = C.border, gap = 10,
        children = {
            UI.Panel { flexDirection = "row", height = 22, gap = 12, alignItems = "center",
                children = { Text("duration", "行动时长  25 分钟", 10, C.white),
                    UI.Spacer(), Text("weather", "黄昏 · 晴", 9, C.muted) } },
            Text("mapDescription", "", 10, C.muted, { width = "100%", whiteSpace = "normal", maxLines = 2 }),
            Text("lootInfo", "", 9, C.green),
        },
    }
    return UI.Panel {
        flexGrow = 1, flexBasis = 0, minWidth = 0, height = "100%", gap = 12,
        children = { hero_, info_ },
    }
end

local function CreateModes()
    local cards = {}
    for i, modeId in ipairs(Data.Maps[mapIndex_].modes) do
        local mode = Data.Modes[modeId]
        modeFeeLabels_[i] = Text("modeFee" .. i, "", 10, mode.color, { fontWeight = "bold" })
        modeCards_[i] = UI.Panel {
            id = "modeCard" .. i, width = "100%", height = 112, padding = 12,
            backgroundColor = { 19, 30, 33, 255 }, borderWidth = 1, borderColor = C.border, gap = 5,
            onClick = function(_, event)
                if event and not event:IsPrimaryAction() then return end
                DeploymentUI.SelectMode(i)
            end,
            children = {
                UI.Panel { height = 25, flexDirection = "row", alignItems = "center", gap = 8,
                    pointerEvents = "none", children = {
                        Text("modeName" .. i, mode.name, 17, mode.color, { fontWeight = "bold" }),
                        Text("modeEnglish" .. i, mode.english, 7, C.dim, { letterSpacing = 1 }), UI.Spacer(),
                        Text("modeCheck" .. i, "◇", 14, mode.color),
                    } },
                Text("modeDescription" .. i, mode.description, 9, C.muted, {
                    width = "100%", whiteSpace = "normal", maxLines = 2, lineHeight = 1.25,
                }),
                modeFeeLabels_[i],
            },
        }
        cards[i] = modeCards_[i]
    end
    deploy_ = Button("deployButton", "开始行动  →", function() DeploymentUI.StartAction() end, {
        width = "100%", height = 52, fontSize = 14, backgroundColor = C.green,
        hoverBackgroundColor = { 105, 244, 193, 255 }, pressedBackgroundColor = { 41, 167, 130, 255 },
        borderWidth = 0, textColor = { 8, 30, 26, 255 },
    })
    local action = UI.Panel {
        id = "actionSection", width = "100%", paddingTop = 13,
        borderTopWidth = 1, borderTopColor = C.border,
        children = { deploy_ },
    }
    right_ = UI.Panel {
        id = "deploymentOptions", width = 284, height = "100%", backgroundColor = { 15, 25, 29, 244 },
        paddingHorizontal = 16, paddingVertical = 12, gap = 10,
        borderWidth = 1, borderColor = C.border,
        children = {
            SectionTitle("行动模式", "CLEARANCE"), cards[1], cards[2],
            UI.Panel { id = "modeIntel", flexDirection = "row", gap = 10, height = 29,
                alignItems = "center", children = {
                    Text("risk", "威胁  中等", 9, C.amber), UI.Spacer(), Text("reward", "进阶物资", 9, C.green),
                } },
            action,
            Text("costNote", "UI 预览 · 不会扣币或开始匹配", 8, C.dim, { width = "100%", textAlign = "center" }),
            UI.Spacer(),
        },
    }
    return right_
end

---@param onStartAction function
---@param onOpenTrade? function
---@param onPrepare? function
---@return Panel
---@param onSafeCases? function
---@param onLeaderboard? function
function DeploymentUI.Build(onStartAction, onOpenTrade, onPrepare, onSafeCases, onLeaderboard)
    startAction_ = onStartAction
    prepareAction_ = onPrepare or function() end
    backdrop_ = UI.Panel {
        position = "absolute", top = 0, left = 0, right = 0, bottom = 0,
        backgroundImage = Data.Maps[1].image, backgroundFit = "cover", imageTint = { 73, 95, 96, 255 },
        opacity = 0.25, pointerEvents = "none", zIndex = -2,
    }
    content_ = UI.Panel {
        id = "deploymentContent", flexGrow = 1, flexBasis = 0, width = "100%",
        flexDirection = "row", gap = 18, minHeight = 0,
        children = { CreateMapList(), CreateHero(), CreateModes() },
    }
    footer_ = UI.Panel {
        id = "deploymentFooter", height = 48, flexDirection = "row", alignItems = "center", gap = 14,
        borderTopWidth = 1, borderTopColor = { 62, 80, 80, 140 },
        children = {
            Text(nil, "01", 10, C.green, { fontWeight = "bold" }), Text(nil, "选择地图", 10, C.white),
            Text(nil, "────", 10, C.dim), Text(nil, "02", 10, C.green, { fontWeight = "bold" }),
            Text(nil, "选择模式", 10, C.white), Text(nil, "────", 10, C.dim),
            Text(nil, "03", 10, C.dim), Text(nil, "确认行动", 10, C.muted),
        },
    }
    root_ = UI.Panel {
        id = "deploymentScreen", position = "absolute", top = 0, left = 0, right = 0, bottom = 0,
        backgroundColor = C.bg, zIndex = 50, visible = true,
        children = {
            backdrop_,
            UI.Panel { position = "absolute", top = 0, left = 0, right = 0, bottom = 0, pointerEvents = "none", zIndex = -1,
                backgroundGradient = { direction = "to-bottom", from = { 6, 14, 17, 180 }, to = { 6, 14, 17, 230 } } },
            UI.SafeAreaView {
                width = "100%", height = "100%", paddingLeft = 28, paddingRight = 28, paddingTop = 16, paddingBottom = 6, gap = 14, zIndex = 1,
                children = {
                    UI.Panel { id = "deploymentHeader", height = 58, flexDirection = "row", alignItems = "center", gap = 16,
                        children = {
                            UI.Panel { width = 3, height = 33, backgroundColor = C.green },
                            UI.Panel { gap = 4, children = {
                                Text(nil, "行动部署", 23, C.white, { fontWeight = "bold", letterSpacing = 3 }),
                                Text(nil, "OPERATION SELECT / 战区选择", 8, C.dim, { letterSpacing = 2 }),
                            } },
                            UI.Spacer(),
                            Button("openLeaderboard", "财富榜", function()
                                if onLeaderboard then onLeaderboard() end
                            end, { width = 82, height = 34, fontSize = 10, borderColor = C.amber, textColor = C.amber }),
                            Button("openSafeCases", "每日安全箱", function()
                                if onSafeCases then onSafeCases() end
                            end, { width = 108, height = 34, fontSize = 10, borderColor = C.green, textColor = C.green }),
                            Button("openLoadout", "装备整备", function()
                                DeploymentUI.Hide()
                                prepareAction_()
                            end, { width = 95, height = 34, fontSize = 10 }),
                            Button("openTrade", "交易行  ⇄", function()
                                if onOpenTrade then onOpenTrade() end
                            end, { width = 105, height = 34, fontSize = 10,
                                borderColor = C.green, textColor = C.green,
                                backgroundColor = { 13, 37, 32, 255 } }),
                            UI.Panel { gap = 4, alignItems = "flex-end", children = {
                                Text("headerBalance", "286,500", 18, C.white, { fontWeight = "bold", letterSpacing = 1 }),
                                Text(nil, "信用点 · 可用余额", 9, C.muted),
                            } },
                        } },
                    content_, footer_,
                },
            },
        },
    }
    DeploymentUI.Refresh()
    print(string.format("[部署UI] 概念界面创建：%d 张地图，模式按地图配置，仅展示费用，不扣币", #Data.Maps))
    return root_
end

function DeploymentUI.Refresh()
    if not root_ then return end
    balance_ = previewBalance_ or Inventory:GetBalance()
    local map, mode = Data.Maps[mapIndex_], Data.GetMode(mapIndex_, modeIndex_)
    local fee = map.fees[modeIndex_] --[[@as number]]
    local enough = balance_ >= fee
    for i, card in ipairs(mapCards_) do
        card:SetStyle({ borderColor = i == mapIndex_ and mode.color or C.border,
            borderWidth = i == mapIndex_ and 2 or 1 })
        local check = root_:FindById("mapCheck" .. i)
        if check then check:SetVisible(i == mapIndex_) end
        -- 使用切入该地图后实际可选的模式，避免把其他地图的绝密费用标在鹰嘴坝区/青溪峡谷上。
        local previewIndex = Data.ResolveModeIndex(i, map.modes[modeIndex_])
        local previewMode = Data.GetMode(i, previewIndex)
        mapFeeLabels_[i]:SetText(Data.FormatFee(Data.Maps[i].fees[previewIndex]) .. " / " .. previewMode.name)
        mapFeeLabels_[i]:SetFontColor(previewMode.color)
    end
    for i, card in ipairs(modeCards_) do
        local cardMode = Data.GetMode(mapIndex_, i)
        card:SetStyle({ borderColor = i == modeIndex_ and cardMode.color or C.border,
            backgroundColor = i == modeIndex_ and cardMode.dark or { 19, 30, 33, 255 },
            borderLeftWidth = i == modeIndex_ and 3 or 1 })
        SetText("modeName" .. i, cardMode.name, cardMode.color)
        SetText("modeEnglish" .. i, cardMode.english)
        SetText("modeDescription" .. i, cardMode.description)
        SetText("modeCheck" .. i, i == modeIndex_ and "◆" or "◇", cardMode.color)
        modeFeeLabels_[i]:SetText(Data.FormatFee(map.fees[i]) .. " / 次")
        modeFeeLabels_[i]:SetFontColor(cardMode.color)
    end
    if hero_ then hero_:SetStyle({ backgroundImage = map.image }) end
    if backdrop_ then backdrop_:SetStyle({ backgroundImage = map.image }) end
    for i, marker in ipairs(markers_) do
        local point = map.points[i]
        marker:SetStyle({ left = point.x .. "%", top = point.y .. "%", marginLeft = -35 })
        markerNames_[i]:SetText(point.name)
    end
    SetText("heroName", map.name)
    SetText("heroEnglish", map.english .. " / " .. map.code, mode.color)
    SetText("heroTerrain", map.terrain)
    SetText("heroCoordinates", map.coordinates)
    SetText("duration", "行动时长  " .. map.duration)
    SetText("weather", map.weather)
    SetText("mapDescription", map.description)
    SetText("lootInfo", "区域资源  /  " .. map.loot, mode.color)
    SetText("risk", "威胁  " .. map.risk[modeIndex_], C.amber)
    SetText("reward", mode.reward, mode.color)
    SetText("headerBalance", Data.FormatMoney(balance_))
    if deploy_ then
        deploy_:SetText(enough and "开始行动  →" or "信用点不足")
        deploy_:SetDisabled(not enough)
        deploy_:SetStyle({ backgroundColor = mode.color, hoverBackgroundColor = mode.color,
            pressedBackgroundColor = mode.dark, disabledBackgroundColor = { 42, 51, 53, 255 } })
    end
end

-- 键盘切换时同步滚动，确保当前地图卡片始终在列表可视区。
local function EnsureMapVisible()
    if not mapList_ then return end
    UI.Layout()
    mapList_:UpdateContentSize()
    local card = mapCards_[mapIndex_]:GetLayout()
    local viewport = mapList_:GetLayout()
    local _, scrollY = mapList_:GetScroll()
    if card.y < scrollY then
        mapList_:SetScroll(0, card.y)
    elseif card.y + card.h > scrollY + viewport.h then
        mapList_:SetScroll(0, card.y + card.h - viewport.h)
    end
end

function DeploymentUI.SelectMap(index)
    if not Data.Maps[index] then return end
    -- 未实现地图不能选中：卡片置灰，键盘/代码调用同样拒绝，避免详情与底图错配。
    if not Data.IsImplemented(index) then
        print("[部署UI] " .. Data.Maps[index].name .. "尚未开放，忽略选择")
        return
    end
    local modeId = Data.Maps[mapIndex_].modes[modeIndex_]
    mapIndex_ = index
    modeIndex_ = Data.ResolveModeIndex(index, modeId)
    DeploymentUI.Refresh()
    EnsureMapVisible()
    print("[部署UI] 地图切换：" .. Data.Maps[index].name)
end

function DeploymentUI.SelectMode(index)
    if not Data.Maps[mapIndex_].modes[index] then return end
    modeIndex_ = index
    DeploymentUI.Refresh()
    print("[部署UI] 模式切换：" .. Data.GetMode(mapIndex_, index).name)
end

function DeploymentUI.StartAction()
    if not DeploymentUI.IsVisible() then return end
    local map = Data.Maps[mapIndex_]
    local mode = Data.GetMode(mapIndex_, modeIndex_)
    if balance_ < map.fees[modeIndex_] then return end
    -- 未实现地图即使被绕过选中也不进入行动，避免用错误的底图开局。
    if not Data.IsImplemented(mapIndex_) then
        UI.Toast.Show(map.name .. "尚未开放，敬请期待", { duration = 2, variant = "info" })
        return
    end
    -- 未装备胸挂/背包也能进入行动：空手进局是允许的，搜刮时按容器容量自然受限。
    DeploymentUI.Hide()
    print("[部署UI] 开始本地行动：" .. map.name .. " / " .. mode.name .. "，不扣币、不发起匹配")
    startAction_(map.name, mode.name)
end

function DeploymentUI.Show()
    if root_ then root_:Show() end
    DeploymentUI.Refresh()
end

function DeploymentUI.Hide()
    if root_ then root_:Hide() end
end

function DeploymentUI.IsVisible()
    return root_ ~= nil and root_:IsVisible()
end

-- 只用于部署预览测试，不修改交易账户；返回交易行后清除覆盖。
function DeploymentUI.SetPreviewBalance(balance)
    previewBalance_ = math.max(0, math.floor(balance))
    DeploymentUI.Refresh()
end

function DeploymentUI.UseInventoryBalance()
    previewBalance_ = nil
    DeploymentUI.Refresh()
end

function DeploymentUI.UpdateLayout()
    if not root_ then return end
    local w, h = UI.GetViewportSize()
    if w == width_ and h == height_ then return end
    width_, height_ = w, h
    compact_ = w < 1100 or h < 590
    if left_ then left_:SetWidth(compact_ and 165 or 222) end
    for i, card in ipairs(mapCards_) do
        card:SetHeight(compact_ and 92 or 108)
        local name = root_:FindById("mapName" .. i) --[[@as Label?]]
        if name then name:SetFontSize(compact_ and 11 or 14) end
    end
    if right_ then right_:SetStyle({ width = compact_ and 240 or 284,
        paddingHorizontal = compact_ and 12 or 16, paddingVertical = compact_ and 8 or 12,
        gap = compact_ and 5 or 10 }) end
    if content_ then content_:SetStyle({ gap = compact_ and 12 or 18 }) end
    if info_ then info_:SetHeight(110) end
    for _, card in ipairs(modeCards_) do card:SetStyle({ height = 112, padding = compact_ and 7 or 12, gap = compact_ and 2 or 5 }) end
    local action = root_:FindById("actionSection")
    if action then action:SetStyle({ paddingTop = compact_ and 6 or 13 }) end
    for i, modeId in ipairs(Data.Maps[mapIndex_].modes) do
        SetText("modeDescription" .. i, Data.Modes[modeId].description)
    end
    if heroCaption_ then heroCaption_:SetStyle({ left = compact_ and 14 or 22, bottom = compact_ and 16 or 22 }) end
    local heroTitle = root_:FindById("heroName") --[[@as Label?]]
    if heroTitle then heroTitle:SetFontSize(compact_ and 23 or 30) end
    if footer_ then footer_:SetHeight(compact_ and 38 or 48) end
    local header = root_:FindById("deploymentHeader")
    if header then header:SetHeight(compact_ and 48 or 58) end
    if deploy_ then deploy_:SetHeight(compact_ and 42 or 52) end
    EnsureMapVisible()
end

-- 键盘左右切换只停在已实现的地图上，未开放的卡片不能被选为当前战区。
---@param step number 1 或 -1
---@return number?
local function NextImplementedMap(step)
    local count = #Data.Maps
    for offset = 1, count - 1 do
        local candidate = ((mapIndex_ - 1 + step * offset) % count) + 1
        if Data.IsImplemented(candidate) then return candidate end
    end
    return nil
end

function DeploymentUI.HandleKey(key)
    if not DeploymentUI.IsVisible() then return false end
    if key == KEY_LEFT or key == KEY_RIGHT then
        local target = NextImplementedMap(key == KEY_RIGHT and 1 or -1)
        if target then DeploymentUI.SelectMap(target) end
    elseif key == KEY_1 then DeploymentUI.SelectMode(1)
    elseif key == KEY_2 then DeploymentUI.SelectMode(2)
    elseif key == KEY_RETURN then DeploymentUI.StartAction() end
    return true
end

return DeploymentUI
