-- AHScanAsk: one "Scan the Auction House?" prompt for every addon that scans the AH.
--
-- Shared by AuctionTides, VendorPrinter and WaylaidWise (each ships this same file; the newest version wins).
-- When the AH opens, each addon that would like a scan calls AHScanAsk.Offer(...) instead of scanning. A moment
-- later one small window shows every offer:
--   * Full scan: a single ReplicateItems for everybody (the server allows one per 15 minutes, and every one of
--     these addons reads a full scan whoever asked for it). Shown when some addon offers one.
--   * Each addon's own quick scan (tracked items, reagents, crates...), one button each.
--   * Not now.
-- Picking one closes the window; so does closing the AH. Nothing scans until you pick.
--
-- Offer(addon, offers, info)
--   addon  = display name, e.g. "VendorPrinter"
--   offers = list of { kind = "full" | "quick", label = "Scan items", tip = "...", run = function() end }
--   info   = optional short line for the window ("prices 2 h old")
-- OnChoice(addon, fn): fn(choiceText) is called for that addon's logging whenever the user picks anything.

local VERSION = 2
if AHScanAsk and (AHScanAsk.version or 0) >= VERSION then return end
local Ask = AHScanAsk or {}
AHScanAsk = Ask
Ask.version = VERSION
Ask.offers = Ask.offers or {}       -- [addon] = { offers = {...}, info = "..." }, for the current AH visit
Ask.order = Ask.order or {}         -- addon names in the order they offered
Ask.listeners = Ask.listeners or {} -- [addon] = fn(choice)
Ask.buttons = Ask.buttons or {}

local TEXT = ({
    esES = {
        title = "¿Escanear la casa de subastas?",
        full = "Escaneo completo (todos los addons)",
        fullTip = "Un solo escaneo completo de la casa de subastas, que leen %s. Se permite uno cada 15 minutos; tarda un poco en un reino concurrido.",
        later = "Ahora no",
        laterTip = "Usa la casa de subastas ya. Escanea más tarde desde la ventana o el comando de cada addon.",
    },
    ptBR = {
        title = "Escanear a Casa de Leilões?",
        full = "Escaneamento completo (todos os addons)",
        fullTip = "Um único escaneamento completo da Casa de Leilões, lido por %s. Permitido uma vez a cada 15 minutos; demora um pouco em um reino movimentado.",
        later = "Agora não",
        laterTip = "Use a Casa de Leilões já. Escaneie depois pela janela ou pelo comando de cada addon.",
    },
})[GetLocale() == "esMX" and "esES" or GetLocale()] or {
    title = "Scan the Auction House?",
    full = "Full scan (every addon)",
    fullTip = "One full AH scan, read by %s. Allowed once every 15 minutes; takes a little while on a busy realm.",
    later = "Not now",
    laterTip = "Use the AH right away. Scan later from each addon's window or slash command.",
}

local SHOW_DELAY = 0.3              -- let every addon's AUCTION_HOUSE_SHOW handler offer first
local WIDTH = 330

local function Notify(choice)
    for name, fn in pairs(Ask.listeners) do
        local ok, err = pcall(fn, choice)
        if not ok and geterrorhandler then geterrorhandler()(("AHScanAsk listener %s: %s"):format(name, tostring(err))) end
    end
end

local function Reset()
    wipe(Ask.offers)
    wipe(Ask.order)
end

function Ask.Hide()
    if Ask.frame then Ask.frame:Hide() end
end

local function Choose(choice, fn)
    Ask.Hide()
    Notify(choice)
    Reset()
    if fn then fn() end
end

local function Button(i)
    local b = Ask.buttons[i]
    if not b then
        b = CreateFrame("Button", "AHScanAskButton" .. i, Ask.frame, "UIPanelButtonTemplate")
        b:SetHeight(22)
        b:SetScript("OnEnter", function(self)
            if not self.tip then return end
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:AddLine(self:GetText())
            GameTooltip:AddLine(self.tip, 1, 1, 1, true)
            GameTooltip:Show()
        end)
        b:SetScript("OnLeave", function() GameTooltip:Hide() end)
        Ask.buttons[i] = b
    end
    b:Show()
    return b
