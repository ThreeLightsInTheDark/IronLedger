--[[
What bosses drop in raids and level 55+ dungeons: the wishlists' Known Drops, the item pickers' first matches, and the
item rules' first drop.

Sources, kept apart so none is counted twice:
  shipped  - Data/Loot.lua (tools/gen_loot.py): ForeverDB.net's loot data for the raids, with a drop chance and whether it
             was seen in Forever or is Classic data; ForeverDungeonJournal's loot for dungeon wishlists
  guild    - what members' addons recorded ("drops", one record per kill per recorder), and older kills rolled up into
             monthly totals per boss ("dropTotals")

Recording uses events, never a clock:
  - A boss is a creature seen in the boss frames (boss1-5) during an encounter (ENCOUNTER_START,
    INSTANCE_ENCOUNTER_ENGAGE_UNIT). ENCOUNTER_END with success marks those creatures killed. A creature from the boss
    frames whose corpse is looted counts as killed even without an encounter (some bosses have none).
  - Loot window: GetLootSourceInfo says which corpse each item came from; only items from killed bosses' corpses count,
    whenever the corpse is opened. Group loot: LOOT_HISTORY_UPDATE_DROP names each drop's encounter.
  - Anyone in the group with the addon records. A kill is identified by its boss creature's GUID (unique to the spawn),
    or for an encounter without boss frames by the encounter, the group leader and the hour; records of the same kill
    merge (the most of each item any recorder saw). A recorder whose items are already covered by someone else's
    record of the kill writes nothing.
  - Uncommon quality and up. Each kill keeps the group's size and how many were guild members; a guild run is at least
    3 of a dungeon group, or most of a raid.

Kills older than 90 days are folded into one total per boss and month, which any member's addon may write: it is
computed the same way everywhere, and a total only replaces one with fewer kills. Kill records expire after 150 days.
]]
local _, IL = ...
local L = IL.L
local RaidLoot = IL:NewModule("RaidLoot")

local MIN_QUALITY = 2           -- Uncommon
local DUNGEON_LEVEL = 55        -- dungeons whose level range reaches this
local ROLLUP_AFTER = 90 * 86400 -- kills older than this are folded into monthly totals
local KEEP_KILLS = 150 * 86400  -- kill records expire after this

local function Num(v) return type(v) == "number" end
local function Secret(v) return issecretvalue and issecretvalue(v) end

function RaidLoot:OnInit()
    -- id = kill key .. ":" .. recorder's short GUID; d = { place, boss, enc, npc, ts, kill, items = { [itemID] = n },
    -- size, gm (guild members in the group), method ("master" | "group") }
    IL.Sync:RegisterDataset("drops", {
        class = "member", retention = KEEP_KILLS,
        validate = function(rec)
            local d = rec.d
            if type(d.place) ~= "string" or type(d.boss) ~= "string" or type(d.kill) ~= "string" or not Num(d.ts)
                or not Num(d.size) or not Num(d.gm) or type(d.items) ~= "table" then return false end
            for id, n in pairs(d.items) do
                if not Num(id) or not Num(n) then return false end
            end
            return true
        end,
    })
    -- id = place .. "|" .. boss .. "|" .. YYYYMM; d = { place, boss, month, kills, guildKills,
    -- items = { [itemID] = kills it dropped in }, first = { [itemID] = first seen } }
    IL.Sync:RegisterDataset("dropTotals", {
        class = "officer", capability = "lc.ml",
        canWrite = function(sender) return IL.Roster:Get(sender) ~= nil end,
        validate = function(rec)
            local d = rec.d
            return type(d.place) == "string" and type(d.boss) == "string" and type(d.month) == "string"
                and Num(d.kills) and Num(d.guildKills) and type(d.items) == "table" and type(d.first) == "table"
        end,
    })
    for _, event in ipairs({ "ENCOUNTER_START", "INSTANCE_ENCOUNTER_ENGAGE_UNIT", "ENCOUNTER_END", "LOOT_OPENED",
        "LOOT_HISTORY_UPDATE_DROP", "PLAYER_ENTERING_WORLD" }) do
        IL:On(event, function(...) RaidLoot[event](RaidLoot, ...) end)
    end
end

