-- Attendance: each main's figures for the current tier, filterable by team.
local _, IL = ...
local L = IL.L
local UI = IL.UI
local P = {}

UI:RegisterPanel({
    id = "attendance", group = "raids", title = L["Attendance"], order = 12,
    listens = { "attendance", "events", "signups", "rosters", "teams", "settings" },
    build = function(f)
        local head = UI:Heading(f, L["Attendance This Tier"])
        head:SetPoint("TOPLEFT", 4, -4)
        P.team = UI:TeamDropdown(f, 180, function() return P.teamId end, function(id) P.teamId = id end,
            { none = L["All Teams"] })
        P.team:SetPoint("TOPLEFT", 4, -26)
        P.team.Refresh = function(s)
            s.text:SetText(P.teamId and IL.Teams:Name(P.teamId) or L["All Teams"])
            P.refresh()
        end
        P.since = UI:Text(f, "small")
        P.since:SetPoint("LEFT", P.team, "RIGHT", 10, 0)
        P.since:SetTextColor(unpack(UI.colors.dim))
        P.list = UI:List(f, {
            sortable = true,
            columns = {
                UI:PlayerColumn(L["Player"], 190, function(r) return r.main end, { label = true }),
                { title = L["Attendance"], width = 80, get = function(r)
                    local p = r.s.percent
                    return p .. "%", p >= 85 and 0.35 or 1, p >= 70 and 0.85 or 0.4, 0.35
                end },
                { title = L["Raids"], width = 70, sort = function(r) return r.s.attended end, get = function(r) return r.s.attended .. "/" .. r.s.expected end },
                { title = L["Late"], width = 50, get = function(r) return tostring(r.s.late) end },
                { title = L["Left Early"], width = 70, get = function(r) return tostring(r.s.leftEarly) end },
                { title = L["Absences"], width = 70, get = function(r) return tostring(r.s.absences) end },
                { title = L["No-Shows"], width = 70, get = function(r)
                    return tostring(r.s.noShows), r.s.noShows > 0 and 1 or 0.8, r.s.noShows > 0 and 0.4 or 0.8, 0.4
                end },
                { title = L["Last Raid"], width = 0, sort = function(r) return r.s.last end, get = function(r)
                    return r.s.last and IL.Time.Server(r.s.last, "%a %d %b") or "", 0.7, 0.7, 0.7
                end },
            },
        })
        P.list:SetPoint("TOPLEFT", 4, -54)
        P.list:SetPoint("BOTTOMRIGHT", -4, 24)
        local hint = UI:Text(f, "small")
        hint:SetPoint("BOTTOMLEFT", 4, 4)
        hint:SetText(L["Absences were marked ahead of time; no-shows weren't. Set the tier start in Settings."])
        hint:SetTextColor(unpack(UI.colors.dim))
        P.frame = f
    end,
    refresh = function() P.refresh() end,
})

function P.refresh()
    if not P.frame then return end
    local rows = {}
    for main, s in pairs(IL.Attendance:AllStats()) do
        if not P.teamId or IL.Teams:IsMember(P.teamId, main) then rows[#rows + 1] = { main = main, s = s } end
    end
    table.sort(rows, function(a, b)
        if a.s.percent ~= b.s.percent then return a.s.percent > b.s.percent end
        return IL.Roster:Name(a.main) < IL.Roster:Name(b.main)
    end)
    P.list:SetRows(rows)
    local start = IL.Settings:Get("tierStart")
    P.since:SetText(start > 0 and format(L["since %s"], IL.Time.Server(start, "%d %b %Y")) or L["all raids (tier start not set)"])
end
