-- Item rules: who may receive an item and how it is awarded.
local _, IL = ...
local L = IL.L
local UI = IL.UI

local IR = {}
local Rules = IL.ItemRules

-- New or edit form: item (picked by name, shift-clicked or typed as an ID), eligibility and award criteria, classes, minimum attendance.
local RF = {}

local function SaveRule()
    local text = strtrim(RF.item:GetText())
    local id = IL.Util.ItemID(text) or tonumber(text) or (RF.picked and RF.picked.name == text and RF.picked.id)
    local criteria = strtrim(RF.criteria:GetText())
    if not id or criteria == "" then
        IL:Print(L["A rule needs an item (pick it by name, shift-click it or type its ID) and its criteria."])
        return
    end
    local link = text:find("|H") and text or (select(2, C_Item.GetItemInfo(id)) or ("item:" .. id))
    local classes = strtrim(RF.classes:GetText())
    if Rules:Save(id, link, criteria, classes ~= "" and classes or nil, tonumber(RF.attendance:GetText()) or 0) then
        RF.win:Hide()
    end
end

local function EditRule(rule)
    if not RF.win then
        local win = UI:FormWindow("IronLedgerItemRule", L["Item Rule"], 530, 360)
        RF.win = win
        local form = UI:Form(win, 160)
        RF.item = form:Edit(L["Item"], 330, { links = true })
        -- A picked item shows as its link when the game has it, else as its name (asking the game for it meanwhile).
        UI:ItemSuggest(RF.item, function(id, name)
            local link = select(2, C_Item.GetItemInfo(id))
            RF.picked = { id = id, name = link or name }
            RF.item:SetText(link or name)
            RF.criteria:SetFocus()
        end, { first = function(typed) return IL.RaidLoot:KnownByName(typed) end })
        form:Note(1):SetText(L["Type part of its name, shift-click it or type its ID."])
        RF.criteria = form:Multiline(L["Criteria"], 330, 120)
        RF.classes = form:Edit(L["Classes or Specs"], 330, { maxLetters = 120 })
        form:Note(1):SetText(L["Optional."])
        RF.attendance = form:Edit(L["Minimum Attendance %"], 60, { numeric = true, maxLetters = 3 })
        form:Buttons(L["Save"], SaveRule)
    end
    RF.win.title:SetText(rule and L["Edit Item Rule"] or L["New Item Rule"])
    RF.picked = nil
    RF.item:SetText(rule and rule.d.link or "")
    RF.criteria:SetText(rule and rule.d.text or "")
    RF.classes:SetText(rule and rule.d.classes or "")
    RF.attendance:SetText(tostring(rule and rule.d.minAttendance or 0))
    RF.win:Show()
    if rule then RF.criteria:SetFocus() else RF.item:SetFocus() end
end

UI:RegisterPanel({
    id = "itemrules", group = "loot", title = L["Item Rules"], order = 23,
    listens = { "itemRules", "loot", "drops" },
    build = function(f)
        local head = UI:Heading(f, L["Rules for rare and exceptional items (published before they drop)"])
        head:SetPoint("TOPLEFT", 4, -4)
        IR.list = UI:List(f, {
            sortable = true,
            selectable = true,
            columns = {
                { title = L["Item"], width = 220, get = function(r) return r.d.link end, link = function(r) return r.d.link end },
                { title = L["Classes"], width = 120, get = function(r) return r.d.classes or "" end },
                { title = L["Min. att."], width = 70, get = function(r) return (r.d.minAttendance or 0) .. "%" end },
                { title = L["Criteria"], width = 0, get = function(r)
                    local flag = Rules:EditedAfterDrop(r) and UI.Color("bad", "[" .. L["changed after drop"] .. "]") .. " " or ""
                    return flag .. r.d.text
                end },
            },
            tooltip = function(tt, r)
                tt:AddLine(r.d.link)
                tt:AddLine(r.d.text, 1, 1, 1, true)
                for _, c in ipairs(Rules:Changes(r)) do
                    tt:AddLine(format(c.created and L["%s, created by %s: %s"] or L["%s, changed by %s: %s"],
                        IL.Time.Server(c.ts, "%d %b %H:%M"), IL.Roster:Name(c.by), c.text), 0.7, 0.7, 0.7, true)
                end
                local first = Rules:FirstDrop(tonumber(r.id))
                if first then tt:AddLine(format(L["First dropped %s"], IL.Time.Server(first)), 1, 0.82, 0) end
            end,
            onClick = function(r) IR.selected = r end,
        })
        IR.list:SetPoint("TOPLEFT", 4, -26)
        IR.list:SetPoint("BOTTOMRIGHT", -4, 32)
        IR.add = UI:Button(f, L["New Rule"], 110, 22, function() EditRule(nil) end)
        IR.add:SetPoint("BOTTOMLEFT", 4, 4)
        IR.edit = UI:Button(f, L["Edit Selected"], 120, 22, function() if IR.selected then EditRule(IR.selected) end end)
        IR.edit:SetPoint("LEFT", IR.add, "RIGHT", 6, 0)
        IR.del = UI:Button(f, L["Delete Selected"], 120, 22, function()
            if IR.selected then UI:Confirm(L["Delete Rule"], L["Delete this rule?"], function() Rules:Delete(tonumber(IR.selected.id)) end) end
        end)
        IR.del:SetPoint("LEFT", IR.edit, "RIGHT", 6, 0)
        IR.frame = f
    end,
    refresh = function()
        if not IR.frame then return end
        local can = IL.Perm:Me("lc.configure")
        IR.add:SetActive(can)
        IR.edit:SetActive(can)
        IR.del:SetActive(can)
        IR.list:SetRows(Rules:List())
    end,
})
