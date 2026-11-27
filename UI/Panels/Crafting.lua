-- Crafting orders and the profession directory.
local _, IL = ...
local L = IL.L
local UI = IL.UI
local C = IL.Crafting

---------------------------------------------------------------------------
-- Orders
---------------------------------------------------------------------------
local O = { show = "open" }

---------------------------------------------------------------------------
-- New order form: item (suggested from the guild's recipe directory as you type, or a shift-clicked link, or an item
-- ID), quantity, who supplies the materials, tip and note, posted in one go.
---------------------------------------------------------------------------
local F = {}

-- The item the form will order: the picked suggestion or shift-clicked link, else a typed item ID.
local function FormItem()
    if F.item then return F.item, F.link end
    local text = strtrim(F.itemBox:GetText())
    local id = IL.Util.ItemID(text) or tonumber(text)
    if not id then return nil end
    return id, text:find("|H") and text or (select(2, C_Item.GetItemInfo(id)) or ("item:" .. id))
end

local function RefreshForm()
    local id = FormItem()
    local n = id and #C:Matches({ d = { item = id } }) or 0
    if not id then
        F.info:SetText(L["Type part of the name to pick from what guild crafters can make, or shift-click an item."])
        F.info:SetTextColor(unpack(UI.colors.dim))
    elseif n > 0 then
        F.info:SetText(format(L["%d guild crafter(s) can make it."], n))
        F.info:SetTextColor(unpack(UI.colors.good))
    else
        F.info:SetText(L["No guild crafter has this recipe recorded yet. You can still post it."])
        F.info:SetTextColor(unpack(UI.colors.warn))
    end
    F.post:SetActive(id ~= nil)
    F.mats:Refresh()
end

local function SetItem(id, link, text)
    F.item, F.link = id, link
    F.itemBox:SetText(text)
    F.itemBox:SetCursorPosition(0)
    RefreshForm()
end

