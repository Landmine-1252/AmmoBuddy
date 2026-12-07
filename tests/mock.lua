-- Deterministic Forever API double. Writes are queued separately from receipts.
-- The UI mock exposes the actual button callbacks installed by the addon.
local function noop() end
local widget = {}
for _, method in ipairs({"SetWidth","SetHeight","SetSize","SetPoint","SetFrameStrata","SetClampedToScreen",
    "SetMovable","EnableMouse","RegisterForDrag","RegisterForClicks","SetBackdrop","SetJustifyH",
    "SetAllPoints","StartMoving","StopMovingOrSizing","SetTexture"}) do widget[method] = noop end
function widget:SetText(str) self.text = str end
function widget:SetScript(script, fn) self.scripts[script] = fn end
function widget:Show() self.shown = true end
function widget:Hide()
    local was = self.shown
    self.shown = false
    if was and self.scripts.OnHide then self.scripts.OnHide(self) end
end
function widget:SetShown(on) if on then self:Show() else self:Hide() end end
function widget:Enable() self.enabled = true end
function widget:Disable() self.enabled = false end
function widget:GetStringHeight() return 80 end
function widget:RegisterEvent(event) self.events[event] = true end
function widget:UnregisterEvent(event) self.events[event] = nil end
local function newWidget()
    return setmetatable({scripts = {}, events = {}, shown = true}, {__index = widget})
end
widget.CreateFontString = newWidget
function widget:CreateTexture() return {SetPoint=noop, SetSize=noop, SetTexture=noop} end

local function ammo(id, name, sub, dps, required)
    return {id=id, name=name, class=6, sub=sub, stack=200, dps=dps, required=required or 1, level=required or 1, quality=1}
end

