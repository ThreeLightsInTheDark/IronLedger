-- Loot records, appeals, wishlists, rep rotation and item rules (spec 3.5-3.7).

local function Setup(w)
    local c = w:Guild(5, { names = { "Officer", "Seat", "A", "B", "C" }, ranks = { 1, 2, 2, 2, 2 } })
    local o = c[2]
    local team = o.IL.Teams:Create("Team A", 20)
    for i = 2, 6 do o.IL.Teams:AddMember(team, c[i].member.guid) end
    o.IL.Perm:SetRole(c[3].member.guid, "seat", team, "officer")
    w:Advance(10)
    return c, o, team
end

local function Award(w, o, winner, itemID)
    local id = o.IL.Sync:NewId()
    o.IL.Sync:Put("loot", id, { item = "item:" .. itemID, itemID = itemID, winner = winner, main = winner,
        cat = "major", choice = "major", reason = "test", ts = math.floor(w.now), team = "t" })
    o.IL.Sync:Put("lootVotes", id, { votes = { { a = winner } } })
    w:Advance(10)
    return id
end

test("individual votes reach council and officers only", function(w)
    local c, o = Setup(w)
    local id = Award(w, o, c[4].member.guid, 100)
    truthy(c[2].IL.Sync:Get("lootVotes", id), "officer sees votes")
    truthy(c[3].IL.Sync:Get("lootVotes", id), "seat holder sees votes")
    falsy(c[4].IL.Sync:Get("lootVotes", id), "raider does not")
    truthy(c[4].IL.Sync:Get("loot", id), "raider sees the award")
end)

test("appeals reach officers and replies come back", function(w)
    local c, o = Setup(w)
    local id = Award(w, o, c[4].member.guid, 100)
    truthy(c[5].IL.LootHistory:Appeal(id, "Why not me?"), "appeal")
    w:Advance(5)
    local queue = o.IL.LootHistory:Appeals()
    eq(#queue, 1, "officer queue")
    truthy(o.IL.LootHistory:Reply(queue[1].appeal.id, "Bigger upgrade"), "reply")
    falsy(c[6].IL.LootHistory:Reply(queue[1].appeal.id, "forged"), "member can't reply")
    w:Advance(5)
    eq(c[5].IL.LootHistory:Appeals(id)[1].reply.d.text, "Bigger upgrade", "asker sees reply")
end)

test("wishlists: order, limit, and items added after a session started", function(w)
    local c, o = Setup(w)
    local me = c[4]
    local g = me.member.guid
    me.IL.Wishlist:Add(g, "hyjal", 1, true)
    me.IL.Wishlist:Add(g, "hyjal", 2)
    me.IL.Wishlist:Move(g, "hyjal", 2, -1)
    w:Advance(5)
    eq(o.IL.Wishlist:Entry(g, 2).rank, 1, "moved to first")
    truthy(o.IL.Wishlist:Entry(g, 1).entry.bis, "bis kept")
    o.IL.Settings:Set("wishMax", 2)
    w:Advance(5)
    falsy(me.IL.Wishlist:Add(g, "hyjal", 3), "limit enforced")
    -- The council column marks an item added after the session started.
    o.IL.LootCouncil:Start({ "item:9" }, { teamId = "x", boss = "b", eligible = { g } })
    w:Advance(2)
    me.IL.Wishlist:Remove(g, "hyjal", 1)
    me.IL.Wishlist:Add(g, "hyjal", 9)
    w:Advance(5)
    local col
    for _, def in ipairs(o.IL.LootCouncil.columns) do if def.id == "wish" then col = def end end
    local text = col.get({ guid = g }, { link = "item:9" })
    truthy(text:find("new"), "marked as added during the raid: " .. text)
end)

test("rotation suggests the volunteers who served least recently", function(w)
    local c, o, team = Setup(w)
    for i = 4, 6 do c[i].IL.Rotation:Volunteer(team, true) end
    w:Advance(5)
    for i = 4, 6 do o.IL.Rotation:SetStanding(c[i].member.guid, true) end
    w:Advance(5)
    local first = o.IL.Rotation:Suggest(team)
    eq(#first, 2, "two reps")
    truthy(o.IL.Rotation:Confirm(team, first), "confirm")
    w:Advance(5)
    for _, guid in ipairs(first) do eq(o.IL.Perm:HasRole(guid, "seat", team), true, "rep seated") end
    w:Jump(7 * 86400)
    w:Advance(5)
    local second = o.IL.Rotation:Suggest(team)
    local unused
    for i = 4, 6 do
        local g = c[i].member.guid
        if not o.IL.Util.Contains(first, g) then unused = g end
    end
    eq(second[1], unused, "the volunteer who hasn't served comes first")
    o.IL.Rotation:Confirm(team, second)
    w:Advance(5)
    local seated = 0
    for i = 4, 6 do if o.IL.Perm:HasRole(c[i].member.guid, "seat", team) then seated = seated + 1 end end
    eq(seated, 2, "previous reps unseated")
end)

test("item rules edited after the item dropped are flagged", function(w)
    local c, o = Setup(w)
    o.IL.ItemRules:Save(500, "item:500", "Tanks first", "WARRIOR", 80)
    w:Advance(5)
    falsy(c[4].IL.ItemRules:EditedAfterDrop(c[4].IL.ItemRules:Get(500)), "not flagged before the drop")
    Award(w, o, c[4].member.guid, 500)
    w:Advance(60)
    o.IL.ItemRules:Save(500, "item:500", "Changed my mind", "WARRIOR", 80)
    w:Advance(5)
    truthy(c[4].IL.ItemRules:EditedAfterDrop(c[4].IL.ItemRules:Get(500)), "flagged after the drop")
    eq(#c[4].IL.ItemRules:Get(500).d.history, 2, "history kept")
end)
