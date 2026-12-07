local _, A = ...

-- An unreadable value must never become an empty slot, zero price, or empty cursor.
A.waiting = {}
function A.public(value)
    if issecretvalue(value) then error("Restricted inventory data", 0) end
    return value
end

local public = A.public
function A.uint(value, minimum)
    value = public(value)
    assert(type(value) == "number" and value >= (minimum or 0) and value == math.floor(value)
        and value < math.huge, "Incomplete numeric inventory data")
    return value
end

local uint = A.uint
local function pending(s, id)
    if not s.requests[id] then
        s.requests[id] = true
        C_Item.RequestLoadItemDataByID(id)
    end
    error(A.waiting, 0)
end

local function classify(s, id)
    if not s.classes[id] then
        local found, _, _, _, _, class, sub = C_Item.GetItemInfoInstant(id)
        if not public(found) or public(class) == nil or public(sub) == nil then pending(s, id) end
        assert(found == id)
        s.classes[id] = { uint(class), uint(sub) }
    end
    return unpack(s.classes[id])
end

function A.ammoKind(s, id)
    local class, sub = classify(s, id)
    -- Forever's projectile subclasses have no named enum.
    if class == Enum.ItemClass.Projectile then
        if sub == 2 then return "arrows" end
        if sub == 3 then return "bullets" end
    end
end

local function weaponKind(s, id)
    if not id then return end
    local class, sub = classify(s, id)
    if class ~= Enum.ItemClass.Weapon then return end
    local w = Enum.ItemWeaponSubclass
    if sub == w.Bows or sub == w.Crossbow then return "arrows" end
    if sub == w.Guns then return "bullets" end
end

local function bagKind(s, id)
    if not id then return end
    local class, sub = classify(s, id)
    if class == Enum.ItemClass.Quiver then
        if sub == Enum.ItemQuiverSubclass.Quiver then return "arrows" end
        if sub == Enum.ItemQuiverSubclass.Ammopouch then return "bullets" end
    end
end

-- Match the client's own localized ammo DPS format. Item identity and compatibility
-- always come from IDs. Unknown damage cannot justify a change of tier.
local function damagePattern(template)
    if type(template) ~= "string" then return end
    local first, last = template:find("%%[%.%d]*[sgfd]")
    if not first then return end
    local function literal(str)
        return (str:gsub("(%W)", "%%%1"))
    end
    return "^" .. literal(template:sub(1, first - 1)) .. "(%d+[.,]?%d*)"
        .. literal(template:sub(last + 1)) .. "$"
end

local function ammoDamage(s, id)
    if not (C_TooltipInfo and C_TooltipInfo.GetItemByID) then return end
    local pattern = damagePattern(AMMO_DAMAGE_TEMPLATE)
    local plus = damagePattern(PLUS_AMMO_DAMAGE_TEMPLATE)
    if not pattern and not plus then return end
    local data = public(C_TooltipInfo.GetItemByID(id))
    local lines = data and public(data.lines)
    for _, line in ipairs(lines or {}) do
        local text = public(public(line).leftText)
        local amount = text and ((pattern and text:match(pattern)) or (plus and text:match(plus)))
        if amount then return tonumber((amount:gsub(",", "."))) end
    end
    -- The tooltip can finish loading after GetItemInfo. Watch its sparse-data
    -- notification once per item per visit, even on clients returning no instance ID.
    if s.tooltipWait and s.tooltipWait[id] == nil then
        s.tooltipWait[id] = (data and public(data.dataInstanceID)) or true
    end
end

function A.item(s, id)
    if s.items[id] then return s.items[id] end
    local name, link, quality, level, required, _, _, stack, _, icon = C_Item.GetItemInfo(id)
    if not public(name) or public(quality) == nil or public(level) == nil or public(required) == nil
        or public(stack) == nil then pending(s, id) end
    local item = { id = id, name = name, link = public(link), quality = uint(quality),
        level = uint(level), required = uint(required), stack = uint(stack, 1), icon = public(icon) }
    item.damage = ammoDamage(s, id)
    item.usable = item.required <= s.level and public(C_PlayerInfo.CanUseItem(id)) == true
    s.items[id] = item
    return item
end

function A.readSlot(bag, slot)
    local row = public(C_Container.GetContainerItemInfo(bag, slot))
    if not row then
        assert(public(C_Container.GetContainerItemID(bag, slot)) == nil, "Slot is loading")
        return nil, 0, false
    end
    local locked = public(row.isLocked)
    assert(type(locked) == "boolean", "Unknown slot lock")
    return uint(row.itemID, 1), uint(row.stackCount, 1), locked
