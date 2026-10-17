-- 启动资源门控：先下载真实图片，再分帧预热同一 UI context 的图片缓存。
-- 基于 scaffold-2d 的 Start / Update / Stop 生命周期，不另建渲染 context。
local UI = require("urhox-libs/UI")
local ImageCache = require("urhox-libs/UI/Core/ImageCache")
local ResourcePreloader = {}
local MAX_IMAGES_PER_FRAME = 2
local FRAME_BUDGET_MS = 4
local DOWNLOAD_IDLE_TIMEOUT = 90
local COLORS = {
    ---@type RGBAColor
    text = { 224, 237, 235, 255 },
    ---@type RGBAColor
    muted = { 119, 146, 146, 255 },
    ---@type RGBAColor
    green = { 47, 239, 160, 255 },
}

---@type string[]
local images_ = {}
---@type string[]
local failedImages_ = {}
---@type Label?
local status_ = nil
---@type Label?
local detail_ = nil
---@type Label?
local percentage_ = nil
---@type ProgressBar?
local progress_ = nil
---@type Button?
local retry_ = nil
local state_ = "idle"
local generation_ = 0
local groupId_ = 0
local warmIndex_ = 1
local warmed_ = 0
local elapsed_ = 0
local idleDownloadTime_ = 0
local downloadProgress_ = 0
local downloadDetail_ = ""
local downloaded_ = false
local downloadFailed_ = false
local retryRequested_ = false
local errorMessage_ = ""
local lastBucket_ = -1
local onReady_ = function() end

