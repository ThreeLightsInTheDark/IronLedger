--[[
The loot council's per-item state machine (docs/BUILD-PLAN.md section 6.3), as plain functions on a session table.
No messaging and no game calls here: Council.lua runs this on the host and sends the results.

item.state: "responding" -> "voting" -> "decided" -> "awarded", with "escalated" (waiting for the Final Authority)
and "held" (waiting inside the trade window for a fallback). Rounds are kept in item.votes[round].
]]
local _, IL = ...
local L = IL.L
local Session = {}
IL.LCSession = Session

-- Response choices in priority order (loot policy section 5). "alt" is also what an alt's main-spec answer becomes.
Session.CHOICES = { "major", "minor", "offspec", "alt", "transmog", "pass" }
Session.LABELS = {
    major = L["Major Upgrade"], minor = L["Minor Upgrade"], offspec = L["Off-Spec"], alt = L["Alt"],
    transmog = L["Transmog / Collection"], pass = L["Pass"],
}
Session.RANK = {}
for i, c in ipairs(Session.CHOICES) do Session.RANK[c] = i end

function Session.New(id, host, teamId, boss, eligible, items, opts)
    local s = {
        id = id, host = host, teamId = teamId, boss = boss, started = GetServerTime(), test = opts.test or nil,
        eligible = {}, items = {}, lastServed = opts.lastServed or {}, remote = {},
    }
    for _, guid in ipairs(eligible) do s.eligible[guid] = true end
    for n, link in ipairs(items) do
        s.items[n] = {
            n = n, link = link, state = "responding", left = opts.responseTime or 60,
            responses = {}, seats = {}, recused = {}, round = 1, votes = { {} }, excluded = {}, history = {},
        }
    end
    return s
end

-- The category a response counts in: an alt's main-spec or off-spec answer counts as "alt" (policy section 5).
function Session.Category(choice, isAlt)
    if isAlt and (choice == "major" or choice == "minor" or choice == "offspec") then return "alt" end
    return choice
end

-- Records or replaces a response. Returns "ok", "late" (counted after the response phase) or nil when refused.
function Session.Respond(s, n, guid, resp, isAlt, allowLate)
    local item = s.items[n]
    if not item or not s.eligible[guid] or not Session.RANK[resp.choice] then return nil end
    local late = item.state ~= "responding"
    if late and (not allowLate or item.state ~= "voting") then return nil end
    item.responses[guid] = {
        choice = resp.choice, cat = Session.Category(resp.choice, isAlt), bis = resp.bis and true or nil,
        note = type(resp.note) == "string" and resp.note:sub(1, 120) or nil,
        eq = type(resp.eq) == "table" and resp.eq or nil, late = late or nil, ts = GetServerTime(),
    }
    return late and "late" or "ok"
end

function Session.Interested(item, guid)
    local r = item.responses[guid]
    return r ~= nil and r.choice ~= "pass"
end

