local RUI = RaimkUI
local module = {}
local states, hooked, writing = {}, {}, {}
local events, queued, registeredEnabled
-- Blizzard never recolours this art and the SetVertexColor hook catches other addons, so
-- one look after each loading screen is enough.
local REFRESH = "PLAYER_ENTERING_WORLD"

local Secret, Safe = RUI.IsSecret, RUI.IsSafe

local function Read(object, method)
    if not Safe(object) or not object[method] then return nil end
    local ok, a, b, c, d = pcall(object[method], object)
    if not ok or Secret(a) or Secret(b) or Secret(c) or Secret(d) then return nil end
    return a, b, c, d
end

local function Equal(a, b)
    if not a or not b then return false end
    for i = 1, #a do
        if math.abs(a[i] - b[i]) > 0.0001 then return false end
    end
    return true
end

local function Color(texture)
    local r, g, b, a = Read(texture, "GetVertexColor")
    if type(r) == "number" and type(g) == "number" and type(b) == "number" then
        return { r, g, b, a or 1 }
    end
end

local function Paint(texture, state)
    writing[texture] = true
    texture:SetVertexColor(state.color[1] * state.brightness, state.color[2] * state.brightness,
        state.color[3] * state.brightness, state.color[4])
    -- Store the engine's rounded color, not the requested floating-point value.
    state.lastColor = Color(texture)
    writing[texture] = nil
end

local function Restore(texture, state)
    if not Safe(texture) then return end
    writing[texture] = true
    if state.lastColor and Equal(Color(texture), state.lastColor) then
        texture:SetVertexColor(unpack(state.color))
    end
    if state.desaturated ~= nil and Read(texture, "IsDesaturated") == true then
        texture:SetDesaturated(state.desaturated)
    end
    writing[texture] = nil
end

local function Tint(texture, brightness, touched)
    if not Safe(texture) or not texture.SetVertexColor then return end
    local current = Color(texture)
    if not current then return end
    touched[texture] = true
    local state = states[texture]
    if not state then state = { color = current }; states[texture] = state end
    if not Equal(current, state.lastColor) then state.color = current end
    state.brightness = brightness
    local desaturated = Read(texture, "IsDesaturated")
    if type(desaturated) == "boolean" then
        if state.desaturated == nil or desaturated ~= true then state.desaturated = desaturated end
        texture:SetDesaturated(true)
    end
    if not hooked[texture] then
        hooked[texture] = true
        hooksecurefunc(texture, "SetVertexColor", function(self)
            if writing[self] then return end
            local active = states[self]
            if not active or not Safe(self) then return end
            local color = Color(self)
            if not color then return end
            active.color = color
            if InCombatLockdown() then
                if events then events:RegisterEvent("PLAYER_REGEN_ENABLED") end
                return
            end
            Paint(self, active)
        end)
    end
    Paint(texture, state)
end
local function Path(root, ...)
    for i = 1, select("#", ...) do
        if not Safe(root) then return end
        root = root[select(i, ...)]
    end
    return root
end

local prefixes = { "ActionButton", "MultiBarBottomLeftButton", "MultiBarBottomRightButton",
    "MultiBarLeftButton", "MultiBarRightButton", "MultiBar5Button", "MultiBar6Button",
    "MultiBar7Button", "PetActionButton", "StanceButton" }

local function Loaded(name)
    return C_AddOns and C_AddOns.IsAddOnLoaded(name)
end

local function BBFOwns(key)
    return Loaded("BetterBlizzFrames") and BetterBlizzFramesDB
        and BetterBlizzFramesDB.darkModeUi and BetterBlizzFramesDB[key]
end

-- The Borders module hides Blizzard's button border: hand it back untinted first.
function module:Release(texture)
    local state = texture and states[texture]
    if state then Restore(texture, state); states[texture] = nil end
end

