--[[
Addon messages. Every message is { v = protocol, t = type, p = payload }, serialized with AceSerializer, compressed
with LibDeflate and sent through AceComm (which splits long messages and throttles).

Chat messaging lockdown (boss encounters and other restricted states) blocks addon messages, and incoming payloads
can be secret values. Outgoing messages are queued while locked and sent in order afterwards; secret incoming values
are dropped without being touched.

Comm._transport is the only function that hands text to AceComm. The offline tests replace it with an in-memory bus.
]]
local _, IL = ...
local L = IL.L
local Comm = IL:NewModule("Comm")

local AceComm = LibStub("AceComm-3.0", true)
local AceSerializer = LibStub("AceSerializer-3.0")
local LibDeflate = LibStub("LibDeflate")

local handlers = {}
local queue = {}
local flushQueued = false
local warnedNewer = false

Comm.peers = {} -- guid -> { name, version, lastHeard }: everyone heard from this session
Comm.stats = { sent = 0, received = 0, dropped = 0, queued = 0 }
Comm.logTraffic = false
Comm.prefix = "IronLedger" -- "IronLedgerSbx" in a sandbox (Core/Roster.lua), set in OnInit

function Comm.Locked()
    return C_ChatInfo.InChatMessagingLockdown ~= nil and C_ChatInfo.InChatMessagingLockdown() == true
end

function Comm._transport(text, channel, target, prio)
    Comm:SendCommMessage(Comm.prefix, text, channel, target, prio)
end

function Comm:Handle(msgType, fn)
    handlers[msgType] = fn
end

local function SendNow(item)
    local text, channel, target, prio = item[1], item[2], item[3], item[4]
    if channel == "RAID" and not IsInRaid() then
        if not IsInGroup() then return end
        channel = "PARTY"
    end
    Comm.stats.sent = Comm.stats.sent + 1
    Comm._transport(text, channel, target, prio)
end

local function Flush()
    flushQueued = false
    while queue[1] and not Comm.Locked() do
        SendNow(table.remove(queue, 1))
    end
    if queue[1] and not flushQueued then
        flushQueued = true
        C_Timer.After(2, Flush)
    end
end
Comm.Flush = Flush

-- channel: "GUILD" | "RAID" | "WHISPER" (target = full character name). prio: "ALERT" | "NORMAL" | "BULK".
function Comm:Send(msgType, payload, channel, target, prio)
    if not IL.guild then return end
    local text = LibDeflate:EncodeForWoWAddonChannel(LibDeflate:CompressDeflate(
        AceSerializer:Serialize({ v = IL.PROTOCOL, t = msgType, p = payload })))
    if Comm.logTraffic then IL:Log("comm", "> %s %s %s (%d bytes)", msgType, channel, target or "", #text) end
    local item = { text, channel, target, prio or "NORMAL" }
    if queue[1] or Comm.Locked() then
        queue[#queue + 1] = item
        Comm.stats.queued = Comm.stats.queued + 1
        if not flushQueued then
            flushQueued = true
            C_Timer.After(2, Flush)
        end
        return
    end
    SendNow(item)
end

-- Whispers only go to guild members the roster shows online: a whisper to an offline player prints an error.
function Comm:Whisper(guid, msgType, payload, prio)
    local entry = IL.Roster:Get(guid)
    if not entry or not entry.online or guid == IL.Roster.me then return false end
    Comm:Send(msgType, payload, "WHISPER", entry.name, prio)
    return true
end

function Comm:Guild(msgType, payload, prio)
    Comm:Send(msgType, payload, "GUILD", nil, prio)
end

function Comm:Raid(msgType, payload, prio)
    Comm:Send(msgType, payload, "RAID", nil, prio)
end

-- Messages from senders the roster doesn't know yet (they just joined or logged in and our roster is older),
-- replayed after the next roster scan.
local unknown = {}

local function Drop(reason, sender)
    Comm.stats.dropped = Comm.stats.dropped + 1
    if Comm.logTraffic then IL:Log("comm", "dropped from %s: %s", tostring(sender), reason) end
end

function Comm._Receive(text, channel, sender)
    if issecretvalue and (issecretvalue(text) or issecretvalue(sender)) then return Drop("secret") end
    if not IL.guild then return end
    local entry = IL.Roster:ByName(sender)
    if not entry then
        if #unknown < 100 then
            unknown[#unknown + 1] = { text, channel, sender, GetTime() }
            C_GuildInfo.GuildRoster()
        end
        return Drop("not in roster yet", sender)
    end
    if entry.guid == IL.Roster.me then return end
    entry.online = true
    local decoded = LibDeflate:DecodeForWoWAddonChannel(text)
    local inflated = decoded and LibDeflate:DecompressDeflate(decoded)
    if not inflated then return Drop("undecodable", sender) end
    local ok, msg = AceSerializer:Deserialize(inflated)
    if not ok or type(msg) ~= "table" or type(msg.t) ~= "string" then return Drop("malformed", sender) end
    if msg.v ~= IL.PROTOCOL then
        if type(msg.v) == "number" and msg.v > IL.PROTOCOL and not warnedNewer then
            warnedNewer = true
            IL:Print(L["A guild member is using a newer version of Iron Ledger. Please update."])
        end
        return Drop("protocol " .. tostring(msg.v), sender)
    end
    Comm.stats.received = Comm.stats.received + 1
    local peer = Comm.peers[entry.guid]
    if not peer then
        peer = {}
        Comm.peers[entry.guid] = peer
    end
    peer.name, peer.lastHeard = entry.name, GetTime()
    if Comm.logTraffic then IL:Log("comm", "< %s %s %s", msg.t, channel, entry.name) end
    local fn = handlers[msg.t]
    if fn then fn(type(msg.p) == "table" and msg.p or {}, entry.guid, entry.name, channel) end
end

local function Replay()
    if not unknown[1] then return end
    local list = unknown
    unknown = {}
    for _, m in ipairs(list) do
        if GetTime() - m[4] < 120 and IL.Roster:ByName(m[3]) then Comm._Receive(m[1], m[2], m[3]) end
    end
end

function Comm:OnInit()
    IL:Listen("CHANGED", function(changed) if changed.roster then Replay() end end)
    if IL.sandbox then Comm.prefix = "IronLedgerSbx" end
    if AceComm then
        AceComm:Embed(Comm)
        Comm:RegisterComm(Comm.prefix, function(_, text, channel, sender) Comm._Receive(text, channel, sender) end)
    end
    IL:On("ADDON_RESTRICTION_STATE_CHANGED", Flush)
end