-- Candidates: everyone interested and not excluded, sorted by category, then BiS, then name.
function Session.Candidates(item)
    local out = {}
    for guid, r in pairs(item.responses) do
        if r.choice ~= "pass" and not item.excluded[guid] then out[#out + 1] = guid end
    end
    table.sort(out, function(a, b)
        local ra, rb = item.responses[a], item.responses[b]
        if ra.cat ~= rb.cat then return Session.RANK[ra.cat] < Session.RANK[rb.cat] end
        if (ra.bis or false) ~= (rb.bis or false) then return ra.bis == true end
        return a < b
    end)
    return out
end

function Session.IsCandidate(item, guid)
    return Session.Interested(item, guid) and not item.excluded[guid]
end

function Session.Voters(item)
    local out = {}
    for guid in pairs(item.seats) do
        if not item.recused[guid] then out[#out + 1] = guid end
    end
    table.sort(out)
    return out
end

function Session.IsVoter(item, guid)
    return item.seats[guid] ~= nil and not item.recused[guid]
end

--[[
Seats the council for an item (policy section 4). ctx:
  holders   = { { guid, kind = "officer" | "rep" } }  the team's seat holders
  subs      = { guid, ... }                           the substitute pool
  available = function(guid, kind) -> bool            kind "holder" or "sub": online with the addon, and in the
                                                      group when that kind must be (holders always must)
A holder who is interested, or not available, is replaced by the pool member who served least recently, is
available, isn't interested and isn't already seated. Returns the number of voters.
]]
function Session.Seat(s, n, ctx)
    local item = s.items[n]
    item.seats, item.recused, item.replaced = {}, {}, {}
    local need = 0
    for _, h in ipairs(ctx.holders) do
        if Session.Interested(item, h.guid) then
            item.seats[h.guid] = h.kind
            item.recused[h.guid] = true
            need = need + 1
        elseif ctx.available(h.guid, "holder") then
            item.seats[h.guid] = h.kind
        else
            item.replaced[h.guid] = true
            need = need + 1
        end
    end
    local pool = {}
    for _, guid in ipairs(ctx.subs) do
        if not item.seats[guid] and not Session.Interested(item, guid) and ctx.available(guid, "sub") then
            pool[#pool + 1] = guid
        end
    end
    table.sort(pool, function(a, b)
        local la, lb = s.lastServed[a] or 0, s.lastServed[b] or 0
        if la ~= lb then return la < lb end
        return a < b
    end)
    for i = 1, math.min(need, #pool) do
        item.seats[pool[i]] = "sub"
        s.lastServed[pool[i]] = GetServerTime()
    end
    item.state = "voting"
    return #Session.Voters(item)
end

-- Seats one more substitute (after a late recusal). Returns the GUID or nil.
function Session.SeatOne(s, n, ctx)
    local item = s.items[n]
    local best
    for _, guid in ipairs(ctx.subs) do
        if not item.seats[guid] and not Session.Interested(item, guid) and ctx.available(guid, "sub") then
            if not best or (s.lastServed[guid] or 0) < (s.lastServed[best] or 0) then best = guid end
        end
    end
    if best then
        item.seats[best] = "sub"
        s.lastServed[best] = GetServerTime()
    end
    return best
end

-- A seated voter became interested (late response): out of this item, and their vote this round is discarded.
function Session.Recuse(s, n, guid)
    local item = s.items[n]
    if not item.seats[guid] then return false end
    item.recused[guid] = true
    item.votes[item.round][guid] = nil
    return true
end

function Session.Tally(item, round)
    local counts = {}
    for _, cand in pairs(item.votes[round or item.round]) do counts[cand] = (counts[cand] or 0) + 1 end
    return counts
end

-- Records a vote. Returns true when every voter has now voted.
function Session.Vote(s, n, voter, cand)
    local item = s.items[n]
    if item.state ~= "voting" or not Session.IsVoter(item, voter) then return nil end
    if cand ~= nil and not Session.IsCandidate(item, cand) then return nil end
    item.votes[item.round][voter] = cand
    for _, v in ipairs(Session.Voters(item)) do
        if item.votes[item.round][v] == nil then return false end
    end
    return true
end

-- Closes the current round. threshold: votes needed; majority = true lowers it to a majority of those voting.
-- Returns "winner", "next" (a new round started) or "deadlock" (round limit reached; escalation is possible).
function Session.CloseRound(s, n, threshold, roundLimit, majority)
    local item = s.items[n]
    if item.state ~= "voting" then return nil end
    local need = threshold
    if majority then need = math.min(threshold, math.floor(#Session.Voters(item) / 2) + 1) end
    local best, bestCount, tie = nil, 0, false
    for cand, count in pairs(Session.Tally(item)) do
        if count > bestCount then
            best, bestCount, tie = cand, count, false
        elseif count == bestCount then
            tie = true
        end
    end
    if best and not tie and bestCount >= need then
        item.state, item.winner, item.decidedBy = "decided", best, "vote"
        return "winner"
    end
    item.deadlock = item.round >= roundLimit or nil
    item.round = item.round + 1
    item.votes[item.round] = {}
    return item.deadlock and "deadlock" or "next"
end

-- Escalation to the Final Authority (or deputy). Only allowed when no candidate holds a valid majority: after the
-- round limit, or when there were too few voters.
function Session.CanEscalate(item)
    return item.state == "voting" and (item.deadlock or item.tooFew) and true or false
end

function Session.Escalate(s, n, authority)
    local item = s.items[n]
    if not Session.CanEscalate(item) then return false end
    item.state, item.authority = "escalated", authority
    return true
end

function Session.Hold(s, n)
    local item = s.items[n]
    item.state = "held"
end

-- The Final Authority's (or a fallback's) decision.
function Session.Decide(s, n, winner, by, reason, authority)
    local item = s.items[n]
    if not Session.IsCandidate(item, winner) then return false end
    if by == "authority" and (item.state ~= "escalated" or authority ~= item.authority) then return false end
    item.state, item.winner, item.decidedBy = "decided", winner, by
    item.authorityReason = reason
    return true
end

function Session.Award(s, n, reason)
    local item = s.items[n]
    if item.state ~= "decided" or not reason or strtrim(reason) == "" then return false end
    item.state, item.reason, item.awardedAt = "awarded", reason, GetServerTime()
    return true
end

-- The winner declines or has left: the item goes back to voting without them; the decision stays in history.
function Session.Reopen(s, n)
    local item = s.items[n]
    if item.state ~= "decided" and item.state ~= "awarded" then return false end
    item.history[#item.history + 1] = { winner = item.winner, by = item.decidedBy, round = item.round }
    item.excluded[item.winner] = true
    item.winner, item.decidedBy, item.reason, item.authority, item.deadlock = nil, nil, nil, nil, nil
    item.state = "voting"
    item.round = item.round + 1
    item.votes[item.round] = {}
    return true
end

-- Candidates tied for the most votes in the last finished round (for the /roll fallback).
function Session.TopCandidates(item)
    local round = item.votes[item.round] and next(item.votes[item.round]) and item.round or item.round - 1
    local counts = item.votes[round] and Session.Tally(item, round) or {}
    local best, out = 0, {}
    for _, count in pairs(counts) do best = math.max(best, count) end
    for cand, count in pairs(counts) do
        if count == best and Session.IsCandidate(item, cand) then out[#out + 1] = cand end
    end
    if #out == 0 then out = Session.Candidates(item) end
    table.sort(out)
    return out
end
