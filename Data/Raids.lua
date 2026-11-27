-- Raids available on WoW: Forever (opening 2026-12-09) and their attunement requirements. Loot tables are not
-- known yet; the guild's loot table grows from items seen in loot council sessions (Modules/Wishlist.lua).
-- Item and quest IDs marked "check" are the Classic values and need confirming in game (docs/INGAME-CHECKS.md).
local _, IL = ...
local L = IL.L

IL.RAIDS = {
    { key = "barrow", name = L["Barrow Deeps"], size = 10 },
    { key = "hyjal", name = L["Hyjal Summit"], size = 20 },
    { key = "onyxia", name = L["Onyxia's Lair"], size = 40,
        attune = { items = { 16309 } } }, -- Drakefire Amulet (check)
    { key = "other", name = L["Other"], size = 20 },
}

function IL.RaidName(key)
    for _, r in ipairs(IL.RAIDS) do
        if r.key == key then return r.name end
    end
    return key or ""
end
