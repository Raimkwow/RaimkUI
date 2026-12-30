local RUI = RaimkUI
local module = {}

local STYLE_NAMES = {
    modern = "Modern",
    classic = "Classic",
}

local MODERN_ATLASES = {
    left = {
        "UI-HUD-ActionBar-Gryphon-Left",
        "UI-HUD-ActionBar-GryphonLeft",
        "UI-HUD-ActionBar-EndCap-Left",
    },
    right = {
        "UI-HUD-ActionBar-Gryphon-Right",
        "UI-HUD-ActionBar-GryphonRight",
        "UI-HUD-ActionBar-EndCap-Right",
    },
}

local CLASSIC_TEXTURE = "Interface\\MainMenuBar\\UI-MainMenuBar-EndCap-Human"
local frames = {}
local stateWatcher
local stateUpdateQueued = false
local fade = 1 -- the main bar's opacity while it fades (BarFade.lua)

local function DB()
    return RaimkUIDB.gryphons
end

-- While you place them they stay visible.
local function Opacity()
    return DB().alpha * (DB().locked and fade or 1)
end

local function HasSpecialActionBar()
    return UnitHasVehicleUI("player")
        or UnitInVehicle("player")
        or C_ActionBar.HasVehicleActionBar()
        or C_ActionBar.HasOverrideActionBar()
        or C_ActionBar.HasTempShapeshiftActionBar()
        or (PossessActionBar and PossessActionBar:IsShown())
        or (C_PetBattles and C_PetBattles.IsInBattle())
end

local function SavePosition(frame, key)
    local point, _, relativePoint, x, y = frame:GetPoint(1)
    DB()[key].point = point
    DB()[key].relativePoint = relativePoint
    DB()[key].x = x
    DB()[key].y = y
end

local function ApplyPosition(frame, key)
    local pos = DB()[key]
    frame:ClearAllPoints()
    frame:SetPoint(pos.point, UIParent, pos.relativePoint, pos.x, pos.y)
end

local function TryAtlas(texture, atlas)
    if not C_Texture.GetAtlasInfo(atlas) then return false end
    texture:SetTexCoord(0, 1, 0, 1)
    texture:SetTexture(nil)
    return pcall(texture.SetAtlas, texture, atlas, false)
end

local function ApplyArtwork(frame)
    if frame.appliedStyle == DB().style then return end
    frame.appliedStyle = DB().style
    local texture = frame.texture
    local side = frame.side

    if DB().style == "modern" then
        for _, atlas in ipairs(MODERN_ATLASES[side]) do
            if TryAtlas(texture, atlas) then
                return
            end
        end
    end

    texture:SetTexture(CLASSIC_TEXTURE)
    if side == "right" then
        texture:SetTexCoord(1, 0, 0, 1)
    else
        texture:SetTexCoord(0, 1, 0, 1)
    end
end

local function CreateGryphon(key)
    local frame = CreateFrame("Frame", "RaimkUIGryphon" .. key, UIParent)
    frame.side = key
    frame:SetFrameStrata("LOW")
    frame:SetFrameLevel(1)
    frame:SetMovable(true)
    frame:SetClampedToScreen(false)
    frame:RegisterForDrag("LeftButton")

    local texture = frame:CreateTexture(nil, "BACKGROUND")
    texture:SetAllPoints()
    frame.texture = texture

    frame:SetScript("OnDragStart", function(self)
        if not DB().locked then
            self.moving = true
            self:StartMoving()
        end
    end)

    frame:SetScript("OnDragStop", function(self)
        if not self.moving then return end
        self.moving = false
        self:StopMovingOrSizing()
        self:SetUserPlaced(false) -- the options remember the place, not the game's layout cache
        SavePosition(self, key)
    end)

    frames[key] = frame
    ApplyPosition(frame, key)
end

function module:OnLogin()
    CreateGryphon("left")
    CreateGryphon("right")

    stateWatcher = CreateFrame("Frame")
    stateWatcher:RegisterEvent("PLAYER_ENTERING_WORLD")
    stateWatcher:RegisterEvent("UPDATE_VEHICLE_ACTIONBAR")
    stateWatcher:RegisterEvent("UPDATE_OVERRIDE_ACTIONBAR")
    stateWatcher:RegisterEvent("UPDATE_POSSESS_BAR")
    stateWatcher:RegisterEvent("UPDATE_BONUS_ACTIONBAR")
    stateWatcher:RegisterEvent("UPDATE_SHAPESHIFT_FORM")
    stateWatcher:RegisterEvent("PLAYER_GAINS_VEHICLE_DATA")
    stateWatcher:RegisterEvent("PLAYER_LOSES_VEHICLE_DATA")
    stateWatcher:RegisterEvent("PET_BATTLE_OPENING_START")
    stateWatcher:RegisterEvent("PET_BATTLE_CLOSE")
    stateWatcher:RegisterUnitEvent("UNIT_ENTERED_VEHICLE", "player")
    stateWatcher:RegisterUnitEvent("UNIT_EXITED_VEHICLE", "player")
    stateWatcher:SetScript("OnEvent", function()
        if stateUpdateQueued then
            return
        end

        stateUpdateQueued = true
        C_Timer.After(0, function()
            stateUpdateQueued = false
            module:Apply()
        end)
    end)
end

function module:Apply()
    local db = DB()
    local specialActionBarActive = HasSpecialActionBar()
    for key, frame in pairs(frames) do
        -- Another profile may keep them somewhere else.
        if not frame.moving then ApplyPosition(frame, key) end
        frame:SetSize(db.size, db.size)
        frame:SetScale(db.scale)
        frame:SetAlpha(Opacity())
        frame:EnableMouse(db.enabled and db.visible and not specialActionBarActive and not db.locked)
        ApplyArtwork(frame)

        if db.enabled and db.visible and not specialActionBarActive then
            frame:Show()
        else
            frame:Hide()
        end
    end
end

function module:SetFade(value)
    fade = value
    for _, frame in pairs(frames) do frame:SetAlpha(Opacity()) end
end

function module:SetStyle(style)
    DB().style = style
    self:Apply()
end

function module:NudgeVertical(amount)
    for key, frame in pairs(frames) do
        DB()[key].y = (DB()[key].y or 0) + amount
        ApplyPosition(frame, key)
    end
end

function module:NudgeHorizontal(amount)
    DB().left.x = (DB().left.x or 0) - amount
    DB().right.x = (DB().right.x or 0) + amount
    ApplyPosition(frames.left, "left")
    ApplyPosition(frames.right, "right")
end

function module:NudgeSize(amount)
    local nextSize = (DB().size or 110) + amount
    DB().size = math.max(48, math.min(180, nextSize))
    self:Apply()
end

function module:Reset()
    local defaults = RUI.defaults.gryphons
    for _, side in ipairs({ "left", "right" }) do
        DB()[side].point = defaults[side].point
        DB()[side].relativePoint = defaults[side].relativePoint
        DB()[side].x = defaults[side].x
        DB()[side].y = defaults[side].y
        ApplyPosition(frames[side], side)
    end
end

function module:GetStyleName()
    return STYLE_NAMES[DB().style] or DB().style
end

RUI.RegisterModule("gryphons", module)
