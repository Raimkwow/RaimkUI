local RUI = RaimkUI
-- Cleaner action bars: the whole icon turns red while the target is out of range, and the
-- keybinds and macro names can be hidden. Checked against Retail 12.1.7 (Blizzard_ActionBar).
-- Range comes from Blizzard's own events, so nothing polls. No field is written on the secure
-- buttons and none of their methods is called: icons change colour, and hidden texts move to
-- a frame that is never shown.
local module = {}

local RED = { 1, 0.30, 0.28 }
-- Vehicle bar and the extra button of encounters: they show keys and range too.
local OTHER_BUTTONS = { "OverrideActionBarButton", "ExtraActionButton" }

local storage = CreateFrame("Frame") -- hidden parent for the hidden texts
storage:Hide()
local parents = {}                   -- text -> the parent Blizzard gave it
local states = {}                    -- button -> { out, grey, r, g, b }: Blizzard's own look
local rangeOn, rangeHooked, painting = false, false, false
local events

local Secret = RUI.IsSecret

local function ForEachButton(callback)
    RUI.ForEachButton(RUI.BAR_BUTTONS, callback)
    RUI.ForEachButton(OTHER_BUTTONS, callback)
end

------------------------------------------------------------------------------
-- Red icon out of range
------------------------------------------------------------------------------
local function Paint(icon, state)
    painting = true
    if state.out then
        -- Grey first: a blue or green icon would only turn dark, not red.
        icon:SetDesaturated(true)
        icon:SetVertexColor(RED[1], RED[2], RED[3])
    else
        icon:SetDesaturated(state.grey)
        icon:SetVertexColor(state.r, state.g, state.b)
    end
    painting = false
end

-- Pet buttons have no action slot to ask about: they keep what the last event said.
local function IsOut(button, last)
    local action = button.action
    if type(action) ~= "number" then return last end
    local ok, inRange = pcall(C_ActionBar.IsActionInRange, action)
    return ok and not Secret(inRange) and inRange == false
end

-- From here on we know which colour Blizzard wants for this icon, to hand it back later.
local function Track(button)
    local icon = button.icon
    local state = { out = false, grey = false, r = 1, g = 1, b = 1 }
    local ok, r, g, b = pcall(icon.GetVertexColor, icon)
    if ok and r and not Secret(r) then state.r, state.g, state.b = r, g, b end
    local known, grey = pcall(icon.IsDesaturated, icon)
    if known and not Secret(grey) then state.grey = grey == true end
    states[button] = state
    hooksecurefunc(icon, "SetVertexColor", function(_, red, green, blue)
        if painting then return end
        state.r, state.g, state.b = red, green, blue
        if not rangeOn then return end
        -- Blizzard also repaints when the slot gets another spell, so ask again.
        local was = state.out
        state.out = IsOut(button, was)
        if was or state.out then Paint(icon, state) end
    end)
    hooksecurefunc(icon, "SetDesaturated", function(_, desaturated)
        if painting or Secret(desaturated) then return end
        state.grey = desaturated and true or false
        if state.out then Paint(icon, state) end
    end)
    return state
end

local function SetOut(button, out)
    local state = states[button] or Track(button)
    if state.out ~= out then
        state.out = out
        Paint(button.icon, state)
    end
end

local function OnRange(button, checksRange, inRange)
    if not rangeOn or Secret(checksRange) or Secret(inRange) then return end
    if not states[button] and not (RUI.IsSafe(button) and RUI.IsSafe(button.icon)) then return end
    SetOut(button, checksRange and not inRange or false)
end

-- Addons that already colour icons by range keep doing it.
function module:GetRangeBlocker()
    if not (C_AddOns and C_AddOns.IsAddOnLoaded) then return end
    if C_AddOns.IsAddOnLoaded("tullaRange") then return "tullaRange" end
    if C_AddOns.IsAddOnLoaded("BetterBlizzFrames") and BetterBlizzFramesDB
        and BetterBlizzFramesDB.actionBarRangeColor then return "BetterBlizzFrames" end
end

local function ApplyRange(on)
    if on and not rangeHooked and type(ActionButton_UpdateRangeIndicator) == "function" then
        rangeHooked = true
        hooksecurefunc("ActionButton_UpdateRangeIndicator", OnRange)
    end
    rangeOn = on
    if on then
        ForEachButton(function(button)
            if type(button.action) == "number" then SetOut(button, IsOut(button)) end
        end)
    else
        for button in pairs(states) do SetOut(button, false) end
    end
end

------------------------------------------------------------------------------
-- Keybinds and macro names
------------------------------------------------------------------------------
local function SetHidden(text, hide)
    if not RUI.IsSafe(text) then return end
    local parent = text:GetParent()
    if hide and parent ~= storage then
        if pcall(text.SetParent, text, storage) then parents[text] = parent end
    elseif not hide and parent == storage then
        pcall(text.SetParent, text, parents[text])
    end
end

function module:Apply()
    local db = RaimkUIDB.actionBars
    ApplyRange(db.rangeColor and not self:GetRangeBlocker() or false)
    -- Texts belong to secure buttons: they move once combat ends.
    if InCombatLockdown() then
        if events then events:RegisterEvent("PLAYER_REGEN_ENABLED") end
        return
    end
    if events then events:UnregisterEvent("PLAYER_REGEN_ENABLED") end
    ForEachButton(function(button)
        SetHidden(button.HotKey, db.hideHotkeys)
        SetHidden(button.Name, db.hideMacroNames)
    end)
end

function module:OnLogin()
    events = CreateFrame("Frame")
    events:SetScript("OnEvent", function() module:Apply() end)
end

RUI.RegisterModule("actionBars", module)
