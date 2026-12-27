-- UI: one movable window with three views (tabs):
--   vendor: craft -> sell to vendor   ah: craft -> sell on AH   flips: buy from vendor -> sell on AH
local _, ns = ...
local log = ns.Logger("UI")
local L = ns.L

local WIDTH, HEIGHT = 740, 480
local ROW_H = 20
local LIST_TOP = -102
local COL = { nameWidth = 250, costRight = 380, sellRight = 490, profitRight = 600, pctRight = 668, moneyWidth = 108, pctWidth = 62 }
local MIN_WIDTH, MIN_HEIGHT = 640, 300   -- narrower and the top-row checkboxes run into the scan buttons
-- COL is laid out for a row this wide; columns keep their distance from the row's right edge, so the name column
-- takes any extra width when the window is resized.
local ROW_W = WIDTH - 50
local function FromRight(x) return x - ROW_W end

local TABS = {
    { key = "vendor", label = L["Vendor"], tip = L["Craft, then sell to a vendor (the original Vendor Printer view)."] },
    { key = "ah", label = L["AH sale"], tip = L["Craft, then sell on the AH at the cheapest listing price, minus the 5% AH cut."], module = "ah" },
    { key = "flips", label = L["Flips"], tip = L["Buy from a vendor, sell on the AH for more (after the 5% cut). Only vendors you've visited."], module = "flips" },
}
local HEADERS = {
    vendor = { L["Recipe"], L["Cost"], L["Sells for"], L["Profit"], L["Profit %"] },
    ah = { L["Recipe"], L["Cost"], L["AH net"], L["Profit"], L["Profit %"] },
    flips = { L["Item"], L["Vendor price"], L["AH net"], L["Profit each"], L["Profit %"] },
}

local frame, scroll, content, statusText, scanButton, reagentButton, onOpenButton, emptyText
local headers, tabButtons = {}, {}
local GetItemInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo

-- Column sort, one per tab; header keys in column order.
local SORT_KEYS = { "name", "cost", "sell", "profit", "roi" }
local SORT_GETTERS = {
    recipe = {
        name = function(d) return (d.recipe.name or ""):lower() end,
        cost = function(d) return d.complete and d.cost or nil end,
        sell = function(d) return d.revenue end,
        profit = function(d) return d.profit end,
        roi = function(d) return d.roi end,
    },
    flip = {
        name = function(d) return (d.name or GetItemInfo(d.itemID) or ""):lower() end,
        cost = function(d) return d.buy end,
        sell = function(d) return d.net end,
        profit = function(d) return d.profit end,
        roi = function(d) return d.roi end,
    },
}
local rowPool = {}
local stats = { vendor = 0, ah = 0 }

local function CurrentTab()
    local tab = ns.db.settings.tab or "vendor"
    if tab ~= "vendor" and not ns.db.settings.modules[tab] then tab = "vendor" end
    return tab
end

local function ProfitText(data)
    if data.sell == nil then
        return data.mode == "ah" and L["|cff888888no AH price|r"] or L["|cff888888loading...|r"]
    end
    if data.profit == nil then return L["|cff888888missing prices|r"] end
    if data.profit > 0 then return "|cff40ff40" .. ns.Money(data.profit) .. "|r" end
    return ns.Money(data.profit)
end

-- Profit as a share of the cost: (what it sells for - cost) / cost. On the AH tab "sells for" is the AH price after the cut.
local function PercentText(roi)
    if roi == nil then return "|cff888888-|r" end
    local text = ("%+.0f%%"):format(roi * 100)
    if roi > 0 then return "|cff40ff40" .. text .. "|r" end
    if roi < 0 then return "|cffff6060" .. text .. "|r" end
    return text
end

local function WarningSuffix(warning)
    return warning and (" |cffff8040(" .. warning .. ")|r") or ""
end

local function SourceText(source)
    if not source then return L["a vendor"] end
    return source.npc .. ((source.zone and source.zone ~= "") and (" (" .. source.zone .. ")") or "")
