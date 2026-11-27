--[[
Attendance (spec 3.4). One client records per event: the raid leader's when they hold attendance.record, else the
lowest GUID among raid members with the capability and the addon. Snapshots are keyed by event and time slot, so
a second recorder's copy merges instead of counting twice.

Per main over the current tier: events expected, attended, late, left early, communicated absences (marked
Absent ahead of time) and no-shows.
]]
local _, IL = ...
local L = IL.L
local Attendance = IL:NewModule("Attendance")

local END_SLOT = 999
local G = L["Attendance"]
IL.Settings:Register("attInterval", { default = 30, type = "number", min = 10, max = 120, group = G,
    capability = "attendance.record", label = L["Minutes between attendance snapshots"] })
IL.Settings:Register("attBenchCredit", { default = true, type = "boolean", group = G,
    capability = "attendance.record", label = L["Bench and standby online in the guild count as attended"] })

function Attendance:OnInit()
    -- id = event id .. ":" .. slot; d = { event, slot, ts, present = { [main] = char }, bench = { [main] = true } }
    IL.Sync:RegisterDataset("attendance", {
        class = "high", capability = "attendance.record",
        validate = function(rec)
            return type(rec.d.event) == "string" and type(rec.d.slot) == "number" and type(rec.d.present) == "table"
        end,
    })
    IL.Export:Register({
        id = "attendance", label = L["Attendance This Tier"],
        columns = { "name", "expected", "attended", "percent", "late", "leftEarly", "absences", "noShows" },
        rows = function()
            local rows = {}
            for main, s in pairs(Attendance:AllStats()) do
                rows[#rows + 1] = { name = IL.Roster:Name(main), expected = s.expected, attended = s.attended,
                    percent = s.percent, late = s.late, leftEarly = s.leftEarly, absences = s.absences,
                    noShows = s.noShows }
            end
            table.sort(rows, function(a, b) return a.name < b.name end)
            return rows
        end,
    })
    IL.LootCouncil:RegisterColumn({ id = "att", title = L["Att."], order = 40, width = 44, get = function(c)
        local s = Attendance:Stats(IL.Roster:Main(c.guid))
        if s.expected == 0 then return "-" end
        local p = s.percent
        return p .. "%", p >= 85 and 0.35 or 1, p >= 70 and 0.85 or 0.4, 0.35
    end })
    IL.LootCouncil:RegisterColumn({ id = "abs", title = L["Abs/NS"], order = 41, width = 50, get = function(c)
        local s = Attendance:Stats(IL.Roster:Main(c.guid))
        return s.absences .. "/" .. s.noShows, 0.8, 0.8, 0.8
    end })
end

---------------------------------------------------------------------------
-- Recording
---------------------------------------------------------------------------
function Attendance:IsRecorder()
    if not IsInRaid() or not IL.Perm:Me("attendance.record") then return false end
    if UnitIsGroupLeader("player") then return true end
    local me, lowest = IL.Roster.me, IL.Roster.me
    for _, guid in ipairs(IL.LootCouncil:RaidGuids()) do
        local peer = IL.Comm.peers[guid]
        if guid ~= me and peer and GetTime() - peer.lastHeard < 900 and IL.Perm:Has(guid, "attendance.record") then
            -- The raid leader records when able.
            for i = 1, GetNumGroupMembers() do
                local name, rank = GetRaidRosterInfo(i)
                local entry = name and IL.Roster:ByName(name)
                if entry and entry.guid == guid and rank == 2 then return false end
            end
            if guid < lowest then lowest = guid end
        end
    end
    return lowest == me
end

function Attendance:Snapshot(event, slot)
    local present, bench = {}, {}
    for _, guid in ipairs(IL.LootCouncil:RaidGuids()) do present[IL.Roster:Main(guid)] = guid end
    for _, r in ipairs(IL.Schedule:Roster(event.id)) do
        if (r.officer == "bench" or r.officer == "standby") and not present[r.main] then
            for _, char in ipairs(IL.Roster:Chars(r.main)) do
                if IL.Roster:IsOnline(char) then bench[r.main] = true end
            end
        end
    end
    return IL.Sync:Put("attendance", event.id .. ":" .. slot,
        { event = event.id, slot = slot, ts = GetServerTime(), present = present, bench = bench })
end

local function Tick()
    local event = IL.Schedule:Current()
    if not event or not Attendance:IsRecorder() then return end
    local now = GetServerTime()
    local finish = event.d.start + event.d.duration * 60
    local slot
    if now >= finish - 60 then
        slot = END_SLOT
    elseif now >= event.d.start then
        slot = math.floor((now - event.d.start) / (IL.Settings:Get("attInterval") * 60))
    end
    if slot and not IL.Sync:Get("attendance", event.id .. ":" .. slot) then Attendance:Snapshot(event, slot) end
end

function Attendance:OnGuildReady()
    C_Timer.NewTicker(60, Tick)
end

---------------------------------------------------------------------------
-- Statistics
---------------------------------------------------------------------------
local cache, cacheAt

-- Every main's figures since the tier start, computed in one pass and cached until data changes.
function Attendance:AllStats()
    if cache and cacheAt == IL.guild then return cache end
    local snaps = {}
    IL.Sync:Each("attendance", function(rec)
        local list = snaps[rec.d.event] or {}
        snaps[rec.d.event] = list
        list[#list + 1] = rec.d
    end)
    local out = {}
    local function S(main)
        local s = out[main]
        if not s then
            s = { expected = 0, attended = 0, late = 0, leftEarly = 0, absences = 0, noShows = 0, percent = 0 }
            out[main] = s
        end
        return s
    end
    for _, event in ipairs(IL.Schedule:Past(IL.Settings:Get("tierStart"))) do
        local list = snaps[event.id]
        if list and #list > 0 then
            table.sort(list, function(a, b) return a.slot < b.slot end)
            local first, last = list[1], list[#list]
            local seen = {}
            for _, snap in ipairs(list) do
                for main in pairs(snap.present) do seen[main] = true end
                if IL.Settings:Get("attBenchCredit") then
                    for main in pairs(snap.bench or {}) do seen[main] = true end
                end
            end
            local mains = {}
            for _, r in ipairs(IL.Schedule:Roster(event.id)) do mains[r.main] = r end
            for main in pairs(seen) do mains[main] = mains[main] or { main = main, status = "none" } end
            for main, r in pairs(mains) do
                local s = S(main)
                s.expected = s.expected + 1
                if seen[main] then
                    s.attended = s.attended + 1
                    if first.slot == 0 and not first.present[main] and not (first.bench or {})[main] then s.late = s.late + 1 end
                    if last.slot == END_SLOT and first.present[main] and not last.present[main] then
                        s.leftEarly = s.leftEarly + 1
                    end
                    s.last = event.d.start
                elseif r.status == "absent" then
                    s.absences = s.absences + 1
                else
                    s.noShows = s.noShows + 1
                end
            end
        end
    end
    for _, s in pairs(out) do s.percent = s.expected > 0 and math.floor(s.attended * 100 / s.expected + 0.5) or 0 end
    cache, cacheAt = out, IL.guild
    return out
end

local EMPTY = { expected = 0, attended = 0, late = 0, leftEarly = 0, absences = 0, noShows = 0, percent = 0 }
function Attendance:Stats(main)
    return Attendance:AllStats()[main] or EMPTY
end

IL:Listen("CHANGED", function(changed)
    if changed.attendance or changed.events or changed.signups or changed.rosters or changed.altLinks
        or changed.settings or changed.teams then
        cache = nil
    end
end)
