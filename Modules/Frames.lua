local RUI = RaimkUI
local module = {}

local function GetUnitFrameHealthBar(frame)
    if not frame then
        return nil
    end

    return (frame.TargetFrameContent and frame.TargetFrameContent.TargetFrameContentMain
            and frame.TargetFrameContent.TargetFrameContentMain.HealthBarsContainer
            and frame.TargetFrameContent.TargetFrameContentMain.HealthBarsContainer.HealthBar)
        or (frame.PlayerFrameContent and frame.PlayerFrameContent.PlayerFrameContentMain
            and frame.PlayerFrameContent.PlayerFrameContentMain.HealthBarsContainer
            and frame.PlayerFrameContent.PlayerFrameContentMain.HealthBarsContainer.HealthBar)
        or frame.healthbar
        or frame.HealthBar
end

local function GetTargetHealthContainer(frame)
    return frame and frame.TargetFrameContent and frame.TargetFrameContent.TargetFrameContentMain
        and frame.TargetFrameContent.TargetFrameContentMain.HealthBarsContainer
end

local function GetUnitFramePowerBar(frame)
    if not frame then
        return nil
    end

    return (frame.TargetFrameContent and frame.TargetFrameContent.TargetFrameContentMain
            and frame.TargetFrameContent.TargetFrameContentMain.ManaBar)
        or (frame.PlayerFrameContent and frame.PlayerFrameContent.PlayerFrameContentMain
            and frame.PlayerFrameContent.PlayerFrameContentMain.ManaBarArea
            and frame.PlayerFrameContent.PlayerFrameContentMain.ManaBarArea.ManaBar)
        or frame.manabar
        or frame.ManaBar
end

local classColorTargets = {
    player = function()
        return GetUnitFrameHealthBar(PlayerFrame)
    end,
    target = function()
        return GetUnitFrameHealthBar(TargetFrame)
    end,
    focus = function()
        return GetUnitFrameHealthBar(FocusFrame)
    end,
    targettarget = function()
        return TargetFrameToT and TargetFrameToT.HealthBar
    end,
    focustarget = function()
        return FocusFrameToT and FocusFrameToT.HealthBar
    end,
}

local resourceFrames = {
    "RogueComboPointBarFrame",
    "DruidComboPointBarFrame",
    "RuneFrame",
    "PaladinPowerBarFrame",
    "WarlockPowerFrame",
    "MonkHarmonyBarFrame",
    "MageArcaneChargesFrame",
    "EssencePlayerFrame",
}

local watcher
local hiddenNameTexts = {}
local hiddenFrameRegions = {}
local hiddenFrameParents = {}
local classResourceStates = {}
local forcedHiddenRegions = {}
local hookedNameTexts = {}
local healthBars = {} -- bar -> the color Blizzard last asked for, and whether we painted over it
local forcingHealthColor = false
local hiddenFrame
local fittedTargetFrames = {}
local encounterMouseOff = false
local eventRegistrationState
local SetRegionHidden
local ScheduleFullApply
local ScheduleHealthColors
local ScheduleHealthColorBurst

-- Blizzard's art for the unit frames, and our masks for it: they follow the edge of the frame and
-- leave out all the shadow around it, the dark band behind the names included.
local PLAYER_ART = "UI-HUD-UnitFrame-Player-PortraitOn"
local THIRD_BAR_ART = "UI-HUD-UnitFrame-Player-PortraitOn-ClassResource"
local VEHICLE_ART = "UI-HUD-UnitFrame-Player-PortraitOn-Vehicle"
local TARGET_ART = "UI-HUD-UnitFrame-Target-PortraitOn"
local RARE_ART = "UI-HUD-UnitFrame-Target-Rare-PortraitOn"
local MINUS_ART = "UI-HUD-UnitFrame-Target-MinusMob-PortraitOn"
local SMALL_ART = "UI-HUD-UnitFrame-TargetofTarget-PortraitOn"
local MEDIA = "Interface\\AddOns\\RaimkUI\\media\\"
local SHADOW_MASKS = {
    [PLAYER_ART] = "shadow-player",
    [THIRD_BAR_ART] = "shadow-player-tall",
    [TARGET_ART] = "shadow-target",
    [MINUS_ART] = "shadow-minus",
    [RARE_ART] = "shadow-target",
    [SMALL_ART] = "shadow-small",
}

local IsSecretValue = RUI.IsSecret

local function IsForbiddenObject(object)
    return object ~= nil and not RUI.IsSafe(object)
end

local function IsSafeNumber(value)
    return not IsSecretValue(value) and type(value) == "number"
end

local function GetSafeAlpha(region, fallback)
    if not region or not region.GetAlpha then
        return fallback
    end
    local ok, alpha = pcall(region.GetAlpha, region)
    if ok and IsSafeNumber(alpha) then
        return alpha
    end
    return fallback
end

local function IsLockedDown()
    if InCombatLockdown and InCombatLockdown() then
        return true
    end

    -- WoW 12.1 exposes an Activating state immediately before combat
    -- lockdown. Treat it as locked as well so a timer completing on that
    -- boundary cannot attempt to move a protected unit frame.
    local restrictionType = Enum and Enum.AddOnRestrictionType
        and Enum.AddOnRestrictionType.Combat
    local inactiveState = Enum and Enum.AddOnRestrictionState
        and Enum.AddOnRestrictionState.Inactive
    if restrictionType ~= nil and inactiveState ~= nil
        and C_RestrictedActions and C_RestrictedActions.GetAddOnRestrictionState then
        local ok, state = pcall(C_RestrictedActions.GetAddOnRestrictionState, restrictionType)
        if ok and not IsSecretValue(state) and state ~= inactiveState then
            return true
        end
    end
    return false
end

local function IsPlayerVehicleFrameActive()
    -- Blizzard swaps the protected PlayerFrame itself to the vehicle unit and
    -- marks that transition with this ordinary (non-secret) state value.
    -- Reading the frame state avoids querying protected unit data and lets us
    -- keep RaimkUI's normal mirrored geometry away from the vehicle artwork.
    return PlayerFrame and PlayerFrame.state == "vehicle"
end

local function DB()
    return RaimkUIDB.frames
end

-- In combat the game lets addons move textures, masks and texts, but not protected frames,
-- such as the bars of the player and the target.
local function IsFree(region)
    if not IsLockedDown() then
        return true
    end
    local ok, protected = pcall(region.IsProtected, region)
    return ok and not IsSecretValue(protected) and not protected
end

local function Place(region, point, relativeTo, relativePoint, x, y, width, height)
    if not region or not IsFree(region) then
        return
    end
    if width then region:SetWidth(width) end
    if height then region:SetHeight(height) end
    region:ClearAllPoints()
    region:SetPoint(point, relativeTo, relativePoint, x, y)
end

