-- Small helpers shared by every module.
local _, IL = ...
local Util = {}
IL.Util = Util

local LibDeflate = LibStub("LibDeflate")

function Util.Copy(value)
    if type(value) ~= "table" then return value end
    local out = {}
    for k, v in pairs(value) do out[k] = Util.Copy(v) end
    return out
end

function Util.Count(t)
    local n = 0
    for _ in pairs(t) do n = n + 1 end
    return n
end

-- A deterministic text form of plain data (keys sorted), so equal data gives an equal checksum on every client.
-- AceSerializer can't be used for this because it follows pairs() order.
local function Canon(v, out)
    local kind = type(v)
    if kind == "table" then
        out[#out + 1] = "{"
        local keys = {}
        for k in pairs(v) do keys[#keys + 1] = k end
        table.sort(keys, function(a, b)
            local ta, tb = type(a), type(b)
            if ta ~= tb then return ta < tb end
            return a < b
        end)
        for _, k in ipairs(keys) do
            Canon(k, out)
            out[#out + 1] = "="
            Canon(v[k], out)
            out[#out + 1] = ";"
        end
        out[#out + 1] = "}"
    elseif kind == "string" then
        out[#out + 1] = format("%q", v)
    elseif kind == "number" then
        out[#out + 1] = format("%.10g", v)
    else
        out[#out + 1] = tostring(v)
    end
end

function Util.Canon(v)
    local out = {}
    Canon(v, out)
    return table.concat(out)
end

function Util.Checksum(v)
    return LibDeflate:Adler32(Util.Canon(v))
end

-- The last part of a player GUID ("Player-1234-0ABCDEF0" -> "0ABCDEF0"), used to keep record ids short.
function Util.ShortGuid(guid)
    return guid:match("([^-]+)$") or guid
end

-- A copper amount as "12g 34s 56c", leaving out zero parts.
function Util.Money(copper)
    copper = floor(copper or 0)
    local g, s, c = floor(copper / 10000), floor(copper / 100) % 100, copper % 100
    local parts = {}
    if g > 0 then parts[#parts + 1] = g .. "g" end
    if s > 0 then parts[#parts + 1] = s .. "s" end
    if c > 0 or #parts == 0 then parts[#parts + 1] = c .. "c" end
    return table.concat(parts, " ")
end

function Util.Contains(list, value)
    for _, v in ipairs(list) do
        if v == value then return true end
    end
    return false
end

-- Items: links and ids. Item info may not be cached yet; callers redraw on GET_ITEM_INFO_RECEIVED.
function Util.ItemID(link)
    if type(link) == "number" then return link end
    return tonumber(type(link) == "string" and link:match("item:(%d+)"))
end

function Util.ClassColor(classFile)
    local c = classFile and RAID_CLASS_COLORS and RAID_CLASS_COLORS[classFile]
    return c and c.colorStr or "ffffffff"
end

-- Whether a roll message's name is this character: exactly the game's name for the player, or exactly the full
-- two-word name the guild roster has for them. Never a first name alone, which two characters can share.
local function RollIsMine(name)
    local entry = IL.Roster:Get(IL.Roster.me)
    return name == UnitName("player") or (entry ~= nil and name == entry.name)
end

-- /roll 1-max and call onResult(number) when the game's roll message for it arrives. Must run from a click.
-- Util.RollHeard() is what the last roll's wait heard (for the roll probe).
local rollWaiting, rollHeard
function Util.RollHeard() return rollHeard end
function Util.Roll(max, onResult)
    -- "%s rolls %d (%d-%d)" -> "^(.+) rolls (%d+) %((%d+)%-(%d+)%)$"
    local pattern = "^" .. (RANDOM_ROLL_RESULT or "%s rolls %d (%d-%d)"):gsub("[%(%)%.%-%+%[%]%^%$%*%?]", "%%%0")
        :gsub("%%s", "(.+)"):gsub("%%d", "(%%d+)") .. "$"
    if not Util.rollHooked then
        Util.rollHooked = true
        IL:On("CHAT_MSG_SYSTEM", function(text)
            if not rollWaiting then return end
            local heard = rollWaiting.heard
            if issecretvalue(text) then
                heard[#heard + 1] = "(secret)"
                return
            end
            if #heard < 5 then heard[#heard + 1] = text end
            local name, roll, low, high = text:match(rollWaiting.pattern)
            if name and RollIsMine(name) and tonumber(low) == 1
                and tonumber(high) == rollWaiting.max then
                local fn = rollWaiting.fn
                rollWaiting = nil
                fn(tonumber(roll))
            end
        end)
    end
    rollHeard = {}
    rollWaiting = { pattern = pattern, max = max, fn = onResult, heard = rollHeard }
    RandomRoll(1, max)
end

-- Posts to guild chat. In a sandbox (Core/Roster.lua) the real guild must not see test posts, so the text is only
-- printed here.
function Util.GuildChat(text)
    if IL.sandbox then
        IL:Print(IL.L["Sandbox, not posted to guild chat:"] .. " " .. text)
        return
    end
    local send = C_ChatInfo.SendChatMessage or SendChatMessage
    pcall(send, text, "GUILD")
end
