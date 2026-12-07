--[[
Fakes for the part of the WoW API the addon's logic uses, and a world that runs several simulated clients.

A World holds the clock, timers, the guild roster, raid groups and a message bus. Each Client gets its own global
environment with the addon's non-UI files loaded into it, its own saved data and its own identity. Messages between
clients go through the bus, which stamps the true sender like the game server does.

Each fake follows the signature in the Mainline API annotations.
]]
local World = {}
World.__index = World

local SECRET = setmetatable({}, { __tostring = function() return "<secret>" end })

local function noop() end

function World.new(opts)
    opts = opts or {}
    local w = setmetatable({}, World)
    w.now = opts.now or 1800000000.0
    w.seq = 0
    w.timers = {}
    w.clients = {}
    w.members = {}   -- guild roster rows
    w.ranks = opts.ranks or { "Guild Master", "Officer", "Raider", "Trial", "Alt" }
    w.guildName = opts.guildName or "Test Guild"
    w.errors = {}
    w.latency = 0.05
    w.dropRate = 0
    w.weekAnchor = w.now + 3 * 86400 -- next weekly reset
    w.log = {}
    return w
end

---------------------------------------------------------------------------
-- Clock and timers
---------------------------------------------------------------------------
-- Timers live in a binary heap ordered by (at, seq), so equal times run in the order they were scheduled.
local function Less(a, b)
    if a.at ~= b.at then return a.at < b.at end
    return a.seq < b.seq
end

