--[[
Dungeon loot tables from ForeverDungeonJournal, when it is installed, so members can keep wishlists for endgame
dungeons (and test wishlists and the loot council before any raid gear is known).

The journal shares its namespace as the global ForeverDungeonJournal_NS. Its data is its own, not a published
interface: DB[dungeon] = { level = "55-60", bosses = { { name, loot = { { itemID, name, slot, quality } } } } }.
A journal update could change that layout, so it is read defensively: anything that doesn't look as expected is
skipped, and with nothing usable (or no journal) the dungeon lists and the loot browser stay hidden.

Only dungeons whose level range reaches the highest level in the journal are offered: the endgame ones.
Their wishlist keys are "dj:" .. the journal's dungeon name.
]]
local _, IL = ...
local DL = {}
IL.DungeonLoot = DL

local PREFIX = "dj:"
local cache  -- built on first use, after every addon has loaded: { list, byKey, items }

local function Range(level)
    if type(level) ~= "string" then return nil end
    local lo, hi = level:match("^(%d+)%-(%d+)")
    return tonumber(lo), tonumber(hi)
end

local function ReadBosses(bosses)
    local out = {}
    for _, b in ipairs(bosses) do
        if type(b) == "table" and type(b.name) == "string" and type(b.loot) == "table" then
            local loot = {}
            for _, it in ipairs(b.loot) do
                if type(it) == "table" and type(it[1]) == "number" and type(it[2]) == "string" then
                    loot[#loot + 1] = { id = it[1], name = it[2], slot = type(it[3]) == "string" and it[3] or "",
                        quality = type(it[4]) == "number" and it[4] or 1 }
                end
            end
            if #loot > 0 then out[#out + 1] = { name = b.name, loot = loot } end
        end
    end
    return out
end

local function Build()
    local c = { list = {}, byKey = {}, items = {} }
    local ns = ForeverDungeonJournal_NS
    local db = type(ns) == "table" and ns.DB
    if type(db) ~= "table" then return c end
    local found, top = {}, 0
    for name, d in pairs(db) do
        if type(name) == "string" and type(d) == "table" and type(d.bosses) == "table" then
            local lo, hi = Range(d.level)
            if hi then
                found[#found + 1] = { name = name, low = lo, high = hi, bosses = d.bosses }
                top = math.max(top, hi)
            end
        end
    end
    for _, e in ipairs(found) do
        if e.high == top then
            local entry = { key = PREFIX .. e.name, name = e.name, low = e.low, high = e.high, bosses = ReadBosses(e.bosses) }
            if #entry.bosses > 0 then
                c.list[#c.list + 1] = entry
                c.byKey[entry.key] = entry
                for _, b in ipairs(entry.bosses) do
                    for _, it in ipairs(b.loot) do c.items[it.id] = c.items[it.id] or it end
                end
            end
        end
    end
    table.sort(c.list, function(a, b)
        if a.low ~= b.low then return a.low < b.low end
        return a.name < b.name
    end)
    return c
end

local function Cache()
    cache = cache or Build()
    return cache
end

-- True when the journal is installed and has at least one endgame dungeon we can read.
function DL:Available() return #Cache().list > 0 end

-- The endgame dungeons, lowest level first: { { key, name, low, high, bosses } }.
function DL:Dungeons() return Cache().list end

function DL:IsDungeon(key) return type(key) == "string" and key:sub(1, #PREFIX) == PREFIX end

-- The dungeon's name for a wishlist key, or nil when the key isn't a dungeon's.
function DL:Name(key)
    if DL:IsDungeon(key) then return key:sub(#PREFIX + 1) end
end

-- Bosses and their loot for a dungeon key: { { name, loot = { { id, name, slot, quality } } } }, or nil.
function DL:Bosses(key)
    local e = Cache().byKey[key]
    return e and e.bosses
end

-- The journal's name and quality for an item, for showing it before the game has loaded the item's data.
function DL:Item(itemID)
    return Cache().items[itemID]
end
