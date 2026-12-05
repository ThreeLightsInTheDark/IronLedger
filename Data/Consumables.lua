-- The raid template for consumables (Modules/Consumables.lua, Con:CreateTemplate): a starting set of profiles an
-- officer adds with one click and then edits. One profile per role, and one for everyone.
-- Item IDs are from the addon's item list (Data/Items.lua, Forever data). Nothing here says what stacks with what:
-- each slot accepts any one of its items.
local _, IL = ...
local L = IL.L

-- Each slot: type, name (the type's own name when not given), count ("buff", "stock" or "both"), min, req, items.
IL.CONSUMABLE_TEMPLATE = {
    { name = L["Raid: Everyone"], slots = {
        { type = "potion", name = L["Health Potion"], count = "stock", min = 5, req = true,
            items = { 13446, 18253 } },  -- Major Healing Potion, Major Rejuvenation Potion
    } },
    { name = L["Raid: Tank"], roles = { tank = true }, slots = {
        { type = "flask", req = true, items = { 13510, 13513 } },  -- Titans, Chromatic Resistance
        { type = "elixir", items = { 13452, 13453, 250334, 13445 } },  -- Mongoose, Brute Force, Fortitude, Greater Defense
        { type = "food", req = true, items = { 21023, 18045, 20452, 21151 } },  -- Chimaerok Chops, Tender Wolf Steak, Smoked Desert Dumplings, Rumsey Rum Black Label
        { type = "weapon", req = true, items = { 12404, 12643, 18262, 23122 } },  -- Dense Sharpening Stone, Dense Weightstone, Elemental and Consecrated Sharpening Stone
        { type = "potion", name = L["Stoneshield Potion"], count = "stock", min = 2, items = { 13455 } },
    } },
    { name = L["Raid: Healer"], roles = { healer = true }, slots = {
        { type = "flask", req = true, items = { 13511 } },  -- Distilled Wisdom
        { type = "elixir", items = { 20007, 13447, 9179 } },  -- Mageblood Elixir, Elixir of the Sages, Greater Intellect
        { type = "food", req = true, items = { 13931, 21217, 18254 } },  -- Nightfin Soup, Sagefish Delight, Runn Tum Tuber Surprise
        { type = "weapon", req = true, items = { 20748, 20749 } },  -- Brilliant Mana Oil, Brilliant Wizard Oil
        { type = "potion", name = L["Mana Potion"], count = "stock", min = 5, req = true, items = { 13444 } },  -- Major Mana Potion
    } },
    { name = L["Raid: Damage"], roles = { dps = true }, slots = {
        { type = "flask", req = true, items = { 13512, 13511, 13510 } },  -- Supreme Power, Distilled Wisdom, Titans
        -- Mongoose, Greater Arcane, Shadow Power, Frost Power, Greater Agility, Brute Force, Winterfall Firewater
        { type = "elixir", items = { 13452, 13454, 9264, 17708, 9187, 13453, 12820 } },
        -- Smoked Desert Dumplings, Grilled Squid, Nightfin Soup, Runn Tum Tuber Surprise, Chimaerok Chops
        { type = "food", req = true, items = { 20452, 13928, 13931, 18254, 21023 } },
        -- Brilliant Wizard Oil, Blessed Wizard Oil, Dense Sharpening Stone, Dense Weightstone, Elemental and
        -- Consecrated Sharpening Stone
        { type = "weapon", req = true, items = { 20749, 23123, 12404, 12643, 18262, 23122 } },
    } },
}
