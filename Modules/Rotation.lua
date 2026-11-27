--[[
Weekly raider representative rotation (loot policy section 3). Members volunteer; officers mark volunteers in good
standing; each week the addon suggests, per team, the two volunteers who have gone longest without serving.
Confirming a week records it and moves the team's rep seats to the chosen two.
]]
local _, IL = ...
local L = IL.L
local Rotation = IL:NewModule("Rotation")

IL.Settings:Register("repsPerWeek", { default = 2, type = "number", min = 0, max = 5, group = L["Loot Council"],
    capability = "lc.configure", label = L["Raider reps per team each week"] })

function Rotation:OnInit()
    -- id = main GUID; d = { teams = { [teamId] = true } }
    IL.Sync:RegisterDataset("repVolunteers", {
        class = "member",
        validate = function(rec) return type(rec.d.teams) == "table" end,
    })
    -- id = main GUID; d = { good = true | false, note }
    IL.Sync:RegisterDataset("repStanding", {
        class = "officer", capability = "lc.configure",
        validate = function(rec) return type(rec.d.good) == "boolean" end,
    })
    -- id = team id .. ":" .. week start; d = { team, week, reps = { guid, ... } }
    IL.Sync:RegisterDataset("repRotation", {
        class = "high", capability = "lc.configure",
        validate = function(rec) return type(rec.d.team) == "string" and type(rec.d.reps) == "table" end,
    })
end

function Rotation:Volunteer(teamId, on)
    local main = IL.Roster:Main(IL.Roster.me)
    local rec = IL.Sync:Get("repVolunteers", main)
    local teams = rec and IL.Util.Copy(rec.d.teams) or {}
    teams[teamId] = on and true or nil
    return IL.Sync:Put("repVolunteers", main, { teams = teams })
end

function Rotation:IsVolunteer(main, teamId)
    local rec = IL.Sync:Get("repVolunteers", main)
    return rec ~= nil and rec.d.teams[teamId] == true
end

function Rotation:SetStanding(main, good)
    return IL.Sync:Put("repStanding", main, { good = good })
end

function Rotation:InGoodStanding(main)
    local rec = IL.Sync:Get("repStanding", main)
    return rec ~= nil and rec.d.good == true
end

-- Week start -> reps for a team, newest first.
function Rotation:History(teamId)
    local list = IL.Sync:Query("repRotation", function(r) return r.d.team == teamId end)
    table.sort(list, function(a, b) return a.d.week > b.d.week end)
    return list
end

function Rotation:LastServed(main, teamId)
    for _, rec in ipairs(Rotation:History(teamId)) do
        if IL.Util.Contains(rec.d.reps, main) then return rec.d.week end
    end
    return 0
end

-- Volunteers in good standing on the team, the longest since serving first.
function Rotation:Candidates(teamId)
    local out = {}
    IL.Sync:Each("repVolunteers", function(rec)
        local main = rec.id
        if rec.d.teams[teamId] and Rotation:InGoodStanding(main) and IL.Teams:IsMember(teamId, main) then
            out[#out + 1] = main
        end
    end)
    table.sort(out, function(a, b)
        local la, lb = Rotation:LastServed(a, teamId), Rotation:LastServed(b, teamId)
        if la ~= lb then return la < lb end
        return a < b
    end)
    return out
end

function Rotation:Suggest(teamId)
    local cands, out = Rotation:Candidates(teamId), {}
    for i = 1, math.min(IL.Settings:Get("repsPerWeek"), #cands) do out[i] = cands[i] end
    return out
end

-- Records this week's reps for a team and moves the team's rep seats to them.
function Rotation:Confirm(teamId, reps)
    local week = IL.Time.WeekStart(GetServerTime())
    if not IL.Sync:Put("repRotation", teamId .. ":" .. week, { team = teamId, week = week, reps = reps }) then return false end
    for _, s in ipairs(IL.Teams:Seats(teamId)) do
        if s.kind == "rep" and not IL.Util.Contains(reps, s.guid) then IL.Perm:SetRole(s.guid, "seat", teamId, false) end
    end
    for _, guid in ipairs(reps) do IL.Perm:SetRole(guid, "seat", teamId, "rep") end
    return true
end

function Rotation:ThisWeek(teamId)
    return IL.Sync:Get("repRotation", teamId .. ":" .. IL.Time.WeekStart(GetServerTime()))
end