-- 来源使用配置中的原始路径，保证与正式页面命中完全相同的缓存项。
---@param groups table[]
---@return string[]
function ResourcePreloader.CollectImages(groups)
    local result, seen = {}, {}
    for _, group in ipairs(groups) do
        local entries = {}
        for _, value in pairs(group) do
            local path = type(value) == "table" and value.image or value
            if type(path) == "string" and path ~= "" and not seen[path] then
                seen[path] = true
                entries[#entries + 1] = path
            end
        end
        table.sort(entries)
        for _, path in ipairs(entries) do result[#result + 1] = path end
    end
    return result
end

local function SetProgress(value, message, detail)
    value = math.max(0, math.min(1, value))
    if progress_ then progress_:SetValue(value) end
    if percentage_ then percentage_:SetText(string.format("%d%%", math.floor(value * 100))) end
    if status_ then status_:SetText(message) end
    if detail_ then detail_:SetText(detail) end
    local bucket = math.floor(value * 10)
    if bucket ~= lastBucket_ then
        lastBucket_ = bucket
        print(string.format("[资源预加载] %s / %d%% / %s", message, math.floor(value * 100), detail))
    end
end

local function BuildLoadingScreen(title)
    status_ = UI.Label { id = "resourceLoadingStatus", text = "准备资源", fontSize = 16,
        fontWeight = "bold", fontColor = COLORS.text, width = "100%" }
    detail_ = UI.Label { id = "resourceLoadingDetail", text = "先加载图片，再进入游戏",
        fontSize = 11, fontColor = COLORS.muted, width = "100%",
        whiteSpace = "normal", maxLines = 3 }
    percentage_ = UI.Label { id = "resourceLoadingPercentage", text = "0%", fontSize = 16,
        fontWeight = "bold", fontColor = COLORS.green, width = 62, textAlign = "right" }
    progress_ = UI.ProgressBar { id = "resourceLoadingProgress", width = "100%", height = 6,
        value = 0, max = 1, borderRadius = 0, fillColor = COLORS.green }
    retry_ = UI.Button { id = "resourceLoadingRetry", text = "重新加载", width = 140, height = 38,
        visible = false, disabled = true, borderRadius = 0, variant = "primary",
        onClick = function(_, event)
            if event and not event:IsPrimaryAction() then return end
            retryRequested_ = true
        end }
    UI.SetRoot(UI.Panel { id = "resourceLoadingScreen", width = "100%", height = "100%",
        pointerEvents = "auto", backgroundColor = UI.Theme.Color("background"), children = {
            UI.SafeAreaView { width = "100%", height = "100%", padding = 20,
                justifyContent = "center", alignItems = "center", children = {
                    UI.Panel { width = "90%", maxWidth = 520, padding = 24, gap = 18,
                        borderWidth = 1, borderColor = UI.Theme.Color("border"),
                        borderTopWidth = 3, borderTopColor = COLORS.green, children = {
                            UI.Label { text = title, fontSize = 30, fontWeight = "bold",
                                fontColor = COLORS.text, letterSpacing = 4 },
                            UI.Panel { width = "100%", flexDirection = "row", alignItems = "center", gap = 12,
                                children = { UI.Panel { flexGrow = 1, flexBasis = 0, children = { status_ } }, percentage_ } },
                            progress_, detail_,
                            UI.Label { text = "图片预热完成后自动进入 · 切换界面无需再次加载",
                                fontSize = 10, fontColor = COLORS.muted,
                                width = "100%", whiteSpace = "normal", maxLines = 2 },
                            retry_,
                        } },
                } },
        } })
end

local function Fail(message)
    state_, errorMessage_ = "failed", message
    if status_ then status_:SetText("资源未就绪") end
    if detail_ then detail_:SetText(message .. "，请检查网络后重新加载。") end
    if retry_ then retry_:Show(); retry_:SetDisabled(false) end
    print("[资源预加载] 失败：" .. message)
end

local function BeginDownload()
    -- 回调可能同步触发：先初始化状态，用代次隔离停止/重试后的迟到回调。
    generation_ = generation_ + 1
    local token = generation_
    state_ = "downloading"
    downloaded_, downloadFailed_, retryRequested_ = false, false, false
    warmIndex_, warmed_, lastBucket_ = 1, 0, -1
    downloadProgress_, idleDownloadTime_ = 0, 0
    downloadDetail_, errorMessage_ = "检查本地资源缓存", ""
    if retry_ then retry_:Hide(); retry_:SetDisabled(true) end
    for _, path in ipairs(failedImages_) do ImageCache.Release(path) end
    failedImages_ = {}
    local missing = {}
    for _, path in ipairs(images_) do
        if not cache:Exists(path) then missing[#missing + 1] = path end
    end
    SetProgress(0, "下载游戏图片", string.format("共 %d 张图片，%d 张需要下载", #images_, #missing))
    if #missing == 0 then
        downloaded_ = true
        downloadProgress_ = 1
        print("[资源预加载] 图片已在本地，跳过网络下载")
        return
    end
    groupId_ = cache:DownloadResources(missing, function(success, failedCount)
        if generation_ ~= token or state_ ~= "downloading" then return end
        downloaded_, downloadFailed_ = success, not success
        if not success then errorMessage_ = string.format("%d 张图片下载失败", failedCount) end
    end, function(completed, total, bytes, totalBytes)
        if generation_ ~= token or state_ ~= "downloading" then return end
        idleDownloadTime_ = 0
        downloadProgress_ = totalBytes > 0 and bytes / totalBytes or total > 0 and completed / total or 0
        downloadDetail_ = string.format("%d / %d 张 · %.1f / %.1f MB", completed, total, bytes / 1048576, totalBytes / 1048576)
    end)
    if groupId_ == 0 and not downloaded_ and not downloadFailed_ then
        downloadFailed_, errorMessage_ = true, "下载接口暂不可用"
    end
end

---@param title string
---@param groups table[]
---@param onReady function
function ResourcePreloader.Start(title, groups, onReady)
    images_ = ResourcePreloader.CollectImages(groups)
    failedImages_ = {}
    elapsed_ = 0
    onReady_ = onReady
    state_ = "starting"
    BuildLoadingScreen(title)
    print(string.format("[资源预加载] 启动：%d 张图片，每帧最多 %d 张，预算 %d ms", #images_, MAX_IMAGES_PER_FRAME, FRAME_BUDGET_MS))
end

---@param dt number
function ResourcePreloader.Update(dt)
    if state_ == "idle" or state_ == "ready" or state_ == "stopped" then return end
    elapsed_ = elapsed_ + math.max(0, dt)
    if state_ == "starting" then
        -- 单独留一帧显示无图片的加载页，不把全部解码塞进 Start。
        state_ = "queued"
    elseif state_ == "queued" or retryRequested_ then
        BeginDownload()
    elseif state_ == "downloading" then
        if downloadFailed_ then Fail(errorMessage_); return end
        if downloaded_ then
            state_ = "warming"
            groupId_ = 0
            SetProgress(0.7, "预热图片缓存", string.format("0 / %d 张", #images_))
            return
        end
        idleDownloadTime_ = idleDownloadTime_ + math.max(0, dt)
        if idleDownloadTime_ >= DOWNLOAD_IDLE_TIMEOUT then
            generation_ = generation_ + 1
            if groupId_ ~= 0 then cache:CancelDownloadGroup(groupId_) end
            groupId_ = 0
            Fail("图片下载长时间没有进展")
            return
        end
        SetProgress(downloadProgress_ * 0.7, "下载游戏图片", downloadDetail_)
    elseif state_ == "warming" then
        if not ImageCache.GetContext() then Fail("图片渲染缓存未初始化"); return end
        local startTime = os.clock() * 1000
        local count = 0
        while warmIndex_ <= #images_ and count < MAX_IMAGES_PER_FRAME do
            local path = images_[warmIndex_]
            -- 正句柄可能是 DWP 占位：未下载的文件绝不记为预热成功。
            if cache:Exists(path) then
                -- 下载后重新创建句柄，避免沿用此前 DWP 的正数占位句柄。
                ImageCache.Release(path)
                if ImageCache.Get(path) > 0 then
                    warmed_ = warmed_ + 1
                else
                    failedImages_[#failedImages_ + 1] = path
                    print("[资源预加载] 图片解码失败：" .. path)
                end
            else
                failedImages_[#failedImages_ + 1] = path
                print("[资源预加载] 图片尚未下载：" .. path)
            end
            warmIndex_ = warmIndex_ + 1
            count = count + 1
            if os.clock() * 1000 - startTime >= FRAME_BUDGET_MS then break end
        end
        SetProgress(0.7 + 0.28 * warmed_ / math.max(1, #images_), "预热图片缓存",
            string.format("%d / %d 张 · 分帧处理，避免集中解码卡顿", warmed_, #images_))
        if warmIndex_ > #images_ then
            if #failedImages_ > 0 then Fail(string.format("%d 张图片未能加载", #failedImages_)); return end
            state_ = "prepared"
            SetProgress(0.99, "准备游戏界面", "全部图片已就绪，即将进入游戏")
        end
    elseif state_ == "prepared" then
        -- 从独立的游戏 Update 切根树，不能在 UI 子树遍历时销毁加载页。
        state_ = "building"
        local ok, message = pcall(onReady_)
        if not ok then
            -- 界面构建失败不能开放玩法，也不能在半建成的树上继续重试叠加监听器。
            BuildLoadingScreen("游戏准备失败")
            Fail("界面初始化异常，请重新启动游戏")
            if retry_ then retry_:Hide(); retry_:SetDisabled(true) end
            onReady_ = function() end
            print("[资源预加载] 界面初始化异常：" .. tostring(message))
            return
        end
        state_ = "ready"
        onReady_ = function() end
        status_, detail_, percentage_, progress_, retry_ = nil, nil, nil, nil, nil
        print(string.format("[资源预加载] 完成：%d / %d 张，耗时 %.2f s，已开放游戏输入", warmed_, #images_, elapsed_))
    end
end

function ResourcePreloader.IsReady()
    return state_ == "ready"
end

function ResourcePreloader.GetStatus()
    return { state = state_, total = #images_, warmed = warmed_, failed = #failedImages_, elapsed = elapsed_, error = errorMessage_ }
end

---@return string[]
function ResourcePreloader.GetImages()
    local result = {}
    for _, path in ipairs(images_) do result[#result + 1] = path end
    return result
end

function ResourcePreloader.Stop()
    state_ = "stopped"
    generation_ = generation_ + 1
    if groupId_ ~= 0 then cache:CancelDownloadGroup(groupId_) end
    groupId_ = 0
    onReady_ = function() end
    status_, detail_, percentage_, progress_, retry_ = nil, nil, nil, nil, nil
end

return ResourcePreloader
