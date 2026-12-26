-- The Forge look: warm metal and ember. One module with the palette and the
-- widgets built from it (windows, tabs, buttons, checkboxes, sliders), so the
-- look lives in one place and every window asks it for its parts instead of
-- using Blizzard's stock templates.
--
-- Drawn with flat colors and a handful of small textures (Textures/Forge/,
-- made by assets/make_forge_textures.py). Nothing here depends on gradient
-- APIs, whose signature differs between client builds.
--
-- Not every window uses it yet: UI.lua's own THEME table (the older gold
-- palette) is still what the main window uses until it is converted.

EverGear = EverGear or {}

local Theme = {}
EverGear.Theme = Theme

local TEXTURES = "Interface\\AddOns\\EverGear\\Textures\\Forge\\"
local FLAT = "Interface\\Buttons\\WHITE8X8"
Theme.FLAT = FLAT
Theme.TEXTURES = TEXTURES

-- The game's own decorative font (the quest-title one), so nothing is bundled.
Theme.HEADING_FONT = "Fonts\\MORPHEUS.TTF"

-- R, G, B (0-1), plus alpha where it matters.
Theme.colors = {
    panel       = { 0.114, 0.082, 0.063, 0.97 },  -- window background
    panelDark   = { 0.071, 0.051, 0.039, 0.95 },  -- recessed boxes and slider tracks
    border      = { 0.478, 0.322, 0.188, 1.0 },   -- bronze frame
    borderDim   = { 0.290, 0.196, 0.125, 1.0 },   -- inner line, quiet edges
    text        = { 0.925, 0.875, 0.800 },        -- body text
    textDim     = { 0.560, 0.500, 0.430 },        -- disabled and secondary text
    heading     = { 0.953, 0.702, 0.420 },        -- titles and section headings
    accent      = { 1.000, 0.541, 0.239 },        -- ember: ticks, slider thumb, main buttons
    accentDark  = { 0.800, 0.330, 0.125 },        -- selected tab, pressed main button
    tabIdle     = { 0.200, 0.140, 0.100 },
    tabHover    = { 0.320, 0.225, 0.150 },
    tabText     = { 0.720, 0.600, 0.460 },
    iconBorder  = { 0.620, 0.450, 0.270 },        -- the edge around an item icon
    metal       = { 0.275, 0.200, 0.122 },        -- plain button fill
    metalHover  = { 0.380, 0.275, 0.165 },
    metalDown   = { 0.200, 0.145, 0.090 },
}
local C = Theme.colors

-- Sets a heading font, falling back to the standard one if the game does not
-- have it (SetFont returns false then).
function Theme.SetHeadingFont(fontString, size)
    local ok = fontString:SetFont(Theme.HEADING_FONT, size, "")
    if ok == false then ok = fontString:SetFont(STANDARD_TEXT_FONT, size, "") end
    -- Last resort, so the text never ends up without any font.
    if ok == false then fontString:SetFontObject("GameFontNormal") end
end

-- A window frame (a frame made with "BackdropTemplate"): bronze border and a
-- quiet inner line.
function Theme.Window(frame)
    frame:SetBackdrop({
        bgFile = FLAT, edgeFile = FLAT, edgeSize = 3,
        insets = { left = 3, right = 3, top = 3, bottom = 3 },
    })
    frame:SetBackdropColor(unpack(C.panel))
    frame:SetBackdropBorderColor(unpack(C.border))

    local inner = CreateFrame("Frame", nil, frame, "BackdropTemplate")
    inner:SetPoint("TOPLEFT", 5, -5)
    inner:SetPoint("BOTTOMRIGHT", -5, 5)
    inner:SetBackdrop({ edgeFile = FLAT, edgeSize = 1 })
    inner:SetBackdropBorderColor(unpack(C.borderDim))

    return frame
end

-- A recessed box (a "BackdropTemplate" frame): darker fill, bronze edge.
function Theme.Inset(frame)
    frame:SetBackdrop({ bgFile = FLAT, edgeFile = FLAT, edgeSize = 1 })
    frame:SetBackdropColor(unpack(C.panelDark))
    frame:SetBackdropBorderColor(unpack(C.borderDim))
    return frame
