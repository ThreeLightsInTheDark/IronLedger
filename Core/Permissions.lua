-- Capabilities by guild rank, and personal roles. The Guild Master (rank index 0) always has every capability, and so
-- does a character holding the Addon Admin role.
-- The grid is keyed by rank name, so moving, adding or deleting ranks in game keeps each rank's permissions; renaming
-- a rank leaves its old entry behind (the Permissions panel lists those) and the new name starts with none.
-- Checks on received data always use this client's own roster, so a demotion applies as soon as the roster updates.
local _, IL = ...
local L = IL.L
local Perm = IL:NewModule("Perm")

-- Capability -> label, in the order the Permissions panel shows them.
Perm.CAPABILITIES = {
    { "admin.config", L["Admin: Settings and Permissions"] },
    { "schedule.edit", L["Create and Edit Raid Events"] },
    { "teams.edit", L["Edit Raid Teams"] },
    { "roster.manage", L["Build Raid Rosters (Confirm, Bench)"] },
    { "alts.verify", L["Confirm Alt Links"] },
    { "lc.ml", L["Run Loot Council Sessions (Master Looter)"] },
    { "lc.configure", L["Assign Council Seats and Roles"] },
    { "loot.edit", L["Edit Loot Records, Answer Appeals"] },
    { "attendance.record", L["Record Attendance"] },
    { "consumables.edit", L["Configure Consumables"] },
    { "fifty.admin", L["Run the 50/50"] },
    { "craft.moderate", L["Moderate Crafting Orders"] },
    { "bank.edit", L["Update the Bank Ledger"] },
    { "recruit.view", L["See Recruitment and Trial Notes"] },
    { "board.post", L["Post Announcements and Polls"] },
}

-- Personal roles granted on top of rank. "seat" and "substitute" are per raid team.
Perm.ROLES = {
    { "addonAdmin", L["Addon Admin"] },
    { "finalAuthority", L["Final Authority"] },
    { "deputy", L["Deputy Final Authority"] },
    { "fiftyRunner", L["50/50 Runner"] },
    { "bankChar", L["Bank Character"] },
}

function Perm:OnInit()
    -- One record, id "ranks": d.caps[rankName][capability] = true, d.flags[rankName] = { trial = true, alt = true }.
    IL.Sync:RegisterDataset("perms", {
        class = "high", capability = "admin.config",
        validate = function(rec)
            return rec.id == "ranks" and type(rec.d.caps) == "table" and type(rec.d.flags) == "table"
        end,
    })
    -- One record per player GUID: d.roles[role] = true, d.seats[teamId] = "officer" | "rep", d.subs[teamId] = true.
    -- Addon Admins, one record per character GUID with nothing in it: the record existing is the grant. Kept apart
    -- from "roles" because those are written with lc.configure, and this grant needs admin.config.
    IL.Sync:RegisterDataset("addonAdmins", {
        class = "high", capability = "admin.config",
        validate = function(rec) return rec.id:find("^Player%-") ~= nil end,
    })
    IL.Sync:RegisterDataset("roles", {
        class = "high", capability = "lc.configure",
        validate = function(rec)
            return type(rec.d.roles) == "table" and type(rec.d.seats) == "table" and type(rec.d.subs) == "table"
        end,
    })
end

local function RankRecord()
    local rec = IL.Sync:Get("perms", "ranks")
    return rec and rec.ver and not rec.del and rec.d
end

-- The member's rank name, and whether that rank is Guild Master.
local function Rank(guid)
    local index = IL.Roster:RankIndex(guid)
    return IL.Roster:RankName(guid), index == 0
end

-- An Addon Admin has every capability the Guild Master has, whatever the character's rank. The role is per
-- character and does not follow alt links.
function Perm:IsAddonAdmin(guid)
    local rec = IL.Sync:Get("addonAdmins", guid)
    return rec ~= nil and rec.ver == true and IL.Roster:Get(guid) ~= nil
end

function Perm:Has(guid, capability)
    local rank, gm = Rank(guid)
    if gm or Perm:IsAddonAdmin(guid) then return true end
    local d = RankRecord()
    return rank ~= nil and d ~= nil and d.caps[rank] ~= nil and d.caps[rank][capability] == true
end

function Perm:Me(capability)
    return IL.Roster.me ~= nil and Perm:Has(IL.Roster.me, capability)
end

-- An officer for the addon's purposes: the Guild Master, or a rank with at least one capability.
function Perm:IsOfficer(guid)
    local rank, gm = Rank(guid)
    if gm or Perm:IsAddonAdmin(guid) then return true end
    local d = RankRecord()
    return rank ~= nil and d ~= nil and d.caps[rank] ~= nil and next(d.caps[rank]) ~= nil
