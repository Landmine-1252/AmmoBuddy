# AmmoBuddy

AmmoBuddy offers Hunters two things in World of Warcraft: Forever. At a merchant, it offers to buy ammunition for the equipped bow, crossbow, or gun. At the character bank, it offers to move matching ammunition into the equipped quiver or ammo pouch. The dialog shows the item and quantity before the first click. Purchases also show the full copper cost.

There are no settings, dependencies, SavedVariables, or background services. Other classes get no dialog or interaction handlers.

## Installation

1. Locate `dist/AmmoBuddy-1.0.0.zip` in the source checkout or use the supplied installation ZIP.
2. Extract its `AmmoBuddy` folder into `World of Warcraft/_forever_/Interface/AddOns/`. If installing directly from source, copy the repository folder there and name it `AmmoBuddy`.
3. Check that `Interface/AddOns/AmmoBuddy/AmmoBuddy.toc` exists. Restart the game, enable **AmmoBuddy** in the AddOns list, and visit an ammunition merchant or your character bank on a Hunter.

The target is **Forever 1.60.1, interface 16001**. The local Battle.net manifest identified build `1.60.1.71309`. The installed client configuration and addon TOCs corroborated interface `16001`. AmmoBuddy checks the interface at login.

## At a merchant

AmmoBuddy uses item class and subclass IDs to match bows and crossbows with arrows and quivers, and guns with bullets and ammo pouches. It reads the selected ammo slot and counts each exact item ID across the backpack and equipped bags. The ammo-slot count represents carried rounds and is counted only once. A weapon and container mismatch produces a short explanation at a relevant interaction.

- **Restock** favors the selected ammo ID. With an empty ammo slot, ammunition in the holder takes priority over spare rounds in ordinary bags. Free space includes empty holder slots and room in unlocked stacks of the proposed ID. Matching rounds in other bags reduce the purchase quantity.
- **Upgrade** identifies a higher damage tier and shows the DPS difference. With no current supply, the addon ranks usable options by measured ammo DPS when available, then required level, item level, quality, and ID.
- **Backup** names the stronger ammunition and asks separately about buying the weaker rounds. The current supply and the strongest compared supply must each be below two of their own full stacks. AmmoBuddy leaves all equipment choices to the player.

Only usable, in-stock, coin-priced offers qualify. The quote respects the character's level, money, vendor stock, and per-call purchase limit. Each call costs its share of the displayed lot price, rounded up to a copper. This rounding is included in the total. With ammo already on hand, a top-off smaller than 10% of a stack, capped at 20 rounds, stays quiet.

**Buy** authorizes the exact displayed quantity and cost. A refill requiring several calls sends one at a time. Bag updates must show the full increase in the intended holder and the matching copper debit before another call can go out. AmmoBuddy rechecks the listing, remaining stock, and budget for each call. If the client blocks a follow-up, the order stops. Later merchant visits in that UI session use a separate click per call and display its price.

## At the bank

AmmoBuddy scans purchased, accessible **character-bank** containers. It reads storage IDs directly, so bag sorting, combined-bag views, and the positions of EllesmereUI buttons do not determine the destination. Guild and account storage are outside the scan.

A partly filled holder accepts only IDs already inside it. If the selected compatible ammunition conflicts with all of those IDs, the addon waits for the player to resolve the choice. With an empty holder, the selected ID and exact IDs already carried are eligible. With no supply, the dialog offers usable bank ammunition of the correct type. When several choices qualify, **Next ammo** cycles through them and displays the item ID and available tier information.

The dialog shows available bank stock, free holder space, and the total that fits. Each **Withdraw** click approves one exact move. AmmoBuddy fills a matching partial stack before using an empty slot, splitting the source stack when needed. After a bag update verifies both source and destination, the same dialog offers the next move. No bank move starts from an event or timer.

## Using the dialog

Hover over the icon for the game's item tooltip. Drag the dialog by its background if it covers a control. **Not Now** and **Escape** dismiss the suggestion for this visit. **Stop** ends the remaining work after confirmation. A request already sent to the game can still settle. A successful group produces one chat receipt. Closing the interaction, entering combat, or reloading clears the approval.

Example dialogs use illustrative stock and prices.

```text
AmmoBuddy
Restock your quiver.
Current: 425 [Sharp Arrow]
Buy 575 [Sharp Arrow] for 28s 75c.
[Buy 575 arrows]  [Not Now]
```

```text
AmmoBuddy
Backup ammunition for your ammo pouch.
Current: 135 [Thorium Shells]
Buy 800 [Accurate Slugs] for 40s.
Weaker than Thorium Shells. Buy as backup ammunition?
[Buy Backup Ammo]  [Not Now]
```

```text
AmmoBuddy
Refill your ammo pouch from the bank.
In your ammo pouch: 342 [Thorium Shells]
Bank: 1200    Free space: 858
Withdraw 858 [Thorium Shells].
This click moves 58 into your ammo pouch.
[Withdraw 58]  [Not Now]
```

## Client behavior and limitations

