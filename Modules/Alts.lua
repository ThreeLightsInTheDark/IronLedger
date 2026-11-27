--[[
Alt links (spec 3.1). A link (altLinks, written by alts.verify holders) makes a character an alt of a main; until an
officer confirms, there are only suggestions:
  - claims: a member says "this character is my alt" (altClaims, member records), optionally because both
    characters are on the same WoW account;
  - notes: a guild member's name appears in a character's public note (computed locally, nothing stored).
A claimant can withdraw a claim; an officer can dismiss any suggestion (altDismissed), which hides that alt/main pair
from suggestions for good. Linking the pair by hand still works.
]]
local _, IL = ...
local L = IL.L
local Alts = IL:NewModule("Alts")

IL.Settings:Register("altsAutoConfirmAccount", {
    default = false, type = "boolean", group = L["Alts"], capability = "alts.verify",
    label = L["Confirm same-account alt claims automatically"],
})

function Alts:OnInit()
    -- id = alt GUID; d.main = main GUID
    IL.Sync:RegisterDataset("altLinks", {
        class = "high", capability = "alts.verify",
        validate = function(rec)
            return type(rec.d.main) == "string" and rec.d.main ~= rec.id
        end,
    })
    -- id = alt GUID .. ">" .. claimant short GUID; d = { alt, main, account = true when same account }
    IL.Sync:RegisterDataset("altClaims", {
        class = "member",
        validate = function(rec)
            return type(rec.d.alt) == "string" and type(rec.d.main) == "string" and rec.d.alt ~= rec.d.main
        end,
    })
    -- id = alt GUID .. ">" .. main GUID; d = {}. A suggestion an officer dismissed as a mistake.
    IL.Sync:RegisterDataset("altDismissed", {
        class = "high", capability = "alts.verify",
        validate = function(rec) return type(rec.id) == "string" and rec.id:find(">", 1, true) ~= nil end,
    })
    IL.Export:Register({
        id = "roster", label = L["Roster with Mains and Alts"],
        columns = { "name", "rank", "class", "main", "isAlt", "teams" },
        rows = function()
            local rows = {}
            IL.Roster:Each(function(guid, e)
                local main = IL.Roster:Main(guid)
                local teams = {}
                for _, t in ipairs(IL.Teams:Of(guid)) do teams[#teams + 1] = t.d.name end
                rows[#rows + 1] = { name = e.name, rank = e.rankName, class = e.class,
                    main = IL.Roster:Get(main) and IL.Roster:Get(main).name or "", isAlt = main ~= guid,
                    teams = table.concat(teams, "; ") }
            end)
            table.sort(rows, function(a, b) return a.name < b.name end)
            return rows
        end,
    })
end

function Alts:OnGuildReady()
    IL:Listen("CHANGED", function(changed)
        if changed.altClaims and IL.Settings:Get("altsAutoConfirmAccount") and IL.Perm:Me("alts.verify") then
            Alts:AutoConfirm()
        end
    end)
end

local function Linkable(alt, main)
    return alt ~= main and IL.Roster:Get(alt) ~= nil and IL.Roster:Get(main) ~= nil and not IL.Roster:IsAlt(main)
end

-- A member claims that alt belongs to main.
function Alts:Claim(alt, main, account)
    if not Linkable(alt, main) then return false end
    local id = alt .. ">" .. IL.Util.ShortGuid(IL.Roster.me)
    return IL.Sync:Put("altClaims", id, { alt = alt, main = main, account = account or nil })
end

-- This account's other characters in the same guild, which the member can claim in one step.
function Alts:AccountChars()
    local out = {}
    for guid, char in pairs(IL.db.account.chars) do
        if char.guildKey == IL.guildKey and IL.Roster:Get(guid) then out[#out + 1] = guid end
    end
    table.sort(out, function(a, b) return IL.Roster:Name(a) < IL.Roster:Name(b) end)
    return out
end

-- Claims every other character on this account as an alt of main.
function Alts:ClaimAccount(main)
    local n = 0
    for _, guid in ipairs(Alts:AccountChars()) do
        if guid ~= main and Alts:Claim(guid, main, true) then n = n + 1 end
    end
    return n
end

function Alts:Confirm(alt, main)
    if not Linkable(alt, main) then return false end
    -- Anyone who was main of this alt's own alts moves with it.
    for _, guid in ipairs(IL.Roster:Chars(alt)) do
        if guid ~= alt then IL.Sync:Put("altLinks", guid, { main = main }) end
    end
    return IL.Sync:Put("altLinks", alt, { main = main })
end

function Alts:Unlink(alt)
    return IL.Sync:Delete("altLinks", alt)
end

-- Words in a public note that are guild members' names. Notes have no fixed format ("Alt of Valen",
-- "valen's alt", "<Valen>"), so any member name found counts, the note's owner excepted.
function Alts:NoteMains(guid)
    local entry = IL.Roster:Get(guid)
    if not entry or entry.note == "" then return {} end
    local found, seen = {}, {}
    for word in entry.note:gmatch("[%a\128-\255]+") do
        local lower = strlower(word):gsub("'s$", "")
        if #lower >= 3 and not seen[lower] then
            seen[lower] = true
            IL.Roster:Each(function(other, e)
                if other ~= guid and strlower(e.name) == lower then found[#found + 1] = other end
            end)
        end
    end
    return found
end

-- Pending suggestions for officers: { alt, main, source = "account" | "claim" | "note", by, claim = claim record id }.
function Alts:Suggestions()
    local out, seen = {}, {}
    local function add(alt, main, source, by, claim)
        local key = alt .. ">" .. main
        if seen[key] or not Linkable(alt, main) or IL.Sync:Get("altDismissed", key) then return end
        local link = IL.Sync:Get("altLinks", alt)
        if link and link.d.main == main then return end
        seen[key] = true
        out[#out + 1] = { alt = alt, main = main, source = source, by = by, claim = claim }
    end
    IL.Sync:Each("altClaims", function(rec)
        add(rec.d.alt, rec.d.main, rec.d.account and "account" or "claim", rec.own, rec.id)
    end)
    IL.Roster:Each(function(guid)
        if not IL.Roster:IsAlt(guid) then
            for _, main in ipairs(Alts:NoteMains(guid)) do add(guid, main, "note") end
        end
    end)
    table.sort(out, function(a, b) return IL.Roster:Name(a.alt) < IL.Roster:Name(b.alt) end)
    return out
end

-- Hides a suggestion for good (alts.verify).
function Alts:Dismiss(alt, main)
    return IL.Sync:Put("altDismissed", alt .. ">" .. main, {})
end

-- Whether this character (or another of its main's) made the claim behind a suggestion, so it can withdraw it.
function Alts:CanWithdraw(s)
    return s.claim ~= nil and s.by ~= nil and IL.Roster:SameMain(s.by, IL.Roster.me)
end

function Alts:Withdraw(s)
    return IL.Sync:Delete("altClaims", s.claim)
end

function Alts:AutoConfirm()
    for _, s in ipairs(Alts:Suggestions()) do
        if s.source == "account" and not IL.Sync:Get("altLinks", s.alt) then Alts:Confirm(s.alt, s.main) end
    end
end

-- The public note a linked alt should carry.
function Alts:NoteFor(alt)
    return format("Alt: %s", IL.Roster:Name(IL.Roster:Main(alt)))
end

-- Writes "Alt: <Main>" to the alt's public note (Roster:SetNote: game permission, never in a sandbox).
function Alts:WriteNote(alt)
    return IL.Roster:SetNote(alt, Alts:NoteFor(alt))
end

-- Linked alts whose public note isn't "Alt: <Main>" yet.
function Alts:StaleNotes()
    local out = {}
    IL.Roster:Each(function(guid, entry)
        if IL.Roster:IsAlt(guid) and entry.note ~= Alts:NoteFor(guid) then out[#out + 1] = guid end
    end)
    return out
end
