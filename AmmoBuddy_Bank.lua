local _, A = ...
local public, uint = A.public, A.uint

function A.bankAccessible()
    local character = Enum.BankType.Character
    return public(C_Bank.CanUseBank(character)) == true and public(C_Bank.FetchBankLockedReason(character)) == nil
end

function A.scanBank(s)
    local character = Enum.BankType.Character
    assert(A.bankAccessible())
    local tabs = public(C_Bank.FetchPurchasedBankTabData(character))
    local seen = {}
    for _, tab in ipairs(tabs) do
        local id = uint(public(tab).ID)
        assert(public(tab.bankType) == character and not seen[id]
            and id >= Enum.BagIndex.CharacterBankTab_1 and id <= Enum.BagIndex.CharacterBankTab_9,
            "Invalid character bank tab")
        seen[id] = true
        A.scanBag(s, id, uint(C_Container.GetContainerNumSlots(id)), "bank")
    end
end

function A.bankOffers(s)
    assert(type(C_Container.PickupContainerItem) == "function"
        and type(C_Container.SplitContainerItem) == "function" and C_Cursor
        and type(C_Cursor.GetCursorItem) == "function", "Direct withdrawal unavailable")
    local available, choices = {}, {}
    for _, row in ipairs(s.slots) do
        if row.area == "bank" and row.id and not row.locked and A.ammoKind(s, row.id) == s.kind then
            available[row.id] = (available[row.id] or 0) + row.count
        end
    end
    local filled = next(s.inside) ~= nil
    if filled and s.current and not s.inside[s.current.id] then return {} end
    for id, count in pairs(available) do
        local selected = s.current and s.current.id == id
        local matchesSupply = selected or s.owned[id] or (not s.current and not next(s.owned))
        if (not filled or s.inside[id]) and matchesSupply then
            local item = A.item(s, id)
            local space = A.capacity(s, item)
            local qty = math.min(count, space)
            if item.usable and qty > 0 then
                choices[#choices + 1] = { id = id, item = item, mode = "Withdraw", qty = qty,
                    stock = count, space = space, current = s.current or (s.owned[id] and item) }
            end
        end
    end
    table.sort(choices, function(a, b)
        if s.current and a.id ~= b.id then
            if a.id == s.current.id then return true end
            if b.id == s.current.id then return false end
        end
        return A.better(a.item, b.item)
    end)
    return choices
end

function A.bankStep(order, s)
    local item = order.plan.item
    local src, dst
    for i, row in ipairs(s.slots) do
        if not row.locked then
            if row.area == "bank" and row.id == item.id then
                src = src or i
            elseif row.area == "holder" and row.count < item.stack then
                if row.id == item.id and (not dst or not s.slots[dst].id) then dst = i end
                if not row.id and not dst then dst = i end
            end
        end
    end
    assert(src and dst and A.item(s, item.id).usable, "Bank contents changed")
    local amount = math.min(order.left, s.slots[src].count, item.stack - s.slots[dst].count)
    return { before = s, src = src, dst = dst, amount = uint(amount, 1), cost = 0 }
end

-- Only reached on a withdrawal button click. Cursor ownership never spans events.
function A.moveFromBank(op, stillOpen)
    local src, dst = op.before.slots[op.src], op.before.slots[op.dst]
    local function checkDestination()
        assert(stillOpen())
        local invSlot = uint(C_Container.ContainerIDToInventoryID(dst.bag), 1)
        assert(public(GetInventoryItemID("player", invSlot)) == op.before.bagItems[dst.bag])
        assert(uint(C_Container.GetContainerNumSlots(dst.bag)) >= dst.slot)
        local id, count, locked = A.readSlot(dst.bag, dst.slot)
        assert(id == dst.id and count == dst.count and not locked)
    end
    local sourceID, sourceCount, sourceLocked = A.readSlot(src.bag, src.slot)
    assert(sourceID == src.id and sourceCount == src.count and not sourceLocked)
    checkDestination()
    if op.amount == src.count then
        C_Container.PickupContainerItem(src.bag, src.slot)
    else
        C_Container.SplitContainerItem(src.bag, src.slot, op.amount)
    end
    -- Pickup can synchronously invoke other addons. Re-read the destination and
    -- equipment before placing anything. Never clear or restore an unknown cursor.
    local kind, held = GetCursorInfo()
    assert(public(kind) == "item" and public(held) == src.id)
    local location = public(C_Cursor.GetCursorItem())
    if location then
        assert(public(location:IsBagAndSlot()))
        local bag, slot = location:GetBagAndSlot()
        assert(public(bag) == src.bag and public(slot) == src.slot)
    end
    checkDestination()
    C_Container.PickupContainerItem(dst.bag, dst.slot)
    assert(public(GetCursorInfo()) == nil and not public(CursorHasItem()), "Placement incomplete")
end

function A.bankReceipt(op, s)
    local complete = true
    for i, old in ipairs(op.before.slots) do
        local now = s.slots[i]
        if i == op.src or i == op.dst then
            local count = old.count + (i == op.src and -op.amount or op.amount)
            local id = count > 0 and op.before.slots[op.src].id or nil
            if now.id == id and now.count == count then
                if now.locked then complete = false end
            elseif now.id == old.id and now.count == old.count then
                complete = false
            else
                return "changed"
            end
        elseif not A.sameSlot(old, now) then return "changed" end
    end
    return complete and "done" or "waiting"
end
