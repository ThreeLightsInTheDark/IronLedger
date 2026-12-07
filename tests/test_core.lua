-- Startup, guild setup, sync convergence and the trust rules (docs/BUILD-PLAN.md section 4.2).

test("a guild that isn't set up stays idle until the Guild Master enables it", function(w)
    local gm = w:AddClient("Kaelith", { rank = 0 })
    local m = w:AddClient("Member1")
    w:Advance(10)
    falsy(gm.IL.ready, "gm ready before enable")
    falsy(m.IL.ready, "member ready before enable")
    truthy(gm.IL.Sync:EnableGuild(), "gm enables")
    w:Advance(10)
    truthy(gm.IL.ready, "gm ready")
    truthy(m.IL.ready, "member ready after receiving config")
end)

test("only rank 0 can enable the guild", function(w)
    w:AddClient("Kaelith", { rank = 0 })
    local o = w:AddClient("Officer", { rank = 1 })
    w:Advance(5)
    falsy(o.IL.Sync:EnableGuild(), "officer cannot enable")
end)

test("a member who logs in later catches up on config and data", function(w)
    local c = w:Guild(2)
    local gm = c[1]
    gm.IL.Settings:Set("syncInterval", 120)
    w:Advance(5)
    local late = w:AddClient("Late")
    w:Advance(60)
    truthy(late.IL.ready, "late member ready")
    eq(late.IL.Settings:Get("syncInterval"), 120, "late member has the setting")
end)