local function setup(class)
    local m = { frames={}, log={}, purchases={}, moves={}, picks={}, scans={}, timers={}, requests={}, calls={},
        time=10, gold=10000, level=60, class=class or "HUNTER", npc="vendor-A", goods={}, tabs={6,9},
        size={[0]=4,[1]=4,[6]=4,[9]=3}, gear={[18]=100,[20]=110}, contents={}, data={} }
    m.data[100] = {class=2,sub=2} -- bow
    m.data[101] = {class=2,sub=3} -- gun
    m.data[102] = {class=2,sub=18} -- crossbow
    m.data[103] = {class=2,sub=19} -- wand
    m.data[110] = {class=11,sub=2} -- quiver
    m.data[111] = {class=11,sub=3} -- ammo pouch
    m.data[112] = {class=1,sub=0} -- regular bag
    m.data[1] = ammo(1,"Sharp Arrow",2,3.5)
    m.data[2] = ammo(2,"Jagged Arrow",2,13,25)
    m.data[3] = ammo(3,"Sharp Arrow",2,19,45) -- same localized name, different ID
    m.data[4] = ammo(4,"Accurate Slugs",3,7.5)
    m.data[5] = ammo(5,"Thorium Shells",3,17.5,52)
    m.data[6] = {class=15,sub=0}
    function m:put(bag, slot, id, n, locked)
        self.contents[bag] = self.contents[bag] or {}
        self.contents[bag][slot] = id and {itemID=id,stackCount=n,isLocked=locked or false} or nil
    end
    function m:get(bag, slot) return self.contents[bag] and self.contents[bag][slot] end
    function m:vendor(id, price, lot, limit, stock)
        local g = {id=id,price=price or 10,stackCount=lot or 200,limit=limit or 200,numAvailable=stock or -1,
            isPurchasable=true,isUsable=true,hasExtendedCost=false}
        self.goods[#self.goods+1] = g
        return g
    end
    function m:fire(event, ...)
        if self.driver.events[event] then self.driver.scripts.OnEvent(self.driver,event,...) end
    end
    function m:open(bank)
        self.bank, self.merchant = bank == true, bank ~= true
        self:fire(bank and "BANKFRAME_OPENED" or "MERCHANT_SHOW")
    end
    function m:close()
        local event = self.bank and "BANKFRAME_CLOSED" or "MERCHANT_CLOSED"
        self.bank, self.merchant = false,false
        self:fire(event)
    end
    function m:visible() return AmmoBuddyDialog and AmmoBuddyDialog.shown or false end
    function m:click(button)
        assert(self:visible(), "Missing dialog: " .. table.concat(self.log," / "))
        local w = AmmoBuddyDialog[button or "confirm"]
        w.scripts.OnClick(w, "LeftButton")
    end
    function m:landPurchase(bag, slot, pay)
        local call = self.purchases[#self.purchases]
        local g = self.goods[call.index]
        local old = self:get(bag,slot)
        assert(not old or old.itemID == g.id)
        self:put(bag,slot,g.id,(old and old.stackCount or 0)+call.qty)
        if pay ~= false then self.gold = self.gold - math.ceil(call.qty * g.price / g.stackCount) end
        if g.numAvailable >= 0 then g.numAvailable = g.numAvailable - call.qty end
        self:fire("BAG_UPDATE_DELAYED")
    end
    function m:landMove()
        local move = self.moves[#self.moves]
        local from, to = self:get(move.bag,move.slot), self:get(move.dst,move.to)
        local left = from.stackCount - move.qty
        self:put(move.bag,move.slot,left > 0 and move.id or nil,left)
        self:put(move.dst,move.to,move.id,(to and to.stackCount or 0)+move.qty)
        self:fire("BAG_UPDATE_DELAYED")
    end
    AmmoBuddyDialog, UISpecialFrames, UIParent, tinsert = nil, {}, {}, table.insert
    function CreateFrame(_, name)
        local f = newWidget()
        if name then _G[name] = f end
        m.frames[#m.frames+1] = f
        return f
    end
    DEFAULT_CHAT_FRAME = { AddMessage = function(_,msg) m.log[#m.log+1]=msg end }
    INVSLOT_AMMO, INVSLOT_RANGED, AMMO_DAMAGE_TEMPLATE, PLUS_AMMO_DAMAGE_TEMPLATE = 0,18,"Adds %s damage per second","+ %s damage per second"
    Enum = {ItemClass={Projectile=6,Weapon=2,Quiver=11},ItemWeaponSubclass={Bows=2,Crossbow=18,Guns=3},
        ItemQuiverSubclass={Quiver=2,Ammopouch=3},BagIndex={Backpack=0,Bag_4=4,CharacterBankTab_1=6,CharacterBankTab_9=14},
        BankType={Character=0,Account=2},PlayerInteractionType={Merchant=5}}
    function issecretvalue(v) return v == m.secret and m.secret ~= nil end
    function GetBuildInfo() return "1.60.1","71309","",16001 end
    function UnitClass() return "Localized",m.class end
    function UnitLevel() return m.level end
    function UnitGUID() return m.npc end
    function UnitUsesAmmo() return true end
    function GetInventoryItemID(_,slot) return m.gear[slot] end
    function GetMoney() return m.gold end
    function InCombatLockdown() return m.combat end
    function SpellIsTargeting() return m.targeting end
    function CursorHasItem() return m.cursor and m.cursor.kind=="item" or false end
    function GetTime() return m.time end
    function GetCursorInfo() if m.cursor then return m.cursor.kind,m.cursor.id end end
    C_Cursor = {GetCursorItem=function()
        if m.cursor and m.cursor.bag then
            return {IsBagAndSlot=function() return true end, GetBagAndSlot=function() return m.cursor.bag,m.cursor.slot end}
        end
    end}
    C_Timer = {After=function(delay,fn) m.timers[#m.timers+1]={delay=delay,fn=fn} end}
    C_PlayerInteractionManager = {IsInteractingWithNpcOfType=function(kind) assert(kind==5) return m.merchant end}
    C_Bank = {CanUseBank=function(kind) assert(kind==0) return m.bank and not m.readonly end,
        FetchBankLockedReason=function(kind) assert(kind==0); return m.bankLock end,
        FetchPurchasedBankTabData=function(kind)
            assert(m.bank and kind==0); local tabs={}
            for _,id in ipairs(m.tabs) do tabs[#tabs+1]={ID=id,bankType=kind} end
            return tabs
        end}
    C_Item = {
        GetItemInfoInstant=function(id)
            local i=m.data[id]
            if i and not i.unknown then return id,nil,nil,nil,123,i.class,i.sub end
        end,
        RequestLoadItemDataByID=function(id) m.requests[id]=(m.requests[id] or 0)+1 end,
        GetItemInfo=function(id)
            local i=m.data[id]
            if not i.cold then return i.name,"|Hitem:"..id.."|h["..i.name.."]|h",i.quality,i.level,i.required,nil,nil,i.stack,nil,123 end
        end}
    C_PlayerInfo={CanUseItem=function(id) return not m.data[id].unusable end}
    C_TooltipInfo={GetItemByID=function(id)
        local i=m.data[id]
        return {dataInstanceID=id+1000,lines={{leftText=i.name},{leftText=i.tooltip or (i.dps and AMMO_DAMAGE_TEMPLATE:format(i.dps))}}}
    end}
    C_Container={
        ContainerIDToInventoryID=function(bag) return bag+19 end,
        GetContainerNumSlots=function(bag)
            assert(bag>=0 and (bag<=4 or (m.bank and bag>=6 and bag<=14)), "Access outside character storage")
            m.scans[bag]=true; return m.size[bag] or 0
        end,
        GetContainerNumFreeSlots=function(bag)
            local n = 0
            for i=1,m.size[bag] or 0 do if not m:get(bag,i) then n=n+1 end end
            local bagItem = m.gear[bag+19]
            return n,bagItem==110 and 1 or (bagItem==111 and 2 or 0)
        end,
        GetContainerItemInfo=function(bag,slot) return m:get(bag,slot) end,
        GetContainerItemID=function(bag,slot) local r=m:get(bag,slot); return r and r.itemID end}
    local function pickup(bag,slot,n)
        m.picks[#m.picks+1]={bag=bag,slot=slot,qty=n}
        if not m.cursor then
            local r=assert(m:get(bag,slot))
            m.cursor={kind="item",id=r.itemID,qty=n or r.stackCount,bag=bag,slot=slot}
            if m.afterPickup then m.afterPickup() end
        else
            local c=m.cursor
            c.dst,c.to=bag,slot
            m.moves[#m.moves+1]=c
            m.cursor=nil
        end
    end
    C_Container.PickupContainerItem=pickup
    C_Container.SplitContainerItem=pickup
    function GetMerchantNumItems() return #m.goods end
    function GetMerchantItemID(i) return m.goods[i] and m.goods[i].id end
    function GetMerchantItemMaxStack(i) return m.goods[i].limit end
    C_MerchantFrame={GetItemInfo=function(i) return m.goods[i] end}
    function BuyMerchantItem(index,qty)
        m.purchases[#m.purchases+1]={index=index,qty=qty}
        if m.onBuy then m.onBuy() end
    end
    local ns={}
    for line in io.lines("AmmoBuddy.toc") do
        local file=line:match("^(AmmoBuddy[%w_]*%.lua)%s*$")
        if file then assert(loadfile(file))("AmmoBuddy",ns) end
    end
    m.ns, m.driver=ns,m.frames[1]
    m:fire("PLAYER_LOGIN")
    return m
end
return setup
