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
    local why = c[4].IL.FiftyFifty:RefundReasons(round)
    local alice = why["Alice-IronRealm"] or why["Alice"]
    local bob = why["Bob-IronRealm"] or why["Bob"]
    truthy(alice:find("whole ticket", 1, true) and not alice:find("at most", 1, true), "Alice: a remainder only")
    truthy(bob:find("at most 3", 1, true) and not bob:find("whole ticket", 1, true), "Bob: over the maximum only")
    truthy(why["Stranger-OtherRealm"]:find("roster", 1, true), "stranger: not a member")
    -- The refund mail carries the reason.
    runner.money = 1000 * G
    runner:Event("MAIL_SHOW")
    truthy(runner.IL.FiftyFifty:Refund(round, "Stranger-OtherRealm", 10 * G), "refund mailed")
    truthy(runner.sent[1].body:find("not in the guild's roster", 1, true), "with why in the mail")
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

test("entering at the mailbox: one click mails the fee, capped by the maximum and the gold carried", function(w)
    local c, runner = Setup(w)
    local alice = c[3]
    local F = alice.IL.FiftyFifty
    eq(F:Entry(), nil, "nothing to enter with no round open")
    local id = runner.IL.FiftyFifty:Open(math.floor(w.now) + 86400)
    w:Advance(10)
    alice.money = 25 * G
    local e = F:Entry()
    eq(e.runner, runner.member.guid, "mailed to the Runner")
    eq(e.left, 3, "three tickets to buy")
    eq(e.can, 2, "gold for two")
    falsy(F:Enter(1), "not away from a mailbox")
    alice:Event("MAIL_SHOW")
    truthy(F:AtMailbox(), "at the mailbox")
    falsy(F:Enter(3), "not more than the gold pays for")
    truthy(F:Enter(2), "two tickets mailed")
    w:Advance(2)
    eq(#alice.sent, 1, "one mail")
    eq(alice.sent[1].money, 20 * G, "two fees")
    eq(alice.sent[1].to, runner.member.name, "to the Runner by name")
    e = F:Entry()
    eq(e.bought, 2, "counted before the Runner collects")
    eq(e.pending, 2, "and shown as not collected")
    eq(e.can, 0, "no gold for a third")
    -- The Runner collects: the entry is recorded and no longer pending.
    runner.inbox = { { sender = alice.member.name, money = 20 * G } }
    runner.IL.FiftyFifty:Collect()
    w:Advance(10)
    alice.money = 100 * G
    e = F:Entry()
    eq(e.bought, 2, "still two")
    eq(e.pending, 0, "collected")
    eq(e.can, 1, "one left under the maximum of 3")
    truthy(F:Enter(1), "the third")
    w:Advance(2)
    eq(F:Entry().left, 0, "at the maximum")
    falsy(F:Enter(1), "no fourth")
    eq(runner.IL.FiftyFifty:Runner(), nil, "the only Runner has nobody to mail")
    -- Not This Round lasts for the round only.
    local bob = c[4].IL.FiftyFifty
    c[4].money = 100 * G
    bob:SkipRound()
    truthy(bob:Entry().skip, "skipped")
    alice:Event("MAIL_CLOSED")
    falsy(F:AtMailbox(), "mailbox closed")
    eq(alice.IL.Sync:Get("fiftyRounds", id).d.state, "open", "round untouched")
end)