end

---------------------------------------------------------------------------
-- Click actions (chat output)
---------------------------------------------------------------------------
local SOURCE_LABELS = { Vendor = L["Buy from a vendor"], AH = L["Buy on the Auction House"] }

function ns.PrintShoppingList(data)
    local crafts = math.max(ns.db.settings.crafts or 1, 1)
    local list = ns.ShoppingList(data, crafts)
    local valueLabel = data.mode == "ah" and L["AH value (after cut)"] or L["Vendor value"]
    log.info("Shopping list [%s]: %dx %q (recipe %d): %d vendor, %d AH, %d unpriced items, cost %.0fc, value %s, profit %s",
        data.mode, crafts, data.recipe.name or "?", data.recipeID or 0, #list.Vendor, #list.AH, #list.Missing, list.cost,
        tostring(list.revenue), tostring(list.profit))
    ns.Print(data.mode == "ah" and L["Shopping list for %dx %s (sell on the AH):"] or L["Shopping list for %dx %s (sell to a vendor):"],
        crafts, data.recipe.name or "?")
    for _, source in ipairs({ "Vendor", "AH" }) do
        if #list[source] > 0 then
            print("  |cffffd100" .. SOURCE_LABELS[source] .. ":|r")
            for _, entry in ipairs(list[source]) do
                print(("    %dx %s  %s%s"):format(entry.qty, ns.GetItemLink(entry.itemID),
                    ns.Money(entry.total), WarningSuffix(entry.warning)))
            end
        end
    end
    if #list.Missing > 0 then
        print(L["  |cffff5050No price yet:|r"])
        for _, entry in ipairs(list.Missing) do
            print(("    %dx %s"):format(entry.qty, ns.GetItemLink(entry.itemID)))
        end
    end
    local profit = list.profit and ((list.profit > 0 and "|cff40ff40" or "") .. ns.Money(list.profit) .. "|r") or "?"
    print((L["  Cost %s  |  %s %s  |  Profit %s"]):format(ns.Money(list.cost), valueLabel, ns.Money(list.revenue), profit))
    if data.mode == "ah" and data.listed then
        print((L["  |cff999999%d already listed on the AH: selling may take time.|r"]):format(data.listed))
    end
end

function ns.PrintFlip(data)
    local qty = math.max(ns.db.settings.crafts or 1, 1)
    log.info("Flip details: item %d x%d buy %.0fc net %.0fc profit %.0fc listed %s source %s", data.itemID, qty,
        data.buy, data.net, data.profit, tostring(data.listed), SourceText(data.source))
    ns.Print(L["Flip: %s"], ns.GetItemLink(data.itemID))
    print((L["  Buy from %s for %s each"]):format(SourceText(data.source), ns.Money(data.buy))
        .. (data.limited and L[" |cffff8040(limited stock)|r"] or ""))
    print((L["  Sell on the AH at %s (cheapest listing), you get %s after the 5%% cut"]):format(ns.Money(ns.db.ahMin[data.itemID]), ns.Money(data.net))
        .. (data.listed and (" " .. (L["(%d listed)"]):format(data.listed)) or ""))
    print((L["  Profit %s each, %s for %d  (%+.0f%%)"]):format(ns.Money(data.profit), ns.Money(data.profit * qty), qty,
        data.roi * 100))
end

