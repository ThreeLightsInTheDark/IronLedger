-- The council rep rotation, per team.
local _, IL = ...
local L = IL.L
local UI = IL.UI

local R = {}
local Rot = IL.Rotation

UI:RegisterPanel({
    id = "rotation", group = "loot", title = L["Rep Rotation"], order = 24,
    listens = { "repVolunteers", "repStanding", "repRotation", "roles", "teams" },
    build = function(f)
        local head = UI:Heading(f, L["Weekly Raider Representatives"])
        head:SetPoint("TOPLEFT", 4, -4)
        R.teamDD = UI:TeamDropdown(f, 180, function() return R.team end, function(id)
            R.team = id
            R.refresh()
        end)
        R.teamDD:SetPoint("TOPLEFT", 4, -26)
        R.volunteer = UI:Check(f, L["I Volunteer for This Team's Council"], function(on)
            if R.team then Rot:Volunteer(R.team, on) end
        end)
        R.volunteer:SetPoint("LEFT", R.teamDD, "RIGHT", 14, 0)
        R.list = UI:List(f, {
            columns = {
                { title = L["Volunteer"], width = 170, get = function(guid) return IL.Roster:Colored(guid) end },
                { title = L["Good Standing"], width = 110, get = function(guid)
                    if Rot:InGoodStanding(guid) then return L["Yes"], unpack(UI.colors.good) end
                    return L["Not Confirmed"], 0.7, 0.7, 0.7
                end },
                { title = L["Last Served"], width = 0, get = function(guid)
                    local week = Rot:LastServed(guid, R.team)
                    return week > 0 and IL.Time.Server(week, "%d %b") or L["never"]
                end },
            },
            onClick = function(guid)
                if IL.Perm:Me("lc.configure") then Rot:SetStanding(guid, not Rot:InGoodStanding(guid)) end
            end,
        })
        R.list:SetPoint("TOPLEFT", 4, -54)
        R.list:SetSize(440, 300)
        R.suggest = UI:Text(f, "normal")
        R.suggest:SetPoint("TOPLEFT", R.list, "TOPRIGHT", 14, 0)
        R.suggest:SetPoint("RIGHT", -4, 0)
        R.suggest:SetWordWrap(true)
        R.confirm = UI:Button(f, L["Confirm Suggested Reps"], 190, 22, function()
            local reps = Rot:Suggest(R.team)
            if #reps == 0 then return end
            UI:Confirm(L["Confirm Reps"], L["Make them this week's reps? They take the team's rep seats."], function() Rot:Confirm(R.team, reps) end)
        end)
        R.confirm:SetPoint("TOPLEFT", R.list, "TOPRIGHT", 14, -90)
        local histHead = UI:Heading(f, L["Past Weeks"])
        histHead:SetPoint("TOPLEFT", R.list, "BOTTOMLEFT", 0, -12)
        R.history = UI:List(f, {
            columns = {
                { title = L["Week Of"], width = 100, get = function(r) return IL.Time.Server(r.d.week, "%d %b %Y") end },
                { title = L["Reps"], width = 0, get = function(r)
                    local names = {}
                    for _, g in ipairs(r.d.reps) do names[#names + 1] = IL.Roster:Colored(g) end
                    return table.concat(names, ", ")
                end },
            },
        })
        R.history:SetPoint("TOPLEFT", histHead, "BOTTOMLEFT", 0, -8)
        R.history:SetPoint("BOTTOMRIGHT", -4, 24)
        local hint = UI:Text(f, "small")
        hint:SetPoint("BOTTOMLEFT", 4, 4)
        hint:SetText(L["Officers: click a volunteer to mark them in good standing (or remove it)."])
        hint:SetTextColor(unpack(UI.colors.dim))
        R.frame = f
    end,
    refresh = function() R.refresh() end,
})

function R.refresh()
    if not R.frame then return end
    if not R.team then
        local mine = IL.Teams:Of(IL.Roster.me)[1] or IL.Teams:List()[1]
        R.team = mine and mine.id
    end
    R.teamDD:Refresh()
    if not R.team then
        R.list:SetRows({})
        return
    end
    R.volunteer:SetChecked(Rot:IsVolunteer(IL.Roster:Main(IL.Roster.me), R.team))
    local vols = {}
    IL.Sync:Each("repVolunteers", function(rec) if rec.d.teams[R.team] then vols[#vols + 1] = rec.id end end)
    table.sort(vols, function(a, b) return IL.Roster:Name(a) < IL.Roster:Name(b) end)
    R.list:SetRows(vols)
    local names = {}
    for _, g in ipairs(Rot:Suggest(R.team)) do names[#names + 1] = IL.Roster:Colored(g) end
    local week = Rot:ThisWeek(R.team)
    local current = {}
    for _, g in ipairs(week and week.d.reps or {}) do current[#current + 1] = IL.Roster:Colored(g) end
    R.suggest:SetText(format(L["This week: %s\n\nSuggested (longest since serving, in good standing): %s"],
        #current > 0 and table.concat(current, ", ") or L["not set"], #names > 0 and table.concat(names, ", ") or L["no eligible volunteers"]))
    R.confirm:SetActive(IL.Perm:Me("lc.configure") and #names > 0)
    R.history:SetRows(Rot:History(R.team))
end
