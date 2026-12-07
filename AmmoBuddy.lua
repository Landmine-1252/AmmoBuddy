local _, A = ...
local public = A.public
local frame = CreateFrame("Frame")
local visit
local singleBuyClicks = false
local updates = { "BAG_UPDATE_DELAYED", "PLAYER_MONEY", "MERCHANT_UPDATE", "MERCHANT_FILTER_ITEM_UPDATE",
    "PLAYERBANKSLOTS_CHANGED", "BANK_TABS_CHANGED", "GET_ITEM_INFO_RECEIVED", "PLAYER_EQUIPMENT_CHANGED",
    "CURSOR_CHANGED", "TOOLTIP_DATA_UPDATE", "UI_ERROR_MESSAGE", "PLAYER_REGEN_DISABLED", "PLAYER_LEAVING_WORLD",
    "ADDON_ACTION_BLOCKED", "ADDON_ACTION_FORBIDDEN" }

local function result(order)
    if order.plan.mode == "Withdraw" then
        return ("Withdrew %d %s from your bank."):format(order.done, order.plan.item.name)
    end
    return ("Purchased %d %s for %s."):format(order.done, order.plan.item.name, A.money(order.spent))
end

local function finish(v, why)
    if visit ~= v or v.phase == "finished" then return end
    v.phase = "finished"
    for _, event in ipairs(updates) do frame:UnregisterEvent(event) end
    A.hide()
    local order = v.order
    local msg = order and order.done > 0 and result(order) or nil
    if why then msg = (msg and msg .. " " or "") .. why end
    if msg and not InCombatLockdown() then A.message(msg) end
end

function A.dismiss()
    if visit and visit.phase ~= "finished" then
        finish(visit, visit.op and "Stopped. Check your bags for the last request." or nil)
    end
end

local function emptyCursor()
    return public(GetCursorInfo()) == nil and not public(CursorHasItem())
end

local function accessible(v)
    if visit ~= v or v.phase == "finished" or InCombatLockdown() or public(SpellIsTargeting()) then return false end
    if v.npc and public(UnitGUID("npc")) ~= v.npc then return false end
    if v.bank then return A.bankAccessible() end
    return public(C_PlayerInteractionManager.IsInteractingWithNpcOfType(Enum.PlayerInteractionType.Merchant)) == true
end

local function snapshot(v)
    local s = A.inventory(v.requests, v.tooltipWait)
    s.npc = public(UnitGUID("npc"))
    if v.bank and s.kind then A.scanBank(s) end
    return s
end

local function hasAmmo(v, s)
    if v.bank then
        for _, row in ipairs(s.slots) do
            if row.area == "bank" and row.id and A.ammoKind(s, row.id) then return true end
        end
    else
        for i = 1, A.uint(GetMerchantNumItems()) do
            local id = public(GetMerchantItemID(i))
            if id and A.ammoKind(s, id) then return true end
        end
    end
end

local function offers(v, s)
    if s.holders == 0 then return {} end
    return (v.bank and A.bankOffers or A.merchantOffers)(s)
end

local function inspect(v)
    if not accessible(v) or not emptyCursor() then return end
    local s = snapshot(v)
    if s.holders == 0 and s.wrongBag and hasAmmo(v, s) then
        finish(v, ("Your weapon uses %s. Equip a matching %s to refill it."):format(s.kind, s.holderName))
        return
    end
    local choices = offers(v, s)
    if #choices > 0 then
        v.choices, v.snapshot, v.index, v.phase = choices, s, 1, "shown"
        A.show(v)
    end
end

local function samePlan(p, q)
    if not q or p.id ~= q.id or p.mode ~= q.mode or p.qty ~= q.qty or p.cost ~= q.cost
        or p.stock ~= q.stock or p.space ~= q.space then return false end
    local function sameItem(a, b)
        if not a or not b then return a == b end
        return a.id == b.id and a.damage == b.damage and a.stack == b.stack
    end
    if not sameItem(p.item, q.item) or not sameItem(p.current, q.current)
        or not sameItem(p.compare, q.compare) then return false end
    if p.row then return A.sameListing(p.row, q.row) end
    return true
end

local checkReceipt
local function issue(v, s)
    local order = v.order
    local op = (v.bank and A.bankStep or A.purchaseStep)(order, s)
    assert(op.amount > 0 and op.amount <= order.left and accessible(v) and emptyCursor())
    v.op, v.phase = op, "sending"
    -- Arm the stop before the call. Neither timeout nor error handlers retry a write.
    C_Timer.After(5, function()
        if visit == v and v.op == op then finish(v, "Receipt timed out. Check your bags before trying again.") end
    end)
    assert(v.phase == "sending" and accessible(v) and emptyCursor())
    if v.bank then
        A.moveFromBank(op, function()
            return accessible(v) and v.op == op and public(UnitGUID("npc")) == s.npc
                and public(GetInventoryItemID("player", INVSLOT_RANGED)) == s.weapon
                and public(GetInventoryItemID("player", INVSLOT_AMMO)) == s.loaded
        end)
    else
        BuyMerchantItem(order.plan.row.index, op.amount)
    end
    if visit ~= v or v.phase ~= "sending" then return end
    v.phase = "verifying"
    if op.bagEvent then
        -- Some clients dispatch bag events inside the inventory call.
        C_Timer.After(0, function()
            if visit == v and v.phase == "verifying" and v.op == op then
                local ok = pcall(checkReceipt, v)
                if not ok then finish(v, "Verification stopped. Check your bags.") end
            end
        end)
    end
end

