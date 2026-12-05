-- Consumables: profile matching, slot states, secret auras, the leader's scan and who may write profiles.

local FLASK, FLASK2, FOOD, POTION = 13510, 13511, 21023, 13446
local FLASK_BUFF, FLASK2_BUFF, FED = 17626, 17627, 25661

-- Kaelith (Guild Master), an officer and three raiders: a mage, a warrior tank and a priest.
local function Setup(w)
    local c = w:Guild(4, { names = { "Officer", "Mage", "Tank", "Priest" }, ranks = { 1, 2, 2, 2 } })
    c[3].member.class, c[5].member.class = "MAGE", "PRIEST"
    w:RosterChanged()
    local o = c[2]
    local team = o.IL.Teams:Create("Team A", 20)
    for i = 3, 5 do o.IL.Teams:AddMember(team, c[i].member.guid) end
    o.IL.Teams:SetRole(team, c[3].member.guid, "main", "dps")
    o.IL.Teams:SetRole(team, c[4].member.guid, "main", "mt")
    o.IL.Teams:SetRole(team, c[5].member.guid, "main", "healer")
    w:Advance(5)
    return c, o
end

local function Profile(o, name, target, slots)
    local C = o.IL.Consumables
    local id = C:Create(name)
    C:Edit(id, function(d)
        d.classes, d.roles, d.tree, d.treeName = target.classes, target.roles, target.tree, target.treeName
        for _, s in ipairs(slots or {}) do
            local slot = C:NewSlot(s.type)
            slot.items, slot.count, slot.min = s.items or {}, s.count or "buff", s.min or 1
            if s.req == false then slot.req = nil end
            d.slots[#d.slots + 1] = slot
        end
    end)
    return id
end

test("the most specific profile wins, a manual assignment beats it, and Everyone slots are added", function(w)
    local c, o = Setup(w)
    local C = o.IL.Consumables
    local everyone = Profile(o, "Everyone", {}, { { type = "potion", items = { POTION }, count = "stock", min = 5 } })
    local dps = Profile(o, "Damage", { roles = { dps = true } }, { { type = "flask", items = { FLASK } } })
    local mage = Profile(o, "Mage Damage", { classes = { MAGE = true }, roles = { dps = true } },
        { { type = "flask", items = { FLASK } }, { type = "food", items = { FOOD } } })
    local fire = Profile(o, "Fire Mage", { classes = { MAGE = true }, roles = { dps = true }, tree = 7, treeName = "Fire" },
        { { type = "flask", items = { FLASK2 } } })
    local tank = Profile(o, "Tank", { roles = { tank = true } }, { { type = "flask", items = { FLASK2 } } })
    w:Advance(5)
    local mageGuid, tankGuid, priestGuid = c[3].member.guid, c[4].member.guid, c[5].member.guid

    local p, why = C:ProfileFor(mageGuid, nil)
    eq(p.id, mage, "class + role beats role only")
    eq(why, "class", "and says so")
    p, why = C:ProfileFor(mageGuid, 7)
    eq(p.id, fire, "class + tree + role beats class + role")
    eq(why, "tree", "and says so")
    eq(C:ProfileFor(tankGuid, nil).id, tank, "role only")
    local none, _, addsEveryone = select(2, C:SlotsFor(priestGuid, nil))
    falsy(none, "a healer matches no targeted profile")
    truthy(addsEveryone, "and gets the Everyone slots alone")
    eq(#C:SlotsFor(mageGuid, nil), 3, "the mage's two slots plus the Everyone slot")

    truthy(C:Assign(priestGuid, dps), "an officer assigns a profile by hand")
    p, why = C:ProfileFor(priestGuid, nil)
    eq(p.id, dps, "the assignment wins")
    eq(why, "assigned", "and says so")
    truthy(C:Assign(mageGuid, tank), "even over a closer match")
    eq(C:ProfileFor(mageGuid, 7).id, tank, "assignment beats class + tree + role")
    eq(#C:Matched(everyone), 2, "Everyone alone: the Guild Master and the officer")
end)

test("a raider's own check reports each slot's state", function(w)
    local c, o = Setup(w)
    local C = o.IL.Consumables
    Profile(o, "Mage", { classes = { MAGE = true } }, {
        { type = "flask", items = { FLASK, FLASK2 }, count = "both", min = 1 },
        { type = "food", items = { FOOD } },
        { type = "weapon", items = {} },
        { type = "potion", items = { POTION }, count = "stock", min = 5 },
        { type = "scroll", items = { 1 }, req = false },
    })
    C:SetSpells(FLASK, { FLASK_BUFF })
    C:SetSpells(FLASK2, { FLASK2_BUFF })
    C:SetSpells(FOOD, { FED })
    w:Advance(5)
    local mage = c[3]
    mage.buffs = { [FLASK2_BUFF] = 90, [FED] = 4 }
    mage.items = { [FLASK2] = 1, [POTION] = 3, [FOOD] = 2 }
    mage.trees = { { id = 6, name = "Arcane", spent = 10 }, { id = 7, name = "Fire", spent = 31 } }
    mage.IL.Readiness:Report()
    w:Advance(5)

    local rec = o.IL.Sync:Get("readiness", mage.member.guid)
    truthy(rec, "the report reaches the officer")
    eq(rec.d.tree, 7, "with the talent tree that has the most points")
    eq(rec.d.treeName, "Fire", "and its name")
    eq(rec.d.wanted, 4, "four required slots")
    eq(rec.d.consumables, 2, "flask and food filled")
    eq(rec.d.score, 85, "the score loses 30 points times the unfilled share of required slots")
    local view = o.IL.Consumables:View(mage.member.guid)
    local by = {}
    for _, r in ipairs(view.slots) do by[r.slot.type] = r end
    eq(by.flask.s, "active", "either accepted flask fills the slot")
    eq(by.flask.i, FLASK2, "and the result names the one used")
    truthy(by.flask.ok, "with a spare carried")
    eq(by.food.s, "expiring", "under the slot's minute threshold")
    truthy(by.food.ok, "expiring still counts as filled")
    eq(by.weapon.s, "missing", "no weapon buff")
    eq(by.potion.s, "carried", "some potions carried")
    falsy(by.potion.ok, "but fewer than the minimum")
    eq(by.scroll.s, "missing", "a recommended slot is reported")
    eq(view.required, 4, "but does not count against the score")
    eq(#o.IL.Consumables:KnownTrees("MAGE"), 1, "the builder learns the class's trees from reports")

    mage.buffs[FLASK2_BUFF], mage.weaponBuff = nil, 25
    mage.items[POTION] = 5
    mage.IL.Readiness:Report()
    w:Advance(5)
    view = o.IL.Consumables:View(mage.member.guid)
    for _, r in ipairs(view.slots) do by[r.slot.type] = r end
    eq(by.flask.s, "carried", "the flask ran out but one is in the bags")
    eq(by.weapon.s, "active", "weapon buff read from the weapon")
    truthy(by.potion.ok, "enough potions now")
    local todo = table.concat(mage.IL.Consumables:Todo(mage.IL.Consumables:View(mage.member.guid)), "|")
    truthy(todo:find("Use: Flask", 1, true), "the to-do list says to use the flask")
end)

test("secret auras: no report, no error, and the last report is kept", function(w)
    local c, o = Setup(w)
    local C = o.IL.Consumables
    Profile(o, "All", { roles = { dps = true } }, { { type = "flask", items = { FLASK } } })
    C:SetSpells(FLASK, { FLASK_BUFF })
    w:Advance(5)
    local mage = c[3]
    mage.buffs = { [FLASK_BUFF] = 60 }
    mage.IL.Readiness:Report()
    w:Advance(5)
    local first = o.IL.Sync:Get("readiness", mage.member.guid).rev
    mage.aurasSecret, mage.buffs = true, {}
    eq(mage.IL.Consumables:CheckSelf(), nil, "nothing is read while auras are secret")
    mage.IL.Readiness:Report()
    w:Advance(5)
    eq(o.IL.Sync:Get("readiness", mage.member.guid).rev, first, "and nothing is sent")
    mage.aurasSecret, mage.combat = false, true
    eq(mage.IL.Consumables:CheckSelf(), nil, "nor in combat")
    o.raid, mage.raid = "R", "R"
    o.aurasSecret = true
    eq(C:ScanRaid(), false, "the leader's scan refuses too")
end)

test("the leader's scan covers a member with no report, and the newer buff reading wins", function(w)
    local c, o = Setup(w)
    local C = o.IL.Consumables
    Profile(o, "All", {}, { { type = "flask", items = { FLASK }, count = "both" },
        { type = "potion", items = { POTION }, count = "stock", min = 2 } })
    C:SetSpells(FLASK, { FLASK_BUFF })
    w:Advance(5)
    local mage, tank, priest = c[3], c[4], c[5]
    for _, x in ipairs({ o, mage, tank, priest }) do x.raid = "R" end
    mage.buffs, mage.items = {}, { [FLASK] = 2, [POTION] = 2 }
    mage.IL.Readiness:Report()
    w:Advance(5)
    local view = C:View(mage.member.guid)
    eq(view.slots[1].s, "carried", "the report: a flask in the bags, not used")
    eq(C:View(tank.member.guid).slots[1].s, "unknown", "no report and no scan yet")

    w:Advance(120)
    mage.buffs = { [FLASK_BUFF] = 100 }
    tank.buffs = { [FLASK_BUFF] = 30 }
    priest.hidden = true
    eq(C:ScanRaid(), 2, "two members read; the one out of sight is not")
    view = C:View(mage.member.guid)
    eq(view.slots[1].s, "active", "the newer scan sees the flask the report did not")
    eq(view.slots[1].src, "scan", "and is named as the source")
    eq(view.slots[1].n, 2, "the bag count still comes from the report")
    truthy(view.slots[2].ok, "as does the stock slot")
    view = C:View(tank.member.guid)
    eq(view.slots[1].s, "active", "a member with no report is read by the scan")
    eq(view.slots[2].s, "unknown", "but their bags are not known")
    eq(C:View(priest.member.guid).slots[1].s, "unknown", "out of sight is Unknown, never Missing")

    w:Advance(60)
    mage.buffs = {}
    mage.IL.Readiness:Report()
    w:Advance(5)
    eq(C:View(mage.member.guid).slots[1].s, "carried", "a newer report wins over the older scan")
    local lines = table.concat(C:MissingLines(), "|")
    truthy(lines:find("Mage", 1, true), "the missing summary names the mage")
    falsy(lines:find("Priest", 1, true), "and leaves out members whose state is unknown")
    w:Jump(40 * 60)
    eq(C:View(tank.member.guid).slots[1].s, "missing", "a scanned buff counts as gone once its time has run out")
end)

test("only Configure Consumables may write profiles, and oversized ones are refused", function(w)
    local c, o = Setup(w)
    local C = o.IL.Consumables
    local id = Profile(o, "All", {}, { { type = "flask", items = { FLASK } } })
    w:Advance(5)
    local member = c[3].IL.Consumables
    truthy(member:Get(id), "a member receives the profile")
    falsy(member:Create("Mine"), "a member can't create one")
    falsy(member:Edit(id, function(d) d.name = "Hacked" end), "or edit one")
    falsy(member:SetSpells(FLASK, { 1 }), "or link a buff")
    falsy(member:Assign(c[3].member.guid, id), "or assign themselves")
    falsy(C:Edit(id, function(d)
        for _ = 1, C.MAX_SLOTS + 1 do d.slots[#d.slots + 1] = C:NewSlot("food") end
    end), "more slots than the cap is refused")
    falsy(C:Edit(id, function(d)
        for i = 1, C.MAX_ITEMS + 1 do d.slots[1].items[i] = i end
    end), "more items in a slot than the cap is refused")
    eq(#C:Get(id).d.slots, 1, "and the profile is unchanged")
end)

test("a profile exports to a string and imports with its buff links", function(w)
    local c, o = Setup(w)
    local C = o.IL.Consumables
    local id = Profile(o, "Caster", { roles = { dps = true }, classes = { MAGE = true } },
        { { type = "flask", items = { FLASK, FLASK2 } } })
    C:SetSpells(FLASK, { FLASK_BUFF })
    local text = C:Export(id)
    truthy(text, "exported")
    C:SetSpells(FLASK, nil)
    local copy = C:Import(text)
    truthy(copy and copy ~= id, "imported as a new profile")
    local d = C:Get(copy).d
    eq(d.name, "Caster", "same name")
    truthy(d.classes.MAGE and d.roles.dps, "same target")
    eq(#d.slots[1].items, 2, "same items")
    truthy(d.slots[1].key ~= C:Get(id).d.slots[1].key, "with slot keys of its own")
    eq(C:Spells(FLASK)[1], FLASK_BUFF, "and the buff link came with it")
    eq(C:Import("not a profile"), nil, "other text is refused")
    w:Advance(5)
    falsy(c[3].IL.Consumables:Import(text), "a member can't import")
end)

test("the builder's helpers: consumables in bags, slot type guess, use spell, own buffs", function(w)
    local _, o = Setup(w)
    local C = o.IL.Consumables
    w.itemClass = { [FLASK] = { 0, 3 }, [FOOD] = { 0, 5 } }
    w.itemSpells = { [FLASK] = FLASK_BUFF }
    o.items = { [FLASK] = 2, [FOOD] = 20, [999] = 1 }
    o.buffs = { [FED] = 30 }
    local bags = C:BagConsumables()
    eq(#bags, 2, "armor in the bags is left out")
    eq(C:GuessType(FLASK), "flask", "a flask by subclass")
    eq(C:GuessType(FOOD), "food", "food by subclass")
    eq(C:GuessType(999), "other", "anything else")
    eq(C:UseSpell(FLASK), FLASK_BUFF, "the use spell suggests the buff")
    eq(C:MyBuffs()[1].spell, FED, "the officer's own buffs can be captured")
end)

test("the raid template adds a profile per role and one for everyone, with items and guessed buff links", function(w)
    local c, o = Setup(w)
    local C = o.IL.Consumables
    w.itemSpells = { [13510] = 17626 }
    local first = C:CreateTemplate()
    truthy(first, "created")
    local profiles = C:Profiles()
    eq(#profiles, 4, "four profiles")
    local targeted = 0
    for _, p in ipairs(profiles) do
        truthy(#p.d.slots > 0, p.d.name .. " has slots")
        for _, s in ipairs(p.d.slots) do truthy(#s.items > 0, p.d.name .. ": every slot has items") end
        if C:Targeted(p.d) then targeted = targeted + 1 end
    end
    eq(targeted, 3, "three by role, one for everyone")
    eq(C:Spells(13510)[1], 17626, "an item's use spell becomes its buff link")
    eq(C:Spells(13511), nil, "an item with no use spell stays unlinked")
    w:Advance(5)
    local tank = c[4]
    eq(tank.IL.Consumables:ProfileFor(tank.member.guid, nil).d.roles.tank, true, "the tank gets the tank profile")
    falsy(tank.IL.Consumables:CreateTemplate(), "a member can't add the template")
end)

test("the Buff Check reads class buffs for the whole group and expects only what the group can cast", function(w)
    local c, o = Setup(w)
    local mage, tank, priest = c[3], c[4], c[5]
    local B = o.IL.RaidBuffs
    falsy(B:CanCheck(), "nobody checks outside a group")
    for _, x in ipairs({ o, mage, tank, priest }) do x.raid = "R" end
    falsy(mage.IL.RaidBuffs:CanCheck(), "a plain raider can't run the check")
    o.raidRank = 1
    truthy(B:CanCheck(), "a raid assistant can")
    -- Fortitude (rank 1) on the mage and the tank; Arcane Intellect on the priest only.
    mage.buffs, tank.buffs, priest.buffs = { [1243] = 20 }, { [10938] = 3 }, { [1459] = 25 }
    eq(B:Check(), 4, "everyone in sight is read")
    local by = {}
    for _, row in ipairs(B:Rows()) do by[row.name] = row end
    local function Buff(key)
        for _, b in ipairs(o.IL.RAID_BUFFS) do if b.key == key then return b end end
    end
    eq(by.Tank.has.fortitude, 3, "any rank of the buff counts, with its minutes left")
    truthy(B:Expected(by.Priest.r, Buff("fortitude")), "Fortitude is expected: a priest is in the group")
    eq(by.Priest.has.fortitude, nil, "and the priest lacks it")
    falsy(B:Expected(by.Tank.r, Buff("intellect")), "a warrior is not expected to have Intellect")
    truthy(B:Expected(by.Mage.r, Buff("intellect")), "a mage is")
    falsy(B:Expected(by.Mage.r, Buff("wild")), "no druid in the group: Mark of the Wild is not expected")
    falsy(B:Expected(by.Mage.r, Buff("spirit")), "an optional buff nobody has is not expected")
    eq(select(2, B:Blessings(by.Mage.r)), 0, "no paladin: no blessings expected")
    eq(by.Mage.missing, 1, "the mage misses Intellect only")
    local t = B:Totals()
    eq(t.fortitude.ok .. "/" .. t.fortitude.total, "2/4", "totals count the raiders a buff is expected on")
    local lines = table.concat(B:MissingLines(), "|")
    truthy(lines:find("Missing Fortitude: Officer, Priest", 1, true), "the summary lists who misses each buff")
    B:Post()
    w:Advance(3)
    truthy(o.chat and #o.chat >= 2, "and posts it to the group")

    priest.hidden = true
    B:Check()
    for _, row in ipairs(B:Rows()) do by[row.name] = row end
    truthy(by.Priest.unseen, "a member out of sight is not seen")
    eq(by.Priest.missing, 0, "and never counted as missing a buff")
    o.aurasSecret = true
    eq(B:Check(), false, "no check while auras are secret")
end)

test("a readiness report says which gear slots are enchanted and which are not", function(w)
    local c, o = Setup(w)
    local mage = c[3]
    mage.equipped = { [1] = "item:100:2583", [5] = "item:101:0", [7] = "item:102", [13] = "item:103" }
    mage.IL.Readiness:Report()
    w:Advance(5)
    local d = o.IL.Sync:Get("readiness", mage.member.guid).d
    eq(d.missingEnchants, 2, "two enchantable slots lack an enchant")
    eq(table.concat(d.noEnchant, ","), "5,7", "chest and legs")
    eq(table.concat(d.enchanted, ","), "1", "the head is enchanted; a trinket is not counted")
end)

test("Thorns is expected on tanks only, and only with a druid in the group", function(w)
    local c, o = Setup(w)
    local mage, tank = c[3], c[4]
    local B = o.IL.RaidBuffs
    for _, x in ipairs({ o, mage, tank }) do x.raid = "R" end
    o.raidRank = 2
    local thorns
    for _, b in ipairs(o.IL.RAID_BUFFS) do if b.key == "thorns" then thorns = b end end
    B:Check()
    local by = {}
    for _, row in ipairs(B:Rows()) do by[row.name] = row end
    eq(by.Tank.r.role, "tank", "with no role set in the group, the tank's role comes from the team")
    mage.role, o.mainTank = "TANK", true
    B:Check()
    for _, row in ipairs(B:Rows()) do by[row.name] = row end
    eq(by.Mage.r.role, "tank", "a role set in the group comes first")
    eq(by.Officer.r.role, "tank", "and so does being marked Main Tank")
    mage.role, o.mainTank = "DAMAGER", nil
    B:Check()
    for _, row in ipairs(B:Rows()) do by[row.name] = row end
    eq(by.Mage.r.role, "dps", "the group's role, whatever it is")
    falsy(B:Expected(by.Tank.r, thorns), "no druid in the group: not expected")
    o.member.class = "DRUID"
    w:RosterChanged()
    B:Check()
    for _, row in ipairs(B:Rows()) do by[row.name] = row end
    truthy(B:Expected(by.Tank.r, thorns), "with a druid, the tank is expected to have Thorns")
    falsy(B:Expected(by.Mage.r, thorns), "a damage dealer is not")
    truthy(table.concat(B:MissingLines(), "|"):find("Missing Thorns: Tank", 1, true), "and the summary says who lacks it")
    tank.buffs = { [thorns.spells[1]] = 9 }
    B:Check()
    falsy(table.concat(B:MissingLines(), "|"):find("Thorns", 1, true), "any Thorns spell fills it")
end)
