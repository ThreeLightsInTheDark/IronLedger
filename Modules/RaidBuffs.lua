--[[
Raid buff coverage: the leader's Buff Check for class raid buffs (Fortitude, Mark of the Wild, Arcane Intellect,
the paladin blessings...). The list and its spell IDs are generated data (Data/Buffs.lua).

The check reads the buffs of everyone in the group, guild member or not, out of combat, through the same seam as the
consumables scan (Consumables.BuffOn). A buff is expected on a raider only when a class that casts it is in the
group, when the raider's class or role uses it (mana buffs; Thorns on tanks), and for optional buffs once someone in
the group has it.
Paladin blessings are counted together: a raider can hold one per paladin.

Results stay on the checker's client. Running the check and posting what is missing is for the group's leader and
assistants, and for the leaders of a raid team.
]]
local _, IL = ...
local L = IL.L
local Buffs = IL:NewModule("RaidBuffs")

local NO_MANA = { WARRIOR = true, ROGUE = true }
local MAX_BLESSINGS = 3  -- the most blessings worth expecting on one raider, however many paladins there are

Buffs.results = {}   -- guid -> { name, class, role, unseen, has = { [key] = minutes left (0 = no timer) } }
Buffs.casters = {}   -- class -> how many are in the group
Buffs.ts = nil       -- GetServerTime() of the last check

