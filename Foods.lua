-- Foods: records what each Cooking recipe's food does and what the Well Fed buffs you name do, for RaidRations.
-- In raid logs every food buff is called "Well Fed"; only the spell IDs differ, and only the game knows which food
-- gives which. RaidRations pairs them by the stats in the two texts (VendorPrinterDB.foods).
local _, ns = ...
local log = ns.Logger("Foods")
local L = ns.L

local COOKING = 185          -- Cooking skill line ID
local TRIES, RETRY = 6, 1    -- item and spell text arrives from the server a moment after it is asked for
local busy, scanner = false, nil

local function CookingOutputs()
    local out = {}
    for key, prof in pairs(ns.char.professions) do
        if prof.skillLineID == COOKING or (prof.skillLineID == nil and key == "Cooking") then
            for _, r in pairs(prof.recipes or {}) do
                if r.output then out[r.output] = true end
            end
        end
    end
    return out
end

local function TooltipLines(itemID)
    local lines = {}
    if C_TooltipInfo and C_TooltipInfo.GetItemByID then
        local data = C_TooltipInfo.GetItemByID(itemID)
        for _, l in ipairs(data and data.lines or {}) do
            if l.leftText and l.leftText ~= "" then lines[#lines + 1] = l.leftText end
        end
        return lines
    end
    -- Older clients: read a hidden tooltip.
    scanner = scanner or CreateFrame("GameTooltip", "VendorPrinterFoodTooltip", nil, "GameTooltipTemplate")
    scanner:SetOwner(WorldFrame, "ANCHOR_NONE")
    scanner:SetItemByID(itemID)
    for i = 1, scanner:NumLines() do
        local fs = _G["VendorPrinterFoodTooltipTextLeft" .. i]
        local t = fs and fs:GetText()
        if t and t ~= "" then lines[#lines + 1] = t end
    end
    scanner:Hide()
    return lines
end

-- -> name, the item's "Use:" text (the whole tooltip if it has none); nil while the item isn't loaded yet.
local function ItemText(itemID)
    local name = C_Item.GetItemNameByID(itemID)
    if not name then
        C_Item.RequestLoadItemDataByID(itemID)
        return nil
    end
    local ok, lines = pcall(TooltipLines, itemID)
    if not ok or #lines == 0 then return nil end
    local use, trigger = {}, ITEM_SPELL_TRIGGER_ONUSE or "Use:"
    for _, t in ipairs(lines) do
        if t:find(trigger, 1, true) then use[#use + 1] = t end
    end
    return name, table.concat(#use > 0 and use or lines, " ")
end

-- -> name, description; nil while the spell isn't loaded yet (or doesn't exist).
local function SpellText(spellID)
    local name = C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(spellID)
        or (GetSpellInfo and GetSpellInfo(spellID))
    local describe = C_Spell and C_Spell.GetSpellDescription or GetSpellDescription
    local desc = name and describe and describe(spellID)
    if not desc or desc == "" then
        if C_Spell and C_Spell.RequestLoadSpellData then C_Spell.RequestLoadSpellData(spellID) end
        return nil
    end
    return name, desc
end

-- /vp foods <Well Fed spell IDs>: RaidRations shows the command to paste, with the IDs seen in raids.
function ns.RecordFoods(args)
    if busy then
        ns.Print(L["Still looking up foods, one moment."])
        return
    end
    local buffs = {}
    for id in (args or ""):gmatch("%d+") do buffs[#buffs + 1] = tonumber(id) end
    local items = CookingOutputs()
    if not next(items) then
        ns.Print(L["No Cooking recipes recorded on this character yet: open your Cooking window once, then try again."])
        return
    end
    local out = { time = time(), character = UnitName("player"), items = {}, buffs = {} }
    local wanted, try = ns.CountKeys(items), 0
    log.info("Food lookup: %d Cooking recipe outputs, %d buffs (%s)", wanted, #buffs, table.concat(buffs, ", "))

    local function Pass()
        try = try + 1
        local missing = 0
        for itemID in pairs(items) do
            if not out.items[itemID] then
                local name, text = ItemText(itemID)
                if name then out.items[itemID] = { name = name, text = text } else missing = missing + 1 end
            end
        end
        for _, id in ipairs(buffs) do
            if not out.buffs[id] then
                local name, text = SpellText(id)
                if name then out.buffs[id] = { name = name, text = text } else missing = missing + 1 end
            end
        end
        if missing > 0 and try < TRIES then
            C_Timer.After(RETRY, Pass)
            return
        end
        busy = false
        ns.db.foods = out
        local found, unknown = 0, {}
        for _, id in ipairs(buffs) do
            if out.buffs[id] then found = found + 1 else unknown[#unknown + 1] = id end
        end
        log.info("Food lookup done: %d of %d foods, %d of %d buffs (unknown: %s)", ns.CountKeys(out.items), wanted,
            found, #buffs, table.concat(unknown, ", "))
        ns.Print(L["Food lookup done: %d foods, %d of %d Well Fed buffs."], ns.CountKeys(out.items), found, #buffs)
        if #unknown > 0 then ns.Print(L["Not found: %s"], table.concat(unknown, ", ")) end
        ns.OfferReload(L["Food lookup"])
    end
    busy = true
    ns.Print(L["Looking up %d foods and %d buffs..."], wanted, #buffs)
    Pass()
end
