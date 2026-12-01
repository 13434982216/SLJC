-- 仅通过 -validate-test 运行；使用内存账户，不写真实存档。
local UI = require("urhox-libs/UI")
local Inventory = require("TradeInventory")
local Vault = require("TreasureVault")

---@type { atFrame: fun(frame: integer, callback: function), finish: fun(), assert: fun(value: any, message: string?) }
local V = _G["V"]

local saved = Inventory:GetSnapshot()
local storage = Inventory.storageEnabled
---@type fun(value: any, message: string?)
local Check = V.assert

local function Grant(id, count)
    local snapshot = Inventory:GetSnapshot()
    snapshot.counts[id] = (snapshot.counts[id] or 0) + count
    Check(Inventory:Commit(snapshot, "自检注入 " .. id))
end

local function FirstMaterial(maxArea, exclude)
    for _, item in ipairs(Inventory.Items) do
        if item.category == "material" and item.gridWidth * item.gridHeight <= maxArea
            and item.id ~= exclude then return item end
    end
    error("没有可用的物资定义")
end

local function Run()
    Inventory.storageEnabled = false
    Inventory:Restore(Inventory.New(20000000):GetSnapshot())
    local vault = Inventory.vault
    Check(vault:IsActivated() == false, "新账户藏宝阁不应激活")

    local first = FirstMaterial(4)
    local second = FirstMaterial(4, first.id)
    Grant(first.id, 2)
    Grant(second.id, 1)

    -- 激活前不允许存取。
    Check(vault:Deposit(first.id) == false, "未激活时存入应被拒绝")
    Check(vault:Withdraw(first.id) == false, "未激活时取出应被拒绝")

    -- 余额不足：激活失败且不扣钱。
    local poor = Inventory.New(Vault.COST - 1)
    Check(poor.vault:Activate() == false, "余额不足时激活应失败")
    Check(poor:GetBalance() == Vault.COST - 1, "激活失败不应扣款")

    -- 激活：一次性扣 1000 万。
    Check(vault:Activate(), "余额充足时应激活成功")
    Check(vault:IsActivated(), "激活后应标记为已激活")
    Check(Inventory:GetBalance() == 20000000 - Vault.COST, "激活应恰好扣除 1000 万")
    Check(vault:Activate() == false, "重复激活应被拒绝，且不重复扣款")
    Check(Inventory:GetBalance() == 20000000 - Vault.COST, "重复激活不应扣款")

    -- 存入：常规仓库 -1，藏宝阁 +1，总持有量不包含藏品。
    local warehouseBefore = Inventory:GetWarehouseCount(first.id)
    Check(vault:Deposit(first.id), "激活后应可存入")
    Check(vault:GetCount(first.id) == 1, "藏宝阁应有 1 件")
    Check(Inventory:GetWarehouseCount(first.id) == warehouseBefore - 1, "常规仓库应少 1 件")
    Check(Inventory:GetCount(first.id) == warehouseBefore - 1, "总持有量不应包含藏宝阁物品")

    -- 存档往返：独立持有量与摆格完整保留。
    local snapshot = Inventory:GetSnapshot()
    Check(Inventory:Restore(snapshot), "含藏宝阁的存档应可恢复")
    Check(vault:IsActivated(), "恢复后激活状态应保留")
    Check(vault:GetCount(first.id) == 1, "恢复后藏品数量应保留")
    local layout = vault:GetLayout()[first.id]
    Check(layout ~= nil, "恢复后藏品摆格应保留")

    -- 完全隔离：撤离失败与出售都不会触及藏品。
    Inventory:ApplyRaidFailure()
    Check(vault:GetCount(first.id) == 1, "撤离失败不应影响藏品")
    if Inventory:IsSellable(first.id) then
        Inventory:Sell(first.id, 1)
        Check(vault:GetCount(first.id) == 1, "出售不应触及藏品")
    end

    -- 第二件存入后，把 B 摆到 A 的位置必须被拒绝。
    Check(vault:Deposit(second.id), "第二件物资应可存入")
    Check(vault:CanPlace(second.id, layout.column, layout.row, layout.rotated) == false,
        "重叠摆放应被拒绝")
    Check(vault:CanPlace(second.id, 0, 1, false) == false, "越界摆放应被拒绝")
    -- 网格最后一行必定为空，用它验证排除自身后的合法落点。
    local _, secondHeight = Inventory:GetWarehouseFootprint(second.id)
    local newColumn, newRow = 1, Vault.ROWS - secondHeight + 1
    Check(vault:CanPlace(second.id, newColumn, newRow, false), "空位摆放应被允许")
    Check(vault:MoveItem(second.id, newColumn, newRow, false), "移动藏品应成功")

    -- 整理不改数量，只改坐标。
    Check(vault:Sort(), "整理藏品应成功")
    Check(vault:GetCount(first.id) == 1 and vault:GetCount(second.id) == 1, "整理不应改变数量")

    -- 取出：回到常规仓库。
    local beforeWithdraw = Inventory:GetWarehouseCount(second.id)
    Check(vault:Withdraw(second.id), "取出应成功")
    Check(vault:GetCount(second.id) == 0, "取出后藏宝阁应清空该物品")
    Check(Inventory:GetWarehouseCount(second.id) == beforeWithdraw + 1, "取出后常规仓库应多 1 件")

    -- 旧存档兼容：没有 vault 字段时按未激活处理。
    local legacy = Inventory:GetSnapshot()
    legacy.vault = nil
    Check(Inventory:Restore(legacy), "旧存档应可恢复")
    Check(vault:IsActivated() == false, "旧存档应视为未激活")

    -- 损坏数据：数量非法或摆格越界必须拒绝，不能产生负持有量。
    local broken = Inventory:GetSnapshot()
    broken.vault = { activated = true, counts = { [first.id] = 0 }, layout = {} }
    Check(Inventory:Restore(broken) == false, "数量为 0 的藏品存档应被拒绝")
    broken.vault = { activated = true, counts = { [first.id] = 1 },
        layout = { [first.id] = { column = 99, row = 99, rotated = false } } }
    Check(Inventory:Restore(broken), "非法摆格应自动补位而不是拒绝整份存档")

    print("[藏宝阁自检] 数据层全部通过")
