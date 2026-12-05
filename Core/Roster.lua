-- The guild roster, indexed by GUID and by name. Everything in the addon identifies players by GUID.
local _, IL = ...
local L = IL.L
local Roster = IL:NewModule("Roster")

local byGuid, byName, byLower = {}, {}, {}
Roster.ranks = {}  -- rank index (0 = Guild Master) -> rank name
Roster.me = nil

local function Index(entry)
    byGuid[entry.guid] = entry
    byName[entry.name] = entry
    byLower[strlower(entry.name)] = entry
end

function Roster:Scan()
    if not IsInGuild() then return end
    local count = GetNumGuildMembers()
    if not count or count == 0 then return end
    local guildName = GetGuildInfo("player")
    if not guildName then return end
    -- With "Show Offline Members" unchecked in the guild window, the roster lists only online members. Turn it on and
    -- scan again when the full roster arrives (GUILD_ROSTER_UPDATE, or the 60-second refresh).
    if not GetGuildRosterShowOffline() then
        SetGuildRosterShowOffline(true)
        C_GuildInfo.GuildRoster()
        return
    end
    wipe(byGuid)
    wipe(byName)
    wipe(byLower)
    -- Names this client has seen in the roster, kept so a member who leaves the guild still has a name where they
    -- are listed (a team, a loot record). Local, never synced.
    local seen = IL.guild and IL.DB:State("Roster")
    if seen then seen.names = seen.names or {} end
    for i = 1, count do
        local name, rankName, rankIndex, level, _, zone, note, officerNote, online, _, class, _, _, _, _, _, guid =
            GetGuildRosterInfo(i)
        if name and guid then
            if seen then seen.names[guid] = name end
            Index({
                guid = guid, name = name, index = i,
                rankIndex = rankIndex, rankName = rankName, level = level, class = class, zone = zone,
                note = note or "", officerNote = officerNote or "", online = online and true or false,
            })
        end
    end
    wipe(Roster.ranks)
    for i = 1, GuildControlGetNumRanks() do
        Roster.ranks[i - 1] = GuildControlGetRankName(i)
    end
    -- Made-up members a test tool adds in a sandbox (Dev/SandboxFakes.lua). They have no roster index.
    if IL.sandbox and Roster.extra then
        for _, entry in ipairs(Roster.extra()) do
            if not byName[entry.name] then Index(entry) end
        end
    end
    -- In a sandbox, the chosen member acts as Guild Master on this client.
    local acting = IL.sandbox and byName[IL.sandbox.gm]
    if acting then
        acting.realRank = acting.rankIndex
        acting.rankIndex = 0
        acting.rankName = Roster.ranks[0]
    end
    -- Sandbox rank overrides (/il sandbox rank), per character, for testing other ranks' views on this client.
    for guid, rank in pairs(IL.sandbox and IL.sandbox.ranks or {}) do
        local e = byGuid[guid]
        if e then
            e.realRank = e.realRank or e.rankIndex
            e.rankIndex = rank
            e.rankName = Roster.ranks[rank]
        end
    end
    Roster.me = UnitGUID("player")
    IL:LoadGuild(guildName .. (IL.sandbox and " (sandbox)" or ""))
    local mine = byGuid[Roster.me]
    if mine then
        IL.db.account.chars[Roster.me] = {
            name = mine.name, class = mine.class, guildKey = IL.guildKey, lastSeen = GetServerTime(),
        }
    end
    IL:Changed("roster")
end

function Roster:Get(guid)
    return guid and byGuid[guid]
end

-- Sets a member's public note ("" clears it). Needs the game's note permission, and never runs in a sandbox: notes
-- belong to the real guild. The roster position is looked up now, by GUID, since the one saved at the last scan can be
-- stale. Returns true when the note was sent.
function Roster:SetNote(guid, note)
    if IL.sandbox or not CanEditPublicNote() then return false end
    for i = 1, GetNumGuildMembers() do
        if select(17, GetGuildRosterInfo(i)) == guid then
            GuildRosterSetPublicNote(i, note)
            return true
        end
    end
    return false
end

