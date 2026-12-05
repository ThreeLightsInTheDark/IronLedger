--[[
Raid readiness (spec 3.10). Each raider's own client checks itself out of combat: lowest durability, enchants
missing on enchantable gear, and the slots of its consumables profile (Modules/Consumables.lua). It reports when the
raid leader asks, on a ready check, on joining a raid, and a few seconds after its bags change in a raid (using a consumable changes them).
Gear and bags are never inspected from other players; the leader's addon can read the group's buffs, which is all
the game shows of another player (Consumables:ScanRaid).
]]
local _, IL = ...
local L = IL.L
local Ready = IL:NewModule("Readiness")

IL.Settings:Register("lcShowReadiness", { default = false, type = "boolean", group = L["Loot Council"],
    capability = "lc.configure", label = L["Show readiness in the loot council table"] })

-- Slots that normally carry an enchant.
local ENCHANTABLE = { 1, 3, 5, 7, 8, 9, 10, 15, 16 }

Ready.ENCHANTABLE = ENCHANTABLE

-- A list of equipment slot numbers, as a report carries for its enchants.
local function SlotList(t)
    if type(t) ~= "table" or #t > #ENCHANTABLE then return false end
    for _, slot in pairs(t) do
        if not IL.Util.Contains(ENCHANTABLE, slot) then return false end
    end
    return true
end

function Ready:OnInit()
    -- id = char GUID; d = { ts, durability, missingEnchants, consumables = required slots filled, wanted = required
    -- slots, score, profile = profile id, tree, treeName, slots = { [slot key] = { m = minutes left on the buff (0 = no
    -- timer, nil = not on), i = the item involved, n = number carried } }, noEnchant and enchanted = the equipment
    -- slot numbers without and with an enchant }
    IL.Sync:RegisterDataset("readiness", {
        class = "member", retention = 14 * 86400,
        validate = function(rec)
            local d = rec.d
            return type(d.score) == "number" and type(d.ts) == "number" and type(d.slots) == "table"
                and IL.Util.Count(d.slots) <= 4 * IL.Consumables.MAX_SLOTS
                and SlotList(d.noEnchant) and SlotList(d.enchanted)
        end,
    })
    IL.LootCouncil:RegisterColumn({ id = "ready", title = L["Ready"], order = 45, width = 46, get = function(c)
        if not IL.Settings:Get("lcShowReadiness") then return "" end
        local rec = IL.Sync:Get("readiness", c.guid)
        if not rec or GetServerTime() - rec.d.ts > 6 * 3600 then return "-" end
        return rec.d.score .. "%", 0.8, 0.8, 0.8
    end })
end

-- Checks this character. Returns nil in combat or while values are secret.
function Ready:Check()
    if InCombatLockdown() then return nil end
    local lowest = 100
    for slot = 1, 18 do
        local cur, max = GetInventoryItemDurability(slot)
        if cur and max and max > 0 then lowest = math.min(lowest, math.floor(cur * 100 / max)) end
    end
    -- The enchantable slots holding an item, split into those without an enchant and those with one.
    local noEnchant, enchanted = {}, {}
    for _, slot in ipairs(ENCHANTABLE) do
        local link = GetInventoryItemLink("player", slot)
        if link then
            local enchant = link:match("item:%d+:(%d*)")
            local list = (not enchant or enchant == "" or enchant == "0") and noEnchant or enchanted
            list[#list + 1] = slot
        end
    end
    local missing = #noEnchant
    local con = IL.Consumables:CheckSelf()
    if not con then return nil end
    local score = 100
    if lowest < 50 then score = score - 20 elseif lowest < 80 then score = score - 5 end
    score = score - missing * 5
    if con.required > 0 then score = score - math.floor((con.required - con.filled) * 30 / con.required) end
    return { ts = GetServerTime(), durability = lowest, missingEnchants = missing, consumables = con.filled,
        wanted = con.required, score = math.max(0, score), profile = con.profile, tree = con.tree,
        treeName = con.treeName, slots = con.slots, noEnchant = noEnchant, enchanted = enchanted }
end

-- What a report says apart from its time and the minutes ticking down, to tell whether a new one is worth sending.
local function Signature(d)
    local slots = {}
    for key, r in pairs(d.slots) do slots[key] = { r.m ~= nil, r.i or 0, r.n or 0 } end
    return IL.Util.Checksum({ d.durability, d.noEnchant, d.score, d.profile or "", d.tree or 0, slots })
end

local lastSent

-- Checks and reports. With onlyChanges, nothing is sent when the result is what was last reported.
function Ready:Report(onlyChanges)
    local d = Ready:Check()
    if not d then return end
    local sig = Signature(d)
    if onlyChanges and sig == lastSent then return end
    lastSent = sig
    IL.Sync:Put("readiness", IL.Roster.me, d)
end

-- Bags and buffs change in bursts (looting, a round of buffs): one report a few seconds after the last change.
local pending
local function ReportSoon()
    if pending or not IsInRaid() then return end
    pending = true
    C_Timer.After(5, function()
        pending = false
        if IsInRaid() then Ready:Report(true) end
    end)
end

-- The raid leader asks everyone in the raid to report.
function Ready:Request()
    IL.Comm:Raid("READY_REQ", {}, "NORMAL")
    Ready:Report()
end

function Ready:OnGuildReady()
    IL.Comm:Handle("READY_REQ", function(_, sender)
        if IL.LootCouncil:InRaid(sender) then C_Timer.After(math.random() * 3, function() Ready:Report() end) end
    end)
    IL:On("READY_CHECK", function() C_Timer.After(1, function() Ready:Report() end) end)
    IL:On("BAG_UPDATE_DELAYED", ReportSoon)
    IL:On("GROUP_ROSTER_UPDATE", ReportSoon)
    -- Probe 8: can a client read its own durability, enchants and consumables inside a raid, out of combat?
    IL.Debug:RegisterProbe("readiness", L["Inside a raid, out of combat: checks this character's readiness."], function(done)
        local d = Ready:Check()
        done(d ~= nil, d and format(L["score %d, durability %d%%, %d enchants missing, %d of %d consumables"], d.score,
            d.durability, d.missingEnchants, d.consumables, d.wanted) or L["values unavailable (combat or secret)"], d or {})
    end)
end
