--[[
The game side of the loot council: master loot detection, the loot window's items, who was present at the kill,
and handing an awarded item over (spec 3.7 steps 1, 2 and 9).

Handing over has two paths, both from a click: straight from the corpse with master loot while the loot window is
open, or from the Master Looter's bags by trade inside the 2-hour trade window. Probes "masterloot" and "trade"
(Core/Debug.lua) check these on Forever.
]]
local _, IL = ...
local L = IL.L
local ML = IL:NewModule("MasterLoot")

local lootSlots = {}  -- link -> slot while the loot window is open
ML.lastKill = nil     -- { boss, ts, present = { guid } }

function ML:IsMasterLooter()
    if not (C_PartyInfo and C_PartyInfo.GetLootMethod and Enum.LootMethod) then return false end
    local method, partyID, raidID = C_PartyInfo.GetLootMethod()
    if method ~= Enum.LootMethod.Masterlooter then return false end
    if raidID then return UnitIsUnit("player", "raid" .. raidID) end
    return partyID == 0
end

-- Items in the open loot window at or above the council quality setting.
function ML:CouncilItems()
    local out = {}
    local minQuality = IL.Settings:Get("lcQuality")
    wipe(lootSlots)
    for slot = 1, GetNumLootItems() do
        local _, _, _, _, quality = GetLootSlotInfo(slot)
        local link = GetLootSlotLink(slot)
        if link and quality and quality >= minQuality then
            out[#out + 1] = link
            lootSlots[link] = lootSlots[link] or {}
            table.insert(lootSlots[link], slot)
        end
    end
    return out
end

-- Raid members present at the last boss kill (or now, if there was no recent kill).
function ML:Present()
    if ML.lastKill and GetServerTime() - ML.lastKill.ts < 900 then return ML.lastKill.present end
    return IL.LootCouncil:RaidGuids()
end

function ML:Boss()
    if ML.lastKill and GetServerTime() - ML.lastKill.ts < 900 then return ML.lastKill.boss end
    return L["Unknown Boss"]
end

-- The team a session at this corpse is for: the current raid's team, else the team with most members in the raid,
-- among the teams this character may host for (any with lc.ml; else those it's the Master Looter of).
function ML:DefaultTeam()
    local me = IL.Roster.me
    local function Hostable(id) return IL.LootCouncil:CanHost(me, id) end
    local event = IL.Schedule and IL.Schedule.Current and IL.Schedule:Current()
    for _, id in ipairs(event and event.d.teams or {}) do
        if Hostable(id) then return id end
    end
    local best, bestCount
    for _, team in ipairs(IL.Teams:List()) do
        if Hostable(team.id) then
            local count = 0
            for _, guid in ipairs(IL.LootCouncil:RaidGuids()) do
                if IL.Teams:IsMember(team.id, guid) then count = count + 1 end
            end
            if not best or count > bestCount then best, bestCount = team.id, count end
        end
    end
    return best
end

function ML:StartFromLoot(teamId)
    local links = ML:CouncilItems()
    teamId = teamId or ML:DefaultTeam()
    if #links == 0 or not IL.LootCouncil:CanHost(IL.Roster.me, teamId) then return false end
    IL.LootCouncil:Start(links, { teamId = teamId, boss = ML:Boss(), eligible = ML:Present() })
    return true
end

---------------------------------------------------------------------------
-- Handing over
---------------------------------------------------------------------------
local function CandidateIndex(slot, guid)
    local name = IL.Roster:Name(guid)
    for i = 1, 40 do
        local candidate = GetMasterLootCandidate(slot, i)
        if candidate == name then return i end
    end
end

-- Called by Council:Award. Gives from the corpse when the loot window still has the item; otherwise the item
-- waits in the trade list.
function ML:Hand(item)
    local slots = lootSlots[item.link]
    if slots and slots[1] and ML.lootOpen then
        for i, slot in ipairs(slots) do
            local index = GetLootSlotLink(slot) == item.link and CandidateIndex(slot, item.winner)
            if index then
                table.remove(slots, i)
                GiveMasterLoot(slot, index)
                IL:Log("lc", "gave %s to %s from the corpse", item.link, IL.Roster:Name(item.winner))
                return "corpse"
            end
        end
    end
    local state = IL.DB:State("MasterLoot")
    state.trades = state.trades or {}
    table.insert(state.trades, { link = item.link, itemID = IL.Util.ItemID(item.link), winner = item.winner,
        lootedAt = (IL.LootCouncil:Session() and IL.LootCouncil:Session().started) or GetServerTime() })
    IL:Changed("trades")
    return "trade"
end

-- Awarded items waiting to be traded, with the seconds left in the 2-hour window (approximate: counted from the
-- session start).
function ML:Trades()
    local state = IL.DB:State("MasterLoot")
    local out, now = {}, GetServerTime()
    for i = #(state.trades or {}), 1, -1 do
        local t = state.trades[i]
        local left = t.lootedAt + 7200 - now
        if left <= 0 then table.remove(state.trades, i) else t.left = left; out[#out + 1] = t end
    end
    return out
end

local function FindInBags(itemID)
    for bag = 0, NUM_BAG_SLOTS do
        for slot = 1, C_Container.GetContainerNumSlots(bag) do
            if C_Container.GetContainerItemID(bag, slot) == itemID then return bag, slot end
        end
    end
end

-- The trade waiting for the current trade partner, if any.
function ML:TradeForPartner()
    local name = UnitName("NPC")
    if not name then return nil end
    for _, t in ipairs(ML:Trades()) do
        if IL.Roster:Name(t.winner) == name then return t end
    end
end

-- From the trade helper's button: puts the item into the first empty trade slot.
function ML:PutInTrade(t)
    local bag, slot = FindInBags(t.itemID)
    if not bag then
        IL:Print(format(L["%s is not in your bags."], t.link))
        return false
    end
    for i = 1, 6 do
        if not GetTradePlayerItemLink(i) then
            C_Container.PickupContainerItem(bag, slot)
            ClickTradeButton(i)
            return true
        end
    end
    return false
end

function ML:OnInit()
    IL:On("LOOT_OPENED", function()
        ML.lootOpen = true
        if ML:IsMasterLooter() and IL.ready and (IL.Perm:Me("lc.ml") or #IL.Teams:Looted(IL.Roster.me) > 0) then
            local items = ML:CouncilItems()
            if #items > 0 then IL:Fire("LC_LOOT_READY", items) end
        end
    end)
    IL:On("LOOT_CLOSED", function()
        ML.lootOpen = false
        IL:Fire("LC_LOOT_CLOSED")
    end)
    IL:On("ENCOUNTER_END", function(_, name, _, _, success)
        if success == 1 and IsInRaid() then
            ML.lastKill = { boss = name, ts = GetServerTime(), present = IL.LootCouncil:RaidGuids() }
        end
    end)
    IL:On("TRADE_SHOW", function()
        if ML:TradeForPartner() then IL:Fire("LC_TRADE", ML:TradeForPartner()) end
    end)
    IL:On("TRADE_CLOSED", function() IL:Fire("LC_TRADE", nil) end)
    IL:On("CHAT_MSG_LOOT", function() IL:Changed("trades") end)

    -- Probe 2: master loot and the candidate list, with a loot window open.
    IL.Debug:RegisterProbe("masterloot", L["Open a boss corpse as Master Looter, then run this."], function(done)
        local method, partyID, raidID = C_PartyInfo.GetLootMethod()
        local details = { method = method, partyID = partyID, raidID = raidID, isML = ML:IsMasterLooter(),
            lootOpen = ML.lootOpen, items = GetNumLootItems(), candidates = {} }
        if ML.lootOpen and GetNumLootItems() > 0 then
            for i = 1, 40 do
                local name = GetMasterLootCandidate(1, i)
                if name then details.candidates[#details.candidates + 1] = name end
            end
        end
        done(details.isML, format(L["master looter %s, %d candidates for slot 1"], tostring(details.isML),
            #details.candidates), details)
    end)
    -- Probe 3: trading an awarded item.
    IL.Debug:RegisterProbe("trade", L["Open a trade with a player, then run this."], function(done)
        local details = { partner = UnitName("NPC"), waiting = #ML:Trades() }
        done(details.partner ~= nil, format(L["trade partner %s, %d items waiting"], tostring(details.partner),
            details.waiting), details)
    end)
end
