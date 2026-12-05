--[[
What the shared UI library (Libs/ThreeLightsLib) needs to know about this addon. Loaded just before the library's files, which build
IL.UI (skins, widgets, lists, forms, dialogs) and IL.Options (the options window) from it. The library is a copy of the
ThreeLightsLib repository, brought in with its sync.sh; change it there, not here.
]]
local _, IL = ...
local L = IL.L

IL.LibHost = {
    -- The addon's folder name: prefixes frame names, finds the library's media, names the EllesmereUI skin.
    name = "IronLedger",
    L = L,
    optionsTitle = L["Iron Ledger Options"],
    -- The saved appearance options (account-wide).
    options = function() return IL.db.account.ui end,
    -- The crest: Iron Ledgers' guild emblem. 
    skin = {
        key = "ironledger", name = L["Iron Ledger"], accent = { 0.95, 0.78, 0.30 },
        window = { bg = { 0.04, 0.06, 0.12, 0.97 }, border = { 0.72, 0.56, 0.20, 1 } },
        panel = { bg = { 0.07, 0.10, 0.19, 0.9 }, border = { 0.20, 0.28, 0.48, 1 } },
        button = { bg = { 0.10, 0.17, 0.38, 1 }, border = { 0.28, 0.38, 0.62, 1 } },
    },
    -- A new install starts on the Forever skin (the game's own art); the guild's skin above is there to choose.
    defaultSkin = "forever",
    -- The version notice (the library's Version.lua): told when another player runs a newer Iron Ledger.
    version = {
        title = L["Iron Ledger"],
        saved = function() return IL.db.account end,
        print = function(text) IL:Print(text) end,
        onChange = function() IL:Changed("version") end,
    },
    -- The main window (UI/Common/Window.lua), for the options' scale slider and window reset.
    applyWindow = function() IL.UI:ApplyWindow() end,
    resetWindow = function() IL.UI:ResetWindow() end,
}