end

-- A title in the heading font and color.
function Theme.Heading(fontString, size)
    Theme.SetHeadingFont(fontString, size or 16)
    fontString:SetTextColor(unpack(C.heading))
end

-- The square X in a window's top right corner; hides the window it is on.
function Theme.CloseButton(window)
    local b = CreateFrame("Button", nil, window, "BackdropTemplate")
    b:SetSize(22, 22)
    b:SetBackdrop({ bgFile = FLAT, edgeFile = FLAT, edgeSize = 1 })
    local text = b:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    text:SetPoint("CENTER", 0, 0)
    text:SetText("X")
    local function paint(hover)
        local fill = hover and C.metalHover or C.metal
        b:SetBackdropColor(fill[1], fill[2], fill[3], 1)
        b:SetBackdropBorderColor(unpack(hover and C.accent or C.border))
        text:SetTextColor(unpack(hover and C.accent or C.text))
    end
    paint(false)
    b:SetScript("OnEnter", function() paint(true) end)
    b:SetScript("OnLeave", function() paint(false) end)
    b:SetScript("OnClick", function() window:Hide() end)
    return b
end

-- A push button. kind "primary" is the ember one for the main action; any
-- other is plain metal. name is optional. The label is shown in capitals
-- (b:SetCaps(false) keeps its own case, for names like "sixtyupgrades").
-- SetText, GetText, Enable and Disable work as on a normal button.
function Theme.Button(parent, label, width, onClick, kind, name)
    local b = CreateFrame("Button", name, parent, "BackdropTemplate")
    b:SetSize(width, 22)
    b:SetBackdrop({ bgFile = FLAT, edgeFile = FLAT, edgeSize = 1 })

    local sheen = b:CreateTexture(nil, "ARTWORK")
    sheen:SetColorTexture(1, 1, 1, 0.10)
    sheen:SetPoint("TOPLEFT", 1, -1)
    sheen:SetPoint("TOPRIGHT", -1, -1)
    sheen:SetHeight(9)

    local text = b:CreateFontString(nil, "OVERLAY")
    Theme.SetHeadingFont(text, 11)
    text:SetPoint("CENTER", 0, 0)
    local caps = true
    local function Shown(value) return caps and string.upper(value or "") or (value or "") end
    text:SetText(Shown(label))

    local primary = kind == "primary"
    local state = { hover = false, down = false }
    local function paint()
        local fill, edge, color
        if not b:IsEnabled() then
            fill, edge, color = C.panelDark, C.borderDim, C.textDim
        elseif primary then
            fill = state.down and C.accentDark or (state.hover and { 1.0, 0.62, 0.30 } or C.accent)
            edge, color = { 1.0, 0.70, 0.45 }, { 0.10, 0.05, 0.02 }
        else
            fill = state.down and C.metalDown or (state.hover and C.metalHover or C.metal)
            edge = state.hover and C.accent or C.border
            color = C.text
        end
        b:SetBackdropColor(fill[1], fill[2], fill[3], 1)
        b:SetBackdropBorderColor(edge[1], edge[2], edge[3], 1)
        text:SetTextColor(color[1], color[2], color[3])
        sheen:SetShown(b:IsEnabled() and not state.down)
    end
    b.Paint = paint
    paint()

    b:SetScript("OnEnter", function() state.hover = true paint() end)
    b:SetScript("OnLeave", function() state.hover = false state.down = false paint() end)
    b:SetScript("OnMouseDown", function() state.down = true paint() end)
    b:SetScript("OnMouseUp", function() state.down = false paint() end)
    if onClick then b:SetScript("OnClick", onClick) end

    -- Repaint when it is enabled or disabled (no script event is relied on).
    local widget = getmetatable(b).__index
    function b:Enable() widget.Enable(self) paint() end
    function b:Disable() widget.Disable(self) paint() end
    function b:SetEnabled(on) if on then self:Enable() else self:Disable() end end

    local current = label or ""
    function b:SetText(value) current = value or "" text:SetText(Shown(current)) end
    function b:GetText() return current end
    function b:SetCaps(on) caps = on and true or false text:SetText(Shown(current)) end
    return b
