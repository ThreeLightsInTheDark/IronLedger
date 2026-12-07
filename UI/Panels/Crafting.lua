-- Crafting orders. The profession directory is UI/Panels/Professions.lua.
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
-- ID) or, for a recipe that makes no item (an enchant), the recipe picked from the suggestions; quantity, who supplies
-- the materials, tip and note, posted in one go.
---------------------------------------------------------------------------
local F = {}

-- What the form will order: item ID (nil for a recipe), recipe spell ID (for one that makes no item) and link. The
-- picked suggestion or shift-clicked link, else a typed item ID.
local function FormItem()
    if F.item or F.recipe then return F.item, F.recipe, F.link end
    local text = strtrim(F.itemBox:GetText())
    local id = IL.Util.ItemID(text) or tonumber(text)
    if not id then return nil end
    return id, nil, text:find("|H") and text or (select(2, C_Item.GetItemInfo(id)) or ("item:" .. id))
end

local function FormMatches()
    local id, recipe = FormItem()
    if not (id or recipe) then return 0 end
    return #C:Matches({ d = { item = id, recipe = recipe } })
end

local function RefreshForm()
    local id, recipe = FormItem()
    local n = FormMatches()
    if not (id or recipe) then
        F.info:SetText(L["Type part of the name to pick from what guild crafters can make, or shift-click an item."])
        F.info:SetTextColor(unpack(UI.colors.dim))
    elseif n > 0 then
        F.info:SetText(format(L["%d guild crafter(s) can make it."], n))
        F.info:SetTextColor(unpack(UI.colors.good))
    else
        F.info:SetText(L["No guild crafter has this recipe recorded yet. You can still post it."])
        F.info:SetTextColor(unpack(UI.colors.warn))
    end
    F.post:SetActive(id ~= nil or recipe ~= nil)
    F.mats:Refresh()
end

-- Picks an item to order, or (id nil) a recipe that makes no item.
local function SetItem(id, link, text, recipe)
    F.item, F.recipe, F.link = id, recipe, link
    F.itemBox:SetText(text)
    F.itemBox:SetCursorPosition(0)
    RefreshForm()
end

local function Post()
    local id, recipe, link = FormItem()
    if not (id or recipe) then return end
    local qty = math.max(1, math.min(1000, tonumber(F.qty:GetText()) or 1))
    local tip = F.tip:GetCopper()
    local note = strtrim(F.note:GetText())
    tip, note = tip > 0 and tip or nil, note ~= "" and note or nil
    if F.editing then
        if C:Edit(F.editing, id, recipe, link, qty, F.matsKey, tip, note) then
            F.win:Hide()
        else
            IL:Print(L["That order has been claimed, so it can't be changed now."])
        end
    elseif C:Post(id, recipe, link, qty, F.matsKey, tip, note) then
        IL:Print(format(L["Order posted. %d guild crafter(s) can make it."], FormMatches()))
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
            F.item, F.recipe, F.link = nil, nil, nil
            RefreshForm()
        end
    end)
    UI:Suggest(F.itemBox, function(text)
        local out = {}
        for _, p in ipairs(IL.Professions:Products(text, 8)) do
            out[#out + 1] = { label = p.name .. "  " .. UI.Color("dim", format(L["(%d can make)"], p.crafters)),
                value = p.name, item = p.item, recipe = p.recipe }
        end
        return out
    end, function(m)
        if m.item then
            SetItem(m.item, select(2, C_Item.GetItemInfo(m.item)) or ("item:" .. m.item), m.value)
        else
            SetItem(nil, C_Spell.GetSpellLink(m.recipe) or m.value, m.value, m.recipe)
        end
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
    F.item, F.recipe, F.link, F.matsKey = d.item, d.recipe, d.link, d.mats or "requester"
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

-- The new order form with an item already picked, or (item 0 or nil) a recipe that makes no item, from the
-- profession directory's Request This Craft.
function UI:NewCraftOrder(item, recipe)
    OpenForm(nil)
    if item and item > 0 then
        local link = select(2, C_Item.GetItemInfo(item)) or ("item:" .. item)
        SetItem(item, link, link)
    else
        local link = C_Spell.GetSpellLink(recipe) or IL.Professions:RecipeName(recipe)
        SetItem(nil, link, link, recipe)
    end
end

local function OrderMenu(o)
    local status, items = C:Status(o), {}
    if IL.Professions:Crafters(o.d.item, o.d.recipe)[1] then
        items[#items + 1] = { text = L["See Who Can Make It"], onSelect = function() UI:ShowRecipesForOrder(o) end }
    end
    local mine = IL.Roster:SameMain(o.own, IL.Roster.me)
    local claim = C:Claim(o.id)
    local myClaim = claim and IL.Roster:SameMain(claim.own, IL.Roster.me)
    if status == "open" and C:CanCraft(o) then
        items[#items + 1] = { text = L["Claim This Order"], onSelect = function()
            C:SetClaim(o.id, "claimed", C:Fee(IL.Roster.me, C.OrderKey(o)))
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
    id = "crafting", group = "crafting", title = L["Crafting Orders"], order = 3,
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
    local show = O.show
    O.list:SetRows(C:Orders(function(o)
        local status = C:Status(o)
        if show == "mine" then return IL.Roster:SameMain(o.own, IL.Roster.me) end
        if show == "craft" then return status == "open" and C:CanCraft(o) end
        if show == "open" then return status ~= "cancelled" and status ~= "done" end
        return true
    end))
end
