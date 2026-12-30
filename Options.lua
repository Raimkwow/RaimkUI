local RUI = RaimkUI
-- RaimkUI options window. Dark slate surfaces, Blizzard's title gold and the addon's
-- blue as the only accent. The widget kit comes from RaimkUIForever.
-- Each page opens with its icon, title and a count of what is switched on. Settings read
-- as one list per card. A card can carry its own switch: while off, it folds to its header.

local MEDIA = "Interface\\AddOns\\RaimkUI\\media\\"
local C = {
    background = { 0.035, 0.040, 0.050, 0.98 }, surface = { 0.055, 0.062, 0.076, 1 },
    card = { 0.078, 0.088, 0.106, 1 }, cardOff = { 0.066, 0.074, 0.090, 1 },
    border = { 0.20, 0.225, 0.265, 1 }, line = { 0.135, 0.152, 0.182, 1 }, hairline = { 0.115, 0.130, 0.156, 1 },
    accent = { 0.10, 0.70, 0.96, 1 }, selected = { 0.070, 0.150, 0.205, 1 },
    title = { 1, 0.82, 0, 1 }, text = { 0.92, 0.94, 0.97, 1 }, muted = { 0.60, 0.65, 0.72, 1 }, faint = { 0.43, 0.47, 0.54, 1 },
    hover = { 1, 1, 1, 0.04 }, track = { 0.19, 0.215, 0.255, 1 }, trackOff = { 0.12, 0.135, 0.16, 1 },
    knobOff = { 0.60, 0.64, 0.70, 1 }, knobIdle = { 0.32, 0.35, 0.40, 1 }, veil = { 0.078, 0.088, 0.106, 0.64 },
    warn = { 1, 0.60, 0.25, 1 },
}
local Secret = RUI.IsSecret
local warned = false
local CLEAR = { 0, 0, 0, 0 }
local PANEL_W, PANEL_H = 1000, 740
local CONTENT_W = 728          -- content area
local BODY_W = 660             -- scroll child width (content minus padding and scrollbar gutter)
local ITEM_W = BODY_W - 24     -- one setting line inside a card
local PAD = 26                 -- left edge of every text inside a card
local CARD_GAP = 14
local panel, footerStatus
local pages, navButtons, refreshers, refreshing = {}, {}, {}, false
local building                 -- page being built: switches register on it for the "on" count
local currentPage              -- page on screen

------------------------------------------------------------------------------
-- Primitives
------------------------------------------------------------------------------
local function Paint(texture, color) texture:SetColorTexture(color[1], color[2], color[3], color[4] or 1) end
local function Text(parent, value, font, color, width)
    local text = parent:CreateFontString(nil, "OVERLAY", font or "GameFontHighlight")
    text:SetJustifyH("LEFT"); text:SetText(value or "")
    local c = color or C.text
    text:SetTextColor(c[1], c[2], c[3], c[4] or 1)
    if width then text:SetWidth(width); text:SetWordWrap(true) end
    return text
end
local function Tint(text, c) text:SetTextColor(c[1], c[2], c[3], c[4] or 1) end
-- Height of a wrapped string: the client measures it; if it cannot yet, estimate from
-- its length (about 5.2 px per character at the small sizes, 13 px per line).
local function TextHeight(text, value, width, lineHeight)
    local ok, height = pcall(text.GetStringHeight, text)
    height = ok and not Secret(height) and tonumber(height) or nil
    if height and height > 1 then return height end
    local lines = 0
    for line in string.gmatch((value or "") .. "\n", "([^\n]*)\n") do
        lines = lines + math.max(1, math.ceil(string.len(line) * 5.2 / width))
    end
    return math.max(1, lines) * (lineHeight or 13)
end
-- Larger heading than the stock fonts offer; kept as is if the client refuses.
local function Grow(text, factor)
    pcall(function()
        local font, size, flags = text:GetFont()
        if font and size then text:SetFont(font, size * factor, flags) end
    end)
end
local function Disc(parent, layer, sublevel, size, color)
    local disc = parent:CreateTexture(nil, layer, nil, sublevel)
    disc:SetTexture(MEDIA .. "ui-disc.tga"); disc:SetSize(size, size)
    disc:SetVertexColor(color[1], color[2], color[3], color[4] or 1)
    return disc
end
-- Three solid strips and four quarter discs keep a constant corner radius at any size.
-- The seven pieces are made with the first visible colour: most surfaces are hover or selection
-- highlights that stay clear, and all of them together were a third of the panel's textures.
local function BuildSurface(surface, frame, inset, radius, sublevel)
    surface.pieces = {}
    local function Piece()
        local texture = frame:CreateTexture(nil, "BACKGROUND", nil, sublevel)
        surface.pieces[#surface.pieces + 1] = texture
        return texture
    end
    local center = Piece()
    center:SetPoint("TOPLEFT", frame, "TOPLEFT", inset + radius, -inset)
    center:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -inset - radius, inset)
    local left, right = Piece(), Piece()
    left:SetPoint("TOPLEFT", frame, "TOPLEFT", inset, -inset - radius)
    left:SetPoint("BOTTOMRIGHT", frame, "BOTTOMLEFT", inset + radius, inset + radius)
    right:SetPoint("TOPLEFT", frame, "TOPRIGHT", -inset - radius, -inset - radius)
    right:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -inset, inset + radius)
    for _, corner in ipairs({
        { "TOPLEFT", inset, -inset, 0, 0.5, 0, 0.5 }, { "TOPRIGHT", -inset, -inset, 0.5, 1, 0, 0.5 },
        { "BOTTOMLEFT", inset, inset, 0, 0.5, 0.5, 1 }, { "BOTTOMRIGHT", -inset, inset, 0.5, 1, 0.5, 1 },
    }) do
        local texture = Piece()
        texture:SetPoint(corner[1], frame, corner[1], corner[2], corner[3])
        texture:SetSize(radius, radius)
        texture:SetTexture(MEDIA .. "ui-disc.tga")
        texture:SetTexCoord(corner[4], corner[5], corner[6], corner[7])
    end
end
local function RoundedSurface(frame, inset, radius, sublevel)
    local surface = {}
    function surface:SetColor(color)
        if self.color == color then return end
        self.color = color
        if not self.pieces then
            if color[4] == 0 then return end
            BuildSurface(self, frame, inset, radius, sublevel)
        end
        for i, texture in ipairs(self.pieces) do
            if i <= 3 then Paint(texture, color)
            else texture:SetVertexColor(color[1], color[2], color[3], color[4] or 1) end
        end
    end
    return surface
end
local function Skin(frame, background, border, radius)
    radius = radius or 8
    frame.edge = RoundedSurface(frame, 0, radius, -7)
    frame.fill = RoundedSurface(frame, 1, radius - 1, -6)
    frame.edge:SetColor(border or C.border)
    frame.fill:SetColor(background or C.card)
end
local function RunRefreshers(list)
    for _, refresh in ipairs(list) do
        -- A failing refresher must not leave `refreshing` stuck (sliders would stop responding).
        local ok, err = pcall(refresh)
        if not ok and not warned then warned = true; RUI.Print("options refresh failed: " .. tostring(err):sub(1, 200)) end
    end
end
-- Only the page on screen is brought up to date, plus the counts in the menu; the others
-- refresh when they are opened (ShowPage).
local function Refresh()
    refreshing = true
    if currentPage then RunRefreshers(currentPage.refreshers) end
    RunRefreshers(refreshers)
    refreshing = false