-- WoW Forever has no realms: names are plain character names.
function Roster:ByName(name)
    if not name then return nil end
    return byName[name]
end

-- A guild member from a name someone typed. Forever names are a first name and a surname with a space between
-- ("Feninr Shadowsong"). Case is ignored, and so are surrounding <> or quotes. The full name wins; a first name alone
-- finds the member when only one member has it.
function Roster:FindTyped(text)
    local name = strtrim(text or ""):gsub("^[<\"']+", ""):gsub("[>\"']+$", "")
    name = strtrim(name)
    if name == "" then return nil end
    local lower = strlower(name)
    local entry = byName[name] or byLower[lower]
    if entry then return entry end
    local found
    for full, e in pairs(byLower) do
        if full:match("^%S+") == lower then
            if found then return nil end
            found = e
        end
    end
    return found
end

-- Guild members whose name matches typed text, for suggestions: names that start with it first, then names that
-- contain it, alphabetical within each, ignoring case. Up to max GUIDs.
function Roster:Search(text, max)
    text = strlower(strtrim(text or ""))
    local out = {}
    if text == "" then return out end
    local starts, contains = {}, {}
    for guid, e in pairs(byGuid) do
        local at = strlower(e.name):find(text, 1, true)
        if at == 1 then starts[#starts + 1] = guid elseif at then contains[#contains + 1] = guid end
    end
    local function ByNameOrder(a, b) return byGuid[a].name < byGuid[b].name end
    table.sort(starts, ByNameOrder)
    table.sort(contains, ByNameOrder)
    for _, list in ipairs({ starts, contains }) do
        for _, guid in ipairs(list) do
            if #out < max then out[#out + 1] = guid end
        end
    end
    return out
end

function Roster:Each(fn)
    for guid, entry in pairs(byGuid) do fn(guid, entry) end
end

function Roster:IsOnline(guid)
    local e = byGuid[guid]
    return e ~= nil and e.online
end

function Roster:RankIndex(guid)
    local e = byGuid[guid]
    return e and e.rankIndex
end

function Roster:RankName(guid)
    local e = byGuid[guid]
    return e and e.rankName
end

function Roster:Name(guid)
    local e = byGuid[guid]
    if e then return e.name end
    local char = IL.db.account.chars[guid]
    if char and char.name then return char.name end
    local seen = IL.guild and IL.guild.state.Roster
    return seen and seen.names and seen.names[guid] or L["Unknown"]
end

function Roster:Colored(guid)
    local e = byGuid[guid]
    return "|c" .. IL.Util.ClassColor(e and e.class) .. Roster:Name(guid) .. "|r"
end

-- The main character a GUID belongs to, through confirmed alt links (Modules/Alts.lua). Unlinked characters are
-- their own main.
function Roster:Main(guid)
    local link = IL.Sync:Get("altLinks", guid)
    if link and link.ver and link.d.main then return link.d.main end
    return guid
end

-- Classes that can only deal damage: their role is always "dps", in teams, raids and group runs.
Roster.DPS_ONLY = { WARLOCK = true, MAGE = true, HUNTER = true, ROGUE = true }

function Roster:DpsOnly(guid)
    local e = guid and byGuid[guid]
    return e ~= nil and Roster.DPS_ONLY[e.class] == true
end

-- The roles a character can fill, from roles (a list of role keys that includes "dps"): only "dps" for a
-- damage-only class.
function Roster:AllowedRoles(guid, roles)
    if Roster:DpsOnly(guid) then return { "dps" } end
    return roles
end

-- role as a character can fill it: "dps" for a damage-only class (even when no role was chosen), else role.
function Roster:FixRole(guid, role)
    if Roster:DpsOnly(guid) then return "dps" end
    return role
end

function Roster:IsAlt(guid)
    return Roster:Main(guid) ~= guid
end

function Roster:SameMain(a, b)
    return a == b or Roster:Main(a) == Roster:Main(b)
end

-- Every character in the roster that belongs to a main, main first.
function Roster:Chars(main)
    local out = { main }
    for guid in pairs(byGuid) do
        if guid ~= main and Roster:Main(guid) == main then out[#out + 1] = guid end
    end
    return out
end

---------------------------------------------------------------------------
-- Keeping the roster current. The server sends GUILD_ROSTER_UPDATE in bursts, so scans are coalesced.
---------------------------------------------------------------------------
local scanQueued = false

local function QueueScan()
    if scanQueued then return end
    scanQueued = true
    C_Timer.After(0.5, function()
        scanQueued = false
        Roster:Scan()
    end)
end

function Roster:OnInit()
    IL:On("PLAYER_LOGIN", function()
        if IL.sandbox then
            IL:Print(format(L["Sandbox is on: %s acts as Guild Master. /il sandbox off leaves it."],
                IL.sandbox.gm))
            local rank = IL.sandbox.ranks and IL.sandbox.ranks[UnitGUID("player")]
            if rank then IL:Print(format(L["Sandbox: this character acts as rank %d. /il sandbox rank clears it."], rank)) end
        end
        C_GuildInfo.GuildRoster()
        C_Timer.NewTicker(60, function() if IsInGuild() then C_GuildInfo.GuildRoster() end end)
    end)
    IL:On("GUILD_ROSTER_UPDATE", QueueScan)
    IL:On("PLAYER_GUILD_UPDATE", function() C_GuildInfo.GuildRoster() end)
end

--[[
Sandbox: a practice copy of the guild for testing without the Guild Master. One guild member is chosen to act as
Guild Master. The choice is account-wide and local: every tester sets the same member on their own account.
"/il sandbox rank <rank>" makes the current character act as another rank (name or number, 0 = Guild Master) on this
client only, so one account can check what each rank sees. It applies at once; "/il sandbox rank" clears it.
Sandbox data is kept under its own guild key and travels on its own message prefix, so members outside the sandbox
never see it, and it never mixes with the real guild's data. Takes effect after /reload.
]]
IL.commands.sandbox = function(arg)
    arg = strtrim(arg or "")
    if arg == "" then
        if IL.sandbox then
            IL:Print(format(L["Sandbox is on: %s acts as Guild Master. /il sandbox off leaves it."],
                IL.sandbox.gm))
        else
            IL:Print(L["Sandbox is off. /il sandbox <character> starts one, with that guild member acting as Guild Master."])
        end
        return
    end
    local rankArg = arg:match("^[Rr][Aa][Nn][Kk]%s*(.*)$")
    if rankArg then return Roster:SandboxRank(rankArg) end
    if strlower(arg) == "off" then
        IL.db.account.sandbox = nil
    else
        local entry = Roster:FindTyped(arg)
        if not entry then
            IL:Print(format(L["%s is not in the guild roster. Type the character name only, as it appears in the guild window."], arg))
            return
        end
        IL.db.account.sandbox = { gm = entry.name }
    end
    IL:Print(L["Type /reload to apply."])
end

-- /il sandbox rank <name or number>: this character acts as that rank in the sandbox. Empty clears it.
function Roster:SandboxRank(arg)
    if not IL.sandbox then
        IL:Print(L["Rank overrides only work in a sandbox. /il sandbox <character> starts one."])
        return
    end
    local me = UnitGUID("player")
    local ranks = IL.sandbox.ranks or {}
    IL.sandbox.ranks = ranks
    arg = strtrim(arg)
    if arg == "" then
        ranks[me] = nil
        IL:Print(L["Sandbox rank override cleared."])
        return Roster:Scan()
    end
    local pick = tonumber(arg)
    if not (pick and Roster.ranks[pick]) then
        pick = nil
        for i, name in pairs(Roster.ranks) do
            if strlower(name) == strlower(arg) then pick = i end
        end
    end
    if not pick then
        local list = {}
        for i = 0, #Roster.ranks do list[#list + 1] = format("%d %s", i, Roster.ranks[i]) end
        IL:Print(format(L["No rank called %s. Ranks: %s"], arg, table.concat(list, ", ")))
        return
    end
    ranks[me] = pick
    IL:Print(format(L["Sandbox: this character now acts as rank %d (%s)."], pick, Roster.ranks[pick]))
    Roster:Scan()
end
