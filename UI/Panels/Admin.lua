-- Admin panels: Permissions (rank capabilities and personal roles), Export and Debug. Settings are in the options
-- window (UI/Options/Options.lua).
local _, IL = ...
local L = IL.L
local UI = IL.UI

---------------------------------------------------------------------------
-- Permissions
---------------------------------------------------------------------------
local perm = {}

UI:RegisterPanel({
    id = "permissions", group = "admin", officer = true, title = L["Permissions"], order = 90,
    listens = { "perms", "roles", "addonAdmins", "roster" },
    build = function(f)
        local head = UI:Heading(f, L["Rank Permissions"])
        head:SetPoint("TOPLEFT", 4, -4)
        local settings = UI:Button(f, L["Guild Settings"], 130, 22, function()
            IL.Options:Open("guild")
            IL.Options:Select("guild")  -- also when the options window is already open
        end)
        settings:SetPoint("TOPRIGHT", -4, -28)  -- under the heading's rule, on the rank row
        UI:Tooltip(settings, L["Opens the options window at the guild's settings: loot council, raids, 50/50 and the rest."])
        perm.rank = 1
        perm.rankDD = UI:Dropdown(f, 220, 22, function()
            return format(L["Rank %d: %s"], perm.rank, IL.Roster.ranks[perm.rank] or "?")
        end, function()
            local items = {}
            for i = 1, #IL.Roster.ranks do
                items[#items + 1] = { text = format(L["Rank %d: %s"], i, IL.Roster.ranks[i]), checked = perm.rank == i,
                    onSelect = function() perm.rank = i; perm.refresh() end }
            end
            return items
        end)
        perm.rankDD:SetPoint("TOPLEFT", 4, -28)
        local note = UI:Text(f, "small")
        note:SetPoint("LEFT", perm.rankDD, "RIGHT", 10, 0)
        note:SetText(L["The Guild Master rank and Addon Admins always have every permission."])
        note:SetTextColor(unpack(UI.colors.dim))
        -- Permissions follow the rank's name. A renamed or deleted rank's old entry is listed here to clear.
        perm.leftover = UI:Button(f, "", 200, 22, function()
            local items = { { text = L["Saved for Ranks That No Longer Exist"], header = true } }
            for _, name in ipairs(IL.Perm:LeftoverRanks()) do
                items[#items + 1] = { text = format(L["Clear %s"], name), onSelect = function()
                    UI:Confirm(L["Clear Old Rank"], format(L["Clear the permissions saved for the rank \"%s\"? No rank in the guild has that name now."], name),
                        function() IL.Perm:ForgetRank(name) end)
                end }
            end
            UI:OpenMenu(perm.leftover, items, 260)
        end)
        perm.leftover:SetPoint("RIGHT", settings, "LEFT", -6, 0)
        note:SetPoint("RIGHT", perm.leftover, "LEFT", -10, 0)
        note:SetWordWrap(false)
        UI:Tooltip(perm.leftover, L["Permissions are saved by rank name, so moving ranks in game keeps them. Renaming a rank starts it with none, and its old name stays here until you clear it."])
        perm.checks = {}
        for i, cap in ipairs(IL.Perm.CAPABILITIES) do
            local cb = UI:Check(f, cap[2], function(on) IL.Perm:SetRankCap(IL.Roster.ranks[perm.rank], cap[1], on) end)
            cb:SetPoint("TOPLEFT", 4 + ((i - 1) % 2) * 330, -56 - math.floor((i - 1) / 2) * 24)
            perm.checks[cap[1]] = cb
        end
        local y = -56 - math.ceil(#IL.Perm.CAPABILITIES / 2) * 24 - 6
        perm.trial = UI:Check(f, L["This Rank Is a Trial Rank"], function(on) IL.Perm:SetRankFlag(IL.Roster.ranks[perm.rank], "trial", on) end)
        perm.trial:SetPoint("TOPLEFT", 4, y)
        perm.alt = UI:Check(f, L["This Rank Is for Alts"], function(on) IL.Perm:SetRankFlag(IL.Roster.ranks[perm.rank], "alt", on) end)
        perm.alt:SetPoint("TOPLEFT", 334, y)

        local rolesHead = UI:Heading(f, L["Personal Roles"])
        rolesHead:SetPoint("TOPLEFT", 4, y - 36)
        perm.roleList = UI:List(f, {
            columns = {
                { title = L["Role"], width = 200, get = function(r) return r.label end },
                { title = L["Holders"], width = 0, get = function(r) return r.holders end },
            },
            onClick = function(r, button)
                if not IL.Perm:CanGrant(r.role) then return end
                if button == "RightButton" then
                    local items = {}
                    for _, guid in ipairs(IL.Perm:Holders(r.role)) do
                        items[#items + 1] = { text = format(L["Remove %s"], IL.Roster:Name(guid)),
                            onSelect = function() IL.Perm:SetRole(guid, r.role, nil, false) end }
                    end
                    if #items > 0 then UI:OpenMenu(perm.roleList, items, 220) end
                else
                    UI:AskMember(L["Give Role"], format(L["Give the %s role to which character?"], r.label), function(guid)
                        IL.Perm:SetRole(guid, r.role, nil, true)
                    end)
                end
            end,
        })
        perm.roleList:SetPoint("TOPLEFT", 4, y - 60)
        perm.roleList:SetPoint("BOTTOMRIGHT", -4, 24)
        perm.roleHint = UI:Text(f, "small")
        perm.roleHint:SetPoint("BOTTOMLEFT", 4, 4)
        perm.roleHint:SetText(L["Click a role to give it to someone; right-click to remove a holder. Council seats are set per team."])
        perm.roleHint:SetTextColor(unpack(UI.colors.dim))
        perm.frame = f
    end,
    refresh = function() perm.refresh() end,
})

function perm.refresh()
    if not perm.frame then return end
    perm.rankDD:Refresh()
    local canEdit, canRoles = IL.Perm:Me("admin.config"), IL.Perm:CanGrant()
    local rec = IL.Sync:Get("perms", "ranks")
    local d = rec and rec.d or { caps = {}, flags = {} }
    local name = IL.Roster.ranks[perm.rank]
    for cap, cb in pairs(perm.checks) do
        cb:SetChecked(name and d.caps[name] and d.caps[name][cap] or false)
        cb:SetEnabled(canEdit)
    end
    perm.trial:SetChecked(name and d.flags[name] and d.flags[name].trial or false)
    perm.alt:SetChecked(name and d.flags[name] and d.flags[name].alt or false)
    local leftover = #IL.Perm:LeftoverRanks()
    perm.leftover:SetShown(canEdit and leftover > 0)
    perm.leftover:SetLabel(format(L["%d Old Rank Name(s)"], leftover))
    perm.trial:SetEnabled(canEdit)
    perm.alt:SetEnabled(canEdit)
    local rows = {}
    for _, role in ipairs(IL.Perm.ROLES) do
        local names = {}
        for _, guid in ipairs(IL.Perm:Holders(role[1])) do names[#names + 1] = IL.Roster:Colored(guid) end
        rows[#rows + 1] = { role = role[1], label = role[2], holders = table.concat(names, ", ") }
    end
    perm.roleList:SetRows(rows)
    perm.roleHint:SetShown(canRoles)
end

---------------------------------------------------------------------------
-- Export
---------------------------------------------------------------------------
local export = { format = "csv" }

UI:RegisterPanel({
    id = "export", group = "admin", officer = true, title = L["Export"], order = 92,
    build = function(f)
        local head = UI:Heading(f, L["Export for Spreadsheets or Discord"])
        head:SetPoint("TOPLEFT", 4, -4)
        export.dd = UI:Dropdown(f, 240, 22, function()
            return export.def and export.def.label or L["Choose What to Export"]
        end, function()
            local items = {}
            for _, def in ipairs(IL.Export.list) do
                if not def.capability or IL.Perm:Me(def.capability) then
                    items[#items + 1] = { text = def.label, checked = export.def == def,
                        onSelect = function() export.def = def; export.refresh() end }
                end
            end
            return items
        end)
        export.dd:SetPoint("TOPLEFT", 4, -28)
        export.fmt = UI:Dropdown(f, 100, 22, function() return export.format == "csv" and "CSV" or "JSON" end,
            function()
                return {
                    { text = "CSV", checked = export.format == "csv", onSelect = function() export.format = "csv"; export.refresh() end },
                    { text = "JSON", checked = export.format == "json", onSelect = function() export.format = "json"; export.refresh() end },
                }
            end)
        export.fmt:SetPoint("LEFT", export.dd, "RIGHT", 8, 0)
        local hint = UI:Text(f, "small")
        hint:SetPoint("LEFT", export.fmt, "RIGHT", 10, 0)
        hint:SetText(L["Click in the box, press Ctrl+A then Ctrl+C to copy."])
        hint:SetTextColor(unpack(UI.colors.dim))
        export.box = UI:Multiline(f, 740, 470)
        export.box.scroll:SetPoint("TOPLEFT", 8, -60)
        export.frame = f
    end,
    refresh = function() export.refresh() end,
})

function export.refresh()
    if not export.frame then return end
    export.dd:Refresh()
    export.fmt:Refresh()
    if not export.def then
        export.box:SetText("")
        return
    end
    export.box:SetText(export.format == "csv" and IL.Export:Csv(export.def) or IL.Export:Json(export.def))
end

---------------------------------------------------------------------------
-- Debug: log, peers and probes.
---------------------------------------------------------------------------
local dbg = {}

UI:RegisterPanel({
    id = "debug", group = "admin", officer = true, title = L["Debug"], order = 93,
    listens = { "log" },
    build = function(f)
        local head = UI:Heading(f, L["Addon Users Online"], 360)
        head:SetPoint("TOPLEFT", 4, -4)
        dbg.peers = UI:List(f, {
            columns = {
                UI:PlayerColumn(L["Name"], 180, function(r) return r.guid end),
                { title = L["Version"], width = 80, get = function(r) return r.version or "?" end },
                { title = L["Last Heard"], width = 0, get = function(r) return format(L["%ds ago"], GetTime() - r.lastHeard) end },
            },
        })
        dbg.peers:SetPoint("TOPLEFT", 4, -26)
        dbg.peers:SetSize(360, 150)

        local probesHead = UI:Heading(f, L["In-Game Checks"])
        probesHead:SetPoint("TOPLEFT", 380, -4)
        dbg.probes = UI:List(f, {
            columns = {
                { title = L["Check"], width = 100, get = function(r) return r.name end },
                { title = L["Result"], width = 0, get = function(r)
                    local res = IL.Debug:Results()[r.name]
                    if not res then return L["not run - click to run"], unpack(UI.colors.dim) end
                    return res.summary, 1, 1, 1
                end },
            },
            tooltip = function(tt, r)
                tt:AddLine(r.name)
                tt:AddLine(r.description, 1, 1, 1, true)
            end,
            onClick = function(r) IL.Debug:RunProbe(r.name) end,
        })
        dbg.probes:SetPoint("TOPLEFT", 380, -26)
        dbg.probes:SetPoint("RIGHT", -4, 0)
        dbg.probes:SetHeight(150)

        local logHead = UI:Heading(f, L["Log"])
        logHead:SetPoint("TOPLEFT", 4, -186)
        dbg.log = UI:List(f, {
            rowHeight = 16,
            columns = {
                { title = L["Time"], width = 70, get = function(r) return IL.Time.Local(r[1], "%H:%M:%S") end },
                { title = L["Area"], width = 60, get = function(r) return r[2] end },
                { title = L["Message"], width = 0, get = function(r) return r[3] end },
            },
        })
        dbg.log:SetPoint("TOPLEFT", 4, -208)
        dbg.log:SetPoint("BOTTOMRIGHT", -4, 30)
        local selfTest = UI:Button(f, L["Self-Test"], 100, 22, function() IL.Debug:SelfTest() end)
        selfTest:SetPoint("BOTTOMLEFT", 4, 4)
        local traffic = UI:Button(f, L["Toggle Message Log"], 150, 22, function() IL.commands.debug() end)
        traffic:SetPoint("LEFT", selfTest, "RIGHT", 6, 0)
        dbg.frame = f
    end,
    refresh = function()
        if not dbg.frame then return end
        local peers = {}
        for guid, p in pairs(IL.Comm.peers) do
            peers[#peers + 1] = { guid = guid, version = p.version, lastHeard = p.lastHeard }
        end
        table.sort(peers, function(a, b) return a.lastHeard > b.lastHeard end)
        dbg.peers:SetRows(peers)
        local probes = {}
        for _, name in ipairs(IL.Debug.probeOrder) do probes[#probes + 1] = IL.Debug.probes[name] end
        dbg.probes:SetRows(probes)
        local lines = {}
        local src = IL.Debug:Lines()
        for i = #src, 1, -1 do lines[#lines + 1] = src[i] end
        dbg.log:SetRows(lines)
    end,
})
