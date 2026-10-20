-- 仅通过 -validate-test 运行：昵称校验、本地存档与修改的纯逻辑回归。
-- 用内存 File 替身，不触碰玩家真实存档；全部断言用 V.assert 计数。
local Service = require("NicknameService")
---@type {atFrame: fun(frame: integer, callback: function), finish: fun(), assert: fun(value: any, message: string?)}
local V = _G["V"]

local Check = V.assert
local originalFile = File
local originalFileSystem = fileSystem

-- 内存文件替身：只保留最后一次写入的文本，模拟单文件存档。
local function InstallMemoryFile()
    local files = {}
    local failWrite = false
    _G["File"] = function(path, mode)
        return {
            IsOpen = function() return mode == FILE_WRITE or files[path] ~= nil end,
            ReadString = function() return files[path] end,
            WriteString = function(_, text)
                if failWrite then return false end
                files[path] = text
                return true
            end,
            Dispose = function() end,
        }
    end
    -- 生产代码用 FileExists 规避不存在文件的 ERROR，替身必须同步提供。
    _G["fileSystem"] = { FileExists = function(_, path) return files[path] ~= nil end }
    return files, function(v) failWrite = v end
end

V.atFrame(30, function()
    -- 校验规则：空白、超长、控制字符被拒绝；首尾空白被裁掉；合法昵称通过。
    Check(Service.Validate("") == nil, "空昵称应被拒绝")
    Check(Service.Validate("   ") == nil, "纯空白昵称应被拒绝")
    Check(Service.Validate("\u{3000}\u{3000}") == nil, "全角空格昵称应被拒绝")
    Check(Service.Validate(nil) == nil, "非字符串昵称应被拒绝")
    Check(Service.Validate("  阿布  ") == "阿布", "首尾空白未被裁掉")
    Check(Service.Validate("玩家一号") == "玩家一号", "中文昵称应通过")
    Check(Service.Validate("abc123") == "abc123", "英文数字昵称应通过")
    Check(Service.Validate("换\n行") == nil, "含换行的昵称应被拒绝")
    local max = Service.MaxLength()
    local longOk = string.rep("a", max)
    local longBad = string.rep("a", max + 1)
    Check(Service.Validate(longOk) == longOk, "达到上限长度的昵称应通过")
    Check(Service.Validate(longBad) == nil, "超长昵称应被拒绝")
    -- 中文按字符计数：max 个汉字应通过，max+1 个应拒绝。
    local cnOk = string.rep("字", max)
    local cnBad = string.rep("字", max + 1)
    Check(Service.Validate(cnOk) == cnOk, "上限个汉字应通过")
    Check(Service.Validate(cnBad) == nil, "超限个汉字应被拒绝")

    print("[昵称验证] 校验规则、裁空白、字符计数通过")
end)

V.atFrame(50, function()
    local files, setFail = InstallMemoryFile()

    -- 未设置时：无昵称。
    Service.Stop()
    Service.Start()
    Check(not Service.HasNickname(), "初始不应有昵称")

    -- 设置成功后：内存中出现存档，昵称生效。
    local ok, message = Service.Set("  阿布  ")
    Check(ok, "设置合法昵称失败：" .. tostring(message))
    Check(Service.Get() == "阿布", "设置后昵称未生效或未裁空白")
    Check(Service.HasNickname(), "设置后 HasNickname 应为真")
    Check(files["player_nickname.json"] ~= nil, "设置后未写入本地存档")

    -- 修改昵称：新值覆盖旧值并落盘。
    Check(Service.Set("新名字"), "修改昵称失败")
    Check(Service.Get() == "新名字", "修改后昵称未更新")
    local decoded = cjson.decode(files["player_nickname.json"])
    Check(decoded.nickname == "新名字", "存档内容未随修改更新")

    -- 非法昵称不改变当前昵称。
    Check(not Service.Set(""), "空昵称修改未被拒绝")
    Check(not Service.Set(string.rep("a", Service.MaxLength() + 1)), "超长昵称修改未被拒绝")
    Check(Service.Get() == "新名字", "被拒绝的修改改变了当前昵称")

    -- 写盘失败：昵称不生效。
    setFail(true)
    Check(not Service.Set("写不进去"), "写盘失败时修改仍成功")
    Check(Service.Get() == "新名字", "写盘失败改变了当前昵称")
    setFail(false)

    -- 重新载入：从内存存档恢复昵称（模拟重开游戏）。
    Service.Stop()
    Service.Start()
    Check(Service.Get() == "新名字", "重新载入后未恢复本地昵称")

    -- 存档损坏：视为未设置。
    files["player_nickname.json"] = "不是合法 JSON"
    Service.Stop()
    Service.Start()
    Check(not Service.HasNickname(), "损坏存档应视为未设置")

    _G["File"] = originalFile
    _G["fileSystem"] = originalFileSystem
    print("[昵称验证] 设置、修改、拒绝非法、写盘失败与重载恢复通过")
end)

-- UI 层回归：强制弹窗提交成功后必须真正关闭，遮罩不得残留（否则整个画面点不了）。
-- 帧号取预加载完成之后（见 memory: trade-validation-headless-timing）。
V.atFrame(300, function()
    local UI = require("urhox-libs/UI")
    local NicknameUI = require("NicknameUI")
    Check(UI.GetRoot() ~= nil, "UI 根控件未就绪")
    NicknameUI.Open(true, function() end)
    Check(NicknameUI.IsVisible() and NicknameUI.IsForced(), "强制弹窗未打开")
    Check(UI.GetTopOverlay() ~= nil, "强制弹窗未注册为遮罩")
    print("[昵称验证] Open 后栈大小=" .. #UI.GetOverlayStack())
    for i, w in ipairs(UI.GetOverlayStack()) do
        print("[昵称验证] Open 栈[" .. i .. "]=" .. tostring(w.id or w._className or w))
    end
    local ok = NicknameUI.SubmitValue("回归昵称")
    print("[昵称验证] Submit 后栈大小=" .. #UI.GetOverlayStack())
    Check(ok, "提交合法昵称失败")
    Check(not NicknameUI.IsVisible(), "提交成功后弹窗未关闭（遮罩残留会导致画面点不了）")
    Check(not NicknameUI.IsForced(), "提交成功后仍处于强制模式")
    local stack = UI.GetOverlayStack()
    for i, w in ipairs(stack) do
        print("[昵称验证] 遮罩栈[" .. i .. "] = " .. tostring(w.id or w._className or w))
    end
    Check(UI.GetTopOverlay() == nil, "提交成功后遮罩未清除，栈内 " .. #stack .. " 项")
    print("[昵称验证] 强制弹窗提交后正确关闭、遮罩清除通过")
    V.finish()
end)
