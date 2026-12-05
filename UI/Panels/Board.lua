-- The guild board: announcements and polls.
local _, IL = ...
local L = IL.L
local UI = IL.UI

local B = {}
local Board = IL.Board
local POLL_OPTIONS = 6

---------------------------------------------------------------------------
-- New poll form: question, up to POLL_OPTIONS options, how long it stays open.
---------------------------------------------------------------------------
local PF = {}

local function PostPoll()
    local question = strtrim(PF.question:GetText())
    local options = {}
    for _, eb in ipairs(PF.options) do
        local text = strtrim(eb:GetText())
        if text ~= "" then options[#options + 1] = text end
    end
    if question == "" or #options < 2 then
        IL:Print(L["A poll needs a question and at least two options."])
        return
    end
    local ok
    if PF.editing then
        ok = Board:EditPoll(PF.editing, question, options, PF.days)
        if not ok then IL:Print(L["Someone has voted, so the poll can't be changed any more."]) end
    else
        ok = Board:NewPoll(question, options, PF.days)
    end
    if ok then PF.win:Hide() end
end

-- Opens the form empty for a new poll, or filled in to change one nobody has voted on yet (poll). When changing, the
-- duration keeps the poll's closing time unless another is picked.
local function OpenPollForm(poll)
    -- Set before the form is built: its Duration dropdown draws its label as it is made.
    PF.editing = poll and poll.id
    PF.closes = poll and poll.d.closes
    PF.days = not poll and 3 or nil
    if not PF.win then
        local win = UI:FormWindow("IronLedgerNewPoll", L["New Poll"], 470, 400)
        PF.win = win
        local form = UI:Form(win, 100)
        PF.question = form:Edit(L["Question"], 320, { maxLetters = 120 })
        PF.options = {}
        for i = 1, POLL_OPTIONS do PF.options[i] = form:Edit(format(L["Option %d"], i), 320, { maxLetters = 60 }) end
        PF.duration = form:Dropdown(L["Duration"], 200, function()
            if not PF.days then return format(L["Unchanged (closes %s)"], IL.Time.Server(PF.closes, "%d %b %H:%M")) end
            return format(L["%d day(s)"], PF.days)
        end, function()
            local items = {}
            if PF.editing then
                items[1] = { text = format(L["Unchanged (closes %s)"], IL.Time.Server(PF.closes, "%d %b %H:%M")),
                    checked = PF.days == nil, onSelect = function() PF.days = nil end }
            end
            for _, days in ipairs(Board.DURATIONS) do
                items[#items + 1] = { text = format(L["%d day(s)"], days), checked = PF.days == days,
                    onSelect = function() PF.days = days end }
            end
            return items
        end)
        PF.ok = form:Buttons(L["Post Poll"], PostPoll)
    end
    PF.win.title:SetText(poll and L["Edit Poll"] or L["New Poll"])
    PF.ok:SetLabel(poll and L["Save"] or L["Post Poll"])
    PF.question:SetText(poll and poll.d.question or "")
    for i, eb in ipairs(PF.options) do eb:SetText(poll and poll.d.options[i] or "") end
    PF.duration:Refresh()
    PF.win:Show()
    PF.question:SetFocus()
end

---------------------------------------------------------------------------
-- New announcement form: title, text, pinned.
---------------------------------------------------------------------------
local AF = {}

-- Opens the form empty for a new announcement, or filled in to change one (post).
local function OpenAnnouncementForm(post)
    if not AF.win then
        local win = UI:FormWindow("IronLedgerNewAnnouncement", L["New Announcement"], 470, 300)
        AF.win = win
        local form = UI:Form(win, 100)
        AF.title = form:Edit(L["Title"], 320, { maxLetters = 80 })
        AF.text = form:Multiline(L["Text"], 320, 130)
        AF.pinned = form:Check(nil, L["Pin to the Top"])
        AF.ok = form:Buttons(L["Post"], function()
            local title, text = strtrim(AF.title:GetText()), strtrim(AF.text:GetText())
            if title == "" or text == "" then
                IL:Print(L["An announcement needs a title and text."])
                return
            end
            if Board:Post(title, text, AF.pinned:GetChecked() and true or nil, AF.editing) then win:Hide() end
        end)
    end
    AF.editing = post and post.id
    AF.win.title:SetText(post and L["Edit Announcement"] or L["New Announcement"])
    AF.ok:SetLabel(post and L["Save"] or L["Post"])
    AF.title:SetText(post and post.d.title or "")
    AF.text:SetText(post and post.d.text or "")
    AF.pinned:SetChecked(post and post.d.pinned or false)
    AF.win:Show()
    AF.title:SetFocus()
end

-- Clicking a poll's question: officers can change it while nobody has voted, close it early, or delete it.
local function PollMenu(r)
    if not IL.Perm:Me("board.post") then return end
    local items = {}
    if Board:CanEditPoll(r.poll.id) then
        items[#items + 1] = { text = L["Edit"], onSelect = function() OpenPollForm(r.poll) end }
    end
    if not r.closed then
        items[#items + 1] = { text = L["Close Now"], onSelect = function() Board:ClosePoll(r.poll.id) end }
    end
    items[#items + 1] = { text = L["Delete"], onSelect = function()
        UI:Confirm(L["Delete Poll"], format(L["Delete the poll \"%s\" and its votes?"], r.poll.d.question),
            function() Board:DeletePoll(r.poll.id) end)
    end }
    UI:OpenMenu(B.polls, items, 140)
end

-- Two columns: announcements on the left (LEFT_W wide), polls on the right, each the panel's full height.
local LEFT_W = 380

-- The announcements list: title, and the start of the text under it.
local function BuildAnnouncements(f)
    local head = UI:Heading(f, L["Announcements"], LEFT_W)
    head:SetPoint("TOPLEFT", 4, -4)
    -- The list: title, and the start of the text under it. Click one to read it in full below.
    local function PostMenu(r)
        UI:OpenMenu(B.posts, {
            { text = L["Edit"], onSelect = function() OpenAnnouncementForm(r) end },
            { text = r.d.pinned and L["Unpin"] or L["Pin"], onSelect = function() Board:Post(r.d.title, r.d.text, not r.d.pinned, r.id) end },
            { text = L["Delete"], onSelect = function() UI:Confirm(L["Delete Announcement"], L["Delete this announcement?"], function() Board:DeletePost(r.id) end) end },
        }, 140)
    end
    B.posts = UI:List(f, {
        selectable = true, rowHeight = 40,
        columns = {
            { title = L["When"], width = 64, get = function(r) return IL.Time.Server(r.ts, "%d %b"), 0.7, 0.7, 0.7 end },
            { title = L["Announcement"], width = 0, get = function(r)
                local new = r.ts > (B.seenBefore or 0) and (" " .. UI.Color("alert", L["new"])) or ""
                return (r.d.pinned and UI:AccentCode() .. "[" .. L["pinned"] .. "]|r " or "") .. r.d.title .. new
                    .. "\n" .. UI.Color("dim", r.d.text:gsub("\n", " "))
            end },
        },
        tooltip = function(tt)
            if not IL.Perm:Me("board.post") then return false end
            tt:AddLine(L["Right-click to edit, pin or delete."], 0.6, 0.8, 1)
        end,
        onClick = function(r, button)
            B.sel = r.id
            if button == "RightButton" and IL.Perm:Me("board.post") then PostMenu(r) end
            B.refreshReader()
        end,
    })
    B.posts:SetPoint("TOPLEFT", 4, -26)
    B.posts:SetSize(LEFT_W, 210)
    B.posts.empty:SetText(L["No announcements yet."])
end

-- The reading pane under the list, and the New Announcement button.
local function BuildReader(f)
    -- Reading pane: the selected announcement in full, scrolling when it's long.
    local pane = CreateFrame("Frame", nil, f, "BackdropTemplate")
    pane:SetPoint("TOPLEFT", B.posts, "BOTTOMLEFT", 0, -8)
    pane:SetPoint("BOTTOMLEFT", 4, 32)
    pane:SetWidth(LEFT_W)
    UI:Skin(pane, "panel")
    B.readTitle = UI:Text(pane, "title")
    B.readTitle:SetPoint("TOPLEFT", 10, -8)
    B.readTitle:SetPoint("RIGHT", -10, 0)
    B.readBy = UI:Text(pane, "small")
    B.readBy:SetPoint("TOPLEFT", B.readTitle, "BOTTOMLEFT", 0, -3)
    B.readBy:SetTextColor(unpack(UI.colors.dim))
    local scroll = CreateFrame("ScrollFrame", "IronLedgerBoardReader", pane, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 10, -48)
    -- The text stops short of the bar's column, which is wider under the game's art (UI:BarGutter).
    local function Gutter() scroll:SetPoint("BOTTOMRIGHT", -(UI:BarGutter() + 4), 8) end
    Gutter()
    UI:OnSkinChanged(Gutter)
    local body = CreateFrame("Frame", nil, scroll)
    body:SetSize(LEFT_W - 40, 10)
    scroll:SetScrollChild(body)
    UI:AttachScrollbar(scroll, scroll.ScrollBar or _G["IronLedgerBoardReaderScrollBar"], pane, { top = 48, bottom = 8 },
        body)
    B.readText = UI:Text(body, "normal")
    B.readText:SetPoint("TOPLEFT")
    B.readText:SetWidth(LEFT_W - 40)
    B.readText:SetWordWrap(true)
    B.readText:SetJustifyV("TOP")
    B.readBody = body

    function B.refreshReader()
        local post = B.sel and IL.Sync:Get("posts", B.sel)
        if not post or post.del then
            B.readTitle:SetText("")
            B.readBy:SetText("")
            B.readText:SetText(IL.Board:Posts()[1] and "" or L["Announcements from officers show here."])
            return
        end
        B.readTitle:SetText(post.d.title)
        B.readBy:SetText(format(L["Posted by %s, %s"], IL.Roster:Name(post.own), IL.Time.Server(post.ts)))
        B.readText:SetText(post.d.text)
        B.readBody:SetHeight(math.ceil(B.readText:GetStringHeight()) + 4)
    end

    B.post = UI:Button(f, L["New Announcement"], 150, 22, function() OpenAnnouncementForm(nil) end)
    B.post:SetPoint("BOTTOMLEFT", 4, 4)
end

-- The polls column.
local function BuildPolls(f)
    local X = 4 + LEFT_W + 16
    B.pHead = UI:Heading(f, L["Polls"])
    B.pHead:SetPoint("TOPLEFT", X, -4)
    B.polls = UI:List(f, {
        columns = {
            { title = L["Poll"], width = 230, get = function(r)
                if r.poll then return r.poll.d.question, unpack(UI.colors.gold) end
                -- A closed poll's winning option (or tied options) is marked and in green.
                if r.closed and r.leader then return "   " .. r.text .. "  " .. L["(winner)"], unpack(UI.colors.good) end
                return "   " .. r.text, 0.85, 0.85, 0.85
            end },
            { title = L["Votes"], width = 120, get = function(r)
                if r.poll then
                    local left = r.closed and L["closed"] or format(L["%dd left"], math.ceil((r.closes - GetServerTime()) / 86400))
                    return format(L["%s, %d votes"], left, r.total), unpack(UI.colors.dim)
                end
                local pct = r.total > 0 and format(" (%d%%)", math.floor(r.count * 100 / r.total + 0.5)) or ""
                return r.count .. pct .. (r.mine and " " .. UI:AccentCode() .. "<|r" or "")
            end },
            { title = "", width = 0, get = function(r)
                if r.poll or r.total == 0 then return "" end
                return string.rep("|", math.floor(r.count * 30 / r.total)), 0.78, 0.63, 0.31
            end },
        },
        tooltip = function(tt, r)
            if r.poll then
                tt:AddLine(r.poll.d.question, 1, 0.82, 0, true)
                tt:AddLine(r.closed and format(L["Closed %s"], IL.Time.Server(r.closes))
                    or format(L["Closes %s"], IL.Time.Server(r.closes)), 0.7, 0.7, 0.7)
                if IL.Perm:Me("board.post") then
                    tt:AddLine(Board:CanEditPoll(r.poll.id) and L["Click to edit, close or delete it."]
                        or L["Click to close or delete it."], 0.6, 0.8, 1)
                end
            elseif not r.closed then
                tt:AddLine(r.mine and L["Your vote. Click another option to change it."] or L["Click to vote for this."], 0.6, 0.8, 1, true)
            else
                return false
            end
        end,
        onClick = function(r)
            if r.poll then PollMenu(r) elseif not r.closed then Board:Vote(r.pollId, r.choice) end
        end,
    })
    B.polls:SetPoint("TOPLEFT", X, -26)
    B.polls:SetPoint("BOTTOMRIGHT", -4, 32)
    B.newPoll = UI:Button(f, L["New Poll"], 110, 22, function() OpenPollForm() end)
    B.newPoll:SetPoint("BOTTOMLEFT", X, 4)
    -- Polls closed more than Board.RECENT_DAYS ago leave the board for the history, which this button switches to.
    B.history = UI:Button(f, L["Poll History"], 130, 22, function()
        B.showHistory = not B.showHistory
        B.refreshPolls()
    end)
    B.history:SetPoint("BOTTOMRIGHT", -4, 4)
end

function B.refreshPolls()
    B.pHead:SetText(B.showHistory and L["Poll History"] or L["Polls"])
    B.history:SetLabel(B.showHistory and L["Current Polls"] or L["Poll History"])
    B.polls.empty:SetText(B.showHistory and format(L["No polls closed more than %d days ago."], Board.RECENT_DAYS)
        or L["No polls yet."])
    local rows, now = {}, GetServerTime()
    for _, poll in ipairs(Board:Polls(B.showHistory)) do
        local closed = now > poll.d.closes
        local counts, total = Board:Results(poll.id)
        local leaders = Board:Leaders(poll.id)
        rows[#rows + 1] = { poll = poll, closes = poll.d.closes, closed = closed, total = total }
        local mine = Board:MyVote(poll.id)
        for i, text in ipairs(poll.d.options) do
            rows[#rows + 1] = { pollId = poll.id, choice = i, text = text, count = counts[i] or 0, total = total,
                mine = mine == i, closed = closed, leader = leaders[i] }
        end
    end
    B.polls:SetRows(rows)
end

UI:RegisterPanel({
    id = "board", group = "guild", title = L["Board"], order = 41,
    listens = { "posts", "polls", "pollVotes" },
    build = function(f)
        BuildAnnouncements(f)
        BuildReader(f)
        BuildPolls(f)
        B.frame = f
    end,
    refresh = function()
        if not B.frame then return end
        local can = IL.Perm:Me("board.post")
        B.post:SetActive(can)
        B.newPoll:SetActive(can)
        local posts = Board:Posts()
        -- What was new when the page opened stays marked new while it's open.
        B.seenBefore = B.seenBefore or IL.DB:State("Board").seen or 0
        local found = false
        for _, p in ipairs(posts) do if p.id == B.sel then found = true end end
        if not found then B.sel = posts[1] and posts[1].id end
        B.posts.selected = nil
        for _, p in ipairs(posts) do if p.id == B.sel then B.posts.selected = p end end
        B.posts:SetRows(posts)
        B.refreshReader()
        Board:MarkSeen()
        B.refreshPolls()
    end,
})
