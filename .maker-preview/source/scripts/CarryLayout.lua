-- 携行坐标是独立实例列表；数量仍由交易账户校验，移动只改变选中的一件。
local Layout = {}

function Layout.Copy(source)
    local result = {}
    for i, p in ipairs(source or {}) do
        result[i] = { id = p.id, column = p.column, row = p.row, width = p.width,
            height = p.height, compartment = p.compartment }
    end
    return result
end

local function Whole(value)
    return type(value) == "number" and value == value and value >= 1
        and value < math.huge and value == math.floor(value)
end

-- 单袋 [....]：完整矩形必须在袋内；排除已取走的源实例后检测重叠。
-- 袋间缝隙不算格子；擦边允许，交叠、跨袋、小数、NaN 和无穷坐标拒绝。
local function Fits(p, pocket, occupied)
    if not Whole(p.column) or not Whole(p.row) or p.column < pocket.column or p.row < pocket.row
        or p.column + p.width > pocket.column + pocket.width
        or p.row + p.height > pocket.row + pocket.height then return false end
    for _, other in ipairs(occupied) do
        if p.column < other.column + other.width and p.column + p.width > other.column
            and p.row < other.row + other.height and p.row + p.height > other.row then return false end
    end
    return true
end

function Layout.Add(inventory, category, layout, id, equipped, position)
    local width, height = inventory:GetMaterialFootprint(id)
    if category == "pockets" and (width ~= 1 or height ~= 1) then
        return false, "口袋是独立单格，只能放入 1×1 物资，不能跨口袋摆放"
    end
    local pockets = inventory:GetCompartments(category, equipped)
    local order = {}
    for index, pocket in ipairs(pockets) do order[#order + 1] = { index = index, pocket = pocket } end
    table.sort(order, function(a, b)
        local areaA, areaB = a.pocket.width * a.pocket.height, b.pocket.width * b.pocket.height
        return areaA == areaB and a.index < b.index or areaA < areaB
    end)
    if position ~= nil and (type(position) ~= "table" or not Whole(position.compartment)
        or not pockets[position.compartment] or not Whole(position.column) or not Whole(position.row)
        or position.rotated ~= nil and type(position.rotated) ~= "boolean") then
        return false, "放置位置无效，请选择收纳格子"
    end
    for _, group in ipairs(order) do
        if not position or position.compartment == group.index then
            local pocket = group.pocket
            for turn = 1, width == height and 1 or 2 do
                local rotated = turn == 2
                if width == height or not position or position.rotated == nil or position.rotated == rotated then
                    local w, h = rotated and height or width, rotated and width or height
                    local firstRow = position and position.row or pocket.row
                    local lastRow = position and position.row or pocket.row + pocket.height - h
                    local firstColumn = position and position.column or pocket.column
                    local lastColumn = position and position.column or pocket.column + pocket.width - w
                    for row = firstRow, lastRow do
                        for column = firstColumn, lastColumn do
                            local p = { id = id, column = column, row = row, width = w, height = h, compartment = group.index }
                            if Fits(p, pocket, layout) then
                                layout[#layout + 1] = p
                                return true, "可以放置", p
                            end
                        end
                    end
                end
            end
        end
    end
    return false, position and "此处无法放置：格子已占用、物资越界或跨袋，请换一个空位"
        or "容器空间不足：没有能容纳该物资的完整空位"
end

-- 旧存档自动生成一次坐标；已有合法坐标不重排，减少数量仅删去多出的同类实例。
-- 损坏的展示坐标可修复，但不会增加持有量或改变余额。
function Layout.Normalize(inventory, category, contents, equipped, source)
    if type(source) ~= "table" or #source == 0 then
        return inventory:GetPlacements(category, contents, equipped)
    end
    local result, kept = {}, {}
    for _, p in ipairs(source) do
        if type(p) == "table" and type(p.id) == "string" and (kept[p.id] or 0) < (contents[p.id] or 0) then
            local pockets = inventory:GetCompartments(category, equipped)
            local pocket = Whole(p.compartment) and pockets[p.compartment] or nil
            local w, h = inventory:GetMaterialFootprint(p.id)
            if pocket and ((p.width == w and p.height == h) or (p.width == h and p.height == w))
                and Fits(p, pocket, result) then
                result[#result + 1] = Layout.Copy({ p })[1]
                kept[p.id] = (kept[p.id] or 0) + 1
            end
        end
    end
    -- 使用既有装箱排序补充缺少的实例，而不是 pairs 的不确定顺序。
    local missing = {}
    for id, count in pairs(contents) do missing[id] = math.max(0, count - (kept[id] or 0)) end
    local pending = inventory:GetPlacements(category, missing, equipped)
    if not pending then return nil end
    for _, p in ipairs(pending) do
        if not Layout.Add(inventory, category, result, p.id, equipped) then return nil end
    end
    return result
end

-- 只在旧占格迁移自动重排失败时使用：枚举完整矩形及两种方向，不裁切、不跨袋。
-- 有界搜索避免损坏存档阻塞启动；触及上限返回 nil，由账户安全回库，绝不删物。
function Layout.Repack(inventory, category, contents, equipped)
    local pockets = inventory:GetCompartments(category, equipped)
    local pending, capacity, area = {}, 0, 0
    for _, pocket in ipairs(pockets) do capacity = capacity + pocket.width * pocket.height end
    for id, count in pairs(contents) do
        local w, h = inventory:GetMaterialFootprint(id)
        area = area + w * h * count
        for _ = 1, count do pending[#pending + 1] = { id = id, width = w, height = h } end
    end
    if area > capacity then return nil end
    table.sort(pending, function(a, b)
        local areaA, areaB = a.width * a.height, b.width * b.height
        if areaA ~= areaB then return areaA > areaB end
        return a.id < b.id
    end)
    local placed, steps, limited = {}, 0, false
    local function Search(index)
        if index > #pending then return true end
        local item = pending[index]
        local previous = index > 1 and pending[index - 1].id == item.id and placed[index - 1] or nil
        local order = 0
        for compartment, pocket in ipairs(pockets) do
            for turn = 1, item.width == item.height and 1 or 2 do
                local w, h = turn == 1 and item.width or item.height, turn == 1 and item.height or item.width
                for row = pocket.row, pocket.row + pocket.height - h do
                    for column = pocket.column, pocket.column + pocket.width - w do
                        order = order + 1
                        if not previous or order > previous.order then
                            steps = steps + 1
                            if steps > 100000 then limited = true; return false end
                            local p = { id = item.id, column = column, row = row, width = w, height = h,
                                compartment = compartment, order = order }
                            if Fits(p, pocket, placed) then
                                placed[index] = p
                                if Search(index + 1) then return true end
                                placed[index] = nil
                                if limited then return false end
                            end
                        end
                    end
                end
            end
        end
        return false
    end
    if Search(1) then return Layout.Copy(placed) end
    if limited then print("[占格迁移] 精确重排达到 100000 次候选上限，剩余处理使用安全回库") end
    return nil
end

return Layout