-- The buffs shown one per column, and the blessings shown together.
function Buffs:Columns()
    local out = {}
    for _, b in ipairs(IL.RAID_BUFFS) do
        if not b.blessing then out[#out + 1] = b end
    end
    return out
end

-- Seam: a group member's role (tank, healer, dps). The role set in the group itself comes first: the game's assigned
-- role, or being marked Main Tank. Without one, a guild member's Iron Ledger role counts: the raid in progress, else
-- their team. nil when nothing says.
local GAME_ROLES = { TANK = "tank", HEALER = "healer", DAMAGER = "dps" }
local function RoleOf(unit, guid, eventRoles)
    local assigned = UnitGroupRolesAssigned(unit)
    if not issecretvalue(assigned) and GAME_ROLES[assigned] then return GAME_ROLES[assigned] end
    local mainTank = GetPartyAssignment("MAINTANK", unit)
    if not issecretvalue(mainTank) and mainTank == true then return "tank" end
    return IL.Roster:Get(guid) and IL.Consumables:Role(guid, eventRoles) or nil
end

-- Whether this character may run the check and post it: the group's leader or an assistant, or a raid team's leader.
function Buffs:CanCheck()
    if not IsInGroup() then return false end
    return UnitIsGroupLeader("player") or UnitIsGroupAssistant("player") or #IL.Teams:Led(IL.Roster.me) > 0
end

-- Reads everyone in the group. Returns false in combat or while auras are secret, else the number of members read.
-- A member out of sight is recorded as not seen, never as missing a buff.
function Buffs:Check()
    local Con = IL.Consumables
    if Con.AurasSecret() then return false end
    local results, casters, read = {}, {}, 0
    local roles = Con.EventRoles()
    for _, unit in ipairs(Con.GroupUnits()) do
        local guid, name = UnitGUID(unit), UnitName(unit)
        local _, class = UnitClass(unit)
        if guid and name and class and not issecretvalue(guid) and not issecretvalue(name) then
            casters[class] = (casters[class] or 0) + 1
            local r = { name = name, class = class, has = {}, role = RoleOf(unit, guid, roles) }
            if not UnitIsVisible(unit) then
                r.unseen = true
            else
                for _, b in ipairs(IL.RAID_BUFFS) do
                    local minutes, secret = Con.BuffOn(unit, b.spells)
                    if secret then r.unseen = true break end
                    r.has[b.key] = minutes
                end
            end
            if not r.unseen then read = read + 1 end
            results[guid] = r
        end
    end
    Buffs.results, Buffs.casters, Buffs.ts = results, casters, GetServerTime()
    IL:Changed("raidBuffs")
    return read
end

-- Whether someone in the last check has the buff.
local function Seen(key)
    for _, r in pairs(Buffs.results) do
        if r.has[key] ~= nil then return true end
    end
    return false
end

-- Whether a buff is expected on a checked raider.
function Buffs:Expected(r, b)
    if (Buffs.casters[b.class] or 0) == 0 then return false end
    if b.mana and NO_MANA[r.class] then return false end
    if b.tank and r.role ~= "tank" then return false end
    if b.optional and not Seen(b.key) then return false end
    return true
end

-- A raider's blessings: how many they hold, how many to expect, and the names of the ones they hold.
function Buffs:Blessings(r)
    local have, names = 0, {}
    for _, b in ipairs(IL.RAID_BUFFS) do
        if b.blessing and r.has[b.key] ~= nil then
            have = have + 1
            names[#names + 1] = b.label
        end
    end
    return have, math.min(Buffs.casters.PALADIN or 0, MAX_BLESSINGS), names
end

-- The checked raiders as rows: { guid, name, class, unseen, has, missing = number of expected buffs not on them }.
function Buffs:Rows()
    local rows = {}
    for guid, r in pairs(Buffs.results) do
        local missing = 0
        if not r.unseen then
            for _, b in ipairs(Buffs:Columns()) do
                if Buffs:Expected(r, b) and r.has[b.key] == nil then missing = missing + 1 end
            end
            local have, want = Buffs:Blessings(r)
            if have < want then missing = missing + (want - have) end
        end
        rows[#rows + 1] = { guid = guid, name = r.name, class = r.class, unseen = r.unseen, has = r.has, r = r,
            missing = missing }
    end
    table.sort(rows, function(a, b)
        if a.missing ~= b.missing then return a.missing > b.missing end
        return a.name < b.name
    end)
    return rows
end

-- Per buff across the group: { [key] = { ok, total } } over raiders it is expected on, with "blessings" for the
-- blessings together.
function Buffs:Totals()
    local totals = {}
    local function Add(key, ok)
        local t = totals[key] or { ok = 0, total = 0 }
        totals[key] = t
        t.total = t.total + 1
        if ok then t.ok = t.ok + 1 end
    end
    for _, r in pairs(Buffs.results) do
        if not r.unseen then
            for _, b in ipairs(Buffs:Columns()) do
                if Buffs:Expected(r, b) then Add(b.key, r.has[b.key] ~= nil) end
            end
            local have, want = Buffs:Blessings(r)
            if want > 0 then Add("blessings", have >= want) end
        end
    end
    return totals
end

-- One chat line: a label and names, cut to the names that fit with the rest as a count.
local function NameLine(label, names)
    table.sort(names)
    local text, shown = label .. ": ", 0
    for i, name in ipairs(names) do
        local more = #names - i
        local tail = more > 0 and format(L[" and %d more"], more) or ""
        if #text + #name + 2 + #tail > 250 then break end
        text = text .. (shown > 0 and ", " or "") .. name
        shown = shown + 1
    end
    if shown < #names then text = text .. format(L[" and %d more"], #names - shown) end
    return text
end

-- The lines Post would send: per buff, who is missing it. Members not seen are left out.
function Buffs:MissingLines()
    local lines = {}
    for _, b in ipairs(Buffs:Columns()) do
        local names = {}
        for _, r in pairs(Buffs.results) do
            if not r.unseen and Buffs:Expected(r, b) and r.has[b.key] == nil then names[#names + 1] = r.name end
        end
        if #names > 0 then lines[#lines + 1] = NameLine(format(L["Missing %s"], b.label), names) end
    end
    local names = {}
    for _, r in pairs(Buffs.results) do
        local have, want = Buffs:Blessings(r)
        if not r.unseen and have < want then names[#names + 1] = format("%s (%d/%d)", r.name, have, want) end
    end
    if #names > 0 then lines[#lines + 1] = NameLine(L["Missing blessings"], names) end
    return lines
end

-- Posts the missing summary to raid (or party) chat, a line every half second. From a button.
function Buffs:Post()
    local send = C_ChatInfo.SendChatMessage or SendChatMessage
    local lines = Buffs:MissingLines()
    if #lines == 0 then lines[1] = L["Raid buffs: nothing missing."] end
    for i, line in ipairs(lines) do
        C_Timer.After((i - 1) * 0.5, function() send(line, IsInRaid() and "RAID" or "PARTY") end)
    end
end
