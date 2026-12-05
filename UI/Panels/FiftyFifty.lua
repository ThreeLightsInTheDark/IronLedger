-- 50/50: the current round's entries for everyone, the Runner's controls at the mailbox, and past rounds. Also the
-- entry window a member is shown on opening a mailbox while a round is open.
local _, IL = ...
local L = IL.L
local UI = IL.UI
local F = IL.FiftyFifty
local P = {}

local STATE = { open = L["Open"], closed = L["Closed - Ready to Draw"], drawn = L["Drawn"] }

local function Round()
    return (P.round and IL.Sync:Get("fiftyRounds", P.round)) or F:Current() or F:Rounds()[1]
end

---------------------------------------------------------------------------
-- Entering at the mailbox: pick a number of tickets and mail the fee to the Runner with one click.
---------------------------------------------------------------------------
local E = {}

-- Why nothing can be entered right now, or nil when it can.
local function Blocked(e)
    if not F:Current() then return L["No 50/50 round is open."] end
    if not F:Runner() then return L["No 50/50 Runner to mail your entry to."] end
    if not e then return L["Entries for this round are closed."] end
    if e.left < 1 then return format(L["You already have the most tickets one person can buy (%d)."], e.round.d.max) end
    if e.can < 1 then return format(L["You don't carry enough gold for a ticket (%s)."], IL.Util.Money(e.fee)) end
    if not F:AtMailbox() then return L["Open a mailbox to enter."] end
end

local function Chosen(e)
    return math.max(1, math.min(e.can, tonumber(E.count:GetText()) or 1))
end

local function ShowCost()
    local e = F:Entry()
    if e then E.cost:SetText(UI.Color("gold", IL.Util.Money(Chosen(e) * e.fee))) end
end

local function BuildEntry()
    local win = UI:FormWindow("IronLedgerFiftyEnter", L["50/50 Raffle"], 360, 190)
    win:Hide()
    E.text = UI:Text(win, "normal")
    E.text:SetPoint("TOPLEFT", 16, -46)
    E.text:SetWidth(328)
    E.text:SetWordWrap(true)
    E.label = UI:Text(win, "normal")
    E.label:SetPoint("BOTTOMLEFT", 16, 56)
    E.label:SetText(L["Tickets"])
    E.count = UI:Edit(win, 44, 22, { numeric = true, maxLetters = 4, onChange = ShowCost,
        onEnter = function() E.ok:Click() end })
    E.count:SetPoint("LEFT", E.label, "RIGHT", 34, 0)
    UI:Stepper(E.count, 1, 1000, function(v)
        local e = F:Entry()
        if e and v > e.can then E.count:SetText(e.can) end
        ShowCost()
    end)
    E.cost = UI:Text(win, "normal")
    E.cost:SetPoint("LEFT", E.count, "RIGHT", 34, 0)
    E.ok = UI:Button(win, L["Mail Entry"], 150, 24, function()
        local e = F:Entry()
        if e and F:Enter(Chosen(e)) then win:Hide() end
    end)
    E.ok:SetPoint("BOTTOMRIGHT", win, "BOTTOM", -6, 14)
    E.skip = UI:Button(win, L["Not This Round"], 150, 24, function()
        F:SkipRound()
        win:Hide()
    end)
    E.skip:SetPoint("BOTTOMLEFT", win, "BOTTOM", 6, 14)
    UI:Tooltip(E.skip, L["Stops this window opening at the mailbox until the next round. The 50/50 page's Enter button still works."])
    E.win = win
end

-- asked: opened from the Enter button, so it shows even after Not This Round and says why when it can't.
local function ShowEntry(asked)
    local e = F:Entry()
    local why = Blocked(e)
    if why then
        if asked then IL:Print(why) end
        return
    end
    if e.skip and not asked then return end
    if not E.win then BuildEntry() end
    local t = F:Tickets(e.round)
    local lines = {
        format(L["The round draws %s. The pot is %s."], IL.Time.Server(e.round.d.closes), UI.Color("gold", IL.Util.Money(t.total * e.fee))),
        format(L["Tickets are %s each, mailed to %s."], IL.Util.Money(e.fee), IL.Roster:Colored(e.runner)),
        e.bought > 0 and format(L["You have %d of %d ticket(s)."], e.bought, e.round.d.max)
            or format(L["You can buy up to %d ticket(s)."], e.round.d.max),
    }
    E.text:SetText(table.concat(lines, "\n"))
    E.win:SetHeight(46 + E.text:GetStringHeight() + 14 + 22 + 18 + 24 + 14)
    E.count:SetText(1)
    ShowCost()
    E.win:Show()
end

IL:Listen("FIFTY_MAILBOX", function(open)
    if open then
        ShowEntry()
    elseif E.win then
        E.win:Hide()
    end
    if P.frame then P.refresh() end
end)

