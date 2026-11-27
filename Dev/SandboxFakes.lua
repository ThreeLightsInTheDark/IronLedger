--[[
A test tool for the sandbox (Core/Roster.lua): made-up guild members, and filling a raid with their signups,
wishlists and LFG posts, for screenshots and trying the screens with a full roster.

  /il sandbox fake <number>   adds that many made-up members (names, classes, ranks, some online)
  /il sandbox fake fill       signs every made-up member up for the next raid, gives each a wishlist for its raid,
                              and puts up two LFG posts
  /il sandbox fake clear      removes the made-up members

Kept apart from the addon on purpose: nothing else depends on this file, and the rest of the addon only offers two
hooks for it (Roster.extra for the members, and Activity reading an entry's own offline time). It works only in a
sandbox. The members live in the sandbox's saved table, so leaving the sandbox removes them. Their records are written
on this client with the member as owner (by acting as them for the moment of the write), so they show here only:
other testers' addons refuse member records their owner didn't send.
]]
local _, IL = ...
local L = IL.L
local Fakes = {}

local FIRST = { "Ael", "Bran", "Cor", "Dra", "Eld", "Fen", "Gar", "Hal", "Isa", "Jor", "Kae", "Lor", "Mar", "Nym", "Or",
    "Pel", "Quin", "Ryn", "Syl", "Tor", "Ul", "Val", "Wyn", "Yse", "Zar", "Bel", "Cael", "Dun", "Esh", "Gwen" }
local LAST = { "wyn", "dor", "ith", "ara", "ius", "ane", "orn", "elle", "ric", "mir", "ena", "as", "ion", "eth", "iel",
    "grim", "dral", "osa", "vash", "lin" }
-- Classes by faction, with how often each comes up.
local CLASSES = {
    Alliance = { WARRIOR = 3, PALADIN = 3, HUNTER = 2, ROGUE = 2, PRIEST = 3, MAGE = 2, WARLOCK = 2, DRUID = 2 },
    Horde = { WARRIOR = 3, SHAMAN = 3, HUNTER = 2, ROGUE = 2, PRIEST = 3, MAGE = 2, WARLOCK = 2, DRUID = 2 },
}
-- The role a made-up member signs up as, by class: { tank chance, healer chance }; the rest is damage.
local ROLE_ODDS = { WARRIOR = { 0.4, 0 }, PALADIN = { 0.15, 0.55 }, DRUID = { 0.2, 0.4 }, PRIEST = { 0, 0.7 },
    SHAMAN = { 0, 0.5 } }
local STATUS_ODDS = { { "signed", 0.72 }, { "tentative", 0.1 }, { "late", 0.08 }, { "absent", 0.1 } }

local function Pick(weights)
    local total = 0
    for _, w in pairs(weights) do total = total + w end
    local roll = math.random() * total
    for k, w in pairs(weights) do
        roll = roll - w
        if roll <= 0 then return k end
    end
    return next(weights)
end

local function List() return IL.sandbox and IL.sandbox.fakes or {} end

-- Roster entries for the made-up members (Core/Roster.lua calls this while a sandbox is on).
IL.Roster.extra = function()
    local out = {}
    for _, f in ipairs(List()) do
        out[#out + 1] = {
            guid = f.guid, name = f.name, rankIndex = f.rank, rankName = IL.Roster.ranks[f.rank] or "", level = 60,
            class = f.class, zone = "", note = "", officerNote = "", online = f.online, offline = f.offline,
        }
    end
    return out
end

local function NewName(taken)
    for _ = 1, 200 do
        local name = FIRST[math.random(#FIRST)] .. LAST[math.random(#LAST)]
        if not taken[name] and not IL.Roster:ByName(name) then return name end
    end
end

function Fakes:Add(n)
    local fakes = IL.sandbox.fakes or {}
    IL.sandbox.fakes = fakes
    local taken = {}
    for _, f in ipairs(fakes) do taken[f.name] = true end
    local classes = CLASSES[UnitFactionGroup("player")] or CLASSES.Alliance
    local lowest = #IL.Roster.ranks -- ranks are 0 (Guild Master) to lowest
    local added = 0
    for _ = 1, n do
        local name = NewName(taken)
        if not name then break end
        taken[name] = true
        -- Mostly the lower ranks; never Guild Master.
        local rank = math.max(1, lowest - (math.random() < 0.75 and 0 or math.random(0, math.max(0, lowest - 1))))
        local online = math.random() < 0.6
        fakes[#fakes + 1] = {
            guid = format("Player-0-F%07X", math.random(0, 0xFFFFFFF)), name = name, class = Pick(classes), rank = rank,
            online = online, offline = not online and math.random(1, 30 * 24) * 3600 or nil,
        }
        added = added + 1
    end
    IL.Roster:Scan()
    IL:Print(format(L["Sandbox: added %d made-up member(s), %d in all."], added, #fakes))
end

function Fakes:Clear()
    local n = #List()
    IL.sandbox.fakes = nil
    IL.Roster:Scan()
    IL:Print(format(L["Sandbox: removed %d made-up member(s)."], n))
end

-- Runs fn with this client acting as the made-up member, so its writes are owned by them.
local function As(guid, fn)
    local me = IL.Roster.me
    IL.Roster.me = guid
    local ok, err = pcall(fn)
    IL.Roster.me = me
    if not ok then IL:Log("sandbox", "made-up member %s: %s", IL.Roster:Name(guid), tostring(err)) end
end

local function SignupRole(f, event)
    for _, team in ipairs(event.d.teams or {}) do
        local main = IL.Teams:Role(team, f.guid)
        if main then return IL.Teams.SIGNUP[main] end
    end
    local odds = ROLE_ODDS[f.class] or { 0, 0 }
    local roll = math.random()
    if roll < odds[1] then return "tank" end
    if roll < odds[1] + odds[2] then return "healer" end
    return "dps"
end

local function Status()
    local roll = math.random()
    for _, s in ipairs(STATUS_ODDS) do
        roll = roll - s[2]
        if roll <= 0 then return s[1] end
    end
    return "signed"
end

-- Epic items from the addon's item list (names starting with a digit are the game's test items).
local function Epics()
    local out = {}
    for name, id, quality in IL.ItemNames:gmatch("([^\t\n]+)\t(%d+)\t(%d)") do
        if quality == "4" and not name:find("^%d") then out[#out + 1] = tonumber(id) end
    end
    return out
end

local function NextRaid()
    for _, e in ipairs(IL.Schedule:Upcoming()) do
        if IL.Schedule:IsOpen(e) then return e end
    end
end

function Fakes:Fill()
    local fakes = List()
    if #fakes == 0 then return IL:Print(L["Sandbox: no made-up members yet. /il sandbox fake <number> adds some."]) end
    local event = NextRaid()
    local signed, lists = 0, 0
    if event then
        for _, f in ipairs(fakes) do
            if not IL.Schedule:Signup(event.id, IL.Roster:Main(f.guid)) then
                As(f.guid, function()
                    if IL.Schedule:SignUp(event.id, Status(), SignupRole(f, event)) then signed = signed + 1 end
                end)
            end
        end
    end
    -- Wishlists for the raid (or the first raid when none is scheduled): known drops first, else epics.
    local raid = event and event.d.raid or IL.RAIDS[1].key
    local pool = {}
    for _, row in ipairs(IL.RaidLoot:Known(raid)) do pool[#pool + 1] = row.id end
    if #pool < 6 then pool = Epics() end
    for _, f in ipairs(fakes) do
        if #IL.Wishlist:Items(f.guid, raid) == 0 and #pool > 0 then
            As(f.guid, function()
                for _ = 1, math.random(3, 6) do
                    IL.Wishlist:Add(f.guid, raid, pool[math.random(#pool)], math.random() < 0.3 or nil)
                end
            end)
            lists = lists + 1
        end
    end
    -- Two LFG posts: one looking for a group, one group needing more, for level 60 dungeons.
    local dungeons = {}
    for _, d in ipairs(IL.DUNGEONS) do
        if d.max and d.max >= 58 and d.size == 5 then dungeons[#dungeons + 1] = d.key end
    end
    if #dungeons > 0 then
        As(fakes[1].guid, function()
            local role = SignupRole(fakes[1], { d = {} })
            IL.Groups:Post({ kind = "lfg", dungeon = dungeons[math.random(#dungeons)], role = role }, 2)
        end)
        if fakes[2] then
            As(fakes[2].guid, function()
                IL.Groups:Post({ kind = "lfm", dungeon = dungeons[math.random(#dungeons)],
                    need = { tank = 0, healer = 1, dps = 2 } }, 2)
            end)
        end
    end
    IL:Print(format(L["Sandbox: %d signup(s) for %s, %d wishlist(s), 2 LFG posts."], signed,
        event and event.d.title or L["no open raid"], lists))
end

-- /il sandbox fake ...: added in front of the sandbox command (Core/Roster.lua), which handles everything else.
local base = IL.commands.sandbox
IL.commands.sandbox = function(arg)
    local sub = (arg or ""):match("^[Ff][Aa][Kk][Ee]%s*(.*)$")
    if not sub then return base(arg) end
    if not IL.sandbox then
        return IL:Print(L["Made-up members only work in a sandbox. /il sandbox <character> starts one."])
    end
    if not IL.ready then return IL:Print(L["Sandbox: enable Iron Ledger in the sandbox first."]) end
    sub = strlower(strtrim(sub))
    if sub == "clear" then return Fakes:Clear() end
    if sub == "fill" then return Fakes:Fill() end
    local n = tonumber(sub)
    if n and n >= 1 and n <= 100 then return Fakes:Add(math.floor(n)) end
    IL:Print(L["/il sandbox fake <number> adds made-up members; fill signs them up for the next raid; clear removes them."])
end
