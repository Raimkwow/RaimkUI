local RUI = RaimkUI
-- Dark Mode for Blizzard's windows, bags, quest tracker and chat (the rest of Dark Mode
-- is in Appearance.lua). Names checked against Retail 12.1.7.
-- Borders and backgrounds are coloured once, the first time they are seen or when the
-- option changes. No timers, and nothing runs when a window opens.
local module = {}

local EDGES = { "TopLeftCorner", "TopRightCorner", "BottomLeftCorner", "BottomRightCorner",
    "TopEdge", "BottomEdge", "LeftEdge", "RightEdge" }
local STRIP = { "Left", "Middle", "Right" }
local TAB = { "Left", "Middle", "Right", "LeftActive", "MiddleActive", "RightActive" }
local HEADER = { "LeftBG", "CenterBG", "RightBG" }

-- The game loads many of these the first time they are opened.
local WINDOWS = {
    "CharacterFrame", "InspectFrame", "PlayerSpellsFrame", "HeroTalentsSelectionDialog",
    "FriendsFrame", "CommunitiesFrame", "PVEFrame", "EncounterJournal", "CollectionsJournal",
    "WorldMapFrame", "GossipFrame", "QuestFrame", "ItemTextFrame", "MerchantFrame", "TradeFrame",
    "LootFrame", "MailFrame", "OpenMailFrame", "AuctionHouseFrame", "ProfessionsBookFrame",
    "ProfessionsFrame", "ProfessionsCustomerOrdersFrame", "InspectRecipeFrame", "ClassTrainerFrame",
    "ItemSocketingFrame", "ItemUpgradeFrame", "ItemInteractionFrame", "GenericTraitFrame",
    "DelvesCompanionConfigurationFrame", "DelvesCompanionAbilityListFrame", "HousingDashboardFrame",
    "TransmogFrame", "DressUpFrame", "TabardFrame", "StableFrame", "TaxiFrame", "MacroFrame",
    "TimeManagerFrame", "CooldownViewerSettings", "AddonList", "SettingsPanel", "GameMenuFrame",
    "StaticPopup1", "StaticPopup2", "StaticPopup3", "StaticPopup4",
    "QuestLogPopupDetailFrame", "GuildRegistrarFrame", "PetitionFrame",
}
-- Their background is the parchment you read on: only the border goes dark.
local PARCHMENT = { QuestLogPopupDetailFrame = true, GuildRegistrarFrame = true, PetitionFrame = true }

local BAGS = { "ContainerFrame1", "ContainerFrame2", "ContainerFrame3", "ContainerFrame4",
    "ContainerFrame5", "ContainerFrame6", "ContainerFrame7", "ContainerFrameCombinedBags", "BankFrame" }

local TRACKERS = { "ObjectiveTrackerFrame", "CampaignQuestObjectiveTracker", "QuestObjectiveTracker",
    "WorldQuestObjectiveTracker", "BonusObjectiveTracker", "MonthlyActivitiesObjectiveTracker",
    "AchievementObjectiveTracker", "AdventureObjectiveTracker", "UIWidgetObjectiveTracker",
    "ScenarioObjectiveTracker", "InitiativeTasksObjectiveTracker", "ProfessionsRecipeTracker" }

local SLOTS = { "Head", "Neck", "Shoulder", "Back", "Chest", "Shirt", "Tabard", "Wrist", "Hands",
    "Waist", "Legs", "Feet", "Finger0", "Finger1", "Trinket0", "Trinket1", "MainHand", "SecondaryHand" }
local MODEL_BORDER = { "TopLeft", "TopRight", "BottomLeft", "BottomRight", "Left", "Right", "Top",
    "Bottom", "Bottom2" }

local WHITE = { 1, 1, 1, 1, false }
local GROUPS = { "windows", "bags", "quests", "chat" }

local textures = { windows = {}, bags = {}, quests = {}, chat = {} }
local soft = {}      -- texture -> true for backgrounds and false for borders
local original = {}  -- texture -> its colour before Dark Mode
local seen = {}      -- frame name -> true once its textures are known
local shades = {}    -- group -> intensity in use, nil while it is off
local missing = {}   -- group -> true while the game has not created all its frames
local events
local chatHooked = false

