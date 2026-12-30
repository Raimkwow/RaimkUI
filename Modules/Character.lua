local RUI = RaimkUI
-- Item level, gems and enchants written next to every piece of the character and inspect
-- windows, with a warning where one is missing.
-- Checked against Retail 12.1.7 (Blizzard_UIPanels_Game, Blizzard_InspectUI).
-- The texts live in our own frame on top of the window: it reads the items when the window
-- opens and when they change, and has no events at all while the window is closed.
local module = {}

-- Inventory slot, name of its button, side of the text, whether it takes an enchant.
-- The slots that can be enchanted are the ones of Midnight.
local SLOTS = {
    { 1, "HeadSlot", "RIGHT", true }, { 2, "NeckSlot", "RIGHT" }, { 3, "ShoulderSlot", "RIGHT", true },
    { 15, "BackSlot", "RIGHT" }, { 5, "ChestSlot", "RIGHT", true }, { 9, "WristSlot", "RIGHT" },
    { 10, "HandsSlot", "LEFT" }, { 6, "WaistSlot", "LEFT" }, { 7, "LegsSlot", "LEFT", true },
    { 8, "FeetSlot", "LEFT", true }, { 11, "Finger0Slot", "LEFT", true }, { 12, "Finger1Slot", "LEFT", true },
    { 13, "Trinket0Slot", "LEFT" }, { 14, "Trinket1Slot", "LEFT" },
    { 16, "MainHandSlot", "LEFT", true, true }, { 17, "SecondaryHandSlot", "RIGHT", true, true },
}
local GAP = 9                       -- from the icon to its text, clear of Blizzard's slot art
local WIDTH, WEAPON_WIDTH = 96, 66  -- longer enchant names are cut; the tooltip has them whole
local LEVEL_SIZE, ENCHANT_SIZE = 13, 10
local GREEN, RED = { 0.52, 0.90, 0.60 }, { 1, 0.42, 0.36 }
local EMPTY_SOCKET = "Interface\\ItemSocketingFrame\\UI-EmptySocket-"
local WEAPON = Enum.ItemClass.Weapon
local RARE = 3 -- item quality

local overlays = {} -- "Character", "Inspect" -> our frame on that window
local loader

local function DB()
    return RaimkUIDB.character
end

local Secret = RUI.IsSecret

------------------------------------------------------------------------------
-- Reading an item: one tooltip query gives its level, enchant and sockets
------------------------------------------------------------------------------
local PREFIX = ENCHANTED_TOOLTIP_LINE and ENCHANTED_TOOLTIP_LINE:match("^(.-)%%s") or ""

-- The game writes the kind of enchant first: "Enchant Ring - Name", "Encantar anillo: Name".
-- Next to the ring only the name is news, and there is room for little more.
local SEPARATORS = { " - ", " \226\128\147 ", ": ", "\239\188\154" }  -- the last ones: long dash, wide colon

local function ShortName(text)
    local cut
    for _, mark in ipairs(SEPARATORS) do
        local _, last = text:find(mark, 1, true)
        if last and last < #text and (not cut or last < cut) then cut = last end
    end
    return cut and strtrim(text:sub(cut + 1)):gsub("^%l", string.upper) or text
end

