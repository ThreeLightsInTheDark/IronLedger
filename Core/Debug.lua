--[[
Debug log, self-test and in-game probes.

The log is a capped list in the guild's local state, so it survives reloads and can be read from the saved variables
file. Probes check one unknown game behavior each (docs/INGAME-CHECKS.md): /il probe <name> runs one and stores the
result under state.Debug.probes, where it can be read back from disk.
]]
local _, IL = ...
local L = IL.L
local Debug = IL:NewModule("Debug")

local MAX_LOG = 400
local bootLog = {} -- lines logged before the guild's data is loaded

local function LogTable()
    return IL.guild and IL.DB:State("Debug") or nil
end

function IL:Log(category, fmt, ...)
    local ok, text = pcall(format, fmt, ...)
    local line = { GetServerTime(), category, ok and text or fmt }
    local state = LogTable()
    if not state then
        bootLog[#bootLog + 1] = line
        return
    end
    state.log = state.log or {}
    local log = state.log
    log[#log + 1] = line
    if #log > MAX_LOG then table.remove(log, 1) end
    IL:Changed("log")
end

function Debug:Lines()
    local state = LogTable()
    return state and state.log or bootLog
end

---------------------------------------------------------------------------
-- Probes
---------------------------------------------------------------------------
Debug.probes = {}
Debug.probeOrder = {}

-- fn(done) runs the check and calls done(ok, summary, details) when finished; it may wait for a situation.
function Debug:RegisterProbe(name, description, fn)
    Debug.probes[name] = { name = name, description = description, fn = fn }
    Debug.probeOrder[#Debug.probeOrder + 1] = name
end

function Debug:Results()
    local state = IL.DB:State("Debug")
    state.probes = state.probes or {}
    return state.probes
end

function Debug:RunProbe(name)
    local probe = Debug.probes[name]
    if not probe then
        IL:Print(format(L["Unknown probe. Available: %s"], table.concat(Debug.probeOrder, ", ")))
        return
    end
    IL:Print(format(L["Probe %s: %s"], name, probe.description))
    probe.fn(function(ok, summary, details)
        Debug:Results()[name] = { ts = GetServerTime(), ok = ok, summary = summary, details = details,
            version = IL.VERSION }
        IL:Print(format(L["Probe %s: %s"], name, summary))
        IL:Log("probe", "%s: %s", name, summary)
        IL:Changed("log")
    end)
end

-- Probe 1: messaging lockdown and whether GUILD/RAID addon messages work in the current situation.
Debug:RegisterProbe("lockdown", L["Reports chat lockdown state and sends a test message to guild and group."],
    function(done)
        local details = {
            api = C_ChatInfo.InChatMessagingLockdown ~= nil,
            locked = IL.Comm.Locked(),
            inInstance = select(1, IsInInstance()),
            instanceType = select(2, IsInInstance()),
            inCombat = InCombatLockdown(),
            inRaid = IsInRaid(),
        }
        if C_RestrictedActions and C_RestrictedActions.IsAddOnRestrictionActive and Enum.AddOnRestrictionType then
            details.restrictions = {}
            for name, value in pairs(Enum.AddOnRestrictionType) do
                details.restrictions[name] = C_RestrictedActions.IsAddOnRestrictionActive(value)
            end
        end
        Debug.pings = {}
        IL.Comm:Guild("PING", { t = GetTime() }, "ALERT")
        if IsInGroup() then IL.Comm:Raid("PING", { t = GetTime() }, "ALERT") end
        C_Timer.After(6, function()
            details.pongs = IL.Util.Count(Debug.pings)
            done(true, format(L["lockdown %s, %d replies"], tostring(details.locked), details.pongs), details)
        end)
    end)

---------------------------------------------------------------------------
-- Self-test: ping the guild, report replies and dataset sizes.
---------------------------------------------------------------------------
function Debug:SelfTest()
    Debug.pings = {}
    IL.Comm:Guild("PING", { t = GetTime() }, "ALERT")
    IL:Print(L["Self-test: asking online guild members' addons to answer..."])
    C_Timer.After(5, function()
        local names = {}
        for guid, version in pairs(Debug.pings) do
            names[#names + 1] = IL.Roster:Name(guid) .. " (" .. tostring(version) .. ")"
        end
        table.sort(names)
        IL:Print(format(L["%d replied: %s"], #names, table.concat(names, ", ")))
        local total = 0
        for _, s in ipairs(IL.Sync:Stats()) do total = total + s.count end
        IL:Print(format(L["Records stored: %d. Messages sent %d, received %d, dropped %d, queued %d."], total,
            IL.Comm.stats.sent, IL.Comm.stats.received, IL.Comm.stats.dropped, IL.Comm.stats.queued))
    end)
end

function Debug:OnInit()
    IL.Comm:Handle("PING", function(_, sender, _, channel)
        IL.Comm:Whisper(sender, "PONG", { ver = IL.VERSION, ch = channel }, "ALERT")
    end)
    IL.Comm:Handle("PONG", function(p, sender)
        if Debug.pings then Debug.pings[sender] = p.ver or "?" end
    end)
    IL.commands.debug = function()
        IL.Comm.logTraffic = not IL.Comm.logTraffic
        IL:Print(IL.Comm.logTraffic and L["Message logging on."] or L["Message logging off."])
    end
    IL.commands.selftest = function() Debug:SelfTest() end
    IL.commands.probe = function(name) Debug:RunProbe(strtrim(name or "")) end
    IL:Listen("GUILD_LOADED", function()
        for _, line in ipairs(bootLog) do
            IL:Log(line[2], "%s", line[3])
        end
        wipe(bootLog)
    end)
end
