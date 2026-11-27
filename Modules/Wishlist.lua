--[[
Loot wishlists (spec 3.5). Each character keeps a list per raid: items in order of preference, a BiS flag and a
note on each. Open by default: visible to the guild, no approval, never locked, but every item carries the time it
was added, so the council sees additions made after the session started.

What each raid drops (the Known Drops list and the item pickers' first matches) is Modules/RaidLoot.lua.
]]
local _, IL = ...
local L = IL.L
local Wishlist = IL:NewModule("Wishlist")

IL.Settings:Register("wishMax", { default = 10, type = "number", min = 0, max = 50, group = L["Wishlists"],
    capability = "loot.edit", label = L["Items per raid on a wishlist (0 = no limit)"] })

local function ListId(char, raid) return char .. ":" .. raid end

function Wishlist:OnInit()
    -- id = char GUID .. ":" .. raid key; d = { char, raid, items = { { id, bis, note, added } } } in order of preference
    IL.Sync:RegisterDataset("wishlists", {
        class = "member",
        validate = function(rec)
            local d = rec.d
            if type(d.char) ~= "string" or type(d.raid) ~= "string" or type(d.items) ~= "table" then return false end
            local max = IL.Settings:Get("wishMax")
            if max > 0 and #d.items > max then return false end
            for _, it in ipairs(d.items) do
                if type(it.id) ~= "number" or type(it.added) ~= "number" then return false end
            end
            return true
        end,
    })
    -- id = wishlist id .. ":" .. itemID; d = { text }
    IL.Sync:RegisterDataset("wishComments", {
        class = "officer", capability = "loot.edit",
        validate = function(rec) return type(rec.d.text) == "string" and #rec.d.text <= 200 end,
    })
    IL.LootCouncil:RegisterColumn({ id = "wish", title = L["Wishlist"], order = 10, width = 80, get = function(c, item)
        local w = Wishlist:Entry(c.guid, IL.Util.ItemID(item.link))
        if not w then return "-", 0.5, 0.5, 0.5 end
        local text = "#" .. w.rank .. (w.entry.bis and " BiS" or "")
        if w.unverified then text = text .. " ?" end
        local view = IL.LootCouncil:View()
        if view and view.started and w.entry.added > view.started then
            return text .. " |cffff6060" .. L["new"] .. "|r", 1, 0.6, 0.3
        end
        return text, 0.4, 0.85, 1
    end })
    TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tip, data)
        if (tip ~= GameTooltip and tip ~= ItemRefTooltip) or tip:IsForbidden() or not IL.ready then return end
        local itemID = data and data.id
        if issecretvalue(itemID) or not itemID then return end
        local names = Wishlist:Wanters(itemID)
        if #names == 0 then return end
        tip:AddLine(format(L["Iron Ledger wishlists: %s"], table.concat(names, ", ", 1, math.min(#names, 8))
            .. (#names > 8 and format(L[" and %d more"], #names - 8) or "")), 0.78, 0.63, 0.31, true)
    end)
end

function Wishlist:Get(char, raid)
    return IL.Sync:Get("wishlists", ListId(char, raid))
end

function Wishlist:Items(char, raid)
    local rec = Wishlist:Get(char, raid)
    return rec and IL.Util.Copy(rec.d.items) or {}
end

local function Save(char, raid, items)
    return IL.Sync:Put("wishlists", ListId(char, raid), { char = char, raid = raid, items = items })
end

function Wishlist:Add(char, raid, itemID, bis, note)
    local items = Wishlist:Items(char, raid)
    for _, it in ipairs(items) do
        if it.id == itemID then return false end
    end
    local max = IL.Settings:Get("wishMax")
    if max > 0 and #items >= max then return false end
    items[#items + 1] = { id = itemID, bis = bis or nil, note = note, added = GetServerTime() }
    return Save(char, raid, items)
end

function Wishlist:Remove(char, raid, itemID)
    local items = Wishlist:Items(char, raid)
    for i, it in ipairs(items) do
        if it.id == itemID then
            table.remove(items, i)
            return Save(char, raid, items)
        end
    end
    return false
end

-- Moves an item up (delta -1) or down (+1) the list.
function Wishlist:Move(char, raid, itemID, delta)
    local items = Wishlist:Items(char, raid)
    for i, it in ipairs(items) do
        local j = i + delta
        if it.id == itemID and items[j] then
            items[i], items[j] = items[j], items[i]
            return Save(char, raid, items)
        end
    end
    return false
end

function Wishlist:Update(char, raid, itemID, fields)
    local items = Wishlist:Items(char, raid)
    for _, it in ipairs(items) do
        if it.id == itemID then
            for k, v in pairs(fields) do it[k] = v end
            return Save(char, raid, items)
        end
    end
    return false
end

-- A character's wishlist entry for an item, from any raid list: { rank, entry, list, unverified }.
function Wishlist:Entry(char, itemID)
    local found
    IL.Sync:Each("wishlists", function(rec)
        if rec.d.char == char and not found then
            for i, it in ipairs(rec.d.items) do
                if it.id == itemID then
                    found = { rank = i, entry = it, list = rec, unverified = not rec.ver }
                    break
                end
            end
        end
    end)
    return found
end

-- Names of characters with an item on their wishlist, best ranked first.
function Wishlist:Wanters(itemID)
    local rows = {}
    IL.Sync:Each("wishlists", function(rec)
        for i, it in ipairs(rec.d.items) do
            if it.id == itemID then rows[#rows + 1] = { name = IL.Roster:Name(rec.d.char), rank = i, bis = it.bis } end
        end
    end)
    table.sort(rows, function(a, b)
        if a.rank ~= b.rank then return a.rank < b.rank end
        return a.name < b.name
    end)
    local names = {}
    for _, r in ipairs(rows) do names[#names + 1] = r.name .. " #" .. r.rank .. (r.bis and "*" or "") end
    return names
end

function Wishlist:Comment(listId, itemID)
    local rec = IL.Sync:Get("wishComments", listId .. ":" .. itemID)
    return rec and rec.d.text
end

function Wishlist:SetComment(listId, itemID, text)
    if not text or text == "" then return IL.Sync:Delete("wishComments", listId .. ":" .. itemID) end
    return IL.Sync:Put("wishComments", listId .. ":" .. itemID, { text = text })
end