---------------------------------------------------------------------------
-- Row tooltips
---------------------------------------------------------------------------
local function ShowRecipeTooltip(row, data)
    local recipe = data.recipe
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    GameTooltip:AddLine(recipe.name or "?", 1, 1, 1)
    GameTooltip:AddLine(data.profession .. (recipe.learned and "" or ("  |cffff8040" .. L["(not learned)"] .. "|r")), 0.7, 0.7, 0.7)
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine(L["Reagents per craft"], 1, 0.82, 0)
    for _, part in ipairs(data.parts) do
        local left = ("%dx %s"):format(part.qty, ns.GetItemLink(part.itemID))
        local right
        if part.unit then
            right = ns.Money(part.unit * part.qty) .. " |cff999999(" .. L[part.source] .. ")|r" .. WarningSuffix(part.warning)
        else
            right = L["|cffff5050no price|r"]
        end
        GameTooltip:AddDoubleLine(left, right, 1, 1, 1, 1, 1, 1)
    end
    GameTooltip:AddLine(" ")
    local qtyText = (recipe.qmin == recipe.qmax) and tostring(recipe.qmin) or ("%d-%d"):format(recipe.qmin, recipe.qmax)
    local each = data.mode == "ah" and L["%s each on AH (after cut)"] or L["%s each"]
    GameTooltip:AddDoubleLine((L["Output: %sx %s"]):format(qtyText, ns.GetItemLink(recipe.output)),
        each:format(ns.Money(data.sell)), 1, 1, 1, 1, 1, 1)
    if data.mode == "ah" and data.listed then
        GameTooltip:AddDoubleLine(L["Competition"], (L["%d listed on the AH"]):format(data.listed), 1, 0.82, 0, 1, 1, 1)
    end
    GameTooltip:AddDoubleLine(L["Cost"], ns.Money(data.complete and data.cost or nil), 1, 0.82, 0, 1, 1, 1)
    GameTooltip:AddDoubleLine(data.mode == "ah" and L["AH value"] or L["Vendor value"], ns.Money(data.revenue), 1, 0.82, 0, 1, 1, 1)
    GameTooltip:AddDoubleLine(L["Profit per craft"], ProfitText(data), 1, 0.82, 0, 1, 1, 1)
    if data.roi then
        GameTooltip:AddDoubleLine(L["Profit % (of cost)"], ("%+.0f%%"):format(data.roi * 100), 1, 0.82, 0, 1, 1, 1)
    end
    if not recipe.learned and recipe.source then
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(L["How to learn"], 1, 0.82, 0)
        GameTooltip:AddLine(recipe.source, 1, 1, 1, true)
    end
    if not data.complete then
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(L["Visit a vendor that sells the missing reagents, or scan the AH."], 0.6, 0.6, 0.6, true)
    end
    if data.mode == "ah" then
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(L["AH sales aren't guaranteed: check how many are listed before crafting a lot."], 0.6, 0.6, 0.6, true)
    end
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine((L["Click: open the recipe in your %s window and print a shopping list (%d crafts)"]):format(
        data.profession or "?", ns.db.settings.crafts or 1), 0.5, 0.8, 1, true)
    GameTooltip:Show()
end

local function ShowFlipTooltip(row, data)
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    -- The item's own tooltip; Tooltip.lua appends the flip and price lines.
    GameTooltip:SetItemByID(data.itemID)
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine(L["Click to print where to buy and how much it makes"], 0.5, 0.8, 1)
    GameTooltip:Show()
end

local function ShowTooltip(row)
    local data = row.data
    if not data then return end
    if row.kind == "flip" then ShowFlipTooltip(row, data) else ShowRecipeTooltip(row, data) end
end

local function MoneyText(parent)
    local fs = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    fs:SetWidth(COL.moneyWidth)
    fs:SetJustifyH("RIGHT")
    return fs
end