UI:RegisterPanel({
    id = "fifty", group = "economy", title = L["50/50"], order = 62,
    listens = { "fiftyRounds", "fiftyEntries", "fiftyRefunds", "fifty", "settings" },
    build = function(f)
        local head = UI:Heading(f, L["50/50 Raffle"])
        head:SetPoint("TOPLEFT", 4, -4)
        P.enter = UI:Button(f, L["Enter the Round"], 140, 22, function() ShowEntry(true) end)
        P.enter:SetPoint("TOPRIGHT", -4, -30)  -- under the heading's rule, beside the round's info
        UI:Tooltip(P.enter, function(tip)
            tip:AddLine(L["Enter the Round"], 1, 1, 1)
            tip:AddLine(Blocked(F:Entry()) or L["Pick a number of tickets and mail the fee to the 50/50 Runner."], 0.8, 0.8, 0.8, true)
        end)
        P.info = UI:Text(f, "normal")
        P.info:SetPoint("TOPLEFT", 4, -28)
        P.info:SetPoint("RIGHT", -156, 0)  -- clear of the Enter the Round button
        P.info:SetWordWrap(true)
        P.how = UI:Text(f, "small")
        P.how:SetPoint("TOPLEFT", 4, -64)
        P.how:SetPoint("RIGHT", -4, 0)
        P.how:SetWordWrap(true)
        P.how:SetTextColor(unpack(UI.colors.dim))

        P.tickets = UI:List(f, {
            columns = {
                UI:PlayerColumn(L["Player"], 200, function(r) return r.main end),
                { title = L["Tickets"], width = 70, get = function(r) return tostring(r.n) end },
                { title = L["Chance"], width = 0, get = function(r) return format("%.1f%%", r.chance), 0.7, 0.7, 0.7 end },
            },
        })
        P.tickets:SetPoint("TOPLEFT", 4, -96)
        P.tickets:SetSize(380, 260)

        P.refunds = UI:List(f, {
            columns = {
                { title = L["Refund Owed To"], width = 130, get = function(r) return r.sender end },
                { title = L["Amount"], width = 70, get = function(r) return IL.Util.Money(r.amount), unpack(UI.colors.gold) end },
                { title = L["Sent"], width = 40, get = function(r)
                    if r.paid then return L["Yes"], unpack(UI.colors.good) end
                    return L["No"], unpack(UI.colors.bad)
                end },
                -- Cut off when long: hovering shows it in full.
                { title = L["Why"], width = 0, get = function(r) return r.why or "", 0.7, 0.7, 0.7 end },
            },
            onClick = function(r)
                local round = Round()
                if r.paid or not F:CanRun() or not round then return end
                if not F:AtMailbox() then return IL:Print(L["Open a mailbox to mail a refund."]) end
                UI:Confirm(L["Mail Refund"], format(L["Mail %s back to %s?"], IL.Util.Money(r.amount), r.sender)
                    .. (r.why and "\n\n" .. format(L["The mail will say why: %s."], r.why) or ""),
                    function() F:Refund(round, r.sender, r.amount) end)
            end,
        })
        P.refunds:SetPoint("TOPLEFT", P.tickets, "TOPRIGHT", 10, 0)
        P.refunds:SetPoint("RIGHT", -4, 0)
        P.refunds:SetHeight(260)

        -- Runner controls
        local bar = {}
        bar.open = UI:Button(f, L["Open Round"], 100, 22, function() F:Open() end)
        bar.collect = UI:Button(f, L["Collect Entries"], 120, 22, function() F:Collect() end)
        UI:Tooltip(bar.collect, L["Takes the gold from each mail and records it as an entry. Open a mailbox first."])
        bar.freeze = UI:Button(f, L["Close Entries"], 110, 22, function()
            local r = Round()
            if r then UI:Confirm(L["Close Entries"], L["Close entries and freeze the ticket list?"], function()
                if F:Freeze(r) then C_Timer.After(1, function() F:Announce(IL.Sync:Get("fiftyRounds", r.id)) end) end
            end) end
        end)
        bar.draw = UI:Button(f, L["Roll for the Winner"], 140, 22, function()
            local r = Round()
            if r then F:Draw(r) end
        end)
        bar.pay = UI:Button(f, L["Mail Winnings"], 110, 22, function()
            local r = Round()
            if r then F:PayWinner(r) end
        end)
        UI:Tooltip(bar.pay, L["Mails the winner their share. Open a mailbox first."])
        bar.guild = UI:Button(f, L["Guild Share"], 100, 22, function()
            local r = Round()
            if r then F:PayGuildShare(r) end
        end)
        UI:Tooltip(bar.guild, L["Mails the guild's share to the bank character set in Settings (open a mailbox first), or marks it kept."])
        local prev
        for _, key in ipairs({ "open", "collect", "freeze", "draw", "pay", "guild" }) do
            if prev then bar[key]:SetPoint("LEFT", prev, "RIGHT", 6, 0) else bar[key]:SetPoint("TOPLEFT", P.tickets, "BOTTOMLEFT", 0, -8) end
            prev = bar[key]
        end
        P.bar = bar

        local hHead = UI:Heading(f, L["Past Rounds"])
        hHead:SetPoint("TOPLEFT", P.tickets, "BOTTOMLEFT", 0, -40)
        P.history = UI:List(f, {
            sortable = true,
            selectable = true,
            columns = {
                { title = L["Draw"], width = 120, sort = function(r) return r.d.closes end, get = function(r) return IL.Time.Server(r.d.closes, "%d %b %Y") end },
                { title = L["State"], width = 140, get = function(r) return STATE[r.d.state] or r.d.state end },
                { title = L["Tickets"], width = 60, get = function(r) return tostring(F:Tickets(r).total) end },
                { title = L["Winner"], width = 140, get = function(r) return r.d.winner and IL.Roster:Colored(r.d.winner) or "" end },
                { title = L["Won"], width = 90, sort = function(r) return r.d.payout end, get = function(r) return r.d.payout and IL.Util.Money(r.d.payout) or "", unpack(UI.colors.gold) end },
                { title = L["Paid"], width = 0, get = function(r) return r.d.paidAt and L["Yes"] or "" end },
            },
            onClick = function(r) P.round = r.id; P.refresh() end,
        })
        P.history:SetPoint("TOPLEFT", hHead, "BOTTOMLEFT", 0, -6)
        P.history:SetPoint("BOTTOMRIGHT", -4, 4)
        P.frame = f
    end,
    refresh = function() P.refresh() end,
})

