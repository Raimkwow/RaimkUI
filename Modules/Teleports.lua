local RUI = RaimkUI
-- Mythic+ teleports: the dungeon icons of Blizzard's Mythic+ page take you there with a
-- click. Checked against Retail 12.1.7 (Blizzard_ChallengesUI, Blizzard_FrameXML).
-- Our buttons use Blizzard's template for spells cast by addon buttons out of combat. It is
-- not protected, so the window it sits on keeps working normally in combat.
local module = {}

local PORTAL = "Interface\\AddOns\\RaimkUI\\media\\portal.tga"

-- Instance map -> teleport spell, or the variants of it: each character knows only one.
-- A new season only needs its new dungeons here.
local SPELLS = {
    -- Midnight
    [2805] = 1254400, -- Windrunner Spire
    [2811] = 1254572, -- Magisters' Terrace
    [2813] = 1286809, -- Murder Row
    [2825] = 1286807, -- Den of Nalorakk
    [2859] = 1286801, -- The Blinding Vale
    [2874] = 1254559, -- Maisara Caverns
    [2915] = 1254563, -- Nexus-Point Xenas
    [2923] = 1286804, -- Voidscar Arena
    [2993] = 1286812, -- Altar of Fangs
    -- The War Within
    [2648] = 445443,  -- The Rookery
    [2649] = 445444,  -- Priory of the Sacred Flame
    [2651] = 445441,  -- Darkflame Cleft
    [2652] = 445269,  -- The Stonevault
    [2660] = 445417,  -- Ara-Kara, City of Echoes
    [2661] = 445440,  -- Cinderbrew Meadery
    [2662] = 445414,  -- The Dawnbreaker
    [2669] = 445416,  -- City of Threads
    [2773] = 1216786, -- Operation: Floodgate
    [2830] = 1237215, -- Eco-Dome Al'dani
    -- Dragonflight
    [2451] = 393222,  -- Uldaman: Legacy of Tyr
    [2515] = 393279,  -- The Azure Vault
    [2516] = 393262,  -- The Nokhud Offensive
    [2519] = 393276,  -- Neltharus
    [2520] = 393267,  -- Brackenhide Hollow
    [2521] = 393256,  -- Ruby Life Pools
    [2526] = 393273,  -- Algeth'ar Academy
    [2527] = 393283,  -- Halls of Infusion
    [2579] = 424197,  -- Dawn of the Infinite
    -- Shadowlands
    [2284] = 354469,  -- Sanguine Depths
    [2285] = 354466,  -- Spires of Ascension
    [2286] = 354462,  -- The Necrotic Wake
    [2287] = 354465,  -- Halls of Atonement
    [2289] = 354463,  -- Plaguefall
    [2290] = 354464,  -- Mists of Tirna Scithe
    [2291] = 354468,  -- De Other Side
    [2293] = 354467,  -- Theater of Pain
    [2441] = 367416,  -- Tazavesh, the Veiled Market
    -- Battle for Azeroth
    [1594] = { 467553, 467555 }, -- The MOTHERLODE!!: Alliance, Horde
    [1754] = 410071,  -- Freehold
    [1762] = 1286831, -- Kings' Rest
    [1763] = 424187,  -- Atal'Dazar
    [1822] = { 445418, 464256 }, -- Siege of Boralus: Alliance, Horde
    [1841] = 410074,  -- The Underrot
    [1862] = 424167,  -- Waycrest Manor
    [1877] = 1286828, -- Temple of Sethraliss
    [2097] = 373274,  -- Operation: Mechagon
    -- Legion
    [1458] = 410078,  -- Neltharion's Lair
    [1466] = 424163,  -- Darkheart Thicket
    [1477] = 393764,  -- Halls of Valor
    [1501] = 424153,  -- Black Rook Hold
    [1571] = 393766,  -- Court of Stars
    [1651] = 373262,  -- Return to Karazhan
    [1753] = 1254551, -- Seat of the Triumvirate
    -- Older expansions
    [1209] = { 1254557, 159898 }, -- Skyreach: Midnight, Warlords of Draenor
    [1176] = 159899,  -- Shadowmoon Burial Grounds
    [1195] = 159896,  -- Iron Docks
    [1208] = 159900,  -- Grimrail Depot
    [1279] = 159901,  -- The Everbloom
    [960] = 131204,   -- Temple of the Jade Serpent
    [643] = 424142,   -- Throne of the Tides
    [657] = 410080,   -- The Vortex Pinnacle
    [658] = 1254555,  -- Pit of Saron
    [670] = 445424,   -- Grim Batol
}

local buttons = {} -- Blizzard's dungeon icon -> our button on it
local events
local hooked = false

local function Enabled()
    return RaimkUIDB.mythicPlus.teleports
end

local Secret = RUI.IsSecret

