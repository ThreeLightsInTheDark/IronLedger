-- Group Runs: dungeon runs any member plans for a set time. The list of upcoming runs on the left; the selected run on
-- the right with its seats by role, the line of players waiting, and the signup buttons. The organizer can change or
-- cancel the run, invite the seated players, and click a player to change their role, move them up, or take them out.
local _, IL = ...
local L = IL.L
local UI = IL.UI
local G = IL.Groups
local Time = IL.Time

local P = { role = "dps" }
local LIST_W = 400
local DAYS_AHEAD, STEP = 30, 15

local function Selected() return P.selected and G:Run(P.selected) end

-- Opens the page on a run (from the Schedule calendar).
function UI.OpenRun(id)
    P.selected = id
    UI:ShowPanel("runs")
end

local function RunName(r) return IL.DungeonName(r.d.dungeon, r.d.other) end

---------------------------------------------------------------------------
-- Run editor: dungeon, date and time (server), role slots, note.
---------------------------------------------------------------------------
local E = {}

local function SetSlots(slots)
    for _, role in ipairs(G.ROLES) do E.slots[role]:SetText(tostring(slots[role] or 0)) end
end

local function SaveRun()
    local d = { dungeon = E.dungeon, slots = {} }
    if E.dungeon == "other" then
        d.other = strtrim(E.other:GetText())
        if d.other == "" then return IL:Print(L["Type the dungeon's name, or pick one from the list."]) end
    end
    for _, role in ipairs(G.ROLES) do d.slots[role] = tonumber(E.slots[role]:GetText()) or 0 end
    d.start = Time.FromServer(E.day.year, E.day.month, E.day.day, floor(E.minutes / 60), E.minutes % 60)
    local note = strtrim(E.note:GetText())
    d.note = note ~= "" and note or nil
    local id = G:SaveRun(E.editing, d)
    if id then
        P.selected = id
        E.win:Hide()
    else
        IL:Print(L["A run needs between 2 and 40 seats."])
    end
end

