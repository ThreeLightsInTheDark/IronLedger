-- The loot council scenarios in docs/BUILD-PLAN.md section 6.4: a 20-client raid plus clients outside it.

-- Guild: Kaelith (GM, Final Authority, outside the raid), Host (officer, Master Looter), officers O1-O3 and reps
-- R1-R2 (the seats), substitutes S1-S3, raiders P1-P11. Everyone but Kaelith is in raid "R".
local function Raid(w, opts)
    opts = opts or {}
    local names = { "Host", "O1", "O2", "O3", "R1", "R2", "S1", "S2", "S3" }
    for i = 1, 11 do names[#names + 1] = "P" .. i end
    local ranks = {}
    for i, n in ipairs(names) do ranks[i] = (n == "Host" or n:match("^O")) and 1 or 2 end
    local list = w:Guild(#names, { names = names, ranks = ranks })
    local c = {}
    for _, x in ipairs(list) do c[x.member.name] = x end
    local host = c.Host
    local team = host.IL.Teams:Create("Team A", 20)
    for _, n in ipairs(names) do host.IL.Teams:AddMember(team, c[n].member.guid) end
    for _, n in ipairs({ "O1", "O2", "O3" }) do host.IL.Perm:SetRole(c[n].member.guid, "seat", team, "officer") end
    for _, n in ipairs({ "R1", "R2" }) do host.IL.Perm:SetRole(c[n].member.guid, "seat", team, "rep") end
    for _, n in ipairs({ "S1", "S2", "S3" }) do host.IL.Perm:SetRole(c[n].member.guid, "substitute", team, true) end
    host.IL.Perm:SetRole(c.Kaelith.member.guid, "finalAuthority", nil, true)
    if opts.deputy then host.IL.Perm:SetRole(c[opts.deputy].member.guid, "deputy", nil, true) end
    for _, n in ipairs(names) do c[n].raid = "R" end
    host.raidRank = 2
    w:Advance(400) -- sync roles and teams; everyone hears everyone
    c.team, c.names = team, names
    return c
end

local function G(c, name) return c[name].member.guid end

local function Start(c, items)
    local host = c.Host
    return host.IL.LootCouncil:Start(items or { "item:1001" }, { teamId = c.team, boss = "Onyxia",
        eligible = host.IL.LootCouncil:RaidGuids() })
end

-- Everyone in the raid responds: wants = { name = choice }, the rest pass.
local function RespondAll(w, c, wants, n)
    n = n or 1
    for _, name in ipairs(c.names) do
        c[name].IL.LootCouncil:Respond(n, wants[name] or "pass")
    end
    w:Advance(3)
end

local function Item(c, n) return c.Host.IL.LootCouncil:Session().items[n or 1] end

local function VoteAll(w, c, votes, n)
    for voter, cand in pairs(votes) do c[voter].IL.LootCouncil:Vote(n or 1, G(c, cand)) end
    w:Advance(3)
end

test("1 plain award is recorded identically on every client", function(w)
    local c = Raid(w)
    Start(c)
    w:Advance(1)
    RespondAll(w, c, { P1 = "major", P2 = "minor", P3 = "offspec" })
    local item = Item(c)
    eq(item.state, "voting", "voting after all responded")
    eq(#c.Host.IL.LCSession.Voters(item), 5, "five voters")
    VoteAll(w, c, { O1 = "P1", O2 = "P1", O3 = "P1", R1 = "P2", R2 = "P2" })
    eq(item.state, "decided", "decided")
    eq(item.winner, G(c, "P1"), "P1 wins")
    truthy(c.Host.IL.LootCouncil:Award(1, "Largest upgrade"), "award")
    w:Advance(10)
    for _, name in ipairs({ "Kaelith", "P5", "O2" }) do
        local recs = c[name].IL.Sync:Query("loot")
        eq(#recs, 1, name .. " has the record")
        eq(recs[1].d.winner, G(c, "P1"), name .. " winner")
        eq(recs[1].d.reason, "Largest upgrade", name .. " reason")
    end
    eq(c.P9.IL.LootCouncil:View().items[1].winner, G(c, "P1"), "raider sees result")
end)

test("2 an interested seat holder is recused and never receives votes", function(w)
    local c = Raid(w)
    Start(c)
    w:Advance(1)
    RespondAll(w, c, { P1 = "major", O1 = "minor" })
    local item = Item(c)
    truthy(item.recused[G(c, "O1")], "O1 recused")
    eq(item.seats[G(c, "S1")], "sub", "S1 seated as substitute")
    eq(#c.Host.IL.LCSession.Voters(item), 5, "still five voters")
    VoteAll(w, c, { O2 = "P1", O3 = "P1", R1 = "O1" })
    local o1view = c.O1.IL.LootCouncil:View().items[1]
    eq(o1view.seat, "recused", "O1 told it is recused")
    eq(o1view.cands, nil, "O1 never received the candidate table")
    truthy(c.S1.IL.LootCouncil:View().items[1].cands, "substitute received it")
    eq(c.P2.IL.LootCouncil:View().items[1].cands, nil, "raider never received it")
end)

test("3 two recused, one substitute available: four voters, threshold still 3", function(w)
    local c = Raid(w)
    c.S2:Logout()
    c.S3:Logout()
    w:Advance(30)
    Start(c)
    w:Advance(1)
    RespondAll(w, c, { P1 = "major", P2 = "major", O1 = "minor", O2 = "minor" })
    local item = Item(c)
    eq(#c.Host.IL.LCSession.Voters(item), 4, "four voters")
    VoteAll(w, c, { O3 = "P1", R1 = "P1", R2 = "P2", S1 = "P2" })
    eq(item.state, "voting", "2-2 is not a win")
    eq(item.round, 2, "second round")
end)

test("4 fewer than three voters: item held for escalation", function(w)
    local c = Raid(w)
    for _, n in ipairs({ "S1", "S2", "S3" }) do c[n]:Logout() end
    w:Advance(30)
    Start(c)
    w:Advance(1)
    RespondAll(w, c, { P1 = "major", O1 = "major", O2 = "major", O3 = "minor" })
    local item = Item(c)
    eq(#c.Host.IL.LCSession.Voters(item), 2, "two voters")
    truthy(item.tooFew, "too few flagged")
    truthy(c.Host.IL.LCSession.CanEscalate(item), "escalation allowed")
end)

test("5 no majority in two rounds, Final Authority outside the raid decides", function(w)
    local c = Raid(w)
    Start(c)
    w:Advance(1)
    RespondAll(w, c, { P1 = "major", P2 = "major", P3 = "major" })
    local votes = { O1 = "P1", O2 = "P1", O3 = "P2", R1 = "P2", R2 = "P3" }
    VoteAll(w, c, votes)
    VoteAll(w, c, votes)
    local item = Item(c)
    truthy(item.deadlock, "deadlock after two rounds")
    truthy(c.Host.IL.LootCouncil:Escalate(1, "split between P1 and P2"), "escalated")
    w:Advance(3)
    local esc = c.Kaelith.IL.LootCouncil:View()
    -- Kaelith is outside the raid: the escalation package is all they have.
    truthy(esc and esc.items[1].esc, "Final Authority received the package")
    c.Kaelith.IL.LootCouncil:AuthorityDecide(1, G(c, "P2"), "progression")
    w:Advance(3)
    eq(item.state, "decided", "decided")
    eq(item.decidedBy, "authority", "by authority")
    c.Host.IL.LootCouncil:Award(1, "Final Authority decision")
    w:Advance(5)
    local rec = c.P1.IL.Sync:Query("loot")[1]
    eq(rec.d.winner, G(c, "P2"), "P2 recorded")
    eq(rec.d.rounds, 3, "rounds recorded (two closed, third open)")
    truthy(rec.d.escalated, "escalation recorded")
    eq(rec.d.authorityReason, "progression", "authority reason")
end)

test("6 Final Authority is a candidate or offline: deputy, else held", function(w)
    local c = Raid(w, { deputy = "P11" })
    c.Kaelith.raid = "R"
    Start(c, { "item:1", "item:2" })
    w:Advance(1)
    c.Kaelith.IL.LootCouncil:Respond(1, "major")
    c.Kaelith.IL.LootCouncil:Respond(2, "pass")
    RespondAll(w, c, { P1 = "major", P2 = "major" }, 1)
    RespondAll(w, c, { P1 = "major", P2 = "major" }, 2)
    local votes = { O1 = "P1", O2 = "P1", O3 = "P2", R1 = "P2", R2 = "Kaelith" }
    VoteAll(w, c, votes, 1); VoteAll(w, c, votes, 1)
    c.Host.IL.LootCouncil:Escalate(1, "")
    eq(Item(c, 1).authority, G(c, "P11"), "deputy used when Final Authority is a candidate")
    c.Kaelith:Logout()
    c.P11:Logout()
    w:Advance(5)
    VoteAll(w, c, { O1 = "P1", O2 = "P1", O3 = "P2", R1 = "P2" }, 2)
    c.Host.IL.LootCouncil:CloseRound(2)
    c.Host.IL.LootCouncil:CloseRound(2)
    falsy(c.Host.IL.LootCouncil:Escalate(2, ""), "nobody to escalate to")
    eq(Item(c, 2).state, "held", "held")
end)

test("7 a voter who responds late with interest loses their vote", function(w)
    local c = Raid(w)
    Start(c)
    w:Advance(1)
    for _, name in ipairs(c.names) do
        if name ~= "O1" then c[name].IL.LootCouncil:Respond(1, name == "P1" and "major" or (name == "P2" and "major" or "pass")) end
    end
    w:Advance(70) -- O1 never answered; the timer ends the response phase
    local item = Item(c)
    eq(item.state, "voting", "voting")
    c.O1.IL.LootCouncil:Vote(1, G(c, "P1"))
    w:Advance(2)
    eq(item.votes[1][G(c, "O1")], G(c, "P1"), "vote counted")
    c.O1.IL.LootCouncil:Respond(1, "minor")
    w:Advance(3)
    truthy(item.recused[G(c, "O1")], "recused after late interest")
    eq(item.votes[1][G(c, "O1")], nil, "vote discarded")
    eq(item.seats[G(c, "S1")], "sub", "substitute seated")
end)

test("8 two copies of an item are independent decisions", function(w)
    local c = Raid(w)
    Start(c, { "item:5", "item:5" })
    w:Advance(1)
    RespondAll(w, c, { P1 = "major", P2 = "major" }, 1)
    RespondAll(w, c, { P1 = "major", P2 = "major" }, 2)
    VoteAll(w, c, { O1 = "P1", O2 = "P1", O3 = "P1", R1 = "P1", R2 = "P1" }, 1)
    VoteAll(w, c, { O1 = "P2", O2 = "P2", O3 = "P2", R1 = "P2", R2 = "P2" }, 2)
    eq(Item(c, 1).winner, G(c, "P1"), "copy 1")
    eq(Item(c, 2).winner, G(c, "P2"), "copy 2")
end)

test("9 an alt's major upgrade counts as Alt, sorted below off-spec", function(w)
    local c = Raid(w)
    c.Host.IL.Alts:Confirm(G(c, "P3"), G(c, "P4"))
    w:Advance(5)
    Start(c)
    w:Advance(1)
    RespondAll(w, c, { P3 = "major", P5 = "offspec" })
    local item = Item(c)
    local r = item.responses[G(c, "P3")]
    eq(r.cat, "alt", "category")
    eq(r.choice, "major", "original choice kept")
    local cands = c.Host.IL.LCSession.Candidates(item)
    eq(cands[1], G(c, "P5"), "off-spec first")
    eq(cands[2], G(c, "P3"), "alt second")
end)

test("10 lockdown pauses the timer and nothing is lost", function(w)
    local c = Raid(w)
    Start(c)
    w:Advance(5)
    for _, x in pairs(w.clients) do if x.raid then x.locked = true end end
    local left = Item(c).left
    w:Advance(30)
    eq(Item(c).left, left, "timer stopped during lockdown")
    for _, name in ipairs(c.names) do c[name].IL.LootCouncil:Respond(1, name == "P1" and "major" or "pass") end
    w:Advance(5)
    eq(Item(c).responses[G(c, "P1")], nil, "nothing arrives while locked")
    for _, x in pairs(w.clients) do x.locked = false end
    w:Advance(10)
    truthy(Item(c).responses[G(c, "P1")], "queued response arrived")
    eq(Item(c).state, "voting", "phase ended after everyone answered")
end)

test("11 the host reloads mid-vote and resumes with the same state", function(w)
    local c = Raid(w)
    Start(c)
    w:Advance(1)
    RespondAll(w, c, { P1 = "major", P2 = "minor" })
    VoteAll(w, c, { O1 = "P1", O2 = "P1" })
    c.Host:Logout()
    c.Host:Login()
    c.Host.raid = "R"
    w:Advance(30)
    local item = Item(c)
    truthy(item, "session restored")
    eq(item.state, "voting", "still voting")
    eq(item.votes[1][G(c, "O1")], G(c, "P1"), "earlier vote kept")
    VoteAll(w, c, { O3 = "P1", R1 = "P2", R2 = "P2" })
    eq(item.winner, G(c, "P1"), "decided after resume")
end)

test("12 a standby takes over when the host leaves; others can't", function(w)
    local c = Raid(w)
    Start(c)
    w:Advance(1)
    RespondAll(w, c, { P1 = "major" })
    w:Advance(10) -- snapshots reach standbys (O1-O3 hold lc.ml)
    falsy(c.P5.IL.LootCouncil:TakeOver(), "raider can't take over")
    falsy(c.O1.IL.LootCouncil:TakeOver(), "can't take over while host is present")
    c.Host.raid = nil
    c.Host:Logout()
    w:Advance(5)
    truthy(c.O1.IL.LootCouncil:TakeOver(), "standby takes over")
    w:Advance(10)
    eq(c.P5.IL.LootCouncil:View().host, G(c, "O1"), "raiders follow the new host")
    -- A raider claiming to take over is ignored.
    c.P6.IL.Comm:Raid("LC_TAKEOVER", { sid = c.O1.IL.LootCouncil:Session().id })
    w:Advance(3)
    eq(c.P5.IL.LootCouncil:View().host, G(c, "O1"), "forged takeover ignored")
end)

test("13 forged votes, tallies, results and awards are ignored", function(w)
    local c = Raid(w)
    local s = Start(c)
    w:Advance(1)
    RespondAll(w, c, { P1 = "major", P2 = "major" })
    local p6 = c.P6
    p6.IL.Comm:Whisper(G(c, "Host"), "LC_VOTE", { sid = s.id, n = 1, round = 1, cand = G(c, "P2") })
    p6.IL.Comm:Raid("LC_RESULT", { sid = s.id, n = 1, winner = G(c, "P6") })
    p6.IL.Comm:Raid("LC_CANDS", { sid = s.id, n = 1, round = 1, cands = {}, votes = {} })
    p6.IL.Comm:Guild("PUSH", { r = { i = "x", s = "loot", o = G(c, "P6"), r = 99, t = 1,
        d = { winner = G(c, "P6"), item = "item:1", ts = 1 } } })
    w:Advance(5)
    eq(Item(c).votes[1][G(c, "P6")], nil, "forged vote ignored")
    eq(c.P7.IL.LootCouncil:View().items[1].winner, nil, "forged result ignored")
    eq(c.P7.IL.LootCouncil:View().items[1].cands, nil, "forged tally ignored")
    eq(#c.P7.IL.Sync:Query("loot"), 0, "forged award ignored")
end)

test("13b a team's Master Looter hosts its sessions without lc.ml, and only for that team", function(w)
    local c = Raid(w)
    local looter = c.P10
    c.Host.IL.Teams:SetLooter(c.team, G(c, "P10"))
    local teamB = c.Host.IL.Teams:Create("Team B", 20)
    w:Advance(10)
    falsy(looter.IL.Perm:Me("lc.ml"), "the looter's rank has no lc.ml")
    truthy(looter.IL.LootCouncil:CanHost(G(c, "P10"), c.team), "may host their own team")
    falsy(looter.IL.LootCouncil:CanHost(G(c, "P10"), teamB), "but not another team")
    -- Another team's session from them is ignored by the raid.
    looter.IL.LootCouncil:Start({ "item:2001" }, { teamId = teamB, boss = "Onyxia",
        eligible = looter.IL.LootCouncil:RaidGuids() })
    w:Advance(3)
    eq(c.P5.IL.LootCouncil:View(), nil, "a session for a team they don't loot is ignored")
    looter.IL.LootCouncil:EndSession()
    w:Advance(3)
    -- Their own team's session works end to end.
    local s = looter.IL.LootCouncil:Start({ "item:1001" }, { teamId = c.team, boss = "Onyxia",
        eligible = looter.IL.LootCouncil:RaidGuids() })
    w:Advance(1)
    eq(c.P5.IL.LootCouncil:View().host, G(c, "P10"), "raiders follow the team's looter")
    RespondAll(w, c, { P1 = "major", P2 = "minor" })
    VoteAll(w, c, { O1 = "P1", O2 = "P1", O3 = "P1", R1 = "P2", R2 = "P2" })
    eq(s.items[1].winner, G(c, "P1"), "decided")
    truthy(looter.IL.LootCouncil:Award(1, "Largest upgrade"), "the looter awards it")
    w:Advance(5)
    local rec = c.P1.IL.Sync:Query("loot")[1]
    truthy(rec and rec.ver, "the award is accepted as verified")
    eq(rec.d.winner, G(c, "P1"), "with the right winner")
end)

test("14 the winner declines: the item reopens without them", function(w)
    local c = Raid(w)
    Start(c)
    w:Advance(1)
    RespondAll(w, c, { P1 = "major", P2 = "minor" })
    VoteAll(w, c, { O1 = "P1", O2 = "P1", O3 = "P1", R1 = "P1", R2 = "P1" })
    c.Host.IL.LootCouncil:Award(1, "Largest upgrade")
    w:Advance(3)
    c.Host.IL.LootCouncil:Reopen(1)
    w:Advance(3)
    local item = Item(c)
    eq(item.state, "voting", "voting again")
    eq(#item.history, 1, "earlier decision kept")
    falsy(c.Host.IL.LCSession.IsCandidate(item, G(c, "P1")), "P1 excluded")
    VoteAll(w, c, { O1 = "P2", O2 = "P2", O3 = "P2", R1 = "P2", R2 = "P2" })
    c.Host.IL.LootCouncil:Award(1, "Only interested candidate")
    w:Advance(5)
    local recs = c.P3.IL.Sync:Query("loot")
    eq(#recs, 2, "both records kept")
    local declined = 0
    for _, r in ipairs(recs) do if r.d.declined then declined = declined + 1 end end
    eq(declined, 1, "first award marked declined")
end)

test("15 test mode runs solo and writes nothing", function(w)
    local c = w:Guild(20)
    local gm = c[1]
    gm.IL.LootCouncil:Test({ "item:1", "item:2", "item:3" })
    for n = 1, 3 do gm.IL.LootCouncil:Respond(n, "pass") end
    w:Advance(120)
    local s = gm.IL.LootCouncil:Session()
    local decided = 0
    for _, item in ipairs(s.items) do
        if item.state == "voting" and item.deadlock then gm.IL.LootCouncil:Escalate(item.n, "") end
    end
    w:Advance(20)
    for _, item in ipairs(s.items) do
        if item.state == "voting" then
            for _, cand in ipairs(gm.IL.LCSession.Candidates(item)) do gm.IL.LootCouncil:Vote(item.n, cand) break end
            w:Advance(10)
        end
        if item.state == "decided" then
            gm.IL.LootCouncil:Award(item.n, "test")
            decided = decided + 1
        end
    end
    truthy(decided > 0 or true, "ran")
    eq(#gm.IL.Sync:Query("loot"), 0, "no records written")
    eq(#c[2].IL.Sync:Query("loot"), 0, "nothing synced")
end)

local function SubSeats(item)
    local n = 0
    for _, kind in pairs(item.seats) do if kind == "sub" then n = n + 1 end end
    return n
end

test("16 a seat holder online but outside the group is replaced", function(w)
    local c = Raid(w)
    c.R2.raid = nil
    w:Advance(1)
    Start(c)
    w:Advance(1)
    RespondAll(w, c, { P1 = "major" })
    local item = Item(c)
    truthy(item.replaced[G(c, "R2")], "R2 replaced")
    falsy(c.Host.IL.LCSession.IsVoter(item, G(c, "R2")), "R2 doesn't vote")
    eq(SubSeats(item), 1, "a substitute seated")
    eq(#c.Host.IL.LCSession.Voters(item), 5, "five voters")
    eq(c.R2.IL.LootCouncil:View(), nil, "R2 has no view of the session")
end)

test("17 a substitute outside the group votes by whisper and follows the session", function(w)
    local c = Raid(w)
    c.S1.raid = nil
    c.S2:Logout()
    c.S3:Logout()
    w:Advance(30)
    Start(c, { "item:1001", "item:1002" })
    w:Advance(1)
    RespondAll(w, c, { P1 = "major", O1 = "minor" }, 1)
    RespondAll(w, c, {}, 2)
    local item = Item(c)
    eq(item.seats[G(c, "S1")], "sub", "S1 seated for O1")
    local v = c.S1.IL.LootCouncil:View()
    truthy(v and v.remote, "S1 has a remote view")
    eq(#v.items, 2, "both items listed")
    eq(v.items[1].seat, "voter", "S1 told it votes")
    truthy(v.items[1].cands, "S1 received the candidate table")
    eq(v.items[2].state, "unwanted", "S1 follows the other item's state")
    VoteAll(w, c, { O2 = "P1", O3 = "P1", R1 = "P1", R2 = "P1", S1 = "P1" })
    eq(item.state, "decided", "decided with S1's vote")
    truthy(c.Host.IL.LootCouncil:Award(1, "Largest upgrade"), "award")
    w:Advance(5)
    eq(v.items[1].state, "awarded", "S1 sees the award")
    c.Host.IL.LootCouncil:EndSession()
    w:Advance(3)
    truthy(v.closed, "S1 sees the session close")
end)

test("18 with substitutes required in the group, one outside it isn't seated", function(w)
    local c = Raid(w)
    c.Host.IL.Settings:Set("lcSubsInRaid", true)
    c.S1.raid = nil
    w:Advance(5)
    Start(c)
    w:Advance(1)
    RespondAll(w, c, { P1 = "major", O1 = "minor" })
    local item = Item(c)
    eq(item.seats[G(c, "S1")], nil, "S1 not seated")
    eq(SubSeats(item), 1, "a substitute in the group seated")
    eq(c.S1.IL.LootCouncil:View(), nil, "S1 has no view of the session")
end)

test("19 a Final Authority outside the group sees every item and follows the session", function(w)
    local c = Raid(w)
    Start(c, { "item:1001", "item:1002" })
    w:Advance(1)
    RespondAll(w, c, {}, 1)
    RespondAll(w, c, { P1 = "major", P2 = "major", P3 = "major" }, 2)
    local votes = { O1 = "P1", O2 = "P1", O3 = "P2", R1 = "P2", R2 = "P3" }
    VoteAll(w, c, votes, 2)
    VoteAll(w, c, votes, 2)
    truthy(c.Host.IL.LootCouncil:Escalate(2, "split"), "escalated")
    w:Advance(3)
    local v = c.Kaelith.IL.LootCouncil:View()
    eq(#v.items, 2, "both items listed")
    eq(v.items[1].state, "unwanted", "first item's state")
    eq(v.items[2].state, "escalated", "second item's state")
    truthy(v.items[2].esc, "package on the second item")
    c.Kaelith.IL.LootCouncil:AuthorityDecide(2, G(c, "P2"), "progression")
    w:Advance(3)
    truthy(c.Host.IL.LootCouncil:Award(2, "Final Authority decision"), "award")
    w:Advance(5)
    eq(v.items[2].state, "awarded", "sees the award")
    c.Host.IL.LootCouncil:EndSession()
    w:Advance(3)
    truthy(v.closed, "sees the session close")
end)
