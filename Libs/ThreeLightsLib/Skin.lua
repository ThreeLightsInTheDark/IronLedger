--[[
ThreeLightsLib: skins, fonts, the accent color and window stacking. Every frame is registered with UI:Skin(frame, kind),
kind = "window" | "panel" | "button" | "input", and every text is made with UI:Text, so changing the skin, accent,
font or font size restyles everything already built.

The library is a set of files each addon carries its own copy of (Libs/ThreeLightsLib), loaded from its .toc after a file that
sets ns.LibHost (see the library's README). Everything hangs off ns.UI, the addon's own table: two addons using the library
share no state.
]]
local _, ns = ...
local host = ns.LibHost
local L = host.L
local UI = {}
ns.UI = UI

local WHITE = "Interface\\Buttons\\WHITE8x8"
UI.WHITE = WHITE
-- White fading to clear from left to right, tinted with the accent for a title bar's or banner's glow.
UI.FADE = "Interface\\AddOns\\" .. host.name .. "\\Libs\\ThreeLightsLib\\Media\\fade"
UI.GAME_FONT = "Fonts\\FRIZQT__.TTF"
UI.SCALE_MIN, UI.SCALE_MAX = 0.6, 1.6
-- Height of a window's title strip; EllesmereUI's window shell sizes its top bar to it. A window whose header is taller
-- sets f.libTitleH before UI:Skin.
UI.TITLE_H = 30

-- Crops the border drawn into the game's icons, so a texture shows only the picture.
function UI.TrimIcon(texture) texture:SetTexCoord(0.08, 0.92, 0.08, 0.92) end

-- Text colors that carry a meaning. They stay the same in every skin.
UI.colors = {
    gold = { 1, 0.82, 0 },
    dim = { 0.5, 0.53, 0.58 },     -- secondary text, hints: a darker slate, so it never reads as white beside it
    light = { 0.76, 0.76, 0.74 },  -- body text under a title, halfway between dim and white
    good = { 0.33, 0.87, 0.33 },   -- done, yes, can do
    bad = { 1, 0.38, 0.38 },       -- missing, no, refused
    warn = { 0.95, 0.75, 0.25 },   -- a caution
    alert = { 1, 0.56, 0.31 },     -- wants your attention: new, waiting for you
}

-- text in one of UI.colors, for use inside a longer string.
function UI.Color(name, text)
    local c = UI.colors[name]
    return format("|cff%02x%02x%02x%s|r", c[1] * 255 + 0.5, c[2] * 255 + 0.5, c[3] * 255 + 0.5, text)
end

-- Appearance options and their defaults. accent has none: nil uses the skin's own. The host's saved table
-- (host.options()) holds only the ones that were changed.
UI.DEFAULTS = { skin = host.defaultSkin or host.skin and host.skin.key or "dark", font = UI.GAME_FONT, fontSize = 12, opacity = 0.96,
    scale = 1, locked = false }

function UI.Opt(key)
    local v = host.options()[key]
    if v == nil then return UI.DEFAULTS[key] end
    return v
end

function UI.SetOpt(key, value)
    host.options()[key] = value
end

---------------------------------------------------------------------------
-- Skins
---------------------------------------------------------------------------
UI.skinOrder = { "dark", "blackout", "forever", "classic", "minimal", "ellesmere" }
UI.skins = {
    dark = {
        name = L["Modern Dark"], accent = { 0.2, 0.6, 1 },
        window = { bg = { 0.06, 0.06, 0.08, 1 }, border = { 0.22, 0.22, 0.28, 1 } },
        panel = { bg = { 0.11, 0.11, 0.14, 0.9 }, border = { 0.2, 0.2, 0.25, 1 } },
        button = { bg = { 0.16, 0.16, 0.2, 1 }, border = { 0.3, 0.3, 0.36, 1 } },
    },
    -- The EllesmereUI look without EllesmereUI: black windows, thin gray borders, teal accent, square text boxes.
    blackout = {
        name = L["Blackout"], accent = { 0.047, 0.824, 0.616 }, squareInputs = true,
        window = { bg = { 0, 0, 0, 0.95 }, border = { 0.2, 0.2, 0.2, 1 } },
        panel = { bg = { 0.04, 0.04, 0.04, 0.85 }, border = { 0.2, 0.2, 0.2, 1 } },
        button = { bg = { 0.08, 0.08, 0.08, 1 }, border = { 0.2, 0.2, 0.2, 1 } },
    },
    -- The game's own window art (GameArt below): the metal window frame, inset boxes and red buttons. The colors
    -- here are what the rest of the library reads.
    forever = {
        name = L["Forever"], accent = { 1, 0.82, 0 }, art = "blizzard",
        window = { bg = { 0.07, 0.06, 0.05, 1 }, border = { 0.45, 0.36, 0.2, 1 } },
        panel = { bg = { 0, 0, 0, 0.3 }, border = { 0.4, 0.33, 0.2, 1 } },
        button = { bg = { 0.3, 0.05, 0.05, 1 }, border = { 0.6, 0.5, 0.2, 1 } },
    },
    classic = {
        name = L["Classic"], accent = { 1, 0.82, 0 },
        window = { bg = { 1, 1, 1, 1 }, border = { 1, 1, 1, 1 }, bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
            edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border", edgeSize = 16, inset = 4, edge = 5 },
        panel = { bg = { 0, 0, 0, 0.45 }, border = { 0.6, 0.5, 0.2, 1 } },
        button = { bg = { 0.25, 0.15, 0.05, 1 }, border = { 0.8, 0.65, 0.2, 1 } },
    },
    minimal = {
        name = L["Minimal"], accent = { 0.9, 0.9, 0.9 },
        window = { bg = { 0, 0, 0, 0.85 }, border = { 0, 0, 0, 0 } },
        panel = { bg = { 1, 1, 1, 0.04 }, border = { 0, 0, 0, 0 } },
        button = { bg = { 1, 1, 1, 0.08 }, border = { 0, 0, 0, 0 } },
    },
    -- EllesmereUI's window-skin palette. Windows get its shell instead (ApplyBackdrop); accent and font come from it live.
    ellesmere = {
        name = L["EllesmereUI"], accent = { 0.047, 0.824, 0.616 },
        window = { bg = { 0.08, 0.08, 0.08, 0.92 }, border = { 0.2, 0.2, 0.2, 1 } },
        panel = { bg = { 0.04, 0.04, 0.04, 0.85 }, border = { 0.2, 0.2, 0.2, 1 } },
        button = { bg = { 0.08, 0.08, 0.08, 0.92 }, border = { 0.2, 0.2, 0.2, 1 } },
    },
}

-- The host's own skin (host.skin = { key, name, accent, window, panel, button }) is listed first and is the default,
-- unless host.defaultSkin names another skin.
if host.skin then
    UI.skins[host.skin.key] = host.skin
    table.insert(UI.skinOrder, 1, host.skin.key)
end

-- EllesmereUI's skinning facade, set once it hands us one (EllesmereUI.RegisterSkin below).
UI.eui = nil
local function EUI()
    local S = UI.eui
    if S and UI.Opt("skin") == "ellesmere" and S.IsEnabled() then return S end
end
UI.EUI = EUI

function UI:SkinAvailable(key)
    if key == "ellesmere" then return UI.eui ~= nil and UI.eui.IsEnabled() end
    return UI.skins[key] ~= nil
end

local function Skin()
    local key = UI.Opt("skin")
    if key == "ellesmere" and not EUI() then return UI.skins[UI.DEFAULTS.skin] end
    return UI.skins[key] or UI.skins[UI.DEFAULTS.skin]
end
UI.ActiveSkin = Skin

local accentBuf = {}
function UI:GetAccent()
    local S = EUI()
    if S then
        accentBuf[1], accentBuf[2], accentBuf[3] = S.GetAccentColor()
        return accentBuf
    end
    return UI.Opt("accent") or Skin().accent
end

-- The accent as a color code for text ("|cffrrggbb"), for highlights inside a string.
function UI:AccentCode()
    local a = UI:GetAccent()
    return format("|cff%02x%02x%02x", a[1] * 255, a[2] * 255, a[3] * 255)
end

local skinned, texts, listeners, fontListeners, euiWidgets = {}, {}, {}, {}, {}

-- fn() runs after every skin, accent or font change, for things drawn with the accent outside a backdrop.
function UI:OnSkinChanged(fn)
    listeners[#listeners + 1] = fn
end

-- fn() runs after every font or font size change (and again on the retry a moment later), for layouts that depend on
-- the size of their text.
function UI:OnFontsChanged(fn)
    fontListeners[#fontListeners + 1] = fn
end

-- Marks a button as the current choice (open panel, open page): an accent border and a faint accent fill. A button
-- EllesmereUI painted (EUIButton) has no backdrop to color: it gets a faint accent wash and an accent line along its
-- bottom, as EllesmereUI's own tabs have.
function UI.SetSelected(b, on)
    b.selected = on and true or nil
    if b.libEUIButton and EUI() then
        local wash, line = b.libSelWash, b.libSelLine
        if not wash then
            if not b.selected then return end
            wash = b:CreateTexture(nil, "BACKGROUND", nil, 1)
            wash:SetPoint("TOPLEFT", 2, -2)
            wash:SetPoint("BOTTOMRIGHT", -2, 2)
            -- The line is the wash's bottom edge, over whatever else is drawn there, so the two read as one shape.
            line = b:CreateTexture(nil, "OVERLAY")
            line:SetHeight(2)
            line:SetPoint("BOTTOMLEFT", wash)
            line:SetPoint("BOTTOMRIGHT", wash)
            b.libSelWash, b.libSelLine = wash, line
        end
        local a = UI:GetAccent()
        wash:SetColorTexture(a[1], a[2], a[3], 0.22)
        line:SetColorTexture(a[1], a[2], a[3], 1)
        wash:SetShown(b.selected == true)
        line:SetShown(b.selected == true)
        return
    end
    if b.libSelWash then
        b.libSelWash:Hide()
        b.libSelLine:Hide()
    end
    -- Under the game's art (the Forever skin) a push button stays pressed and a box takes a faint accent fill.
    if b.libListArt and b.libListArt.on then return b.libListPaint(b) end
    if b.libTabArt and b.libTabArt.on then return b.libTabPaint(b) end
    if b.libRed and b.libRed.on then return b.libRedPaint(b) end
    if b.libFill and b.libFill:IsShown() then return b.libReskin(b) end
    local c = Skin().button
    local bg = c.bg
    if b.selected then
        local a = UI:GetAccent()
        b:SetBackdropColor(bg[1] * 0.75 + a[1] * 0.25, bg[2] * 0.75 + a[2] * 0.25, bg[3] * 0.75 + a[3] * 0.25, bg[4])
        b:SetBackdropBorderColor(a[1], a[2], a[3], 1)
    else
        b:SetBackdropColor(bg[1], bg[2], bg[3], bg[4])
        b:SetBackdropBorderColor(unpack(c.border))
    end
end

-- EllesmereUI's painters fade every texture already on a frame. Ours (icons, arrows, bars drawn on a button or a
-- window) come back after: Shown() gives what to bring back, Restore() does it.
local function Shown(f, skip)
    local keep = {}
    for _, r in ipairs({ f:GetRegions() }) do
        if r:IsObjectType("Texture") and r ~= skip and r:GetAlpha() > 0 then keep[r] = r:GetAlpha() end
    end
    return keep
end
local function Restore(keep)
    for r, alpha in pairs(keep) do r:SetAlpha(alpha) end
end

-- A button under the EllesmereUI skin is painted by EllesmereUI (S.Button): its flat fill, white hover and
-- pixel-edged border with rounded corners, the same in every one of its themes. Only real buttons: a plain frame
-- registered as "button" (a tile) keeps the palette's backdrop. Like its text boxes, the art stays until a reload.
--
-- EllesmereUI fades every texture on a button it painted, and does so again whenever one of the game's windows
-- opens (seen 2026-12-01: icons gone after opening a profession). So what we draw on the button, icons, arrows,
-- stripes and texts, lives on a frame of our own over it, b.libArt, at the button's own level so the layers still
-- stack as they did: what is on the button now moves there, and what its owner creates later is made there
-- (b:CreateTexture and b:CreateFontString are pointed at it). Hover-layer textures stay on the button, where the
-- hover is, and give way to EllesmereUI's own.
local BACKDROP_PIECES = { "TopLeftCorner", "TopRightCorner", "BottomLeftCorner", "BottomRightCorner", "TopEdge",
    "BottomEdge", "LeftEdge", "RightEdge", "Center" }
local function EUIButton(f, S)
    if not f.libEUIButton then
        f:SetBackdrop(nil)
        local art = CreateFrame("Frame", nil, f)
        art:SetAllPoints(f)
        art:SetFrameLevel(f:GetFrameLevel())
        local backdrop = {}
        for _, key in ipairs(BACKDROP_PIECES) do
            if f[key] then backdrop[f[key]] = true end
        end
        for _, r in ipairs({ f:GetRegions() }) do
            if not backdrop[r] and r:GetDrawLayer() ~= "HIGHLIGHT" then r:SetParent(art) end
        end
        S.Button(f)
        local create = f.CreateTexture
        f.CreateTexture = function(self, name, layer, ...)
            if layer == "HIGHLIGHT" then return create(self, name, layer, ...) end
            return art:CreateTexture(name, layer, ...)
        end
        f.CreateFontString = function(_, ...) return art:CreateFontString(...) end
        f.libArt = art
        f.libEUIButton = true
        UI.euiApplied = true
    end
    UI.SetSelected(f, f.selected)
end

---------------------------------------------------------------------------
-- EllesmereUI's window looks. Our windows match its Window Skins (Blizzard Skins+): the border's style, size and
-- color, which S.Shell draws, and the Corner Radius. S.Shell leaves other addons' windows square, so the corners are
-- rounded here, with EllesmereUI's own rounding (EllesmereUI.RoundCorners) and its saved settings
-- (EllesmereUIDB.blizzWin*). Neither is part of its public skinning API, so every use is guarded: where one is
-- missing or fails, the window stays square. Its Appearance themes (Clean, Soft, Bold and the rest) do not reach
-- its Window Skins, so they change nothing here either.
---------------------------------------------------------------------------
local BORDER_ATLAS = "AdventureMap_TopBorder" -- the art of the border frame S.Shell lays over a window

-- The border frame S.Shell made on a window, and that frame's atlas edge.
local function ShellBorder(f)
    for _, child in ipairs({ f:GetChildren() }) do
        for _, r in ipairs({ child:GetRegions() }) do
            if r:IsObjectType("Texture") and r:GetAtlas() == BORDER_ATLAS then return child, r end
        end
    end
end

-- The frame a chosen Border Style is drawn on: the backdrop frame EllesmereUI puts over the border frame.
local function StyledBorder(host)
    for _, child in ipairs({ host:GetChildren() }) do
        if child.SetBackdrop and child:IsShown() then return child end
    end
end

local roundOpts = { roots = {} }
local function RoundWindow(f)
    local E, db = EllesmereUI, EllesmereUIDB
    if not (E and E.RoundCorners and E.RoundedStyleOK) then return end
    local radius = EUI() and db and tonumber(db.blizzWinCornerRadius) or 0
    local host, edge, border, style
    if radius > 0 then
        host, edge = ShellBorder(f)
        style = db.blizzWinBorderTexture
        border = host and style and StyledBorder(host) or nil
        -- As for EllesmereUI's own windows: a border style that can't turn a corner (Pixels) leaves them square.
        if not host or (border and not E.RoundedStyleOK(style)) then radius = 0 end
    end
    if radius <= 0 then
        if f.libRounded then
            E.RoundCorners(f, 0)
            f.libRounded = nil
        end
        return
    end
    -- The body: what is drawn out to the window's corners. The shell's layers and ours sit on the window's
    -- BACKGROUND and BORDER layers (icons and other art, which a rounded mask would blank, are drawn above those),
    -- and the atlas edge while no Border Style replaces it. EllesmereUI takes nine at most.
    local list = {}
    for _, r in ipairs({ f:GetRegions() }) do
        if #list < 8 and r:IsObjectType("Texture") and r:GetAlpha() > 0 then
            local layer = r:GetDrawLayer()
            if layer == "BACKGROUND" or layer == "BORDER" then list[#list + 1] = r end
        end
    end
    if not border then list[#list + 1] = edge end
    -- Off first: a border painted again since the last pass is square, and an unchanged pass would leave it so.
    if f.libRounded then E.RoundCorners(f, 0) end
    roundOpts.textures, roundOpts.border, roundOpts.style = list, border, border and style or "solid"
    E.RoundCorners(f, radius, roundOpts)
    roundOpts.textures, roundOpts.border = nil, nil
    f.libRounded = true
end

local roundable = {}
local function RoundWindows()
    for _, f in ipairs(roundable) do
        if f:IsShown() then pcall(RoundWindow, f) end
    end
end

---------------------------------------------------------------------------
-- The Forever skin's art: the game's own, as its windows are built (Blizzard's SharedUIPanelTemplates.xml).
--   window  the metal frame of a panel without a portrait (nine-slice layout "ButtonFrameTemplateNoPortrait")
--           over the tiled rock background; the frame's art reaches a little outside the window, as the game's does
--   panel, input, and "button" frames that are no push button (cards, tiles, large icon buttons, drop-downs)
--           the inset box (layout "InsetFrameTemplate") over a dark fill
--   button  a push button up to RED_MAX_H tall: the red three-slice button (atlas "128-RedButton"), pressed while
--           held and while selected, gray while disabled, with the game's highlight on hover; a window's close
--           button (UI:WindowChrome) is the game's red X
--   tab     a button marked f.libTab = true, in a row along the top of what it switches: the game's tab art as
--           its top tabs have it (PanelTopTabButtonTemplate: the tab pieces upside down, three quarters high),
--           the selected tab in the raised, lit art
--   list    a button marked f.libList = true, an entry in a list of pages: no button art, only the game's own
--           bands behind the entry under the mouse and the selected one (its Options' category list)
--   arrow   a button marked f.libArrow = "prev" or "next" (the steps beside a number box): the game's gold page
--           arrows, as its own number spinner has (NumericInputSpinnerTemplate)
--   bar     a status bar given to UI:SkinBar: the profession window's bar frame and background around it
-- A frame can opt out: f.libBoxed = true makes a button the inset box whatever its size (drop-downs), and
-- f.libBare = true leaves a frame undrawn, for one whose owner draws it under this art (UI:UsesGameArt()).
---------------------------------------------------------------------------
local RED, RED_MAX_H = "128-RedButton", 32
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
        p:SetSize(62, 62)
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

local EXIT = { [""] = "RedButton-Exit", ["-Pressed"] = "RedButton-exit-pressed", ["-Disabled"] = "RedButton-Exit-Disabled" }
local function RedPaint(f)
    local r = f.libRed
    if not (r and r.on) then return end
    local post = not f:IsEnabled() and "-Disabled" or (r.down or f.selected) and "-Pressed" or ""
    -- A window's close button (UI:WindowChrome) is the game's: one piece of art, its own X in place of the label.
    -- Other buttons labeled X (a reset, a row's remove) are ordinary red buttons with their letter.
    local exit = f.libClose == true
    if r.exit ~= exit then
        r.exit = exit
        if f.text then f.text:SetAlpha(exit and 0 or 1) end
        r.center:SetShown(not exit)
        r.right:SetShown(not exit)
        r.glow:SetAtlas(exit and "RedButton-Highlight" or RED .. "-Highlight")
    end
    -- The label is the game's gold, white under the mouse, as its red buttons have it (r.over, set by the button's
    -- hover in Controls.lua). Only a label that was plain white: one its owner colored keeps its color.
    if f.text and r.gold == nil then
        local tr, tg, tb = f.text:GetTextColor()
        r.gold = tr > 0.99 and tg > 0.99 and tb > 0.99
    end
    if r.gold then
        if r.over and f:IsEnabled() then f.text:SetTextColor(1, 1, 1) else f.text:SetTextColor(1, 0.82, 0) end
    end
    local w, h = f:GetSize()
    if exit then
        r.left:SetAtlas(EXIT[post])
        r.left:SetTexCoord(0, 1, 0, 1)
        r.left:SetWidth(math.max(1, w))
        return
    end
    r.left:SetAtlas(RED .. "-Left" .. post)
    r.center:SetAtlas("_" .. RED .. "-Center" .. post)
    r.right:SetAtlas(RED .. "-Right" .. post)
    -- The end caps keep their shape at the button's height. Where the two together are wider than the button, they
    -- are cut down, not squeezed, as the game's ThreeSliceButtonMixin:UpdateScale does.
    local left, right = C_Texture.GetAtlasInfo(RED .. "-Left"), C_Texture.GetAtlasInfo(RED .. "-Right")
    local lw, rw = h * left.width / left.height, h * right.width / right.height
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
        r.left:SetTexCoord(0, nl / lw, 0, 1)
        r.left:SetWidth(nl)
        r.right:SetTexCoord(1 - nr / rw, 1, 0, 1)
        r.right:SetWidth(nr)
    else
        r.left:SetTexCoord(0, 1, 0, 1)
        r.left:SetWidth(lw)
        r.right:SetTexCoord(0, 1, 0, 1)
        r.right:SetWidth(rw)
    end
end

local function RedButton(f)
    local r = f.libRed
    if not r then
        r = { left = f:CreateTexture(nil, "BACKGROUND"), center = f:CreateTexture(nil, "BACKGROUND"),
            right = f:CreateTexture(nil, "BACKGROUND"), glow = f:CreateTexture(nil, "HIGHLIGHT") }
        r.left:SetPoint("TOPLEFT")
        r.left:SetPoint("BOTTOMLEFT")
        r.right:SetPoint("TOPRIGHT")
        r.right:SetPoint("BOTTOMRIGHT")
        r.center:SetPoint("TOPLEFT", r.left, "TOPRIGHT")
        r.center:SetPoint("BOTTOMRIGHT", r.right, "BOTTOMLEFT")
        r.glow:SetAtlas(RED .. "-Highlight")
        r.glow:SetBlendMode("ADD")
        r.glow:SetAllPoints()
        f.libRed, f.libRedPaint = r, RedPaint
        f:HookScript("OnMouseDown", function(s) r.down = true RedPaint(s) end)
        f:HookScript("OnMouseUp", function(s) r.down = nil RedPaint(s) end)
        f:HookScript("OnHide", function() r.down = nil end)
        f:HookScript("OnEnable", RedPaint)
        f:HookScript("OnDisable", RedPaint)
    end
    r.on, r.exit = true, nil
    for _, tex in pairs({ r.left, r.center, r.right, r.glow }) do tex:Show() end
    RedPaint(f)
end

-- A tab: three pieces for the resting look and three for the selected one, scaled to the button's height, with the
-- resting pieces again as a glow on hover.
local TAB_SHOWN = 0.75 -- how much of the art's height a top tab shows
-- The art is drawn larger than the button: a resting tab's body fills only about two thirds of its art's height
-- (measured in game, 2026-12-02), so at the button's own height it was too low for an icon. Grown this much, the
-- resting body is about five sixths of the button's height and the selected tab stands a little above its top.
UI.TAB_ART_GROW = 1.25
local function TabPaint(f)
    local t = f.libTabArt
    if not (t and t.on) then return end
    local on = f.selected == true
    local k = f:GetHeight() * UI.TAB_ART_GROW / (C_Texture.GetAtlasInfo("uiframe-tab-left").height * TAB_SHOWN)
    for _, set in ipairs({ t.rest, t.lit, t.glow }) do
        local name = set == t.lit and "uiframe-activetab-" or "uiframe-tab-"
        local info = C_Texture.GetAtlasInfo(name .. "left")
        local h, w = info.height * TAB_SHOWN * k, info.width * k
        local lx, rx = set == t.lit and -1 or -3, set == t.lit and 8 or 7
        set.left:SetSize(w, h)
        set.left:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", lx * k, 0)
        set.right:SetSize(C_Texture.GetAtlasInfo(name .. "right").width * k, h)
        set.right:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", rx * k, 0)
        set.center:SetHeight(h)
        local shown = set == t.lit and on or set ~= t.lit and not on
        for _, tex in pairs(set) do tex:SetShown(shown) end
    end
    -- A resting tab's body sits low in the button and the selected one stands taller: the label follows it, where
    -- it is anchored to the button (one anchored to an icon follows the icon, which its owner places).
    if f.text then
        if not t.text then
            t.text = {}
            for i = 1, f.text:GetNumPoints() do t.text[i] = { f.text:GetPoint(i) } end
            -- A plain white label takes the game's tab colors: gold, and white on the selected tab.
            local r, g, b = f.text:GetTextColor()
            t.colored = r > 0.99 and g > 0.99 and b > 0.99
        end
        if t.colored then
            if on then f.text:SetTextColor(1, 1, 1) else f.text:SetTextColor(1, 0.82, 0) end
        end
        local dy = on and 1 or -2
        f.text:ClearAllPoints()
        for _, p in ipairs(t.text) do
            f.text:SetPoint(p[1], p[2], p[3], p[4], p[5] + (p[2] == f and dy or 0))
        end
    end
end

local function TabArt(f)
    local t = f.libTabArt
    if not t then
        local function Set(prefix, layer, glow)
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
        t = { rest = Set("uiframe-tab-", "BACKGROUND"), lit = Set("uiframe-activetab-", "BACKGROUND"),
            glow = Set("uiframe-tab-", "HIGHLIGHT", true) }
        f.libTabArt, f.libTabPaint = t, TabPaint
    end
    t.on = true
    TabPaint(f)
end

-- A list entry: the game's hover band on its HIGHLIGHT layer and its active band while selected.
local function ListPaint(f)
    local l = f.libListArt
    if not (l and l.on) then return end
    l.active:SetShown(f.selected == true)
end
local function ListArt(f)
    local l = f.libListArt
    if not l then
        l = { active = f:CreateTexture(nil, "BACKGROUND"), hover = f:CreateTexture(nil, "HIGHLIGHT") }
        l.active:SetAtlas("Options_List_Active")
        l.active:SetAllPoints()
        l.hover:SetAtlas("Options_List_Hover")
        l.hover:SetAllPoints()
        f.libListArt, f.libListPaint = l, ListPaint
    end
    l.on = true
    l.hover:Show()
    ListPaint(f)
end

-- A step arrow: one texture over the button in place of its label, for its up, held and disabled looks.
local ARROWS = { prev = "Interface\\Buttons\\UI-SpellbookIcon-PrevPage", next = "Interface\\Buttons\\UI-SpellbookIcon-NextPage" }
local function ArrowPaint(f)
    local a = f.libArrowArt
    if not (a and a.on) then return end
    a.tex:SetTexture(ARROWS[f.libArrow] .. (not f:IsEnabled() and "-Disabled" or a.down and "-Down" or "-Up"))
end
local function ArrowArt(f)
    local a = f.libArrowArt
    if not a then
        a = { tex = f:CreateTexture(nil, "ARTWORK"), glow = f:CreateTexture(nil, "HIGHLIGHT") }
        -- The art is drawn a little larger than a 18 by 20 button, centered, as the game's 23 by 22 arrows are.
        a.tex:SetSize(24, 24)
        a.tex:SetPoint("CENTER")
        a.glow:SetTexture("Interface\\Buttons\\UI-Common-MouseHilight")
        a.glow:SetBlendMode("ADD")
        a.glow:SetAllPoints(a.tex)
        f.libArrowArt = a
        f:HookScript("OnMouseDown", function(s) a.down = true ArrowPaint(s) end)
        f:HookScript("OnMouseUp", function(s) a.down = nil ArrowPaint(s) end)
        f:HookScript("OnHide", function() a.down = nil end)
        f:HookScript("OnEnable", ArrowPaint)
        f:HookScript("OnDisable", ArrowPaint)
    end
    a.on = true
    a.tex:Show()
    a.glow:Show()
    if f.text then f.text:SetAlpha(0) end
    ArrowPaint(f)
end

-- Takes the game's art off a frame (another skin was picked, or a button changed between push button and box).
local function ArtOff(f, keepNine, keepRed, keepTab, keepArrow, keepList)
    if not keepNine then
        for _, n in pairs(f.libNines or {}) do n:Hide() end
        if f.libFill then f.libFill:Hide() end
        if f.libFillBase then f.libFillBase:Hide() end
        Portrait(f, nil)
    end
    local r = f.libRed
    if r and r.on and not keepRed then
        r.on, r.over = false, nil
        for _, tex in pairs({ r.left, r.center, r.right, r.glow }) do tex:Hide() end
        if r.exit and f.text then f.text:SetAlpha(1) end
        if r.gold then f.text:SetTextColor(1, 1, 1) end
        r.gold = nil
    end
    local l = f.libListArt
    if l and l.on and not keepList then
        l.on = false
        l.active:Hide()
        l.hover:Hide()
    end
    local a = f.libArrowArt
    if a and a.on and not keepArrow then
        a.on = false
        a.tex:Hide()
        a.glow:Hide()
        if f.text then f.text:SetAlpha(1) end
    end
    local t = f.libTabArt
    if t and t.on and not keepTab then
        t.on = false
        if t.text then
            f.text:ClearAllPoints()
            for _, p in ipairs(t.text) do f.text:SetPoint(unpack(p)) end
            if t.colored then f.text:SetTextColor(1, 1, 1) end
            t.text, t.colored = nil, nil
        end
        for _, set in ipairs({ t.rest, t.lit, t.glow }) do
            for _, tex in pairs(set) do tex:Hide() end
        end
    end
end

-- Status bars given to UI:SkinBar(bar). Their colors stay the caller's. Under EllesmereUI's skin they take its bar
-- texture (its Window Skins bar fill); under the game's art (the Forever skin) the profession window's bar frame
-- and background go around them, sized from the bar's height as that window's rank bar is built (BarFit).
local bars = {}
local BAR_FRAME, BAR_BG = "Profession-ProgressBar-frame", "Profession-ProgressBar-BG"
local function BarTexture()
    local fill = EllesmereUIDB and EllesmereUIDB.blizzWinBarFill
    local key = fill and fill.texture
    if not (EUI() and key) or key == "none" then return end
    local E = EllesmereUI
    if not (E.BuildBarTextureTables and E.ResolveTexturePath) then return end
    UI.euiBarTextures = UI.euiBarTextures or E.BuildBarTextureTables()
    return E.ResolveTexturePath(UI.euiBarTextures, key, nil)
end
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
local function ApplyBar(bar, path)
    bar:SetStatusBarTexture(path or WHITE)
    local on = Skin().art == "blizzard"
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
local function ApplyBars()
    local ok, path = pcall(BarTexture)
    for _, bar in ipairs(bars) do ApplyBar(bar, ok and path or nil) end
end
function UI:SkinBar(bar)
    bars[#bars + 1] = bar
    local ok, path = pcall(BarTexture)
    ApplyBar(bar, ok and path or nil)
    return bar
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
    box:SetShown(Skin().art == "blizzard")
    tabBoxes[#tabBoxes + 1] = box
    return box
end

-- Whether the active skin draws with the game's own art (the Forever skin), for an addon that draws some of its
-- frames itself under it (f.libBare).
function UI:UsesGameArt()
    return Skin().art == "blizzard"
end

-- Gives a window a portrait: a texture (an icon) shown in the round frame at its top left corner under the game's
-- art, which takes the corner about 58 across and 50 down; nil takes it away. Other skins show nothing.
function UI:SetPortrait(f, texture)
    f.libPortrait = texture
    UI:Reskin(f)
end

-- A window's title and its title bar buttons, given with UI:WindowChrome. Under the game's art they go where the
-- game's own windows have them: the title at the height of the frame's 20 high title bar, as far in from the left
-- as its window put it (right of a portrait), and the close button 28 across over the frame's top right corner
-- (UIPanelCloseButtonDefaultAnchorsMixin on this client), with the other title bar buttons the same size beside
-- it, as the game's minimize button is. Under every other skin they are where and as large as their window made
-- them.
local function Points(region)
    local points = {}
    for i = 1, region:GetNumPoints() do points[i] = { region:GetPoint(i) } end
    return points
end
local function Place(region, points)
    region:ClearAllPoints()
    for _, p in ipairs(points) do region:SetPoint(unpack(p)) end
end
local function Chrome(f)
    local c = f.libChrome
    local art = Skin().art == "blizzard"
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
            c.title:SetPoint("LEFT", f, "TOPLEFT", f.libPortrait and 62 or c.titleX, -11)
        else
            if c.titleParent then c.title:SetParent(c.titleParent) end
            Place(c.title, c.titlePoints)
        end
    end
    if c.close then
        if art then
            c.close:ClearAllPoints()
            c.close:SetPoint("TOPRIGHT", f, "TOPRIGHT", 2, 3)
            c.close:SetSize(28, 28)
        else
            Place(c.close, c.closePoints)
            c.close:SetSize(c.closeW, c.closeH)
        end
    end
    for i, e in ipairs(c.extras) do
        if art then e.button:SetSize(28, 28) else e.button:SetSize(e.w, e.h) end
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

local ApplyBackdrop
-- Draws a frame in the game's art. False where the skin doesn't use it.
local function GameArt(f)
    if Skin().art ~= "blizzard" then
        ArtOff(f)
        return false
    end
    f:SetBackdrop(nil)
    if f.libBare then
        ArtOff(f)
        return true
    end
    local kind = f.libKind
    if kind == "button" and not f.libSized then
        -- A button's size decides its art, and often comes after UI:Skin.
        f.libSized = true
        f:HookScript("OnSizeChanged", function(s) ApplyBackdrop(s) end)
    end
    if kind == "button" and f.libList then
        ArtOff(f, false, false, false, false, true)
        ListArt(f)
        return true
    end
    if kind == "button" and f.libArrow then
        ArtOff(f, false, false, false, true)
        ArrowArt(f)
        return true
    end
    if kind == "button" and f.libTab then
        ArtOff(f, false, false, true)
        TabArt(f)
        return true
    end
    if kind == "button" and f:IsObjectType("Button") and not f.libBoxed and f:GetHeight() <= RED_MAX_H then
        ArtOff(f, false, true)
        RedButton(f)
        return true
    end
    ArtOff(f, true, false)
    local fill = f.libFill
    if not fill then
        fill = f:CreateTexture(nil, "BACKGROUND", nil, -6)
        f.libFill, f.libReskin = fill, ApplyBackdrop
    end
    fill:ClearAllPoints()
    if kind == "window" then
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
    return true
end

function ApplyBackdrop(f)
    if f.libChrome then Chrome(f) end
    if f.libOpaque then
        -- A solid layer under the skin, so see-through skins stay readable over the game world.
        f.libBacking = f.libBacking or f:CreateTexture(nil, "BACKGROUND", nil, -8)
        f.libBacking:SetAllPoints()
        f.libBacking:Show()
        if UI.Opt("skin") == "classic" then
            f.libBacking:SetColorTexture(0.1, 0.07, 0.03, 1)
        else
            local bg = Skin().window.bg
            f.libBacking:SetColorTexture(bg[1], bg[2], bg[3], 1)
        end
    end
    if GameArt(f) then return end
    local S = f.libKind == "window" and EUI()
    if S then
        -- EllesmereUI draws the window itself; our backdrop would cover its art.
        f:SetBackdrop(nil)
        -- Shell fades every texture already on the frame. Ours come back after it; the opaque backing stays faded.
        local keep = Shown(f, f.libBacking)
        S.Shell(f)
        Restore(keep)
        -- Its own top bar is the texture on BACKGROUND sublevel -5; size it to our title strip.
        if not f.libTopBar then
            for _, r in ipairs({ f:GetRegions() }) do
                if r:IsObjectType("Texture") then
                    local layer, sub = r:GetDrawLayer()
                    if layer == "BACKGROUND" and sub == -5 then
                        f.libTopBar = r
                        break
                    end
                end
            end
        end
        if f.libTopBar then f.libTopBar:SetHeight(f.libTitleH or UI.TITLE_H) end
        UI.euiApplied = true
        -- Rounded as EllesmereUI's Corner Radius says, now and each time the window opens (the setting can change
        -- with no word to us).
        if not f.libRoundable then
            f.libRoundable = true
            roundable[#roundable + 1] = f
            f:HookScript("OnShow", function(s) pcall(RoundWindow, s) end)
        end
        pcall(RoundWindow, f)
        return
    end
    if f.libRounded then pcall(RoundWindow, f) end -- the skin was switched away: square again
    S = f.libKind == "button" and f:IsObjectType("Button") and EUI()
    if S then return EUIButton(f, S) end
    local c = Skin()[f.libKind] or Skin().panel
    local inset = c.inset or 1
    f:SetBackdrop({ bgFile = c.bgFile or WHITE, edgeFile = c.edgeFile or WHITE, edgeSize = c.edgeSize or 1,
        insets = { left = inset, right = inset, top = inset, bottom = inset } })
    if f.libKind == "input" then
        -- Text boxes: the panel colors, darker and solid so typed text reads well; the accent border while typing.
        f:SetBackdropColor(c.bg[1] * 0.55, c.bg[2] * 0.55, c.bg[3] * 0.55, 1)
        if f.libFocus then
            local a = UI:GetAccent()
            f:SetBackdropBorderColor(a[1], a[2], a[3], 1)
        else
            f:SetBackdropBorderColor(unpack(c.border))
        end
        return
    end
    local alpha = c.bg[4] * (f.libKind == "button" and 1 or UI.Opt("opacity"))
    f:SetBackdropColor(c.bg[1], c.bg[2], c.bg[3], alpha)
    f:SetBackdropBorderColor(unpack(c.border))
    if f.selected then UI.SetSelected(f, true) end
end

-- Draws a skinned frame again after its state changed (a text box gaining or losing focus).
function UI:Reskin(f) ApplyBackdrop(f) end

-- How far in from a window's edge its border art reaches (edge: what the art draws past the backdrop's inset), so
-- something drawn edge to edge, like a header's glow, stays inside it.
function UI:WindowEdge()
    if EUI() then return 1 end
    local c = Skin().window
    return c.edge or c.inset or 1
end

-- Edit boxes made from Blizzard's InputBoxTemplate that EllesmereUI restyles while its skin is on. Its styling can't
-- be undone without a reload. A box placed to allow for the template's caps, which EllesmereUI's square box doesn't
-- have, re-anchors itself in w.libEUILayout; a placeholder (UI:AddPlaceholder) follows the new text inset.
local PAD_INPUT = { padInput = true }
local function ApplyEUIWidget(w)
    local S = EUI()
    if not S then return end
    if w.libEUI == "check" then
        -- A check box from UICheckButtonTemplate: EllesmereUI's dark box and accent tick.
        if not w.libEUIDone then S.Checkbox(w) end
        UI.euiApplied = true
        w.libEUIDone = true
        return
    end
    S.EditBox(w, w.libEUI == "editbox" and PAD_INPUT or nil)
    UI.euiApplied = true
    w.libEUIDone = true
    if w.libEUILayout then w.libEUILayout() end
    if w.libPlaceholder then w.libPlaceholder() end
end

-- The same boxes under a skin with squareInputs (Blackout): the template's rounded art gives way to a flat box in the
-- skin's text box colors, with the accent border while typing. It covers what the template drew, left cap included,
-- so nothing moves, and it comes off again with the skin. Not over EllesmereUI's styling, which stays until a reload.
local TEMPLATE_ART = { "Left", "Middle", "Right" }
local CAP = 5 -- how far left of the box the template's left cap reaches
local function ApplySquareInput(w)
    local on = Skin().squareInputs == true and not w.libEUIDone
    local box = w.libSquare
    if not (on or box) then return end
    if not box then
        box = { w:CreateTexture(nil, "BACKGROUND"), w:CreateTexture(nil, "BORDER"), w:CreateTexture(nil, "BORDER"),
            w:CreateTexture(nil, "BORDER"), w:CreateTexture(nil, "BORDER") }
        local fill, top, bottom, left, right = unpack(box)
        fill:SetPoint("TOPLEFT", -CAP, 0)
        fill:SetPoint("BOTTOMRIGHT")
        top:SetPoint("TOPLEFT", fill)
        top:SetPoint("TOPRIGHT", fill)
        bottom:SetPoint("BOTTOMLEFT", fill)
        bottom:SetPoint("BOTTOMRIGHT", fill)
        left:SetPoint("TOPLEFT", fill)
        left:SetPoint("BOTTOMLEFT", fill)
        right:SetPoint("TOPRIGHT", fill)
        right:SetPoint("BOTTOMRIGHT", fill)
        top:SetHeight(1)
        bottom:SetHeight(1)
        left:SetWidth(1)
        right:SetWidth(1)
        w.libSquare = box
        w:HookScript("OnEditFocusGained", ApplySquareInput)
        w:HookScript("OnEditFocusLost", ApplySquareInput)
    end
    for _, key in ipairs(TEMPLATE_ART) do w[key]:SetAlpha(on and 0 or 1) end
    local c = Skin().panel
    local border = c.border
    if w:HasFocus() then border = UI:GetAccent() end
    for i, tex in ipairs(box) do
        tex:SetShown(on)
        if i == 1 then
            tex:SetColorTexture(c.bg[1] * 0.55, c.bg[2] * 0.55, c.bg[3] * 0.55, 1)
        else
            tex:SetColorTexture(border[1], border[2], border[3], 1)
        end
    end
end

-- Registers an edit box made from Blizzard's InputBoxTemplate, or a check box made from UICheckButtonTemplate, so
-- the skin can restyle it. kind: "editbox" (left-aligned text), "numbox" (centered number) or "check". Call after
-- anchoring.
function UI:EUIWidget(w, kind)
    if not w then return end
    w.libEUI = kind
    euiWidgets[#euiWidgets + 1] = w
    ApplyEUIWidget(w)
    if kind ~= "check" then ApplySquareInput(w) end
end

-- opaque: a solid layer under the skin, for windows that sit over the game world (see-through skins stay readable).
function UI:Skin(f, kind, opaque)
    f.libKind = kind or "panel"
    f.libOpaque = opaque or nil
    skinned[#skinned + 1] = f
    ApplyBackdrop(f)
    return f
end

-- A soft dark shadow around the outside of a floating window, so its edges stand out against the window behind it.
-- Rings of black fading outward, drawn under the frame's own art; they hide and show with the frame.
local SHADOW_STEPS = 6

function UI:Shadow(f, size)
    size = size or 14
    local step = size / SHADOW_STEPS
    for i = 1, SHADOW_STEPS do
        local inner, outer = (i - 1) * step, i * step
        local a = 0.45 * ((SHADOW_STEPS - i + 1) / SHADOW_STEPS) ^ 2
        local function Band(p1, x1, y1, p2, x2, y2)
            local t = f:CreateTexture(nil, "BACKGROUND", nil, -8)
            t:SetColorTexture(0, 0, 0, a)
            t:SetPoint("TOPLEFT", f, p1, x1, y1)
            t:SetPoint("BOTTOMRIGHT", f, p2, x2, y2)
        end
        Band("TOPLEFT", -outer, outer, "TOPRIGHT", outer, inner)               -- top, corners included
        Band("BOTTOMLEFT", -outer, -inner, "BOTTOMRIGHT", outer, -outer)       -- bottom, corners included
        Band("TOPLEFT", -outer, inner, "BOTTOMLEFT", -inner, -inner)           -- left
        Band("TOPRIGHT", inner, inner, "BOTTOMRIGHT", outer, -inner)           -- right
    end
    return f
end

---------------------------------------------------------------------------
-- Stacking. Three tiers, so a window opened from another always shows in front of it:
--   main  (HIGH)              the main window
--   child (DIALOG)            windows opened from it or by events: forms, options, the addon's other windows
--   popup (FULLSCREEN_DIALOG) confirmations, prompts and drop-down menus, which can open over any of the above
-- Each window is toplevel and raises itself when shown, so within a tier the last one opened or clicked is in front.
---------------------------------------------------------------------------
UI.STRATA = { main = "HIGH", child = "DIALOG", popup = "FULLSCREEN_DIALOG" }

function UI:Layer(f, tier)
    f:SetFrameStrata(UI.STRATA[tier])
    f:SetToplevel(true)
    f:HookScript("OnShow", f.Raise)
    return f
end

---------------------------------------------------------------------------
-- Fonts
---------------------------------------------------------------------------
-- size: "small", "normal", "title", "gold" (normal size in gold) or a number of points added to the font size.
local DELTAS = { small = -2, normal = 0, title = 4, gold = 0 }

local function SetFontSafe(fs)
    local size = UI.Opt("fontSize") + fs.libDelta
    local path, flag = UI.Opt("font"), ""
    if path == UI.GAME_FONT then path = STANDARD_TEXT_FONT end
    local S = EUI()
    if S then path, flag = S.GetFont() end
    -- A font file that isn't there raises an error on this client rather than returning false (EllesmereUI 9.9.5
    -- renamed its fonts and still handed out an old path), so the call is guarded and falls back to the game's font.
    local ok, set = pcall(fs.SetFont, fs, path, size, flag or "")
    if not ok or set == false then fs:SetFont(STANDARD_TEXT_FONT, size, "") end
end

-- Gives a font string or edit box the chosen font at a size, and keeps it following font changes.
function UI:Font(obj, size)
    obj.libDelta = type(size) == "number" and size or DELTAS[size or "normal"] or 0
    texts[#texts + 1] = obj
    SetFontSafe(obj)
end

function UI:Text(parent, size, justify)
    local fs = parent:CreateFontString(nil, "OVERLAY")
    UI:Font(fs, size)
    fs:SetJustifyH(justify or "LEFT")
    -- host.textWraps: texts wrap unless told not to (the game's default); otherwise they stay on one line.
    if not host.textWraps then fs:SetWordWrap(false) end
    fs:SetShadowColor(0, 0, 0, 1)
    fs:SetShadowOffset(1, -1)
    if size == "gold" or size == "title" then fs:SetTextColor(unpack(UI.colors.gold)) else fs:SetTextColor(1, 1, 1) end
    return fs
end

local function ApplyAllFonts()
    for _, fs in ipairs(texts) do SetFontSafe(fs) end
    for _, fn in ipairs(fontListeners) do fn() end
end

-- A font file the game hasn't used yet may not draw on the first pass, so the fonts are applied again a moment later.
function UI:ApplyFonts()
    ApplyAllFonts()
    if UI.fontsRetry then return end
    UI.fontsRetry = true
    C_Timer.After(0.3, function()
        UI.fontsRetry = false
        ApplyAllFonts()
    end)
end

function UI:ApplySkin()
    for _, f in ipairs(skinned) do ApplyBackdrop(f) end
    for _, w in ipairs(euiWidgets) do
        ApplyEUIWidget(w)
        if w.libEUI ~= "check" then ApplySquareInput(w) end
    end
    ApplyBars()
    for _, box in ipairs(tabBoxes) do box:SetShown(Skin().art == "blizzard") end
    UI:ApplyFonts()
    for _, fn in ipairs(listeners) do fn() end
end

if EllesmereUI and EllesmereUI.RegisterSkin then
    -- Runs at login, and only while EllesmereUI's third-party skinning is on for this addon.
    EllesmereUI.RegisterSkin(host.name, function(S)
        UI.eui = S
        -- Adopt its look the first time it's seen; the Skin option can switch away afterwards.
        local ui = host.options()
        if not ui.euiAdopted then ui.euiAdopted, ui.skin = true, "ellesmere" end
        S.OnLooksChanged(function() if EUI() then UI:ApplySkin() end end)
        -- Its window styles (corner radius, border) refresh through this function when a setting or a theme is
        -- picked; the corners follow a moment later, once it has painted the borders again.
        if EllesmereUI._WSkinRefreshStyles then
            hooksecurefunc(EllesmereUI, "_WSkinRefreshStyles", function()
                if EUI() then C_Timer.After(0, RoundWindows) end
            end)
        end
        UI:ApplySkin()
        if ns.Options and ns.Options.frame then ns.Options:Refresh() end
    end)
end
