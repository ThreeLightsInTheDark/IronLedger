--[[
Raid teams (spec 3.2): name, size, members with each member's main role and off-role, and the team's leadership: a
Raid Leader, Assistants and a Master Looter. Council seats, substitutes and the Final Authority are roles
(Core/Permissions.lua): seats and substitutes are per team.

A member is a player (their main) holding a seat as one of their characters: the character the team counts on for its
class. One seat per player per team; the same player may sit on another team as another character (an off-night alt
team). Loot is still counted per player (Modules/LootHistory.lua); a raid's signups can ask to bring a different
character, which the team's leaders approve (Modules/Schedule.lua).

Team leaders manage their own team without the guild-wide permissions: its members and roles here, its events and
officer signup statuses (Modules/Schedule.lua). Who leads a team, and the team's name and size, stay with teams.edit.
The Master Looter is the player who assigns the team's loot: they can host loot council sessions for the team without
lc.ml (Modules/LootCouncil/Council.lua). teams.edit or the team's Raid Leader chooses them.
Leadership is read from the verified team record only, so nobody can lead a team by writing it themselves.
]]
local _, IL = ...
local L = IL.L
local Teams = IL:NewModule("Teams")

Teams.SIZES = { 10, 20, 40 }
-- Team roles. Signups use the plainer tank / healer / dps (Modules/Schedule.lua); SIGNUP maps one to the other.
Teams.ROLES = { "mt", "ot", "healer", "dps" }
Teams.LABELS = { mt = L["Main Tank"], ot = L["Off Tank"], healer = L["Healer"], dps = L["Damage"] }
Teams.SIGNUP = { mt = "tank", ot = "tank", healer = "healer", dps = "dps" }

