--[[
The main window: a title bar, a navigation list grouped by area, and the open panel. Panels register themselves:

IL.UI:RegisterPanel({ id, group, title, order, capability, listens = { datasets }, build(parent), refresh() })

Until the guild is set up, the window shows a waiting screen instead (with an Enable button for the Guild Master).
]]
local _, IL = ...
local L = IL.L
local UI = IL.UI

-- Menu order: Home on its own at the top, then the guild, raiding and its loot, the guild's services, admin.
-- { key, label, icon }. Icons are the game's own (Interface\Icons), each one used by an installed Forever addon: the
-- Forever client lacks some icons that later expansions added, so Blizzard's retail UI files are no proof.
local ICON = "Interface\\Icons\\"
-- The title strip is taller than the library's, so the crest has room above and below it.
local TITLE_H = 36
local GROUPS = {
    { "guild", L["Guild"], "INV_Shirt_GuildTabard_01" },
    { "groups", L["Groups"], "Ability_DualWield" },
    { "raids", L["Raids"], "INV_Misc_Head_Dragon_Black" },
    { "loot", L["Loot"], "INV_Misc_Bag_10_Blue" },
    { "economy", L["Economy"], "INV_Misc_Coin_02" },
    { "admin", L["Admin"], "INV_Misc_Gear_01" },
}
local TOP = "top"  -- the group of pages listed above the others, outside any group (Home)

-- Each page's menu icon, by panel id.
local PAGE_ICONS = {
    home = "INV_Misc_Book_11",
    lfg = "INV_Misc_Spyglass_03", runs = "INV_Misc_Map_01",
    roster = "INV_Misc_GroupNeedMore", board = "INV_Letter_15", recruitment = "INV_Letter_09",
    activity = "Spell_Nature_TimeStop",
    schedule = "INV_Misc_PocketWatch_01", teams = "INV_BannerPVP_02", attendance = "INV_Misc_Note_01",
    assignments = "INV_Scroll_03", readiness = "INV_Potion_54", attunements = "INV_Misc_Key_14",
    council = "INV_Misc_Bag_10", wishlists = "INV_Scroll_05", history = "INV_Misc_Book_09",
    itemrules = "INV_Misc_Note_06", rotation = "Achievement_Reputation_01", audit = "INV_Misc_Spyglass_02",
    crafting = "Trade_BlackSmithing", professions = "Trade_Engineering", fifty = "INV_Misc_Coin_17",
    bank = "Achievement_GuildPerk_MobileBanking",
    permissions = "INV_Misc_Key_03", export = "INV_Misc_Note_03", debug = "INV_Gizmo_02",
}
local panels, current = {}, nil
local window
local BuildNav

