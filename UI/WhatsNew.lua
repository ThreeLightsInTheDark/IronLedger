local _, IL = ...
local L = IL.L
local UI = IL.UI

-- What's New: the library's window (Libs/ThreeLightsLib/WhatsNew.lua) with this addon's notes, shown once at the
-- first login after an update. /il whatsnew and the About page's button show the newest notes again.
-- IL.db.account.whatsNewSeen is the version last logged in with. Unlike ProfessionsForever, a new install sees the
-- notes too: for the first release they are the tour of what the addon does.

-- [version] = { { icon (in Interface\Icons), heading, text }, ... }. A version without an entry shows nothing.
local NOTES = {
    ["0.1.0-beta3"] = {
        { "INV_Misc_Book_11", L["Guild Professions"], L["A new group in the menu: an overview of every profession and its crafters, a recipe browser grouped like the game's profession window with each recipe's reagents and who can make it, Crafting Orders, and My Crafting for your own fees and recipes."] },
        { "INV_Misc_Coin_17", L["Order Any Craft"], L["Request This Craft on a recipe opens a crafting order for it, enchants included."] },
        { "INV_Misc_Bag_10", L["Loot Council Voting"], L["Voters now have a Vote button on each candidate, and the one you voted for shows Voted. Substitutes outside the group can vote, council members who aren't in the group are replaced by a substitute, and the Final Authority sees the whole session."] },
        { "INV_Misc_Note_03", L["Quieter Chat"], L["Chat no longer fills with the game's No Player Named lines when Iron Ledger was sending data to someone who just logged off."] },
    },
    ["0.1.0-beta2"] = {
        { "INV_Misc_Food_15", L["Consumables Profiles"], L["Officers set what each class, role or talent tree should use and bring, as slots such as Flask, Food or Weapon Buff. Readiness shows your own profile, what you have and what is still missing, and reminds you at login on a raid day."] },
        { "Spell_Holy_WordFortitude", L["Buff Check"], L["Raid leaders read the whole group's class buffs and consumable buffs out of combat, see who is missing what in a table, and post it to the raid in one click."] },
        { "Spell_Nature_TimeStop", L["Quick Buttons"], L["Small movable bars for raid night: Ready Check with a Buff Check, Post Missing, Pull Countdown, Start Loot Council and the main pages, each with a key binding. They show while you are in a group (Options, Quick Buttons)."] },
        { "INV_Misc_Coin_17", L["50/50 at the Mailbox"], L["Open a mailbox during a round, pick your tickets and click Mail Entry. Refund mails now say why the gold came back."] },
        { "INV_Misc_Bag_10", L["Loot Council Compare"], L["Hovering what a candidate has equipped shows the drop beside it, and both of their rings or trinkets."] },
        { "INV_Misc_Book_11", L["A New Look"], L["The Forever skin draws the windows with the game's own art and is now the default. The others are under Options, Appearance, Theme."] },
        { "INV_Misc_Note_03", L["Update Together"], L["This version doesn't share data with 0.1.0-beta1, so ask your guild to update. From now on you are told when a guild or group member has a newer version."] },
    },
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
