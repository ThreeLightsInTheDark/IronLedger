-- Raid tools: attunements, readiness and boss assignments.
local _, IL = ...
local L = IL.L
local UI = IL.UI

---------------------------------------------------------------------------
-- Attunements
---------------------------------------------------------------------------
local A = {}

UI:RegisterPanel({
    id = "attunements", group = "raids", title = L["Attunements"], order = 15,
    listens = { "attune", "teams" },
    build = function(f)
        local head = UI:Heading(f, L["Attunements"])
        head:SetPoint("TOPLEFT", 4, -4)
        A.team = UI:TeamDropdown(f, 180, function() return A.teamId end, function(id)
            A.teamId = id
            A.refresh()
        end, { none = L["Whole Guild"] })
        A.team:SetPoint("TOPLEFT", 4, -26)
        A.mains = UI:Check(f, L["Mains Only"], function(on)
            A.mainsOnly = on
            A.refresh()
        end)
        A.mains:SetPoint("LEFT", A.team, "RIGHT", 10, 0)
        local cols = { UI:PlayerColumn(L["Character"], 220, function(r) return r end, { label = true }) }
        for _, raid in ipairs(IL.Attunements:Raids()) do
            cols[#cols + 1] = { title = raid.name, width = 130, get = function(guid)
                local s = IL.Attunements:Status(guid, raid.key)
                if s == nil then return L["not reported"], unpack(UI.colors.dim) end
                if s then return L["Attuned"], unpack(UI.colors.good) end
                return L["Not Attuned"], unpack(UI.colors.bad)
            end }
        end
        cols[#cols + 1] = { title = "", width = 0, get = function() return "" end }
        A.list = UI:List(f, { columns = cols })
        A.list:SetPoint("TOPLEFT", 4, -54)
        A.list:SetPoint("BOTTOMRIGHT", -4, 24)
        local hint = UI:Text(f, "small")
        hint:SetPoint("BOTTOMLEFT", 4, 4)
        hint:SetText(L["Each character reports itself when it logs in with the addon."])
        hint:SetTextColor(unpack(UI.colors.dim))
        A.frame = f
    end,
    refresh = function() A.refresh() end,
})

function A.refresh()
    if not A.frame then return end
    local rows = {}
    if A.teamId then
        for _, main in ipairs(IL.Teams:Members(A.teamId)) do
            for _, g in ipairs(IL.Roster:Chars(main)) do rows[#rows + 1] = g end
        end
    else
        IL.Roster:Each(function(guid) if IL.Sync:Get("attune", guid) then rows[#rows + 1] = guid end end)
        table.sort(rows, function(a, b) return IL.Roster:Name(a) < IL.Roster:Name(b) end)
    end
    if A.mainsOnly then
        local mains = {}
        for _, g in ipairs(rows) do
            if IL.Roster:Main(g) == g then mains[#mains + 1] = g end
        end
        rows = mains
    end
    A.list:SetRows(rows)
end

---------------------------------------------------------------------------
-- Readiness: your own consumables on top, then a grid with a row per raider and a column per slot type.
---------------------------------------------------------------------------
local R = {}
local Con = IL.Consumables
local STATE_COLOR = { active = "good", expiring = "warn", carried = "alert", missing = "bad", unknown = "dim" }

-- One slot type's cell: the worst state among the raider's slots of that type, and how many are filled when there
-- is more than one.
local function TypeColumn(slotType)
    return { title = Con.TYPE_LABELS[slotType], width = 62,
        sort = function(r)
            local cell = Con:TypeCell(r.view, slotType)
            return cell and cell.rank or nil
        end,
        get = function(r)
            local cell = Con:TypeCell(r.view, slotType)
            if not cell then return "-", unpack(UI.colors.dim) end
            local text = cell.state == "carried" and cell.ok == cell.total and L["OK"] or Con.STATE_LABELS[cell.state]
            if cell.state == "active" then text = L["OK"] end
            if cell.state == "expiring" and cell.results[1].m then text = format(L["%d min"], cell.results[1].m) end
            if cell.total > 1 then text = format("%d/%d", cell.ok, cell.total) end
            local color = cell.ok == cell.total and (cell.state == "expiring" and "warn" or "good") or STATE_COLOR[cell.state]
            return text, unpack(UI.colors[color])
        end }
end

-- A slot result as a tooltip line: "Flask: Active (45 min, 2x)" with where the reading came from.
local function ResultLine(tip, r)
    local text = format("%s: %s", r.slot.name, Con:ResultText(r))
    if not r.slot.req then text = format(L["%s (recommended)"], text) end
    if r.i then text = UI.ItemIconText("item:" .. r.i) .. text end
    local source = r.src == "scan" and L["leader's scan"] or r.src == "self" and L["own report"] or nil
    if r.src == "scan" and r.n == nil then source = L["leader's scan, bags not known"] end
    local c = UI.colors[r.ok and (r.s == "expiring" and "warn" or "good") or STATE_COLOR[r.s]]
    tip:AddDoubleLine(text, source and format("%s, %s", source, IL.Time.Ago(r.ts)) or "", c[1], c[2], c[3], 0.6, 0.6, 0.6)
end

-- Equipment slot names for the enchant lines, by slot number.
local SLOT_LABELS = { [1] = L["Head"], [3] = L["Shoulders"], [5] = L["Chest"], [7] = L["Legs"], [8] = L["Feet"],
    [9] = L["Wrists"], [10] = L["Hands"], [15] = L["Back"], [16] = L["Main Hand"] }

local function SlotNames(slots)
    local names = {}
    for _, slot in ipairs(slots) do names[#names + 1] = SLOT_LABELS[slot] end
    return table.concat(names, ", ")
end

-- Which of a raider's gear slots have an enchant and which don't, as tooltip lines.
local function EnchantLines(tip, rec)
    local d = rec and rec.d
    if not d or not d.noEnchant then return end
    tip:AddLine(" ")
    if #d.noEnchant > 0 then
        tip:AddLine(format(L["Not enchanted: %s"], SlotNames(d.noEnchant)), UI.colors.bad[1], UI.colors.bad[2], UI.colors.bad[3], true)
    end
    if #d.enchanted > 0 then
        tip:AddLine(format(L["Enchanted: %s"], SlotNames(d.enchanted)), UI.colors.good[1], UI.colors.good[2], UI.colors.good[3], true)
    end
end

local function Score(view, rec)
    if rec then return rec.d.score end
    return view.required > 0 and math.floor(view.filled * 100 / view.required) or nil
end

-- Right-click on a raider: assign a profile by hand, or go back to automatic matching.
local function AssignMenu(owner, row)
    if not Con:CanEdit() then return end
    local assigned = Con:Assigned(row.guid)
    local items = { { text = format(L["Profile for %s"], IL.Roster:Name(row.guid)), header = true },
        { text = L["Automatic"], checked = assigned == nil, onSelect = function() Con:Assign(row.guid, nil) end } }
    for _, p in ipairs(Con:Profiles()) do
        if Con:Targeted(p.d) then
            items[#items + 1] = { text = p.d.name, checked = assigned == p, onSelect = function() Con:Assign(row.guid, p.id) end }
        end
    end
    UI:OpenMenu(owner, items, 220)
end

local function BuildMine(f)
    R.mine = CreateFrame("Frame", nil, f, "BackdropTemplate")
    UI:Skin(R.mine, "panel")
    R.mine:SetPoint("TOPLEFT", 4, -26)
    R.mine:SetPoint("TOPRIGHT", -4, -26)
    R.mine:SetHeight(78)
    R.mineTitle = UI:Text(R.mine, "normal")
    R.mineTitle:SetPoint("TOPLEFT", 8, -6)
    R.mineSlots = UI:Text(R.mine, "normal")
    R.mineSlots:SetPoint("TOPLEFT", 8, -24)
    R.mineSlots:SetPoint("RIGHT", -8, 0)
    R.mineSlots:SetJustifyH("LEFT")
    R.mineSlots:SetWordWrap(true)
    R.mineSlots:SetMaxLines(2)
    R.mineTodo = UI:Text(R.mine, "normal")
    R.mineTodo:SetPoint("BOTTOMLEFT", 8, 6)
    R.mineTodo:SetPoint("RIGHT", -8, 0)
    R.mineTodo:SetJustifyH("LEFT")
    R.mineTodo:SetWordWrap(false)
    R.me = UI:Button(R.mine, L["Check Myself"], 120, 20, function() IL.Readiness:Report() end)
    R.me:SetPoint("TOPRIGHT", -6, -4)
    R.mineTitle:SetPoint("RIGHT", R.me, "LEFT", -8, 0)
    R.mineTitle:SetJustifyH("LEFT")
    R.mineTitle:SetWordWrap(false)
end

local function ShowTab(key)
    R.tab = key
    R.refresh()
end

local function BuildControls(f)
    R.tabs = UI:Tabs(f, { { "consumables", L["Gear and Consumables"] }, { "buffs", L["Raid Buffs"] } }, 150, 22, 4, ShowTab)
    R.tabs.first:SetPoint("TOPLEFT", R.mine, "BOTTOMLEFT", 0, -6)
    R.check = UI:Button(f, L["Buff Check"], 100, 22, function()
        local read = IL.RaidBuffs:Check()
        Con:ScanRaid()
        if read == false then IL:Print(L["Buffs can't be read right now (combat, or an encounter)."]) end
    end)
    R.check:SetPoint("LEFT", R.tabs.last, "RIGHT", 16, 0)
    UI:Tooltip(R.check, L["Reads the buffs of everyone in your group, out of combat: class raid buffs, and the buffs of consumables. Covers members without the addon. For the group's leader and assistants, and raid team leaders."])
    R.post = UI:Button(f, L["Post Missing to Raid"], 160, 22, function()
        if R.tab == "buffs" then IL.RaidBuffs:Post() else Con:PostMissing() end
    end)
    R.post:SetPoint("LEFT", R.check, "RIGHT", 6, 0)
    UI:Tooltip(R.post, function(tip)
        tip:AddLine(L["Will Post"], 1, 0.82, 0)
        local lines
        if R.tab == "buffs" then
            lines = IL.RaidBuffs:MissingLines()
            if #lines == 0 then lines[1] = L["Raid buffs: nothing missing."] end
        else
            lines = Con:MissingLines()
            if #lines == 0 then lines[1] = L["Consumables: nothing missing."] end
        end
        for _, line in ipairs(lines) do tip:AddLine(line, 1, 1, 1, true) end
    end)
    R.ask = UI:Button(f, L["Ask the Raid to Report"], 170, 22, function() IL.Readiness:Request() end)
    R.ask:SetPoint("LEFT", R.post, "RIGHT", 6, 0)
    -- The grid's filter sits on the totals line, at its right end, just above the grid it filters.
    R.totals = UI:Text(f, "small")
    R.totals:SetPoint("TOPLEFT", R.tabs.first, "BOTTOMLEFT", 2, -8)
    R.problems = UI:Check(f, "", function(on)
        R.onlyProblems = on
        R.refresh()
    end)
    -- Under the button row (the My Consumables box ends 104 down, the row 28 below that), against the right edge.
    R.problems:SetPoint("TOPRIGHT", f, "TOPRIGHT", -6, -134)
    R.problems.label:ClearAllPoints()
    R.problems.label:SetPoint("RIGHT", R.problems, "LEFT", -2, 0)
    R.problems.label:SetText(L["Problems Only"])
    R.totals:SetPoint("RIGHT", R.problems.label, "LEFT", -12, 0)
    R.totals:SetJustifyH("LEFT")
    R.totals:SetWordWrap(false)
    R.totals:SetHeight(14)  -- an empty line keeps its height, so the table below never slides up under the check box
end

---------------------------------------------------------------------------
-- The Raid Buffs tab: a row per group member from the last Buff Check, a column per class buff.
---------------------------------------------------------------------------
local function BuffColumn(b)
    return { title = b.label, width = 92,
        sort = function(row) return row.unseen and 0 or (row.has[b.key] ~= nil and 2 or 1) end,
        get = function(row)
            if row.unseen then return "?", unpack(UI.colors.dim) end
            local minutes = row.has[b.key]
            if minutes ~= nil then
                if minutes > 0 and minutes < 5 then return format(L["%d min"], minutes), unpack(UI.colors.warn) end
                return L["OK"], unpack(UI.colors.good)
            end
            if not IL.RaidBuffs:Expected(row.r, b) then return "-", unpack(UI.colors.dim) end
            return L["Missing"], unpack(UI.colors.bad)
        end }
end

local function BuildBuffGrid(f)
    local columns = { { title = L["Character"], width = 150, get = function(row)
        return "|c" .. IL.Util.ClassColor(row.class) .. row.name .. "|r"
    end, portrait = function(row) return UI.ClassTokenIcon(row.class) end } }
    for _, b in ipairs(IL.RaidBuffs:Columns()) do columns[#columns + 1] = BuffColumn(b) end
    columns[#columns + 1] = { title = L["Blessings"], width = 0,
        sort = function(row) return (IL.RaidBuffs:Blessings(row.r)) end,
        get = function(row)
            if row.unseen then return "?", unpack(UI.colors.dim) end
            local have, want, names = IL.RaidBuffs:Blessings(row.r)
            if want == 0 and have == 0 then return "-", unpack(UI.colors.dim) end
            local text = format("%d/%d  %s", have, want, table.concat(names, ", "))
            return text, unpack(UI.colors[have >= want and "good" or "bad"])
        end }
    R.buffs = UI:List(f, { sortable = true, columns = columns })
    R.buffs:SetPoint("TOPLEFT", R.tabs.first, "BOTTOMLEFT", 0, -32)
    R.buffs:SetPoint("BOTTOMRIGHT", -4, 24)
end

local function BuildGrid(f)
    local columns = {
        UI:PlayerColumn(L["Character"], 150, function(r) return r.guid end),
        { title = L["Score"], width = 50, sort = function(r) return r.score end, get = function(r)
            if not r.score then return "-", unpack(UI.colors.dim) end
            return r.score .. "%", unpack(UI.colors[r.score >= 85 and "good" or r.score >= 70 and "warn" or "bad"])
        end },
    }
    for _, slotType in ipairs(Con.TYPES) do columns[#columns + 1] = TypeColumn(slotType) end
    columns[#columns + 1] = { title = L["Durability"], width = 66, get = function(r)
        return r.rec and (r.rec.d.durability .. "%") or "-"
    end }
    columns[#columns + 1] = { title = L["Enchants"], width = 60, get = function(r)
        if not r.rec then return "-" end
        local n = r.rec.d.missingEnchants
        return n == 0 and L["OK"] or format(L["%d missing"], n), unpack(UI.colors[n == 0 and "good" or "bad"])
    end }
    columns[#columns + 1] = { title = L["Checked"], width = 0, sort = function(r) return r.rec and r.rec.d.ts or nil end,
        get = function(r)
            if not r.rec then return L["no report"], unpack(UI.colors.dim) end
            return IL.Time.Ago(r.rec.d.ts), unpack(UI.colors.dim)
        end }
    R.list = UI:List(f, {
        sortable = true,
        columns = columns,
        tooltip = function(tip, r)
            tip:AddLine(IL.Roster:Colored(r.guid))
            tip:AddLine(Con:WhyText(r.view.profile, r.view.why, r.view.everyone), 1, 0.82, 0)
            for _, result in ipairs(r.view.slots) do ResultLine(tip, result) end
            if #r.view.slots == 0 then tip:AddLine(L["No consumables profile applies."], unpack(UI.colors.dim)) end
            EnchantLines(tip, r.rec)
            if Con:CanEdit() then tip:AddLine(L["Right-click to assign a profile."], unpack(UI.colors.dim)) end
        end,
        onClick = function(r, button)
            if button == "RightButton" then AssignMenu(R.list, r) end
        end,
    })
    R.list:SetPoint("TOPLEFT", R.tabs.first, "BOTTOMLEFT", 0, -32)
    R.list:SetPoint("BOTTOMRIGHT", -4, 24)
    local hint = UI:Text(f, "small")
    hint:SetPoint("BOTTOMLEFT", 4, 4)
    hint:SetText(L["Each raider's addon checks itself out of combat and reports. Officers set what to bring under Consumables."])
    hint:SetTextColor(unpack(UI.colors.dim))
end

-- The raiders shown: everyone in the group who is in the guild, or outside a group the reports of the last 12 hours.
local function Rows()
    local guids = {}
    if IsInGroup() then
        guids = Con:GroupGuids()
    else
        IL.Sync:Each("readiness", function(rec)
            if GetServerTime() - rec.d.ts < 12 * 3600 and IL.Roster:Get(rec.id) then guids[#guids + 1] = rec.id end
        end)
    end
    local rows, views = {}, {}
    for _, guid in ipairs(guids) do
        local rec = IL.Sync:Get("readiness", guid)
        if rec and GetServerTime() - rec.d.ts >= 12 * 3600 then rec = nil end
        local view = Con:View(guid)
        views[guid] = view
        local row = { guid = guid, rec = rec, view = view, score = Score(view, rec) }
        if not R.onlyProblems or view.filled < view.required or (row.score or 100) < 100 then rows[#rows + 1] = row end
    end
    table.sort(rows, function(a, b)
        if (a.score or 101) ~= (b.score or 101) then return (a.score or 101) < (b.score or 101) end
        return IL.Roster:Name(a.guid) < IL.Roster:Name(b.guid)
    end)
    return rows, views
end

function R.refresh()
    if not R.frame then return end
    local me = IL.Roster.me
    local view = Con:View(me)
    R.mineTitle:SetText(format(L["Consumables Profile: %s"], UI.Color("gold", Con:WhyText(view.profile, view.why, view.everyone))))
    local parts = {}
    for _, r in ipairs(view.slots) do
        local color = r.ok and (r.s == "expiring" and "warn" or "good") or STATE_COLOR[r.s]
        parts[#parts + 1] = (r.i and UI.ItemIconText("item:" .. r.i) or "") .. r.slot.name .. ": " .. UI.Color(color, Con:ResultText(r))
    end
    R.mineSlots:SetText(#parts > 0 and table.concat(parts, "   ") or UI.Color("dim", L["No consumables profile applies to this character."]))
    local todo = Con:Todo(view)
    if not view.reported and #view.slots > 0 then
        R.mineTodo:SetText(UI.Color("dim", L["Not checked yet: click Check Myself, out of combat."]))
    else
        R.mineTodo:SetText(#todo > 0 and UI.Color("alert", table.concat(todo, ". ") .. ".") or UI.Color("good", #view.slots > 0 and L["Nothing to do: you are ready."] or ""))
    end

    local inGroup, canCheck = IsInGroup(), IL.RaidBuffs:CanCheck()
    R.tab = R.tab or "consumables"
    R.tabs:Select(R.tab)
    local buffs = R.tab == "buffs"
    R.list:SetShown(not buffs)
    R.buffs:SetShown(buffs)
    R.ask:SetActive(IsInRaid())
    R.check:SetActive(canCheck)
    R.post:SetActive(canCheck and not IL.Comm.Locked())
    if buffs then return R.refreshBuffs(canCheck) end
    local rows, views = Rows()
    local totals, parts2 = Con:Totals(views), {}
    for _, slotType in ipairs(Con.TYPES) do
        local t = totals[slotType]
        if t then
            parts2[#parts2 + 1] = format("%s %s", Con.TYPE_LABELS[slotType],
                UI.Color(t.ok == t.total and "good" or "warn", t.ok .. "/" .. t.total))
        end
    end
    R.totals:SetText(table.concat(parts2, "    "))
    R.list:SetRows(rows)
    R.list.empty:SetText(inGroup and L["Nobody to show."] or L["No reports in the last 12 hours. Join a raid to see your group."])
end

function R.refreshBuffs(canCheck)
    local B = IL.RaidBuffs
    local rows = B:Rows()
    if R.onlyProblems then
        local kept = {}
        for _, row in ipairs(rows) do
            if row.missing > 0 then kept[#kept + 1] = row end
        end
        rows = kept
    end
    local totals, parts = B:Totals(), {}
    local function Add(label, t)
        if t then parts[#parts + 1] = format("%s %s", label, UI.Color(t.ok == t.total and "good" or "warn", t.ok .. "/" .. t.total)) end
    end
    for _, b in ipairs(B:Columns()) do Add(b.label, totals[b.key]) end
    Add(L["Blessings"], totals.blessings)
    if B.ts then parts[#parts + 1] = UI.Color("dim", format(L["checked %s"], IL.Time.Ago(B.ts))) end
    R.totals:SetText(table.concat(parts, "    "))
    R.buffs:SetRows(rows)
    R.buffs.empty:SetText(B.ts and L["Nobody is missing a raid buff."]
        or canCheck and L["Click Buff Check, out of combat, to read your group's buffs."]
        or L["The group's leader, an assistant or a raid team leader runs the Buff Check."])
end

UI:RegisterPanel({
    id = "readiness", group = "raids", title = L["Readiness"], order = 14,
    listens = { "readiness", "raidBuffs", "conProfiles", "conBuffs", "conAssign", "teams", "signups", "rosters" },
    build = function(f)
        local head = UI:Heading(f, L["Raid Readiness"])
        head:SetPoint("TOPLEFT", 4, -4)
        BuildMine(f)
        BuildControls(f)
        BuildGrid(f)
        BuildBuffGrid(f)
        R.frame = f
    end,
    refresh = function() R.refresh() end,
})

---------------------------------------------------------------------------
-- Assignments
---------------------------------------------------------------------------
local S = { raid = "hyjal" }

-- The team shown: the one picked, else the first the player leads, else the first team.
local function Team()
    if S.team and IL.Teams:Get(S.team) then return S.team end
    local led, all = IL.Teams:Led(IL.Roster.me), IL.Teams:List()
    local t = led[1] or all[1]
    S.team = t and t.id
    return S.team
end

local function Selected() return S.sel and IL.Sync:Get("assignments", S.sel) end

UI:RegisterPanel({
    id = "assignments", group = "raids", title = L["Assignments"], order = 13,
    listens = { "assignments", "teams" },
    build = function(f)
        local head = UI:Heading(f, L["Boss Assignments"])
        head:SetPoint("TOPLEFT", 4, -4)
        S.teamDD = UI:TeamDropdown(f, 160, Team, function(id)
            S.team, S.sel = id, nil
            S.refresh()
        end, { empty = L["No Teams Yet"] })
        S.teamDD:SetPoint("TOPLEFT", 4, -26)
        S.raidDD = UI:Dropdown(f, 160, 22, function() return IL.RaidName(S.raid) end, function()
            local items = {}
            for _, r in ipairs(IL.RAIDS) do
                items[#items + 1] = { text = r.name, checked = S.raid == r.key, onSelect = function() S.raid = r.key; S.sel = nil; S.refresh() end }
            end
            return items
        end)
        S.raidDD:SetPoint("LEFT", S.teamDD, "RIGHT", 6, 0)
        S.new = UI:Button(f, L["New Boss"], 100, 22, function()
            UI:Prompt(L["New Boss"], L["Boss name"], "", function(boss)
                S.sel = IL.Assignments:Save(Team(), S.raid, boss, "") or S.sel
            end)
        end)
        S.new:SetPoint("LEFT", S.raidDD, "RIGHT", 8, 0)
        S.list = UI:List(f, {
            selectable = true,
            columns = { { title = L["Boss"], width = 0, get = function(r) return r.d.boss end } },
            onClick = function(r) S.sel = r.id; S.refresh() end,
        })
        S.list:SetPoint("TOPLEFT", 4, -54)
        S.list:SetPoint("BOTTOMLEFT", 4, 32)
        S.list:SetWidth(200)
        S.text = UI:Multiline(f, 520, 330)
        S.text.scroll:SetPoint("TOPLEFT", S.list, "TOPRIGHT", 16, -6)
        local hint = UI:Text(f, "small")
        hint:SetPoint("TOPLEFT", S.text.scroll, "BOTTOMLEFT", -2, -10)
        hint:SetPoint("RIGHT", -8, 0)
        hint:SetWordWrap(true)
        hint:SetText(L["Placeholders, filled from the team's member roles when posted: {mt} {ot} {healer} {dps} for everyone in a role, {tank} for main then off tanks, {mt1} {healer2}... for one of them, {leader} {assist}. In a group, only team members who are there count."])
        hint:SetTextColor(unpack(UI.colors.dim))
        S.save = UI:Button(f, L["Save"], 90, 22, function()
            local rec = Selected()
            if rec then IL.Assignments:Save(rec.d.team, rec.d.raid, rec.d.boss, S.text:GetText()) end
        end)
        S.save:SetPoint("BOTTOMLEFT", S.list, "BOTTOMRIGHT", 16, -28)
        S.post = UI:Button(f, L["Post to Raid"], 110, 22, function()
            local rec = Selected()
            if rec then IL.Assignments:Post(rec) end
        end)
        S.post:SetPoint("LEFT", S.save, "RIGHT", 6, 0)
        -- The tooltip shows exactly what will be posted, placeholders filled.
        UI:Tooltip(S.post, function(tip)
            local rec = Selected()
            if not rec then return false end
            tip:AddLine(L["Will Post"], 1, 0.82, 0)
            for _, line in ipairs(IL.Assignments:Lines(rec)) do tip:AddLine(line, 1, 1, 1, true) end
        end)
        S.del = UI:Button(f, L["Delete"], 80, 22, function()
            if S.sel then UI:Confirm(L["Delete Assignments"], L["Delete these assignments?"], function() IL.Assignments:Delete(S.sel); S.sel = nil end) end
        end)
        S.del:SetPoint("LEFT", S.post, "RIGHT", 6, 0)
        S.frame = f
    end,
    refresh = function() S.refresh() end,
})

function S.refresh()
    if not S.frame then return end
    S.teamDD:Refresh()
    S.raidDD:Refresh()
    local team = Team()
    local list = team and IL.Assignments:List(team, S.raid) or {}
    S.list.selected = nil
    local rec
    for _, r in ipairs(list) do if r.id == S.sel then S.list.selected, rec = r, r end end
    S.list:SetRows(list)
    S.list.empty:SetText(team and L["No bosses yet."] or L["Create a raid team first."])
    if not S.text:HasFocus() then S.text:SetText(rec and rec.d.text or "") end
    local can = IL.Assignments:CanEdit(team, IL.Roster.me)
    S.new:SetActive(can)
    S.save:SetActive(can and rec ~= nil)
    S.del:SetActive(can and rec ~= nil)
    S.post:SetActive(rec ~= nil and IsInGroup())
    S.text:SetEnabled(can)
end