checkReceipt = function(v)
    local order, op = v.order, v.op
    if not accessible(v) or not emptyCursor() then
        finish(v, "Interaction or cursor changed. Check your bags.")
        return
    end
    local s = snapshot(v)
    local status = "changed"
    if A.sameLayout(op.before, s) then
        status = (v.bank and A.bankReceipt or A.purchaseReceipt)(op, s, order.plan.id)
    end
    if status == "changed" then
        finish(v, "Inventory or payment changed. Check your bags.")
        return
    end
    if status ~= "done" or not op.bagEvent then return end
    order.left, order.done = order.left - op.amount, order.done + op.amount
    order.spent = order.spent + op.cost
    v.op, v.snapshot = nil, s
    if order.left == 0 then
        finish(v)
    elseif v.bank or v.perClick then
        v.phase = "ready"
        A.show(v)
    else
        -- The verified snapshot is the starting point for the next fixed purchase.
        issue(v, s)
    end
end

local function accept(v)
    A.busy()
    if not accessible(v) or not emptyCursor() then
        finish(v, "Interaction or cursor changed. Reopen to check again.")
        return
    end
    local s = snapshot(v)
    if not A.sameInventory(v.snapshot, s) then
        finish(v, "Inventory changed. Reopen to get a fresh offer.")
        return
    end
    if not v.order then
        local p = v.choices[v.index]
        local fresh = offers(v, s)
        local q = fresh[v.index]
        if not samePlan(p, q) or s.money ~= v.snapshot.money then
            finish(v, "Offer changed. Reopen to get a fresh quote.")
            return
        end
        v.order = { plan = q, done = 0, left = q.qty, spent = 0, startMoney = s.money }
    end
    issue(v, s)
end

function A.confirm()
    local v = visit
    if not v or (v.phase ~= "shown" and v.phase ~= "ready") then return end
    -- A quick second click must not confirm a second bank move, even on a fast receipt.
    local now = GetTime()
    if v.lastClick and now - v.lastClick < 0.6 then return end
    v.lastClick, v.phase = now, "checking"
    if not pcall(accept, v) then
        finish(v, v.op and "Action interrupted. Check your bags and cursor." or "Conditions changed. Reopen to check again.")
    end
end

function A.nextChoice()
    local v = visit
    if v and v.phase == "shown" and #v.choices > 1 then
        v.index = v.index % #v.choices + 1
        A.show(v)
    end
end

local function open(bank)
    local npc = public(UnitGUID("npc"))
    if visit and visit.bank == bank and visit.npc == npc then return end
    if visit then A.dismiss() end
    visit = { bank = bank, npc = npc, phase = "inspect", requests = {}, tooltipWait = {}, perClick = not bank and singleBuyClicks }
    for _, event in ipairs(updates) do frame:RegisterEvent(event) end
    inspect(visit)
end

local function eventHandler(_, event, arg)
    if event == "PLAYER_LOGIN" then
        frame:UnregisterEvent(event)
        local class = public(select(2, UnitClass("player")))
        if class == "HUNTER" and select(4, GetBuildInfo()) == 16001 then
            for _, name in ipairs({"MERCHANT_SHOW", "MERCHANT_CLOSED", "BANKFRAME_OPENED", "BANKFRAME_CLOSED"}) do
                frame:RegisterEvent(name)
            end
        end
        return
    end
    if event == "MERCHANT_SHOW" or event == "BANKFRAME_OPENED" then
        open(event == "BANKFRAME_OPENED")
        return
    end
    local v = visit
    if not v then return end
    if (event == "MERCHANT_CLOSED" and not v.bank) or (event == "BANKFRAME_CLOSED" and v.bank)
        or event == "PLAYER_LEAVING_WORLD" then
        A.dismiss()
        visit = nil
        return
    end
    if v.phase == "finished" then return end
    if event == "PLAYER_REGEN_DISABLED" then
        A.dismiss()
    elseif event == "ADDON_ACTION_BLOCKED" or event == "ADDON_ACTION_FORBIDDEN" then
        if public(arg) == "AmmoBuddy" then
            if not v.bank and v.op and v.order.done > 0 then
                singleBuyClicks = true
                finish(v, "Purchase blocked. Reopen the merchant for one click per purchase.")
            else
                finish(v, "The client blocked this action. Check your bags and cursor.")
            end
        end
    elseif event == "UI_ERROR_MESSAGE" then
        if v.op then finish(v, "The game reported an error. Check your bags and cursor.") end
    elseif event == "TOOLTIP_DATA_UPDATE" then
        if v.phase ~= "inspect" then return end
        local instance = public(arg)
        local retry = false
        for id, pending in pairs(v.tooltipWait) do
            if pending and (not instance or pending == true or pending == instance) then
                v.tooltipWait[id], retry = false, true
            end
        end
        if retry then inspect(v) end
    elseif event == "GET_ITEM_INFO_RECEIVED" and not v.requests[public(arg)] then
        return
    elseif v.phase == "inspect" then
        inspect(v)
    elseif v.op then
        if event == "BAG_UPDATE_DELAYED" or event == "PLAYERBANKSLOTS_CHANGED" then v.op.bagEvent = true end
        if v.phase == "verifying" then checkReceipt(v) end
    end
end

frame:SetScript("OnEvent", function(...)
    local ok, err = pcall(eventHandler, ...)
    if not ok and visit and (err ~= A.waiting or visit.phase ~= "inspect") then
        finish(visit, visit.bank and "Direct bank withdrawal unavailable. Check your bags and cursor."
            or "Merchant data unavailable. Reopen to check again.")
    end
end)
frame:RegisterEvent("PLAYER_LOGIN")
