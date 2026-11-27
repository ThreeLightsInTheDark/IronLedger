-- Announcements and polls (spec 3.10). Officers post; members vote once per poll (one vote per main, changeable
-- until the poll closes).
local _, IL = ...
local L = IL.L
local Board = IL:NewModule("Board")

function Board:OnInit()
    -- id = new id; d = { title, text, pinned }
    IL.Sync:RegisterDataset("posts", {
        class = "officer", capability = "board.post", retention = IL.Settings:Get("retentionDays") * 86400,
        validate = function(rec)
            return type(rec.d.title) == "string" and #rec.d.title <= 80 and type(rec.d.text) == "string" and #rec.d.text <= 1500
        end,
    })
    -- id = new id; d = { question, options = { text, ... }, closes }
    IL.Sync:RegisterDataset("polls", {
        class = "officer", capability = "board.post",
        validate = function(rec)
            return type(rec.d.question) == "string" and type(rec.d.options) == "table" and #rec.d.options >= 2
                and #rec.d.options <= 10 and type(rec.d.closes) == "number"
        end,
    })
    -- id = poll id .. ":" .. main short GUID; d = { poll, choice }
    IL.Sync:RegisterDataset("pollVotes", {
        class = "member",
        validate = function(rec)
            if type(rec.d.poll) ~= "string" or type(rec.d.choice) ~= "number" then return false end
            local poll = IL.Sync:Get("polls", rec.d.poll)
            return not poll or (rec.ts <= poll.d.closes and rec.d.choice >= 1 and rec.d.choice <= #poll.d.options)
        end,
    })
end

function Board:Posts()
    local list = IL.Sync:Query("posts")
    table.sort(list, function(a, b)
        if (a.d.pinned or false) ~= (b.d.pinned or false) then return a.d.pinned == true end
        return a.ts > b.ts
    end)
    return list
end

function Board:Post(title, text, pinned, id)
    return IL.Sync:Put("posts", id or IL.Sync:NewId(), { title = title, text = text, pinned = pinned or nil })
end

function Board:DeletePost(id) return IL.Sync:Delete("posts", id) end

Board.DURATIONS = { 1, 2, 3, 5, 7, 14 }  -- days a poll can stay open

Board.RECENT_DAYS = 7  -- a closed poll stays on the board this long, then shows only in the poll history

-- The board's polls: open ones first, closing soonest; then ones closed in the last RECENT_DAYS, most recently closed
-- first. history = true gives the older closed polls instead, most recently closed first.
function Board:Polls(history)
    local now = GetServerTime()
    local cutoff = now - Board.RECENT_DAYS * 86400
    local list = IL.Sync:Query("polls", function(p)
        local old = p.d.closes <= cutoff
        return (history and old) or (not history and not old)
    end)
    table.sort(list, function(a, b)
        local oa, ob = a.d.closes > now, b.d.closes > now
        if oa ~= ob then return oa end
        if oa then return a.d.closes < b.d.closes end
        return a.d.closes > b.d.closes
    end)
    return list
end

function Board:NewPoll(question, options, days)
    return IL.Sync:Put("polls", IL.Sync:NewId(), { question = question, options = options,
        closes = GetServerTime() + days * 86400 })
end

-- Changes a poll's question, options and (days, when given) how long it stays open from now. Only while nobody has
-- voted, so no vote can end up on a changed or moved option.
function Board:EditPoll(id, question, options, days)
    local poll = IL.Sync:Get("polls", id)
    if not poll or select(2, Board:Results(id)) > 0 then return false end
    return IL.Sync:Put("polls", id, { question = question, options = options,
        closes = days and (GetServerTime() + days * 86400) or poll.d.closes })
end

function Board:CanEditPoll(id)
    return IL.Perm:Me("board.post") and select(2, Board:Results(id)) == 0
end

-- Ends voting now; the results stay visible.
function Board:ClosePoll(id)
    local poll = IL.Sync:Get("polls", id)
    if not poll then return false end
    local d = IL.Util.Copy(poll.d)
    d.closes = GetServerTime()
    return IL.Sync:Put("polls", id, d)
end

function Board:DeletePoll(id) return IL.Sync:Delete("polls", id) end

function Board:Vote(pollId, choice)
    local main = IL.Roster:Main(IL.Roster.me)
    return IL.Sync:Put("pollVotes", pollId .. ":" .. IL.Util.ShortGuid(main), { poll = pollId, choice = choice })
end

function Board:MyVote(pollId)
    local rec = IL.Sync:Get("pollVotes", pollId .. ":" .. IL.Util.ShortGuid(IL.Roster:Main(IL.Roster.me)))
    return rec and rec.d.choice
end

-- The leading options: { [choice] = true } for every option with the most votes (none when nobody voted).
function Board:Leaders(pollId)
    local counts, total = Board:Results(pollId)
    local best, out = 0, {}
    for _, n in pairs(counts) do best = math.max(best, n) end
    if total == 0 then return out end
    for choice, n in pairs(counts) do if n == best then out[choice] = true end end
    return out
end

-- { [choice] = count }, total
function Board:Results(pollId)
    local counts, total = {}, 0
    IL.Sync:Each("pollVotes", function(rec)
        if rec.d.poll == pollId then
            counts[rec.d.choice] = (counts[rec.d.choice] or 0) + 1
            total = total + 1
        end
    end)
    return counts, total
end

-- The newest post's time, for the "new announcement" notice.
function Board:OnGuildReady()
    local state = IL.DB:State("Board")
    C_Timer.After(25, function()
        local newest = Board:Posts()[1]
        if newest and newest.ts > (state.seen or 0) then
            IL:Print(format(L["New guild announcement: %s"], newest.d.title))
        end
    end)
end

function Board:MarkSeen()
    local newest = Board:Posts()[1]
    if newest then IL.DB:State("Board").seen = newest.ts end
end
