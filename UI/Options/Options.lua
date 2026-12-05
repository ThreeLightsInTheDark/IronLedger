--[[
Iron Ledger's options pages. The window itself, its page list and the Appearance pages are the library's
(Libs/ThreeLightsLib/Options.lua); this file adds:

General (banner, minimap button, personal settings), Guild Settings (one page per group of the settings registry;
officers only) and About. Appearance is account-wide; personal settings are per guild; guild settings are synced
records (Core/Settings.lua).
]]
local _, IL = ...
local L = IL.L
local UI = IL.UI
local O = IL.Options

---------------------------------------------------------------------------
-- General
---------------------------------------------------------------------------
local function MinimapShown() return not IL.db.account.minimap.hide end

local function SetMinimap(on)
    IL.db.account.minimap.hide = not on or nil
    local icon = LibStub and LibStub("LibDBIcon-1.0", true)
    if icon then
        if on then icon:Show("IronLedger") else icon:Hide("IronLedger") end
    end
end

local function BuildMainWindow(page)
    O.Section(page, L["Main Window"])
    O.Check(page, L["Show the Minimap Button"], MinimapShown, SetMinimap)
end

local function ResetMainWindow() SetMinimap(true) end

-- Settings registry entries, sorted by group then label. scope: "personal" or "guild".
local function SettingDefs(scope, group)
    local defs = {}
    for _, key in ipairs(IL.Settings.order) do
        local def = IL.Settings.defs[key]
        if def.scope == scope and (not group or def.group == group) then defs[#defs + 1] = def end
    end
    table.sort(defs, function(a, b)
        if (a.group or "") ~= (b.group or "") then return (a.group or "") < (b.group or "") end
        return a.label < b.label
    end)
    return defs
end

local function BuildPersonal(page)
    O.Section(page, L["Just for You"])
    O.Note(page, L["These apply only to you, in this guild."])
    for _, def in ipairs(SettingDefs("personal")) do O.Setting(page, def) end
end

local function ResetPersonal()
    for _, def in ipairs(SettingDefs("personal")) do IL.Settings:Set(def.key, def.default) end
end

---------------------------------------------------------------------------
-- Guild settings: a page per group. Changes are shared with the whole guild.
---------------------------------------------------------------------------
local function GuildPage(group)
    return {
        build = function(page)
            O.Section(page, group)
            O.Note(page, L["Guild settings are shared with every member. Grayed-out settings need a permission you don't have."])
            for _, def in ipairs(SettingDefs("guild", group)) do O.Setting(page, def) end
        end,
        reset = function()
            for _, def in ipairs(SettingDefs("guild", group)) do
                if IL.Settings:CanEdit(def.key) and IL.Settings:Get(def.key) ~= def.default then
                    IL.Settings:Set(def.key, def.default)
                end
            end
        end,
    }
end

---------------------------------------------------------------------------
-- About
---------------------------------------------------------------------------
-- The About page: the library's (O.AboutPage), with the addon's links and credits, and its commands after them.
-- What the About page and the entry in the game's AddOns list show.
local ABOUT = {
    icon = "Interface\\AddOns\\IronLedger\\Media\\icon",
    button = { label = L["What's New"], onClick = function() UI:ShowWhatsNew() end },
    links = {
        { L["Wiki"], "https://github.com/ThreeLightsInTheDark/IronLedger/wiki" },
        { L["Issue Tracker"], "https://github.com/ThreeLightsInTheDark/IronLedger/issues" },
    },
    worksWith = { { "EllesmereUI", L["window skin"] } },
    data = { { "ForeverDB.net (https://foreverdb.net), GPL-3.0", L["raid loot"] } },
    more = function(p)
        O.Section(p, L["Commands"])
        O.Note(p, L["/il opens the window. /il options opens these options. /il whatsnew shows what is new in this version. /il sandbox <character> starts a practice copy of the guild with that member acting as Guild Master; /il sandbox rank <rank> tests another rank's view."])
    end,
}

local function BuildAbout(page) O.AboutPage(page, ABOUT) end

-- Listed in the game's own Options, AddOns list, with a button that opens this window.
O:RegisterAddOnsPanel(ABOUT)

---------------------------------------------------------------------------
-- The General page's banner: an accent glow fading to the right between two accent lines, the guild's emblem as the
-- guild window draws it (the addon's book when the guild has no tabard), the addon's name, a welcome in the
-- character's class color, the guild's name and the version.
---------------------------------------------------------------------------
local BANNER_H, CREST = 84, 56

local function Banner(page)
    local w = O.PAGE_W
    local glow = page:CreateTexture(nil, "BACKGROUND")
    glow:SetPoint("TOPLEFT")
    glow:SetSize(w, BANNER_H)
    glow:SetTexture(UI.FADE)
    local lines = {}
    for i, y in ipairs({ 0, 1 - BANNER_H }) do
        local line = page:CreateTexture(nil, "ARTWORK")
        line:SetHeight(1)
        line:SetPoint("TOPLEFT", page, "TOPLEFT", 0, y)
        line:SetPoint("TOPRIGHT", page, "TOPRIGHT", 0, y)
        lines[i] = line
    end

    local crest = UI:GuildCrest(page, CREST)
    crest:SetPoint("LEFT", page, "TOPLEFT", 14, -BANNER_H / 2)

    local title = UI:Text(page, 4)
    title:SetPoint("TOPLEFT", crest, "TOPRIGHT", 14, 4)
    title:SetText(L["Iron Ledger"])
    title:SetTextColor(unpack(UI.colors.gold))
    local version = UI:Text(page, -1, "RIGHT")
    version:SetPoint("TOPRIGHT", page, "TOPRIGHT", -10, -8)
    version:SetText("v" .. IL.VERSION)
    version:SetTextColor(unpack(UI.colors.dim))
    local welcome = UI:Text(page, 0)
    welcome:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -3)
    local guild = UI:Text(page, -1)
    guild:SetPoint("TOPLEFT", welcome, "BOTTOMLEFT", 0, -4)
    guild:SetTextColor(0.85, 0.85, 0.85)

    O.AddRefresher(function()
        local a = UI:GetAccent()
        glow:SetVertexColor(a[1], a[2], a[3], 0.32)
        for _, line in ipairs(lines) do line:SetColorTexture(a[1], a[2], a[3], 0.8) end
        local _, class = UnitClass("player")
        welcome:SetText(format(L["Welcome back, %s"], "|c" .. IL.Util.ClassColor(class) .. UnitName("player") .. "|r"))
        guild:SetText(GetGuildInfo("player") or "")
        crest:Draw()
    end)
    page.y = -BANNER_H - 8
end

---------------------------------------------------------------------------
-- The page list, in the order it is shown
---------------------------------------------------------------------------
local function Ready() return IL.ready and IL.guild ~= nil end
local function Officer() return Ready() and IL.Perm:MeOfficer() end

O:AddPage({ key = "general", label = L["General"], cat = true, banner = Banner })
O:AddPage({ key = "main", parent = "general", label = L["Main Window"], build = BuildMainWindow,
    reset = ResetMainWindow, mine = true, desc = L["The minimap button."] })
O:AddPage({ key = "personal", parent = "general", label = L["Personal"], build = BuildPersonal, reset = ResetPersonal,
    mine = true, visible = Ready, desc = L["Reminders and other settings that apply only to you."] })
O:AddAppearancePages()
O.AddLauncherPages(IL.Launcher, {
    general = function(page, Check)
        Check(page, L["Show Outside a Group"], "always", L["Off: the buttons appear when you join a party or raid and hide when you leave."])
    end,
    bars = function(page)
        O.Slider(page, L["Pull Countdown Seconds"], 3, 30, 1, function() return IL.Launcher:Opt("pull") end,
            function(v) IL.Launcher:SetOpt("pull", v) end, "%d")
    end,
    barsNote = L["Each bar is moved by itself. A button shows only while you can use it, and a bar with none is hidden: the raid lead bar needs you to lead or assist the group, or to lead a raid team."],
    desc = L["The movable bars of buttons for ready checks, buff checks, posting what is missing, loot and opening pages."],
    bindCommand = "/il bind",
})
O:AddPage({ key = "guild", label = L["Guild Settings"], cat = true, visible = Officer })

-- One page under Guild settings per group that has a guild setting, in the order the groups first appear.
do
    local seen = {}
    for _, def in ipairs(SettingDefs("guild")) do
        local group = def.group or L["General"]
        if not seen[group] then
            seen[group] = true
            local gp = GuildPage(group)
            O:AddPage({ key = "guild:" .. group, parent = "guild", label = group, build = gp.build, reset = gp.reset,
                desc = format(L["%d setting(s)"], #SettingDefs("guild", group)) })
        end
    end
end
O:AddPage({ key = "about", label = L["About"], build = BuildAbout })

-- Follow changes made elsewhere while the window is open: another officer's guild setting, a rank change.
IL:Listen("CHANGED", function(changed)
    if not (O.frame and O.frame:IsShown()) then return end
    if changed.settings or changed.perms or changed.addonAdmins or changed.roster or changed.ready then
        O:Refresh()
        O:Select(O.tab)
    end
end)

IL.commands.options = function() O:Toggle() end
IL.commands.config = IL.commands.options
