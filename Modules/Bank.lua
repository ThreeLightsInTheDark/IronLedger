--[[
Bank ledger (spec 3.10): the guild bank's gold, contents and recent log, recorded when a member with bank.edit
opens it; and each bank character's gold, bags and bank, recorded by that character's own client.
]]
local _, IL = ...
local L = IL.L
local Bank = IL:NewModule("Bank")

local function CanWrite(sender)
    return IL.Perm:Has(sender, "bank.edit") or IL.Perm:HasRole(sender, "bankChar")
end

function Bank:OnInit()
    -- id = "guild" or a bank character's GUID; d = { kind, money, items = { [itemID] = count }, ts, log = { text } }
    IL.Sync:RegisterDataset("bank", {
        class = "officer", capability = "bank.edit", canWrite = CanWrite,
        validate = function(rec) return type(rec.d.items) == "table" and type(rec.d.money) == "number" end,
    })
    IL.Export:Register({
        id = "bank", label = L["Bank Contents"], capability = nil,
        columns = { "holder", "itemID", "item", "count" },
        rows = function()
            local rows = {}
            IL.Sync:Each("bank", function(rec)
                local holder = rec.id == "guild" and L["Guild Bank"] or IL.Roster:Name(rec.id)
                for id, count in pairs(rec.d.items) do
                    rows[#rows + 1] = { holder = holder, itemID = id, item = C_Item.GetItemNameByID(id) or "", count = count }
                end
            end)
            table.sort(rows, function(a, b) return a.holder .. a.item < b.holder .. b.item end)
            return rows
        end,
    })
end

local function Add(items, id, count)
    if id then items[id] = (items[id] or 0) + (count or 1) end
end

local function ScanContainer(bag, items)
    for slot = 1, C_Container.GetContainerNumSlots(bag) or 0 do
        local info = C_Container.GetContainerItemInfo(bag, slot)
        if info and info.itemID then Add(items, info.itemID, info.stackCount) end
    end
end

-- A bank character records its bags, and its bank tabs while the bank is open (kept from the last visit otherwise).
function Bank:ScanCharacter(withBank)
    if not IL.Perm:HasRole(IL.Roster.me, "bankChar") then return end
    local old = IL.Sync:Get("bank", IL.Roster.me)
    local bankItems = old and old.d.bankItems or {}
    if withBank then
        bankItems = {}
        local i = 1
        while Enum.BagIndex["CharacterBankTab_" .. i] do
            ScanContainer(Enum.BagIndex["CharacterBankTab_" .. i], bankItems)
            i = i + 1
        end
    end
    local items = IL.Util.Copy(bankItems)
    for bag = 0, NUM_TOTAL_EQUIPPED_BAG_SLOTS do ScanContainer(bag, items) end
    IL.Sync:Put("bank", IL.Roster.me, { kind = "char", money = GetMoney(), items = items, ts = GetServerTime(),
        bankItems = bankItems })
end

-- The guild bank, read while its window is open.
function Bank:ScanGuild()
    if not IL.Perm:Me("bank.edit") then return end
    local items, log = {}, {}
    for tab = 1, GetNumGuildBankTabs() do
        for slot = 1, 98 do
            local link = GetGuildBankItemLink(tab, slot)
            if link then
                local _, count = GetGuildBankItemInfo(tab, slot)
                Add(items, IL.Util.ItemID(link), count)
            end
        end
        for i = GetNumGuildBankTransactions(tab), math.max(1, GetNumGuildBankTransactions(tab) - 9), -1 do
            local kind, name, link, count = GetGuildBankTransaction(tab, i)
            if kind and name then log[#log + 1] = format("%s %s %dx %s", name, kind, count or 1, link or "?") end
        end
    end
    IL.Sync:Put("bank", "guild", { kind = "guild", money = GetGuildBankMoney(), items = items, ts = GetServerTime(),
        log = log })
end

function Bank:OnGuildReady()
    C_Timer.After(10, function() Bank:ScanCharacter(false) end)
    IL:On("BANKFRAME_OPENED", function() C_Timer.After(1, function() Bank:ScanCharacter(true) end) end)
    IL:On("PLAYER_MONEY", function() C_Timer.After(2, function() Bank:ScanCharacter(false) end) end)
    local queued
    IL:On("GUILDBANKFRAME_OPENED", function()
        for tab = 1, GetNumGuildBankTabs() do
            QueryGuildBankTab(tab)
            QueryGuildBankLog(tab)
        end
    end)
    IL:On("GUILDBANKBAGSLOTS_CHANGED", function()
        if queued then return end
        queued = true
        C_Timer.After(2, function()
            queued = false
            Bank:ScanGuild()
        end)
    end)
    -- Probe 9: is there a guild bank, and do its APIs return data?
    IL.Debug:RegisterProbe("guildbank", L["Open the guild bank, then run this."], function(done)
        local tabs = GetNumGuildBankTabs and GetNumGuildBankTabs() or 0
        local money = GetGuildBankMoney and GetGuildBankMoney() or 0
        done(tabs > 0, format(L["%d tabs, %s"], tabs, IL.Util.Money(money)), { tabs = tabs, money = money })
    end)
end

function Bank:Holders()
    local list = IL.Sync:Query("bank")
    table.sort(list, function(a, b)
        if a.id == "guild" then return true end
        if b.id == "guild" then return false end
        return IL.Roster:Name(a.id) < IL.Roster:Name(b.id)
    end)
    return list
end
