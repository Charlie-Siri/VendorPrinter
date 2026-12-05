-- AHButtons: one row of addon buttons under the Auction House window, shared by the user's AH addons
-- (AuctionTides, FarmFolio, WaylaidWise, VendorPrinter each ship this same file; the newest version loaded wins).
-- Each addon adds its button with an order; the shown ones line up right to left from the window's bottom right
-- corner, so a hidden button leaves no gap and none overlap.
--
--   AHButtonRow.Add(key, order, label, tooltipTitle, tooltipText, onClick) -> button (made once the AH UI exists)
--   AHButtonRow.Width() -> how wide the row is (to keep other things under the window clear of it)
local VERSION = 1
if AHButtonRow and (AHButtonRow.version or 0) >= VERSION then return end

local Row = AHButtonRow or {}
AHButtonRow = Row
Row.version = VERSION
Row.entries = Row.entries or {}   -- [key] = { order, label, title, text, onClick, button }

local GAP, HEIGHT, MIN_WIDTH = 4, 22, 90

function Row.Layout()
    local parent = _G.AuctionHouseFrame
    if not parent then return end
    local list = {}
    for _, e in pairs(Row.entries) do
        if e.button and e.button:IsShown() then list[#list + 1] = e end
    end
    table.sort(list, function(a, b) return a.order < b.order end)
    local x = 0
    for _, e in ipairs(list) do
        e.button:ClearAllPoints()
        e.button:SetPoint("TOPRIGHT", parent, "BOTTOMRIGHT", -x, -2)
        x = x + e.button:GetWidth() + GAP
    end
    Row.width = x
end

function Row.Width() return Row.width or 0 end

local function Make(key, e)
    local parent = _G.AuctionHouseFrame
    if e.button or not parent then return e.button end
    local b = CreateFrame("Button", "AHButtonRow" .. key, parent, "UIPanelButtonTemplate")
    b:SetHeight(HEIGHT)
    b:SetText(e.label)
    local fs = b:GetFontString()
    b:SetWidth(math.max(MIN_WIDTH, math.ceil((fs and fs:GetStringWidth() or 70) + 24)))
    b:SetScript("OnClick", function(...) e.onClick(...) end)
    b:SetScript("OnEnter", function(self)
        if not e.title then return end
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine(e.title)
        if e.text then GameTooltip:AddLine(e.text, 1, 1, 1, true) end
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    b:HookScript("OnShow", Row.Layout)
    b:HookScript("OnHide", Row.Layout)
    e.button = b
    return b
end

-- Add (or update) a button. Safe to call before the AH UI has loaded: it's made when the AH opens.
function Row.Add(key, order, label, title, text, onClick)
    local e = Row.entries[key] or {}
    Row.entries[key] = e
    e.order, e.label, e.title, e.text, e.onClick = order, label, title, text, onClick
    local b = Make(key, e)
    Row.Layout()
    return b
end

function Row.Button(key) local e = Row.entries[key]; return e and e.button end

-- Blizzard_AuctionHouseUI loads when the AH first opens: make the buttons then.
Row.events = Row.events or CreateFrame("Frame")
Row.events:RegisterEvent("AUCTION_HOUSE_SHOW")
Row.events:SetScript("OnEvent", function()
    for key, e in pairs(Row.entries) do Make(key, e) end
    Row.Layout()
    if C_Timer then C_Timer.After(0, function()
        for key, e in pairs(Row.entries) do Make(key, e) end
        Row.Layout()
    end) end
end)
