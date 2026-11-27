-- Alt suggestions, confirmation and main resolution (spec 3.1).

local function setup(w)
    local c = w:Guild(3, { names = { "Officer", "Torvald", "Bankie" }, ranks = { 1, 2, 4 } })
    return c[1], c[2], c[3], c[4]
end

test("same-account claims become suggestions and resolve after confirmation", function(w)
    local gm, officer, main, alt = setup(w)
    -- Both characters are on the main's account.
    main.IL.db.account.chars[alt.member.guid] = { name = alt.member.name, guildKey = main.IL.guildKey }
    eq(main.IL.Alts:ClaimAccount(main.member.guid), 1, "one claim written")
    w:Advance(5)
    local s = officer.IL.Alts:Suggestions()
    eq(#s, 1, "officer sees one suggestion")
    eq(s[1].source, "account", "source")
    falsy(officer.IL.Roster:IsAlt(alt.member.guid), "not an alt before confirmation")
    truthy(officer.IL.Alts:Confirm(s[1].alt, s[1].main), "officer confirms")
    w:Advance(5)
    for _, c in ipairs({ gm, officer, main, alt }) do
        eq(c.IL.Roster:Main(alt.member.guid), main.member.guid, c.member.name .. " resolves main")
    end
    eq(#officer.IL.Alts:Suggestions(), 0, "suggestion cleared")
end)

test("a member without alts.verify can't confirm links", function(w)
    local _, _, main, alt = setup(w)
    falsy(main.IL.Alts:Confirm(alt.member.guid, main.member.guid), "refused")
end)

test("public notes in free form suggest mains", function(w)
    local _, officer, main, alt = setup(w)
    local notes = { "Alt of Torvald", "torvald's alt", "<Torvald>", "bank for TORVALD", "Tor alt" }
    local expected = { true, true, true, true, false }
    for i, note in ipairs(notes) do
        alt.member.note = note
        w:RosterChanged()
        w:Advance(2)
        local found = officer.IL.Alts:NoteMains(alt.member.guid)
        eq(#found == 1 and found[1] == main.member.guid, expected[i], "note '" .. note .. "'")
    end
end)

test("auto-confirm setting confirms same-account claims", function(w)
    local gm, officer, main, alt = setup(w)
    gm.IL.Settings:Set("altsAutoConfirmAccount", true)
    w:Advance(5)
    main.IL.db.account.chars[alt.member.guid] = { name = alt.member.name, guildKey = main.IL.guildKey }
    main.IL.Alts:ClaimAccount(main.member.guid)
    w:Advance(10)
    eq(officer.IL.Roster:Main(alt.member.guid), main.member.guid, "auto-confirmed")
end)

test("an alt can edit its main's member records", function(w)
    local _, officer, main, alt = setup(w)
    for _, c in pairs(w.clients) do c.IL.Sync:RegisterDataset("wl", { class = "member" }) end
    main.IL.Sync:Put("wl", "list", { items = 1 })
    w:Advance(3)
    officer.IL.Alts:Confirm(alt.member.guid, main.member.guid)
    w:Advance(5)
    truthy(alt.IL.Sync:Put("wl", "list", { items = 2 }), "alt writes main's record")
    w:Advance(5)
    local rec = officer.IL.Sync:Get("wl", "list")
    eq(rec.d.items, 2, "officer has alt's edit")
    truthy(rec.ver, "verified")
end)
