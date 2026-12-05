--[[
ThreeLightsLib: the Forever skin, drawn with the game's own art, as its windows are built (Blizzard's
SharedUIPanelTemplates.xml). What a frame gets follows its kind (UI:Skin) and its look (UI:SetLook):
  window  the metal frame of a panel without a portrait (nine-slice layout "ButtonFrameTemplateNoPortrait") over the
          tiled rock background, or with the round portrait in its corner (UI:SetPortrait); the frame's art reaches
          a little outside the window, as the game's does
  box     panels, inputs, and "button" frames that are no push button (cards, tiles, large icon buttons, and any
          with the look "box", as drop-downs have): the inset box (layout "InsetFrameTemplate") over a dark fill
  red     a push button up to RED_MAX_H tall: the red three-slice button (atlas "128-RedButton"), pressed while
          held and while selected, gray while disabled, with the game's highlight on hover; a window's close
          button (UI:WindowChrome) is the game's red X
  tab     the look "tab": the game's tab art as its top tabs have it (PanelTopTabButtonTemplate: the tab pieces
          upside down, three quarters high), the selected tab in the raised, lit art
  list    the look "list": no button art, only the game's own bands behind the entry under the mouse and the
          selected one (its Options' category list)
  arrow   the looks "prev" and "next": the game's gold page arrows, as its own number spinner has
          (NumericInputSpinnerTemplate)
  bar     a status bar given to UI:SkinBar: the profession window's bar frame and background around it
The look "bare" leaves a frame undrawn, for one whose owner draws it itself under this art (UI:UsesGameArt()).

A frame has one of these on at a time (f.libArtOn), each with its own textures, made the first time it is used and
hidden again when the frame changes art or the skin is switched away.
]]
local _, ns = ...
local L = ns.LibHost.L
local UI = ns.UI

-- The colors here are what the rest of the library reads (the accent, a list's rules).
UI.skins.forever = {
    name = L["Forever"], accent = { 1, 0.82, 0 }, painter = "forever", gameArt = true,
    window = { bg = { 0.07, 0.06, 0.05, 1 }, border = { 0.45, 0.36, 0.2, 1 } },
    panel = { bg = { 0, 0, 0, 0.3 }, border = { 0.4, 0.33, 0.2, 1 } },
    button = { bg = { 0.3, 0.05, 0.05, 1 }, border = { 0.6, 0.5, 0.2, 1 } },
}

local function Art() return UI:UsesGameArt() end

-- The game's window frame in numbers, for a window that lays itself out around it: its title bar is titleH high
-- with the title's middle at titleY, a window's own content starts `top` down, and a portrait takes `portrait`
-- across and down at the top left corner. nil under every other skin.
local METRICS = { titleH = 20, titleY = -11, top = 30, portrait = 62 }
function UI:ArtMetrics()
    if Art() then return METRICS end
end

-- An atlas piece's width and height, looked up once.
local sizes = {}
function UI.AtlasSize(atlas)
    local s = sizes[atlas]
    if not s then
        local info = C_Texture.GetAtlasInfo(atlas)
        s = { info.width, info.height }
        sizes[atlas] = s
    end
    return s[1], s[2]
end
local AtlasSize = UI.AtlasSize

-- A region's anchors, to put it back where its owner had it.
local function Points(region)
    local points = {}
    for i = 1, region:GetNumPoints() do points[i] = { region:GetPoint(i) } end
    return points
end
local function Place(region, points)
    region:ClearAllPoints()
    for _, p in ipairs(points) do region:SetPoint(unpack(p)) end
end

local function IsWhite(fs)
    local r, g, b = fs:GetTextColor()
    return r > 0.99 and g > 0.99 and b > 0.99
end
-- The game's label colors: gold, and white where it is lit (under the mouse, on the selected tab).
local function Gold(fs, lit)
    if lit then fs:SetTextColor(1, 1, 1) else fs:SetTextColor(1, 0.82, 0) end
end

---------------------------------------------------------------------------
-- A frame's art. ART[name] = { make(f) -> its state (textures, made once), on(f, s) shows and paints it, each
-- time the frame is skinned, paint(f, s) draws its state again (selected, held, hovered, disabled), off(f, s) }.
---------------------------------------------------------------------------
local ART = {}

