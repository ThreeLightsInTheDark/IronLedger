-- The sandbox test tool (Dev/SandboxFakes.lua): made-up members, filling a raid, and clearing them.

test("made-up members join the sandbox roster, fill a raid, and go away", function(w)
    local c = w:Guild(2, { names = { "Officer", "Raider" }, ranks = { 1, 2 } })
    local gm = c[1]
    local IL = gm.IL
    falsy(IL.Roster.extra and #IL.Roster.extra() > 0, "no made-up members outside a sandbox")
    IL.commands.sandbox("fake 5")
    eq(IL.sandbox, nil, "refused outside a sandbox")
    -- This client only: switch it into a sandbox with itself as Guild Master.
    IL.sandbox = { gm = gm.member.name }
    local before = 0
    IL.Roster:Each(function() before = before + 1 end)
    IL.commands.sandbox("fake 12")
    local after, fakes = 0, IL.sandbox.fakes
    IL.Roster:Each(function() after = after + 1 end)
    eq(#fakes, 12, "twelve made up")
    eq(after, before + 12, "and in the roster")
    local f = IL.Roster:Get(fakes[1].guid)
    truthy(f and f.class and f.rankIndex >= 1, "with a class and a rank below Guild Master")
    for _, x in ipairs(fakes) do
        if not x.online then truthy(IL.Activity:Offline(x.guid) > 0, "an offline one has an offline time") break end
    end
    -- A raid to fill.
    local team = IL.Teams:Create("Team A", 20)
    local start = math.floor(w.now) + 5 * 3600
    local id = IL.Schedule:Save(nil, { title = "Hyjal", raid = "hyjal", teams = { team }, start = start,
        duration = 180, size = 20 })
    IL.commands.sandbox("fake fill")
    local signed = 0
    for _, x in ipairs(fakes) do
        local s = IL.Schedule:Signup(id, x.guid)
        if s then
            signed = signed + 1
            eq(s.own, x.guid, "a signup is owned by its made-up member")
        end
    end
    eq(signed, 12, "every made-up member signed up")
    truthy(#IL.Wishlist:Items(fakes[1].guid, "hyjal") >= 3, "and has a wishlist")
    truthy(#IL.Groups:Posts() >= 1, "LFG posts are up")
    eq(IL.Roster.me, gm.member.guid, "the client is itself again afterwards")
    IL.commands.sandbox("fake clear")
    eq(IL.sandbox.fakes, nil, "cleared")
    eq(IL.Roster:Get(fakes[1].guid), nil, "gone from the roster")
end)
