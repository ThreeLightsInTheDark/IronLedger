--[[
Widgets that know about the guild: the guild's crest, a member's name with class color and badges, and the raid
team dropdown. The general widgets are the library's (Libs/ThreeLightsLib).
]]
local _, IL = ...
local L = IL.L
local UI = IL.UI

-- The guild's emblem as the guild window draws it, size pixels square; the addon's icon when the guild has no tabard.
-- Call :Draw() to (re)draw it once the guild's tabard is known.
function UI:GuildCrest(parent, size)
    local c = CreateFrame("Frame", nil, parent)
    c:SetSize(size, size)
    c.circle = c:CreateTexture(nil, "BACKGROUND", nil, 1)
    c.circle:SetAllPoints()
    c.emblem = c:CreateTexture(nil, "ARTWORK")
    c.emblem:SetPoint("CENTER", c.circle, "CENTER", 0, -1)
    c.emblem:SetSize(size * 26 / 28, size * 30 / 28)
    c.ring = c:CreateTexture(nil, "OVERLAY")
    c.ring:SetSize(size, size * 27.5 / 28)
    c.ring:SetPoint("TOP", c.circle, "TOP", 0, -1)
    c.book = c:CreateTexture(nil, "ARTWORK")
    c.book:SetAllPoints()
    c.book:SetTexture("Interface\\AddOns\\IronLedger\\Media\\icon")
    function c:Draw()
        self.circle:SetTexture("Interface\\GuildFrame\\GuildFrame")
        self.circle:SetTexCoord(0.63183594, 0.69238281, 0.61914063, 0.74023438)
        self.ring:SetTexture("Interface\\GuildFrame\\GuildFrame")
        self.ring:SetTexCoord(0.63183594, 0.69238281, 0.74414063, 0.86523438)
        local info = IsInGuild() and C_GuildInfo.GetGuildTabardInfo("player")
        local drawn = info and info.emblemFileID
            and pcall(SetLargeGuildTabardTextures, "player", self.emblem, self.circle, self.ring, info)
        self.circle:SetShown(drawn and true or false)
        self.ring:SetShown(drawn and true or false)
        self.emblem:SetShown(drawn and true or false)
        self.book:SetShown(not drawn)
    end
    return c
end

-- A class's icon from its token ("PRIEST").
function UI.ClassTokenIcon(class)
    return "Interface\\Icons\\ClassIcon_" .. class:sub(1, 1) .. class:sub(2):lower()
end

-- A character's class icon, or nil when the roster doesn't know its class.
function UI.ClassIcon(guid)
    local entry = IL.Roster:Get(guid)
    return entry and entry.class and UI.ClassTokenIcon(entry.class) or nil
end

-- Class counts ({ [token] = n }) sorted most first: { { class, n } }.
local function SortedClasses(classes)
    local list = {}
    for class, n in pairs(classes) do list[#list + 1] = { class = class, n = n } end
    table.sort(list, function(a, b)
        if a.n ~= b.n then return a.n > b.n end
        return a.class < b.class
    end)
    return list
end

-- Class counts on one line as icons with numbers, most first.
function UI.ClassCounts(classes)
    local parts = {}
    for _, c in ipairs(SortedClasses(classes)) do
        parts[#parts + 1] = "|T" .. UI.ClassTokenIcon(c.class) .. ":14:14:0:0:64:64:5:59:5:59|t" .. c.n
    end
    return table.concat(parts, "  ")
end

-- Class counts as tooltip lines: icon, class name in its color, number.
function UI.ClassCountLines(tt, classes)
    for _, c in ipairs(SortedClasses(classes)) do
        local name = LOCALIZED_CLASS_NAMES_MALE[c.class] or c.class
        local color = RAID_CLASS_COLORS[c.class]
        tt:AddDoubleLine("|T" .. UI.ClassTokenIcon(c.class) .. ":14:14:0:0:64:64:5:59:5:59|t " .. name, tostring(c.n),
            color and color.r or 1, color and color.g or 1, color and color.b or 1, 1, 1, 1)
    end
end

-- A name with its class icon inline, for text that lists several players in one line (cropped like the list's icons).
function UI.IconName(guid)
    local icon = UI.ClassIcon(guid)
    return (icon and ("|T" .. icon .. ":16:16:0:0:64:64:5:59:5:59|t ") or "") .. IL.Roster:Colored(guid)
end

local OFFLINE = { 0.35, 0.35, 0.35 }

-- The online dot's color: green online, grey offline.
function UI.OnlineColor(guid)
    return IL.Roster:IsOnline(guid) and UI.colors.good or OFFLINE
end

-- The mark after the name of a character who is no longer in the guild's roster, and the line that explains it.
UI.GONE_MARK = "|TInterface\\RaidFrame\\ReadyCheck-NotReady:12:12|t"
function UI.GoneLine(tip, guid)
    if IL.Roster:Get(guid) then return false end
    tip:AddLine(IL.Roster:Name(guid), 1, 1, 1)
    tip:AddLine(L["No longer in the guild's roster."], 1, 0.4, 0.4, true)
    return true
end

-- A UI:List column for a player: class icon with an online dot, then the name in class color, as on the roster
-- builder's cards. guidOf(row) gives the character (nil for none). opts.label: the name with alt and trial badges
-- (UI:PlayerLabel); opts.fallback(row): the text when guidOf gives nil.
function UI:PlayerColumn(title, width, guidOf, opts)
    opts = opts or {}
    return {
        title = title, width = width,
        get = function(r)
            local guid = guidOf(r)
            if guid then
                local text = opts.label and UI:PlayerLabel(guid) or IL.Roster:Colored(guid)
                return IL.Roster:Get(guid) and text or (text .. " " .. UI.GONE_MARK)
            end
            if opts.fallback then return opts.fallback(r) end
            return ""
        end,
        portrait = function(r)
            local guid = guidOf(r)
            if guid then return UI.ClassIcon(guid), UI.OnlineColor(guid) end
        end,
    }
end

-- Player name with class color and badges for alts and trials.
function UI:PlayerLabel(guid)
    local text = IL.Roster:Colored(guid)
    if IL.Roster:IsAlt(guid) then
        text = text .. " " .. UI.Color("dim", "(" .. format(L["alt of %s"], IL.Roster:Name(IL.Roster:Main(guid))) .. ")")
    end
    if IL.Perm:IsTrial(guid) then text = text .. " " .. UI.Color("warn", "[" .. L["Trial"] .. "]") end
    return text
end

-- A dropdown of the guild's raid teams. get() returns the chosen team's id (nil for none); set(id) takes a new
-- choice. opts.none: the label of a first entry that chooses no team ("All Teams"). opts.empty: the button's text
-- while nothing is chosen and there is no such entry.
-- opts.filter(team record): only teams it returns true for are listed.
function UI:TeamDropdown(parent, w, get, set, opts)
    opts = opts or {}
    return UI:Dropdown(parent, w, 22, function()
        local id = get()
        return id and IL.Teams:Name(id) or opts.none or opts.empty or L["Choose a Team"]
    end, function()
        local id, items = get(), {}
        if opts.none then items[1] = { text = opts.none, checked = id == nil, onSelect = function() set(nil) end } end
        for _, t in ipairs(IL.Teams:List()) do
            if not opts.filter or opts.filter(t) then
                items[#items + 1] = { text = t.d.name, checked = id == t.id, onSelect = function() set(t.id) end }
            end
        end
        return items
    end)
end
