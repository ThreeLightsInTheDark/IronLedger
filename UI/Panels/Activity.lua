-- Activity: who has been away, and for how long.
local _, IL = ...
local L = IL.L
local UI = IL.UI

local A = {}

local function Days(seconds)
    if not seconds then return "?" end
    if seconds == 0 then return L["online"] end
    return format(L["%dd"], math.floor(seconds / 86400))
end

UI:RegisterPanel({
    id = "activity", group = "guild", title = L["Activity"], order = 43,
    listens = { "roster", "signups", "attendance" },
    build = function(f)
        local head = UI:Heading(f, L["Member Activity (Mains)"])
        head:SetPoint("TOPLEFT", 4, -4)
        A.inactive = UI:Check(f, L["Only Inactive Members"], function(on) A.only = on; A.refresh() end)
        A.inactive:SetPoint("TOPLEFT", 4, -26)
        A.list = UI:List(f, {
            sortable = true,
            columns = {
                UI:PlayerColumn(L["Member"], 200, function(r) return r.main end),
                { title = L["Last Online"], width = 100, sort = function(r) return r.offline end, get = function(r)
                    local text = Days(r.offline)
                    if IL.Activity:IsInactive(r) then return text, unpack(UI.colors.bad) end
                    return text
                end },
                { title = L["Last Raid"], width = 120, sort = function(r) return r.lastRaid end, get = function(r) return r.lastRaid and IL.Time.Server(r.lastRaid, "%d %b") or "-" end },
                { title = L["Last Signup"], width = 120, sort = function(r) return r.lastSignup end, get = function(r) return r.lastSignup and IL.Time.Ago(r.lastSignup) or "-" end },
                { title = L["Rank"], width = 0, sort = function(r)
                    local e = IL.Roster:Get(r.main)
                    return e and e.rankIndex
                end, get = function(r)
                    local e = IL.Roster:Get(r.main)
                    return e and e.rankName or "", 0.7, 0.7, 0.7
                end },
            },
        })
        A.list:SetPoint("TOPLEFT", 4, -54)
        A.list:SetPoint("BOTTOMRIGHT", -4, 4)
        A.frame = f
    end,
    refresh = function() A.refresh() end,
})

function A.refresh()
    if not A.frame then return end
    local rows = {}
    for _, r in ipairs(IL.Activity:Rows()) do
        if not A.only or IL.Activity:IsInactive(r) then rows[#rows + 1] = r end
    end
    A.list:SetRows(rows)
end
