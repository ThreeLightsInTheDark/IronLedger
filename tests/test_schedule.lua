-- Schedule, signups, roster and attendance (spec 3.3, 3.4).

local function Setup(w)
    local c = w:Guild(4, { names = { "Officer", "Officer2", "Tank", "Healer" }, ranks = { 1, 1, 2, 2 } })
    local o = c[2]
    local team = o.IL.Teams:Create("Team A", 20)
    for i = 2, 5 do o.IL.Teams:AddMember(team, c[i].member.guid) end
    w:Advance(5)
    local start = math.floor(w.now) + 3 * 3600
    local id = o.IL.Schedule:Save(nil, { title = "Hyjal", raid = "hyjal", teams = { team }, start = start,
        duration = 180, size = 20 })
    w:Advance(5)
    return c, o, team, id, start
end

test("members sign up, officers confirm, roster merges both", function(w)
    local c, o, _, id = Setup(w)
    truthy(c[4].IL.Schedule:SignUp(id, "signed", "tank"), "tank signs up")
    truthy(c[5].IL.Schedule:SignUp(id, "absent"), "healer absent")
    w:Advance(5)
    truthy(o.IL.Schedule:SetOfficerStatus(id, c[4].member.guid, "confirmed"), "officer confirms")
    falsy(c[5].IL.Schedule:SetOfficerStatus(id, c[4].member.guid, "bench"), "member can't set officer status")
    w:Advance(5)
    local rows = c[1].IL.Schedule:Roster(id)
    eq(#rows, 4, "team members listed")
    eq(rows[1].main, c[4].member.guid, "confirmed first")
    eq(rows[1].officer, "confirmed", "officer status")
    eq(rows[#rows].status, "absent", "absent last")
end)

test("signups close at the deadline", function(w)
    local c, _, _, id = Setup(w)
    w:Advance(3600 + 60) -- past start - 2h
    falsy(c[4].IL.Schedule:SignUp(id, "signed", "tank"), "refused after deadline")
end)

test("an alt signs up for a seated main: a swap that counts once approved", function(w)
    local c, o, _, id = Setup(w)
    local alt = w:AddClient("TankAlt")
    w:Advance(60) -- a new client takes up to a minute to join the guild's data (as w:Guild allows)
    o.IL.Alts:Confirm(alt.member.guid, c[4].member.guid)
    w:Advance(10)
    truthy(alt.IL.Schedule:SignUp(id, "signed", "dps", alt.member.guid), "alt signs up")
    w:Advance(5)
    local function Row()
        for _, r in ipairs(o.IL.Schedule:Roster(id)) do if r.main == c[4].member.guid then return r end end
    end
    local row = Row()
    eq(row.swap, "pending", "a swap request")
    eq(row.wanted, alt.member.guid, "wants the alt")
    eq(row.char, c[4].member.guid, "the seat counts until approved")
    falsy(row.alt, "not bringing an alt yet")
    truthy(o.IL.Schedule:DecideSwap(id, c[4].member.guid, alt.member.guid, true), "officer approves")
    w:Advance(5)
    row = Row()
    eq(row.swap, "approved", "approved")
    eq(row.char, alt.member.guid, "the alt counts")
    truthy(row.alt, "bringing an alt")
end)

test("two recorders in one raid produce one set of snapshots", function(w)
    local c, o, _, id, start = Setup(w)
    for i = 2, 5 do c[i].raid = "R" end
    c[2].raidRank = 2 -- the officer leads
    w:Advance(start - w.now + 120)
    w:Advance(240)
    local snaps = o.IL.Sync:Query("attendance")
    local slots = {}
    for _, s in ipairs(snaps) do
        eq(slots[s.d.slot], nil, "slot " .. s.d.slot .. " once")
        slots[s.d.slot] = true
    end
    truthy(slots[0], "start snapshot")
    -- Both officers would be recorders; only the leader writes.
    for _, s in ipairs(snaps) do eq(s.own, c[2].member.guid, "written by the raid leader") end
    local _ = id
end)

test("attendance figures: attended, late, absent, no-show", function(w)
    local c, o, _, id, start = Setup(w)
    c[5].IL.Schedule:SignUp(id, "absent")
    w:Advance(5)
    -- Officer leads; Tank joins 40 minutes late; Officer2 attends; Healer absent; nobody else.
    c[2].raid, c[3].raid = "R", "R"
    c[2].raidRank = 2
    w:Advance(start - w.now + 60)
    w:Advance(40 * 60)
    c[4].raid = "R"
    w:Advance(180 * 60)
    local s = c[1].IL.Attendance
    eq(s:Stats(c[3].member.guid).attended, 1, "officer2 attended")
    eq(s:Stats(c[4].member.guid).late, 1, "tank late")
    eq(s:Stats(c[5].member.guid).absences, 1, "healer communicated absence")
    eq(s:Stats(c[1].member.guid).expected, 0, "GM not expected")
    eq(s:Stats(c[4].member.guid).percent, 100, "tank 100%")
    local _ = o
end)

test("attunement is reported by each character's own client", function(w)
    local c = w:Guild(2)
    c[2].items = { [16309] = 1 }
    c[2].IL.Attunements:Scan()
    c[3].IL.Attunements:Scan()
    w:Advance(10)
    eq(c[1].IL.Attunements:Status(c[2].member.guid, "onyxia"), true, "holder attuned")
    eq(c[1].IL.Attunements:Status(c[3].member.guid, "onyxia"), false, "other not attuned")
end)

test("a member withdraws while signups are open; leaders' earlier statuses stop counting", function(w)
    local c, o, _, id, start = Setup(w)
    local tank = c[4]
    local tankMain = tank.member.guid
    truthy(tank.IL.Schedule:SignUp(id, "signed", "tank"), "signs up")
    w:Advance(5)
    truthy(o.IL.Schedule:SetOfficerStatus(id, tankMain, "confirmed"), "officer confirms")
    w:Advance(5)
    truthy(tank.IL.Schedule:Withdraw(id), "withdraws")
    w:Advance(5)
    eq(o.IL.Schedule:Signup(id, tankMain), nil, "the signup is gone for the officer")
    eq((o.IL.Schedule:OfficerStatus(id, tankMain)), nil, "and the earlier confirm no longer counts")
    eq(o.IL.Schedule:Counts(id).total, 0, "nobody counted as going")
    -- Signing up again doesn't bring the old confirm back; a new one counts.
    w:Advance(5)
    truthy(tank.IL.Schedule:SignUp(id, "tentative", "tank"), "signs up again")
    w:Advance(5)
    eq((o.IL.Schedule:OfficerStatus(id, tankMain)), nil, "old confirm stays void")
    w:Advance(5)
    truthy(o.IL.Schedule:SetOfficerStatus(id, tankMain, "bench"), "officer benches them now")
    w:Advance(5)
    eq((o.IL.Schedule:OfficerStatus(id, tankMain)), "bench", "a status set after the withdrawal counts")
    -- After signups close, withdrawing is refused; Absent is the way out.
    w:Jump(start - w.now - 3600)
    falsy(tank.IL.Schedule:Withdraw(id), "refused after signups close")
end)

test("signups and leaders' changes keep a dated history, capped at 10 each", function(w)
    local c, o, _, id = Setup(w)
    local tank = c[4]
    local main = tank.member.guid
    tank.IL.Schedule:SignUp(id, "signed", "tank")
    w:Advance(5)
    tank.IL.Schedule:SignUp(id, "signed", "tank", nil, "a note") -- a note alone isn't a change
    w:Advance(5)
    tank.IL.Schedule:SignUp(id, "tentative", "tank")
    w:Advance(5)
    o.IL.Schedule:SetOfficerStatus(id, main, "confirmed")
    w:Advance(5)
    o.IL.Schedule:SetGroup(id, main, 2) -- a raid group move isn't logged
    w:Advance(5)
    tank.IL.Schedule:Withdraw(id)
    w:Advance(5)
    tank.IL.Schedule:SignUp(id, "absent", "tank")
    w:Advance(5)
    local h = o.IL.Schedule:History(id, main)
    local seq = {}
    for _, e in ipairs(h) do seq[#seq + 1] = e.who:sub(1, 1) .. ":" .. e.s end
    eq(table.concat(seq, " "), "m:signed m:tentative l:confirmed m:withdrawn m:absent", "the history, in order")
    eq(h[3].by, o.member.guid, "the leader's change says who made it")
    for i = 1, 12 do
        tank.IL.Schedule:SignUp(id, i % 2 == 0 and "late" or "signed", "tank")
        w:Advance(2)
    end
    w:Advance(5)
    local members = 0
    for _, e in ipairs(o.IL.Schedule:History(id, main)) do if e.who == "member" then members = members + 1 end end
    eq(members, 10, "the member's log keeps the last 10")
end)
