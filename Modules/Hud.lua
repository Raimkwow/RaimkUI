local RUI = RaimkUI
local module = {}

local originalAlpha = {}
local originalMouse = {}
local frameGroups = {}
local changingAlpha = {}
local hookedFrames = {}
local eventFrame
local bagFrames
local microFrames
local applyScheduled = false

local bagFallbacks = {
    "MainMenuBarBackpackButton",
    "CharacterBag0Slot",
    "CharacterBag1Slot",
    "CharacterBag2Slot",
    "CharacterBag3Slot",
    "CharacterReagentBag0Slot",
}

local microFallbacks = {
    "CharacterMicroButton",
    "ProfessionMicroButton",
    "PlayerSpellsMicroButton",
    "AchievementMicroButton",
    "QuestLogMicroButton",
    "HousingMicroButton",
    "GuildMicroButton",
    "LFDMicroButton",
    "CollectionsMicroButton",
    "EJMicroButton",
    "StoreMicroButton",
    "MainMenuMicroButton",
}

local function DB()
    return RaimkUIDB.hud
end

local function IsForbiddenObject(frame)
    return frame ~= nil and not RUI.IsSafe(frame)
end

local function GetSafeAlpha(frame, fallback)
    if not frame or not frame.GetAlpha then return fallback end
    local ok, alpha = pcall(frame.GetAlpha, frame)
    if ok and type(alpha) == "number"
        and not RUI.IsSecret(alpha) then
        return alpha
    end
    return fallback
end

local function RememberAlpha(frame)
    if frame and originalAlpha[frame] == nil then
        originalAlpha[frame] = GetSafeAlpha(frame, 1)
    end
    if frame and originalMouse[frame] == nil and frame.IsMouseEnabled then
        local ok, enabled = pcall(frame.IsMouseEnabled, frame)
        if ok and not RUI.IsSecret(enabled) then
            originalMouse[frame] = enabled == true
        end
    end
end

local function SetFrameHidden(frame, hidden)
    if not frame or IsForbiddenObject(frame) then
        return
    end

    if not hidden and originalAlpha[frame] == nil then return end
    if hidden then RememberAlpha(frame) end
    local alpha = hidden and 0 or originalAlpha[frame]
    local currentAlpha = GetSafeAlpha(frame)
    if currentAlpha == nil or currentAlpha ~= alpha then
        pcall(frame.SetAlpha, frame, alpha)
    end

    if frame.EnableMouse and originalMouse[frame] ~= nil
        and (not InCombatLockdown or not InCombatLockdown()) then
        pcall(frame.EnableMouse, frame, not hidden and originalMouse[frame])
    end
    if not hidden then
        originalAlpha[frame] = nil
        originalMouse[frame] = nil
    end
end

local function HookFrame(frame)
    if not frame or hookedFrames[frame] then
        return
    end

    hookedFrames[frame] = true
    hooksecurefunc(frame, "SetAlpha", function(self)
        if changingAlpha[self] or IsForbiddenObject(self) then
            return
        end
        -- Do not start hiding in combat while mouse changes are deferred.
        -- Already-hidden frames can continue enforcing their existing alpha.
        if InCombatLockdown and InCombatLockdown() and originalAlpha[self] == nil then return end

        local shouldHide = false
        if frameGroups[self] == "bags" then
            shouldHide = DB().hideBags
        elseif frameGroups[self] == "micro" then
            shouldHide = DB().hideMicroMenu
        end

        if shouldHide then
            RememberAlpha(self)
            changingAlpha[self] = true
            pcall(self.SetAlpha, self, 0)
            if self.EnableMouse and originalMouse[self] ~= nil
                and (not InCombatLockdown or not InCombatLockdown()) then
                pcall(self.EnableMouse, self, false)
            end
            changingAlpha[self] = nil
        end
    end)
end

local function AddFrame(list, seen, frame, group)
    if not frame or seen[frame] or IsForbiddenObject(frame) then
        return
    end

    seen[frame] = true
    frameGroups[frame] = group
    HookFrame(frame)
    table.insert(list, frame)
end

local function AddChildren(list, seen, frame, group)
    if not frame or not frame.GetChildren or IsForbiddenObject(frame) then
        return
    end

    for _, child in ipairs({ frame:GetChildren() }) do
        AddFrame(list, seen, child, group)
    end
end

local function GetBagFrames()
    if bagFrames then
        return bagFrames
    end

    local frames, seen = {}, {}
    AddFrame(frames, seen, BagsBar, "bags")
    AddChildren(frames, seen, BagsBar, "bags")

    for _, name in ipairs(bagFallbacks) do
        AddFrame(frames, seen, _G[name], "bags")
    end

    bagFrames = frames
    return bagFrames
end

local function GetMicroFrames()
    if microFrames then
        return microFrames
    end

    local frames, seen = {}, {}
    AddFrame(frames, seen, MicroMenu, "micro")
    AddChildren(frames, seen, MicroMenu, "micro")

    for _, name in ipairs(microFallbacks) do
        AddFrame(frames, seen, _G[name], "micro")
    end

    microFrames = frames
    return microFrames
end

local function ApplyGroup(frames, hidden)
    for _, frame in ipairs(frames) do
        SetFrameHidden(frame, hidden)
    end
end

local function UpdateEventRegistration()
    if not eventFrame then
        return
    end

    if DB().hideBags then
        eventFrame:RegisterEvent("BAG_UPDATE_DELAYED")
    else
        eventFrame:UnregisterEvent("BAG_UPDATE_DELAYED")
    end
end

function module:Apply()
    UpdateEventRegistration()
    -- Mouse changes must wait together with the visibility transition.
    if InCombatLockdown and InCombatLockdown() then return end
    -- Nothing is looked up or hooked until one of the options is used.
    if DB().hideBags or bagFrames then ApplyGroup(GetBagFrames(), DB().hideBags) end
    if DB().hideMicroMenu or microFrames then ApplyGroup(GetMicroFrames(), DB().hideMicroMenu) end
end

function module:OnLogin()
    eventFrame = CreateFrame("Frame")
    eventFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
    eventFrame:RegisterEvent("PLAYER_REGEN_ENABLED")
    UpdateEventRegistration()
    eventFrame:SetScript("OnEvent", function()
        if applyScheduled then
            return
        end

        applyScheduled = true
        C_Timer.After(0.05, function()
            applyScheduled = false
            module:Apply()
        end)
    end)
end

RUI.RegisterModule("hud", module)
