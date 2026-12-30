local ADDON_NAME = ...

RaimkUI = {}
local RUI = RaimkUI

RUI.name = ADDON_NAME
RUI.VERSION = (C_AddOns and C_AddOns.GetAddOnMetadata
    and C_AddOns.GetAddOnMetadata(ADDON_NAME, "Version")) or "1.0.1"
RUI.modules = {}
RUI.moduleOrder = {}

RUI.defaults = {
    schemaVersion = 26,
    activeCategory = "borders",
    optionsScale = 1,
    appearance = {
        enabled = false,
        intensity = 0.65,
        actions = true,
        units = true,
        minimap = true,
        castbars = true,
        windows = true,
        bags = true,
        quests = true,
        chat = true,
    },
    borders = {
        enabled = false,
        style = "graphite",
        iconZoom = 0,
        buffs = false,
    },
    actionBars = {
        rangeColor = false,
        hideHotkeys = false,
        hideMacroNames = false,
    },
    barFade = {
        enabled = false,
        combat = true,
        target = true,
        vehicle = true,
        alpha = 0,
        reveal = "bar",
        bars = {
            bar1 = true, bar2 = true, bar3 = true, bar4 = true, bar5 = true, bar6 = true,
            bar7 = true, bar8 = true, pet = true, stance = true, bags = false, menu = false,
        },
    },
    character = {
        enabled = false,
        itemLevel = true,
        gems = true,
        enchants = true,
        warnings = true,
        inspect = true,
    },
    mythicPlus = {
        teleports = false,
    },
    buffTimers = {
        enabled = false,
        size = 12,
    },
    gryphons = {
        enabled = true,
        locked = true,
        visible = true,
        alpha = 1,
        scale = 1,
        size = 110,
        style = "modern",
        left = { point = "BOTTOM", relativePoint = "BOTTOM", x = -360, y = 76 },
        right = { point = "BOTTOM", relativePoint = "BOTTOM", x = 360, y = 76 },
    },
    frames = {
        classColorHealth = false,
        mirrorPlayerFrame = false,
        targetBarsToPortrait = true,
        hideUnitNames = false,
        hideUnitFrameShadow = false,
        hideCombatGlow = false,
        hidePvPIcon = false,
        hideGroupLabels = false,
        hideClassResource = false,
        hideTotemIndicator = false,
        hidePlayerPower = false,
        hidePlayerAlternatePower = false,
        hideAlternatePower = false,
        petClassColor = false,
        petHideShadow = false,
        targetAuraEnhance = false,
        targetAuraScale = 1.25,
        targetAuraOffsetX = 0,
        targetAuraOffsetY = 0,
        targetBuffLimit = 0,
    },
    hud = {
        hideBags = false,
        hideMicroMenu = false,
    },
    qualityOfLife = {
        autoSellJunk = false,
        autoRepairPersonal = false,
        autoRepairGuild = false,
        maxCameraDistance = false,
        hdGraphics = false,
        hideRedErrorMessages = false,
        graphicsProfile = "custom",
    },
    minimap = {
        enabled = false,
        scale = 1,
        alpha = 1,
        hideZoneText = false,
        hideCalendar = false,
        hideTracking = false,
        hideAddonCompartment = false,
        hideExpansionButton = false,
    },
}

function RUI.CopyDefaults(src, dst)
    for key, value in pairs(src) do
        if type(value) == "table" then
            if type(dst[key]) ~= "table" then
                dst[key] = {}
            end
            RUI.CopyDefaults(value, dst[key])
        elseif dst[key] == nil then
            dst[key] = value
        end
    end
end

