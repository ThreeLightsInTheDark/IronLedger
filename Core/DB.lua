-- Saved data. IronLedgerDB is account-wide; each guild's data lives under its own key (the guild name), so
-- characters in other guilds never mix data.
local _, IL = ...
local DB = {}
IL.DB = DB

local SCHEMA = 1

function DB:Open()
    local db = type(IronLedgerDB) == "table" and IronLedgerDB or {}
    db.schema = db.schema or SCHEMA
    -- Migrations from older schemas go here, oldest first, each naming the release it came from.
    db.account = db.account or {}
    db.account.chars = db.account.chars or {}
    db.account.ui = db.account.ui or {}
    db.account.minimap = db.account.minimap or {}
    db.account.quick = db.account.quick or {}  -- the quick buttons (UI/Launcher.lua)
    db.guilds = db.guilds or {}
    IronLedgerDB = db
    IL.db = db
end

function DB:Guild(key)
    local g = IL.db.guilds[key]
    if not g then
        g = {}
        IL.db.guilds[key] = g
    end
    g.clock = g.clock or 0  -- Lamport counter for record revisions
    g.seq = g.seq or 0      -- counter for new record ids
    g.data = g.data or {}   -- synced records by dataset
    g.state = g.state or {} -- local state that is never synced
    g.prefs = g.prefs or {} -- this account's personal settings for the guild
    return g
end

-- A module's local state table inside the current guild.
function DB:State(module)
    local s = IL.guild.state[module]
    if not s then
        s = {}
        IL.guild.state[module] = s
    end
    return s
end
