--[[
The 50/50 raffle (spec 3.9). Members mail gold to the 50/50 Runner (a role, not a name in code). At the mailbox the
Runner presses Collect: each mail with gold is recorded the moment its gold is taken, so nothing is counted twice.
A member who opens a mailbox while a round is open is offered the entry (UI/Panels/FiftyFifty.lua) and mails the fee
with one click.

A round: open -> closed (entries frozen, checksum posted) -> drawn (a server /roll picks the ticket) -> paid.
Tickets per main = floor(gold sent this round / fee), capped; remainders, gold over the cap and gold from
non-members go on the refund list. Anyone can check the draw: the frozen ticket list and the roll are both synced.
]]
local _, IL = ...
local L = IL.L
local Fifty = IL:NewModule("FiftyFifty")

local G = L["50/50"]
IL.Settings:Register("fiftyFee", { default = 10 * 10000, type = "money", min = 1, max = 100000 * 10000, group = G,
    capability = "fifty.admin", label = L["Entry fee per ticket"] })
IL.Settings:Register("fiftyMax", { default = 5, type = "number", min = 1, max = 1000, group = G,
    capability = "fifty.admin", label = L["Most tickets one person can buy per round"] })
IL.Settings:Register("fiftyShare", { default = 50, type = "number", min = 0, max = 100, group = G,
    capability = "fifty.admin", label = L["Guild's share of the pot (%)"] })
IL.Settings:Register("fiftyGraceMinutes", { default = 90, type = "number", min = 0, max = 1440, group = G,
    capability = "fifty.admin", label = L["Minutes after closing that arriving mail still counts"] })
IL.Settings:Register("fiftyCloseDay", { default = 1, type = "choice", group = G, capability = "fifty.admin",
    label = L["Weekly draw day (server time)"],
    choices = { { 1, L["Sunday"] }, { 2, L["Monday"] }, { 3, L["Tuesday"] }, { 4, L["Wednesday"] },
        { 5, L["Thursday"] }, { 6, L["Friday"] }, { 7, L["Saturday"] } } })
IL.Settings:Register("fiftyCloseHour", { default = 20, type = "number", min = 0, max = 23, group = G,
    capability = "fifty.admin", label = L["Weekly draw hour (server time, 0-23)"] })
IL.Settings:Register("fiftyBank", { default = "", type = "string", group = G, capability = "fifty.admin",
    label = L["Mail the guild's share to this character (empty: Runner keeps it)"] })

local function CanRun(guid)
    return IL.Perm:Has(guid, "fifty.admin") or IL.Perm:HasRole(guid, "fiftyRunner")
end
Fifty.CanRun = function(_, guid) return CanRun(guid or IL.Roster.me) end

