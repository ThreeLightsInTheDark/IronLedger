# Iron Ledger

Guild management for **WoW: Forever**: raid teams, signups and attendance, a loot council, wishlists, group finding, guild crafting orders, a 50/50 raffle and tools for officers. Everything is shared between guild members who have the addon; there is no website or account to set up.

**How to use it:** the [Iron Ledger wiki](https://github.com/ThreeLightsInTheDark/IronLedger/wiki) is the full manual, page by page.

## Features

### Home
- A page of cards: your next raid and your signup, announcements, open polls, Looking for Group and your next group run, crafting orders, a running loot council session or your wishlists, your raid teams and the 50/50.
- A minimap button and an entry in the game's addon menu: click to open, right-click for your next raid, Shift-click for options.

### Raids
- **Teams:** raid teams with a size, a Raid Leader, Assistants and a Master Looter, and members who each hold a seat as one character, with a main role and an off-role. The team shows its makeup by role and by class. Leaders run their own team's members, events and signups, and the Master Looter its loot council, without guild-wide permissions.
- **Schedule:** a month calendar or a list of raids, colored by your signup. Sign up as Signed Up, Tentative, Late or Absent, with your role, the character you're bringing and a note. Signups close a set time before the start.
- **Swaps:** bringing a character other than your team seat asks the raid leaders to approve a swap for that raid, even after signups close.
- **Roster builder:** drag players into Confirmed, Standby or Bench and into raid groups, with live role and class counts. **Invite Roster** forms the raid in one click and **Arrange Raid Groups** moves everyone into their planned groups. A signup reminder can be posted to guild chat.
- **Attendance:** recorded automatically during scheduled raids, with late arrivals, leaving early, absences marked ahead of time and no-shows. Bench and standby can count as attended.
- **Consumables profiles:** officers set what raiders should use and bring, as slots such as Flask, Food or Weapon Buff that any one of several items fills. Each raider is matched to a profile by class, role and talent tree, or assigned one by hand. Add Raid Template gives a starting set.
- **Readiness:** each raider's addon reports its own consumables, enchants and durability, with a score. Raiders see what they still have to use or bring; leaders see a table of the whole raid.
- **Buff Check:** the raid leader reads everyone's class buffs and consumable buffs out of combat, including members without the addon, and posts what is missing to the raid.
- **Quick buttons:** small movable bars shown while you're in a group: Ready Check (which runs the Buff Check too), Post Missing, Pull Countdown, Start Loot Council, Invite Roster, your own consumables and the main pages, each with a key binding.
- **Attunements and assignments:** each character reports its attunements. Boss assignments with role placeholders ({mt}, {healer2}, {leader}...) are filled from the team and posted to the raid.

### Loot
- **Loot council:**
  - The Master Looter opens a boss and starts a session. Raiders answer Major Upgrade, Minor Upgrade, Off-Spec, Alt, Transmog / Collection or Pass, with a Best in Slot box and a note.
  - Council members who want the item step aside, and a substitute votes in their place.
  - The candidate table shows each raider's response, equipped item, wishlist, loot this tier, attendance and trial or alt status.
  - Votes go only to the seated voters. 3 votes win by default, and a deadlock can go to the Final Authority.
  - Award straight from the corpse, or later by trade within the 2-hour trade window, with a reason recorded.
  - A session survives a `/reload`, pauses during boss fights, and another Master Looter can take it over. `/il lctest` runs a practice session by yourself.
- **Wishlists:** your list per raid in order of preference, with a Best in Slot flag and notes, found by typing part of an item's name. Officers can comment, and items added during a raid are marked for the council. With ForeverDungeonJournal installed, endgame dungeons get wishlists too, with a loot browser.
- **Known drops:** each raid's loot, from ForeverDB.net's data and from what the guild sees drop. The Master Looter's addon records every boss's drops, so the list shows how often each item dropped ("3 of 5 kills").
- **Loot history and appeals:** a searchable record of every award and how it was decided, and private questions to officers about an award.
- **Item rules:** rules for rare and exceptional items, published before they drop, with every edit kept and changes after the first drop flagged.
- **Rep rotation:** raiders volunteer for their team's council rep seats. Each week the addon suggests who has gone longest without serving, among those in good standing, and officers confirm.
- **Council audit:** seats served, votes cast and times stepped aside, for officers.

### Groups
- **Looking for Group:** post that you're looking for a group, or that your group needs more, for any Forever dungeon. Others whisper or invite you from the post.
- **Group runs:** plan a dungeon run for a set time with role seats. Seats fill first come, first served, the rest wait in line, and the organizer invites the seated players in one click. Runs show on the Schedule calendar.

### Economy
- **Crafting orders:** post an order with who supplies the materials and an optional tip; crafters who know the recipe claim it, mark it crafted and delivered. Crafters can set fees, pause orders or skip recipes.
- **Professions:** a guild directory of who can craft what and who's online, recorded when crafters open their profession windows.
- **50/50 raffle:** members mail gold to the guild's 50/50 Runner to buy tickets; opening a mailbox during a round offers to mail the entry in one click. Entries are recorded as the gold is collected, a server `/roll` picks the winner against a frozen ticket list, and anyone can check the draw. Refunds, winnings and the guild's share are mailed in one click each.
- **Bank ledger:** the guild bank's and bank characters' contents and gold.

### Guild
- **Roster and alts:** alts linked to their mains, so signups, attendance and wishlists follow the player. Alts are suggested from characters on the same account and from public notes, and officers confirm them.
- **Board:** officer announcements and guild polls with live results.
- **Recruitment:** applicants, trials and officer notes, private to officers.
- **Activity:** who's inactive, and each member's last raid and signup.

### Admin
- **Permissions:** what each guild rank may do, and personal roles: Addon Admin, Final Authority and deputy, 50/50 Runner and bank characters.
- **Guild settings:** shared with every member, from signup deadlines to loot council rules.
- **Export:** roster, signups, attendance, loot, 50/50 and bank as CSV or JSON for spreadsheets or Discord.

### Everywhere
- **Skins:** Forever (the game's own art, the default), Iron Ledger, Modern Dark, Blackout, Classic and Minimal, plus EllesmereUI when it's installed.
- **Version notice:** you're told when a guild or group member is running a newer version.
- **What's New:** a window after each update with the main changes.

## Getting started

1. Every member installs the addon.
2. The Guild Master opens `/il` and clicks **Enable Iron Ledger for This Guild**.
3. Under **Admin > Permissions**, the Guild Master chooses what each guild rank may do and gives personal roles.
4. Under **Raids > Teams**, officers create raid teams, add members and assign council seats.

The [Getting Started](https://github.com/ThreeLightsInTheDark/IronLedger/wiki/Getting-Started) page of the wiki walks through it.

## Commands

| Command | What it does |
|---|---|
| `/il` | Opens the window |
| `/il options` | Opens the options |
| `/il council` | Opens the loot council window |
| `/il bind` | Binds keys to the quick buttons: hover one and press a key |
| `/il whatsnew` | Shows what's new in this version |
| `/il lctest` | A practice loot council session by yourself |
| `/il sandbox <character>` | A private practice copy of the guild, with that guild member acting as Guild Master. `/il sandbox rank <rank>` tries another rank's view, and `/il sandbox off` then `/reload` returns to the real guild. |
| `/il selftest` | Checks that your addon can reach other members' |
| `/il debug` | Turns the message log on or off |
| `/il probe <name>` | Runs an in-game check (Admin > Debug lists them) |

## Development

- `python3 tools/check.py` checks the code without the game: syntax, globals, unused locals, the `.toc` and the locale.
- `tools/test.sh` runs the offline simulation tests with LuaJIT.
- `./deploy.sh` copies the addon into the AddOns folders listed in `.addons-path`.
- `tools/gen_items.py` regenerates the item list from wago.tools, and `tools/gen_loot.py` the raid loot from ForeverDB.net's data. Run them when Forever patches.
- `Dev/SandboxFakes.lua` is a test tool: `/il sandbox fake <number>`, `fill` and `clear` add made-up members to a sandbox for screenshots and testing.
- `Libs/ThreeLightsLib` and the shared tools come from [ThreeLightsLib](https://github.com/ThreeLightsInTheDark/ThreeLightsLib). Change them there and sync; don't edit the copies here.

## Credits

Raid loot data from [ForeverDB.net](https://foreverdb.net), used under the GPL-3.0 with its attribution term (`Data/Loot.lua`, generated by `tools/gen_loot.py`).

## License

Iron Ledger is free software under the GNU General Public License, version 3 (see `LICENSE`). The libraries in `Libs/` keep their own licenses.