end

function Perm:MeOfficer()
    return IL.Roster.me ~= nil and Perm:IsOfficer(IL.Roster.me)
end

function Perm:RankFlag(guid, flag)
    local rank = Rank(guid)
    local d = RankRecord()
    return rank ~= nil and d ~= nil and d.flags[rank] ~= nil and d.flags[rank][flag] == true
end

function Perm:IsTrial(guid)
    return Perm:RankFlag(guid, "trial")
end

local function Roles(guid)
    local rec = IL.Sync:Get("roles", guid)
    return rec and rec.ver and not rec.del and rec.d
end
Perm.Roles = Roles

function Perm:HasRole(guid, role, teamId)
    if role == "addonAdmin" then return Perm:IsAddonAdmin(guid) end
    local d = Roles(guid)
    if not d or not IL.Roster:Get(guid) then return false end
    if role == "seat" then return d.seats[teamId] ~= nil end
    if role == "substitute" then return d.subs[teamId] == true end
    return d.roles[role] == true
end

-- Every guild member holding a role, as a list of GUIDs.
function Perm:Holders(role, teamId)
    local out = {}
    IL.Sync:Each(role == "addonAdmin" and "addonAdmins" or "roles", function(rec)
        if Perm:HasRole(rec.id, role, teamId) then out[#out + 1] = rec.id end
    end)
    table.sort(out)
    return out
end

-- Online guild members holding a capability.
function Perm:Online(capability)
    local out = {}
    IL.Roster:Each(function(guid, entry)
        if entry.online and Perm:Has(guid, capability) then out[#out + 1] = guid end
    end)
    return out
end

-- Whether this character may give and remove a role: admin.config for Addon Admin, lc.configure for the others.
function Perm:CanGrant(role)
    return Perm:Me(role == "addonAdmin" and "admin.config" or "lc.configure")
end

-- A role grant or removal for one player. Needs lc.configure, or admin.config for Addon Admin.
function Perm:SetRole(guid, role, teamId, value)
    if role == "addonAdmin" then
        if value then return IL.Sync:Put("addonAdmins", guid, {}) end
        return IL.Sync:Delete("addonAdmins", guid)
    end
    local d = IL.Util.Copy(Roles(guid) or { roles = {}, seats = {}, subs = {} })
    if role == "seat" then
        d.seats[teamId] = value or nil
    elseif role == "substitute" then
        d.subs[teamId] = value and true or nil
    else
        d.roles[role] = value and true or nil
    end
    return IL.Sync:Put("roles", guid, d)
end

-- Rank names in the grid that no guild rank has any more (renamed or deleted in game), sorted.
function Perm:LeftoverRanks()
    local d, current, out = RankRecord(), {}, {}
    if not d then return out end
    for _, name in pairs(IL.Roster.ranks) do current[name] = true end
    local seen = {}
    for _, t in ipairs({ d.caps, d.flags }) do
        for name, set in pairs(t) do
            if not current[name] and not seen[name] and next(set) then
                seen[name] = true
                out[#out + 1] = name
            end
        end
    end
    table.sort(out)
    return out
end

-- Takes a rank name's entry out of the grid.
function Perm:ForgetRank(rank)
    local d = IL.Util.Copy(RankRecord() or { caps = {}, flags = {} })
    d.caps[rank], d.flags[rank] = nil, nil
    return IL.Sync:Put("perms", "ranks", d)
end

-- Rank grid edits, by rank name. Needs admin.config.
function Perm:SetRankCap(rank, capability, value)
    local d = IL.Util.Copy(RankRecord() or { caps = {}, flags = {} })
    d.caps[rank] = d.caps[rank] or {}
    d.caps[rank][capability] = value and true or nil
    return IL.Sync:Put("perms", "ranks", d)
end

function Perm:SetRankFlag(rank, flag, value)
    local d = IL.Util.Copy(RankRecord() or { caps = {}, flags = {} })
    d.flags[rank] = d.flags[rank] or {}
    d.flags[rank][flag] = value and true or nil
    return IL.Sync:Put("perms", "ranks", d)
end

-- The starting grid written when the Guild Master enables the addon: the rank below Guild Master gets every
-- capability except admin settings. The Guild Master adjusts it from the Permissions panel.
function Perm:DefaultRanks()
    local caps, second = {}, IL.Roster.ranks[1]
    if second then
        caps[second] = {}
        for _, c in ipairs(Perm.CAPABILITIES) do
            if c[1] ~= "admin.config" then caps[second][c[1]] = true end
        end
    end
    return { caps = caps, flags = {} }
end