-- What falls outside of a mask stays hidden, as with Blizzard's own.
local function SetMaskFile(mask, name)
    mask:SetTexture(MEDIA .. name .. ".tga", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
end

-- In some fights the game hides the class of other players. A hidden class cannot be read,
-- but the game itself can turn it into a color, which can be painted and not looked at.
local function GetClassColor(classFilename)
    if IsSecretValue(classFilename) then
        local ok, color = pcall(C_ClassColor.GetClassColor, classFilename)
        if ok and not IsSecretValue(color) and type(color) == "table" then
            return color
        end
        return nil
    end
    if type(classFilename) ~= "string" then
        return nil
    end

    return CUSTOM_CLASS_COLORS and CUSTOM_CLASS_COLORS[classFilename]
        or RAID_CLASS_COLORS and RAID_CLASS_COLORS[classFilename]
        or C_ClassColor.GetClassColor(classFilename)
end

local function GetClassFromUnitGUID(unit)
    return UnitClassFromGUID(UnitGUID(unit))
end

local function GetGUIDPlayerState(unit)
    if not C_PlayerInfo or not C_PlayerInfo.GUIDIsPlayer then
        return nil
    end

    local guidOK, guid = pcall(UnitGUID, unit)
    if not guidOK or IsSecretValue(guid) or guid == nil then
        return nil
    end

    local playerOK, isPlayer = pcall(C_PlayerInfo.GUIDIsPlayer, guid)
    if not playerOK or IsSecretValue(isPlayer) or type(isPlayer) ~= "boolean" then
        return nil
    end
    return isPlayer
end

local function GetPlayerClassColor(unit)
    local isPlayer = UnitIsPlayer(unit)
    local treatAsPlayer = false
    if UnitTreatAsPlayerForDisplay then
        treatAsPlayer = UnitTreatAsPlayerForDisplay(unit)
    end
    local identityRestricted = IsSecretValue(isPlayer) or IsSecretValue(treatAsPlayer)
    local playerForDisplay = (not IsSecretValue(isPlayer) and isPlayer)
        or (not IsSecretValue(treatAsPlayer) and treatAsPlayer)

    -- Some NPC GUIDs expose a creature class. Never ask for a class until the
    -- unit has been confirmed as a player, otherwise those NPCs can inherit a
    -- class color (commonly paladin pink) instead of their reaction color.
    if not playerForDisplay and identityRestricted then
        local guidPlayerState = GetGUIDPlayerState(unit)
        if guidPlayerState ~= nil then
            playerForDisplay = guidPlayerState
            identityRestricted = false
        end
    end

    if playerForDisplay then
        local ok, classFilename
        if UnitClassBase then
            ok, classFilename = pcall(UnitClassBase, unit)
        else
            local localizedClass
            ok, localizedClass, classFilename = pcall(UnitClass, unit)
        end
        local color = ok and GetClassColor(classFilename)
        if not color then
            -- UnitClass can lag briefly when target-of-target changes. The
            -- GUID path is safe here because player identity is already known.
            local guidOK, _, guidClassFilename = pcall(GetClassFromUnitGUID, unit)
            color = guidOK and GetClassColor(guidClassFilename)
        end
        return color, true
    end

    -- nil means that WoW has not exposed enough identity information yet.
    -- It must not be treated as a confirmed NPC/friendly reaction.
    if identityRestricted then
        return nil, nil
    end
    return nil, false
end

-- Whether the color is known, and the color. Its numbers may be hidden: never test them.
local function GetReactionHealthColor(unit)
    local exists = UnitExists(unit)
    if IsSecretValue(exists) or not exists then
        return false
    end

    local classColor, playerState = GetPlayerClassColor(unit)
    if classColor then
        return true, classColor.r, classColor.g, classColor.b
    end
    if playerState ~= false then
        return false
    end

    -- Match Blizzard TargetFrame: unavailable non-player targets are grey;
    -- every other NPC uses the game's authoritative selection/reaction color.
    local controlled = UnitPlayerControlled(unit)
    local tapDenied = UnitIsTapDenied(unit)
    if not IsSecretValue(controlled) and controlled == false
        and not IsSecretValue(tapDenied) and tapDenied then
        return true, 0.5, 0.5, 0.5
    end

    if UnitSelectionColor then
        local ok, r, g, b = pcall(UnitSelectionColor, unit)
        if ok and IsSafeNumber(r) and IsSafeNumber(g) and IsSafeNumber(b) then
            return true, r, g, b
        end
    end

    -- Conservative fallback for clients where UnitSelectionColor is
    -- temporarily unavailable. This branch is not used on the current API.
    local isFriend = UnitIsFriend(unit, "player")
    if not IsSecretValue(isFriend) and isFriend then return true, 0, 1, 0 end
    local isEnemy = UnitIsEnemy(unit, "player")
    if not IsSecretValue(isEnemy) and isEnemy then return true, 1, 0, 0 end
    return true, 1, 1, 0
end

-- Grey first, so the color is not mixed with Blizzard's green art.
local function PaintHealthBar(bar, r, g, b)
    forcingHealthColor = true
    if bar.SetStatusBarDesaturated then
        bar:SetStatusBarDesaturated(true)
    end
    bar:SetStatusBarColor(r, g, b, 1)
    forcingHealthColor = false
    if healthBars[bar] then healthBars[bar].painted = true end
end

local function ReleaseHealthBar(bar)
    local native = bar and healthBars[bar]
    if not native or not native.painted then
        return
    end
    native.painted = false
    forcingHealthColor = true
    if bar.SetStatusBarDesaturated then
        bar:SetStatusBarDesaturated(false)
    end
    bar:SetStatusBarColor(native.r, native.g, native.b)
    forcingHealthColor = false
end

-- Keeps the color that Blizzard or another addon wants for the bar, to be able to hand it
-- back, and lets the caller put ours on top.
local function WatchHealthBar(bar, onBlizzardColor)
    if healthBars[bar] then
        return
    end
    local native = { r = 1, g = 1, b = 1, painted = false }
    local ok, red, green, blue = pcall(bar.GetStatusBarColor, bar)
    if ok and IsSafeNumber(red) and IsSafeNumber(green) and IsSafeNumber(blue) then
        native.r, native.g, native.b = red, green, blue
    end
    healthBars[bar] = native
    hooksecurefunc(bar, "SetStatusBarColor", function(self, r, g, b)
        if forcingHealthColor then
            return
        end
        if IsSafeNumber(r) and IsSafeNumber(g) and IsSafeNumber(b) then
            native.r, native.g, native.b = r, g, b
        end
        onBlizzardColor(self)
    end)
end

local function ApplyPlayerClassColor(bar)
    if not DB().classColorHealth or not UnitExists("player") then
        return
    end

    local color = GetPlayerClassColor("player")
    if color then
        PaintHealthBar(bar, color.r, color.g, color.b)
    end
end

local function NormalizeStatusBarDirection(bar, reverse)
    if not bar or IsForbiddenObject(bar) then
        return
    end

    if bar.SetOrientation then
        local orientationOK, orientation = false, nil
        if bar.GetOrientation then
            orientationOK, orientation = pcall(bar.GetOrientation, bar)
        end
        if not orientationOK or IsSecretValue(orientation) or orientation ~= "HORIZONTAL" then
            pcall(bar.SetOrientation, bar, "HORIZONTAL")
        end
    end

    -- FillStyle controls the geometry of the filled area. Set it explicitly
    -- so a centered style cannot shrink the bar from both ends.
    if bar.SetFillStyle and Enum and Enum.StatusBarFillStyle then
        local fillStyles = Enum.StatusBarFillStyle
        local desiredStyle = reverse and fillStyles.Reverse or fillStyles.Standard
        if desiredStyle ~= nil then
            local styleOK, currentStyle = false, nil
            if bar.GetFillStyle then
                styleOK, currentStyle = pcall(bar.GetFillStyle, bar)
            end
            if not styleOK or IsSecretValue(currentStyle) or currentStyle ~= desiredStyle then
                pcall(bar.SetFillStyle, bar, desiredStyle)
            end
        end
    elseif bar.SetReverseFill then
        local reverseOK, currentReverse = false, nil
        if bar.GetReverseFill then
            reverseOK, currentReverse = pcall(bar.GetReverseFill, bar)
        end
        if not reverseOK or IsSecretValue(currentReverse)
            or currentReverse ~= (reverse == true) then
            pcall(bar.SetReverseFill, bar, reverse == true)
        end
    end
end

local function ApplyReactionColor(unit, bar)
    if not DB().classColorHealth then
        return
    end

    local known, r, g, b = GetReactionHealthColor(unit)
    if known then
        PaintHealthBar(bar, r, g, b)
    else
        -- Never retain the previous unit's class color while Blizzard swaps
        -- or temporarily restricts the identity behind a unit token. A later
        -- event-driven retry replaces this neutral color as soon as the class
        -- or reaction becomes available.
        PaintHealthBar(bar, 1, 1, 0)
    end
end

local function ColorHealth(unit, getter)
    if not DB().classColorHealth then
        return
    end
    local bar = getter()
    if not bar then
        return
    end

    if unit == "player" then
        ApplyPlayerClassColor(bar)
    else
        ApplyReactionColor(unit, bar)
    end
end

local function HookHealthBar(unit, getter)
    local bar = getter()
    if not bar then
        return
    end

    -- Whatever paints the bar again, ours goes on top in the same call.
    WatchHealthBar(bar, function(self)
        if not DB().classColorHealth then
            return
        end
        if unit == "player" then
            ApplyPlayerClassColor(self)
        else
            ApplyReactionColor(unit, self)
        end
    end)
end

local function ApplyClassColors()
    local enabled = DB().classColorHealth
    for unit, getter in pairs(classColorTargets) do
        if enabled then
            HookHealthBar(unit, getter)
            ColorHealth(unit, getter)
        else
            ReleaseHealthBar(getter())
        end
    end
end

local function SetTargetBarDirections(frame, reverse)
    local healthBar = GetUnitFrameHealthBar(frame)
    NormalizeStatusBarDirection(healthBar, reverse)
    -- BetterBlizzFrames can display a separate smoothed StatusBar over the
    -- native one. It follows the value but needs the same fill direction.
    if healthBar and healthBar.bbfSmoothOverlay then
        NormalizeStatusBarDirection(healthBar.bbfSmoothOverlay, reverse)
    end
    NormalizeStatusBarDirection(GetUnitFramePowerBar(frame), reverse)
end

-- Target and Focus portraits sit on the right. Reverse keeps the filled portion
-- attached to that portrait while values rise and fall.
local function ApplyTargetStatusBarDirections(frame)
    if DB().targetBarsToPortrait then
        SetTargetBarDirections(frame, true)
    end
end

-- The art Blizzard gives to that unit: minor enemies have a smaller frame, rares their own.
local function GetTargetArt(unit)
    local exists = UnitExists(unit)
    local classification = not IsSecretValue(exists) and exists and UnitClassification(unit)
    if not IsSecretValue(classification) then
        if classification == "minus" then return MINUS_ART end
        if classification == "rare" or classification == "rareelite" then return RARE_ART end
    end
    return TARGET_ART
end

-- The glows that warn of an absorb or a heal absorb bigger than the bar sit on its ends.
local function AnchorGlow(glow, bar, onLeft)
    if not glow or IsForbiddenObject(glow) then
        return
    end
    local side, barSide = onLeft and "RIGHT" or "LEFT", onLeft and "LEFT" or "RIGHT"
    glow:ClearAllPoints()
    glow:SetPoint("TOP" .. side, bar, "TOP" .. barSide, onLeft and 7 or -7, 0)
    glow:SetPoint("BOTTOM" .. side, bar, "BOTTOM" .. barSide, onLeft and 7 or -7, 0)
end

local playerMirrored = false -- the player's frame has the shape of the target's, mirrored
local playerAbsorbMirrored = false
local playerAbsorbHooked = false

local function IsOverlaySegmentShown(segment)
    if not segment or not segment.IsShown then
        return false
    end

    local ok, shown = pcall(segment.IsShown, segment)
    return ok and not IsSecretValue(shown) and shown == true
end

local function GetDamageAbsorbAnchor(bar)
    local healthTexture = bar and bar.GetStatusBarTexture and bar:GetStatusBarTexture()
    if not healthTexture then
        return nil
    end

    local healAbsorb = bar.HealAbsorbBar
    local myIncoming = bar.MyHealPredictionBar
    local otherIncoming = bar.OtherHealPredictionBar

    -- Match Blizzard's append order without reading any protected health or
    -- absorb value: a visible heal-absorb segment wins, otherwise use the last
    -- visible incoming-heal segment, then current health.
    if IsOverlaySegmentShown(healAbsorb) and healAbsorb.FillMask then
        return healAbsorb.FillMask
    end
    if IsOverlaySegmentShown(otherIncoming) and otherIncoming.FillMask then
        return otherIncoming.FillMask
    end
    if IsOverlaySegmentShown(myIncoming) and myIncoming.FillMask then
        return myIncoming.FillMask
    end
    return healthTexture
end

-- In the mirrored frame an absorb covers the current health from its tip back to the
-- portrait, instead of following it. Only the side changes: Blizzard owns the width, which
-- may be hidden.
local function ApplyPlayerAbsorb()
    -- Runs on every health update: with Blizzard's own layout there is nothing
    -- to change, apart from undoing the mirrored one the first time.
    if not playerMirrored and not playerAbsorbMirrored then
        return
    end

    local bar = GetUnitFrameHealthBar(PlayerFrame)
    local absorb = bar and bar.TotalAbsorbBar
    local mask, anchor = absorb and absorb.FillMask, GetDamageAbsorbAnchor(bar)
    if not mask or not anchor or IsForbiddenObject(absorb)
        or IsForbiddenObject(mask) or IsForbiddenObject(anchor) then
        return
    end

    mask:ClearAllPoints()
    if playerMirrored then
        mask:SetPoint("TOPRIGHT", anchor, "TOPRIGHT", 0, 0)
        mask:SetPoint("BOTTOMRIGHT", anchor, "BOTTOMRIGHT", 0, 0)
    else
        mask:SetPoint("TOPLEFT", anchor, "TOPRIGHT", 0, 0)
        mask:SetPoint("BOTTOMLEFT", anchor, "BOTTOMRIGHT", 0, 0)
    end

    if playerAbsorbMirrored ~= playerMirrored then
        playerAbsorbMirrored = playerMirrored
        AnchorGlow(bar.OverAbsorbGlow, bar, playerMirrored)
    end
    if not playerAbsorbHooked then
        playerAbsorbHooked = true
        hooksecurefunc("UnitFrameHealPredictionBars_Update", function(frame)
            if frame == PlayerFrame then
                ApplyPlayerAbsorb()
            end
        end)
    end
end

-- Blizzard draws lost maximum health on the side of the portrait, where our bar is: leave
-- its part empty instead.
local function SetHealthLossHidden(container, hidden)
    local overlay = container.TempMaxHealthLoss
    SetRegionHidden(overlay, hidden)
    SetRegionHidden(overlay and overlay.TempMaxHealthLossTexture, hidden)
end

local mirroredSegments = {}
local function HookTargetPredictionSegments(bar)
    for _, key in ipairs({ "MyHealPredictionBar", "OtherHealPredictionBar", "HealAbsorbBar", "TotalAbsorbBar" }) do
        local segment = bar[key]
        if segment and segment.UpdateFillPosition and segment.FillMask
            and not mirroredSegments[segment] and not IsForbiddenObject(segment) then
            -- Keep Blizzard's width untouched: even a texture's measured
            -- geometry can be secret and cannot be passed to SetWidth here.
            mirroredSegments[segment] = true
            hooksecurefunc(segment, "UpdateFillPosition", function(self, previousTexture)
                if not previousTexture or not DB().targetBarsToPortrait then return end
                local mask = self.FillMask
                local point, _, _, offset = mask:GetPoint(1)
                if IsSecretValue(point) or not point then return end
                -- Leave restricted offsets to the native renderer rather than
                -- doing arithmetic on them or inventing a replacement value.
                if IsSecretValue(offset) or type(offset) ~= "number" then return end
                mask:ClearAllPoints()
                mask:SetPoint("TOPRIGHT", previousTexture, "TOPLEFT", -offset, 0)
                mask:SetPoint("BOTTOMRIGHT", previousTexture, "BOTTOMLEFT", -offset, 0)
            end)
        end
    end
end

-- Our mask covers the corners next to the portrait, like the one of the mirrored player's
-- frame. Minor enemies keep Blizzard's.
local function FitTargetHealthMask(frame)
    if DB().targetBarsToPortrait and GetTargetArt(frame.unit) ~= MINUS_ART then
        local container = GetTargetHealthContainer(frame)
        SetMaskFile(container.HealthBarMask, "bar-health-portrait")
        Place(container.HealthBarMask, "TOPLEFT", container, "TOPLEFT", -2, 6, 129, 32)
    end
end

local function FitTargetHealthBar(frame)
    local container = GetTargetHealthContainer(frame)
    if not container or IsLockedDown() then
        return
    end

    SetTargetBarDirections(frame, true)
    -- When that unit loses maximum health Blizzard makes the bar shorter: keep what is left
    -- of it attached to the portrait.
    Place(container.HealthBar, "TOPRIGHT", container, "TOPRIGHT", 0, 0)
    AnchorGlow(container.HealthBar.OverAbsorbGlow, container.HealthBar, true)
    AnchorGlow(container.HealthBar.OverHealAbsorbGlow, container.HealthBar, false)
    HookTargetPredictionSegments(container.HealthBar)
    SetHealthLossHidden(container, true)
    FitTargetHealthMask(frame)

    if fittedTargetFrames[frame] == nil then
        -- Blizzard puts its own mask every time you change target, in combat too.
        hooksecurefunc(frame, "UpdateHealthBarVisuals", FitTargetHealthMask)
        -- It also moves the bars 12 points down, but only with your first target. Give them
        -- that place now: RaimkCDM lines up both frames with what it measures at login.
        if GetTargetArt(frame.unit) ~= MINUS_ART then
            Place(container, "BOTTOMRIGHT", frame.TargetFrameContainer, "LEFT", 149, -10, 126, 20)
        end
    end
    fittedTargetFrames[frame] = true
end

-- Back to Blizzard's direction and layout. The heal and absorb segments change sides by
-- themselves with Blizzard's next update.
local function ReleaseTargetHealthBar(frame)
    if not fittedTargetFrames[frame] or IsLockedDown() then return end
    fittedTargetFrames[frame] = false
    local container, art = GetTargetHealthContainer(frame), GetTargetArt(frame.unit)
    SetTargetBarDirections(frame, false)
    Place(container.HealthBar, "TOPLEFT", container, "TOPLEFT", 0, 0)
    AnchorGlow(container.HealthBar.OverAbsorbGlow, container.HealthBar, false)
    AnchorGlow(container.HealthBar.OverHealAbsorbGlow, container.HealthBar, true)
    SetHealthLossHidden(container, false)
    container.HealthBarMask:SetAtlas((art == MINUS_ART and MINUS_ART or TARGET_ART) .. "-Bar-Health-Mask", true)
    Place(container.HealthBarMask, "TOPLEFT", container, "TOPLEFT", -1, art == MINUS_ART and 2 or 6)
end

local function ApplyTargetBars()
    for _, frame in ipairs({ TargetFrame, FocusFrame }) do
        if DB().targetBarsToPortrait then
            FitTargetHealthBar(frame)
        else
            ReleaseTargetHealthBar(frame)
        end
    end
end

local function ApplyPetClassColor()
    if not PetFrameHealthBar then
        return
    end
    if not DB().petClassColor then
        ReleaseHealthBar(PetFrameHealthBar)
        return
    end

    WatchHealthBar(PetFrameHealthBar, function()
        if DB().petClassColor then
            ScheduleHealthColors("pet")
        end
    end)

    local color = GetPlayerClassColor("player")
    if color then
        PaintHealthBar(PetFrameHealthBar, color.r, color.g, color.b)
    end
end

local function SetTextHidden(text, hidden, unit)
    if not text or IsForbiddenObject(text) then
        return
    end

    if not hidden and hiddenNameTexts[text] == nil then return end
    if hidden and hiddenNameTexts[text] == nil then
        hiddenNameTexts[text] = GetSafeAlpha(text, 1)
    end

    if not hookedNameTexts[text] then
        hookedNameTexts[text] = true
        hooksecurefunc(text, "SetText", function(self)
            if not DB().hideUnitNames or self.raimkSettingText or IsLockedDown() then
                return
            end

            self.raimkSettingText = true
            self:SetText("")
            self:SetAlpha(0)
            self.raimkSettingText = false
        end)
    end

    if IsLockedDown() then
        text:SetAlpha(hidden and 0 or hiddenNameTexts[text])
        return
    end

    local currentText = ""
    if text.GetText then
        local ok, value = pcall(text.GetText, text)
        if ok and not IsSecretValue(value) and type(value) == "string" then
            currentText = value
        end
    end

    if hidden and text.SetText then
        text.raimkSettingText = true
        text:SetText("")
        text.raimkSettingText = false
    elseif unit and currentText == "" then
        local exists = UnitExists(unit)
        local name = not IsSecretValue(exists) and exists and UnitName(unit)
        if not IsSecretValue(name) and type(name) == "string" then
            text.raimkSettingText = true
            text:SetText(name)
            text.raimkSettingText = false
        end
    end

    text:SetAlpha(hidden and 0 or hiddenNameTexts[text])
    if not hidden then hiddenNameTexts[text] = nil end
end

function SetRegionHidden(region, hidden)
    if not region or IsForbiddenObject(region) then
        return
    end

    if not hidden and hiddenFrameRegions[region] == nil then return end
    if hidden and hiddenFrameRegions[region] == nil then
        hiddenFrameRegions[region] = GetSafeAlpha(region, 1)
    end

    local alpha = hidden and 0 or hiddenFrameRegions[region]
    local currentAlpha = GetSafeAlpha(region)
    if currentAlpha == nil or currentAlpha ~= alpha then
        region.raimkRegionAlphaChanging = true
        region:SetAlpha(alpha)
        region.raimkRegionAlphaChanging = false
    end
    if not hidden then hiddenFrameRegions[region] = nil end
end

-- Hooks are installed the first time the region has to stay hidden, not before.
local function ForceRegionHiddenWhile(region, shouldHide)
    if not region then
        return
    end

    local hidden = shouldHide()
    if hidden and not forcedHiddenRegions[region] then
        forcedHiddenRegions[region] = shouldHide

        if region.Show then
            hooksecurefunc(region, "Show", function(self)
                local condition = forcedHiddenRegions[self]
                if condition and condition() then
                    SetRegionHidden(self, true)
                end
            end)
        end

        if region.SetAlpha then
            hooksecurefunc(region, "SetAlpha", function(self, alpha)
                if self.raimkRegionAlphaChanging then
                    return
                end

                local condition = forcedHiddenRegions[self]
                if condition and condition()
                    and (IsSecretValue(alpha) or alpha ~= 0) then
                    SetRegionHidden(self, true)
                end
            end)
        end

        if region.SetVertexColor then
            hooksecurefunc(region, "SetVertexColor", function(self)
                local condition = forcedHiddenRegions[self]
                if condition and condition() then
                    SetRegionHidden(self, true)
                end
            end)
        end
    end

    SetRegionHidden(region, hidden)
end

local function GetHiddenFrame()
    if not hiddenFrame then
        hiddenFrame = CreateFrame("Frame", "RaimkUIHiddenFrame", UIParent)
        hiddenFrame:Hide()
    end

    return hiddenFrame
end

local function SetParentHidden(region, hidden, fallbackParent)
    if not region or IsForbiddenObject(region) then
        return
    end

    if not hidden and hiddenFrameRegions[region] == nil
        and hiddenFrameParents[region] == nil then return end
    if hidden and hiddenFrameRegions[region] == nil then
        hiddenFrameRegions[region] = GetSafeAlpha(region, 1)
    end

    if hidden and region.GetParent and hiddenFrameParents[region] == nil then
        local ok, parent = pcall(region.GetParent, region)
        if ok and not IsSecretValue(parent) then hiddenFrameParents[region] = parent end
    end

    local alpha = hidden and 0 or hiddenFrameRegions[region] or GetSafeAlpha(region, 1)
    local currentAlpha = GetSafeAlpha(region)
    if currentAlpha == nil or currentAlpha ~= alpha then
        region:SetAlpha(alpha)
    end

    if region.SetParent and not IsLockedDown() then
        if hidden then
            pcall(region.SetParent, region, GetHiddenFrame())
        else
            local ok = pcall(region.SetParent, region, hiddenFrameParents[region] or fallbackParent or UIParent)
            if ok then
                hiddenFrameParents[region] = nil
                hiddenFrameRegions[region] = nil
            end
        end
    end
end

local function ShouldHideGroupLabel()
    return DB().hideGroupLabels
end

local function ApplyGroupLabelVisibility()
    local hidden = DB().hideGroupLabels
    local contextual = PlayerFrame and PlayerFrame.PlayerFrameContent
        and PlayerFrame.PlayerFrameContent.PlayerFrameContentContextual
    local indicator = contextual and contextual.GroupIndicator

    SetRegionHidden(PlayerFrameGroupIndicatorText, hidden)
    ForceRegionHiddenWhile(indicator, ShouldHideGroupLabel)
end

local function ShouldHideNames()
    return DB().hideUnitNames
end

-- Blizzard colors the levels again with every unit, and that makes them visible too.
local function ApplyLevelVisibility()
    ForceRegionHiddenWhile(PlayerLevelText, ShouldHideNames)
    for _, frame in ipairs({ TargetFrame, FocusFrame }) do
        local content = frame.TargetFrameContent
        ForceRegionHiddenWhile(content.TargetFrameContentMain.LevelText, ShouldHideNames)
        ForceRegionHiddenWhile(content.TargetFrameContentContextual.HighLevelTexture, ShouldHideNames)
    end
end

local function ShouldHideNameBackground()
    return DB().hideUnitNames or DB().hideUnitFrameShadow
end

local function ApplyNameBackgroundVisibility()
    local frames = { TargetFrame, FocusFrame }
    for i = 1, 5 do
        table.insert(frames, _G["Boss" .. i .. "TargetFrame"])
    end
    for _, frame in ipairs(frames) do
        ForceRegionHiddenWhile(frame.TargetFrameContent.TargetFrameContentMain.ReputationColor,
            ShouldHideNameBackground)
    end
end

-- Big screens get Blizzard's art at double size, and its edge does not fall in the same place: our
-- masks for it end in "-hd".
local maskSize
local function GetMaskSize()
    if not maskSize then
        local info = C_Texture.GetAtlasInfo(TARGET_ART)
        local _, screenHeight = GetPhysicalScreenSize()
        maskSize = (info and info.rawSize.x > info.width or screenHeight > 2000) and "-hd" or ""
    end
    return maskSize
end

local shadows = {} -- Blizzard's texture -> our mask, and the file it shows while it is on
local function SetShadowMask(texture, file)
    file = file and file .. GetMaskSize()
    local shadow = shadows[texture]
    if (shadow and shadow.file) == file then
        return
    end
    if not shadow then
        shadow = { mask = texture:GetParent():CreateMaskTexture() }
        shadow.mask:SetAllPoints(texture)
        shadow.mask:SetSnapToPixelGrid(false)
        shadow.mask:SetTexelSnappingBias(0)
        shadows[texture] = shadow
    end
    if not file then
        texture:RemoveMaskTexture(shadow.mask)
    else
        shadow.mask:SetTexture(MEDIA .. file .. ".tga")
        if not shadow.file then
            texture:AddMaskTexture(shadow.mask)
        end
    end
    shadow.file = file
end

local function ApplyShadow(texture, art, dbKey)
    if texture and not IsForbiddenObject(texture) then
        SetShadowMask(texture, DB()[dbKey] and SHADOW_MASKS[art] or nil)
    end
end

-- Rare enemies have another drawing. Blizzard changes it with the unit, in combat too.
local watchedTargetArt = {}
local function ApplyTargetShadow(frame)
    local texture = frame.TargetFrameContainer.FrameTexture
    ApplyShadow(texture, GetTargetArt(frame.unit), "hideUnitFrameShadow")
    if shadows[texture] and not watchedTargetArt[texture] then
        watchedTargetArt[texture] = true
        hooksecurefunc(texture, "SetAtlas", function(self, atlas)
            if not IsSecretValue(atlas) then
                ApplyShadow(self, atlas, "hideUnitFrameShadow")
            end
        end)
    end
end

-- The player's frame has more to it: see ApplyPlayerArt.
local function ApplyUnitFrameShadow()
    ApplyShadow(PlayerFrame.PlayerFrameContainer.AlternatePowerFrameTexture, THIRD_BAR_ART, "hideUnitFrameShadow")
    for _, frame in ipairs({ TargetFrame, FocusFrame }) do
        ApplyTargetShadow(frame)
        ApplyShadow(frame.totFrame and frame.totFrame.FrameTexture, SMALL_ART, "hideUnitFrameShadow")
    end
    ApplyShadow(PetFrameTexture, SMALL_ART, "petHideShadow")
end

local function ApplyPvPIconVisibility()
    local hidden = DB().hidePvPIcon

    local playerContext = PlayerFrame and PlayerFrame.PlayerFrameContent and PlayerFrame.PlayerFrameContent.PlayerFrameContentContextual
    local targetContext = TargetFrame and TargetFrame.TargetFrameContent and TargetFrame.TargetFrameContent.TargetFrameContentContextual
    local focusContext = FocusFrame and FocusFrame.TargetFrameContent and FocusFrame.TargetFrameContent.TargetFrameContentContextual

    SetParentHidden(playerContext and playerContext.PVPIcon, hidden, playerContext)
    SetParentHidden(targetContext and targetContext.PvpIcon, hidden, targetContext)
    SetParentHidden(focusContext and focusContext.PvpIcon, hidden, focusContext)

    SetRegionHidden(playerContext and playerContext.PrestigeBadge, hidden)
    SetRegionHidden(playerContext and playerContext.PrestigePortrait, hidden)
    SetRegionHidden(targetContext and targetContext.PrestigeBadge, hidden)
    SetRegionHidden(targetContext and targetContext.PrestigePortrait, hidden)
    SetRegionHidden(focusContext and focusContext.PrestigeBadge, hidden)
    SetRegionHidden(focusContext and focusContext.PrestigePortrait, hidden)
end

local function ShouldHideCombatGlow()
    return DB().hideCombatGlow
end

local function ApplyCombatGlowVisibility()
    local hidden = DB().hideCombatGlow
    -- Blizzard places other textures from the parent of this one: it cannot be moved away.
    ForceRegionHiddenWhile(PlayerFrame.PlayerFrameContainer.FrameFlash, ShouldHideCombatGlow)

    local frames = { TargetFrame, FocusFrame }
    for i = 1, 5 do
        table.insert(frames, _G["Boss" .. i .. "TargetFrame"])
    end
    for _, frame in ipairs(frames) do
        SetParentHidden(frame.TargetFrameContainer.Flash, hidden, frame.TargetFrameContainer)
    end
    SetParentHidden(PetFrameFlash, hidden, PetFrame)
    SetParentHidden(PetAttackModeTexture, hidden, PetFrame)
end

local function ApplyNameVisibility()
    local hidden = DB().hideUnitNames

    SetTextHidden(PlayerName, hidden, "player")
    SetTextHidden(PlayerFrame and PlayerFrame.name, hidden, "player")
    SetTextHidden(PlayerFrame and PlayerFrame.bbfName, hidden, "player")

    SetTextHidden(TargetFrame and TargetFrame.name, hidden, "target")
    SetTextHidden(TargetFrame and TargetFrame.bbfName, hidden, "target")
    SetTextHidden(TargetFrame and TargetFrame.TargetFrameContent and TargetFrame.TargetFrameContent.TargetFrameContentMain and TargetFrame.TargetFrameContent.TargetFrameContentMain.Name, hidden, "target")

    SetTextHidden(FocusFrame and FocusFrame.name, hidden, "focus")
    SetTextHidden(FocusFrame and FocusFrame.bbfName, hidden, "focus")
    SetTextHidden(FocusFrame and FocusFrame.TargetFrameContent and FocusFrame.TargetFrameContent.TargetFrameContentMain and FocusFrame.TargetFrameContent.TargetFrameContentMain.Name, hidden, "focus")

    SetTextHidden(PetName, hidden, "pet")
    SetTextHidden(PetFrame and PetFrame.name, hidden, "pet")
    SetTextHidden(PetFrame and PetFrame.bbfName, hidden, "pet")

    ApplyLevelVisibility()
    ApplyNameBackgroundVisibility()
end

local function ShouldHidePlayerPower()
    return DB().hidePlayerPower
end

local function ShouldHideEncounterPower()
    return DB().hideAlternatePower
end

local function ShouldHideTotemIndicator()
    return DB().hideTotemIndicator
end

local function ApplyTotemIndicatorVisibility()
    if not TotemFrame then
        return
    end

    -- Alpha only: Hide()/Update()/PlayerFrame_AdjustAttachments() called from
    -- addon code would run Blizzard's totem and PlayerFrame layout tainted.
    -- Blizzard keeps full ownership of when the frame is shown.
    ForceRegionHiddenWhile(TotemFrame, ShouldHideTotemIndicator)

    -- Keep hidden totem buttons from catching clicks (a right click destroys
    -- the totem). Buttons are secure, so this only runs out of combat.
    if not IsLockedDown() and TotemFrame.GetChildren then
        local hide = ShouldHideTotemIndicator()
        for _, child in ipairs({ TotemFrame:GetChildren() }) do
            if child.EnableMouse and not IsForbiddenObject(child) then
                if hide and child.raimkTotemMouse == nil then
                    local ok, enabled = pcall(child.IsMouseEnabled, child)
                    if ok and not IsSecretValue(enabled) then
                        child.raimkTotemMouse = enabled == true
                        pcall(child.EnableMouse, child, false)
                    end
                elseif not hide and child.raimkTotemMouse ~= nil then
                    pcall(child.EnableMouse, child, child.raimkTotemMouse)
                    child.raimkTotemMouse = nil
                end
            end
        end
    end
end

local function SetClassResourceHidden(frame, hidden)
    if not frame or IsForbiddenObject(frame) or IsLockedDown() then return end
    local state = classResourceStates[frame]
    if hidden then
        if not state then
            local ok, mouse = pcall(frame.IsMouseEnabled, frame)
            state = { alpha = GetSafeAlpha(frame, 1) }
            if ok and not IsSecretValue(mouse) then state.mouse = mouse == true end
            classResourceStates[frame] = state
        end
        frame:SetAlpha(0)
        if state.mouse ~= nil then frame:EnableMouse(false) end
    elseif state then
        frame:SetAlpha(state.alpha)
        if state.mouse ~= nil then frame:EnableMouse(state.mouse) end
        classResourceStates[frame] = nil
    end
end

local function ApplyResourceVisibility()
    if IsLockedDown() then
        return
    end

    for _, frameName in ipairs(resourceFrames) do
        local frame = _G[frameName]
        if frame then
            SetClassResourceHidden(frame, DB().hideClassResource)
        end
    end

    ForceRegionHiddenWhile(PlayerFrame.PlayerFrameContent.PlayerFrameContentMain.ManaBarArea, ShouldHidePlayerPower)
    -- Voidform and Void Metamorphosis glow on top of the power bar from their own frames.
    SetRegionHidden(InsanityBarFrame and InsanityBarFrame.FillOverlay, DB().hidePlayerPower)
    SetRegionHidden(DevourerFuryBarFrame and DevourerFuryBarFrame.FillOverlay, DB().hidePlayerPower)

    -- The bar of bosses and special zones.
    if PlayerPowerBarAlt then
        ForceRegionHiddenWhile(PlayerPowerBarAlt, ShouldHideEncounterPower)
        if DB().hideAlternatePower ~= encounterMouseOff and not IsForbiddenObject(PlayerPowerBarAlt) then
            encounterMouseOff = DB().hideAlternatePower
            PlayerPowerBarAlt:EnableMouse(not encounterMouseOff)
        end
    end
end

-- Target and focus auras. Blizzard draws them in a container that places its own icons, in
-- combat too. Addons only choose the icon sizes, the width of the rows and how many buffs
-- it takes; the cast bar hangs from it, so it always follows the last row.
local AURA_ROOM = 67 -- height of the two rows that fit above the cast bar when the target's target is shown
local hookedAuraFrames = {}
local auraOffsets = {}

local function GetTargetBuffLimit()
    local selected = tonumber(DB().targetBuffLimit)
    return (selected == 5 or selected == 10 or selected == 15) and selected or nil
end

local function GetAuraContainer(frame)
    local content = frame and frame.TargetFrameContent
        and frame.TargetFrameContent.TargetFrameContentContextual
    local container = content and content.Auras
    if type(TargetFrameAuraContainerDefaults) ~= "table" or not container
        or not container.SetSmallAuraSize or IsForbiddenObject(container) then return end
    -- BetterBlizzFrames switches Blizzard's container off and draws its own icons.
    if BBF and BBF.auraHosts and next(BBF.auraHosts) then return end
    return container
end

local function GetAuraScale()
    return DB().targetAuraEnhance and tonumber(DB().targetAuraScale) or 1
end

local function GetAuraSize(size)
    return math.floor(size * GetAuraScale() + 0.5)
end

-- Runs after Blizzard's own function, with the same values it uses as a starting point.
local function ConfigureAuras(frame)
    local container = GetAuraContainer(frame)
    if not container then return end
    local defaults = TargetFrameAuraContainerDefaults
    container:SetSmallAuraSize(GetAuraSize(defaults.SmallAuraSize))
    container:SetLargeAuraSize(GetAuraSize(defaults.LargeAuraSize))
    container:SetFlowLayoutMaximumLineSize(defaults.FlowLayoutLineSize * GetAuraScale())
    if frame == TargetFrame then
        container:SetMaxBuffs(GetTargetBuffLimit() or frame.maxBuffs or defaults.MaxBuffs)
    end
end

local function MoveAuras(frame)
    local container = GetAuraContainer(frame)
    if not container or (IsLockedDown() and container:IsProtected()) then return end
    local db, offset = DB(), auraOffsets[frame]
    local x = db.targetAuraEnhance and db.targetAuraOffsetX or 0
    local y = db.targetAuraEnhance and db.targetAuraOffsetY or 0
    if x ~= offset.x or y ~= offset.y then
        container:AdjustPointsOffset(x - offset.x, y - offset.y)
        offset.x, offset.y = x, y
    end
end

-- With the target's target shown the cast bar keeps a fixed place, unless there are more
-- than two rows. Bigger icons need a bit more room there.
local function LowerCastbar(bar)
    local frame = bar:GetParent()
    if not frame.haveToT or not DB().targetAuraEnhance or not GetAuraContainer(frame) then return end
    local ok, _, relativeTo = pcall(bar.GetPoint, bar, 1)
    if not ok or IsSecretValue(relativeTo) or relativeTo ~= frame then return end
    local rows = 2 * GetAuraSize(TargetFrameAuraContainerDefaults.LargeAuraSize)
        + TargetFrameAuraContainerDefaults.FlowLayoutLineSpacing - (DB().targetAuraOffsetY or 0)
    if rows > AURA_ROOM and not (IsLockedDown() and bar:IsProtected()) then
        bar:AdjustPointsOffset(0, AURA_ROOM - rows)
    end
end

local function ApplyUnitAuras(frame)
    if not hookedAuraFrames[frame] then
        -- Nothing to do, and nothing to hook, until one of the options is used.
        if not DB().targetAuraEnhance and not (frame == TargetFrame and GetTargetBuffLimit()) then return end
        if not GetAuraContainer(frame) then return end
        hookedAuraFrames[frame] = true
        auraOffsets[frame] = { x = 0, y = 0 }
        hooksecurefunc(frame, "ConfigureAuraContainer", ConfigureAuras)
        hooksecurefunc(frame, "AnchorAuraContainer", function(self)
            auraOffsets[self].x, auraOffsets[self].y = 0, 0 -- back where Blizzard puts it
            MoveAuras(self)
        end)
        if frame.spellbar and frame.spellbar.AdjustPosition then
            hooksecurefunc(frame.spellbar, "AdjustPosition", LowerCastbar)
        end
    end
    ConfigureAuras(frame)
    MoveAuras(frame)
end

local bbfTargetBuffHooked = false
local bbfApplyingTargetBuffLimit = false
local bbfTargetBuffHost
local bbfTargetBuffSelection

local function ApplyBBFTargetBuffLimit(host)
    if bbfApplyingTargetBuffLimit or IsLockedDown() or not host or host.key ~= "target" then return end
    local limit = GetTargetBuffLimit()
    local settings = BBF and BBF.auraSettings
    if limit and settings and type(settings.maxBuffs) == "number" and BBF.ApplyAuraGroupConfig then
        -- BetterBlizzFrames uses this value when configuring ordinary buff
        -- groups. Change it only for the target pass; leave its DB and Focus
        -- configuration untouched. Its priority groups keep their own rules.
        local original = settings.maxBuffs
        bbfApplyingTargetBuffLimit = true
        settings.maxBuffs = math.min(original, limit)
        local ok = pcall(BBF.ApplyAuraGroupConfig, host)
        settings.maxBuffs = original
        bbfApplyingTargetBuffLimit = false
        if not ok then return end
    end
    bbfTargetBuffHost = host
    bbfTargetBuffSelection = limit or 0
end

local function ApplyBBFTargetBuffs()
    local host = BBF and BBF.auraHosts and BBF.auraHosts.target
    if not host or not BBF.ApplyAuraGroupConfig then return end
    if not bbfTargetBuffHooked then
        bbfTargetBuffHooked = true
        hooksecurefunc(BBF, "ApplyAuraGroupConfig", ApplyBBFTargetBuffLimit)
    end
    if bbfTargetBuffHost ~= host or bbfTargetBuffSelection ~= (GetTargetBuffLimit() or 0) then
        BBF.ApplyAuraGroupConfig(host)
        if host.blockTop then host.blockTop:UpdateAllAuras() end
        if host.blockBottom and host.blockBottom ~= host.blockTop then
            host.blockBottom:UpdateAllAuras()
        end
    end
end

local function ApplyAuras()
    ApplyBBFTargetBuffs()
    ApplyUnitAuras(TargetFrame)
    ApplyUnitAuras(FocusFrame)
end

-- PetFrame position and size are owned by Blizzard's Edit Mode (Esc > Edit
-- Mode > Pet Frame). Moving it from addon code required writing
-- PetFrame.ignoreFramePositionManager, RemoveManagedFrame, SetParent and a
-- custom state driver, all of which tainted the PlayerFrame layout in combat.

