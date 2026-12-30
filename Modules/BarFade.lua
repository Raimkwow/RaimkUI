local RUI = RaimkUI
-- Bars that fade away while you do not need them. They come back under the mouse, in
-- combat, with a target, and while you drag a spell or edit the interface.
-- Checked against Retail 12.1.7 (Blizzard_ActionBar, Blizzard_EditMode, Blizzard_QuickKeybind).
-- Only the opacity of the bars changes. It is not protected, so it works in combat too.
-- Nothing runs while the bars rest: the timer lives only while one is fading or the mouse
-- is over it.
local module = {}

local FADE_IN, FADE_OUT = 0.15, 0.35 -- seconds
local LINGER = 0.35                  -- seconds a bar stays after the mouse leaves it
local MOUSE_CHECK = 0.1              -- seconds, while the mouse is over a bar
local SKYRIDING_OFFSET = 5           -- the bonus bar Blizzard uses for skyriding

-- Named as in Edit Mode: Action Bar 1 to 8. "special" bars change when you ride or drive.
local BARS = {
    { key = "bar1", frame = "MainActionBar", buttons = "ActionButton", special = true, main = true },
    { key = "bar2", frame = "MultiBarBottomLeft", buttons = "MultiBarBottomLeftButton" },
    { key = "bar3", frame = "MultiBarBottomRight", buttons = "MultiBarBottomRightButton" },
    { key = "bar4", frame = "MultiBarRight", buttons = "MultiBarRightButton" },
    { key = "bar5", frame = "MultiBarLeft", buttons = "MultiBarLeftButton" },
    { key = "bar6", frame = "MultiBar5", buttons = "MultiBar5Button" },
    { key = "bar7", frame = "MultiBar6", buttons = "MultiBar6Button" },
    { key = "bar8", frame = "MultiBar7", buttons = "MultiBar7Button" },
    { key = "pet", frame = "PetActionBar", buttons = "PetActionButton" },
    { key = "stance", frame = "StanceBar", buttons = "StanceButton" },
    { key = "bags", frame = "BagsBar", hiddenBy = "hideBags" },
    { key = "menu", frame = "MicroMenu", hiddenBy = "hideMicroMenu", special = true },
}

local active = {} -- the bars that fade right now
local holds = {}  -- reasons to keep every bar visible: dragging, Edit Mode, spellbook...
local holding, inCombat = false, false
local driver, events
local applied = false
local sinceCheck = 0

local function DB()
    return RaimkUIDB.barFade
end

local Secret = RUI.IsSecret

-- Bar addons replace Blizzard's bars and bring their own fading.
function module:GetBlocker()
    if not (C_AddOns and C_AddOns.IsAddOnLoaded) then return end
    for _, name in ipairs({ "ElvUI", "Bartender4", "Dominos" }) do
        if C_AddOns.IsAddOnLoaded(name) then return name end
    end
end

local function SetOpacity(bar, alpha)
    bar.alpha = alpha
    bar.region:SetAlpha(alpha)
    -- The placed gryphons belong to the main bar.
    if bar.main then RUI.modules.gryphons:SetFade(alpha) end
    local hidden = alpha == 0
    if bar.hidden ~= hidden then
        bar.hidden = hidden
        -- A charge that comes back flashes even on an invisible button.
        for _, cooldown in ipairs(bar.flashes) do cooldown:SetDrawBling(not hidden) end
    end
end

local function HasTarget()
    local exists = UnitExists("target")
    return Secret(exists) or exists
end

-- The main bar shows abilities that are not yours: skyriding, vehicles, possession.
local function ShowsOtherAbilities()
    return C_ActionBar.HasVehicleActionBar() or C_ActionBar.HasOverrideActionBar()
        or C_ActionBar.HasTempShapeshiftActionBar() or C_ActionBar.IsPossessBarVisible()
        or C_ActionBar.GetBonusBarOffset() == SKYRIDING_OFFSET
        or (C_PetBattles and C_PetBattles.IsInBattle())
