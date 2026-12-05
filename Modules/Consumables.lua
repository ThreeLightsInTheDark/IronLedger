--[[
Consumables and buff tracking.

Officers build profiles made of slots. A slot is one need (Flask, Food, Weapon Buff...) that any one of its accepted
items fills. Each raider is matched to the most specific profile for their class, role and talent tree, plus the
slots of every profile with no target ("Everyone").

Two readings feed what a leader sees:
  - Each raider's own addon checks itself (buffs, weapon buff, bag counts, talent tree) and reports the result in its
    readiness record (Modules/Readiness.lua). Bag counts can only come from here.
  - The leader's addon can read the group's buffs directly, out of combat (Con:ScanRaid). That covers members without
    the addon and needs no addon messages. Its results stay on the leader's client.

Auras are secret in combat and during encounters, so every read is behind AurasSecret() and looks buffs up by spell
ID. Nothing about stacking is built in: flask plus two elixirs is three slots, if the guild wants that.

Datasets (all written with consumables.edit):
  conProfiles  one per profile: name, order, target (classes, roles, tree) and slots
  conBuffs     one per item: the spell IDs of the buff it gives, shared by every profile
  conAssign    one per main: a profile assigned by hand
]]
local _, IL = ...
local L = IL.L
local Con = IL:NewModule("Consumables")

local AceSerializer = LibStub("AceSerializer-3.0")
local LibDeflate = LibStub("LibDeflate")

Con.TYPES = { "flask", "elixir", "food", "weapon", "potion", "scroll", "other" }
Con.TYPE_LABELS = {
    flask = L["Flask"], elixir = L["Elixir"], food = L["Food"], weapon = L["Weapon Buff"], potion = L["Potion"],
    scroll = L["Scroll"], other = L["Other"],
}
-- What fills a slot: its buff being active, enough of it carried, or both.
Con.COUNTS = { "buff", "stock", "both" }
Con.COUNT_LABELS = { buff = L["Buff Active"], stock = L["Carried"], both = L["Buff and Carried"] }
Con.ROLES = { "tank", "healer", "dps" }
Con.ROLE_LABELS = { tank = L["Tank"], healer = L["Healer"], dps = L["Damage"] }
Con.STATE_LABELS = {
    active = L["Active"], expiring = L["Expiring"], carried = L["Carried"], missing = L["Missing"],
    unknown = L["Unknown"],
}
Con.MAX_SLOTS, Con.MAX_ITEMS, Con.MAX_SPELLS = 12, 12, 6
local REPORT_FRESH = 12 * 3600  -- a raider's report older than this is not shown
local EXPORT_TAG = "ILC1:"

Con.scan = {}  -- guid -> { ts, slots = { [slot key] = { m, i } } } or { ts, unseen = true }; this client only

---------------------------------------------------------------------------
-- Validation
---------------------------------------------------------------------------
local function IsSet(t, allowed)
    if t == nil then return true end
    if type(t) ~= "table" then return false end
    for k, v in pairs(t) do
        if v ~= true or type(k) ~= "string" or #k > 20 or (allowed and not IL.Util.Contains(allowed, k)) then
            return false
        end
    end
    return true
end

local function IsIdList(t, max)
    if type(t) ~= "table" or #t > max then return false end
    local n = 0
    for _, v in pairs(t) do
        n = n + 1
        if type(v) ~= "number" or v < 1 or v % 1 ~= 0 then return false end
    end
    return n == #t
end

local function ValidSlot(s)
    return type(s) == "table" and type(s.key) == "string" and #s.key <= 40
        and IL.Util.Contains(Con.TYPES, s.type) and type(s.name) == "string" and #s.name <= 40
        and IL.Util.Contains(Con.COUNTS, s.count)
        and type(s.min) == "number" and s.min >= 0 and s.min <= 200
        and type(s.mins) == "number" and s.mins >= 0 and s.mins <= 120
        and (s.req == nil or s.req == true) and IsIdList(s.items, Con.MAX_ITEMS)
end

