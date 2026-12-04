-- Schedule: upcoming raids, your signup, the roster with officer controls, and the event editor.
local _, IL = ...
local L = IL.L
local UI = IL.UI
local Sch = IL.Schedule
local P = { role = "dps" }

local function Event() return P.event and Sch:Get(P.event) end

local function TeamNames(e)
    local names = {}
    for _, id in ipairs(e.d.teams) do names[#names + 1] = IL.Teams:Name(id) end
    return table.concat(names, ", ")
end

---------------------------------------------------------------------------
-- Event editor
---------------------------------------------------------------------------
local E = {}
local DAYS_AHEAD, STEP = 60, 15  -- the date list covers the next 60 days; start times go in 15-minute steps

local DayOf, DayKey, AddDays, DayLabel = IL.Time.DayOf, IL.Time.DayKey, IL.Time.AddDays, IL.Time.DayLabel

local TimeLabel = IL.Time.Clock

local function RaidSize(key)
    for _, r in ipairs(IL.RAIDS) do if r.key == key then return r.size end end
    return 20
end

local function SetWanted(roles)
    E.tanks:SetText(tostring(roles.tank or 0))
    E.healers:SetText(tostring(roles.healer or 0))
    E.dps:SetText(tostring(roles.dps or 0))
end

-- Opens the editor on event e, or for a new event on `day` (default tomorrow).
local function OpenEditor(e, day)
    E.id = e and e.id
    local d = e and e.d or { title = "", raid = "hyjal", teams = {}, duration = 180, size = 20, roles = {} }
    -- Teams deleted since the event was made drop out: the picker only lists live teams, so they couldn't be unticked.
    E.raid, E.teams = d.raid, {}
    for _, id in ipairs(d.teams) do
        if IL.Teams:Get(id) then E.teams[#E.teams + 1] = id end
    end
    E.title:SetText(d.title)
    if d.start then
        local t = date("*t", d.start + IL.Time.ServerOffset())
        E.day, E.minutes = DayOf(d.start), t.hour * 60 + t.min
    else
        -- A new event: on the day given or tomorrow, at 20:00 server time.
        E.day, E.minutes = day or AddDays(DayOf(GetServerTime()), 1), 20 * 60
    end
    E.duration:SetText(tostring(d.duration))
    -- A new event starts from the guild's counts for its raid's size; an existing one keeps its own.
    if d.roles and next(d.roles) then SetWanted(d.roles) else SetWanted(Sch:WantedRoles(RaidSize(E.raid))) end
    E.notes:SetText(d.notes or "")
    E.now:SetText(format(L["Server time now: %s"], IL.Time.Server(GetServerTime())))
    for _, dd in ipairs({ E.raidDD, E.teamDD, E.dateDD, E.timeDD }) do dd:Refresh() end
    E.frame:Show()
end

local function SaveEditor()
    if #E.teams == 0 and not IL.Perm:Me("schedule.edit") then
        IL:Print(L["Choose the team this raid is for."])
        return
    end
    local raidSize = RaidSize(E.raid)
    local d = {
        title = strtrim(E.title:GetText()) ~= "" and strtrim(E.title:GetText()) or IL.RaidName(E.raid),
        raid = E.raid, teams = E.teams, size = raidSize,
        start = IL.Time.FromServer(E.day.year, E.day.month, E.day.day, floor(E.minutes / 60), E.minutes % 60),
        duration = tonumber(E.duration:GetText()) or 180,
        roles = { tank = tonumber(E.tanks:GetText()) or 0, healer = tonumber(E.healers:GetText()) or 0,
            dps = tonumber(E.dps:GetText()) or 0 },
        notes = strtrim(E.notes:GetText()) ~= "" and E.notes:GetText() or nil,
    }
    local id = Sch:Save(E.id, d)
    if id then
        P.event = id
        E.frame:Hide()
    end
end

local function BuildEditor(parent)
    local f = CreateFrame("Frame", nil, parent, "BackdropTemplate")
    f:SetAllPoints()
    f:SetFrameLevel(parent:GetFrameLevel() + 20)
    f:EnableMouse(true)
    UI:Skin(f, "window", true)
    f:Hide()
    E.frame = f
    local head = UI:Heading(f, L["Raid Event"])
    head:SetPoint("TOPLEFT", 10, -8)

    -- The shared form layout (UI:Form): one label column, one control column.
    local form = UI:Form(f, 160, -40)

    E.title = form:Edit(L["Title"], 300, { maxLetters = 60 })

    E.raidDD = form:Dropdown(L["Raid"], 220, function() return IL.RaidName(E.raid) end, function()
        local items = {}
        for _, r in ipairs(IL.RAIDS) do
            items[#items + 1] = { text = format("%s (%d)", r.name, r.size), checked = E.raid == r.key,
                onSelect = function()
                    -- Picking another raid resets Wanted to the guild's counts for its size.
                    if E.raid ~= r.key then SetWanted(Sch:WantedRoles(r.size)) end
                    E.raid = r.key
                end }
        end
        return items
    end)

    E.teamDD = form:Dropdown(L["Teams"], 300, function()
        local names = {}
        for _, id in ipairs(E.teams or {}) do names[#names + 1] = IL.Teams:Name(id) end
        return #names > 0 and table.concat(names, ", ") or L["Choose Teams"]
    end, function()
        local items = {}
        -- Without schedule.edit, only the teams this character leads.
        local teams = IL.Perm:Me("schedule.edit") and IL.Teams:List() or IL.Teams:Led(IL.Roster.me)
        for _, t in ipairs(teams) do
            local on = IL.Util.Contains(E.teams, t.id)
            items[#items + 1] = { text = t.d.name, checked = on, onSelect = function()
                if on then
                    for i, id in ipairs(E.teams) do if id == t.id then table.remove(E.teams, i) break end end
                else
                    E.teams[#E.teams + 1] = t.id
                end
            end }
        end
        return items
    end)

    -- Date: the next DAYS_AHEAD days, plus the event's own day when it's outside them.
    E.dateDD = form:Dropdown(L["Date"], 220, function() return E.day and DayLabel(E.day) or "" end, function()
        local items, today, seen = {}, DayOf(GetServerTime()), false
        for i = 0, DAYS_AHEAD - 1 do
            local d = AddDays(today, i)
            local on = DayKey(d) == DayKey(E.day)
            seen = seen or on
            items[#items + 1] = { text = DayLabel(d), checked = on, onSelect = function() E.day = d end }
        end
        if not seen then table.insert(items, 1, { text = DayLabel(E.day), checked = true }) end
        return items
    end)
    E.now = UI:Text(f, "small")
    E.now:SetPoint("LEFT", E.dateDD, "RIGHT", 12, 0)
    E.now:SetTextColor(unpack(UI.colors.dim))

    -- Start time in STEP-minute steps, plus the event's own time when it's between them.
    E.timeDD = form:Dropdown(L["Start Time (Server)"], 110, function() return E.minutes and TimeLabel(E.minutes) or "" end, function()
        local items = {}
        for m = 0, 24 * 60 - STEP, STEP do
            items[#items + 1] = { text = TimeLabel(m), checked = m == E.minutes, onSelect = function() E.minutes = m end }
        end
        if E.minutes % STEP ~= 0 then
            table.insert(items, floor(E.minutes / STEP) + 2, { text = TimeLabel(E.minutes), checked = true })
        end
        return items
    end)

    E.duration = form:Edit(L["Duration (Minutes)"], 70, { numeric = true, maxLetters = 4 })

    -- Role targets on one row, in fixed columns (text width isn't final until the fonts settle).
    local wantRow = form:Row(L["Wanted"])
    for i, spec in ipairs({ { "tanks", L["Tanks"] }, { "healers", L["Healers"] }, { "dps", L["Damage"] } }) do
        local x = form.x + (i - 1) * 140
        local t = UI:Text(f, "normal")
        t:SetPoint("LEFT", f, "TOPLEFT", x, wantRow - 11)
        t:SetText(spec[2])
        local eb = UI:Edit(f, 44, 22, { numeric = true, maxLetters = 2 })
        eb:SetPoint("TOPLEFT", f, "TOPLEFT", x + 76, wantRow)
        E[spec[1]] = eb
    end

    E.notes = form:Edit(L["Notes"], 460, { maxLetters = 200 })
    local X, y = form.x, form.y

    local save = UI:Button(f, L["Save"], 110, 24, SaveEditor)
    save:SetPoint("TOPLEFT", X, y - 4)
    local cancel = UI:Button(f, L["Cancel"], 110, 24, function() f:Hide() end)
    cancel:SetPoint("LEFT", save, "RIGHT", 8, 0)
end

---------------------------------------------------------------------------
-- Raid details: the raid, my signup, and the roster builder in two tabs: who's going (Roster) and how the confirmed
-- players sit in raid groups (Groups). Everyone sees the builder; those who manage the raid drag players between its
-- boxes (or right-click a player for the status menu).
---------------------------------------------------------------------------
local C = { cells = {} }  -- the calendar (below)
local B = { tab = "roster" }  -- the builder
local CARD_H, CARD_GAP, BOX_TOP = 22, 2, 24
local ROLE_ATLAS = { tank = "groupfinder-icon-role-micro-tank", healer = "groupfinder-icon-role-micro-heal",
    dps = "groupfinder-icon-role-micro-dps" }

-- The panel's two views: the calendar and one raid's details (P.detail). Opens on the calendar.
local function ShowDetail(id)
    if id then P.event = id end
    P.back:SetLabel("< " .. (C.view == "list" and L["List"] or L["Calendar"]))
    C.frame:Hide()
    P.detail:Show()
    P.refresh()
end

local function ShowCalendar()
    P.detail:Hide()
    C.frame:Show()
    C.refresh()
end

local function CanManage()
    local e = Event()
    return e ~= nil and Sch:CanManage(IL.Roster.me, e)
end

local ClassIcon = UI.ClassIcon

local SWAP_LABELS = { pending = L["Swap Requested"], approved = L["Swap Approved"], declined = L["Swap Declined"] }
local SWAP_COLORS = { pending = "alert", approved = "good", declined = "bad" }

local function RosterMenu(row, anchor)
    local items = {}
    if row.swap then
        items[#items + 1] = { text = format(L["Swap: %s to %s"], IL.Roster:Name(row.seat), IL.Roster:Name(row.wanted)),
            header = true }
        items[#items + 1] = { text = L["Approve Swap"], checked = row.swap == "approved", icon = ClassIcon(row.wanted),
            onSelect = function() Sch:DecideSwap(P.event, row.main, row.wanted, true) end }
        items[#items + 1] = { text = L["Decline Swap"], checked = row.swap == "declined", icon = ClassIcon(row.seat),
            onSelect = function() Sch:DecideSwap(P.event, row.main, row.wanted, false) end }
        items[#items + 1] = { text = L["Status"], header = true }
    end
    for _, status in ipairs(Sch.OFFICER) do
        items[#items + 1] = { text = Sch.LABELS[status], checked = row.officer == status, onSelect = function()
            if status == "confirmed" and not row.role then
                IL:Print(format(L["Drop %s onto Tank, Healer or Damage: they have no role yet."], IL.Roster:Name(row.char)))
                return
            end
            Sch:SetOfficerStatus(P.event, row.main, status)
        end }
    end
    items[#items + 1] = { text = L["Clear Officer Status"], onSelect = function()
        Sch:SetOfficerStatus(P.event, row.main, nil)
    end }
    UI:OpenMenu(anchor, items, 180)
end

---------------------------------------------------------------------------
-- Player cards: class icon with an online dot, the character's name in class color, a badge for a signup that isn't
-- a plain yes, and the role icon.
---------------------------------------------------------------------------
local BADGE_COLORS = { late = "gold", tentative = "gold", absent = "bad", none = "dim" }

local function CardTooltip(tt, card)
    local r = card.row
    if not r then return false end
    tt:AddLine(IL.Roster:Colored(r.char))
    if r.alt then tt:AddLine(format(L["Alt of %s"], IL.Roster:Name(r.main)), 0.8, 0.8, 0.8) end
    if r.swap then
        tt:AddLine(format(L["Rostered as %s, asking to bring %s"], UI.IconName(r.seat), UI.IconName(r.wanted)), 1, 1, 1)
        tt:AddLine(SWAP_LABELS[r.swap] .. (r.swap ~= "approved" and ("  |  " .. L["counted as the rostered character"]) or ""),
            unpack(UI.colors[SWAP_COLORS[r.swap]]))
    end
    tt:AddLine(Sch.LABELS[r.status] .. (r.role and ("  |  " .. Sch.LABELS[r.role]) or ""), 1, 1, 1)
    if r.role and r.signupRole and r.role ~= r.signupRole then
        tt:AddLine(format(L["Signed up as %s"], Sch.LABELS[r.signupRole]), 0.8, 0.8, 0.8)
    end
    if r.officer then
        tt:AddLine(Sch.LABELS[r.officer] .. (r.group and ("  |  " .. format(L["Group %d"], r.group)) or ""),
            unpack(UI.colors.gold))
    end
    local online = IL.Roster:IsOnline(r.char)
    tt:AddLine(online and L["Online"] or L["Offline"], unpack(online and UI.colors.good or UI.colors.dim))
    if r.note then tt:AddLine(r.note, 0.8, 0.8, 0.8, true) end
    local history = Sch:History(P.event, r.main)
    if #history > 0 then
        tt:AddLine(" ")
        tt:AddLine(L["History"], unpack(UI.colors.gold))
        for i = math.max(1, #history - 7), #history do
            local e = history[i]
            local text
            if e.who == "member" then
                text = e.s == "withdrawn" and L["Withdrew"] or ((Sch.LABELS[e.s] or "")
                    .. (e.r and (" (" .. Sch.LABELS[e.r] .. ")") or "")
                    .. (e.c and (" " .. format(L["as %s"], IL.Roster:Name(e.c))) or ""))
            else
                local what
                if e.ok then what = format(L["Swap to %s approved"], IL.Roster:Name(e.ok))
                elseif e.no then what = format(L["Swap to %s declined"], IL.Roster:Name(e.no))
                elseif e.s == "none" then what = L["Status cleared"]
                else what = (Sch.LABELS[e.s] or "") .. (e.r and (" (" .. Sch.LABELS[e.r] .. ")") or "") end
                text = format(L["%s by %s"], what, IL.Roster:Name(e.by))
            end
            local color = e.who == "leader" and UI.colors.gold or UI.colors.light
            tt:AddDoubleLine(text, IL.Time.Server(e.t), color[1], color[2], color[3], 0.6, 0.6, 0.6)
        end
    end
    if CanManage() then tt:AddLine(L["Drag to move. Right-click for the status menu."], unpack(UI.colors.dim)) end
end

local function NewCard(box)
    local c = CreateFrame("Button", nil, box)
    c:SetHeight(CARD_H)
    c:RegisterForClicks("RightButtonUp")
    c.bg = c:CreateTexture(nil, "BACKGROUND")
    c.bg:SetAllPoints()
    c.bg:SetColorTexture(1, 1, 1, 0.05)
    c.bar = c:CreateTexture(nil, "ARTWORK")
    c.bar:SetPoint("TOPLEFT")
    c.bar:SetPoint("BOTTOMLEFT")
    c.bar:SetWidth(2)
    local hl = c:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetColorTexture(1, 1, 1, 0.08)
    c.icon = c:CreateTexture(nil, "ARTWORK")
    c.icon:SetSize(18, 18)
    c.icon:SetPoint("LEFT", 5, 0)
    c.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    c.dotEdge = c:CreateTexture(nil, "OVERLAY", nil, 1)
    c.dotEdge:SetSize(8, 8)
    c.dotEdge:SetPoint("CENTER", c.icon, "BOTTOMRIGHT", -1, 1)
    c.dotEdge:SetColorTexture(0, 0, 0, 1)
    c.dot = c:CreateTexture(nil, "OVERLAY", nil, 2)
    c.dot:SetSize(6, 6)
    c.dot:SetPoint("CENTER", c.dotEdge)
    c.role = c:CreateTexture(nil, "ARTWORK")
    c.role:SetSize(14, 14)
    c.role:SetPoint("RIGHT", -4, 0)
    c.badge = UI:Text(c, "small", "RIGHT")
    c.badge:SetPoint("RIGHT", c.role, "LEFT", -4, 0)
    c.name = UI:Text(c, "normal")
    c.name:SetPoint("LEFT", c.icon, "RIGHT", 6, 0)
    c.name:SetPoint("RIGHT", c.badge, "LEFT", -4, 0)
    c.name:SetWordWrap(false)
    c:SetScript("OnClick", function(s) if s.row and CanManage() then RosterMenu(s.row, s) end end)
    UI:Tooltip(c, CardTooltip)
    UI:DragSource(c, function(s) return CanManage() and s.row or nil end,
        function(_, r) return ClassIcon(r.char), IL.Roster:Colored(r.char) end)
    -- In a raid group, dropping a player onto another swaps their seats.
    if box.swap then
        UI:DropTarget(c, function(r, s) return s.row ~= nil and r.main ~= s.row.main and r.officer == "confirmed" end,
            function(r, s) Sch:SwapGroups(P.event, r.main, s.row.main) end)
    end
    return c
end

local function SetCard(c, r)
    c.row = r
    local entry = IL.Roster:Get(r.char)
    local cc = entry and RAID_CLASS_COLORS[entry.class]
    c.bar:SetColorTexture(cc and cc.r or 0.6, cc and cc.g or 0.6, cc and cc.b or 0.6, 1)
    c.icon:SetTexture(ClassIcon(r.char))
    c.name:SetText(IL.Roster:Colored(r.char))
    c.role:SetShown(r.role ~= nil)
    if r.role then c.role:SetAtlas(ROLE_ATLAS[r.role]) end
    local badge = BADGE_COLORS[r.status]
    local text = badge and UI.Color(badge, Sch.LABELS[r.status]) or ""
    if r.swap == "pending" then
        text = UI.Color("alert", L["Swap?"]) .. (text ~= "" and (" " .. text) or "")
    elseif r.swap == "approved" then
        text = UI.Color("good", L["Swapped"]) .. (text ~= "" and (" " .. text) or "")
    end
    c.badge:SetText(text)
    local dot = UI.OnlineColor(r.char)
    c.dot:SetColorTexture(dot[1], dot[2], dot[3], 1)
    -- Players who said no or haven't answered are faded until an officer places them.
    c:SetAlpha((r.status == "absent" or r.status == "none") and not r.officer and 0.55 or 1)
end

---------------------------------------------------------------------------
-- Boxes: a titled box of cards in one or more columns, with section headings, scrolled with the mouse wheel.
---------------------------------------------------------------------------
local function LayoutBox(b)
    local w, h = b:GetSize()
    if w < 40 or h < 40 then return end
    local cols = b.cols
    local cw = (w - 4 - UI.BAR_GUTTER - (cols - 1) * 4) / cols
    -- Lines: a heading, or up to `cols` cards.
    local lines, line = {}, nil
    for _, it in ipairs(b.items or {}) do
        if it.header then
            lines[#lines + 1] = { header = it.header }
            line = nil
        else
            if not line or #line.cards == cols then
                line = { cards = {} }
                lines[#lines + 1] = line
            end
            line.cards[#line.cards + 1] = it
        end
    end
    local fit = math.max(1, floor((h - BOX_TOP - 4) / (CARD_H + CARD_GAP)))
    b.offset = math.max(0, math.min(b.offset, #lines - fit))
    local nCard, nHead = 0, 0
    for i = b.offset + 1, math.min(#lines, b.offset + fit) do
        local y = -BOX_TOP - (i - b.offset - 1) * (CARD_H + CARD_GAP)
        local ln = lines[i]
        if ln.header then
            nHead = nHead + 1
            local fs = b.heads[nHead]
            if not fs then
                fs = UI:Text(b, "small")
                fs:SetTextColor(unpack(UI.colors.dim))
                b.heads[nHead] = fs
            end
            fs:ClearAllPoints()
            fs:SetPoint("BOTTOMLEFT", b, "TOPLEFT", 6, y - CARD_H + 4)
            fs:SetText(ln.header)
            fs:Show()
        else
            for col, r in ipairs(ln.cards) do
                nCard = nCard + 1
                local c = b.cards[nCard] or NewCard(b)
                b.cards[nCard] = c
                c:ClearAllPoints()
                c:SetPoint("TOPLEFT", 4 + (col - 1) * (cw + 4), y)
                c:SetWidth(cw)
                SetCard(c, r)
                c:Show()
            end
        end
    end
    for i = nCard + 1, #b.cards do b.cards[i]:Hide(); b.cards[i].row = nil end
    for i = nHead + 1, #b.heads do b.heads[i]:Hide() end
    b.bar:Update(b.offset, #lines, fit)
end

-- opts: skin (false for a plain box inside another), cols, swap (cards swap seats when dropped on), accept, drop.
local function NewBox(parent, title, opts)
    local b = CreateFrame("Frame", nil, parent, "BackdropTemplate")
    if opts.skin ~= false then UI:Skin(b, "panel") end
    b.title = UI:Text(b, "gold")
    b.title:SetPoint("TOPLEFT", 6, -5)
    b.title:SetText(title)
    b.count = UI:Text(b, "small", "RIGHT")
    b.count:SetPoint("TOPRIGHT", -6, -7)
    b.cols, b.swap, b.cards, b.heads, b.offset, b.items = opts.cols or 1, opts.swap, {}, {}, 0, {}
    b.bar = UI:RowScrollbar(b, function(offset)
        b.offset = offset
        LayoutBox(b)
    end, { top = BOX_TOP, bottom = 4 })
    b:EnableMouseWheel(true)
    b:SetScript("OnMouseWheel", function(s, delta)
        s.offset = math.max(0, s.offset - delta)
        LayoutBox(s)
    end)
    b:SetScript("OnSizeChanged", LayoutBox)
    if opts.accept then UI:DropTarget(b, opts.accept, opts.drop) end
    return b
end

local function Fill(b, items, count)
    b.items = items
    b.count:SetText(count or "")
    LayoutBox(b)
end

---------------------------------------------------------------------------
-- The two tabs.
---------------------------------------------------------------------------
local function BuildRosterTab(area)
    local t = CreateFrame("Frame", nil, area)
    t:SetAllPoints()
    B.rosterTab = t
    B.pool = NewBox(t, L["Signups"], {
        accept = function(r) return r.officer ~= nil end,
        drop = function(r) Sch:SetOfficerStatus(P.event, r.main, nil) end,
    })
    B.pool:SetPoint("TOPLEFT")
    B.pool:SetPoint("BOTTOMLEFT")
    B.pool:SetWidth(210)

    -- Confirmed, in three role columns. Dropping onto a column confirms the player in that role for this raid;
    -- dropping elsewhere in the box confirms them in the role they signed up with.
    local conf = NewBox(t, L["Confirmed"], {
        accept = function(r) return r.officer ~= "confirmed" end,
        drop = function(r)
            if not r.role then
                IL:Print(format(L["Drop %s onto Tank, Healer or Damage: they have no role yet."], IL.Roster:Name(r.char)))
                return
            end
            Sch:SetOfficerStatus(P.event, r.main, "confirmed")
        end,
    })
    conf:SetPoint("TOPLEFT", B.pool, "TOPRIGHT", 6, 0)
    conf:SetPoint("RIGHT")
    -- Standby and Bench below get two rows of cards (they scroll); Confirmed takes the rest.
    conf:SetPoint("BOTTOM", t, "BOTTOM", 0, BOX_TOP + 2 * (CARD_H + CARD_GAP) + 14)
    B.confirmed = conf
    B.roles = {}
    for i, role in ipairs(Sch.ROLES) do
        local rb = NewBox(conf, Sch.LABELS[role], { skin = false,
            accept = function(r)
                return (r.officer ~= "confirmed" or r.role ~= role) and IL.Util.Contains(IL.Roster:AllowedRoles(r.char, Sch.ROLES), role)
            end,
            drop = function(r) Sch:SetOfficerStatus(P.event, r.main, "confirmed", role) end,
        })
        rb.title:SetTextColor(unpack(UI.colors.light))
        B.roles[role] = rb
        rb.index = i
    end
    conf:HookScript("OnSizeChanged", function(s)
        local w = (s:GetWidth() - 8) / 3
        for _, rb in pairs(B.roles) do
            rb:ClearAllPoints()
            rb:SetPoint("TOPLEFT", 4 + (rb.index - 1) * w, -20)
            rb:SetPoint("BOTTOMLEFT", 4 + (rb.index - 1) * w, 4)
            rb:SetWidth(w)
        end
    end)

    B.standby = NewBox(t, L["Standby"], { cols = 2,
        accept = function(r) return r.officer ~= "standby" end,
        drop = function(r) Sch:SetOfficerStatus(P.event, r.main, "standby") end,
    })
    B.standby:SetPoint("TOPLEFT", conf, "BOTTOMLEFT", 0, -6)
    B.standby:SetPoint("BOTTOM")
    B.standby:SetPoint("RIGHT", conf, "CENTER", -3, 0)
    B.bench = NewBox(t, L["Bench"], { cols = 2,
        accept = function(r) return r.officer ~= "bench" end,
        drop = function(r) Sch:SetOfficerStatus(P.event, r.main, "bench") end,
    })
    B.bench:SetPoint("TOPLEFT", conf, "BOTTOM", 3, -6)
    B.bench:SetPoint("BOTTOMRIGHT")
end

local function BuildGroupsTab(area)
    local t = CreateFrame("Frame", nil, area)
    t:SetAllPoints()
    B.groupsTab = t
    B.unseated = NewBox(t, L["Not Seated"], {
        accept = function(r) return r.officer == "confirmed" and r.group ~= nil end,
        drop = function(r) Sch:SetGroup(P.event, r.main, nil) end,
    })
    B.unseated:SetPoint("TOPLEFT")
    B.unseated:SetPoint("BOTTOMLEFT")
    B.unseated:SetWidth(210)
    B.groups = {}
    for g = 1, 8 do
        B.groups[g] = NewBox(t, format(L["Group %d"], g), { swap = true,
            accept = function(r) return r.officer == "confirmed" and r.group ~= g end,
            drop = function(r)
                if not Sch:SetGroup(P.event, r.main, g) then IL:Print(L["That group is full. Drop onto a player to swap."]) end
            end,
        })
    end
    t:SetScript("OnSizeChanged", function() B.LayoutGroups() end)
end

-- Up to four groups per row, as many as the raid fills.
function B.LayoutGroups()
    local t = B.groupsTab
    local w = t:GetWidth() - 216
    if w < 100 then return end
    local n = B.groupCount or 4
    local perRow = math.min(4, n)
    local gw = (w - (perRow - 1) * 6) / perRow
    local gh = BOX_TOP + 5 * (CARD_H + CARD_GAP) + 6
    for g, box in ipairs(B.groups) do
        box:ClearAllPoints()
        if g <= n then
            local col, row = (g - 1) % perRow, floor((g - 1) / perRow)
            box:SetPoint("TOPLEFT", 216 + col * (gw + 6), -row * (gh + 6))
            box:SetSize(gw, gh)
            box:Show()
        else
            box:Hide()
        end
    end
end

local ROLE_ORDER = { tank = 1, healer = 2, dps = 3 }
local function ByRole(a, b)
    local ra, rb = ROLE_ORDER[a.role] or 4, ROLE_ORDER[b.role] or 4
    if ra ~= rb then return ra < rb end
    return IL.Roster:Name(a.char) < IL.Roster:Name(b.char)
end

function B.refresh(e)
    B.rosterTab:SetShown(B.tab == "roster")
    B.groupsTab:SetShown(B.tab == "groups")
    B.tabRoster:SetSelected(B.tab == "roster")
    B.tabGroups:SetSelected(B.tab == "groups")
    local rows = e and Sch:Roster(e.id) or {}

    -- Roster tab
    local going, noAnswer, absent, noRole = {}, {}, {}, {}
    local roles, standby, bench = { tank = {}, healer = {}, dps = {} }, {}, {}
    local confirmed = 0
    for _, r in ipairs(rows) do
        if r.officer == "confirmed" then
            confirmed = confirmed + 1
            -- Confirmed with no role known (from the status menu, or before roles were set): waits in the pool.
            table.insert(r.role and roles[r.role] or noRole, r)
        elseif r.officer == "standby" then
            standby[#standby + 1] = r
        elseif r.officer == "bench" then
            bench[#bench + 1] = r
        elseif r.status == "none" then
            noAnswer[#noAnswer + 1] = r
        elseif r.status == "absent" then
            absent[#absent + 1] = r
        else
            going[#going + 1] = r
        end
    end
    local pool = {}
    if #noRole > 0 then pool[#pool + 1] = { header = format(L["Confirmed, No Role (%d)"], #noRole) } end
    for _, r in ipairs(noRole) do pool[#pool + 1] = r end
    if #noRole > 0 and #going > 0 then pool[#pool + 1] = { header = L["Coming"] } end
    for _, r in ipairs(going) do pool[#pool + 1] = r end
    if #noAnswer > 0 then pool[#pool + 1] = { header = format("%s (%d)", Sch.LABELS.none, #noAnswer) } end
    for _, r in ipairs(noAnswer) do pool[#pool + 1] = r end
    if #absent > 0 then pool[#pool + 1] = { header = format("%s (%d)", Sch.LABELS.absent, #absent) } end
    for _, r in ipairs(absent) do pool[#pool + 1] = r end
    Fill(B.pool, pool, tostring(#going))
    local want = e and e.d.roles or {}
    B.confirmed.count:SetText(e and format("%d/%d", confirmed, e.d.size or 0) or "")
    for role, rb in pairs(B.roles) do
        Fill(rb, roles[role], format("%d/%d", #roles[role], want[role] or 0))
    end
    Fill(B.standby, standby, tostring(#standby))
    Fill(B.bench, bench, tostring(#bench))

    -- Groups tab
    B.groupCount = e and Sch:GroupCount(e) or 4
    B.LayoutGroups()
    local unseated, seated = {}, {}
    for g = 1, 8 do seated[g] = {} end
    for _, r in ipairs(rows) do
        if r.officer == "confirmed" then
            if r.group then table.insert(seated[r.group], r) else unseated[#unseated + 1] = r end
        end
    end
    table.sort(unseated, ByRole)
    Fill(B.unseated, unseated, tostring(#unseated))
    for g, box in ipairs(B.groups) do
        table.sort(seated[g], ByRole)
        Fill(box, seated[g], format("%d/5", #seated[g]))
    end
end

---------------------------------------------------------------------------
-- The detail view: header, my signup, the tabs and the officer buttons.
---------------------------------------------------------------------------
local function BuildDetail(f)
    P.back = UI:Button(f, "< " .. L["Calendar"], 100, 22, ShowCalendar)
    P.back:SetPoint("TOPLEFT", 4, -1)
    P.title = UI:Text(f, "title")
    P.title:SetPoint("LEFT", P.back, "RIGHT", 12, 0)
    P.title:SetPoint("RIGHT", -150, 0)
    P.title:SetWordWrap(false)
    P.editBtn = UI:Button(f, L["Edit..."], 134, 22, function(s)
        local e = Event()
        if not e then return end
        local items = {
            { text = L["Edit Event"], onSelect = function() OpenEditor(e) end },
            { text = L["Cancel Event"], onSelect = function()
                UI:Confirm(L["Cancel Event"], format(L["Cancel %s?"], e.d.title), function() Sch:Cancel(e.id) end)
            end },
        }
        if IL.Perm:Me("schedule.edit") then
            items[#items + 1] = { text = L["Delete Event"], onSelect = function()
                UI:Confirm(L["Delete Event"], format(L["Delete %s?"], e.d.title), function()
                    Sch:Delete(e.id)
                    P.event = nil
                    ShowCalendar()
                end)
            end }
        end
        UI:OpenMenu(s, items, 160)
    end)
    P.editBtn:SetPoint("TOPRIGHT", -4, -1)
    P.info = UI:Text(f, "small")
    P.info:SetPoint("TOPLEFT", 4, -30)
    P.info:SetPoint("RIGHT", -4, 0)
    P.info:SetWordWrap(true)
    P.info:SetMaxLines(2)

    -- My signup: a titled box, so it doesn't read as controls for the roster below.
    local mine = CreateFrame("Frame", nil, f, "BackdropTemplate")
    UI:Skin(mine, "panel")
    mine:SetPoint("TOPLEFT", 4, -58)
    mine:SetPoint("RIGHT", -4, 0)
    mine:SetHeight(56)
    local mineLabel = UI:Text(mine, "gold")
    mineLabel:SetPoint("TOPLEFT", 8, -6)
    mineLabel:SetText(L["Your Signup"])
    P.statusButtons = {}
    local prev
    for _, status in ipairs(Sch.STATUSES) do
        local b = UI:Button(mine, Sch.LABELS[status], 80, 22, function()
            local main = IL.Roster:Main(IL.Roster.me)
            local cur = Sch:Signup(P.event, main)
            if not Sch:SignUp(P.event, status, P.role, P.char or (cur and cur.d.char), cur and cur.d.note) then
                IL:Print(L["Signups for this raid are closed."])
            end
        end)
        if prev then b:SetPoint("LEFT", prev, "RIGHT", 4, 0) else b:SetPoint("TOPLEFT", 8, -26) end
        P.statusButtons[status] = b
        prev = b
    end
    P.roleDD = UI:Dropdown(mine, 90, 22, function() return Sch.LABELS[P.role] end, function()
        local items = {}
        for _, role in ipairs(IL.Roster:AllowedRoles(P.char or IL.Roster.me, Sch.ROLES)) do
            items[#items + 1] = { text = Sch.LABELS[role], checked = P.role == role, onSelect = function()
                P.role = role
                local cur = Sch:Signup(P.event, IL.Roster:Main(IL.Roster.me))
                if cur then Sch:SignUp(P.event, cur.d.status, role, cur.d.char, cur.d.note) end
            end }
        end
        return items
    end)
    P.roleDD:SetPoint("LEFT", prev, "RIGHT", 10, 0)
    P.charDD = UI:Dropdown(mine, 140, 22, function()
        return IL.Roster:Name(P.char or IL.Roster.me)
    end, function()
        local items = {}
        for _, guid in ipairs(IL.Roster:Chars(IL.Roster:Main(IL.Roster.me))) do
            items[#items + 1] = { text = IL.Roster:Colored(guid), icon = UI.ClassIcon(guid), checked = (P.char or IL.Roster.me) == guid,
                onSelect = function()
                    P.char = guid
                    local e = Event()
                    local cur = Sch:Signup(P.event, IL.Roster:Main(IL.Roster.me))
                    if not cur then return end
                    if e and Sch:IsOpen(e) then
                        Sch:SignUp(P.event, cur.d.status, cur.d.role, guid, cur.d.note)
                    else
                        Sch:RequestSwap(P.event, guid)
                    end
                end }
        end
        return items
    end)
    P.charDD:SetPoint("LEFT", P.roleDD, "RIGHT", 6, 0)
    -- Only adds a note to an answer already given; it never answers for me.
    P.note = UI:Button(mine, L["Note"], 60, 22, function()
        local main = IL.Roster:Main(IL.Roster.me)
        local cur = Sch:Signup(P.event, main)
        if not cur then
            IL:Print(L["Choose Signed Up, Tentative, Late or Absent first, then add a note."])
            return
        end
        UI:Prompt(L["Signup Note"], L["Note for the raid leader"], cur.d.note or "", function(text)
            Sch:SignUp(P.event, cur.d.status, cur.d.role, cur.d.char, text)
        end)
    end)
    P.note:SetPoint("LEFT", P.charDD, "RIGHT", 6, 0)
    P.withdraw = UI:Button(mine, L["Withdraw"], 80, 22, function()
        local e = Event()
        if not e then return end
        UI:Confirm(L["Withdraw Signup"], format(L["Withdraw your signup for %s?"], e.d.title), function()
            if not Sch:Withdraw(e.id) then IL:Print(L["Signups for this raid are closed."]) end
        end)
    end)
    P.withdraw:SetPoint("LEFT", P.note, "RIGHT", 6, 0)
    UI:Tooltip(P.withdraw, L["Takes your signup back to not answered, until signups close. After that, choose Absent."])
    UI:Tooltip(P.charDD, L["The character you're bringing. Choosing one other than your team seat asks the raid leaders to approve a swap; after signups close you can still ask."])
    -- On the title line: the button row fills the box's width (the window has a fixed size).
    P.swapState = UI:Text(mine, "small")
    P.swapState:SetPoint("LEFT", mineLabel, "RIGHT", 12, 0)
    P.swapState:SetPoint("RIGHT", -8, 0)
    P.swapState:SetWordWrap(false)

    -- Tabs and the roster counts.
    B.tabRoster = UI:Button(f, L["Roster"], 90, 22, function() B.tab = "roster"; P.refresh() end)
    B.tabRoster:SetPoint("TOPLEFT", 4, -122)
    B.tabGroups = UI:Button(f, L["Groups"], 90, 22, function() B.tab = "groups"; P.refresh() end)
    B.tabGroups:SetPoint("LEFT", B.tabRoster, "RIGHT", 4, 0)
    -- They switch what the board lists: the game's tab art under the Forever skin.
    B.tabRoster.libTab, B.tabGroups.libTab = true, true
    UI:Reskin(B.tabRoster)
    UI:Reskin(B.tabGroups)
    P.counts = UI:Text(f, "small")
    P.counts:SetPoint("LEFT", B.tabGroups, "RIGHT", 12, 0)
    P.counts:SetPoint("RIGHT", -4, 0)
    P.counts:SetWordWrap(false)
    local hover = CreateFrame("Frame", nil, f)
    hover:SetAllPoints(P.counts)
    UI:Tooltip(hover, function(tt)
        local e = Event()
        if not e then return false end
        local c = Sch:Counts(e.id)
        tt:AddLine(format(L["Going by Class (%d)"], c.total))
        UI.ClassCountLines(tt, c.classes)
        if c.swaps > 0 then tt:AddLine(format(L["%d swap(s) waiting for approval"], c.swaps), unpack(UI.colors.alert)) end
    end)

    local area = CreateFrame("Frame", nil, f)
    area:SetPoint("TOPLEFT", 4, -150)
    area:SetPoint("BOTTOMRIGHT", -4, 32)
    BuildRosterTab(area)
    BuildGroupsTab(area)

    P.invite = UI:Button(f, L["Invite Roster"], 120, 22, function()
        local n = Sch:InviteRoster(P.event)
        IL:Print(format(L["Invited %d players."], n))
    end)
    P.invite:SetPoint("BOTTOMLEFT", 4, 4)
    P.remind = UI:Button(f, L["Post Reminder to Guild"], 170, 22, function()
        UI:Confirm(L["Post Reminder"], L["Post a signup reminder to guild chat?"], function() Sch:PostReminder(P.event) end)
    end)
    P.remind:SetPoint("LEFT", P.invite, "RIGHT", 6, 0)
    P.seat = UI:Button(f, L["Arrange Raid Groups"], 160, 22, function() Sch:StartSeating(P.event) end)
    P.seat:SetPoint("LEFT", P.remind, "RIGHT", 6, 0)
    UI:Tooltip(P.seat, L["Moves everyone in the raid into the groups planned on the Groups tab."])
end

---------------------------------------------------------------------------
-- Calendar: a month, in as many weeks as it touches (usually five), each raid a chip in its day (server time)
-- colored by my signup. Clicking a chip selects the raid, whose signups the side panel shows; double-clicking it, or
-- Open Raid, opens its details. Clicking a day from today on opens the editor on that day, for those who may plan.
---------------------------------------------------------------------------
local MAX_ROWS, GAP, CHIP_H, TOP, SIDE_W = 6, 3, 16, 50, 270

local function Noon(d) return time({ year = d.year, month = d.month, day = d.day, hour = 12 }) end

-- The first of the month `delta` months after d's.
local function AddMonths(d, delta)
    local t = date("*t", time({ year = d.year, month = d.month + delta, day = 1, hour = 12 }))
    return { year = t.year, month = t.month, day = 1 }
end

local function DaysInMonth(d)
    return date("*t", time({ year = d.year, month = d.month + 1, day = 0, hour = 12 })).day
end

-- Members' group runs (Groups) share the calendar: a chip whose event has .run, in its own color, green once I'm
-- signed up. Clicking one opens it on the Group Runs page.
local RUN_COLOR = { 0.70, 0.55, 1.0 }

-- A raid's color: my signup on it, grey once it's over or cancelled.
local function ChipColor(e)
    if e.d.cancelled or e.d.start + e.d.duration * 60 <= GetServerTime() then return UI.colors.dim end
    if e.run then return IL.Groups:MySignup(e.run.id) and UI.colors.good or RUN_COLOR end
    local s = Sch:Signup(e.id, IL.Roster:Main(IL.Roster.me))
    local status = s and s.d.status
    if status == "signed" then return UI.colors.good end
    if status == "tentative" or status == "late" then return UI.colors.gold end
    if status == "absent" then return UI.colors.bad end
    return UI:GetAccent()
end

local function ChipTooltip(tt, chip)
    local e = chip.event
    if not e then return false end
    if e.run then
        local r = e.run
        tt:AddLine(e.d.title)
        tt:AddLine(IL.Time.Both(r.d.start), 1, 1, 1)
        tt:AddLine(format(L["Group run by %s, %d/%d seats"], IL.Roster:Colored(r.d.char), IL.Groups:Seating(r).count,
            IL.Groups:Size(r)), 0.8, 0.8, 0.8)
        if r.d.cancelled then tt:AddLine(L["cancelled"], unpack(UI.colors.bad)) end
        tt:AddLine(L["Click to open it in Group Runs."], unpack(UI.colors.dim))
        return
    end
    tt:AddLine(e.d.title)
    tt:AddLine(IL.Time.Both(e.d.start), 1, 1, 1)
    tt:AddLine(format(L["%s, %d minutes"], IL.RaidName(e.d.raid), e.d.duration), 0.8, 0.8, 0.8)
    if #e.d.teams > 0 then tt:AddLine(TeamNames(e), 0.8, 0.8, 0.8) end
    if e.d.cancelled then tt:AddLine(L["cancelled"], unpack(UI.colors.bad)) end
    tt:AddLine(chip.event.id == C.selected and L["Click again to open."] or L["Click to select, click again to open."],
        unpack(UI.colors.dim))
end

local function Select(id)
    C.selected = id
    C.refresh()
end

-- "+N more": every raid that day, in a menu.
local function MoreMenu(chip)
    local items = {}
    for _, e in ipairs(chip.more) do
        items[#items + 1] = { text = IL.Time.Server(e.d.start, "%H:%M") .. "  " .. e.d.title,
            checked = e.id == C.selected, onSelect = function()
                if e.run then UI.OpenRun(e.run.id) else Select(e.id) end
            end }
    end
    UI:OpenMenu(chip, items, 220)
end

local function Chip(cell)
    local b = CreateFrame("Button", nil, cell)
    b:SetHeight(CHIP_H)
    b.bg = b:CreateTexture(nil, "BACKGROUND")
    b.bg:SetAllPoints()
    b.bar = b:CreateTexture(nil, "ARTWORK")
    b.bar:SetPoint("TOPLEFT")
    b.bar:SetPoint("BOTTOMLEFT")
    b.bar:SetWidth(3)
    local hl = b:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetColorTexture(1, 1, 1, 0.12)
    b.text = UI:Text(b, "small")
    b.text:SetPoint("LEFT", 6, 0)
    b.text:SetPoint("RIGHT", -2, 0)
    b.text:SetWordWrap(false)
    b:SetScript("OnClick", function(s)
        -- The first click selects the raid, a click on the selected one opens it. A group run opens on its page.
        if s.event and s.event.run then
            UI.OpenRun(s.event.run.id)
        elseif s.event and s.event.id == C.selected then
            ShowDetail(s.event.id)
        elseif s.event then
            Select(s.event.id)
        elseif s.more then
            MoreMenu(s)
        end
    end)
    b:SetScript("OnDoubleClick", function(s) if s.event and not s.event.run then ShowDetail(s.event.id) end end)
    UI:Tooltip(b, ChipTooltip)
    return b
end

local function FillChips(cell, events)
    local n, slots = #events, C.slots
    local shown = n > slots and slots - 1 or n
    for i = 1, slots do
        local chip = cell.chips[i] or Chip(cell)
        cell.chips[i] = chip
        local y = -18 - (i - 1) * (CHIP_H + 2)
        chip:ClearAllPoints()
        chip:SetPoint("TOPLEFT", 3, y)
        chip:SetPoint("TOPRIGHT", -3, y)
        chip.event, chip.more = nil, nil
        if i <= shown then
            local e = events[i]
            local c = ChipColor(e)
            chip.event = e
            chip.bg:SetColorTexture(c[1], c[2], c[3], e.id == C.selected and 0.6 or 0.25)
            chip.bar:SetColorTexture(c[1], c[2], c[3], 1)
            chip.text:SetText(IL.Time.Server(e.d.start, "%H:%M") .. " " .. e.d.title)
            chip.text:SetTextColor(unpack(e.d.cancelled and UI.colors.dim or UI.colors.light))
            chip:Show()
        elseif i == shown + 1 and n > shown then
            local picked = false
            for j = shown + 1, n do picked = picked or events[j].id == C.selected end
            chip.more = events
            chip.bg:SetColorTexture(1, 1, 1, picked and 0.2 or 0.06)
            chip.bar:SetColorTexture(1, 1, 1, 0.3)
            chip.text:SetText(format(L["+%d more"], n - shown))
            chip.text:SetTextColor(unpack(UI.colors.light))
            chip:Show()
        else
            chip:Hide()
        end
    end
    for i = slots + 1, #cell.chips do cell.chips[i]:Hide() end
end

-- Sizes the grid to its area: seven columns, C.rows rows, as many chips per day as fit.
local function Layout()
    local w, h = C.grid:GetSize()
    if w < 100 or h < 100 then return end
    local rows = C.rows
    local cw = (w - 6 * GAP) / 7
    local ch = (h - TOP - 4 - (rows - 1) * GAP) / rows
    C.slots = math.max(1, floor((ch - 20) / (CHIP_H + 2)))
    for i, cell in ipairs(C.cells) do
        local col, row = (i - 1) % 7, floor((i - 1) / 7)
        cell:ClearAllPoints()
        cell:SetPoint("TOPLEFT", col * (cw + GAP), -(TOP + row * (ch + GAP)))
        cell:SetSize(cw, ch)
        cell:SetShown(row < rows)
    end
    for col, head in ipairs(C.heads) do
        head:ClearAllPoints()
        head:SetPoint("BOTTOM", C.grid, "TOPLEFT", (col - 1) * (cw + GAP) + cw / 2, -(TOP - 4))
    end
end

local function Cell(parent)
    local c = CreateFrame("Button", nil, parent, "BackdropTemplate")
    UI:Skin(c, "panel")
    c.today = c:CreateTexture(nil, "ARTWORK", nil, -8)
    c.today:SetAllPoints()
    c.hl = c:CreateTexture(nil, "HIGHLIGHT")
    c.hl:SetAllPoints()
    c.hl:SetColorTexture(1, 1, 1, 0.05)
    c.num = UI:Text(c, "small")
    c.num:SetPoint("TOPLEFT", 5, -3)
    c.chips = {}
    c:SetScript("OnClick", function(s) if s.canPlan then OpenEditor(nil, s.day) end end)
    return c
end

-- My signup on the raid the side panel shows, keeping my role, character and note if I had answered.
local function QuickSignup(status)
    local e = C.shown and Sch:Get(C.shown)
    if not e then return end
    local main = IL.Roster:Main(IL.Roster.me)
    local cur = Sch:Signup(e.id, main)
    local role = cur and cur.d.role or Sch:DefaultRole(e, main) or "dps"
    if not Sch:SignUp(e.id, status, role, cur and cur.d.char, cur and cur.d.note) then
        IL:Print(L["Signups for this raid are closed."])
    end
end

-- The side panel: the selected raid, my signup buttons and everyone's signups.
local function BuildSide(cf)
    local side = CreateFrame("Frame", nil, cf)
    side:SetPoint("TOPRIGHT", -4, 0)
    side:SetPoint("BOTTOMRIGHT", -4, 0)
    side:SetWidth(SIDE_W)
    C.side = side
    C.sTitle = UI:Text(side, "title")
    -- Whether the panel shows the raid I picked or the next one coming up.
    C.sLabel = UI:Text(side, "small")
    C.sLabel:SetPoint("TOPLEFT", 0, -4)
    C.sLabel:SetTextColor(unpack(UI.colors.dim))
    C.sTitle:SetPoint("TOPLEFT", 0, -18)
    C.sTitle:SetPoint("RIGHT")
    C.sTitle:SetWordWrap(false)
    C.sInfo = UI:Text(side, "small")
    C.sInfo:SetPoint("TOPLEFT", 0, -42)
    C.sInfo:SetPoint("RIGHT")
    C.sInfo:SetWordWrap(true)
    C.sInfo:SetMaxLines(2)
    C.sButtons = {}
    for i, status in ipairs(Sch.STATUSES) do
        local b = UI:Button(side, Sch.LABELS[status], (SIDE_W - 4) / 2, 22, function() QuickSignup(status) end)
        b:SetPoint("TOPLEFT", ((i - 1) % 2) * (SIDE_W / 2 + 2), -106 - floor((i - 1) / 2) * 26)
        C.sButtons[status] = b
    end
    C.sCounts = UI:Text(side, "small")
    C.sCounts:SetPoint("TOPLEFT", 0, -164)
    C.sCounts:SetPoint("RIGHT")
    C.sCounts:SetWordWrap(true)
    C.sRoster = UI:List(side, {
        columns = {
            UI:PlayerColumn(L["Player"], 140, function(r) return r.char end),
            { title = L["Signup"], width = 80, get = function(r)
                local c = r.status == "none" and UI.colors.bad or (r.status == "absent" and UI.colors.dim or UI.colors.good)
                return Sch.LABELS[r.status], c[1], c[2], c[3]
            end },
            { title = L["Role"], width = 0, get = function(r) return r.role and Sch.LABELS[r.role] or "" end },
        },
    })
    C.sRoster:SetPoint("TOPLEFT", 0, -196)
    C.sRoster:SetPoint("BOTTOMRIGHT", 0, 32)
    -- Opening the raid is the main thing to do from here: full width, right under its name.
    C.open = UI:Button(side, L["Open Raid: Roster and Groups"], SIDE_W, 24, function() ShowDetail(C.shown) end)
    C.open:SetPoint("TOPLEFT", 0, -74)
    C.new = UI:Button(side, L["New Event"], SIDE_W, 22, function() OpenEditor(nil) end)
    C.new:SetPoint("BOTTOMLEFT", 0, 4)
    UI:Tooltip(C.new, L["Or click a day on the calendar."])
end

local function RefreshSide()
    local e = C.shown and Sch:Get(C.shown)
    C.sLabel:SetText(not e and "" or (C.selected and L["Selected Raid"] or L["Next Raid"]))
    C.open:SetActive(e ~= nil)
    C.new:SetActive(Sch:CanEdit(IL.Roster.me))
    if not e then
        C.sTitle:SetText(L["No Upcoming Raids"])
        C.sInfo:SetText(L["Days and times are server time."])
        C.sCounts:SetText("")
        for _, b in pairs(C.sButtons) do b:SetActive(false); b:SetSelected(false) end
        C.sRoster:SetRows({})
        return
    end
    C.sTitle:SetText(e.d.title)
    C.sInfo:SetText(IL.Time.Both(e.d.start) .. "\n" .. format(L["%s, %d minutes"], IL.RaidName(e.d.raid), e.d.duration)
        .. (#e.d.teams > 0 and ("  |  " .. TeamNames(e)) or "")
        .. (e.d.cancelled and ("  " .. UI.Color("bad", "(" .. L["cancelled"] .. ")")) or ""))
    local open = Sch:IsOpen(e) and not e.d.cancelled
    local mine = Sch:Signup(e.id, IL.Roster:Main(IL.Roster.me))
    for status, b in pairs(C.sButtons) do
        b:SetActive(open)
        b:SetSelected(mine and mine.d.status == status)
    end
    local c, want = Sch:Counts(e.id), e.d.roles or {}
    C.sCounts:SetText(format(L["Going: %d   Tanks %d/%d   Healers %d/%d   Damage %d/%d"], c.total, c.tank,
        want.tank or 0, c.healer, want.healer or 0, c.dps, want.dps or 0)
        .. (open and "" or ("\n" .. UI.Color("bad", L["signups closed"]))))
    C.sRoster:SetRows(Sch:Roster(e.id))
end

-- The list view: the raids as rows across the whole page (upcoming first, then past ones newest first when shown).
-- Clicking one opens it, where the signup buttons are.
local SIGNUP_COLORS = { signed = "good", tentative = "gold", late = "gold", absent = "bad" }

local function RaidState(e)
    if e.d.cancelled then return L["Cancelled"], UI.colors.dim end
    if e.d.start + e.d.duration * 60 <= GetServerTime() then return L["Over"], UI.colors.dim end
    if Sch:IsOpen(e) then return L["Signups Open"], UI.colors.good end
    return L["Signups Closed"], UI.colors.gold
end

local function BuildList(cf)
    local lf = CreateFrame("Frame", nil, cf)
    lf:SetPoint("TOPLEFT", 4, 0)
    lf:SetPoint("BOTTOMRIGHT", -4, 4)
    lf:Hide()
    C.listFrame = lf
    C.past = UI:Check(lf, L["Show Past Raids"], function(on) C.showPast = on; C.refresh() end)
    C.past:SetPoint("TOPLEFT", 0, -2)
    C.listNew = UI:Button(lf, L["New Event"], 110, 22, function() OpenEditor(nil) end)
    C.listNew:SetPoint("RIGHT", C.viewCal, "LEFT", -10, 0)
    C.list = UI:List(lf, {
        sortable = true,
        columns = {
            { title = L["When (Server)"], width = 120, sort = function(r) return r.e.d.start end, get = function(r)
                return IL.Time.Server(r.e.d.start, "%a %d %b %H:%M"), unpack(r.over and UI.colors.dim or UI.colors.light)
            end },
            { title = L["Event"], width = 160, get = function(r) return r.e.d.title, unpack(r.over and UI.colors.dim or UI.colors.light) end },
            { title = L["Raid"], width = 120, get = function(r) return IL.RaidName(r.e.d.raid), unpack(UI.colors.light) end },
            { title = L["Teams"], width = 110, get = function(r) return #r.e.d.teams > 0 and TeamNames(r.e) or "", unpack(UI.colors.light) end },
            { title = L["Going"], width = 55, sort = function(r) return r.going end, get = function(r)
                return r.want > 0 and (r.going .. "/" .. r.want) or tostring(r.going)
            end },
            { title = L["My Signup"], width = 85, get = function(r)
                if not r.mine then return r.over and "" or "-", unpack(UI.colors.dim) end
                return Sch.LABELS[r.mine], unpack(UI.colors[SIGNUP_COLORS[r.mine]] or UI.colors.light)
            end },
            { title = L["Status"], width = 0, get = function(r)
                local text, c = RaidState(r.e)
                return text, c[1], c[2], c[3]
            end },
        },
        onClick = function(r) ShowDetail(r.e.id) end,
        tooltip = function(tt, r)
            tt:AddLine(r.e.d.title)
            tt:AddLine(IL.Time.Both(r.e.d.start), 1, 1, 1)
            if r.e.d.notes then tt:AddLine(r.e.d.notes, 0.8, 0.8, 0.8, true) end
            tt:AddLine(L["Click to open."], unpack(UI.colors.dim))
        end,
    })
    C.list:SetPoint("TOPLEFT", 0, -30)
    C.list:SetPoint("BOTTOMRIGHT", 0, 0)
end

local function FillList()
    C.listNew:SetShown(Sch:CanEdit(IL.Roster.me))
    local myMain = IL.Roster:Main(IL.Roster.me)
    local events = Sch:Upcoming()
    if C.showPast then
        local now, past = GetServerTime(), {}
        for _, e in ipairs(Sch:Between(0, now)) do
            if e.d.start + e.d.duration * 60 <= now then past[#past + 1] = e end
        end
        for i = #past, 1, -1 do events[#events + 1] = past[i] end
    end
    local rows = {}
    for _, e in ipairs(events) do
        local want = e.d.roles or {}
        local mine = Sch:Signup(e.id, myMain)
        local r = { e = e, going = Sch:Counts(e.id).total, want = (want.tank or 0) + (want.healer or 0) + (want.dps or 0),
            mine = mine and mine.d.status, over = e.d.cancelled or e.d.start + e.d.duration * 60 <= GetServerTime() }
        rows[#rows + 1] = r
    end
    C.list.empty:SetText(L["No Upcoming Raids"])
    C.list:SetRows(rows)
end

-- Calendar (with the side panel) or list (the whole page). The switch sits top right of whichever is shown.
local function SetView(view)
    local list = view == "list"
    C.view = view
    C.grid:SetShown(not list)
    C.side:SetShown(not list)
    C.listFrame:SetShown(list)
    C.viewList:ClearAllPoints()
    if list then
        C.viewList:SetPoint("TOPRIGHT", C.frame, "TOPRIGHT", -4, -2)
    else
        C.viewList:SetPoint("TOPRIGHT", C.side, "TOPLEFT", -12, -2)
    end
    C.viewCal:SetSelected(view ~= "list")
    C.viewList:SetSelected(view == "list")
    C.refresh()
end

local function BuildCalendar(f)
    local cf = CreateFrame("Frame", nil, f)
    cf:SetAllPoints()
    C.frame = cf
    BuildSide(cf)
    local grid = CreateFrame("Frame", nil, cf)
    grid:SetPoint("TOPLEFT", 4, 0)
    grid:SetPoint("BOTTOMRIGHT", C.side, "BOTTOMLEFT", -12, 4)
    C.grid = grid
    local prev = UI:Button(grid, "<", 26, 22, function() C.month = AddMonths(C.month, -1); C.refresh() end)
    prev:SetPoint("TOPLEFT", 0, -2)
    C.title = UI:Text(grid, "title", "CENTER")
    C.title:SetWidth(170)
    C.title:SetPoint("LEFT", prev, "RIGHT", 4, 0)
    local nextB = UI:Button(grid, ">", 26, 22, function() C.month = AddMonths(C.month, 1); C.refresh() end)
    nextB:SetPoint("LEFT", C.title, "RIGHT", 4, 0)
    -- Back to this month and to the next raid.
    local today = UI:Button(grid, L["Today"], 70, 22, function()
        C.month, C.selected = nil, nil
        C.refresh()
    end)
    today:SetPoint("LEFT", nextB, "RIGHT", 10, 0)
    -- Calendar | List, top right of the area, over both views.
    C.viewList = UI:Button(cf, L["List"], 70, 22, function() SetView("list") end)
    C.viewList:SetPoint("TOPRIGHT", C.side, "TOPLEFT", -12, -2)
    C.viewCal = UI:Button(cf, L["Calendar"], 80, 22, function() SetView("calendar") end)
    C.viewCal:SetPoint("RIGHT", C.viewList, "LEFT", -4, 0)
    local note = UI:Text(grid, "small", "RIGHT")
    note:SetPoint("RIGHT", C.viewCal, "LEFT", -10, 0)
    note:SetTextColor(unpack(UI.colors.dim))
    note:SetText(L["Server time"])
    C.heads = {}
    for col = 1, 7 do
        C.heads[col] = UI:Text(grid, "small", "CENTER")
        C.heads[col]:SetTextColor(unpack(UI.colors.dim))
    end
    for i = 1, MAX_ROWS * 7 do C.cells[i] = Cell(grid) end
    C.rows, C.slots = 5, 1
    grid:SetScript("OnSizeChanged", function() C.refresh() end)
    BuildList(cf)
    C.viewCal:SetSelected(true)
end

function C.refresh()
    if not (C.frame and C.frame:IsShown()) then return end
    local today = DayOf(GetServerTime())
    C.month = C.month or { year = today.year, month = today.month, day = 1 }
    local first = C.month
    local lead = (date("*t", Noon(first)).wday - IL.Settings:Get("weekStart")) % 7
    local start = AddDays(first, -lead)
    C.rows = math.ceil((lead + DaysInMonth(first)) / 7)
    Layout()
    C.title:SetText(date("%B %Y", Noon(first)))
    for col = 1, 7 do C.heads[col]:SetText(date("%a", Noon(AddDays(start, col - 1)))) end

    -- The side panel shows the raid I selected (C.selected, kept while it exists), else the next one coming up
    -- (C.shown only: its chip isn't marked, and the first click on it selects it).
    if C.selected and not Sch:Get(C.selected) then C.selected = nil end
    if C.selected then
        C.shown = C.selected
    else
        local soon = Sch:Upcoming()[1]
        C.shown = soon and soon.id
    end
    if C.view == "list" then
        FillList()
        return
    end

    local last = AddDays(start, C.rows * 7)
    local from = IL.Time.FromServer(start.year, start.month, start.day, 0, 0)
    local to = IL.Time.FromServer(last.year, last.month, last.day, 0, 0)
    local byDay = {}
    local function Add(e)
        local key = DayKey(DayOf(e.d.start))
        byDay[key] = byDay[key] or {}
        table.insert(byDay[key], e)
    end
    for _, e in ipairs(Sch:Between(from, to)) do Add(e) end
    -- Group runs as chip entries: a run counts as over three hours after it starts.
    for _, r in ipairs(IL.Groups:RunsBetween(from, to)) do
        Add({ run = r, id = "run:" .. r.id, d = { start = r.d.start, duration = 180, cancelled = r.d.cancelled,
            title = IL.DungeonName(r.d.dungeon, r.d.other) } })
    end
    for _, list in pairs(byDay) do table.sort(list, function(a, b) return a.d.start < b.d.start end) end

    local canPlan, todayKey, a = Sch:CanEdit(IL.Roster.me), DayKey(today), UI:GetAccent()
    for i = 1, C.rows * 7 do
        local cell = C.cells[i]
        local d = AddDays(start, i - 1)
        local key, inMonth = DayKey(d), d.month == first.month
        cell.day = d
        cell.canPlan = canPlan and key >= todayKey  -- YYYY-MM-DD compares in date order
        cell.hl:SetShown(cell.canPlan)
        cell.num:SetText(d.day)
        if key == todayKey then
            cell.num:SetTextColor(a[1], a[2], a[3])
            cell.today:SetColorTexture(a[1], a[2], a[3], 0.12)
        else
            cell.num:SetTextColor(unpack(inMonth and UI.colors.light or UI.colors.dim))
            cell.today:SetColorTexture(0, 0, 0, 0)
        end
        cell:SetAlpha(inMonth and 1 or 0.55)
        FillChips(cell, byDay[key] or {})
    end
    RefreshSide()
end

UI:RegisterPanel({
    id = "schedule", group = "raids", title = L["Schedule"], order = 10,
    listens = { "events", "signups", "rosters", "teams", "altLinks", "settings", "groupRuns", "runSignups" },
    build = function(f)
        P.detail = CreateFrame("Frame", nil, f)
        P.detail:SetAllPoints()
        P.detail:Hide()
        BuildDetail(P.detail)
        BuildCalendar(f)
        BuildEditor(f)
        P.frame = f
    end,
    refresh = function()
        P.refresh()
        C.refresh()
    end,
})

function P.refresh()
    if not P.frame then return end
    if not Event() then
        local soon = Sch:Upcoming()[1]
        P.event = soon and soon.id
    end
    local e = Event()
    P.editBtn:SetActive(e ~= nil and Sch:CanEdit(IL.Roster.me, e))
    local open = e and Sch:IsOpen(e)
    for _, b in pairs(P.statusButtons) do b:SetActive(open) end
    P.roleDD:SetActive(open)
    local over = not e or e.d.cancelled or GetServerTime() > e.d.start + e.d.duration * 60
    local signed = e and Sch:Signup(e.id, IL.Roster:Main(IL.Roster.me)) ~= nil
    P.charDD:SetActive(open or (signed and not over))
    P.note:SetActive(open)
    P.withdraw:SetActive(open and signed)
    local manage = CanManage()
    P.invite:SetActive(manage)
    P.remind:SetActive(manage)
    P.seat:SetActive(manage)
    if not e then
        P.title:SetText(L["No Upcoming Raids"])
        P.info:SetText("")
        P.counts:SetText("")
        P.swapState:SetText("")
        B.refresh(nil)
        return
    end
    P.title:SetText(e.d.title .. (e.d.cancelled and (" " .. UI.Color("bad", "(" .. L["cancelled"] .. ")")) or ""))
    P.info:SetText(format(L["%s  |  %s  |  %d minutes  |  Teams: %s"], IL.Time.Both(e.d.start), IL.RaidName(e.d.raid),
        e.d.duration, TeamNames(e)) .. (e.d.notes and ("\n" .. e.d.notes) or ""))
    local myMain = IL.Roster:Main(IL.Roster.me)
    local mine = Sch:Signup(e.id, myMain)
    for status, b in pairs(P.statusButtons) do b:SetSelected(mine and mine.d.status == status) end
    local seat = Sch:SeatFor(e, myMain)
    P.char = Sch:Wanted(e.id, myMain) or seat or IL.Roster.me
    local myRow
    for _, r in ipairs(Sch:Roster(e.id)) do if r.main == myMain then myRow = r end end
    P.swapState:SetText(myRow and myRow.swap and UI.Color(SWAP_COLORS[myRow.swap], SWAP_LABELS[myRow.swap])
        or (seat and UI.Color("dim", format(L["Team seat: %s"], IL.Roster:Name(seat)))) or "")
    if mine then
        P.role = mine.d.role or P.role
    else
        -- Not answered yet: start from the member's main role on the raid's team.
        P.role = Sch:DefaultRole(e, IL.Roster:Main(IL.Roster.me)) or P.role
    end
    P.role = IL.Roster:FixRole(P.char, P.role)
    P.roleDD:Refresh()
    P.charDD:Refresh()
    local c, want = Sch:Counts(e.id), e.d.roles or {}
    P.counts:SetText(format(L["Going: %d   Tanks %d/%d   Healers %d/%d   Damage %d/%d"], c.total, c.tank,
        want.tank or 0, c.healer, want.healer or 0, c.dps, want.dps or 0)
        .. (c.swaps > 0 and ("   " .. UI.Color("alert", format(L["%d swap(s)"], c.swaps))) or "")
        .. (open and "" or ("   " .. UI.Color("bad", L["signups closed"])))
        .. "   " .. UI.ClassCounts(c.classes))
    B.refresh(e)
end
