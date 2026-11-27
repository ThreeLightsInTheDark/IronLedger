--[[
Groups (spec 3.11): what every member can post, not just officers.

Three datasets, all member-owned:
  lfgPosts   - "looking for a group" (lfg: my role) or "looking for more" (lfm: the roles still needed) for a
               dungeon, with a note; gone when it expires (a few hours) or its poster removes it.
  groupRuns  - a dungeon run planned for a time, with role slots. Its organizer (the record's owner) also keeps the
               seating changes in it: removed players, role changes, and players moved to the front of the line.
  runSignups - one per main per run: the role and character, and when they first signed up.
Seats fill first come, first served by role; whoever doesn't fit their role waits in line.
]]
local _, IL = ...
local L = IL.L
local Groups = IL:NewModule("Groups")

Groups.ROLES = { "tank", "healer", "dps" }
Groups.LABELS = { tank = L["Tank"], healer = L["Healer"], dps = L["Damage"], lfg = L["Looking for Group"],
    lfm = L["Looking for More"] }
Groups.HOURS = { 1, 2, 4 }  -- how long an LFG post can stay up
-- Role slots for a new run, by group size.
Groups.SLOTS = { [5] = { tank = 1, healer = 1, dps = 3 }, [10] = { tank = 2, healer = 2, dps = 6 } }

IL.Settings:Register("groupNotices", { default = true, type = "boolean", group = L["Groups"], scope = "personal",
    label = L["Tell me in chat about new LFG posts and group runs"] })

local function ValidSlots(slots)
    if type(slots) ~= "table" then return false end
    local total = 0
    for _, role in ipairs(Groups.ROLES) do
        local n = slots[role]
        if type(n) ~= "number" or n < 0 then return false end
        total = total + n
    end
    return total >= 2 and total <= 40
end

function Groups:OnInit()
    -- id = new id; d = { kind = "lfg" | "lfm", dungeon, other, char, role (lfg), need = { tank, healer, dps } (lfm),
    -- note, expires }
    IL.Sync:RegisterDataset("lfgPosts", {
        class = "member", retention = 86400,
        validate = function(rec)
            local d = rec.d
            return (d.kind == "lfg" or d.kind == "lfm") and type(d.dungeon) == "string" and type(d.char) == "string"
                and type(d.expires) == "number" and d.expires <= rec.ts + 6 * 3600
                and (d.note == nil or (type(d.note) == "string" and #d.note <= 120))
        end,
    })
    -- id = new id; d = { dungeon, other, char, start, slots = { tank, healer, dps }, note, cancelled,
    -- removed = { [main] = true }, roles = { [main] = role }, front = { [main] = order } }
    IL.Sync:RegisterDataset("groupRuns", {
        class = "member", retention = IL.Settings:Get("retentionDays") * 86400,
        validate = function(rec)
            local d = rec.d
            return type(d.dungeon) == "string" and type(d.char) == "string" and type(d.start) == "number"
                and ValidSlots(d.slots) and (d.note == nil or (type(d.note) == "string" and #d.note <= 200))
        end,
    })
    -- id = run id .. ":" .. main short GUID; d = { run, main, char, role, at }
    IL.Sync:RegisterDataset("runSignups", {
        class = "member", retention = IL.Settings:Get("retentionDays") * 86400,
        validate = function(rec)
            local d = rec.d
            return type(d.run) == "string" and type(d.main) == "string" and type(d.char) == "string"
                and IL.Util.Contains(Groups.ROLES, d.role) and type(d.at) == "number"
        end,
    })
end

---------------------------------------------------------------------------
-- LFG posts
---------------------------------------------------------------------------
-- Live posts, newest first.
function Groups:Posts()
    local now = GetServerTime()
    local list = IL.Sync:Query("lfgPosts", function(p) return p.d.expires > now end)
    table.sort(list, function(a, b) return a.ts > b.ts end)
    return list
end

-- d: { kind, dungeon, other, role, need, note }; hours: how long it stays up. id: a post to replace.
function Groups:Post(d, hours, id)
    d.char = IL.Roster.me
    if d.kind == "lfg" then d.role = IL.Roster:FixRole(d.char, d.role) end
    d.expires = GetServerTime() + hours * 3600
    return IL.Sync:Put("lfgPosts", id or IL.Sync:NewId(), d)
end

function Groups:RemovePost(id) return IL.Sync:Delete("lfgPosts", id) end

function Groups:IsMine(rec) return IL.Roster:SameMain(rec.own, IL.Roster.me) end

-- What an LFG post asks for, as text: "Healer" for lfg, "1 Tank, 2 Damage" for lfm.
function Groups:PostRoles(p)
    if p.d.kind == "lfg" then return p.d.role and Groups.LABELS[p.d.role] or "" end
    local parts = {}
    for _, role in ipairs(Groups.ROLES) do
        local n = p.d.need and p.d.need[role] or 0
        if n > 0 then parts[#parts + 1] = format("%d %s", n, Groups.LABELS[role]) end
    end
    return table.concat(parts, ", ")
end

---------------------------------------------------------------------------
-- Group runs
---------------------------------------------------------------------------
function Groups:Run(id) return IL.Sync:Get("groupRuns", id) end

-- Runs that haven't finished (started less than 3 hours ago), soonest first.
function Groups:Runs()
    local since = GetServerTime() - 3 * 3600
    local list = IL.Sync:Query("groupRuns", function(r) return r.d.start > since end)
    table.sort(list, function(a, b) return a.d.start < b.d.start end)
    return list
end

-- Runs starting between two times, for the Schedule calendar.
function Groups:RunsBetween(from, to)
    return IL.Sync:Query("groupRuns", function(r) return r.d.start >= from and r.d.start < to end)
end

-- Creates a run, or changes one (id); the seating changes already made are kept.
function Groups:SaveRun(id, d)
    local old = id and Groups:Run(id)
    d.char = old and old.d.char or IL.Roster.me
    d.removed, d.roles, d.front = old and old.d.removed, old and old.d.roles, old and old.d.front
    d.cancelled = old and old.d.cancelled
    id = id or IL.Sync:NewId()
    if IL.Sync:Put("groupRuns", id, d) then return id end
end

function Groups:IsOrganizer(run) return run and IL.Roster:SameMain(run.own, IL.Roster.me) end

-- Applies fn(d) to a copy of the run's data and saves it (organizer only).
local function ChangeRun(id, fn)
    local run = Groups:Run(id)
    if not Groups:IsOrganizer(run) then return false end
    local d = IL.Util.Copy(run.d)
    fn(d)
    return IL.Sync:Put("groupRuns", id, d)
end

function Groups:SetCancelled(id, on) return ChangeRun(id, function(d) d.cancelled = on or nil end) end
function Groups:DeleteRun(id) return IL.Sync:Delete("groupRuns", id) end

-- Organizer: take a player out of the run, or put them back.
function Groups:SetRemoved(id, main, on)
    return ChangeRun(id, function(d)
        d.removed = d.removed or {}
        d.removed[main] = on or nil
    end)
end

-- Organizer: the role a player fills in this run (nil: the one they signed up as).
function Groups:SetRole(id, main, role)
    return ChangeRun(id, function(d)
        d.roles = d.roles or {}
        d.roles[main] = role
    end)
end

local function SignupKey(run, s)
    return run.d.front and run.d.front[s.d.main] or s.d.at
end

-- Organizer: put a player ahead of everyone in line for their role.
function Groups:MoveToFront(id, main)
    local run = Groups:Run(id)
    if not run then return false end
    local first = math.huge
    IL.Sync:Each("runSignups", function(s)
        if s.d.run == id then first = math.min(first, SignupKey(run, s)) end
    end)
    return ChangeRun(id, function(d)
        d.front = d.front or {}
        d.front[main] = first - 1
    end)
end

local function SignupId(runId, main) return runId .. ":" .. IL.Util.ShortGuid(main) end

function Groups:MySignup(runId)
    return IL.Sync:Get("runSignups", SignupId(runId, IL.Roster:Main(IL.Roster.me)))
end

-- Signs this character up, or changes role; keeps its place in line.
function Groups:SignUp(runId, role)
    local main = IL.Roster:Main(IL.Roster.me)
    local old = Groups:MySignup(runId)
    return IL.Sync:Put("runSignups", SignupId(runId, main), { run = runId, main = main, char = IL.Roster.me,
        role = IL.Roster:FixRole(IL.Roster.me, role), at = old and old.d.at or GetServerTime() })
end

function Groups:Withdraw(runId)
    local mine = Groups:MySignup(runId)
    return mine and IL.Sync:Delete("runSignups", mine.id)
end

-- Who's in a run: { seated = { tank = { row }, healer = {...}, dps = {...} }, waiting = { row }, removed = { row },
-- count }, row = { main, char, role, signup }. Seats go by role, in signup order (moved-to-front players first).
function Groups:Seating(run)
    local list = {}
    IL.Sync:Each("runSignups", function(s)
        if s.d.run == run.id then list[#list + 1] = s end
    end)
    table.sort(list, function(a, b)
        local ka, kb = SignupKey(run, a), SignupKey(run, b)
        if ka ~= kb then return ka < kb end
        return a.id < b.id
    end)
    local out = { seated = { tank = {}, healer = {}, dps = {} }, waiting = {}, removed = {}, count = 0 }
    for _, s in ipairs(list) do
        local role = IL.Roster:FixRole(s.d.char, run.d.roles and run.d.roles[s.d.main] or s.d.role)
        local row = { main = s.d.main, char = s.d.char, role = role, signup = s }
        if run.d.removed and run.d.removed[s.d.main] then
            out.removed[#out.removed + 1] = row
        elseif #out.seated[role] < (run.d.slots[role] or 0) then
            table.insert(out.seated[role], row)
            out.count = out.count + 1
        else
            out.waiting[#out.waiting + 1] = row
        end
    end
    return out
end

function Groups:Size(run)
    local n = 0
    for _, role in ipairs(Groups.ROLES) do n = n + (run.d.slots[role] or 0) end
    return n
end

-- Invites a character by name with the game's party invite (the player's own click, never automatic).
function Groups:Invite(guid)
    local entry = IL.Roster:Get(guid)
    if entry and IL.Roster:IsOnline(guid) and guid ~= IL.Roster.me then C_PartyInfo.InviteUnit(entry.name) end
end

-- Invites for a run bigger than a party (UBRS): a party takes four invites, so the rest wait in `pending` until
-- someone has joined, the party is turned into a raid, and the raid is formed; then they're invited. Gives up after
-- PENDING_SECONDS.
local PARTY_INVITES, PENDING_SECONDS = 4, 120
local pending  -- { guids, until }

local function InvitePending()
    if not pending then return end
    if GetServerTime() > pending.untilTs then
        pending = nil
        return
    end
    if IsInRaid() then
        for _, guid in ipairs(pending.guids) do Groups:Invite(guid) end
        pending = nil
    elseif IsInGroup() and UnitIsGroupLeader("player") then
        C_PartyInfo.ConvertToRaid()  -- GROUP_ROSTER_UPDATE follows once it's a raid
    end
end

-- Invites every online player in guids. raid: the run needs more than a party, so convert as described above.
-- Returns how many were invited now and how many wait for the raid.
function Groups:InviteAll(guids, raid)
    local online = {}
    for _, guid in ipairs(guids) do
        if guid ~= IL.Roster.me and IL.Roster:IsOnline(guid) then online[#online + 1] = guid end
    end
    if not raid or IsInRaid() then
        for _, guid in ipairs(online) do Groups:Invite(guid) end
        return #online, 0
    end
    -- Room left in the party now: four invites when alone, fewer with members already in it.
    local room = IsInGroup() and math.max(0, PARTY_INVITES - (GetNumGroupMembers() - 1)) or PARTY_INVITES
    local now, later = {}, {}
    for i, guid in ipairs(online) do
        if i <= room then now[#now + 1] = guid else later[#later + 1] = guid end
    end
    for _, guid in ipairs(now) do Groups:Invite(guid) end
    if #later > 0 then
        pending = { guids = later, untilTs = GetServerTime() + PENDING_SECONDS }
        InvitePending()
    end
    return #now, #later
end

---------------------------------------------------------------------------
-- Chat notices for new posts and runs from others, once each, unless switched off.
---------------------------------------------------------------------------
function Groups:OnGuildReady()
    local since, told = GetServerTime(), {}
    local function Tell()
        if not IL.Settings:Get("groupNotices") then return end
        for _, p in ipairs(Groups:Posts()) do
            if not told[p.id] and p.ts >= since and not Groups:IsMine(p) then
                told[p.id] = true
                local roles = Groups:PostRoles(p)
                IL:Print(format(L["%s: %s %s%s"], IL.Roster:Colored(p.d.char), Groups.LABELS[p.d.kind],
                    IL.DungeonName(p.d.dungeon, p.d.other), roles ~= "" and (" (" .. roles .. ")") or ""))
            end
        end
        for _, r in ipairs(Groups:Runs()) do
            if not told[r.id] and r.ts >= since and not Groups:IsOrganizer(r) and not r.d.cancelled then
                told[r.id] = true
                IL:Print(format(L["%s planned a group run: %s, %s"], IL.Roster:Colored(r.d.char),
                    IL.DungeonName(r.d.dungeon, r.d.other), IL.Time.Server(r.d.start)))
            end
        end
    end
    IL:On("GROUP_ROSTER_UPDATE", InvitePending)
    -- Everything already known at login counts as told.
    for _, p in ipairs(Groups:Posts()) do told[p.id] = true end
    for _, r in ipairs(Groups:Runs()) do told[r.id] = true end
    IL:Listen("CHANGED", function(changed)
        if changed.lfgPosts or changed.groupRuns then Tell() end
    end)
end
