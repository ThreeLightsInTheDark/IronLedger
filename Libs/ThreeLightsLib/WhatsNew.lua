--[[
ThreeLightsLib: the What's New window. At the first login after an update, a short list of the main changes (the full
list is the changelog). It shows every version's notes the player hasn't seen yet, oldest first, with Next stepping on
to the newest, so updating past versions still shows each one's notes once, and an update without notes of its own
shows nothing. UI:ShowWhatsNew() shows the newest notes again; Older and Newer step through the earlier versions'.

The addon sets it up once, at load, with UI:SetupWhatsNew(o):
  notes        [version] = { { icon (in Interface\Icons), heading, text }, ... }; the texts are looked up in the
               addon's locale
  getSeen()    the version last logged in with (nil before the first); setSeen(version) records it
  fresh()      true on a new install: its first login only notes the version (optional; nil shows the notes)
  icon         the window's logo
]]
local _, ns = ...
local host = ns.LibHost
local L = host.L
local UI = ns.UI

local VERSION = C_AddOns.GetAddOnMetadata(host.name, "Version")
local TITLE = C_AddOns.GetAddOnMetadata(host.name, "Title") or host.name
local opts -- UI:SetupWhatsNew's

-- Whether version a comes before version b ("0.9.4" before "0.10.0": compared number by number, not as text).
local function Before(a, b)
    local x, y = {}, {}
    for n in tostring(a):gmatch("%d+") do x[#x + 1] = tonumber(n) end
    for n in tostring(b):gmatch("%d+") do y[#y + 1] = tonumber(n) end
    for i = 1, math.max(#x, #y) do
        local p, q = x[i] or 0, y[i] or 0
        if p ~= q then return p < q end
    end
    return false
end

-- The newest version with notes that is no newer than this one and newer than `after` (nil: any); nil when none.
local function NewestNotes(after)
    local best
    for v in pairs(opts.notes) do
        if not Before(VERSION, v) and (not after or Before(after, v)) and (not best or Before(best, v)) then best = v end
    end
    return best
end

-- The oldest version with notes that is no newer than this one and newer than `after`; nil when none.
local function OldestNotes(after)
    local best
    for v in pairs(opts.notes) do
        if not Before(VERSION, v) and Before(after, v) and (not best or Before(v, best)) then best = v end
    end
    return best
end

-- The versions with notes, up to this one, oldest first.
local function Versions()
    local out = {}
    for v in pairs(opts.notes) do
        if not Before(VERSION, v) then out[#out + 1] = v end
    end
    table.sort(out, Before)
    return out
end

local W, PAD, GAP = 500, 18, 12
local ICON, ICON_GAP = 34, 12 -- each highlight's icon, and the room between it and the text
local LOGO = 40

local frame

-- "Welcome back, <name>", the name in the character's class color.
local function Welcome()
    local _, class = UnitClass("player")
    local c = class and C_ClassColor.GetClassColor(class)
    local name = UnitName("player")
    return L["Welcome back, %s"]:format(c and c:WrapTextInColorCode(name) or name)
end

local function Create()
    local name = host.name .. "WhatsNew"
    local f = CreateFrame("Frame", name, UIParent, "BackdropTemplate")
    f:SetWidth(W)
    f:SetPoint("CENTER", 0, 40)
    -- Strata: set each time it opens (UI:ShowWhatsNew). Toplevel brings it to the front on a click.
    f:SetToplevel(true)
    f:SetMovable(true)
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    f.libTitleH = PAD + LOGO + 10 -- EllesmereUI's title strip ends at the rule under the logo and title
    UI:Skin(f, "window", true) -- a solid layer under the skin, so see-through skins stay readable
    tinsert(UISpecialFrames, name) -- Escape closes it
    f.logo = f:CreateTexture(nil, "ARTWORK")
    f.logo:SetSize(LOGO, LOGO)
    f.logo:SetPoint("TOPLEFT", PAD, -PAD)
    f.logo:SetTexture(opts.icon)
    f.title = UI:Text(f, 3)
    f.title:SetPoint("BOTTOMLEFT", f.logo, "RIGHT", 12, 1) -- title and welcome together centred on the logo
    f.title:SetWidth(W - 2 * PAD - LOGO - 12)
    f.title:SetTextColor(unpack(UI.colors.gold))
    f.welcome = UI:Text(f, 0)
    f.welcome:SetText(Welcome())
    -- Under the game's art (the Forever skin) the logo is the window's portrait and the title sits in the frame's
    -- title bar, as on the game's own windows (ApplyLook places the rest).
    UI:SetPortrait(f, opts.icon)
    UI:WindowChrome(f, f.title, nil)
    -- Behind the logo and title, an accent glow fading to the right, with a thin accent line under it. Placed
    -- inside the skin's border each time it opens (UI:ShowWhatsNew).
    f.glow = f:CreateTexture(nil, "BACKGROUND", nil, 1)
    f.glow:SetTexture(UI.FADE)
    f.rule = f:CreateTexture(nil, "ARTWORK")
    f.rule:SetHeight(1)
    f.lines = {}
    -- The notes of the versions before and after the one shown.
    local function Step(by)
        local versions = Versions()
        for i, v in ipairs(versions) do
            if v == f.version then return UI:ShowWhatsNew(versions[i + by]) end
        end
    end
    -- Got It, or "Next: 0.10.8" while stepping through the notes missed since the last login (f.unseenTo).
    f.ok = UI:Button(f, L["Got It"], 130, 24, function()
        if f.unseenTo and Before(f.version, f.unseenTo) then return Step(1) end
        f:Hide()
    end)
    f.ok:SetPoint("BOTTOM", 0, PAD)
    -- Closing it (Escape too) ends the stepping.
    f:SetScript("OnHide", function() f.unseenTo = nil end)
    f.older = UI:Button(f, L["Older"], 90, 24, function() Step(-1) end)
    f.older:SetPoint("BOTTOMLEFT", PAD, PAD)
    f.newer = UI:Button(f, L["Newer"], 90, 24, function() Step(1) end)
    f.newer:SetPoint("BOTTOMRIGHT", -PAD, PAD)
    f:Hide()
    return f
end

-- The header's glow and line: inside the skin's border, in the accent color, and not under the game's art (the
-- Forever skin), whose own title bar takes their place. Again on a skin or accent change.
local ART_TOP = 62 -- under the game's art: where the notes start, below the portrait

local function ApplyLook(f)
    local a = UI:GetAccent()
    local edge = UI:WindowEdge()
    local art = UI:UsesGameArt()
    f.logo:SetShown(not art)
    f.welcome:ClearAllPoints()
    if art then
        f.welcome:SetPoint("TOPLEFT", f, "TOPLEFT", 62, -30) -- under the title bar, right of the portrait
    else
        f.welcome:SetPoint("TOPLEFT", f.logo, "RIGHT", 12, -2)
    end
    f.rule:SetShown(not art)
    f.glow:ClearAllPoints()
    f.glow:SetPoint("TOPLEFT", edge, -edge)
    f.glow:SetPoint("TOPRIGHT", -edge, -edge)
    f.glow:SetHeight(f.libTitleH - edge)
    f.rule:ClearAllPoints()
    f.rule:SetPoint("TOPLEFT", edge, -f.libTitleH)
    f.rule:SetPoint("TOPRIGHT", -edge, -f.libTitleH)
    f.glow:SetVertexColor(a[1], a[2], a[3], 0.32)
    f.rule:SetColorTexture(a[1], a[2], a[3], 0.6)
    f.glow:SetShown(not art)
end

-- Shows the notes for `version` (the newest ones without it); false when there are none.
function UI:ShowWhatsNew(version)
    if not opts then return false end
    version = version or NewestNotes()
    local notes = opts.notes[version]
    if not notes then return false end
    frame = frame or Create()
    local f = frame
    f.version = version
    local versions = Versions()
    f.older:SetActive(version ~= versions[1])
    f.newer:SetActive(version ~= versions[#versions])
    f.title:SetText(L["What's New in %s %s"]:format(TITLE, version))
    local nextVersion
    for i, v in ipairs(versions) do
        if v == version then nextVersion = versions[i + 1] end
    end
    if f.unseenTo and Before(version, f.unseenTo) then
        f.ok:SetLabel(L["Next: %s"]:format(nextVersion))
    else
        f.ok:SetLabel(L["Got It"])
    end
    ApplyLook(f)
    local textW = W - 2 * PAD - ICON - ICON_GAP
    local y = UI:UsesGameArt() and ART_TOP or PAD + LOGO + 10 + 1 + GAP + 4
    for i, note in ipairs(notes) do
        local line = f.lines[i]
        if not line then
            line = { head = UI:Text(f, 1), body = UI:Text(f, 0), icon = f:CreateTexture(nil, "ARTWORK") }
            line.icon:SetSize(ICON, ICON)
            UI.TrimIcon(line.icon)
            line.head:SetTextColor(unpack(UI.colors.gold))
            line.body:SetTextColor(0.85, 0.85, 0.85)
            line.body:SetJustifyH("LEFT")
            for _, t in ipairs({ line.head, line.body }) do t:SetWidth(textW) t:SetWordWrap(true) end
            f.lines[i] = line
        end
        line.icon:SetTexture("Interface\\Icons\\" .. note[1])
        line.head:SetText(L[note[2]])
        line.body:SetText(L[note[3]])
        line.icon:ClearAllPoints()
        line.icon:SetPoint("TOPLEFT", PAD, -y)
        line.head:ClearAllPoints()
        line.head:SetPoint("TOPLEFT", line.icon, "TOPRIGHT", ICON_GAP, 0)
        line.body:ClearAllPoints()
        line.body:SetPoint("TOPLEFT", line.head, "BOTTOMLEFT", 0, -3)
        for _, t in pairs(line) do t:Show() end
        y = y + math.max(ICON, line.head:GetStringHeight() + 3 + line.body:GetStringHeight()) + GAP
    end
    for i = #notes + 1, #f.lines do
        for _, t in pairs(f.lines[i]) do t:Hide() end
    end
    f:SetHeight(y + 24 + PAD + 4)
    -- Opened from the options (About, What's New), it goes on the options window's strata, above it. Otherwise under
    -- DIALOG, where other addons' own What's New windows and the game's popups come up at login too: sharing a strata
    -- with them interleaves the two windows' layers.
    local options = ns.Options and ns.Options.frame
    f:SetFrameStrata(options and options:IsShown() and options:GetFrameStrata() or "HIGH")
    f:Show()
    f:Raise()
    return true
end

-- First login after an update: every version's notes since the version last logged in with, once, oldest first, with
-- Next stepping on to the newest. Waits for the loading screen to settle and for combat to end, so it never comes up
-- mid-fight.
local function Check()
    local seen = opts.getSeen()
    if seen == VERSION then return end
    opts.setSeen(VERSION)
    if opts.fresh and opts.fresh() then return end -- a new install has nothing to compare with
    local newest = NewestNotes(seen)
    if not newest then return end
    frame = frame or Create()
    frame.unseenTo = newest
    UI:ShowWhatsNew(seen and OldestNotes(seen) or newest)
end

function UI:SetupWhatsNew(o)
    opts = o
    local waiting
    local events = CreateFrame("Frame")
    events:RegisterEvent("PLAYER_ENTERING_WORLD")
    events:RegisterEvent("PLAYER_REGEN_ENABLED")
    events:SetScript("OnEvent", function(_, event)
        if event == "PLAYER_ENTERING_WORLD" then
            if waiting ~= nil then return end
            waiting = true
            C_Timer.After(3, function()
                if InCombatLockdown() then return end -- PLAYER_REGEN_ENABLED picks it up
                waiting = false
                Check()
            end)
        elseif waiting then
            waiting = false
            Check()
        end
    end)
end

-- A skin or accent change while the window is open: laid out again, as the skin moves its header.
UI:OnSkinChanged(function()
    if frame and frame:IsShown() then UI:ShowWhatsNew(frame.version) end
end)