local function Use(f, name)
    local was = f.libArtOn
    if was and was ~= name then ART[was].off(f, f.libArts[was]) end
    f.libArtOn = name
    if not name then return end
    f.libArts = f.libArts or {}
    local s = f.libArts[name]
    if not s then
        s = ART[name].make(f)
        f.libArts[name] = s
    end
    ART[name].on(f, s)
end

-- Draws a frame's state again, where it has art on.
local function Repaint(f)
    local name = f.libArtOn
    if name then ART[name].paint(f, f.libArts[name]) end
end

-- Follows whether a button is held (s.down), painting it again as that changes and as it is enabled or disabled.
-- The hooks stay on the button for good, so they act only while this art is the one on.
local function TrackPress(f, s, name)
    local function Paint(b)
        if b.libArtOn == name then ART[name].paint(b, s) end
    end
    f:HookScript("OnMouseDown", function(b) s.down = true Paint(b) end)
    f:HookScript("OnMouseUp", function(b) s.down = nil Paint(b) end)
    f:HookScript("OnHide", function() s.down = nil end)
    f:HookScript("OnEnable", Paint)
    f:HookScript("OnDisable", Paint)
end

local function SetAllShown(list, on)
    for _, tex in pairs(list) do tex:SetShown(on) end
end

---------------------------------------------------------------------------
-- The red button
---------------------------------------------------------------------------
local RED, RED_MAX_H = "128-RedButton", 32
local EXIT = { [""] = "RedButton-Exit", ["-Pressed"] = "RedButton-exit-pressed", ["-Disabled"] = "RedButton-Exit-Disabled" }