function RUI.RegisterModule(name, module)
    if RUI.modules[name] == nil then
        RUI.moduleOrder[#RUI.moduleOrder + 1] = name
    end
    RUI.modules[name] = module
end

-- True for the values the game hides from addons: they can not be compared or used.
function RUI.IsSecret(value)
    return issecretvalue and issecretvalue(value) or false
end

-- False for anything the game does not let addons read or change.
function RUI.IsSafe(object)
    if issecretvalue and issecretvalue(object) then return false end
    if type(object) ~= "table" then return false end
    if object.IsForbidden then
        local ok, forbidden = pcall(object.IsForbidden, object)
        if not ok or (issecretvalue and issecretvalue(forbidden)) or forbidden then return false end
    end
    return true
end

-- Blizzard's regular bars: action, pet, stance and possess buttons.
RUI.BAR_BUTTONS = { "ActionButton", "MultiBarBottomLeftButton", "MultiBarBottomRightButton",
    "MultiBarLeftButton", "MultiBarRightButton", "MultiBar5Button", "MultiBar6Button",
    "MultiBar7Button", "PetActionButton", "StanceButton", "PossessButton" }

function RUI.ForEachButton(prefixes, callback)
    for _, prefix in ipairs(prefixes) do
        for i = 1, 12 do
            local button = _G[prefix .. i]
            if RUI.IsSafe(button) and RUI.IsSafe(button.icon) then callback(button) end
        end
    end
end

function RUI.Print(message)
    print("|cffffd200Raimk|cff00c0ffUI|r: " .. tostring(message))
end

function RUI.ApplyAll()
    for _, name in ipairs(RUI.moduleOrder) do
        local module = RUI.modules[name]
        if module and module.Apply then
            module:Apply()
        end
    end
end

function RUI.RunMigrations()
    local schemaVersion = tonumber(RaimkUIDB.schemaVersion)
    if not schemaVersion then
        schemaVersion = 1
    end
    RaimkUIDB.schemaVersion = math.max(1, math.floor(schemaVersion))

    if RaimkUIDB.schemaVersion < 3 then
        -- RaimkUI now ships with gryphons disabled by default because
        -- GryphonBarEnds may already be handling the placed ornaments.
        RaimkUIDB.gryphons.enabled = false
        RaimkUIDB.schemaVersion = 3
    end

    if RaimkUIDB.schemaVersion < 4 then
        -- Keep RaimkUI focused on frames while the placed GryphonBarEnds
        -- ornaments remain active in the user's UI.
        RaimkUIDB.gryphons.enabled = false
        RaimkUIDB.schemaVersion = 4
    end

    if RaimkUIDB.schemaVersion < 5 then
        RaimkUIDB.frames.hideLevelText = RaimkUIDB.frames.hideLevelText or false
        RaimkUIDB.frames.hideUnitFrameShadow = RaimkUIDB.frames.hideUnitFrameShadow or false
        RaimkUIDB.frames.hideCombatGlow = RaimkUIDB.frames.hideCombatGlow or false
        RaimkUIDB.schemaVersion = 5
    end

    if RaimkUIDB.schemaVersion < 6 then
        RaimkUIDB.frames.hideUnitNames = RaimkUIDB.frames.hideUnitNames or RaimkUIDB.frames.hideLevelText or false
        RaimkUIDB.frames.petClassColor = RaimkUIDB.frames.petClassColor or false
        RaimkUIDB.frames.petHideShadow = RaimkUIDB.frames.petHideShadow or false
        RaimkUIDB.schemaVersion = 6
    end

    if RaimkUIDB.schemaVersion < 7 then
        RaimkUIDB.frames.hideUnitNames = RaimkUIDB.frames.hideUnitNames or RaimkUIDB.frames.hideLevelText or false
        RaimkUIDB.frames.hideLevelText = nil
        RaimkUIDB.frames.roundPortraits = nil
        RaimkUIDB.frames.hideBarBackgrounds = nil
        RaimkUIDB.schemaVersion = 7
    end

    if RaimkUIDB.schemaVersion < 8 then
        if type(GryphonBarEndsDB) == "table" then
            local old = GryphonBarEndsDB
            local new = RaimkUIDB.gryphons

            new.enabled = true
            new.visible = old.visible ~= false
            new.locked = old.locked ~= false
            new.alpha = old.alpha or new.alpha
            new.scale = old.scale or new.scale
            new.size = old.size or new.size
            new.style = old.style or new.style

            for _, side in ipairs({ "left", "right" }) do
                if old[side] then
                    new[side].point = old[side].point or new[side].point
                    new[side].relativePoint = old[side].relativePoint or new[side].relativePoint
                    new[side].x = old[side].x or new[side].x
                    new[side].y = old[side].y or new[side].y
                end
            end
        else
            RaimkUIDB.gryphons.enabled = true
        end

        RaimkUIDB.schemaVersion = 8
    end

    if RaimkUIDB.schemaVersion < 9 then
        RaimkUIDB.hud = RaimkUIDB.hud or {}
        RaimkUIDB.hud.hideBags = RaimkUIDB.hud.hideBags or false
        RaimkUIDB.hud.hideMicroMenu = RaimkUIDB.hud.hideMicroMenu or false
        RaimkUIDB.schemaVersion = 9
    end

    if RaimkUIDB.schemaVersion < 10 then
        RaimkUIDB.frames.targetAuraEnhance = RaimkUIDB.frames.targetAuraEnhance or false
        RaimkUIDB.frames.targetAuraScale = RaimkUIDB.frames.targetAuraScale or 1.25
        RaimkUIDB.schemaVersion = 10
    end

    if RaimkUIDB.schemaVersion < 11 then
        RaimkUIDB.frames.targetAuraOffsetX = RaimkUIDB.frames.targetAuraOffsetX or 0
        RaimkUIDB.frames.targetAuraOffsetY = RaimkUIDB.frames.targetAuraOffsetY or 0
        RaimkUIDB.schemaVersion = 11
    end

    if RaimkUIDB.schemaVersion < 12 then
        RaimkUIDB.frames.hidePvPIcon = RaimkUIDB.frames.hidePvPIcon or false
        RaimkUIDB.schemaVersion = 12
    end

    if RaimkUIDB.schemaVersion < 13 then
        RaimkUIDB.frames.hideGroupLabels = RaimkUIDB.frames.hideGroupLabels or false
        RaimkUIDB.schemaVersion = 13
    end

    if RaimkUIDB.schemaVersion < 14 then
        RaimkUIDB.schemaVersion = 14
    end

    if RaimkUIDB.schemaVersion < 15 then
        RaimkUIDB.optionsScale = RaimkUIDB.optionsScale or 1
        RaimkUIDB.schemaVersion = 15
    end

    if RaimkUIDB.schemaVersion < 16 then
        RaimkUIDB.frames.hidePlayerPower = RaimkUIDB.frames.hidePlayerPower or false
        RaimkUIDB.frames.hidePlayerAlternatePower = RaimkUIDB.frames.hidePlayerAlternatePower or false
        RaimkUIDB.schemaVersion = 16
    end

    if RaimkUIDB.schemaVersion < 17 then
        RaimkUIDB.qualityOfLife = RaimkUIDB.qualityOfLife or {}
        RUI.CopyDefaults(RUI.defaults.qualityOfLife, RaimkUIDB.qualityOfLife)
        RaimkUIDB.schemaVersion = 17
    end

    if RaimkUIDB.schemaVersion < 18 then
        RaimkUIDB.qualityOfLife = RaimkUIDB.qualityOfLife or {}
        RaimkUIDB.qualityOfLife.graphicsProfile = RaimkUIDB.qualityOfLife.graphicsProfile or "custom"
        RaimkUIDB.schemaVersion = 18
    end

    if RaimkUIDB.schemaVersion < 19 then
        RaimkUIDB.minimap = RaimkUIDB.minimap or {}
        RUI.CopyDefaults(RUI.defaults.minimap, RaimkUIDB.minimap)
        RaimkUIDB.schemaVersion = 19
    end

    if RaimkUIDB.schemaVersion < 20 then
        RaimkUIDB.qualityOfLife = RaimkUIDB.qualityOfLife or {}
        RaimkUIDB.qualityOfLife.hideRedErrorMessages = RaimkUIDB.qualityOfLife.hideRedErrorMessages or false
        RaimkUIDB.schemaVersion = 20
    end

    if RaimkUIDB.schemaVersion < 21 then
        RaimkUIDB.frames.hideTotemIndicator = RaimkUIDB.frames.hideTotemIndicator or false
        RaimkUIDB.schemaVersion = 21
    end

    if RaimkUIDB.schemaVersion < 22 then
        -- The separate aura border option was retired when enhanced auras
        -- returned to Blizzard's native icon edge.
        RaimkUIDB.frames.targetAuraBorder = nil
        RaimkUIDB.schemaVersion = 22
    end

    if RaimkUIDB.schemaVersion < 23 then
        -- Zero keeps Blizzard's normal TargetFrame buff limit.
        RaimkUIDB.frames.targetBuffLimit = RaimkUIDB.frames.targetBuffLimit or 0
        RaimkUIDB.schemaVersion = 23
    end
    if RaimkUIDB.schemaVersion < 24 then
        RUI.CopyDefaults(RUI.defaults.appearance, RaimkUIDB.appearance)
        RaimkUIDB.schemaVersion = 24
    end
    if RaimkUIDB.schemaVersion < 25 then
        -- PetFrame position/scale moved to Blizzard's Edit Mode (taint fix).
        RaimkUIDB.frames.petFrameMove = nil
        RaimkUIDB.frames.petFrameScale = nil
        RaimkUIDB.frames.petFrame = nil
        RaimkUIDB.schemaVersion = 25
    end
    if RaimkUIDB.schemaVersion < 26 then
        -- New Borders section (its defaults are already copied): open the panel there once.
        RaimkUIDB.activeCategory = "borders"
        RaimkUIDB.schemaVersion = 26
    end
end
local eventFrame = CreateFrame("Frame")
eventFrame:RegisterEvent("ADDON_LOADED")
eventFrame:RegisterEvent("PLAYER_LOGIN")
eventFrame:SetScript("OnEvent", function(self, event, addonName)
    if event == "ADDON_LOADED" and addonName == ADDON_NAME then
        if type(RaimkUIDB) ~= "table" then
            RaimkUIDB = {}
        end
        local hasSavedSettings = next(RaimkUIDB) ~= nil
        if not hasSavedSettings and type(GryphonBarEndsDB) == "table" then
            -- First installation after the standalone addon: enter at its
            -- migration instead of treating this as a completely new profile.
            RaimkUIDB.schemaVersion = 7
            hasSavedSettings = true
        end
        if hasSavedSettings and RaimkUIDB.schemaVersion == nil then
            RaimkUIDB.schemaVersion = 1
        end
        RUI.CopyDefaults(RUI.defaults, RaimkUIDB)
        if hasSavedSettings then
            RUI.RunMigrations()
        end
        self:UnregisterEvent("ADDON_LOADED")
    elseif event == "PLAYER_LOGIN" then
        for _, name in ipairs(RUI.moduleOrder) do
            local module = RUI.modules[name]
            if module and module.OnLogin then
                module:OnLogin()
            end
        end

        RUI.ApplyAll()
        RUI.Print("loaded. Use /rui to open the options panel.")
    end
end)

SLASH_RAIMKUI1 = "/rui"
SLASH_RAIMKUI2 = "/raimkui"
SLASH_RAIMKUI3 = "/gbe"
SLASH_RAIMKUI4 = "/gryphonbarends"
SlashCmdList.RAIMKUI = function(input)
    input = string.lower(input or "")
    if input == "reload" then
        ReloadUI()
    elseif RUI.OpenOptions then
        RUI.OpenOptions()
    end
end

-- Addon Compartment (minimap addon menu) entry declared in the TOC.
function RaimkUI_OnAddonCompartmentClick()
    if RUI.OpenOptions then
        RUI.OpenOptions()
    end
end