end

-- A tab: a slanted tab shape tinted by state. Name is optional (the tutorial
-- finds tabs by name). SetSelected(true) makes it the active one; LockHighlight
-- and UnlockHighlight do the same, so code written for a stock button works.
function Theme.Tab(parent, name, label, width, height, onClick)
    local t = CreateFrame("Button", name, parent)
    t:SetSize(width, height)

    local shape = t:CreateTexture(nil, "BACKGROUND")
    shape:SetAllPoints()
    shape:SetTexture(TEXTURES .. "tab")

    local text = t:CreateFontString(nil, "OVERLAY")
    Theme.SetHeadingFont(text, 11)
    text:SetPoint("CENTER", 0, 0)
    text:SetText(string.upper(label or ""))

    local hover = false
    local function paint()
        if t.selected then
            shape:SetVertexColor(unpack(C.accentDark))
            text:SetTextColor(1, 0.96, 0.90)
        else
            local fill = hover and C.tabHover or C.tabIdle
            shape:SetVertexColor(fill[1], fill[2], fill[3])
            text:SetTextColor(unpack(hover and C.text or C.tabText))
        end
    end
    function t:SetSelected(on) self.selected = on and true or false paint() end
    function t:LockHighlight() self:SetSelected(true) end
    function t:UnlockHighlight() self:SetSelected(false) end

    t:SetScript("OnEnter", function() hover = true paint() end)
    t:SetScript("OnLeave", function() hover = false paint() end)
    if onClick then t:SetScript("OnClick", onClick) end
    paint()
    return t
end

-- The line the tabs sit on, across a window at the given offset from its top.
function Theme.TabStrip(window, y)
    local line = window:CreateTexture(nil, "ARTWORK")
    line:SetColorTexture(unpack(C.border))
    line:SetHeight(2)
    line:SetPoint("TOPLEFT", 8, y)
    line:SetPoint("TOPRIGHT", -8, y)
    return line
end

-- Restyles a check button made from "UICheckButtonTemplate": a bronze box, an
-- ember tick and cream label text. Keeps its name, its text and all its
-- behavior.
function Theme.StyleCheckbox(cb)
    cb:SetNormalTexture(TEXTURES .. "check_box")
    cb:SetPushedTexture(TEXTURES .. "check_box")
    cb:SetDisabledTexture(TEXTURES .. "check_box")
    cb:SetHighlightTexture(TEXTURES .. "check_glow", "ADD")
    cb:SetCheckedTexture(TEXTURES .. "check_on")
    cb:SetDisabledCheckedTexture(TEXTURES .. "check_off")
    local name = cb:GetName()
    local text = name and _G[name .. "Text"]
    if text then text:SetTextColor(unpack(C.text)) end
    return cb
end

-- Restyles a slider: a dark bronze-edged track and an ember thumb.
function Theme.StyleSlider(slider)
    slider:SetBackdrop({
        bgFile = FLAT, edgeFile = FLAT, edgeSize = 1,
        insets = { left = 0, right = 0, top = 6, bottom = 6 },
    })
    slider:SetBackdropColor(unpack(C.panelDark))
    slider:SetBackdropBorderColor(unpack(C.border))
    slider:SetThumbTexture(FLAT)
    local thumb = slider:GetThumbTexture()
    if thumb then
        thumb:SetSize(8, 16)
        thumb:SetVertexColor(unpack(C.accent))
    end
    return slider
end

