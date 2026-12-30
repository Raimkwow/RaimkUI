local RUI = RaimkUI
-- Button borders: our own frame around action, pet, stance and possess buttons, and
-- optionally around the player's buffs. Ported from RaimkUIForever without the bronze
-- styles. Checked against Retail 12.1.7 (Blizzard_ActionBar, Blizzard_BuffFrame).
-- Only textures and masks change: no field is written on Blizzard's secure buttons, and
-- full updates wait until combat ends.
local module = {}

local MEDIA = "Interface\\AddOns\\RaimkUI\\media\\"
local MASK = MEDIA .. "button-mask.tga"
local FRAMES = {
    graphite = MEDIA .. "button-graphite.tga",
    graphitefine = MEDIA .. "button-graphitefine.tga",
    silver = MEDIA .. "button-silver.tga",
    fine = MEDIA .. "button-fine.tga",
    class = MEDIA .. "button-class.tga",
    classfine = MEDIA .. "button-classfine.tga",
}
local CLASS = { class = true, classfine = true } -- drawn in white, tinted with the class colour
-- How much of Dark Mode each style takes. Graphite is dark already and would end up as a
-- black outline; a class frame has to keep its colour.
local DARKENING = { graphite = 0.35, graphitefine = 0.35, class = 0.35, classfine = 0.35 }
local LINE = { 0.02, 0.02, 0.025, 1 }
local SLOT = { 0.10, 0.11, 0.13, 0.45 } -- seen through empty slots
local TRIM = 0.07                       -- hides the edge baked into Blizzard's icons
-- Blizzard art our frame replaces. UpdateButtonArt sets SlotArt's alpha back to 1.
local ART = { "NormalTexture", "SlotArt", "SlotBackground" }

local skins = setmetatable({}, { __mode = "k" })
local hooked = setmetatable({}, { __mode = "k" })
local events

local function DB()
    return RaimkUIDB.borders
end

function module:GetStyle()
    local style = DB().style
    return (style == "thin" or FRAMES[style]) and style or "graphite"
end

function module:GetFrameTexture(style)
    return FRAMES[style]
end

-- Dedicated button addons keep their own buttons.
function module:GetBlocker()
    if not (C_AddOns and C_AddOns.IsAddOnLoaded) then return end
    for _, name in ipairs({ "Masque", "ElvUI", "Bartender4", "Dominos" }) do
        if C_AddOns.IsAddOnLoaded(name) then return name end
    end
end

function module:Owns(button)
    local skin = skins[button]
    return skin and skin.active or false
end

local function ClassColor()
    local _, class = UnitClass("player")
    if not class or RUI.IsSecret(class) then return end
    return CUSTOM_CLASS_COLORS and CUSTOM_CLASS_COLORS[class] or RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
end

-- The colour a style's frame is painted with: white, or your class in the class styles.
-- Dark Mode's "Action bars" option darkens it.
function module:GetColor(style)
    local db = RaimkUIDB.appearance
    local shade = 1
    if db.enabled and db.actions then
        shade = 1 - math.max(0, math.min(1, tonumber(db.intensity) or 0.65)) * (DARKENING[style] or 0.78)
    end
    local color = CLASS[style] and ClassColor()
    if color then return color.r * shade, color.g * shade, color.b * shade end
    return shade, shade, shade
end

