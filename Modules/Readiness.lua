--[[
Raid readiness (spec 3.10). Each raider's own client checks itself out of combat: lowest durability, enchants
missing on enchantable gear, number of helpful buffs, and how many of the guild's listed consumables it carries.
It reports when the raid leader asks (or on a ready check). Nothing is inspected from other players.
]]
local _, IL = ...
local L = IL.L
local Ready = IL:NewModule("Readiness")

local G = L["Readiness"]
IL.Settings:Register("readyItems", { default = "", type = "string", group = G, capability = "schedule.edit",
    label = L["Consumable item IDs raiders should carry (comma separated)"] })
IL.Settings:Register("lcShowReadiness", { default = false, type = "boolean", group = L["Loot Council"],
    capability = "lc.configure", label = L["Show readiness in the loot council table"] })

-- Slots that normally carry an enchant.
local ENCHANTABLE = { 1, 3, 5, 7, 8, 9, 10, 15, 16 }

function Ready:OnInit()
    -- id = char GUID; d = { ts, durability, missingEnchants, buffs, consumables, wanted, score }
    IL.Sync:RegisterDataset("readiness", {
        class = "member",
        validate = function(rec) return type(rec.d.score) == "number" end,
    })
    IL.LootCouncil:RegisterColumn({ id = "ready", title = L["Ready"], order = 45, width = 46, get = function(c)
        if not IL.Settings:Get("lcShowReadiness") then return "" end
        local rec = IL.Sync:Get("readiness", c.guid)
        if not rec or GetServerTime() - rec.d.ts > 6 * 3600 then return "-" end
        return rec.d.score .. "%", 0.8, 0.8, 0.8
    end })
end

local function WantedItems()
    local out = {}
    for id in IL.Settings:Get("readyItems"):gmatch("%d+") do out[#out + 1] = tonumber(id) end
    return out
end

-- Checks this character. Returns nil in combat or while values are secret.
function Ready:Check()
    if InCombatLockdown() then return nil end
    local lowest = 100
    for slot = 1, 18 do
        local cur, max = GetInventoryItemDurability(slot)
        if cur and max and max > 0 then lowest = math.min(lowest, math.floor(cur * 100 / max)) end
    end
    local missing = 0
    for _, slot in ipairs(ENCHANTABLE) do
        local link = GetInventoryItemLink("player", slot)
        if link then
            local enchant = link:match("item:%d+:(%d*)")
            if not enchant or enchant == "" or enchant == "0" then missing = missing + 1 end
        end
    end
    local buffs = 0
    for i = 1, 40 do
        local aura = C_UnitAuras.GetAuraDataByIndex("player", i, "HELPFUL")
        if not aura then break end
        if issecretvalue(aura) then return nil end
        buffs = buffs + 1
    end
    local wanted, have = WantedItems(), 0
    for _, id in ipairs(wanted) do
        if C_Item.GetItemCount(id) > 0 then have = have + 1 end
    end
    local score = 100
    if lowest < 50 then score = score - 20 elseif lowest < 80 then score = score - 5 end
    score = score - missing * 5
    if #wanted > 0 then score = score - math.floor((#wanted - have) * 30 / #wanted) end
    return { ts = GetServerTime(), durability = lowest, missingEnchants = missing, buffs = buffs,
        consumables = have, wanted = #wanted, score = math.max(0, score) }
end

function Ready:Report()
    local d = Ready:Check()
    if d then IL.Sync:Put("readiness", IL.Roster.me, d) end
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
    -- Probe 8: can a client read its own durability, enchants and buffs inside a raid, out of combat?
    IL.Debug:RegisterProbe("readiness", L["Inside a raid, out of combat: checks this character's readiness."], function(done)
        local d = Ready:Check()
        done(d ~= nil, d and format(L["score %d, durability %d%%, %d enchants missing, %d buffs"], d.score, d.durability,
            d.missingEnchants, d.buffs) or L["values unavailable (combat or secret)"], d or {})
    end)
end
