-- Loot council overview: the running session and the appeals queue.
local _, IL = ...
local L = IL.L
local UI = IL.UI
local LC = IL.LootCouncil

local O = {}

UI:RegisterPanel({
    id = "council", group = "loot", title = L["Loot Council"], order = 20,
    listens = { "lc", "appeals", "appealReplies", "trades" },
    build = function(f)
        local head = UI:Heading(f, L["Loot Council"])
        head:SetPoint("TOPLEFT", 4, -4)
        O.status = UI:Text(f, "normal")
        O.status:SetPoint("TOPLEFT", 4, -30)
        O.status:SetPoint("RIGHT", -4, 0)
        O.status:SetWordWrap(true)
        O.open = UI:Button(f, L["Open Council Window"], 170, 22, function() UI:ShowCouncil() end)
        O.open:SetPoint("TOPLEFT", 4, -80)
        O.responses = UI:Button(f, L["Open My Responses"], 150, 22, function() UI:ShowResponses() end)
        O.responses:SetPoint("LEFT", O.open, "RIGHT", 6, 0)
        O.test = UI:Button(f, L["Try Test Mode"], 130, 22, function() IL.commands.lctest() end)
        O.test:SetPoint("LEFT", O.responses, "RIGHT", 6, 0)
        UI:Tooltip(O.test, L["Runs a practice session by yourself with simulated raiders and council. Nothing is recorded."])

        local aHead = UI:Heading(f, L["Questions About Awards (Officers Answer)"])
        aHead:SetPoint("TOPLEFT", 4, -120)
        O.appeals = UI:List(f, {
            columns = {
                UI:PlayerColumn(L["From"], 140, function(r) return r.appeal.own end),
                { title = L["Award"], width = 200, get = function(r)
                    local rec = IL.Sync:Get("loot", r.appeal.d.record)
                    return rec and (rec.d.item .. " > " .. IL.Roster:Name(rec.d.winner)) or "?"
                end },
                { title = L["Question"], width = 0, get = function(r) return r.appeal.d.text end },
                { title = L["Answered"], width = 70, get = function(r)
                    if r.reply then return L["Yes"], unpack(UI.colors.good) end
                    return L["No"], unpack(UI.colors.bad)
                end },
            },
            tooltip = function(tt, r)
                tt:AddLine(r.appeal.d.text, 1, 1, 1, true)
                if r.reply then tt:AddLine(format(L["Answer: %s"], r.reply.d.text), 0.6, 0.9, 0.6, true) end
            end,
            onClick = function(r)
                if not IL.Perm:Me("loot.edit") then return end
                UI:Prompt(L["Answer Question"], L["Your answer"], r.reply and r.reply.d.text or "", function(text)
                    IL.LootHistory:Reply(r.appeal.id, text)
                end)
            end,
        })
        O.appeals:SetPoint("TOPLEFT", 4, -142)
        O.appeals:SetPoint("BOTTOMRIGHT", -4, 4)
        O.frame = f
    end,
    refresh = function()
        if not O.frame then return end
        local v, s = LC:View(), LC:Session()
        local lines = {}
        if s then
            lines[#lines + 1] = format(L["You are hosting a session for %s (%d items)."], s.boss or "", #s.items)
        elseif v and not v.closed then
            lines[#lines + 1] = format(L["A session is running for %s, hosted by %s."], v.boss or "", IL.Roster:Name(v.host))
        else
            lines[#lines + 1] = L["No session is running. The Master Looter starts one by opening a boss corpse."]
        end
        local trades = IL.MasterLoot:Trades()
        if #trades > 0 then
            local parts = {}
            for _, t in ipairs(trades) do
                parts[#parts + 1] = format(L["%s to %s (%dm left)"], t.link, IL.Roster:Name(t.winner), math.floor(t.left / 60))
            end
            lines[#lines + 1] = L["Waiting to be traded: "] .. table.concat(parts, ", ")
        end
        O.status:SetText(table.concat(lines, "\n"))
        local rows = IL.LootHistory:Appeals()
        if not IL.Perm:Me("loot.edit") then
            local main = IL.Roster:Main(IL.Roster.me)
            local mine = {}
            for _, r in ipairs(rows) do
                if IL.Roster:SameMain(r.appeal.own, main) then mine[#mine + 1] = r end
            end
            rows = mine
        end
        O.appeals:SetRows(rows)
    end,
})