function RaidLoot:OnGuildReady()
    C_Timer.After(30, function() RaidLoot:RollUp() end)
end

---------------------------------------------------------------------------
-- Item names and qualities, from the addon's item list (Data/Items.lua), for items the game hasn't loaded yet.
---------------------------------------------------------------------------
local names
local function ItemInfo(id)
    if not names then
        names = {}
        for name, item, quality in IL.ItemNames:gmatch("([^\t\n]+)\t(%d+)\t(%d)") do
            names[tonumber(item)] = { name = name, quality = tonumber(quality) }
        end
    end
    return names[id]
end
function RaidLoot:ItemInfo(id) return ItemInfo(id) end

---------------------------------------------------------------------------
-- Where we are, and the group
---------------------------------------------------------------------------
-- The place a kill here is recorded under: a raid's key, "inst:" .. the instance name for other raids and level 55+
-- dungeons, or nil (not an instance, or a leveling dungeon).
local function Place()
    local inInstance, kind = IsInInstance()
    if not inInstance then return nil end
    local name = GetInstanceInfo()
    if type(name) ~= "string" or name == "" then return nil end
    if kind == "raid" then
        local event = IL.Schedule:Current()
        if event and event.d.raid and event.d.raid ~= "other" then return event.d.raid end
        for _, r in ipairs(IL.RAIDS) do
            if r.key ~= "other" and r.name == name then return r.key end
        end
        return "inst:" .. name
    end
    -- A dungeon: its entry, or one of its wings ("Dire Maul: East" under "Dire Maul").
    for _, d in ipairs(IL.DUNGEONS) do
        if d.max and d.max >= DUNGEON_LEVEL and d.name:find(name, 1, true) then return "inst:" .. name end
    end
end