end

local function Build()
    local f = CreateFrame("Frame", "AHScanAskFrame", UIParent, "BackdropTemplate")
    f:SetWidth(WIDTH)
    f:SetFrameStrata("DIALOG")
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    f:SetMovable(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    if f.SetBackdrop then
        f:SetBackdrop({ bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark",
            edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border", tile = true, tileSize = 32, edgeSize = 24,
            insets = { left = 6, right = 6, top = 6, bottom = 6 } })
    end
    f.title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    f.title:SetPoint("TOP", 0, -16)
    f.title:SetText(TEXT.title)
    f.info = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    f.info:SetPoint("TOPLEFT", 18, -40)
    f.info:SetPoint("RIGHT", -18, 0)
    f.info:SetJustifyH("LEFT")
    f:Hide()
    Ask.frame = f
end

local function Place()
    local f = Ask.frame
    f:ClearAllPoints()
    if AuctionHouseFrame and AuctionHouseFrame:IsShown() then
        f:SetPoint("TOP", AuctionHouseFrame, "TOP", 0, -70)
    else
        f:SetPoint("TOP", UIParent, "TOP", 0, -160)
    end
end

function Ask.Show()
    if #Ask.order == 0 then return end
    if not Ask.frame then Build() end
    local f = Ask.frame
    for _, b in ipairs(Ask.buttons) do b:Hide() end

    -- Info lines, one per addon.
    local lines, full = {}, nil
    for _, addon in ipairs(Ask.order) do
        local o = Ask.offers[addon]
        lines[#lines + 1] = o.info and ("|cffffd100%s|r: %s"):format(addon, o.info) or ("|cffffd100%s|r"):format(addon)
        for _, offer in ipairs(o.offers) do
            if offer.kind == "full" and not full then full = { addon = addon, offer = offer } end
        end
    end
    f.info:SetText(table.concat(lines, "\n"))
    local y = -48 - f.info:GetStringHeight()

    local n = 0
    local function Row(text, tip, choice, fn)
        n = n + 1
        local b = Button(n)
        b:ClearAllPoints()
        b:SetPoint("TOPLEFT", 18, y)
        b:SetPoint("RIGHT", -18, 0)
        b:SetText(text)
        b.tip = tip
        b:SetScript("OnClick", function() Choose(choice, fn) end)
        y = y - 26
    end

    if full then
        local readers = {}
        for _, addon in ipairs(Ask.order) do readers[#readers + 1] = addon end
        Row(TEXT.full, TEXT.fullTip:format(table.concat(readers, ", ")), "full scan via " .. full.addon, full.offer.run)
    end
    for _, addon in ipairs(Ask.order) do
        for _, offer in ipairs(Ask.offers[addon].offers) do
            if offer.kind ~= "full" then
                Row(("%s: %s"):format(addon, offer.label), offer.tip, addon .. " " .. offer.label, offer.run)
            end
        end
    end
    y = y - 4
    Row(TEXT.later, TEXT.laterTip, "not now", nil)
    f:SetHeight(-y + 12)
    Place()
    f:Show()
end

function Ask.Offer(addon, offers, info)
    if not offers or #offers == 0 then return end
    if not Ask.offers[addon] then Ask.order[#Ask.order + 1] = addon end
    Ask.offers[addon] = { offers = offers, info = info }
    local token = {}
    Ask.token = token
    C_Timer.After(SHOW_DELAY, function() if Ask.token == token then Ask.Show() end end)
end

function Ask.OnChoice(addon, fn) Ask.listeners[addon] = fn end

function Ask.IsShown() return Ask.frame and Ask.frame:IsShown() or false end

-- Closing the AH drops the question and the offers.
Ask.events = Ask.events or CreateFrame("Frame")
Ask.events:UnregisterAllEvents()
Ask.events:RegisterEvent("AUCTION_HOUSE_CLOSED")
Ask.events:SetScript("OnEvent", function()
    if Ask.IsShown() then Notify("AH closed") end
    Ask.token = nil
    Ask.Hide()
    Reset()
end)
