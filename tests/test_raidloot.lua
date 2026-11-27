-- Known drops (Modules/RaidLoot.lua): shipped data, drops recorded from boss kills by events, merging recorders,
-- guild runs, dungeons, and the monthly roll-up.

local BOSS = "Creature-0-1-249-1-10184-0000ABCD"
local BOSS2 = "Creature-0-1-249-1-10184-0000EEEE"
local TRASH = "Creature-0-1-249-1-12129-00001111"

-- A guild of four plus the GM, all in raid "R" inside Onyxia's Lair.
local function Setup(w, opts)
    opts = opts or {}
    local c = w:Guild(4, { names = { "Officer", "Raider", "Healer", "Rogue" }, ranks = { 1, 2, 2, 2 } })
    for i = 1, 5 do
        c[i].raid = "R"
        c[i].inInstance = true
        c[i].instanceType = opts.type or "raid"
        c[i].instanceName = opts.instance or "Onyxia's Lair"
    end
    w:Advance(5)
    return c
end

-- The boss fight, seen by client x: boss frames during the encounter, then a kill.
local function Fight(x, guid, name, enc)
    x.bosses = { { guid = guid, name = name } }
    x:Event("ENCOUNTER_START", enc, name, 0, 40)
    x:Event("INSTANCE_ENCOUNTER_ENGAGE_UNIT")
    x.bosses = nil
    x:Event("ENCOUNTER_END", enc, name, 0, 40, 1)
end

local function Loot(x, items)
    x.loot = items
    x:Event("LOOT_OPENED")
end

local function Row(rows, id)
    for _, r in ipairs(rows) do if r.id == id then return r end end
end

test("shipped loot shows before anything is recorded, with its source", function(w)
    local c = Setup(w)
    local r = Row(c[3].IL.RaidLoot:Known("onyxia"), 18422)
    truthy(r and r.boss == "Onyxia", "Head of Onyxia is known from the shipped data")
    local text, kind = c[3].IL.RaidLoot:Chance(r)
    eq(text, "100%", "shown as a percent")
    eq(kind, "classic", "labeled as Classic data")
end)

test("a boss corpse's items are recorded by source; trash in the same window is not", function(w)
    local c = Setup(w)
    local x = c[3]
    Fight(x, BOSS, "Onyxia", 1084)
    w:Advance(2)
    Loot(x, { { link = "item:900001", quality = 4, src = BOSS }, { link = "item:900001", quality = 4, src = BOSS },
        { link = "item:900002", quality = 2, src = BOSS }, { link = "item:900003", quality = 0, src = BOSS },
        { link = "item:900004", quality = 4, src = TRASH } })
    w:Advance(5)
    local rows = c[5].IL.RaidLoot:Known("onyxia")
    local epic = Row(rows, 900001)
    truthy(epic and epic.boss == "Onyxia", "recorded under the boss, seen on another client")
    eq(epic.drops, 1, "two copies in one kill are one kill")
    eq(epic.kills, 1, "one kill")
    truthy(Row(rows, 900002), "Uncommon is recorded")
    eq(Row(rows, 900003), nil, "Poor is not")
    eq(Row(rows, 900004), nil, "a trash corpse's item is not")
    truthy(epic.guildKills == 1, "a raid of guild members is a guild run")
end)