-- The player's frame. Blizzard draws it in three ways: the normal one, a taller one for the
-- specializations with a third bar (mana under Insanity, Maelstrom or Lunar Power, Stagger...)
-- and the one of vehicles. "Mirror the target frame" replaces the normal one: with the other
-- two on screen Blizzard's layout comes back.
local MANA_MASK = PLAYER_ART .. "-Bar-Mana-Mask"
local THIRD_BAR_MANA_MASK = "Unit_BarMask"
local playerMirrorTouched = false -- something of the mirrored layout may still be there
local thirdBarHidden = false
local playerArt = PLAYER_ART
local playerArtHooked, playerArtChanging = false, false
local playerFlashChanged = false
local playerFrameWatched = false

local function GetPlayerParts()
    local content = PlayerFrame.PlayerFrameContent
    return PlayerFrame.PlayerFrameContainer, content.PlayerFrameContentMain, content.PlayerFrameContentContextual
end

local function HasThirdBar()
    return PlayerFrame.activeAlternatePowerBar ~= nil
end

local function ShouldHideThirdBar()
    return DB().hidePlayerAlternatePower
end

local function ShouldMirrorPlayer()
    return DB().mirrorPlayerFrame and not IsPlayerVehicleFrameActive()
        and (ShouldHideThirdBar() or not HasThirdBar())
