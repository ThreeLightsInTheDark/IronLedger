--[[
Loot history (spec 3.6): the award records the loot council writes ("loot" dataset, Modules/LootCouncil), filters,
per-player counts for the council table, and appeals (policy section 11): a member asks for an explanation of an
award, an officer replies, and both stay on the record.
]]
local _, IL = ...
local L = IL.L
local History = IL:NewModule("LootHistory")
local S = IL.LCSession

function History:OnInit()
    -- id = award id .. ":" .. asker main short GUID; d = { record, text }
    IL.Sync:RegisterDataset("appeals", {
        class = "member",
        validate = function(rec) return type(rec.d.record) == "string" and type(rec.d.text) == "string" and #rec.d.text <= 500 end,
    })
    -- id = appeal id; d = { text }
    IL.Sync:RegisterDataset("appealReplies", {
        class = "officer", capability = "loot.edit",
        validate = function(rec) return type(rec.d.text) == "string" and #rec.d.text <= 500 end,
    })
    IL.Export:Register({
        id = "loot", label = L["Loot History This Tier"],
        columns = { "date", "item", "itemID", "winner", "main", "category", "bis", "reason", "team", "boss",
            "rounds", "escalated", "declined" },
        rows = function()
            local rows = {}
            for _, r in ipairs(History:Records()) do
                local d = r.d
                rows[#rows + 1] = { date = IL.Time.Server(d.ts, "%Y-%m-%d %H:%M"), item = d.item, itemID = d.itemID,
                    winner = IL.Roster:Name(d.winner), main = IL.Roster:Name(d.main), category = d.cat,
                    bis = d.bis and true or false, reason = d.reason, team = IL.Teams:Name(d.team), boss = d.boss,
                    rounds = d.rounds, escalated = d.escalated and true or false, declined = d.declined and true or false }
            end
            return rows
        end,
    })
    -- Awards on this session's team, then "+n" for awards the player won on other teams (an off-night alt team).
    IL.LootCouncil:RegisterColumn({ id = "won", title = L["Won (Tier)"], order = 30, width = 86, get = function(c)
        local v = IL.LootCouncil:View()
        local n = History:Counts(IL.Roster:Main(c.guid), v and v.team)
        local text = format("%d/%d/%d", n.major, n.minor, n.other)
        if n.elsewhere > 0 then text = text .. "  +" .. n.elsewhere end
        return text, 0.9, 0.9, 0.9
    end })
    IL.LootCouncil:RegisterColumn({ id = "last", title = L["Last Won"], order = 31, width = 64, get = function(c)
        local n = History:Counts(IL.Roster:Main(c.guid))
        return n.last and IL.Time.Ago(n.last) or "-", 0.7, 0.7, 0.7
    end })
end

-- Awards since the tier start, newest first. filter(rec) optional.
function History:Records(filter)
    local since = IL.Settings:Get("tierStart")
    local list = IL.Sync:Query("loot", function(r)
        return r.d.ts >= since and (not filter or filter(r))
    end)
    table.sort(list, function(a, b) return a.d.ts > b.d.ts end)
    return list
end

local countCache
local function Tally(c, cat)
    if cat == "major" then c.major = c.major + 1
    elseif cat == "minor" then c.minor = c.minor + 1
    else c.other = c.other + 1 end
end

local function Zero() return { major = 0, minor = 0, other = 0 } end

-- Awards a main received this tier: major and minor main-spec upgrades, everything else, and the latest date. Loot is
-- the player's on every team; with `team`, the three counts are that team's awards, elsewhere is how many they won on
-- other teams and others lists them ({ { team, n } }). Without it, everything counts.
function History:Counts(main, team)
    if not countCache then
        countCache = {}
        for _, r in ipairs(History:Records(function(rec) return not rec.d.declined end)) do
            local c = countCache[r.d.main] or { all = Zero(), byTeam = {} }
            countCache[r.d.main] = c
            Tally(c.all, r.d.cat)
            c.all.last = math.max(c.all.last or 0, r.d.ts)
            if r.d.team then
                c.byTeam[r.d.team] = c.byTeam[r.d.team] or Zero()
                Tally(c.byTeam[r.d.team], r.d.cat)
            end
        end
    end
    local c = countCache[main]
    if not c then
        local z = Zero()
        z.elsewhere, z.others = 0, {}
        return z
    end
    if not team then
        local all = IL.Util.Copy(c.all)
        all.elsewhere, all.others = 0, {}
        return all
    end
    local t = c.byTeam[team] or Zero()
    local out = { major = t.major, minor = t.minor, other = t.other, last = c.all.last, others = {} }
    local total = c.all.major + c.all.minor + c.all.other
    out.elsewhere = total - (t.major + t.minor + t.other)
    for id, n in pairs(c.byTeam) do
        if id ~= team then out.others[#out.others + 1] = { team = id, n = n.major + n.minor + n.other } end
    end
    return out
end

IL:Listen("CHANGED", function(changed)
    if changed.loot or changed.altLinks or changed.settings then countCache = nil end
end)

function History:CategoryLabel(cat)
    return S.LABELS[cat] or cat
end

-- Votes for an award, when this client may see them.
function History:Votes(recordId)
    local rec = IL.Sync:Get("lootVotes", recordId)
    return rec and rec.d.votes
end

---------------------------------------------------------------------------
-- Appeals
---------------------------------------------------------------------------
function History:Appeal(recordId, text)
    local main = IL.Roster:Main(IL.Roster.me)
    return IL.Sync:Put("appeals", recordId .. ":" .. IL.Util.ShortGuid(main), { record = recordId, text = text })
end

function History:Reply(appealId, text)
    return IL.Sync:Put("appealReplies", appealId, { text = text })
end

-- { { appeal, reply } } for a record, or for every record when recordId is nil (the officer queue).
function History:Appeals(recordId)
    local out = {}
    IL.Sync:Each("appeals", function(rec)
        if not recordId or rec.d.record == recordId then
            out[#out + 1] = { appeal = rec, reply = IL.Sync:Get("appealReplies", rec.id) }
        end
    end)
    table.sort(out, function(a, b) return a.appeal.ts > b.appeal.ts end)
    return out
end

function History:OpenAppeals()
    local n = 0
    for _, a in ipairs(History:Appeals()) do if not a.reply then n = n + 1 end end
    return n
end
