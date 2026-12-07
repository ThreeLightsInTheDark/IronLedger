-- My Crafting: this character's professions as the guild sees them, whether it takes orders, its default fee, and
-- every recipe it knows with its fee and whether orders are taken for it.
local _, IL = ...
local L = IL.L
local UI = IL.UI
local C = IL.Crafting
local Prof = IL.Professions

local M = { text = "" }

local function Prefs() return C:Prefs(IL.Roster.me) end

local function Key(r) return C.Key(r.item, r.recipe) end

local function RecipeMenu(r)
    local key = Key(r)
    local hidden = Prefs().hidden[key]
    UI:OpenMenu(M.recipes, {
        { text = L["Set My Fee..."], onSelect = function() UI.CraftFeeForm(key, r.name) end },
        { text = hidden and L["Take Orders for This Again"] or L["Don't Take Orders for This"], onSelect = function()
            C:SetPrefs(function(d) d.hidden[key] = not hidden or nil end)
        end },
        { text = L["See Who Else Can Make It"], onSelect = function() UI:ShowRecipes(r.prof, r.recipe) end },
    }, 220)
end

UI:RegisterPanel({
    id = "mycrafting", group = "crafting", title = L["My Crafting"], order = 4,
    listens = { "recipes", "craftPrefs" },
    build = function(f)
        -- Top line: orders on or off, and the default fee.
        M.off = UI:Check(f, L["I'm Not Taking Orders Right Now"], function(on)
            C:SetPrefs(function(d) d.off = on or nil end)
        end)
        M.off:SetPoint("TOPLEFT", 4, -3)
        UI:Tooltip(M.off, L["While this is on, you aren't listed as able to make anything for crafting orders, and you get no notices about new ones."])
        M.defaultBtn = UI:Button(f, L["My Default Fee..."], 140, 22, function() UI.CraftDefaultFeeForm() end)
        M.defaultBtn:SetPoint("TOPRIGHT", -4, -2)
        UI:Tooltip(M.defaultBtn, L["Charged for every recipe you haven't given its own fee. Click a recipe below to give it its own fee."])
        M.defaultText = UI:Text(f, "normal", "RIGHT")
        M.defaultText:SetPoint("RIGHT", M.defaultBtn, "LEFT", -10, 0)
        local rule = f:CreateTexture(nil, "ARTWORK")
        rule:SetColorTexture(1, 1, 1, 0.12)
        rule:SetHeight(1)
        rule:SetPoint("TOPLEFT", 4, -29)
        rule:SetPoint("TOPRIGHT", -4, -29)

        -- This character's professions, as recorded when it last opened each window.
        local profHead = UI:Heading(f, L["My Professions"])
        profHead:SetPoint("TOPLEFT", 4, -38)
        M.profs = UI:List(f, {
            columns = {
                { title = L["Profession"], width = 180, get = function(p) return p.prof end,
                    portrait = function(p) return UI.ProfIcon(p.prof) end },
                { title = L["Skill"], width = 90, get = function(p) return format("%d/%d", p.skill or 0, p.max or 0) end },
                { title = L["Recipes"], width = 90, get = function(p) return tostring(p.count) end },
                { title = L["Recorded"], width = 0, get = function(p)
                    return p.scanned and IL.Time.Ago(p.scanned) or "", unpack(UI.colors.dim)
                end },
            },
        })
        M.profs:SetPoint("TOPLEFT", 4, -60)
        M.profs:SetPoint("RIGHT", -4, 0)
        M.profs:SetHeight(24 + 3 * 20 + 4)
        M.profs.empty:SetText(L["Open your profession windows once so the guild can see your recipes."])

        -- Every recipe it knows, with its fee and order state.
        local recHead = UI:Heading(f, L["My Recipes"])
        recHead:SetPoint("TOPLEFT", M.profs, "BOTTOMLEFT", 0, -12)
        M.search = UI:Edit(f, 220, 22, { placeholder = L["Recipe or Item"], onChange = function(t)
            M.text = t
            M.refresh()
        end })
        M.search:SetPoint("TOPLEFT", recHead, "BOTTOMLEFT", 0, -8)
        M.recipes = UI:List(f, {
            sortable = true,
            columns = {
                { title = L["Recipe"], width = 260, get = function(r) return r.name end,
                    link = function(r) return r.item > 0 and ("item:" .. r.item) or ("spell:" .. r.recipe) end },
                { title = L["Profession"], width = 140, get = function(r) return r.prof end,
                    portrait = function(r) return UI.ProfIcon(r.prof) end },
                { title = L["Fee"], width = 130, sort = function(r) return C:Fee(IL.Roster.me, Key(r)) end,
                    get = function(r)
                        local prefs = Prefs()
                        local own = prefs.fees[Key(r)]
                        if own == 0 then return L["Free"], unpack(UI.colors.good) end
                        if own then return IL.Util.Money(own), unpack(UI.colors.gold) end
                        if prefs.defaultFee then
                            return format(L["Default (%s)"], IL.Util.Money(prefs.defaultFee)), unpack(UI.colors.dim)
                        end
                        return L["No Fee"], unpack(UI.colors.dim)
                    end },
                { title = L["Orders"], width = 0, get = function(r)
                    local prefs = Prefs()
                    if prefs.off then return L["Orders Off"], unpack(UI.colors.warn) end
                    if prefs.hidden[Key(r)] then return L["Not Taking Orders"], unpack(UI.colors.dim) end
                    return L["Taking Orders"], unpack(UI.colors.good)
                end },
            },
            tooltip = function(tt, r)
                tt:AddLine(r.name)
                tt:AddLine(L["Click to set its fee or stop taking orders for it."], 0.6, 0.8, 1)
            end,
            onClick = RecipeMenu,
        })
        M.recipes:SetPoint("TOPLEFT", M.search, "BOTTOMLEFT", 0, -6)
        M.recipes:SetPoint("BOTTOMRIGHT", -4, 24)
        local hint = UI:Text(f, "small")
        hint:SetPoint("BOTTOMLEFT", 4, 4)
        hint:SetTextColor(unpack(UI.colors.dim))
        hint:SetText(L["Fees and hidden recipes are this character's. Your alts set their own."])
        M.frame = f
    end,
    refresh = function() M.refresh() end,
})

function M.refresh()
    if not M.frame then return end
    local prefs = Prefs()
    M.off:SetChecked(prefs.off and true or false)
    M.defaultText:SetText(format(L["Your default fee: %s"], prefs.defaultFee and UI.Color("gold", IL.Util.Money(prefs.defaultFee))
        or UI.Color("dim", L["none"])))
    local profs = Prof:Of(IL.Roster.me)
    table.sort(profs, function(a, b) return a.prof < b.prof end)
    M.profs:SetRows(profs)
    local text = strlower(strtrim(M.text))
    local rows = {}
    for _, r in ipairs(Prof:CharRecipes(IL.Roster.me)) do
        if text == "" or strlower(r.name):find(text, 1, true) then rows[#rows + 1] = r end
    end
    M.recipes:SetRows(rows)
    M.recipes.empty:SetText(text ~= "" and L["Nothing matches."] or L["No recipes recorded for this character yet."])
end