end

-- Without the third bar the frame goes back to its normal size.
local function ApplyThirdBar()
    local hidden = ShouldHideThirdBar()
    if not hidden and not thirdBarHidden then
        return
    end
    thirdBarHidden = hidden

    local container, main = GetPlayerParts()
    ForceRegionHiddenWhile(main.AlternatePowerBarArea, ShouldHideThirdBar)
    ForceRegionHiddenWhile(container.AlternatePowerFrameTexture, ShouldHideThirdBar)
    if HasThirdBar() and not IsPlayerVehicleFrameActive() then
        container.FrameTexture:SetShown(hidden)
        if not playerMirrored then
            main.ManaBarArea.ManaBar.ManaBarMask:SetAtlas(hidden and MANA_MASK or THIRD_BAR_MANA_MASK, true)
        end
    end
end

-- Blizzard makes the health bar shorter when you lose part of your maximum health.
local function GetHealthBarWidth(width)
    local loss = GetUnitTotalModifiedMaxHealthPercent(PlayerFrame.unit)
    if IsSafeNumber(loss) and C_CVar.GetCVarBool("showTempMaxHealthLoss") then
        return width * (1 - math.max(0, math.min(1, loss)))
    end
    return width
end

local function LayOutPlayerMirror()
    local container, main = GetPlayerParts()
    local health, mana = main.HealthBarsContainer, main.ManaBarArea.ManaBar
    playerMirrored, playerMirrorTouched = true, true

    Place(container.PlayerPortrait, "TOPLEFT", container, "TOPLEFT", 26, -18, 58.5, 58.5)
    container.PlayerPortraitMask:SetAtlas("CircleMask")
    Place(container.PlayerPortraitMask, "CENTER", container.PlayerPortrait, "CENTER", 0, -2, 56, 56)

    -- The target's bars turned around. Bars and masks go in pairs: with other sizes the fill
    -- shows a gap at the end or spills over Blizzard's border.
    Place(health, "TOPLEFT", main, "TOPLEFT", 85, -41, 126, 20.5)
    Place(health.HealthBar, "TOPLEFT", health, "TOPLEFT", -1.5, 1, GetHealthBarWidth(126), 20)
    SetMaskFile(health.HealthBarMask, "bar-health-mirror")
    Place(health.HealthBarMask, "TOPLEFT", health.HealthBar, "TOPLEFT", -2, 6, 129, 32)
    SetRegionHidden(health.PlayerFrameTempMaxHealthLoss, true)
    SetRegionHidden(health.TempMaxHealthLossDivider, true)

    Place(mana, "TOPLEFT", main, "TOPLEFT", 76, -61, 136, 10)
    if HasThirdBar() then
        mana.ManaBarMask:SetAtlas(MANA_MASK, true) -- the one for three bars has another height
    end
    SetMaskFile(mana.ManaBarMask, "bar-mana-mirror")
    Place(mana.ManaBarMask, "TOPLEFT", mana, "TOPLEFT", -64, 2, 258.5)
    Place(mana.LeftText, "LEFT", mana, "LEFT", 11, 0)
    Place(mana.RightText, "RIGHT", mana, "RIGHT", -5, 0)
    Place(mana.ManaBarText, "CENTER", mana, "CENTER", 4.5, 0)