local function ValidProfile(d)
    if type(d.name) ~= "string" or d.name == "" or #d.name > 40 or type(d.order) ~= "number" then return false end
    if not IsSet(d.classes) or not IsSet(d.roles, Con.ROLES) then return false end
    if d.tree ~= nil and (type(d.tree) ~= "number" or type(d.treeName) ~= "string" or #d.treeName > 40) then
        return false
    end
    if type(d.slots) ~= "table" or #d.slots > Con.MAX_SLOTS then return false end
    local n = 0
    for _ in pairs(d.slots) do n = n + 1 end
    if n ~= #d.slots then return false end
    for _, s in ipairs(d.slots) do
        if not ValidSlot(s) then return false end
    end
    return true
end

function Con:OnInit()
    IL.Sync:RegisterDataset("conProfiles", {
        class = "officer", capability = "consumables.edit",
        validate = function(rec) return ValidProfile(rec.d) end,
    })
    -- id = the item ID as text; d.spells = the buff's spell IDs.
    IL.Sync:RegisterDataset("conBuffs", {
        class = "officer", capability = "consumables.edit",
        validate = function(rec) return tonumber(rec.id) ~= nil and IsIdList(rec.d.spells, Con.MAX_SPELLS) end,
    })
    -- id = a main's GUID; d.profile = the profile assigned to that player's characters.
    IL.Sync:RegisterDataset("conAssign", {
        class = "officer", capability = "consumables.edit",
        validate = function(rec) return rec.id:find("^Player%-") ~= nil and type(rec.d.profile) == "string" end,
    })
end

function Con:CanEdit() return IL.Perm:Me("consumables.edit") end

---------------------------------------------------------------------------
-- Profiles
---------------------------------------------------------------------------
local function Live(rec) return rec and rec.ver and not rec.del and rec or nil end

function Con:Get(id) return Live(IL.Sync:Get("conProfiles", id)) end

-- Every profile, in the officers' order.
function Con:Profiles()
    local list = IL.Sync:Query("conProfiles", function(rec) return rec.ver end)
    table.sort(list, function(a, b)
        if a.d.order ~= b.d.order then return a.d.order < b.d.order end
        return a.id < b.id
    end)
    return list
end

local function NewKey() return IL.Sync:NewId() end

function Con:NewSlot(slotType)
    return { key = NewKey(), type = slotType, name = Con.TYPE_LABELS[slotType], count = "buff", min = 1, mins = 10,
        req = true, items = {} }
end

-- Creates an empty profile and returns its id.
function Con:Create(name)
    local order = 0
    for _, rec in ipairs(Con:Profiles()) do order = math.max(order, rec.d.order) end
    local id = IL.Sync:NewId()
    return IL.Sync:Put("conProfiles", id, { name = name, order = order + 1, slots = {} }) and id or nil
end

-- Changes a profile through fn(d), which edits a copy of its data.
function Con:Edit(id, fn)
    local rec = Con:Get(id)
    if not rec then return false end
    local d = IL.Util.Copy(rec.d)
    fn(d)
    return IL.Sync:Put("conProfiles", id, d)
end

function Con:Duplicate(id)
    local rec = Con:Get(id)
    if not rec then return nil end
    local copy = Con:Create(format(L["%s (Copy)"], rec.d.name):sub(1, 40))
    if not copy then return nil end
    Con:Edit(copy, function(d)
        d.classes, d.roles, d.tree, d.treeName = IL.Util.Copy(rec.d.classes), IL.Util.Copy(rec.d.roles), rec.d.tree,
            rec.d.treeName
        d.slots = IL.Util.Copy(rec.d.slots)
        for _, s in ipairs(d.slots) do s.key = NewKey() end
    end)
    return copy
end

function Con:Delete(id)
    IL.Sync:Each("conAssign", function(rec)
        if rec.d.profile == id then IL.Sync:Delete("conAssign", rec.id) end
    end)
    return IL.Sync:Delete("conProfiles", id)
end

-- Adds the raid template (Data/Consumables.lua): a profile per role and one for everyone, with the usual items. An
-- item nobody has linked to a buff gets its use spell as a first guess. Returns the first new profile's id.
function Con:CreateTemplate()
    local first
    for _, t in ipairs(IL.CONSUMABLE_TEMPLATE) do
        local id = Con:Create(t.name)
        if not id then return first end
        first = first or id
        Con:Edit(id, function(d)
            d.roles = IL.Util.Copy(t.roles)
            for _, def in ipairs(t.slots) do
                local slot = Con:NewSlot(def.type)
                slot.name, slot.count, slot.min = def.name or slot.name, def.count or "buff", def.min or 1
                slot.req = def.req or nil
                slot.items = IL.Util.Copy(def.items)
                d.slots[#d.slots + 1] = slot
            end
        end)
        for _, def in ipairs(t.slots) do
            for _, item in ipairs(def.items) do
                if not Con:Spells(item) then
                    local spell = Con:UseSpell(item)
                    if spell then Con:SetSpells(item, { spell }) end
                end
            end
        end
    end
    return first
end

-- Assigns a profile to a player by hand (nil clears it).
function Con:Assign(guid, profileId)
    local main = IL.Roster:Main(guid)
    if not profileId then return IL.Sync:Delete("conAssign", main) end
    return IL.Sync:Put("conAssign", main, { profile = profileId })
end

function Con:Assigned(guid)
    local rec = Live(IL.Sync:Get("conAssign", IL.Roster:Main(guid)))
    return rec and Con:Get(rec.d.profile)
end

---------------------------------------------------------------------------
-- Item to buff links
---------------------------------------------------------------------------
-- The spell IDs of the buff an item gives, or nil when nobody has linked it.
function Con:Spells(item)
    local rec = Live(IL.Sync:Get("conBuffs", tostring(item)))
    return rec and rec.d.spells[1] and rec.d.spells or nil
end

function Con:SetSpells(item, spells)
    if not spells or #spells == 0 then return IL.Sync:Delete("conBuffs", tostring(item)) end
    return IL.Sync:Put("conBuffs", tostring(item), { spells = spells })
end

-- Seam (in-game check "bagitems"): the spell an item's use casts, the builder's first guess at its buff. For food the
-- use spell is the eating channel, not Well Fed, which is why the builder also captures a buff from the officer.
function Con:UseSpell(item)
    local _, spell = C_Item.GetItemSpell(item)
    return spell
end

---------------------------------------------------------------------------
-- Who gets which profile
---------------------------------------------------------------------------
local function Targeted(d)
    return (d.classes and next(d.classes) ~= nil) or (d.roles and next(d.roles) ~= nil) or d.tree ~= nil
end
Con.Targeted = function(_, d) return Targeted(d) end

-- How specifically a profile fits: nil when it doesn't, else higher for a closer fit (tree, then class, then role).
local function Fit(d, class, role, tree)
    local score = 0
    if d.tree then
        if d.tree ~= tree then return nil end
        score = score + 4
    end
    if d.classes and next(d.classes) then
        if not d.classes[class] then return nil end
        score = score + 2
    end
    if d.roles and next(d.roles) then
        if not role or not d.roles[role] then return nil end
        score = score + 1
    end
    return score
end

-- main -> role for the raid in progress: what each player signed up as or was set to by an officer.
local function EventRoles()
    local roles = {}
    local event = IL.Schedule:Current()
    if event then
        for _, row in ipairs(IL.Schedule:Roster(event.id)) do roles[row.main] = row.role end
    end
    return roles
end

Con.EventRoles = EventRoles

-- A character's role (tank, healer, dps): from the raid in progress, else from a team they are on.
function Con:Role(guid, eventRoles)
    local role = (eventRoles or EventRoles())[IL.Roster:Main(guid)]
    if role then return role end
    for _, t in ipairs(IL.Teams:Of(guid)) do
        local teamRole = IL.Teams:Role(t.id, guid)
        if teamRole then return IL.Teams.SIGNUP[teamRole] end
    end
end

-- The profile for a character and why: "assigned", "tree", "class", "role", or nil with no profile of its own.
function Con:ProfileFor(guid, tree, eventRoles)
    local assigned = Con:Assigned(guid)
    if assigned then return assigned, "assigned" end
    local entry = IL.Roster:Get(guid)
    local class, role = entry and entry.class, Con:Role(guid, eventRoles)
    local best, bestFit
    for _, rec in ipairs(Con:Profiles()) do
        if Targeted(rec.d) then
            local fit = Fit(rec.d, class, role, tree)
            if fit and (not bestFit or fit > bestFit) then best, bestFit = rec, fit end
        end
    end
    if not best then return nil end
    return best, bestFit >= 4 and "tree" or bestFit >= 2 and "class" or "role"
end

-- A character's slots in order: their profile's, then those of every profile with no target. Also the profile, why
-- it was chosen, and whether any Everyone profile added slots.
function Con:SlotsFor(guid, tree, eventRoles)
    local profile, why = Con:ProfileFor(guid, tree, eventRoles)
    local slots, everyone = {}, false
    for _, s in ipairs(profile and profile.d.slots or {}) do slots[#slots + 1] = s end
    for _, rec in ipairs(Con:Profiles()) do
        if not Targeted(rec.d) and rec ~= profile then
            for _, s in ipairs(rec.d.slots) do slots[#slots + 1] = s end
            everyone = true
        end
    end
    return slots, profile, why, everyone
end

function Con:WhyText(profile, why, everyone)
    if not profile then
        return everyone and L["Everyone (no class or role profile matches)"] or L["None (no profile matches)"]
    end
    local reason = why == "assigned" and L["assigned by an officer"] or why == "tree" and L["matched by talent tree"]
        or why == "class" and L["matched by class"] or L["matched by role"]
    return format("%s (%s)", profile.d.name, reason)
end

-- The guild members a profile matches right now, by name. Members matched by no targeted profile are listed under
-- the Everyone profiles.
function Con:Matched(id)
    local out, roles = {}, EventRoles()
    local target = Con:Get(id)
    if not target then return out end
    IL.Roster:Each(function(guid)
        local rec = IL.Sync:Get("readiness", guid)
        local profile = Con:ProfileFor(guid, rec and rec.d.tree, roles)
        if profile == target or (not profile and not Targeted(target.d)) then out[#out + 1] = guid end
    end)
    table.sort(out, function(a, b) return IL.Roster:Name(a) < IL.Roster:Name(b) end)
    return out
end

---------------------------------------------------------------------------
-- Reading the game
---------------------------------------------------------------------------
-- Seam (in-game checks "auras" and "raidauras"): auras can't be read in combat or while the client marks them secret.
local function AurasSecret()
    return InCombatLockdown() or C_Secrets.ShouldAurasBeSecret()
end
Con.AurasSecret = AurasSecret

-- Seam: whether one of `spells` is on the unit. Returns the minutes left (0 = no timer) or nil when it isn't there;
-- the second return is true when the answer is secret.
local function BuffOn(unit, spells)
    for _, spell in ipairs(spells) do
        local aura
        if unit == "player" then
            aura = C_UnitAuras.GetPlayerAuraBySpellID(spell)
        else
            aura = C_UnitAuras.GetUnitAuraBySpellID(unit, spell)
        end
        if issecretvalue(aura) then return nil, true end
        if aura then
            local expires = aura.expirationTime
            if issecretvalue(expires) then return nil, true end
            if not expires or expires == 0 then return 0 end
            return math.max(1, math.ceil((expires - GetTime()) / 60))
        end
    end
end

Con.BuffOn = BuffOn

-- Seam (in-game check "weaponbuff"): minutes left on the main hand's oil or stone, or nil.
local function WeaponBuff()
    local has, expiration = GetWeaponEnchantInfo()
    if issecretvalue(has) or issecretvalue(expiration) then return nil, true end
    if not has then return nil end
    return math.max(1, math.ceil((expiration or 0) / 60000))
end

-- Seam (in-game check "talents"): the talent tree with the most points, as its trait group ID and name. Forever has
-- no specializations; a class's trees are groups inside one trait tree.
function Con:Tree()
    local config = C_ClassTalents.GetActiveConfigID()
    local info = config and C_Traits.GetConfigInfo(config)
    local treeID = info and info.treeIDs and info.treeIDs[1]
    if not treeID then return nil end
    local ids, names = {}, {}
    for _, g in ipairs(C_Traits.GetGroupDisplayInfoByTreeID(treeID) or {}) do
        ids[#ids + 1] = g.groupID
        names[g.groupID] = g.displayName
    end
    if #ids == 0 then return nil end
    local best, most = nil, 0
    for _, g in ipairs(C_Traits.GetGroupCurrencyInfo(config, ids) or {}) do
        local c = g.currencyInfos and g.currencyInfos[1]
        if c and c.spent and c.spent > most then best, most = g.traitNodeGroupID, c.spent end
    end
    return best, best and names[best] or nil
end

-- The talent trees guild members of a class have reported: { { id, name } }, by name. The builder's tree picker.
function Con:KnownTrees(class)
    local seen, out = {}, {}
    IL.Sync:Each("readiness", function(rec)
        local entry = IL.Roster:Get(rec.id)
        if entry and entry.class == class and rec.d.tree and rec.d.treeName and not seen[rec.d.tree] then
            seen[rec.d.tree] = true
            out[#out + 1] = { id = rec.d.tree, name = rec.d.treeName }
        end
    end)
    table.sort(out, function(a, b) return a.name < b.name end)
    return out
end

---------------------------------------------------------------------------
-- Slot results
---------------------------------------------------------------------------
-- A slot's result from what was read: minutes (nil = buff not on, 0 = no timer), the item involved, and the number
-- carried (nil = bags not known, as for a member read by the leader only).
local function Evaluate(slot, minutes, item, count)
    local wantBuff, wantStock = slot.count ~= "stock", slot.count ~= "buff"
    local active = wantBuff and minutes ~= nil
    local r = { m = minutes, i = item, n = count }
    if active then
        r.s = (minutes > 0 and minutes < slot.mins) and "expiring" or "active"
    elseif count == nil then
        r.s = wantBuff and "missing" or "unknown"
    else
        r.s = count > 0 and "carried" or "missing"
    end
    local stockOk = not wantStock or (count == nil and wantBuff) or (count ~= nil and count >= math.max(1, slot.min))
    r.ok = (not wantBuff or active) and stockOk
    return r
end
Con.Evaluate = function(_, ...) return Evaluate(...) end

-- Reads this character for a list of slots: { [key] = { m, i, n } }, or nil while a value is secret.
local function ReadSelf(slots)
    local out = {}
    for _, slot in ipairs(slots) do
        local minutes, buffItem, secret
        if slot.type == "weapon" then
            minutes, secret = WeaponBuff()
            if secret then return nil end
        end
        local count, carried = 0, nil
        for _, item in ipairs(slot.items) do
            if minutes == nil and slot.type ~= "weapon" then
                local spells = Con:Spells(item)
                if spells then
                    minutes, secret = BuffOn("player", spells)
                    if secret then return nil end
                    if minutes then buffItem = item end
                end
            end
            local n = C_Item.GetItemCount(item)
            count = count + n
            if n > 0 and not carried then carried = item end
        end
        out[slot.key] = { m = minutes, i = buffItem or carried, n = count }
    end
    return out
end

-- Checks this character against its profile. Returns nil in combat or while auras are secret, else
-- { profile = id or nil, tree, treeName, slots = { [key] = { m, i, n } }, filled, required }.
function Con:CheckSelf()
    if AurasSecret() then return nil end
    local tree, treeName = Con:Tree()
    local slots, profile = Con:SlotsFor(IL.Roster.me, tree)
    local out = ReadSelf(slots)
    if not out then return nil end
    local filled, required = 0, 0
    for _, slot in ipairs(slots) do
        if slot.req then
            required = required + 1
            local r = out[slot.key]
            if Evaluate(slot, r.m, r.i, r.n).ok then filled = filled + 1 end
        end
    end
    return { profile = profile and profile.id, tree = tree, treeName = treeName, slots = out, filled = filled,
        required = required }
end

-- How one profile judges this character right now, whoever it is meant for: the builder's Test on Me. Returns the
-- results in slot order ({ slot, s, m, i, n, ok }), or nil in combat or while auras are secret.
function Con:TestOnMe(id)
    local rec = Con:Get(id)
    if not rec or AurasSecret() then return nil end
    local out = ReadSelf(rec.d.slots)
    if not out then return nil end
    local results = {}
    for _, slot in ipairs(rec.d.slots) do
        local raw = out[slot.key]
        local r = Evaluate(slot, raw.m, raw.i, raw.n)
        r.slot = slot
        results[#results + 1] = r
    end
    return results
end

-- A result as one line of text: "Active (45 min, 2x)", "Carried (2 of 5)", "Missing".
function Con:ResultText(r)
    local parts = {}
    if r.m and r.m > 0 then parts[#parts + 1] = format(L["%d min"], r.m) end
    if r.n and r.n > 0 then
        -- Against the minimum while short of it ("2 of 5"), else just how many ("2x").
        local need = r.slot and r.slot.count ~= "buff" and math.max(1, r.slot.min) or 0
        parts[#parts + 1] = r.n < need and format(L["%d of %d"], r.n, need) or format(L["%dx"], r.n)
    end
    local state = Con.STATE_LABELS[r.s]
    return #parts > 0 and format("%s (%s)", state, table.concat(parts, ", ")) or state
end

-- The units of the group: raid1..n in a raid (the player among them), else the player and party members.
local function GroupUnits()
    local units = {}
    if IsInRaid() then
        for i = 1, GetNumGroupMembers() do units[#units + 1] = "raid" .. i end
    elseif IsInGroup() then
        units[1] = "player"
        for i = 1, GetNumGroupMembers() - 1 do units[#units + 1] = "party" .. i end
    end
    return units
end

Con.GroupUnits = GroupUnits

-- The leader's read of the group's buffs. Returns false in combat or while auras are secret, else the number of
-- members read. A member out of sight (another map, out of range) is recorded as not seen, never as missing a buff.
function Con:ScanRaid()
    if AurasSecret() then return false end
    local roles, now, read = EventRoles(), GetServerTime(), 0
    for _, unit in ipairs(GroupUnits()) do
        local guid = UnitGUID(unit)
        if guid and not issecretvalue(guid) and guid ~= IL.Roster.me and IL.Roster:Get(guid) then
            local result = { ts = now, slots = {} }
            if not UnitIsVisible(unit) then
                result.unseen = true
            else
                local rec = IL.Sync:Get("readiness", guid)
                for _, slot in ipairs((Con:SlotsFor(guid, rec and rec.d.tree, roles))) do
                    if slot.count ~= "stock" and slot.type ~= "weapon" then
                        local found = {}
                        for _, item in ipairs(slot.items) do
                            local spells = Con:Spells(item)
                            if spells and found.m == nil then
                                local minutes, secret = BuffOn(unit, spells)
                                if secret then result.unseen = true end
                                if minutes then found.m, found.i = minutes, item end
                            end
                        end
                        result.slots[slot.key] = found
                    end
                end
            end
            if not result.unseen then read = read + 1 end
            Con.scan[guid] = result
        end
    end
    IL:Changed("readiness")
    return read
end

-- Minutes left now, for a reading of `minutes` taken at `ts`: nil once it has run out.
local function Aged(minutes, ts, now)
    if not minutes or minutes == 0 then return minutes end
    local left = minutes - math.floor((now - ts) / 60)
    return left > 0 and left or nil
end

-- A character's slots as they stand: the raider's own report merged with the leader's scan, the newer buff reading
-- winning. Returns { slots = { { slot, s, m, i, n, ok, src = "self" | "scan" | nil, ts } }, profile, why, everyone,
-- filled, required, reported = the report's time or nil }.
function Con:View(guid, eventRoles)
    local now = GetServerTime()
    local rec = IL.Sync:Get("readiness", guid)
    local report = rec and rec.d.slots and now - rec.d.ts < REPORT_FRESH and rec.d or nil
    local tree = rec and rec.d.tree
    if guid == IL.Roster.me then tree = Con:Tree() end
    local slots, profile, why, everyone = Con:SlotsFor(guid, tree, eventRoles)
    local scan = Con.scan[guid]
    if scan and (scan.unseen or now - scan.ts > REPORT_FRESH) then scan = nil end
    local view = { slots = {}, profile = profile, why = why, everyone = everyone, filled = 0, required = 0,
        reported = report and report.ts }
    for _, slot in ipairs(slots) do
        local a = report and report.slots[slot.key]
        local b = scan and scan.slots[slot.key]
        local r
        if a and b and scan.ts > report.ts then
            r = Evaluate(slot, Aged(b.m, scan.ts, now), b.i or a.i, a.n)
            r.src, r.ts = "scan", scan.ts
        elseif a then
            r = Evaluate(slot, Aged(a.m, report.ts, now), a.i, a.n)
            r.src, r.ts = "self", report.ts
        elseif b then
            r = Evaluate(slot, Aged(b.m, scan.ts, now), b.i, nil)
            r.src, r.ts = "scan", scan.ts
        else
            r = { s = "unknown", ok = false }
        end
        r.slot = slot
        view.slots[#view.slots + 1] = r
        if slot.req then
            view.required = view.required + 1
            if r.ok then view.filled = view.filled + 1 end
        end
    end
    return view
end

-- One slot type's cell in the leader's grid for a view: the worst state among that type's slots, how many are
-- filled, and the results. nil when the character has no slot of the type.
local WORST = { missing = 1, unknown = 2, carried = 3, expiring = 4, active = 5 }
function Con:TypeCell(view, slotType)
    local cell
    for _, r in ipairs(view.slots) do
        if r.slot.type == slotType then
            cell = cell or { ok = 0, total = 0, results = {} }
            cell.total = cell.total + 1
            if r.ok then cell.ok = cell.ok + 1 end
            cell.results[#cell.results + 1] = r
            -- A filled stock slot reads as carried, which is as good as it gets for that slot.
            local rank = r.ok and r.s == "carried" and WORST.active or WORST[r.s]
            if not cell.rank or rank < cell.rank then cell.rank, cell.state = rank, r.s end
        end
    end
    return cell
end

-- What a raider still has to do, as lines of text.
function Con:Todo(view)
    local lines = {}
    for _, r in ipairs(view.slots) do
        local slot = r.slot
        if not r.ok and r.s ~= "unknown" then
            local name = slot.name
            if not slot.req then name = format(L["%s (recommended)"], name) end
            local short = slot.count ~= "buff" and math.max(1, slot.min) - (r.n or 0) or 0
            if slot.count ~= "stock" and r.m == nil and r.s == "carried" then
                lines[#lines + 1] = format(L["Use: %s"], name)
            elseif slot.count ~= "stock" and r.m == nil then
                lines[#lines + 1] = format(L["Missing: %s"], name)
            end
            if short > 0 and r.n ~= nil and (r.n > 0 or slot.count == "stock" or r.m ~= nil) then
                lines[#lines + 1] = format(L["Bring %d more: %s"], short, name)
            end
        elseif r.ok and r.s == "expiring" then
            lines[#lines + 1] = format(L["Expiring soon: %s"], slot.name)
        end
    end
    return lines
end

-- The group's members who are in the guild, the player included.
function Con:GroupGuids()
    local out = {}
    for _, unit in ipairs(GroupUnits()) do
        local guid = UnitGUID(unit)
        if guid and not issecretvalue(guid) and IL.Roster:Get(guid) then out[#out + 1] = guid end
    end
    return out
end

-- Per slot type across the group: { [type] = { ok, total } }, counting required slots.
function Con:Totals(views)
    local totals = {}
    for _, view in pairs(views) do
        for _, r in ipairs(view.slots) do
            if r.slot.req then
                local t = totals[r.slot.type] or { ok = 0, total = 0 }
                totals[r.slot.type] = t
                t.total = t.total + 1
                if r.ok then t.ok = t.ok + 1 end
            end
        end
    end
    return totals
end

-- The lines Post would send: per slot type, who is missing a required slot. Unknown results are left out.
function Con:MissingLines()
    local roles, byType = EventRoles(), {}
    for _, guid in ipairs(Con:GroupGuids()) do
        for _, r in ipairs(Con:View(guid, roles).slots) do
            if r.slot.req and not r.ok and r.s ~= "unknown" then
                local names = byType[r.slot.type] or {}
                byType[r.slot.type] = names
                local name = IL.Roster:Name(guid)
                if not IL.Util.Contains(names, name) then names[#names + 1] = name end
            end
        end
    end
    local lines = {}
    for _, slotType in ipairs(Con.TYPES) do
        local names = byType[slotType]
        if names then
            table.sort(names)
            lines[#lines + 1] = format(L["%s missing: %s"], Con.TYPE_LABELS[slotType], table.concat(names, ", ")):sub(1, 250)
        end
    end
    return lines
end

-- Posts the missing summary to raid (or party) chat, a line every half second. From a button.
function Con:PostMissing()
    local send = C_ChatInfo.SendChatMessage or SendChatMessage
    local lines = Con:MissingLines()
    if #lines == 0 then lines[1] = L["Consumables: nothing missing."] end
    for i, line in ipairs(lines) do
        C_Timer.After((i - 1) * 0.5, function() send(line, IsInRaid() and "RAID" or "PARTY") end)
    end
end

---------------------------------------------------------------------------
-- The builder's helpers
---------------------------------------------------------------------------
-- Seam (in-game check "bagitems"): whether an item is a consumable, from its class with no server query.
local function IsConsumable(item)
    local _, _, _, _, _, classID = C_Item.GetItemInfoInstant(item)
    return classID == Enum.ItemClass.Consumable
end

-- Seam (in-game check "bagitems"): a slot type guessed from a consumable's subclass.
local SUBCLASS_TYPE = { [1] = "potion", [2] = "elixir", [3] = "flask", [4] = "scroll", [5] = "food", [6] = "weapon" }
function Con:GuessType(item)
    local _, _, _, _, _, classID, subClassID = C_Item.GetItemInfoInstant(item)
    return classID == Enum.ItemClass.Consumable and SUBCLASS_TYPE[subClassID] or "other"
end

-- The consumables in this character's bags: { { item, count } }, each item once.
function Con:BagConsumables()
    local seen, out = {}, {}
    for bag = 0, NUM_BAG_SLOTS do
        for slot = 1, C_Container.GetContainerNumSlots(bag) do
            local item = C_Container.GetContainerItemID(bag, slot)
            if item and not seen[item] and IsConsumable(item) then
                seen[item] = true
                out[#out + 1] = { item = item, count = C_Item.GetItemCount(item) }
            end
        end
    end
    return out
end

-- This character's helpful buffs, for linking an item to its buff: { { spell, name, icon } }. Empty while secret.
function Con:MyBuffs()
    local out = {}
    if AurasSecret() then return out end
    for i = 1, 40 do
        local aura = C_UnitAuras.GetAuraDataByIndex("player", i, "HELPFUL")
        if not aura or issecretvalue(aura) or issecretvalue(aura.spellId) then break end
        out[#out + 1] = { spell = aura.spellId, name = aura.name, icon = aura.icon }
    end
    return out
end

-- A profile as a text string for another guild, with the buff links of its items.
function Con:Export(id)
    local rec = Con:Get(id)
    if not rec then return nil end
    local buffs = {}
    for _, s in ipairs(rec.d.slots) do
        for _, item in ipairs(s.items) do buffs[item] = Con:Spells(item) end
    end
    return EXPORT_TAG .. LibDeflate:EncodeForPrint(LibDeflate:CompressDeflate(
        AceSerializer:Serialize({ d = rec.d, buffs = buffs })))
end

-- Creates a profile from an exported string. Buff links come with it for items this guild hasn't linked. Returns
-- the new profile's id, or nil when the text isn't a profile.
function Con:Import(text)
    text = strtrim(text or "")
    if text:sub(1, #EXPORT_TAG) ~= EXPORT_TAG then return nil end
    local packed = LibDeflate:DecodeForPrint(text:sub(#EXPORT_TAG + 1))
    local raw = packed and LibDeflate:DecompressDeflate(packed)
    if not raw then return nil end
    local ok, data = AceSerializer:Deserialize(raw)
    if not ok or type(data) ~= "table" or type(data.d) ~= "table" or not ValidProfile(data.d) then return nil end
    local id = Con:Create(data.d.name)
    if not id then return nil end
    Con:Edit(id, function(d)
        d.classes, d.roles, d.tree, d.treeName = data.d.classes, data.d.roles, data.d.tree, data.d.treeName
        d.slots = data.d.slots
        for _, s in ipairs(d.slots) do s.key = NewKey() end
    end)
    if type(data.buffs) == "table" then
        for item, spells in pairs(data.buffs) do
            if type(item) == "number" and IsIdList(spells, Con.MAX_SPELLS) and not Con:Spells(item) then
                Con:SetSpells(item, spells)
            end
        end
    end
    return id
end

---------------------------------------------------------------------------
-- Raid-day reminder and probes
---------------------------------------------------------------------------
-- On login, on a day with a raid the player is expected at: what is still missing, while there is time to buy it.
local function RaidDayReminder()
    local event = IL.Schedule:NextForMe()
    if not event or event.d.start - GetServerTime() > 12 * 3600 then return end
    local me = IL.Roster.me
    local rec = IL.Sync:Get("readiness", me)
    if not rec or not rec.d.slots then return end
    local lines = Con:Todo(Con:View(me))
    if #lines == 0 then return end
    IL:Print(format(L["Consumables for %s: %s"], event.d.title, table.concat(lines, ". ")))
end

local function Describe(v)
    if issecretvalue(v) then return "<secret>" end
    return v
end

local function RegisterProbes()
    local P = IL.Debug
    P:RegisterProbe("auras", L["Out of combat, with a flask and food buff on: reads your own buffs by index and by spell ID."],
        function(done)
            local d = { secret = C_Secrets.ShouldAurasBeSecret(), combat = InCombatLockdown(), buffs = {} }
            if not AurasSecret() then
                for i = 1, 40 do
                    local aura = C_UnitAuras.GetAuraDataByIndex("player", i, "HELPFUL")
                    if not aura or issecretvalue(aura) or issecretvalue(aura.spellId) then break end
                    local again = C_UnitAuras.GetPlayerAuraBySpellID(aura.spellId)
                    d.buffs[#d.buffs + 1] = { spell = aura.spellId, name = aura.name,
                        expires = Describe(aura.expirationTime), bySpellID = again ~= nil,
                        secrecy = C_Secrets.GetSpellAuraSecrecy(aura.spellId) }
                end
            end
            done(not d.secret, format(L["auras secret %s, %d buffs read"], tostring(d.secret), #d.buffs), d)
        end)
    P:RegisterProbe("raidauras", L["In a group: reads each member's buffs. Run it outside, inside a raid between pulls, and after a wipe."],
        function(done)
            local d = { secret = C_Secrets.ShouldAurasBeSecret(), combat = InCombatLockdown(),
                inInstance = select(1, IsInInstance()), instanceType = select(2, IsInInstance()),
                bySpellID = C_UnitAuras.GetUnitAuraBySpellID ~= nil, units = {} }
            local readable = 0
            if not AurasSecret() then
                for _, unit in ipairs(GroupUnits()) do
                    local u = { visible = UnitIsVisible(unit), buffs = 0 }
                    for i = 1, 40 do
                        local ok, aura = pcall(C_UnitAuras.GetAuraDataByIndex, unit, i, "HELPFUL")
                        if not ok then u.error = tostring(aura) break end
                        if not aura then break end
                        if issecretvalue(aura) or issecretvalue(aura.spellId) then u.secretAura = true break end
                        u.buffs = u.buffs + 1
                        if i == 1 and d.bySpellID then
                            local ok2, again = pcall(C_UnitAuras.GetUnitAuraBySpellID, unit, aura.spellId)
                            u.bySpellID = ok2 and again ~= nil and not issecretvalue(again) or false
                            if not ok2 then u.error = tostring(again) end
                        end
                    end
                    if u.buffs > 0 then readable = readable + 1 end
                    d.units[#d.units + 1] = u
                end
            end
            done(readable > 0, format(L["auras secret %s, %d of %d members readable"], tostring(d.secret), readable,
                #d.units), d)
        end)
    P:RegisterProbe("weaponbuff", L["With an oil or stone on your weapon: reads the weapon buff."], function(done)
        local d = { GetWeaponEnchantInfo() }
        for i, v in ipairs(d) do d[i] = Describe(v) end
        done(d[1] == true, format(L["weapon buff %s, %s ms left"], tostring(d[1]), tostring(d[2])), d)
    end)
    P:RegisterProbe("talents", L["Anywhere: reads the talent tree with the most points."], function(done)
        local tree, name = Con:Tree()
        done(tree ~= nil, format(L["talent tree %s (%s)"], tostring(name), tostring(tree)), { tree = tree, name = name })
    end)
    P:RegisterProbe("bagitems", L["Anywhere, carrying consumables (use one first): reads each bag item's class, counts and use spell."],
        function(done)
            local d, seen, consumables = { items = {} }, {}, 0
            local buffs = {}
            for _, b in ipairs(Con:MyBuffs()) do buffs[b.spell] = true end
            for bag = 0, NUM_BAG_SLOTS do
                for slot = 1, C_Container.GetContainerNumSlots(bag) do
                    local item = C_Container.GetContainerItemID(bag, slot)
                    if item and not seen[item] and #d.items < 80 then
                        seen[item] = true
                        local _, _, _, _, _, classID, subClassID = C_Item.GetItemInfoInstant(item)
                        local spellName, spell = C_Item.GetItemSpell(item)
                        if classID == Enum.ItemClass.Consumable then consumables = consumables + 1 end
                        d.items[#d.items + 1] = { item = item, class = classID, subclass = subClassID,
                            count = C_Item.GetItemCount(item), withBank = C_Item.GetItemCount(item, true),
                            withUses = C_Item.GetItemCount(item, false, true), spell = spell, spellName = spellName,
                            spellIsBuff = spell and buffs[spell] or false }
                    end
                end
            end
            done(consumables > 0, format(L["%d bag items, %d consumables"], #d.items, consumables), d)
        end)
    P:RegisterProbe("cursor", L["Pick up an item from your bags within 20 seconds: reads what the cursor holds."],
        function(done)
            local tries = 0
            C_Timer.NewTicker(0.5, function(ticker)
                tries = tries + 1
                local kind, id, link = GetCursorInfo()
                if kind or tries >= 40 then
                    ticker:Cancel()
                    done(kind == "item", format(L["cursor holds %s %s"], tostring(kind), tostring(id)),
                        { kind = kind, id = id, link = link })
                end
            end)
        end)
end

function Con:OnGuildReady()
    RegisterProbes()
    C_Timer.After(20, RaidDayReminder)
end
