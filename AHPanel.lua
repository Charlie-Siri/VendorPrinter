-- AHPanel: small panel docked to the right of the Auction House window with the scan buttons.
-- "Scan auctions" asks Auction Tides (AuctionTidesAPI) to search each item you have up live: its AH Price column on
-- the Auctions tab is where undercuts show. Without Auction Tides the panel has no such button.
local _, ns = ...
local log = ns.Logger("AHPanel")
local L = ns.L

local panel

local function Update()
    if not panel then return end
    local text, enabled = ns.FullScanButtonState()
    panel.full:SetText(text)
    panel.full:SetEnabled(enabled)
    text, enabled = ns.ItemScanButtonState()
    panel.items:SetText(text)
    panel.items:SetEnabled(enabled)
    if panel.auctions then
        text, enabled = ns.AuctionsScanButtonState()
        panel.auctions:SetText(text)
        panel.auctions:SetEnabled(enabled)
    end

    local newest = math.max(ns.db.ahScanTime or 0, ns.db.ahReagentScanTime or 0)
    if newest > 0 then
        local age = time() - newest
        panel.status:SetText((L["Prices: %s"]):format(age < 60 and L["just now"]
            or (L["%s ago"]):format(SecondsToTime and SecondsToTime(age, true) or (L["%d min"]):format(math.floor(age / 60)))))
    else
        panel.status:SetText(L["No AH prices yet"])
    end
end

local function TidesAPI()
    local api = _G.AuctionTidesAPI
    return type(api) == "table" and api.ScanMyAuctions and api.MyAuctionsScanState and api or nil
end

-- Label, enabled, tooltip line. Our own scans share the AH's search results, so wait for them to finish.
function ns.AuctionsScanButtonState()
    local text, enabled, tip, running = TidesAPI().MyAuctionsScanState()
    if enabled and not (running or text:find("^Stop")) and (ns.IsAHScanning() or ns.IsReagentScanning()) then
        return text, false, L["Wait for Vendor Printer's scan to finish."]
    end
    return text, enabled, tip
end

local function Button(label, y, onClick, tipTitle, tipBody)
    local button = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
    button:SetSize(136, 22)
    button:SetPoint("TOP", panel, "TOP", 0, y)
    button:SetText(label)
    button:SetScript("OnClick", onClick)
    button:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(tipTitle)
        GameTooltip:AddLine(type(tipBody) == "function" and tipBody() or tipBody, 1, 1, 1, true)
        GameTooltip:Show()
    end)
    button:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return button
end

local function CreatePanel()
    local parent = _G.AuctionHouseFrame
    if not parent then
        log.warn("AuctionHouseFrame not found: AH panel not created (use /vp scan instead)")
        return
    end
    panel = CreateFrame("Frame", "VendorPrinterAHPanel", parent, "BackdropTemplate")
    local hasTides = TidesAPI() ~= nil
    panel:SetSize(160, hasTides and 158 or 132)
    panel:SetPoint("TOPLEFT", parent, "TOPRIGHT", 2, -28)
    panel:SetBackdrop({
        bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        edgeSize = 16, insets = { left = 4, right = 4, top = 4, bottom = 4 },
    })
    panel:SetBackdropColor(0, 0, 0, 0.85)

    local title = panel:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("TOP", 0, -10)
    title:SetText("Vendor Printer")

    panel.full = Button(L["Full scan"], -30, function()
        log.info("AH panel: full scan clicked")
        ns.StartAHScan(true)
    end, L["Full AH scan"], L["Every listing in one request: prices reagents, crafted items and flips. Allowed once per 15 minutes."])

    panel.items = Button(L["Scan items"], -56, function()
        log.info("AH panel: item scan clicked (%s)", ns.IsReagentScanning() and "stop" or "start")
        ns.StartReagentScan(true)
    end, L["Scan your items"], function()
        local list, counts = ns.ScanTargets()
        return (L["Checks %d items (%d reagents, %d crafted, %d vendor). No cooldown. Click again to stop."])
            :format(#list, counts.reagents, counts.outputs, counts.vendor)
    end)

    if hasTides then
        panel.auctions = Button(L["Scan auctions"], -82, function()
            local api = TidesAPI()
            log.info("AH panel: scan auctions clicked (Auction Tides API v%s)", tostring(api.version))
            api.ScanMyAuctions()
        end, L["Scan your auctions"], function()
            local _, _, tip = ns.AuctionsScanButtonState()
            return tip
        end)
    end

    Button(L["Open list"], hasTides and -108 or -82, function()
        log.info("AH panel: open list clicked")
        ns.ToggleWindow()
    end, "Vendor Printer", L["Open the recipe and flip list (/vp)."])

    panel.status = panel:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    panel.status:SetPoint("BOTTOM", 0, 12)

    local elapsed = 0
    panel:SetScript("OnUpdate", function(_, dt)
        elapsed = elapsed + dt
        if elapsed >= 0.5 then
            elapsed = 0
            Update()
        end
    end)
    log.info("AH panel created (Scan auctions button: %s)", hasTides and "yes" or "no, Auction Tides not installed")
end

ns.On("AUCTION_HOUSE_SHOW", function()
    if not ns.db.settings.ahPanel then return end
    if not panel then CreatePanel() end
    if panel then
        panel:Show()
        Update()
    end
end)

function ns.SetAHPanelShown(shown)
    if panel then panel:SetShown(shown and ns.ahOpen) end
end

-- Under the AH window, in the row of addon buttons the AH addons share (AHButtons.lua): opens the list like /vp.
AHButtonRow.Add("VendorPrinter", 4, "Vendor Printer", "Vendor Printer",
    L["Your recipes and flips, priced from the AH and the vendors (/vp)."], function()
        log.info("AH button: open list clicked")
        ns.ToggleWindow()
    end)
