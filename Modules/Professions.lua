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

-- Characters who can make an item: { { char, recipe, prof } }, online first.
function Prof:Crafters(itemID)
    local out = {}
    IL.Sync:Each("recipes", function(rec)
        for recipe, out_id in pairs(rec.d.list) do
            if out_id == itemID then out[#out + 1] = { char = rec.d.char, recipe = recipe, prof = rec.d.prof } end
        end
    end)
    table.sort(out, function(a, b)
        local oa, ob = IL.Roster:IsOnline(a.char), IL.Roster:IsOnline(b.char)
        if oa ~= ob then return oa end
        return IL.Roster:Name(a.char) < IL.Roster:Name(b.char)
    end)
    return out
end

-- Search the directory by recipe or item name, or by player name. Returns { { char, prof, recipe, item, name } }.
-- prof limits it to one profession, and then an empty text lists all of that profession's recipes.
function Prof:Search(text, limit, prof)
    text = strlower(strtrim(text or ""))
    local out = {}
    if #text < 2 and not prof then return out end
    if #text < 2 then text = "" end
    IL.Sync:Each("recipes", function(rec)
        if prof and rec.d.prof ~= prof then return end
        local player = strlower(IL.Roster:Name(rec.d.char))
        for recipe, itemID in pairs(rec.d.list) do
            if #out >= (limit or 300) then return end
            local name = Prof:RecipeName(recipe, itemID)
            if text == "" or player:find(text, 1, true) or strlower(name):find(text, 1, true) then
                out[#out + 1] = { char = rec.d.char, prof = rec.d.prof, recipe = recipe, item = itemID, name = name }
            end
        end
    end)
    table.sort(out, function(a, b)
        if a.name ~= b.name then return a.name < b.name end
        return IL.Roster:Name(a.char) < IL.Roster:Name(b.char)
    end)
    return out
end

-- Items the guild can craft whose name matches typed text, for suggestions: { { item, name, crafters } }, names that
-- start with the text first, then names that contain it, alphabetical within each, ignoring case. The name is the
-- item's once the game has loaded it, otherwise the recipe's (always available locally), so no item list is needed.
function Prof:Products(text, max)
    text = strlower(strtrim(text or ""))
    local out = {}
    if #text < 2 then return out end
    local byItem = {}
    IL.Sync:Each("recipes", function(rec)
        for recipe, itemID in pairs(rec.d.list) do
            if itemID > 0 then
                local e = byItem[itemID]
                if not e then
                    e = { item = itemID, name = C_Item.GetItemNameByID(itemID) or Prof:RecipeName(recipe, itemID),
                        chars = {} }
                    byItem[itemID] = e
                end
                e.chars[rec.d.char] = true
            end
        end
    end)
    local starts, contains = {}, {}
    for _, e in pairs(byItem) do
        local at = strlower(e.name):find(text, 1, true)
        if at then
            local row = { item = e.item, name = e.name, crafters = IL.Util.Count(e.chars) }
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
