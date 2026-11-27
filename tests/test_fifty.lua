-- The 50/50: ticket math, round assignment around closing, and a draw every client can check (spec 3.9).

local function Setup(w)
    local c = w:Guild(4, { names = { "Runner", "Alice", "Bob", "Carol" }, ranks = { 2, 2, 2, 2 } })
    local gm, runner = c[1], c[2]
    gm.IL.Perm:SetRole(runner.member.guid, "fiftyRunner", nil, true)
    gm.IL.Settings:Set("fiftyFee", 10 * 10000)
    gm.IL.Settings:Set("fiftyMax", 3)
    w:Advance(10)
    return c, runner
end

local G = 10000

test("tickets: whole fees count, capped, remainders and non-members refunded", function(w)
    local c, runner = Setup(w)
    local id = runner.IL.FiftyFifty:Open(math.floor(w.now) + 86400)
    truthy(id, "round opened")
    falsy(c[3].IL.FiftyFifty:Open(), "members can't open rounds")
    runner.inbox = {
        { sender = "Alice", money = 25 * G },            -- 2 tickets, 5g back
        { sender = "Bob", money = 50 * G },              -- capped at 3, 20g back
        { sender = "Bob", money = 10 * G },              -- still capped: 10g more back
        { sender = "Stranger-OtherRealm", money = 10 * G }, -- not a member: all back
        { sender = "Carol", money = 10 * G, items = 1 }, -- has items: left alone
    }
    runner.IL.FiftyFifty:Collect()
    w:Advance(10)
    eq(#runner.inbox, 1, "only the item mail left")
    local round = c[4].IL.Sync:Get("fiftyRounds", id)
    local t = c[4].IL.FiftyFifty:Tickets(round)
    eq(t.byMain[c[3].member.guid], 2, "Alice 2")
    eq(t.byMain[c[4].member.guid], 3, "Bob capped at 3")
    eq(t.total, 5, "total")
    eq(t.refunds["Alice-IronRealm"] or t.refunds["Alice"], 5 * G, "Alice refund")
    eq(t.refunds["Bob-IronRealm"] or t.refunds["Bob"], 30 * G, "Bob refund")
    eq(t.refunds["Stranger-OtherRealm"], 10 * G, "stranger refund")
end)

test("mail arriving after closing counts during the grace period only", function(w)
    local c, runner = Setup(w)
    local id = runner.IL.FiftyFifty:Open(math.floor(w.now) + 3600)
    w:Advance(3600 + 30 * 60)
    eq(runner.IL.FiftyFifty:Current().id, id, "still taking entries in the grace period")
    w:Advance(70 * 60)
    eq(runner.IL.FiftyFifty:Current(), nil, "not after it")
    runner.inbox = { { sender = "Alice", money = 10 * G } }
    runner.IL.FiftyFifty:Collect()
    w:Advance(5)
    eq(#runner.inbox, 1, "mail left for the next round")
    local _ = c
end)

test("the draw is frozen, rolled by the server and checkable everywhere", function(w)
    local c, runner = Setup(w)
    local id = runner.IL.FiftyFifty:Open(math.floor(w.now) + 86400)
    runner.inbox = { { sender = "Alice", money = 10 * G }, { sender = "Bob", money = 30 * G } }
    runner.IL.FiftyFifty:Collect()
    w:Advance(10)
    local F = runner.IL.FiftyFifty
    truthy(F:Freeze(runner.IL.Sync:Get("fiftyRounds", id)), "frozen")
    w:Advance(5)
    w.nextRoll = 1
    F:Draw(runner.IL.Sync:Get("fiftyRounds", id))
    w:Advance(10)
    for i = 1, 5 do
        local r = c[i].IL.Sync:Get("fiftyRounds", id)
        eq(r.d.state, "drawn", c[i].member.name .. " state")
        eq(r.d.winner, c[i].IL.FiftyFifty:WinnerFor(r, r.d.roll), c[i].member.name .. " recomputes the winner")
        eq(c[i].IL.FiftyFifty:Checksum(r.d.frozen), r.d.checksum, c[i].member.name .. " checksum matches")
    end
    local r = c[2].IL.Sync:Get("fiftyRounds", id)
    eq(r.d.total, 4, "4 tickets")
    eq(r.d.guildAmount, 20 * G, "guild half")
    eq(r.d.payout, 20 * G, "winner half")
    truthy(runner.chat and #runner.chat >= 1, "winner announced")
end)