local function OpenEditor(run)
    if not E.win then
        local win = UI:FormWindow("IronLedgerRunEditor", "", 500, 320)
        E.win = win
        local form = UI:Form(win, 130)
        E.dungeonDD = form:Place(UI:DungeonDropdown(win, 260, function() return E.dungeon end, function(key)
            E.dungeon = key
            E.other:SetShown(key == "other")
            -- A new run's seats follow the dungeon's size (UBRS takes 10).
            if not E.editing then
                local dg = IL.Dungeon(key)
                SetSlots(G.SLOTS[dg and dg.size or 5] or G.SLOTS[5])
            end
        end), L["Dungeon"])
        E.other = UI:Edit(win, 200, 22, { maxLetters = 40, placeholder = L["Dungeon Name"] })
        E.other:SetPoint("LEFT", E.dungeonDD, "RIGHT", 8, 0)
        E.dateDD = form:Dropdown(L["Date"], 220, function() return E.day and Time.DayLabel(E.day) or "" end, function()
            local items, today = {}, Time.DayOf(GetServerTime())
            for i = 0, DAYS_AHEAD - 1 do
                local d = Time.AddDays(today, i)
                items[#items + 1] = { text = Time.DayLabel(d), checked = Time.DayKey(d) == Time.DayKey(E.day),
                    onSelect = function() E.day = d end }
            end
            return items
        end)
        E.timeDD = form:Dropdown(L["Start Time (Server)"], 110, function() return E.minutes and Time.Clock(E.minutes) or "" end, function()
            local items = {}
            for m = 0, 24 * 60 - STEP, STEP do
                items[#items + 1] = { text = Time.Clock(m), checked = m == E.minutes, onSelect = function() E.minutes = m end }
            end
            return items
        end)
        local row = form:Row(L["Seats"])
        E.slots = {}
        for i, role in ipairs(G.ROLES) do
            local x = form.x + (i - 1) * 90
            local mark = UI:Text(win, "normal")
            mark:SetPoint("LEFT", win, "TOPLEFT", x, row - 11)
            mark:SetText(UI.RoleMark(role, 20))
            local eb = UI:Edit(win, 40, 22, { numeric = true, maxLetters = 2 })
            eb:SetPoint("TOPLEFT", win, "TOPLEFT", x + 22, row)
            E.slots[role] = eb
        end
        E.note = form:Edit(L["Note"], 320, { maxLetters = 200 })
        E.ok = form:Buttons(L["Save"], SaveRun)
    end
    local d = run and run.d
    E.editing = run and run.id
    E.win.title:SetText(run and L["Change Group Run"] or L["New Group Run"])
    E.dungeon = d and d.dungeon or "lbrs"
    E.other:SetText(d and d.other or "")
    E.other:SetShown(E.dungeon == "other")
    if d then
        local t = date("*t", d.start + Time.ServerOffset())
        E.day, E.minutes = Time.DayOf(d.start), t.hour * 60 + t.min
    else
        E.day, E.minutes = Time.DayOf(GetServerTime()), 20 * 60
    end
    local dg = IL.Dungeon(E.dungeon)
    SetSlots(d and d.slots or G.SLOTS[dg and dg.size or 5] or G.SLOTS[5])
    E.note:SetText(d and d.note or "")
    for _, dd in ipairs({ E.dungeonDD, E.dateDD, E.timeDD }) do dd:Refresh() end
    E.win:Show()
end

---------------------------------------------------------------------------
-- The selected run's seats: a heading row per role, then its players; then the line, then (for the organizer) the
-- players taken out.
---------------------------------------------------------------------------
local function SeatRows(run)
    local seating = G:Seating(run)
    local rows = {}
    for _, role in ipairs(G.ROLES) do
        local seated = seating.seated[role]
        rows[#rows + 1] = { head = format("%s %s  %d/%d", UI.RoleMark(role), G.LABELS[role], #seated,
            run.d.slots[role] or 0) }
        for _, r in ipairs(seated) do rows[#rows + 1] = r end
    end
    if #seating.waiting > 0 then
        rows[#rows + 1] = { head = format(L["Waiting (%d)"], #seating.waiting) }
        for _, r in ipairs(seating.waiting) do r.waiting = true; rows[#rows + 1] = r end
    end
    if G:IsOrganizer(run) and #seating.removed > 0 then
        rows[#rows + 1] = { head = format(L["Taken Out (%d)"], #seating.removed) }
        for _, r in ipairs(seating.removed) do r.removed = true; rows[#rows + 1] = r end
    end
    return rows, seating
end

local function SeatMenu(r)
    local run = Selected()
    if not run or r.head or not G:IsOrganizer(run) then return end
    local items = { { text = L["Role in This Run"], header = true } }
    for _, role in ipairs(IL.Roster:AllowedRoles(r.char, G.ROLES)) do
        items[#items + 1] = { text = UI.RoleMark(role) .. " " .. G.LABELS[role], checked = r.role == role, indent = 1,
            onSelect = function() G:SetRole(run.id, r.main, role ~= r.signup.d.role and role or nil) end }
    end
    if r.removed then
        items[#items + 1] = { text = L["Put Back In"], onSelect = function() G:SetRemoved(run.id, r.main, false) end }
    else
        items[#items + 1] = { text = L["Move to the Front"], onSelect = function() G:MoveToFront(run.id, r.main) end }
        items[#items + 1] = { text = L["Take Out of the Run"], onSelect = function() G:SetRemoved(run.id, r.main, true) end }
    end
    if IL.Roster:IsOnline(r.char) and r.char ~= IL.Roster.me then
        items[#items + 1] = { text = format(L["Invite %s"], IL.Roster:Name(r.char)), onSelect = function() G:Invite(r.char) end }
    end
    UI:OpenMenu(P.seats, items, 200)
end

-- Invites the seated players who are online. A run bigger than a party becomes a raid once the first player joins,
-- and the rest are invited then (Groups:InviteAll).
local function InviteSeated(run)
    local _, seating = SeatRows(run)
    local guids = {}
    for _, role in ipairs(G.ROLES) do
        for _, r in ipairs(seating.seated[role]) do guids[#guids + 1] = r.char end
    end
    local now, later = G:InviteAll(guids, G:Size(run) > 5)
    if later > 0 then
        IL:Print(format(L["Invited %d player(s). The group becomes a raid when someone joins, then the other %d are invited."],
            now, later))
    else
        IL:Print(format(L["Invited %d player(s)."], now))
    end
end

---------------------------------------------------------------------------
-- Page
---------------------------------------------------------------------------
local function BuildList(f)
    local head = UI:Heading(f, L["Group Runs"], LIST_W)
    head:SetPoint("TOPLEFT", 4, -4)
    P.new = UI:Button(f, L["New Group Run"], 140, 22, function() OpenEditor() end)
    P.new:SetPoint("TOPLEFT", 4, -26)
    P.list = UI:List(f, {
        sortable = true,
        selectable = true,
        columns = {
            { title = L["When (Server)"], width = 120, sort = function(r) return r.d.start end, get = function(r)
                return Time.Server(r.d.start, "%a %d %b %H:%M"), unpack(r.d.cancelled and UI.colors.dim or UI.colors.light)
            end },
            { title = L["Dungeon"], width = 150, get = function(r)
                if r.d.cancelled then return RunName(r) .. " " .. L["(cancelled)"], unpack(UI.colors.dim) end
                return RunName(r)
            end },
            { title = L["Seats"], width = 0, get = function(r)
                local seating = G:Seating(r)
                local mine = G:MySignup(r.id)
                return format("%d/%d", seating.count, G:Size(r)) .. (mine and (" " .. UI.Color("good", L["(you)"])) or "")
            end },
        },
        onClick = function(r)
            P.selected = r.id
            P.refresh()
        end,
    })
    P.list:SetPoint("TOPLEFT", 4, -54)
    P.list:SetPoint("BOTTOMLEFT", 4, 4)
    P.list:SetWidth(LIST_W)
    P.list.empty:SetText(L["No group runs planned. Plan one and guild members can sign up."])
end

local function BuildDetail(f)
    local X = 4 + LIST_W + 14
    P.title = UI:Heading(f, "")
    P.title:SetPoint("TOPLEFT", X, -4)
    P.info = UI:Text(f, "normal")
    P.info:SetPoint("TOPLEFT", X, -26)
    P.info:SetPoint("RIGHT", -4, 0)
    P.info:SetJustifyH("LEFT")
    P.info:SetWordWrap(true)

    -- My signup: role and the button for it.
    P.roleDD = UI:Dropdown(f, 120, 22, function() return UI.RoleMark(P.role) .. " " .. G.LABELS[P.role] end, function()
        local items = {}
        for _, role in ipairs(IL.Roster:AllowedRoles(IL.Roster.me, G.ROLES)) do
            items[#items + 1] = { text = UI.RoleMark(role) .. " " .. G.LABELS[role], checked = P.role == role,
                onSelect = function()
                    P.role = role
                    if G:MySignup(P.selected) then G:SignUp(P.selected, role) end
                end }
        end
        return items
    end)
    P.roleDD:SetPoint("TOPLEFT", P.info, "BOTTOMLEFT", 0, -10)
    P.signup = UI:Button(f, L["Sign Up"], 110, 22, function()
        if G:MySignup(P.selected) then G:Withdraw(P.selected) else G:SignUp(P.selected, P.role) end
    end)
    P.signup:SetPoint("LEFT", P.roleDD, "RIGHT", 8, 0)

    -- The organizer's buttons.
    P.edit = UI:Button(f, L["Change"], 70, 22, function() OpenEditor(Selected()) end)
    P.edit:SetPoint("TOPLEFT", P.roleDD, "BOTTOMLEFT", 0, -6)
    P.cancel = UI:Button(f, L["Cancel Run"], 92, 22, function()
        local run = Selected()
        if run then G:SetCancelled(run.id, not run.d.cancelled) end
    end)
    P.cancel:SetPoint("LEFT", P.edit, "RIGHT", 6, 0)
    P.delete = UI:Button(f, L["Delete"], 70, 22, function()
        local run = Selected()
        if not run then return end
        UI:Confirm(L["Delete Group Run"], format(L["Delete the %s run and its signups?"], RunName(run)),
            function() G:DeleteRun(run.id) end)
    end)
    P.delete:SetPoint("LEFT", P.cancel, "RIGHT", 6, 0)
    P.invite = UI:Button(f, L["Invite Seated"], 104, 22, function()
        local run = Selected()
        if run then InviteSeated(run) end
    end)
    P.invite:SetPoint("LEFT", P.delete, "RIGHT", 6, 0)
    UI:Tooltip(P.invite, L["Sends a party invite to every seated player who is online. For a run of more than five, the group becomes a raid once someone joins, and the rest are invited then."])

    P.seats = UI:List(f, {
        columns = {
            UI:PlayerColumn(L["Player"], 180, function(r) return r.main and r.char or nil end, {
                fallback = function(r) return r.head, unpack(UI.colors.gold) end }),
            { title = L["Role"], width = 90, get = function(r)
                if r.head then return "" end
                local changed = r.role ~= r.signup.d.role
                return UI.RoleMark(r.role) .. " " .. G.LABELS[r.role] .. (changed and "*" or "")
            end },
            { title = L["Signed Up"], width = 0, get = function(r)
                if r.head then return "" end
                return IL.Time.Ago(r.signup.d.at), unpack(UI.colors.dim)
            end },
        },
        tooltip = function(tt, r)
            if r.head then return false end
            tt:AddLine(UI:PlayerLabel(r.char))
            if r.role ~= r.signup.d.role then
                tt:AddLine(format(L["Signed up as %s; the organizer moved them."], G.LABELS[r.signup.d.role]),
                    unpack(UI.colors.light))
            end
            if r.waiting then tt:AddLine(L["Waiting for a seat in this role."], unpack(UI.colors.gold)) end
            if G:IsOrganizer(Selected()) then tt:AddLine(L["Click to change role, move up or take out."], 0.6, 0.8, 1) end
        end,
        onClick = SeatMenu,
    })
    P.seats:SetPoint("TOPLEFT", P.edit, "BOTTOMLEFT", 0, -10)
    P.seats:SetPoint("BOTTOMRIGHT", -4, 4)
end

UI:RegisterPanel({
    id = "runs", group = "groups", title = L["Group Runs"], order = 2,
    listens = { "groupRuns", "runSignups", "roster", "altLinks" },
    build = function(f)
        BuildList(f)
        BuildDetail(f)
        P.frame = f
    end,
    refresh = function() P.refresh() end,
})

function P.refresh()
    if not P.frame then return end
    local runs = G:Runs()
    -- Keep the selected run while it's listed, else the first one.
    local sel
    for _, r in ipairs(runs) do if r.id == P.selected then sel = r end end
    sel = sel or runs[1]
    P.selected = sel and sel.id
    P.list.selected = sel
    P.list:SetRows(runs)

    local shown = sel ~= nil
    for _, w in ipairs({ P.title, P.info, P.roleDD, P.signup, P.seats }) do w:SetShown(shown) end
    local organizer = shown and G:IsOrganizer(sel)
    for _, w in ipairs({ P.edit, P.cancel, P.delete, P.invite }) do w:SetShown(organizer and true or false) end
    if not shown then return end

    P.title:SetText(RunName(sel))
    local levels = IL.DungeonLevels(sel.d.dungeon)
    local lines = { Time.Both(sel.d.start), format(L["Organizer: %s"], IL.Roster:Colored(sel.d.char))
        .. (levels ~= "" and ("   " .. format(L["Levels %s"], levels)) or "") }
    if sel.d.cancelled then lines[#lines + 1] = UI.Color("bad", L["This run is cancelled."]) end
    if sel.d.note then lines[#lines + 1] = UI.Color("light", sel.d.note) end
    P.info:SetText(table.concat(lines, "\n"))

    local mine = G:MySignup(sel.id)
    if mine then P.role = mine.d.role end
    P.role = IL.Roster:FixRole(IL.Roster.me, P.role)
    P.roleDD:Refresh()
    P.signup:SetLabel(mine and L["Withdraw"] or L["Sign Up"])
    P.signup:SetActive(not sel.d.cancelled or mine ~= nil)
    P.cancel:SetLabel(sel.d.cancelled and L["Restore Run"] or L["Cancel Run"])
    P.seats:SetRows((SeatRows(sel)))
end