-- "Enchanted: Name |A:quality|a" becomes the quality mark followed by the name.
local function CleanEnchant(text)
    text = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|cn[^:]*:", ""):gsub("|r", "")
    if PREFIX ~= "" and text:sub(1, #PREFIX) == PREFIX then text = text:sub(#PREFIX + 1) end
    local quality = text:match("|A:([^:|]+)")
    text = ShortName(strtrim((text:gsub("|A.-|a", ""):gsub("|T.-|t", ""))))
    return (quality and ("|A:" .. quality .. ":13:13|a ") or "") .. text
end

local function ReadItem(unit, slot)
    local data = C_TooltipInfo.GetInventoryItem(unit, slot)
    if not data or not data.lines then return end
    local kinds = Enum.TooltipDataLineType
    local item = { id = data.dataInstanceID, sockets = {} }
    for _, line in ipairs(data.lines) do
        local text = line.leftText
        if line.type == kinds.ItemLevel then
            if text and not Secret(text) then item.level = text:match("%d+") end
        elseif line.type == kinds.ItemEnchantmentPermanent then
            if text and not Secret(text) and not item.enchant then item.enchant = CleanEnchant(text) end
        elseif line.type == kinds.GemSocket then
            if line.gemIcon then
                item.sockets[#item.sockets + 1] = "|T" .. line.gemIcon .. ":13:13:0:0:64:64:5:59:5:59|t"
            elseif line.socketType then
                item.sockets[#item.sockets + 1] = "|T" .. EMPTY_SOCKET .. line.socketType .. ":14:14|t"
            end
        end
    end
    return item
end

-- Only pieces worth an enchant: rare or better, on a character at the maximum level.
local function MissesEnchant(unit, slot, quality)
    local level = UnitLevel(unit)
    if Secret(level) or not level or level < GetMaxLevelForLatestExpansion() then return false end
    if not quality or quality < RARE then return false end
    if slot == 17 then
        local link = GetInventoryItemLink(unit, slot)
        if not link then return false end
        return select(6, C_Item.GetItemInfoInstant(link)) == WEAPON
    end
    return true
end

------------------------------------------------------------------------------
-- Writing it
------------------------------------------------------------------------------
local function UpdateSlot(overlay, entry, unit)
    local db = DB()
    local slot, enchantable = entry.slot[1], entry.slot[4]
    local item = ReadItem(unit, slot)
    if not item then
        entry.level:SetText("")
        entry.enchant:SetText("")
        return
    end
    if item.id then overlay.items[item.id] = true end

    local quality = GetInventoryItemQuality(unit, slot)
    if Secret(quality) then quality = nil end
    local parts = {}
    if db.itemLevel and item.level then parts[1] = item.level end
    if db.gems and #item.sockets > 0 then
        local gems = table.concat(item.sockets, " ")
        table.insert(parts, entry.slot[3] == "LEFT" and 1 or #parts + 1, gems)
    end
    entry.level:SetText(table.concat(parts, " "))
    if quality then
        local r, g, b = C_Item.GetItemQualityColor(quality)
        entry.level:SetTextColor(r, g, b)
    else
        entry.level:SetTextColor(1, 1, 1)
    end

    local text, color
    if db.enchants and item.enchant then
        text, color = item.enchant, GREEN
    elseif db.warnings and enchantable and not item.enchant and MissesEnchant(unit, slot, quality) then
        text, color = RUI.L.noEnchant, RED
    end
    entry.enchant:SetText(text or "")
    if color then entry.enchant:SetTextColor(color[1], color[2], color[3]) end

    -- One line sits at the middle of the icon; two lines share its height.
    local side = entry.slot[3]
    local other = side == "RIGHT" and "LEFT" or "RIGHT"
    local x = side == "RIGHT" and GAP or -GAP
    entry.level:ClearAllPoints()
    entry.enchant:ClearAllPoints()
    if text and #parts > 0 then
        entry.level:SetPoint("TOP" .. other, entry.button, "TOP" .. side, x, entry.slot[5] and 1 or -5)
        entry.enchant:SetPoint("TOP" .. other, entry.level, "BOTTOM" .. other, 0, -2)
    else
        entry.level:SetPoint(other, entry.button, side, x, 0)
        entry.enchant:SetPoint(other, entry.button, side, x, 0)
    end
end

local function UpdateOverlay(overlay)
    overlay.queued = false
    if not overlay:IsVisible() then return end
    local unit = overlay.getUnit()
    if not unit then return end
    wipe(overlay.items)
    for _, entry in ipairs(overlay.entries) do UpdateSlot(overlay, entry, unit) end
    if overlay.average then
        local level = C_PaperDollInfo.GetInspectItemLevel(unit)
        if DB().itemLevel and level and not Secret(level) and level > 0 then
            overlay.average:SetFormattedText("%.1f", level)
            overlay.averageLabel:Show()
        else
            overlay.average:SetText("")
            overlay.averageLabel:Hide()
        end
    end
end

-- Changing several pieces at once asks for a single update.
local function Queue(overlay)
    if overlay.queued then return end
    overlay.queued = true
    C_Timer.After(0.1, function() UpdateOverlay(overlay) end)
end

local EVENTS = { "UNIT_INVENTORY_CHANGED", "TOOLTIP_DATA_UPDATE" }

local function OnEvent(self, event, argument)
    if event == "TOOLTIP_DATA_UPDATE" then
        -- An item that was still loading has arrived.
        if not argument or not self.items[argument] then return end
    elseif event == "UNIT_INVENTORY_CHANGED" then
        if Secret(argument) or argument ~= self.getUnit() then return end
    end
    Queue(self)
end

local function Label(overlay, size, justify)
    local text = overlay:CreateFontString(nil, "OVERLAY")
    text:SetFont(STANDARD_TEXT_FONT, size, "OUTLINE")
    text:SetWordWrap(false)
    text:SetJustifyH(justify)
    return text
end

local function CreateOverlay(prefix, parent, getUnit, ownEvent)
    local overlay = CreateFrame("Frame", nil, parent)
    overlay:Hide()
    overlay:SetAllPoints()
    -- Above the 3D model.
    overlay:SetFrameLevel(parent:GetFrameLevel() + 20)
    overlay.getUnit, overlay.items, overlay.entries = getUnit, {}, {}
    for _, slot in ipairs(SLOTS) do
        local button = _G[prefix .. slot[2]]
        if RUI.IsSafe(button) then
            local justify = slot[3] == "RIGHT" and "LEFT" or "RIGHT"
            local entry = { slot = slot, button = button }
            entry.level = Label(overlay, LEVEL_SIZE, justify)
            entry.enchant = Label(overlay, ENCHANT_SIZE, justify)
            entry.enchant:SetWidth(slot[5] and WEAPON_WIDTH or WIDTH)
            overlay.entries[#overlay.entries + 1] = entry
        end
    end
    overlay:SetScript("OnShow", function(self)
        self:RegisterEvent(ownEvent)
        for _, event in ipairs(EVENTS) do self:RegisterEvent(event) end
        UpdateOverlay(self)
    end)
    overlay:SetScript("OnHide", overlay.UnregisterAllEvents)
    overlay:SetScript("OnEvent", OnEvent)
    overlays[prefix] = overlay
    return overlay
end

local function SetShown(prefix, shown)
    local overlay = overlays[prefix]
    if not overlay then return end
    if shown and overlay:IsShown() then
        UpdateOverlay(overlay) -- an option changed
    else
        overlay:SetShown(shown)
    end
end

function module:Apply()
    local db = DB()
    local inspect = db.enabled and db.inspect
    if db.enabled and not overlays.Character and RUI.IsSafe(PaperDollItemsFrame) then
        CreateOverlay("Character", PaperDollItemsFrame, function() return "player" end, "PLAYER_EQUIPMENT_CHANGED")
    end
    if inspect and not overlays.Inspect then
        if RUI.IsSafe(InspectPaperDollItemsFrame) then
            local overlay = CreateOverlay("Inspect", InspectPaperDollItemsFrame,
                function() return InspectFrame.unit end, "INSPECT_READY")
            overlay.average = Label(overlay, 18, "CENTER")
            overlay.average:SetPoint("TOP", InspectModelFrame, "TOP", 0, -6)
            overlay.average:SetTextColor(1, 1, 1)
            overlay.averageLabel = Label(overlay, 10, "CENTER")
            overlay.averageLabel:SetPoint("TOP", overlay.average, "BOTTOM", 0, -1)
            overlay.averageLabel:SetText(STAT_AVERAGE_ITEM_LEVEL)
            overlay.averageLabel:SetTextColor(0.72, 0.76, 0.82)
        else
            loader:RegisterEvent("ADDON_LOADED") -- the game loads that window on the first use
        end
    end
    SetShown("Character", db.enabled)
    SetShown("Inspect", inspect)
end

function module:OnLogin()
    loader = CreateFrame("Frame")
    loader:SetScript("OnEvent", function(self, _, name)
        if name ~= "Blizzard_InspectUI" then return end
        self:UnregisterEvent("ADDON_LOADED")
        module:Apply()
    end)
end

RUI.RegisterModule("character", module)
