# Changelog

## 0.1.0-beta3

### Changed
- **Professions directory:** each recipe is listed once, however many guild members can make it, with how many can and how many of them are online. Recipes are grouped under the same headings as the game's profession window (Reagents, Bags, Cloaks…), which collapse with a click. Professions with many headings group them: Plate Armor and Mail Armor (Helmets, Pauldrons…), One-Handed and Two-Handed Weapons, Armor and Weapon Enchants, Stat Food and others. Groups start collapsed, so a profession opens as a short list, and the Category menu lists only the groups and the headings that stand alone. Picking a recipe shows its reagents for one craft and everyone who can make it, online first, with their skill and fee; Request This Craft opens a new crafting order for it. Someone Online Can Make It hides the rest. A search from the profession list finds recipes in every profession, grouped by profession.
- **Guild Professions:** a new group in the main window's menu, with four pages. **Overview** lists every profession with its crafters and who is online; a click opens Recipes on it. **Recipes** is the recipe browser, with a profession menu at the top (your own professions first, and All Professions to search every one); it opens on the profession you looked at last. **Crafting Orders** moved here from Economy. **My Crafting** gathers your side of it: I'm Not Taking Orders Right Now (moved from Crafting Orders), your default fee, your professions with when they were recorded, and every recipe you know with its fee and whether you take orders for it; click one to change it.
- **Crafting Orders, enchants:** a recipe that makes no item, such as an enchant, can be ordered too: Request This Craft on Recipes, or type its name in the New Order form. The order goes to everyone who knows the recipe, and crafters can give it its own fee or stop taking orders for it like any other recipe.
- **Loot council window, voting:** each candidate has a Vote button for the council's voters. The candidate you voted for this round shows Voted, highlighted, so your vote is plain to see; click another candidate's Vote to change it. Clicking elsewhere on a row no longer votes (the Final Authority still decides with a click on the row).
- **Crafting Orders:** an order's menu has See Who Can Make It, which opens Recipes on that recipe with its reagents and every crafter.

### Fixed
- **Loot council, substitutes outside the group:** a substitute who isn't in the group can now vote. Their council window opens with the session's items when they are seated, and follows the session until it ends. With Substitutes Must Be in the Raid switched on, only substitutes in the group are seated.
- **Loot council, seat holders outside the group:** a council member who is online but not in the group no longer takes their seat, where they had no way to vote. A substitute takes it for each item.
- **"No player named … is currently playing" in chat:** Iron Ledger no longer fills chat with this line when it was sending data to a guild member who had just logged off. The line is hidden for players the addon whispered in the last minute, and it stops sending to them until they are back. Lines for players you whisper yourself still show.
- **Loot council, Final Authority outside the group:** the council window lists every item of the session, not only the escalated one, and shows the award and the end of the session.

## 0.1.0-beta2