local function GetRow(i)
    local row = rowPool[i]
    if row then return row end

    row = CreateFrame("Button", nil, content)
    row:SetHeight(ROW_H)
    row:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -(i - 1) * ROW_H)
    row:SetPoint("RIGHT", content, "RIGHT")
    row:RegisterForClicks("LeftButtonUp")

    if i % 2 == 0 then
        local stripe = row:CreateTexture(nil, "BACKGROUND")
        stripe:SetAllPoints()
        stripe:SetColorTexture(1, 1, 1, 0.03)
    end
    local highlight = row:CreateTexture(nil, "HIGHLIGHT")
    highlight:SetAllPoints()
    highlight:SetColorTexture(1, 1, 1, 0.10)

    row.name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.name:SetPoint("LEFT", row, "LEFT", 4, 0)
    row.name:SetPoint("RIGHT", row, "RIGHT", FromRight(4 + COL.nameWidth), 0)
    row.name:SetJustifyH("LEFT")
    row.name:SetWordWrap(false)

    row.cost = MoneyText(row)
    row.cost:SetPoint("RIGHT", row, "RIGHT", FromRight(COL.costRight), 0)
    row.sell = MoneyText(row)
    row.sell:SetPoint("RIGHT", row, "RIGHT", FromRight(COL.sellRight), 0)
    row.profit = MoneyText(row)
    row.profit:SetPoint("RIGHT", row, "RIGHT", FromRight(COL.profitRight), 0)
    row.pct = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.pct:SetWidth(COL.pctWidth)
    row.pct:SetJustifyH("RIGHT")
    row.pct:SetPoint("RIGHT", row, "RIGHT", FromRight(COL.pctRight), 0)

    row:SetScript("OnEnter", ShowTooltip)
    row:SetScript("OnLeave", function() GameTooltip:Hide() end)
    row:SetScript("OnClick", function(self)
        if not self.data then return end
        if self.kind == "flip" then
            ns.PrintFlip(self.data)
        else
            -- the click is the hardware event the client wants before it opens a profession window
            ns.OpenRecipe(self.data.recipeID, self.data.profession, self.data.recipe.name)
            ns.PrintShoppingList(self.data)
        end
    end)

    rowPool[i] = row
    return row
end

---------------------------------------------------------------------------
-- Updates
---------------------------------------------------------------------------
local function AgoText(t)
    if not t then return L["never"] end
    local seconds = time() - t
    if seconds < 60 then return L["just now"] end
    if SecondsToTime then return (L["%s ago"]):format(SecondsToTime(seconds, true)) end
    return (L["%d min ago"]):format(math.floor(seconds / 60))
end

-- Cheap: uses cached counts, safe to call every second.
local function UpdateStatus()
    statusText:SetText((L["Vendor prices: %d   |   AH prices: %d (full scan %s, item scan %s)"]):format(
        stats.vendor, stats.ah, AgoText(ns.db.ahScanTime), AgoText(ns.db.ahReagentScanTime)))

    local text, enabled = ns.FullScanButtonState()
    scanButton:SetText(text)
    scanButton:SetEnabled(enabled)
    text, enabled = ns.ItemScanButtonState()
    reagentButton:SetText(text)
    reagentButton:SetEnabled(enabled)
    onOpenButton:SetText(({ ask = L["AH open: Ask"], auto = L["AH open: Auto scan"], off = L["AH open: Off"] })[ns.db.settings.scanOnOpen] or "?")
end

local function UpdateTabs()
    local current = CurrentTab()
    for _, button in ipairs(tabButtons) do
        local tab = button.tab
        local enabled = not tab.module or ns.db.settings.modules[tab.module]
        button:SetEnabled(enabled)
        button:SetText(tab.key == current and ("[" .. tab.label .. "]") or tab.label)
        if tab.key == current then button:LockHighlight() else button:UnlockHighlight() end
    end
    for i, text in ipairs(HEADERS[current]) do
        headers[i]:SetLabel(text)
        headers[i]:Refresh()
    end
end

local function RenderRecipeRow(row, data)
    local recipe = data.recipe
    local name = recipe.name or "?"
    if data.mode == "ah" and data.listed then name = name .. " |cff999999" .. (L["(%d listed)"]):format(data.listed) .. "|r" end
    if recipe.learned then
        row.name:SetText(name)
    else
        row.name:SetText("|cff9d9d9d" .. (recipe.name or "?") .. L[" (not learned)|r"])
    end
    row.cost:SetText(ns.Money(data.complete and data.cost or nil))
    row.sell:SetText(ns.Money(data.revenue))
    row.profit:SetText(ProfitText(data))
    row.pct:SetText(PercentText(data.roi))
end

