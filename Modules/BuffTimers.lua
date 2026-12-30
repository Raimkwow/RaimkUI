local RUI = RaimkUI
-- Easier to read timers under your buffs, debuffs and external defensives: a thick outline
-- and the size you choose. Checked against Retail 12.1.7 (Blizzard_BuffFrame).
-- Only the font changes. In combat the game hides the remaining time from addons, so
-- Blizzard keeps writing the numbers and they look the same everywhere.
local module = {}

local FRAMES = { "BuffFrame", "DebuffFrame", "ExternalDefensivesFrame" }
local MIN_SIZE, MAX_SIZE = 8, 18
local originals = {} -- timer text -> Blizzard's font object
local size           -- nil while the option is off

local function Paint(text)
    local file = originals[text]:GetFont()
    text:SetFont(file or STANDARD_TEXT_FONT, size, "OUTLINE")
end

local function Take(text)
    originals[text] = text:GetFontObject() or GameFontNormalSmall
    -- Edit Mode's examples, and the clock itself in some languages, set the font again.
    hooksecurefunc(text, "SetFontObject", function(self)
        if size then Paint(self) end
    end)
end

function module:Apply()
    local db = RaimkUIDB.buffTimers
    local was = size
    size = db.enabled and math.max(MIN_SIZE, math.min(MAX_SIZE, tonumber(db.size) or 12)) or nil
    if not size and not was then return end
    for _, name in ipairs(FRAMES) do
        local buttons = RUI.IsSafe(_G[name]) and _G[name].auraFrames
        for _, button in ipairs(type(buttons) == "table" and buttons or {}) do
            -- Private auras are drawn by the game itself.
            local text = RUI.IsSafe(button) and not button.isAuraAnchor and button.Duration
            if RUI.IsSafe(text) and text.SetFontObject then
                if size then
                    if not originals[text] then Take(text) end
                    Paint(text)
                elseif originals[text] then
                    text:SetFontObject(originals[text])
                end
            end
        end
    end
end

RUI.RegisterModule("buffTimers", module)