-- Whether guid leads the team described by d (a team record's data): its Raid Leader or an Assistant, by main.
local function LeadsData(d, guid)
    if not d or not guid then return false end
    local main = IL.Roster:Main(guid)
    return d.leader == main or (type(d.assists) == "table" and d.assists[main] == true)
end

-- A team leader may change the members and their roles, nothing else: not the name, size or leadership. The Raid
-- Leader (not an Assistant) may also choose the Master Looter.
local function LeaderEditOnly(rec, old, sender)
    local a, b = rec.d, old.d
    if a.looter ~= b.looter and IL.Roster:Main(sender) ~= b.leader then return false end
    return not rec.del and a.name == b.name and a.size == b.size and a.leader == b.leader
        and IL.Util.Canon(a.assists or {}) == IL.Util.Canon(b.assists or {})
end

local function SeatsValid(members)
    for main, char in pairs(members) do
        if type(main) ~= "string" or type(char) ~= "string" then return false end
    end
    return true
end

function Teams:OnInit()
    -- id = team id; d = { name, size, members = { [mainGuid] = seatCharGuid }, leader = mainGuid,
    --                     assists = { [mainGuid] = true }, looter = mainGuid,
    --                     roles = { [mainGuid] = { main = role, off = role } } }
    IL.Sync:RegisterDataset("teams", {
        class = "officer", capability = "teams.edit",
        validate = function(rec)
            local d = rec.d
            return type(d.name) == "string" and #d.name <= 40 and type(d.size) == "number"
                and type(d.members) == "table" and SeatsValid(d.members) and (d.leader == nil or type(d.leader) == "string")
                and (d.assists == nil or type(d.assists) == "table") and (d.roles == nil or type(d.roles) == "table")
                and (d.looter == nil or type(d.looter) == "string")
        end,
        canWrite = function(sender, rec, old)
            if IL.Perm:Has(sender, "teams.edit") then return true end
            return old ~= nil and old.ver and not old.del and LeadsData(old.d, sender) and LeaderEditOnly(rec, old, sender)
        end,
    })
end

-- Whether guid leads the team (Raid Leader or Assistant), from the verified record.
function Teams:Leads(id, guid)
    local t = Teams:Get(id)
    return t ~= nil and t.ver and not t.del and LeadsData(t.d, guid)
end

-- Whether guid leads every one of the teams (and there is at least one).
function Teams:LeadsAll(ids, guid)
    if type(ids) ~= "table" or #ids == 0 then return false end
    for _, id in ipairs(ids) do
        if not Teams:Leads(id, guid) then return false end
    end
    return true
end

-- Teams guid leads.
function Teams:Led(guid)
    local out = {}
    for _, t in ipairs(Teams:List()) do
        if Teams:Leads(t.id, guid) then out[#out + 1] = t end
    end
    return out
end

-- Whether guid's player is the team's Master Looter, from the verified record.
function Teams:Loots(id, guid)
    local t = id and Teams:Get(id)
    return t ~= nil and t.ver and not t.del and guid ~= nil and t.d.looter == IL.Roster:Main(guid)
end

-- Teams guid's player is the Master Looter of.
function Teams:Looted(guid)
    local out = {}
    for _, t in ipairs(Teams:List()) do
        if Teams:Loots(t.id, guid) then out[#out + 1] = t end
    end
    return out
end

-- Whether guid may choose the team's Master Looter: teams.edit, or being its Raid Leader.
function Teams:CanSetLooter(id, guid)
    if IL.Perm:Has(guid, "teams.edit") then return true end
    local t = Teams:Get(id)
    return t ~= nil and t.ver and not t.del and t.d.leader ~= nil and t.d.leader == IL.Roster:Main(guid)
end

-- Whether guid may manage the team's members and roles: teams.edit, or leading it.
function Teams:CanManage(id, guid)
    return IL.Perm:Has(guid, "teams.edit") or Teams:Leads(id, guid)
end

function Teams:List()
    local list = IL.Sync:Query("teams")
    table.sort(list, function(a, b) return a.d.name < b.d.name end)
    return list
end

function Teams:Get(id)
    return IL.Sync:Get("teams", id)
end

function Teams:Name(id)
    local t = Teams:Get(id)
    return t and t.d.name or L["Unknown Team"]
end

-- Whether another team already has this name (ignoring case and spaces at the ends). exceptId: the team being renamed.
function Teams:NameTaken(name, exceptId)
    local want = strlower(strtrim(name))
    for _, t in ipairs(Teams:List()) do
        if t.id ~= exceptId and strlower(strtrim(t.d.name)) == want then return true end
    end
    return false
end

-- leader: any character of the Raid Leader's player, or nil. Refuses a name another team has.
function Teams:Create(name, size, leader)
    if Teams:NameTaken(name) then return nil end
    local id = IL.Sync:NewId()
    local d = { name = name, size = size or 20, members = {}, leader = leader and IL.Roster:Main(leader) or nil }
    if IL.Sync:Put("teams", id, d) then return id end
end

local function Edit(id, fn)
    local t = Teams:Get(id)
    if not t then return false end
    local d = IL.Util.Copy(t.d)
    fn(d)
    return IL.Sync:Put("teams", id, d)
end

-- Name, size and Raid Leader in one change (teams.edit). leader nil clears it. Refuses a name another team has.
function Teams:Update(id, name, size, leader)
    if Teams:NameTaken(name, id) then return false end
    return Edit(id, function(d)
        d.name, d.size = name, size
        d.leader = leader and IL.Roster:Main(leader) or nil
        if d.leader and d.assists then d.assists[d.leader] = nil end
    end)
end

function Teams:Rename(id, name)
    if Teams:NameTaken(name, id) then return false end
    return Edit(id, function(d) d.name = name end)
end
function Teams:SetSize(id, size) return Edit(id, function(d) d.size = size end) end

-- Seats guid's player on the team as guid (a player already on it moves to that character).
function Teams:AddMember(id, guid)
    return Edit(id, function(d) d.members[IL.Roster:Main(guid)] = guid end)
end

-- Seats several characters in one change (one per player: a later character of the same player replaces an earlier).
function Teams:AddMembers(id, guids)
    return Edit(id, function(d)
        for _, guid in ipairs(guids) do d.members[IL.Roster:Main(guid)] = guid end
    end)
end

-- The character guid's player sits on the team as (nil when not on it). A seat whose character has left the guild or
-- is no longer linked to the player falls back to the main.
function Teams:Seat(id, guid)
    local t = Teams:Get(id)
    local main = IL.Roster:Main(guid)
    local char = t and t.d.members[main]
    if not char then return nil end
    if char ~= main and IL.Roster:Main(char) ~= main then return main end
    return char
end

function Teams:RemoveMember(id, guid)
    return Edit(id, function(d)
        local main = IL.Roster:Main(guid)
        d.members[main] = nil
        if d.roles then d.roles[main] = nil end
    end)
end

-- which: "main" or "off"; role: one of Teams.ROLES, or nil to clear it.
function Teams:SetRole(id, guid, which, role)
    return Edit(id, function(d)
        local main = IL.Roster:Main(guid)
        d.roles = d.roles or {}
        local r = d.roles[main] or {}
        r[which] = role
        if which == "main" and r.off == role then r.off = nil end
        if which == "off" and r.main == role then r.main = nil end
        d.roles[main] = next(r) and r or nil
    end)
end

-- A member's roles on the team: main, off (either may be nil). A seat of a damage-only class is always Damage, with
-- no off-role.
function Teams:Role(id, guid)
    local seat = Teams:Seat(id, guid)
    if seat and IL.Roster:DpsOnly(seat) then return "dps", nil end
    local t = Teams:Get(id)
    local r = t and t.d.roles and t.d.roles[IL.Roster:Main(guid)]
    if not r then return nil, nil end
    return r.main, r.off
end

-- Seats by class: { [classToken] = n }, from each seat's character.
function Teams:Classes(id)
    local out = {}
    for _, main in ipairs(Teams:Members(id)) do
        local e = IL.Roster:Get(Teams:Seat(id, main))
        if e and e.class then out[e.class] = (out[e.class] or 0) + 1 end
    end
    return out
end

-- Members by role: { mt = n, ot = n, healer = n, dps = n } for main roles, and the same for off-roles.
function Teams:Composition(id)
    local mains, offs = { mt = 0, ot = 0, healer = 0, dps = 0 }, { mt = 0, ot = 0, healer = 0, dps = 0 }
    for _, guid in ipairs(Teams:Members(id)) do
        local main, off = Teams:Role(id, guid)
        if main then mains[main] = mains[main] + 1 end
        if off then offs[off] = offs[off] + 1 end
    end
    return mains, offs
end

-- Leadership (teams.edit only). guid nil clears the Raid Leader.
function Teams:SetLeader(id, guid)
    return Edit(id, function(d)
        d.leader = guid and IL.Roster:Main(guid) or nil
        if d.leader and d.assists then d.assists[d.leader] = nil end
    end)
end

-- The Master Looter (teams.edit or the Raid Leader). guid nil clears it.
function Teams:SetLooter(id, guid)
    return Edit(id, function(d) d.looter = guid and IL.Roster:Main(guid) or nil end)
end

function Teams:SetAssist(id, guid, on)
    return Edit(id, function(d)
        local main = IL.Roster:Main(guid)
        d.assists = d.assists or {}
        d.assists[main] = (on and main ~= d.leader) and true or nil
    end)
end

-- The Raid Leader (main GUID or nil), the Assistants (sorted list of main GUIDs) and the Master Looter (main or nil).
function Teams:Leadership(id)
    local t = Teams:Get(id)
    if not t then return nil, {}, nil end
    local assists = {}
    for guid in pairs(t.d.assists or {}) do assists[#assists + 1] = guid end
    table.sort(assists, function(a, b) return IL.Roster:Name(a) < IL.Roster:Name(b) end)
    return t.d.leader, assists, t.d.looter
end

function Teams:Delete(id)
    return IL.Sync:Delete("teams", id)
end

-- Teams a character's player belongs to (with any of their characters).
function Teams:Of(guid)
    local main, out = IL.Roster:Main(guid), {}
    for _, t in ipairs(Teams:List()) do
        if t.d.members[main] then out[#out + 1] = t end
    end
    return out
end

function Teams:IsMember(id, guid)
    local t = Teams:Get(id)
    return t ~= nil and t.d.members[IL.Roster:Main(guid)] ~= nil
end

-- The team's players, as main GUIDs sorted by their seat's name. Teams:Seat gives the character each sits as.
function Teams:Members(id)
    local t, out = Teams:Get(id), {}
    if not t then return out end
    for guid in pairs(t.d.members) do out[#out + 1] = guid end
    table.sort(out, function(a, b) return IL.Roster:Name(Teams:Seat(id, a)) < IL.Roster:Name(Teams:Seat(id, b)) end)
    return out
end

-- Council seats: { { guid, kind = "officer" | "rep" } }.
function Teams:Seats(id)
    local out = {}
    IL.Sync:Each("roles", function(rec)
        local kind = rec.ver and rec.d.seats[id]
        if kind and IL.Roster:Get(rec.id) then out[#out + 1] = { guid = rec.id, kind = kind } end
    end)
    table.sort(out, function(a, b)
        if a.kind ~= b.kind then return a.kind == "officer" end
        return IL.Roster:Name(a.guid) < IL.Roster:Name(b.guid)
    end)
    return out
end

function Teams:Substitutes(id)
    return IL.Perm:Holders("substitute", id)
end
