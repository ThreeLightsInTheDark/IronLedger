--[[
ThreeLightsLib: quick buttons (UI:Launcher). Small movable bars of icon buttons for an addon's most used actions,
with a count on each, a key binding for each, and a bind mode. Modeled on ProfessionsForever's quick buttons.

The buttons come in groups and each group is its own bar, moved and remembered by itself. A button shows only while
its `shown` says it can be used, and a bar with no button to show is hidden. Every button also has a hidden named
key button, so its key works whether or not its bar is on screen; the addon lists those in its Bindings.xml:

    <Binding name="CLICK <keyPrefix><item key>:LeftButton" category="ADDONS"/>

def:
  name        frame name prefix ("IronLedgerLauncher"); each bar is <name>_<group key>
  keyPrefix   the key buttons' name prefix ("IronLedgerKey_")
  options     function() -> the saved options table (the library reads and writes its keys there)
  defaults    the addon's own option keys and defaults, and any of the library's it wants to change (see DEFAULTS)
  visible     function(launcher) -> whether the bars may show at all right now (beyond the Show option); optional
  usable      function() -> whether clicks and keys may act right now (the addon is ready); optional
  print       function(text) for the few messages (bind mode, a key pressed for a button that can't be used)
  groups      { { key, title (the bar's header), label (its option's label), tip (its option's tooltip) }, ... }
  items       in bar order: { key, group, label, icon (a full texture path), trim (true for a game icon, to cut its
              border), click = function(), shown = function() -> bool (optional), count = function() -> number
              (optional; nothing is drawn at 0), countColor (a UI.colors name, default "bad"),
              tip = text or function(tooltip) adding lines, selected = function() -> bool (optional, lights it) }

Returns the launcher: :Update() (after anything that changes what shows), :QueueUpdate() (the same, once, shortly
after a burst of changes), :Opt(key), :SetOpt(key, value), :ToggleBindMode(), :Button(key) (the button on screen for
an item, or nil), :AnyShown(), .bars[group key], .BINDINGS ({ action, label } per item) and .GROUPS.

O.AddLauncherPages(launcher, opts) adds its options pages: see the end of this file.
]]
local _, ns = ...
local L = ns.LibHost.L
local UI = ns.UI
local O = ns.Options

local SIZE, GAP, TITLE_H, HANDLE, HANDLE_IN = 34, 4, 14, 16, 6  -- HANDLE_IN: how far the grip overlaps the corner

-- The library's option keys. Each group's key is one more: true while its bar is switched on.
local DEFAULTS = {
    show = true,          -- the bars at all
    locked = false,
    header = true,        -- each bar's name above its buttons
    layout = "columns",   -- columns | rows: which stays fixed while a bar grows the other way
    columns = 6, rows = 1,
    growX = "right", growY = "down",
    showKeys = true,      -- each button's key in its corner
    -- pos = { [group key] = { x, y } }: where each bar was dragged to
}

function UI:Launcher(def)
    local Launcher = { bars = {}, buttons = {}, BINDINGS = {}, GROUPS = def.groups, MAX_BUTTONS = #def.items }
    local defaults = {}
    for k, v in pairs(DEFAULTS) do defaults[k] = v end
    for _, group in ipairs(def.groups) do defaults[group.key] = true end
    for k, v in pairs(def.defaults or {}) do defaults[k] = v end

    local function Opt(key)
        local v = def.options()[key]
        if v == nil then return defaults[key] end
        return v
    end
    function Launcher:Opt(key) return Opt(key) end
    function Launcher:SetOpt(key, value)
        def.options()[key] = value
        self:Update()
    end
    function Launcher:ResetOptions()
        local t = def.options()
        for k in pairs(t) do t[k] = nil end
        self:Update()
    end

    local function KeyBinding(key) return "CLICK " .. def.keyPrefix .. key .. ":LeftButton" end
    for _, item in ipairs(def.items) do
        item.action = KeyBinding(item.key)
        _G["BINDING_NAME_" .. item.action] = item.label
        Launcher.BINDINGS[#Launcher.BINDINGS + 1] = { action = item.action, label = item.label }
    end

    -- A click or key press: only while the addon is usable and the button could be shown.
    local function Run(item)
        if def.usable and not def.usable() then return end
        if item.shown and not item.shown() then return def.print(format(L["%s isn't available right now."], item.label)) end
        item.click()
        Launcher:QueueUpdate()
    end

    -----------------------------------------------------------------------
    -- Placing and dragging
    -----------------------------------------------------------------------
    -- The corner the buttons grow from, where the handle sits: TOPLEFT when they grow right and down.
    local function Corner()
        return (Opt("growY") == "up" and "BOTTOM" or "TOP") .. (Opt("growX") == "left" and "RIGHT" or "LEFT")
    end

    local function Positions()
        local t = def.options()
        t.pos = t.pos or {}
        return t.pos
    end

    -- A bar is pinned by its growth corner, saved as that corner's offset from the screen's bottom left, so changing
    -- the direction or the number of buttons keeps the handle where it is. Until it is moved, the bars sit stacked
    -- above the bottom of the screen.
    local function Place(bar)
        local pos = Positions()[bar.group.key]
        bar:ClearAllPoints()
        if pos then
            bar:SetPoint(Corner(), UIParent, "BOTTOMLEFT", pos.x, pos.y)
        else
            bar:SetPoint("BOTTOM", UIParent, "BOTTOM", 0, 180 + bar.index * (SIZE + TITLE_H + 14))
        end
    end

    local function OnDragStart(f)
        if Opt("locked") then return end
        f.bar:StartMoving()
        Launcher.moving = f.bar
    end

    local function OnDragStop()
        local bar = Launcher.moving
        if not bar then return end
        Launcher.moving = nil
        bar:StopMovingOrSizing()
        Positions()[bar.group.key] = { x = Opt("growX") == "left" and bar:GetRight() or bar:GetLeft(),
            y = Opt("growY") == "up" and bar:GetBottom() or bar:GetTop() }
        Place(bar)
    end

    -----------------------------------------------------------------------
    -- Bars and buttons
    -----------------------------------------------------------------------
    -- On the handle's side of the bar, where nothing grows, lined up with the button.
    local function Tooltip(tip, b)
        local bar, item = b.bar, b.item
        tip:SetOwner(b, "ANCHOR_NONE")
        tip:ClearAllPoints()
        if Opt("growY") == "up" then
            tip:SetPoint("TOP", b, "BOTTOM", 0, bar:GetBottom() - b:GetBottom() - 4)
        else
            tip:SetPoint("BOTTOM", b, "TOP", 0, bar:GetTop() - b:GetTop() + 4)
        end
        tip:AddLine(item.label, 1, 0.82, 0)
        if type(item.tip) == "function" then
            item.tip(tip)
        elseif item.tip then
            tip:AddLine(item.tip, 0.8, 0.8, 0.8, true)
        end
        if not Opt("locked") then tip:AddLine(L["Drag to move these buttons."], unpack(UI.colors.dim)) end
    end

    local function CreateButton(bar, item)
        local b = UI:Button(bar, "", SIZE, SIZE, function() Run(item) end)
        b.item, b.action, b.bar = item, item.action, bar
        b:RegisterForDrag("LeftButton")
        b:SetScript("OnDragStart", OnDragStart)
        b:SetScript("OnDragStop", OnDragStop)
        local icon = b:CreateTexture(nil, "ARTWORK")
        icon:SetPoint("TOPLEFT", 3, -3)
        icon:SetPoint("BOTTOMRIGHT", -3, 3)
        icon:SetTexture(item.icon)
        if item.trim then UI.TrimIcon(icon) end
        b.count = UI:Text(b, 1, "RIGHT")
        b.count:SetPoint("BOTTOMRIGHT", -3, 3)
        b.count:SetShadowOffset(1, -1)
        b.hotkey = UI:Text(b, -1, "LEFT")
        b.hotkey:SetPoint("TOPLEFT", 3, -3)
        b.hotkey:SetPoint("TOPRIGHT", -3, -3)
        b.hotkey:SetWordWrap(false)
        b.hotkey:SetTextColor(0.8, 0.8, 0.8)
        b.hotkey:SetShadowOffset(1, -1)
        UI:Tooltip(b, Tooltip, "ANCHOR_TOP")
        return b
    end

    local function CreateBar(index, group)
        local bar = CreateFrame("Frame", def.name .. "_" .. group.key, UIParent)
        bar.group, bar.index, bar.bar, bar.buttons, bar.shown = group, index, bar, {}, {}
        bar:SetMovable(true)
        bar:SetClampedToScreen(true)
        bar:EnableMouse(true)
        bar:RegisterForDrag("LeftButton")
        bar:SetScript("OnDragStart", OnDragStart)
        bar:SetScript("OnDragStop", OnDragStop)
        bar.title = UI:Text(bar, -1)
        bar.title:SetText(group.title)
        bar.title:SetTextColor(1, 0.82, 0)

        -- While unlocked, a grip just outside the growth corner shows where the buttons grow from and drags the bar.
        local handle = CreateFrame("Frame", nil, bar)
        handle.bar = bar
        handle:SetSize(HANDLE, HANDLE)
        handle:EnableMouse(true)
        handle:RegisterForDrag("LeftButton")
        handle:SetScript("OnDragStart", OnDragStart)
        handle:SetScript("OnDragStop", OnDragStop)
        handle.tex = handle:CreateTexture(nil, "OVERLAY")
        handle.tex:SetAllPoints()
        handle.tex:SetTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
        UI:Tooltip(handle, L["Drag to move these buttons. They grow from this corner."], "ANCHOR_TOP")
        bar.handle = handle

        for _, item in ipairs(def.items) do
            if item.group == group.key then
                local b = CreateButton(bar, item)
                bar.buttons[#bar.buttons + 1] = b
                Launcher.buttons[#Launcher.buttons + 1] = b
            end
        end
        bar:Hide()
        return bar
    end

    -- The grip sits diagonally just outside the growth corner, pointing at it; the screen clamp makes room for it.
    local function LayoutHandle(bar)
        local handle = bar.handle
        local unlocked = not Opt("locked")
        handle:SetShown(unlocked)
        local left, up = Opt("growX") == "left", Opt("growY") == "up"
        local opposite = (up and "TOP" or "BOTTOM") .. (left and "LEFT" or "RIGHT")
        handle:ClearAllPoints()
        handle:SetPoint(opposite, bar, Corner(), left and -HANDLE_IN or HANDLE_IN, up and HANDLE_IN or -HANDLE_IN)
        -- The texture points at its bottom right; flipped to point at the corner.
        handle.tex:SetTexCoord(left and 0 or 1, left and 1 or 0, up and 0 or 1, up and 1 or 0)
        local pad = unlocked and HANDLE_IN - HANDLE or 0
        bar:SetClampRectInsets(left and 0 or pad, left and -pad or 0, up and 0 or -pad, up and pad or 0)
    end

    -- One bar, filled from its growth corner. Fixed columns: rows of that many buttons, sideways first, then a new
    -- row up or down. Fixed rows: columns of that many buttons, up or down first, then a new column sideways. The
    -- header stays above the buttons, on the corner's side. Buttons that can't be used now are left out; bar.shown
    -- holds the rest, and a bar with none is hidden.
    local function Layout(bar, want)
        local shown = {}
        for _, b in ipairs(bar.buttons) do
            local item = b.item
            local on = want and Opt(item.group) and (not item.shown or item.shown()) and true or false
            b:SetShown(on)
            if on then shown[#shown + 1] = b end
        end
        bar.shown = shown
        local n = #shown
        bar:SetShown(n > 0)
        if n == 0 then return end
        local byRows = Opt("layout") == "rows"
        local rows, cols
        if byRows then
            rows = math.min(Opt("rows"), n)
            cols = math.ceil(n / rows)
        else
            cols = math.min(Opt("columns"), n)
            rows = math.ceil(n / cols)
        end
        local left, up = Opt("growX") == "left", Opt("growY") == "up"
        local header = Opt("header")
        local top = header and TITLE_H or 0
        local titleW = header and math.ceil(bar.title:GetStringWidth()) or 0
        bar:SetSize(math.max(cols * SIZE + (cols - 1) * GAP, titleW), rows * SIZE + (rows - 1) * GAP + top)
        bar.title:SetShown(header)
        bar.title:ClearAllPoints()
        bar.title:SetPoint(left and "TOPRIGHT" or "TOPLEFT", left and -1 or 1, 0)
        local hx, hy = left and "RIGHT" or "LEFT", up and "BOTTOM" or "TOP"
        for i, b in ipairs(shown) do
            local col, row
            if byRows then row, col = (i - 1) % rows, math.floor((i - 1) / rows)
            else col, row = (i - 1) % cols, math.floor((i - 1) / cols) end
            local x, y = col * (SIZE + GAP), row * (SIZE + GAP)
            b:ClearAllPoints()
            b:SetPoint(hy .. hx, left and -x or x, up and y or -top - y)
        end
        Place(bar)
        LayoutHandle(bar)
    end

    function Launcher:AnyShown()
        for _, bar in pairs(self.bars) do
            if bar:IsShown() then return true end
        end
        return false
    end

    function Launcher:Button(key)
        for _, b in ipairs(self.buttons) do
            if b.item.key == key and b:IsShown() and b.bar:IsShown() then return b end
        end
    end

    function Launcher:RefreshCounts()
        for _, b in ipairs(self.buttons) do
            if b:IsShown() then
                local item = b.item
                local n = item.count and item.count() or 0
                b.count:SetText(n > 99 and "99+" or n > 0 and n or "")
                local c = UI.colors[item.countColor or "bad"]
                b.count:SetTextColor(c[1], c[2], c[3])
                UI.SetSelected(b, item.selected ~= nil and item.selected() or false)
            end
        end
    end

    function Launcher:RefreshHotkeys()
        local show = Opt("showKeys")
        for _, b in ipairs(self.buttons) do
            if b:IsShown() then
                local key = show and GetBindingKey(b.action)
                b.hotkey:SetText(key and GetBindingText(key, true) or "")
            end
        end
    end

    -- Shows, hides and lays out the bars for the options and the situation. The key buttons are made at the first
    -- call: unanchored, so never seen or clicked with the mouse.
    function Launcher:Update()
        if not self.keys then
            self.keys = {}
            for _, item in ipairs(def.items) do
                self.keys[item.key] = UI:Button(UIParent, "", 1, 1, function() Run(item) end, nil, def.keyPrefix .. item.key)
            end
        end
        local want = Opt("show") and (not def.visible or def.visible(self)) and true or false
        if not want and not self.created then return end
        if not self.created then
            self.created = true
            for i, group in ipairs(def.groups) do self.bars[group.key] = CreateBar(i, group) end
        end
        for _, bar in pairs(self.bars) do Layout(bar, want) end
        if not self:AnyShown() then self:StopBindMode() end
        self:RefreshCounts()
        self:RefreshHotkeys()
    end

    -- Many changes can land together, so update once shortly after.
    function Launcher:QueueUpdate()
        if self.pending then return end
        self.pending = true
        C_Timer.After(0.3, function()
            self.pending = false
            self:Update()
        end)
    end

    -----------------------------------------------------------------------
    -- Bind mode: hover a quick button and press a key, mouse button or controller button to bind it, in its first
    -- slot. Right-click a button to unbind it, Escape to finish. A tinted overlay on each button takes the mouse
    -- meanwhile, so clicks bind or unbind rather than click, and the bars come to the front, above the options
    -- window. Keys pressed while not over a button go to the game.
    -----------------------------------------------------------------------
    local bindCapture  -- the frame that takes the key presses while bind mode is on
    local hovered      -- the button under the mouse in bind mode

    -- What the hovered button is bound to, and how to change it.
    local function BindTooltip(overlay)
        local b = overlay:GetParent()
        GameTooltip:SetOwner(overlay, "ANCHOR_TOP")
        GameTooltip:AddLine(b.item.label, 1, 1, 1)
        local keys = { GetBindingKey(b.action) }
        for i, key in ipairs(keys) do keys[i] = GetBindingText(key) end
        GameTooltip:AddLine(#keys > 0 and table.concat(keys, ", ") or L["Not Bound"], 1, 0.82, 0)
        GameTooltip:AddLine(L["Press a key to bind it. Right-click to unbind. Escape to finish."], UI.colors.dim[1],
            UI.colors.dim[2], UI.colors.dim[3], true)
        GameTooltip:Show()
    end

    local function Bind(key)
        UI.BindKey(hovered.action, 1, key)
        BindTooltip(hovered.bindOverlay)
    end

    local function CreateBindCapture()
        bindCapture = CreateFrame("Frame", nil, UIParent)
        bindCapture:Hide()
        bindCapture:SetScript("OnKeyDown", function(f, key)
            if key == "ESCAPE" then
                f:SetPropagateKeyboardInput(false)
                return Launcher:StopBindMode()
            end
            f:SetPropagateKeyboardInput(hovered == nil)
            if hovered and not UI.MODIFIER_KEYS[key] then Bind(UI.KeyWithModifiers(key)) end
        end)
        bindCapture:SetScript("OnGamePadButtonDown", function(f, key)
            f:SetPropagateGamePadInput(hovered == nil)
            if hovered then Bind(key) end
        end)
        -- Bindings can't change in combat.
        bindCapture:RegisterEvent("PLAYER_REGEN_DISABLED")
        bindCapture:SetScript("OnEvent", function() Launcher:StopBindMode() end)
    end

    local function CreateBindOverlay(b)
        local o = CreateFrame("Button", nil, b)
        o:SetAllPoints()
        o:SetFrameLevel(b:GetFrameLevel() + 5)
        o:RegisterForClicks("AnyUp")
        o.tint = o:CreateTexture(nil, "OVERLAY")  -- the accent color, set as bind mode starts
        o.tint:SetAllPoints()
        local hl = o:CreateTexture(nil, "HIGHLIGHT")
        hl:SetAllPoints()
        hl:SetColorTexture(1, 1, 1, 0.25)
        o:SetScript("OnEnter", function(s)
            hovered = b
            BindTooltip(s)
        end)
        o:SetScript("OnLeave", function()
            hovered = nil
            GameTooltip:Hide()
        end)
        o:SetScript("OnClick", function(s, btn)
            if btn == "RightButton" then
                UI.UnbindKey(b.action)
                BindTooltip(s)
            elseif UI.MOUSE_KEYS[btn] then
                Bind(UI.MOUSE_KEYS[btn])
            end
        end)
        o:Hide()
        b.bindOverlay = o
    end

    local function SetStrata(strata)
        for _, bar in pairs(Launcher.bars) do bar:SetFrameStrata(strata) end
    end

    function Launcher:StartBindMode()
        if InCombatLockdown() then return def.print(L["Key bindings can't change in combat."]) end
        if not self:AnyShown() then return def.print(L["The quick buttons aren't showing. Turn them on first."]) end
        if self.binding then return end
        if not bindCapture then CreateBindCapture() end
        self.binding = true
        local accent = UI:GetAccent()
        for _, b in ipairs(self.buttons) do
            if not b.bindOverlay then CreateBindOverlay(b) end
            b.bindOverlay.tint:SetColorTexture(accent[1], accent[2], accent[3], 0.3)
            b.bindOverlay:Show()
        end
        SetStrata("FULLSCREEN_DIALOG")
        bindCapture:Show()
        bindCapture:EnableKeyboard(true)
        bindCapture:EnableGamePadButton(true)
        def.print(L["Hover a quick button and press a key to bind it. Right-click a button to unbind it. Escape to finish."])
    end

    function Launcher:StopBindMode()
        if not self.binding then return end
        self.binding = false
        hovered = nil
        bindCapture:Hide()
        for _, b in ipairs(self.buttons) do b.bindOverlay:Hide() end
        SetStrata("MEDIUM")
        GameTooltip:Hide()
        def.print(L["Key binding finished."])
    end

    function Launcher:ToggleBindMode()
        if self.binding then self:StopBindMode() else self:StartBindMode() end
    end

    -- A key bound or unbound here, on the options page or on the game's Key Bindings screen.
    local watcher = CreateFrame("Frame")
    watcher:RegisterEvent("UPDATE_BINDINGS")
    watcher:SetScript("OnEvent", function() Launcher:RefreshHotkeys() end)

    return Launcher
end

---------------------------------------------------------------------------
-- Options pages for a launcher: a "Quick Buttons" group with a Buttons page (show, lock, a switch per bar, layout,
-- growth corner, header, keys on buttons) and a Key Bindings page (a key row per button and Mouseover Keybinding).
-- Call it where the pages belong in the addon's page list. opts (all optional):
--   general(page, Check)   adds the addon's own switches under Show and Lock; Check(page, label, key, tip) makes a
--                          check box over one of the launcher's option keys
--   bars(page, Check)      adds the addon's own controls under the bar switches
--   barsNote               a note above the bar switches
--   desc, keysDesc         the pages' one-line descriptions
--   bindCommand            the slash command that also starts bind mode, named in the button's tooltip
---------------------------------------------------------------------------
local LAYOUTS = { { key = "columns", label = L["Fixed Columns"] }, { key = "rows", label = L["Fixed Rows"] } }
-- The handle's corner, as the two saved grow directions.
local CORNERS = {
    { x = "right", y = "down", label = L["Top Left"] }, { x = "left", y = "down", label = L["Top Right"] },
    { x = "right", y = "up", label = L["Bottom Left"] }, { x = "left", y = "up", label = L["Bottom Right"] },
}

function O.AddLauncherPages(launcher, opts)
    opts = opts or {}
    local function Opt(key) return launcher:Opt(key) end
    local function IsCorner(c) return Opt("growX") == c.x and Opt("growY") == c.y end
    local function IsLayout(c) return Opt("layout") == c.key end

    local function Label(choices, isSet)
        for _, c in ipairs(choices) do
            if isSet(c) then return c.label end
        end
    end

    local function Items(choices, isSet, apply)
        local items = {}
        for _, c in ipairs(choices) do
            items[#items + 1] = { text = c.label, checked = isSet(c), onSelect = function()
                apply(c)
                O:Refresh()
            end }
        end
        return items
    end

    local function Check(page, label, key, tip)
        local cb = O.Check(page, label, function() return Opt(key) end, function(v) launcher:SetOpt(key, v) end)
        if tip then UI:Tooltip(cb, tip) end
        return cb
    end

    -- The slider sets whichever the layout keeps fixed; each keeps its own number.
    local function CountKey() return Opt("layout") == "rows" and "rows" or "columns" end

    local function BuildButtons(page)
        O.Section(page, L["Quick Buttons"])
        Check(page, L["Show Quick Buttons"], "show")
        Check(page, L["Lock Quick Buttons"], "locked")
        if opts.general then opts.general(page, Check) end

        O.Section(page, L["Bars"])
        O.Note(page, opts.barsNote or L["Each bar is moved by itself. A button shows only while you can use it, and a bar with none is hidden."])
        for _, group in ipairs(launcher.GROUPS) do Check(page, group.label, group.key, group.tip) end
        if opts.bars then opts.bars(page, Check) end

        O.Section(page, L["Appearance"])
        local layout = O.DropList(page, L["Layout"], function() return Label(LAYOUTS, IsLayout) end,
            function() return Items(LAYOUTS, IsLayout, function(c) launcher:SetOpt("layout", c.key) end) end)
        UI:Tooltip(layout, L["Fixed Columns: rows of that many buttons, and more rows as buttons are added. Fixed Rows: columns of that many buttons, and more columns as buttons are added."])
        local count = O.Slider(page, L["Columns"], 1, launcher.MAX_BUTTONS, 1,
            function() return Opt(CountKey()) end, function(v) launcher:SetOpt(CountKey(), v) end, "%d")
        O.AddRefresher(function() count.label:SetText(Opt("layout") == "rows" and L["Rows"] or L["Columns"]) end)
        local corner = O.DropList(page, L["Grow From"], function() return Label(CORNERS, IsCorner) end,
            function() return Items(CORNERS, IsCorner, function(c)
                launcher:SetOpt("growX", c.x)
                launcher:SetOpt("growY", c.y)
            end) end)
        UI:Tooltip(corner, L["The corner the handle sits on. The buttons spread away from it, and it stays put as buttons come and go."])
        Check(page, L["Show Header"], "header")
        Check(page, L["Show Keys on Buttons"], "showKeys")
    end

    -- The same bindings as the game's Key Bindings, AddOns. The keys work with the buttons hidden too.
    local function BuildKeys(page)
        O.Section(page, L["Key Bindings"])
        local hover = O.ActionButton(page, L["Mouseover Keybinding"], 180, function() launcher:ToggleBindMode() end)
        local tip = L["Hover a quick button and press a key to bind it, or right-click it to unbind. Escape to finish."]
        if opts.bindCommand then tip = tip .. " " .. format(L["Also %s."], opts.bindCommand) end
        UI:Tooltip(hover, tip)
        for _, k in ipairs(launcher.BINDINGS) do O.KeyBind(page, k.label, k.action) end
    end

    O:AddPage({ key = "quickbuttons", label = L["Quick Buttons"], cat = true })
    O:AddPage({ key = "quick", parent = "quickbuttons", label = L["Buttons"], build = BuildButtons, mine = true,
        reset = function() launcher:ResetOptions() end, desc = opts.desc })
    O:AddPage({ key = "quickkeys", parent = "quickbuttons", label = L["Key Bindings"], build = BuildKeys, mine = true,
        desc = opts.keysDesc or L["A key for each quick button, set here or with Mouseover Keybinding."] })
end