ART.red = {
    make = function(f)
        local s = { left = f:CreateTexture(nil, "BACKGROUND"), center = f:CreateTexture(nil, "BACKGROUND"),
            right = f:CreateTexture(nil, "BACKGROUND"), glow = f:CreateTexture(nil, "HIGHLIGHT") }
        s.pieces = { s.left, s.center, s.right, s.glow }
        s.left:SetPoint("TOPLEFT")
        s.left:SetPoint("BOTTOMLEFT")
        s.right:SetPoint("TOPRIGHT")
        s.right:SetPoint("BOTTOMRIGHT")
        s.center:SetPoint("TOPLEFT", s.left, "TOPRIGHT")
        s.center:SetPoint("BOTTOMRIGHT", s.right, "BOTTOMLEFT")
        s.glow:SetAtlas(RED .. "-Highlight")
        s.glow:SetBlendMode("ADD")
        s.glow:SetAllPoints()
        TrackPress(f, s, "red")
        return s
    end,
    on = function(f, s)
        s.exit = nil
        SetAllShown(s.pieces, true)
        ART.red.paint(f, s)
    end,
    paint = function(f, s)
        local post = not f:IsEnabled() and "-Disabled" or (s.down or f.selected) and "-Pressed" or ""
        -- A window's close button (UI:WindowChrome) is the game's: one piece of art, its own X in place of the
        -- label. Other buttons labeled X (a reset, a row's remove) are ordinary red buttons with their letter.
        local exit = f.libClose == true
        if s.exit ~= exit then
            s.exit = exit
            if f.text then f.text:SetAlpha(exit and 0 or 1) end
            s.center:SetShown(not exit)
            s.right:SetShown(not exit)
            s.glow:SetAtlas(exit and "RedButton-Highlight" or RED .. "-Highlight")
        end
        -- The label is the game's gold, white under the mouse, as its red buttons have it (s.over, set by the
        -- button's hover). Only a label that was plain white: one its owner colored keeps its color.
        if f.text and s.gold == nil then s.gold = IsWhite(f.text) end
        if s.gold then Gold(f.text, s.over and f:IsEnabled()) end
        local w, h = f:GetSize()
        if exit then
            s.left:SetAtlas(EXIT[post])
            s.left:SetTexCoord(0, 1, 0, 1)
            s.left:SetWidth(math.max(1, w))
            return
        end
        s.left:SetAtlas(RED .. "-Left" .. post)
        s.center:SetAtlas("_" .. RED .. "-Center" .. post)
        s.right:SetAtlas(RED .. "-Right" .. post)
        -- The end caps keep their shape at the button's height. Where the two together are wider than the button,
        -- they are cut down, not squeezed, as the game's ThreeSliceButtonMixin:UpdateScale does.
        local leftW, leftH = AtlasSize(RED .. "-Left")
        local rightW, rightH = AtlasSize(RED .. "-Right")
        local lw, rw = h * leftW / leftH, h * rightW / rightH
        local over = lw + rw - w
        if over > 0 then
            local nl, nr = lw, rw
            if lw - over > rw then
                nl = lw - over
            elseif rw - over > lw then
                nr = rw - over
            else
                local least = math.min(lw, rw)
                over = over - math.abs(lw - rw)
                nl, nr = least - over / 2, least - over / 2
            end
            nl, nr = math.max(nl, 0.5), math.max(nr, 0.5)
            s.left:SetTexCoord(0, nl / lw, 0, 1)
            s.left:SetWidth(nl)
            s.right:SetTexCoord(1 - nr / rw, 1, 0, 1)
            s.right:SetWidth(nr)
        else
            s.left:SetTexCoord(0, 1, 0, 1)
            s.left:SetWidth(lw)
            s.right:SetTexCoord(0, 1, 0, 1)
            s.right:SetWidth(rw)
        end
    end,
    off = function(f, s)
        s.over = nil
        SetAllShown(s.pieces, false)
        if s.exit and f.text then f.text:SetAlpha(1) end
        if s.gold then f.text:SetTextColor(1, 1, 1) end
        s.gold = nil
    end,
}

---------------------------------------------------------------------------
-- A tab: three pieces for the resting look and three for the selected one, scaled to the button's height, with the
-- resting pieces again as a glow on hover.
---------------------------------------------------------------------------
local TAB_SHOWN = 0.75 -- how much of the art's height a top tab shows
-- The art is drawn larger than the button: a resting tab's body fills only about two thirds of its art's height
-- (measured in game, 2026-12-02), so at the button's own height it was too low for an icon. Grown this much, the
-- resting body is about five sixths of the button's height and the selected tab stands a little above its top.
local TAB_ART_GROW = 1.25

local function TabPieces(f, prefix, layer, glow)
    local set = {}
    for _, piece in ipairs({ "left", "right", "center" }) do
        local tex = f:CreateTexture(nil, layer)
        tex:SetAtlas((piece == "center" and "_" or "") .. prefix .. piece)
        tex:SetTexCoord(0, 1, 1, 1 - TAB_SHOWN) -- upside down, the top quarter left off
        if piece == "center" then tex:SetHorizTile(true) end
        if glow then
            tex:SetBlendMode("ADD")
            tex:SetAlpha(0.4)
        end
        set[piece] = tex
    end
    set.center:SetPoint("BOTTOMLEFT", set.left, "BOTTOMRIGHT")
    set.center:SetPoint("BOTTOMRIGHT", set.right, "BOTTOMLEFT")
    return set
end

ART.tab = {
    make = function(f)
        return { rest = TabPieces(f, "uiframe-tab-", "BACKGROUND"), lit = TabPieces(f, "uiframe-activetab-", "BACKGROUND"),
            glow = TabPieces(f, "uiframe-tab-", "HIGHLIGHT", true) }
    end,
    on = function(f, s) ART.tab.paint(f, s) end,
    paint = function(f, s)
        local on = f.selected == true
        local _, artH = AtlasSize("uiframe-tab-left")
        local k = f:GetHeight() * TAB_ART_GROW / (artH * TAB_SHOWN)
        for _, set in ipairs({ s.rest, s.lit, s.glow }) do
            local lit = set == s.lit
            local name = lit and "uiframe-activetab-" or "uiframe-tab-"
            local leftW, leftH = AtlasSize(name .. "left")
            local h = leftH * TAB_SHOWN * k
            set.left:SetSize(leftW * k, h)
            set.left:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", (lit and -1 or -3) * k, 0)
            set.right:SetSize(AtlasSize(name .. "right") * k, h)
            set.right:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", (lit and 8 or 7) * k, 0)
            set.center:SetHeight(h)
            SetAllShown(set, lit == on)
        end
        -- The label takes the game's tab colors: gold, and white on the selected tab. A resting tab's body sits
        -- low in the button and the selected one stands taller: the label follows it, where it is anchored to the
        -- button (one anchored to an icon follows the icon, which its owner places).
        local text = f.text
        if text then
            if not s.points then
                s.points, s.color = Points(text), { text:GetTextColor() }
            end
            Gold(text, on)
            local dy = on and 1 or -2
            text:ClearAllPoints()
            for _, p in ipairs(s.points) do
                text:SetPoint(p[1], p[2], p[3], p[4], p[5] + (p[2] == f and dy or 0))
            end
        end
    end,
    off = function(f, s)
        if s.points then
            Place(f.text, s.points)
            f.text:SetTextColor(unpack(s.color))
            s.points, s.color = nil, nil
        end
        for _, set in ipairs({ s.rest, s.lit, s.glow }) do SetAllShown(set, false) end
    end,
}

---------------------------------------------------------------------------
-- A list entry: the game's hover band on its HIGHLIGHT layer and its active band while selected.
---------------------------------------------------------------------------
ART.list = {
    make = function(f)
        local s = { active = f:CreateTexture(nil, "BACKGROUND"), hover = f:CreateTexture(nil, "HIGHLIGHT") }
        s.active:SetAtlas("Options_List_Active")
        s.active:SetAllPoints()
        s.hover:SetAtlas("Options_List_Hover")
        s.hover:SetAllPoints()
        return s
    end,
    on = function(f, s)
        s.hover:Show()
        ART.list.paint(f, s)
    end,
    paint = function(f, s) s.active:SetShown(f.selected == true) end,
    off = function(_, s)
        s.active:Hide()
        s.hover:Hide()
    end,
}

---------------------------------------------------------------------------
-- A step arrow: one texture over the button in place of its label, for its up, held and disabled looks.
---------------------------------------------------------------------------
local ARROWS = { prev = "Interface\\Buttons\\UI-SpellbookIcon-PrevPage", next = "Interface\\Buttons\\UI-SpellbookIcon-NextPage" }

ART.arrow = {
    make = function(f)
        local s = { tex = f:CreateTexture(nil, "ARTWORK"), glow = f:CreateTexture(nil, "HIGHLIGHT") }
        -- The art is drawn a little larger than a 18 by 20 button, centered, as the game's 23 by 22 arrows are.
        s.tex:SetSize(24, 24)
        s.tex:SetPoint("CENTER")
        s.glow:SetTexture("Interface\\Buttons\\UI-Common-MouseHilight")
        s.glow:SetBlendMode("ADD")
        s.glow:SetAllPoints(s.tex)
        TrackPress(f, s, "arrow")
        return s
    end,
    on = function(f, s)
        s.tex:Show()
        s.glow:Show()
        if f.text then f.text:SetAlpha(0) end
        ART.arrow.paint(f, s)
    end,
    paint = function(f, s)
        s.tex:SetTexture(ARROWS[f.libLook] .. (not f:IsEnabled() and "-Disabled" or s.down and "-Down" or "-Up"))
    end,
    off = function(f, s)
        s.tex:Hide()
        s.glow:Hide()
        if f.text then f.text:SetAlpha(1) end
    end,
}

---------------------------------------------------------------------------
-- Boxes and windows
---------------------------------------------------------------------------
local ROCK = "Interface\\FrameGeneral\\UI-Background-Rock"

-- The nine-slice border of a frame, at the frame's own level and on its BORDER layer, so the frame's texts and
-- art and its child frames draw over it. A window has one per layout it has used (with and without a portrait).
local function Nine(f, layout)
    local all = f.libNines
    if not all then
        all = {}
        f.libNines = all
    end
    local n = all[layout]
    if not n then
        n = CreateFrame("Frame", nil, f, "NineSlicePanelTemplate")
        n:SetAllPoints(f)
        n:SetFrameLevel(f:GetFrameLevel())
        n.layoutTextureLayer = "BORDER"
        NineSliceUtil.ApplyLayoutByName(n, layout)
        all[layout] = n
    end
    for key, other in pairs(all) do other:SetShown(key == layout) end
end

-- The round picture in a window's top left corner, as the game's portrait windows have (PortraitFrameBaseTemplate):
-- 62 across, reaching a little outside the window. As there, it is drawn above the window's own content (its
-- PortraitContainer stands at a high frame level), with the frame's round corner piece over it: that piece is moved
-- from the window's border onto the portrait's frame (MovePortraitCorner).
local function Portrait(f, texture)
    local holder = f.libPortraitFrame
    if not holder then
        if not texture then return end
        holder = CreateFrame("Frame", nil, f)
        holder:SetAllPoints(f)
        holder:SetFrameLevel(f:GetFrameLevel() + 40)
        local p = holder:CreateTexture(nil, "BACKGROUND")
        p:SetSize(METRICS.portrait, METRICS.portrait)
        p:SetPoint("TOPLEFT", -5, 7)
        local mask = holder:CreateMaskTexture()
        mask:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
        mask:SetPoint("TOPLEFT", p, "TOPLEFT", 2, 0)
        mask:SetPoint("BOTTOMRIGHT", p, "BOTTOMRIGHT", -2, 4)
        p:AddMaskTexture(mask)
        holder.portrait = p
        f.libPortraitFrame = holder
    end
    if texture then holder.portrait:SetTexture(texture) end
    holder:SetShown(texture ~= nil)
