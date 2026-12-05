--[[
Synced records and the protocol that keeps every member's copy the same.

A record: { id, ds, own, rev, ts, del, d } plus the local-only flags ver (verified) and q (provisional, below). rev
is a Lamport counter; the newer record wins by rev, then ts, then own.

Dataset classes decide who may write (docs/BUILD-PLAN.md section 3.5):
  member  - the owner (or another character of the same main). From anyone else the record is kept but unverified.
  officer - holders of the dataset's capability. From anyone else the record is kept but unverified.
  high    - holders of the capability. From anyone else the record is dropped.
An unverified record never replaces a verified one, and becomes verified when an allowed writer vouches for it:
the owner's own-records digest (member) or a capability holder's dataset digest (officer).

The setup datasets (config, perms, addonAdmins) are what every permission check rests on, and a client that has
never been set up can only recognize one sender on its own: the Guild Master, by roster rank. So that a newcomer
isn't idle until the Guild Master is online, it also takes a setup record that three online guild members list with
the same revision and checksum in their indexes. Such a record, and any setup record taken from someone other than
the Guild Master before the Guild Master has confirmed the config, is provisional (q). The Guild Master's copy
replaces a provisional record whatever its revision, and the Guild Master's matching digest or record confirms it.

Protocol:
  HELLO  (GUILD)   on load: version, dataset digests and own-records digests.
  DIGEST (GUILD)   periodic, the same content. Restricted datasets go by whisper to holders instead.
  INDEX? (WHISPER) asks a peer for a dataset's id -> {rev, checksum} index after a digest mismatch.
  INDEX  (WHISPER) the index.
  NEED   (WHISPER) ids the asker lacks or has older.
  RECS   (WHISPER) a batch of records.
  PUSH   (GUILD)   one record, sent on every local write.
]]
local _, IL = ...
local L = IL.L
local Sync = IL:NewModule("Sync")
local Util = IL.Util

local defs = {}
Sync.defs = defs
local cache = {} -- ds -> { sum, n } digest cache, cleared on change
local ownCache = {} -- ds -> guid -> sum of that owner's records
local pending = {} -- ds -> true while an exchange for it is in progress
local TOMBSTONE_DAYS = 60
local BATCH = 20
local QUORUM = 3 -- members who must agree on a setup record before a new client takes it without the Guild Master
local ROOT = { config = true, perms = true, addonAdmins = true } -- the setup datasets
local votes = {} -- ds -> id -> "rev:checksum" -> { [sender guid] = true }, from the indexes members sent
local asked = {} -- ds -> sender guid -> GetTime() of the last index request made to collect a vote

---------------------------------------------------------------------------
-- Datasets
---------------------------------------------------------------------------
-- def: { class = "member" | "officer" | "high", capability, visibleTo = capability | function(guid),
--        validate = function(rec) -> ok, canWrite = function(senderGuid, rec, old) -> ok, retention = seconds }
function Sync:RegisterDataset(name, def)
    def.name = name
    defs[name] = def
end

local function Store(ds)
    local t = IL.guild.data[ds]
    if not t then
        t = {}
        IL.guild.data[ds] = t
    end
    return t
end

local function Invalidate(ds)
    cache[ds] = nil
    ownCache[ds] = nil
end

function Sync:Get(ds, id)
    if not IL.guild then return nil end
    local t = IL.guild.data[ds]
    local rec = t and t[id]
    if rec and not rec.del then return rec end
end

-- A deleted record's tombstone (its time in ts, anything kept in d), or nil if it was never deleted or has been
-- written since.
function Sync:Tombstone(ds, id)
    if not IL.guild then return nil end
    local t = IL.guild.data[ds]
    local rec = t and t[id]
    return rec and rec.del and rec or nil
end

-- When the record was deleted, or nil.
function Sync:Deleted(ds, id)
    local rec = Sync:Tombstone(ds, id)
    return rec and rec.ts
end