-- Restyles the scroll bar of a scroll frame made from "UIPanelScrollFrameTemplate":
-- a dark track, an ember-tinted thumb and bronze-tinted arrow buttons. Only
-- recolors and hides art; sizes and behavior stay the template's.
function Theme.StyleScrollBar(scroll)
    local name = scroll:GetName()
    local bar = scroll.ScrollBar or (name and _G[name .. "ScrollBar"])
    if not bar then return scroll end
    local up = scroll.ScrollUpButton or bar.ScrollUpButton or (name and _G[name .. "ScrollBarScrollUpButton"])
    local down = scroll.ScrollDownButton or bar.ScrollDownButton or (name and _G[name .. "ScrollBarScrollDownButton"])
    local thumb = bar.GetThumbTexture and bar:GetThumbTexture()

    -- Old-style template: the track is drawn by textures on the bar itself.
    for _, region in ipairs({ bar:GetRegions() }) do
        if region ~= thumb and region.GetObjectType and region:GetObjectType() == "Texture" then
            region:SetAlpha(0)
        end
    end
    if not bar.forgeTrack then
        local track = CreateFrame("Frame", nil, bar, "BackdropTemplate")
        track:SetAllPoints(bar)
        track:SetFrameLevel(math.max(0, bar:GetFrameLevel() - 1))
        Theme.Inset(track)
        bar.forgeTrack = track
    end
    if thumb then
        thumb:SetTexture(FLAT)
        thumb:SetVertexColor(C.accentDark[1], C.accentDark[2], C.accentDark[3], 1)
        thumb:SetSize(8, 28)
    end
    for _, arrow in ipairs({ up, down }) do
        if arrow then
            for _, getter in ipairs({ "GetNormalTexture", "GetPushedTexture", "GetDisabledTexture", "GetHighlightTexture" }) do
                local tex = arrow[getter] and arrow[getter](arrow)
                if tex then
                    tex:SetDesaturated(true)
                    tex:SetVertexColor(C.iconBorder[1], C.iconBorder[2], C.iconBorder[3])
                end
            end
        end
    end
    return scroll
end

-- Restyles a dropdown made from "UIDropDownMenuTemplate": the button is
-- tinted bronze and its text uses the Forge colors. The list that opens from
-- it is the game's own menu and stays stock.
function Theme.StyleDropdown(dropdown)
    local name = dropdown:GetName()
    local function Part(key) return dropdown[key] or (name and _G[name .. key]) end
    for _, key in ipairs({ "Left", "Middle", "Right" }) do
        local tex = Part(key)
        if tex and tex.SetVertexColor then
            tex:SetDesaturated(true)
            tex:SetVertexColor(C.iconBorder[1], C.iconBorder[2], C.iconBorder[3])
        end
    end
    local arrow = Part("Button")
    if arrow then
        for _, getter in ipairs({ "GetNormalTexture", "GetPushedTexture", "GetDisabledTexture", "GetHighlightTexture" }) do
            local tex = arrow[getter] and arrow[getter](arrow)
            if tex then
                tex:SetDesaturated(true)
                tex:SetVertexColor(C.accent[1], C.accent[2], C.accent[3])
            end
        end
    end
    local text = Part("Text")
    if text then text:SetTextColor(unpack(C.text)) end
    return dropdown
end

-- Restyles an edit box made from "InputBoxTemplate": the template's three
-- edge textures are hidden and a dark bronze-edged box is drawn behind it.
function Theme.StyleEditBox(editBox)
    -- Unnamed boxes: hide every texture the template put on the box.
    for _, region in ipairs({ editBox:GetRegions() }) do
        if region.GetObjectType and region:GetObjectType() == "Texture" then region:Hide() end
    end
    local name = editBox:GetName()
    if name then
        for _, suffix in ipairs({ "Left", "Middle", "Right" }) do
            local piece = _G[name .. suffix]
            if piece then piece:Hide() end
        end
    end
    local back = CreateFrame("Frame", nil, editBox:GetParent(), "BackdropTemplate")
    back:SetPoint("TOPLEFT", editBox, "TOPLEFT", -4, 1)
    back:SetPoint("BOTTOMRIGHT", editBox, "BOTTOMRIGHT", 0, -1)
    back:SetFrameLevel(math.max(0, editBox:GetFrameLevel() - 1))
    Theme.Inset(back)
    back:SetBackdropBorderColor(unpack(C.border))
    editBox:SetTextColor(unpack(C.text))
    -- The box behind is a separate frame, so it has to follow the edit box when
    -- that is shown, hidden or faded.
    editBox.forgeBack = back
    back:SetShown(editBox:IsShown())
    editBox:HookScript("OnShow", function() back:Show() end)
    editBox:HookScript("OnHide", function() back:Hide() end)
    hooksecurefunc(editBox, "SetAlpha", function(_, alpha) back:SetAlpha(alpha) end)
    return editBox
end