end

local function MovePortraitCorner(f)
    local n = f.libNines and f.libNines.PortraitFrameTemplate
    local corner = n and n.TopLeftCorner
    if corner and not n.libCornerMoved and f.libPortraitFrame then
        corner:SetParent(f.libPortraitFrame)
        corner:SetDrawLayer("OVERLAY")
        n.libCornerMoved = true
    end
end

local function PaintWindow(f, fill)
    Nine(f, f.libPortrait and "PortraitFrameTemplate" or "ButtonFrameTemplateNoPortrait")
    Portrait(f, f.libPortrait)
    MovePortraitCorner(f)
    fill:SetTexture(ROCK, "REPEAT", "REPEAT")
    fill:SetHorizTile(true)
    fill:SetVertTile(true)
    fill:SetVertexColor(0.45, 0.42, 0.4) -- darkened: the game's own windows read near black with a warm cast
    -- Below the title bar, as the game's own background is (its Bg starts 21 down): the bar's art is not solid
    -- everywhere, and a background behind it shows through as a lighter patch.
    fill:SetPoint("TOPLEFT", f.libPortrait and 2 or 6, -21)
    fill:SetPoint("BOTTOMRIGHT", -2, 2)
    -- The rock is see-through art; a black base under it carries the window's Opacity setting.
    local base = f.libFillBase
    if not base then
        base = f:CreateTexture(nil, "BACKGROUND", nil, -7)
        base:SetAllPoints(fill)
        f.libFillBase = base
    end
    base:SetColorTexture(0, 0, 0, f.libOpaque and 1 or UI.Opt("opacity"))
    base:Show()
    -- A solid window's own backing covers its whole rectangle, which reaches outside the game's frame art at
    -- the left; the base above, inside the frame, is solid in its place.
    if f.libBacking then f.libBacking:Hide() end
