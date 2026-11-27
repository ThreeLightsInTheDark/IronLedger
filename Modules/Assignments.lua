--[[
Boss assignments (spec 3.10): per team, raid and boss, a short text of tank, heal and interrupt jobs written ahead of
time and posted to raid chat with a button. Officers with schedule.edit write them for any team; a team's Raid
Leader and Assistants for their own team (Modules/Teams.lua).

The text can name roles instead of people. When posted, placeholders are filled from the team's member roles:
  {mt} {ot} {healer} {dps}     every member with that main role (main tank, off tank...), comma-separated
  {tank}                       the main tanks, then the off tanks
  {mt1} {tank2} {healer3} ...  the first, second, third... of them, alphabetically within each role
  {leader} {assist}            the Raid Leader, the Assistants
In a group, only team members who are there count, under the character they brought; outside one, the whole team
by main. A numbered placeholder with nobody to fill it posts as "?".
]]
local _, IL = ...
local Assign = IL:NewModule("Assignments")

local function Id(team, raid, boss) return team .. ":" .. raid .. ":" .. boss end

function Assign:OnInit()
    -- id = team id .. ":" .. raid key .. ":" .. boss; d = { team, raid, boss, text }
    IL.Sync:RegisterDataset("assignments", {
        class = "officer", capability = "schedule.edit",
        validate = function(rec)
            local d = rec.d
            return type(d.team) == "string" and type(d.raid) == "string" and type(d.boss) == "string"
                and type(d.text) == "string" and #d.text <= 2000 and rec.id == Id(d.team, d.raid, d.boss)
        end,
        canWrite = function(sender, rec, old)
            return Assign:CanEdit(rec.d.team or (old and old.d.team), sender)
        end,
    })
end

-- Whether guid may write a team's assignments.
function Assign:CanEdit(team, guid)
    if IL.Perm:Has(guid, "schedule.edit") then return true end
    return team ~= nil and IL.Teams:Leads(team, guid)
end

function Assign:List(team, raid)
    local list = IL.Sync:Query("assignments", function(r) return r.d.team == team and r.d.raid == raid end)
    table.sort(list, function(a, b) return a.d.boss < b.d.boss end)
    return list
end

function Assign:Save(team, raid, boss, text)
    local id = Id(team, raid, boss)
    if IL.Sync:Put("assignments", id, { team = team, raid = raid, boss = boss, text = text }) then return id end
end

function Assign:Delete(id)
    return IL.Sync:Delete("assignments", id)
end

-- Names for the placeholders: { tank = { names }, healer = ..., dps = ..., leader = { name }, assist = { names } }.
local function Names(team)
    local present = {}  -- main -> the character in the group
    local inGroup = IsInGroup()
    if inGroup then
        for _, guid in ipairs(IL.LootCouncil:RaidGuids()) do present[IL.Roster:Main(guid)] = guid end
    end
    -- The name to post for a main, or nil when they aren't in the group: the character in the group, else their seat.
    local function Name(main)
        if not inGroup then return IL.Roster:Name(IL.Teams:Seat(team, main) or main) end
        return present[main] and IL.Roster:Name(present[main])
    end
    local out = { mt = {}, ot = {}, healer = {}, dps = {}, leader = {}, assist = {} }
    for _, main in ipairs(IL.Teams:Members(team)) do
        local role = IL.Teams:Role(team, main)
        local name = role and Name(main)
        if name then out[role][#out[role] + 1] = name end
    end
    local leader, assists = IL.Teams:Leadership(team)
    if leader and Name(leader) then out.leader[1] = Name(leader) end
    for _, main in ipairs(assists) do
        if Name(main) then out.assist[#out.assist + 1] = Name(main) end
    end
    for _, list in pairs(out) do table.sort(list) end
    out.tank = {}
    for _, key in ipairs({ "mt", "ot" }) do
        for _, name in ipairs(out[key]) do out.tank[#out.tank + 1] = name end
    end
    return out
end

-- The lines Post would send, placeholders filled.
function Assign:Lines(rec)
    local names = Names(rec.d.team)
    local function Fill(key, n)
        local list = names[strlower(key)]
        if not list then return nil end  -- not a placeholder: leave the text as written
        if n ~= "" then return list[tonumber(n)] or "?" end
        return #list > 0 and table.concat(list, ", ") or "?"
    end
    local lines = { "[" .. rec.d.boss .. "]" }
    for line in rec.d.text:gmatch("[^\n]+") do
        if strtrim(line) ~= "" then
            line = line:gsub("{(%a+)(%d*)}", function(key, n) return Fill(key, n) end)
            lines[#lines + 1] = line:sub(1, 250)
        end
    end
    return lines
end

-- Posts each line to raid (or party) chat, one every half second. From a button.
function Assign:Post(rec)
    local send = C_ChatInfo.SendChatMessage or SendChatMessage
    for i, line in ipairs(Assign:Lines(rec)) do
        C_Timer.After((i - 1) * 0.5, function() send(line, IsInRaid() and "RAID" or "PARTY") end)
    end
end
