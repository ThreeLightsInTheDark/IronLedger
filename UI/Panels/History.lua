-- Loot history: awards this tier with filters, the details of an award, votes (when visible) and appeals.
local _, IL = ...
local L = IL.L
local UI = IL.UI
local H = IL.LootHistory
local P = { filter = "" }

local function Detail(rec)
    local d = rec.d
    local lines = {
        format("%s  ->  %s", d.item, UI:PlayerLabel(d.winner)),
        format(L["%s  |  %s  |  %s  |  Team: %s"], IL.Time.Server(d.ts), d.boss or "", H:CategoryLabel(d.cat) .. (d.bis and " (BiS)" or ""), IL.Teams:Name(d.team)),
        format(L["Reason: %s"], d.reason or ""),
    }
    if d.escalated then
        lines[#lines + 1] = format(L["Decided by the Final Authority (%s): %s"], IL.Roster:Name(d.authority), d.authorityReason or "")
    elseif d.decidedBy == "roll" then
        lines[#lines + 1] = L["Decided by the roll fallback."]
    end
    local seats, recused = {}, {}
    for guid, kind in pairs(d.seats or {}) do
        if (d.recused or {})[guid] then recused[#recused + 1] = IL.Roster:Name(guid)
        else seats[#seats + 1] = IL.Roster:Name(guid) .. (kind == "sub" and " (" .. L["sub"] .. ")" or "") end
    end
    table.sort(seats)
    lines[#lines + 1] = format(L["Voting council: %s"], table.concat(seats, ", "))
    if #recused > 0 then lines[#lines + 1] = format(L["Stepped aside: %s"], table.concat(recused, ", ")) end
    lines[#lines + 1] = format(L["Vote rounds: %d"], d.rounds or 1)
    if d.declined then lines[#lines + 1] = UI.Color("bad", L["The winner declined; the item was reawarded."]) end
    local votes = H:Votes(rec.id)
    if votes then
        for round, list in ipairs(votes) do
            local parts = {}
            for voter, cand in pairs(list) do parts[#parts + 1] = IL.Roster:Name(voter) .. ">" .. IL.Roster:Name(cand) end
            if #parts > 0 then lines[#lines + 1] = format(L["Round %d votes: %s"], round, table.concat(parts, ", ")) end
        end
    end
    for _, a in ipairs(H:Appeals(rec.id)) do
        lines[#lines + 1] = format(L["Question from %s: %s"], IL.Roster:Name(a.appeal.own), a.appeal.d.text)
        lines[#lines + 1] = a.reply and ("   " .. format(L["Answer: %s"], a.reply.d.text)) or ("   " .. UI.Color("dim", L["(not answered yet)"]))
    end
    return table.concat(lines, "\n")
end

UI:RegisterPanel({
    id = "history", group = "loot", title = L["Loot History"], order = 22,
    listens = { "loot", "lootVotes", "appeals", "appealReplies", "settings" },
    build = function(f)
        local head = UI:Heading(f, L["Awards This Tier"])
        head:SetPoint("TOPLEFT", 4, -4)
        P.search = UI:Edit(f, 180, 22, { placeholder = L["Search Awards"], onChange = function(t) P.filter = strlower(t); P.refresh() end })
        P.search:SetPoint("TOPLEFT", 4, -26)
        local hint = UI:Text(f, "small")
        hint:SetPoint("LEFT", P.search, "RIGHT", 8, 0)
        hint:SetText(L["Filter by player, item, boss or team"])
        hint:SetTextColor(unpack(UI.colors.dim))
        P.list = UI:List(f, {
            sortable = true,
            selectable = true,
            columns = {
                { title = L["Date"], width = 90, sort = function(r) return r.d.ts end, get = function(r) return IL.Time.Server(r.d.ts, "%d %b %H:%M") end },
                { title = L["Item"], width = 220, get = function(r) return r.d.item end, link = function(r) return r.d.item end },
                UI:PlayerColumn(L["Winner"], 170, function(r) return r.d.winner end),
                { title = L["Category"], width = 110, get = function(r) return H:CategoryLabel(r.d.cat) end },
                { title = L["Reason"], width = 0, get = function(r)
                    return (r.d.declined and UI.Color("bad", L["declined"]) .. " " or "") .. (r.d.reason or ""), unpack(UI.colors.light)
                end },
            },
            onClick = function(r) P.selected = r; P.refresh() end,
        })
        P.list:SetPoint("TOPLEFT", 4, -52)
        P.list:SetPoint("RIGHT", -4, 0)
        P.list:SetPoint("BOTTOM", 0, 200)
        P.detail = UI:Text(f, "normal")
        P.detail:SetPoint("TOPLEFT", P.list, "BOTTOMLEFT", 6, -8)
        P.detail:SetPoint("RIGHT", -10, 0)
        P.detail:SetWordWrap(true)
        P.detail:SetJustifyV("TOP")
        P.detail:SetHeight(160)
        P.appeal = UI:Button(f, L["Ask for an Explanation"], 180, 22, function()
            if not P.selected then return end
            UI:Prompt(L["Ask for an Explanation"], L["Your question to the officers about this award"], "", function(text)
                H:Appeal(P.selected.id, text)
            end)
        end)
        P.appeal:SetPoint("BOTTOMLEFT", 4, 4)
        UI:Tooltip(P.appeal, L["Questions are private to officers and answered after the raid (loot policy section 11)."])
        P.frame = f
    end,
    refresh = function() P.refresh() end,
})

function P.refresh()
    if not P.frame then return end
    local filter = P.filter
    local rows = H:Records(function(r)
        if filter == "" then return true end
        local hay = strlower(table.concat({ IL.Roster:Name(r.d.winner), r.d.item, r.d.boss or "", IL.Teams:Name(r.d.team) }, " "))
        return hay:find(filter, 1, true) ~= nil
    end)
    if P.selected then
        local fresh = IL.Sync:Get("loot", P.selected.id)
        P.selected = fresh
    end
    P.list.selected = nil
    for _, r in ipairs(rows) do if P.selected and r.id == P.selected.id then P.list.selected = r end end
    P.list:SetRows(rows)
    P.detail:SetText(P.selected and Detail(P.selected) or L["Select an award to see how it was decided."])
    P.appeal:SetActive(P.selected ~= nil)
end
