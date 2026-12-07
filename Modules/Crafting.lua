--[[
Guild crafting orders (spec 3.8). A member posts an order: item (or, for a recipe that makes none, such as an
enchant, the recipe), quantity, who supplies the materials (requester,
crafter or mixed), an optional tip and deadline. Crafters who know the recipe see it and can claim it.

One kind of writer per dataset:
  craftOrders - the requester: the order, and whether they cancelled it or received the item
  craftClaims - the crafter: claimed, crafted, delivered or released (one record per crafter per order)
  craftPrefs  - each crafter: orders off, hidden recipes, posted fees
  craftModeration - officers (craft.moderate): cancel an order
The order's status is derived from all of them.
]]
local _, IL = ...
local L = IL.L
local Crafting = IL:NewModule("Crafting")

Crafting.MATS = { requester = L["I Supply the Materials"], crafter = L["Crafter Supplies the Materials"],
    mixed = L["Mixed"] }
Crafting.STATUS = { open = L["Open"], claimed = L["Claimed"], crafted = L["Crafted"], delivered = L["Delivered"],
    done = L["Received"], cancelled = L["Cancelled"] }

function Crafting:OnInit()
    -- id = new id; d = { item, recipe, link, qty, mats, tip, deadline, note, state = "open" | "cancelled" | "received" }
    -- An order names an item, or a recipe (its spell ID) for one that makes no item; link is the item's or the spell's.
    IL.Sync:RegisterDataset("craftOrders", {
        class = "member", retention = IL.Settings:Get("retentionDays") * 86400,
        validate = function(rec)
            local d = rec.d
            return (type(d.item) == "number" or type(d.recipe) == "number") and type(d.qty) == "number" and d.qty >= 1 and d.qty <= 1000
                and Crafting.MATS[d.mats] ~= nil and (d.tip == nil or type(d.tip) == "number")
                and (d.note == nil or #d.note <= 200)
        end,
    })
    -- id = order id .. ":" .. crafter short GUID; d = { order, status = "claimed" | "crafted" | "delivered" | "released", fee }
    IL.Sync:RegisterDataset("craftClaims", {
        class = "member", retention = IL.Settings:Get("retentionDays") * 86400,
        validate = function(rec)
            return type(rec.d.order) == "string"
                and (rec.d.status == "claimed" or rec.d.status == "crafted" or rec.d.status == "delivered" or rec.d.status == "released")
        end,
    })
    -- id = char GUID; d = { off = true, hidden = { [key] = true }, fees = { [key] = copper }, defaultFee = copper }
    -- key: Crafting.Key (the item ID, or minus the recipe's spell ID for a recipe that makes no item). A recipe's own
    -- fee overrides the default; 0 makes that recipe free.
    IL.Sync:RegisterDataset("craftPrefs", {
        class = "member",
        validate = function(rec) return type(rec.d.hidden) == "table" and type(rec.d.fees) == "table" end,
    })
    -- id = order id; d = { cancelled = true, note }
    IL.Sync:RegisterDataset("craftModeration", {
        class = "officer", capability = "craft.moderate",
        validate = function(rec) return type(rec.d.cancelled) == "boolean" end,
    })
end

---------------------------------------------------------------------------
-- Orders
---------------------------------------------------------------------------
-- What a fee or a hidden recipe is kept under: the item it makes, or minus the recipe's spell ID when it makes none.
function Crafting.Key(itemID, recipeID)
    if itemID and itemID > 0 then return itemID end
    return recipeID and -recipeID or nil
end

function Crafting.OrderKey(order) return Crafting.Key(order.d.item, order.d.recipe) end

-- Posts an order for an item, or (itemID nil) for a recipe that makes no item.
function Crafting:Post(itemID, recipeID, link, qty, mats, tip, note, deadline)
    local id = IL.Sync:NewId()
    local item = itemID and itemID > 0 and itemID or nil
    if IL.Sync:Put("craftOrders", id, { item = item, recipe = not item and recipeID or nil, link = link, qty = qty,
        mats = mats, tip = tip, note = note, deadline = deadline, state = "open" }) then
        return id
    end
end

-- The requester changes an order nobody has claimed yet: what it is for, quantity, materials, tip, note.
function Crafting:Edit(id, itemID, recipeID, link, qty, mats, tip, note)
    local o = IL.Sync:Get("craftOrders", id)
    if not o or Crafting:Status(o) ~= "open" then return false end
    local d = IL.Util.Copy(o.d)
    local item = itemID and itemID > 0 and itemID or nil
    d.item, d.recipe, d.link, d.qty, d.mats, d.tip, d.note = item, not item and recipeID or nil, link, qty, mats, tip, note
    return IL.Sync:Put("craftOrders", id, d)
end

local function SetOrderState(id, state)
    local o = IL.Sync:Get("craftOrders", id)
    if not o then return false end
    local d = IL.Util.Copy(o.d)
    d.state = state
    return IL.Sync:Put("craftOrders", id, d)
end

function Crafting:Cancel(id) return SetOrderState(id, "cancelled") end
function Crafting:Received(id) return SetOrderState(id, "received") end

function Crafting:Moderate(id, note)
    return IL.Sync:Put("craftModeration", id, { cancelled = true, note = note })
end

-- The crafter's active claim on an order (the earliest that isn't released).
function Crafting:Claim(orderId)
    local best
    IL.Sync:Each("craftClaims", function(rec)
        if rec.d.order == orderId and rec.d.status ~= "released" and (not best or rec.ts < best.ts) then best = rec end
    end)
    return best
end

function Crafting:SetClaim(orderId, status, fee)
    local current = Crafting:Claim(orderId)
    if current and not IL.Roster:SameMain(current.own, IL.Roster.me) then return false end
    return IL.Sync:Put("craftClaims", orderId .. ":" .. IL.Util.ShortGuid(IL.Roster.me),
        { order = orderId, status = status, fee = fee })
end

function Crafting:Status(order)
    local mod = IL.Sync:Get("craftModeration", order.id)
    if order.d.state == "cancelled" or (mod and mod.d.cancelled) then return "cancelled" end
    if order.d.state == "received" then return "done" end
    local claim = Crafting:Claim(order.id)
    return claim and claim.d.status or "open"
end

function Crafting:Orders(filter)
    local list = IL.Sync:Query("craftOrders", function(o) return not filter or filter(o) end)
    table.sort(list, function(a, b) return a.ts > b.ts end)
    return list
end

---------------------------------------------------------------------------
-- Crafter preferences and matching
---------------------------------------------------------------------------
function Crafting:Prefs(char)
    local rec = IL.Sync:Get("craftPrefs", char)
    return rec and rec.d or { hidden = {}, fees = {} }
end

function Crafting:SetPrefs(fn)
    local d = IL.Util.Copy(Crafting:Prefs(IL.Roster.me))
    fn(d)
    return IL.Sync:Put("craftPrefs", IL.Roster.me, d)
end

-- The crafter's fee in copper for what key (Crafting.Key) names, or nil for none: the recipe's own fee, else the
-- default fee.
function Crafting:Fee(char, key)
    local prefs = Crafting:Prefs(char)
    local fee = prefs.fees[key]
    if fee == nil then fee = prefs.defaultFee end
    return fee and fee > 0 and fee or nil
end

-- Crafters who know the recipe and take orders for it.
function Crafting:Matches(order)
    local out = {}
    local key = Crafting.OrderKey(order)
    for _, c in ipairs(IL.Professions:Crafters(order.d.item, order.d.recipe)) do
        local prefs = Crafting:Prefs(c.char)
        if not prefs.off and not prefs.hidden[key] and not IL.Util.Contains(out, c.char) then
            out[#out + 1] = c.char
        end
    end
    return out
end

function Crafting:CanCraft(order)
    for _, char in ipairs(Crafting:Matches(order)) do
        if IL.Roster:SameMain(char, IL.Roster.me) then return true end
    end
    return false
end

---------------------------------------------------------------------------
-- Local notices: new orders this character can make, and changes to the player's own orders.
---------------------------------------------------------------------------
function Crafting:OnGuildReady()
    local state = IL.DB:State("Crafting")
    state.seen = state.seen or {}
    local function Check()
        for _, o in ipairs(Crafting:Orders()) do
            local status = Crafting:Status(o)
            local key = o.id .. status
            if not state.seen[key] then
                state.seen[key] = GetServerTime()
                if status == "open" and Crafting:CanCraft(o) and not IL.Roster:SameMain(o.own, IL.Roster.me) then
                    IL:Print(format(L["New crafting order you can make: %dx %s for %s."], o.d.qty, o.d.link or "?", IL.Roster:Name(o.own)))
                elseif IL.Roster:SameMain(o.own, IL.Roster.me) and (status == "claimed" or status == "crafted" or status == "delivered") then
                    IL:Print(format(L["Your order for %s is now: %s."], o.d.link or "?", Crafting.STATUS[status]))
                end
            end
        end
        local cutoff = GetServerTime() - 60 * 86400
        for k, ts in pairs(state.seen) do if ts < cutoff then state.seen[k] = nil end end
    end
    -- The first pass only records what already exists, so logging in doesn't announce old orders.
    for _, o in ipairs(Crafting:Orders()) do state.seen[o.id .. Crafting:Status(o)] = state.seen[o.id .. Crafting:Status(o)] or GetServerTime() end
    IL:Listen("CHANGED", function(changed)
        if changed.craftOrders or changed.craftClaims or changed.craftModeration then Check() end
    end)
end
