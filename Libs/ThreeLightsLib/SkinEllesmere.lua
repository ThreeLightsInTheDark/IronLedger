--[[
ThreeLightsLib: the EllesmereUI skin. While EllesmereUI is installed and its third-party skinning is on for the addon,
our windows match its Window Skins: its shell and rounded corners on windows, its own painting on buttons, check
boxes and text boxes, its bar texture, accent and font. Without EllesmereUI the skin is not offered.

What EllesmereUI paints can't be taken off again without a reload (the skin's needsReload).
]]
local _, ns = ...
local host = ns.LibHost
local L = host.L
local UI = ns.UI

-- EllesmereUI's skinning facade, set once it hands us one (EllesmereUI.RegisterSkin below). An addon can use it to
-- paint a frame of its own on one of EllesmereUI's windows.
UI.eui = nil

-- EllesmereUI's window-skin palette, for what it doesn't paint itself (panels, tiles).
local skin = {
    name = L["EllesmereUI"], accent = { 0.047, 0.824, 0.616 }, painter = "ellesmere",
    window = { bg = { 0.08, 0.08, 0.08, 0.92 }, border = { 0.2, 0.2, 0.2, 1 } },
    panel = { bg = { 0.04, 0.04, 0.04, 0.85 }, border = { 0.2, 0.2, 0.2, 1 } },
    button = { bg = { 0.08, 0.08, 0.08, 0.92 }, border = { 0.2, 0.2, 0.2, 1 } },
}
UI.skins.ellesmere = skin

function skin.available()
    return UI.eui ~= nil and UI.eui.IsEnabled()
end

-- The facade while the skin is on.
local function EUI()
    if UI.ActiveSkin() == skin then return UI.eui end
end

local accentBuf = {}
function skin.liveAccent()
    accentBuf[1], accentBuf[2], accentBuf[3] = UI.eui.GetAccentColor()
    return accentBuf
end

function skin.liveFont()
    return UI.eui.GetFont()
end

-- EllesmereUI's painters fade every texture already on a frame. Ours (icons, arrows, bars drawn on a window) come
-- back after: Shown() gives what to bring back, Restore() does it.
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

---------------------------------------------------------------------------
-- Buttons. A button is painted by EllesmereUI (S.Button): its flat fill, white hover and pixel-edged border with
-- rounded corners, the same in every one of its themes. Only real buttons: a plain frame registered as "button"
-- (a tile) keeps the palette's backdrop.
--
-- EllesmereUI fades every texture on a button it painted, and does so again whenever one of the game's windows
-- opens (seen 2026-12-01: icons gone after opening a profession). So what we draw on the button, icons, arrows,
-- stripes and texts, lives on a frame of our own over it, b.libArt, at the button's own level so the layers still
-- stack as they did: what is on the button now moves there, and what its owner creates later is made there
-- (b:CreateTexture and b:CreateFontString are pointed at it). Hover-layer textures stay on the button, where the
-- hover is, and give way to EllesmereUI's own.
---------------------------------------------------------------------------
local BACKDROP_PIECES = { "TopLeftCorner", "TopRightCorner", "BottomLeftCorner", "BottomRightCorner", "TopEdge",
    "BottomEdge", "LeftEdge", "RightEdge", "Center" }

-- A selected button has no backdrop to color: it gets a faint accent wash and an accent line along its bottom, as
-- EllesmereUI's own tabs have.
local function Select(b)
    if not b.libEUIButton then return false end
    local wash, line = b.libSelWash, b.libSelLine
    if not wash then
        if not b.selected then return true end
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
    return true
end

local function PaintButton(f, S)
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
        skin.needsReload = true
    end
    Select(f)
end

---------------------------------------------------------------------------
-- Windows. Ours match EllesmereUI's Window Skins (Blizzard Skins+): the border's style, size and color, which
-- S.Shell draws, and the Corner Radius. S.Shell leaves other addons' windows square, so the corners are rounded
-- here, with EllesmereUI's own rounding (EllesmereUI.RoundCorners) and its saved settings (EllesmereUIDB.blizzWin*).
-- Neither is part of its public skinning API, so every use is guarded: where one is missing or fails, the window
-- stays square. Its Appearance themes (Clean, Soft, Bold and the rest) do not reach its Window Skins, so they
-- change nothing here either.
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
local function StyledBorder(border)
    for _, child in ipairs({ border:GetChildren() }) do
        if child.SetBackdrop and child:IsShown() then return child end
    end
end

local roundOpts = { roots = {} }
local function RoundWindow(f)
    local E, db = EllesmereUI, EllesmereUIDB
    if not (E and E.RoundCorners and E.RoundedStyleOK) then return end
    local radius = EUI() and db and tonumber(db.blizzWinCornerRadius) or 0
    local shell, edge, border, style
    if radius > 0 then
        shell, edge = ShellBorder(f)
        style = db.blizzWinBorderTexture
        border = shell and style and StyledBorder(shell) or nil
        -- As for EllesmereUI's own windows: a border style that can't turn a corner (Pixels) leaves them square.
        if not shell or (border and not E.RoundedStyleOK(style)) then radius = 0 end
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

local function PaintWindow(f, S)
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
    skin.needsReload = true
    -- Rounded as EllesmereUI's Corner Radius says, now and each time the window opens (the setting can change
    -- with no word to us).
    if not f.libRoundable then
        f.libRoundable = true
        roundable[#roundable + 1] = f
        f:HookScript("OnShow", function(s) pcall(RoundWindow, s) end)
    end
    pcall(RoundWindow, f)
end

-- A status bar takes EllesmereUI's bar texture (its Window Skins bar fill).
local function BarTexture()
    local fill = EllesmereUIDB and EllesmereUIDB.blizzWinBarFill
    local key = fill and fill.texture
    if not key or key == "none" then return end
    local E = EllesmereUI
    if not (E.BuildBarTextureTables and E.ResolveTexturePath) then return end
    UI.euiBarTextures = UI.euiBarTextures or E.BuildBarTextureTables()
    return E.ResolveTexturePath(UI.euiBarTextures, key, nil)
end

local PAD_INPUT = { padInput = true }

UI.AddPainter("ellesmere", {
    paint = function(f)
        local S = UI.eui
        if f.libKind == "window" then
            PaintWindow(f, S)
            return true
        end
        if f.libKind == "button" and f:IsObjectType("Button") then
            PaintButton(f, S)
            return true
        end
        return false
    end,
    -- The skin was switched away: square corners again, and no selection wash. The rest stays until a reload.
    clear = function(f)
        if f.libRounded then pcall(RoundWindow, f) end
        if f.libSelWash then
            f.libSelWash:Hide()
            f.libSelLine:Hide()
        end
    end,
    select = Select,
    -- A painted button has EllesmereUI's own hover and no backdrop border to light.
    hover = function(b) return b.libEUIButton == true end,
    -- A check box gets EllesmereUI's dark box and accent tick; an edit box its flat square box, without the
    -- template's caps.
    input = function(w)
        local S = UI.eui
        if w.libInput == "check" then
            if not w.libPainted then S.Checkbox(w) end
        else
            S.EditBox(w, w.libInput == "editbox" and PAD_INPUT or nil)
        end
        skin.needsReload = true
        return true
    end,
    bar = function(_, on)
        if not on then return end
        local ok, path = pcall(BarTexture)
        return ok and path or nil
    end,
})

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
