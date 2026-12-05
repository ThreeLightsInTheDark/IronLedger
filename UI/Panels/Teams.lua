-- Teams: raid teams, their leadership, members and roles, council seats and substitute pools.
local _, IL = ...
local L = IL.L
local UI = IL.UI
local P = {}

local function Selected()
    return P.team and IL.Teams:Get(P.team)
end

local ROLE = IL.Teams.LABELS
local OpenTeamForm, OpenPicker

-- Menu for a member: the character they sit as, main role, off-role, remove. For whoever can manage the team
-- (teams.edit or its leaders). guid is the player's main.
local function MemberMenu(guid)
    if not IL.Teams:CanManage(P.team, IL.Roster.me) then return end
    local main, off = IL.Teams:Role(P.team, guid)
    local items = {}
    local chars = IL.Roster:Chars(guid)
    if #chars > 1 then
        local current = IL.Teams:Seat(P.team, guid)
        items[#items + 1] = { text = L["Seat Character"], header = true }
        for _, char in ipairs(chars) do
            items[#items + 1] = { text = "  " .. IL.Roster:Colored(char), icon = UI.ClassIcon(char),
                checked = current == char, onSelect = function() IL.Teams:AddMember(P.team, char) end }
        end
    end
    -- A damage-only class gets Damage alone and no off-role (Roster:DpsOnly).
    local seat = IL.Teams:Seat(P.team, guid)
    local function Section(title, which, current)
        items[#items + 1] = { text = title, header = true }
        for _, role in ipairs(IL.Roster:AllowedRoles(seat, IL.Teams.ROLES)) do
            items[#items + 1] = { text = "  " .. ROLE[role], checked = current == role, onSelect = function()
                IL.Teams:SetRole(P.team, guid, which, current ~= role and role or nil)
            end }
        end
    end
    Section(L["Main Role"], "main", main)
    if not IL.Roster:DpsOnly(seat) then Section(L["Off-Role"], "off", off) end
    -- Leadership is for teams.edit only: a team's own leaders can't change it.
    if IL.Perm:Me("teams.edit") then
        local leader, assists = IL.Teams:Leadership(P.team)
        local isLeader, isAssist = leader == guid, IL.Util.Contains(assists, guid)
        items[#items + 1] = { text = L["Leadership"], header = true }
        items[#items + 1] = { text = "  " .. L["Raid Leader"], checked = isLeader, onSelect = function()
            IL.Teams:SetLeader(P.team, not isLeader and guid or nil)
        end }
        items[#items + 1] = { text = "  " .. L["Assistant"], checked = isAssist, onSelect = function()
            -- Making the Raid Leader an Assistant steps them down as leader.
            if isLeader then IL.Teams:SetLeader(P.team, nil) end
            IL.Teams:SetAssist(P.team, guid, not isAssist)
        end }
    end
    if IL.Teams:CanSetLooter(P.team, IL.Roster.me) then
        local _, _, looter = IL.Teams:Leadership(P.team)
        if not IL.Perm:Me("teams.edit") then items[#items + 1] = { text = L["Leadership"], header = true } end
        items[#items + 1] = { text = "  " .. L["Master Looter"], checked = looter == guid, onSelect = function()
            IL.Teams:SetLooter(P.team, looter ~= guid and guid or nil)
        end }
    end
    items[#items + 1] = { text = L["Remove From Team"], onSelect = function()
        UI:Confirm(L["Remove Member"], format(L["Remove %s from the team?"], IL.Roster:Name(guid)), function()
            IL.Teams:RemoveMember(P.team, guid)
        end)
    end }
    UI:OpenMenu(P.members, items, 180)
end

-- Leadership menu: Raid Leader and Assistants (teams.edit), and the Master Looter (teams.edit or the Raid Leader).
local function LeadershipMenu(owner)
    local t = Selected()
    if not t then return end
    local leader, assists, looter = IL.Teams:Leadership(t.id)
    local items = {}
    if IL.Teams:CanSetLooter(t.id, IL.Roster.me) then
        items[#items + 1] = { text = L["Set Master Looter..."], onSelect = function()
            UI:AskMember(L["Set Master Looter"], L["Who assigns this team's loot?"], function(guid) IL.Teams:SetLooter(t.id, guid) end)
        end }
        if looter then
            items[#items + 1] = { text = format(L["Clear Master Looter (%s)"], IL.Roster:Name(looter)), onSelect = function()
                IL.Teams:SetLooter(t.id, nil)
            end }
        end
    end
    if not IL.Perm:Me("teams.edit") then return UI:OpenMenu(owner, items, 220) end
    items[#items + 1] = { text = L["Set Raid Leader..."], onSelect = function()
        UI:AskMember(L["Set Raid Leader"], L["Who leads this team?"], function(guid) IL.Teams:SetLeader(t.id, guid) end)
    end }
    if leader then
        items[#items + 1] = { text = format(L["Clear Raid Leader (%s)"], IL.Roster:Name(leader)), onSelect = function()
            IL.Teams:SetLeader(t.id, nil)
        end }
    end
    items[#items + 1] = { text = L["Add Assistant..."], onSelect = function()
        UI:AskMember(L["Add Assistant"], L["Who assists the Raid Leader?"], function(guid) IL.Teams:SetAssist(t.id, guid, true) end)
    end }
    for _, guid in ipairs(assists) do
        items[#items + 1] = { text = format(L["Remove Assistant %s"], IL.Roster:Name(guid)), onSelect = function()
            IL.Teams:SetAssist(t.id, guid, false)
        end }
    end
    UI:OpenMenu(owner, items, 220)
end

-- New team or edit team: name, raid size and Raid Leader in one form. team: the record to edit, or nil for a new one.
local TF = {}

local function SaveTeam()
    local name = strtrim(TF.name:GetText())
    if name == "" then return IL:Print(L["Give the team a name."]) end
    if IL.Teams:NameTaken(name, TF.editing) then
        return IL:Print(format(L["There's already a team called %s. Pick another name."], name))
    end
    local typed = strtrim(TF.leader:GetText())
    local leader
    if typed ~= "" then
        local entry = IL.Roster:FindTyped(typed)
        if not entry then
            return IL:Print(format(L["%s is not in the guild roster. Type the character name only, as it appears in the guild window."], typed))
        end
        leader = entry.guid
    end
    if TF.editing then
        IL.Teams:Update(TF.editing, name, TF.size, leader)
    else
        P.team = IL.Teams:Create(name, TF.size, leader) or P.team
    end
    TF.win:Hide()
    P.refresh()
end

OpenTeamForm = function(team)
    if not TF.win then
        local win = UI:FormWindow("IronLedgerTeamForm", "", 420, 200)
        TF.win = win
        local form = UI:Form(win, 110)
        TF.name = form:Edit(L["Team Name"], 260, { maxLetters = 40, placeholder = L["Main Raid, Off-Night..."] })
        TF.sizeDD = form:Dropdown(L["Raid Size"], 120, function() return TF.size and format(L["%d players"], TF.size) or "" end, function()
            local items = {}
            for _, size in ipairs(IL.Teams.SIZES) do
                items[#items + 1] = { text = format(L["%d players"], size), checked = TF.size == size,
                    onSelect = function() TF.size = size end }
            end
            return items
        end)
        TF.leader = form:Edit(L["Raid Leader"], 200, { maxLetters = 40, placeholder = L["Optional"] })
        UI:Suggest(TF.leader, function(typed)
            local out = {}
            for _, guid in ipairs(IL.Roster:Search(typed, 8)) do
                out[#out + 1] = { label = UI:PlayerLabel(guid), value = IL.Roster:Name(guid) }
            end
            return out
        end, function(m) TF.leader:SetText(m.value) end)
        form:Note(1, 280):SetText(L["Assistants, members and roles are set on the team page."])
        TF.ok = form:Buttons(L["Create Team"], SaveTeam)
    end
    TF.editing = team and team.id
    TF.size = team and team.d.size or 20
    TF.win.title:SetText(team and L["Edit Team"] or L["New Team"])
    TF.ok:SetLabel(team and L["Save"] or L["Create Team"])
    TF.name:SetText(team and team.d.name or "")
    TF.leader:SetText(team and team.d.leader and IL.Roster:Name(team.d.leader) or "")
    TF.sizeDD:Refresh()
    TF.win:Show()
    TF.name:SetFocus()
end

---------------------------------------------------------------------------
-- The member picker: the guild roster with a tick per character, filtered by name, class, rank and mains, for adding
-- several members in one change. Players already on the team are left out; a player gets one seat, so ticking a
-- second character of theirs moves the tick.
---------------------------------------------------------------------------
local K = { picked = {}, filter = "" }  -- picked: [mainGuid] = the character ticked
local CHECK = "|TInterface\\Buttons\\UI-CheckBox-Check:16|t"

local function PickedList()
    local out = {}
    for _, guid in pairs(K.picked) do out[#out + 1] = guid end
    return out
end

-- The roster rows the filters let through, without players already on the team.
local function PickerRows()
    local rows = {}
    IL.Roster:Each(function(guid, e)
        local main = IL.Roster:Main(guid)
        if IL.Teams:IsMember(P.team, guid) then return end
        if K.mainsOnly and main ~= guid then return end
        if K.maxOnly and e.level ~= IL.MAX_LEVEL then return end
        if K.class and e.class ~= K.class then return end
        if K.rank and e.rankIndex ~= K.rank then return end
        if K.filter ~= "" and not strlower(e.name):find(K.filter, 1, true) then return end
        rows[#rows + 1] = { guid = guid, main = main, entry = e }
    end)
    table.sort(rows, function(a, b) return a.entry.name < b.entry.name end)
    return rows
end

function K.refresh()
    local t = Selected()
    if not t then return K.win:Hide() end
    -- Drop ticks for players who joined the team (or left the guild) meanwhile.
    for main, guid in pairs(K.picked) do
        if not IL.Roster:Get(guid) or IL.Teams:IsMember(P.team, guid) then K.picked[main] = nil end
    end
    K.win.title:SetText(format(L["Add Members to %s"], t.d.name))
    K.rows = PickerRows()
    K.list:SetRows(K.rows)
    K.list.empty:SetText(L["No guild members match."])
    local n = #PickedList()
    K.info:SetText(format(L["%d selected. The team will have %d of %d seats filled."], n,
        #IL.Teams:Members(P.team) + n, t.d.size))
    K.add:SetLabel(format(L["Add Selected (%d)"], n))
    K.add:SetActive(n > 0)
    K.classDD:Refresh()
    K.rankDD:Refresh()
end

local function BuildPicker()
    local win = UI:FormWindow("IronLedgerTeamPicker", "", 720, 480)
    K.win = win
    K.search = UI:Edit(win, 160, 22, { placeholder = L["Search Names"], onChange = function(text)
        K.filter = strlower(strtrim(text))
        K.refresh()
    end })
    K.search:SetPoint("TOPLEFT", 12, -40)
    K.classDD = UI:Dropdown(win, 130, 22, function()
        return K.class and (LOCALIZED_CLASS_NAMES_MALE[K.class] or K.class) or L["All Classes"]
    end, function()
        local classes, seen = {}, {}
        IL.Roster:Each(function(_, e)
            if e.class and not seen[e.class] then seen[e.class] = true; classes[#classes + 1] = e.class end
        end)
        table.sort(classes, function(a, b)
            return (LOCALIZED_CLASS_NAMES_MALE[a] or a) < (LOCALIZED_CLASS_NAMES_MALE[b] or b)
        end)
        local items = { { text = L["All Classes"], checked = K.class == nil, onSelect = function() K.class = nil; K.refresh() end } }
        for _, class in ipairs(classes) do
            items[#items + 1] = { text = LOCALIZED_CLASS_NAMES_MALE[class] or class, icon = UI.ClassTokenIcon(class),
                checked = K.class == class, onSelect = function() K.class = class; K.refresh() end }
        end
        return items
    end)
    K.classDD:SetPoint("LEFT", K.search, "RIGHT", 8, 0)
    K.rankDD = UI:Dropdown(win, 130, 22, function()
        return K.rank and IL.Roster.ranks[K.rank] or L["All Ranks"]
    end, function()
        local items = { { text = L["All Ranks"], checked = K.rank == nil, onSelect = function() K.rank = nil; K.refresh() end } }
        for i = 0, #IL.Roster.ranks do
            local name = IL.Roster.ranks[i]
            if name then
                items[#items + 1] = { text = name, checked = K.rank == i, onSelect = function() K.rank = i; K.refresh() end }
            end
        end
        return items
    end)
    K.rankDD:SetPoint("LEFT", K.classDD, "RIGHT", 8, 0)
    K.mains = UI:Check(win, L["Mains Only"], function(on) K.mainsOnly = on; K.refresh() end)
    K.mains:SetPoint("LEFT", K.rankDD, "RIGHT", 10, 0)
    K.maxLevel = UI:Check(win, format(L["Level %d Only"], IL.MAX_LEVEL), function(on) K.maxOnly = on; K.refresh() end)
    K.maxLevel:SetPoint("LEFT", K.mains.label, "RIGHT", 12, 0)

    K.list = UI:List(win, {
        sortable = true,
        columns = {
            { title = "", width = 24, sort = false, get = function(r) return K.picked[r.main] == r.guid and CHECK or "" end },
            UI:PlayerColumn(L["Name"], 160, function(r) return r.guid end),
            { title = L["Level"], width = 50, get = function(r) return tostring(r.entry.level or "") end },
            { title = L["Rank"], width = 120, get = function(r) return r.entry.rankName or "" end,
                sort = function(r) return r.entry.rankIndex end },
            { title = L["Main"], width = 0, get = function(r)
                if r.main == r.guid then return "" end
                return IL.Roster:Name(r.main), 0.7, 0.7, 0.7
            end },
        },
        onClick = function(r)
            K.picked[r.main] = K.picked[r.main] ~= r.guid and r.guid or nil
            K.refresh()
        end,
    })
    K.list:SetPoint("TOPLEFT", 12, -70)
    K.list:SetPoint("BOTTOMRIGHT", -12, 64)

    -- Ticks every player shown who has no tick yet: their main when it is shown, else their first character shown.
    local all = UI:Button(win, L["Select All Shown"], 130, 22, function()
        for _, r in ipairs(K.rows) do
            if r.main == r.guid then K.picked[r.main] = r.guid end
        end
        for _, r in ipairs(K.rows) do
            if not K.picked[r.main] then K.picked[r.main] = r.guid end
        end
        K.refresh()
    end)
    all:SetPoint("BOTTOMLEFT", 12, 36)
    local clear = UI:Button(win, L["Clear"], 80, 22, function() wipe(K.picked); K.refresh() end)
    clear:SetPoint("LEFT", all, "RIGHT", 4, 0)
    K.info = UI:Text(win, "small")
    K.info:SetPoint("LEFT", clear, "RIGHT", 10, 0)
    K.info:SetPoint("RIGHT", -12, 0)
    K.info:SetWordWrap(false)
    K.add = UI:Button(win, "", 150, 24, function()
        local picked = PickedList()
        if #picked == 0 then return end
        local name = Selected().d.name
        if IL.Teams:AddMembers(P.team, picked) then
            IL:Print(format(L["Added %d member(s) to %s."], #picked, name))
            wipe(K.picked)
            win:Hide()
        end
    end)
    K.add:SetPoint("BOTTOMRIGHT", -12, 8)
    local cancel = UI:Button(win, L["Cancel"], 90, 24, function() win:Hide() end)
    cancel:SetPoint("RIGHT", K.add, "LEFT", -6, 0)
end

OpenPicker = function()
    if not K.win then BuildPicker() end
    if K.team ~= P.team then wipe(K.picked) end
    K.team = P.team
    K.win:Show()
    K.refresh()
    K.search:SetFocus()
end

-- The list of teams on the left, with New Team and Edit.
local function BuildTeamList(f)
    local head = UI:Heading(f, L["Raid Teams"], 220)
    head:SetPoint("TOPLEFT", 4, -4)
    P.teams = UI:List(f, {
        selectable = true,
        columns = {
            { title = L["Team"], width = 0, get = function(r)
                if IL.Teams:NameTaken(r.d.name, r.id) then
                    return r.d.name .. " " .. UI.Color("bad", L["(duplicate)"])
                end
                return r.d.name
            end },
            { title = L["Size"], width = 40, get = function(r) return tostring(r.d.size) end },
        },
        onClick = function(r) P.team = r.id; P.refresh() end,
        tooltip = function(tt, r)
            if not IL.Teams:NameTaken(r.d.name, r.id) then return false end
            tt:AddLine(r.d.name)
            tt:AddLine(L["Another team has the same name, probably made by two officers before their addons synced. Rename one of them with Edit..."],
                1, 1, 1, true)
        end,
    })
    P.teams:SetPoint("TOPLEFT", 4, -26)
    P.teams:SetSize(220, 200)
    P.new = UI:Button(f, L["New Team"], 108, 22, function() OpenTeamForm(nil) end)
    P.new:SetPoint("TOPLEFT", P.teams, "BOTTOMLEFT", 0, -6)
    P.edit = UI:Button(f, L["Edit..."], 108, 22, function(s)
        local t = Selected()
        if not t then return end
        UI:OpenMenu(s, {
            { text = L["Edit Team..."], onSelect = function() OpenTeamForm(t) end },
            { text = L["Delete Team"], onSelect = function()
                UI:Confirm(L["Delete Team"], format(L["Delete %s?"], t.d.name), function() IL.Teams:Delete(t.id); P.team = nil end)
            end },
        }, 160)
    end)
    P.edit:SetPoint("LEFT", P.new, "RIGHT", 4, 0)
end

-- Under it, the chosen team's loot council seats and substitutes.
local function BuildCouncilSeats(f)
    local sHead = UI:Heading(f, L["Loot Council"], 220)
    sHead:SetPoint("TOPLEFT", 4, -270)
    P.seats = UI:List(f, {
        columns = {
            { title = L["Seat"], width = 90, get = function(r) return r.label end },
            UI:PlayerColumn(L["Name"], 0, function(r) return r.guid end),
        },
        onClick = function(r, button)
            if button == "RightButton" and IL.Perm:Me("lc.configure") then
                UI:Confirm(L["Remove From Council"], format(L["Remove %s from the council?"], IL.Roster:Name(r.guid)), function()
                    IL.Perm:SetRole(r.guid, r.sub and "substitute" or "seat", P.team, false)
                end)
            end
        end,
    })
    P.seats:SetPoint("TOPLEFT", 4, -292)
    P.seats:SetSize(220, 200)
    P.addSeat = UI:Button(f, L["Add..."], 220, 22, function(s)
        if not Selected() then return end
        local function ask(kind, label)
            UI:AskMember(L["Add to Council"], format(L["Who takes a %s?"], label), function(guid)
                if kind == "sub" then IL.Perm:SetRole(guid, "substitute", P.team, true)
                else IL.Perm:SetRole(guid, "seat", P.team, kind) end
            end)
        end
        UI:OpenMenu(s, {
            { text = L["Officer Seat"], onSelect = function() ask("officer", L["officer seat"]) end },
            { text = L["Raider Rep Seat"], onSelect = function() ask("rep", L["raider rep seat"]) end },
            { text = L["Substitute"], onSelect = function() ask("sub", L["substitute place"]) end },
        }, 200)
    end)
    P.addSeat:SetPoint("TOPLEFT", P.seats, "BOTTOMLEFT", 0, -6)
end

-- On the right, the chosen team's leadership line and its members.
local function BuildMembers(f)
    local mHead = UI:Heading(f, L["Members"])
    mHead:SetPoint("TOPLEFT", 240, -4)
    -- The leadership line sits beside the button, centred on it, between the rule and the list.
    P.leadBtn = UI:Button(f, L["Leadership..."], 130, 22, LeadershipMenu)
    P.leadBtn:SetPoint("TOPRIGHT", -4, -29)
    P.lead = UI:Text(f, "normal")
    P.lead:SetPoint("TOPLEFT", 242, -29)
    P.lead:SetPoint("BOTTOMRIGHT", P.leadBtn, "BOTTOMLEFT", -8, 0)
    P.lead:SetJustifyV("MIDDLE")
    UI:Tooltip(P.leadBtn, L["Choose the team's Raid Leader and Assistants, who manage its members, roles, events and signups, and its Master Looter, who can run its loot council sessions."])
    P.members = UI:List(f, {
        sortable = true,
        columns = {
            UI:PlayerColumn(L["Name"], 170, function(r) return IL.Teams:Seat(P.team, r) or r end, { label = true }),
            { title = L["Lead"], width = 90, sort = function(r)
                local leader, assists, looter = IL.Teams:Leadership(P.team)
                if r == leader then return 1 end
                if IL.Util.Contains(assists, r) then return 2 end
                if r == looter then return 3 end
            end, get = function(r)
                local leader, assists, looter = IL.Teams:Leadership(P.team)
                if r == leader then return L["Raid Leader"], unpack(UI.colors.gold) end
                if IL.Util.Contains(assists, r) then return L["Assistant"], 0.9, 0.75, 0.4 end
                if r == looter then return L["Master Looter"], 0.9, 0.75, 0.4 end
                return ""
            end },
            { title = L["Main Role"], width = 74, get = function(r)
                local main = IL.Teams:Role(P.team, r)
                return main and ROLE[main] or "-", main and 1 or 0.5, main and 1 or 0.5, main and 1 or 0.5
            end },
            { title = L["Off-Role"], width = 74, get = function(r)
                local _, off = IL.Teams:Role(P.team, r)
                return off and ROLE[off] or "", 0.75, 0.75, 0.75
            end },
            { title = L["Rank"], width = 100, sort = function(r)
                local e = IL.Roster:Get(r)
                return e and e.rankIndex
            end, get = function(r)
                local e = IL.Roster:Get(r)
                if not e then return L["Not in the Guild"], unpack(UI.colors.bad) end
                return e.rankName or ""
            end },
            { title = L["Other Characters"], width = 0, get = function(r)
                local seat, names = IL.Teams:Seat(P.team, r), {}
                for _, guid in ipairs(IL.Roster:Chars(r)) do
                    if guid ~= seat then names[#names + 1] = IL.Roster:Name(guid) end
                end
                return table.concat(names, ", "), 0.7, 0.7, 0.7
            end },
        },
        onClick = MemberMenu,
        -- Only for a member who has left the guild: says so, and how to take them off the team.
        tooltip = function(tip, r)
            if not UI.GoneLine(tip, r) then return false end
            if IL.Teams:CanManage(P.team, IL.Roster.me) then
                tip:AddLine(L["Click, then Remove From Team, to take them off the team."], 0.8, 0.8, 0.8, true)
            end
        end,
    })
    P.members:SetPoint("TOPLEFT", 240, -57)
    P.members:SetPoint("BOTTOMRIGHT", -4, 32)
    P.addMember = UI:Button(f, L["Add by Name..."], 110, 22, function()
        if not Selected() then return end
        UI:AskMember(L["Add Member"], L["Which character joins? The team counts on that character for its class. A player has one seat per team; they can ask to bring another of their characters to a raid, which the raid leaders approve."], function(guid)
            IL.Teams:AddMember(P.team, guid)
        end)
    end)
    P.addMember:SetPoint("BOTTOMLEFT", P.members, "BOTTOMLEFT", 0, -28)
    P.pickMembers = UI:Button(f, L["Pick Members..."], 110, 22, function()
        if Selected() then OpenPicker() end
    end)
    P.pickMembers:SetPoint("LEFT", P.addMember, "RIGHT", 4, 0)
    UI:Tooltip(P.pickMembers, L["Tick several guild members at once and add them together."])
    P.count = UI:Text(f, "small")
    P.count:SetPoint("LEFT", P.pickMembers, "RIGHT", 10, 0)
    P.classes = UI:Text(f, "small", "RIGHT")
    P.classes:SetPoint("RIGHT", P.members, "BOTTOMRIGHT", 0, -17)
    P.count:SetPoint("RIGHT", P.classes, "LEFT", -10, 0)
    P.count:SetWordWrap(false)
    local hover = CreateFrame("Frame", nil, f)
    hover:SetAllPoints(P.classes)
    UI:Tooltip(hover, function(tt)
        if not P.team then return false end
        tt:AddLine(L["Seats by Class"])
        UI.ClassCountLines(tt, IL.Teams:Classes(P.team))
    end)
    -- The makeup line is cut off when the window is narrow: hovering it shows it in full, a role to a line.
    local countHover = CreateFrame("Frame", nil, f)
    countHover:SetAllPoints(P.count)
    UI:Tooltip(countHover, function(tt)
        if not P.team then return false end
        local mains, offs = IL.Teams:Composition(P.team)
        tt:AddLine(format(L["%d members"], #IL.Teams:Members(P.team)))
        for _, part in ipairs({ { L["Main Tanks"], "mt" }, { L["Off Tanks"], "ot" }, { L["Healers"], "healer" }, { L["Damage"], "dps" } }) do
            local off = offs[part[2]] > 0 and "  " .. format(L["(+%d as off-role)"], offs[part[2]]) or ""
            tt:AddDoubleLine(part[1], mains[part[2]] .. off, 1, 1, 1, 1, 1, 1)
        end
    end)
end

UI:RegisterPanel({
    id = "teams", group = "raids", title = L["Teams"], order = 11,
    listens = { "teams", "roles", "roster" },
    build = function(f)
        BuildTeamList(f)
        BuildCouncilSeats(f)
        BuildMembers(f)
        P.frame = f
    end,
    refresh = function() P.refresh() end,
})

function P.refresh()
    if not P.frame then return end
    local teams = IL.Teams:List()
    if not Selected() then P.team = teams[1] and teams[1].id end
    P.teams.selected = nil
    for _, t in ipairs(teams) do
        if t.id == P.team then P.teams.selected = t end
    end
    P.teams:SetRows(teams)
    local canTeams, canSeats = IL.Perm:Me("teams.edit"), IL.Perm:Me("lc.configure")
    local canManage = Selected() ~= nil and IL.Teams:CanManage(P.team, IL.Roster.me)
    P.new:SetActive(canTeams)
    P.edit:SetActive(canTeams and Selected() ~= nil)
    P.leadBtn:SetActive(Selected() ~= nil and (canTeams or IL.Teams:CanSetLooter(Selected().id, IL.Roster.me)))
    P.addMember:SetActive(canManage)
    P.pickMembers:SetActive(canManage)
    if K.win and K.win:IsShown() then
        if canManage then K.refresh() else K.win:Hide() end
    end
    P.addSeat:SetActive(canSeats and Selected() ~= nil)
    local seats, members = {}, {}
    if P.team then
        for _, s in ipairs(IL.Teams:Seats(P.team)) do
            seats[#seats + 1] = { guid = s.guid, label = s.kind == "officer" and L["Officer"] or L["Rep"] }
        end
        for _, guid in ipairs(IL.Teams:Substitutes(P.team)) do
            seats[#seats + 1] = { guid = guid, label = L["Substitute"], sub = true }
        end
        members = IL.Teams:Members(P.team)
    end
    P.seats:SetRows(seats)
    P.members:SetRows(members)
    P.members.empty:SetText(P.team and L["No members yet."] or "")
    local leader, assists, looter = nil, {}, nil
    if P.team then leader, assists, looter = IL.Teams:Leadership(P.team) end
    local names = {}
    for _, guid in ipairs(assists) do names[#names + 1] = IL.Roster:Colored(guid) end
    local none = UI.Color("dim", L["None"])
    P.lead:SetText(P.team and format(L["Raid Leader: %s   Assistants: %s   Master Looter: %s"],
        leader and IL.Roster:Colored(leader) or none, #names > 0 and table.concat(names, ", ") or none,
        looter and IL.Roster:Colored(looter) or none) or "")
    -- Makeup by main role, with off-roles in brackets.
    local mains, offs = { mt = 0, ot = 0, healer = 0, dps = 0 }, { mt = 0, ot = 0, healer = 0, dps = 0 }
    if P.team then mains, offs = IL.Teams:Composition(P.team) end
    local function Part(label, role)
        return format("%s %d", label, mains[role]) .. (offs[role] > 0 and format(" (+%d)", offs[role]) or "")
    end
    P.classes:SetText(P.team and UI.ClassCounts(IL.Teams:Classes(P.team)) or "")
    P.count:SetText(format(L["%d members"], #members) .. "   " .. Part(L["Main Tanks"], "mt") .. "   "
        .. Part(L["Off Tanks"], "ot") .. "   " .. Part(L["Healers"], "healer") .. "   " .. Part(L["Damage"], "dps"))
end
