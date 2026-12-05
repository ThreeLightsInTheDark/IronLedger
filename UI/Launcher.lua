--[[
Quick buttons: small movable bars of buttons for the things done over and over on a raid night, without opening the
main window. The bars, their layout, keys and bind mode are the library's (UI:Launcher); this file says which buttons
there are and what they do.

There is one bar per group of buttons, each placed by itself and switched on or off in the options (Options, Quick
Buttons):
  lead    Ready Check, Buff Check, the two Post Missing buttons, Ask the Raid to Report, Pull Countdown: for the
          group's leader and assistants and for raid team leaders
  loot    Start Loot Council, Invite Roster: for whoever may do them
  status  My Consumables: every raider
  pages   the main window, Readiness, Schedule and the loot council window

A button shows only while it can be used (a leader's buttons need a leader), a bar with no button to show is hidden,
and by default the bars show only in a group. Each button has a key binding (Bindings.xml) that works whether or not
its bar is shown. Every action is a click or key press, so the protected ones (ready check, chat posts, invites) run
from a hardware event.
]]
local _, IL = ...
local L = IL.L
local UI = IL.UI

---------------------------------------------------------------------------
-- What the buttons do
---------------------------------------------------------------------------
local function CanLead() return IL.RaidBuffs:CanCheck() end

local function BuffCheck()
    local read = IL.RaidBuffs:Check()
    IL.Consumables:ScanRaid()
    if read == false then return IL:Print(L["Buffs can't be read right now (combat, or an encounter)."]) end
    local missing = 0
    for _, row in ipairs(IL.RaidBuffs:Rows()) do
        if row.missing > 0 then missing = missing + 1 end
    end
    IL:Print(format(L["Buff Check: %d read, %d missing a raid buff."], read, missing))
end

local function MissingBuffs()
    local n = 0
    for _, row in ipairs(IL.RaidBuffs:Rows()) do
        if row.missing > 0 then n = n + 1 end
    end
    return n
end

local function MyTodo()
    local view = IL.Consumables:View(IL.Roster.me)
    return IL.Consumables:Todo(view), view
end

-- Raids coming up that this player is expected at and hasn't answered.
local function Unanswered()
    local main, n = IL.Roster:Main(IL.Roster.me), 0
    for _, e in ipairs(IL.Schedule:Upcoming()) do
        if not e.d.cancelled and IL.Schedule:Expected(e, main) and not IL.Schedule:Signup(e.id, main) then n = n + 1 end
    end
    return n
end

-- Items in a running session still waiting for this player's response.
local function CouncilWaiting()
    local v = IL.LootCouncil:View()
    if not v or v.closed then return 0 end
    local n = 0
    for _, item in ipairs(v.items) do
        if item.state == "responding" and v.eligible[IL.Roster.me] and not item.mine then n = n + 1 end
    end
    return n
end

local function CurrentManaged()
    local event = IL.Schedule:Current()
    return event and IL.Schedule:CanManage(IL.Roster.me, event) and event or nil
end

local function Lines(tip, lines, empty)
    if #lines == 0 then return tip:AddLine(empty, 0.8, 0.8, 0.8, true) end
    for _, line in ipairs(lines) do tip:AddLine(line, 0.8, 0.8, 0.8, true) end
end

-- In bar order, as UI:Launcher takes them. click runs from the button or its key. shown: whether it can be used now.
-- count: the number in its corner (nothing at 0). tip: a line of text, or function(tooltip) adding lines.
local ITEMS = {
    { key = "ready", group = "lead", label = L["Ready Check"], icon = "Interface\\RaidFrame\\ReadyCheck-Ready",
        shown = CanLead, click = function()
            BuffCheck()
            DoReadyCheck()
        end,
        tip = L["Starts a ready check and runs the Buff Check with it. Every raider's addon reports its consumables when the ready check fires, so the Post Missing buttons are ready by the time everyone has answered."] },
    { key = "buffcheck", group = "lead", label = L["Buff Check"], icon = "Interface\\Icons\\Spell_Holy_WordFortitude", trim = true,
        shown = CanLead, click = BuffCheck, count = MissingBuffs,
        tip = function(tip) Lines(tip, IL.RaidBuffs:MissingLines(), IL.RaidBuffs.ts and L["Raid buffs: nothing missing."] or L["Reads your group's class buffs and consumable buffs, out of combat."]) end },
    { key = "postbuffs", group = "lead", label = L["Post Missing Buffs"], icon = "Interface\\Icons\\INV_Scroll_03", trim = true,
        shown = CanLead, click = function() IL.RaidBuffs:Post() end,
        tip = function(tip) Lines(tip, IL.RaidBuffs:MissingLines(), L["Raid buffs: nothing missing."]) end },
    { key = "postcons", group = "lead", label = L["Post Missing Consumables"], icon = "Interface\\Icons\\INV_Scroll_05", trim = true,
        shown = CanLead, click = function() IL.Consumables:PostMissing() end,
        tip = function(tip) Lines(tip, IL.Consumables:MissingLines(), L["Consumables: nothing missing."]) end },
    { key = "report", group = "lead", label = L["Ask the Raid to Report"], icon = "Interface\\Icons\\INV_Misc_Note_01", trim = true,
        shown = function() return CanLead() and IsInRaid() end, click = function() IL.Readiness:Request() end,
        tip = L["Asks every raider's addon to check itself and report."] },
    { key = "pull", group = "lead", label = L["Pull Countdown"], icon = "Interface\\Icons\\Spell_Nature_TimeStop", trim = true,
        shown = CanLead, click = function() C_PartyInfo.DoCountdown(IL.Launcher:Opt("pull")) end,
        tip = function(tip) tip:AddLine(format(L["Starts a %d second countdown for the group."], IL.Launcher:Opt("pull")), 0.8, 0.8, 0.8, true) end },
    { key = "council", group = "loot", label = L["Start Loot Council"], icon = "Interface\\Icons\\INV_Misc_Spyglass_02", trim = true,
        shown = function() return IsInGroup() and IL.MasterLoot:DefaultTeam() ~= nil end,
        click = function()
            if not IL.MasterLoot:StartFromLoot() then IL:Print(L["Open a corpse with items for the council first."]) end
        end,
        tip = L["Starts a council session over the items in the open loot window."] },
    { key = "invite", group = "loot", label = L["Invite Roster"], icon = "Interface\\Icons\\INV_Misc_GroupNeedMore", trim = true,
        shown = function() return CurrentManaged() ~= nil end,
        click = function()
            local event = CurrentManaged()
            if event then IL:Print(format(L["Invited %d players."], IL.Schedule:InviteRoster(event.id))) end
        end,
        tip = function(tip)
            local event = CurrentManaged()
            if event then tip:AddLine(format(L["Invites the roster of %s."], event.d.title), 0.8, 0.8, 0.8, true) end
        end },
    { key = "mine", group = "status", label = L["My Consumables"], icon = "Interface\\Icons\\INV_Misc_Food_15", trim = true,
        shown = function() return #IL.Consumables:View(IL.Roster.me).slots > 0 end,
        click = function() IL.Readiness:Report() end,
        count = function() return #MyTodo() end,
        tip = function(tip)
            local todo, view = MyTodo()
            Lines(tip, todo, view.reported and L["Nothing to do: you are ready."] or L["Not checked yet: click to check, out of combat."])
        end },
    { key = "main", group = "pages", label = L["Iron Ledger"], icon = "Interface\\AddOns\\IronLedger\\Media\\icon",
        click = function() UI:Toggle() end, tip = L["Opens or closes the main window."] },
    { key = "readiness", group = "pages", label = L["Readiness"], icon = "Interface\\Icons\\INV_Potion_54", trim = true,
        click = function() UI:ShowPanel("readiness") end, tip = L["Opens Readiness: consumables and raid buffs."] },
    { key = "schedule", group = "pages", countColor = "alert", label = L["Schedule"], icon = "Interface\\Icons\\INV_Misc_PocketWatch_01", trim = true,
        click = function() UI:ShowPanel("schedule") end, count = Unanswered,
        tip = L["Opens the Schedule. The number is the raids you haven't answered."] },
    { key = "lcwindow", group = "pages", countColor = "alert", label = L["Loot Council Window"], icon = "Interface\\Icons\\INV_Misc_Bag_10", trim = true,
        click = function() UI:ShowCouncil() end, count = CouncilWaiting,
        tip = L["Opens the loot council window. The number is the items waiting for your response."] },
}

-- One bar per group, in this order.
local GROUPS = {
    { key = "lead", title = L["Raid Lead"], label = L["Raid Lead Bar"], tip = L["Ready Check, Buff Check, Post Missing, Ask the Raid to Report and Pull Countdown. Shown to the group's leader and assistants and to raid team leaders."] },
    { key = "loot", title = L["Loot and Invites"], label = L["Loot and Invites Bar"], tip = L["Start Loot Council and Invite Roster. Shown to whoever may do them."] },
    { key = "status", title = L["My Status"], label = L["My Status Bar"], tip = L["What you still have to use or bring. Clicking it checks you again."] },
    { key = "pages", title = L["Iron Ledger"], label = L["Pages Bar"], tip = L["The main window, Readiness, Schedule and the loot council window."] },
}

_G["BINDING_HEADER_IRONLEDGER"] = L["Iron Ledger"]

local Launcher = UI:Launcher({
    name = "IronLedgerLauncher", keyPrefix = "IronLedgerKey_",
    options = function() return IL.db.account.quick end,
    -- always: show outside a group too. pull: seconds of the pull countdown.
    defaults = { always = false, pull = 10 },
    visible = function(launcher) return IL.ready and (launcher:Opt("always") or IsInGroup()) end,
    usable = function() return IL.ready end,
    print = function(text) IL:Print(text) end,
    groups = GROUPS, items = ITEMS,
})
IL.Launcher = Launcher

local function Queue() Launcher:QueueUpdate() end
IL:On("GROUP_ROSTER_UPDATE", Queue)
IL:On("PARTY_LEADER_CHANGED", Queue)
IL:On("PLAYER_ENTERING_WORLD", Queue)
IL:Listen("GUILD_READY", Queue)
IL:Listen("CHANGED", Queue)
IL.commands.bind = function() Launcher:ToggleBindMode() end
