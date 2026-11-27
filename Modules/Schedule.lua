--[[
Raid schedule and signups (spec 3.3).

Four datasets, one kind of writer each:
  events  - officers (schedule.edit): title, raid, teams, start, duration, role targets, notes
  signups - members, one per main per event: status, role, which character, note
  swaps   - members, one per main per event: the character they now want to bring, written after signups close
            (the signup itself can't change then)
  rosters - officers (roster.manage): the officer's status for a main on an event (confirmed, bench, standby), and
            for a confirmed main the raid group (1-8) they're seated in. An officer may also set the role they fill
            in this raid, which counts instead of the role they signed up with, and approve or decline a swap.

Swaps: a team member holds a seat as one character (Modules/Teams.lua). Asking to bring another one is a swap
request; until the team's leaders or an officer approve it, the raid counts the seat's character and its team role.
An approval covers that one raid and that one character.
A team's Raid Leader and Assistants may also write events that belong only to teams they lead, and the officer
statuses on those events (Modules/Teams.lua).
]]
local _, IL = ...
local L = IL.L
local Schedule = IL:NewModule("Schedule")

Schedule.STATUSES = { "signed", "tentative", "late", "absent" }
Schedule.OFFICER = { "confirmed", "bench", "standby" }
Schedule.ROLES = { "tank", "healer", "dps" }
Schedule.LABELS = {
    signed = L["Signed Up"], tentative = L["Tentative"], late = L["Late"], absent = L["Absent"],
    confirmed = L["Confirmed"], bench = L["Bench"], standby = L["Standby"], none = L["No Response"],
    tank = L["Tank"], healer = L["Healer"], dps = L["Damage"],
}

local G = L["Schedule"]

-- Change logs on signups and roster records: the last LOG_MAX changes, oldest first. A signup's entry is
-- { t, s = status or "withdrawn", r = role, c = character when not the main }; a roster entry is
-- { t, by = the leader's main, s = status or "none", r = role, ok / no = a swap approved / declined }.
local LOG_MAX = 10
local function Append(log, entry)
    local out = {}
    for i = math.max(1, #(log or {}) - LOG_MAX + 2), #(log or {}) do out[#out + 1] = log[i] end
    out[#out + 1] = entry
    return out
end
IL.Settings:Register("signupDeadlineHours", { default = 2, type = "number", min = 0, max = 168, group = G,
    capability = "schedule.edit", label = L["Signups close this many hours before start"] })
IL.Settings:Register("remindDays", { default = 7, type = "number", min = 0, max = 30, group = G, scope = "personal",
    label = L["Remind me at login about raids I haven't answered in the next days"] })
IL.Settings:Register("weekStart", { default = 1, type = "choice", group = G, scope = "personal",
    choices = { { 1, L["Sunday"] }, { 2, L["Monday"] } }, label = L["Calendar weeks start on"] })
IL.Settings:Register("remindMinutes", { default = 30, type = "number", min = 0, max = 240, group = G,
    scope = "personal", label = L["Notice this many minutes before a raid I'm confirmed for"] })

-- The Wanted role counts a new raid starts with, by raid size: guild settings officers can change.
Schedule.WANTED_DEFAULTS = {
    [10] = { tank = 2, healer = 2, dps = 6 },
    [20] = { tank = 2, healer = 4, dps = 14 },
    [40] = { tank = 4, healer = 10, dps = 26 },
}
local WANTED_LABELS = { tank = L["Tanks wanted in a %d-player raid"], healer = L["Healers wanted in a %d-player raid"],
    dps = L["Damage wanted in a %d-player raid"] }
for _, size in ipairs({ 10, 20, 40 }) do
    for _, role in ipairs({ "tank", "healer", "dps" }) do
        IL.Settings:Register("wanted" .. size .. role, { default = Schedule.WANTED_DEFAULTS[size][role], type = "number",
            min = 0, max = 40, group = G, capability = "schedule.edit", label = format(WANTED_LABELS[role], size) })
    end
end

-- The Wanted role counts for a raid of this size: { tank, healer, dps }.
function Schedule:WantedRoles(size)
    if not Schedule.WANTED_DEFAULTS[size] then size = 20 end
    local out = {}
    for _, role in ipairs({ "tank", "healer", "dps" }) do out[role] = IL.Settings:Get("wanted" .. size .. role) end
    return out
end

local GROUPS = { 1, 2, 3, 4, 5, 6, 7, 8 }
local GROUP_SIZE = 5

local function Deadline(event)
    return event.d.start - IL.Settings:Get("signupDeadlineHours") * 3600
end

-- An event's teams: from the record being written, or for a deletion (no data) from the copy it replaces.
local function EventTeams(rec, old)
    if type(rec.d.teams) == "table" then return rec.d.teams end
    return old and old.d.teams
end

function Schedule:OnInit()
    IL.Sync:RegisterDataset("events", {
        class = "officer", capability = "schedule.edit",
        retention = IL.Settings:Get("retentionDays") * 86400,
        -- Team leaders: only events whose teams they all lead, before and after the change.
        canWrite = function(sender, rec, old)
            if IL.Perm:Has(sender, "schedule.edit") then return true end
            -- Deleting an event is for officers; team leaders can cancel theirs.
            if rec.del then return false end
            return IL.Teams:LeadsAll(EventTeams(rec, old), sender)
                and (not old or IL.Teams:LeadsAll(old.d.teams, sender))
        end,
        validate = function(rec)
            local d = rec.d
            return type(d.title) == "string" and #d.title <= 60 and type(d.start) == "number"
                and type(d.teams) == "table" and type(d.duration) == "number"
        end,
    })
    IL.Sync:RegisterDataset("signups", {
        class = "member",
        validate = function(rec)
            local d = rec.d
            if type(d.event) ~= "string" or type(d.main) ~= "string" or type(d.char) ~= "string" then return false end
            if not IL.Util.Contains(Schedule.STATUSES, d.status) then return false end
            -- Rejects signups changed after the deadline (when the event is known here).
            local event = IL.Sync:Get("events", d.event)
            return not event or rec.ts <= Deadline(event)
        end,
    })
    IL.Sync:RegisterDataset("swaps", {
        class = "member",
        retention = IL.Settings:Get("retentionDays") * 86400,
        validate = function(rec)
            return type(rec.d.event) == "string" and type(rec.d.main) == "string" and type(rec.d.char) == "string"
        end,
    })
    IL.Sync:RegisterDataset("rosters", {
        class = "officer", capability = "roster.manage",
        canWrite = function(sender, rec, old)
            if IL.Perm:Has(sender, "roster.manage") then return true end
            local event = Schedule:Get(rec.d.event or (old and old.d.event))
            return event ~= nil and IL.Teams:LeadsAll(event.d.teams, sender)
        end,
        validate = function(rec)
            return type(rec.d.event) == "string" and type(rec.d.main) == "string"
                and (rec.d.status == nil or IL.Util.Contains(Schedule.OFFICER, rec.d.status))
                and (rec.d.group == nil or (rec.d.status == "confirmed" and IL.Util.Contains(GROUPS, rec.d.group)))
                and (rec.d.role == nil or IL.Util.Contains(Schedule.ROLES, rec.d.role))
                and (rec.d.swapOk == nil or type(rec.d.swapOk) == "string")
                and (rec.d.swapNo == nil or type(rec.d.swapNo) == "string")
        end,
    })
    IL.Export:Register({
        id = "signups", label = L["Signups for Upcoming Raids"],
        columns = { "event", "start", "name", "character", "status", "officerStatus", "role", "note" },
        rows = function()
            local rows = {}
            for _, event in ipairs(Schedule:Upcoming()) do
                for _, r in ipairs(Schedule:Roster(event.id)) do
                    rows[#rows + 1] = { event = event.d.title, start = IL.Time.Server(event.d.start, "%Y-%m-%d %H:%M"),
                        name = IL.Roster:Name(r.main), character = r.char and IL.Roster:Name(r.char) or "",
                        status = r.status, officerStatus = r.officer or "", role = r.role or "", note = r.note or "" }
                end
            end
            return rows
        end,
    })
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------
function Schedule:Get(id) return IL.Sync:Get("events", id) end

function Schedule:Save(id, d)
    id = id or IL.Sync:NewId()
    if IL.Sync:Put("events", id, d) then return id end
end

function Schedule:Cancel(id)
    local e = Schedule:Get(id)
    if not e then return false end
    local d = IL.Util.Copy(e.d)
    d.cancelled = true
    return IL.Sync:Put("events", id, d)
end

function Schedule:Delete(id)
    return IL.Sync:Delete("events", id)
end

local function ByStart(a, b) return a.d.start < b.d.start end

-- Events not yet over, soonest first.
function Schedule:Upcoming()
    local now = GetServerTime()
    local list = IL.Sync:Query("events", function(r) return r.d.start + r.d.duration * 60 > now end)
    table.sort(list, ByStart)
    return list
end

function Schedule:Past(since)
    local now = GetServerTime()
    local list = IL.Sync:Query("events", function(r)
        return r.d.start + r.d.duration * 60 <= now and r.d.start >= (since or 0) and not r.d.cancelled
    end)
    table.sort(list, ByStart)
    return list
end

-- Every event starting from `from` up to (not including) `to`, cancelled and past ones too, soonest first.
function Schedule:Between(from, to)
    local list = IL.Sync:Query("events", function(r) return r.d.start >= from and r.d.start < to end)
    table.sort(list, ByStart)
    return list
end

-- The event in progress (from 30 minutes before start to the end), if any.
function Schedule:Current()
    local now = GetServerTime()
    for _, e in ipairs(Schedule:Upcoming()) do
        if not e.d.cancelled and now >= e.d.start - 1800 and now <= e.d.start + e.d.duration * 60 then return e end
    end
end

-- Whether a main is expected at an event: on one of its teams, or signed up.
function Schedule:Expected(event, main)
    for _, teamId in ipairs(event.d.teams) do
        if IL.Teams:IsMember(teamId, main) then return true end
    end
    return Schedule:Signup(event.id, main) ~= nil
end

function Schedule:NextForMe()
    local main = IL.Roster:Main(IL.Roster.me)
    for _, e in ipairs(Schedule:Upcoming()) do
        if not e.d.cancelled and Schedule:Expected(e, main) then return e end
    end
end

---------------------------------------------------------------------------
-- Signups and roster
---------------------------------------------------------------------------
local function SignupId(eventId, main) return eventId .. ":" .. IL.Util.ShortGuid(main) end

function Schedule:Signup(eventId, main)
    return IL.Sync:Get("signups", SignupId(eventId, main))
end

-- A main's officer status on an event, their raid group and the role an officer set for them. A status set before
-- the main withdrew their signup no longer counts (Schedule:Withdraw); one set after it does.
function Schedule:OfficerStatus(eventId, main)
    local id = SignupId(eventId, main)
    local r = IL.Sync:Get("rosters", id)
    local s = IL.Sync:Get("signups", id)
    local withdrew = IL.Sync:Deleted("signups", id) or (s and s.d.withdrew)
    if r and withdrew and r.ts <= withdrew then return nil, nil, nil end
    return r and r.d.status, r and r.d.group, r and r.d.role
end

-- Writes a main's roster record, changing only the fields in `changes` (false clears one). Only a confirmed main
-- keeps a raid group; clearing the status clears the group and role (a swap decision stays).
local function PutRoster(eventId, main, changes)
    local r = IL.Sync:Get("rosters", SignupId(eventId, main))
    local d = r and IL.Util.Copy(r.d) or {}
    local before = r and r.d or {}
    d.event, d.main = eventId, main
    for k, v in pairs(changes) do d[k] = v or nil end
    if d.status ~= "confirmed" then d.group = nil end
    if not d.status then d.role = nil end
    -- Log status, role and swap decisions (not raid group moves, which are many and small).
    if d.status ~= before.status or d.role ~= before.role or d.swapOk ~= before.swapOk or d.swapNo ~= before.swapNo then
        d.log = Append(before.log, { t = GetServerTime(), by = IL.Roster:Main(IL.Roster.me), s = d.status or "none",
            r = d.role, ok = d.swapOk ~= before.swapOk and d.swapOk or nil,
            no = d.swapNo ~= before.swapNo and d.swapNo or nil })
    end
    return IL.Sync:Put("rosters", SignupId(eventId, main), d)
end

-- How many raid groups an event fills: its size in groups of five.
function Schedule:GroupCount(event)
    return math.min(#GROUPS, math.max(1, math.ceil((event.d.size or 20) / GROUP_SIZE)))
end

function Schedule:IsOpen(event)
    return not event.d.cancelled and GetServerTime() <= Deadline(event)
end

-- This character signs up its main. char: which character they're bringing (defaults to their team seat for the
-- raid, else this one). A character other than the seat is a swap request (Schedule:Roster).
function Schedule:SignUp(eventId, status, role, char, note)
    local event = Schedule:Get(eventId)
    if not event or not Schedule:IsOpen(event) then return false end
    local main = IL.Roster:Main(IL.Roster.me)
    char = char or Schedule:SeatFor(event, main) or IL.Roster.me
    local id = SignupId(eventId, main)
    -- Signing up again after withdrawing: keep when they withdrew, so the leaders' earlier statuses stay void.
    local old = IL.Sync:Get("signups", id)
    local tomb = IL.Sync:Tombstone("signups", id)
    local withdrew = tomb and tomb.ts or (old and old.d.withdrew)
    role = IL.Roster:FixRole(char, role)
    local prev = old and old.d or {}
    local log = old and old.d.log or tomb and tomb.d.log
    -- Log status, role and character changes; a note alone isn't one.
    if not old or prev.status ~= status or prev.role ~= role or prev.char ~= char then
        log = Append(log, { t = GetServerTime(), s = status, r = role, c = char ~= main and char or nil })
    end
    return IL.Sync:Put("signups", id, {
        event = eventId, main = main, char = char, status = status, role = role, note = note, withdrew = withdrew,
        log = log,
    })
end

-- Takes this character's main's signup back, to "not answered", while signups are open. After they close, only
-- Absent is left, so a late dropout still shows as an absence. Any confirm, bench or seat the leaders set before
-- this stops counting (Schedule:OfficerStatus), and so does a swap request.
function Schedule:Withdraw(eventId)
    local event = Schedule:Get(eventId)
    if not event or not Schedule:IsOpen(event) then return false end
    local id = SignupId(eventId, IL.Roster:Main(IL.Roster.me))
    local s = IL.Sync:Get("signups", id)
    if not s then return false end
    if IL.Sync:Get("swaps", id) then IL.Sync:Delete("swaps", id) end
    return IL.Sync:Delete("signups", id, { log = Append(s.d.log, { t = GetServerTime(), s = "withdrawn" }) })
end

-- After signups close, asks to bring another character (a swap for the team's leaders to approve). Before the raid
-- ends only; with no signup there is nothing to swap.
function Schedule:RequestSwap(eventId, char)
    local event = Schedule:Get(eventId)
    local main = IL.Roster:Main(IL.Roster.me)
    if not event or event.d.cancelled or not Schedule:Signup(eventId, main) then return false end
    if GetServerTime() > event.d.start + event.d.duration * 60 then return false end
    return IL.Sync:Put("swaps", SignupId(eventId, main), { event = eventId, main = main, char = char })
end

-- The character a main wants to bring: a swap written after the signup, else the signup's.
function Schedule:Wanted(eventId, main)
    local s = Schedule:Signup(eventId, main)
    local w = IL.Sync:Get("swaps", SignupId(eventId, main))
    if w and not w.del and (not s or w.ts >= s.ts) then return w.d.char end
    return s and s.d.char
end

-- The seat a main holds for an event: the character they sit as on the first of its teams they're on.
function Schedule:SeatFor(event, main)
    for _, teamId in ipairs(event.d.teams) do
        local seat = IL.Teams:Seat(teamId, main)
        if seat then return seat end
    end
end

-- Approves (true) or declines (false) a main's swap to `char` for this raid.
function Schedule:DecideSwap(eventId, main, char, approve)
    return PutRoster(eventId, main, { swapOk = approve and char or false, swapNo = (not approve) and char or false })
end

-- Whether guid may create events for teams, or edit or cancel an event: schedule.edit, or leading all its teams.
function Schedule:CanEdit(guid, event)
    if IL.Perm:Has(guid, "schedule.edit") then return true end
    if not event then return #IL.Teams:Led(guid) > 0 end
    return IL.Teams:LeadsAll(event.d.teams, guid)
end

-- Whether guid may set officer statuses (confirmed, bench, standby) and invite for an event.
function Schedule:CanManage(guid, event)
    return IL.Perm:Has(guid, "roster.manage") or (event ~= nil and IL.Teams:LeadsAll(event.d.teams, guid))
end

-- The role a main is likely to sign up as for an event: their main role on the event's first team that has one
-- (a main or off tank signs up as a tank).
function Schedule:DefaultRole(event, main)
    for _, teamId in ipairs(event.d.teams) do
        local role = IL.Teams:Role(teamId, main)
        if role then return IL.Teams.SIGNUP[role] end
    end
end

-- Sets a main's officer status on an event (nil clears it), and with `role` the role they fill in this raid. A
-- confirmed main keeps their raid group; any other status drops it.
function Schedule:SetOfficerStatus(eventId, main, status, role)
    return PutRoster(eventId, main, { status = status or false, role = role })
end

-- Seats a confirmed main in raid group `group` (nil to unseat). Refuses a full group.
function Schedule:SetGroup(eventId, main, group)
    if group then
        local n = 0
        for _, r in ipairs(Schedule:Roster(eventId)) do
            if r.group == group and r.main ~= main then n = n + 1 end
        end
        if n >= GROUP_SIZE then return false end
    end
    return PutRoster(eventId, main, { status = "confirmed", group = group or false })
end

-- Swaps two confirmed mains' raid groups (either may be unseated).
function Schedule:SwapGroups(eventId, a, b)
    local _, ga = Schedule:OfficerStatus(eventId, a)
    local _, gb = Schedule:OfficerStatus(eventId, b)
    PutRoster(eventId, a, { status = "confirmed", group = gb or false })
    PutRoster(eventId, b, { status = "confirmed", group = ga or false })
end

-- Everyone relevant to an event: expected mains and anyone who signed up. Rows:
-- { main, char, status (member's, or "none"), officer, group (raid group, when seated), role, signupRole, note,
--   alt = bringing an alt, seat, wanted, swap = nil | "pending" | "approved" | "declined" }.
-- char is who counts: the seat's character unless a swap away from it is approved. role is the officer's choice for
-- this raid, else the signup's (not while a swap is waiting or was declined), else the main's role on the raid's
-- team; nil when none of those is known.
function Schedule:Roster(eventId)
    local event = Schedule:Get(eventId)
    if not event then return {} end
    local rows, seen = {}, {}
    local function add(main)
        if seen[main] then return end
        seen[main] = true
        local s = Schedule:Signup(eventId, main)
        local officer, group, role = Schedule:OfficerStatus(eventId, main)
        local r = IL.Sync:Get("rosters", SignupId(eventId, main))
        local seat, wanted = Schedule:SeatFor(event, main), Schedule:Wanted(eventId, main)
        local char, swap = wanted or seat or main, nil
        if seat and wanted and wanted ~= seat then
            if r and r.d.swapOk == wanted then swap = "approved"
            elseif r and r.d.swapNo == wanted then swap = "declined"
            else swap = "pending" end
            if swap ~= "approved" then char = seat end
        end
        local signupRole = s and s.d.role
        local useSignup = swap == nil or swap == "approved"
        rows[#rows + 1] = {
            main = main, char = char, status = s and s.d.status or "none",
            officer = officer, group = group, signupRole = signupRole,
            role = IL.Roster:FixRole(char, role or (useSignup and signupRole) or Schedule:DefaultRole(event, main)),
            note = s and s.d.note, seat = seat, wanted = wanted, swap = swap,
            alt = char ~= main, ts = s and s.ts,
        }
    end
    for _, teamId in ipairs(event.d.teams) do
        for _, main in ipairs(IL.Teams:Members(teamId)) do add(main) end
    end
    IL.Sync:Each("signups", function(rec) if rec.d.event == eventId then add(rec.d.main) end end)
    local order = { confirmed = 1, standby = 2, bench = 3 }
    local member = { signed = 1, late = 2, tentative = 3, none = 4, absent = 5 }
    table.sort(rows, function(a, b)
        local oa, ob = order[a.officer] or 9, order[b.officer] or 9
        if oa ~= ob then return oa < ob end
        if member[a.status] ~= member[b.status] then return member[a.status] < member[b.status] end
        if a.alt ~= b.alt then return not a.alt end -- alts below mains
        return IL.Roster:Name(a.main) < IL.Roster:Name(b.main)
    end)
    return rows
end

-- A main's history on an event, oldest first: their signup changes and the leaders' changes, merged.
-- { { t, who = "member" | "leader", by, s, r, c, ok, no } }
function Schedule:History(eventId, main)
    local id, out = SignupId(eventId, main), {}
    local s = IL.Sync:Get("signups", id) or IL.Sync:Tombstone("signups", id)
    local r = IL.Sync:Get("rosters", id)
    for _, e in ipairs(s and s.d.log or {}) do
        out[#out + 1] = { t = e.t, who = "member", s = e.s, r = e.r, c = e.c }
    end
    for _, e in ipairs(r and r.d.log or {}) do
        out[#out + 1] = { t = e.t, who = "leader", by = e.by, s = e.s, r = e.r, ok = e.ok, no = e.no }
    end
    table.sort(out, function(a, b) return (a.t or 0) < (b.t or 0) end)
    return out
end

function Schedule:Counts(eventId)
    local counts = { tank = 0, healer = 0, dps = 0, total = 0, classes = {}, swaps = 0 }
    for _, r in ipairs(Schedule:Roster(eventId)) do
        local going = r.officer == "confirmed" or (not r.officer and (r.status == "signed" or r.status == "late"))
        if going then
            counts.total = counts.total + 1
            if r.role then counts[r.role] = counts[r.role] + 1 end
            local e = IL.Roster:Get(r.char)
            if e and e.class then counts.classes[e.class] = (counts.classes[e.class] or 0) + 1 end
        end
        if r.swap == "pending" and r.status ~= "absent" then counts.swaps = counts.swaps + 1 end
    end
    return counts
end

-- Invites everyone confirmed (or signed up, when nobody is confirmed yet) who is online. From a button.
function Schedule:InviteRoster(eventId)
    local rows, anyConfirmed = Schedule:Roster(eventId), false
    for _, r in ipairs(rows) do if r.officer == "confirmed" then anyConfirmed = true end end
    local n = 0
    for _, r in ipairs(rows) do
        local going = anyConfirmed and r.officer == "confirmed"
            or (not anyConfirmed and (r.status == "signed" or r.status == "late") and r.officer ~= "bench")
        local entry = IL.Roster:Get(r.char)
        if going and entry and entry.online and r.char ~= IL.Roster.me then
            C_PartyInfo.InviteUnit(entry.name)
            n = n + 1
        end
    end
    Schedule.converting = true
    return n
end

---------------------------------------------------------------------------
-- Seating: moves the raid's members into the groups planned for them. The server makes the moves one at a time, so
-- after the button the roster is checked again as it changes, a few times.
---------------------------------------------------------------------------
local seating  -- { eventId, at, passes } while moves are coming back

-- The moves that put each member in their planned group: "set" into a group with room, else "swap" with someone
-- who isn't planned for that group (preferring one planned for the mover's group). roster: { { index, guid, group } }.
local function SeatMoves(roster, want)
    local count, moves = {}, {}
    for _, m in ipairs(roster) do count[m.group] = (count[m.group] or 0) + 1 end
    for _, m in ipairs(roster) do
        local g = want[m.guid]
        if g and g ~= m.group then
            if (count[g] or 0) < GROUP_SIZE then
                moves[#moves + 1] = { "set", m.index, g }
                count[m.group], count[g] = count[m.group] - 1, (count[g] or 0) + 1
                m.group = g
            else
                local best
                for _, o in ipairs(roster) do
                    if o.group == g and want[o.guid] ~= g then
                        if want[o.guid] == m.group then best = o break end
                        best = best or o
                    end
                end
                if best then
                    moves[#moves + 1] = { "swap", m.index, best.index }
                    best.group, m.group = m.group, g
                end
            end
        end
    end
    return moves
end

-- From the button: seats the raid and keeps checking as the moves land. Prints what happened.
function Schedule:StartSeating(eventId)
    local ok, result = Schedule:SeatGroups(eventId)
    if not ok then
        IL:Print(result)
        return
    end
    seating = result > 0 and { eventId = eventId, at = GetServerTime(), passes = 0 } or nil
    IL:Print(result == 0 and L["Everyone is in their group already."] or format(L["Moving %d player(s) into their groups."], result))
end

-- Seats the raid for an event. Returns false and why when it can't, else true and how many moves were made.
function Schedule:SeatGroups(eventId)
    if InCombatLockdown() then return false, L["Groups can only be arranged out of combat."] end
    if not IsInRaid() then return false, L["Form the raid first (Invite Roster makes one)."] end
    if not (UnitIsGroupLeader("player") or UnitIsGroupAssistant("player")) then
        return false, L["Only the raid leader or an assistant can move players between groups."]
    end
    local want = {}
    for _, r in ipairs(Schedule:Roster(eventId)) do
        if r.group then want[r.char] = r.group end
    end
    local roster = {}
    for i = 1, GetNumGroupMembers() do
        local name, _, group = GetRaidRosterInfo(i)
        if name and not issecretvalue(name) then
            local guid = IL.Roster:ByName(name)
            if guid then roster[#roster + 1] = { index = i, guid = guid, group = group } end
        end
    end
    local done = 0
    for _, mv in ipairs(SeatMoves(roster, want)) do
        local ok
        if mv[1] == "set" then ok = pcall(SetRaidSubgroup, mv[2], mv[3]) else ok = pcall(SwapRaidSubgroup, mv[2], mv[3]) end
        if ok then done = done + 1 end
    end
    return true, done
end

-- Posts a reminder to guild chat. From a button.
function Schedule:PostReminder(eventId)
    local e = Schedule:Get(eventId)
    if not e then return end
    local missing = {}
    for _, r in ipairs(Schedule:Roster(eventId)) do
        if r.status == "none" then missing[#missing + 1] = IL.Roster:Name(r.main) end
    end
    IL.Util.GuildChat(format(L["[Iron Ledger] %s on %s: please sign up in the addon. Not answered yet: %s"], e.d.title,
        IL.Time.Server(e.d.start), #missing > 0 and table.concat(missing, ", ") or L["nobody"]))
end

---------------------------------------------------------------------------
-- Local reminders
---------------------------------------------------------------------------
local reminded = {}

local function Remind()
    local main = IL.Roster:Main(IL.Roster.me)
    local now = GetServerTime()
    local days, minutes = IL.Settings:Get("remindDays"), IL.Settings:Get("remindMinutes")
    local unanswered = 0
    for _, e in ipairs(Schedule:Upcoming()) do
        if not e.d.cancelled and Schedule:Expected(e, main) then
            if not Schedule:Signup(e.id, main) and e.d.start - now < days * 86400 and Schedule:IsOpen(e) then
                unanswered = unanswered + 1
            end
            local soon = e.d.start - now
            if minutes > 0 and soon > 0 and soon <= minutes * 60 and not reminded[e.id]
                and Schedule:OfficerStatus(e.id, main) == "confirmed" then
                reminded[e.id] = true
                IL:Print(format(L["%s starts in %d minutes."], e.d.title, math.ceil(soon / 60)))
            end
        end
    end
    return unanswered
end

function Schedule:OnGuildReady()
    C_Timer.After(20, function()
        local n = Remind()
        if n > 0 then IL:Print(format(L["You haven't answered %d upcoming raid(s). Type /il to sign up."], n)) end
    end)
    C_Timer.NewTicker(60, Remind)
    IL:On("GROUP_ROSTER_UPDATE", function()
        if Schedule.converting and not IsInRaid() and GetNumGroupMembers() > 1 and UnitIsGroupLeader("player") then
            Schedule.converting = false
            C_PartyInfo.ConvertToRaid()
        end
        -- Seating in progress: check again, at most three times in 20 seconds.
        if seating and not InCombatLockdown() then
            if GetServerTime() - seating.at > 20 or seating.passes >= 3 then
                seating = nil
            else
                seating.passes = seating.passes + 1
                local ok, moved = Schedule:SeatGroups(seating.eventId)
                if not ok or moved == 0 then seating = nil end
            end
        end
    end)
    -- Probe 7: one-click invites.
    IL.Debug:RegisterProbe("invite", L["Click Invite roster on an event first, then run this."], function(done)
        C_Timer.After(15, function()
            done(true, format(L["in raid %s, %d members"], tostring(IsInRaid()), GetNumGroupMembers()),
                { inRaid = IsInRaid(), members = GetNumGroupMembers() })
        end)
    end)
end
