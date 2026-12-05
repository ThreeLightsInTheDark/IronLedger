-- Home: the page the window opens on. A card each for your next raid, announcements, groups, polls, crafting
-- orders, the loot council, your teams and the 50/50, each with a button to the full page.
local _, IL = ...
local L = IL.L
local UI = IL.UI
local H = { cards = {} }

local COLS, GAP, TOP = 2, 10, 32

-- A card: icon, title and its button in the header, the text below. Placed and sized by Layout.
local function Card(f, key, icon, title, buttonLabel, onClick)
    local c = CreateFrame("Frame", nil, f, "BackdropTemplate")
    UI:Skin(c, "panel")
    c.icon = c:CreateTexture(nil, "ARTWORK")
    c.icon:SetSize(28, 28)
    c.icon:SetPoint("TOPLEFT", 10, -10)
    c.icon:SetTexture("Interface\\Icons\\" .. icon)
    c.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    c.button = UI:Button(c, buttonLabel, 150, 22, onClick)
    c.button:SetPoint("TOPRIGHT", -8, -13)
    c.title = UI:Text(c, "title")
    c.title:SetPoint("LEFT", c.icon, "RIGHT", 8, 0)
    c.title:SetPoint("RIGHT", c.button, "LEFT", -8, 0)
    c.title:SetJustifyH("LEFT")
    c.title:SetWordWrap(false)
    c.title:SetText(title)
    c.body = UI:Text(c, "normal")
    c.body:SetPoint("TOPLEFT", c.icon, "BOTTOMLEFT", 0, -8)
    c.body:SetPoint("BOTTOMRIGHT", -10, 8)
    c.body:SetJustifyH("LEFT")
    c.body:SetJustifyV("TOP")
    c.body:SetWordWrap(true)
    H.cards[#H.cards + 1] = c
    H[key] = c
    return c
end

-- Two columns of cards filling the page, as many rows as they need. A card's text keeps to the lines that fit and
-- ends in "..." when it's longer.
local function Layout()
    local f = H.frame
    local w, h = f:GetSize()
    if w < 100 or h < 100 then return end
    local rows = math.ceil(#H.cards / COLS)
    local cw = (w - 8 - (COLS - 1) * GAP) / COLS
    local ch = (h - TOP - 4 - (rows - 1) * GAP) / rows
    local lineH = UI.Opt("fontSize") + 3
    for i, c in ipairs(H.cards) do
        local col, row = (i - 1) % COLS, math.floor((i - 1) / COLS)
        c:ClearAllPoints()
        c:SetSize(cw, ch)
        c:SetPoint("TOPLEFT", 4 + col * (cw + GAP), -TOP - row * (ch + GAP))
        c.body:SetMaxLines(math.max(1, math.floor((ch - 10 - 28 - 8 - 8) / lineH)))
    end
end

local function Dim(text) return UI.Color("dim", text) end

---------------------------------------------------------------------------
-- What each card says
---------------------------------------------------------------------------
-- A last line for the Next Raid card: what this character still has to use or bring for its consumables profile.
-- Empty when no profile applies to it.
local function Consumables()
    local C = IL.Consumables
    local view = C:View(IL.Roster.me)
    if #view.slots == 0 then return "" end
    local label = "\n" .. L["Consumables"] .. ": "
    if not view.reported then return label .. Dim(L["not checked yet"]) end
    local todo = C:Todo(view)
    if #todo == 0 then return label .. UI.Color("good", L["ready"]) end
    return label .. UI.Color("alert", table.concat(todo, ". "))
end

local function NextRaid()
    local Sch = IL.Schedule
    local e = Sch:NextForMe()
    if not e then return Dim(L["No upcoming raids for your teams."]) end
    local s = Sch:Signup(e.id, IL.Roster:Main(IL.Roster.me))
    local status = s and UI.Color("good", Sch.LABELS[s.d.status]) or UI.Color("bad", L["Not Answered"])
    local open = Sch:IsOpen(e) and "" or ("  " .. Dim(L["signups closed"]))
    return format("%s\n%s\n%s: %s%s", e.d.title, IL.Time.Both(e.d.start), L["Your Signup"], status, open)
        .. Consumables()
end

-- The text of a post on one line, cut to about n characters at a word.
local function Preview(text, n)
    text = text:gsub("%s+", " ")
    if #text <= n then return text end
    local cut = text:sub(1, n):match("^(.*)%s") or text:sub(1, n)
    return cut .. "..."
end

-- The newest announcement with the start of its text, then the titles of the next ones.
local function Announcements()
    local posts = IL.Board:Posts()
    if #posts == 0 then return Dim(L["No announcements yet."]) end
    local seen = IL.DB:State("Board").seen or 0
    local function Title(p)
        local new = p.ts > seen and (" " .. UI.Color("alert", L["new"])) or ""
        return Dim(IL.Time.Server(p.ts, "%d %b")) .. "  " .. p.d.title .. new
    end
    local lines = { Title(posts[1]), UI.Color("light", Preview(posts[1].d.text, 110)) }
    for i = 2, math.min(3, #posts) do lines[#lines + 1] = Title(posts[i]) end
    return table.concat(lines, "\n")
end

local function Polls()
    local now, lines, open, unvoted = GetServerTime(), {}, 0, 0
    for _, poll in ipairs(IL.Board:Polls()) do
        if poll.d.closes > now then
            open = open + 1
            local voted = IL.Board:MyVote(poll.id) ~= nil
            if not voted then unvoted = unvoted + 1 end
            if #lines < 3 then
                lines[#lines + 1] = poll.d.question .. "  " .. (voted and Dim(L["voted"]) or UI.Color("alert", L["not voted"]))
            end
        end
    end
    if open == 0 then return Dim(L["No open polls."]) end
    table.insert(lines, 1, format(L["%d open, %d waiting for your vote"], open, unvoted))
    return table.concat(lines, "\n")
end

local function Crafting()
    local C = IL.Crafting
    local mine, counts, canMake = 0, {}, 0
    for _, o in ipairs(C:Orders()) do
        local status = C:Status(o)
        if IL.Roster:SameMain(o.own, IL.Roster.me) and status ~= "cancelled" and status ~= "done" then
            mine = mine + 1
            counts[status] = (counts[status] or 0) + 1
        elseif status == "open" and C:CanCraft(o) then
            canMake = canMake + 1
        end
    end
    local parts = {}
    for _, status in ipairs({ "open", "claimed", "crafted", "delivered" }) do
        if counts[status] then parts[#parts + 1] = format("%d %s", counts[status], strlower(C.STATUS[status])) end
    end
    local first = mine > 0 and format(L["Your orders: %s"], table.concat(parts, ", ")) or Dim(L["You have no open orders."])
    local second = canMake > 0 and UI.Color("good", format(L["%d open order(s) you can make"], canMake))
        or Dim(L["No open orders you can make."])
    return first .. "\n" .. second
end

local function Council()
    local v = IL.LootCouncil:View()
    if v and not v.closed then
        local waiting = 0
        for _, item in ipairs(v.items) do
            if item.state == "responding" and v.eligible[IL.Roster.me] and not item.mine then waiting = waiting + 1 end
        end
        local text = format(L["Session running: %s, %d item(s)"], v.boss or "", #v.items)
        if waiting > 0 then text = text .. "\n" .. UI.Color("alert", format(L["%d item(s) waiting for your response"], waiting)) end
        return text, true
    end
    local n = 0
    IL.Sync:Each("wishlists", function(rec)
        if IL.Roster:SameMain(rec.d.char, IL.Roster.me) then n = n + #rec.d.items end
    end)
    return Dim(L["No loot council session running."]) .. "\n" .. format(L["%d item(s) on your wishlists"], n), false
end

-- LFG posts up now, then my next group run (or the next one coming up).
local function Groups()
    local G = IL.Groups
    local lfg, lfm = 0, 0
    for _, p in ipairs(G:Posts()) do
        if p.d.kind == "lfg" then lfg = lfg + 1 else lfm = lfm + 1 end
    end
    local lines = {}
    lines[1] = (lfg + lfm > 0) and format(L["%d looking for a group, %d group(s) looking for more"], lfg, lfm)
        or Dim(L["Nobody is posting in Looking for Group."])
    local mineRun, nextRun
    for _, r in ipairs(G:Runs()) do
        if not r.d.cancelled and r.d.start > GetServerTime() then
            nextRun = nextRun or r
            if not mineRun and G:MySignup(r.id) then mineRun = r end
        end
    end
    local r = mineRun or nextRun
    if r then
        local seating = G:Seating(r)
        local label = mineRun and L["Your next run"] or L["Next run"]
        lines[#lines + 1] = format("%s: %s, %s", label, IL.DungeonName(r.d.dungeon, r.d.other),
            IL.Time.Server(r.d.start))
        local status = ""
        if mineRun then
            local main = IL.Roster:Main(IL.Roster.me)
            local waiting = false
            for _, w in ipairs(seating.waiting) do waiting = waiting or w.main == main end
            status = "  " .. (waiting and UI.Color("gold", L["waiting for a seat"]) or UI.Color("good", L["seated"]))
        end
        lines[#lines + 1] = format(L["%d/%d seats"], seating.count, G:Size(r)) .. status
    else
        lines[#lines + 1] = Dim(L["No group runs planned."])
    end
    return table.concat(lines, "\n")
end

local function Teams()
    local T = IL.Teams
    local teams = T:Of(IL.Roster.me)
    if #teams == 0 then return Dim(L["You're not on a raid team yet."]) end
    local lines = {}
    for i = 1, math.min(3, #teams) do
        local t = teams[i]
        local main, off = T:Role(t.id, IL.Roster.me)
        local role = main and T.LABELS[main] or Dim(L["no role set"])
        if off then role = role .. Dim(" / " .. T.LABELS[off]) end
        local lead = T:Leads(t.id, IL.Roster.me) and (" " .. UI.Color("gold", L["(you lead)"])) or ""
        if T:Loots(t.id, IL.Roster.me) then lead = lead .. " " .. UI.Color("gold", L["(you loot)"]) end
        local seat = T:Seat(t.id, IL.Roster.me)
        local as = seat and seat ~= IL.Roster.me and (" " .. Dim(format(L["as %s"], IL.Roster:Name(seat)))) or ""
        lines[#lines + 1] = t.d.name .. ": " .. role .. as .. lead
    end
    return table.concat(lines, "\n")
end

-- The round taking entries (pot, your tickets, when it draws), or else the last draw's winner.
local function Fifty()
    local F = IL.FiftyFifty
    local r = F:Current()
    if r then
        local t = F:Tickets(r)
        local pot = t.total * r.d.fee
        local mine = t.byMain[IL.Roster:Main(IL.Roster.me)] or 0
        local lines = { format(L["Pot %s, %d ticket(s)"], UI.Color("gold", IL.Util.Money(pot)), t.total) }
        if mine > 0 then
            lines[2] = UI.Color("good", format(L["You have %d ticket(s), a %.0f%% chance"], mine, mine * 100 / t.total))
        else
            lines[2] = Dim(format(L["No tickets yet: %s each, up to %d"], IL.Util.Money(r.d.fee), r.d.max))
        end
        lines[3] = format(L["Draw: %s"], IL.Time.Server(r.d.closes))
        return table.concat(lines, "\n")
    end
    local last = F:Rounds()[1]
    if last and last.d.winner then
        return Dim(L["No round open right now."]) .. "\n" .. format(L["Last draw: %s won %s"],
            UI.IconName(last.d.winner), UI.Color("gold", IL.Util.Money(last.d.payout or 0)))
    end
    if last and last.d.state == "closed" then return L["Entries are closed; the draw is coming up."] end
    return Dim(L["No round open right now."])
end

---------------------------------------------------------------------------
-- Panel
---------------------------------------------------------------------------
UI:RegisterPanel({
    id = "home", group = "top", title = L["Home"], order = 0,
    listens = { "events", "signups", "posts", "polls", "pollVotes", "craftOrders", "craftClaims", "recipes",
        "craftPrefs", "lc", "wishlists", "teams", "lfgPosts", "groupRuns", "runSignups", "fiftyRounds", "fiftyEntries",
        "roster", "readiness", "conProfiles", "conAssign" },
    build = function(f)
        H.frame = f
        H.welcome = UI:Text(f, "title")
        H.welcome:SetPoint("TOPLEFT", 6, -4)
        local function Go(id) return function() UI:ShowPanel(id) end end
        Card(f, "raid", "INV_Misc_PocketWatch_01", L["Next Raid"], L["Open Schedule"], Go("schedule"))
        Card(f, "posts", "INV_Letter_15", L["Announcements"], L["Open Board"], Go("board"))
        Card(f, "groups", "Ability_DualWield", L["Groups"], L["Open Groups"], function()
            UI:ShowPanel(H.groupsPage or "lfg")
        end)
        Card(f, "polls", "INV_Misc_Note_01", L["Polls"], L["Open Board"], Go("board"))
        Card(f, "crafting", "Trade_BlackSmithing", L["Crafting Orders"], L["Open Crafting Orders"], Go("crafting"))
        Card(f, "council", "INV_Misc_Bag_10", L["Loot Council"], L["Open Wishlists"], function()
            if H.councilLive then UI:ShowCouncil() else UI:ShowPanel("wishlists") end
        end)
        Card(f, "teams", "INV_BannerPVP_02", L["My Teams"], L["Open Teams"], Go("teams"))
        Card(f, "fifty", "INV_Misc_Coin_17", L["50/50 Raffle"], L["Open 50/50"], Go("fifty"))
        f:SetScript("OnSizeChanged", Layout)
        UI:OnFontsChanged(function() if H.frame:IsVisible() then Layout() end end)
        Layout()
    end,
    refresh = function()
        if not H.frame then return end
        local _, class = UnitClass("player")
        H.welcome:SetText(format(L["Welcome Back, %s"], "|c" .. IL.Util.ClassColor(class) .. UnitName("player") .. "|r"))
        Layout()
        H.raid.body:SetText(NextRaid())
        H.posts.body:SetText(Announcements())
        H.groups.body:SetText(Groups())
        -- With LFG posts up the button opens them, otherwise the runs.
        H.groupsPage = #IL.Groups:Posts() > 0 and "lfg" or "runs"
        H.polls.body:SetText(Polls())
        H.crafting.body:SetText(Crafting())
        local text, live = Council()
        H.councilLive = live
        H.council.body:SetText(text)
        H.council.button:SetLabel(live and L["Open Council Window"] or L["Open Wishlists"])
        H.teams.body:SetText(Teams())
        H.fifty.body:SetText(Fifty())
    end,
})
