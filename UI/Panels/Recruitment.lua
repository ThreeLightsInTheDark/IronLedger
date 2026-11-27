-- Recruitment: applicants, their status and trials.
local _, IL = ...
local L = IL.L
local UI = IL.UI

local R = {}
local Rec = IL.Recruitment

-- New applicant form: name, class and role, contact.
local AP = {}

function R.openForm()
    if not AP.win then
        local win = UI:FormWindow("IronLedgerNewApplicant", L["New Applicant"], 470, 220)
        AP.win = win
        local form = UI:Form(win, 110)
        AP.name = form:Edit(L["Name"], 300, { maxLetters = 40 })
        AP.class = form:Edit(L["Class and Role"], 300, { maxLetters = 60 })
        AP.contact = form:Edit(L["Contact"], 300, { maxLetters = 80 })
        form:Note(1):SetText(L["Discord or BattleTag. Optional."])
        form:Buttons(L["Add"], function()
            local name = strtrim(AP.name:GetText())
            if name == "" then
                IL:Print(L["An applicant needs a name."])
                return
            end
            local contact = strtrim(AP.contact:GetText())
            Rec:Add(name, strtrim(AP.class:GetText()), nil, contact ~= "" and contact or nil)
            win:Hide()
        end)
    end
    for _, eb in ipairs({ AP.name, AP.class, AP.contact }) do eb:SetText("") end
    AP.win:Show()
    AP.name:SetFocus()
end

UI:RegisterPanel({
    id = "recruitment", group = "guild", title = L["Recruitment"], order = 42, capability = "recruit.view",
    listens = { "recruits" },
    build = function(f)
        local head = UI:Heading(f, L["Applicants and Trials (Officers Only)"])
        head:SetPoint("TOPLEFT", 4, -4)
        R.list = UI:List(f, {
            sortable = true,
            selectable = true,
            columns = {
                { title = L["Name"], width = 140, get = function(r) return r.d.name end },
                { title = L["Class / Role"], width = 140, get = function(r) return (r.d.class or "") .. " " .. (r.d.role or "") end },
                { title = L["Status"], width = 90, get = function(r) return Rec.LABELS[r.d.status] end },
                { title = L["Trial Ends"], width = 100, sort = function(r)
                    return r.d.status == "trial" and r.d.trialEnd or nil
                end, get = function(r)
                    if r.d.status ~= "trial" or not r.d.trialEnd then return "" end
                    local late = r.d.trialEnd < GetServerTime()
                    return IL.Time.Server(r.d.trialEnd, "%d %b"), late and 1 or 1, late and 0.4 or 1, late and 0.3 or 1
                end },
                { title = L["Latest Note"], width = 0, get = function(r)
                    local n = r.d.notes[#r.d.notes]
                    return n and n.text or "", 0.75, 0.75, 0.75
                end },
            },
            tooltip = function(tt, r)
                tt:AddLine(r.d.name)
                if r.d.contact then tt:AddLine(r.d.contact, 1, 1, 1) end
                for _, n in ipairs(r.d.notes) do
                    tt:AddLine(format("%s %s: %s", IL.Time.Server(n.ts, "%d %b"), IL.Roster:Name(n.by), n.text), 0.8, 0.8, 0.8, true)
                end
            end,
            onClick = function(r)
                local items = {}
                for _, status in ipairs(Rec.STATUSES) do
                    items[#items + 1] = { text = Rec.LABELS[status], checked = r.d.status == status, onSelect = function()
                        if status == "trial" then
                            UI:Prompt(L["Start Trial"], L["Trial length in days"], "14", function(days) Rec:SetStatus(r.id, status, tonumber(days)) end, { numeric = true })
                        else
                            Rec:SetStatus(r.id, status)
                        end
                    end }
                end
                items[#items + 1] = { text = L["Add Note or Review..."], onSelect = function()
                    UI:Prompt(L["Recruitment Note"], L["Note"], "", function(text) Rec:Note(r.id, text) end)
                end }
                items[#items + 1] = { text = L["Delete"], onSelect = function() UI:Confirm(L["Delete Entry"], L["Delete this entry?"], function() Rec:Delete(r.id) end) end }
                UI:OpenMenu(R.list, items, 200)
            end,
        })
        R.list:SetPoint("TOPLEFT", 4, -26)
        R.list:SetPoint("BOTTOMRIGHT", -4, 32)
        R.add = UI:Button(f, L["New Applicant"], 130, 22, function() R.openForm() end)
        R.add:SetPoint("BOTTOMLEFT", 4, 4)
        R.frame = f
    end,
    refresh = function() if R.frame then R.list:SetRows(Rec:List()) end end,
})
