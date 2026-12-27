# Vendor Printer

WoW Forever addon: finds recipes that make money when you buy the reagents (AH or vendor, whichever is cheaper) and sell the crafted item to a vendor. No AH reselling.

## Views (tabs in `/vp`)

| Tab | What | Revenue used |
| --- | --- | --- |
| Vendor (default) | Craft, sell to a vendor | Vendor sell price x avg output qty |
| AH sale (module `ah`) | Craft, sell on the AH | Cheapest AH listing x 0.95 (5% AH cut) x avg output qty; shows units listed as competition |
| Flips (module `flips`) | Buy from a vendor, sell on the AH | Cheapest AH listing x 0.95 minus vendor price; only vendors you've visited (`vendorSource` remembers who and where) |

Every tab has a **Profit %** column: profit as a share of the cost, `(what one sells for - cost) / cost`. On the AH sale tab "what one sells for" is the cheapest listing after the 5% cut; on Flips the cost is the vendor price.

Modules toggle with `/vp module ah|flips [on|off]`; off removes the tab, the extra items from the quick pass and the tooltip lines. Sell-side prices use `ahMin` (cheapest listing, what you'd match), buy-side uses `ah` (depth average). AH deposit is ignored (refunded on sale). Sell-through rate isn't available from the API: the listed count is the only competition signal.

## Install

`./install.sh` symlinks this folder into `_forever_/Interface/AddOns/`. Edit here, `/reload` in game.

## Use

1. Open each profession window once (records learned and unlearned recipes). Professions are recognised by their skill line ID, not their name, which the game translates: after changing the game language, a profession stored under its old name ("Alquimia") is folded into one entry on load, and renamed with its recipes updated to the current language the next time you open its window. Before 0.4.2 a language change listed every recipe twice.
2. Visit merchants: their prices are recorded automatically.
3. Open the Auction House: prices update automatically (see "AH scanning" below).
4. `/vp` opens the list, sorted by profit per craft. Click a column header to sort by it: ascending, descending, then back to the default (kept per tab). Hover for reagent breakdown and how to learn. Click a recipe row to open its profession window on that recipe (`C_TradeSkillUI.OpenRecipe`, which needs the click as a hardware event; not in combat) and get a shopping list in chat.
5. At a vendor, **Alt+click** an item to buy any amount: type e.g. 193 and the addon makes the purchases (one purchase is capped at a stack, usually 20, so 193 = 9 x 20 + 1 x 13). A progress bar shows how far it got; it stops by itself when the vendor sells out, money runs out, or items stop arriving (bags full), and prints what it bought.

Both windows (`/vp` and `/vp report`) resize by dragging the grip in their bottom-right corner; the size is saved. The main window's name column takes the extra width (minimum 640x300); the earnings window grows from its normal size and shows more recent transactions when taller.

Commands: `/vp`, `/vp report`, `/vp scan`, `/vp reagents`, `/vp onopen ask|auto|off`, `/vp depth <n>`, `/vp progress <milestones|all|off>`, `/vp tooltip`, `/vp module ah|flips [on|off]`, `/vp merchant [on|off]`, `/vp sound`, `/vp flipmin <silver> [percent]`, `/vp ahpanel`, `/vp reloadask`, `/vp foods <ids>`, `/vp log ...`, `/vp debug`, `/vp reset`, `/vp forget`, `/vp help`.

## AH scanning

| Mode | How | Speed | Limit |
| --- | --- | --- | --- |
| Full scan | One `ReplicateItems` request, whole AH | Usually seconds | Once per 15 min (server) |
| Reagent scan | Two passes over reagents of recorded recipes (all professions), see below | Quick pass: a few requests; detail: ~3 s per item (measured: 113 items took 367 s one by one) | None |

Reagent scan passes:
1. **Quick**: `SearchForItemKeys` in batches of 50 → cheapest price + total quantity per item. Covers reagents, plus crafted outputs (ah module) and recorded vendor items (flips module). Prices marked `ahQuick` ("cheapest listing only").
2. **Detail**: per-item `SendSearchQuery` for the depth price, only for AH-bought reagents of recipes still profitable (vendor or AH sale) or of unknown value at quick prices. Depth price >= cheapest price, so recipes losing money at cheapest prices are safely skipped.
Without `SearchForItemKeys` the scan falls back to detail-checking every reagent.

Opening the AH scans nothing until you say so. A small **Scan the Auction House?** window (`AHScanAsk.lua`, shared with AuctionTides and WaylaidWise: one window for all of them) offers **Full scan (every addon)** if it's off cooldown (one request that every one of these addons reads, whoever asked for it), **VendorPrinter: Scan items** if the newest prices are older than 10 minutes, and **Not now**. The window's "AH open:" button or `/vp onopen ask|auto|off` changes this: `auto` scans right away as before (full scan if off cooldown, else the item scan), `off` never asks. A reagent scan stops when the AH closes or a full scan starts; clicking its button again stops it. A reagent whose per-item (detail) search finds zero listings has its old AH price removed; unanswered items keep their old price and a warning is printed. The quick pass never removes a price: WoW Forever's batch search leaves out many listed items (on 2026-12-10 it missed 490 of 778 that a full scan had priced a minute earlier, and crafts showed "no AH price"), so an item missing from its results keeps its last price, and a full scan from the last 15 minutes beats the quick pass's price (the browse price can lag behind). The next full scan replaces every price anyway. Note: reagent searches can show up in Blizzard's AH browse pane while running.

When a full scan or item scan finishes, a **Reload now?** popup offers a `/reload` (0.6.0): WoW writes the new prices to disk only on reload or logout, and RaidRations reads them from there. **Later** closes it. It doesn't show after a stopped scan, while another scan is still running (the last one to finish asks), or in combat. `/vp reloadask` turns it off and on (`settings.reloadAfterScan`).

`/vp foods <spell IDs>` (0.7.0) records, for RaidRations, the "Use:" text of every food your Cooking recipes make and the description of each Well Fed buff you list (`VendorPrinterDB.foods`). In raid logs every food buff is called "Well Fed" and only its spell ID tells them apart, so RaidRations pairs buffs with foods by the stats in those texts. RaidRations' Profit tab (Cooking) shows the command to paste, with the IDs seen in raids. Then reload (the same popup offers it).

## Earnings report (`Ledger.lua`, `Report.lua`)

`/vp report` (or Earnings in the main window) shows the profit you actually made: today, last 7 and 30 days and all time, split by activity (craft and sell to a vendor, craft and sell on the AH, vendor-to-AH flips, other resales), your best items, and recent transactions.

How it counts:
- **Purchases** of reagents of your recipes (vendor or AH) and of vendor items with an AH price are recorded at the price paid. A purchase counts only once your money actually drops, so refused ones (bags full, no money) don't count.
- **Crafts** of your recorded recipes move the reagents' cost into the product (oldest stock first). Reagents you didn't buy while tracking (owned before, gathered, looted) are costed at today's cheapest price. The report shows what share of costs is estimated this way.
- **Sales** to a vendor (right-click at a merchant) and on the AH (the "Auction successful" mail's invoice: sale price minus the 5% cut, deposit refund excluded) book profit = revenue - cost of the units sold. Units not bought or crafted while tracking aren't counted.

Hooks: `BuyMerchantItem`, `C_Container.UseContainerItem`, `C_AuctionHouse.StartCommoditiesPurchase` / `COMMODITY_PRICE_UPDATED` / `COMMODITY_PURCHASE_SUCCEEDED`, `C_AuctionHouse.PlaceBid`, `TakeInboxMoney` / `AutoLootMailItem` with `GetInboxInvoiceInfo`, `UNIT_SPELLCAST_SUCCEEDED` (recipe ID = spell ID) + `BAG_UPDATE_DELAYED` for the product count. All `hooksecurefunc` (no taint). Data: `VendorPrinterCharDB.ledger` (per character: stock lots, last 1000 transactions, daily and per-item totals). Reset clears it.

Limits: items used, destroyed or mailed away stay in "unsold stock" at cost; buying back a sold item counts as a new purchase; AH sales collected before this version aren't counted.

## Vendor flip alerts (`Merchant.lua`)

On every merchant visit, after the merchant is scanned, each gold-priced item is checked against AH prices (`ahMin` x 0.95 minus this vendor's price). Flips with at least `flipMinProfit` (default 1s) and `flipMinROI` (default 10%) get: a green glow + "+profit" on the merchant item button (follows page changes via `MerchantFrame_UpdateMerchantInfo`, hidden on buyback), a side panel docked to the merchant window (top 8, hover = item tooltip, click = details in chat, warns if AH prices are over a day old), one chat line and a coin sound per visit. No AH data yet → one tip per session to do a full scan. Overlays are kept in the addon's own table, never as fields on Blizzard frames (taint). `/vp merchant [on|off]`, `/vp sound`, `/vp flipmin <silver> [percent]`.

## Bulk buy (`BulkBuy.lua`)

Alt+left-click on a merchant item button (merchant tab only; this replaces the game's own Alt+click there) opens the "Buy in bulk" box with the price, the purchase count and the vendor's stock. Purchases go out one at a time (every 0.3 s, each waits for the items to arrive, 3 s timeout), each capped at `GetMerchantItemMaxStack` and the vendor's stock, and reduced to what you can afford. Items sold in lots (e.g. 5 per purchase) are rounded up to whole lots. Closing the merchant or the box stops it.

## AH panel (`AHPanel.lua`)

A small panel docked to the right of `AuctionHouseFrame` with Full scan (shows cooldown), Scan items (shows progress, click to stop) and Open list, plus price age. If Auction Tides is installed too, there's also **Scan auctions**, which refreshes who undercuts you: it asks Auction Tides (`AuctionTidesAPI`) to search each item you have up live (like clicking it in the AH; about 2 s per item), so the AH Price column on the Auctions tab shows the cheapest price from someone else, and a chat line lists the undercut ones. It shows progress while running (click to stop), and waits while a Vendor Printer scan runs. Button states come from `ns.FullScanButtonState` / `ns.ItemScanButtonState`, shared with the main window. `/vp ahpanel` toggles it; `/vp scan` and `/vp reagents` still work. A **Vendor Printer** button under the AH window opens the list too (no need to type `/vp`); it shares one row with the Auction Tides, Farm Folio and WaylaidWise buttons (`AHButtons.lua`, the same file in each addon, newest version wins).

## Item tooltips

Any item tooltip (bags, merchant window, profession reagent/output icons, links) gets a "Vendor Printer" section when the item has a known price, is a reagent in recorded recipes, or is something you craft: AH flip profit + vendor name/zone (flips module), AH net for items you craft (ah module), AH price (depth avg, or "cheapest listing" after a quick pass, with thin-supply warning), vendor buy price (limited stock flagged), which is cheaper, how many of your recipes use it, and AH price age. Hooked via `TooltipDataProcessor.AddTooltipPostCall` (fallback `OnTooltipSetItem`). Skipped in combat and on comparison tooltips. `/vp tooltip` toggles it.

## Progress reporting

Long actions (both scans) show a movable on-screen bar (`Progress.lua`) with phase, done/total, % and ETA, plus chat lines: every 10% by default, `/vp progress all` for every item, `/vp progress off` for none. The window's reagent button shows `Stop Q 50/113` (quick) / `Stop D 3/8` (detail).

## How prices work

- Vendor price: lowest seen per unit. Items with limited stock are flagged.
- Reagent cost uses only vendors with unlimited stock (`vendorUnlimited`). A reagent sold only in limited amounts (Earthroot, basic fish...) is priced from the AH, or shows "missing prices" without one. Tooltips and flips still show the limited vendor price, marked "limited stock".
- AH price: average unit price of the cheapest `depth` units (default 20), so one cheap listing doesn't fake a margin. Fewer units listed than `depth` is flagged ("only N on AH").
- 100-unit price (0.5.0): every full scan and per-item search also saves the average unit price of the cheapest 100 units of each item (`ah100`, with `ah100Units` = units in it, fewer when fewer are listed). Vendor Printer itself doesn't use it: it's for RaidRations' Profit tab, which reads the saved variables. It's fixed at 100, independent of `/vp depth`.
- Revenue: vendor sell price x average output quantity.
- Recipes with any unpriced reagent show "missing prices" (hide with the checkbox).

## Logging

Every meaningful action is logged (events, scan decisions and their reasons, per-item scan results and timings, recipe changes, skips, settings, slash commands, chat messages, errors with stacks). `Log.lua` holds the logger; each module uses `local log = ns.Logger("<Module>")`.

- Stored in SavedVariable `VendorPrinterLog` (ring buffer, last 5000 lines), written to disk on `/reload` or logout: `_forever_/WTF/Account/<ACCOUNT>/SavedVariables/VendorPrinter.lua`. Claude can read it there directly.
- Default level DEBUG. `/vp log [n]` shows the last n lines; `/vp log level <debug|info|warn|error>`; `/vp log echo [on|off]` mirrors new lines to chat live; `/vp log clear`.
- Errors inside event handlers, timers and debounced calls are caught with `xpcall`, logged with `debugstack`, then passed to WoW's normal error handler.
- High-frequency paths log only on change (recipe rescans on every craft, list rebuilds), and noisy events (`GET_ITEM_INFO_RECEIVED`, search result events) aren't logged per event.

## Files

| File | Role |
| --- | --- |
| `Log.lua` | Leveled, timestamped logger persisted to `VendorPrinterLog`; `SafeCall` error capture; `/vp log` commands |
| `Core.lua` | Namespace, SavedVariables defaults, event dispatch (errors logged), helpers, slash commands, `/vp debug` |
| `Resize.lua` | `ns.MakeResizable`: bottom-right drag grip, resize bounds, saved window size |
| `Sort.lua` | Clickable column headers (ascending, descending, off) and the stable row sort |
| `Progress.lua` | On-screen progress bar, chat milestones, ETA for long actions |
| `AHScanAsk.lua` | The shared "Scan the Auction House?" prompt (same file in AuctionTides and WaylaidWise; the newest copy wins) |
| `Prices.lua` | Merchant price recording, full AH scan (ours or another addon's; chunked, depth price, timeout), reagent scan (throttle-aware queue), what to offer or run when the AH opens |
| `Recipes.lua` | Reads the open profession window, merges into per-character data; opens a recipe from a row click |
| `Calc.lua` | Cheapest source per reagent, profit/ROI, filters + sort, shopping lists |
| `Ledger.lua` | Earnings ledger: purchases, crafts and sales confirmed by money changes, stock lots, profit per activity |
| `Tooltip.lua` | Prices + recipe usage on item tooltips (reagent usage index rebuilt when recipes change) |
| `Merchant.lua` | Vendor flip alerts: item button glow, side panel, chat line + sound |
| `BulkBuy.lua` | Alt+click amount box at vendors; splits big purchases into stack-sized ones |
| `AHPanel.lua` | Scan buttons docked to the AH window |
| `UI.lua` | Window, rows, tooltips, search, crafts box, status bar |
| `Report.lua` | Earnings window (`/vp report`): profit per period and activity, best items, recent transactions |

SavedVariables: `VendorPrinterDB` (account: prices, settings), `VendorPrinterCharDB` (character: recipes, earnings ledger).

## Status

- 2026-11-11: v0.1 written and tested outside the game with a mocked API (prices, scan, recipes, calc, shopping list, slash commands). Not yet run in game.
- Unverified on Forever: interface `16001`, exact API names. First thing in game: `/vp debug`.
- 2026-11-20: Profit % column, row click opens the recipe, Alt+click bulk buy. Tested in the addon sandbox (use cases `VendorPrinter/vendor-flips`, `ah-sale`, `bulk-buy`, and the sandbox's bulk-buy test); not yet in game. To check in game: the profession window opens on the right recipe (if `OpenRecipe` is blocked, the fallback opens the profession via its skill line), and the game's own Alt+click on merchant items doesn't also fire.
- 2026-12-21 (0.7.1): bulk buy fixed. Every click on Buy failed because WoW Forever has no global `GetItemCount` (only `C_Item.GetItemCount`); the sandbox still had it, so the tests passed. A full scan's thousands of `REPLICATE_ITEM_LIST_UPDATE` events no longer fill the log and push everything else out. Tested in the addon sandbox, which no longer has that global (new use case `VendorPrinter/bulk-vials`: 400 Crystal Vials, sold in lots of 5). To check in game: Alt+click a vial and buy 400 (20 free bag slots).

## Ideas (not built)

- Tooltip line on items showing their cheapest source
- Account-wide view across alts' professions
- Profit per hour / batch planning with your gold budget

## Languages

English, Spanish (Spain and Latin America) and Brazilian Portuguese, picked from the game's own language. Terms follow Blizzard's official translations. Slash commands stay the same in every language, and log lines are in English.

To add or fix one, edit the files in `Locales/`: each line is the English text and its translation, and anything missing shows in English.

## License

MIT No Attribution (see [LICENSE](LICENSE)): use it, change it, share it, sell it. No credit needed.
