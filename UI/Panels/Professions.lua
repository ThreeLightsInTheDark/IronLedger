-- The profession directory (spec 3.8), in the Guild Professions group: the Overview page (every profession at a
-- glance) and the Recipes page (one profession's recipes under the game's category headings, one row per recipe,
-- beside the picked recipe's reagents and everyone who can make it). My Crafting is UI/Panels/MyCrafting.lua.
local _, IL = ...
local L = IL.L
local UI = IL.UI
local C = IL.Crafting
local Prof = IL.Professions

-- prof: the profession being listed, or nil for the overview (or, with search text, every profession's matches).
-- cat: the category the dropdown picked (a category ID, "other", or nil for all). sel: the picked recipe's key.
local D = { text = "", collapsed = {}, seen = {}, searchCollapsed = {} }
local LIST_W = 330
local TILE_TOP, TILE_H = 72, 40  -- the reagent tiles: where the first row starts in the detail area, and row height
local OTHER = "other"

---------------------------------------------------------------------------
-- Fees
---------------------------------------------------------------------------
-- Set my fee for one item I can make: its own fee, free, or (empty) my default fee.
local FEE = {}

local function FeeForm(item, name)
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
            local copper, id = FEE.money:GetCopper(), FEE.itemID
            local free = FEE.free:GetChecked()
            C:SetPrefs(function(d)
                if free then d.fees[id] = 0 else d.fees[id] = copper > 0 and copper or nil end
            end)
            win:Hide()
        end)
    end
    local prefs = C:Prefs(IL.Roster.me)
    local own = prefs.fees[item]
    FEE.itemID = item
    FEE.item:SetText(name)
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

local function DefaultFeeForm()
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

-- Whether a crafter takes orders for a recipe (key: Crafting.Key): not with orders switched off, or that recipe hidden.
local function Taking(char, key)
    local prefs = C:Prefs(char)
    return not prefs.off and not prefs.hidden[key]
end

local function RKey(r) return C.Key(r.item, r.recipe) end

---------------------------------------------------------------------------
-- Profession icons
---------------------------------------------------------------------------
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

local function ProfIcon(prof)
    local icon = PROF_ICONS[prof]
    return icon and ("Interface\\Icons\\" .. icon) or nil
end

local function ProfLabel(prof)
    local icon = ProfIcon(prof)
    return (icon and ("|T" .. icon .. ":16:16:0:0:64:64:5:59:5:59|t ") or "") .. prof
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

---------------------------------------------------------------------------
-- Recipe rows
---------------------------------------------------------------------------
local function Key(r) return r.prof .. ":" .. r.recipe end
local function CatKey(r) return r.cat or OTHER end
-- The recipe's top line in its profession: its group ("g:" .. key), or its category when that stands alone. The
-- Category menu lists these.
local function TopKey(r) return r.group and ("g:" .. r.group) or CatKey(r) end

local function ItemLink(item)
    return item and item > 0 and (select(2, C_Item.GetItemInfo(item)) or ("item:" .. item)) or nil
end

-- The recipes the view lists, filtered by the menu's group or category and the online check.
local function Rows()
    local out = {}
    for _, r in ipairs(Prof:Recipes(D.text, D.prof)) do
        if (not D.cat or TopKey(r) == D.cat) and (not D.onlineOnly or r.online > 0) then out[#out + 1] = r end
    end
    return out
end

local function ByRank(a, b)
    if a.rank ~= b.rank then return a.rank < b.rank end
    return a.label < b.label
end

-- A profession's top lines: { { key, label, rank, rows, subs } }, in the game's order (a group goes where its first
-- category does). A group's subs are its categories, { { key, label, rank, rows } }; a lone category has rows.
local function Tops(rows)
    local tops, list = {}, {}
    for _, r in ipairs(rows) do
        local key = TopKey(r)
        local t = tops[key]
        if not t then
            t = { key = key, label = r.group and IL.RecipeGroups[r.group] or r.catName, rank = r.catOrder, rows = {},
                subs = r.group and {} or nil, byCat = {} }
            tops[key] = t
            list[#list + 1] = t
        end
        t.rank = math.min(t.rank, r.catOrder)
        if t.subs then
            local c = t.byCat[CatKey(r)]
            if not c then
                c = { key = CatKey(r), label = r.short or r.catName, rank = r.catOrder, rows = {} }
                t.byCat[c.key] = c
                t.subs[#t.subs + 1] = c
            end
            c.rows[#c.rows + 1] = r
        else
            t.rows[#t.rows + 1] = r
        end
    end
    table.sort(list, ByRank)
    for _, t in ipairs(list) do
        if t.subs then table.sort(t.subs, ByRank) end
    end
    return list
end

-- The rows with their headings. Inside a profession: groups, with their categories as smaller headings, and the
-- categories that stand alone; a top heading starts collapsed the first time it shows. Searching every profession:
-- one heading per profession.
local function Grouped(rows)
    local out = {}
    local function Add(list)
        for _, r in ipairs(list) do out[#out + 1] = r end
    end
    if not D.prof then
        local byProf, profs = {}, {}
        for _, r in ipairs(rows) do
            if not byProf[r.prof] then
                byProf[r.prof] = {}
                profs[#profs + 1] = r.prof
            end
            table.insert(byProf[r.prof], r)
        end
        table.sort(profs)
        for _, prof in ipairs(profs) do
            out[#out + 1] = { libHeader = ProfLabel(prof), libKey = "prof:" .. prof }
            Add(byProf[prof])
        end
        return out
    end
    for _, t in ipairs(Tops(rows)) do
        local key = D.prof .. ":" .. t.key
        if not D.seen[key] then
            D.seen[key] = true
            D.collapsed[key] = true
        end
        out[#out + 1] = { libHeader = t.label, libKey = key }
        if t.subs then
            for _, c in ipairs(t.subs) do
                out[#out + 1] = { libHeader = c.label, libKey = D.prof .. ":" .. c.key, libLevel = 2 }
                Add(c.rows)
            end
        else
            Add(t.rows)
        end
    end
    return out
end

-- What the Category menu offers: the profession's top lines (groups and lone categories).
local function Categories()
    return Tops(Prof:Recipes("", D.prof))
end

local function CategoryName(key)
    local group = type(key) == "string" and key:match("^g:(.+)$")
    if group then return IL.RecipeGroups[group] or group end
    if key == OTHER then return L["Other"] end
    local c = IL.RecipeCategories[key]
    return c and c[1] or L["Other"]
end

---------------------------------------------------------------------------
-- The picked recipe
---------------------------------------------------------------------------
local function CrafterMenu(c)
    local r = D.recipe
    if not r then return end
    local items = {}
    if IL.Roster:SameMain(c.char, IL.Roster.me) then
        local key = RKey(r)
        local hidden = C:Prefs(IL.Roster.me).hidden[key]
        items[#items + 1] = { text = hidden and L["Take Orders for This Again"] or L["Don't Take Orders for This"], onSelect = function()
            C:SetPrefs(function(d) d.hidden[key] = not hidden or nil end)
        end }
        items[#items + 1] = { text = L["Set My Fee..."], onSelect = function() FeeForm(key, r.name) end }
    end
    if c.online and not IL.Roster:SameMain(c.char, IL.Roster.me) then
        items[#items + 1] = { text = format(L["Whisper %s"], IL.Roster:Name(c.char)), onSelect = function()
            ChatFrameUtil.SendTell(IL.Roster:Get(c.char).name)
        end }
    end
    if #items > 0 then UI:OpenMenu(D.crafters, items, 220) end
end

local function BuildDetail(f)
    local X = 4 + LIST_W + 14
    D.hint = UI:Text(f, "normal", "CENTER")
    D.hint:SetPoint("TOPLEFT", X, -140)
    D.hint:SetPoint("RIGHT", -4, 0)
    D.hint:SetWordWrap(true)
    D.hint:SetTextColor(unpack(UI.colors.dim))

    local detail = CreateFrame("Frame", nil, f)
    detail:SetPoint("TOPLEFT", X, -64)
    detail:SetPoint("BOTTOMRIGHT", -4, 4)
    D.detail = detail

    D.slot = UI:ItemSlot(detail, 36)
    D.slot:SetPoint("TOPLEFT", 0, 0)
    D.name = UI:Text(detail, "title")
    D.name:SetPoint("TOPLEFT", D.slot, "TOPRIGHT", 10, -2)
    D.name:SetPoint("RIGHT", detail, "RIGHT", 0, 0)
    D.name:SetWordWrap(false)
    D.where = UI:Text(detail, "small")
    D.where:SetPoint("TOPLEFT", D.name, "BOTTOMLEFT", 0, -4)
    D.where:SetTextColor(unpack(UI.colors.dim))

    D.reagentHead = UI:Heading(detail, L["Reagents for One Craft"])
    D.reagentHead:SetPoint("TOPLEFT", D.slot, "BOTTOMLEFT", 0, -12)
    -- Reagent tiles, two to a row: the item's icon with the count in its corner, and its name.
    D.tiles = {}
    for i = 1, 8 do
        local t = CreateFrame("Frame", nil, detail)
        t:SetHeight(TILE_H)
        t.slot = UI:ItemSlot(t, 32)
        t.slot:SetPoint("LEFT", 0, 0)
        t.name = UI:Text(t, "normal")
        t.name:SetPoint("LEFT", t.slot, "RIGHT", 8, 0)
        t.name:SetPoint("RIGHT", t, "RIGHT", -4, 0)
        t.name:SetWordWrap(false)
        local row, col = math.floor((i - 1) / 2), (i - 1) % 2
        local y = -(TILE_TOP + row * TILE_H)
        if col == 0 then
            t:SetPoint("TOPLEFT", detail, "TOPLEFT", 0, y)
            t:SetPoint("TOPRIGHT", detail, "TOP", -6, y)
        else
            t:SetPoint("TOPLEFT", detail, "TOP", 6, y)
            t:SetPoint("TOPRIGHT", detail, "TOPRIGHT", 0, y)
        end
        D.tiles[i] = t
    end
    D.noReagents = UI:Text(detail, "normal")
    D.noReagents:SetPoint("TOPLEFT", 0, -TILE_TOP - 10)
    D.noReagents:SetTextColor(unpack(UI.colors.dim))
    D.noReagents:SetText(L["No reagents."])

    D.crafterHead = UI:Heading(detail, "")
    D.crafters = UI:List(detail, {
        columns = {
            UI:PlayerColumn(L["Crafter"], 180, function(c) return c.char end, { label = true }),
            { title = L["Skill"], width = 70, sort = function(c) return c.skill end, get = function(c)
                return c.skill and format("%d/%d", c.skill, c.max or 0) or ""
            end },
            { title = L["Fee"], width = 0, get = function(c)
                local r = D.recipe
                if not r then return "" end
                if not Taking(c.char, RKey(r)) then return L["Not Taking Orders"], unpack(UI.colors.dim) end
                local fee = C:Fee(c.char, RKey(r))
                if fee then return IL.Util.Money(fee), unpack(UI.colors.gold) end
                return L["No Fee"], unpack(UI.colors.dim)
            end },
        },
        tooltip = function(tt, c)
            tt:AddLine(UI:PlayerLabel(c.char))
            if c.scanned then tt:AddLine(format(L["Recipes recorded %s"], IL.Time.Ago(c.scanned)), 0.6, 0.6, 0.6) end
            if c.online and not IL.Roster:SameMain(c.char, IL.Roster.me) then
                tt:AddLine(L["Click to whisper."], 0.6, 0.8, 1)
            elseif IL.Roster:SameMain(c.char, IL.Roster.me) then
                tt:AddLine(L["Click to set your fee or stop taking orders for this."], 0.6, 0.8, 1)
            end
        end,
        onClick = CrafterMenu,
    })
    D.crafters:SetPoint("TOPLEFT", D.crafterHead, "BOTTOMLEFT", 0, -8)
    D.crafters:SetPoint("BOTTOMRIGHT", detail, "BOTTOMRIGHT", 0, 28)

    D.request = UI:Button(detail, L["Request This Craft"], 160, 22, function()
        local r = D.recipe
        if r then UI:NewCraftOrder(r.item, r.recipe) end
    end)
    D.request:SetPoint("BOTTOMRIGHT", 0, 0)
    UI:Tooltip(D.request, L["Posts a crafting order the whole guild sees. Any crafter listed here can claim it."])
end

local function ShowRecipe(r)
    D.recipe = r
    D.detail:SetShown(r ~= nil)
    D.hint:SetShown(r == nil)
    if not r then
        D.hint:SetText(D.anyRows and L["Pick a recipe to see its reagents and everyone who can make it."] or "")
        return
    end
    D.slot:SetItem(r.item > 0 and r.item or nil)
    if r.item <= 0 then D.slot.icon:SetTexture(C_Spell.GetSpellTexture(r.recipe)) end
    D.name:SetText(r.name)
    D.where:SetText(r.prof .. "  -  " .. r.catName)
    local reagents = Prof:Reagents(r.recipe)
    for i, t in ipairs(D.tiles) do
        local g = reagents[i]
        t:SetShown(g ~= nil)
        if g then
            t.slot:SetItem(g.item)
            t.slot:SetCount(tostring(g.count))
            t.name:SetText(g.name)
        end
    end
    D.noReagents:SetShown(#reagents == 0)
    local rows = math.max(1, math.ceil(math.min(#reagents, #D.tiles) / 2))
    D.crafterHead:ClearAllPoints()
    D.crafterHead:SetPoint("TOPLEFT", D.detail, "TOPLEFT", 0, -(TILE_TOP + rows * TILE_H + 14))
    local crafters = Prof:RecipeCrafters(r.recipe, r.prof)
    local online = 0
    for _, c in ipairs(crafters) do if c.online then online = online + 1 end end
    D.crafterHead:SetText(format(L["Who Can Make It: %d (%d online)"], #crafters, online))
    D.crafters:SetRows(crafters)
end

---------------------------------------------------------------------------
-- Choosing a profession
---------------------------------------------------------------------------
-- The profession last shown on the Recipes page, kept for the guild on this account (never synced).
local function Saved() return IL.DB:State("professions") end

local function SetProfession(prof)
    D.prof, D.cat, D.sel, D.chosen = prof, nil, nil, true
    Saved().last = prof
    D.text = ""
    if D.search then D.search:SetText("") end
    D.refresh()
end

-- The profession the page opens on before one is chosen: the last one shown if the guild still has it, else this
-- character's first profession, else every profession.
local function StartProfession()
    local known = {}
    for _, p in ipairs(Prof:Overview()) do known[p.prof] = true end
    local last = Saved().last
    if last and known[last] then return last end
    local mine = Prof:Of(IL.Roster.me)
    table.sort(mine, function(a, b) return a.prof < b.prof end)
    return mine[1] and mine[1].prof or nil
end

-- The profession menu: every profession, this character's first, then the guild's others.
local function ProfessionItems()
    local items = { { text = L["All Professions"], checked = D.prof == nil, onSelect = function() SetProfession(nil) end } }
    local mine = {}
    for _, p in ipairs(Prof:Of(IL.Roster.me)) do mine[p.prof] = true end
    local yours, others = {}, {}
    for _, p in ipairs(Prof:Overview()) do
        local item = { text = p.prof .. " " .. UI.Color("dim", format(L["(%d crafters)"], p.crafters)), icon = ProfIcon(p.prof),
            checked = D.prof == p.prof, onSelect = function() SetProfession(p.prof) end }
        table.insert(mine[p.prof] and yours or others, item)
    end
    if #yours > 0 then
        items[#items + 1] = { text = L["Your Professions"], header = true }
        for _, it in ipairs(yours) do items[#items + 1] = it end
        if #others > 0 then items[#items + 1] = { text = L["Other Professions"], header = true } end
    end
    for _, it in ipairs(others) do items[#items + 1] = it end
    return items
end

-- Opens the Recipes page on a profession, and on one of its recipes when recipeID is given (its groups opened so
-- it shows).
function UI:ShowRecipes(prof, recipeID)
    D.prof, D.cat, D.chosen = prof, nil, true
    Saved().last = prof
    D.text = ""
    if D.search then D.search:SetText("") end
    D.sel = recipeID and (prof .. ":" .. recipeID) or nil
    if recipeID then
        local cat, _, _, group = Prof:Category(recipeID)
        local catKey = cat or OTHER
        D.collapsed[prof .. ":" .. (group and ("g:" .. group) or catKey)] = nil
        D.collapsed[prof .. ":" .. catKey] = nil
        D.seen[prof .. ":" .. (group and ("g:" .. group) or catKey)] = true
        D.scrollTo = true
    end
    UI:ShowPanel("recipes")
end

-- The Recipes page for what a crafting order asks for; false when no guild member can make it.
function UI:ShowRecipesForOrder(order)
    local c = Prof:Crafters(order.d.item, order.d.recipe)[1]
    if not c then return false end
    UI:ShowRecipes(c.prof, c.recipe)
    return true
end

-- For My Crafting.
UI.CraftFeeForm, UI.CraftDefaultFeeForm, UI.ProfIcon = FeeForm, DefaultFeeForm, ProfIcon

---------------------------------------------------------------------------
-- Overview page: every profession at a glance
---------------------------------------------------------------------------
local V = {}

UI:RegisterPanel({
    id = "professions", group = "crafting", title = L["Overview"], order = 1,
    listens = { "recipes", "roster" },
    build = function(f)
        local head = UI:Heading(f, L["Who can craft it?"])
        head:SetPoint("TOPLEFT", 4, -4)
        V.list = UI:List(f, {
            sortable = true,
            columns = {
                { title = L["Profession"], width = 180, get = function(r) return r.prof end,
                    portrait = function(r) return ProfIcon(r.prof) end },
                { title = L["Crafters"], width = 90, get = function(r) return tostring(r.crafters) end },
                { title = L["Recipes"], width = 90, get = function(r) return tostring(r.recipes) end },
                { title = L["Online Now"], width = 0, get = function(r) return OnlineNames(r.online) end },
            },
            onClick = function(r) UI:ShowRecipes(r.prof) end,
        })
        V.list:SetPoint("TOPLEFT", 4, -26)
        V.list:SetPoint("BOTTOMRIGHT", -4, 24)
        V.list.empty:SetText(L["No recipes recorded yet. Each crafter opens their profession windows once, and their recipes show here."])
        local hint = UI:Text(f, "small")
        hint:SetPoint("BOTTOMLEFT", 4, 4)
        hint:SetTextColor(unpack(UI.colors.dim))
        hint:SetText(L["Click a profession to see its recipes. To search every profession, open Recipes and pick All Professions."])
        V.frame = f
    end,
    refresh = function()
        if V.frame then V.list:SetRows(Prof:Overview()) end
    end,
})

---------------------------------------------------------------------------
-- Recipes page
---------------------------------------------------------------------------
UI:RegisterPanel({
    id = "recipes", group = "crafting", title = L["Recipes"], order = 2,
    listens = { "recipes", "craftPrefs", "roster" },
    build = function(f)
        -- Top line: which profession, and the online filter.
        D.profDD = UI:Dropdown(f, 240, 22, function()
            return D.prof and ProfLabel(D.prof) or L["All Professions"]
        end, ProfessionItems)
        D.profDD:SetPoint("TOPLEFT", 4, -2)
        D.online = UI:Check(f, L["Someone Online Can Make It"], function(on)
            D.onlineOnly = on or nil
            D.refresh()
        end)
        D.online:SetPoint("LEFT", D.profDD, "RIGHT", 16, 0)
        -- The rule runs under the whole top line.
        local rule = f:CreateTexture(nil, "ARTWORK")
        rule:SetColorTexture(1, 1, 1, 0.12)
        rule:SetHeight(1)
        rule:SetPoint("TOPLEFT", 4, -29)
        rule:SetPoint("TOPRIGHT", -4, -29)

        -- Second line: search and category.
        D.search = UI:Edit(f, 220, 22, { placeholder = L["Recipe, Item or Player"], onChange = function(t)
            D.text = t
            D.refresh()
        end })
        D.search:SetPoint("TOPLEFT", 4, -36)
        D.catDD = UI:Dropdown(f, 190, 22, function()
            return D.cat and CategoryName(D.cat) or L["All Categories"]
        end, function()
            local items = { { text = L["All Categories"], checked = D.cat == nil, onSelect = function()
                D.cat = nil
                D.refresh()
            end } }
            for _, c in ipairs(Categories()) do
                items[#items + 1] = { text = c.label, checked = D.cat == c.key, onSelect = function()
                    D.cat = c.key
                    D.refresh()
                end }
            end
            return items
        end)
        D.catDD:SetPoint("LEFT", D.search, "RIGHT", 8, 0)

        -- The profession's recipes (or every profession's search matches), one row per recipe.
        D.list = UI:List(f, {
            sortable = true,
            selectable = true,
            collapsed = D.collapsed,
            columns = {
                { title = L["Recipe"], width = 0, get = function(r) return r.name end,
                    link = function(r) return ItemLink(r.item) or ("spell:" .. r.recipe) end },
                { title = L["Crafters"], width = 70, sort = function(r) return #r.crafters end, get = function(r)
                    local n = tostring(#r.crafters)
                    if r.online > 0 then return n .. " " .. UI.Color("good", format(L["(%d on)"], r.online)) end
                    return n
                end },
            },
            onClick = function(r)
                D.sel = Key(r)
                ShowRecipe(r)
            end,
        })
        D.list:SetPoint("TOPLEFT", 4, -64)
        D.list:SetPoint("BOTTOMLEFT", 4, 4)
        D.list:SetWidth(LIST_W)
        BuildDetail(f)
        D.frame = f
    end,
    refresh = function() D.refresh() end,
})

function D.refresh()
    if not D.frame then return end
    if not D.chosen then
        D.chosen = true
        D.prof = StartProfession()
    end
    local searching = #strtrim(D.text) >= 2
    D.profDD:Refresh()
    D.catDD:SetShown(D.prof ~= nil)
    D.online:SetChecked(D.onlineOnly and true or false)
    if D.prof then D.catDD:Refresh() end

    local rows = (D.prof or searching) and Rows() or {}
    D.anyRows = #rows > 0
    local picked
    for _, r in ipairs(rows) do
        if Key(r) == D.sel then picked = r end
    end
    D.list.selected = picked
    -- While searching or showing one menu entry, everything starts open (so no match hides in a collapsed group),
    -- and what you collapse then is kept apart from the profession's own state.
    if D.cat or searching then
        if D.list.collapsed == D.collapsed then wipe(D.searchCollapsed) end
        D.list.collapsed = D.searchCollapsed
    else
        D.list.collapsed = D.collapsed
    end
    D.list:SetRows(Grouped(rows))
    if D.scrollTo and picked then
        -- Opened on one recipe: scroll it into view.
        for i, row in ipairs(D.list.view) do
            if row == picked then D.list.offset = math.max(0, i - 3) end
        end
        D.list:Refresh()
    end
    D.scrollTo = nil
    if D.prof then
        D.list.empty:SetText(L["Nothing matches."])
    else
        D.list.empty:SetText(searching and L["Nobody found."] or L["Type at least two letters to search every profession."])
    end
    ShowRecipe(picked)
end