end

function A.scanBag(s, bag, size, area, bagItem)
    s.layout[#s.layout + 1] = table.concat({bag, size, area, bagItem or 0}, "/")
    local empty = 0
    for slot = 1, size do
        local id, count, locked = A.readSlot(bag, slot)
        if not id then empty = empty + 1 end
        local row = { bag = bag, slot = slot, area = area, id = id, count = count, locked = locked }
        s.slots[#s.slots + 1] = row
        if id and area ~= "bank" and A.ammoKind(s, id) == s.kind then
            local item = A.item(s, id)
            s.carried[id] = (s.carried[id] or 0) + count
            if area == "holder" then s.inside[id] = (s.inside[id] or 0) + count end
            if item.usable then s.owned[id] = item end
        end
    end
    if area ~= "bank" and size > 0 then
        local free = C_Container.GetContainerNumFreeSlots(bag)
        if empty ~= uint(free) then error(A.waiting, 0) end
    end
end

function A.inventory(requests, tooltipWait)
    local s = { requests = requests, tooltipWait = tooltipWait, items = {}, classes = {}, slots = {}, layout = {},
        carried = {}, inside = {}, owned = {}, bagItems = {}, holders = 0 }
    s.level = uint(UnitLevel("player"), 1)
    s.weapon = public(GetInventoryItemID("player", INVSLOT_RANGED))
    s.kind = weaponKind(s, s.weapon)
    if not s.kind or not public(UnitUsesAmmo("player")) then return s end
    s.holderName = s.kind == "arrows" and "quiver" or "ammo pouch"
    s.loaded = public(GetInventoryItemID("player", INVSLOT_AMMO))
    if s.loaded and A.ammoKind(s, s.loaded) == s.kind then
        local item = A.item(s, s.loaded)
        if item.usable then s.current = item end
    end
    for bag = Enum.BagIndex.Backpack, Enum.BagIndex.Bag_4 do
        local size = uint(C_Container.GetContainerNumSlots(bag))
        local bagItem, kind
        if bag ~= Enum.BagIndex.Backpack then
            local invSlot = uint(C_Container.ContainerIDToInventoryID(bag), 1)
            bagItem = public(GetInventoryItemID("player", invSlot))
            if (bagItem ~= nil) ~= (size > 0) then error(A.waiting, 0) end
            s.bagItems[bag] = bagItem
            kind = bagKind(s, bagItem)
        else
            if size == 0 then error(A.waiting, 0) end
        end
        if kind and kind ~= s.kind then s.wrongBag = true end
        local area = kind == s.kind and "holder" or "bag"
        if area == "holder" then s.holders = s.holders + 1 end
        A.scanBag(s, bag, size, area, bagItem)
    end
    return s
end

function A.capacity(s, item)
    local space = 0
    for _, row in ipairs(s.slots) do
        if row.area == "holder" and not row.locked and (not row.id or row.id == item.id) then
            space = space + math.max(0, item.stack - row.count)
        end
    end
    return space
end

-- Prefer measured DPS. With no current supply, break unknown/tied tiers using
-- item metadata. A different ID compared to carried ammo needs measured DPS.
function A.better(a, b)
    if not b then return true end
    if a.damage and b.damage and a.damage ~= b.damage then return a.damage > b.damage end
    if (a.damage ~= nil) ~= (b.damage ~= nil) then return a.damage ~= nil end
    if a.required ~= b.required then return a.required > b.required end
    if a.level ~= b.level then return a.level > b.level end
    if a.quality ~= b.quality then return a.quality > b.quality end
    return a.id < b.id
end

function A.currentItem(s)
    if s.current then return s.current end
    local best
    for id, item in pairs(s.owned) do
        if s.inside[id] and A.better(item, best) then best = item end
    end
    if not best then
        for _, item in pairs(s.owned) do
            if A.better(item, best) then best = item end
        end
    end
    return best
end

function A.sameLayout(a, b)
    return a.weapon == b.weapon and a.loaded == b.loaded and a.level == b.level
        and a.kind == b.kind and a.holders == b.holders and a.npc == b.npc
        and table.concat(a.layout, ":") == table.concat(b.layout, ":")
end

function A.sameSlot(a, b)
    return a.id == b.id and a.count == b.count and a.locked == b.locked
end

function A.sameInventory(a, b)
    if not A.sameLayout(a, b) then return false end
    for i, row in ipairs(a.slots) do
        if not A.sameSlot(row, b.slots[i]) then return false end
    end
    return true
end