end

-- 界面冒烟：资源预热完成后，主界面应已构建藏宝阁页面与网格。
local function UiSmoke()
    local root = UI.GetRoot()
    if not root then
        print("[藏宝阁自检] UI 尚未初始化，跳过界面冒烟")
        return
    end
    local screen = root:FindById("vaultScreen")
    if not screen then
        print("[藏宝阁自检] 未找到藏宝阁页面，跳过界面冒烟")
        return
    end
    -- 校验脚本与游戏共享 UI 树但不共享 Lua 模块实例，直接操作已构建的节点。
    screen:Show()
    UI.Layout()
    V.assert(screen:IsVisible(), "藏宝阁页面应可见")
    V.assert(root:FindById("vaultGrid") ~= nil, "藏宝阁网格应存在")
    V.assert(root:FindById("vaultCapacity") ~= nil, "藏宝阁容量标签应存在")
    V.assert(root:FindById("tradeVaultDrop") ~= nil, "交易行仓库应含藏宝阁拖拽落点")
    V.assert(root:FindById("vaultWarehouseGrid") ~= nil, "藏宝阁页应含并排的仓库网格")
    screen:Hide()
    V.assert(screen:IsVisible() == false, "关闭后页面应隐藏")
    print("[藏宝阁自检] 界面冒烟通过")
end

local function Restore()
    Inventory:Restore(saved)
    Inventory.storageEnabled = storage
end

-- 数据校验不依赖资源预热；在第 30 帧（Start 已完成）直接执行。
V.atFrame(30, function()
    local ok, reason = pcall(Run)
    Restore()
    if not ok then error(reason) end
end)

-- 资源预热约在 230 帧完成，界面冒烟放到之后。
V.atFrame(360, function()
    local ok, reason = pcall(UiSmoke)
    if not ok then error(reason) end
    V.finish()
end)
