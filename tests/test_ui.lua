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
    for _, key in ipairs({ "general", "main", "personal", "appearance", "theme", "size", "guild", "about" }) do
        c.IL.Options:Select(key)
    end
    c.IL.Options:Refresh()
    UI:ApplySkin()
    for _, key in ipairs(UI.skinOrder) do
        UI.SetOpt("skin", key)
        UI:ApplySkin()
    end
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

    local list = UI:List(UIParent, { rowHeight = 20, columns = {
        { title = "Name", width = 120, get = function(item) return item.name end },
        { title = "Count", width = 60, get = function(item) return item.n end },
    } })
    list:SetSize(300, 200)
    list:SetRows({ { name = "One", n = 1 }, { name = "Two", n = 2 } })
    falsy(picked, "nothing picked without a click")
end)