function P.refresh()
    if not P.frame then return end
    local r = Round()
    local runners = {}
    for _, g in ipairs(IL.Perm:Holders("fiftyRunner")) do runners[#runners + 1] = IL.Roster:Name(g) end
    local runnerText = #runners > 0 and table.concat(runners, ", ") or L["(not assigned - set the 50/50 Runner role)"]
    local entry = F:Entry()
    P.enter:SetActive(Blocked(entry) == nil)
    P.how:SetText(format(L["To enter, open a mailbox: the addon offers to mail your entry. Or mail gold to %s yourself: %s per ticket, up to %d tickets per person per round. Extra gold is refunded."],
        runnerText, IL.Util.Money(IL.Settings:Get("fiftyFee")), IL.Settings:Get("fiftyMax")))
    local can = F:CanRun()
    local bar = P.bar
    bar.open:SetActive(can and not F:Current())
    local box = F:AtMailbox()
    bar.collect:SetActive(can and box and F:Current() ~= nil and not F:Collecting())
    bar.freeze:SetActive(can and r ~= nil and r.d.state == "open")
    bar.draw:SetActive(can and r ~= nil and r.d.state == "closed")
    bar.pay:SetActive(can and box and r ~= nil and r.d.state == "drawn" and not r.d.paidAt)
    bar.guild:SetActive(can and (box or IL.Settings:Get("fiftyBank") == "") and r ~= nil and r.d.state == "drawn" and not r.d.guildPaidAt)
    for _, b in pairs(bar) do b:SetShown(can) end
    if not r then
        P.info:SetText(L["No 50/50 round yet."])
        P.tickets:SetRows({})
        P.refunds:SetRows({})
        P.history:SetRows({})
        return
    end
    local t = F:Tickets(r)
    local pot = t.total * r.d.fee
    local lines = { format(L["Round closing %s  |  %s  |  %d tickets  |  pot %s (winner gets %s)"], IL.Time.Server(r.d.closes),
        STATE[r.d.state] or r.d.state, t.total, IL.Util.Money(pot), IL.Util.Money(pot - math.floor(pot * r.d.share / 100))) }
    if r.d.checksum then lines[#lines + 1] = format(L["Ticket list checksum: %s"], r.d.checksum) end
    if r.d.winner then
        local ok = F:WinnerFor(r, r.d.roll) == r.d.winner and F:Checksum(r.d.frozen) == r.d.checksum
        lines[#lines + 1] = format(L["Roll %d of %d: %s wins %s  %s"], r.d.roll, r.d.total, IL.Roster:Colored(r.d.winner),
            IL.Util.Money(r.d.payout), ok and UI.Color("good", "(" .. L["verified"] .. ")") or UI.Color("bad", "(" .. L["does not match!"] .. ")"))
    end
    if entry and entry.round.id == r.id and entry.pending > 0 then
        lines[#lines + 1] = UI.Color("gold", format(L["You mailed %d ticket(s) the Runner hasn't collected yet."], entry.pending))
    end
    P.info:SetText(table.concat(lines, "\n"))
    local rows = {}
    for main, n in pairs(t.byMain) do rows[#rows + 1] = { main = main, n = n, chance = t.total > 0 and n * 100 / t.total or 0 } end
    table.sort(rows, function(a, b) return a.n > b.n end)
    P.tickets:SetRows(rows)
    local refunds, why = {}, F:RefundReasons(r)
    for sender, amount in pairs(t.refunds) do
        refunds[#refunds + 1] = { sender = sender, amount = amount, paid = F:Refunded(r, sender), why = why[sender] }
    end
    table.sort(refunds, function(a, b) return a.sender < b.sender end)
    P.refunds:SetRows(refunds)
    local hist = F:Rounds()
    P.history.selected = nil
    for _, h in ipairs(hist) do if h.id == r.id then P.history.selected = h end end
    P.history:SetRows(hist)
end
