-- UI smoke test: every window and page builds, shows and refreshes without a Lua error, for the Guild Master (who
-- sees every page) and for a plain member. Frames are fakes (tests/uistub.lua), so this checks the code runs, not
-- how it looks.
local UIStub = require("uistub")

local ROOT = (debug.getinfo(1, "S").source:match("^@(.*)/tests/") or ".")

-- The UI files in .toc order: everything the logic tests leave out.
local function UiFiles()
    local files = {}
    for line in io.lines(ROOT .. "/IronLedger.toc") do
        local path = line:gsub("\r", ""):gsub("\\", "/")
        if path:match("%.lua$") and (path:match("^UI/") or path:match("^Libs/ThreeLightsLib/")) then files[#files + 1] = path end
    end
    return files
end

-- Game functions and values the UI calls that the logic stub doesn't have.
local function UiApi(c)
    local function noop() end
    local api = {
        UISpecialFrames = {}, StaticPopupDialogs = {}, StaticPopup_Show = noop, PlaySound = noop, ReloadUI = noop,
        SOUNDKIT = setmetatable({}, { __index = function() return 1 end }),
        STANDARD_TEXT_FONT = "Fonts\\FRIZQT__.TTF",
        GetCursorPosition = function() return 400, 300 end,
        GetScreenWidth = function() return 1920 end, GetScreenHeight = function() return 1080 end,
        IsShiftKeyDown = function() return false end, IsControlKeyDown = function() return false end,
        IsAltKeyDown = function() return false end, IsModifiedClick = function() return false end,
        hooksecurefunc = noop, unpack = unpack, select = select, type = type, ipairs = ipairs, next = next,
        tostring = tostring, math = math, table = table, format = string.format, error = error, pcall = pcall,
        FauxScrollFrame_GetOffset = function() return 0 end, FauxScrollFrame_Update = noop,
        FauxScrollFrame_OnVerticalScroll = noop, FauxScrollFrame_SetOffset = noop,
        GetGuildTabardFiles = noop, GetGuildLogoInfo = noop, SetLargeGuildTabardTextures = noop,
        SetSmallGuildTabardTextures = noop,
        ChatEdit_GetActiveWindow = noop, ChatEdit_InsertLink = noop, ChatFrame_OpenChat = noop,
        HandleModifiedItemClick = noop, SetItemRef = noop,
        GetItemInfo = noop, GetItemInfoInstant = noop, GetItemIcon = noop, GetItemQualityColor = function()
            return 1, 1, 1, "ffffffff"
        end,
        GetCoinTextureString = function(n) return tostring(n) end,
        GetMoney = function() return 0 end,
        GameFontNormal = {}, GameFontHighlight = {}, GameFontHighlightSmall = {}, GameFontDisable = {},
        UnitLevel = function() return 60 end, GetMaxPlayerLevel = function() return 60 end,
        GetRealZoneText = function() return "" end,
        LOCALIZED_CLASS_NAMES_MALE = setmetatable({}, { __index = function(_, k) return k end }),
        CLASS_SORT_ORDER = { "WARRIOR", "PALADIN", "HUNTER", "ROGUE", "PRIEST", "SHAMAN", "MAGE", "WARLOCK", "DRUID" },
        Settings = { RegisterAddOnCategory = noop, RegisterCanvasLayoutCategory = noop },
        -- The game's art, for the Forever skin.
        C_Texture = { GetAtlasInfo = function() return { width = 32, height = 32 } end },
        NineSliceUtil = { ApplyLayoutByName = noop },
        -- Key bindings: none set.
        GetBindingKey = noop, GetBindingText = function(key) return key end, GetBindingAction = function() return "" end,
        GetBindingName = function(action) return action end, SetBinding = function() return true end,
        SaveBindings = noop, GetCurrentBindingSet = function() return 1 end,
        DoReadyCheck = noop,
    }
    for k, v in pairs(api) do
        if rawget(c.api, k) == nil then c.api[k] = v end
    end
    -- Fields missing from the tables the logic stub already has.
    local extra = { C_GuildInfo = { GetGuildTabardInfo = noop }, C_Item = { GetItemNameByID = noop,
        GetItemQualityColor = function() return 1, 1, 1 end, GetItemInfo = noop, GetItemInfoInstant = noop,
        GetItemIconByID = noop } }
    for name, fields in pairs(extra) do
        for k, v in pairs(fields) do
            if c.api[name][k] == nil then c.api[name][k] = v end
        end
    end
end

-- Loads the UI into a booted client and returns its UI table, the panel ids and the widgets made.
local function LoadUi(c)
    UiApi(c)
    local widgets = UIStub.install(c)
    local ids = {}
    for _, file in ipairs(UiFiles()) do
        c:Load(file, c.IL)
        local UI = c.IL.UI
        if UI and UI.RegisterPanel and not UI.registerWrapped then
            UI.registerWrapped = true
            local register = UI.RegisterPanel
            UI.RegisterPanel = function(self, def)
                ids[#ids + 1] = def.id
                return register(self, def)
            end
        end
    end
    return c.IL.UI, ids, widgets
end

local function OpenEverything(w, c)
    local UI, ids = LoadUi(c)
    truthy(#ids > 10, "panels registered")
    UI:Open()
    for _, id in ipairs(ids) do
        UI:ShowPanel(id)
        w:Advance(1)
    end
    -- A change to every dataset refreshes whichever page listens for it.
    for _, id in ipairs(ids) do
        UI:ShowPanel(id)
        UI.Refresh()
    end
    c.IL.Options:Open()
    for _, key in ipairs({ "general", "main", "personal", "appearance", "theme", "size", "quickbuttons", "quick", "quickkeys",
        "guild", "about" }) do
        c.IL.Options:Select(key)
    end
    c.IL.Options:Refresh()
    UI:ApplySkin()
    -- Every skin in turn, each with every page drawn again under it, then back to the first.
    for _, key in ipairs(UI.skinOrder) do
        UI.SetOpt("skin", key)
        UI:ApplySkin()
        for _, id in ipairs(ids) do UI:ShowPanel(id) end
        c.IL.Options:Refresh()
    end
    UI.SetOpt("skin", UI.skinOrder[1])
    UI:ApplySkin()
    w:Advance(2)
    return UI, ids
end

test("every page and the options window open for the Guild Master", function(w)
    local c = w:Guild(2)
    OpenEverything(w, c[1])
end)

test("every page a plain member can see opens", function(w)
    local c = w:Guild(2)
    OpenEverything(w, c[3])
end)

-- Clicking every button on every page opens the forms, menus and dialogs behind them.
test("every visible button on every page can be clicked", function(w)
    local c = w:Guild(2)
    local UI, ids, widgets = LoadUi(c[1])
    UI:Open()
    local clicked = {}
    for _, id in ipairs(ids) do
        UI:ShowPanel(id)
        -- Not the debug page: its buttons run probes of the real game API, which the stub doesn't fake.
        local n = id == "debug" and 0 or #widgets  -- clicking makes more widgets; only the ones on the page are clicked
        for i = 1, n do
            local b = widgets[i]
            if b.kind == "Button" and not clicked[b] and b.scripts.OnClick and b:IsVisible() and b.enabled then
                clicked[b] = true
                b:Click()
                w:Advance(0.1)
                UI:Open()  -- a close button may have hidden the window
                UI:ShowPanel(id)
            end
        end
    end
end)

-- With a stand-in for EllesmereUI's skinning facade, its skin is offered, adopted at login and paints every page.
test("the EllesmereUI skin paints every page through EllesmereUI's facade", function(w)
    local c = w:Guild(2)[1]
    local function noop() end
    local painted = 0
    local function Paint() painted = painted + 1 end
    c.api.EllesmereUI = { RegisterSkin = function(_, ready)
        ready({ IsEnabled = function() return true end, GetAccentColor = function() return 0.1, 0.8, 0.6 end,
            GetFont = function() return "Fonts\\FRIZQT__.TTF", "" end, OnLooksChanged = noop,
            Shell = Paint, Button = Paint, Checkbox = Paint, EditBox = Paint })
    end }
    local UI = OpenEverything(w, c)
    truthy(UI:SkinAvailable("ellesmere"), "the skin is offered")
    truthy(painted > 10, "EllesmereUI painted windows and buttons")
    truthy(UI.skins.ellesmere.needsReload, "leaving the skin offers a reload")
end)

test("the window opens before the guild is set up", function(w)
    local gm = w:AddClient("Kaelith", { rank = 0 })
    w:Advance(2)
    local UI = LoadUi(gm)
    UI:Open()
    UI:Toggle()
    UI:Toggle()
end)

-- Dialogs, forms and menus: the shared pieces, driven directly.
test("dialogs, forms, menus, lists and suggestions build and run", function(w)
    local c = w:Guild(2)
    local UI = LoadUi(c[1])
    local UIParent = c[1].env.UIParent
    local yes
    UI:Confirm("Delete Team", "Delete this team?", function() yes = true end)
    c[1].env.IronLedgerDialog.ok:Click()
    truthy(yes, "confirm runs its action")
    local typed
    UI:Prompt("Rename", "New name:", "Old", function(text) typed = text end)
    c[1].env.IronLedgerDialog.edit:SetText("New")
    c[1].env.IronLedgerDialog.ok:Click()
    eq(typed, "New", "prompt hands back the typed text")

    local win = UI:FormWindow("IronLedgerTestForm", "Test", 400, 300)
    local form = UI:Form(win, 100)
    local name = form:Edit("Name", 200)
    local kind = form:Dropdown("Kind", 200, function() return "A" end, function()
        return { { text = "Heading", header = true }, { text = "A", checked = true }, { text = "B" } }
    end)
    local fee = form:Money("Fee")
    form:Multiline("Notes", 200, 60)
    form:Check("Pinned")
    form:Note(2):SetText("A note.")
    form:Buttons("Save", function() end)
    fee:SetCopper(12345)
    eq(fee:GetCopper(), 12345, "money input keeps gold, silver and copper")
    name:SetText("x")
    kind:Click()
    UI:CloseMenu()

    local picked
    local eb = UI:Edit(UIParent, 200, 22, { placeholder = "Search" })
    UI:Suggest(eb, function(text) return { { label = text .. "1", value = 1 }, { label = text .. "2", value = 2 } } end,
        function(match) picked = match.value end)
    eb:SetFocus()
    eb:SetText("ab")
    w:Advance(1)

    local voted
    local list = UI:List(UIParent, { rowHeight = 20, columns = {
        { title = "Name", width = 120, get = function(item) return item.name end },
        { title = "Count", width = 60, get = function(item) return item.n end },
        { title = "", width = 70, button = function(item)
            if item.n == 2 then return nil end
            return item.on and "Voted" or "Vote", true, item.on
        end, onClick = function(item) voted = item.name end },
    } })
    list:SetSize(300, 200)
    list:SetRows({ { name = "One", n = 1, on = true }, { name = "Two", n = 2 } })
    falsy(picked, "nothing picked without a click")
    -- The stub doesn't size frames from their anchors: give the rows the list's width.
    for _, row in ipairs(list.rows) do row:SetWidth(280) end
    list:Refresh()
    local b1, b2 = list.rows[1].buttons[3], list.rows[2].buttons[3]
    truthy(b1:IsShown(), "a row with a label has its button")
    eq(b1.text:GetText(), "Voted", "button label")
    truthy(b1.selected, "selected look")
    falsy(b2:IsShown(), "a row without a label has none")
    b1:Click()
    eq(voted, "One", "the button's click gets its row")
end)

-- The consumables builder and the readiness grid with data behind them: a profile with slots and items, a report,
-- a scan, and every button on both pages clicked.
test("the consumables builder and the readiness grid run with profiles, reports and a scan", function(w)
    local c = w:Guild(2)
    local gm, member = c[1], c[2]
    local C = gm.IL.Consumables
    w.itemClass = { [13510] = { 0, 3 }, [21023] = { 0, 5 } }
    w.itemSpells = { [13510] = 17626 }
    local id = C:Create("Everyone")
    C:Edit(id, function(d)
        local flask, food = C:NewSlot("flask"), C:NewSlot("food")
        flask.items, flask.count = { 13510 }, "both"
        food.items = { 21023 }
        d.slots = { flask, food }
    end)
    C:SetSpells(13510, { 17626 })
    local targeted = C:Create("Tanks")
    C:Edit(targeted, function(d) d.roles = { tank = true } end)
    gm.raid, member.raid = "R", "R"
    gm.items, gm.buffs = { [13510] = 2, [21023] = 5 }, { [17626] = 40, [25661] = 12 }
    member.buffs = { [17626] = 5 }
    gm.cursorItem = 21023
    w:Advance(5)
    gm.IL.Readiness:Report()
    local UI, _, widgets = LoadUi(gm)
    UI:Open()
    truthy(C:ScanRaid(), "the scan reads the group")
    gm.raidRank = 2
    gm.equipped = { [1] = "item:100:2583", [5] = "item:101:0" }
    gm.IL.Readiness:Report()
    truthy(gm.IL.RaidBuffs:Check(), "the Buff Check reads the group")
    local clicked = {}
    for _, page in ipairs({ "consumables", "readiness", "home" }) do
        UI:ShowPanel(page)
        for _ = 1, 2 do  -- twice: the first pass selects a profile and a slot, which enables more buttons
            for i = 1, #widgets do
                local b = widgets[i]
                if b.kind == "Button" and not clicked[b] and b.scripts.OnClick and b:IsVisible() and b.enabled then
                    clicked[b] = true
                    b:Click()
                    b:Click("RightButton")
                    w:Advance(0.6)
                    UI:Open()
                    UI:ShowPanel(page)
                end
            end
        end
    end
    truthy(gm.chat and #gm.chat > 0, "Post Missing to Raid posted to chat")
end)

-- The quick buttons: hidden outside a group, the leader's buttons only for a leader, every button and its key
-- clickable, and bind mode.
test("the quick buttons show in a group, by role, and every button and key runs", function(w)
    local c = w:Guild(2)
    local gm, member = c[1], c[2]
    local readyChecks, countdown = 0, nil
    gm.api.DoReadyCheck = function() readyChecks = readyChecks + 1 end
    gm.api.C_PartyInfo.DoCountdown = function(seconds) countdown = seconds end
    local UI = LoadUi(gm)
    local Launcher = gm.IL.Launcher
    Launcher:Update()
    falsy(Launcher:AnyShown(), "no bars outside a group")
    gm.raid, member.raid = "R", "R"
    Launcher:Update()
    local function Shown(key) return Launcher:Button(key) end
    truthy(Launcher.bars.pages:IsShown(), "the pages bar shows in a group")
    truthy(Shown("main"), "with its buttons")
    falsy(Launcher.bars.lead:IsShown(), "no raid lead bar for a plain raider")
    gm.raidRank = 2
    Launcher:Update()
    truthy(Launcher.bars.lead:IsShown() and Shown("ready"), "the raid leader gets the raid lead bar")
    truthy(Shown("ready").bar ~= Shown("main").bar, "each group is its own bar")
    Shown("ready"):Click()
    eq(readyChecks, 1, "which starts a ready check")
    Shown("pull"):Click()
    eq(countdown, 10, "Pull Countdown starts the countdown")
    for _, b in ipairs(Launcher.buttons) do
        if Launcher:Button(b.item.key) then b:Click() end
    end
    w:Advance(3)
    truthy(gm.chat and #gm.chat >= 2, "the Post Missing buttons posted")
    gm.env.IronLedgerKey_ready:Click()
    eq(readyChecks, 3, "a key press runs its button's action")
    Launcher:SetOpt("lead", false)
    falsy(Launcher.bars.lead:IsShown(), "a bar switched off in the options is hidden")
    truthy(Launcher.bars.pages:IsShown(), "the others stay")
    Launcher:SetOpt("layout", "rows")
    Launcher:SetOpt("growX", "left")
    Launcher:SetOpt("growY", "up")
    Launcher:ToggleBindMode()
    truthy(Launcher.binding, "bind mode starts")
    Launcher:ToggleBindMode()
    falsy(Launcher.binding, "and stops")
    Launcher:SetOpt("show", false)
    falsy(Launcher:AnyShown(), "Show Quick Buttons off hides every bar")
    gm.raid = nil
    gm.env.IronLedgerKey_ready:Click()
    eq(readyChecks, 3, "a leader's key does nothing outside a group")
end)

-- The library's version notice: each client announces its own version; an older one is told once, reminded at the
-- next login, and forgets it once updated.
test("a player on a newer version makes older clients say so, once, and again at the next login", function(w)
    local c = w:Guild(2)
    local gm, old, new = c[1], c[2], c[3]
    gm.version, old.version, new.version = "0.1.0", "0.1.0", "0.2.0-beta1"
    local function Notices(client)
        local n = 0
        for _, line in ipairs(client.printed) do
            if line:find("0.2.0-beta1", 1, true) then n = n + 1 end
        end
        return n
    end
    local function Relog(client)
        client:Logout()
        client:Login()
        LoadUi(client)
        client:Event("PLAYER_LOGIN")
        return client.IL.Version
    end
    local V = Relog(gm)
    truthy(V.Newer("0.2.0", "0.1.9"), "minor beats patch")
    truthy(V.Newer("0.1.0", "0.1.0-beta2"), "a release beats its pre-release")
    truthy(V.Newer("0.1.0-beta2", "0.1.0-beta1"), "a later pre-release")
    truthy(V.Newer("0.1.0-rc1", "0.1.0-beta9"), "rc beats beta")
    truthy(V.Newer("v1.0.0", "0.9.9"), "a leading v is fine")
    falsy(V.Newer("0.1.0", "0.1.0"), "the same version")
    falsy(V.Newer("dev", "0.1.0") or V.Newer("0.1.0", "dev"), "a development copy is never compared")
    falsy(V.Newer("999.0.0; drop table", "0.1.0"), "junk is not a version")

    Relog(new)
    w:Advance(30)   -- the newer client is online first and has announced
    Relog(old)
    w:Advance(30)   -- the older one announces; the newer one answers
    eq(Notices(old), 1, "the older client is told once")
    eq(Notices(gm), 1, "and so is everyone else listening")
    eq(Notices(new), 0, "the newer client hears nothing about itself")
    eq(old.IL.Version:Available(), "0.2.0-beta1", "and it is remembered")
    Relog(old)
    w:Advance(30)
    eq(Notices(old), 1, "reminded once at the next login")
    old.version = "0.2.0"
    Relog(old)
    w:Advance(30)
    eq(old.IL.Version:Available(), nil, "forgotten once updated")
    eq(Notices(old), 0, "and no more notices")
end)