end

-- Blizzard's own values: it only sets some of them again when it changes the art. In combat
-- the bars stay where Blizzard has just put them, and the rest waits for the end of it.
local function ReleasePlayerMirror()
    local container, main = GetPlayerParts()
    local health, mana = main.HealthBarsContainer, main.ManaBarArea.ManaBar
    local vehicle = IsPlayerVehicleFrameActive()
    local x, width, height = vehicle and 91 or 85, vehicle and 118 or 124, vehicle and 20 or 19
    playerMirrored, playerMirrorTouched = false, IsLockedDown()

    Place(container.PlayerPortrait, "TOPLEFT", container, "TOPLEFT", 24, -19, 60, 60)
    container.PlayerPortraitMask:SetAtlas("UI-HUD-UnitFrame-Player-Portrait-Mask")
    Place(container.PlayerPortraitMask, "TOPLEFT", container, "TOPLEFT", 24, -19, 60, 60)

    Place(health, "TOPLEFT", main, "TOPLEFT", x, vehicle and -40 or -41, width, height)
    Place(health.HealthBar, "TOPLEFT", health, "TOPLEFT", 0, 0, GetHealthBarWidth(width), height)
    health.HealthBarMask:SetAtlas(PLAYER_ART .. "-Bar-Health-Mask", true)
    Place(health.HealthBarMask, "TOPLEFT", vehicle and health or health.HealthBar, "TOPLEFT",
        vehicle and -8 or -2, 6, nil, 31)
    SetRegionHidden(health.PlayerFrameTempMaxHealthLoss, false)
    SetRegionHidden(health.TempMaxHealthLossDivider, false)

    local thirdBar = HasThirdBar() and not vehicle and not ShouldHideThirdBar()
    Place(mana, "TOPLEFT", main.ManaBarArea, "TOPLEFT", x, -61, width, 10)
    mana.ManaBarMask:SetAtlas(thirdBar and THIRD_BAR_MANA_MASK or MANA_MASK, true)
    Place(mana.ManaBarMask, "TOPLEFT", mana, "TOPLEFT", -2, 2, vehicle and 121 or nil)
    Place(mana.LeftText, "LEFT", mana, "LEFT", 2, 0)
    Place(mana.RightText, "RIGHT", mana, "RIGHT", -2, 0)
    Place(mana.ManaBarText, "CENTER", mana, "CENTER", 0, 0)
