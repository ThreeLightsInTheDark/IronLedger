--[[
Rules for rare, legendary and exceptional items (loot policy section 9), published before the item drops. Each
rule keeps its edit history, and an edit made after the item first dropped is flagged, because the policy forbids
changing criteria once an item is available.
]]
local _, IL = ...
local L = IL.L
local Rules = IL:NewModule("ItemRules")

function Rules:OnInit()
    -- id = itemID as text; d = { link, text, classes, minAttendance, history = { { ts, by, text, classes, minAttendance } } }
    -- Each history entry holds the rule as it was saved then.
    IL.Sync:RegisterDataset("itemRules", {
        class = "officer", capability = "lc.configure",
        validate = function(rec)
            return type(rec.d.link) == "string" and type(rec.d.text) == "string" and #rec.d.text <= 800
                and type(rec.d.history) == "table"
        end,
    })
    IL.LootCouncil:RegisterColumn({ id = "rule", title = L["Rule"], order = 50, width = 44, get = function(_, item)
        local rule = Rules:Get(IL.Util.ItemID(item.link))
        if not rule then return "" end
        if Rules:EditedAfterDrop(rule) then return "!", 1, 0.38, 0.38 end
        return "i", unpack(IL.UI:GetAccent())
    end })
end

function Rules:Get(itemID)
    return itemID and IL.Sync:Get("itemRules", tostring(itemID))
end

function Rules:List()
    local list = IL.Sync:Query("itemRules")
    table.sort(list, function(a, b) return a.d.link < b.d.link end)
    return list
end

-- Saves a rule, adding an entry to its history. Saving it unchanged does nothing and counts as done.
function Rules:Save(itemID, link, text, classes, minAttendance)
    local old = Rules:Get(itemID)
    if old and old.d.text == text and old.d.classes == classes and old.d.minAttendance == minAttendance then
        return true
    end
    local history = old and IL.Util.Copy(old.d.history) or {}
    history[#history + 1] = { ts = GetServerTime(), by = IL.Roster.me, text = text, classes = classes,
        minAttendance = minAttendance }
    return IL.Sync:Put("itemRules", tostring(itemID), { link = link, text = text, classes = classes,
        minAttendance = minAttendance, history = history })
end

function Rules:Delete(itemID)
    return IL.Sync:Delete("itemRules", tostring(itemID))
end

-- When the item first dropped: the guild's first recorded drop of it (Modules/RaidLoot.lua), or its first award.
function Rules:FirstDrop(itemID)
    local first = IL.RaidLoot:FirstSeen(itemID)
    IL.Sync:Each("loot", function(rec)
        if rec.d.itemID == itemID and (not first or rec.d.ts < first) then first = rec.d.ts end
    end)
    return first
end

-- The rule's history for display, oldest first: { { ts, by, created, text } }, where text names what that save set
-- (everything for the first one, only what changed for the others).
function Rules:Changes(rule)
    local out, prev = {}, nil
    for _, h in ipairs(rule.d.history) do
        local parts = {}
        if not prev or h.text ~= prev.text then parts[#parts + 1] = format(L["Criteria: %s"], h.text) end
        if not prev or h.classes ~= prev.classes then
            parts[#parts + 1] = format(L["Classes: %s"], h.classes or L["Any"])
        end
        if not prev or h.minAttendance ~= prev.minAttendance then
            parts[#parts + 1] = format(L["Minimum Attendance: %d%%"], h.minAttendance)
        end
        out[#out + 1] = { ts = h.ts, by = h.by, created = prev == nil, text = table.concat(parts, "; ") }
        prev = h
    end
    return out
end

function Rules:EditedAfterDrop(rule)
    local first = Rules:FirstDrop(tonumber(rule.id))
    if not first then return false end
    for _, h in ipairs(rule.d.history) do
        if h.ts > first then return true end
    end
    return false
end
