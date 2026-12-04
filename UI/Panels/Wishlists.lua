-- Wishlists: your list per raid (or endgame dungeon) and character (add by item link or ID, or browse a dungeon's
-- loot from ForeverDungeonJournal; reorder, BiS, note), and anyone else's.
local _, IL = ...
local L = IL.L
local UI = IL.UI
local W = IL.Wishlist
local P = { raid = "hyjal" }

local function Char() return P.char or IL.Roster.me end
local function Mine() return IL.Roster:SameMain(Char(), IL.Roster.me) end

local DL = IL.DungeonLoot

-- A list's name: a raid's, or an endgame dungeon's (Modules/DungeonLoot.lua).
local function ListName(key) return DL:Name(key) or IL.RaidName(key) end

-- The item's link once the game has its data; until then a plain link, which still opens the tooltip.
-- Where a known drop's chance comes from (Modules/RaidLoot.lua).
local KNOWN_SOURCE = {
    guild = L["How often it dropped on the kills members' addons recorded, pugs included."],
    forever = L["Drop chance seen in Forever. Data from ForeverDB.net (https://foreverdb.net)."],
    classic = L["Drop chance from Classic's data; it may differ in Forever. Data from ForeverDB.net (https://foreverdb.net)."],
}

local function ItemLink(id)
    return select(2, C_Item.GetItemInfo(id)) or ("item:" .. id)
end

-- What to show for an item: its link, or before the game has loaded it, the journal's name in its quality colour.
local function ItemLabel(id)
    local link = select(2, C_Item.GetItemInfo(id))
    if link then return link end
    local j = DL:Item(id) or IL.RaidLoot:ItemInfo(id)
    if j then
        local r, g, b = C_Item.GetItemQualityColor(j.quality)
        return j.name, r, g, b
    end
    return "item:" .. id
end

---------------------------------------------------------------------------
-- Loot browser: a dungeon's bosses and their drops from the journal. Clicking an item adds it to the wishlist being
-- shown, or takes it off again.
---------------------------------------------------------------------------
local B = {}

local function OnList(id)
    for _, it in ipairs(W:Items(Char(), P.raid)) do
        if it.id == id then return true end
    end
    return false
end

