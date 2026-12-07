--[[
Loot council sessions over the network (docs/BUILD-PLAN.md section 6).

One host (the Master Looter's client) holds the only authoritative copy of a session and runs Session.lua on it.
Everyone else sends requests to the host and shows what it sends back. Votes, tallies and candidate tables go by
whisper to the item's seated voters only; raiders see their own response and the result.

Seat holders must be in the group to vote. Substitutes may vote from outside it unless lcSubsInRaid is on: a seated
voter outside the group gets the session's items with their seat and from then on everything the raid channel
carries, by whisper (s.remote).

Who may host: lc.ml holders for any team, and a team's Master Looter for that team (Modules/Teams.lua); Council:CanHost.
The host journals the session in local state, so it survives /reload. Others in the raid who may host the session's
team are standbys: they receive a snapshot after each change and can take over if the host leaves.

Test mode (/il lctest) runs the same engine with simulated raiders and writes nothing to synced data.
]]
local _, IL = ...
local L = IL.L
local Council = IL:NewModule("LootCouncil")
local S = IL.LCSession
local Settings = IL.Settings

local state      -- IL.DB:State("LootCouncil"): session (host), view (client), standby (snapshot), mine
local ticker
local snapQueued

Council.columns = {}
Council.REASONS = {
    L["Largest Upgrade"], L["Best in Slot"], L["Progression Need"], L["Fewer Recent Awards"],
    L["Attendance and Reliability"], L["Only Interested Candidate"], L["Final Authority Decision"],
}

---------------------------------------------------------------------------
-- Settings
---------------------------------------------------------------------------
local G = L["Loot Council"]
Settings:Register("lcResponseTime", { default = 60, type = "number", min = 15, max = 300, group = G,
    capability = "lc.configure", label = L["Seconds raiders have to respond"] })
Settings:Register("lcThreshold", { default = 3, type = "number", min = 1, max = 9, group = G,
    capability = "lc.configure", label = L["Votes needed to win"] })
Settings:Register("lcRoundLimit", { default = 2, type = "number", min = 1, max = 5, group = G,
    capability = "lc.configure", label = L["Vote rounds before escalation is possible"] })
Settings:Register("lcQuality", { default = 3, type = "choice", group = G, capability = "lc.configure",
    label = L["Lowest item quality that goes to council"],
    choices = { { 2, L["Uncommon"] }, { 3, L["Rare"] }, { 4, L["Epic"] }, { 5, L["Legendary"] } } })
Settings:Register("lcSubsInRaid", { default = false, type = "boolean", group = G, capability = "lc.configure",
    label = L["Substitutes must be in the raid"] })
Settings:Register("lcLateResponses", { default = true, type = "boolean", group = G, capability = "lc.configure",
    label = L["Accept late responses during voting"] })
Settings:Register("lcTooFewVoters", { default = "hold", type = "choice", group = G, capability = "lc.configure",
    label = L["When fewer voters than needed are available"],
    choices = { { "hold", L["Hold the Item and Escalate"] }, { "majority", L["Majority of Those Voting Wins"] },
        { "roll", L["Roll Among Top Candidates"] } } })
Settings:Register("lcVoteVisibility", { default = "council", type = "choice", group = G,
    capability = "lc.configure", label = L["Who can see individual votes afterwards"],
    choices = { { "council", L["Council Members and Officers"] }, { "nobody", L["Nobody (Not Recorded)"] },
        { "guild", L["Whole Guild"] } } })

---------------------------------------------------------------------------
-- Helpers
---------------------------------------------------------------------------
local function Me() return IL.Roster.me end

-- Online guild members in the group: the raid, or a party (the raid roster functions return nothing in a party).
-- Whether guid may host a session for the team: lc.ml, or being that team's Master Looter.
function Council:CanHost(guid, teamId)
    return IL.Perm:Has(guid, "lc.ml") or IL.Teams:Loots(teamId, guid)
end

function Council:RaidGuids()
    local out = {}
    if IsInRaid() then
        for i = 1, GetNumGroupMembers() do
            -- By GUID: the game gives group members' first names only, which can't be looked up in the roster.
            local unit = "raid" .. i
            local guid = UnitGUID(unit)
            if guid and not issecretvalue(guid) and UnitIsConnected(unit) and IL.Roster:Get(guid) then out[#out + 1] = guid end
        end
    elseif IsInGroup() then
        for _, unit in ipairs({ "player", "party1", "party2", "party3", "party4" }) do
            local guid = UnitGUID(unit)
            if guid and UnitIsConnected(unit) and IL.Roster:Get(guid) then out[#out + 1] = guid end
        end
    end
    return out
end

function Council:InRaid(guid)
    if guid == Me() then return IsInGroup() end
    return IL.Util.Contains(Council:RaidGuids(), guid)
end

local function IsAltChar(guid)
    return IL.Roster:IsAlt(guid) or IL.Perm:RankFlag(guid, "alt")
end

local function Session() return state and state.session end
local function View() return state and state.view end

-- Online with a working addon (heard from recently).
local function Available(guid)
    local s = Session()
    if s and s.test then return true end
    if guid == Me() then return true end
    local peer = IL.Comm.peers[guid]
    return IL.Roster:IsOnline(guid) and peer ~= nil and GetTime() - peer.lastHeard <= 900
end

-- Whether guid can take a seat of this kind ("holder" or "sub"): available, and in the group for a seat holder, or
-- for a substitute when lcSubsInRaid is on.
local function SeatAvailable(guid, kind)
    if not Available(guid) then return false end
    if kind == "holder" or Settings:Get("lcSubsInRaid") then return Council:InRaid(guid) end
    return true
end

-- When each substitute last served, from the loot records.
local function LastServed()
    local out = {}
    IL.Sync:Each("loot", function(rec)
        for guid, kind in pairs(rec.d.seats or {}) do
            if kind == "sub" then out[guid] = math.max(out[guid] or 0, rec.d.ts or 0) end
        end
    end)
    return out
end

---------------------------------------------------------------------------
-- Delivery. The host is also a raider (and maybe a voter), so messages to oneself are handled locally; in test
-- mode every other participant is a simulated raider.
---------------------------------------------------------------------------
local clientHandlers, hostHandlers = {}, {}
local Bot -- forward

local function ToPlayer(guid, msgType, p)
    local s = Session()
    if guid == Me() then return clientHandlers[msgType](p, Me()) end
    if s and s.test then return Bot(guid, msgType, p) end
    IL.Comm:Whisper(guid, msgType, p, "ALERT")
end

local function ToRaid(msgType, p)
    local s = Session()
    clientHandlers[msgType](p, Me())
    if s and s.test then
        for guid in pairs(s.eligible) do
            if guid ~= Me() then Bot(guid, msgType, p) end
        end
        return
    end
    IL.Comm:Raid(msgType, p, "ALERT")
    for guid in pairs(s and s.remote or {}) do IL.Comm:Whisper(guid, msgType, p, "ALERT") end
end

local function ToHost(msgType, p)
    local v = View()
    if not v then return end
    if v.host == Me() then return hostHandlers[msgType](p, Me()) end
    IL.Comm:Whisper(v.host, msgType, p, "ALERT")
end

---------------------------------------------------------------------------
-- Host
---------------------------------------------------------------------------
local function Changed()
    IL:Changed("lc")
    local s = Session()
    if not s or s.test or snapQueued then return end
    snapQueued = true
    C_Timer.After(3, function()
        snapQueued = false
        s = Session()
        if not s then return end
        for _, guid in ipairs(Council:RaidGuids()) do
            if guid ~= Me() and Council:CanHost(guid, s.teamId) then
                IL.Comm:Whisper(guid, "LC_SNAP", { s = s }, "BULK")
            end
        end
    end)
end

local function Context(s)
    if s.test then
        return { holders = s.testCtx.holders, subs = s.testCtx.subs, available = function() return true end }
    end
    return { holders = IL.Teams:Seats(s.teamId), subs = IL.Teams:Substitutes(s.teamId), available = SeatAvailable }
end

local function StatePayload(s, item)
    return { sid = s.id, n = item.n, state = item.state, left = item.left, winner = item.winner,
        cat = item.winner and item.responses[item.winner] and item.responses[item.winner].cat or nil,
        paused = s.paused or nil }
end

local function SendState(s, item)
    ToRaid("LC_STATE", StatePayload(s, item))
end

-- A voter or Final Authority outside the group has no view of the session: the first message to them also carries the
-- session's items and states (p.items), and they join s.remote. Returns p.
local function AddRemote(s, guid, p)
    if s.test or s.remote[guid] or guid == Me() or Council:InRaid(guid) then return p end
    s.remote[guid] = true
    p.team, p.boss, p.items = s.teamId, s.boss, {}
    for i, it in ipairs(s.items) do p.items[i] = { link = it.link, state = it.state, winner = it.winner } end
    return p
end

-- Tells a seated voter their role for an item.
local function SendSeat(s, item, guid, role)
    ToPlayer(guid, "LC_SEAT", AddRemote(s, guid, { sid = s.id, n = item.n, role = role }))
end

-- The candidate table for an item, to its voters and the host.
local function SendCandidates(s, item)
    local cands = {}
    for _, guid in ipairs(S.Candidates(item)) do
        local r = item.responses[guid]
        cands[#cands + 1] = { guid = guid, choice = r.choice, cat = r.cat, bis = r.bis, note = r.note, eq = r.eq,
            late = r.late }
    end
    local p = {
        sid = s.id, n = item.n, round = item.round, cands = cands, voters = S.Voters(item),
        votes = item.votes[item.round], state = item.state, deadlock = item.deadlock, tooFew = item.tooFew,
        majority = item.majority, threshold = Settings:Get("lcThreshold"), winner = item.winner,
        history = item.history, seats = item.seats, recused = item.recused,
    }
    local sent = {}
    for _, guid in ipairs(p.voters) do
        sent[guid] = true
        ToPlayer(guid, "LC_CANDS", p)
    end
    if not sent[Me()] then clientHandlers.LC_CANDS(p, Me()) end
end

local function EndResponses(s, item)
    local ctx = Context(s)
    local voters = S.Seat(s, item.n, ctx)
    if #S.Candidates(item) == 0 then
        item.state = "unwanted"
        SendState(s, item)
        return Changed()
    end
    if voters < Settings:Get("lcThreshold") then
        local mode = Settings:Get("lcTooFewVoters")
        if mode == "majority" and voters > 0 then item.majority = true else item.tooFew = true end
    end
    for guid in pairs(item.seats) do SendSeat(s, item, guid, item.recused[guid] and "recused" or "voter") end
    SendState(s, item)
    SendCandidates(s, item)
    Changed()
end

local function AllResponded(s, item)
    for guid in pairs(s.eligible) do
        if not item.responses[guid] then return false end
    end
    return true
end

local function Tick()
    local s = Session()
    if not s then return end
    local locked = not s.test and IL.Comm.Locked()
    if locked ~= (s.paused or false) then
        s.paused = locked or nil
        for _, item in ipairs(s.items) do SendState(s, item) end
    end
    if locked then return end
    for _, item in ipairs(s.items) do
        if item.state == "responding" then
            item.left = item.left - 1
            if item.left <= 0 or AllResponded(s, item) then
                item.left = 0
                EndResponses(s, item)
            elseif item.left % 10 == 0 then
                SendState(s, item)
            end
        end
    end
end

local function StartTicker()
    if ticker then ticker:Cancel() end
    ticker = C_Timer.NewTicker(1, Tick)
end

-- Starts a session for a list of item links. opts: teamId, boss, eligible (list), test.
function Council:Start(links, opts)
    local me = Me()
    local id = (opts.test and "test:" or "") .. IL.Sync:NewId()
    local s = S.New(id, me, opts.teamId, opts.boss, opts.eligible, links, {
        responseTime = Settings:Get("lcResponseTime"), lastServed = opts.test and {} or LastServed(), test = opts.test,
    })
    s.testCtx = opts.testCtx
    state.session = s
    ToRaid("LC_OPEN", { sid = s.id, host = me, team = s.teamId, boss = s.boss, items = links,
        left = Settings:Get("lcResponseTime"), eligible = opts.eligible, test = opts.test, started = s.started })
    StartTicker()
    Changed()
    return s
end

function Council:CloseRound(n)
    local s = Session()
    local item = s and s.items[n]
    if not item or item.state ~= "voting" then return end
    S.CloseRound(s, n, Settings:Get("lcThreshold"), Settings:Get("lcRoundLimit"), item.majority)
    SendState(s, item)
    SendCandidates(s, item)
    Changed()
end

-- Final Authority, then deputy, then hold. Someone interested in the item can't decide it.
function Council:Escalate(n, explanation)
    local s = Session()
    local item = s and s.items[n]
    if not item then return end
    if item.state == "held" then item.state = "voting" end
    if not S.CanEscalate(item) then return end
    local target
    for _, role in ipairs({ "finalAuthority", "deputy" }) do
        local holders = s.test and s.testCtx.authority and { s.testCtx.authority } or IL.Perm:Holders(role)
        for _, guid in ipairs(holders) do
            if not target and Available(guid) and not S.Interested(item, guid) then target = guid end
        end
        if target then break end
    end
    if not target then
        S.Hold(s, n)
        SendState(s, item)
        Changed()
        return false
    end
    S.Escalate(s, n, target)
    item.explanation = explanation
    local cands = {}
    for _, guid in ipairs(S.Candidates(item)) do
        local r = item.responses[guid]
        cands[#cands + 1] = { guid = guid, choice = r.choice, cat = r.cat, bis = r.bis, note = r.note, eq = r.eq }
    end
    local p = AddRemote(s, target, { sid = s.id, n = n, link = item.link, cands = cands, votes = item.votes,
        explanation = explanation })
    p.team, p.boss = s.teamId, s.boss
    ToPlayer(target, "LC_ESC", p)
    SendState(s, item)
    SendCandidates(s, item)
    Changed()
    return true
end

-- Fallback: /roll among the candidates tied for most votes (or all candidates).
function Council:RollFallback(n)
    local s = Session()
    local item = s and s.items[n]
    if not item or (item.state ~= "held" and not item.tooFew and not item.deadlock) then return end
    local cands = S.TopCandidates(item)
    if #cands == 0 then return end
    local function decide(result)
        local winner = cands[result]
        if item.state ~= "voting" and item.state ~= "held" then return end
        S.Decide(s, n, winner, "roll", format(L["Rolled %d of %d"], result, #cands))
        SendState(s, item)
        SendCandidates(s, item)
        Changed()
    end
    if s.test or #cands == 1 then return decide(math.random(#cands)) end
    IL.Util.Roll(#cands, decide)
end

function Council:Award(n, reason)
    local s = Session()
    local item = s and s.items[n]
    if not item or not S.Award(s, n, reason) then return false end
    local r = item.responses[item.winner]
    if not s.test then
        local id = s.id .. ":" .. n .. ":" .. (#item.history + 1)
        IL.Sync:Put("loot", id, {
            item = item.link, itemID = IL.Util.ItemID(item.link), winner = item.winner,
            main = IL.Roster:Main(item.winner), choice = r.choice, cat = r.cat, bis = r.bis, reason = reason,
            decidedBy = item.decidedBy, authority = item.authority, authorityReason = item.authorityReason,
            team = s.teamId, boss = s.boss, ts = GetServerTime(), seats = item.seats, recused = item.recused,
            replaced = item.replaced, rounds = item.round, escalated = item.authority and true or nil,
            reopened = #item.history > 0 and item.history or nil, sid = s.id, n = n,
        })
        if Settings:Get("lcVoteVisibility") ~= "nobody" then
            IL.Sync:Put("lootVotes", id, { votes = item.votes, team = s.teamId })
        end
        item.recordId = id
    end
    ToRaid("LC_RESULT", { sid = s.id, n = n, winner = item.winner, cat = r.cat, link = item.link })
    SendState(s, item)
    if not s.test and IL.MasterLoot then IL.MasterLoot:Hand(item) end
    Changed()
    return true
end

function Council:Reopen(n)
    local s = Session()
    local item = s and s.items[n]
    if not item then return end
    local recordId = item.recordId
    if not S.Reopen(s, n) then return end
    if recordId then
        local rec = IL.Sync:Get("loot", recordId)
        if rec then
            local d = IL.Util.Copy(rec.d)
            d.declined = true
            IL.Sync:Put("loot", recordId, d)
        end
        item.recordId = nil
    end
    SendState(s, item)
    SendCandidates(s, item)
    Changed()
end

function Council:EndSession()
    local s = Session()
    if not s then return end
    ToRaid("LC_CLOSE", { sid = s.id })
    if ticker then ticker:Cancel() end
    ticker = nil
    state.session = nil
    Changed()
end

-- After a reload or takeover: announce again and ask clients to resend what the host may lack.
function Council:Resume()
    local s = Session()
    if not s then return end
    local links = {}
    for i, item in ipairs(s.items) do links[i] = item.link end
    local eligible = {}
    for guid in pairs(s.eligible) do eligible[#eligible + 1] = guid end
    ToRaid("LC_OPEN", { sid = s.id, host = Me(), team = s.teamId, boss = s.boss, items = links, eligible = eligible,
        test = s.test, started = s.started })
    for _, item in ipairs(s.items) do
        SendState(s, item)
        if item.state ~= "responding" then SendCandidates(s, item) end
    end
    ToRaid("LC_RESYNC", { sid = s.id })
    StartTicker()
    Changed()
end

hostHandlers.LC_RESP = function(p, sender)
    local s = Session()
    if not s or p.sid ~= s.id then return end
    local item = s.items[p.n]
    local result = item and S.Respond(s, p.n, sender, p, IsAltChar(sender), Settings:Get("lcLateResponses"))
    if not result then return end
    ToPlayer(sender, "LC_GOT", { sid = s.id, n = p.n, choice = p.choice })
    if result == "late" then
        if item.seats[sender] and not item.recused[sender] and p.choice ~= "pass" then
            S.Recuse(s, p.n, sender)
            SendSeat(s, item, sender, "recused")
            local sub = S.SeatOne(s, p.n, Context(s))
            if sub then SendSeat(s, item, sub, "voter") end
        end
        SendCandidates(s, item)
    end
    Changed()
end

hostHandlers.LC_VOTE = function(p, sender)
    local s = Session()
    if not s or p.sid ~= s.id then return end
    local item = s.items[p.n]
    if not item or p.round ~= item.round then return end
    local all = S.Vote(s, p.n, sender, p.cand)
    if all == nil then return end
    SendCandidates(s, item)
    if all then Council:CloseRound(p.n) end
    Changed()
end

hostHandlers.LC_DECIDE = function(p, sender)
    local s = Session()
    if not s or p.sid ~= s.id then return end
    local item = s.items[p.n]
    if not item or not S.Decide(s, p.n, p.winner, "authority", p.reason, sender) then return end
    SendState(s, item)
    SendCandidates(s, item)
    Changed()
end

---------------------------------------------------------------------------
-- Clients
---------------------------------------------------------------------------
local function ViewItem(p)
    local v = View()
    if not v or p.sid ~= v.sid then return nil end
    return v.items[p.n]
end

local function FromHost(sender, p)
    local v = View()
    return v ~= nil and p.sid == v.sid and sender == v.host
end

clientHandlers.LC_OPEN = function(p, sender)
    if sender ~= Me() and not p.test then
        if not Council:CanHost(sender, p.team) or not Council:InRaid(sender) then return end
    end
    if type(p.items) ~= "table" then return end
    local v = View()
    if v and v.sid == p.sid then
        v.host = sender
    else
        v = { sid = p.sid, host = sender, team = p.team, boss = p.boss, test = p.test, items = {}, eligible = {},
            started = p.started }
        for n, link in ipairs(p.items) do
            v.items[n] = { n = n, link = link, state = "responding", left = p.left, leftAt = GetTime() }
        end
        state.view = v
    end
    for _, guid in ipairs(p.eligible or {}) do v.eligible[guid] = true end
    IL:Fire("LC_OPEN", v)
    IL:Changed("lc")
end

clientHandlers.LC_STATE = function(p, sender)
    if not FromHost(sender, p) then return end
    local item = ViewItem(p)
    if not item then return end
    item.state, item.left, item.leftAt, item.winner, item.cat = p.state, p.left, GetTime(), p.winner, p.cat
    View().paused = p.paused
    IL:Changed("lc")
end

clientHandlers.LC_GOT = function(p, sender)
    if not FromHost(sender, p) then return end
    local item = ViewItem(p)
    if item and item.mine then item.mine.confirmed = true end
    IL:Changed("lc")
end

clientHandlers.LC_SEAT = function(p, sender)
    -- A substitute outside the group: the seat brings the session's items. It doesn't replace a session running in
    -- this player's own group.
    local v = View()
    if type(p.items) == "table" and (not v or v.sid ~= p.sid) and (not v or v.closed or v.remote or not IsInGroup())
        and Council:CanHost(sender, p.team) then
        v = { sid = p.sid, host = sender, team = p.team, boss = p.boss, items = {}, eligible = {}, remote = true }
        for n, it in ipairs(p.items) do
            v.items[n] = { n = n, link = it.link, state = it.state, winner = it.winner }
        end
        state.view = v
    end
    if not FromHost(sender, p) then return end
    local item = ViewItem(p)
    if not item then return end
    item.seat = p.role
    if p.role == "recused" then item.cands = nil end
    IL:Fire("LC_SEAT", item)
    IL:Changed("lc")
end

clientHandlers.LC_CANDS = function(p, sender)
    if not FromHost(sender, p) then return end
    local item = ViewItem(p)
    if not item then return end
    item.cands = p
    IL:Fire("LC_CANDS", item)
    IL:Changed("lc")
end

clientHandlers.LC_RESULT = function(p, sender)
    if not FromHost(sender, p) then return end
    local item = ViewItem(p)
    if not item then return end
    item.winner, item.cat, item.state = p.winner, p.cat, "awarded"
    IL:Changed("lc")
end

clientHandlers.LC_ESC = function(p, sender)
    -- The Final Authority may be outside the raid and have no view of the session yet.
    local v = View()
    if (not v or v.sid ~= p.sid) and (sender == Me() or Council:CanHost(sender, p.team)) then
        v = { sid = p.sid, host = sender, team = p.team, boss = p.boss, items = {}, eligible = {}, remote = true }
        for n, it in ipairs(type(p.items) == "table" and p.items or {}) do
            v.items[n] = { n = n, link = it.link, state = it.state, winner = it.winner }
        end
        state.view = v
    end
    if not FromHost(sender, p) then return end
    v.items[p.n] = v.items[p.n] or { n = p.n, link = p.link, state = "escalated" }
    local item = ViewItem(p)
    if not item then return end
    item.esc = p
    IL:Fire("LC_ESC", item)
    IL:Changed("lc")
end

clientHandlers.LC_RESYNC = function(p, sender)
    if not FromHost(sender, p) then return end
    for n, item in pairs(View().items) do
        if item.mine then ToHost("LC_RESP", item.mine) end
        if item.myVote and item.cands and item.myVote.round == item.cands.round then
            ToHost("LC_VOTE", { sid = p.sid, n = n, round = item.myVote.round, cand = item.myVote.cand })
        end
    end
end

clientHandlers.LC_SNAP = function(p, sender)
    local v = View()
    if not v or sender ~= v.host or type(p.s) ~= "table" or p.s.id ~= v.sid then return end
    if Council:CanHost(Me(), p.s.teamId) then state.standby = p.s end
end

clientHandlers.LC_TAKEOVER = function(p, sender)
    local v = View()
    if not v or p.sid ~= v.sid or sender == v.host then return end
    -- A voter outside the group can't see who is in it: only the new host's right to host is checked.
    if not Council:CanHost(sender, v.team) or not (v.remote or Council:InRaid(sender)) then return end
    if not v.remote and IL.Roster:IsOnline(v.host) and Council:InRaid(v.host) then return end
    v.host = sender
    IL:Changed("lc")
end

clientHandlers.LC_CLOSE = function(p, sender)
    if not FromHost(sender, p) then return end
    View().closed = true
    IL:Changed("lc")
end

-- The equipped items in the slots an item would go into.
local SLOTS = {
    INVTYPE_HEAD = { 1 }, INVTYPE_NECK = { 2 }, INVTYPE_SHOULDER = { 3 }, INVTYPE_BODY = { 4 },
    INVTYPE_CHEST = { 5 }, INVTYPE_ROBE = { 5 }, INVTYPE_WAIST = { 6 }, INVTYPE_LEGS = { 7 },
    INVTYPE_FEET = { 8 }, INVTYPE_WRIST = { 9 }, INVTYPE_HAND = { 10 }, INVTYPE_FINGER = { 11, 12 },
    INVTYPE_TRINKET = { 13, 14 }, INVTYPE_CLOAK = { 15 }, INVTYPE_WEAPON = { 16, 17 }, INVTYPE_2HWEAPON = { 16 },
    INVTYPE_WEAPONMAINHAND = { 16 }, INVTYPE_WEAPONOFFHAND = { 17 }, INVTYPE_SHIELD = { 17 },
    INVTYPE_HOLDABLE = { 17 }, INVTYPE_RANGED = { 18 }, INVTYPE_RANGEDRIGHT = { 18 }, INVTYPE_THROWN = { 18 },
    INVTYPE_RELIC = { 18 },
}
Council.SLOTS = SLOTS

function Council:Equipped(link)
    local _, _, _, equipLoc = C_Item.GetItemInfoInstant(link)
    local out = {}
    for _, slot in ipairs(SLOTS[equipLoc] or {}) do
        local eq = GetInventoryItemLink("player", slot)
        if eq then out[#out + 1] = eq end
    end
    return out
end

function Council:Respond(n, choice, bis, note)
    local v = View()
    local item = v and v.items[n]
    if not item then return end
    item.mine = { sid = v.sid, n = n, choice = choice, bis = bis or nil, note = note, eq = Council:Equipped(item.link) }
    ToHost("LC_RESP", item.mine)
    IL:Changed("lc")
end

function Council:Vote(n, cand)
    local v = View()
    local item = v and v.items[n]
    if not item or not item.cands then return end
    item.myVote = { round = item.cands.round, cand = cand }
    ToHost("LC_VOTE", { sid = v.sid, n = n, round = item.cands.round, cand = cand })
end

function Council:AuthorityDecide(n, winner, reason)
    local v = View()
    local item = v and v.items[n]
    if not item or not item.esc then return end
    ToHost("LC_DECIDE", { sid = v.sid, n = n, winner = winner, reason = reason })
    item.esc.decided = winner
    IL:Changed("lc")
end

function Council:CanTakeOver()
    local v = View()
    return v ~= nil and not v.closed and state.standby ~= nil and state.standby.id == v.sid and v.host ~= Me()
        and Council:CanHost(Me(), v.team) and not (IL.Roster:IsOnline(v.host) and Council:InRaid(v.host))
end

function Council:TakeOver()
    if not Council:CanTakeOver() then return false end
    local s = state.standby
    s.host = Me()
    state.session = s
    state.standby = nil
    ToRaid("LC_TAKEOVER", { sid = s.id })
    Council:Resume()
    return true
end

---------------------------------------------------------------------------
-- Test mode: simulated raiders answer, vote and decide with short delays. They wear the host's own gear, so the
-- Equipped and Gain columns show something.
---------------------------------------------------------------------------
Bot = function(guid, msgType, p)
    local s = Session()
    if not s or not s.test then return end
    if msgType == "LC_OPEN" then
        for n, link in ipairs(p.items) do
            C_Timer.After(1 + math.random() * 8, function()
                local roll = math.random()
                local choice = roll < 0.45 and "pass" or S.CHOICES[math.random(5)]
                hostHandlers.LC_RESP({ sid = p.sid, n = n, choice = choice, bis = math.random() < 0.2,
                    note = math.random() < 0.3 and L["(test response)"] or nil, eq = Council:Equipped(link) }, guid)
            end)
        end
    elseif msgType == "LC_CANDS" then
        -- Once escalation is possible (deadlock, or too few voters to reach the threshold) the bots stop voting, so the
        -- item waits for the host to escalate or roll instead of cycling rounds on random votes.
        local voted = p.votes and p.votes[guid]
        if not voted and p.state == "voting" and #p.cands > 0 and not p.deadlock and not p.tooFew then
            C_Timer.After(2 + math.random() * 4, function()
                local pick = p.cands[math.random(#p.cands)].guid
                hostHandlers.LC_VOTE({ sid = p.sid, n = p.n, round = p.round, cand = pick }, guid)
            end)
        end
    elseif msgType == "LC_ESC" then
        C_Timer.After(3, function()
            hostHandlers.LC_DECIDE({ sid = p.sid, n = p.n, winner = p.cands[1].guid,
                reason = L["(test decision)"] }, guid)
        end)
    end
end

-- A solo session with up to 5 fake items and guild members as simulated raiders and council.
function Council:Test(links)
    local me = Me()
    local others = {}
    IL.Roster:Each(function(guid) if guid ~= me then others[#others + 1] = guid end end)
    table.sort(others)
    local eligible, holders, subs = { me }, { { guid = me, kind = "officer" } }, {}
    for i = 1, math.min(#others, 15) do eligible[#eligible + 1] = others[i] end
    for i = 2, math.min(#eligible, 5) do holders[#holders + 1] = { guid = eligible[i], kind = i <= 3 and "officer" or "rep" } end
    for i = 16, math.min(#others, 18) do subs[#subs + 1] = others[i] end
    local authority = others[19] or others[#others]
    return Council:Start(links, { test = true, boss = L["Test Boss"], eligible = eligible,
        testCtx = { holders = holders, subs = subs, authority = authority } })
end

---------------------------------------------------------------------------
-- Candidate columns. Other modules add theirs: get(cand, item, icon) -> text, r, g, b, where icon(link) is the item's
-- icon as text, from the window.
---------------------------------------------------------------------------
function Council:RegisterColumn(def)
    Council.columns[#Council.columns + 1] = def
    table.sort(Council.columns, function(a, b) return a.order < b.order end)
end

local function ItemLevel(link)
    return link and C_Item.GetDetailedItemLevelInfo(link) or nil
end

-- Two items (rings, trinkets, main and off hand) each get their icon before their item level; hovering shows both.
Council:RegisterColumn({ id = "eq", title = L["Equipped"], order = 20, width = 100, icon = false, get = function(c, _, icon)
    local parts = {}
    for _, link in ipairs(c.eq or {}) do parts[#parts + 1] = icon(link) .. tostring(ItemLevel(link) or "?") end
    return #parts > 0 and table.concat(parts, "  ") or "-"
end, link = function(c) return c.eq end })

Council:RegisterColumn({ id = "ilvl", title = L["Gain"], order = 21, width = 44, get = function(c, item)
    local new = ItemLevel(item.link)
    if not new or not c.eq or #c.eq == 0 then return "-" end
    local low
    for _, link in ipairs(c.eq) do
        local lvl = ItemLevel(link)
        if lvl and (not low or lvl < low) then low = lvl end
    end
    if not low then return "-" end
    local d = new - low
    if d > 0 then return "+" .. d, 0.35, 0.85, 0.35 end
    return tostring(d), 0.6, 0.6, 0.6
end })

---------------------------------------------------------------------------
-- Records and setup
---------------------------------------------------------------------------
local function VoteVisible(guid)
    local mode = Settings:Get("lcVoteVisibility")
    if mode == "guild" then return true end
    if mode == "nobody" then return false end
    if IL.Perm:Has(guid, "loot.edit") or IL.Perm:HasRole(guid, "finalAuthority") or IL.Perm:HasRole(guid, "deputy") then
        return true
    end
    local d = IL.Perm.Roles(guid)
    return d ~= nil and (next(d.seats) ~= nil or next(d.subs) ~= nil)
end

---------------------------------------------------------------------------
-- /il lctest uses the gear the player is wearing: those items exist on this server and their data is always loaded.
-- (Fixed item IDs from the original game turned out not to exist on Forever.)
---------------------------------------------------------------------------
-- A ring and a trinket come first, so every test session has the two kinds of item a raider wears two of (the
-- candidate table then shows both equipped ones). Then head, shoulders, chest, hands, main hand, back, legs.
local TEST_PAIRS = { { 11, 12 }, { 13, 14 } }  -- finger, trinket: the first of each pair that holds an item
local TEST_SLOTS = { 1, 3, 5, 10, 16, 15, 7 }
local TEST_COUNT = 5

local function StartTest()
    local links = {}
    for _, pair in ipairs(TEST_PAIRS) do
        local link = GetInventoryItemLink("player", pair[1]) or GetInventoryItemLink("player", pair[2])
        if link then links[#links + 1] = link end
    end
    for _, slot in ipairs(TEST_SLOTS) do
        local link = GetInventoryItemLink("player", slot)
        if link and #links < TEST_COUNT then links[#links + 1] = link end
    end
    if #links == 0 then
        IL:Print(L["Put on some gear first: the test session uses the items you are wearing."])
        return
    end
    Council:Test(links)
end

function Council:OnInit()
    -- Awards. id = session:item:attempt
    IL.Sync:RegisterDataset("loot", {
        class = "high", capability = "lc.ml",
        canWrite = function(sender, rec)
            return IL.Perm:Has(sender, "loot.edit") or Council:CanHost(sender, rec.d.team)
        end,
        validate = function(rec)
            return type(rec.d.winner) == "string" and type(rec.d.item) == "string" and type(rec.d.ts) == "number"
        end,
    })
    -- Individual votes for an award, same id as the award.
    IL.Sync:RegisterDataset("lootVotes", {
        class = "high", capability = "lc.ml", visibleTo = VoteVisible,
        canWrite = function(sender, rec) return Council:CanHost(sender, rec.d.team) end,
        validate = function(rec) return type(rec.d.votes) == "table" end,
    })
    for msgType, fn in pairs(clientHandlers) do IL.Comm:Handle(msgType, fn) end
    for msgType, fn in pairs(hostHandlers) do IL.Comm:Handle(msgType, fn) end
    IL.commands.lctest = function()
        if IL.ready then StartTest() end
    end
end

function Council:OnGuildReady()
    state = IL.DB:State("LootCouncil")
    local s = state.session
    if s and s.host == Me() and not s.test then
        C_Timer.After(5, function() Council:Resume() end)
    end
    -- A test session doesn't survive a reload: drop both the host's copy and the window's copy, or the window would
    -- keep showing a session that nothing runs any more.
    if s and s.test then state.session = nil end
    if state.view and state.view.test then state.view = nil end
end

function Council:State() return state end
function Council:Session() return Session() end
function Council:View() return View() end
