-- Roster & Alts: guild members with mains, alts and teams; alt suggestions for officers; claiming your own alts.
local _, IL = ...
local L = IL.L
local UI = IL.UI
local P = { mainsOnly = false, filter = "" }
local SUGGEST_ROWS = 4  -- the most suggestion rows shown before the list scrolls

-- Notes are the real guild's, so a sandbox never changes them; say so rather than do nothing.
local function NoteAllowed()
    if IL.sandbox then IL:Print(L["Sandbox is on: public notes are not changed."]) end
    return not IL.sandbox
end

local function MemberMenu(guid)
    local me, items = IL.Roster.me, {}
    if guid ~= me and not IL.Roster:IsAlt(guid) then
        items[#items + 1] = { text = L["This Is My Alt"], onSelect = function()
            IL.Alts:Claim(guid, IL.Roster:Main(me))
        end }
    end
    if IL.Perm:Me("alts.verify") then
        items[#items + 1] = { text = L["Link as an Alt of..."], onSelect = function()
            UI:AskMember(L["Link Alt"], format(L["%s is an alt of which main?"], IL.Roster:Name(guid)), function(main)
                IL.Alts:Confirm(guid, main)
            end)
        end }
        if IL.Roster:IsAlt(guid) then
            items[#items + 1] = { text = L["Unlink Alt"], onSelect = function() IL.Alts:Unlink(guid) end }
            if CanEditPublicNote() then
                items[#items + 1] = { text = L["Write \"Alt: Main\" to Public Note"], onSelect = function()
                    if NoteAllowed() then IL.Alts:WriteNote(guid) end
                end }
            end
        end
    end
    if CanEditPublicNote() then
        local name, note = IL.Roster:Name(guid), IL.Roster:Get(guid).note
        items[#items + 1] = { text = L["Edit Public Note..."], onSelect = function()
            if not NoteAllowed() then return end
            UI:Prompt(L["Edit Public Note"], format(L["Public note for %s:"], name), note, function(text)
                IL.Roster:SetNote(guid, text)
            end)
        end }
        if note ~= "" then
            items[#items + 1] = { text = L["Clear Public Note"], onSelect = function()
                if not NoteAllowed() then return end
                UI:Confirm(L["Clear Public Note"], format(L["Clear %s's public note?"], name), function()
                    IL.Roster:SetNote(guid, "")
                end)
            end }
        end
    end
    -- Teams this character can manage: all of them with teams.edit, otherwise the ones it leads.
    for _, t in ipairs(IL.Teams:List()) do
        if IL.Teams:CanManage(t.id, IL.Roster.me) then
            if IL.Teams:IsMember(t.id, guid) then
                items[#items + 1] = { text = format(L["Remove from %s"], t.d.name), onSelect = function()
                    IL.Teams:RemoveMember(t.id, guid)
                end }
            else
                items[#items + 1] = { text = format(L["Add to %s"], t.d.name), onSelect = function()
                    IL.Teams:AddMember(t.id, guid)
                end }
            end
        end
    end
    return items
end

-- How long since a member was online: "Online", hours under a day, else days.
local function LastOnline(seconds)
    if not seconds then return "" end
    if seconds == 0 then return L["Online"], unpack(UI.colors.good) end
    if seconds < 86400 then return format(L["%dh"], math.floor(seconds / 3600)), unpack(UI.colors.light) end
    return format(L["%dd"], math.floor(seconds / 86400)), unpack(UI.colors.light)
end

local SOURCE = { account = L["Same Account"], claim = L["Claimed"], note = L["Public Note"] }

UI:RegisterPanel({
    id = "roster", group = "guild", title = L["Roster & Alts"], order = 40,
    listens = { "altLinks", "altClaims", "altDismissed", "teams", "roster" },
    build = function(f)
        local head = UI:Heading(f, L["Guild Roster"])
        head:SetPoint("TOPLEFT", 4, -4)
        P.search = UI:Edit(f, 160, 22, { placeholder = L["Search Names"], onChange = function(text) P.filter = strlower(text); P.refresh() end })
        P.search:SetPoint("TOPLEFT", 4, -26)
        P.mains = UI:Check(f, L["Mains Only"], function(on) P.mainsOnly = on; P.refresh() end)
        P.mains:SetPoint("LEFT", P.search, "RIGHT", 10, 0)
        P.online = UI:Check(f, L["Online Only"], function(on) P.onlineOnly = on; P.refresh() end)
        P.online:SetPoint("LEFT", P.mains.label, "RIGHT", 12, 0)
        P.mine = UI:Button(f, L["My Characters..."], 140, 22, function(s)
            local items = {}
            for _, guid in ipairs(IL.Alts:AccountChars()) do
                items[#items + 1] = { text = format(L["Make %s My Main"], IL.Roster:Name(guid)), onSelect = function()
                    local n = IL.Alts:ClaimAccount(guid)
                    IL:Print(format(L["Claimed %d alt(s). An officer confirms the links."], n))
                end }
            end
            if #items > 0 then UI:OpenMenu(s, items, 240) end
        end)
        P.mine:SetPoint("LEFT", P.online.label, "RIGHT", 16, 0)
        UI:Tooltip(P.mine, L["Every character you've logged into on this WoW account in this guild. Pick your main and the others are claimed as its alts."])
        -- Officers who can edit notes: write "Alt: <Main>" to every linked alt whose note doesn't say it yet.
        P.notes = UI:Button(f, L["Update Alt Notes"], 140, 22, function()
            local stale = IL.Alts:StaleNotes()
            if #stale == 0 then return IL:Print(L["Every linked alt's public note is up to date."]) end
            if not NoteAllowed() then return end
            UI:Confirm(L["Update Alt Notes"], format(L["Write \"Alt: Main\" to the public notes of %d linked alt(s)?"], #stale),
                function() for _, guid in ipairs(stale) do IL.Alts:WriteNote(guid) end end)
        end)
        P.notes:SetPoint("LEFT", P.mine, "RIGHT", 8, 0)
        UI:Tooltip(P.notes, L["Writes \"Alt: Main\" to the public note of every linked alt whose note doesn't say that yet."])

        P.list = UI:List(f, {
            sortable = true,
            columns = {
                UI:PlayerColumn(L["Name"], 170, function(r) return r.guid end),
                { title = L["Level"], width = 50, get = function(r) return tostring(r.entry.level or "") end },
                { title = L["Rank"], width = 100, get = function(r) return r.entry.rankName end,
                    sort = function(r) return r.entry.rankIndex end },
                { title = L["Main"], width = 120, get = function(r)
                    if r.main == r.guid then return "" end
                    return IL.Roster:Name(r.main), 0.7, 0.7, 0.7
                end },
                { title = L["Teams"], width = 130, get = function(r) return r.teams end },
                { title = L["Last Online"], width = 90, get = function(r) return LastOnline(r.offline) end,
                    sort = function(r) return r.offline end },
                { title = L["Public Note"], width = 0, get = function(r) return r.entry.note, 0.7, 0.7, 0.7 end },
            },
            onClick = function(r)
                local items = MemberMenu(r.guid)
                if #items > 0 then UI:OpenMenu(P.list, items, 260) end
            end,
        })

        -- The heading and list together, sized to the rows (up to SUGGEST_ROWS) by P.refresh, hidden when there are none.
        P.sBox = CreateFrame("Frame", nil, f)
        P.sBox:SetPoint("BOTTOMLEFT", 4, 4)
        P.sBox:SetPoint("BOTTOMRIGHT", -4, 4)
        -- Officers see every suggestion; everyone else only the claims they made (P.refresh sets the heading).
        P.sHead = UI:Heading(P.sBox, "")
        P.sHead:SetPoint("TOPLEFT", 0, 0)
        P.suggest = UI:List(P.sBox, {
            columns = {
                UI:PlayerColumn(L["Character"], 170, function(r) return r.alt end),
                UI:PlayerColumn(L["Alt Of"], 170, function(r) return r.main end),
                { title = L["Because"], width = 0, get = function(r)
                    local by = r.by and (" (" .. IL.Roster:Name(r.by) .. ")") or ""
                    return SOURCE[r.source] .. by, 0.7, 0.7, 0.7
                end },
            },
            onClick = function(r)
                local alt, main = IL.Roster:Name(r.alt), IL.Roster:Name(r.main)
                local items = {}
                if IL.Perm:Me("alts.verify") then
                    items[#items + 1] = { text = L["Link as Alt"], onSelect = function()
                        UI:Confirm(L["Link Alt"], format(L["Link %s as an alt of %s?"], alt, main),
                            function() IL.Alts:Confirm(r.alt, r.main) end)
                    end }
                    items[#items + 1] = { text = L["Dismiss Suggestion"], onSelect = function()
                        UI:Confirm(L["Dismiss Suggestion"],
                            format(L["Dismiss the suggestion that %s is an alt of %s? It won't be suggested again."], alt, main),
                            function() IL.Alts:Dismiss(r.alt, r.main) end)
                    end }
                end
                if IL.Alts:CanWithdraw(r) then
                    items[#items + 1] = { text = L["Withdraw My Claim"], onSelect = function() IL.Alts:Withdraw(r) end }
                end
                if #items > 0 then UI:OpenMenu(P.suggest, items, 220) end
            end,
        })
        P.suggest:SetPoint("TOPLEFT", 0, -22)
        P.suggest:SetPoint("BOTTOMRIGHT")
        P.frame = f
    end,
    refresh = function() P.refresh() end,
})

function P.refresh()
    if not P.frame then return end
    local rows = {}
    IL.Roster:Each(function(guid, entry)
        local main = IL.Roster:Main(guid)
        if (not P.mainsOnly or main == guid) and (not P.onlineOnly or IL.Roster:IsOnline(guid))
            and (P.filter == "" or strlower(entry.name):find(P.filter, 1, true)) then
            local teams = {}
            for _, t in ipairs(IL.Teams:Of(guid)) do teams[#teams + 1] = t.d.name end
            rows[#rows + 1] = { guid = guid, entry = entry, main = main, teams = table.concat(teams, ", "),
                offline = IL.Activity:Offline(guid),
                sort = IL.Roster:Name(main) .. (main == guid and "" or "~") .. entry.name }
        end
    end)
    table.sort(rows, function(a, b) return a.sort < b.sort end)
    P.list:SetRows(rows)
    P.notes:SetShown(IL.Perm:Me("alts.verify") and CanEditPublicNote())

    local officer = IL.Perm:Me("alts.verify")
    local suggestions = IL.Alts:Suggestions()
    if not officer then
        local mine = {}
        for _, sug in ipairs(suggestions) do
            if IL.Alts:CanWithdraw(sug) then mine[#mine + 1] = sug end
        end
        suggestions = mine
    end
    P.sHead:SetText(officer and L["Alt Suggestions Waiting for an Officer"] or L["Your Alt Claims Waiting for an Officer"])
    local any = #suggestions > 0
    P.sBox:SetShown(any)
    P.list:ClearAllPoints()
    P.list:SetPoint("TOPLEFT", 4, -52)
    if any then
        -- Heading (22), the list's header strip (24) and bottom margin (4) around the rows, as UI:List lays them out.
        P.sBox:SetHeight(22 + 28 + math.min(#suggestions, SUGGEST_ROWS) * 20)
        P.suggest:SetRows(suggestions)
        P.list:SetPoint("BOTTOMRIGHT", P.sBox, "TOPRIGHT", 0, 10)
    else
        P.list:SetPoint("BOTTOMRIGHT", -4, 4)
    end
end