end
local function OnRefresh(fn)
    local list = building and building.refreshers or refreshers
    list[#list + 1] = fn
end
-- Unavailable controls are dimmed by a veil in the card colour on top, never by frame
-- alpha: the controls are stacked opaque pieces (edge under fill, pill ends over the
-- middle) and at partial alpha those pieces showed through each other, so switches
-- looked stuck halfway. The veil also takes the mouse, so nothing under it can be used.
-- Made the first time the control is dimmed: most never are.
local function Veil(frame)
    local veil
    return function(dimmed)
        if not veil then
            if not dimmed then return end
            veil = CreateFrame("Frame", nil, frame)
            veil:SetAllPoints(frame)
            veil:SetFrameLevel((frame:GetFrameLevel() or 0) + 8)
            local fill = veil:CreateTexture(nil, "OVERLAY", nil, 7)
            fill:SetAllPoints(veil); Paint(fill, C.veil)
            veil:EnableMouse(true)
        end
        veil:SetShown(dimmed and true or false)
    end
end
local function Setting(db, key)
    return function() return db[key] == true end,
        function(value) db[key] = value and true or false; RUI.ApplyAll() end
end
local function Whole(value) return string.format("%d", value) end
local function TwoPlaces(value) return string.format("%.2f", value) end
-- Each page counts its switches that are on and usable, for its header and the menu.
-- A switch inside a folded card does nothing right now, so it is not counted.
local function CountSwitch(get, enabled)
    if building then building.switches[#building.switches + 1] = { get = get, enabled = enabled, card = building.card } end
end

------------------------------------------------------------------------------
-- Controls
------------------------------------------------------------------------------
-- Pill switch; the whole row is the click target.
local function Switch(parent)
    local switch = CreateFrame("Frame", nil, parent)
    switch:SetSize(36, 20)
    local left = Disc(switch, "ARTWORK", 0, 20, C.track); left:SetPoint("LEFT")
    local right = Disc(switch, "ARTWORK", 0, 20, C.track); right:SetPoint("RIGHT")
    local mid = switch:CreateTexture(nil, "ARTWORK", nil, 0)
    mid:SetPoint("TOPLEFT", 10, 0); mid:SetPoint("BOTTOMRIGHT", -10, 0)
    local knob = Disc(switch, "ARTWORK", 2, 14, C.knobOff)
    -- unavailable: the option has no effect right now (e.g. Native Forever frames), so the
    -- switch shows off and grey; the saved choice is kept and returns with its parent.
    function switch:SetValue(on, hovered, unavailable)
        if unavailable then on = false end
        local track = on and C.accent or (unavailable and C.trackOff or C.track)
        left:SetVertexColor(track[1], track[2], track[3], 1); right:SetVertexColor(track[1], track[2], track[3], 1)
        Paint(mid, track)
        local k = unavailable and C.knobIdle or (on and C.text or (hovered and C.text or C.knobOff))
        knob:SetVertexColor(k[1], k[2], k[3], 1)
        knob:ClearAllPoints(); knob:SetPoint("LEFT", switch, "LEFT", on and 19 or 3, 0)
    end
    return switch
end
local function Radio(parent)
    local radio = CreateFrame("Frame", nil, parent)
    radio:SetSize(18, 18)
    local ring = Disc(radio, "ARTWORK", 0, 18, C.track); ring:SetPoint("CENTER")
    local hole = Disc(radio, "ARTWORK", 1, 12, C.card); hole:SetPoint("CENTER")
    local dot = Disc(radio, "ARTWORK", 2, 8, C.accent); dot:SetPoint("CENTER")
    function radio:SetValue(on, hovered, unavailable)
        local c = unavailable and C.track or ((on or hovered) and C.accent or C.track)
        ring:SetVertexColor(c[1], c[2], c[3], 1)
        local d = unavailable and C.knobIdle or C.accent
        dot:SetVertexColor(d[1], d[2], d[3], 1)
        dot:SetShown(on)
    end
    return radio
end
-- One setting line: label and description on the left, switch or radio on the right.
-- spec = { label, desc, get(), set(value), status() -> text, enabled() -> bool, radio = bool }
local function Row(parent, spec, width)
    local row = CreateFrame("Button", nil, parent)
    local hover = RoundedSurface(row, 0, 6, -4); hover:SetColor(CLEAR)
    local control = spec.radio and Radio(row) or Switch(row)
    local textWidth = width - 84
    local label = Text(row, spec.label, "GameFontHighlight", C.text, textWidth)
    local desc = Text(row, spec.desc, "GameFontHighlightSmall", C.muted, textWidth)
    local status
    if spec.radio then
        -- Radio lists read left to right: the dot first, then the choice.
        control:SetPoint("TOPLEFT", row, "TOPLEFT", 14, -13)
        label:SetPoint("TOPLEFT", 46, -12)
    else
        label:SetPoint("TOPLEFT", 14, -12)
    end
    desc:SetPoint("TOPLEFT", label, "BOTTOMLEFT", 0, -4)
    local height = 12 + TextHeight(label, spec.label, textWidth, 14) + 4
        + ((spec.desc and spec.desc ~= "") and TextHeight(desc, spec.desc, textWidth) or 0) + 12
    if spec.status then
        status = Text(row, "", "GameFontHighlightSmall", C.accent, textWidth)
        status:SetPoint("TOPLEFT", desc, "BOTTOMLEFT", 0, -5)
        height = height + 18
    end
    height = math.max(spec.radio and 46 or 50, math.floor(height + 0.5))
    row:SetSize(width, height)
    if not spec.radio then control:SetPoint("RIGHT", row, "RIGHT", -14, 0) end
    local hovered = false
    local dim = Veil(row)
    local function Update()
        local enabled = not spec.enabled or spec.enabled()
        row.enabledState = enabled
        dim(not enabled)
        if not enabled then hovered = false end
        local on = spec.get() and true or false
        control:SetValue(on, hovered and enabled, not enabled)
        hover:SetColor((hovered and enabled) and C.hover or CLEAR)
        if status then status:SetText(spec.status() or "") end
    end
    row:SetScript("OnEnter", function() hovered = true; Update() end)
    row:SetScript("OnLeave", function() hovered = false; Update() end)
    row:SetScript("OnClick", function()
        if not row.enabledState then return end
        spec.set(not spec.get())
        Refresh()
    end)
    OnRefresh(Update)
    if not spec.radio then CountSwitch(spec.get, spec.enabled) end
    row.Update, row.rowHeight = Update, height
    return row
end
local function ActionButton(parent, label, width, callback, primary)
    local button = CreateFrame("Button", nil, parent)
    button:SetSize(width, 32)
    Skin(button, primary and C.selected or C.surface, primary and C.accent or C.border, 6)
    local text = Text(button, label, "GameFontHighlight", C.text)
    text:SetPoint("CENTER"); text:SetJustifyH("CENTER")
    button.label = text
    button:SetScript("OnClick", callback)
    button:SetScript("OnEnter", function(self)
        self.edge:SetColor(C.accent); self.fill:SetColor(C.selected); text:SetTextColor(1, 1, 1, 1)
    end)
    button:SetScript("OnLeave", function(self)
        self.edge:SetColor(primary and C.accent or C.border); self.fill:SetColor(primary and C.selected or C.surface)
        Tint(text, C.text)
    end)
    return button
end
-- Segmented choice: options = { {label, value}, ... }, get() -> value, set(value).
-- The chosen segment is filled and outlined in the accent colour, so the current value reads at a glance.
local function Segmented(parent, width, options, get, set, enabled, noVeil)
    local control = CreateFrame("Frame", nil, parent)
    control:SetSize(width, 36)
    Skin(control, C.surface, C.border, 8)
    local segmentWidth = (width - 8) / #options
    local segments = {}
    for i, option in ipairs(options) do
        local segment = CreateFrame("Button", nil, control)
        segment:SetSize(segmentWidth, 28)
        segment:SetPoint("TOPLEFT", control, "TOPLEFT", 4 + (i - 1) * segmentWidth, -4)
        local edge = RoundedSurface(segment, 0, 6, -3)
        local fill = RoundedSurface(segment, 1, 5, -2)
        local label = Text(segment, option[1], "GameFontHighlight", C.muted)
        label:SetPoint("CENTER"); label:SetJustifyH("CENTER")
        segment.paint = function(hovered)
            local selected = get() == option[2]
            edge:SetColor(selected and C.accent or CLEAR)
            fill:SetColor(selected and C.selected or (hovered and C.hover or CLEAR))
            Tint(label, (selected or hovered) and C.text or C.muted)
        end
        segment:SetScript("OnEnter", function() segment.paint(true) end)
        segment:SetScript("OnLeave", function() segment.paint(false) end)
        segment:SetScript("OnClick", function()
            if enabled and not enabled() then return end
            set(option[2]); Refresh()
        end)
        segments[i] = segment
    end
    local dim = not noVeil and Veil(control)
    OnRefresh(function()
        for _, segment in ipairs(segments) do segment.paint(false) end
        if dim then dim(enabled and not enabled()) end
    end)
    return control
end
-- spec = { label, desc, min, max, step, get(), set(value), format(value) -> text, apply(), live }
-- Drag, or type an exact value and press Enter.
local function SliderControl(parent, width, spec)
    local holder = CreateFrame("Frame", nil, parent)
    local label = Text(holder, spec.label, "GameFontHighlight", C.text)
    label:SetPoint("TOPLEFT", 14, -12)
    local top = 40
    if spec.desc then
        local desc = Text(holder, spec.desc, "GameFontHighlightSmall", C.muted, width - 110)
        desc:SetPoint("TOPLEFT", label, "BOTTOMLEFT", 0, -4)
        top = top + 4 + TextHeight(desc, spec.desc, width - 110)
    end
    holder:SetSize(width, top + 30)
    local input = CreateFrame("EditBox", nil, holder)
    input:SetSize(62, 24); input:SetPoint("TOPRIGHT", -14, -8)
    Skin(input, C.background, C.border, 5)
    input:SetFontObject("GameFontHighlight"); input:SetJustifyH("CENTER"); input:SetAutoFocus(false)
    input:SetTextColor(C.accent[1], C.accent[2], C.accent[3], 1)
    local slider = CreateFrame("Slider", nil, holder)
    slider:SetPoint("TOPLEFT", 14, -top); slider:SetPoint("TOPRIGHT", -14, -top); slider:SetHeight(18)
    slider:SetOrientation("HORIZONTAL"); slider:EnableMouse(true)
    slider:SetMinMaxValues(spec.min, spec.max); slider:SetValueStep(spec.step); slider:SetObeyStepOnDrag(true)
    local track = slider:CreateTexture(nil, "BACKGROUND")
    track:SetPoint("LEFT", 0, 0); track:SetPoint("RIGHT", 0, 0); track:SetHeight(4); Paint(track, C.track)
    local thumb = Disc(slider, "OVERLAY", 2, 14, C.text)
    slider:SetThumbTexture(thumb)
    local ring = Disc(slider, "OVERLAY", 1, 20, C.accent)
    ring:SetPoint("CENTER", thumb, "CENTER", 0, 0)
    local fill = slider:CreateTexture(nil, "ARTWORK")
    fill:SetPoint("LEFT", track, "LEFT", 0, 0); fill:SetPoint("RIGHT", thumb, "CENTER", 0, 0)
    fill:SetHeight(4); Paint(fill, C.accent)
    local format = spec.format or Whole
    local function Snap(value)
        value = math.floor(value / spec.step + 0.5) * spec.step
        return math.max(spec.min, math.min(spec.max, math.floor(value * 1000 + 0.5) / 1000))
    end
    local function Show(value) input:SetText(format(value)); input:SetCursorPosition(0) end
    OnRefresh(function()
        local current = spec.get()
        slider:SetValue(current)
        if not input:HasFocus() then Show(current) end
    end)
    -- Dragging fires on every step; the game is updated at most every 0.1 s.
    local queued = false
    local function Commit()
        queued = false
        if spec.apply then spec.apply() else RUI.ApplyAll() end
    end
    slider:SetScript("OnValueChanged", function(_, value)
        if refreshing then return end
        value = Snap(value)
        spec.set(value); Show(value)
        if spec.live then Commit()
        elseif not queued then queued = true; C_Timer.After(0.1, Commit) end
    end)
    input:SetScript("OnEditFocusGained", function(self) self.edge:SetColor(C.accent); self:HighlightText() end)
    input:SetScript("OnEditFocusLost", function(self)
        self.edge:SetColor(C.border); self:HighlightText(0, 0); Show(spec.get())
    end)
    input:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    input:SetScript("OnEnterPressed", function(self)
        local value = tonumber((self:GetText():gsub("%%", ""):gsub(",", ".")))
        if value then spec.set(Snap(value)) end
        self:ClearFocus()
        if value then Commit(); Refresh() end
    end)
    return holder
end
-- Card header switch: the whole card is on or off; off folds the card to its header.
local function HeaderToggle(parent, toggle)
    local button = CreateFrame("Button", nil, parent)
    button:SetSize(92, 30)
    local switch = Switch(button); switch:SetPoint("RIGHT", -4, 0)
    local state = Text(button, "", "GameFontHighlightSmall", C.faint)
    state:SetPoint("RIGHT", switch, "LEFT", -10, 0); state:SetJustifyH("RIGHT")
    local hovered = false
    local function Update()
        local on = toggle.get() and true or false
        switch:SetValue(on, hovered)
        state:SetText(on and "ON" or "OFF")
        Tint(state, on and C.accent or (hovered and C.text or C.faint))
    end
    button:SetScript("OnEnter", function() hovered = true; Update() end)
    button:SetScript("OnLeave", function() hovered = false; Update() end)
    button:SetScript("OnClick", function() toggle.set(not toggle.get()); Refresh() end)
    OnRefresh(Update)
    CountSwitch(toggle.get)
    return button
end

------------------------------------------------------------------------------
-- Page and card layout
------------------------------------------------------------------------------
-- Cards are stacked by their own heights on every refresh, so a card that folds or
-- grows (profile and character lists) moves the ones below it.
local Page = {}
Page.__index = Page
local Card = {}
Card.__index = Card
-- options = { toggle = { get, set } , requires = fn, requiresText = text }
function Page:Card(title, note, options)
    options = options or {}
    local card = setmetatable({ page = self, y = 0, items = 0, toggle = options.toggle,
        requires = options.requires, requiresText = options.requiresText }, Card)
    local frame = CreateFrame("Frame", nil, self.body)
    frame:SetWidth(BODY_W)
    Skin(frame, C.card, C.line, 10)
    card.frame = frame
    self.card = card
    local titleWidth = BODY_W - PAD * 2 - (options.toggle and 100 or 0)
    local pip = frame:CreateTexture(nil, "ARTWORK")
    pip:SetSize(3, 14); pip:SetPoint("TOPLEFT", frame, "TOPLEFT", 14, -21); Paint(pip, C.accent)
    card.pip = pip
    local heading = Text(frame, title, "GameFontNormal", C.text, titleWidth)
    heading:SetPoint("TOPLEFT", PAD, -20)
    card.heading = heading
    local top = 20 + TextHeight(heading, title, titleWidth, 15)
    if note then
        local text = Text(frame, note, "GameFontHighlightSmall", C.muted, titleWidth)
        text:SetPoint("TOPLEFT", heading, "BOTTOMLEFT", 0, -6)
        card.noteText = text
        top = top + 6 + TextHeight(text, note, titleWidth)
    end
    card.headerHeight = math.floor(top + 18 + 0.5)
    if options.toggle then
        local toggle = HeaderToggle(frame, options.toggle)
        toggle:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -14, -14)
    end
    if options.requires then
        local lock = Text(frame, options.requiresText or "", "GameFontHighlightSmall", C.warn, titleWidth)
        lock:SetPoint("TOPLEFT", frame, "TOPLEFT", PAD, -card.headerHeight + 10)
        card.lock = lock
    end
    -- Everything below the header lives in the body, which folds away as one piece.
    local body = CreateFrame("Frame", nil, frame)
    body:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, -card.headerHeight + 6)
    body:SetWidth(BODY_W)
    card.body = body
    self.cards[#self.cards + 1] = card
    return card
end
-- A hairline between two settings of the same card.
function Card:Separate()
    if self.items > 0 then
        local line = self.body:CreateTexture(nil, "ARTWORK")
        line:SetPoint("TOPLEFT", self.body, "TOPLEFT", PAD, -self.y)
        line:SetPoint("TOPRIGHT", self.body, "TOPRIGHT", -PAD, -self.y)
        line:SetHeight(1); Paint(line, C.hairline)
    end
    self.items = self.items + 1
end
-- Option rows, one per line. (A second argument from older layouts is ignored.)
function Card:Rows(specs)
    local rows = {}
    for _, spec in ipairs(specs) do
        self:Separate()
        local row = Row(self.body, spec, ITEM_W)
        row:SetPoint("TOPLEFT", self.body, "TOPLEFT", 12, -self.y)
        self.y = self.y + row.rowHeight
        rows[#rows + 1] = row
    end
    return rows
end
function Card:Add(control, height, x)
    control:SetPoint("TOPLEFT", self.body, "TOPLEFT", x or 12, -self.y)
    self.y = self.y + height
    return control
end
-- A labelled segmented choice. Short choices sit on the right of their label, like a
-- switch; long ones take the full width under it.
-- spec = { label, desc, options, get, set, enabled }
function Card:Choice(spec)
    self:Separate()
    local holder = CreateFrame("Frame", nil, self.body)
    local segment = 64
    for _, option in ipairs(spec.options) do segment = math.max(segment, string.len(option[1]) * 7 + 30) end
    local inlineWidth = segment * #spec.options + 8
    local inline = inlineWidth <= 340
    local textWidth = inline and (ITEM_W - inlineWidth - 44) or (ITEM_W - 28)
    local label = Text(holder, spec.label, "GameFontHighlight", C.text, textWidth)
    local textHeight = TextHeight(label, spec.label, textWidth, 14)
    local desc
    if spec.desc then
        desc = Text(holder, spec.desc, "GameFontHighlightSmall", C.muted, textWidth)
        desc:SetPoint("TOPLEFT", label, "BOTTOMLEFT", 0, -4)
        textHeight = textHeight + 4 + TextHeight(desc, spec.desc, textWidth)
    end
    local control
    local height
    if inline then
        height = math.max(56, math.floor(textHeight + 24 + 0.5))
        control = Segmented(holder, inlineWidth, spec.options, spec.get, spec.set, spec.enabled, true)
        control:SetPoint("RIGHT", holder, "RIGHT", -14, 0)
        label:SetPoint("TOPLEFT", 14, -math.floor((height - textHeight) / 2 + 0.5))
    else
        label:SetPoint("TOPLEFT", 14, -12)
        control = Segmented(holder, ITEM_W - 28, spec.options, spec.get, spec.set, spec.enabled, true)
        control:SetPoint("TOPLEFT", holder, "TOPLEFT", 14, -(12 + textHeight + 10))
        height = math.floor(12 + textHeight + 10 + 36 + 14 + 0.5)
    end
    holder:SetSize(ITEM_W, height)
    local dim = Veil(holder)
    OnRefresh(function() dim(spec.enabled and not spec.enabled()) end)
    self:Add(holder, height)
    return holder
end
function Card:Slider(spec)
    self:Separate()
    local control = SliderControl(self.body, ITEM_W, spec)
    return self:Add(control, control:GetHeight())
end
function Card:Buttons(list)
    local x, buttons = PAD, {}
    for _, entry in ipairs(list) do
        local button = ActionButton(self.body, entry[1], entry[3] or 200, entry[2], entry.primary)
        button:SetPoint("TOPLEFT", self.body, "TOPLEFT", x, -(self.y + 8))
        x = x + (entry[3] or 200) + 10
        buttons[#buttons + 1] = button
    end
    self.y = self.y + 48
    return buttons
end
-- A footnote: small text behind a thin rule, kept apart from the settings.
function Card:Note(value, color)
    local width = BODY_W - PAD * 2 - 12
    local text = Text(self.body, value, "GameFontHighlightSmall", color or C.faint, width)
    text:SetPoint("TOPLEFT", self.body, "TOPLEFT", PAD + 12, -(self.y + 8))
    local rule = self.body:CreateTexture(nil, "ARTWORK")
    rule:SetPoint("TOPLEFT", text, "TOPLEFT", -12, 1); rule:SetPoint("BOTTOMLEFT", text, "BOTTOMLEFT", -12, -1)
    rule:SetWidth(2); Paint(rule, C.line)
    -- Notes filled in later (status, feedback) show their rule only with text.
    if value == "" then self.page.rules[rule] = text end
    -- Notes whose text changes later keep room for two lines.
    local height = value == "" and 26 or TextHeight(text, value, width)
    self.y = self.y + 8 + math.max(13, height) + 6
    return text
end
function Card:Done() end
function Card:IsOpen()
    if self.requires and not self.requires() then return false end
    return not self.toggle or self.toggle.get() and true or false
end
-- Open, folded (switched off) or waiting for another option.
function Card:Update()
    local waiting = self.requires and not self.requires()
    local open = self:IsOpen()
    self.body:SetShown(open)
    if self.lock then self.lock:SetShown(waiting and true or false) end
    self.body:SetHeight(math.max(1, self.y))
    local height = self.headerHeight + (open and (self.y + 10) or (waiting and 18 or 0))
    self.frame:SetHeight(height)
    -- A folded card sits back a little; an open one gets the accent pip.
    self.frame.fill:SetColor(open and C.card or C.cardOff)
    Paint(self.pip, open and C.accent or C.line)
    return height
end
-- A size the game may hide (right after a loading screen) counts as unknown.
local function Num(value) return not Secret(value) and tonumber(value) or nil end
local function UpdateScrollbar(page)
    local view = Num(page.scroll:GetHeight()) or 0
    local range = Num(page.scroll:GetVerticalScrollRange()) or 0
    if range <= 1 or view <= 0 then page.bar:Hide(); page.thumb:Hide(); return end
    page.bar:Show(); page.thumb:Show()
    local trackHeight = view - 16
    local thumbHeight = math.max(36, trackHeight * view / (view + range))
    local offset = (trackHeight - thumbHeight) * ((Num(page.scroll:GetVerticalScroll()) or 0) / range)
    page.thumb:SetHeight(thumbHeight)
    page.thumb:ClearAllPoints(); page.thumb:SetPoint("TOP", page.bar, "TOP", 0, -offset)
end
function Page:Layout()
    local y = 0
    for _, card in ipairs(self.cards) do
        card.frame:ClearAllPoints()
        card.frame:SetPoint("TOPLEFT", self.body, "TOPLEFT", 0, -y)
        y = y + card:Update() + CARD_GAP
    end
    self.body:SetHeight(math.max(10, y))
    self.scroll:UpdateScrollChildRect()
    -- A card that folded may leave the view past the end of the page.
    local range = Num(self.scroll:GetVerticalScrollRange()) or 0
    if (Num(self.scroll:GetVerticalScroll()) or 0) > range then self.scroll:SetVerticalScroll(range) end
    if self.frame:IsShown() then UpdateScrollbar(self) end
end
function Page:ActiveCount()
    local count = 0
    for _, switch in ipairs(self.switches) do
        if (not switch.card or switch.card:IsOpen()) and (not switch.enabled or switch.enabled()) and switch.get() then
            count = count + 1
        end
    end
    return count
end
function Page:Done()
    building = nil
    OnRefresh(function()
        if self == currentPage then
            for rule, text in pairs(self.rules) do rule:SetShown((text:GetText() or "") ~= "") end
            self:Layout()
        end
        if self.uncounted then return end
        local count = self:ActiveCount()
        self.count:SetText(count > 0 and (count .. " on") or "All off")
        Tint(self.count, count > 0 and C.accent or C.faint)
        self.countPill.edge:SetColor(count > 0 and C.accent or C.border)
        local nav = navButtons[self.key]
        if nav then nav.SetCount(count) end
    end)
end
-- uncounted: pages of choices rather than switches (Graphics, Profiles, General) show no count.
local function NewPage(content, key, title, description, uncounted)
    local page = setmetatable({ key = key, cards = {}, switches = {}, refreshers = {}, rules = {}, uncounted = uncounted }, Page)
    building = page
    local frame = CreateFrame("Frame", nil, content)
    frame:SetAllPoints(); frame:Hide()
    page.frame = frame
    -- Header: the section's own icon in a framed tile, its title and what it does.
    local tile = CreateFrame("Frame", nil, frame)
    tile:SetSize(52, 52); tile:SetPoint("TOPLEFT", 32, -24)
    Skin(tile, C.card, C.accent, 8)
    local image = tile:CreateTexture(nil, "ARTWORK")
    image:SetPoint("TOPLEFT", 4, -4); image:SetPoint("BOTTOMRIGHT", -4, 4)
    page.icon = image
    local heading = Text(frame, title, "GameFontNormalLarge", C.title)
    Grow(heading, 1.2)
    heading:SetPoint("TOPLEFT", tile, "TOPRIGHT", 16, -4)
    local sub = Text(frame, description, "GameFontHighlightSmall", C.muted, CONTENT_W - 64 - 68 - 100)
    sub:SetPoint("TOPLEFT", heading, "BOTTOMLEFT", 0, -6)
    -- How many of this page's switches are on.
    local pill = CreateFrame("Frame", nil, frame)
    pill:SetSize(76, 24); pill:SetPoint("TOPRIGHT", -32, -28); pill:SetShown(not uncounted)
    Skin(pill, C.selected, C.border, 12)
    local count = Text(pill, "", "GameFontHighlightSmall", C.accent)
    count:SetPoint("CENTER"); count:SetJustifyH("CENTER")
    page.count, page.countPill = count, pill
    local divider = frame:CreateTexture(nil, "ARTWORK")
    divider:SetPoint("TOPLEFT", 32, -98); divider:SetPoint("TOPRIGHT", -32, -98); divider:SetHeight(1)
    Paint(divider, C.line)
    local scroll = CreateFrame("ScrollFrame", nil, frame)
    scroll:SetPoint("TOPLEFT", 32, -112); scroll:SetPoint("BOTTOMRIGHT", -36, 14)
    local body = CreateFrame("Frame", nil, scroll)
    body:SetSize(BODY_W, 10)
    scroll:SetScrollChild(body)
    scroll:EnableMouseWheel(true)
    page.scroll, page.body = scroll, body
    local bar = frame:CreateTexture(nil, "ARTWORK")
    bar:SetPoint("TOPRIGHT", -18, -120); bar:SetPoint("BOTTOMRIGHT", -18, 22); bar:SetWidth(3)
    Paint(bar, C.line)
    local thumb = frame:CreateTexture(nil, "OVERLAY")
    thumb:SetWidth(3); Paint(thumb, C.accent)
    page.bar, page.thumb = bar, thumb
    scroll:SetScript("OnMouseWheel", function(self, delta)
        local range = Num(self:GetVerticalScrollRange()) or 0
        local current = Num(self:GetVerticalScroll()) or 0
        self:SetVerticalScroll(math.max(0, math.min(range, current - delta * 56)))
        UpdateScrollbar(page)
    end)
    scroll:SetScript("OnVerticalScroll", function() UpdateScrollbar(page) end)
    scroll:SetScript("OnScrollRangeChanged", function() UpdateScrollbar(page) end)
    pages[key] = page
    return page
end

-- A label with four small arrow-style buttons and the current offset.
function Card:Nudge(spec)
    self:Separate()
    local holder = CreateFrame("Frame", nil, self.body)
    holder:SetSize(ITEM_W, 58)
    local label = Text(holder, spec.label, "GameFontHighlight", C.text)
    label:SetPoint("TOPLEFT", 14, -13)
    local value = Text(holder, "", "GameFontHighlightSmall", C.muted)
    value:SetPoint("TOPLEFT", label, "BOTTOMLEFT", 0, -5)
    OnRefresh(function() value:SetText(spec.status()) end)
    local previous
    for i = #spec.buttons, 1, -1 do
        local entry = spec.buttons[i]
        local button = ActionButton(holder, entry[1], 76, function() entry[2](); Refresh() end)
        if previous then button:SetPoint("RIGHT", previous, "LEFT", -8, 0)
        else button:SetPoint("RIGHT", holder, "RIGHT", -14, 0) end
        previous = button
    end
    return self:Add(holder, 58)
end
-- Small on/off buttons in a line, to choose several things of one kind.
-- spec = { label, desc, options = { { text, key }, ... }, get(key), set(key, value) }
function Card:Chips(spec)
    self:Separate()
    local holder = CreateFrame("Frame", nil, self.body)
    local label = Text(holder, spec.label, "GameFontHighlight", C.text)
    label:SetPoint("TOPLEFT", 14, -12)
    local desc = Text(holder, spec.desc, "GameFontHighlightSmall", C.muted)
    desc:SetPoint("LEFT", label, "RIGHT", 10, 0)
    local x, y = 14, 36
    for _, option in ipairs(spec.options) do
        local width = math.max(36, string.len(option[1]) * 7 + 26)
        if x + width > ITEM_W - 14 then x, y = 14, y + 34 end
        local chip = CreateFrame("Button", nil, holder)
        chip:SetSize(width, 28); chip:SetPoint("TOPLEFT", x, -y)
        Skin(chip, C.surface, C.border, 6)
        local text = Text(chip, option[1], "GameFontHighlight", C.muted)
        text:SetPoint("CENTER"); text:SetJustifyH("CENTER")
        local function Update(hovered)
            local on = spec.get(option[2])
            chip.edge:SetColor(on and C.accent or (hovered and C.faint or C.border))
            chip.fill:SetColor(on and C.selected or C.surface)
            Tint(text, (on or hovered) and C.text or C.muted)
        end
        chip:SetScript("OnEnter", function() Update(true) end)
        chip:SetScript("OnLeave", function() Update(false) end)
        chip:SetScript("OnClick", function() spec.set(option[2], not spec.get(option[2])); Refresh() end)
        OnRefresh(function() Update(false) end)
        x = x + width + 6
    end
    holder:SetSize(ITEM_W, y + 42)
    return self:Add(holder, y + 42)
end
-- Border styles shown on real icons: what you click is what the bars get.
local PREVIEW_ICONS = { "Spell_Nature_Lightning", "Spell_Frost_FrostBolt02", "Spell_Shadow_ShadowBolt",
    "Spell_Holy_HolyBolt", "Ability_Hunter_AimedShot", "Spell_Nature_HealingTouch", "Ability_Rogue_Eviscerate" }
function Card:BorderTiles(options, get, set)
    self:Separate()
    local holder = CreateFrame("Frame", nil, self.body)
    holder:SetSize(ITEM_W, 128)
    local borders = RUI.modules.borders
    local gap = 8
    local width = (ITEM_W - 28 - gap * (#options - 1)) / #options
    for i, option in ipairs(options) do
        local tile = CreateFrame("Button", nil, holder)
        tile:SetSize(width, 104); tile:SetPoint("TOPLEFT", 14 + (i - 1) * (width + gap), -12)
        Skin(tile, C.surface, C.line, 8)
        local well = CreateFrame("Frame", nil, tile)
        well:SetSize(52, 52); well:SetPoint("TOP", 0, -12)
        local icon = well:CreateTexture(nil, "ARTWORK", nil, 0)
        icon:SetAllPoints(); icon:SetTexture("Interface\\Icons\\" .. PREVIEW_ICONS[i])
        local crop = function() return 0.07 + (RaimkUIDB.borders.iconZoom or 0) end
        local file = borders:GetFrameTexture(option[2])
        local frame
        if file then
            local mask = well:CreateMaskTexture()
            mask:SetTexture(MEDIA .. "button-mask.tga", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
            mask:SetAllPoints(); icon:AddMaskTexture(mask)
            frame = well:CreateTexture(nil, "OVERLAY"); frame:SetAllPoints(); frame:SetTexture(file)
        else
            local edge = well:CreateTexture(nil, "BACKGROUND")
            edge:SetPoint("TOPLEFT", -1, 1); edge:SetPoint("BOTTOMRIGHT", 1, -1); Paint(edge, { 0.02, 0.02, 0.025, 1 })
        end
        local label = Text(tile, option[1], "GameFontHighlightSmall", C.muted)
        label:SetPoint("BOTTOM", 0, 14); label:SetJustifyH("CENTER")
        local function Update(hovered)
            local selected = get() == option[2]
            tile.edge:SetColor(selected and C.accent or (hovered and C.border or C.line))
            tile.fill:SetColor(selected and C.selected or C.surface)
            Tint(label, (selected or hovered) and C.text or C.muted)
            local c = crop(); icon:SetTexCoord(c, 1 - c, c, 1 - c)
            if frame then frame:SetVertexColor(borders:GetColor(option[2])) end
        end
        tile:SetScript("OnEnter", function() Update(true) end)
        tile:SetScript("OnLeave", function() Update(false) end)
        tile:SetScript("OnClick", function() set(option[2]); Refresh() end)
        OnRefresh(function() Update(false) end)
    end
    return self:Add(holder, 128)
end

------------------------------------------------------------------------------
-- Panel shell
------------------------------------------------------------------------------
local function FitPanel()
    if not panel then return end
    local width, height = Num(UIParent:GetWidth()), Num(UIParent:GetHeight())
    local scale = math.max(0.70, math.min(1.20, tonumber(RaimkUIDB.optionsScale) or 1))
    RaimkUIDB.optionsScale = scale
    -- Fit the screen without rewriting the saved preference.
    if width and height and width > 40 and height > 40 then
        scale = math.min(scale, (width - 32) / PANEL_W, (height - 32) / PANEL_H)
    end
    panel:SetScale(scale)
end
local function UpdateFooter()
    if not footerStatus then return end
    if InCombatLockdown() then
        footerStatus:SetText("In combat: some changes apply when combat ends.")
        Tint(footerStatus, C.warn)
    else
        footerStatus:SetText("Changes apply instantly.")
        Tint(footerStatus, C.muted)
    end
end
local function ShowPage(key)
    if not pages[key] then key = "borders" end
    for name, page in pairs(pages) do
        page.frame:SetShown(name == key)
        navButtons[name].selected = name == key
        navButtons[name].paint(false)
    end
    currentPage = pages[key]
    currentPage.scroll:SetVerticalScroll(0)
    RaimkUIDB.activeCategory = key
    Refresh()
    UpdateScrollbar(currentPage)
end
local function IconTexture(name) return "Interface\\Icons\\" .. name end
local function SetIcon(texture, name)
    local ok, accepted = pcall(texture.SetTexture, texture, IconTexture(name))
    if not ok or Secret(accepted) or accepted == false then texture:SetTexture(MEDIA .. "raimkui-brand-r-steel.tga") end
    texture:SetTexCoord(0.08, 0.92, 0.08, 0.92)
end
local function NavButton(parent, key, label, icon)
    local button = CreateFrame("Button", nil, parent)
    button:SetSize(196, 32)
    local fill = RoundedSurface(button, 0, 6, -4)
    local bar = button:CreateTexture(nil, "ARTWORK")
    bar:SetPoint("LEFT", 0, 0); bar:SetSize(3, 20); Paint(bar, C.accent)
    local frame = button:CreateTexture(nil, "ARTWORK")
    frame:SetSize(24, 24); frame:SetPoint("LEFT", 12, 0); Paint(frame, C.border)
    local image = button:CreateTexture(nil, "OVERLAY")
    image:SetSize(22, 22); image:SetPoint("CENTER", frame, "CENTER")
    SetIcon(image, icon)
    local text = Text(button, label, "GameFontHighlight", C.muted)
    text:SetPoint("LEFT", 46, 0)
    -- How many switches are on in that section; nothing when all are off.
    local count = Text(button, "", "GameFontHighlightSmall", C.faint)
    count:SetPoint("RIGHT", -12, 0); count:SetJustifyH("RIGHT")
    local current = 0
    button.paint = function(hovered)
        fill:SetColor(button.selected and C.selected or (hovered and C.hover or CLEAR))
        bar:SetShown(button.selected)
        Tint(text, (button.selected or hovered) and C.text or C.muted)
        Tint(count, button.selected and C.accent or C.faint)
    end
    function button.SetCount(value)
        if value == current then return end
        current = value
        count:SetText(value > 0 and tostring(value) or "")
    end
    button:SetScript("OnEnter", function() button.paint(true) end)
    button:SetScript("OnLeave", function() button.paint(false) end)
    button:SetScript("OnClick", function() ShowPage(key) end)
    navButtons[key] = button
    return button
end


local linkPopup
local function ShowExternalLink(titleValue, url)
    if not linkPopup then
        linkPopup = CreateFrame("Frame", nil, UIParent)
        linkPopup:SetSize(520, 140); linkPopup:SetPoint("CENTER")
        linkPopup:SetFrameStrata("TOOLTIP"); linkPopup:SetClampedToScreen(true); linkPopup:EnableMouse(true)
        Skin(linkPopup, C.background, C.accent, 10)
        linkPopup.title = Text(linkPopup, "", "GameFontNormalLarge", C.title)
        linkPopup.title:SetPoint("TOPLEFT", 22, -20)
        local input = CreateFrame("EditBox", nil, linkPopup)
        input:SetSize(476, 30); input:SetPoint("TOPLEFT", 22, -54)
        Skin(input, C.surface, C.border, 6)
        input:SetFontObject("GameFontHighlight"); input:SetTextInsets(10, 10, 0, 0); input:SetAutoFocus(false)
        input:SetScript("OnEditFocusGained", function(self) self:HighlightText() end)
        input:SetScript("OnMouseUp", function(self) self:HighlightText() end)
        input:SetScript("OnEscapePressed", function(self) self:ClearFocus(); linkPopup:Hide() end)
        linkPopup.input = input
        local note = Text(linkPopup, "Press Ctrl+C to copy this link, Esc to close.", "GameFontHighlightSmall", C.muted)
        note:SetPoint("TOPLEFT", input, "BOTTOMLEFT", 0, -12)
        local close = ActionButton(linkPopup, "Close", 80, function() linkPopup:Hide() end)
        close:SetHeight(26); close:SetPoint("BOTTOMRIGHT", -22, 14)
    end
    linkPopup.title:SetText(titleValue)
    linkPopup.input:SetText(url)
    linkPopup:Show()
    linkPopup.input:SetFocus(); linkPopup.input:HighlightText()
end
local function SocialIcon(parent, file, tooltip, callback)
    local button = CreateFrame("Button", nil, parent)
    button:SetSize(24, 24)
    local icon = button:CreateTexture(nil, "ARTWORK")
    icon:SetAllPoints(); icon:SetTexture(MEDIA .. file); icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    icon:SetVertexColor(0.60, 0.65, 0.72, 1)
    button:SetScript("OnEnter", function(self)
        icon:SetVertexColor(1, 1, 1, 1)
        GameTooltip:SetOwner(self, "ANCHOR_TOP"); GameTooltip:SetText(tooltip); GameTooltip:Show()
    end)
    button:SetScript("OnLeave", function() icon:SetVertexColor(0.60, 0.65, 0.72, 1); GameTooltip_Hide() end)
    button:SetScript("OnClick", callback)
    return button
end

------------------------------------------------------------------------------
-- Pages
------------------------------------------------------------------------------
local function Option(db, label, desc, key, enabled)
    local get, set = Setting(db, key)
    return { label = label, desc = desc, get = get, set = set, enabled = enabled }
end
local function Toggle(db, key)
    local get, set = Setting(db, key)
    return { toggle = { get = get, set = set } }
end

local function BuildBorders(content)
    local db, module = RaimkUIDB.borders, RUI.modules.borders
    local page = NewPage(content, "borders", "Borders",
        "Clean frames for your action buttons and buffs, in graphite, steel or your class color.")
    local style = page:Card("Style", "Pick a frame. It is shared by the action buttons and the buffs below.")
    style:BorderTiles({ { "Graphite", "graphite" }, { "Graphite Fine", "graphitefine" }, { "Silver", "silver" },
        { "Silver Fine", "fine" }, { "Class", "class" }, { "Class Fine", "classfine" }, { "Thin", "thin" } },
        function() return module:GetStyle() end,
        function(value) db.style = value; module:Apply() end)
    style:Slider({ label = "Icon zoom (%)", min = 0, max = 15, step = 1,
        get = function() return math.floor((db.iconZoom or 0) * 100 + 0.5) end,
        set = function(value) db.iconZoom = value / 100 end,
        apply = function() module:Apply(); Refresh() end })
    style:Done()

    local apply = page:Card("Apply to")
    apply:Rows({
        Option(db, "Action buttons", "Every action, pet, stance and possess button. Off keeps Blizzard's border.", "enabled",
            function() return not module:GetBlocker() end),
        Option(db, "Player buffs", "The buffs next to the minimap. Debuffs keep Blizzard's colored border.", "buffs"),
    })
    local note = apply:Note("")
    OnRefresh(function()
        local blocker = module:GetBlocker()
        note:SetText(blocker and (blocker .. " is loaded, so the action buttons are left to it.")
            or "Dark Mode's \"Action bars\" option also darkens these frames.")
    end)
    apply:Done()
    page:Done()
end

local function BuildActionBars(content)
    local db, module = RaimkUIDB.actionBars, RUI.modules.actionBars
    local page = NewPage(content, "actionBars", "Action Bars", "On screen when you need them, with range at a glance.")
    local fade, fader = RaimkUIDB.barFade, RUI.modules.barFade
    local fading = page:Card("Fade when not needed", "The bars stay out of sight and come back under the mouse.",
        Toggle(fade, "enabled"))
    fading:Chips({ label = "Bars", desc = "Numbered as in Edit Mode.",
        options = { { "1", "bar1" }, { "2", "bar2" }, { "3", "bar3" }, { "4", "bar4" }, { "5", "bar5" }, { "6", "bar6" },
            { "7", "bar7" }, { "8", "bar8" }, { "Pet", "pet" }, { "Stance", "stance" }, { "Bags", "bags" }, { "Menu", "menu" } },
        get = function(key) return fade.bars[key] end,
        set = function(key, value) fade.bars[key] = value; RUI.ApplyAll() end })
    fading:Choice({ label = "Under the mouse", options = { { "Only that bar", "bar" }, { "All of them", "all" } },
        get = function() return fade.reveal end, set = function(value) fade.reveal = value; RUI.ApplyAll() end })
    fading:Rows({
        Option(fade, "Show in combat", "Every bar comes back when a fight starts.", "combat"),
        Option(fade, "Show with a target", "Friend or enemy.", "target"),
        Option(fade, "Show while skyriding or in a vehicle", "The main bar and the menu, with the abilities you have there.", "vehicle"),
    })
    fading:Slider({ label = "Opacity at rest (%)", desc = "0 hides them completely.", min = 0, max = 60, step = 5,
        get = function() return math.floor(fade.alpha * 100 + 0.5) end, set = function(value) fade.alpha = value / 100 end })
    local fadeNote = fading:Note("")
    OnRefresh(function()
        local blocker = fader:GetBlocker()
        fadeNote:SetText(blocker and (blocker .. " is loaded, so the bars are left to it.")
            or "They also come back while you drag a spell, open the spellbook or a flyout, and in Edit Mode.")
    end)
    fading:Done()
    local range = page:Card("Range")
    range:Rows({
        Option(db, "Red icon out of range", "The whole icon turns red while your target is too far away.", "rangeColor",
            function() return not module:GetRangeBlocker() end),
    })
    local note = range:Note("")
    OnRefresh(function()
        local blocker = module:GetRangeBlocker()
        note:SetText(blocker and (blocker .. " already colors your icons by range, so it is left to it.")
            or "By default only the key text turns red, so turn this on if you hide the keybinds.")
    end)
    range:Done()
    local hide = page:Card("Hide")
    hide:Rows({
        Option(db, "Keybinds", "The key in the corner of each button. Your keys still work.", "hideHotkeys"),
        Option(db, "Macro names", "The name at the bottom of macro buttons.", "hideMacroNames"),
    })
    hide:Done()
    page:Done()
end

local function BuildAppearance(content)
    local db = RaimkUIDB.appearance
    local page = NewPage(content, "appearance", "Dark Mode",
        "Darkens Blizzard's borders and decorative art. Text, icons and cooldowns keep their colors.")
    local main = page:Card("Dark mode", "Turning it off restores the original look.", Toggle(db, "enabled"))
    main:Slider({ label = "Darkness (%)", min = 0, max = 100, step = 1,
        get = function() return math.floor(db.intensity * 100 + 0.5) end,
        set = function(value) db.intensity = value / 100 end,
        apply = function() RUI.modules.appearance:Apply(); RUI.modules.windows:Apply() end })
    main:Rows({
        Option(db, "Action bars", "Button borders, Blizzard's or your own from the Borders page.", "actions"),
        Option(db, "Unit frames", "Player, pet, target, focus, party and bosses.", "units"),
        Option(db, "Minimap", "The ring, the plate with the zone name and its buttons.", "minimap"),
        Option(db, "Cast bars", "Borders and backgrounds.", "castbars"),
        Option(db, "Windows", "Character, spells, group finder, map, merchants, mail and the rest.", "windows"),
        Option(db, "Bags", "Bags, bank and their search box.", "bags"),
        Option(db, "Quest tracker", "The headers of the list on the right.", "quests"),
        Option(db, "Chat", "The tabs and the box you type in.", "chat"),
    })
    main:Note("Changes made in combat apply when it ends. Bars managed by Masque, ElvUI, Bartender or Dominos, and sections already darkened by BetterBlizzFrames, are left alone.")
    main:Done()
    page:Done()
end

local function BuildGryphons(content)
    local db, module = RaimkUIDB.gryphons, RUI.modules.gryphons
    local page = NewPage(content, "gryphons", "Gryphons", "The ornaments at both ends of the action bar.")
    local main = page:Card("Gryphons", "Show the ornaments.", Toggle(db, "enabled"))
    main:Choice({ label = "Style", options = { { "Modern", "modern" }, { "Classic", "classic" } },
        get = function() return db.style end, set = function(value) module:SetStyle(value) end })
    main:Slider({ label = "Size", min = 48, max = 180, step = 1,
        get = function() return db.size end, set = function(value) db.size = value end })
    main:Rows({ Option(db, "Lock position", "Off lets you drag each gryphon with the mouse.", "locked") })
    main:Nudge({ label = "Height", status = function()
            return string.format("Left Y %d  ·  Right Y %d", db.left.y, db.right.y) end,
        buttons = { { "Down", function() module:NudgeVertical(-4) end }, { "Up", function() module:NudgeVertical(4) end } } })
    main:Nudge({ label = "Spacing", status = function()
            return string.format("Left X %d  ·  Right X %d", db.left.x, db.right.x) end,
        buttons = { { "Closer", function() module:NudgeHorizontal(-4) end }, { "Wider", function() module:NudgeHorizontal(4) end } } })
    main:Buttons({ { "Reset position", function() module:Reset(); Refresh() end, 160 } })
    main:Done()
    page:Done()
end

local function BuildMinimap(content)
    local db, module = RaimkUIDB.minimap, RUI.modules.minimap
    local page = NewPage(content, "minimap", "Minimap", "Size, opacity and clutter of Blizzard's own minimap.")
    local main = page:Card("Minimap styling", "Zoom, tracking and Edit Mode position stay Blizzard's.", Toggle(db, "enabled"))
    main:Slider({ label = "Scale", desc = "On top of the Edit Mode size. 1.00 leaves it untouched.", min = 0.65, max = 1.5, step = 0.01,
        format = TwoPlaces, get = function() return db.scale end, set = function(value) db.scale = value end })
    main:Slider({ label = "Opacity (%)", min = 30, max = 100, step = 1,
        get = function() return math.floor(db.alpha * 100 + 0.5) end, set = function(value) db.alpha = value / 100 end })
    main:Rows({
        Option(db, "Hide zone title", "The zone name above the map.", "hideZoneText"),
        Option(db, "Hide calendar", "Blizzard's calendar button.", "hideCalendar"),
        Option(db, "Hide tracking", "The tracking menu button.", "hideTracking"),
        Option(db, "Hide addon compartment", "The addon menu button.", "hideAddonCompartment"),
        Option(db, "Hide expansion button", "The expansion landing page button.", "hideExpansionButton"),
    })
    main:Buttons({ { "Reset minimap", function() module:Reset(); Refresh() end, 160 } })
    main:Done()
    page:Done()
end

local function BuildQualityOfLife(content)
    local db, module = RaimkUIDB.qualityOfLife, RUI.modules.qualityOfLife
    local page = NewPage(content, "qualityOfLife", "Quality of Life", "Merchant automation, camera and graphics profiles.")
    local merchant = page:Card("Merchants", "Runs only when a merchant window opens.")
    merchant:Rows({
        Option(db, "Sell junk automatically", "Sells every poor-quality item with Blizzard's Sell All Junk.", "autoSellJunk"),
        Option(db, "Repair with personal gold", "Repairs equipped and carried items.", "autoRepairPersonal"),
        Option(db, "Prefer guild repairs", "Guild funds first. Personal gold covers the rest if that option is also on.", "autoRepairGuild"),
    })
    merchant:Done()
    local screen = page:Card("Camera & messages")
    screen:Rows({
        Option(db, "Maximum camera distance", "Lets the camera zoom out as far as the game allows.", "maxCameraDistance"),
        Option(db, "Sharpening + steady camera", "Sharper image and less unexpected camera movement.", "hdGraphics"),
        Option(db, "Hide red error messages", "No target, out of range and similar. System messages stay visible.", "hideRedErrorMessages"),
    })
    screen:Done()
    local graphics = page:Card("Graphics profile", "Applied only when you pick one. Previous restores the values you had before.")
    graphics:Choice({ label = "Profile", options = { { "Previous", "custom" }, { "Max FPS", "competitiveFPS" },
            { "Balanced", "balanced" }, { "Clarity", "clarityFPS" }, { "Quality", "visualQuality" } },
        get = function() return db.graphicsProfile end, set = function(value) module:SetGraphicsProfile(value) end })
    local text = {
        custom = "Your own graphics settings.",
        competitiveFPS = "Puts frame rate first, keeping sharp textures and ground effects.",
        balanced = "A middle ground of image quality, view distance and performance.",
        clarityFPS = "Crisp textures, strong particles, no bloom and stable performance.",
        visualQuality = "More shadows, ambient detail and draw distance, for powerful PCs.",
    }
    local note = graphics:Note("")
    OnRefresh(function() note:SetText(text[db.graphicsProfile] or "") end)
    graphics:Done()
    page:Done()
end

local function BuildFrames(content)
    local db = RaimkUIDB.frames
    local page = NewPage(content, "frames", "Unit Frames", "Player, target and focus frames, still Blizzard's own.")
    local look = page:Card("Look")
    look:Rows({
        Option(db, "Class color health", "Players use their class color. NPCs keep Blizzard's reaction colors.", "classColorHealth"),
        Option(db, "Mirror the target frame", "Your frame takes the target's layout. While a third bar shows, Blizzard's is used.", "mirrorPlayerFrame"),
        Option(db, "Bars empty toward the portrait", "On target and focus. Off: Blizzard's direction.", "targetBarsToPortrait"),
    })
    look:Done()
    local hide = page:Card("Hide")
    hide:Rows({
        Option(db, "Name and level", "On player, target and focus.", "hideUnitNames"),
        Option(db, "Shadow", "The dark shadow behind the names and around the frames.", "hideUnitFrameShadow"),
        Option(db, "Combat indicator", "Combat, threat and portrait glows.", "hideCombatGlow"),
        Option(db, "PvP and honor icon", "Faction, honor and prestige badges.", "hidePvPIcon"),
        Option(db, "Group tag", "The small \"Group 1\" label above your frame.", "hideGroupLabels"),
    })
    hide:Done()
    page:Done()
end

local function BuildAuras(content)
    local db = RaimkUIDB.frames
    local page = NewPage(content, "auras", "Auras & Cast Bar", "Buffs and debuffs, yours and those of your target and focus.")
    local timers = RaimkUIDB.buffTimers
    local mine = page:Card("Your timers", "The time under your own buffs and debuffs, outlined and at the size you choose.",
        Toggle(timers, "enabled"))
    mine:Slider({ label = "Size", min = 8, max = 18, step = 1,
        get = function() return timers.size end, set = function(value) timers.size = value end })
    mine:Note("Blizzard writes the numbers: in combat the game hides the remaining time from addons.")
    mine:Done()
    local large = page:Card("Large auras", "Bigger icons on target and focus. The cast bar follows the last visible row.",
        Toggle(db, "targetAuraEnhance"))
    large:Slider({ label = "Scale", min = 1, max = 2, step = 0.05, format = TwoPlaces,
        get = function() return db.targetAuraScale end, set = function(value) db.targetAuraScale = value end })
    local function Move(x, y)
        return function()
            db.targetAuraOffsetX = (db.targetAuraOffsetX or 0) + x
            db.targetAuraOffsetY = (db.targetAuraOffsetY or 0) + y
            RUI.ApplyAll()
        end
    end
    large:Nudge({ label = "Fine position", status = function()
            return string.format("X %d  ·  Y %d", db.targetAuraOffsetX or 0, db.targetAuraOffsetY or 0) end,
        buttons = { { "Left", Move(-2, 0) }, { "Right", Move(2, 0) }, { "Up", Move(0, 2) }, { "Down", Move(0, -2) } } })
    large:Buttons({ { "Reset position", function()
        db.targetAuraOffsetX, db.targetAuraOffsetY = 0, 0; RUI.ApplyAll(); Refresh()
    end, 160 } })
    large:Done()
    local limit = page:Card("Target buffs")
    limit:Choice({ label = "Maximum shown", options = { { "All", 0 }, { "5", 5 }, { "10", 10 }, { "15", 15 } },
        get = function() return db.targetBuffLimit or 0 end,
        set = function(value) db.targetBuffLimit = value; RUI.ApplyAll() end })
    local note = limit:Note("")
    OnRefresh(function()
        local hosts = BBF and BBF.auraHosts
        note:SetText(hosts and hosts.target and hosts.target.blockBottom
            and "Also limits BetterBlizzFrames' regular target buffs; priority groups may show extra icons."
            or "Focus and debuffs are unchanged.")
    end)
    limit:Done()
    page:Done()
end

local function BuildResources(content)
    local db = RaimkUIDB.frames
    local page = NewPage(content, "resources", "Class Resources", "Hide the resource bars you do not use. The game keeps tracking them.")
    local card = page:Card("Hide")
    card:Rows({
        Option(db, "Class resource", "Runes, combo points, holy power and similar.", "hideClassResource"),
        Option(db, "Consecration / totem indicator", "The round icons below your frame.", "hideTotemIndicator"),
        Option(db, "Player power bar", "Mana, rage, energy or focus below your health.", "hidePlayerPower"),
        Option(db, "Player alternate bar", "The extra bar, such as Monk Stagger.", "hidePlayerAlternatePower"),
        Option(db, "Encounter power bar", "The separate bar used by bosses and special zones.", "hideAlternatePower"),
    })
    card:Done()
    page:Done()
end

local function BuildPet(content)
    local db = RaimkUIDB.frames
    local page = NewPage(content, "pet", "Pet Frame", "Your pet's health bar and frame art.")
    local card = page:Card("Look")
    card:Rows({
        Option(db, "Class color health", "Your pet's health takes your class color.", "petClassColor"),
        Option(db, "Hide shadow", "Cleaner frame art without the dark area.", "petHideShadow"),
    })
    card:Note("Position and size are set in Blizzard's Edit Mode: Esc > Edit Mode > Pet Frame.")
    card:Done()
    page:Done()
end

local function BuildHud(content)
    local db = RaimkUIDB.hud
    local page = NewPage(content, "hud", "HUD Visibility", "Clear the bottom corner of the screen.")
    local card = page:Card("Hide")
    card:Rows({
        Option(db, "Bags", "The bag buttons. Their keybinds still work.", "hideBags"),
        Option(db, "Micro menu", "The row of menu buttons.", "hideMicroMenu"),
    })
    card:Done()
    page:Done()
end

local function BuildCharacter(content)
    local db = RaimkUIDB.character
    local page = NewPage(content, "character", "Character & Mythic+", "Your gear at a glance, and a short way to your dungeons.")
    local gear = page:Card("Equipment", "Written next to each piece in the character window.", Toggle(db, "enabled"))
    gear:Rows({
        Option(db, "Item level", "In the color of the item's quality.", "itemLevel"),
        Option(db, "Gems", "The gems in each piece and the sockets still empty.", "gems"),
        Option(db, "Enchants", "The name of the enchant and its quality.", "enchants"),
        Option(db, "Missing enchants", "A red warning on the pieces that take one. Only at the maximum level.", "warnings"),
        Option(db, "Inspected players", "The same when you inspect someone, plus their average item level.", "inspect"),
    })
    gear:Done()
    local travel = page:Card("Mythic+")
    travel:Rows({
        Option(RaimkUIDB.mythicPlus, "Dungeon teleports",
            "Click a dungeon in the Mythic+ tab of the Group Finder to travel there.", "teleports"),
    })
    travel:Note("Blizzard gives you each teleport for timing that dungeon at +10 or higher. They have an 8 hour cooldown and can not be used in combat.")
    travel:Done()
    page:Done()
end

local function BuildProfiles(content)
    local profiles = RUI.Profiles
    local page = NewPage(content, "profiles", "Profiles", "Different options for each character, shared by your whole account.", true)
    local HINT = "For example, one for healing and another one for tanking."
    local message
    local confirming -- what the next click deletes or resets
    page.frame:SetScript("OnHide", function()
        confirming = nil
        message:SetText(HINT); Tint(message, C.faint)
    end)

    local create = page:Card("New profile", "It starts with the options you have now, and this character begins to use it.")
    local line = CreateFrame("Frame", nil, create.body)
    line:SetSize(ITEM_W - 28, 32)
    local input = CreateFrame("EditBox", nil, line)
    input:SetSize(300, 32); input:SetPoint("LEFT")
    Skin(input, C.background, C.border, 6)
    input:SetFontObject("GameFontHighlight"); input:SetTextInsets(12, 12, 0, 0)
    input:SetAutoFocus(false); input:SetMaxLetters(24)
    local hint = Text(input, "Name", "GameFontHighlight", C.faint)
    hint:SetPoint("LEFT", 12, 0)
    local function Report(ok, reason, success)
        message:SetText(ok and success or reason); Tint(message, ok and C.accent or C.warn)
        confirming = nil
        Refresh()
    end
    local function Create()
        local ok, reason = profiles:Create(input:GetText())
        if ok then input:SetText(""); input:ClearFocus() end
        Report(ok, reason, "This character now uses \"" .. profiles:GetActive() .. "\".")
    end
    input:SetScript("OnTextChanged", function(self) hint:SetShown((self:GetText() or "") == "") end)
    input:SetScript("OnEditFocusGained", function(self) self.edge:SetColor(C.accent) end)
    input:SetScript("OnEditFocusLost", function(self) self.edge:SetColor(C.border) end)
    input:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    input:SetScript("OnEnterPressed", Create)
    ActionButton(line, "Create", 120, Create, true):SetPoint("LEFT", input, "RIGHT", 10, 0)
    create:Add(line, 40, PAD)
    message = create:Note(HINT)
    create:Done()

    local list = page:Card("Your profiles", "Click one to use it on " .. (profiles:GetCharacter() or "this character") .. ".")
    local ROW_H = 52
    local rows, top = {}, list.y
    local function AddRow(i)
        local row = CreateFrame("Button", nil, list.body)
        row:SetSize(ITEM_W, ROW_H); row:SetPoint("TOPLEFT", 12, -(top + (i - 1) * (ROW_H + 2)))
        local back = RoundedSurface(row, 0, 6, -4)
        local radio = Radio(row); radio:SetPoint("LEFT", 14, 0)
        local name = Text(row, "", "GameFontHighlight", C.text, 380)
        name:SetPoint("TOPLEFT", 46, -10)
        local info = Text(row, "", "GameFontHighlightSmall", C.muted, 380)
        info:SetPoint("TOPLEFT", name, "BOTTOMLEFT", 0, -4)
        local delete = ActionButton(row, "", 100, function()
            local profile = row.profile
            if confirming ~= profile then confirming = profile; Refresh(); return end
            local ok, reason = profiles:Delete(profile)
            Report(ok, reason, "\"" .. profile .. "\" was deleted.")
        end)
        delete:SetPoint("RIGHT", -12, 0)
        function row:Update(hovered)
            local active = self.profile == profiles:GetActive()
            local users = profiles:CountCharacters(self.profile)
            back:SetColor(active and C.selected or (hovered and C.hover or CLEAR))
            radio:SetValue(active, hovered)
            name:SetText(self.profile)
            info:SetText(active and "In use on this character"
                or self.profile == "Default" and "For every character without a profile of its own"
                or users == 0 and "Not used by any character"
                or users .. (users == 1 and " character uses it" or " characters use it"))
            Tint(info, active and C.accent or C.muted)
            delete:SetShown(not active and self.profile ~= "Default")
            delete.label:SetText(confirming == self.profile and "Confirm" or "Delete")
        end
        row:SetScript("OnEnter", function(self) self:Update(true) end)
        row:SetScript("OnLeave", function(self) self:Update(false) end)
        row:SetScript("OnClick", function(self)
            if self.profile == profiles:GetActive() then return end
            local ok, reason = profiles:Use(self.profile)
            Report(ok, reason, "This character now uses \"" .. profiles:GetActive() .. "\".")
        end)
        rows[i] = row
        return row
    end
    OnRefresh(function()
        local names = profiles:GetNames()
        for i = 1, math.max(#rows, #names) do
            local row = rows[i] or AddRow(i)
            row.profile = names[i]
            row:SetShown(names[i] ~= nil)
            if names[i] then row:Update(false) end
        end
        list.y = top + #names * (ROW_H + 2)
    end)
    list:Done()

    local restart = page:Card("Start over", "Puts every option of the profile in use back to its default. Graphics presets are not part of the profiles.")
    local reset = restart:Buttons({ { "", function()
        if confirming ~= restart then confirming = restart; Refresh(); return end
        local ok, reason = profiles:Reset()
        Report(ok, reason, "\"" .. profiles:GetActive() .. "\" is back to the default options.")
    end, 180 } })[1]
    OnRefresh(function() reset.label:SetText(confirming == restart and "Click again to confirm" or "Reset options") end)
    restart:Done()
    page:Done()
end

local function BuildGeneral(content)
    local page = NewPage(content, "general", "General", "This window and the addon itself.", true)
    local window = page:Card("Window")
    window:Slider({ label = "Window size (%)", min = 70, max = 120, step = 1,
        get = function() return math.floor((RaimkUIDB.optionsScale or 1) * 100 + 0.5) end,
        set = function(value) RaimkUIDB.optionsScale = value / 100 end, apply = FitPanel })
    window:Done()
    local about = page:Card("RaimkUI " .. RUI.VERSION, "By RaimkEU. Lightweight changes on top of Blizzard's own interface.")
    about:Note("Avoid enabling two addons that change the same Blizzard frame.")
    about:Buttons({ { "Reload UI", ReloadUI, 140 } })
    about:Done()
    page:Done()
end

------------------------------------------------------------------------------
-- Build
------------------------------------------------------------------------------
local function BuildPanel()
    panel = CreateFrame("Frame", "RaimkUIOptionsPanel", UIParent)
    panel:SetSize(PANEL_W, PANEL_H); panel:SetPoint("CENTER"); FitPanel()
    panel:SetFrameStrata("DIALOG"); panel:SetClampedToScreen(true)
    panel:SetMovable(true); panel:EnableMouse(true)
    Skin(panel, C.background, C.border, 14)

    local header = CreateFrame("Frame", nil, panel)
    header:SetPoint("TOPLEFT", 20, -14); header:SetPoint("TOPRIGHT", -70, -14); header:SetHeight(64)
    header:EnableMouse(true); header:RegisterForDrag("LeftButton")
    header:SetScript("OnDragStart", function() panel:StartMoving() end)
    header:SetScript("OnDragStop", function() panel:StopMovingOrSizing() end)
    local icon = header:CreateTexture(nil, "ARTWORK")
    icon:SetPoint("LEFT", 4, 0); icon:SetSize(54, 54); icon:SetTexture(MEDIA .. "raimkui-brand-r-steel.tga")
    local title = Text(header, "Raimk|cff1ab3f5UI|r", "GameFontNormalLarge", C.text)
    Grow(title, 1.35)
    title:SetPoint("TOPLEFT", icon, "TOPRIGHT", 14, -7)
    local tagline = Text(header, "Blizzard's interface, refined", "GameFontHighlightSmall", C.muted)
    tagline:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -6)

    local close = CreateFrame("Button", nil, panel)
    close:SetSize(34, 34); close:SetPoint("TOPRIGHT", -24, -28)
    Skin(close, C.surface, C.border, 8)
    local x = Text(close, "X", "GameFontHighlight", C.muted); x:SetPoint("CENTER"); x:SetJustifyH("CENTER")
    close:SetScript("OnClick", function() panel:Hide() end)
    close:SetScript("OnEnter", function(self) self.edge:SetColor(C.accent); x:SetTextColor(1, 1, 1, 1) end)
    close:SetScript("OnLeave", function(self) self.edge:SetColor(C.border); Tint(x, C.muted) end)

    local navigation = CreateFrame("Frame", nil, panel)
    navigation:SetPoint("TOPLEFT", 20, -92); navigation:SetSize(220, 598)
    Skin(navigation, C.surface, C.line, 10)
    local content = CreateFrame("Frame", nil, panel)
    content:SetPoint("TOPLEFT", 252, -92); content:SetSize(CONTENT_W, 598)
    Skin(content, C.surface, C.line, 10)

    local groups = {
        { "Interface", {
            { "borders", "Borders", "INV_Shield_06", BuildBorders },
            { "actionBars", "Action Bars", "Ability_Warrior_BattleShout", BuildActionBars },
            { "appearance", "Dark Mode", "Spell_Shadow_Shadowform", BuildAppearance },
            { "gryphons", "Gryphons", "Ability_Mount_Gryphon_01", BuildGryphons },
            { "minimap", "Minimap", "INV_Misc_Map_01", BuildMinimap },
            { "hud", "HUD Visibility", "INV_Misc_Bag_08", BuildHud },
            { "character", "Character & Mythic+", "INV_Chest_Chain_05", BuildCharacter },
        } },
        { "Unit frames", {
            { "frames", "Unit Frames", "Achievement_Character_Human_Male", BuildFrames },
            { "auras", "Auras & Cast Bar", "Spell_Holy_MagicalSentry", BuildAuras },
            { "resources", "Class Resources", "Spell_Nature_Lightning", BuildResources },
            { "pet", "Pet Frame", "Ability_Hunter_BeastCall", BuildPet },
        } },
        { "System", {
            { "qualityOfLife", "Quality of Life", "INV_Misc_Coin_01", BuildQualityOfLife },
            { "profiles", "Profiles", "INV_Misc_GroupLooking", BuildProfiles },
            { "general", "General", "INV_Misc_Gear_01", BuildGeneral },
        } },
    }
    local y = 20
    for _, group in ipairs(groups) do
        local heading = Text(navigation, string.upper(group[1]), "GameFontNormalSmall", C.faint)
        heading:SetPoint("TOPLEFT", 22, -y)
        y = y + 20
        for _, entry in ipairs(group[2]) do
            local button = NavButton(navigation, entry[1], entry[2], entry[3])
            button:SetPoint("TOPLEFT", 12, -y)
            y = y + 34
            entry[4](content)
            SetIcon(pages[entry[1]].icon, entry[3])
        end
        y = y + 14
    end

    footerStatus = Text(panel, "", "GameFontHighlightSmall", C.muted)
    footerStatus:SetPoint("BOTTOMLEFT", 26, 18)
    local discord = SocialIcon(panel, "social-discord.tga", "Discord - Coming soon", function()
        RUI.Print("Discord coming soon.")
    end)
    discord:SetPoint("BOTTOMLEFT", panel, "BOTTOM", 7, 13)
    local twitch = SocialIcon(panel, "social-twitch.tga", "Twitch - twitch.tv/raimktv", function()
        ShowExternalLink("Raimk on Twitch", "https://www.twitch.tv/raimktv")
    end)
    twitch:SetPoint("RIGHT", discord, "LEFT", -14, 0)
    local keys = Text(panel, "Drag the header to move  ·  Esc to close", "GameFontHighlightSmall", C.faint)
    keys:SetPoint("BOTTOMRIGHT", -26, 18); keys:SetJustifyH("RIGHT")

    for _, event in ipairs({ "UI_SCALE_CHANGED", "DISPLAY_SIZE_CHANGED", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED" }) do
        panel:RegisterEvent(event)
    end
    panel:SetScript("OnEvent", function(_, event)
        if event == "UI_SCALE_CHANGED" or event == "DISPLAY_SIZE_CHANGED" then FitPanel() end
        -- The combat lock starts just after the event: look one frame later.
        C_Timer.After(0, function() if panel:IsShown() then UpdateFooter() end end)
    end)
    if type(UISpecialFrames) == "table" then table.insert(UISpecialFrames, panel:GetName()) end
end

-- Small entry in Esc > Options > AddOns that opens the RaimkUI window.
local settingsRegistered = false
local function RegisterSettingsCategory()
    if settingsRegistered or not Settings or not Settings.RegisterCanvasLayoutCategory then return end
    settingsRegistered = true
    local canvas = CreateFrame("Frame")
    local title = canvas:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
    title:SetPoint("TOPLEFT", 16, -16)
    title:SetText("RaimkUI")
    local open = CreateFrame("Button", nil, canvas, "UIPanelButtonTemplate")
    open:SetSize(200, 26)
    open:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -16)
    open:SetText("Open RaimkUI options")
    open:SetScript("OnClick", function()
        if SettingsPanel and SettingsPanel:IsShown() and HideUIPanel then HideUIPanel(SettingsPanel) end
        RUI.OpenOptions()
    end)
    Settings.RegisterAddOnCategory(Settings.RegisterCanvasLayoutCategory(canvas, "RaimkUI"))
end

local settingsLoader = CreateFrame("Frame")
settingsLoader:RegisterEvent("PLAYER_LOGIN")
settingsLoader:SetScript("OnEvent", function(self)
    self:UnregisterAllEvents()
    RegisterSettingsCategory()
end)

function RUI.OpenOptions()
    if not panel then BuildPanel() end
    FitPanel(); UpdateFooter()
    panel:Show()
    ShowPage(RaimkUIDB.activeCategory)
end