function World:Schedule(delay, fn, client)
    self.seq = self.seq + 1
    local t = { at = self.now + math.max(delay, 0), seq = self.seq, fn = fn, client = client }
    local h = self.timers
    h[#h + 1] = t
    local i = #h
    while i > 1 do
        local parent = math.floor(i / 2)
        if Less(h[i], h[parent]) then
            h[i], h[parent] = h[parent], h[i]
            i = parent
        else
            break
        end
    end
    return t
end

local function Pop(h)
    local top = h[1]
    local last = table.remove(h)
    if #h > 0 then
        h[1] = last
        local i, n = 1, #h
        while true do
            local l, r, m = i * 2, i * 2 + 1, i
            if l <= n and Less(h[l], h[m]) then m = l end
            if r <= n and Less(h[r], h[m]) then m = r end
            if m == i then break end
            h[i], h[m] = h[m], h[i]
            i = m
        end
    end
    return top
end

function World:Advance(seconds)
    local target = self.now + seconds
    local h = self.timers
    while h[1] and h[1].at <= target do
        local t = Pop(h)
        if not t.cancelled then
            self.now = math.max(self.now, t.at)
            if not (t.client and t.client.offline) then
                local ok, err = xpcall(t.fn, debug.traceback)
                if not ok then self:Error(err) end
            end
        end
    end
    self.now = target
end

-- Moves the clock forward without running the timers in between (they keep their relative order).
function World:Jump(seconds)
    self.now = self.now + seconds
    for _, t in ipairs(self.timers) do t.at = t.at + seconds end
end

function World:Error(err)
    self.errors[#self.errors + 1] = tostring(err)
end

---------------------------------------------------------------------------
-- Guild roster
---------------------------------------------------------------------------
local guidSeq = 0
function World:AddMember(name, rankIndex, class)
    guidSeq = guidSeq + 1
    local m = {
        name = name, rankIndex = rankIndex or 2, class = class or "WARRIOR",
        guid = string.format("Player-1-%08X", guidSeq), online = false, note = "", officerNote = "", level = 60,
    }
    self.members[#self.members + 1] = m
    return m
end

function World:Member(name)
    for _, m in ipairs(self.members) do
        if m.name == name then return m end
    end
end

-- Tells every online client the roster changed.
function World:RosterChanged()
    for _, c in pairs(self.clients) do
        if not c.offline then c:Event("GUILD_ROSTER_UPDATE") end
    end
end

---------------------------------------------------------------------------
-- Message bus
---------------------------------------------------------------------------
function World:Deliver(from, text, channel, target)
    local recipients = {}
    for _, c in pairs(self.clients) do
        -- Clients only hear the prefix they registered (a sandbox uses its own).
        if c ~= from and not c.offline and c.IL.Comm.prefix == from.IL.Comm.prefix then
            if channel == "GUILD" then
                recipients[#recipients + 1] = c
            elseif (channel == "RAID" or channel == "PARTY") and from.raid and c.raid == from.raid then
                recipients[#recipients + 1] = c
            elseif channel == "WHISPER" and c.member.name == target then
                recipients[#recipients + 1] = c
            end
        end
    end
    -- A whisper to a guild member who has logged off (or never logged in): the game tells the sender, once per piece,
    -- with a system line that goes through the chat filters first (client.shown: the lines that got through).
    if channel == "WHISPER" and not recipients[1] then
        self:Schedule(self.latency, function()
            if from.offline then return end
            local line = from.env.ERR_CHAT_PLAYER_NOT_FOUND_S:format(target)
            from:Event("CHAT_MSG_SYSTEM", line)
            for _, fn in ipairs(from.chatFilters.CHAT_MSG_SYSTEM or {}) do
                if fn(nil, "CHAT_MSG_SYSTEM", line) then return end
            end
            from.shown = from.shown or {}
            table.insert(from.shown, line)
        end)
    end
    for _, c in ipairs(recipients) do
        if self.dropRate == 0 or math.random() >= self.dropRate then
            self:Schedule(self.latency, function()
                if c.offline then return end
                -- During lockdown, incoming chat payloads are secret values.
                local payload, sender = text, from.member.name
                if c.locked then payload, sender = SECRET, SECRET end
                c.env.IronLedger.Comm._Receive(payload, channel, sender)
            end)
        end
    end
    self.log[#self.log + 1] = { from = from.member.name, channel = channel, target = target, bytes = #text }
end

---------------------------------------------------------------------------
-- Clients
---------------------------------------------------------------------------
local Client = {}
Client.__index = Client

local ROOT = (debug.getinfo(1, "S").source:match("^@(.*)/tests/") or ".")

local function TocFiles()
    local files = {}
    for line in io.lines(ROOT .. "/IronLedger.toc") do
        line = line:gsub("\r", "")
        if line:match("%.lua$") and not line:match("^#") then
            local path = line:gsub("\\", "/")
            if not path:match("^UI/") and not path:match("^Libs/") then files[#files + 1] = path end
        end
    end
    return files
end

local LIBS = { "Libs/LibStub/LibStub.lua", "Libs/AceSerializer-3.0/AceSerializer-3.0.lua",
    "Libs/LibDeflate/LibDeflate.lua" }

function Client:Event(event, ...)
    local frames = self.eventFrames[event]
    if not frames then return end
    for _, f in ipairs(frames) do
        local fn = f.scripts.OnEvent
        if fn then
            local ok, err = xpcall(fn, debug.traceback, f, event, ...)
            if not ok then self.world:Error(err) end
        end
    end
end

function Client:Load(file, ns)
    local chunk, err = loadfile(ROOT .. "/" .. file)
    if not chunk then error(err) end
    setfenv(chunk, self.env)
    chunk("IronLedger", ns)
end

-- Starts the client: loads the addon, fires the startup events and lets the roster settle.
function Client:Boot()
    self.offline = false
    self.member.online = true
    local ns = {}
    for _, f in ipairs(LIBS) do self:Load(f, ns) end
    for _, f in ipairs(TocFiles()) do self:Load(f, ns) end
    self.IL = self.env.IronLedger
    self.IL.Comm._transport = function(text, channel, target) self.world:Deliver(self, text, channel, target) end
    self:Event("ADDON_LOADED", "IronLedger")
    self:Event("PLAYER_LOGIN")
    self.world:RosterChanged()
    return self
end

-- Logs out: saves data (kept in self.saved) and stops receiving.
function Client:Logout()
    self.saved = self.env.IronLedgerDB
    self.offline = true
    self.member.online = false
    self.world:RosterChanged()
end

-- Logs back in with the saved data, in a fresh environment like a new session.
function Client:Login()
    self:MakeEnv()
    self.env.IronLedgerDB = self.saved
    return self:Boot()
end

function World:Client(name)
    return self.clients[name]
end

local function MakeFrame(client)
    local f = { scripts = {}, shown = true }
    local methods = {
        RegisterEvent = function(self, e)
            client.eventFrames[e] = client.eventFrames[e] or {}
            table.insert(client.eventFrames[e], self)
        end,
        UnregisterEvent = noop,
        SetScript = function(self, name, fn) self.scripts[name] = fn end,
        GetScript = function(self, name) return self.scripts[name] end,
        Show = function(self) self.shown = true end,
        Hide = function(self) self.shown = false end,
        IsShown = function(self) return self.shown end,
    }
    return setmetatable(f, { __index = function(_, k) return methods[k] or noop end })
end

function Client:MakeEnv()
    local w, me, client = self.world, self.member, self
    self.eventFrames = {}
    self.printed = {}
    self.chatFilters = {}
    local env = {}
    local function Timer(delay, fn) return w:Schedule(delay, fn, client) end
    local function Ticker(interval, fn, iterations)
        local ticker = { cancelled = false }
        local count = 0
        local function tick()
            if ticker.cancelled then return end
            count = count + 1
            fn(ticker)
            if not iterations or count < iterations then ticker.timer = Timer(interval, tick) end
        end
        ticker.timer = Timer(interval, tick)
        function ticker:Cancel()
            self.cancelled = true
            if self.timer then self.timer.cancelled = true end
        end
        function ticker:IsCancelled() return self.cancelled end
        return ticker
    end
    -- The client behind a raidN or partyN unit.
    local function UnitClient(unit)
        local r = unit:match("^raid(%d+)$") or unit:match("^party(%d)$")
        return r and client.raid and w:RaidMembers(client.raid)[tonumber(r)] or nil
    end
    local function AuraOf(c, spell)
        local minutes = c.buffs and c.buffs[spell]
        if minutes == nil then return nil end
        if client.aurasSecret then return SECRET end
        return { spellId = spell, expirationTime = minutes == 0 and 0 or w.now + minutes * 60 }
    end
    local api = {
        -- Lua and WoW's Lua aliases
        string = string, table = table, math = math, bit = bit, os = nil, io = nil,
        pairs = pairs, ipairs = ipairs, next = next, select = select, type = type, tostring = tostring,
        tonumber = tonumber, unpack = unpack, pcall = pcall, xpcall = xpcall, error = error, assert = assert,
        setmetatable = setmetatable, getmetatable = getmetatable, rawget = rawget, rawset = rawset,
        rawequal = rawequal, loadstring = loadstring,
        strtrim = function(s, chars)
            chars = chars and ("[" .. chars:gsub("%p", "%%%0") .. "]") or "%s"
            return (s:gsub("^" .. chars .. "+", ""):gsub(chars .. "+$", ""))
        end,
        strsplit = function(sep, s, limit)
            local out, pos = {}, 1
            while true do
                if limit and #out == limit - 1 then break end
                local a, b = s:find(sep, pos, true)
                if not a then break end
                out[#out + 1] = s:sub(pos, a - 1)
                pos = b + 1
            end
            out[#out + 1] = s:sub(pos)
            return unpack(out)
        end,
        strjoin = function(sep, ...) return table.concat({ ... }, sep) end,
        strlower = string.lower, strupper = string.upper, strfind = string.find, strsub = string.sub,
        strlen = string.len, strmatch = string.match, strrep = string.rep, strbyte = string.byte,
        strchar = string.char, gsub = string.gsub, format = string.format, gmatch = string.gmatch,
        tinsert = table.insert, tremove = table.remove, sort = table.sort,
        wipe = function(t) for k in pairs(t) do t[k] = nil end return t end,
        floor = math.floor, ceil = math.ceil, max = math.max, min = math.min, abs = math.abs,
        random = math.random, mod = math.fmod,
        time = function(t) if t then return os.time(t) end return math.floor(w.now) end,
        date = function(fmt, t) return os.date(fmt, t or math.floor(w.now)) end,
        print = function(...)
            local parts = {}
            for i = 1, select("#", ...) do parts[#parts + 1] = tostring((select(i, ...))) end
            client.printed[#client.printed + 1] = table.concat(parts, " ")
            if os.getenv("SIM_VERBOSE") then print("[" .. me.name .. "] " .. table.concat(parts, " ")) end
        end,
        geterrorhandler = function()
            return function(err) w:Error(debug.traceback(tostring(err), 2)) end
        end,
        issecretvalue = function(v) return v == SECRET end,
        SlashCmdList = {},
        RAID_CLASS_COLORS = {},
        Enum = { AddOnRestrictionType = { Combat = 0, Encounter = 1 }, LootMethod = { Masterlooter = 2 },
            ItemClass = { Consumable = 0 },
            TooltipDataType = { Item = 0 } },
        TooltipDataProcessor = { AddTooltipPostCall = noop },

        -- Frames and timers
        CreateFrame = function() return MakeFrame(client) end,
        C_Timer = { After = Timer, NewTicker = Ticker, NewTimer = function(d, fn) return Ticker(d, fn, 1) end },
        GetServerTime = function() return math.floor(w.now) end,
        GetTime = function() return w.now end,
        C_DateAndTime = {
            GetSecondsUntilWeeklyReset = function()
                local week = 7 * 86400
                return (w.weekAnchor - w.now) % week
            end,
            GetCurrentCalendarTime = function()
                local t = os.date("*t", math.floor(w.now))
                return { year = t.year, month = t.month, monthDay = t.day, hour = t.hour, minute = t.min,
                    weekday = t.wday }
            end,
        },
        -- client.version: the addon version this client reports ("test", which is no version, when not set).
        C_AddOns = { GetAddOnMetadata = function(_, field)
            return field == "Version" and client.version or "test"
        end },
        -- Plain addon messages (not the addon's own comm, which the tests replace): delivered to every online
        -- client as CHAT_MSG_ADDON, the sender included, as the game does.
        C_ChatInfo = { InChatMessagingLockdown = function() return client.locked == true end,
            RegisterAddonMessagePrefix = noop,
            SendAddonMessage = function(prefix, text, channel)
                w:Schedule(0.1, function()
                    for _, other in pairs(w.clients) do
                        if not other.offline and (channel == "GUILD" or other.raid == client.raid) then
                            other:Event("CHAT_MSG_ADDON", prefix, text, channel, me.name)
                        end
                    end
                end, client)
            end,
            SendChatMessage = function(text, channel) client.chat = client.chat or {}; table.insert(client.chat, text) end },
        C_RestrictedActions = { IsAddOnRestrictionActive = function() return client.locked == true end },
        InCombatLockdown = function() return client.combat == true end,

        -- Guild
        IsInGuild = function() return true end,
        GetGuildInfo = function() return w.guildName, w.ranks[me.rankIndex + 1], me.rankIndex, nil end,
        GetNumGuildMembers = function()
            local online = 0
            for _, m in ipairs(w.members) do if m.online then online = online + 1 end end
            return #w.members, online
        end,
        GetGuildRosterInfo = function(i)
            local m = w.members[i]
            if not m then return nil end
            return m.name, w.ranks[m.rankIndex + 1], m.rankIndex, m.level, m.class, "Zone", m.note,
                m.officerNote, m.online, 0, m.class, 0, 0, false, false, 4, m.guid
        end,
        GuildControlGetNumRanks = function() return #w.ranks end,
        GetGuildRosterShowOffline = function() return true end,
        SetGuildRosterShowOffline = function() end,
        GuildControlGetRankName = function(i) return w.ranks[i] end,
        C_GuildInfo = { GuildRoster = function() w:Schedule(0.1, function() client:Event("GUILD_ROSTER_UPDATE") end, client) end },
        CanEditPublicNote = function() return me.rankIndex <= 1 end,
        GuildRosterSetPublicNote = function(i, note)
            w.members[i].note = note
            w:RosterChanged()
        end,

        -- Player and group
        -- Boss frames: client.bosses = { { guid, name } }. Group units: the raid's members in order.
        UnitGUID = function(unit)
            if unit == "player" then return me.guid end
            local b = unit:match("^boss(%d)$")
            if b then return client.bosses and client.bosses[tonumber(b)] and client.bosses[tonumber(b)].guid end
            local r = unit:match("^raid(%d+)$") or unit:match("^party(%d)$")
            if r and client.raid then
                local m = w:RaidMembers(client.raid)[tonumber(r)]
                return m and m.member.guid
            end
        end,
        UnitName = function(unit)
            if unit == "player" then return me.name end
            local b = unit:match("^boss(%d)$")
            if b then return client.bosses and client.bosses[tonumber(b)] and client.bosses[tonumber(b)].name end
            local other = UnitClient(unit)
            return other and other.member.name
        end,
        UnitClass = function(unit)
            if unit == "player" then return me.class, me.class end
            local other = UnitClient(unit)
            if other then return other.member.class, other.member.class end
        end,
        UnitFactionGroup = function(unit) if unit == "player" then return "Alliance", "Alliance" end end,
        -- The loot window: client.loot = { { link = "item:1", quality = 4 } }; client.instanceName for GetInstanceInfo.
        GetNumLootItems = function() return #(client.loot or {}) end,
        GetLootSlotInfo = function(i) local l = client.loot[i]; return nil, l.link, 1, nil, l.quality end,
        GetLootSlotLink = function(i) return client.loot[i].link end,
        GetLootSourceInfo = function(i) return client.loot[i].src, 1 end,
        GetInstanceInfo = function() return client.instanceName end,
        -- The group loot history: client.lootHistory[encounterID][lootListID] = itemLink.
        C_LootHistory = { GetSortedInfoForDrop = function(enc, list)
            local link = client.lootHistory and client.lootHistory[enc] and client.lootHistory[enc][list]
            return link and { itemHyperlink = link }
        end },
        IsInRaid = function() return client.raid ~= nil end,
        IsInGroup = function() return client.raid ~= nil end,
        IsInInstance = function()
            return client.inInstance == true, client.inInstance and (client.instanceType or "raid") or "none"
        end,
        GetNumGroupMembers = function()
            if not client.raid then return 0 end
            return #w:RaidMembers(client.raid)
        end,
        GetRaidRosterInfo = function(i)
            local c = w:RaidMembers(client.raid)[i]
            if not c then return nil end
            local m = c.member
            return m.name, c.raidRank or 0, 1, m.level, m.class, m.class, "Zone", not c.offline, false,
                nil, c.isML or false, c.role or "DAMAGER"
        end,
        UnitIsConnected = function(unit)
            if unit == "player" then return true end
            local r = unit:match("^raid(%d+)$") or unit:match("^party(%d)$")
            local c = r and client.raid and w:RaidMembers(client.raid)[tonumber(r)]
            return c ~= nil and c ~= false and not c.offline
        end,
        UnitIsGroupLeader = function(unit) return unit == "player" and client.raidRank == 2 end,
        UnitIsGroupAssistant = function(unit) return unit == "player" and client.raidRank == 1 end,
        -- The role set in the group: a client's role ("TANK", "HEALER", "DAMAGER"), "NONE" when not set; a client
        -- with mainTank = true is marked Main Tank.
        UnitGroupRolesAssigned = function(unit)
            local other = unit == "player" and client or UnitClient(unit)
            return other and other.role or "NONE"
        end,
        GetPartyAssignment = function(kind, unit)
            local other = unit == "player" and client or UnitClient(unit)
            return kind == "MAINTANK" and other ~= nil and other.mainTank == true
        end,
        UnitIsUnit = function(a, b) return a == b end,

        -- Items: every item is a level-60 helm unless a test says otherwise.
        C_Item = {
            GetItemInfoInstant = function(link)
                local id = tonumber(link) or tonumber(tostring(link):match("item:(%d+)"))
                -- w.itemClass = { [itemID] = { classID, subClassID } } for items that aren't armor.
                local class = w.itemClass and w.itemClass[id]
                if class then return id, "Consumable", "", "", 0, class[1], class[2] end
                return id, "Armor", "Plate", (w.equipLoc and w.equipLoc[id]) or "INVTYPE_HEAD", 0, 4, 4
            end,
            GetDetailedItemLevelInfo = function(link) return (w.itemLevel and w.itemLevel[link]) or 60 end,
            GetItemInfo = function(id) return nil end,
            GetItemNameByID = function(id) return nil end,
            GetItemCount = function(id) return (client.items and client.items[id]) or 0 end,
            -- w.itemSpells = { [itemID] = spellID }: the spell an item's use casts.
            GetItemSpell = function(id)
                local spell = w.itemSpells and w.itemSpells[id]
                if spell then return "Spell " .. spell, spell end
            end,
        },
        C_QuestLog = { IsQuestFlaggedCompleted = function(id) return client.quests and client.quests[id] or false end },
        -- Buffs: client.buffs = { [spellID] = minutes left (0 = no timer) }. client.aurasSecret makes them secret, as in
        -- an encounter. A raid member is out of sight when their client has hidden = true.
        C_UnitAuras = {
            GetAuraDataByIndex = function(unit, i)
                if unit ~= "player" then return nil end
                local ids = {}
                for id in pairs(client.buffs or {}) do ids[#ids + 1] = id end
                table.sort(ids)
                return ids[i] and { spellId = ids[i], name = "Buff " .. ids[i], icon = 1 } or nil
            end,
            GetPlayerAuraBySpellID = function(spell) return AuraOf(client, spell) end,
            GetUnitAuraBySpellID = function(unit, spell)
                if unit == "player" then return AuraOf(client, spell) end
                local other = UnitClient(unit)
                if not other or other.hidden then return nil end
                if client.aurasSecret then return SECRET end
                return AuraOf(other, spell)
            end,
        },
        C_Secrets = {
            ShouldAurasBeSecret = function() return client.aurasSecret == true end,
            GetSpellAuraSecrecy = function() return 0 end,
        },
        UnitIsVisible = function(unit)
            if unit == "player" then return true end
            local other = UnitClient(unit)
            return other ~= nil and not other.hidden
        end,
        -- client.weaponBuff = minutes left on the main hand's oil or stone.
        GetWeaponEnchantInfo = function()
            if client.weaponBuff then return true, client.weaponBuff * 60000, 0, 1 end
            return false, 0, 0, 0
        end,
        -- Talents: client.trees = { { id, name, spent } }, the groups of the class's one trait tree.
        C_ClassTalents = { GetActiveConfigID = function() return client.trees and 1 or nil end },
        C_Traits = {
            GetConfigInfo = function() return { treeIDs = { 1 } } end,
            GetGroupDisplayInfoByTreeID = function()
                local out = {}
                for _, t in ipairs(client.trees or {}) do out[#out + 1] = { groupID = t.id, displayName = t.name } end
                return out
            end,
            GetGroupCurrencyInfo = function()
                local out = {}
                for _, t in ipairs(client.trees or {}) do
                    out[#out + 1] = { traitNodeGroupID = t.id, currencyInfos = { { spent = t.spent } } }
                end
                return out
            end,
        },
        -- Bags: client.items = { [itemID] = count }, all in bag 0.
        C_Container = {
            GetContainerNumSlots = function(bag) return bag == 0 and 40 or 0 end,
            GetContainerItemID = function(_, slot)
                local ids = {}
                for id in pairs(client.items or {}) do ids[#ids + 1] = id end
                table.sort(ids)
                return ids[slot]
            end,
        },
        GetCursorInfo = function() if client.cursorItem then return "item", client.cursorItem, "item:" .. client.cursorItem end end,
        ClearCursor = function() client.cursorItem = nil end,
        GetInventoryItemDurability = function() return nil end,
        GetInventoryItemLink = function(_, slot) return client.equipped and client.equipped[slot] end,
        C_PartyInfo = { GetLootMethod = function() return 0 end, DoCountdown = function() end },
        C_Spell = { GetSpellName = function(id) return "Recipe " .. id end },

        -- Mailbox: client.inbox = { { sender, money, cod, daysLeft, items } }
        GetInboxNumItems = function() return #(client.inbox or {}) end,
        GetInboxHeaderInfo = function(i)
            local m = (client.inbox or {})[i]
            if not m then return nil end
            return nil, nil, m.sender, "", m.money, m.cod or 0, m.daysLeft or 29.95, m.items
        end,
        TakeInboxMoney = function(i)
            table.remove(client.inbox, i)
            w:Schedule(0.2, function() client:Event("MAIL_INBOX_UPDATE") end, client)
        end,
        -- Sending: the gold leaves client.money and the mail is kept in client.sent = { { to, money, subject } }.
        GetMoney = function() return client.money or 0 end,
        GetSendMailPrice = function() return 30 end,
        SetSendMailMoney = function(copper) client.sendMoney = copper end,
        SendMail = function(to, subject, body)
            local money = client.sendMoney or 0
            client.sendMoney = nil
            client.money = (client.money or 0) - money - 30
            client.sent = client.sent or {}
            table.insert(client.sent, { to = to, money = money, subject = subject, body = body })
            w:Schedule(0.2, function() client:Event("MAIL_SEND_SUCCESS") end, client)
        end,
        RandomRoll = function(low, high)
            local n = w.nextRoll or math.random(low, high)
            w:Schedule(0.2, function()
                client:Event("CHAT_MSG_SYSTEM", ("%s rolls %d (%d-%d)"):format(me.name, n, low, high))
            end, client)
        end,
        C_ChatInfo_SendChatMessage = noop,
        NUM_BAG_SLOTS = 4,
        RANDOM_ROLL_RESULT = "%s rolls %d (%d-%d)",
        ERR_CHAT_PLAYER_NOT_FOUND_S = "No player named '%s' is currently playing.",
        ChatFrameUtil = { AddMessageEventFilter = function(event, fn)
            client.chatFilters[event] = client.chatFilters[event] or {}
            table.insert(client.chatFilters[event], fn)
        end },
    }
    for k, v in pairs(self.extraApi or {}) do api[k] = v end
    env._G = env
    setmetatable(env, { __index = api })
    self.env = env
    self.api = api
end

function World:RaidMembers(raidId)
    local out = {}
    for _, c in pairs(self.clients) do
        if c.raid == raidId then out[#out + 1] = c end
    end
    table.sort(out, function(a, b) return a.member.name < b.member.name end)
    return out
end

-- Adds a guild member with a client. opts: rank, class, boot (default true).
function World:AddClient(name, opts)
    opts = opts or {}
    local m = self:AddMember(name, opts.rank, opts.class)
    local c = setmetatable({ world = self, member = m, offline = true }, Client)
    self.clients[name] = c
    c:MakeEnv()
    if opts.boot ~= false then c:Boot() end
    return c
end

-- Convenience: a guild with a Guild Master who has enabled the addon, n other clients, settled.
function World:Guild(n, opts)
    opts = opts or {}
    local gm = self:AddClient("Kaelith", { rank = 0 })
    self:Advance(2)
    gm.IL.Sync:EnableGuild()
    local list = { gm }
    for i = 1, n do
        list[#list + 1] = self:AddClient(opts.names and opts.names[i] or ("Member" .. i),
            { rank = opts.ranks and opts.ranks[i] or 2 })
    end
    self:Advance(opts.settle or 60)
    return list
end

World.SECRET = SECRET
return World