end

ART.box = {
    make = function(f)
        f.libFill = f:CreateTexture(nil, "BACKGROUND", nil, -6)
        return {}
    end,
    on = function(f) ART.box.paint(f) end,
    paint = function(f)
        local fill, kind = f.libFill, f.libKind
        fill:ClearAllPoints()
        if kind == "window" then
            PaintWindow(f, fill)
        else
            Nine(f, "InsetFrameTemplate")
            fill:SetAllPoints()
            if kind == "input" then
                fill:SetColorTexture(0, 0, 0, 0.6)
            elseif f.selected then
                local a = UI:GetAccent()
                fill:SetColorTexture(a[1] * 0.3, a[2] * 0.3, a[3] * 0.3, 0.6)
            else
                fill:SetColorTexture(0, 0, 0, kind == "button" and 0.3 or 0.15) -- thin, so the window's rock shows through
            end
        end
        fill:Show()
    end,
    off = function(f)
        for _, n in pairs(f.libNines) do n:Hide() end
        f.libFill:Hide()
        if f.libFillBase then f.libFillBase:Hide() end
        Portrait(f, nil)
    end,
}

-- Gives a window a portrait: a texture (an icon) shown in the round frame at its top left corner under the game's
-- art (UI:ArtMetrics().portrait across and down); nil takes it away. Other skins show nothing. The window's
-- current one is f.libPortrait.
function UI:SetPortrait(f, texture)
    f.libPortrait = texture
    UI:Reskin(f)
