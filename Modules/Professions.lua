--[[
Profession directory (spec 3.8). When a character opens one of its own profession windows, its learned recipes are
recorded: recipe IDs and the item each makes, nothing else, to keep sync traffic small. Names are looked up
locally from the game's spell and item data.
]]
local _, IL = ...
local Prof = IL:NewModule("Professions")

function Prof:OnInit()
    -- id = char GUID .. ":" .. profession name; d = { char, prof, skill, max, scanned, list = { [recipeID] = itemID } }
    IL.Sync:RegisterDataset("recipes", {
        class = "member",
        validate = function(rec)
            return type(rec.d.char) == "string" and type(rec.d.prof) == "string" and type(rec.d.list) == "table"
        end,
    })
end

function Prof:Scan()
    if not IL.ready or C_TradeSkillUI.IsTradeSkillLinked() then return end
    local base = C_TradeSkillUI.GetBaseProfessionInfo()
    if not base or not base.professionName or base.professionName == "" then return end
    local list, n = {}, 0
    for _, id in ipairs(C_TradeSkillUI.GetAllRecipeIDs() or {}) do
        local info = C_TradeSkillUI.GetRecipeInfo(id)
        if info and info.learned then
            local ok, schematic = pcall(C_TradeSkillUI.GetRecipeSchematic, id, false)
            list[id] = ok and schematic and schematic.outputItemID or 0
            n = n + 1
        end
    end
    if n == 0 then return end
    local me = IL.Roster.me
    local id = me .. ":" .. base.professionName
    local old = IL.Sync:Get("recipes", id)
    if old and IL.Util.Canon(old.d.list) == IL.Util.Canon(list) and old.d.skill == base.skillLevel then return end
    IL.Sync:Put("recipes", id, { char = me, prof = base.professionName, skill = base.skillLevel,
        max = base.maxSkillLevel, scanned = GetServerTime(), list = list })
end

function Prof:OnGuildReady()
    local queued
    local function Queue()
        if queued then return end
        queued = true
        C_Timer.After(2, function()
            queued = false
            Prof:Scan()
        end)
    end
    IL:On("TRADE_SKILL_SHOW", Queue)
    IL:On("TRADE_SKILL_LIST_UPDATE", Queue)
end

function Prof:RecipeName(recipeID, itemID)
    local name = C_Spell.GetSpellName(recipeID)
    if (not name or name == "") and itemID and itemID > 0 then name = C_Item.GetItemNameByID(itemID) end
    return name or ("#" .. recipeID)
end

