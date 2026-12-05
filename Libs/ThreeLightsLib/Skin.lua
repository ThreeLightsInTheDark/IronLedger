--[[
ThreeLightsLib: skins, fonts, the accent color and window stacking. Every frame is registered with UI:Skin(frame, kind),
kind = "window" | "panel" | "button" | "input", and every text is made with UI:Text, so changing the skin, accent,
font or font size restyles everything already built.

A skin is a table of colors (UI.skins). One that draws frames with art of its own names a painter, which
SkinEllesmere.lua and SkinForever.lua register (UI.painters): this file knows no skin by name.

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
-- Skins. Each has a name, an accent and the colors of a window, a panel and a button. Optional fields:
--   window.bgFile, edgeFile, edgeSize, inset, edge   a backdrop from art in place of flat colors
--   backing        the color of the solid layer under a window made opaque (UI:Skin's third argument), where the
--                  window's own background color won't do
--   squareInputs   text boxes made from the game's template are drawn as flat boxes
--   painter        the key of the painter that draws its frames (UI.painters)
--   gameArt        it draws with the game's own art (UI:UsesGameArt)
--   available()    false while the skin can't be used; it is then left out of the list
--   liveAccent(), liveFont()   the accent and font come from elsewhere while the skin is on (UI:ThemeLocked)
--   needsReload    set once the skin has drawn something that only a reload takes off again
-- "forever" and "ellesmere" are added by their own files.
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
    classic = {
        name = L["Classic"], accent = { 1, 0.82, 0 }, backing = { 0.1, 0.07, 0.03 },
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
}

-- The host's own skin (host.skin = { key, name, accent, window, panel, button }) is listed first and is the default,
-- unless host.defaultSkin names another skin.
if host.skin then
    UI.skins[host.skin.key] = host.skin
    table.insert(UI.skinOrder, 1, host.skin.key)
end

function UI:SkinAvailable(key)
    local s = UI.skins[key]
    return s ~= nil and (not s.available or s.available())
end

-- The skin in use: the chosen one, or the default while that one can't be used.
local function Skin()
    local s = UI.skins[UI.Opt("skin")]
    if not s or (s.available and not s.available()) then return UI.skins[UI.DEFAULTS.skin] end
    return s
end
UI.ActiveSkin = Skin

-- Whether the active skin draws with the game's own art (the Forever skin), for an addon that lays a window out
-- around that art or draws some of its frames itself under it (UI:SetLook(f, "bare")).
function UI:UsesGameArt()
    return Skin().gameArt == true
end

-- Whether the active skin sets the font and the accent itself, so the options for them have no effect.
function UI:ThemeLocked()
    return Skin().liveAccent ~= nil
end

function UI:GetAccent()
    local s = Skin()
    if s.liveAccent then return s.liveAccent() end
    return UI.Opt("accent") or s.accent
end

-- The accent as a color code for text ("|cffrrggbb"), for highlights inside a string.
function UI:AccentCode()
    local a = UI:GetAccent()
    return format("|cff%02x%02x%02x", a[1] * 255, a[2] * 255, a[3] * 255)
end

local skinned, texts, listeners, fontListeners, inputs, bars = {}, {}, {}, {}, {}, {}

-- fn() runs after every skin, accent or font change, for things drawn with the accent outside a backdrop.
function UI:OnSkinChanged(fn)
    listeners[#listeners + 1] = fn
end

-- fn() runs after every font or font size change (and again on the retry a moment later), for layouts that depend on
-- the size of their text.
function UI:OnFontsChanged(fn)
    fontListeners[#fontListeners + 1] = fn
end

---------------------------------------------------------------------------
-- Painters. A painter draws frames for the skins that name it, in place of the flat backdrop below. Each is a
-- table of functions, all but paint and clear optional:
--   paint(f)       draws a skinned frame; true when it did, false to leave the frame to the backdrop
--   clear(f)       takes its drawing off a frame, while another skin is on
--   select(b)      draws a button's selected state (b.selected); true when it did
--   hover(b, over) draws a button's hover; true when it did
--   input(w)       restyles a box registered with UI:SkinInput; true when it did
--   bar(bar, on)   dresses a status bar given to UI:SkinBar (on: this painter's skin is active); may return the
--                  bar's texture
---------------------------------------------------------------------------
local painters, painterList = {}, {}
UI.painters = painters

function UI.AddPainter(key, painter)
    painters[key] = painter
    painterList[#painterList + 1] = painter
end

local function Painter()
    return painters[Skin().painter]
end

-- Marks a button as the current choice (open panel, open page): an accent border and a faint accent fill, or what
-- the skin's painter draws for it.
function UI.SetSelected(b, on)
    b.selected = on and true or nil
    local p = Painter()
    if p and p.select and p.select(b) then return end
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

-- A button's hover: the accent on its border, kept while it is selected, or what the skin's painter draws.
function UI.SetHover(b, over)
    local p = Painter()
    if p and p.hover and p.hover(b, over) then return end
    if over then
        if b:IsEnabled() then b:SetBackdropBorderColor(unpack(UI:GetAccent())) end
    else
        b:SetBackdropBorderColor(unpack(b.selected and UI:GetAccent() or Skin().button.border))
    end
end

local function ApplyBackdrop(f)
    local skin = Skin()
    if f.libOpaque then
        -- A solid layer under the skin, so see-through skins stay readable over the game world.
        f.libBacking = f.libBacking or f:CreateTexture(nil, "BACKGROUND", nil, -8)
        f.libBacking:SetAllPoints()
        f.libBacking:Show()
        local bg = skin.backing or skin.window.bg
        f.libBacking:SetColorTexture(bg[1], bg[2], bg[3], 1)
    end
    local active = painters[skin.painter]
    for _, p in ipairs(painterList) do
        if p ~= active then p.clear(f) end
    end
    if active and active.paint(f) then return end
    local c = skin[f.libKind] or skin.panel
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

-- opaque: a solid layer under the skin, for windows that sit over the game world (see-through skins stay readable).
function UI:Skin(f, kind, opaque)
    f.libKind = kind or "panel"
    f.libOpaque = opaque or nil
    skinned[#skinned + 1] = f
    ApplyBackdrop(f)
    return f
end

-- Says what a skinned frame is, where its kind alone doesn't, for a skin that draws those differently (only the
-- Forever skin does; under the others every look is the kind's flat box). look:
--   "tab"            a button in a row along the top of what it switches (UI:Tabs makes these)
--   "list"           a button that is an entry in a list of pages
--   "prev", "next"   a button that steps a value down or up
--   "box"            a button that is a choice or a card, not an action: never a push button, whatever its size
--   "bare"           a frame its owner draws itself under the game's art (UI:UsesGameArt())
--   nil              back to the kind's own look
-- Before or after UI:Skin. Returns f.
function UI:SetLook(f, look)
    if f.libLook ~= look then
        f.libLook = look
        if f.libKind then ApplyBackdrop(f) end
    end
    return f
end

-- How far in from a window's edge its border art reaches (edge: what the art draws past the backdrop's inset), so
-- something drawn edge to edge, like a header's glow, stays inside it.
function UI:WindowEdge()
    local c = Skin().window
    return c.edge or c.inset or 1
end

-- The glow of a window's title strip: the accent fading to the right over the top `height` of window f, with a thin
-- accent rule under it. Kept inside the skin's border and in the accent color, and hidden under the game's art,
-- whose own title bar takes its place. opts: width (the glow's; default the window's), glow and rule (their
-- alphas), layer and sublevel (the glow's draw layer). Returns the glow and the rule.
function UI:TitleGlow(f, height, opts)
    opts = opts or {}
    local glow = f:CreateTexture(nil, opts.layer or "BACKGROUND", nil, opts.sublevel or 1)
    glow:SetTexture(UI.FADE)
    local rule = f:CreateTexture(nil, "ARTWORK")
    rule:SetHeight(1)
    local function Fit()
        local a, edge, art = UI:GetAccent(), UI:WindowEdge(), UI:UsesGameArt()
        glow:ClearAllPoints()
        glow:SetPoint("TOPLEFT", edge, -edge)
        if opts.width then glow:SetWidth(opts.width) else glow:SetPoint("TOPRIGHT", -edge, -edge) end
        glow:SetHeight(height - edge)
        rule:ClearAllPoints()
        rule:SetPoint("TOPLEFT", edge, -height)
        rule:SetPoint("TOPRIGHT", -edge, -height)
        glow:SetVertexColor(a[1], a[2], a[3], opts.glow or 0.3)
        rule:SetColorTexture(a[1], a[2], a[3], opts.rule or 0.6)
        glow:SetShown(not art)
        rule:SetShown(not art)
    end
    Fit()
    UI:OnSkinChanged(Fit)
    return glow, rule
end

---------------------------------------------------------------------------
-- Status bars given to UI:SkinBar(bar): flat, or dressed by the skin's painter (EllesmereUI's bar texture, the
-- game's bar frame). Their colors stay the caller's.
---------------------------------------------------------------------------
local function ApplyBar(bar)
    local active, texture = Painter(), nil
    for _, p in ipairs(painterList) do
        if p.bar then texture = p.bar(bar, p == active) or texture end
    end
    bar:SetStatusBarTexture(texture or WHITE)
end

function UI:SkinBar(bar)
    bars[#bars + 1] = bar
    ApplyBar(bar)
    return bar
end

---------------------------------------------------------------------------
-- Boxes made from the game's templates: an edit box from InputBoxTemplate, a check box from UICheckButtonTemplate.
-- They keep the game's look unless the skin restyles them: a painter (EllesmereUI's flat box and tick, which stay
-- until a reload), or a skin with squareInputs (Blackout).
---------------------------------------------------------------------------
local CAP = 5 -- how far left of an edit box the template's left cap reaches

-- A restyled box has no cap; one in the template's art has.
local function Refit(w)
    for _, fn in ipairs(w.libRefits or {}) do fn(w.libPainted and 0 or CAP) end
end

-- Under a skin with squareInputs the template's rounded art gives way to a flat box in the skin's text box colors,
-- with the accent border while typing. It covers what the template drew, left cap included, so nothing moves, and
-- it comes off again with the skin. Not over a painter's styling, which stays until a reload.
local TEMPLATE_ART = { "Left", "Middle", "Right" }
local function ApplySquareInput(w)
    local on = Skin().squareInputs == true and not w.libPainted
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

local function ApplyInput(w)
    local p = Painter()
    if p and p.input and p.input(w) then
        w.libPainted = true
        Refit(w)
        if w.libPlaceholder then w.libPlaceholder() end
    end
    if w.libInput ~= "check" then ApplySquareInput(w) end
end

-- Registers an edit box made from InputBoxTemplate so the skin can restyle it. kind: "editbox" (left-aligned text)
-- or "numbox" (centered number). Call it once the box is anchored: a restyle reads its anchors.
function UI:SkinInput(w, kind)
    w.libInput = kind
    inputs[#inputs + 1] = w
    ApplyInput(w)
    return w
end

-- For what is placed to allow for the template's left cap, which is drawn outside the box: refit(cap) anchors it,
-- cap being how far the cap reaches (5; 0 once a skin has restyled the box into a square one). It runs now and
-- after each restyle of the box.
function UI:AddRefit(w, refit)
    w.libRefits = w.libRefits or {}
    w.libRefits[#w.libRefits + 1] = refit
    refit(w.libPainted and 0 or CAP)
end

-- A check box from the game's template, 24 across, registered with the skin. The caller anchors it.
function UI:CheckBox(parent)
    local cb = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
    cb:SetSize(24, 24)
    cb.libInput = "check"
    inputs[#inputs + 1] = cb
    ApplyInput(cb)
    return cb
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
    local s = Skin()
    if s.liveFont then path, flag = s.liveFont() end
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
    for _, w in ipairs(inputs) do ApplyInput(w) end
    for _, bar in ipairs(bars) do ApplyBar(bar) end
    UI:ApplyFonts()
    for _, fn in ipairs(listeners) do fn() end
end