end

-- An inset box drawn only under the game's art, for what has no box of its own under the other skins: what a row
-- of tabs stands on (the box around what the tabs switch, whose top edge the tabs rest on, as in the game's Macros
-- and Options windows), or the edge of a list that scrolls, so its rows don't vanish in mid-air. Returns the box's
-- frame, at window f's own level so the window's panels draw over it; the caller anchors it.
local tabBoxes = {}
function UI:TabBox(f)
    local box = CreateFrame("Frame", nil, f)
    box:SetFrameLevel(f:GetFrameLevel())
    Nine(box, "InsetFrameTemplate")
    box:SetShown(Art())
    tabBoxes[#tabBoxes + 1] = box
    return box
end
UI:OnSkinChanged(function()
    for _, box in ipairs(tabBoxes) do box:SetShown(Art()) end
end)

-- The game's gold list header behind a row that heads a group in a list (ListHeaderVisualTemplate:
-- "Options_ListExpand" in three pieces, 26 high), scaled to the row's height and starting `indent` in from its left,
-- with the header's own - (open) or + at its right. on: whether this row heads a group now; rows are reused. Shown
-- only under the game's art: under the other skins the row is left as it is.
function UI:GroupBar(row, on, indent, open)
    on = on and Art()
    local bar = row.libGroupBar
    if not bar then
        if not on then return end
        bar = { row:CreateTexture(nil, "BACKGROUND"), row:CreateTexture(nil, "BACKGROUND"), row:CreateTexture(nil, "BACKGROUND") }
        bar[1]:SetAtlas("Options_ListExpand_Left")
        bar[2]:SetAtlas("Options_ListExpand_Right")
        bar[3]:SetAtlas("_Options_ListExpand_Middle")
        bar[3]:SetPoint("TOPLEFT", bar[1], "TOPRIGHT")
        bar[3]:SetPoint("BOTTOMRIGHT", bar[2], "BOTTOMLEFT")
        row.libGroupBar = bar
    end
    SetAllShown(bar, on)
    if not on then return end
    local h = row:GetHeight()
    local k = h / 26
    bar[1]:SetSize(AtlasSize("Options_ListExpand_Left") * k, h)
    bar[2]:SetSize(AtlasSize("Options_ListExpand_Right") * k, h)
    bar[1]:SetPoint("TOPLEFT", indent, 0)
    bar[2]:SetPoint("TOPRIGHT", 0, 0)
    bar[2]:SetAtlas(open and "Options_ListExpand_Right_Expanded" or "Options_ListExpand_Right")