end

-- The only place that dresses the frame: mirrored or not, with its shadow or without it.
local function ApplyPlayerArt(again)
    local texture = PlayerFrame.PlayerFrameContainer.FrameTexture
    local art = playerMirrored and TARGET_ART or PLAYER_ART
    if art ~= playerArt or again then
        playerArt = art
        playerArtChanging = true
        texture:SetAtlas(art, true)
        texture:SetTexCoord(playerMirrored and 1 or 0, playerMirrored and 0 or 1, 0, 1)
        playerArtChanging = false

        if not playerArtHooked then
            playerArtHooked = true
            hooksecurefunc(texture, "SetAtlas", function()
                if not playerArtChanging and playerArt ~= PLAYER_ART then
                    ApplyPlayerArt(true)
                end
            end)
        end
    end
    SetShadowMask(texture, DB().hideUnitFrameShadow
        and (playerMirrored and "shadow-mirror" or SHADOW_MASKS[PLAYER_ART]) or nil)
end

-- The red light around the whole frame has its shape.
local function ApplyPlayerFlash()
    local vehicle, thirdBar = IsPlayerVehicleFrameActive(), HasThirdBar()
    local changed = playerMirrored or thirdBar and ShouldHideThirdBar() and not vehicle
    if not changed and not playerFlashChanged then
        return
    end
    playerFlashChanged = changed

    local art, x, y = PLAYER_ART, -1.5, 1
    if playerMirrored then
        art, x, y = TARGET_ART, 0, 2
    elseif vehicle then
        art, x, y = VEHICLE_ART, -3.5, 1
    elseif thirdBar and not changed then
        art, x, y = THIRD_BAR_ART, -2, 0.5
    end
    local container = PlayerFrame.PlayerFrameContainer
    container.FrameFlash:SetAtlas(art .. "-InCombat", true)
    container.FrameFlash:SetTexCoord(playerMirrored and 1 or 0, playerMirrored and 0 or 1, 0, 1)
    Place(container.FrameFlash, "CENTER", container, "CENTER", x, y)
