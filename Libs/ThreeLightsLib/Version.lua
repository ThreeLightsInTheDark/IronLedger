--[[
ThreeLightsLib: the version notice (ns.Version). Players' copies of an addon tell each other their version, and a
player on an older one is told once that a newer version is out, and reminded once at each login until they update.
Nothing is downloaded or changed: it is a notice.

Every addon that carries the library announces only its own version, on one shared addon message prefix, as
"<addon folder name> <version>". Each copy of the library listens for its own addon's name and ignores the rest, so
one addon never checks another's version. It announces to the guild at login and to a group when the player joins
one; a copy that hears an older version than its own answers on the same channel, once in a while, so the older one
learns of the update without waiting for someone newer to log in.

Versions are the .toc's: MAJOR.MINOR.PATCH with an optional pre-release tag ("0.1.0", "0.2.0-beta1", a leading "v"
allowed). A release is newer than its own pre-releases, and pre-releases order by tag (alpha, beta, rc) and then
number. Anything else (a development copy's "dev") is never compared, in either direction, and is not announced.

The host switches it on with a `version` table (ns.LibHost.version):
  saved     function() -> a saved table of the account's (the library keeps `newestSeen` in it)
  print     function(text) for the notice
  title     the addon's name in the notice (default: the .toc's Title)
  onChange  function() run when a newer version is first heard (to redraw a status line); optional
Without it, only ns.Version.Parse and ns.Version.Newer do anything.

ns.Version:Available() is the newer version heard, or nil. ns.Version:Heard(version) takes a version the addon
learned some other way.
]]
local _, ns = ...
local host = ns.LibHost
local L = host.L
local def = host.version

local V = {}
ns.Version = V

local PREFIX = "ThreeLightsVer"   -- shared by every addon that carries the library
local ANSWER_EVERY = 20           -- seconds between this client's answers to older versions
local CURRENT = C_AddOns.GetAddOnMetadata(host.name, "Version")
V.current = CURRENT

-- { major, minor, patch, tag ("" for a release), n } or nil when the text isn't a version.
function V.Parse(text)
    if type(text) ~= "string" or #text > 24 then return nil end
    local major, minor, patch, rest = text:match("^v?(%d+)%.(%d+)%.(%d+)(.*)$")
    if not major then return nil end
    local tag, n = "", 0
    if rest ~= "" then
        tag, n = rest:match("^%-(%a+)(%d*)$")
        if not tag then return nil end
        tag, n = strlower(tag), tonumber(n) or 0
    end
    return { tonumber(major), tonumber(minor), tonumber(patch), tag, n }
end

-- Whether version text a is newer than b. False when either isn't a version.
function V.Newer(a, b)
    local x, y = V.Parse(a), V.Parse(b)
    if not x or not y then return false end
    for i = 1, 3 do
        if x[i] ~= y[i] then return x[i] > y[i] end
    end
    if x[4] ~= y[4] then
        if x[4] == "" or y[4] == "" then return x[4] == "" end  -- a release beats its pre-releases
        return x[4] > y[4]
    end
    return x[5] > y[5]
end

function V:Available() return nil end
function V:Heard() end
if not def then return end

local TITLE = def.title or C_AddOns.GetAddOnMetadata(host.name, "Title") or host.name
local told           -- the version this session's notice named
local lastAnswer     -- GetTime() of this client's last answer
local answerPending  -- an answer is waiting on its delay
local heardSame      -- GetTime() when a copy on this client's version last announced itself
local groupTold      -- announced to the group the player is in now

local function Notify(version)
    told = version
    def.print(format(L["Version %s of %s is out (you have %s). Another player is already using it: please update."],
        version, TITLE, CURRENT))
end

-- The newest version heard that is newer than this client's, or nil.
function V:Available()
    local seen = def.saved().newestSeen
    if seen and V.Newer(seen, CURRENT) then return seen end
end

-- Takes a version another player's copy reported.
function V:Heard(version)
    if not V.Newer(version, CURRENT) then return end
    local saved = def.saved()
    if saved.newestSeen and not V.Newer(version, saved.newestSeen) then return end
    saved.newestSeen = version
    Notify(version)
    if def.onChange then def.onChange() end
end

local function Locked()
    return C_ChatInfo.InChatMessagingLockdown ~= nil and C_ChatInfo.InChatMessagingLockdown() == true
end

local function Announce(channel)
    if not V.Parse(CURRENT) or Locked() then return false end
    C_ChatInfo.SendAddonMessage(PREFIX, host.name .. " " .. CURRENT, channel)
    return true
end

local function GroupChannel() return IsInRaid() and "RAID" or "PARTY" end

-- An older copy announced itself: answer on the same channel after a short random wait, unless this client answered
-- recently. The wait spreads the answers of many newer clients; one answer is enough for everyone listening.
local function Answer(channel)
    local now = GetTime()
    if answerPending or (lastAnswer and now - lastAnswer < ANSWER_EVERY) then return end
    answerPending = true
    C_Timer.After(2 + math.random() * 4, function()
        answerPending = false
        -- Another copy on this version spoke during the wait: that was the answer.
        if heardSame and heardSame > now then return end
        if Announce(channel) then lastAnswer = GetTime() end
    end)
end

local function OnMessage(prefix, text, channel)
    if prefix ~= PREFIX or issecretvalue(text) or issecretvalue(channel) or type(text) ~= "string" then return end
    local name, version = text:match("^(%S+) (%S+)$")
    if name ~= host.name then return end
    if V.Newer(version, CURRENT) then
        V:Heard(version)
    elseif V.Newer(CURRENT, version) then
        if channel == "GUILD" or channel == "RAID" or channel == "PARTY" then Answer(channel) end
    else
        heardSame = GetTime()
    end
end

local frame = CreateFrame("Frame")
frame:RegisterEvent("PLAYER_LOGIN")
frame:RegisterEvent("CHAT_MSG_ADDON")
frame:RegisterEvent("GROUP_ROSTER_UPDATE")
frame:SetScript("OnEvent", function(_, event, ...)
    if event == "CHAT_MSG_ADDON" then return OnMessage(...) end
    if event == "GROUP_ROSTER_UPDATE" then
        -- Once per group: when the player joins one.
        if not IsInGroup() then
            groupTold = false
        elseif not groupTold then
            groupTold = Announce(GroupChannel())
        end
        return
    end
    -- PLAYER_LOGIN. Updated since the notice was stored: forget it.
    local saved = def.saved()
    if not V:Available() then saved.newestSeen = nil end
    C_ChatInfo.RegisterAddonMessagePrefix(PREFIX)
    C_Timer.After(15, function()
        local version = V:Available()
        if version and told ~= version then Notify(version) end
        if IsInGuild() then Announce("GUILD") end
    end)
end)