end

---------------------------------------------------------------------------
-- A window's title and its title bar buttons, given with UI:WindowChrome. Under the game's art they go where the
-- game's own windows have them: the title at the height of the frame's 20 high title bar, as far in from the left
-- as its window put it (right of a portrait), and the close button 28 across over the frame's top right corner
-- (UIPanelCloseButtonDefaultAnchorsMixin on this client), with the other title bar buttons the same size beside
-- it, as the game's minimize button is. Under every other skin they are where and as large as their window made
-- them.
---------------------------------------------------------------------------
local CHROME_BUTTON = 28

local function Chrome(f)
    local c = f.libChrome
    local art = Art()
    if c.art == art and c.portrait == f.libPortrait then return end
    c.art, c.portrait = art, f.libPortrait
    if c.title then
        -- The game's title bar is 20 high and its titles are its normal font: a larger title is brought to that.
        c.title.libDelta = art and math.min(c.titleDelta, 1) or c.titleDelta
        local path, _, flag = c.title:GetFont()
        if path then c.title:SetFont(path, UI.Opt("fontSize") + c.title.libDelta, flag or "") end
        if art then
            -- Above the portrait's frame, whose corner piece reaches over the start of the title bar, as the game's
            -- TitleContainer stands above its frame art.
            if not c.titleFrame then
                c.titleFrame = CreateFrame("Frame", nil, f)
                c.titleFrame:SetAllPoints(f)
                c.titleFrame:SetFrameLevel(f:GetFrameLevel() + 45)
                c.titleParent = c.title:GetParent()
            end
            c.title:SetParent(c.titleFrame)
            c.title:ClearAllPoints()
            c.title:SetPoint("LEFT", f, "TOPLEFT", f.libPortrait and METRICS.portrait or c.titleX, METRICS.titleY)
        else
            if c.titleParent then c.title:SetParent(c.titleParent) end
            Place(c.title, c.titlePoints)
        end
    end
    if c.close then
        if art then
            c.close:ClearAllPoints()
            c.close:SetPoint("TOPRIGHT", f, "TOPRIGHT", 2, 3)
            c.close:SetSize(CHROME_BUTTON, CHROME_BUTTON)
        else
            Place(c.close, c.closePoints)
            c.close:SetSize(c.closeW, c.closeH)
        end
    end
    for i, e in ipairs(c.extras) do
        if art then e.button:SetSize(CHROME_BUTTON, CHROME_BUTTON) else e.button:SetSize(e.w, e.h) end
        -- A window with no close button: its first other button takes the corner.
        if i == 1 and not c.close then
            if art then
                e.button:ClearAllPoints()
                e.button:SetPoint("TOPRIGHT", f, "TOPRIGHT", 2, 3)
            else
                Place(e.button, e.points)
            end
        end
    end
end