local function Add(list, texture, background)
    if RUI.IsSafe(texture) and soft[texture] == nil and texture.GetObjectType
        and texture:GetObjectType() == "Texture" then
        soft[texture] = background or false
        list[#list + 1] = texture
    end
end

local function AddPieces(list, frame, names)
    if not RUI.IsSafe(frame) then return end
    for _, name in ipairs(names) do Add(list, frame[name]) end
end

-- What every standard window has: border, background and the band under the title.
local function AddWindow(list, frame, parchment)
    AddPieces(list, frame.NineSlice, EDGES)
    AddPieces(list, frame.Border, EDGES)
    AddPieces(list, frame.Header, HEADER)
    Add(list, frame.TopTileStreaks)
    if not parchment then Add(list, frame.Bg, true) end
end

-- The tabs, inner boxes and small windows inside it.
local function AddInside(list, frame, depth)
    for _, child in ipairs({ frame:GetChildren() }) do
        if RUI.IsSafe(child) then
            if child.LeftActive and child.MiddleActive then
                AddPieces(list, child, TAB)
            elseif child.TopTileStreaks then
                AddWindow(list, child)
            elseif RUI.IsSafe(child.NineSlice)
                and (child.NineSlice.layoutType or child.layoutType) == "InsetFrameTemplate" then
                AddPieces(list, child.NineSlice, EDGES)
                Add(list, child.Bg, true)
            end
            if depth < 3 then AddInside(list, child, depth + 1) end
        end
    end
end

-- The metal around the character model and behind each equipment slot.
local function AddPaperDoll(list, border, slot)
    for _, side in ipairs(MODEL_BORDER) do Add(list, _G[border .. side]) end
    for _, name in ipairs(SLOTS) do Add(list, _G[slot .. name .. "SlotFrame"]) end
end

-- Returns true if the game has not created some of them yet.
local function FindFrames(list, names)
    local incomplete = false
    for _, name in ipairs(names) do
        local frame = _G[name]
        if name == "WorldMapFrame" and frame then frame = frame.BorderFrame end
        if not frame then
            incomplete = true
        elseif not seen[name] and RUI.IsSafe(frame) then
            seen[name] = true
            AddWindow(list, frame, PARCHMENT[name])
            AddInside(list, frame, 1)
            if name == "CharacterFrame" or name == "BankFrame" then Add(list, frame.Background, true) end
            if name == "CharacterFrame" then
                AddPaperDoll(list, "PaperDollInnerBorder", "Character")
            elseif name == "InspectFrame" then
                AddPaperDoll(list, "InspectModelFrameBorder", "Inspect")
            elseif name == "WorldMapFrame" then
                Add(list, frame.InsetBorderTop)
            elseif RUI.IsSafe(frame.BG) then -- pop-up questions
                Add(list, frame.BG.Top)
                Add(list, frame.BG.Bottom, true)
            end
        end
    end
    return incomplete
end

local find = {}

function find.windows(list)
    return FindFrames(list, WINDOWS)
end

function find.bags(list)
    local incomplete = FindFrames(list, BAGS)
    for _, name in ipairs(BAGS) do
        local money = RUI.IsSafe(_G[name]) and _G[name].MoneyFrame
        if RUI.IsSafe(money) then AddPieces(list, money.Border, STRIP) end
    end
    if RUI.IsSafe(BackpackTokenFrame) then AddPieces(list, BackpackTokenFrame.Border, STRIP) end
    AddPieces(list, BagItemSearchBox, STRIP)
    return incomplete
end

function find.quests(list)
    for _, name in ipairs(TRACKERS) do
        local header = RUI.IsSafe(_G[name]) and _G[name].Header
        if RUI.IsSafe(header) then Add(list, header.Background) end
    end
end

function find.chat(list)
    for _, name in ipairs(CHAT_FRAMES or {}) do
        AddPieces(list, _G[name .. "Tab"], STRIP)
        for _, side in ipairs({ "Left", "Mid", "Right" }) do Add(list, _G[name .. "EditBox" .. side]) end
    end
end

local function Paint(texture, intensity)
    if not RUI.IsSafe(texture) then return end
    local color = original[texture]
    if intensity then
        if not color then
            local r, g, b, a = texture:GetVertexColor()
            local gray = texture:IsDesaturated()
            if RUI.IsSecret(r) or RUI.IsSecret(gray) then return end
            color = (r == 1 and g == 1 and b == 1 and a == 1 and not gray) and WHITE or { r, g, b, a, gray }
            original[texture] = color
        end
        local shade = 1 - intensity * (soft[texture] and 0.45 or 0.78)
        texture:SetDesaturated(true)
        texture:SetVertexColor(color[1] * shade, color[2] * shade, color[3] * shade, color[4])
    elseif color then
        texture:SetDesaturated(color[5])
        texture:SetVertexColor(color[1], color[2], color[3], color[4])
        original[texture] = nil
    end
end

-- Looks for frames created since the last time and colours only those.
local function Update(group)
    if not shades[group] then return end
    local list = textures[group]
    local first = #list + 1
    missing[group] = find[group](list)
    for i = first, #list do Paint(list[i], shades[group]) end
end

local function WatchLoading()
    if (shades.windows and missing.windows) or (shades.bags and missing.bags) then
        events:RegisterEvent("ADDON_LOADED")
    else
        events:UnregisterEvent("ADDON_LOADED")
    end
end

-- Addons that already colour the quest tracker, or every window, keep doing it.
local function IsTaken(group)
    if C_AddOns.IsAddOnLoaded("ElvUI") then return true end
    local other = BetterBlizzFramesDB
    return group == "quests" and type(other) == "table" and other.darkModeUi and other.darkModeObjectiveFrame
end

function module:Apply()
    local db = RaimkUIDB.appearance
    local intensity = math.max(0, math.min(1, tonumber(db.intensity) or 0.65))
    for _, group in ipairs(GROUPS) do
        local shade = db.enabled and db[group] and not IsTaken(group) and intensity or nil
        if shades[group] ~= shade then
            shades[group] = shade
            for _, texture in ipairs(textures[group]) do Paint(texture, shade) end
            Update(group)
        end
    end
    WatchLoading()
    -- Whispers can open in a chat window of their own.
    if shades.chat and not chatHooked and FCF_OpenTemporaryWindow then
        chatHooked = true
        hooksecurefunc("FCF_OpenTemporaryWindow", function() Update("chat") end)
    end
end

function module:OnLogin()
    events = CreateFrame("Frame")
    events:SetScript("OnEvent", function(_, _, name)
        if name:sub(1, 9) ~= "Blizzard_" then return end
        Update("windows")
        Update("bags")
        WatchLoading()
    end)
end

RUI.RegisterModule("windows", module)
