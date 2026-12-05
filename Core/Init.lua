--[[
Iron Ledger - WoW: Forever (Interface 16001)

Namespace, events, internal messages, change notification, modules and the startup sequence.

Startup: ADDON_LOADED opens the saved data and runs each module's OnInit. Once the character's guild and roster are
known, the guild's data is loaded (IL.guild) and GUILD_LOADED fires, which starts messaging and sync. When the guild's
config record says the Guild Master has enabled the addon, each module's OnGuildReady runs. Until then the addon only
listens for that record.
]]
local addonName, IL = ...
_G.IronLedger = IL
IL.VERSION = C_AddOns.GetAddOnMetadata(addonName, "Version") or "dev"

-- The addon message format's version. Copies on different numbers ignore each other's messages, and the older one
-- is told to update. 2: 0.1.0-beta2 (readiness reports carry consumable slots; consumables datasets).
IL.PROTOCOL = 2
IL.MAX_LEVEL = 60  -- the level cap on WoW: Forever

function IL:Print(msg)
    print("|cffc8a050Iron Ledger|r: " .. tostring(msg))
end

---------------------------------------------------------------------------
-- Game events (each handler runs under xpcall so one error never stops the others)
---------------------------------------------------------------------------
local frame = CreateFrame("Frame")
local handlers = {}

function IL:On(event, fn)
    local list = handlers[event]
    if not list then
        list = {}
        handlers[event] = list
        frame:RegisterEvent(event)
    end
    list[#list + 1] = fn
end

frame:SetScript("OnEvent", function(_, event, ...)
    for _, fn in ipairs(handlers[event]) do
        xpcall(fn, geterrorhandler(), ...)
    end
end)

---------------------------------------------------------------------------
-- Internal messages between modules
---------------------------------------------------------------------------
local listeners = {}

function IL:Listen(topic, fn)
    local list = listeners[topic]
    if not list then
        list = {}
        listeners[topic] = list
    end
    list[#list + 1] = fn
end

function IL:Fire(topic, ...)
    local list = listeners[topic]
    if not list then return end
    for i = 1, #list do
        xpcall(list[i], geterrorhandler(), ...)
    end
end

-- Data changes are collected and announced once on the next frame as CHANGED with the set of dataset names, so a
-- burst of sync records redraws a window once.
local dirty, flushQueued = {}, false

local function FlushChanged()
    local changed = dirty
    dirty, flushQueued = {}, false
    IL:Fire("CHANGED", changed)
end

function IL:Changed(dataset)
    dirty[dataset] = true
    if not flushQueued then
        flushQueued = true
        C_Timer.After(0, FlushChanged)
    end
end

---------------------------------------------------------------------------
-- Modules
---------------------------------------------------------------------------
IL.modules = {}

function IL:NewModule(name)
    local module = { name = name }
    IL[name] = module
    IL.modules[#IL.modules + 1] = module
    return module
end

local function CallModules(method)
    for _, module in ipairs(IL.modules) do
        if module[method] then
            xpcall(module[method], geterrorhandler(), module)
        end
    end
end

---------------------------------------------------------------------------
-- Slash commands: /il [command] [args]. Modules add commands to IL.commands.
---------------------------------------------------------------------------
IL.commands = {}
SLASH_IRONLEDGER1 = "/il"
SLASH_IRONLEDGER2 = "/ironledger"
SlashCmdList.IRONLEDGER = function(input)
    local cmd, rest = strtrim(input or ""):match("^(%S*)%s*(.-)$")
    local fn = IL.commands[strlower(cmd)] or IL.commands[""]
    if fn then fn(rest) end
end

---------------------------------------------------------------------------
-- Startup
---------------------------------------------------------------------------
IL.ready = false

function IL:IsSetUp()
    local config = IL.Sync and IL.Sync:Get("config", "guild")
    return config ~= nil and config.ver and config.d.enabled == true
end

-- Runs whenever the config record changes: the first time the guild is set up, modules start.
local function CheckReady()
    if IL.ready or not IL.guild or not IL:IsSetUp() then return end
    IL.ready = true
    CallModules("OnGuildReady")
    IL:Fire("GUILD_READY")
    IL:Changed("ready")
end

IL:On("ADDON_LOADED", function(name)
    if name ~= addonName then return end
    IL.DB:Open()
    -- Sandbox (Core/Roster.lua): read once, so the data store and message prefix stay fixed for the session.
    IL.sandbox = IL.db.account.sandbox
    CallModules("OnInit")
end)

-- Called by Roster once the guild name is known.
function IL:LoadGuild(key)
    if IL.guildKey == key then return end
    IL.guildKey = key
    IL.guild = IL.DB:Guild(key)
    IL:Fire("GUILD_LOADED")
    IL:Changed("ready")
    CheckReady()
end

IL:Listen("CHANGED", function(changed)
    if changed.config then CheckReady() end
end)