local function CreateSkin(owner, icon, anchor, isAura)
    local layer, sublevel = "OVERLAY", -1
    -- Buff timers share the BACKGROUND layer; font strings draw above textures there.
    if isAura then layer, sublevel = "BACKGROUND", 7 end
    local skin = { icon = icon, lines = {} }
    local ok = pcall(function()
        skin.frame = owner:CreateTexture(nil, layer, nil, sublevel)
        skin.frame:SetAllPoints(anchor)
        skin.frame:Hide()
        skin.mask = owner:CreateMaskTexture()
        skin.mask:SetTexture(MASK, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
        skin.mask:SetAllPoints(anchor)
        if not isAura then
            skin.slot = owner:CreateTexture(nil, "BACKGROUND", nil, -8)
            skin.slot:SetAllPoints(anchor)
            skin.slot:SetColorTexture(unpack(SLOT))
            skin.slot:Hide()
        end
        for _, edge in ipairs({
            { "TOPLEFT", "TOPRIGHT", "SetHeight" }, { "BOTTOMLEFT", "BOTTOMRIGHT", "SetHeight" },
            { "TOPLEFT", "BOTTOMLEFT", "SetWidth" }, { "TOPRIGHT", "BOTTOMRIGHT", "SetWidth" },
        }) do
            local line = owner:CreateTexture(nil, layer, nil, sublevel)
            line:SetPoint(edge[1], anchor, edge[1])
            line:SetPoint(edge[2], anchor, edge[2])
            line[edge[3]](line, 1)
            line:SetColorTexture(unpack(LINE))
            line:Hide()
            skin.lines[#skin.lines + 1] = line
        end
    end)
    if not ok then
        -- Never leave half a border behind.
        for _, piece in ipairs({ skin.frame or false, skin.slot or false }) do
            if piece then piece:Hide() end
        end
        return
    end
    skins[owner] = skin
    return skin
end

local function SetMasked(skin, masked)
    if (skin.masked or false) == masked then return end
    local method = masked and "AddMaskTexture" or "RemoveMaskTexture"
    if pcall(skin.icon[method], skin.icon, skin.mask) then
        if skin.slot then pcall(skin.slot[method], skin.slot, skin.mask) end
        skin.masked = masked
    end
end

-- Blizzard's rounded mask gives way to ours, or to square corners in the Thin style.
local function SetNativeMask(skin, mask, enabled)
    if not RUI.IsSafe(mask) or (skin.nativeMaskOff or false) == not enabled then return end
    local method = enabled and "AddMaskTexture" or "RemoveMaskTexture"
    if pcall(skin.icon[method], skin.icon, mask) then skin.nativeMaskOff = not enabled end
end

local function SetCrop(skin, crop)
    if skin.crop == crop or (not skin.crop and crop == 0) then return end
    if pcall(skin.icon.SetTexCoord, skin.icon, crop, 1 - crop, crop, 1 - crop) then
        skin.crop = crop > 0 and crop or nil
    end
end

local function Show(skin, style, crop)
    local file = style and FRAMES[style]
    if file then
        if skin.file ~= file then skin.frame:SetTexture(file); skin.file = file end
        skin.frame:SetVertexColor(module:GetColor(style))
    end
    skin.frame:SetShown(file ~= nil)
    if skin.slot then skin.slot:SetShown(style ~= nil) end
    for _, line in ipairs(skin.lines) do line:SetShown(style == "thin") end
    SetMasked(skin, file ~= nil)
    SetCrop(skin, crop)
    skin.active = style ~= nil
end

local function SetArtHidden(button, hidden)
    for _, key in ipairs(ART) do
        local region = button[key]
        if RUI.IsSafe(region) and region.SetAlpha then region:SetAlpha(hidden and 0 or 1) end
    end
end

local function HookButton(button)
    if hooked[button] or type(button.UpdateButtonArt) ~= "function" then return end
    hooked[button] = true
    hooksecurefunc(button, "UpdateButtonArt", function(self)
        if module:Owns(self) then SetArtHidden(self, true) end
    end)
end

local function ApplyButton(button, style, crop)
    local skin = skins[button]
    if style then
        skin = skin or CreateSkin(button, button.icon, button)
        if not skin then return end
        if not skin.active then
            -- Give Blizzard's border its own colour back before hiding it, so Dark Mode
            -- never remembers the hidden state as the original one.
            local appearance = RUI.modules.appearance
            if appearance and appearance.Release then appearance:Release(button.NormalTexture) end
        end
        Show(skin, style, crop)
        SetNativeMask(skin, button.IconMask, false)
        SetArtHidden(button, true)
        HookButton(button)
    elseif skin and skin.active then
        Show(skin, nil, 0)
        SetNativeMask(skin, button.IconMask, true)
        SetArtHidden(button, false)
    end
end

local function ApplyBuffs(style, crop)
    local frames = RUI.IsSafe(BuffFrame) and BuffFrame.auraFrames
    if type(frames) ~= "table" then return end
    for _, button in ipairs(frames) do
        -- Private aura anchors are drawn by the game and stay shown while empty.
        if RUI.IsSafe(button) and not button.isAuraAnchor and RUI.IsSafe(button.Icon) and button.Icon.SetTexCoord then
            local skin = skins[button]
            if style then
                skin = skin or CreateSkin(button, button.Icon, button.Icon, true)
                if skin then Show(skin, style, crop) end
            elseif skin and skin.active then
                Show(skin, nil, 0)
            end
        end
    end
end

function module:Apply()
    if InCombatLockdown() then
        if events then events:RegisterEvent("PLAYER_REGEN_ENABLED") end
        return
    end
    if events then events:UnregisterEvent("PLAYER_REGEN_ENABLED") end
    local db = DB()
    local style = self:GetStyle()
    local crop = TRIM + math.max(0, math.min(0.15, tonumber(db.iconZoom) or 0))
    local buttonStyle = db.enabled and not self:GetBlocker() and style or nil
    RUI.ForEachButton(RUI.BAR_BUTTONS, function(button) ApplyButton(button, buttonStyle, crop) end)
    ApplyBuffs(db.buffs and style or nil, crop)
end

-- Called by Dark Mode when its darkness changes.
function module:UpdateShade()
    local r, g, b = self:GetColor(self:GetStyle())
    for _, skin in pairs(skins) do
        if skin.active then skin.frame:SetVertexColor(r, g, b) end
    end
end

function module:OnLogin()
    events = CreateFrame("Frame")
    events:SetScript("OnEvent", function()
        module:Apply()
        -- Buttons that went back to Blizzard's border take Dark Mode's tint again.
        RUI.modules.appearance:Apply()
    end)
end

RUI.RegisterModule("borders", module)