-- Hands a window's title text and close button (either may be nil) to the skin, once they are anchored. extras:
-- the other buttons of its title bar (a pin, options), which are anchored to the close button or to one another.
-- UI:TitleBar does this for a window with the usual close button.
function UI:WindowChrome(f, title, close, extras)
    local c = { title = title, close = close, extras = {} }
    for _, b in ipairs(extras or {}) do
        local w, h = b:GetSize()
        c.extras[#c.extras + 1] = { button = b, w = w, h = h, points = Points(b) }
    end
    if title then
        c.titlePoints, c.titleDelta = Points(title), title.libDelta or 0
        -- How far in from the window's left the title starts: its first anchor's x, where that is to the window.
        local x = c.titlePoints[1][4]
        c.titleX = type(x) == "number" and x > 0 and x or 12
    end
    if close then
        c.closePoints = Points(close)
        c.closeW, c.closeH = close:GetSize()
        close.libClose = true
    end
    f.libChrome = c
    Chrome(f)
end

---------------------------------------------------------------------------
-- Status bars: the profession window's bar frame and background go around a bar, sized from the bar's height as
-- that window's rank bar is built.
---------------------------------------------------------------------------
local BAR_FRAME, BAR_BG = "Profession-ProgressBar-frame", "Profession-ProgressBar-BG"

local function BarFit(bar)
    local art = bar.libBarArt
    if not (art and art:IsShown()) then return end
    -- Around an 18 high fill the frame reaches 5 out at each side and 3 above and below. Fitted by eye in game
    -- (2026-12-02): the regular game's rank bar numbers (8 below) and then 6 left a black line under the fill;
    -- this client's own frame art is not the regular game's.
    local k = bar:GetHeight() / 18
    art:ClearAllPoints()
    art:SetPoint("TOPLEFT", bar, "TOPLEFT", -5 * k, 3 * k)
    art:SetPoint("BOTTOMRIGHT", bar, "BOTTOMRIGHT", 5 * k, -3 * k)
end

local function PaintBar(bar, on)
    local art = bar.libBarArt
    if not (on or art) then return end
    if not art then
        -- Over the bar's fill and whatever its owner draws on it; the frame's middle is clear.
        art = CreateFrame("Frame", nil, bar)
        art:SetFrameLevel(bar:GetFrameLevel() + 4)
        art.frame = art:CreateTexture(nil, "OVERLAY")
        art.frame:SetAtlas(BAR_FRAME)
        art.frame:SetAllPoints()
        art.bg = bar:CreateTexture(nil, "BACKGROUND")
        art.bg:SetAtlas(BAR_BG)
        art.bg:SetAllPoints(art)
        bar.libBarArt = art
        bar:HookScript("OnSizeChanged", BarFit)
    end
    art:SetShown(on)
    art.bg:SetShown(on)
    BarFit(bar)
end

---------------------------------------------------------------------------
-- The painter
---------------------------------------------------------------------------
-- Which art a frame gets.
local function ArtFor(f)
    local look = f.libLook
    if look == "bare" then return nil end
    if f.libKind ~= "button" then return "box" end
    if look == "list" or look == "tab" then return look end
    if look == "prev" or look == "next" then return "arrow" end
    if f:IsObjectType("Button") and look ~= "box" and f:GetHeight() <= RED_MAX_H then return "red" end
    return "box"
end

UI.AddPainter("forever", {
    paint = function(f)
        if f.libChrome then Chrome(f) end
        f:SetBackdrop(nil)
        if f.libKind == "button" and not f.libSized then
            -- A button's size decides its art, and often comes after UI:Skin.
            f.libSized = true
            f:HookScript("OnSizeChanged", function(s) if Art() then UI:Reskin(s) end end)
        end
        Use(f, ArtFor(f))
        return true
    end,
    clear = function(f)
        if f.libChrome then Chrome(f) end
        if f.libArtOn then Use(f, nil) end
    end,
    -- A push button stays pressed while selected, a tab stands raised, a box takes a faint accent fill.
    select = function(b)
        Repaint(b)
        return true
    end,
    -- A red button's gold label turns white under the mouse; the rest have the game's own highlight.
    hover = function(b, over)
        if b.libArtOn == "red" then
            b.libArts.red.over = over or nil
            Repaint(b)
        end
        return true
    end,
    bar = PaintBar,
})