end

local function ShouldHideCornerIcon()
    return playerMirrored or DB().hideCombatGlow
end

-- Blizzard changes the art when you enter a vehicle or leave it, and when a third bar comes or
-- goes: also in combat, where the mirrored layout has to wait.
local function ApplyPlayerFrame()
    local _, main, contextual = GetPlayerParts()
    ApplyThirdBar()
    if ShouldMirrorPlayer() and not IsLockedDown() then
        LayOutPlayerMirror()
    elseif playerMirrorTouched then
        ReleasePlayerMirror()
    end
    ApplyPlayerArt()
    ApplyPlayerFlash()
    ApplyPlayerAbsorb()

    -- Two details with the shape of Blizzard's frame: the corner of the portrait and the light
    -- behind it and the name, which changes its alpha on every frame while you rest or fight.
    ForceRegionHiddenWhile(contextual.PlayerPortraitCornerIcon, ShouldHideCornerIcon)
    SetParentHidden(main.StatusTexture, playerMirrored or DB().hideCombatGlow or ShouldHideNameBackground(), main)

    if not playerFrameWatched and (DB().mirrorPlayerFrame or ShouldHideThirdBar()) then
        playerFrameWatched = true
        hooksecurefunc("PlayerFrame_ToVehicleArt", ApplyPlayerFrame)
        hooksecurefunc("PlayerFrame_ToPlayerArt", ApplyPlayerFrame)
    end
