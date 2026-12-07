local _, A = ...
local public, uint = A.public, A.uint

local function listing(index, id, info)
    if not info or public(info.hasExtendedCost) ~= false or public(info.isPurchasable) ~= true
        or public(info.isUsable) ~= true or public(info.currencyID) or public(info.spellID) then return end
    local stock = public(info.numAvailable)
    if stock ~= -1 and uint(stock) == 0 then return end
    return { index = index, id = id, price = uint(info.price), lot = uint(info.stackCount, 1),
        limit = uint(GetMerchantItemMaxStack(index), 1), stock = stock }
end

local function callCost(row, count)
    return math.ceil(row.price * count / row.lot)
end

A.callCost = callCost

local function totalCost(row, count)
    return math.floor(count / row.limit) * callCost(row, row.limit) + callCost(row, count % row.limit)
end

local function affordable(row, capacity, money)
    local high = capacity
    if row.stock >= 0 then high = math.min(high, row.stock) end
    local low = 0
    while low < high do
        local mid = math.ceil((low + high) / 2)
        if totalCost(row, mid) <= money then low = mid else high = mid - 1 end
    end
    return low
end

local function tier(s, item, current)
    if not current or current.id == item.id then return "Restock", current end
    local strongest = current
    if not current.damage or not item.damage then return end
    for _, other in pairs(s.owned) do
        if not other.damage then return end
        if other.damage > strongest.damage then strongest = other end
    end
    if item.damage < strongest.damage then
        if (s.carried[current.id] or 0) < 2 * current.stack
            and (s.carried[strongest.id] or 0) < 2 * strongest.stack then return "Backup", strongest end
        return
    end
    if item.damage > current.damage then return "Upgrade", current end
    return "Restock", current
end

local function prefer(a, b, current)
    if not b then return true end
    if a.id == b.id then
        if a.qty ~= b.qty then return a.qty > b.qty end
        return a.cost < b.cost
    end
    if current then
        if a.id == current.id then return true end
        if b.id == current.id then return false end
    end
    return A.better(a.item, b.item)
end

function A.merchantOffers(s)
    assert(type(BuyMerchantItem) == "function", "Purchase API unavailable")
    s.money = uint(GetMoney())
    local current, best = A.currentItem(s), nil
    for index = 1, uint(GetMerchantNumItems()) do
        local info = public(C_MerchantFrame.GetItemInfo(index))
        if not info then error(A.waiting, 0) end
        local id = public(GetMerchantItemID(index))
        if id and A.ammoKind(s, id) == s.kind then
            local row = listing(index, id, info)
            if row then
                local item = A.item(s, id)
                local mode, compare = tier(s, item, current)
                local spare = (s.carried[id] or 0) - (s.inside[id] or 0)
                local qty = affordable(row, math.max(0, A.capacity(s, item) - spare), s.money)
                local minimum = current and (s.carried[current.id] or 0) > 0
                    and math.min(20, math.ceil(item.stack / 10)) or 1
                if item.usable and mode and qty >= minimum then
                    local p = { id = id, item = item, qty = qty, cost = totalCost(row, qty),
                        mode = mode, row = row, current = current, compare = compare }
                    if prefer(p, best, current) then best = p end
                end
            end
        elseif not id and not public(info.currencyID) and not public(info.spellID) then
            error(A.waiting, 0)
        end
    end
    return best and {best} or {}
end

function A.sameListing(a, b)
    return a and b and a.id == b.id and a.index == b.index and a.lot == b.lot
        and a.price == b.price and a.stock == b.stock and a.limit == b.limit
end

function A.purchaseStep(order, s)
    local p, index = order.plan, order.plan.row.index
    assert(public(GetMerchantItemID(index)) == p.id)
    local row = listing(index, p.id, public(C_MerchantFrame.GetItemInfo(index)))
    local approved = p.row
    assert(row and row.price == approved.price and row.lot == approved.lot and row.limit == approved.limit)
    assert(row.stock == (approved.stock == -1 and -1 or approved.stock - order.done))
    assert(A.item(s, p.id).usable and A.capacity(s, p.item) >= order.left)
    local amount = math.min(order.left, row.limit)
    local cost = callCost(row, amount)
    assert(row.stock == -1 or row.stock >= amount)
    local money = uint(GetMoney())
    assert(money == order.startMoney - order.spent and money >= cost and order.spent + cost <= p.cost)
    return { before = s, amount = amount, cost = cost, money = money, row = row, stack = p.item.stack, more = order.left > amount }
end

function A.purchaseReceipt(op, s, id)
    local gained, locked = 0, false
    for i, old in ipairs(op.before.slots) do
        local now = s.slots[i]
        if not A.sameSlot(old, now) then
            if old.area ~= "holder" or old.locked or (old.id and old.id ~= id)
                or now.id ~= id or now.count < old.count or now.count > op.stack then return "changed" end
            gained = gained + now.count - old.count
            locked = locked or now.locked
        end
    end
    local debit = op.money - uint(GetMoney())
    if gained > op.amount or (debit ~= 0 and debit ~= op.cost) then return "changed" end
    if gained == op.amount and debit == op.cost and not locked then
        -- Stock can arrive after the bags and money. Wait for the vendor update
        -- before validating the next call against its expected remaining stock.
        if op.more and op.row.stock >= 0 and public(GetMerchantItemID(op.row.index)) == id then
            local info = public(C_MerchantFrame.GetItemInfo(op.row.index))
            if info and public(info.numAvailable) == op.row.stock then return "waiting" end
        end
        return "done"
    end
    return "waiting"
end