local function GroupUnits()
    local units = {}
    if IsInRaid() then
        for i = 1, GetNumGroupMembers() do units[#units + 1] = "raid" .. i end
    else
        units[1] = "player"
        for i = 1, 4 do units[#units + 1] = "party" .. i end
    end
    return units
end

-- The group's size, how many are guild members, and the leader's GUID.
local function Group()
    local size, gm, leader = 0, 0, nil
    for _, unit in ipairs(GroupUnits()) do
        local guid = UnitGUID(unit)
        if guid and not Secret(guid) then
            size = size + 1
            if IL.Roster:Get(guid) then gm = gm + 1 end
            if UnitIsGroupLeader(unit) then leader = guid end
        end
    end
    return math.max(size, 1), gm, leader or IL.Roster.me
end

local function IsGuildRun(d)
    if d.size <= 5 then return d.gm >= 3 end
    return d.gm * 2 > d.size
end

local function LootMethod()
    if not (C_PartyInfo and C_PartyInfo.GetLootMethod and Enum.LootMethod) then return "group" end
    return C_PartyInfo.GetLootMethod() == Enum.LootMethod.Masterlooter and "master" or "group"
end

local function NpcID(guid)
    return tonumber(guid:match("^%a+%-%d+%-%d+%-%d+%-%d+%-(%d+)%-"))
end

---------------------------------------------------------------------------
-- Recording
---------------------------------------------------------------------------
local fight      -- { enc, name, bosses = { [guid] = true } } during an encounter
local seen = {}  -- [guid] = { name, enc }: creatures seen in the boss frames in this instance
local kills = {} -- [guid] = kill
local byEnc = {} -- [encounterID] = the latest kill of that encounter
local instance   -- the instance the tables above belong to
RaidLoot.last = nil -- the last kill recorded, for the in-game check

local function ScanBossFrames()
    for i = 1, 5 do
        local unit = "boss" .. i
        local guid = UnitGUID(unit)
        if guid and not Secret(guid) then
            local name = UnitName(unit)
            seen[guid] = { name = not Secret(name) and name or nil, enc = fight and fight.enc }
            if fight then fight.bosses[guid] = true end
        end
    end
end

local function NewKill(guids, boss, enc)
    local place = Place()
    if not place or not boss then return nil end
    local size, gm, leader = Group()
    table.sort(guids)
    local key = guids[1] or ("E" .. tostring(enc) .. ":" .. IL.Util.ShortGuid(leader) .. ":"
        .. math.floor(GetServerTime() / 3600))
    local kill = { key = key, place = place, boss = boss, enc = enc, npc = guids[1] and NpcID(guids[1]),
        ts = GetServerTime(), size = size, gm = gm, method = LootMethod(), window = {}, hist = {} }
    for _, guid in ipairs(guids) do kills[guid] = kill end
    if enc then byEnc[enc] = kill end
    return kill
end

-- The most of each item seen: in a loot window, or in the loot history.
local function Items(kill)
    local items, hist = {}, {}
    for _, id in pairs(kill.hist) do hist[id] = (hist[id] or 0) + 1 end
    for id, n in pairs(kill.window) do items[id] = n end
    for id, n in pairs(hist) do items[id] = math.max(items[id] or 0, n) end
    return items
end

-- Whether other members' records of this kill already hold at least as many of every item.
local function Covered(kill, items)
    local most = {}
    IL.Sync:Each("drops", function(rec)
        if rec.d.kill == kill.key and not IL.Roster:SameMain(rec.own, IL.Roster.me) then
            for id, n in pairs(rec.d.items) do most[id] = math.max(most[id] or 0, n) end
        end
    end)
    for id, n in pairs(items) do
        if (most[id] or 0) < n then return false end
    end
    return true
end

local function Save(kill)
    local items = Items(kill)
    if not next(items) then return end
    local id = kill.key .. ":" .. IL.Util.ShortGuid(IL.Roster.me)
    if not IL.Sync:Get("drops", id) and Covered(kill, items) then return end
    IL.Sync:Put("drops", id, { place = kill.place, boss = kill.boss, enc = kill.enc, npc = kill.npc, ts = kill.ts,
        kill = kill.key, items = items, size = kill.size, gm = kill.gm, method = kill.method })
    RaidLoot.last = kill
end

function RaidLoot:PLAYER_ENTERING_WORLD()
    local name = GetInstanceInfo()
    if name ~= instance then
        instance, fight = name, nil
        wipe(seen); wipe(kills); wipe(byEnc)
    end
end

function RaidLoot:ENCOUNTER_START(enc, name)
    fight = { enc = enc, name = name, bosses = {} }
    ScanBossFrames()
end

function RaidLoot:INSTANCE_ENCOUNTER_ENGAGE_UNIT()
    ScanBossFrames()
end

function RaidLoot:ENCOUNTER_END(enc, name, _, _, success)
    ScanBossFrames()
    local f = fight
    fight = nil
    if success ~= 1 or not IL.ready then return end
    local guids = {}
    for guid in pairs(f and f.enc == enc and f.bosses or {}) do guids[#guids + 1] = guid end
    NewKill(guids, name, enc)
end

function RaidLoot:LOOT_OPENED()
    if not IL.ready or not GetLootSourceInfo then return end
    local found = {}
    for slot = 1, GetNumLootItems() do
        local _, _, _, _, quality = GetLootSlotInfo(slot)
        local id = IL.Util.ItemID(GetLootSlotLink(slot))
        if id and quality and not Secret(quality) and quality >= MIN_QUALITY then
            local sources = { GetLootSourceInfo(slot) }
            for i = 1, #sources, 2 do
                local guid = sources[i]
                if type(guid) == "string" and not Secret(guid) then
                    local kill = kills[guid] or (seen[guid] and NewKill({ guid }, seen[guid].name, seen[guid].enc))
                    if kill then
                        found[kill] = found[kill] or {}
                        found[kill][id] = (found[kill][id] or 0) + 1
                        break
                    end
                end
            end
        end
    end
    for kill, items in pairs(found) do
        for id, n in pairs(items) do kill.window[id] = math.max(kill.window[id] or 0, n) end
        Save(kill)
    end
end

function RaidLoot:LOOT_HISTORY_UPDATE_DROP(enc, list)
    local kill = IL.ready and byEnc[enc]
    if not kill or not (C_LootHistory and C_LootHistory.GetSortedInfoForDrop) then return end
    local info = C_LootHistory.GetSortedInfoForDrop(enc, list)
    if type(info) ~= "table" or Secret(info) then return end
    local id = IL.Util.ItemID(info.itemHyperlink)
    local item = id and ItemInfo(id)
    if not item or item.quality < MIN_QUALITY then return end
    kill.hist[list] = id
    Save(kill)
end

---------------------------------------------------------------------------
-- Roll-up: kills older than 90 days into one total per boss and month
---------------------------------------------------------------------------
local function Month(ts) return date("!%Y%m", ts) end

-- Kills from the records, one per kill key: { [key] = { place, boss, ts, guild, items } }.
local function Kills(pred)
    local out = {}
    IL.Sync:Each("drops", function(rec)
        local d = rec.d
        if pred and not pred(d) then return end
        local k = out[d.kill]
        if not k then
            k = { place = d.place, boss = d.boss, ts = d.ts, guild = IsGuildRun(d), items = {} }
            out[d.kill] = k
        end
        k.ts = math.min(k.ts, d.ts)
        for id, n in pairs(d.items) do k.items[id] = math.max(k.items[id] or 0, n) end
    end)
    return out
end

function RaidLoot:RollUp()
    local cutoff = GetServerTime() - ROLLUP_AFTER
    local totals = {}
    for _, k in pairs(Kills(function(d) return d.ts < cutoff end)) do
        local month = Month(k.ts)
        -- Only whole months: every kill in it is past the cutoff.
        if month < Month(cutoff) then
            local id = k.place .. "|" .. k.boss .. "|" .. month
            local t = totals[id]
            if not t then
                t = { place = k.place, boss = k.boss, month = month, kills = 0, guildKills = 0, items = {}, first = {} }
                totals[id] = t
            end
            t.kills = t.kills + 1
            if k.guild then t.guildKills = t.guildKills + 1 end
            for item in pairs(k.items) do
                t.items[item] = (t.items[item] or 0) + 1
                t.first[item] = math.min(t.first[item] or k.ts, k.ts)
            end
        end
    end
    for id, t in pairs(totals) do
        local old = IL.Sync:Get("dropTotals", id)
        if not old or old.d.kills < t.kills then IL.Sync:Put("dropTotals", id, t) end
    end
end

---------------------------------------------------------------------------
-- Reading
---------------------------------------------------------------------------
-- Which recorded bosses belong to a wishlist key: a raid key's own records, or a dungeon wishlist's (dj:) bosses by
-- name (dungeon wings share an instance but not their bosses).
local function Matcher(key)
    if IL.DungeonLoot:IsDungeon(key) then
        local bosses = {}
        for _, b in ipairs(IL.DungeonLoot:Bosses(key) or {}) do bosses[b.name] = true end
        return function(d) return bosses[d.boss] == true end
    end
    return function(d) return d.place == key end
end

-- Known drops for a wishlist key: { { id, boss, pct, src, drops, kills, guildKills } }, by boss then item.
-- pct and src: the shipped chance and its source ("f" seen in Forever, "c" Classic). drops: the guild's kills it
-- dropped in; kills and guildKills: the boss's recorded kills, and how many were guild runs.
function RaidLoot:Known(key)
    local byItem, out, bosses = {}, {}, {}
    local function Row(id, boss)
        local r = byItem[id]
        if not r then
            r = { id = id, boss = boss }
            byItem[id] = r
            out[#out + 1] = r
        end
        return r
    end
    local function Boss(name)
        bosses[name] = bosses[name] or { kills = 0, guildKills = 0 }
        return bosses[name]
    end
    for _, b in ipairs(IL.RAID_LOOT and IL.RAID_LOOT[key] or {}) do
        for _, it in ipairs(b.items) do
            local r = Row(it[1], b.boss)
            r.pct, r.src = it[2], it[3]
        end
    end
    for _, b in ipairs(IL.DungeonLoot:IsDungeon(key) and IL.DungeonLoot:Bosses(key) or {}) do
        for _, it in ipairs(b.loot) do Row(it.id, b.name) end
    end
    local match, rolled = Matcher(key), {}
    IL.Sync:Each("dropTotals", function(rec)
        local d = rec.d
        if not match(d) then return end
        rolled[d.place .. "|" .. d.boss .. "|" .. d.month] = true
        local b = Boss(d.boss)
        b.kills, b.guildKills = b.kills + d.kills, b.guildKills + d.guildKills
        for id, n in pairs(d.items) do
            local r = Row(id, d.boss)
            r.drops = (r.drops or 0) + n
        end
    end)
    for _, k in pairs(Kills(match)) do
        if not rolled[k.place .. "|" .. k.boss .. "|" .. Month(k.ts)] then
            local b = Boss(k.boss)
            b.kills = b.kills + 1
            if k.guild then b.guildKills = b.guildKills + 1 end
            for id in pairs(k.items) do
                local r = Row(id, k.boss)
                r.drops = (r.drops or 0) + 1
            end
        end
    end
    for _, r in ipairs(out) do
        local b = bosses[r.boss]
        if b and b.kills > 0 then r.kills, r.guildKills, r.drops = b.kills, b.guildKills, r.drops or 0 end
    end
    table.sort(out, function(a, b)
        if a.boss ~= b.boss then return a.boss < b.boss end
        return a.id < b.id
    end)
    return out
end

-- Known drops in every raid and dungeon wishlist whose names contain `typed` (lowercase), for the item pickers to
-- list first: { { item, name, quality, note = "place: boss" } }, sorted by name.
function RaidLoot:KnownByName(typed)
    local out, seenItem, keys = {}, {}, {}
    for _, r in ipairs(IL.RAIDS) do keys[#keys + 1] = { key = r.key, name = r.name } end
    for _, d in ipairs(IL.DungeonLoot:Available() and IL.DungeonLoot:Dungeons() or {}) do
        keys[#keys + 1] = { key = d.key, name = d.name }
    end
    for _, k in ipairs(keys) do
        for _, row in ipairs(RaidLoot:Known(k.key)) do
            local info = ItemInfo(row.id)
            local name = info and info.name or C_Item.GetItemNameByID(row.id)
            if not seenItem[row.id] and name and strlower(name):find(typed, 1, true) then
                seenItem[row.id] = true
                out[#out + 1] = { item = row.id, name = name, quality = info and info.quality,
                    note = k.name .. ": " .. row.boss }
            end
        end
    end
    table.sort(out, function(a, b) return a.name < b.name end)
    return out
end

-- When the guild first saw the item drop, or nil.
function RaidLoot:FirstSeen(itemID)
    local first
    IL.Sync:Each("drops", function(rec)
        if rec.d.items[itemID] and (not first or rec.d.ts < first) then first = rec.d.ts end
    end)
    IL.Sync:Each("dropTotals", function(rec)
        local ts = rec.d.first[itemID]
        if ts and (not first or ts < first) then first = ts end
    end)
    return first
end

-- How a known drop's chance reads: "3 of 5 kills" from the guild's records, else the shipped chance.
-- Returns the text and its kind: "guild", "forever", "classic", or nil.
function RaidLoot:Chance(row)
    if row.kills then return format(L["%d of %d kills"], row.drops, row.kills), "guild" end
    if row.pct and row.pct > 0 then
        return format("%g%%", row.pct), row.src == "f" and "forever" or "classic"
    end
    return "", nil
end

---------------------------------------------------------------------------
-- In-game check: what the recorder has seen in this instance.
---------------------------------------------------------------------------
IL.Debug:RegisterProbe("drops", L["Inside a dungeon or raid, after a boss kill: reports what drop recording saw."],
    function(done)
        local nSeen, nKills, nItems = 0, 0, 0
        for _ in pairs(seen) do nSeen = nSeen + 1 end
        for _ in pairs(byEnc) do nKills = nKills + 1 end
        local last = RaidLoot.last
        if last then
            for _ in pairs(Items(last)) do nItems = nItems + 1 end
        end
        local details = {
            place = Place(), bossFramesSeen = nSeen, encounterKills = nKills, lootMethod = LootMethod(),
            sourceAPI = GetLootSourceInfo ~= nil,
            historyAPI = C_LootHistory ~= nil and C_LootHistory.GetSortedInfoForDrop ~= nil,
            lastKill = last and last.boss, lastItems = nItems,
        }
        done(details.place ~= nil and nSeen > 0, format(L["%s: %d boss(es) seen, %d kill(s), last %s"],
            tostring(details.place), nSeen, nKills, tostring(details.lastKill)), details)
    end)