local function RefreshBrowser()
    if not B.win or not B.win:IsShown() then return end
    if not DL:IsDungeon(P.raid) or not Mine() then
        B.win:Hide()
        return
    end
    B.win.title:SetText(format(L["%s Loot"], ListName(P.raid)))
    local rows = {}
    for _, boss in ipairs(DL:Bosses(P.raid) or {}) do
        for _, it in ipairs(boss.loot) do
            rows[#rows + 1] = { id = it.id, boss = boss.name, slot = it.slot }
        end
    end
    B.list:SetRows(rows)
    local max = IL.Settings:Get("wishMax")
    local n = #W:Items(Char(), P.raid)
    B.count:SetText(max > 0 and format(L["%d of %d items on your list"], n, max) or format(L["%d items on your list"], n))
end

local function ToggleItem(r)
    if OnList(r.id) then
        W:Remove(Char(), P.raid, r.id)
    elseif not W:Add(Char(), P.raid, r.id) then
        IL:Print(L["Couldn't add it: already listed, or the list is full."])
    end
end

local function CreateBrowser()
    local win = CreateFrame("Frame", "IronLedgerLootBrowser", UIParent, "BackdropTemplate")
    B.win = win
    win:SetSize(620, 480)
    win:SetPoint("CENTER", 120, 0)
    UI:Layer(win, "child")
    win:SetClampedToScreen(true)
    win:SetMovable(true)
    win:EnableMouse(true)
    win:RegisterForDrag("LeftButton")
    win:SetScript("OnDragStart", win.StartMoving)
    win:SetScript("OnDragStop", win.StopMovingOrSizing)
    UI:Skin(win, "window", true)
    UI:RegisterDialog(win)
    tinsert(UISpecialFrames, "IronLedgerLootBrowser")
    win.title = UI:Text(win, "title")
    win.title:SetPoint("TOPLEFT", 10, -8)
    local close = UI:Button(win, "X", 22, 20, function() win:Hide() end)
    close:SetPoint("TOPRIGHT", -6, -6)
    UI:WindowChrome(win, win.title, close) -- the game's title bar and close button under its art
    local hint = UI:Text(win, "small")
    hint:SetPoint("TOPLEFT", 10, -32)
    hint:SetText(L["Click an item to add it to your wishlist, or click again to take it off. From ForeverDungeonJournal."])
    hint:SetTextColor(unpack(UI.colors.dim))
    B.list = UI:List(win, {
        sortable = true,
        rowHeight = 20,
        columns = {
            { title = "", width = 24, get = function(r)
                return OnList(r.id) and "|TInterface\\Buttons\\UI-CheckBox-Check:16|t" or ""
            end },
            { title = L["Item"], width = 0, get = function(r) return ItemLabel(r.id) end, link = function(r) return ItemLink(r.id) end },
            { title = L["Slot"], width = 140, get = function(r) return r.slot, unpack(UI.colors.light) end },
            { title = L["Boss"], width = 170, get = function(r) return r.boss, unpack(UI.colors.light) end },
        },
        onClick = ToggleItem,
    })
    B.list:SetPoint("TOPLEFT", 8, -50)
    B.list:SetPoint("BOTTOMRIGHT", -8, 32)
    B.count = UI:Text(win, "small")
    B.count:SetPoint("BOTTOMLEFT", 10, 12)
end

local function OpenBrowser()
    if not B.win then CreateBrowser() end
    B.win:Show()
    RefreshBrowser()
end

local function AddFromText(text)
    local id = IL.Util.ItemID(text) or tonumber(text)
    if not id then
        IL:Print(L["Pick an item from the list as you type its name, shift-click an item or type an item ID."])
        return
    end
    if not W:Add(Char(), P.raid, id) then IL:Print(L["Couldn't add it: already listed, or the list is full."]) end
end

local function RowMenu(r)
    local listId = Char() .. ":" .. P.raid
    local items = {}
    if Mine() then
        items[#items + 1] = { text = L["Move Up"], onSelect = function() W:Move(Char(), P.raid, r.id, -1) end }
        items[#items + 1] = { text = L["Move Down"], onSelect = function() W:Move(Char(), P.raid, r.id, 1) end }
        items[#items + 1] = { text = r.bis and L["Not Best in Slot"] or L["Best in Slot"], onSelect = function()
            W:Update(Char(), P.raid, r.id, { bis = not r.bis or nil })
        end }
        items[#items + 1] = { text = L["Note..."], onSelect = function()
            UI:Prompt(L["Item Note"], L["Note on this item"], r.note or "", function(text) W:Update(Char(), P.raid, r.id, { note = text }) end)
        end }
        items[#items + 1] = { text = L["Remove"], onSelect = function() W:Remove(Char(), P.raid, r.id) end }
    end
    if IL.Perm:Me("loot.edit") then
        items[#items + 1] = { text = L["Officer Comment..."], onSelect = function()
            UI:Prompt(L["Officer Comment"], L["Officer comment (empty to remove)"], W:Comment(listId, r.id) or "", function(text)
                W:SetComment(listId, r.id, text)
            end)
        end }
    end
    if #items > 0 then UI:OpenMenu(P.list, items, 180) end
end

UI:RegisterPanel({
    id = "wishlists", group = "loot", title = L["Wishlists"], order = 21,
    listens = { "wishlists", "wishComments", "drops", "altLinks" },
    build = function(f)
        local head = UI:Heading(f, L["Wishlist"])
        head:SetPoint("TOPLEFT", 4, -4)
        P.raidDD = UI:Dropdown(f, 190, 22, function() return ListName(P.raid) end, function()
            local items = { { text = L["Raids"], header = true } }
            for _, r in ipairs(IL.RAIDS) do
                items[#items + 1] = { text = "  " .. r.name, checked = P.raid == r.key, onSelect = function() P.raid = r.key; P.refresh() end }
            end
            -- Endgame dungeons, when ForeverDungeonJournal is installed.
            if DL:Available() then
                items[#items + 1] = { text = L["Dungeons"], header = true }
                for _, d in ipairs(DL:Dungeons()) do
                    items[#items + 1] = { text = "  " .. d.name, checked = P.raid == d.key,
                        onSelect = function() P.raid = d.key; P.refresh() end }
                end
            end
            return items
        end)
        P.raidDD:SetPoint("TOPLEFT", 4, -26)
        P.charDD = UI:Dropdown(f, 180, 22, function() return IL.Roster:Colored(Char()) end, function()
            local items = {}
            for _, guid in ipairs(IL.Roster:Chars(IL.Roster:Main(IL.Roster.me))) do
                items[#items + 1] = { text = IL.Roster:Colored(guid), icon = UI.ClassIcon(guid), checked = Char() == guid, onSelect = function() P.char = guid; P.refresh() end }
            end
            items[#items + 1] = { text = L["Someone Else's..."], onSelect = function()
                UI:AskMember(L["Show Wishlist"], L["Show whose wishlist?"], function(guid) P.char = guid; P.refresh() end)
            end }
            return items
        end)
        P.charDD:SetPoint("LEFT", P.raidDD, "RIGHT", 6, 0)
        P.add = UI:Edit(f, 220, 22, { onEnter = function(text) AddFromText(text) end, links = true })
        P.add:SetPoint("LEFT", P.charDD, "RIGHT", 6, 0)
        UI:ItemSuggest(P.add, function(id)
            P.add:SetText("")
            if not W:Add(Char(), P.raid, id) then IL:Print(L["Couldn't add it: already listed, or the list is full."]) end
        end, { first = function(typed) return IL.RaidLoot:KnownByName(typed) end })
        P.browse = UI:Button(f, L["Browse Loot"], 110, 22, OpenBrowser)
        P.browse:SetPoint("LEFT", P.add, "RIGHT", 8, 0)
        UI:Tooltip(P.browse, L["This dungeon's loot, from ForeverDungeonJournal."])
        UI:Tooltip(P.add, L["Type part of an item's name and pick it, or shift-click an item or type an ID, then Enter"])
        P.list = UI:List(f, {
            columns = {
                { title = "#", width = 30, get = function(r) return tostring(r.rank) end },
                { title = L["Item"], width = 240, get = function(r) return ItemLabel(r.id) end, link = function(r) return ItemLink(r.id) end },
                { title = L["BiS"], width = 40, get = function(r) return r.bis and UI.Color("gold", "*") or "" end },
                { title = L["Added"], width = 90, get = function(r) return IL.Time.Ago(r.added), 0.7, 0.7, 0.7 end },
                { title = L["Note"], width = 0, get = function(r)
                    local c = W:Comment(Char() .. ":" .. P.raid, r.id)
                    return (r.note or "") .. (c and ("  " .. UI:AccentCode() .. L["Officer:"] .. " " .. c .. "|r") or "")
                end },
            },
            onClick = RowMenu,
        })
        P.list:SetPoint("TOPLEFT", 4, -54)
        P.list:SetPoint("RIGHT", -4, 0)
        P.list:SetPoint("BOTTOM", 0, 190)
        P.count = UI:Text(f, "small")
        P.count:SetPoint("TOPLEFT", P.list, "BOTTOMLEFT", 2, -4)

        local kHead = UI:Heading(f, L["Known Drops (Click to Add)"])
        kHead:SetPoint("TOPLEFT", P.list, "BOTTOMLEFT", 0, -24)
        P.known = UI:List(f, {
            columns = {
                { title = L["Boss"], width = 150, get = function(r) return r.boss end },
                { title = L["Item"], width = 0, get = function(r) return ItemLabel(r.id) end,
                    link = function(r) return ItemLink(r.id) end },
                { title = L["Drops"], width = 110, get = function(r)
                    local text, kind = IL.RaidLoot:Chance(r)
                    if kind == "guild" then return text, unpack(UI.colors.good) end
                    return text, unpack(UI.colors.dim)
                end },
            },
            onClick = function(r) if Mine() then W:Add(Char(), P.raid, r.id) end end,
            tooltip = function(tt, r)
                local _, kind = IL.RaidLoot:Chance(r)
                if kind then tt:AddLine(KNOWN_SOURCE[kind], 1, 1, 1, true) end
                if kind == "guild" then
                    tt:AddLine(format(L["%d of the %d kills were guild runs."], r.guildKills, r.kills), 0.75, 0.75, 0.75)
                end
            end,
        })
        P.known:SetPoint("TOPLEFT", kHead, "BOTTOMLEFT", 0, -6)
        P.known:SetPoint("BOTTOMRIGHT", -4, 4)
        P.frame = f
    end,
    refresh = function() P.refresh() end,
})

function P.refresh()
    if not P.frame then return end
    P.raidDD:Refresh()
    P.charDD:Refresh()
    local rows = {}
    for i, it in ipairs(W:Items(Char(), P.raid)) do
        rows[#rows + 1] = { rank = i, id = it.id, bis = it.bis, note = it.note, added = it.added }
    end
    P.list:SetRows(rows)
    P.list.empty:SetText(Mine() and L["Your list is empty. Add items above or from the known drops below."] or L["No items."])
    local max = IL.Settings:Get("wishMax")
    P.count:SetText(max > 0 and format(L["%d of %d items"], #rows, max) or format(L["%d items"], #rows))
    P.add:SetShown(Mine())
    P.browse:SetShown(Mine() and DL:IsDungeon(P.raid))
    P.known:SetRows(IL.RaidLoot:Known(P.raid))
    RefreshBrowser()
end
