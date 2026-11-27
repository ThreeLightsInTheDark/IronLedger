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
    A.list:SetRows(rows)
end

---------------------------------------------------------------------------
-- Readiness
---------------------------------------------------------------------------
local R = {}

UI:RegisterPanel({
    id = "readiness", group = "raids", title = L["Readiness"], order = 14,
    listens = { "readiness" },
    build = function(f)
        local head = UI:Heading(f, L["Raid Readiness"])
        head:SetPoint("TOPLEFT", 4, -4)
        R.ask = UI:Button(f, L["Ask the Raid to Report"], 180, 22, function() IL.Readiness:Request() end)
        R.ask:SetPoint("TOPLEFT", 4, -26)
        R.me = UI:Button(f, L["Check Myself"], 120, 22, function() IL.Readiness:Report() end)
        R.me:SetPoint("LEFT", R.ask, "RIGHT", 6, 0)
        R.list = UI:List(f, {
            sortable = true,
            columns = {
                UI:PlayerColumn(L["Character"], 200, function(r) return r.id end),
                { title = L["Score"], width = 60, get = function(r)
                    local s = r.d.score
                    return s .. "%", s >= 85 and 0.35 or 1, s >= 70 and 0.85 or 0.4, 0.35
                end },
                { title = L["Durability"], width = 80, get = function(r) return r.d.durability .. "%" end },
                { title = L["Missing Enchants"], width = 120, get = function(r) return tostring(r.d.missingEnchants) end },
                { title = L["Buffs"], width = 60, get = function(r) return tostring(r.d.buffs) end },
                { title = L["Consumables"], width = 100, get = function(r)
                    return r.d.wanted > 0 and (r.d.consumables .. "/" .. r.d.wanted) or "-"
                end },
                { title = L["Checked"], width = 0, sort = function(r) return r.d.ts end, get = function(r) return IL.Time.Ago(r.d.ts), 0.7, 0.7, 0.7 end },
            },
        })
        R.list:SetPoint("TOPLEFT", 4, -54)
        R.list:SetPoint("BOTTOMRIGHT", -4, 24)
        local hint = UI:Text(f, "small")
        hint:SetPoint("BOTTOMLEFT", 4, 4)
        hint:SetText(L["Each raider's addon checks itself out of combat. Set the consumables to look for in Settings."])
        hint:SetTextColor(unpack(UI.colors.dim))
        R.frame = f
    end,
    refresh = function()
        if not R.frame then return end
        R.ask:SetActive(IsInRaid())
        local inRaid = {}
        for _, g in ipairs(IL.LootCouncil:RaidGuids()) do inRaid[g] = true end
        local rows = IL.Sync:Query("readiness", function(r)
            return (not IsInRaid() or inRaid[r.id]) and GetServerTime() - r.d.ts < 12 * 3600
        end)
        table.sort(rows, function(a, b) return a.d.score < b.d.score end)
        R.list:SetRows(rows)
    end,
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
