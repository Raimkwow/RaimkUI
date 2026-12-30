local RUI = RaimkUI
-- Profiles: named sets of options shared by all your characters. Each character remembers
-- the one it uses; "Default" is for those that have not chosen.
-- The modules always read the options in RaimkUIDB. A profile is copied into them at login
-- or when you switch, and copied back before a switch and at logout. Nothing is stored
-- until you create the first profile.
-- Loaded before the modules, so their options are ready when they start.
local module = {}
RUI.Profiles = module

local DEFAULT = "Default"
local MAX_PROFILES = 20
-- The graphics preset changes the game's own settings, which every character shares.
local SHARED = { graphicsProfile = true }

local active = DEFAULT
local character -- "Name - Realm"

-- Copies the options RaimkUI knows; anything missing or of another type takes its default.
-- The target tables are kept, because the options window holds on to them.
local function CopySection(defaults, source, target)
    if type(source) ~= "table" then source = defaults end
    for key, default in pairs(defaults) do
        if type(default) == "table" then
            if type(target[key]) ~= "table" then target[key] = {} end
            CopySection(default, source[key], target[key])
        elseif not SHARED[key] then
            local value = source[key]
            if type(value) ~= type(default) then value = default end
            target[key] = value
        end
    end
end

local function CopyOptions(source, target)
    for section, defaults in pairs(RUI.defaults) do
        if type(defaults) == "table" then
            if type(target[section]) ~= "table" then target[section] = {} end
            CopySection(defaults, source[section], target[section])
        end
    end
end

local function Exists(name)
    local profiles = RaimkUIDB.profiles
    return type(profiles) == "table" and type(profiles[name]) == "table"
end

local function Save()
    if type(RaimkUIDB.profiles) ~= "table" then return end
    local profile = {}
    CopyOptions(RaimkUIDB, profile)
    RaimkUIDB.profiles[active] = profile
end

-- Same name with other capitals counts as the same profile.
local function Find(name)
    for _, existing in ipairs(module:GetNames()) do
        if strlower(existing) == strlower(name) then return existing end
    end
end

function module:GetActive()
    return active
end

function module:GetCharacter()
    return character
end

-- "Default" first, the rest in alphabetical order.
function module:GetNames()
    local names = {}
    for name, profile in pairs(type(RaimkUIDB.profiles) == "table" and RaimkUIDB.profiles or {}) do
        if type(name) == "string" and type(profile) == "table" and name ~= DEFAULT then names[#names + 1] = name end
    end
    table.sort(names, function(a, b) return strlower(a) < strlower(b) end)
    table.insert(names, 1, DEFAULT)
    return names
end

-- How many characters chose it. Those using "Default" are not listed anywhere.
function module:CountCharacters(name)
    local count = 0
    for _, choice in pairs(type(RaimkUIDB.profileKeys) == "table" and RaimkUIDB.profileKeys or {}) do
        if choice == name then count = count + 1 end
    end
    return count
end

-- The functions below return false and the reason when they cannot be done.
function module:Use(name)
    if name == active then return true end
    if name ~= DEFAULT and not Exists(name) then return false, "That profile no longer exists." end
    if InCombatLockdown() then return false, "Profiles can be changed when combat ends." end
    Save()
    active = name
    if character then
        if type(RaimkUIDB.profileKeys) ~= "table" then RaimkUIDB.profileKeys = {} end
        RaimkUIDB.profileKeys[character] = name ~= DEFAULT and name or nil
    end
    CopyOptions(Exists(name) and RaimkUIDB.profiles[name] or RUI.defaults, RaimkUIDB)
    RUI.ApplyAll()
    return true
end

-- Starts as a copy of the current options, and this character begins to use it.
function module:Create(text)
    local name = strtrim((text or ""):gsub("|", ""))
    if name == "" then return false, "Type a name first." end
    local existing = Find(name)
    if existing then return false, "\"" .. existing .. "\" already exists." end
    if #self:GetNames() >= MAX_PROFILES then return false, "You can keep up to " .. MAX_PROFILES .. " profiles." end
    if InCombatLockdown() then return false, "Profiles can be changed when combat ends." end
    if type(RaimkUIDB.profiles) ~= "table" then RaimkUIDB.profiles = {} end
    Save()
    RaimkUIDB.profiles[name] = {}
    CopyOptions(RaimkUIDB, RaimkUIDB.profiles[name])
    return self:Use(name)
end

-- Characters that used it go back to "Default".
function module:Delete(name)
    if name == DEFAULT or name == active or not Exists(name) then return false, "That profile is in use." end
    RaimkUIDB.profiles[name] = nil
    for key, choice in pairs(type(RaimkUIDB.profileKeys) == "table" and RaimkUIDB.profileKeys or {}) do
        if choice == name then RaimkUIDB.profileKeys[key] = nil end
    end
    if #self:GetNames() == 1 then RaimkUIDB.profiles, RaimkUIDB.profileKeys = nil, nil end
    return true
end

-- Puts every option of the profile in use back to its default.
function module:Reset()
    if InCombatLockdown() then return false, "Profiles can be changed when combat ends." end
    CopyOptions(RUI.defaults, RaimkUIDB)
    RUI.ApplyAll()
    return true
end

function module:OnLogin()
    local name, realm = UnitName("player"), GetRealmName()
    if name and realm and not RUI.IsSecret(name) and not RUI.IsSecret(realm) then
        character = name .. " - " .. realm
    end
    local choice = character and type(RaimkUIDB.profileKeys) == "table" and RaimkUIDB.profileKeys[character]
    if choice and Exists(choice) then active = choice end
    if Exists(active) then CopyOptions(RaimkUIDB.profiles[active], RaimkUIDB) end
    local events = CreateFrame("Frame")
    events:RegisterEvent("PLAYER_LOGOUT")
    events:SetScript("OnEvent", Save)
end

RUI.RegisterModule("profiles", module)