test("several recorders of one kill count it once; an extra item is added", function(w)
    local c = Setup(w)
    for i = 2, 4 do Fight(c[i], BOSS, "Onyxia", 1084) end
    w:Advance(2)
    Loot(c[2], { { link = "item:900001", quality = 4, src = BOSS } })
    w:Advance(5)
    Loot(c[3], { { link = "item:900001", quality = 4, src = BOSS } })
    Loot(c[4], { { link = "item:900001", quality = 4, src = BOSS }, { link = "item:900005", quality = 3, src = BOSS } })
    w:Advance(5)
    local own = {}
    c[5].IL.Sync:Each("drops", function(rec) own[#own + 1] = rec.own end)
    eq(#own, 2, "the second recorder saw nothing new and wrote nothing; the third added an item")
    local rows = c[5].IL.RaidLoot:Known("onyxia")
    eq(Row(rows, 900001).kills, 1, "still one kill")
    eq(Row(rows, 900005).drops, 1, "the extra item counts")
    -- A second kill (another spawn) on another night.
    w:Jump(7 * 86400)
    Fight(c[2], BOSS2, "Onyxia", 1084)
    Loot(c[2], { { link = "item:900005", quality = 3, src = BOSS2 } })
    w:Advance(5)
    rows = c[5].IL.RaidLoot:Known("onyxia")
    eq(Row(rows, 900001).kills, 2, "two kills")
    eq((c[5].IL.RaidLoot:Chance(Row(rows, 900005))), "2 of 2 kills", "shown as kills")
end)

test("group loot: the loot history names the encounter, no corpse needed", function(w)
    local c = Setup(w)
    local x = c[3]
    Fight(x, BOSS, "Onyxia", 1084)
    x.lootHistory = { [1084] = { [1] = "item:18422" } }
    x:Event("LOOT_HISTORY_UPDATE_DROP", 1084, 1)
    w:Advance(5)
    local r = Row(c[5].IL.RaidLoot:Known("onyxia"), 18422)
    eq(r.kills, 1, "recorded from the loot history")
end)

test("a boss with no encounter counts when its corpse from the boss frames is looted", function(w)
    local c = Setup(w)
    local x = c[3]
    x.bosses = { { guid = BOSS, name = "Onyxia" } }
    x:Event("INSTANCE_ENCOUNTER_ENGAGE_UNIT")
    x.bosses = nil
    Loot(x, { { link = "item:900001", quality = 4, src = BOSS } })
    w:Advance(5)
    eq(Row(c[5].IL.RaidLoot:Known("onyxia"), 900001).kills, 1, "recorded")
end)

test("level 55+ dungeons are recorded and pugs aren't guild runs; leveling dungeons aren't recorded", function(w)
    local c = Setup(w, { type = "party", instance = "Stratholme" })
    local x = c[3]
    x.raid = "P" -- a pug: only this guild member in the group
    Fight(x, "Creature-0-1-329-1-10813-0000AAAA", "Balnazzar", 728)
    Loot(x, { { link = "item:900020", quality = 3, src = "Creature-0-1-329-1-10813-0000AAAA" } })
    w:Advance(5)
    local d
    c[5].IL.Sync:Each("drops", function(rec) d = rec.d end)
    truthy(d and d.place == "inst:Stratholme", "recorded under the dungeon")
    eq(d.gm, 1, "one guild member in the group")
    x.instanceName = "Deadmines"
    x:Event("PLAYER_ENTERING_WORLD")
    Fight(x, "Creature-0-1-36-1-639-0000BBBB", "Edwin VanCleef", 1)
    Loot(x, { { link = "item:900021", quality = 3, src = "Creature-0-1-36-1-639-0000BBBB" } })
    w:Advance(5)
    local n = 0
    c[5].IL.Sync:Each("drops", function() n = n + 1 end)
    eq(n, 1, "a leveling dungeon records nothing")
end)

test("kills older than 90 days roll up into monthly totals without changing the counts", function(w)
    local c = Setup(w)
    Fight(c[3], BOSS, "Onyxia", 1084)
    Loot(c[3], { { link = "item:900001", quality = 4, src = BOSS } })
    w:Advance(5)
    local before = Row(c[5].IL.RaidLoot:Known("onyxia"), 900001)
    eq(before.kills, 1, "one kill before the roll-up")
    w:Jump(130 * 86400)
    c[5].IL.RaidLoot:RollUp()
    w:Advance(5)
    local totals = c[4].IL.Sync:Query("dropTotals")
    eq(#totals, 1, "one monthly total, synced")
    local after = Row(c[4].IL.RaidLoot:Known("onyxia"), 900001)
    eq(after.kills, 1, "still one kill: the total replaces the kill, not added to it")
    truthy(c[4].IL.RaidLoot:FirstSeen(900001), "first seen survives in the total")
end)