-- Calls fn(rec) for every live record.
function Sync:Each(ds, fn)
    if not IL.guild then return end
    local t = IL.guild.data[ds]
    if not t then return end
    for _, rec in pairs(t) do
        if not rec.del then fn(rec) end
    end
end

function Sync:Query(ds, pred)
    local out = {}
    Sync:Each(ds, function(rec)
        if not pred or pred(rec) then out[#out + 1] = rec end
    end)
    return out
end

function Sync:NewId()
    IL.guild.seq = IL.guild.seq + 1
    return Util.ShortGuid(IL.Roster.me) .. ":" .. IL.guild.seq
end

---------------------------------------------------------------------------
-- Rules
---------------------------------------------------------------------------
local function Newer(a, b)
    if a.rev ~= b.rev then return a.rev > b.rev end
    if a.ts ~= b.ts then return a.ts > b.ts end
    return a.own > b.own
end

local function Checksum(rec)
    return Util.Checksum({ rec.id, rec.rev, rec.own, rec.ts, rec.del or false, rec.d })
end

local function CanSee(def, guid)
    local v = def.visibleTo
    if not v then return true end
    if type(v) == "function" then return v(guid) end
    return IL.Perm:Has(guid, v)
end
Sync.CanSee = function(_, ds, guid) return CanSee(defs[ds], guid) end

-- Whether sender may write rec. old is the current local record, if any.
local function CanWrite(def, sender, rec, old)
    if def.canWrite then return def.canWrite(sender, rec, old) end
    if def.class == "member" then
        if not IL.Roster:SameMain(sender, rec.own) then return false end
        -- A member can't take over someone else's record by writing the same id.
        return not old or IL.Roster:SameMain(old.own, rec.own)
    end
    return IL.Perm:Has(sender, def.capability)
end

local function Valid(def, rec)
    if type(rec.id) ~= "string" or #rec.id > 80 or type(rec.d) ~= "table" or type(rec.rev) ~= "number"
        or type(rec.ts) ~= "number" or type(rec.own) ~= "string" then
        return false
    end
    if rec.del then return true end
    if not def.validate then return true end
    local ok, result = pcall(def.validate, rec)
    return ok and result and true or false
end

local function Expired(def, rec, now)
    if rec.del then return rec.ts < now - TOMBSTONE_DAYS * 86400 end
    return def.retention ~= nil and rec.ts < now - def.retention
end

---------------------------------------------------------------------------
-- Setup without the Guild Master
---------------------------------------------------------------------------
local function FromGM(guid)
    return IL.Roster:RankIndex(guid) == 0
end

-- True until the Guild Master has confirmed this client's copy of the config.
local function Bootstrapping()
    local t = IL.guild.data.config
    local rec = t and t.guild
    return not (rec and rec.ver and not rec.q)
end
Sync.Bootstrapping = Bootstrapping

-- Notes what a member's index lists. Each member has one vote per record: a new index replaces their earlier one.
local function RecordVotes(ds, sender, idx)
    local byId = votes[ds]
    if not byId then
        byId = {}
        votes[ds] = byId
    end
    for _, keys in pairs(byId) do
        for _, who in pairs(keys) do who[sender] = nil end
    end
    for id, info in pairs(idx) do
        if type(id) == "string" and type(info) == "table" and type(info[1]) == "number" and type(info[2]) == "number" then
            local keys = byId[id]
            if not keys then
                keys = {}
                byId[id] = keys
            end
            local key = info[1] .. ":" .. info[2]
            keys[key] = keys[key] or {}
            keys[key][sender] = true
        end
    end
end

-- Whether enough members who are online now list exactly this version of a record.
local function Quorum(ds, id, rev, sum)
    local who = votes[ds] and votes[ds][id] and votes[ds][id][rev .. ":" .. sum]
    if not who then return false end
    local n = 0
    for guid in pairs(who) do
        if guid ~= IL.Roster.me and IL.Roster:IsOnline(guid) then n = n + 1 end
    end
    return n >= QUORUM
end

-- Asks a member for a setup dataset's index, to count as their vote. At most once a minute per member.
local function AskVote(ds, guid)
    local t = asked[ds]
    if not t then
        t = {}
        asked[ds] = t
    end
    local now = GetTime()
    if t[guid] and now - t[guid] < 60 then return end
    t[guid] = now
    C_Timer.After(1 + math.random() * 3, function() IL.Comm:Whisper(guid, "INDEX?", { s = ds }, "BULK") end)
end

-- The Guild Master holds the same data: nothing in the dataset is provisional any more.
local function Confirm(ds)
    local changed = false
    for _, rec in pairs(Store(ds)) do
        if rec.q then rec.q, changed = nil, true end
    end
    if changed then
        IL:Log("sync", "the Guild Master confirmed %s", ds)
        IL:Changed(ds)
    end
end

---------------------------------------------------------------------------
-- Writing
---------------------------------------------------------------------------
local function Wire(rec)
    return { i = rec.id, s = rec.ds, o = rec.own, r = rec.rev, t = rec.ts, x = rec.del, d = rec.d }
end

local function Unwire(w)
    return { id = w.i, ds = w.s, own = w.o, rev = w.r, ts = w.t, del = w.x and true or nil, d = w.d }
end

-- Sends one record to everyone allowed to see it.
local function Broadcast(rec)
    local def = defs[rec.ds]
    if not def.visibleTo then
        IL.Comm:Guild("PUSH", { r = Wire(rec) })
        return
    end
    IL.Roster:Each(function(guid, entry)
        if entry.online and CanSee(def, guid) then IL.Comm:Whisper(guid, "PUSH", { r = Wire(rec) }) end
    end)
end

local function Save(rec)
    Store(rec.ds)[rec.id] = rec
    if rec.rev > IL.guild.clock then IL.guild.clock = rec.rev end
    Invalidate(rec.ds)
    IL:Changed(rec.ds)
end

-- Writes a record as this character. For member datasets an existing record keeps its owner (an alt may edit its
-- main's record); for others the writer becomes the owner. Returns false when not allowed or invalid.
local function Write(ds, id, payload, del)
    local def = defs[ds]
    local me = IL.Roster.me
    local old = Store(ds)[id]
    local own = me
    if def.class == "member" and old then own = old.own end
    local rec = {
        id = id, ds = ds, own = own, ts = GetServerTime(), d = payload or {}, del = del or nil,
        rev = math.max(IL.guild.clock, old and old.rev or 0) + 1,
    }
    if not CanWrite(def, me, rec, old) or not Valid(def, rec) then
        IL:Log("sync", "refused local write %s/%s", ds, id)
        return false
    end
    rec.ver = true
    Save(rec)
    Broadcast(rec)
    return true, rec
end

function Sync:Put(ds, id, payload)
    return Write(ds, id, payload, false)
end

-- keep: a few fields to keep on the tombstone (a deleted record's history). Tombstones aren't validated, so keep it
-- small.
function Sync:Delete(ds, id, keep)
    if not Store(ds)[id] then return false end
    return Write(ds, id, keep or {}, true)
end

---------------------------------------------------------------------------
-- Receiving
---------------------------------------------------------------------------
local function Tamper(rec, sender)
    IL:Log("sync", "record %s/%s claims to be ours but we never wrote it (from %s)", rec.ds, rec.id,
        IL.Roster:Name(sender))
    for _, guid in ipairs(IL.Perm:Online("admin.config")) do
        IL.Comm:Whisper(guid, "TAMPER", { s = rec.ds, i = rec.id, from = sender })
    end
end

-- Merges one record from sender. Returns true when it changed local data.
local function Accept(w, sender)
    if type(w) ~= "table" or type(w.s) ~= "string" then return false end
    local def = defs[w.s]
    if not def then return false end
    if not IL:IsSetUp() and w.s ~= "config" and w.s ~= "perms" then return false end
    local rec = Unwire(w)
    if not Valid(def, rec) or Expired(def, rec, GetServerTime()) then return false end
    if not CanSee(def, IL.Roster.me) then return false end
    local old = Store(rec.ds)[rec.id]
    local allowed = CanWrite(def, sender, rec, old)
    local gm = FromGM(sender)
    -- A setup record from anyone but the Guild Master stays provisional until the Guild Master confirms the config.
    local provisional = ROOT[rec.ds] and not gm and Bootstrapping()
    if not allowed and provisional and Quorum(rec.ds, rec.id, rec.rev, Checksum(rec)) then
        allowed = true
        IL:Log("sync", "took %s/%s because %d members agree on it", rec.ds, rec.id, QUORUM)
    end
    if not allowed and (def.class == "high" or rec.ds == "config") then return false end
    if rec.rev > IL.guild.clock then IL.guild.clock = rec.rev end
    if old and not Newer(rec, old) then
        if not (gm and old.q and ROOT[rec.ds]) then
            if allowed and not old.ver and old.rev == rec.rev and Checksum(old) == Checksum(rec) then
                old.ver = true
                IL:Changed(rec.ds)
            end
            return false
        end
        if old.rev == rec.rev and Checksum(old) == Checksum(rec) then
            old.q = nil
            IL:Changed(rec.ds)
            return false
        end
        -- Otherwise the Guild Master's copy replaces the provisional one, whatever its revision.
        IL:Log("sync", "the Guild Master's %s/%s replaced a provisional copy", rec.ds, rec.id)
    end
    if old and old.ver and not allowed then return false end
    if rec.own == IL.Roster.me and sender ~= IL.Roster.me and not allowed then Tamper(rec, sender) end
    rec.ver = allowed
    rec.q = provisional or nil
    Save(rec)
    return true
end
Sync._Accept = Accept
Sync._Invalidate = Invalidate

---------------------------------------------------------------------------
-- Digests
---------------------------------------------------------------------------
local function Digest(ds)
    local c = cache[ds]
    if c then return c end
    local sum, n = 0, 0
    local t = IL.guild.data[ds]
    if t then
        for _, rec in pairs(t) do
            sum = (sum + Checksum(rec)) % 4294967296
            n = n + 1
        end
    end
    c = { sum, n }
    cache[ds] = c
    return c
end

-- Sum of the checksums of the records each owner holds in a member dataset.
local function OwnDigests(ds)
    local c = ownCache[ds]
    if c then return c end
    c = {}
    local t = IL.guild.data[ds]
    if t then
        for _, rec in pairs(t) do
            c[rec.own] = ((c[rec.own] or 0) + Checksum(rec)) % 4294967296
        end
    end
    ownCache[ds] = c
    return c
end

-- The digest message for a recipient: public datasets, or only the restricted ones they may see.
local function DigestPayload(forGuid)
    local dig, own = {}, {}
    local me = IL.Roster.me
    for name, def in pairs(defs) do
        local restricted = def.visibleTo ~= nil
        if (forGuid == nil and not restricted) or (forGuid ~= nil and restricted and CanSee(def, forGuid)) then
            if IL:IsSetUp() or name == "config" or name == "perms" then
                dig[name] = Digest(name)
                if def.class == "member" then
                    local mine = 0
                    for guid, sum in pairs(OwnDigests(name)) do
                        if IL.Roster:SameMain(guid, me) then mine = (mine + sum) % 4294967296 end
                    end
                    own[name] = mine
                end
            end
        end
    end
    return { ver = IL.VERSION, dig = dig, own = own }
end

-- Peers whose copy of ds is worth asking for: anyone for member/officer data, capability holders for high data.
local function UsefulSource(def, guid)
    if def.class == "high" or def.name == "config" then
        if def.canWrite then return true end
        return IL.Perm:Has(guid, def.capability)
    end
    return true
end

local function StartExchange(ds, guid)
    if pending[ds] then return end
    pending[ds] = true
    C_Timer.After(2 + math.random() * 4, function()
        local theirs = Sync.lastDigest[guid] and Sync.lastDigest[guid][ds]
        local mine = Digest(ds)
        if theirs and (theirs[1] ~= mine[1] or theirs[2] ~= mine[2]) then
            IL.Comm:Whisper(guid, "INDEX?", { s = ds }, "BULK")
        end
        -- Released after a while even if the peer never answers.
        C_Timer.After(20, function() pending[ds] = nil end)
    end)
end

Sync.lastDigest = {} -- guid -> ds -> {sum, n}

-- Acts on one dataset digest from sender: vouch when it matches, start an exchange when it doesn't.
local function Compare(ds, theirs, sender)
    local def = defs[ds]
    if not def or type(theirs) ~= "table" then return end
    local mine = Digest(ds)
    if theirs[1] == mine[1] and theirs[2] == mine[2] then
        if ROOT[ds] and FromGM(sender) then Confirm(ds) end
        -- A capability holder with the same data vouches for every officer record.
        if def.class == "officer" and IL.Perm:Has(sender, def.capability) then
            local changed = false
            for _, rec in pairs(Store(ds)) do
                if not rec.ver then rec.ver, changed = true, true end
            end
            if changed then IL:Changed(ds) end
        end
    elseif IL:IsSetUp() or ds == "config" or ds == "perms" then
        if UsefulSource(def, sender) then
            StartExchange(ds, sender)
        elseif ROOT[ds] and Bootstrapping() then
            AskVote(ds, sender)
        end
    end
end

local function OnDigest(p, sender)
    if type(p.dig) ~= "table" then return end
    -- Public and restricted digests arrive separately, so merge rather than replace.
    local last = Sync.lastDigest[sender] or {}
    Sync.lastDigest[sender] = last
    for ds, d in pairs(p.dig) do last[ds] = d end
    if IL.Comm.peers[sender] then IL.Comm.peers[sender].version = p.ver end
    -- Owners vouch for their own member records.
    if type(p.own) == "table" then
        for ds, sum in pairs(p.own) do
            local def = defs[ds]
            if def and def.class == "member" then
                local localSum = 0
                for guid, s in pairs(OwnDigests(ds)) do
                    if IL.Roster:SameMain(guid, sender) then localSum = (localSum + s) % 4294967296 end
                end
                if localSum == sum then
                    local changed = false
                    for _, rec in pairs(Store(ds)) do
                        if not rec.ver and IL.Roster:SameMain(rec.own, sender) then
                            rec.ver, changed = true, true
                        end
                    end
                    if changed then IL:Changed(ds) end
                end
            end
        end
    end
    for ds, theirs in pairs(p.dig) do Compare(ds, theirs, sender) end
end

---------------------------------------------------------------------------
-- Exchange
---------------------------------------------------------------------------
local function SendRecords(guid, ds, ids)
    local def = defs[ds]
    if not def or not CanSee(def, guid) then return end
    local t, batch = Store(ds), {}
    for _, id in ipairs(ids) do
        local rec = t[id]
        -- Only verified records are passed on for high data; anything else would be dropped anyway.
        if rec and (def.class ~= "high" or rec.ver) then
            batch[#batch + 1] = Wire(rec)
            if #batch == BATCH then
                IL.Comm:Whisper(guid, "RECS", { r = batch }, "BULK")
                batch = {}
            end
        end
    end
    if batch[1] then IL.Comm:Whisper(guid, "RECS", { r = batch }, "BULK") end
end

local function OnIndexRequest(p, sender)
    local def = defs[p.s]
    if not def or not CanSee(def, sender) then return end
    local idx = {}
    for id, rec in pairs(Store(p.s)) do
        idx[id] = { rec.rev, Checksum(rec) }
    end
    IL.Comm:Whisper(sender, "INDEX", { s = p.s, idx = idx }, "BULK")
end

local function OnIndex(p, sender)
    local def = defs[p.s]
    if not def or type(p.idx) ~= "table" then return end
    local t, need, give = Store(p.s), {}, {}
    local gm = FromGM(sender)
    if ROOT[p.s] and not gm and Bootstrapping() and not UsefulSource(def, sender) then
        -- A member this client can't check yet: their index is a vote. Ask only for what enough members agree on.
        RecordVotes(p.s, sender, p.idx)
        for id, info in pairs(p.idx) do
            if type(id) == "string" and type(info) == "table" and type(info[1]) == "number" and type(info[2]) == "number" then
                local rec = t[id]
                if (not rec or info[1] > rec.rev or (info[1] == rec.rev and info[2] ~= Checksum(rec)))
                    and Quorum(p.s, id, info[1], info[2]) then
                    need[#need + 1] = id
                end
            end
        end
        if need[1] then IL.Comm:Whisper(sender, "NEED", { s = p.s, ids = need }, "BULK") end
        return
    end
    -- Provisional setup records give way to the Guild Master's copy: differing ones are asked for whatever their
    -- revision, and ones the Guild Master doesn't have are dropped.
    local defer = gm and ROOT[p.s]
    for id, info in pairs(p.idx) do
        local rec = t[id]
        if type(info) == "table" then
            local differs = rec and (info[1] ~= rec.rev or info[2] ~= Checksum(rec))
            if not rec or info[1] > rec.rev or (info[1] == rec.rev and differs) or (defer and rec.q and differs) then
                need[#need + 1] = id
            end
            if rec and not (defer and rec.q) and (rec.rev > info[1] or (info[1] == rec.rev and differs)) then
                give[#give + 1] = id
            end
        end
    end
    local dropped = false
    for id, rec in pairs(t) do
        if p.idx[id] == nil then
            if defer and rec.q then
                t[id], dropped = nil, true
            else
                give[#give + 1] = id
            end
        end
    end
    if dropped then
        Invalidate(p.s)
        IL:Changed(p.s)
    end
    if need[1] then IL.Comm:Whisper(sender, "NEED", { s = p.s, ids = need }, "BULK") end
    if give[1] then SendRecords(sender, p.s, give) end
    pending[p.s] = nil
end

---------------------------------------------------------------------------
-- Upkeep
---------------------------------------------------------------------------
function Sync:Prune()
    local now = GetServerTime()
    for ds, def in pairs(defs) do
        local t = IL.guild.data[ds]
        if t then
            for id, rec in pairs(t) do
                if Expired(def, rec, now) then
                    t[id] = nil
                    Invalidate(ds)
                end
            end
        end
    end
end

function Sync:SendDigest()
    if not IL.guild then return end
    IL.Comm:Guild("DIGEST", DigestPayload(nil), "BULK")
    -- Restricted datasets: by whisper to each online peer allowed to see at least one of them.
    for guid in pairs(IL.Comm.peers) do
        if IL.Roster:IsOnline(guid) then
            local p = DigestPayload(guid)
            if next(p.dig) then IL.Comm:Whisper(guid, "DIGEST", p, "BULK") end
        end
    end
end

-- Datasets with no records still have a digest, so a peer can tell it lacks everything.
function Sync:Stats()
    local out = {}
    for name in pairs(defs) do
        local d = IL.guild and Digest(name) or { 0, 0 }
        out[#out + 1] = { name = name, count = d[2] }
    end
    table.sort(out, function(a, b) return a.name < b.name end)
    return out
end

function Sync:OnInit()
    -- The guild's config: whether the Guild Master has enabled the addon. Only admins write it.
    Sync:RegisterDataset("config", {
        class = "high", capability = "admin.config",
        validate = function(rec) return rec.id == "guild" and type(rec.d.enabled) == "boolean" end,
    })
    IL.Comm:Handle("HELLO", function(p, sender)
        OnDigest(p, sender)
        -- Answer a newcomer with our own digest so they can catch up without waiting for the next cycle, but only
        -- when our data differs from theirs, and only about four of the online members, so a login in a big guild
        -- doesn't draw a reply from everyone. The periodic digest covers the rest.
        local differs = false
        for ds, theirs in pairs(type(p.dig) == "table" and p.dig or {}) do
            local mine = defs[ds] and Digest(ds)
            if mine and type(theirs) == "table" and (theirs[1] ~= mine[1] or theirs[2] ~= mine[2]) then differs = true end
        end
        -- Config, perms and the Addon Admin list come only from admins (UsefulSource), so an admin always answers a
        -- newcomer whose copy of them differs: otherwise the dice could leave them waiting for the next periodic digest.
        local needsAdmin = false
        if IL.Perm:Me("admin.config") then
            for _, ds in ipairs({ "config", "perms", "addonAdmins" }) do
                local theirs, mine = type(p.dig) == "table" and p.dig[ds], Digest(ds)
                if type(theirs) ~= "table" or theirs[1] ~= mine[1] or theirs[2] ~= mine[2] then needsAdmin = true end
            end
        end
        local online = math.max(1, IL.Util.Count(IL.Comm.peers))
        if not (differs or needsAdmin) or (math.random() > 4 / online and not needsAdmin) then return end
        C_Timer.After(math.random() * 3, function()
            IL.Comm:Whisper(sender, "DIGEST", DigestPayload(nil), "BULK")
            local restricted = DigestPayload(sender)
            if next(restricted.dig) then IL.Comm:Whisper(sender, "DIGEST", restricted, "BULK") end
        end)
    end)
    IL.Comm:Handle("DIGEST", OnDigest)
    IL.Comm:Handle("INDEX?", OnIndexRequest)
    IL.Comm:Handle("INDEX", OnIndex)
    IL.Comm:Handle("NEED", function(p, sender)
        if type(p.ids) == "table" then SendRecords(sender, p.s, p.ids) end
    end)
    IL.Comm:Handle("RECS", function(p, sender)
        if type(p.r) ~= "table" then return end
        for _, w in ipairs(p.r) do Accept(w, sender) end
    end)
    IL.Comm:Handle("PUSH", function(p, sender) Accept(p.r, sender) end)
    IL.Comm:Handle("TAMPER", function(p, sender)
        if IL.Perm:Me("admin.config") then
            IL:Log("sync", "%s reports a forged record %s/%s from %s", IL.Roster:Name(sender), tostring(p.s),
                tostring(p.i), IL.Roster:Name(p.from))
            IL:Print(L["Warning: a guild member's addon reported a forged record. See the Debug panel."])
        end
    end)

    IL:Listen("GUILD_LOADED", function()
        Sync:Prune()
        IL.Comm:Guild("HELLO", DigestPayload(nil), "NORMAL")
        if Sync.ticker then Sync.ticker:Cancel() end
        Sync.ticker = C_Timer.NewTicker(IL.Settings:Get("syncInterval"), function()
            C_Timer.After(math.random() * 30, function() Sync:SendDigest() end)
        end)
    end)
    -- When the guild becomes set up, everything else can now be synced.
    IL:Listen("GUILD_READY", function()
        Sync:SendDigest()
        -- The Addon Admin list is only compared once set up, so look again at the digests already heard.
        for sender, last in pairs(Sync.lastDigest) do Compare("addonAdmins", last.addonAdmins, sender) end
    end)
end

-- The Guild Master turns the addon on for the guild.
function Sync:EnableGuild()
    if IL.Roster:RankIndex(IL.Roster.me) ~= 0 then return false end
    Sync:Put("config", "guild", { enabled = true })
    if not Sync:Get("perms", "ranks") then Sync:Put("perms", "ranks", IL.Perm:DefaultRanks()) end
    return true
end
