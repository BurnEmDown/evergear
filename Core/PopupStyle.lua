-- The Forge look for the game's own popup dialogs (StaticPopup1-4) -- but only
-- while one of EverGear's dialogs is showing in them. Those four frames are
-- shared with the game and with every other addon, so nothing is replaced for
-- good: before a dialog of ours is dressed, what is about to change is
-- remembered, and it is put back the moment the dialog goes away (or another
-- dialog takes the frame). A dialog is "ours" when its key starts with
-- EVERGEAR_ (see the StaticPopupDialogs entries).
--
-- Dressing a frame means: hide the game's border and background art, draw a
-- Forge window behind the frame, restyle the buttons and the edit box.
-- Everything is wrapped in pcall, so if a client build lays these frames out
-- differently the worst case is the stock look, never an error.

EverGear = EverGear or {}

local Theme = EverGear.Theme
local C = Theme.colors
local FLAT = Theme.FLAT

local MAX_DIALOGS = STATICPOPUP_NUMDIALOGS or 4

-- frame -> what was changed on it, so it can be undone.
local dressed = {}

local function IsOurs(frame)
    return frame and frame:IsShown() and type(frame.which) == "string" and frame.which:find("^EVERGEAR_") ~= nil
end

-- Sets an object's alpha to 0 and remembers the old one.
local function Hide(saved, object)
    if object and object.SetAlpha and object.GetAlpha then
        saved.alphas[#saved.alphas + 1] = { object, object:GetAlpha() }
        object:SetAlpha(0)
    end
end

-- Every texture the frame itself draws (not its children's).
local function HideTextures(saved, frame, onlyBackLayers)
    if not frame.GetRegions then return end
    for _, region in ipairs({ frame:GetRegions() }) do
        if region.GetObjectType and region:GetObjectType() == "Texture" then
            local layer = region.GetDrawLayer and region:GetDrawLayer()
            if not onlyBackLayers or layer == "BACKGROUND" or layer == "BORDER" then
                Hide(saved, region)
            end
        end
    end
end

-- Switches a FontString to the heading font (and, for buttons, capitals like the
-- other Forge buttons), remembering the font and the text it had.
local function Restyle(saved, fontString, size, caps)
    local file, oldSize, flags = fontString:GetFont()
    local entry = { fontString, file, oldSize, flags, fontString:GetText() }
    -- The game's button font has a drop shadow; the Forge buttons have none.
    local sx, sy = fontString:GetShadowOffset()
    entry[6], entry[7] = sx or 0, sy or 0
    saved.fonts[#saved.fonts + 1] = entry
    Theme.SetHeadingFont(fontString, size)
    fontString:SetShadowOffset(0, 0)
    if caps and entry[5] then fontString:SetText(string.upper(entry[5])) end
end

local function FindChild(frame, keys, namedSuffix)
    for _, key in ipairs(keys) do
        if frame[key] then return frame[key] end
    end
    local name = frame.GetName and frame:GetName()
    return name and namedSuffix and _G[name .. namedSuffix] or nil
end

-- ===== Painting =====

local function PaintButton(button)
    local skin = button.EverGearSkin
    if not skin or not skin:IsShown() then return end
    local primary = button.EverGearPrimary
    local fill, edge
    if not button:IsEnabled() then
        fill, edge = C.panelDark, C.borderDim
    elseif primary then
        fill = button.EverGearDown and C.accentDark or (button.EverGearHover and { 1.0, 0.62, 0.30 } or C.accent)
        edge = { 1.0, 0.70, 0.45 }
    else
        fill = button.EverGearDown and C.metalDown or (button.EverGearHover and C.metalHover or C.metal)
        edge = button.EverGearHover and C.accent or C.border
    end
    skin:SetBackdropColor(fill[1], fill[2], fill[3], 1)
    skin:SetBackdropBorderColor(edge[1], edge[2], edge[3], 1)
    local text = button:GetFontString()
    if text then
        if not button:IsEnabled() then text:SetTextColor(unpack(C.textDim))
        elseif primary then text:SetTextColor(0.10, 0.05, 0.02)
        else text:SetTextColor(unpack(C.text)) end
    end
end

local function DressButton(saved, button, primary)
    if not button then return end
    HideTextures(saved, button, false)
    if not button.EverGearSkin then
        local skin = CreateFrame("Frame", nil, button, "BackdropTemplate")
        skin:SetAllPoints(button)
        skin:SetFrameLevel(math.max(0, button:GetFrameLevel() - 1))
        skin:SetBackdrop({ bgFile = FLAT, edgeFile = FLAT, edgeSize = 1 })
        button.EverGearSkin = skin
        button:HookScript("OnEnter", function(self) self.EverGearHover = true PaintButton(self) end)
        button:HookScript("OnLeave", function(self) self.EverGearHover = false self.EverGearDown = false PaintButton(self) end)
        button:HookScript("OnMouseDown", function(self) self.EverGearDown = true PaintButton(self) end)
        button:HookScript("OnMouseUp", function(self) self.EverGearDown = false PaintButton(self) end)
        pcall(button.HookScript, button, "OnEnable", PaintButton)
        pcall(button.HookScript, button, "OnDisable", PaintButton)
    end
    button.EverGearPrimary = primary
    button.EverGearHover, button.EverGearDown = false, false
    local text = button:GetFontString()
    if text then
        saved.colors[#saved.colors + 1] = { text, { text:GetTextColor() } }
        Restyle(saved, text, 11, true)
    end
    button.EverGearSkin:Show()
    PaintButton(button)
    saved.skins[#saved.skins + 1] = button.EverGearSkin
end

local function DressEditBox(saved, editBox)
    if not editBox then return end
    HideTextures(saved, editBox, false)
    local name = editBox:GetName()
    if name then
        for _, suffix in ipairs({ "Left", "Middle", "Right" }) do Hide(saved, _G[name .. suffix]) end
    end
    if not editBox.EverGearSkin then
        local back = CreateFrame("Frame", nil, editBox:GetParent(), "BackdropTemplate")
        back:SetPoint("TOPLEFT", editBox, "TOPLEFT", -6, 2)
        back:SetPoint("BOTTOMRIGHT", editBox, "BOTTOMRIGHT", 2, -2)
        back:SetFrameLevel(math.max(0, editBox:GetFrameLevel() - 1))
        Theme.Inset(back)
        back:SetBackdropBorderColor(unpack(C.border))
        editBox.EverGearSkin = back
    end
    editBox.EverGearSkin:Show()
    saved.skins[#saved.skins + 1] = editBox.EverGearSkin
    saved.colors[#saved.colors + 1] = { editBox, { editBox:GetTextColor() } }
    editBox:SetTextColor(unpack(C.text))
end

-- ===== Dress / undress =====

local function Undress(frame)
    local saved = dressed[frame]
    if not saved then return end
    dressed[frame] = nil
    for _, entry in ipairs(saved.fonts) do
        local fontString, file, size, flags, text, sx, sy = unpack(entry)
        if file then fontString:SetFont(file, size, flags) end
        fontString:SetShadowOffset(sx or 0, sy or 0)
        if text then fontString:SetText(text) end
    end
    for _, entry in ipairs(saved.alphas) do entry[1]:SetAlpha(entry[2]) end
    for _, entry in ipairs(saved.colors) do entry[1]:SetTextColor(unpack(entry[2])) end
    for _, skin in ipairs(saved.skins) do skin:Hide() end
    if saved.backdrop then
        frame:SetBackdrop(saved.backdrop)
        if saved.backdropColor then frame:SetBackdropColor(unpack(saved.backdropColor)) end
        if saved.backdropBorder then frame:SetBackdropBorderColor(unpack(saved.backdropBorder)) end
    end
end

local function Dress(frame)
    Undress(frame)
    local saved = { alphas = {}, colors = {}, skins = {}, fonts = {} }
    dressed[frame] = saved

    -- The game's own art: border/background child frames some builds have, any
    -- background textures, and an old-style backdrop.
    for _, key in ipairs({ "Border", "NineSlice", "Bg", "BG", "Background" }) do Hide(saved, frame[key]) end
    HideTextures(saved, frame, true)
    if frame.GetBackdrop and frame:GetBackdrop() then
        saved.backdrop = frame:GetBackdrop()
        saved.backdropColor = { frame:GetBackdropColor() }
        saved.backdropBorder = { frame:GetBackdropBorderColor() }
        frame:SetBackdrop(nil)
    end

    if not frame.EverGearSkin then
        local skin = CreateFrame("Frame", nil, frame, "BackdropTemplate")
        skin:SetAllPoints(frame)
        skin:SetFrameLevel(math.max(0, frame:GetFrameLevel() - 1))
        Theme.Window(skin)
        frame.EverGearSkin = skin
    end
    frame.EverGearSkin:Show()
    saved.skins[#saved.skins + 1] = frame.EverGearSkin

    local name = frame:GetName()
    local text = FindChild(frame, { "text", "Text" }, "Text")
    if text then
        saved.colors[#saved.colors + 1] = { text, { text:GetTextColor() } }
        text:SetTextColor(unpack(C.text))
        Restyle(saved, text, 13, false)
    end

    -- The first button is the main action.
    for index = 1, 4 do
        local button = frame["button" .. index] or (name and _G[name .. "Button" .. index])
        if button and button:IsShown() then DressButton(saved, button, index == 1) end
    end

    local editBox = FindChild(frame, { "EditBox", "editBox" }, "EditBox")
    if editBox and editBox:IsShown() then DressEditBox(saved, editBox) end
end

local function Refresh()
    for index = 1, MAX_DIALOGS do
        local frame = _G["StaticPopup" .. index]
        if frame then
            if IsOurs(frame) then
                local ok = pcall(Dress, frame)
                if not ok then pcall(Undress, frame) end
            elseif dressed[frame] then
                pcall(Undress, frame)
            end
        end
    end
end

-- After the game has filled a dialog in (text, buttons, edit box), and
-- whenever one is hidden (the frame goes back to whoever shows next).
hooksecurefunc("StaticPopup_Show", Refresh)
for index = 1, MAX_DIALOGS do
    local frame = _G["StaticPopup" .. index]
    if frame then
        frame:HookScript("OnHide", function(self) pcall(Undress, self) end)
    end
end