function Fifty:OnInit()
    -- id = round id; d = { opened, closes, fee, max, share, state, frozen, checksum, total, roll, winner, payout,
    --                     guildAmount, paidAt, guildPaidAt }
    IL.Sync:RegisterDataset("fiftyRounds", {
        class = "high", capability = "fifty.admin", canWrite = CanRun,
        validate = function(rec)
            local d = rec.d
            return type(d.closes) == "number" and type(d.fee) == "number" and type(d.state) == "string"
        end,
    })
    -- id = round id .. ":" .. entry id; d = { round, sender (name), guid (nil if not a member), money, ts, arrived }
    IL.Sync:RegisterDataset("fiftyEntries", {
        class = "high", capability = "fifty.admin", canWrite = CanRun,
        validate = function(rec) return type(rec.d.round) == "string" and type(rec.d.money) == "number" end,
    })
    -- id = round id .. ":" .. sender name; d = { amount, paidAt }
    IL.Sync:RegisterDataset("fiftyRefunds", {
        class = "high", capability = "fifty.admin", canWrite = CanRun,
        validate = function(rec) return type(rec.d.amount) == "number" end,
    })
    IL.Export:Register({
        id = "fifty", label = L["50/50 Rounds"],
        columns = { "round", "closes", "tickets", "pot", "winner", "payout", "guildShare", "roll", "state" },
        rows = function()
            local rows = {}
            for _, r in ipairs(Fifty:Rounds()) do
                local t = Fifty:Tickets(r)
                rows[#rows + 1] = { round = r.id, closes = IL.Time.Server(r.d.closes, "%Y-%m-%d %H:%M"),
                    tickets = t.total, pot = IL.Util.Money(t.total * r.d.fee),
                    winner = r.d.winner and IL.Roster:Name(r.d.winner) or "", payout = r.d.payout and IL.Util.Money(r.d.payout) or "",
                    guildShare = r.d.guildAmount and IL.Util.Money(r.d.guildAmount) or "", roll = r.d.roll or "", state = r.d.state }
            end
            return rows
        end,
    })
    -- One row per ticket, for spinning an online wheel instead of rolling.
    IL.Export:Register({
        id = "fiftyTickets", label = L["50/50 tickets in the current round (for a wheel)"],
        columns = { "ticket", "name" },
        rows = function()
            local round = Fifty:Current() or Fifty:Rounds()[1]
            local rows = {}
            for i, main in ipairs(round and Fifty:Tickets(round).list or {}) do
                rows[#rows + 1] = { ticket = i, name = IL.Roster:Name(main) }
            end
            return rows
        end,
    })
end

---------------------------------------------------------------------------
-- Rounds
---------------------------------------------------------------------------
function Fifty:Rounds()
    local list = IL.Sync:Query("fiftyRounds")
    table.sort(list, function(a, b) return a.d.closes > b.d.closes end)
    return list
end

-- The round taking entries now: open, or closed but inside the grace period and not yet frozen.
function Fifty:Current()
    local now = GetServerTime()
    local grace = IL.Settings:Get("fiftyGraceMinutes") * 60
    for _, r in ipairs(Fifty:Rounds()) do
        if r.d.state == "open" and now <= r.d.closes + grace then return r end
    end
end

-- The next weekly draw time after now, in server time.
function Fifty:NextClose()
    local now = GetServerTime()
    local offset = IL.Time.ServerOffset()
    local t = date("*t", now + offset)
    local day, hour = IL.Settings:Get("fiftyCloseDay"), IL.Settings:Get("fiftyCloseHour")
    local ahead = (day - t.wday) % 7
    local close = IL.Time.FromServer(t.year, t.month, t.day + ahead, hour, 0)
    if close <= now then close = close + 7 * 86400 end
    return close
end

function Fifty:Open(closes)
    if not CanRun(IL.Roster.me) or Fifty:Current() then return false end
    local id = IL.Sync:NewId()
    return IL.Sync:Put("fiftyRounds", id, { opened = GetServerTime(), closes = closes or Fifty:NextClose(),
        fee = IL.Settings:Get("fiftyFee"), max = IL.Settings:Get("fiftyMax"),
        share = IL.Settings:Get("fiftyShare"), state = "open" }) and id
end

local function Edit(round, fn)
    local d = IL.Util.Copy(round.d)
    fn(d)
    return IL.Sync:Put("fiftyRounds", round.id, d)
end

---------------------------------------------------------------------------
-- Tickets and refunds
---------------------------------------------------------------------------
function Fifty:Entries(round)
    local list = IL.Sync:Query("fiftyEntries", function(e) return e.d.round == round.id end)
    table.sort(list, function(a, b) return a.d.ts < b.d.ts end)
    return list
end

-- { total, byMain = { [main] = tickets }, list = { main, ... } (frozen order), refunds = { [sender] = copper } }
function Fifty:Tickets(round)
    if round.d.frozen then
        local byMain = {}
        for _, main in ipairs(round.d.frozen) do byMain[main] = (byMain[main] or 0) + 1 end
        return { total = #round.d.frozen, byMain = byMain, list = round.d.frozen, refunds = round.d.refunds or {} }
    end
    local paid, names, refunds = {}, {}, {}
    for _, e in ipairs(Fifty:Entries(round)) do
        if e.d.guid and IL.Roster:Get(e.d.guid) then
            local main = IL.Roster:Main(e.d.guid)
            paid[main] = (paid[main] or 0) + e.d.money
            names[main] = e.d.sender
        else
            refunds[e.d.sender] = (refunds[e.d.sender] or 0) + e.d.money
        end
    end
    local byMain, list, total = {}, {}, 0
    for main, copper in pairs(paid) do
        local n = math.min(math.floor(copper / round.d.fee), round.d.max)
        local extra = copper - n * round.d.fee
        if extra > 0 then refunds[names[main]] = (refunds[names[main]] or 0) + extra end
        if n > 0 then
            byMain[main] = n
            total = total + n
        end
    end
    local mains = {}
    for main in pairs(byMain) do mains[#mains + 1] = main end
    table.sort(mains)
    for _, main in ipairs(mains) do
        for _ = 1, byMain[main] do list[#list + 1] = main end
    end
    return { total = total, byMain = byMain, list = list, refunds = refunds }
end

-- Why each sender on the refund list is owed gold, as text for the list and the refund mail: { [sender] = text }.
-- Worked out from the round's entries, so it is the same before and after the ticket list is frozen.
function Fifty:RefundReasons(round)
    local fee, max = round.d.fee, round.d.max
    local paid, names, why = {}, {}, {}
    local function Add(sender, text)
        why[sender] = why[sender] and (why[sender] .. "; " .. text) or text
    end
    for _, e in ipairs(Fifty:Entries(round)) do
        if e.d.guid and IL.Roster:Get(e.d.guid) then
            local main = IL.Roster:Main(e.d.guid)
            paid[main] = (paid[main] or 0) + e.d.money
            names[main] = e.d.sender
        elseif not why[e.d.sender] then
            Add(e.d.sender, L["the sender is not in the guild's roster"])
        end
    end
    for main, copper in pairs(paid) do
        if math.floor(copper / fee) > max then
            Add(names[main], format(L["one person can buy at most %d ticket(s) a round"], max))
        end
        if copper % fee > 0 then
            Add(names[main], format(L["tickets are %s each and the rest did not make a whole ticket"], IL.Util.Money(fee)))
        end
    end
    return why
end

function Fifty:Refunded(round, sender)
    local rec = IL.Sync:Get("fiftyRefunds", round.id .. ":" .. sender)
    return rec and rec.d.paidAt
end

---------------------------------------------------------------------------
-- Collecting at the mailbox. Each mail's gold is recorded as it is taken; the next mail is handled when the
-- inbox updates. A mail without gold, with COD, or with items is left alone.
---------------------------------------------------------------------------
local job

local function NextMoneyMail()
    for i = GetInboxNumItems(), 1, -1 do
        local _, _, sender, _, money, cod, daysLeft, itemCount = GetInboxHeaderInfo(i)
        if money and money > 0 and (cod or 0) == 0 and not itemCount and sender then
            return i, sender, money, daysLeft
        end
    end
end

local function Step()
    if not job then return end
    local round = Fifty:Current()
    if not round then
        IL:Print(L["No 50/50 round is taking entries. Open a round first."])
        job = nil
        return
    end
    local i, sender, money, daysLeft = NextMoneyMail()
    if not i then
        IL:Print(format(L["50/50: collected %d mail(s)."], job.count))
        job = nil
        IL:Changed("fifty")
        return
    end
    job.pending = { index = i, sender = sender, money = money, daysLeft = daysLeft, count = GetInboxNumItems(), round = round.id }
    TakeInboxMoney(i)
end

-- After TakeInboxMoney the inbox updates; if the gold is gone from that mail, record the entry and go on.
local function OnInbox()
    local p = job and job.pending
    if not p then return end
    local _, _, sender, _, money = GetInboxHeaderInfo(p.index)
    if GetInboxNumItems() < p.count or sender ~= p.sender or (money or 0) == 0 then
        job.pending = nil
        job.count = job.count + 1
        local entry = IL.Roster:ByName(p.sender)
        local now = GetServerTime()
        IL.Sync:Put("fiftyEntries", p.round .. ":" .. IL.Sync:NewId(), {
            round = p.round, sender = p.sender, guid = entry and entry.guid, money = p.money, ts = now,
            arrived = p.daysLeft and math.floor(now - (30 - p.daysLeft) * 86400) or nil,
        })
        C_Timer.After(0.3, Step)
    end
end

function Fifty:Collect()
    if job or not CanRun(IL.Roster.me) then return end
    job = { count = 0 }
    Step()
end

function Fifty:Collecting() return job ~= nil end

---------------------------------------------------------------------------
-- Draw and payout
---------------------------------------------------------------------------
function Fifty:Checksum(list)
    return format("%08x", IL.Util.Checksum(list))
end

-- Stops entries and freezes the ticket list. The checksum lets anyone confirm the list wasn't changed later.
function Fifty:Freeze(round)
    local t = Fifty:Tickets(round)
    if t.total == 0 then return false end
    return Edit(round, function(d)
        d.state, d.frozen, d.refunds, d.total = "closed", t.list, t.refunds, t.total
        d.checksum = Fifty:Checksum(t.list)
    end)
end

local function Send(text)
    IL.Util.GuildChat(text)
end

function Fifty:Announce(round)
    local d = round.d
    if d.state == "closed" then
        Send(format(L["[Iron Ledger] 50/50 closed: %d tickets, pot %s. Ticket list checksum %s. Rolling 1-%d next."],
            d.total, IL.Util.Money(d.total * d.fee), d.checksum, d.total))
    elseif d.winner then
        Send(format(L["[Iron Ledger] 50/50 winner: %s (roll %d of %d) wins %s!"], IL.Roster:Name(d.winner), d.roll, d.total,
            IL.Util.Money(d.payout)))
    end
end

function Fifty:WinnerFor(round, roll)
    return round.d.frozen and round.d.frozen[roll]
end

-- From a click: /roll 1-total, then the ticket with that number wins.
function Fifty:Draw(round)
    if round.d.state ~= "closed" then return false end
    IL.Util.Roll(round.d.total, function(roll)
        local fresh = IL.Sync:Get("fiftyRounds", round.id)
        if not fresh or fresh.d.state ~= "closed" then return end
        local pot = fresh.d.total * fresh.d.fee
        local guildAmount = math.floor(pot * fresh.d.share / 100)
        Edit(fresh, function(d)
            d.state, d.roll, d.winner = "drawn", roll, Fifty:WinnerFor(fresh, roll)
            d.guildAmount, d.payout = guildAmount, pot - guildAmount
        end)
        Fifty:Announce(IL.Sync:Get("fiftyRounds", round.id))
    end)
    return true
end

-- Sending gold by mail, from a click while a mailbox is open (any tab of it). onSent runs when the server confirms.
local sending
local atMailbox = false
function Fifty:SendGold(name, copper, subject, onSent, body)
    if sending or not atMailbox then return false end
    sending = onSent
    SetSendMailMoney(copper)
    SendMail(name, subject, (body and body .. "\n\n" or "") .. L["Sent by Iron Ledger"])
    return true
end

---------------------------------------------------------------------------
-- Entering by mail. A member at a mailbox buys tickets with one click: the fee is mailed to a 50/50 Runner. What
-- this account has mailed for the round is kept locally (never synced), because the entry only shows in the round
-- once the Runner has collected it.
---------------------------------------------------------------------------
local function Mine(round)
    local s = IL.DB:State("FiftyFifty")
    if s.round ~= round.id then s.round, s.sent, s.skip = round.id, 0, nil end
    return s
end

function Fifty:AtMailbox() return atMailbox end

-- The Runner entry gold is mailed to: the first one that isn't this character.
function Fifty:Runner()
    for _, guid in ipairs(IL.Perm:Holders("fiftyRunner")) do
        if guid ~= IL.Roster.me and IL.Roster:Get(guid) then return guid end
    end
end

-- What this player can still buy in the open round, or nil when there is nothing to enter: { round, runner, fee,
-- bought (tickets already mailed or recorded), left (up to the cap), can (left, and what the gold carried pays
-- for), pending (mailed but not collected yet), skip (asked not to be prompted again this round) }.
function Fifty:Entry()
    local round, runner = Fifty:Current(), Fifty:Runner()
    if not round or not runner or GetServerTime() >= round.d.closes then return nil end
    local mine = Mine(round)
    local fee = round.d.fee
    local recorded = Fifty:Tickets(round).byMain[IL.Roster:Main(IL.Roster.me)] or 0
    local mailed = math.floor(mine.sent / fee)
    local bought = math.max(recorded, mailed)
    local left = math.max(0, round.d.max - bought)
    local afford = math.max(0, math.floor((GetMoney() - GetSendMailPrice()) / fee))
    return { round = round, runner = runner, fee = fee, bought = bought, left = left, can = math.min(left, afford),
        pending = math.max(0, mailed - recorded), skip = mine.skip == true }
end

-- From a click at a mailbox: mails the fee for n tickets to the Runner.
function Fifty:Enter(n)
    local e = atMailbox and Fifty:Entry()
    if not e or type(n) ~= "number" or n < 1 or n > e.can or n ~= math.floor(n) then return false end
    local round, copper = e.round, n * e.fee
    return Fifty:SendGold(IL.Roster:Get(e.runner).name, copper, L["50/50 entry"], function()
        local mine = Mine(round)
        mine.sent = mine.sent + copper
        IL:Print(format(L["50/50: mailed %s to %s for %d ticket(s). They count once the Runner collects the mail."],
            IL.Util.Money(copper), IL.Roster:Name(e.runner), n))
        IL:Changed("fifty")
    end)
end

-- Stops the mailbox prompt for the rest of this round.
function Fifty:SkipRound()
    local round = Fifty:Current()
    if round then Mine(round).skip = true end
end

function Fifty:PayWinner(round)
    local entry = IL.Roster:Get(round.d.winner)
    if not entry or round.d.paidAt then return false end
    return Fifty:SendGold(entry.name, round.d.payout, L["50/50 winnings"], function()
        Edit(IL.Sync:Get("fiftyRounds", round.id), function(d) d.paidAt = GetServerTime() end)
    end)
end

function Fifty:PayGuildShare(round)
    local bank = IL.Settings:Get("fiftyBank")
    if round.d.guildPaidAt then return false end
    if bank == "" then
        return Edit(round, function(d) d.guildPaidAt = GetServerTime() end)
    end
    return Fifty:SendGold(bank, round.d.guildAmount, L["50/50 guild share"], function()
        Edit(IL.Sync:Get("fiftyRounds", round.id), function(d) d.guildPaidAt = GetServerTime() end)
    end)
end

function Fifty:Refund(round, sender, amount)
    local why = Fifty:RefundReasons(round)[sender]
    return Fifty:SendGold(sender, amount, L["50/50 refund"], function()
        IL.Sync:Put("fiftyRefunds", round.id .. ":" .. sender, { amount = amount, paidAt = GetServerTime() })
    end, why and format(L["Your 50/50 refund of %s: %s."], IL.Util.Money(amount), why))
end

function Fifty:OnGuildReady()
    IL:On("MAIL_INBOX_UPDATE", OnInbox)
    IL:On("MAIL_CLOSED", function()
        job = nil
        atMailbox = false
        IL:Fire("FIFTY_MAILBOX", false)
    end)
    IL:On("MAIL_SHOW", function()
        atMailbox = true
        IL:Fire("FIFTY_MAILBOX", true)
    end)
    IL:On("MAIL_SEND_SUCCESS", function()
        local fn = sending
        sending = nil
        if fn then fn() end
    end)
    IL:On("MAIL_FAILED", function()
        sending = nil
        IL:Changed("fifty")
    end)
    -- Probe 4: taking mail money and sending gold.
    IL.Debug:RegisterProbe("mail", L["At a mailbox with a gold mail in the inbox, run this."], function(done)
        local i, sender, money, daysLeft = NextMoneyMail()
        local details = { inbox = GetInboxNumItems(), found = i ~= nil, sender = sender, money = money, daysLeft = daysLeft }
        if not i then return done(false, L["no gold mail found"], details) end
        local before = GetInboxNumItems()
        TakeInboxMoney(i)
        C_Timer.After(3, function()
            local _, _, s2, _, m2 = GetInboxHeaderInfo(i)
            details.taken = GetInboxNumItems() < before or s2 ~= sender or (m2 or 0) == 0
            done(details.taken, format(L["took money: %s"], tostring(details.taken)), details)
        end)
    end)
    -- Probe 5: how old gold mails are when they arrive.
    IL.Debug:RegisterProbe("maildelay", L["At a mailbox: reports how long ago each gold mail arrived."], function(done)
        local ages = {}
        for i = 1, GetInboxNumItems() do
            local _, _, sender, _, money, _, daysLeft = GetInboxHeaderInfo(i)
            if money and money > 0 then ages[#ages + 1] = { sender = sender, minutes = math.floor((30 - daysLeft) * 1440) } end
        end
        done(#ages > 0, format(L["%d gold mails"], #ages), { ages = ages })
    end)
    -- Probe 6: reading /roll results.
    IL.Debug:RegisterProbe("roll", L["Rolls 1-100 and checks the addon reads the result."], function(done)
        local got = false
        local function Details(roll)
            local entry = IL.Roster:Get(IL.Roster.me)
            return { roll = roll, heard = IL.Util.RollHeard(), unitName = UnitName("player"),
                rosterName = entry and entry.name, format = RANDOM_ROLL_RESULT }
        end
        IL.Util.Roll(100, function(n) got = true; done(true, format(L["read roll %d"], n), Details(n)) end)
        C_Timer.After(5, function() if not got then done(false, L["roll not read"], Details()) end end)
    end)
end