-- The dungeon's teleport and whether this character has it.
local function GetTeleport(icon)
    local map = icon.mapID and select(6, C_ChallengeMode.GetMapUIInfo(icon.mapID))
    local spells = map and SPELLS[map]
    if not spells then return end
    if type(spells) == "number" then spells = { spells } end
    for _, spell in ipairs(spells) do
        if C_SpellBook.IsSpellKnownOrInSpellBook(spell) then return spell, true end
    end
    return spells[1], false
end

-- Seconds until it can be used again. The game hides it from addons in some places.
local function GetCooldown(spell)
    local info = C_Spell.GetSpellCooldown(spell)
    if not info or Secret(info) or Secret(info.startTime) or Secret(info.duration) then return end
    local left = info.startTime + info.duration - GetTime()
    if info.duration > 2 and left > 0 then return left end -- less is the global cooldown
end

local function FormatTime(seconds, short)
    local minutes = math.ceil(seconds / 60)
    local hours = math.floor(minutes / 60)
    if short then
        local text = hours > 0 and HOUR_ONELETTER_ABBR:format(hours) or MINUTE_ONELETTER_ABBR:format(minutes)
        return (text:gsub("%s", ""))
    end
    local text = MINUTE_ONELETTER_ABBR:format(minutes % 60)
    return hours > 0 and HOUR_ONELETTER_ABBR:format(hours) .. " " .. text or text
end

local function AddTooltip(icon)
    local button = buttons[icon]
    if not Enabled() or not button.spell then return end
    local left = button.known and GetCooldown(button.spell)
    GameTooltip:AddLine(" ")
    if not button.known then
        GameTooltip:AddLine(RUI.L.teleportLocked, 0.62, 0.64, 0.68, true)
    elseif left then
        GameTooltip:AddLine(RUI.L.teleportCooldown:format(FormatTime(left)), 1, 0.82, 0.35, true)
    elseif InCombatLockdown() then
        GameTooltip:AddLine(RUI.L.teleportCombat, 1, 0.42, 0.36, true)
    else
        GameTooltip:AddLine(RUI.L.teleport, 0.35, 0.78, 1, true)
    end
    GameTooltip:Show()
end

local function CreateButton(icon)
    local button = CreateFrame("Button", nil, icon, "InsecureActionButtonTemplate")
    button:SetAllPoints()
    button:RegisterForClicks("LeftButtonDown", "LeftButtonUp")
    button:SetAttribute("type", "spell")
    -- Blizzard's icon underneath keeps feeling the mouse, and with it its own tooltip.
    button:SetPropagateMouseMotion(true)
    local light = button:CreateTexture(nil, "HIGHLIGHT")
    light:SetPoint("TOPLEFT", 4, -4)
    light:SetPoint("BOTTOMRIGHT", -4, 4)
    light:SetColorTexture(0.20, 0.55, 0.95, 0.35)
    light:SetBlendMode("ADD")
    button.portal = button:CreateTexture(nil, "OVERLAY")
    button.portal:SetSize(20, 20)
    button.portal:SetPoint("BOTTOM", 0, 3)
    button.portal:SetTexture(PORTAL)
    button.time = button:CreateFontString(nil, "OVERLAY")
    button.time:SetFont(STANDARD_TEXT_FONT, 12, "OUTLINE")
    button.time:SetPoint("BOTTOM", 0, 5)
    button.time:SetTextColor(0.80, 0.84, 0.90)
    buttons[icon] = button
    icon:HookScript("OnEnter", AddTooltip)
    return button
end

local function UpdateIcon(icon)
    local button = buttons[icon] or CreateButton(icon)
    button.spell, button.known = GetTeleport(icon)
    button:SetAttribute("spell", button.known and button.spell or nil)
    button:EnableMouse(button.known or false)
    local left = button.known and GetCooldown(button.spell)
    button.portal:SetShown(button.known and not left or false)
    button.time:SetText(left and FormatTime(left, true) or "")
    button:Show()
end

local function Update()
    local icons = Enabled() and ChallengesFrame and ChallengesFrame.DungeonIcons
    if not icons then return end
    -- New buttons can only be prepared out of combat.
    if InCombatLockdown() then
        events:RegisterEvent("PLAYER_REGEN_ENABLED")
        return
    end
    for _, icon in ipairs(icons) do
        if RUI.IsSafe(icon) then UpdateIcon(icon) end
    end
end

function module:Apply()
    if not Enabled() then
        for _, button in pairs(buttons) do button:Hide() end
        return
    end
    if hooked then
        Update()
    elseif RUI.IsSafe(ChallengesFrame) then
        hooked = true
        hooksecurefunc(ChallengesFrame, "Update", Update)
        Update()
    else
        events:RegisterEvent("ADDON_LOADED") -- the game loads that page on the first use
    end
end

function module:OnLogin()
    events = CreateFrame("Frame")
    events:SetScript("OnEvent", function(self, event, name)
        if event == "PLAYER_REGEN_ENABLED" then
            self:UnregisterEvent(event)
            Update()
        elseif name == "Blizzard_ChallengesUI" then
            self:UnregisterEvent(event)
            module:Apply()
        end
    end)
end

RUI.RegisterModule("teleports", module)