local function Post()
    local id, link = FormItem()
    if not id then return end
    local qty = math.max(1, math.min(1000, tonumber(F.qty:GetText()) or 1))
    local tip = F.tip:GetCopper()
    local note = strtrim(F.note:GetText())
    tip, note = tip > 0 and tip or nil, note ~= "" and note or nil
    if F.editing then
        if C:Edit(F.editing, id, link, qty, F.matsKey, tip, note) then
            F.win:Hide()
        else
            IL:Print(L["That order has been claimed, so it can't be changed now."])
        end
    elseif C:Post(id, link, qty, F.matsKey, tip, note) then
        IL:Print(format(L["Order posted. %d guild crafter(s) can make it."], #C:Matches({ d = { item = id } })))
        F.win:Hide()
    end
end

local function CreateForm()
    local win = UI:FormWindow("IronLedgerNewOrder", L["New Crafting Order"], 470, 300)
    F.win = win
    local form = UI:Form(win, 100)
    F.itemBox = form:Edit(L["Item"], 320, { links = function(link)
        local id = IL.Util.ItemID(link)
        if id then SetItem(id, link, link) end
    end })
    F.itemBox:HookScript("OnTextChanged", function(_, user)
        if user then
            F.item, F.link = nil, nil
            RefreshForm()
        end
    end)
    UI:Suggest(F.itemBox, function(text)
        local out = {}
        for _, p in ipairs(IL.Professions:Products(text, 8)) do
            out[#out + 1] = { label = p.name .. "  " .. UI.Color("dim", format(L["(%d can make)"], p.crafters)),
                value = p.name, item = p.item }
        end
        return out
    end, function(m)
        SetItem(m.item, select(2, C_Item.GetItemInfo(m.item)) or ("item:" .. m.item), m.value)
    end)
    F.info = form:Note(2, 320)
    F.qty = form:Edit(L["Quantity"], 70, { numeric = true, maxLetters = 4 })
    F.mats = form:Dropdown(L["Materials"], 320, function() return C.MATS[F.matsKey] end, function()
        local items = {}
        for _, k in ipairs({ "requester", "crafter", "mixed" }) do
            items[#items + 1] = { text = C.MATS[k], checked = F.matsKey == k, onSelect = function() F.matsKey = k end }
        end
        return items
    end)
    F.tip = form:Money(L["Tip"])
    F.note = form:Edit(L["Note"], 320, { maxLetters = 200 })
    F.post = form:Buttons(L["Post Order"], Post)
end

-- Opens the form empty for a new order, or filled in to change one of mine that nobody has claimed (o).
local function OpenForm(o)
    if not F.win then CreateForm() end
    local d = o and o.d or {}
    F.editing = o and o.id
    F.win.title:SetText(o and L["Edit Crafting Order"] or L["New Crafting Order"])
    F.post.text:SetText(o and L["Save"] or L["Post Order"])
    F.item, F.link, F.matsKey = d.item, d.link, d.mats or "requester"
    F.itemBox:SetText(d.link or "")
    F.itemBox:SetCursorPosition(0)
    F.qty:SetText(tostring(d.qty or 1))
    F.tip:SetCopper(d.tip or 0)
    F.note:SetText(d.note or "")
    F.win:Show()
    RefreshForm()
    F.itemBox:SetFocus()
end

local function NewOrder() OpenForm(nil) end

local function OrderMenu(o)
    local status, items = C:Status(o), {}
    local mine = IL.Roster:SameMain(o.own, IL.Roster.me)
    local claim = C:Claim(o.id)
    local myClaim = claim and IL.Roster:SameMain(claim.own, IL.Roster.me)
    if status == "open" and C:CanCraft(o) then
        items[#items + 1] = { text = L["Claim This Order"], onSelect = function()
            C:SetClaim(o.id, "claimed", C:Fee(IL.Roster.me, o.d.item))
        end }
    end
    if myClaim then
        if status == "claimed" then items[#items + 1] = { text = L["Mark Crafted"], onSelect = function() C:SetClaim(o.id, "crafted", claim.d.fee) end } end
        if status == "claimed" or status == "crafted" then
            items[#items + 1] = { text = L["Mark Delivered (Mailed or Traded)"], onSelect = function() C:SetClaim(o.id, "delivered", claim.d.fee) end }
            items[#items + 1] = { text = L["Release the Order"], onSelect = function() C:SetClaim(o.id, "released") end }
        end
        items[#items + 1] = { text = format(L["Whisper %s"], IL.Roster:Name(o.own)), onSelect = function()
            ChatFrameUtil.SendTell(IL.Roster:Get(o.own) and IL.Roster:Get(o.own).name or IL.Roster:Name(o.own))
        end }
    end
    if mine and status == "open" then
        items[#items + 1] = { text = L["Edit Order"], onSelect = function() OpenForm(o) end }
    end
    if mine and status ~= "cancelled" and status ~= "done" then
        items[#items + 1] = { text = L["I Received It"], onSelect = function() C:Received(o.id) end }
        items[#items + 1] = { text = L["Cancel My Order"], onSelect = function() C:Cancel(o.id) end }
    end
    if IL.Perm:Me("craft.moderate") and status ~= "cancelled" then
        items[#items + 1] = { text = L["Cancel (Officer)"], onSelect = function()
            UI:Prompt(L["Cancel Order"], L["Reason"], "", function(note) C:Moderate(o.id, note) end)
        end }
    end
    if #items > 0 then UI:OpenMenu(O.list, items, 220) end
end

UI:RegisterPanel({
    id = "crafting", group = "economy", title = L["Crafting Orders"], order = 60,
    listens = { "craftOrders", "craftClaims", "craftPrefs", "craftModeration", "recipes" },
    build = function(f)
        local head = UI:Heading(f, L["Guild Crafting Orders"])
        head:SetPoint("TOPLEFT", 4, -4)
        O.newBtn = UI:Button(f, L["New Order"], 120, 22, NewOrder)
        O.newBtn:SetPoint("TOPLEFT", 4, -26)
        O.filter = UI:Dropdown(f, 200, 22, function()
            return ({ open = L["Open Orders"], mine = L["My Orders"], craft = L["Orders I Can Make"], all = L["All Orders"] })[O.show]
        end, function()
            local items = {}
            for _, k in ipairs({ "open", "craft", "mine", "all" }) do
                local label = ({ open = L["Open Orders"], mine = L["My Orders"], craft = L["Orders I Can Make"], all = L["All Orders"] })[k]
                items[#items + 1] = { text = label, checked = O.show == k, onSelect = function() O.show = k; O.refresh() end }
            end
            return items
        end)
        O.filter:SetPoint("LEFT", O.newBtn, "RIGHT", 8, 0)
        O.off = UI:Check(f, L["I'm Not Taking Orders Right Now"], function(on)
            C:SetPrefs(function(d) d.off = on or nil end)
        end)
        O.off:SetPoint("LEFT", O.filter, "RIGHT", 16, 0)
        O.list = UI:List(f, {
            sortable = true,
            columns = {
                { title = L["Item"], width = 200, sort = function(o) return strlower(UI.PlainText(o.d.link)) end, get = function(o) return (o.d.qty > 1 and (o.d.qty .. "x ") or "") .. (o.d.link or "?") end,
                    link = function(o) return o.d.link end },
                { title = L["For"], width = 110, get = function(o) return IL.Roster:Colored(o.own) end },
                { title = L["Materials"], width = 90, get = function(o)
                    return ({ requester = L["Provided"], crafter = L["Crafter's"], mixed = L["Mixed"] })[o.d.mats]
                end },
                { title = L["Tip"], width = 70, sort = function(o) return o.d.tip end, get = function(o) return o.d.tip and IL.Util.Money(o.d.tip) or "", unpack(UI.colors.gold) end },
                { title = L["Status"], width = 80, get = function(o) return C.STATUS[C:Status(o)] end },
                UI:PlayerColumn(L["Crafter"], 130, function(o)
                    local claim = C:Claim(o.id)
                    return claim and claim.own or nil
                end, { fallback = function(o) return format(L["%d can make"], #C:Matches(o)), unpack(UI.colors.dim) end }),
                { title = L["Note"], width = 0, get = function(o) return o.d.note or "", 0.7, 0.7, 0.7 end },
            },
            tooltip = function(tt, o)
                tt:AddLine(o.d.link or "?")
                local names = {}
                for _, g in ipairs(C:Matches(o)) do names[#names + 1] = IL.Roster:Name(g) .. (IL.Roster:IsOnline(g) and "" or " (offline)") end
                tt:AddLine(format(L["Can make it: %s"], #names > 0 and table.concat(names, ", ") or L["nobody yet"]), 1, 1, 1, true)
                local claim = C:Claim(o.id)
                if claim and claim.d.fee then tt:AddLine(format(L["Crafter's fee: %s"], IL.Util.Money(claim.d.fee)), 1, 0.82, 0) end
                tt:AddLine(format(L["Posted %s"], IL.Time.Ago(o.ts)), 0.6, 0.6, 0.6)
            end,
            onClick = OrderMenu,
        })
        O.list:SetPoint("TOPLEFT", 4, -54)
        O.list:SetPoint("BOTTOMRIGHT", -4, 24)
        local hint = UI:Text(f, "small")
        hint:SetPoint("BOTTOMLEFT", 4, 4)
        hint:SetText(L["Click an order for actions. Crafters are matched from recipes recorded when they open their profession windows."])
        hint:SetTextColor(unpack(UI.colors.dim))
        O.frame = f
    end,
    refresh = function() O.refresh() end,
})

function O.refresh()
    if not O.frame then return end
    O.filter:Refresh()
    O.off:SetChecked(C:Prefs(IL.Roster.me).off and true or false)
    local show = O.show
    O.list:SetRows(C:Orders(function(o)
        local status = C:Status(o)
        if show == "mine" then return IL.Roster:SameMain(o.own, IL.Roster.me) end
        if show == "craft" then return status == "open" and C:CanCraft(o) end
        if show == "open" then return status ~= "cancelled" and status ~= "done" end
        return true
    end))
end

---------------------------------------------------------------------------
-- Profession directory
---------------------------------------------------------------------------
-- D.prof: the profession being listed, or nil for the overview of every profession.
local D = { text = "" }

-- Set my fee for one item I can make: its own fee, free, or (empty) my default fee.
local FEE = {}

function D.feeForm(r)
    if not FEE.win then
        local win = UI:FormWindow("IronLedgerCraftFee", L["Set My Fee"], 420, 160)
        FEE.win = win
        local form = UI:Form(win, 80)
        FEE.item = UI:Text(win, "normal")
        FEE.item:SetPoint("LEFT", win, "TOPLEFT", form.x, form.y - 11)
        form:Row(L["Item"])
        FEE.money = form:Money(L["Fee"])
        FEE.note = form:Note(2)
        FEE.free = form:Check(nil, L["Free"])
        form:Buttons(L["Save"], function()
            local copper, item = FEE.money:GetCopper(), FEE.itemID
            local free = FEE.free:GetChecked()
            C:SetPrefs(function(d)
                if free then d.fees[item] = 0 else d.fees[item] = copper > 0 and copper or nil end
            end)
            win:Hide()
        end)
    end
    local prefs = C:Prefs(IL.Roster.me)
    local own = prefs.fees[r.item]
    FEE.itemID = r.item
    FEE.item:SetText(r.name)
    FEE.money:SetCopper(own and own > 0 and own or 0)
    FEE.free:SetChecked(own == 0)
    FEE.note:SetText(prefs.defaultFee
        and format(L["Leave it empty to use your default fee (%s)."], IL.Util.Money(prefs.defaultFee))
        or L["Leave it empty for no fee."])
    FEE.win:Show()
    FEE.money.boxes[1]:SetFocus()
end

-- My default fee: what every recipe without its own fee costs.
local DEF = {}

function D.defaultFeeForm()
    if not DEF.win then
        local win = UI:FormWindow("IronLedgerCraftDefaultFee", L["My Default Fee"], 420, 160)
        DEF.win = win
        local form = UI:Form(win, 80)
        DEF.money = form:Money(L["Fee"])
        form:Note(2):SetText(L["Charged for every recipe you haven't given its own fee. Leave it empty for no default fee."])
        form:Buttons(L["Save"], function()
            local copper = DEF.money:GetCopper()
            C:SetPrefs(function(d) d.defaultFee = copper > 0 and copper or nil end)
            win:Hide()
        end)
    end
    DEF.money:SetCopper(C:Prefs(IL.Roster.me).defaultFee or 0)
    DEF.win:Show()
    DEF.money.boxes[1]:SetFocus()
end

-- Each profession's icon, by the name the profession window reports. Forever's profession IDs aren't the usual skill
-- lines (SkillUpForever keys by name for the same reason), so the name is the key; the files are the ones Questie uses
-- on Forever. A profession not listed here (another client language) shows no icon.
local PROF_ICONS = {
    Alchemy = "Trade_Alchemy", Blacksmithing = "Trade_BlackSmithing", Cooking = "INV_Misc_Food_15",
    Enchanting = "Trade_Engraving", Engineering = "Trade_Engineering", ["First Aid"] = "Spell_Holy_SealOfSacrifice",
    Fishing = "Trade_Fishing", Herbalism = "Trade_Herbalism", Inscription = "INV_Inscription_Tradeskill01",
    Jewelcrafting = "INV_Misc_Gem_01", Leatherworking = "Trade_LeatherWorking", Mining = "Trade_Mining",
    Skinning = "INV_Misc_Pelt_Wolf_01", Tailoring = "Trade_Tailoring",
}

local function ProfIcon(r)
    local icon = PROF_ICONS[r.prof]
    return icon and ("Interface\\Icons\\" .. icon) or nil
end

-- The overview's online column: up to four names, then how many more.
local function OnlineNames(chars)
    if #chars == 0 then return L["nobody"], unpack(UI.colors.dim) end
    local names = {}
    for i = 1, math.min(#chars, 4) do names[i] = UI.IconName(chars[i]) end
    local text = table.concat(names, "   ")
    if #chars > 4 then text = text .. " " .. UI.Color("dim", format(L["+%d more"], #chars - 4)) end
    return text
end

UI:RegisterPanel({
    id = "professions", group = "economy", title = L["Professions"], order = 61,
    listens = { "recipes", "craftPrefs", "roster" },
    build = function(f)
        D.head = UI:Heading(f, L["Who can craft it?"])
        D.head:SetPoint("TOPLEFT", 4, -4)
        D.defaultBtn = UI:Button(f, L["My Default Fee..."], 140, 22, function() D.defaultFeeForm() end)
        D.defaultBtn:SetPoint("TOPRIGHT", -4, -24)
        UI:Tooltip(D.defaultBtn, L["Charged for every recipe you haven't given its own fee. Click one of your recipes to give it its own fee."])
        D.defaultText = UI:Text(f, "normal", "RIGHT")
        D.defaultText:SetPoint("RIGHT", D.defaultBtn, "LEFT", -10, 0)
        D.search = UI:Edit(f, 240, 22, { placeholder = L["Recipe, Item or Player"], onChange = function(t) D.text = t; D.refresh() end })
        D.search:SetPoint("TOPLEFT", 4, -26)
        D.back = UI:Button(f, L["All Professions"], 130, 22, function()
            D.prof = nil
            D.refresh()
        end)
        D.back:SetPoint("LEFT", D.search, "RIGHT", 8, 0)

        -- Every profession at a glance; a click lists that profession's recipes.
        D.overview = UI:List(f, {
            sortable = true,
            columns = {
                { title = L["Profession"], width = 180, get = function(r) return r.prof end, portrait = ProfIcon },
                { title = L["Crafters"], width = 90, get = function(r) return tostring(r.crafters) end },
                { title = L["Recipes"], width = 90, get = function(r) return tostring(r.recipes) end },
                { title = L["Online Now"], width = 0, get = function(r) return OnlineNames(r.online) end },
            },
            onClick = function(r)
                D.prof = r.prof
                D.refresh()
            end,
        })
        D.overview:SetPoint("TOPLEFT", 4, -54)
        D.overview:SetPoint("BOTTOMRIGHT", -4, 24)
        D.overview.empty:SetText(L["No recipes recorded yet. Each crafter opens their profession windows once, and their recipes show here."])

        D.list = UI:List(f, {
            sortable = true,
            columns = {
                { title = L["Recipe"], width = 260, get = function(r) return r.name end,
                    link = function(r) return r.item > 0 and ("item:" .. r.item) or nil end },
                UI:PlayerColumn(L["Crafter"], 150, function(r) return r.char end),
                { title = L["Profession"], width = 140, get = function(r) return r.prof end, portrait = ProfIcon },
                { title = L["Fee"], width = 0, sort = function(r)
                    if not C:Prefs(r.char).hidden[r.item] then return C:Fee(r.char, r.item) end
                end, get = function(r)
                    if C:Prefs(r.char).hidden[r.item] then return L["not taking orders"], unpack(UI.colors.dim) end
                    local fee = C:Fee(r.char, r.item)
                    return fee and IL.Util.Money(fee) or "", unpack(UI.colors.gold)
                end },
            },
            onClick = function(r)
                if r.item <= 0 then return end
                local items = {}
                if IL.Roster:SameMain(r.char, IL.Roster.me) then
                    local hidden = C:Prefs(IL.Roster.me).hidden[r.item]
                    items[#items + 1] = { text = hidden and L["Take Orders for This Again"] or L["Don't Take Orders for This"], onSelect = function()
                        C:SetPrefs(function(d) d.hidden[r.item] = not hidden or nil end)
                    end }
                    items[#items + 1] = { text = L["Set My Fee..."], onSelect = function() D.feeForm(r) end }
                end
                if IL.Roster:IsOnline(r.char) and not IL.Roster:SameMain(r.char, IL.Roster.me) then
                    items[#items + 1] = { text = format(L["Whisper %s"], IL.Roster:Name(r.char)), onSelect = function()
                        ChatFrameUtil.SendTell(IL.Roster:Get(r.char).name)
                    end }
                end
                if #items > 0 then UI:OpenMenu(D.list, items, 220) end
            end,
        })
        D.list:SetPoint("TOPLEFT", 4, -54)
        D.list:SetPoint("BOTTOMRIGHT", -4, 24)
        D.mine = UI:Text(f, "small")
        D.mine:SetPoint("BOTTOMLEFT", 4, 4)
        D.mine:SetTextColor(unpack(UI.colors.dim))
        D.frame = f
    end,
    refresh = function() D.refresh() end,
})

function D.refresh()
    if not D.frame then return end
    local recipes = D.prof or #strtrim(D.text) >= 2
    D.overview:SetShown(not recipes)
    D.list:SetShown(recipes)
    D.back:SetShown(D.prof ~= nil)
    D.head:SetText(D.prof or L["Who can craft it?"])
    if recipes then
        D.list:SetRows(IL.Professions:Search(D.text, D.prof and 3000, D.prof))
        D.list.empty:SetText(L["Nobody found."])
    else
        D.overview:SetRows(IL.Professions:Overview())
    end
    local default = C:Prefs(IL.Roster.me).defaultFee
    D.defaultText:SetText(format(L["Your default fee: %s"], default and UI.Color("gold", IL.Util.Money(default)) or UI.Color("dim", L["none"])))
    local parts = {}
    for _, p in ipairs(IL.Professions:Of(IL.Roster.me)) do
        parts[#parts + 1] = format("%s %d/%d (%d)", p.prof, p.skill or 0, p.max or 0, p.count)
    end
    D.mine:SetText(#parts > 0 and (L["Recorded for you: "] .. table.concat(parts, ", "))
        or L["Open your profession windows once so the guild can see your recipes."])
end