test("five clients with different data converge", function(w)
    w:Guild(0)
    local clients = { w:Client("Kaelith") }
    for i = 1, 4 do clients[#clients + 1] = w:AddClient("M" .. i) end
    w:Advance(30)
    for i, c in ipairs(clients) do
        c:Logout()
    end
    -- Each writes its own records while the others are offline, then all come back.
    for i, c in ipairs(clients) do
        c:Login()
        w:Advance(1)
        c.IL.Sync:RegisterDataset("notes", { class = "member" })
        for k = 1, 3 do c.IL.Sync:Put("notes", c.IL.Sync:NewId(), { text = c.member.name .. k }) end
        c:Logout()
    end
    for _, c in ipairs(clients) do
        c:Login()
        c.IL.Sync:RegisterDataset("notes", { class = "member" })
    end
    w:Advance(400)
    for _, c in ipairs(clients) do
        eq(#c.IL.Sync:Query("notes"), 15, c.member.name .. " note count")
    end
end)

test("concurrent edits resolve the same way everywhere", function(w)
    local c = w:Guild(2, { ranks = { 1, 1 } })
    for _, x in ipairs(c) do x.IL.Sync:RegisterDataset("shared", { class = "officer", capability = "schedule.edit" }) end
    w.latency = 5
    c[2].IL.Sync:Put("shared", "x", { v = "a" })
    c[3].IL.Sync:Put("shared", "x", { v = "b" })
    w.latency = 0.05
    w:Advance(400)
    local v = c[1].IL.Sync:Get("shared", "x").d.v
    eq(c[2].IL.Sync:Get("shared", "x").d.v, v, "c2 agrees")
    eq(c[3].IL.Sync:Get("shared", "x").d.v, v, "c3 agrees")
end)

test("a forged high record from a non-officer is dropped", function(w)
    local c = w:Guild(2)
    local m1 = c[2]
    -- Bypass the local permission check by sending a crafted PUSH.
    m1.IL.Comm:Guild("PUSH", { r = { i = "ranks", s = "perms", o = m1.member.guid, r = 999, t = 1, d = { caps = { Member = { ["admin.config"] = true } }, flags = {} } } })
    w:Advance(5)
    local rec = c[3].IL.Sync:Get("perms", "ranks")
    truthy(rec and rec.rev < 999, "forged perms not accepted")
    falsy(c[3].IL.Perm:Has(m1.member.guid, "admin.config"), "member did not gain admin")
end)

test("a member can't overwrite another member's record", function(w)
    local c = w:Guild(2)
    for _, x in ipairs(c) do x.IL.Sync:RegisterDataset("notes", { class = "member" }) end
    c[2].IL.Sync:Put("notes", "n1", { text = "mine" })
    w:Advance(5)
    local own = c[2].member.guid
    c[3].IL.Comm:Guild("PUSH", { r = { i = "n1", s = "notes", o = own, r = 999, t = 1, d = { text = "forged" } } })
    w:Advance(5)
    eq(c[1].IL.Sync:Get("notes", "n1").d.text, "mine", "verified record kept")
end)

test("relayed member records are unverified until the owner vouches", function(w)
    local c = w:Guild(2)
    for _, x in ipairs(c) do x.IL.Sync:RegisterDataset("notes", { class = "member" }) end
    local owner, relay = c[2], c[3]
    owner.IL.Sync:Put("notes", "n1", { text = "hello" })
    w:Advance(5)
    owner:Logout()
    local late = w:AddClient("Late")
    late.IL.Sync:RegisterDataset("notes", { class = "member" })
    w:Advance(120)
    local rec = late.IL.Sync:Get("notes", "n1")
    truthy(rec, "late received relayed record")
    falsy(rec.ver, "relayed record unverified")
    owner:Login()
    owner.IL.Sync:RegisterDataset("notes", { class = "member" })
    w:Advance(120)
    truthy(late.IL.Sync:Get("notes", "n1").ver, "verified after owner's digest")
    local _ = relay
end)

test("a demoted officer's later writes are rejected", function(w)
    local c = w:Guild(2, { ranks = { 1, 2 } })
    for _, x in ipairs(c) do x.IL.Sync:RegisterDataset("testEvents", { class = "high", capability = "schedule.edit" }) end
    truthy(c[2].IL.Sync:Put("testEvents", "e1", { title = "ok" }), "officer write")
    w:Advance(5)
    truthy(c[3].IL.Sync:Get("testEvents", "e1"), "member got officer's record")
    c[2].member.rankIndex = 2
    w:RosterChanged()
    w:Advance(5)
    c[2].IL.Comm:Guild("PUSH", { r = { i = "e2", s = "testEvents", o = c[2].member.guid, r = 50, t = 1, d = { title = "late" } } })
    w:Advance(5)
    falsy(c[3].IL.Sync:Get("testEvents", "e2"), "demoted officer's write dropped")
end)

test("restricted datasets never reach clients without the capability", function(w)
    local c = w:Guild(2, { ranks = { 1, 2 } })
    for _, x in ipairs(c) do
        x.IL.Sync:RegisterDataset("secret", { class = "officer", capability = "recruit.view", visibleTo = "recruit.view" })
    end
    c[1].IL.Sync:Put("secret", "s1", { text = "applicant" })
    w:Advance(400)
    truthy(c[2].IL.Sync:Get("secret", "s1"), "officer sees it")
    falsy(c[3].IL.Sync:Get("secret", "s1"), "member does not")
end)

test("messages sent during lockdown arrive afterwards, in order", function(w)
    local c = w:Guild(1)
    local got = {}
    c[2].IL.Comm:Handle("SEQ", function(p) got[#got + 1] = p.n end)
    c[1].locked = true
    for i = 1, 5 do c[1].IL.Comm:Guild("SEQ", { n = i }) end
    w:Advance(10)
    eq(#got, 0, "nothing while locked")
    c[1].locked = false
    w:Advance(10)
    eq(#got, 5, "all delivered")
    for i = 1, 5 do eq(got[i], i, "order") end
end)

test("secret payloads are ignored without error", function(w)
    local c = w:Guild(1)
    c[2].locked = true
    c[1].IL.Comm:Guild("PING", {})
    w:Advance(5)
    eq(#w.errors, 0, "no errors")
    truthy(c[2].IL.Comm.stats.dropped > 0, "dropped")
end)

test("a sandbox runs without the Guild Master and never reaches the real guild", function(w)
    local gm = w:AddClient("Kaelith", { rank = 0 })
    local function Sandboxed(name, rank)
        local c = w:AddClient(name, { rank = rank, boot = false })
        c.env.IronLedgerDB = { account = { sandbox = { gm = "Officer" } } }
        return c:Boot()
    end
    local officer = Sandboxed("Officer", 1)
    local banker = Sandboxed("Banker", 3)
    w:Advance(10)
    eq(officer.IL.Comm.prefix, "IronLedgerSbx", "sandbox prefix")
    truthy(officer.IL.guildKey:find("(sandbox)", 1, true), "separate guild key")
    eq(officer.IL.Roster:RankIndex(officer.IL.Roster.me), 0, "acting Guild Master")
    falsy(banker.IL.Sync:EnableGuild(), "another tester cannot enable")
    truthy(officer.IL.Sync:EnableGuild(), "acting Guild Master enables")
    w:Advance(30)
    truthy(officer.IL.ready, "officer ready")
    truthy(banker.IL.ready, "banker ready from the sandbox config")
    falsy(gm.IL.ready, "real guild untouched")
    truthy(officer.IL.Perm:Me("admin.config"), "acting Guild Master has admin")
    falsy(banker.IL.Perm:Me("admin.config"), "banker has only their rank's capabilities")
    -- The real guild enabling later stays out of the sandbox, and the reverse.
    truthy(gm.IL.Sync:EnableGuild(), "real Guild Master enables")
    officer.IL.Settings:Set("syncInterval", 240)
    w:Advance(30)
    eq(banker.IL.Settings:Get("syncInterval"), 240, "sandbox settings reach the other tester")
    falsy(gm.IL.Settings:Get("syncInterval") == 240, "sandbox settings never reach the real guild")
    eq(gm.IL.Comm.peers[banker.member.guid], nil, "the real guild never hears the sandbox")
    -- Guild chat posts stay local.
    local before = #w.log
    banker.IL.Util.GuildChat("hello")
    truthy(banker.printed[#banker.printed]:find("hello", 1, true), "printed instead")
    eq(#w.log, before, "nothing sent")
end)

test("roster search suggests names that start with the text first, ignoring case", function(w)
    local c = w:Guild(3, { names = { "Officer", "Torvald", "Bankie" }, ranks = { 1, 2, 4 } })
    local R = c[1].IL.Roster
    local function names(list)
        local out = {}
        for _, guid in ipairs(list) do out[#out + 1] = R:Name(guid) end
        return table.concat(out, ",")
    end
    eq(names(R:Search("tor", 8)), "Torvald", "prefix")
    eq(names(R:Search("OFF", 8)), "Officer", "case ignored")
    eq(names(R:Search("ie", 8)), "Bankie", "contains")
    local o = R:Search("o", 8)
    eq(R:Name(o[1]), "Officer", "a name that starts with the text comes first")
    local thor
    for i, guid in ipairs(o) do if R:Name(guid) == "Torvald" then thor = i end end
    truthy(thor and thor > 1, "a name that only contains the text comes after")
    eq(#R:Search("r", 1), 1, "max")
    eq(#R:Search("  ", 8), 0, "blank")
end)

test("an Addon Admin has every permission, and only admins can give or remove the role", function(w)
    local c = w:Guild(3, { names = { "Officer", "Helper", "Member" }, ranks = { 1, 3, 3 } })
    local gm, officer, helper, member = c[1], c[2], c[3], c[4]
    local hg = helper.member.guid
    falsy(member.IL.Perm:Has(hg, "admin.config"), "no admin before the grant")
    -- An officer has lc.configure (the other personal roles) but not admin.config, so can't give this one.
    truthy(officer.IL.Perm:Me("lc.configure"), "officer assigns roles")
    falsy(officer.IL.Perm:SetRole(officer.member.guid, "addonAdmin", nil, true), "officer can't make an Addon Admin")
    falsy(helper.IL.Perm:SetRole(hg, "addonAdmin", nil, true), "a member can't make themselves one")
    -- A forged record sent anyway is dropped by everyone else.
    officer.IL.Comm:Guild("PUSH", { r = { i = officer.member.guid, s = "addonAdmins", o = gm.member.guid, r = 999,
        t = math.floor(w.now), d = {} } })
    w:Advance(5)
    falsy(member.IL.Perm:IsAddonAdmin(officer.member.guid), "forged grant dropped")
    truthy(gm.IL.Perm:SetRole(hg, "addonAdmin", nil, true), "gm gives the role")
    w:Advance(5)
    for _, cl in ipairs(c) do
        truthy(cl.IL.Perm:Has(hg, "admin.config"), cl.member.name .. " sees the Addon Admin")
        eq(cl.IL.Perm:Holders("addonAdmin")[1], hg, "listed as a holder")
    end
    -- The Addon Admin's own edits are accepted, including making another one.
    truthy(helper.IL.Perm:SetRankCap(w.ranks[4], "board.post", true), "addon admin edits the rank grid")
    truthy(helper.IL.Perm:SetRole(member.member.guid, "addonAdmin", nil, true), "addon admin gives the role")
    w:Advance(5)
    truthy(officer.IL.Perm:Has(member.member.guid, "board.post"), "grid edit reached others")
    truthy(officer.IL.Perm:IsAddonAdmin(member.member.guid), "second Addon Admin reached others")
    -- Removing it takes the permissions away everywhere, and a late joiner learns the current list.
    truthy(gm.IL.Perm:SetRole(hg, "addonAdmin", nil, false), "gm removes the role")
    w:Advance(5)
    for _, cl in ipairs(c) do falsy(cl.IL.Perm:Has(hg, "admin.config"), cl.member.name .. " sees it removed") end
    falsy(helper.IL.Perm:SetRankCap(w.ranks[4], "lc.ml", true), "a removed admin can't edit the grid")
    local late = w:AddClient("Late")
    w:Advance(400) -- past one periodic digest
    truthy(late.IL.Perm:IsAddonAdmin(member.member.guid), "late joiner has the remaining Addon Admin")
    falsy(late.IL.Perm:IsAddonAdmin(hg), "and not the removed one")
end)

test("three agreeing members set a newcomer up while the Guild Master is offline; two can't", function(w)
    local c = w:Guild(3)
    local gm = c[1]
    gm.IL.Perm:SetRankCap(w.ranks[3], "board.post", true)
    gm.IL.Perm:SetRole(c[2].member.guid, "addonAdmin", nil, true)
    w:Advance(10)
    gm:Logout()
    c[4]:Logout()
    w:Advance(5)
    local late = w:AddClient("Late")
    w:Advance(700)
    falsy(late.IL.ready, "two members are not enough")
    c[4]:Login()
    w:Advance(700)
    truthy(late.IL.ready, "three members are")
    truthy(late.IL.Sync:Get("perms", "ranks").d.caps[w.ranks[3]]["board.post"], "with the guild's rank grid")
    truthy(late.IL.Perm:IsAddonAdmin(c[2].member.guid), "and its Addon Admins")
    truthy(late.IL.Sync.Bootstrapping(), "provisional until the Guild Master is seen")
    -- From here the newcomer follows the guild like anyone else.
    truthy(c[2].IL.Perm:SetRankCap(w.ranks[3], "lc.ml", true), "the Addon Admin edits the grid")
    w:Advance(10)
    truthy(late.IL.Sync:Get("perms", "ranks").d.caps[w.ranks[3]]["lc.ml"], "the newcomer takes the edit")
    gm:Login()
    w:Advance(700)
    falsy(late.IL.Sync.Bootstrapping(), "the Guild Master confirmed the setup")
    for _, ds in ipairs({ "config", "perms", "addonAdmins" }) do
        for _, rec in pairs(late.IL.guild.data[ds]) do falsy(rec.q, ds .. " no longer provisional") end
    end
end)

test("a forged setup needs three members, and the Guild Master's copy replaces it", function(w)
    local c = w:Guild(3)
    local gm = c[1]
    w:Advance(10)
    gm:Logout()
    local cheat = c[2].member.guid
    local function Forge(cl)
        cl.IL.guild.data.perms.ranks = { id = "ranks", ds = "perms", own = cheat, rev = 9999, ts = math.floor(w.now),
            ver = true, d = { caps = { [w.ranks[3]] = { ["admin.config"] = true } }, flags = {} } }
        cl.IL.Sync._Invalidate("perms")
    end
    Forge(c[2])
    Forge(c[3])
    local late = w:AddClient("Late")
    w:Advance(700)
    truthy(late.IL.ready, "the config still has three members behind it")
    eq(late.IL.Sync:Get("perms", "ranks"), nil, "two forgers and one honest member: no grid is taken")
    Forge(c[4])
    w:Advance(700)
    truthy(late.IL.Perm:Has(cheat, "admin.config"), "three colluding members do fool a newcomer")
    gm:Login()
    w:Advance(700)
    falsy(late.IL.Perm:Has(cheat, "admin.config"), "until the Guild Master is online")
    eq(late.IL.Sync:Get("perms", "ranks").rev, gm.IL.Sync:Get("perms", "ranks").rev, "the Guild Master's grid replaced it")
    falsy(late.IL.Sync.Bootstrapping(), "and the setup is confirmed")
    -- A client that was already set up never takes a setup record on members' word.
    local settled = w:AddClient("Settled")
    w:Advance(700)
    gm:Logout()
    w:Advance(700)
    falsy(settled.IL.Perm:Has(cheat, "admin.config"), "three forgers can't change a confirmed client")
end)

test("a whisper to a member who just logged off: the game's line is hidden and whispers to them stop", function(w)
    local c = w:Guild(2)
    local a, b = c[1], c[2]
    w:Advance(10)
    -- b drops out before the guild roster shows it.
    b.saved = b.env.IronLedgerDB
    b.offline = true
    truthy(a.IL.Comm:Whisper(b.member.guid, "PING", {}), "the first whisper goes out")
    w:Advance(2)
    eq(a.shown, nil, "the game's line is hidden")
    truthy(a.IL.Comm.gone[b.member.name], "b marked gone")
    falsy(a.IL.Comm:Whisper(b.member.guid, "PING", {}), "no more whispers to b")
    eq(a.IL.Comm.NotPlaying("No player named 'Someone Else' is currently playing."), nil,
        "a player we didn't whisper isn't ours to hide")
    b:Login()
    w:Advance(30)
    falsy(a.IL.Comm.gone[b.member.name], "cleared once b is heard from")
    truthy(a.IL.Comm:Whisper(b.member.guid, "PING", {}), "whispers to b resume")
end)