function module:Apply()
    if InCombatLockdown() then
        if events then events:RegisterEvent("PLAYER_REGEN_ENABLED") end
        return
    end
    if events then events:UnregisterEvent("PLAYER_REGEN_ENABLED") end
    local db = RaimkUIDB.appearance
    local enabled = db.enabled
    if events and registeredEnabled ~= enabled then
        registeredEnabled = enabled
        if enabled then events:RegisterEvent(REFRESH) else events:UnregisterEvent(REFRESH) end
    end
    local borders = RUI.modules.borders
    local touched = {}
    local intensity = math.max(0, math.min(1, tonumber(db.intensity) or 0.65))
    local function tint(texture, brightness)
        return Tint(texture, brightness or (1 - intensity * 0.78), touched)
    end
    if enabled and db.units and not BBFOwns("darkModeUnitFrames") then
        for _, key in ipairs({ "FrameTexture", "AlternatePowerFrameTexture", "VehicleFrameTexture" }) do
            tint(Path(PlayerFrame, "PlayerFrameContainer", key))
        end
        tint(Path(PlayerFrame, "PlayerFrameContent", "PlayerFrameContentContextual", "PlayerPortraitCornerIcon"))
        for _, name in ipairs({ "TargetFrame", "FocusFrame", "Boss1TargetFrame", "Boss2TargetFrame",
            "Boss3TargetFrame", "Boss4TargetFrame", "Boss5TargetFrame" }) do
            tint(Path(_G[name], "TargetFrameContainer", "FrameTexture"))
        end
        tint(Path(TargetFrameToT, "FrameTexture"))
        tint(Path(FocusFrameToT, "FrameTexture"))
        tint(PetFrameTexture)
        for i = 1, 4 do
            local member = Path(PartyFrame, "MemberFrame" .. i)
            tint(Path(member, "Texture"))
            tint(Path(member, "VehicleTexture"))
            tint(Path(member, "PetFrame", "Texture"))
        end
    end
    if enabled and db.minimap and not BBFOwns("darkModeMinimap") then
        tint(MinimapCompassTexture, 1 - intensity * 0.55)
        local top = Path(MinimapCluster, "ZoneTextButton", "BorderTop")
        for _, key in ipairs({ "TopLeftCorner", "TopRightCorner", "BottomLeftCorner", "BottomRightCorner",
            "TopEdge", "BottomEdge", "LeftEdge", "RightEdge", "Center" }) do tint(Path(top, key)) end
        tint(Path(MinimapCluster, "Tracking", "Background"))
        tint(Path(AddonCompartmentFrame, "StateTexture"))
    end
    if enabled and db.castbars and not BBFOwns("darkModeCastbars") then
        for _, name in ipairs({ "PlayerCastingBarFrame", "PetCastingBarFrame", "TargetFrameSpellBar",
            "FocusFrameSpellBar", "Boss1TargetFrameSpellBar", "Boss2TargetFrameSpellBar",
            "Boss3TargetFrameSpellBar", "Boss4TargetFrameSpellBar", "Boss5TargetFrameSpellBar" }) do
            local bar = _G[name]
            tint(Path(bar, "Border"), 1 - intensity * 0.65)
            tint(Path(bar, "TextBorder"))
            tint(Path(bar, "Background"), 1 - intensity * 0.45)
        end
    end
    -- Let dedicated button skins own their buttons; never edit their saved settings.
    local buttonsBlocked = Loaded("Masque") or Loaded("ElvUI") or Loaded("Bartender4")
        or Loaded("Dominos") or BBFOwns("darkModeActionBars")
    if enabled and db.actions and not buttonsBlocked then
        for _, prefix in ipairs(prefixes) do
            for i = 1, 12 do
                local button = _G[prefix .. i]
                if Safe(button) and button.GetNormalTexture and not (borders and borders:Owns(button)) then
                    local normal = button:GetNormalTexture()
                    tint(normal)
                end
            end
        end
    end
    for texture, state in pairs(states) do
        if not touched[texture] then Restore(texture, state); states[texture] = nil end
    end
    if borders then borders:UpdateShade() end
end

function module:OnLogin()
    events = CreateFrame("Frame")
    events:SetScript("OnEvent", function()
        if queued then return end
        queued = true
        C_Timer.After(0, function() queued = false; module:Apply() end)
    end)
end

RUI.RegisterModule("appearance", module)