end

-- An open flyout hangs from its button, so it would fade together with the bar.
local function HasFlyout(bar)
    if not (SpellFlyout and SpellFlyout:IsShown()) then return false end
    local parent = SpellFlyout:GetParent()
    while parent do
        if parent == bar.region then return true end
        parent = parent:GetParent()
    end
    return false
end

local function IsOver(region)
    if not region or not region:IsVisible() then return false end
    local over = region:IsMouseOver()
    return not Secret(over) and over
end

local function IsMouseOver(bar)
    return IsOver(bar.region) or IsOver(bar.pageNumber)
end

local function Refresh(instant)
    if #active == 0 then return end
    local db = DB()
    holding = next(holds) ~= nil or (db.combat and inCombat) or (db.target and HasTarget()) or false
    local special = db.vehicle and ShowsOtherAbilities()
    local hovered = false
    for _, bar in ipairs(active) do
        if holding then
            bar.hover = nil
        elseif not bar.hover and IsMouseOver(bar) then
            bar.hover = LINGER
        end
        hovered = hovered or bar.hover ~= nil
    end
    local rest = math.max(0, math.min(1, tonumber(db.alpha) or 0))
    local moving = false
    for _, bar in ipairs(active) do
        local visible = holding or bar.hover or (hovered and db.reveal == "all")
            or (special and bar.special) or HasFlyout(bar)
        bar.goal = visible and 1 or rest
        if instant then SetOpacity(bar, bar.goal) end
        moving = moving or bar.alpha ~= bar.goal
    end
    driver:SetShown(moving or hovered)
end

local function CheckMouse(elapsed)
    local left, hovered = false, false
    for _, bar in ipairs(active) do
        if bar.hover then
            if IsMouseOver(bar) or HasFlyout(bar) then
                bar.hover = LINGER
            else
                bar.hover = bar.hover - elapsed
                if bar.hover <= 0 then
                    bar.hover = nil
                    left = true
                end
            end
        end
        hovered = hovered or bar.hover ~= nil
    end
    if left then Refresh() end
    return hovered
end

local function OnUpdate(self, elapsed)
    sinceCheck = sinceCheck + elapsed
    if sinceCheck >= MOUSE_CHECK then
        self.hovered = CheckMouse(sinceCheck)
        sinceCheck = 0
    end
    local moving = false
    for _, bar in ipairs(active) do
        if bar.alpha < bar.goal then
            SetOpacity(bar, math.min(bar.goal, bar.alpha + elapsed / FADE_IN))
        elseif bar.alpha > bar.goal then
            SetOpacity(bar, math.max(bar.goal, bar.alpha - elapsed / FADE_OUT))
        end
        moving = moving or bar.alpha ~= bar.goal
    end
    if not moving and not self.hovered then self:Hide() end
end

local function OnEnter(bar)
    if not bar.active or holding then return end
    local hovered = bar.hover
    bar.hover = LINGER
    driver.hovered = true
    if not hovered then Refresh() end
end