local function RenderFlipRow(row, data)
    local name = data.name or ns.GetItemLink(data.itemID)
    local notes = {}
    if data.listed then notes[#notes + 1] = (L["%d listed"]):format(data.listed) end
    if data.limited then notes[#notes + 1] = L["|cffff8040limited|r"] end
    if #notes > 0 then name = name .. " |cff999999(" .. table.concat(notes, ", ") .. ")|r" end
    row.name:SetText(name)
    row.cost:SetText(ns.Money(data.buy))
    row.sell:SetText(ns.Money(data.net))
    row.profit:SetText("|cff40ff40" .. ns.Money(data.profit) .. "|r")
    row.pct:SetText(PercentText(data.roi))
end

local function EmptyMessage(tab)
    if tab == "flips" then
        if next(ns.db.vendor) == nil then return L["Visit vendors to record what they sell, then scan the AH."] end
        return L["No profitable flips with the prices you have. Scan the AH for fresher prices."]
    end
    if next(ns.char.professions) == nil then return L["Open your profession window to scan your recipes."] end
    if tab == "ah" and next(ns.db.ahMin) == nil then return L["Scan the AH to price your crafted items."] end
    return L["No recipes match the current filters."]
end

local function UpdateList()
    stats.vendor = ns.CountKeys(ns.db.vendor)
    stats.ah = ns.CountKeys(ns.db.ah)
    UpdateTabs()

    local tab = CurrentTab()
    local rows, kind
    if tab == "flips" then
        rows, kind = ns.BuildFlipRows(), "flip"
    else
        rows, kind = ns.BuildRows(tab), "recipe"
    end
    ns.SortRows(rows, ns.TableSortState(tab), SORT_GETTERS[kind])
    for i, data in ipairs(rows) do
        local row = GetRow(i)
        row.data, row.kind = data, kind
        if kind == "flip" then RenderFlipRow(row, data) else RenderRecipeRow(row, data) end
        row:Show()
    end
    for i = #rows + 1, #rowPool do
        rowPool[i]:Hide()
        rowPool[i].data = nil
    end
    content:SetHeight(math.max(#rows * ROW_H, 1))

    if #rows == 0 then
        emptyText:SetText(EmptyMessage(tab))
        emptyText:Show()
    else
        emptyText:Hide()
    end
    UpdateStatus()
end

---------------------------------------------------------------------------
-- Window
---------------------------------------------------------------------------
local function CreateCheck(label, x, settingKey)
    local check = CreateFrame("CheckButton", nil, frame, "UICheckButtonTemplate")
    check:SetSize(24, 24)
    check:SetPoint("TOPLEFT", frame, "TOPLEFT", x, -28)
    local text = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    text:SetPoint("LEFT", check, "RIGHT", 2, 0)
    text:SetText(label)
    check:SetChecked(ns.db.settings[settingKey])
    check:SetScript("OnClick", function(self)
        ns.db.settings[settingKey] = self:GetChecked() and true or false
        log.info("Setting %s = %s", settingKey, tostring(ns.db.settings[settingKey]))
        UpdateList()
    end)
    return check
end

local function CreateInput(label, x, width)
    local text = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    text:SetPoint("TOPLEFT", frame, "TOPLEFT", x, -64)
    text:SetText(label)
    local box = CreateFrame("EditBox", nil, frame, "InputBoxTemplate")
    box:SetAutoFocus(false)
    box:SetSize(width, 20)
    box:SetPoint("LEFT", text, "RIGHT", 10, 0)
    box:SetScript("OnEscapePressed", box.ClearFocus)
    box:SetScript("OnEnterPressed", box.ClearFocus)
    return box
end

function ns.TableSortState(tab)
    local sorts = ns.db.settings.sorts
    sorts[tab] = sorts[tab] or {}
    return sorts[tab]
end

-- Sortable column header; the sort is kept per tab.
local function Header(index, x, width, justify)
    local header = ns.SortHeader({ parent = frame, key = SORT_KEYS[index], width = width, justify = justify,
        getState = function() return ns.TableSortState(CurrentTab()) end,
        onChange = function()
            local state = ns.TableSortState(CurrentTab())
            log.info("Sort %s: %s %s", CurrentTab(), tostring(state.key), tostring(state.dir))
            UpdateList()
        end })
    if justify == "LEFT" then
        header:SetPoint("TOPLEFT", frame, "TOPLEFT", x, LIST_TOP + 18)
    else
        header:SetPoint("TOPRIGHT", frame, "TOPRIGHT", x - WIDTH, LIST_TOP + 18)   -- follows the columns on resize
    end
    return header
end

local function SimpleTooltip(button, title, body)
    button:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:AddLine(title)
        GameTooltip:AddLine(type(body) == "function" and body() or body, 1, 1, 1, true)
        GameTooltip:Show()
    end)
    button:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

local function CreateWindow()
    frame = CreateFrame("Frame", "VendorPrinterFrame", UIParent, "BasicFrameTemplateWithInset")
    frame:SetSize(WIDTH, HEIGHT)
    frame:SetPoint("CENTER")
    frame:SetFrameStrata("HIGH")
    frame:SetMovable(true)
    frame:EnableMouse(true)
    frame:SetClampedToScreen(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", frame.StartMoving)
    frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
    frame:Hide()
    tinsert(UISpecialFrames, "VendorPrinterFrame")   -- close with Escape

    local title = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    title:SetPoint("TOP", frame, "TOP", 0, -6)
    title:SetText("Vendor Printer")

    -- Row 1: filters + AH scans
    CreateCheck(L["Learned only"], 12, "learnedOnly")
    CreateCheck(L["Show missing prices"], 120, "showIncomplete")
    -- When the AH opens: ask / scan right away / nothing. Click to cycle.
    onOpenButton = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    onOpenButton:SetSize(120, 20)
    onOpenButton:SetPoint("TOPLEFT", frame, "TOPLEFT", 272, -30)
    onOpenButton:SetScript("OnClick", function()
        local s = ns.db.settings
        s.scanOnOpen = ({ ask = "auto", auto = L["off"], off = "ask" })[s.scanOnOpen] or "ask"
        log.info("Setting scanOnOpen = %s (button)", s.scanOnOpen)
        UpdateStatus()
    end)
    SimpleTooltip(onOpenButton, L["When the AH opens"],
        L["Ask: a prompt offers a full scan or an item scan, or Not now (default).\nAuto: scan right away (full scan if off cooldown, else items if prices are over 10 minutes old).\nOff: never; use the scan buttons.\nClick to change."])

    scanButton = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    scanButton:SetSize(120, 22)
    scanButton:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -14, -30)
    scanButton:SetScript("OnClick", function()
        log.info("Full scan button clicked")
        ns.StartAHScan(true)
    end)
    SimpleTooltip(scanButton, L["Full AH scan"],
        L["Every listing in one request. Prices everything (reagents, crafted items, flips), but allowed once per 15 minutes."])

    reagentButton = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    reagentButton:SetSize(110, 22)
    reagentButton:SetPoint("RIGHT", scanButton, "LEFT", -6, 0)
    reagentButton:SetScript("OnClick", function()
        log.info("Item scan button clicked (%s)", ns.IsReagentScanning() and "stop" or "start")
        ns.StartReagentScan(true)
    end)
    SimpleTooltip(reagentButton, L["Scan your items"], function()
        local list, counts = ns.ScanTargets()
        return (L["Checks %d items: %d reagents, %d crafted items, %d vendor items. No cooldown. Quick pass: cheapest prices in a few batch requests. Detail pass: exact prices only for reagents of recipes that can still profit. Click again to stop."])
            :format(#list, counts.reagents, counts.outputs, counts.vendor)
    end)

    -- Row 2: search, crafts, view tabs
    local search = CreateInput(L["Search"], 18, 150)
    search:SetText(ns.db.settings.search or "")
    search:SetScript("OnTextChanged", function(self)
        ns.db.settings.search = self:GetText() or ""
        ns.Debounce("search", 0.2, UpdateList)
        ns.Debounce("searchLog", 1.5, function() log.info("Search = %q", ns.db.settings.search) end)
    end)

    local crafts = CreateInput(L["Qty"], 245, 40)
    crafts:SetNumeric(true)
    crafts:SetMaxLetters(4)
    crafts:SetText(tostring(ns.db.settings.crafts or 10))
    crafts:SetScript("OnTextChanged", function(self)
        local n = tonumber(self:GetText())
        if n and n > 0 and n ~= ns.db.settings.crafts then
            ns.db.settings.crafts = n
            ns.Debounce("craftsLog", 1.5, function() log.info("Quantity = %d", ns.db.settings.crafts) end)
        end
    end)
    SimpleTooltip(crafts, L["Quantity"], L["Crafts used for shopping lists, or units for flip totals."])

    local previous
    for i = #TABS, 1, -1 do
        local tab = TABS[i]
        local button = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
        button:SetSize(80, 22)
        if previous then
            button:SetPoint("RIGHT", previous, "LEFT", -4, 0)
        else
            button:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -14, -60)
        end
        button.tab = tab
        button:SetScript("OnClick", function()
            ns.db.settings.tab = tab.key
            log.info("Tab = %s", tab.key)
            UpdateList()
        end)
        SimpleTooltip(button, tab.label, function()
            if tab.module and not ns.db.settings.modules[tab.module] then
                return tab.tip .. "\n\n" .. (L["Turned off. Enable with /vp module %s on"]):format(tab.module)
            end
            return tab.tip
        end)
        tabButtons[#tabButtons + 1] = button
        previous = button
    end

    -- Column headers line up with row columns (rows start at x = 12 inside the frame).
    headers[1] = Header(1, 16, COL.nameWidth, "LEFT")
    headers[2] = Header(2, 12 + COL.costRight, COL.moneyWidth, "RIGHT")
    headers[3] = Header(3, 12 + COL.sellRight, COL.moneyWidth, "RIGHT")
    headers[4] = Header(4, 12 + COL.profitRight, COL.moneyWidth, "RIGHT")
    headers[5] = Header(5, 12 + COL.pctRight, COL.pctWidth, "RIGHT")

    scroll = CreateFrame("ScrollFrame", nil, frame, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", frame, "TOPLEFT", 12, LIST_TOP)
    scroll:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -32, 32)

    content = CreateFrame("Frame", nil, scroll)
    content:SetSize(ROW_W, 1)
    scroll:SetScrollChild(content)
    frame:HookScript("OnSizeChanged", function(_, w) content:SetWidth(w - (WIDTH - ROW_W)) end)   -- rows follow resizing

    emptyText = frame:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    emptyText:SetPoint("CENTER", scroll, "CENTER")

    statusText = frame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    statusText:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 14, 12)

    local earnings = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    earnings:SetSize(90, 20)
    earnings:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -24, 8)   -- clear of the resize grip
    ns.MakeResizable(frame, ns.db.settings.window, MIN_WIDTH, MIN_HEIGHT)
    earnings:SetText(L["Earnings"])
    earnings:SetScript("OnClick", function() ns.ToggleReport() end)
    SimpleTooltip(earnings, L["Earnings"], L["Real profit from what you bought, crafted and sold (/vp report)."])

    frame:SetScript("OnShow", UpdateList)
    -- Keep the scan button's cooldown and "scanned ... ago" ticking while open.
    local elapsed = 0
    frame:SetScript("OnUpdate", function(_, dt)
        elapsed = elapsed + dt
        if elapsed >= 1 then
            elapsed = 0
            UpdateStatus()
        end
    end)
end

function ns.ToggleWindow()
    if not frame then
        log.debug("Creating window")
        CreateWindow()
    end
    frame:SetShown(not frame:IsShown())
    log.info("Window %s (tab %s)", frame:IsShown() and "opened" or "closed", CurrentTab())
end

function ns.Refresh()
    if frame and frame:IsShown() then
        ns.Debounce("ui", 0.1, UpdateList)
    end
end
