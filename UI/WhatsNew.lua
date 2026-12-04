local _, IL = ...
local L = IL.L
local UI = IL.UI

-- What's New: the library's window (Libs/ThreeLightsLib/WhatsNew.lua) with this addon's notes, shown once at the
-- first login after an update. /il whatsnew and the About page's button show the newest notes again.
-- IL.db.account.whatsNewSeen is the version last logged in with. Unlike ProfessionsForever, a new install sees the
-- notes too: for the first release they are the tour of what the addon does.

-- [version] = { { icon (in Interface\Icons), heading, text }, ... }. A version without an entry shows nothing.
local NOTES = {
    ["0.1.0-beta1"] = {
        { "INV_Misc_Book_11", L["Your Guild's Ledger"], L["Raids, loot and guild business in one window, shared between members' addons with no server. The Guild Master sets it up, ranks decide who can do what, and everyone picks their own roles."] },
        { "INV_Misc_PocketWatch_01", L["Raid Nights, Organized"], L["Raid teams with their council seats and substitutes, a schedule with signups, a roster builder and invites, reminders, attendance, attunements, readiness and boss assignments."] },
        { "INV_Misc_Bag_10", L["Loot Council"], L["Run loot council sessions with voting, recusal, substitutes and escalation, with a standby who can take over if the host leaves, and a test mode to practice. Loot history, appeals, wishlists, the guild loot table, item rules, rep rotation and a council audit go with it."] },
        { "INV_Letter_15", L["The Guild Itself"], L["The roster with alts, a board with polls, recruitment and trials, and an activity report."] },
        { "INV_Misc_Spyglass_03", L["Find a Group"], L["Looking for Group posts and planned group runs for dungeons."] },
        { "INV_Misc_Coin_17", L["Guild Economy"], L["Crafting orders, a directory of who can make what, a 50/50 raffle, and a bank ledger."] },
        { "INV_Misc_Note_03", L["Take It With You"], L["Export the roster, signups, attendance, loot, the 50/50 and the bank as CSV or JSON."] },
        { "INV_Gizmo_02", L["Try It Safely"], L["/il sandbox <character> runs a separate practice copy of the guild with that member acting as Guild Master, so you can try everything without touching the real data."] },
    },
}

UI:SetupWhatsNew({
    notes = NOTES,
    icon = "Interface\\AddOns\\IronLedger\\Media\\icon",
    getSeen = function() return IL.db and IL.db.account.whatsNewSeen end,
    setSeen = function(v) if IL.db then IL.db.account.whatsNewSeen = v end end,
})

IL.commands.whatsnew = function()
    if not UI:ShowWhatsNew() then IL:Print(L["Nothing new to show for this version."]) end
end
