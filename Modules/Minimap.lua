local RUI = RaimkUI
local module = {}

local originalScale
local originalAlpha
local visualStates = {}
local deferredApply
local editModeWatcher
local lastAppliedScale
local lastAppliedAlpha

local function DB()
    return RaimkUIDB.minimap
end

local function IsForbiddenObject(object)
    return object ~= nil and not RUI.IsSafe(object)
end

local function SaveVisualState(frame, mouseTarget)
    mouseTarget = mouseTarget or frame
    if not frame or visualStates[frame] or IsForbiddenObject(frame)
        or IsForbiddenObject(mouseTarget) then
        return
    end
    local alphaOK, alpha = pcall(frame.GetAlpha, frame)
    local mouseOK, mouseEnabled = pcall(mouseTarget.IsMouseEnabled, mouseTarget)
    if not alphaOK or type(alpha) ~= "number"
        or RUI.IsSecret(alpha) then
        alpha = 1
    end
    local mouseKnown = mouseOK and not RUI.IsSecret(mouseEnabled)
    visualStates[frame] = {
        alpha = alpha,
        mouseTarget = mouseTarget,
        mouseEnabled = mouseKnown and mouseEnabled == true,
        mouseKnown = mouseKnown,
    }
end

local function SetVisuallyHidden(frame, hidden, mouseTarget)
    if not frame then
        return
    end

    if hidden then SaveVisualState(frame, mouseTarget) end
    local state = visualStates[frame]
    if not state or IsForbiddenObject(frame) or IsForbiddenObject(state.mouseTarget) then
        return
    end
    pcall(frame.SetAlpha, frame, hidden and 0 or state.alpha)
    if state.mouseKnown and state.mouseTarget and state.mouseTarget.EnableMouse
        and (not InCombatLockdown or not InCombatLockdown()) then
        pcall(state.mouseTarget.EnableMouse, state.mouseTarget,
            not hidden and state.mouseEnabled)
    end
    if not hidden then visualStates[frame] = nil end
end

local function ApplyButtons(enabled)
    local db = DB()
    SetVisuallyHidden(GameTimeFrame, enabled and db.hideCalendar)
    SetVisuallyHidden(AddonCompartmentFrame, enabled and db.hideAddonCompartment)
    SetVisuallyHidden(ExpansionLandingPageMinimapButton, enabled and db.hideExpansionButton)

    local tracking = MinimapCluster and MinimapCluster.Tracking
    SetVisuallyHidden(tracking, enabled and db.hideTracking, tracking and tracking.Button)
end

-- Blizzard replaces SetScale and SetPoint on this frame with versions that also write
-- Edit Mode's notes, which it later uses to arrange the action bars. The original ones,
-- kept by Blizzard as "Base", only change the minimap.
local function SetClusterScale(scale)
    local cluster = MinimapCluster
    local old = cluster:GetScale()
    if math.abs(old - scale) < 0.0001 then return end
    local setScale, setPoint = cluster.SetScaleBase or cluster.SetScale, cluster.SetPointBase or cluster.SetPoint
    setScale(cluster, scale)
    -- Offsets are measured in the frame's own scale: convert them so it stays in place.
    for i = 1, cluster:GetNumPoints() do
        local point, relativeTo, relativePoint, x, y = cluster:GetPoint(i)
        setPoint(cluster, point, relativeTo, relativePoint, x * old / scale, y * old / scale)
    end
end

function module:Reset()
    local defaults = RUI.defaults.minimap
    local db = DB()
    for key, value in pairs(defaults) do
        db[key] = value
    end
    self:Apply()
end

function module:Apply()
    if InCombatLockdown and InCombatLockdown() then
        if not deferredApply then
            deferredApply = CreateFrame("Frame")
            deferredApply:SetScript("OnEvent", function(self)
                self:UnregisterEvent("PLAYER_REGEN_ENABLED")
                module:Apply()
            end)
        end
        deferredApply:RegisterEvent("PLAYER_REGEN_ENABLED")
        return
    end
    if not MinimapCluster or IsForbiddenObject(MinimapCluster) then
        return
    end

    local db = DB()

    -- Edit Mode owns the minimap size. RaimkUI's scale is a multiplier on
    -- top of it and is only applied when the player chose a non-default
    -- value. When Edit Mode re-applies its layout the new base is detected.
    if not editModeWatcher then
        editModeWatcher = CreateFrame("Frame")
        editModeWatcher:RegisterEvent("EDIT_MODE_LAYOUTS_UPDATED")
        editModeWatcher:SetScript("OnEvent", function()
            C_Timer.After(0, function() module:Apply() end)
        end)
    end
    local customized = db.enabled and ((db.scale or 1) ~= 1 or (db.alpha or 1) ~= 1)

    local scaleOK, currentScale = pcall(MinimapCluster.GetScale, MinimapCluster)
    if not scaleOK or type(currentScale) ~= "number"
        or RUI.IsSecret(currentScale) then
        currentScale = nil
    end
    local alphaOK, currentAlpha = pcall(MinimapCluster.GetAlpha, MinimapCluster)
    if not alphaOK or type(currentAlpha) ~= "number"
        or RUI.IsSecret(currentAlpha) then
        currentAlpha = nil
    end

    if customized then
        -- Re-capture the base if nothing was captured yet, or if something
        -- else (Edit Mode) changed the scale since our last write.
        if originalScale == nil or (currentScale and lastAppliedScale
            and math.abs(currentScale - lastAppliedScale) > 0.001) then
            originalScale = currentScale or 1
        end
        if originalAlpha == nil or (currentAlpha and lastAppliedAlpha
            and math.abs(currentAlpha - lastAppliedAlpha) > 0.001) then
            originalAlpha = currentAlpha or 1
        end
        lastAppliedScale = originalScale * (db.scale or 1)
        lastAppliedAlpha = db.alpha or 1
        pcall(SetClusterScale, lastAppliedScale)
        pcall(MinimapCluster.SetAlpha, MinimapCluster, lastAppliedAlpha)
    elseif originalScale ~= nil then
        pcall(SetClusterScale, originalScale)
        pcall(MinimapCluster.SetAlpha, MinimapCluster, originalAlpha or 1)
        originalScale, originalAlpha = nil, nil
        lastAppliedScale, lastAppliedAlpha = nil, nil
    end

    if MinimapCluster.ZoneTextButton then
        SetVisuallyHidden(MinimapCluster.ZoneTextButton, db.enabled and db.hideZoneText)
    end
    ApplyButtons(db.enabled)
end

RUI.RegisterModule("minimap", module)
