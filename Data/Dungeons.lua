-- Dungeons on WoW: Forever, for group runs and LFG posts (Modules/Groups.lua): the classic dungeons and the ones
-- Forever added, with level range and group size. A dungeon with wings lists each wing on its own (LBRS and UBRS are
-- different runs). Names, levels and sizes are the Forever client's, as recorded by ForeverDB (foreverdb.net, build
-- 1.60.1.71139). Anything missing can be posted under "Other" with a typed name.
local _, IL = ...
local L = IL.L

IL.DUNGEONS = {
    { key = "rfc", name = L["Ragefire Chasm"], min = 13, max = 18, size = 5 },
    { key = "thanes", name = L["The Hall of Thanes"], min = 13, max = 20, size = 5 },
    { key = "wc", name = L["Wailing Caverns"], min = 15, max = 24, size = 5 },
    { key = "lordaeron", name = L["Ruins of Lordaeron"], min = 15, max = 22, size = 5 },
    { key = "dm", name = L["Deadmines"], min = 17, max = 26, size = 5 },
    { key = "sfk", name = L["Shadowfang Keep"], min = 20, max = 30, size = 5 },
    { key = "bfd", name = L["Blackfathom Deeps"], min = 24, max = 32, size = 5 },
    { key = "stocks", name = L["Stormwind Stockade"], min = 24, max = 32, size = 5 },
    { key = "wetlands", name = L["Excavation Site: Wetlands"], min = 26, max = 33, size = 5 },
    { key = "dalaran", name = L["City of Dalaran"], min = 28, max = 35, size = 5 },
    { key = "gnomer", name = L["Gnomeregan"], min = 29, max = 38, size = 5 },
    { key = "rfk", name = L["Razorfen Kraul"], min = 29, max = 38, size = 5 },
    { key = "smgy", name = L["Scarlet Monastery: Graveyard"], min = 30, max = 38, size = 5 },
    { key = "smlib", name = L["Scarlet Monastery: Library"], min = 33, max = 41, size = 5 },
    { key = "smarm", name = L["Scarlet Monastery: Armory"], min = 36, max = 44, size = 5 },
    { key = "smcath", name = L["Scarlet Monastery: Cathedral"], min = 38, max = 46, size = 5 },
    { key = "rfd", name = L["Razorfen Downs"], min = 37, max = 46, size = 5 },
    { key = "ulda", name = L["Uldaman"], min = 41, max = 51, size = 5 },
    { key = "zf", name = L["Zul'Farrak"], min = 44, max = 54, size = 5 },
    { key = "mara", name = L["Maraudon"], min = 46, max = 55, size = 5 },
    { key = "st", name = L["Sunken Temple"], min = 50, max = 60, size = 5 },
    { key = "brd", name = L["Blackrock Depths"], min = 52, max = 60, size = 5 },
    { key = "dme", name = L["Dire Maul: East"], min = 54, max = 60, size = 5 },
    { key = "dmw", name = L["Dire Maul: West"], min = 56, max = 60, size = 5 },
    { key = "dmn", name = L["Dire Maul: North"], min = 56, max = 60, size = 5 },
    { key = "lbrs", name = L["Lower Blackrock Spire"], min = 55, max = 60, size = 5 },
    { key = "ubrs", name = L["Upper Blackrock Spire"], min = 59, max = 60, size = 10 },
    { key = "scholo", name = L["Scholomance"], min = 58, max = 60, size = 5 },
    { key = "stratlive", name = L["Stratholme: Main Gate"], min = 58, max = 60, size = 5 },
    { key = "stratud", name = L["Stratholme: Service Gate"], min = 58, max = 60, size = 5 },
    { key = "mistmantle", name = L["Manor Mistmantle"], size = 5 },
    { key = "other", name = L["Other"], size = 5 },
}

local byKey = {}
for _, d in ipairs(IL.DUNGEONS) do byKey[d.key] = d end

function IL.Dungeon(key) return byKey[key] end

-- A run's or post's place: the dungeon's name, or for "Other" the name typed with it.
function IL.DungeonName(key, other)
    if key == "other" and other and other ~= "" then return other end
    local d = byKey[key]
    return d and d.name or (other or key or "")
end

-- The dungeon's level range as text ("55-60"), or "" when unknown.
function IL.DungeonLevels(key)
    local d = byKey[key]
    return d and d.min and format("%d-%d", d.min, d.max) or ""
end
