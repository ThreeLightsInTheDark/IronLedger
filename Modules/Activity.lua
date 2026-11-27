-- Inactivity report (spec 3.10): last seen (from the guild roster), last raid attended and last signup, per main.
-- Computed locally; nothing is synced.
local _, IL = ...
local L = IL.L
local Activity = IL:NewModule("Activity")

-- A guild setting, so every officer's report flags the same members.
IL.Settings:Register("inactiveDays", { default = 21, type = "number", min = 1, max = 365, group = L["Guild"],
    label = L["Days without logging in before a member counts as inactive"] })

-- Seconds since a guild member was last online (0 when online now), from the roster.
function Activity:Offline(guid)
    local e = IL.Roster:Get(guid)
    if not e then return nil end
    if e.online then return 0 end
    if not e.index then return e.offline end -- a sandbox test member (Dev/SandboxFakes.lua) carries its own
    local years, months, days, hours = GetGuildRosterLastOnline(e.index)
    if not years then return nil end
    return (((years * 12 + months) * 30 + days) * 24 + hours) * 3600
end

-- One row per main: { main, offline (seconds, best of their characters), lastRaid, lastSignup }.
function Activity:Rows()
    local mains = {}
    IL.Roster:Each(function(guid)
        local main = IL.Roster:Main(guid)
        local row = mains[main] or { main = main }
        mains[main] = row
        local off = Activity:Offline(guid)
        if off and (not row.offline or off < row.offline) then row.offline = off end
    end)
    IL.Sync:Each("signups", function(rec)
        local row = mains[rec.d.main]
        if row and (not row.lastSignup or rec.ts > row.lastSignup) then row.lastSignup = rec.ts end
    end)
    for main, s in pairs(IL.Attendance:AllStats()) do
        if mains[main] then mains[main].lastRaid = s.last end
    end
    local out = {}
    for _, row in pairs(mains) do out[#out + 1] = row end
    table.sort(out, function(a, b) return (a.offline or 0) > (b.offline or 0) end)
    return out
end

function Activity:IsInactive(row)
    return (row.offline or 0) > IL.Settings:Get("inactiveDays") * 86400
end