### Added
- **50/50, entering at the mailbox:** opening a mailbox while a round is open shows a small window: pick a number of tickets and Mail Entry sends the fee to the 50/50 Runner. It never goes over the most tickets one person can buy or the gold you carry, counts what you have already mailed before the Runner collects it, and Not This Round stops it until the next round. The 50/50 page has an Enter the Round button that does the same.
- **50/50, refunds:** a refund mail says why the gold came back (not in the guild's roster, over the most tickets one person can buy, or not enough for a whole ticket). The refund list shows the reason too.
- **Permissions page:** a Guild Settings button opens the options window at the guild's settings.
- **Version notice:** when another player in your guild or group is running a newer version of Iron Ledger, you are told once in chat, reminded once at each login until you update, and the main window's status line shows it.
- **Quick buttons:** small movable bars for raid night, shown while you are in a group (Options, Quick Buttons). One bar per kind of button, each placed by itself: Raid Lead (Ready Check, which also runs the Buff Check; Buff Check, Post Missing Buffs, Post Missing Consumables, Ask the Raid to Report, Pull Countdown), Loot and Invites (Start Loot Council, Invite Roster), My Status (My Consumables) and the pages (main window, Readiness, Schedule, loot council window) with counts. Each bar can be switched off, a button shows only while you can use it, and each has a key binding, set in the options or by hovering it in bind mode (/il bind). Layout, growth corner, header and lock work as in ProfessionsForever.
- **Consumables profiles** (Raids, Consumables): officers build profiles made of slots such as Flask, Food or Weapon Buff. A slot accepts any one of several items and counts its buff being active, a number carried, or both. Each raider is matched to a profile by class, role and talent tree, or assigned one by hand. Items are added by name, by dropping them from the bags, or from a list of what you carry, and are linked to their buff once for the whole guild. Profiles can be duplicated, exported and imported, and Add Raid Template creates a starting set (Tank, Healer, Damage and Everyone) with the usual raid consumables.
- **Readiness grid:** a row per raider and a column per slot type, with totals, a Problems Only filter, Buff Check (reads the group's buffs out of combat, covering members without the addon) and Post Missing to Raid. Raiders see My Consumables with what to use or bring on Readiness, a line for it on Home's Next Raid card, and a reminder at login on a raid day.
- **Raid Buffs** (Readiness, Raid Buffs tab): Buff Check reads everyone in the group, out of combat, for Fortitude, Mark of the Wild, Arcane Intellect, Divine Spirit, Shadow Protection, Thorns on tanks and the paladin blessings, at any rank. A buff is expected only when a class that casts it is in the group, mana buffs are skipped for warriors and rogues, and blessings are counted against the number of paladins. Post Missing to Raid posts who lacks what. The check and the post are for the group's leader and assistants and for raid team leaders.
- **Readiness, enchants:** hovering a raider shows which gear slots are enchanted and which are not.
- **Permission:** Configure Consumables.
- **What's New:** a window at the first login after an update with the version's main changes, and the tour of the first release's features. /il whatsnew and Options, About show it again.
- **AddOns list entry:** Iron Ledger is listed in the game's Options, AddOns, with its version, links and credits and a button that opens its options window.
- **Forever skin** (Options, Appearance, Theme): a skin drawn with the game's own art: its metal window frame with the addon's icon in the corner, red buttons, inset boxes, tabs, scroll bars and check boxes.

### Changed
- **Loot council window:** hovering what a candidate has equipped compares it with the drop: the drop's tooltip, then the candidate's item beside it, or both of them for a ring or trinket. A small label above each tooltip says which it is.
- **Default skin:** a new install starts on the Forever skin, and so does anyone who never chose a skin. Blackout and the others are under Options, Appearance, Theme.
- **Update together:** this version doesn't share data with 0.1.0-beta1. A member still on beta1 is told in chat that a guild member has a newer version; their signups, wishlists and the rest reach updated members once they update too.
- **Readiness:** the consumables part of the score is now the share of required slots filled. The setting listing consumable item IDs is gone: build a profile with no class or role instead. Reports are kept for 14 days.
- **Item list:** includes every consumable, so they can be picked by name.
- **Options, About:** shows the addon's icon, version and description, its wiki and issue tracker links, and its credits, as ProfessionsForever's About page does.
- **EllesmereUI skin:** buttons and check boxes are drawn by EllesmereUI, and windows round with its Window Skins Corner Radius.
- **Search boxes:** the clear button is the game's small round X, shown only while the box has text or is being typed in.

### Fixed
- **Menus:** a long menu (a team member with several characters, for one) shows all its choices, up to 20, and has a scroll bar past that. Before, Remove From Team could sit out of sight below the fourteenth choice.
- **Members who leave the guild:** they keep their name where they are still listed, and the Teams page marks them Not in the Guild so they are easy to find and remove. A character your addon never saw in the roster still shows as Unknown.
- **50/50 mail:** winnings, the guild's share, refunds and entries need only an open mailbox, not its Send tab, and their buttons are grayed out away from one.
- **Raid members:** who is in the raid (loot council, attendance, readiness), raid seating and the trade helper for awarded loot go by character, not by the short name the game gives for group members.
- **Roll reading:** the 50/50 draw and the loot council's roll read the roll by the character's full name.
- **Loot council window:** hovering a candidate's two rings or trinkets shows them side by side without the game's own comparison landing on top.
- **Consumables builder:** the menu on an item in a slot opens while you have buffs active.
- **Readiness:** the first tab is Gear and Consumables, and the table no longer slides under Problems Only when there are no totals.
- **Forever skin:** scroll bars stand clear of a list's border.
- **Loot council test mode:** a test session always includes a ring and a trinket you are wearing, so the two equipped items of those slots can be checked.
- **Typed character names:** /il sandbox, the Teams page and the member prompt find a member by their full two-word name in any case, or by a first name only one member has.
- **Options, Guild Settings:** the list of setting groups no longer runs into the reset button: each group is one line, and a page too tall for the window scrolls.
- **Search suggestions:** the list of suggestions under a search box has a solid background, so it stays readable under the Minimal skin.

## 0.1.0-beta1

- **Core:** guild setup by the Guild Master, permissions by rank, personal roles, settings, sync between members' addons, debug log, self-test and in-game probes.
- **Raids:** teams, council seats and substitutes, schedule and signups, roster builder, invites, reminders, attendance, attunements, readiness, boss assignments.
- **Loot:** loot council sessions (recusal, substitutes, voting, escalation, fallbacks, standby takeover, test mode), loot history, appeals, wishlists, the guild loot table, rep rotation, item rules, council audit.
- **Guild:** roster and alts, board and polls, recruitment and trials, activity report.
- **Groups:** Looking for Group posts and planned group runs for dungeons.
- **Economy:** crafting orders, profession directory, 50/50 raffle, bank ledger.
- **Exports:** CSV and JSON for roster, signups, attendance, loot, 50/50 and bank.
- **Sandbox:** `/il sandbox <character>` runs a separate practice copy of the guild with that member acting as Guild Master.
