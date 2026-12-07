local setup = assert(loadfile("tests/mock.lua"))()
local passed, failed = 0, 0
local function test(name, fn)
    local ok, err = xpcall(fn, debug.traceback)
    if ok then
        passed = passed + 1
        print("ok  " .. name)
    else
        failed = failed + 1
        io.stderr:write("FAIL ", name, "\n", err, "\n")
    end
end
local function eq(got, want)
    assert(got == want, ("expected %s, got %s"):format(tostring(want), tostring(got)))
end
local function contains(text, word)
    assert(text and text:find(word,1,true), ("missing '%s' in '%s'"):format(word,tostring(text)))
end
local function body() return AmmoBuddyDialog.body.text end
local function noWrites(m)
    eq(#m.purchases,0)
    eq(#m.picks,0)
end
local function bankWith(n)
    local m = setup()
    m:put(6,1,1,n)
    m:open(true)
    return m
end

test("Only Hunters register interaction events or create a dialog", function()
    local m = setup("MAGE")
    eq(next(m.driver.events),nil)
    m:vendor(1)
    m:open(); m:open(true)
    eq(#m.frames,1); eq(#m.log,0); noWrites(m)
end)

test("Unarmed, wand, and no equipped holder never offer ordinary bag capacity", function()
    for _,weapon in ipairs({false,103,100}) do
        local m=setup()
        m.gear[18]=weapon or nil
        if weapon==100 then m.gear[20]=112 end
        m:vendor(1); m:open()
        eq(m:visible(),false); noWrites(m)
    end
end)

test("Projectile class, weapon subclass and holder must all agree", function()
    for _,case in ipairs({{100,110,1},{102,110,1},{101,111,4}}) do
        local m=setup()
        m.gear[18],m.gear[20]=case[1],case[2]
        m:vendor(6); m:vendor(1); m:vendor(4)
        m:open(); contains(body(),"|Hitem:"..case[3].."|h"); noWrites(m)
    end
    local m=setup()
    m.gear[18]=101; m:vendor(1); m:open()
    eq(m:visible(),false); contains(m.log[1],"weapon uses bullets"); noWrites(m)
end)

test("Merchant ranks usable ammunition by DPS and recognizes uncatalogued item IDs",function()
    local m=setup()
    m.level=40; m.data[871234]=m.data[2]
    m:vendor(1); m:vendor(3); m:vendor(871234)
    m:open(); contains(body(),"|Hitem:871234|h")
end)

test("Honor loaded item ID even when the merchant sells stronger ammo",function()
    local m=setup()
    m.gear[0]=1; m:put(1,1,1,75); m:vendor(3); m:vendor(1); m:open()
    contains(body(),"Restock"); contains(body(),"Buy 725 |Hitem:1|h")
end)

test("Reserve matching spares and partial stacks, leave occupied or locked slots alone",function()
    local m=setup()
    m:put(1,1,1,125); m:put(1,2,1,80,true); m:put(1,3,6,1); m:put(0,1,1,50)
    m:vendor(1,15,200,200); m:open()
    contains(body(),"255 |Hitem:1|h"); contains(body(),"Buy 225 "); contains(body(),"17c")
    noWrites(m)
end)

test("Multiple matching quivers contribute capacity and other inventory is counted once",function()
    local m=setup()
    m.gear[21]=110; m.size[2]=2; m:put(2,1,1,30); m:put(0,1,1,12)
    m:vendor(1); m:open(); contains(body(),"Buy 1158 ")
end)

test("Full container, covered need and trivial top-offs stay quiet",function()
    for _,mode in ipairs({"full","covered","tiny"}) do
        local m=setup(); m.size[1]=1
        m:put(1,1,1,mode=="tiny" and 198 or (mode=="full" and 200 or 100))
        if mode=="covered" then m:put(0,1,1,100) end
        m:vendor(1); m:open(); eq(m:visible(),false); noWrites(m)
    end
end)

test("Affordability includes per-call fractional copper rounding",function()
    local m=setup()
    m.gold=5; m:vendor(1,9,200,50); m:open()
    contains(body(),"Buy 94 "); contains(body(),"5c")
    m:click(); eq(m.purchases[1].qty,50)
    m:landPurchase(1,1); eq(m.purchases[2].qty,44)
    m:landPurchase(1,1); eq(m.gold,0); contains(m.log[1],"Purchased 94")
end)

test("Reject sold out, extended currency, unusable and unaffordable items",function()
    local m=setup(); m.gold=0
    m:vendor(1,1,1,1,0)
    m:vendor(2,0).hasExtendedCost=true
    m:vendor(3,0).isUsable=false
    m:vendor(2,1,1)
    m:open(); eq(m:visible(),false); noWrites(m)
end)

test("A limited free listing never buys more than available stock",function()
    local m=setup(); m:vendor(1,0,20,50,73); m:open()
    contains(body(),"Buy 73 "); contains(body(),"0c")
    m:click(); m:landPurchase(1,1); eq(m.purchases[2].qty,23)
    m:landPurchase(1,1); eq(#m.purchases,2); eq(#m.log,1)
end)

test("Significant supply of better ammo, including backpack spares, suppresses backups",function()
    local m=setup()
    m.gear[18],m.gear[20],m.gear[0]=101,111,5
    m:put(1,1,5,100); m:put(0,1,5,200); m:put(0,2,5,100)
    m:vendor(4); m:open(); eq(m:visible(),false); noWrites(m)
end)

test("Low superior ammo prompts for an explicitly weaker backup",function()
    local m=setup()
    m.gear[18],m.gear[20],m.gear[0]=101,111,5
    m:put(1,1,5,135); m:vendor(4); m:open()
    contains(body(),"135 "); contains(body(),"Buy 600 "); contains(body(),"Weaker than Thorium Shells")
    eq(AmmoBuddyDialog.confirm.text,"Buy Backup Ammo"); m:click("cancel")
    eq(m.gear[0],5); eq(m:get(1,1).stackCount,135); noWrites(m)
end)

test("Use localized DPS even when required level ranks ammo in the wrong order",function()
    local m=setup()
    AMMO_DAMAGE_TEMPLATE="Ajoute %s dégâts par seconde."
    m.data[1].tooltip="Ajoute 23,5 dégâts par seconde."
    m.gear[0]=2; m:put(1,1,2,75); m:vendor(1); m:open()
    contains(body(),"Upgrade"); contains(body(),"13 to 23.5 DPS")
end)

test("An unknown DPS never justifies changing a carried tier",function()
    local m=setup()
    m:put(0,1,1,100); m.data[2].dps=nil; m:vendor(2); m:open()
    eq(m:visible(),false); noWrites(m)
end)

test("An unrelated NPC and a non-ammunition bank produce no interface",function()
    local m=setup()
    m:vendor(6); m:open(); eq(m:visible(),false)
    m:put(9,1,6,1); m:open(true); eq(m:visible(),false); eq(#m.log,0); noWrites(m)
end)

test("Dismiss button and Escape suppress the whole visit and never buy",function()
    for _,escape in ipairs({true,false}) do
        local m=setup(); m:vendor(1); m:open()
        if escape then eq(UISpecialFrames[1],"AmmoBuddyDialog"); AmmoBuddyDialog:Hide() else m:click("cancel") end
        m:fire("MERCHANT_UPDATE"); m:fire("BAG_UPDATE_DELAYED")
        eq(m:visible(),false); eq(#m.log,0); noWrites(m)
        m:close(); m:open(); eq(m:visible(),true); eq(#UISpecialFrames,1)
    end
end)

test("Cache miss defers the entire quote and requests metadata once",function()
    local m=setup(); m:vendor(1); m:vendor(2); m.data[2].cold=true
    m:open(); m:fire("BAG_UPDATE_DELAYED"); m:fire("GET_ITEM_INFO_RECEIVED",99)
    eq(m.requests[2],1); eq(m:visible(),false); noWrites(m)
    m.data[2].cold=false; m:fire("GET_ITEM_INFO_RECEIVED",2,true)
    contains(body(),"|Hitem:2|h"); noWrites(m)
end)

test("An asynchronous damage line can unlock a comparison during the same visit",function()
    local m=setup(); m.gear[0]=1; m:put(1,1,1,90); m:vendor(2)
    m.data[2].tooltip="Retrieving item information"
    m:open(); eq(m:visible(),false); m.data[2].tooltip=nil
    m:fire("TOOLTIP_DATA_UPDATE",1001); eq(m:visible(),false)
    m:fire("TOOLTIP_DATA_UPDATE",1002); contains(body(),"Upgrade"); noWrites(m)
end)

test("Merchant offer or inventory changes before Buy invalidate the displayed quote",function()
    for _,change in ipairs({"price","stock","id","gold","bag","npc","lot","weapon"}) do
        local m=setup(); local row=m:vendor(1); m:open()
        if change=="price" then row.price=100 elseif change=="stock" then row.numAvailable=100
        elseif change=="id" then row.id=2 elseif change=="gold" then m.gold=m.gold+1
        elseif change=="npc" then m.npc="vendor-B" elseif change=="lot" then row.stackCount=25
        elseif change=="weapon" then m.gear[18]=101 else m:put(0,1,6,1) end
        m:click(); noWrites(m); eq(m:visible(),false)
    end
end)

test("One in-flight purchase, exact receipts, no re-prompt or double-click purchase",function()
    local m=setup(); m.size[1]=2; m:vendor(1,21,200,200)
    m:open(); noWrites(m); m:click(); m:click(); eq(#m.purchases,1)
    m:fire("BAG_UPDATE_DELAYED"); eq(#m.purchases,1)
    m:landPurchase(1,1,false); eq(#m.purchases,1)
    m.gold=m.gold-21; m:fire("PLAYER_MONEY"); eq(#m.purchases,2)
    m:landPurchase(1,2); eq(#m.purchases,2); eq(m:visible(),false)
    eq(#m.log,1); contains(m.log[1],"Purchased 400 Sharp Arrow for 42c")
    m:fire("BAG_UPDATE_DELAYED"); eq(m:visible(),false)
end)

test("Stop on normal-bag delivery, wrong debit, surplus rounds or an unrelated edit",function()
    for _,change in ipairs({"ordinary","money","extra","unrelated"}) do
        local m=setup(); m:vendor(1); m:open(); m:click()
        if change=="ordinary" then m:landPurchase(0,1)
        elseif change=="money" then m.gold=m.gold-11; m:fire("PLAYER_MONEY")
        elseif change=="extra" then m:put(1,1,1,201); m:fire("BAG_UPDATE_DELAYED")
        else m:put(0,1,6,1); m:fire("BAG_UPDATE_DELAYED") end
        eq(#m.purchases,1); eq(m:visible(),false); eq(#m.log,1)
        assert(not m.log[1]:find("Purchased"))
    end
end)

test("Timeout, close, combat and client block cancel all remaining merchant calls",function()
    for _,cause in ipairs({"timeout","close","combat","blocked","error"}) do
        local m=setup(); m:vendor(1); m:open(); m:click()
        if cause=="timeout" then m.timers[1].fn()
        elseif cause=="close" then m:close()
        elseif cause=="combat" then m.combat=true; m:fire("PLAYER_REGEN_DISABLED")
        elseif cause=="blocked" then m:fire("ADDON_ACTION_BLOCKED","AmmoBuddy")
        else m:fire("UI_ERROR_MESSAGE",1) end
        m:landPurchase(1,1); eq(#m.purchases,1); eq(m:visible(),false)
    end
end)

test("Bank enumerates purchased character tabs only and matches exact IDs",function()
    local m=setup()
    m:put(1,1,1,90); m:put(6,1,3,100); m:put(9,2,1,35); m:put(15,1,1,200)
    m:open(true); noWrites(m)
    contains(body(),"Bank: 35"); contains(body(),"Withdraw 35 "); contains(body(),"|Hitem:1|h")
    eq(m.scans[15],nil); eq(m.scans[7],nil); eq(m.scans[9],true)
end)

test("A bank ID outside character storage fails closed before enumeration",function()
    local m=setup(); m.tabs={15}; m:put(15,1,1,50); m:open(true)
    eq(m:visible(),false); eq(m.scans[15],nil); noWrites(m)
end)

test("Bank refuses mismatched ID, conflicting loaded and pouch IDs, wrong ammo and high level",function()
    for _,kind in ipairs({"different","loaded","gun","level","unusable","backpack"}) do
        local m=setup(); m:put(6,1,3,100)
        if kind=="different" then m:put(1,1,1,100)
        elseif kind=="loaded" then m:put(1,1,1,100); m.gear[0]=3
        elseif kind=="gun" then m.gear[18],m.gear[20]=101,111
        elseif kind=="level" then m.level=40
        elseif kind=="backpack" then m:put(0,1,1,100)
        else m.data[3].unusable=true end
        m:open(true); eq(m:visible(),false); noWrites(m)
    end
end)

test("Bank merges into a partial stack before an earlier empty slot, using an exact split",function()
    local m=setup(); m.size[1]=2; m:put(1,2,1,175); m:put(9,1,1,150)
    m:open(true); contains(body(),"Withdraw 150 "); eq(AmmoBuddyDialog.confirm.text,"Withdraw 25")
    m:click(); eq(#m.moves,1); eq(m.moves[1].qty,25); eq(m.moves[1].dst,1); eq(m.moves[1].to,2)
    m:landMove(); eq(#m.moves,1); eq(AmmoBuddyDialog.confirm.text,"Withdraw 125")
    m:click(); eq(#m.moves,1); m.time=m.time+1; m:click(); eq(#m.moves,2)
    eq(m.moves[2].qty,125); eq(m.moves[2].to,1); m:landMove(); eq(m:visible(),false)
    eq(#m.log,1); contains(m.log[1],"Withdrew 150"); eq(m:get(1,2).stackCount,200)
end)

test("Capacity caps withdrawal and surplus bank rounds stay in the source stack",function()
    local m=setup(); m.size[1]=1; m:put(1,1,1,195); m:put(6,1,1,200); m:open(true)
    m:click(); m:landMove(); eq(m:get(6,1).stackCount,195); eq(m:get(1,1).stackCount,200)
    eq(#m.moves,1); contains(m.log[1],"Withdrew 5")
end)

test("Locked bank stacks, locked destinations, a full quiver and a read-only bank stay quiet",function()
    for _,kind in ipairs({"source","dest","full","readonly"}) do
        local m=setup(); m.size[1]=1; m:put(6,1,1,100,kind=="source")
        if kind=="dest" then m:put(1,1,1,5,true) elseif kind=="full" then m:put(1,1,1,200) end
        m.readonly=kind=="readonly"; m:open(true); eq(m:visible(),false); noWrites(m)
    end
end)

test("Empty quiver offers a compact bank choice and uses the selected exact ID",function()
    local m=setup(); m:put(6,1,1,100); m:put(9,1,2,70); m:open(true)
    eq(AmmoBuddyDialog.choose.shown,true); contains(body(),"|Hitem:2|h")
    m:click("choose"); contains(body(),"|Hitem:1|h"); noWrites(m); m:click()
    eq(m.moves[1].id,1); m:landMove(); eq(m:get(9,1).stackCount,70)
end)

test("Bank choices distinguish identical localized names by item ID",function()
    local m=setup(); m:put(6,1,1,150); m:put(9,1,3,60); m:open(true)
    contains(body(),"|Hitem:3|h"); m:click("choose"); contains(body(),"|Hitem:1|h")
end)

test("Dismissing a bank offer suppresses it for the visit",function()
    local m=bankWith(50); m:click("cancel"); m:fire("PLAYERBANKSLOTS_CHANGED",1)
    eq(m:visible(),false); eq(m:get(6,1).stackCount,50); noWrites(m)
end)

test("Source, destination, equipment or cursor change before Withdraw blocks every pickup",function()
    for _,cause in ipairs({"source","dest","equipment","cursor","targeting","combat"}) do
        local m=bankWith(100)
        if cause=="source" then m:put(6,1,1,99)
        elseif cause=="dest" then m:put(1,1,6,1)
        elseif cause=="equipment" then m.gear[20]=112
        elseif cause=="cursor" then m.cursor={kind="spell",id=123}
        elseif cause=="targeting" then m.targeting=true else m.combat=true end
        m:click(); noWrites(m); eq(m:visible(),false)
        if cause=="cursor" then eq(m.cursor.id,123) end
    end
end)

test("Reentrant cursor, bag, bank or destination changes during pickup prevent placement",function()
    for _,cause in ipairs({"cursor","sameid","bag","close","dest"}) do
        local m=bankWith(100)
        m.afterPickup=function()
            if cause=="cursor" then m.cursor={kind="item",id=6}
            elseif cause=="sameid" then m.cursor={kind="item",id=1,bag=0,slot=1}
            elseif cause=="bag" then m.gear[20]=112
            elseif cause=="close" then m:close() else m:put(1,1,6,1) end
        end
        m:click(); eq(#m.moves,0); eq(#m.picks,1); eq(m:visible(),false)
        assert(m.cursor); eq(#m.log,1)
    end
end)

test("A source-only receipt cannot verify a bank transfer",function()
    local m=bankWith(100); m:click(); m:put(6,1,nil); m:fire("PLAYERBANKSLOTS_CHANGED",1)
    eq(#m.log,0); eq(#m.moves,1); m:put(1,1,1,100); m:fire("BAG_UPDATE_DELAYED")
    eq(#m.log,1); contains(m.log[1],"Withdrew 100")
end)

test("Bank stops on unrelated edits or mismatched source and destination deltas",function()
    for _,cause in ipairs({"other","partial","wrongid","layout"}) do
        local m=bankWith(100); m:click()
        if cause=="other" then m:put(0,1,6,1)
        elseif cause=="partial" then m:put(6,1,1,25)
        elseif cause=="wrongid" then m:put(1,1,3,100)
        else m.size[1]=2 end
        m:fire("BAG_UPDATE_DELAYED"); eq(m:visible(),false); eq(#m.moves,1)
        assert(not m.log[1]:find("Withdrew"))
    end
end)

test("Closing or replacing the bank and old timeout callbacks cannot continue an order",function()
    local m=bankWith(100); m:click()
    local old=m.timers[1]; m:close(); m:vendor(1); m:open()
    old.fn(); m:fire("BANKFRAME_CLOSED"); m:fire("BAG_UPDATE_DELAYED")
    eq(m:visible(),true); eq(#m.moves,1); eq(#m.purchases,0)
end)

test("API errors and restricted data never become permission to change inventory",function()
    for _,cause in ipairs({"api","secret","incomplete","missingmove","writeerror"}) do
        local m=setup(); m:vendor(1); m:put(6,1,1,100)
        if cause=="api" then C_Container.GetContainerNumSlots=function() error("unavailable") end
        elseif cause=="secret" then m.secret={}; m.goods[1].price=m.secret
        elseif cause=="incomplete" then m.goods[1].hasExtendedCost=nil
        elseif cause=="missingmove" then C_Container.SplitContainerItem=nil
        else BuyMerchantItem=function() error("denied") end end
        m:open(cause=="missingmove")
        if cause=="writeerror" then m:click() end
        eq(m:visible(),false); noWrites(m)
    end
end)

test("Repeated show events for one NPC preserve dismissal and an in-flight order",function()
    local m=setup(); m:vendor(1); m:open(); m:click("cancel"); m:fire("MERCHANT_SHOW")
    eq(m:visible(),false); noWrites(m)
    m:close(); m:open(); m:click(); m:fire("MERCHANT_SHOW"); m:click()
    eq(#m.purchases,1); m:landPurchase(1,1); eq(#m.purchases,2)
end)

test("Changing merchant without a close invalidates the old order and its timer",function()
    local m=setup(); m:vendor(1); m:open(); m:click()
    m.npc="vendor-B"; m:open(); m.timers[1].fn()
    eq(#m.purchases,1); eq(m:visible(),true)
    m:click("cancel"); m:fire("PLAYER_MONEY"); eq(#m.purchases,1)
end)

test("Limited-stock receipt waits for delayed merchant stock",function()
    local m=setup(); local g=m:vendor(1,10,200,100,150); m:open(); m:click()
    m:put(1,1,1,100); m.gold=m.gold-5; m:fire("BAG_UPDATE_DELAYED")
    eq(#m.purchases,1); g.numAvailable=50; m:fire("MERCHANT_UPDATE")
    eq(#m.purchases,2); eq(m.purchases[2].qty,50)
end)

test("A changed listing or live stock between confirmed calls stops the remaining purchase",function()
    for _,change in ipairs({"cost","extended","stock","replacement","lock"}) do
        local m=setup(); local g=m:vendor(1); m:open(); m:click()
        if change=="cost" then g.price=20 elseif change=="extended" then g.hasExtendedCost=true
        elseif change=="stock" then g.numAvailable=1 elseif change=="replacement" then g.id=3
        else m:put(1,2,1,30,true) end
        m:put(1,1,1,200); m.gold=m.gold-10; m:fire("BAG_UPDATE_DELAYED")
        eq(#m.purchases,1); eq(m:visible(),false)
    end
end)

test("Client rejecting a follow-up switches subsequent visits to one click per purchase",function()
    local m=setup(); m:vendor(1); m:open(); m:click()
    m.onBuy=function() m:fire("ADDON_ACTION_BLOCKED","AmmoBuddy") end
    m:landPurchase(1,1); eq(m:visible(),false); eq(#m.purchases,2)
    m.onBuy=nil; m:close(); m:open(); contains(body(),"This click buys 200 for 10c.")
    m:click(); eq(#m.purchases,3); m:landPurchase(1,2); eq(#m.purchases,3)
    m:fire("MERCHANT_UPDATE"); eq(#m.purchases,3)
    m.time=m.time+1; m:click(); eq(#m.purchases,4); m:landPurchase(1,3)
    m:click("cancel"); eq(#m.purchases,4)
end)

test("A synchronous bag event inside Buy never starts a recursive purchase",function()
    local m=setup(); m.size[1]=2; m:vendor(1); m:open()
    m.onBuy=function() m:landPurchase(1,#m.purchases) end
    m:click(); eq(#m.purchases,1)
    local first=m.timers[2]; eq(first.delay,0); first.fn(); eq(#m.purchases,2)
    first.fn(); eq(#m.purchases,2)
    m.timers[4].fn(); eq(m:visible(),false); contains(m.log[1],"Purchased 400")
end)

test("Incomplete free-slot counts defer a merchant proposal",function()
    local m=setup(); m:vendor(1); local free=C_Container.GetContainerNumFreeSlots
    C_Container.GetContainerNumFreeSlots=function(b) if b==1 then return 0,1 else return free(b) end end
    m:open(); eq(m:visible(),false); noWrites(m)
    C_Container.GetContainerNumFreeSlots=free; m:fire("BAG_UPDATE_DELAYED"); eq(m:visible(),true)
end)

test("Two already-carried bank IDs are selectable, with the loaded ID first",function()
    local m=setup(); m.gear[0]=1; m:put(1,1,1,90); m:put(1,2,3,50)
    m:put(6,1,1,40); m:put(9,1,3,65); m:open(true)
    contains(body(),"Item 1 "); m:click("choose"); contains(body(),"Item 3 "); contains(body(),"Selected: 90 ")
    m:click(); eq(m.moves[1].id,3); eq(m.moves[1].to,2)
end)

test("A bank lock or lost access prevents pickup even when slots still appear readable",function()
    for _,cause in ipairs({"locked","readonly"}) do
        local m=bankWith(100)
        if cause=="locked" then m.bankLock=2 else m.readonly=true end
        m:click(); eq(m:visible(),false); noWrites(m)
    end
end)

test("Closing the bank between verified moves preserves the verified quantity",function()
    local m=setup(); m:put(6,1,1,50); m:put(9,1,1,80); m:open(true)
    m:click(); m:landMove(); m:close(); m:fire("PLAYERBANKSLOTS_CHANGED",1)
    eq(#m.moves,1); contains(m.log[1],"Withdrew 50"); eq(m:get(9,1).stackCount,80)
end)

test("A reload forgets open orders and needs a new interaction and a new click",function()
    local old=setup(); old:vendor(1); old:open(); old:click()
    local fresh=setup()
    fresh:fire("BAG_UPDATE_DELAYED"); fresh:fire("PLAYERBANKSLOTS_CHANGED",1)
    eq(fresh:visible(),false); noWrites(fresh)
    fresh:vendor(1); fresh:open(); noWrites(fresh)
end)

test("Merchant budget and quantity agree with exhaustive per-call pricing",function()
    local m=setup(); m.size[1]=1; m.data[1].stack=31
    local g=m:vendor(1); local s=m.ns.inventory({})
    local cases=0
    for _,price in ipairs({0,1,7,23}) do
        for _,lot in ipairs({1,3,8,20}) do
            for _,limit in ipairs({1,5,12,200}) do
                for _,stock in ipairs({-1,0,17,100}) do
                    for _,money in ipairs({0,1,6,29,1000}) do
                        g.price,g.stackCount,g.limit,g.numAvailable,m.gold=price,lot,limit,stock,money
                        local maxUnits=stock==-1 and 31 or math.min(31,stock)
                        local wanted,charge=0,0
                        for n=1,maxUnits do
                            local cost=0
                            for start=1,n,limit do
                                cost=cost+math.ceil(math.min(limit,n-start+1)*price/lot)
                            end
                            if cost<=money then wanted,charge=n,cost end
                        end
                        local q=m.ns.merchantOffers(s)[1]
                        eq(q and q.qty or 0,wanted); eq(q and q.cost or 0,charge)
                        cases=cases+1
                    end
                end
            end
        end
    end
    eq(cases,1280); noWrites(m)
end)

print(("%d passed, %d failed"):format(passed,failed))
if failed > 0 then os.exit(1) end