end

local fullApplyScheduled = false
local healthColorsScheduled = false
local pendingHealthColorUnits = {}
local healthColorBurstSerials = {}
local HEALTH_COLOR_DELAYS = { 0, 0.15, 0.50 }

function ScheduleFullApply()
    -- Apply() cannot restyle protected frames in combat, so avoid creating
    -- timers that would only return immediately; PLAYER_REGEN_ENABLED performs
    -- the catch-up.
    if IsLockedDown() or fullApplyScheduled then
        return
    end

    fullApplyScheduled = true
    C_Timer.After(0.05, function()
        fullApplyScheduled = false
        module:Apply()
    end)
end

function ScheduleHealthColors(unit)
    if unit == "pet" then
        if not DB().petClassColor then return end
    elseif not DB().classColorHealth then
        return
    end

    if not unit or (not classColorTargets[unit] and unit ~= "pet") then return end
    pendingHealthColorUnits[unit] = true

    if healthColorsScheduled then
        return
    end

    healthColorsScheduled = true
    C_Timer.After(0.05, function()
        healthColorsScheduled = false
        for pendingUnit in pairs(pendingHealthColorUnits) do
            pendingHealthColorUnits[pendingUnit] = nil
            if pendingUnit == "pet" then
                ApplyPetClassColor()
            else
                local getter = classColorTargets[pendingUnit]
                if getter then
                    HookHealthBar(pendingUnit, getter)
                    ColorHealth(pendingUnit, getter)
                end
            end
        end
    end)
end

function ScheduleHealthColorBurst(...)
    if not DB().classColorHealth then
        return
    end

    local units = { ... }
    local serials = {}
    for _, unit in ipairs(units) do
        healthColorBurstSerials[unit] = (healthColorBurstSerials[unit] or 0) + 1
        serials[unit] = healthColorBurstSerials[unit]
    end

    for _, delay in ipairs(HEALTH_COLOR_DELAYS) do
        C_Timer.After(delay, function()
            for _, unit in ipairs(units) do
                local getter = serials[unit] == healthColorBurstSerials[unit]
                    and classColorTargets[unit]
                if getter then
                    HookHealthBar(unit, getter)
                    ColorHealth(unit, getter)
                end
            end
        end)
    end
end

local function ApplyFrameEvent(event, unit)
    if event == "UNIT_FACTION" then
        -- Your own flag changes how the others see you.
        if unit == "player" then
            ScheduleHealthColorBurst("target", "focus", "targettarget", "focustarget")
        else
            ScheduleHealthColors(unit)
        end
        return
    end

    if event == "UNIT_TARGET" then
        local relatedUnit = unit == "player" and "target"
            or unit == "target" and "targettarget"
            or unit == "focus" and "focustarget"
        if relatedUnit then
            -- UNIT_TARGET can arrive before the nested unit's player identity
            -- has settled. A bounded burst catches that transition without a
            -- permanent OnUpdate or retaining the previous unit's color.
            ScheduleHealthColorBurst(relatedUnit)
        end
        return
    end

    if event == "PLAYER_TARGET_CHANGED" then
        -- Retry the color briefly because PvP identity/class information can
        -- settle a few frames later.
        ApplyTargetStatusBarDirections(TargetFrame)
        ScheduleHealthColorBurst("target", "targettarget")
        return
    end

    if event == "PLAYER_FOCUS_CHANGED" then
        ApplyTargetStatusBarDirections(FocusFrame)
        ScheduleHealthColorBurst("focus", "focustarget")
        return
    end

    ScheduleFullApply()
end

local function UpdateEventRegistration()
    if not watcher then
        return
    end

    local db = DB()
    local state = (db.classColorHealth and 1 or 0) + (db.targetBarsToPortrait and 2 or 0)
    if state == eventRegistrationState then
        return
    end
    eventRegistrationState = state

    watcher:UnregisterEvent("UNIT_FACTION")
    watcher:UnregisterEvent("UNIT_TARGET")
    watcher:UnregisterEvent("PLAYER_TARGET_CHANGED")
    watcher:UnregisterEvent("PLAYER_FOCUS_CHANGED")

    if db.classColorHealth then
        watcher:RegisterUnitEvent("UNIT_FACTION", "player", "target", "focus")
        watcher:RegisterUnitEvent("UNIT_TARGET", "player", "target", "focus")
    end
    if state > 0 then
        watcher:RegisterEvent("PLAYER_TARGET_CHANGED")
        watcher:RegisterEvent("PLAYER_FOCUS_CHANGED")
    end
end

function module:OnLogin()
    watcher = CreateFrame("Frame")
    watcher:RegisterUnitEvent("UNIT_PET", "player")
    watcher:RegisterEvent("PLAYER_REGEN_ENABLED")
    watcher:RegisterEvent("PLAYER_ENTERING_WORLD")
    watcher:RegisterUnitEvent("PLAYER_SPECIALIZATION_CHANGED", "player")
    watcher:SetScript("OnEvent", function(_, event, unit)
        ApplyFrameEvent(event, unit)
    end)
    UpdateEventRegistration()
end

function module:Apply()
    UpdateEventRegistration()
    if IsLockedDown() then
        return
    end
    ApplyClassColors()
    ApplyTargetBars()
    ApplyNameVisibility()
    ApplyGroupLabelVisibility()
    ApplyUnitFrameShadow()
    ApplyPvPIconVisibility()
    ApplyCombatGlowVisibility()
    ApplyPetClassColor()
    ApplyTotemIndicatorVisibility()
    ApplyResourceVisibility()
    ApplyAuras()
    ApplyPlayerFrame()
end

RUI.RegisterModule("frames", module)