function UI:RegisterPanel(def)
    panels[#panels + 1] = def
end

-- Asks for a character by name and calls onPick(guid) when it is a guild member.
-- Asks for a guild member by name (title names the action), suggesting matching members as you type. A name typed in full is accepted in
-- any case (Roster:FindTyped).
function UI:AskMember(title, text, onPick)
    local R = IL.Roster
    UI:Prompt(title, text, "", function(name)
        local entry = R:FindTyped(name)
        if entry then
            onPick(entry.guid)
        else
            IL:Print(format(L["%s is not in the guild roster. Type the character name only, as it appears in the guild window."], name))
        end
    end, { suggest = function(typed)
        local out = {}
        for _, guid in ipairs(R:Search(typed, 8)) do
            out[#out + 1] = { label = UI:PlayerLabel(guid), value = R:Name(guid) }
        end
        return out
    end })
end

-- def.capability: needs that capability. def.officer = true: needs any rank capability; false: only for members
-- without one (the plain-member version of an officer panel).
local function Visible(def)
    if def.capability and not IL.Perm:Me(def.capability) then return false end
    if def.officer ~= nil and def.officer ~= IL.Perm:MeOfficer() then return false end
    return true
end

local function Show(def)
    if current and current.frame then current.frame:Hide() end
    current = def
    if not def.frame then
        def.frame = CreateFrame("Frame", nil, window.content)
        def.frame:SetAllPoints()
        def.build(def.frame)
    end
    def.frame:Show()
    if def.group ~= TOP and window.openGroup ~= def.group then
        window.openGroup = def.group
        BuildNav()
    end
    for _, b in ipairs(window.navButtons) do b:SetSelected(b.def == def) end
    if def.refresh then def.refresh() end
end

function UI:ShowPanel(id)
    UI:Open()
    for _, def in ipairs(panels) do
        if def.id == id and Visible(def) then Show(def) end
    end
end

-- Accordion: every group with a visible panel gets a header, and only the open group lists its panels. Clicking
-- the open group's header closes it; opening a panel opens its group.
-- A page button: its icon, its name, and an accent bar on the left edge while it's the page shown.
local function PageButton(n)
    local b = window.navButtons[n]
    if b then return b end
    b = UI:Button(window.nav, "", 146, 22, function(s) Show(s.def) end)
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetSize(16, 16)
    b.icon:SetPoint("LEFT", 5, 0)
    b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    b.text:ClearAllPoints()
    b.text:SetPoint("LEFT", b.icon, "RIGHT", 6, 0)
    b.text:SetPoint("RIGHT", -4, 0)
    b.text:SetJustifyH("LEFT")
    b.bar = b:CreateTexture(nil, "OVERLAY")
    b.bar:SetWidth(3)
    b.bar:SetPoint("TOPLEFT", 1, -1)
    b.bar:SetPoint("BOTTOMLEFT", 1, 1)
    b.libList = true -- an entry in the list of pages: the game's list look under its art (the Forever skin)
    UI:Reskin(b)
    window.navButtons[n] = b
    return b
end

local function PlacePage(n, def, x, y, w)
    local b = PageButton(n)
    b.def = def
    b:SetWidth(w)
    b:SetLabel(def.title)
    b.icon:SetTexture(ICON .. (PAGE_ICONS[def.id] or "INV_Misc_QuestionMark"))
    local on = def == current
    b:SetSelected(on)
    local a = UI:GetAccent()
    b.bar:SetColorTexture(a[1], a[2], a[3], 1)
    b.bar:SetShown(on and not UI:UsesGameArt()) -- the game's art marks the page with its own band
    b:ClearAllPoints()
    b:SetPoint("TOPLEFT", x, y)
    b:Show()
end

function BuildNav()
    for _, b in ipairs(window.navButtons) do b:Hide() end
    for _, h in ipairs(window.navHeads) do h:Hide() end
    table.sort(panels, function(a, b) return (a.order or 50) < (b.order or 50) end)
    local y, n, h = -6, 0, 0
    -- Pages outside any group (Home), full width at the top.
    for _, def in ipairs(panels) do
        if def.group == TOP and Visible(def) then
            n = n + 1
            PlacePage(n, def, 6, y, 158)
            y = y - 26
        end
    end
    if n > 0 then y = y - 4 end
    for _, group in ipairs(GROUPS) do
        local defs = {}
        for _, def in ipairs(panels) do
            if def.group == group[1] and Visible(def) then defs[#defs + 1] = def end
        end
        if #defs > 0 then
            local open = window.openGroup == group[1]
            h = h + 1
            local head = window.navHeads[h]
            if not head then
                -- A full-width bar in the panel color, with an accent border under the mouse.
                head = CreateFrame("Button", nil, window.nav, "BackdropTemplate")
                head:SetSize(158, 24)
                UI:Skin(head, "panel")
                head.icon = head:CreateTexture(nil, "OVERLAY")
                head.icon:SetSize(14, 14)
                head.icon:SetPoint("LEFT", 5, 0)
                head.groupIcon = head:CreateTexture(nil, "ARTWORK")
                head.groupIcon:SetSize(18, 18)
                head.groupIcon:SetPoint("LEFT", head.icon, "RIGHT", 4, 0)
                head.groupIcon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
                head.text = UI:Text(head, "gold")
                head.text:SetPoint("LEFT", head.groupIcon, "RIGHT", 6, 0)
                head:SetScript("OnEnter", function(s) s:SetBackdropBorderColor(unpack(UI:GetAccent())) end)
                head:SetScript("OnLeave", function(s)
                    s:SetBackdropBorderColor(unpack(UI.ActiveSkin().panel.border))
                end)
                head:SetScript("OnClick", function(s)
                    window.openGroup = window.openGroup ~= s.group and s.group or nil
                    BuildNav()
                end)
                window.navHeads[h] = head
            end
            head.group = group[1]
            head.icon:SetTexture(open and "Interface\\Buttons\\UI-MinusButton-Up" or "Interface\\Buttons\\UI-PlusButton-Up")
            head.groupIcon:SetTexture(ICON .. group[3])
            head.text:SetText(group[2])
            head.text:SetTextColor(unpack(UI:GetAccent()))
            head:ClearAllPoints()
            head:SetPoint("TOPLEFT", 6, y)
            head:Show()
            y = y - 28
            if open then
                for _, def in ipairs(defs) do
                    n = n + 1
                    PlacePage(n, def, 18, y, 146)
                    y = y - 24
                end
                y = y - 4
            end
        end
    end
end

local function ShowWaiting()
    window.nav:Hide()
    window.content:Hide()
    window.waiting:Show()
    local w = window.waiting
    if not IsInGuild() then
        w.text:SetText(L["Iron Ledger works inside a guild. This character is not in one."])
        w.enable:Hide()
    elseif not IL.guild then
        w.text:SetText(L["Loading the guild roster..."])
        w.enable:Hide()
    elseif IL.sandbox and IL.Roster:RankIndex(IL.Roster.me) == 0 then
        w.text:SetText(L["Sandbox: you act as Guild Master. Enable it to start. Only testers who set the same sandbox see this data."])
        w.enable:Show()
    elseif IL.sandbox then
        w.text:SetText(format(L["Sandbox: waiting for %s to enable it. They need /il sandbox with the same name."],
            IL.sandbox.gm))
        w.enable:Hide()
    elseif IL.Roster:RankIndex(IL.Roster.me) == 0 then
        w.text:SetText(L["Iron Ledger is not enabled for this guild yet. As Guild Master, you can enable it. Members' addons will start sharing data once they receive your settings."])
        w.enable:Show()
    else
        w.text:SetText(L["Iron Ledger is not enabled for this guild yet. The Guild Master enables it from this window; your addon will start as soon as their settings arrive."])
        w.enable:Hide()
    end
end

local function Refresh()
    if not window or not window:IsShown() then return end
    -- Title bar colours follow the skin's accent; the crest follows the guild's tabard.
    local a = UI:GetAccent()
    window.glow:SetVertexColor(a[1], a[2], a[3], 0.28)
    window.rule:SetColorTexture(a[1], a[2], a[3], 0.8)
    window.crest:Draw()
    if not IL.ready then return ShowWaiting() end
    window.waiting:Hide()
    window.nav:Show()
    window.content:Show()
    BuildNav()
    -- Each session starts on the first page this character can see (Home); the page isn't remembered across logins.
    if not current or not Visible(current) then
        for _, def in ipairs(panels) do
            if Visible(def) then
                Show(def)
                break
            end
        end
    elseif current.refresh then
        current.refresh()
    end
    window.status:SetText(format(L["%s  |  %d online with the addon  |  v%s"],
        IL.sandbox and UI.Color("alert", (IL.guildKey or "")) or (IL.guildKey or ""),
        IL.Util.Count(IL.Comm.peers) + 1, IL.VERSION))
end
UI.Refresh = Refresh

local function Create()
    window = CreateFrame("Frame", "IronLedgerWindow", UIParent, "BackdropTemplate")
    window:SetSize(980, 600)
    UI:Layer(window, "main")
    window:SetClampedToScreen(true)
    window:SetMovable(true)
    window:EnableMouse(true)
    window:RegisterForDrag("LeftButton")
    window:SetScript("OnDragStart", function(s) if not UI.Opt("locked") then s:StartMoving() end end)
    window:SetScript("OnDragStop", function(s)
        s:StopMovingOrSizing()
        local point, _, rel, x, y = s:GetPoint()
        IL.db.account.ui.pos = { point, rel, x, y }
    end)
    local pos = IL.db.account.ui.pos
    if pos then window:SetPoint(pos[1], UIParent, pos[2], pos[3], pos[4]) else window:SetPoint("CENTER") end
    window:SetScale(UI.Opt("scale"))
    window.libTitleH = TITLE_H
    UI:Skin(window, "window")
    tinsert(UISpecialFrames, "IronLedgerWindow")
    -- Forms, confirmations, menus and the item browser close with the window; the loot council's windows don't.
    window:HookScript("OnHide", function() UI:CloseDialogs() end)

    -- Title bar: the guild's crest and the addon's name over an accent glow that fades to the right, with an accent
    -- rule under it.
    window.glow = window:CreateTexture(nil, "BORDER")
    window.glow:SetPoint("TOPLEFT", 1, -1)
    window.glow:SetSize(520, TITLE_H - 1)
    window.glow:SetTexture(UI.FADE)
    window.rule = window:CreateTexture(nil, "ARTWORK")
    window.rule:SetHeight(1)
    window.rule:SetPoint("TOPLEFT", 1, -TITLE_H)
    window.rule:SetPoint("TOPRIGHT", -1, -TITLE_H)
    window.crest = UI:GuildCrest(window, 26)
    window.crest:SetPoint("TOPLEFT", 10, -(TITLE_H - 26) / 2)
    local title = UI:Text(window, "title")
    title:SetPoint("LEFT", window.crest, "RIGHT", 8, 0)
    title:SetText(L["Iron Ledger"])
    local close = UI:Button(window, "X", 22, 20, function() window:Hide() end)
    close:SetPoint("TOPRIGHT", -8, -(TITLE_H - 20) / 2)
    -- The options window, behind a gear as in ProfessionsForever's title bar.
    local opts = UI:Button(window, "", 22, 20, function() IL.Options:Toggle() end)
    opts:SetPoint("RIGHT", close, "LEFT", -4, 0)
    local gear = opts:CreateTexture(nil, "ARTWORK")
    gear:SetSize(14, 14)
    gear:SetPoint("CENTER")
    gear:SetTexture("Interface\\Buttons\\UI-OptionsButton")
    UI:Tooltip(opts, L["Options"])
    -- Under the game's art (the Forever skin) the window is drawn as the game's own: the addon's icon in the round
    -- portrait at its corner, the title in the frame's title bar right of it, and the close and options buttons over
    -- the frame's corner. The crest, glow and rule of the library's title strip give way to that.
    UI:SetPortrait(window, "Interface\\AddOns\\IronLedger\\Media\\icon")
    UI:WindowChrome(window, title, close, { opts })
    window.status = UI:Text(window, "small", "RIGHT")
    window.status:SetPoint("RIGHT", opts, "LEFT", -10, 0)
    window.status:SetTextColor(unpack(UI.colors.dim))

    window.nav = CreateFrame("Frame", nil, window, "BackdropTemplate")
    window.nav:SetPoint("TOPLEFT", 6, -TITLE_H - 4)
    window.nav:SetPoint("BOTTOMLEFT", 6, 6)
    window.nav:SetWidth(170)
    UI:Skin(window.nav)
    window.navButtons, window.navHeads = {}, {}

    window.content = CreateFrame("Frame", nil, window)
    window.content:SetPoint("BOTTOMRIGHT", -8, 8)

    -- Under the game's art the title bar is lower (20 high), and the portrait takes the top left corner: the page
    -- list starts below the portrait, the pages just below the title bar. Under the other skins both start below
    -- the library's taller title strip.
    local function FitTitleBar()
        local art = UI:UsesGameArt()
        window.crest:SetShown(not art)
        window.glow:SetShown(not art)
        window.rule:SetShown(not art)
        window.nav:SetPoint("TOPLEFT", 6, art and -62 or -TITLE_H - 4)
        window.content:SetPoint("TOPLEFT", window, "TOPLEFT", 6 + 170 + 8, art and -30 or -TITLE_H - 8)
    end
    FitTitleBar()
    UI:OnSkinChanged(FitTitleBar)

    local w = CreateFrame("Frame", nil, window)
    w:SetPoint("TOPLEFT", 40, -80)
    w:SetPoint("BOTTOMRIGHT", -40, 40)
    w.text = UI:Text(w, "normal", "CENTER")
    w.text:SetPoint("TOP", 0, -60)
    w.text:SetWidth(600)
    w.text:SetWordWrap(true)
    w.enable = UI:Button(w, L["Enable Iron Ledger for This Guild"], 280, 28, function()
        IL.Sync:EnableGuild()
    end)
    w.enable:SetPoint("TOP", w.text, "BOTTOM", 0, -24)
    window.waiting = w

    window:SetScript("OnShow", Refresh)
    window:Hide()
end

-- Scale and lock from the options; Reset puts the window back in the middle at normal size.
function UI:ApplyWindow()
    if window then window:SetScale(UI.Opt("scale")) end
end

function UI:ResetWindow()
    IL.db.account.ui.pos = nil
    UI.SetOpt("scale", nil)
    if not window then return end
    window:ClearAllPoints()
    window:SetPoint("CENTER")
    UI:ApplyWindow()
end

-- The nav headers' text is in the accent color, so a skin change redraws the list.
UI:OnSkinChanged(function() if window and window:IsShown() then Refresh() end end)

function UI:Open()
    if not window then Create() end
    window:Show()
    Refresh()
end

function UI:Toggle()
    if window and window:IsShown() then window:Hide() else UI:Open() end
end

IL:Listen("CHANGED", function(changed)
    if not window or not window:IsShown() then return end
    if changed.ready or changed.roster or changed.perms or changed.roles or changed.config then
        return Refresh()
    end
    if current and current.refresh and current.listens then
        for _, ds in ipairs(current.listens) do
            if changed[ds] then return current.refresh() end
        end
    end
end)

IL.commands[""] = function() UI:Toggle() end
IL.commands.open = IL.commands[""]