- The native merchant API accepts a quantity in rounds and chooses the delivery slots. AmmoBuddy cannot direct a purchase into a particular slot. If the game puts any of a purchase into an ordinary bag, verification stops the remaining calls and leaves the delivered items in place. The price and partial-lot behavior follow Blizzard's merchant UI and Fletcher's published Forever purchase probe. [Blizzard merchant UI, build 71309](https://github.com/Gethe/wow-ui-source/blob/e52e9b10ac9a55e7e3a7956f407da0872bf8a922/Interface/AddOns/Blizzard_UIPanels_Game/Mainline/MerchantFrame.lua) · [Fletcher](https://github.com/fl0renzi/Fletcher) · [Warcraft Wiki purchase API](https://warcraft.wiki.gg/wiki/API_BuyMerchantItem)
- Bank moves use the same addressed pickup and split operations as Blizzard's UI. Each move requires a clear cursor and rechecks the destination before placing the stack. If a pickup succeeds and placement becomes unsafe, AmmoBuddy stops. Check the cursor and return the stack manually if one is held. [Blizzard bank UI, build 71309](https://github.com/Gethe/wow-ui-source/blob/e52e9b10ac9a55e7e3a7956f407da0872bf8a922/Interface/AddOns/Blizzard_UIPanels_Game/Mainline/BankFrameTemplates.lua)
- Cross-tier comparisons use the client's localized ammo damage format. If a carried tier's DPS is unavailable, an exact-ID refill can still qualify. An unrecognized damage line suppresses comparisons that need it. Item names and rarity alone never authorize a downgrade. [Forever localized format strings](https://github.com/Ketho/BlizzardInterfaceResources/tree/forever/Resources/GlobalStrings)
- Delayed item data can postpone the first suggestion. Restricted or inconsistent data, a changed inventory layout, or an unverified receipt stops an accepted action. An unverified call times out after five seconds. The addon never retries a timed-out write. Hunter activation and restricted-value handling were also checked against a working Forever addon. [ForeverTrackingAid](https://github.com/matejkadlec/forever-addons/tree/master/addons/ForeverTrackingAid)

## Troubleshooting

| Symptom | What to check |
|---|---|
| No dialog at a merchant | Check class, ranged weapon, matching holder, free space, spare rounds, funds, and the merchant's visible stock. A full holder or plentiful stronger ammo can suppress the offer. |
| No bank offer | Check character-bank access, unlocked matching stacks, ammo selection, and holder capacity. Empty the cursor or finish any targeted spell. |
| An offer changed or timed out | Check actual bag counts, money, and the cursor. After the game settles, close and reopen the interaction for a fresh quote. |
| An unfamiliar tier gets no offer | Hover its game tooltip to let the client load the item, then reopen. A same-ID refill needs no DPS comparison. |
| The addon is absent from the list | Check the Forever flavor and folder nesting. For an interface check in game, run `/dump select(4, GetBuildInfo())` and look for `16001`. |

## Development and testing

The source checkout contains the mocked client and tests. From the repository root, use Lua 5.1 and its compiler.

```sh
make test
make package
```

Override `LUA` and `LUAC` to point to local executables if needed. Without Make, run `luac5.1 -p AmmoBuddy*.lua tests/*.lua`, then `lua5.1 tests/run.lua`. Packaging uses Python 3.9+ and writes `dist/AmmoBuddy-1.0.0.zip` with the five runtime files, TOC, README, and MIT license under one folder.

The tests load the addon's actual TOC order, deliver events, and click its actual dialog handlers against a mock API. They exercise transaction boundaries, item and bank selection, cache misses, restrictions, interruptions, synchronous and delayed receipts, and pricing. The mock cannot establish live server rounding, native placement priority, cursor behavior on a real split, protection rules, or screen layout. The following checks remain for a live Forever Hunter.

### Manual in-game checklist

Record the selected ammo, bag and bank counts, and money before each action. Check them again after the last inventory update.

| Check | Expected result |
|---|---|
| Open an ammunition vendor with an empty matching quiver. | One usable, level-appropriate offer shows the item, quantity, and full cost. Counts and money stay put until Buy. |
| Open with partial quiver stacks and matching rounds in the backpack. | Only room in eligible slots counts. Backpack spares reduce the quote. Occupied slots of another ID keep their contents. |
| Open with a completely full quiver. | No offer. |
| Visit a weaker vendor first with two full stacks of superior rounds, then with fewer than two stacks and some room. | The first visit stays quiet. The second warns about the weaker backup and names the stronger item. |
| Reject a purchase, use the merchant normally, then reopen and accept. Try a double-click. | Rejection suppresses the offer for the visit. Acceptance buys at most the displayed rounds for the displayed copper, with one final receipt. Check the ammo selection as well. |
| Visit a vendor that sells a stronger usable tier and does not sell the selected ID. | An upgrade identifies the new ammo and the measured DPS change. |
| Open a character bank containing matching rounds and a quiver with a partial stack plus an empty slot. | The quote is capped at available stock and free space. The first click targets the partial stack. Opening the bank makes no move. |
| Open with only mismatched ammunition, or with a gun and a quiver. | Mismatched stock produces no withdrawal. The incompatible holder produces an explanation at a relevant interaction. |
| Reject a withdrawal, reopen, accept one split, and wait before confirming another. | Rejection leaves every slot alone. Acceptance changes only the indicated bank stack and holder slot. The next move waits for a click. |
| Open with an empty holder and several usable bank types. | Cycle through the item IDs. Confirming withdraws only the displayed ID. |
| Close the merchant during a multi-call buy or close the bank during a move. Also test Stop, Escape, and a UI reload. | Any already-sent request can settle. No remaining step starts. A later visit calculates a fresh offer. |
| Repeat purchases and withdrawals with EllesmereUI Bags, including its combined view. | The same dialog and counts apply. The actual quiver receives the withdrawal regardless of visual sort order. The dialog can be dragged clear of either window. |

## License

MIT. See [LICENSE](LICENSE).
