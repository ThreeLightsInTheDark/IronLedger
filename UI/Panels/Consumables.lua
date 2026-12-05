-- Consumables builder: the guild's profiles on the left, the selected profile's target, slots and items on the right.
local _, IL = ...
local L = IL.L
local UI = IL.UI
local Con = IL.Consumables

local B = {}  -- sel = the selected profile's id, slot = the selected slot's key

local function Profile() return B.sel and Con:Get(B.sel) end

local function Slot()
    local rec = Profile()
    for i, s in ipairs(rec and rec.d.slots or {}) do
        if s.key == B.slot then return s, i end
    end
end

-- Changes the selected slot through fn(slot, profileData, index).
local function EditSlot(fn)
    if not B.sel then return end
    Con:Edit(B.sel, function(d)
        for i, s in ipairs(d.slots) do
            if s.key == B.slot then return fn(s, d, i) end
        end
    end)
end

local function ItemName(item)
    return C_Item.GetItemNameByID(item) or ("item:" .. item)
end

local function SpellNames(item)
    local names = {}
    for _, spell in ipairs(Con:Spells(item) or {}) do
        names[#names + 1] = C_Spell.GetSpellName(spell) or tostring(spell)
    end
    return names
end

-- Adds an item to the selected slot, or to a new slot of the item's kind when none is selected. An item nobody has
-- linked to a buff yet gets its use spell as a first guess.
local function AddItem(item)
    if not Profile() then return end
    if not Slot() then
        local new = Con:NewSlot(Con:GuessType(item))
        new.items[1] = item
        local ok = Con:Edit(B.sel, function(d)
            if #d.slots < Con.MAX_SLOTS then d.slots[#d.slots + 1] = new end
        end)
        if ok then B.slot = new.key end
    else
        EditSlot(function(s)
            if #s.items < Con.MAX_ITEMS and not IL.Util.Contains(s.items, item) then s.items[#s.items + 1] = item end
        end)
    end
    if not Con:Spells(item) then
        local spell = Con:UseSpell(item)
        if spell then Con:SetSpells(item, { spell }) end
    end
end

-- The menu for an item in the slot: its buff link, linking it to one of the officer's own buffs, removing it.
local function ItemMenu(owner, item)
    local items = { { text = ItemName(item), header = true } }
    local names = SpellNames(item)
    items[#items + 1] = { text = #names > 0 and format(L["Buff: %s"], table.concat(names, ", ")) or L["No buff linked: only stock can be tracked"], dim = true }
    local use = Con:UseSpell(item)
    if use then
        items[#items + 1] = { text = format(L["Link to Its Use Spell: %s"], C_Spell.GetSpellName(use) or tostring(use)),
            onSelect = function() Con:SetSpells(item, { use }) end }
    end
    local mine = Con:MyBuffs()
    items[#items + 1] = { text = #mine > 0 and L["Capture from My Buffs"] or L["Use the item, then capture its buff here"], header = true }
    for _, buff in ipairs(mine) do
        items[#items + 1] = { text = buff.name, icon = buff.icon, indent = 1,
            onSelect = function() Con:SetSpells(item, { buff.spell }) end }
    end
    if #names > 0 then
        items[#items + 1] = { text = L["Clear Buff Link"], onSelect = function() Con:SetSpells(item, nil) end }
    end
    items[#items + 1] = { text = L["Remove from Slot"], onSelect = function()
        EditSlot(function(s)
            for i, id in ipairs(s.items) do
                if id == item then table.remove(s.items, i) break end
            end
        end)
    end }
    UI:OpenMenu(owner, items, 260)
end

-- The consumables in the officer's bags, ticked when they are in the slot.
local function BagMenu(owner)
    local items = {}
    local slot = Slot()
    for _, entry in ipairs(Con:BagConsumables()) do
        local it
        it = { text = ItemName(entry.item) .. " " .. UI.Color("dim", "x" .. entry.count),
            icon = select(5, C_Item.GetItemInfoInstant(entry.item)), keepOpen = true,
            checked = slot ~= nil and IL.Util.Contains(slot.items, entry.item),
            onSelect = function()
                if it.checked then
                    EditSlot(function(s)
                        for i, id in ipairs(s.items) do
                            if id == entry.item then table.remove(s.items, i) break end
                        end
                    end)
                else
                    AddItem(entry.item)
                end
                it.checked = not it.checked
            end }
        items[#items + 1] = it
    end
    if #items == 0 then items[1] = { text = L["No consumables in your bags."], dim = true } end
    UI:OpenMenu(owner, items, 260)
end

---------------------------------------------------------------------------
-- Profile list
---------------------------------------------------------------------------
local function TargetText(d)
    if not Con:Targeted(d) then return L["Everyone"] end
    local parts = {}
    for class in pairs(d.classes or {}) do parts[#parts + 1] = LOCALIZED_CLASS_NAMES_MALE[class] or class end
    table.sort(parts)
    if d.tree then parts[#parts + 1] = d.treeName end
    local roles = {}
    for _, role in ipairs(Con.ROLES) do
        if d.roles and d.roles[role] then roles[#roles + 1] = Con.ROLE_LABELS[role] end
    end
    if #roles > 0 then parts[#parts + 1] = table.concat(roles, "/") end
    return table.concat(parts, ", ")
end

local function BuildProfiles(f)
    B.list = UI:List(f, {
        selectable = true,
        columns = {
            { title = L["Profile"], width = 0, get = function(r)
                return r.d.name .. "  " .. UI.Color("dim", TargetText(r.d))
            end },
        },
        onClick = function(r)
            B.sel, B.slot = r.id, nil
            B.refresh()
        end,
    })
    B.list:SetPoint("TOPLEFT", 4, -26)
    B.list:SetPoint("BOTTOMLEFT", 4, 84)
    B.list:SetWidth(230)
    B.new = UI:Button(f, L["New Profile"], 113, 22, function()
        UI:Prompt(L["New Profile"], L["Profile name"], "", function(name)
            B.sel, B.slot = Con:Create(name:sub(1, 40)) or B.sel, nil
        end)
    end)
    B.new:SetPoint("TOPLEFT", B.list, "BOTTOMLEFT", 0, -4)
    B.import = UI:Button(f, L["Import"], 113, 22, function()
        UI:Prompt(L["Import Profile"], L["Paste a profile's export text"], "", function(text)
            local id = Con:Import(text)
            if id then B.sel, B.slot = id, nil else IL:Print(L["That text is not a consumables profile."]) end
        end)
    end)
    B.import:SetPoint("LEFT", B.new, "RIGHT", 4, 0)
    B.dup = UI:Button(f, L["Duplicate"], 113, 22, function()
        B.sel, B.slot = Con:Duplicate(B.sel) or B.sel, nil
    end)
    B.dup:SetPoint("TOPLEFT", B.new, "BOTTOMLEFT", 0, -4)
    B.export = UI:Button(f, L["Export"], 113, 22, function()
        UI:Prompt(L["Export Profile"], L["Copy this text and share it"], Con:Export(B.sel) or "", function() end)
    end)
    B.export:SetPoint("LEFT", B.dup, "RIGHT", 4, 0)
    B.template = UI:Button(f, L["Add Raid Template"], 230, 22, function()
        UI:Confirm(L["Add Raid Template"], L["Add four starting profiles (Tank, Healer, Damage and Everyone) with the usual raid consumables? You can edit or delete them afterwards."], function()
            B.sel, B.slot = Con:CreateTemplate() or B.sel, nil
        end)
    end)
    B.template:SetPoint("TOPLEFT", B.dup, "BOTTOMLEFT", 0, -4)
    UI:Tooltip(B.template, L["Each item's buff is guessed from its use spell. Food and a few others guess wrong and show 'no buff link': use the item and capture its buff once."])
end

---------------------------------------------------------------------------
-- The profile's name and who it is for
---------------------------------------------------------------------------
local function RosterClasses()
    local classes, seen = {}, {}
    IL.Roster:Each(function(_, e)
        if e.class and not seen[e.class] then
            seen[e.class] = true
            classes[#classes + 1] = e.class
        end
    end)
    table.sort(classes, function(a, b)
        return (LOCALIZED_CLASS_NAMES_MALE[a] or a) < (LOCALIZED_CLASS_NAMES_MALE[b] or b)
    end)
    return classes
end

-- The one class a profile targets, when it targets exactly one: only then can it name a talent tree.
local function OnlyClass(d)
    local class = d.classes and next(d.classes)
    return class and next(d.classes, class) == nil and class or nil
end

-- A multi-pick menu entry over one of the profile's sets (classes or roles).
local function SetItem(field, key, text, icon)
    local rec = Profile()
    local it
    it = { text = text, icon = icon, keepOpen = true, checked = rec.d[field] ~= nil and rec.d[field][key] == true,
        onSelect = function()
            it.checked = not it.checked
            Con:Edit(B.sel, function(d)
                local set = d[field] or {}
                set[key] = it.checked or nil
                d[field] = next(set) and set or nil
                if not OnlyClass(d) then d.tree, d.treeName = nil, nil end
            end)
        end }
    return it
end

local function BuildTarget(f)
    B.title = UI:Text(f, "title")
    B.title:SetPoint("TOPLEFT", B.list, "TOPRIGHT", 12, 0)
    B.rename = UI:Button(f, L["Rename"], 80, 22, function()
        local rec = Profile()
        if not rec then return end
        UI:Prompt(L["Rename Profile"], L["Profile name"], rec.d.name, function(name)
            Con:Edit(B.sel, function(d) d.name = name:sub(1, 40) end)
        end)
    end)
    B.rename:SetPoint("TOPRIGHT", -90, -22)
    B.del = UI:Button(f, L["Delete"], 80, 22, function()
        if not Profile() then return end
        UI:Confirm(L["Delete Profile"], L["Delete this profile and its manual assignments?"], function()
            Con:Delete(B.sel)
            B.sel, B.slot = nil, nil
        end)
    end)
    B.del:SetPoint("LEFT", B.rename, "RIGHT", 4, 0)

    B.forLabel = UI:Text(f, "normal")
    B.forLabel:SetPoint("TOPLEFT", B.list, "TOPRIGHT", 12, -30)
    B.forLabel:SetText(L["For"])
    B.classDD = UI:Dropdown(f, 170, 22, function()
        local rec = Profile()
        local names = {}
        for class in pairs(rec and rec.d.classes or {}) do names[#names + 1] = LOCALIZED_CLASS_NAMES_MALE[class] or class end
        table.sort(names)
        return #names > 0 and table.concat(names, ", ") or L["All Classes"]
    end, function()
        local items = {}
        if not Profile() then return items end
        for _, class in ipairs(RosterClasses()) do
            items[#items + 1] = SetItem("classes", class, LOCALIZED_CLASS_NAMES_MALE[class] or class, UI.ClassTokenIcon(class))
        end
        return items
    end)
    B.classDD:SetPoint("LEFT", B.forLabel, "RIGHT", 8, 0)
    B.roleDD = UI:Dropdown(f, 150, 22, function()
        local rec = Profile()
        local names = {}
        for _, role in ipairs(Con.ROLES) do
            if rec and rec.d.roles and rec.d.roles[role] then names[#names + 1] = Con.ROLE_LABELS[role] end
        end
        return #names > 0 and table.concat(names, ", ") or L["All Roles"]
    end, function()
        local items = {}
        if not Profile() then return items end
        for _, role in ipairs(Con.ROLES) do items[#items + 1] = SetItem("roles", role, Con.ROLE_LABELS[role]) end
        return items
    end)
    B.roleDD:SetPoint("LEFT", B.classDD, "RIGHT", 6, 0)
    B.treeDD = UI:Dropdown(f, 150, 22, function()
        local rec = Profile()
        return rec and rec.d.tree and rec.d.treeName or L["Any Talent Tree"]
    end, function()
        local rec = Profile()
        local class = rec and OnlyClass(rec.d)
        if not class then return { { text = L["Pick exactly one class first."], dim = true } } end
        local items = { { text = L["Any Talent Tree"], checked = rec.d.tree == nil, onSelect = function()
            Con:Edit(B.sel, function(d) d.tree, d.treeName = nil, nil end)
        end } }
        local trees = Con:KnownTrees(class)
        for _, tree in ipairs(trees) do
            items[#items + 1] = { text = tree.name, checked = rec.d.tree == tree.id, onSelect = function()
                Con:Edit(B.sel, function(d) d.tree, d.treeName = tree.id, tree.name end)
            end }
        end
        if #trees == 0 then
            items[#items + 1] = { text = L["No tree reported for this class yet: a raider of the class has to report first."], dim = true }
        end
        return items
    end)
    B.treeDD:SetPoint("LEFT", B.roleDD, "RIGHT", 6, 0)
end

---------------------------------------------------------------------------
-- Slots
---------------------------------------------------------------------------
-- A slot's accepted items as icons, with a warning when its buff can't be tracked because an item has no buff link.
local function ItemsText(s)
    local parts = {}
    for _, item in ipairs(s.items) do parts[#parts + 1] = UI.ItemIconText("item:" .. item) end
    local text = table.concat(parts)
    if s.count ~= "stock" and s.type ~= "weapon" then
        for _, item in ipairs(s.items) do
            if not Con:Spells(item) then return text .. UI.Color("bad", L["no buff link"]) end
        end
    end
    if #s.items == 0 and s.type ~= "weapon" then return UI.Color("dim", L["no items yet"]) end
    return text
end

local function MoveSlot(by)
    EditSlot(function(_, d, i)
        local j = i + by
        if j >= 1 and j <= #d.slots then d.slots[i], d.slots[j] = d.slots[j], d.slots[i] end
    end)
end

local function BuildSlots(f)
    B.slots = UI:List(f, {
        selectable = true,
        columns = {
            { title = L["Type"], width = 100, get = function(s) return Con.TYPE_LABELS[s.type] end },
            { title = L["Name"], width = 130, get = function(s) return s.name end },
            { title = L["What Counts"], width = 120, get = function(s) return Con.COUNT_LABELS[s.count] end },
            { title = L["Carry"], width = 46, get = function(s) return s.count ~= "buff" and tostring(s.min) or "-" end },
            { title = L["Required"], width = 70, get = function(s)
                if s.req then return L["Yes"], unpack(UI.colors.good) end
                return L["No"], unpack(UI.colors.dim)
            end },
            { title = L["Accepted Items"], width = 0, get = ItemsText },
        },
        onClick = function(s)
            B.slot = s.key
            B.refresh()
        end,
    })
    B.slots:SetPoint("TOPLEFT", B.list, "TOPRIGHT", 12, -58)
    B.slots:SetPoint("RIGHT", -4, 0)
    B.slots:SetHeight(176)
    B.slots.empty:SetText(L["No slots yet. Add one, or drop an item from your bags on the row of boxes below."])

    B.addSlot = UI:Dropdown(f, 130, 22, function() return L["Add Slot"] end, function()
        local items = {}
        for _, slotType in ipairs(Con.TYPES) do
            items[#items + 1] = { text = Con.TYPE_LABELS[slotType], onSelect = function()
                local new = Con:NewSlot(slotType)
                local ok = Con:Edit(B.sel, function(d)
                    if #d.slots < Con.MAX_SLOTS then d.slots[#d.slots + 1] = new end
                end)
                if ok then B.slot = new.key end
            end }
        end
        return items
    end)
    B.addSlot:SetPoint("TOPLEFT", B.slots, "BOTTOMLEFT", 0, -4)
    B.up = UI:Button(f, L["Move Up"], 90, 22, function() MoveSlot(-1) end)
    B.up:SetPoint("LEFT", B.addSlot, "RIGHT", 6, 0)
    B.down = UI:Button(f, L["Move Down"], 90, 22, function() MoveSlot(1) end)
    B.down:SetPoint("LEFT", B.up, "RIGHT", 4, 0)
    B.removeSlot = UI:Button(f, L["Remove Slot"], 100, 22, function()
        EditSlot(function(_, d, i) table.remove(d.slots, i) end)
        B.slot = nil
    end)
    B.removeSlot:SetPoint("LEFT", B.down, "RIGHT", 4, 0)
end

---------------------------------------------------------------------------
-- The selected slot
---------------------------------------------------------------------------
local function BuildSlotEditor(f)
    B.typeDD = UI:Dropdown(f, 120, 22, function()
        local s = Slot()
        return s and Con.TYPE_LABELS[s.type] or ""
    end, function()
        local items, s = {}, Slot()
        for _, slotType in ipairs(Con.TYPES) do
            items[#items + 1] = { text = Con.TYPE_LABELS[slotType], checked = s ~= nil and s.type == slotType,
                onSelect = function()
                    EditSlot(function(slot)
                        -- A slot still carrying its type's name follows the type.
                        if slot.name == Con.TYPE_LABELS[slot.type] then slot.name = Con.TYPE_LABELS[slotType] end
                        slot.type = slotType
                    end)
                end }
        end
        return s and items or {}
    end)
    B.typeDD:SetPoint("TOPLEFT", B.addSlot, "BOTTOMLEFT", 0, -12)
    B.name = UI:Edit(f, 150, 22, { maxLetters = 40, onEnter = function(text)
        text = strtrim(text)
        if text ~= "" then EditSlot(function(s) s.name = text end) end
    end })
    B.name:SetPoint("LEFT", B.typeDD, "RIGHT", 6, 0)
    B.countDD = UI:Dropdown(f, 150, 22, function()
        local s = Slot()
        return s and Con.COUNT_LABELS[s.count] or ""
    end, function()
        local items, s = {}, Slot()
        for _, count in ipairs(Con.COUNTS) do
            items[#items + 1] = { text = Con.COUNT_LABELS[count], checked = s ~= nil and s.count == count,
                onSelect = function() EditSlot(function(slot) slot.count = count end) end }
        end
        return s and items or {}
    end)
    B.countDD:SetPoint("LEFT", B.name, "RIGHT", 6, 0)
    B.required = UI:Check(f, L["Required"], function(on) EditSlot(function(s) s.req = on or nil end) end)
    B.required:SetPoint("LEFT", B.countDD, "RIGHT", 8, 0)
    UI:Tooltip(B.required, L["Only required slots lower the readiness score. The others are recommended."])

    B.minLabel = UI:Text(f, "normal")
    B.minLabel:SetPoint("TOPLEFT", B.typeDD, "BOTTOMLEFT", 0, -12)
    B.minLabel:SetText(L["Carry at Least"])
    B.min = UI:Edit(f, 40, 20, { numeric = true, maxLetters = 3, onEnter = function(text)
        EditSlot(function(s) s.min = math.max(1, math.min(200, tonumber(text) or 1)) end)
    end })
    B.min:SetPoint("LEFT", B.minLabel, "RIGHT", 30, 0)
    UI:Stepper(B.min, 1, 200, function(v) EditSlot(function(s) s.min = v end) end)
    B.minsLabel = UI:Text(f, "normal")
    B.minsLabel:SetPoint("LEFT", B.min, "RIGHT", 40, 0)
    B.minsLabel:SetText(L["Expiring Under (Minutes)"])
    B.mins = UI:Edit(f, 40, 20, { numeric = true, maxLetters = 3, onEnter = function(text)
        EditSlot(function(s) s.mins = math.max(0, math.min(120, tonumber(text) or 0)) end)
    end })
    B.mins:SetPoint("LEFT", B.minsLabel, "RIGHT", 30, 0)
    UI:Stepper(B.mins, 0, 120, function(v) EditSlot(function(s) s.mins = v end) end)

    B.items = {}
    for i = 1, Con.MAX_ITEMS do
        local slot = UI:ItemSlot(f, 28, {
            plus = true,
            hint = L["Drop an item from your bags here."],
            onDrop = function(item) AddItem(item) end,
            onClick = function(s, button)
                if not s.itemID then return end
                if button == "RightButton" then
                    local item = s.itemID
                    EditSlot(function(slot)
                        for k, id in ipairs(slot.items) do
                            if id == item then table.remove(slot.items, k) break end
                        end
                    end)
                else
                    ItemMenu(s, s.itemID)
                end
            end,
            tooltip = function(tip, s)
                local names = SpellNames(s.itemID)
                tip:AddLine(" ")
                if #names > 0 then
                    tip:AddLine(format(L["Buff: %s"], table.concat(names, ", ")), unpack(UI.colors.good))
                else
                    tip:AddLine(L["No buff linked: only stock can be tracked"], unpack(UI.colors.bad))
                end
                tip:AddLine(L["Click to link its buff. Right-click to remove it."], unpack(UI.colors.dim))
            end,
        })
        if i == 1 then
            slot:SetPoint("TOPLEFT", B.minLabel, "BOTTOMLEFT", 0, -16)
        else
            slot:SetPoint("LEFT", B.items[i - 1], "RIGHT", 4, 0)
        end
        B.items[i] = slot
    end
    B.add = UI:Edit(f, 240, 22, { links = true, placeholder = L["Add an item: name, ID or shift-clicked link"],
        onEnter = function(text)
            local item = IL.Util.ItemID(text) or tonumber(strtrim(text))
            if item then
                AddItem(item)
                B.add:SetText("")
            end
        end })
    B.add:SetPoint("TOPLEFT", B.items[1], "BOTTOMLEFT", 0, -10)
    UI:ItemSuggest(B.add, function(item)
        AddItem(item)
        B.add:SetText("")
    end)
    B.bags = UI:Button(f, L["From My Bags"], 120, 22, function(b) BagMenu(b) end)
    B.bags:SetPoint("LEFT", B.add, "RIGHT", 6, 0)
    B.hint = UI:Text(f, "small")
    B.hint:SetPoint("TOPLEFT", B.add, "BOTTOMLEFT", 0, -8)
    B.hint:SetPoint("RIGHT", -8, 0)
    B.hint:SetWordWrap(true)
    B.hint:SetJustifyH("LEFT")
    B.hint:SetTextColor(unpack(UI.colors.dim))
    B.hint:SetText(L["Any one accepted item fills the slot. A buff can only be tracked for items linked to their buff: click an item to link it, or use it yourself and capture the buff."])
end

---------------------------------------------------------------------------
-- Checking a profile
---------------------------------------------------------------------------
local function BuildChecks(f)
    B.test = UI:Button(f, L["Test on Me"], 110, 22, function()
        local results = Con:TestOnMe(B.sel)
        if not results then
            B.result:SetText(L["Can't check right now (combat, or buffs are hidden)."])
            return
        end
        local lines = {}
        for _, r in ipairs(results) do
            local text = format("%s: %s", r.slot.name, Con:ResultText(r))
            lines[#lines + 1] = UI.Color(r.ok and "good" or (r.slot.req and "bad" or "warn"), text)
        end
        B.result:SetText(#lines > 0 and table.concat(lines, "   ") or L["This profile has no slots."])
    end)
    B.test:SetPoint("BOTTOMLEFT", B.list, "BOTTOMRIGHT", 12, -80)
    B.who = UI:Button(f, L["Who Gets This"], 120, 22, function()
        local rec = Profile()
        if not rec then return end
        local names = {}
        for _, guid in ipairs(Con:Matched(B.sel)) do names[#names + 1] = IL.Roster:Colored(guid) end
        local text = #names > 0 and format(L["%d members: %s"], #names, table.concat(names, ", ")) or L["Nobody matches this profile."]
        if not Con:Targeted(rec.d) then
            text = L["Everyone gets these slots. Matched by no other profile:"] .. " " .. text
        end
        B.result:SetText(text)
    end)
    B.who:SetPoint("LEFT", B.test, "RIGHT", 4, 0)
    B.result = UI:Text(f, "small")
    B.result:SetPoint("TOPLEFT", B.hint, "BOTTOMLEFT", 0, -8)
    B.result:SetPoint("BOTTOMRIGHT", -8, 30)
    B.result:SetWordWrap(true)
    B.result:SetJustifyH("LEFT")
    B.result:SetJustifyV("TOP")
end

function B.refresh()
    if not B.frame then return end
    local profiles = Con:Profiles()
    if not Profile() then B.sel, B.slot = profiles[1] and profiles[1].id, nil end
    local rec = Profile()
    B.list.selected = rec
    B.list:SetRows(profiles)
    B.list.empty:SetText(L["No profiles yet. A profile with no class or role is for everyone."])

    local slot = Slot()
    if not slot then B.slot = nil end
    B.title:SetText(rec and rec.d.name or "")
    B.classDD:Refresh()
    B.roleDD:Refresh()
    B.treeDD:Refresh()
    B.typeDD:Refresh()
    B.countDD:Refresh()
    B.slots.selected = slot
    B.slots:SetRows(rec and rec.d.slots or {})
    for _, w in ipairs({ B.rename, B.del, B.dup, B.export, B.up, B.down, B.removeSlot, B.test, B.who, B.bags,
        B.classDD, B.roleDD, B.treeDD, B.addSlot, B.typeDD, B.countDD }) do
        w:SetActive(rec ~= nil)
    end
    for _, w in ipairs({ B.up, B.down, B.removeSlot, B.typeDD, B.countDD }) do w:SetActive(slot ~= nil) end
    B.required:SetEnabled(slot ~= nil)
    B.required:SetChecked(slot ~= nil and slot.req == true)
    for _, eb in ipairs({ B.name, B.min, B.mins }) do eb:SetEnabled(slot ~= nil) end
    if not B.name:HasFocus() then B.name:SetText(slot and slot.name or "") end
    if not B.min:HasFocus() then B.min:SetText(slot and slot.min or "") end
    if not B.mins:HasFocus() then B.mins:SetText(slot and slot.mins or "") end
    for i, w in ipairs(B.items) do
        local item = slot and slot.items[i]
        w:SetItem(item)
        w:SetEdge(item and slot.count ~= "stock" and slot.type ~= "weapon" and not Con:Spells(item) and "bad" or nil)
    end
end

UI:RegisterPanel({
    id = "consumables", group = "raids", title = L["Consumables"], order = 14.5,
    capability = "consumables.edit",
    listens = { "conProfiles", "conBuffs", "conAssign", "readiness", "teams" },
    build = function(f)
        local head = UI:Heading(f, L["Consumables Profiles"])
        head:SetPoint("TOPLEFT", 4, -4)
        BuildProfiles(f)
        BuildTarget(f)
        BuildSlots(f)
        BuildSlotEditor(f)
        BuildChecks(f)
        B.frame = f
    end,
    refresh = function() B.refresh() end,
})