-- Characters who can make an item, or (itemID nil) who know a recipe: { { char, recipe, prof } }, online first.
function Prof:Crafters(itemID, recipeID)
    local out = {}
    local item = itemID and itemID > 0 and itemID or nil
    IL.Sync:Each("recipes", function(rec)
        for recipe, out_id in pairs(rec.d.list) do
            if (item and out_id == item) or (not item and recipe == recipeID) then out[#out + 1] = { char = rec.d.char, recipe = recipe, prof = rec.d.prof } end
        end
    end)
    table.sort(out, function(a, b)
        local oa, ob = IL.Roster:IsOnline(a.char), IL.Roster:IsOnline(b.char)
        if oa ~= ob then return oa end
        return IL.Roster:Name(a.char) < IL.Roster:Name(b.char)
    end)
    return out
end

-- A recipe's heading in its profession window: category ID (nil for Other), name and order (Other goes last), and
-- the group over it (Plate Armor over Plate Helmets) when it has one: group key and the category's name inside it.
function Prof:Category(recipeID)
    local id = IL.RecipeCategory[recipeID]
    local c = id and IL.RecipeCategories[id]
    if not c then return nil, IL.L["Other"], math.huge end
    return id, c[1], c[2], c[3], c[4]
end

-- The reagents of one craft: { { item, count, name } }. The name is the game's once the item has loaded, else the
-- shipped one (Forever hides items a player hasn't found), else the item ID.
function Prof:Reagents(recipeID)
    local out, flat = {}, IL.RecipeReagents[recipeID]
    if not flat then return out end
    for i = 1, #flat, 2 do
        local item = flat[i]
        out[#out + 1] = { item = item, count = flat[i + 1],
            name = C_Item.GetItemNameByID(item) or IL.ReagentNames[item] or ("#" .. item) }
    end
    return out
end

-- The directory's recipes, one row per recipe however many know it:
-- { { recipe, item, name, prof, cat, catName, catOrder, group, short, crafters = { char }, online } }, by name. prof limits it to
-- one profession, and then an empty text lists all of its recipes; without prof, text of at least two letters
-- searches every profession. Text matches the recipe's name or a crafter's name (then only that crafter's recipes).
function Prof:Recipes(text, prof)
    text = strlower(strtrim(text or ""))
    local out = {}
    if #text < 2 and not prof then return out end
    if #text < 2 then text = "" end
    local byKey = {}
    IL.Sync:Each("recipes", function(rec)
        if prof and rec.d.prof ~= prof then return end
        local player = text ~= "" and strlower(IL.Roster:Name(rec.d.char)):find(text, 1, true)
        for recipe, itemID in pairs(rec.d.list) do
            local key = rec.d.prof .. ":" .. recipe
            local row = byKey[key]
            if not row then
                local cat, catName, catOrder, group, short = Prof:Category(recipe)
                row = { recipe = recipe, item = itemID, name = Prof:RecipeName(recipe, itemID), prof = rec.d.prof,
                    cat = cat, catName = catName, catOrder = catOrder, group = group, short = short, crafters = {},
                    online = 0 }
                byKey[key] = row
            end
            if text == "" or player or strlower(row.name):find(text, 1, true) then
                row.match = true
            end
            row.crafters[#row.crafters + 1] = rec.d.char
            if IL.Roster:IsOnline(rec.d.char) then row.online = row.online + 1 end
        end
    end)
    for _, row in pairs(byKey) do
        if row.match then
            row.match = nil
            out[#out + 1] = row
        end
    end
    table.sort(out, function(a, b)
        if a.name ~= b.name then return a.name < b.name end
        return a.prof < b.prof
    end)
    return out
end

-- Everyone who knows a recipe of a profession: { { char, skill, max, scanned, online } }, online first, then by name.
function Prof:RecipeCrafters(recipeID, prof)
    local out = {}
    IL.Sync:Each("recipes", function(rec)
        if rec.d.prof == prof and rec.d.list[recipeID] then
            out[#out + 1] = { char = rec.d.char, skill = rec.d.skill, max = rec.d.max, scanned = rec.d.scanned,
                online = IL.Roster:IsOnline(rec.d.char) }
        end
    end)
    table.sort(out, function(a, b)
        if a.online ~= b.online then return a.online end
        return IL.Roster:Name(a.char) < IL.Roster:Name(b.char)
    end)
    return out
end

-- Items the guild can craft whose name matches typed text, for suggestions: { { item, recipe, name, crafters } }
-- (a recipe that makes no item, such as an enchant, has recipe and no item), names that
-- start with the text first, then names that contain it, alphabetical within each, ignoring case. The name is the
-- item's once the game has loaded it, otherwise the recipe's (always available locally), so no item list is needed.
function Prof:Products(text, max)
    text = strlower(strtrim(text or ""))
    local out = {}
    if #text < 2 then return out end
    local byItem = {}
    IL.Sync:Each("recipes", function(rec)
        for recipe, itemID in pairs(rec.d.list) do
            local key = itemID > 0 and itemID or -recipe
            local e = byItem[key]
            if not e then
                if itemID > 0 then
                    e = { item = itemID, name = C_Item.GetItemNameByID(itemID) or Prof:RecipeName(recipe, itemID),
                        chars = {} }
                else
                    e = { recipe = recipe, name = Prof:RecipeName(recipe), chars = {} }
                end
                byItem[key] = e
            end
            e.chars[rec.d.char] = true
        end
    end)
    local starts, contains = {}, {}
    for _, e in pairs(byItem) do
        local at = strlower(e.name):find(text, 1, true)
        if at then
            local row = { item = e.item, recipe = e.recipe, name = e.name, crafters = IL.Util.Count(e.chars) }
            if at == 1 then starts[#starts + 1] = row else contains[#contains + 1] = row end
        end
    end
    local function ByName(a, b) return a.name < b.name end
    table.sort(starts, ByName)
    table.sort(contains, ByName)
    for _, list in ipairs({ starts, contains }) do
        for _, row in ipairs(list) do
            if #out < max then out[#out + 1] = row end
        end
    end
    return out
end

-- The guild's professions: { { prof, crafters, recipes, online = { char } } }, by name. crafters counts characters,
-- recipes the distinct recipes any of them know.
function Prof:Overview()
    local byProf = {}
    IL.Sync:Each("recipes", function(rec)
        local p = byProf[rec.d.prof]
        if not p then
            p = { prof = rec.d.prof, chars = {}, recipes = {} }
            byProf[rec.d.prof] = p
        end
        p.chars[rec.d.char] = true
        for recipe in pairs(rec.d.list) do p.recipes[recipe] = true end
    end)
    local out = {}
    for _, p in pairs(byProf) do
        local online = {}
        for char in pairs(p.chars) do
            if IL.Roster:IsOnline(char) then online[#online + 1] = char end
        end
        table.sort(online, function(a, b) return IL.Roster:Name(a) < IL.Roster:Name(b) end)
        out[#out + 1] = { prof = p.prof, crafters = IL.Util.Count(p.chars), recipes = IL.Util.Count(p.recipes),
            online = online }
    end
    table.sort(out, function(a, b) return a.prof < b.prof end)
    return out
end

-- One character's recipes: { { recipe, item, name, prof } }, by name.
function Prof:CharRecipes(char)
    local out = {}
    IL.Sync:Each("recipes", function(rec)
        if rec.d.char ~= char then return end
        for recipe, itemID in pairs(rec.d.list) do
            out[#out + 1] = { recipe = recipe, item = itemID, name = Prof:RecipeName(recipe, itemID), prof = rec.d.prof }
        end
    end)
    table.sort(out, function(a, b)
        if a.name ~= b.name then return a.name < b.name end
        return a.prof < b.prof
    end)
    return out
end

-- A character's professions: { { prof, skill, max, count, scanned } }.
function Prof:Of(char)
    local out = {}
    IL.Sync:Each("recipes", function(rec)
        if rec.d.char == char then
            out[#out + 1] = { prof = rec.d.prof, skill = rec.d.skill, max = rec.d.max, count = IL.Util.Count(rec.d.list),
                scanned = rec.d.scanned }
        end
    end)
    return out
end