-- Looks for the bar and listens to its buttons, once.
local function Prepare(bar)
    if bar.region ~= nil then return bar.region end
    local region = _G[bar.frame]
    bar.region = RUI.IsSafe(region) and region or false
    if not bar.region then return false end
    bar.alpha, bar.flashes = 1, {}
    local buttons = {}
    if bar.buttons then
        for i = 1, 12 do buttons[#buttons + 1] = _G[bar.buttons .. i] end
    else
        buttons = { region:GetChildren() }
    end
    local pages = bar.main and region.ActionBarPageNumber
    if RUI.IsSafe(pages) then
        bar.pageNumber = pages
        buttons[#buttons + 1] = pages.UpButton
        buttons[#buttons + 1] = pages.DownButton
    end
    for _, button in ipairs(buttons) do
        if RUI.IsSafe(button) then
            button:HookScript("OnEnter", function() OnEnter(bar) end)
            local charges = button.chargeCooldown
            if RUI.IsSafe(charges) and charges:GetDrawBling() then
                bar.flashes[#bar.flashes + 1] = charges
            end
        end
    end
    return region
end

local function Hold(reason, on)
    holds[reason] = on or nil
    Refresh()
end

local HOLD_EVENTS = {
    ACTIONBAR_SHOWGRID = true, PET_BAR_SHOWGRID = true,
    ACTIONBAR_HIDEGRID = false, PET_BAR_HIDEGRID = false,
}
local STATE_EVENTS = { "PLAYER_ENTERING_WORLD", "UPDATE_BONUS_ACTIONBAR", "UPDATE_VEHICLE_ACTIONBAR",
    "UPDATE_OVERRIDE_ACTIONBAR", "UPDATE_POSSESS_BAR", "PET_BATTLE_OPENING_START", "PET_BATTLE_CLOSE" }

local function OnEvent(_, event)
    if event == "PLAYER_REGEN_DISABLED" then
        inCombat = true
    elseif event == "PLAYER_REGEN_ENABLED" then
        inCombat = false
    elseif event == "PLAYER_ENTERING_WORLD" then
        holds.drag = nil
    elseif HOLD_EVENTS[event] ~= nil then
        holds.drag = HOLD_EVENTS[event] or nil
    end
    Refresh()
end

-- Everything below is set up the first time the option is turned on.
local function Start()
    driver = CreateFrame("Frame")
    driver:Hide()
    driver:SetScript("OnUpdate", OnUpdate)
    events = CreateFrame("Frame")
    events:SetScript("OnEvent", OnEvent)
    local function Listen(event, reason, on)
        EventRegistry:RegisterCallback(event, function() Hold(reason, on) end, module)
    end
    Listen("EditMode.Enter", "edit", true)
    Listen("EditMode.Exit", "edit", false)
    Listen("QuickKeybindFrame.QuickKeybindModeEnabled", "keybind", true)
    Listen("QuickKeybindFrame.QuickKeybindModeDisabled", "keybind", false)
    -- The spellbook shows the empty slots of every bar.
    hooksecurefunc("MultiActionBar_ShowAllGrids", function() Hold("grid", true) end)
    hooksecurefunc("MultiActionBar_HideAllGrids", function() Hold("grid", false) end)
    if SpellFlyout then
        SpellFlyout:HookScript("OnShow", function() Refresh() end)
        SpellFlyout:HookScript("OnHide", function() Refresh() end)
    end
end

function module:Apply()
    local db = DB()
    local on = db.enabled and not self:GetBlocker()
    local login = not applied -- the bars start hidden, without a fade
    applied = true
    if not on and not driver then return end
    if not driver then Start() end

    wipe(active)
    for _, bar in ipairs(BARS) do
        -- Bags and menu that are always hidden stay with that option.
        local hidden = bar.hiddenBy and RaimkUIDB.hud[bar.hiddenBy]
        bar.active = on and db.bars[bar.key] and not hidden and Prepare(bar) and true or false
        if bar.active then
            active[#active + 1] = bar
            bar.changed = true
            SetOpacity(bar, bar.alpha)
        elseif bar.changed and not hidden then
            bar.changed, bar.hover = nil, nil
            SetOpacity(bar, 1)
        end
    end

    events:UnregisterAllEvents()
    if #active == 0 then
        driver:Hide()
        return
    end
    for _, event in ipairs(STATE_EVENTS) do events:RegisterEvent(event) end
    for event in pairs(HOLD_EVENTS) do events:RegisterEvent(event) end
    if db.combat then
        events:RegisterEvent("PLAYER_REGEN_DISABLED")
        events:RegisterEvent("PLAYER_REGEN_ENABLED")
    end
    if db.target then events:RegisterEvent("PLAYER_TARGET_CHANGED") end
    inCombat = InCombatLockdown()
    holds.edit = EditModeManagerFrame and EditModeManagerFrame:IsShown() or nil
    Refresh(login)
end

RUI.RegisterModule("barFade", module)
