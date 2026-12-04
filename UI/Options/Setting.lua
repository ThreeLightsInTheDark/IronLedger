--[[
The options row for one entry of the settings registry (Core/Settings.lua). The window and its other controls are
the library's (Libs/ThreeLightsLib/Options.lua).
]]
local _, IL = ...
local L = IL.L
local UI = IL.UI
local O = IL.Options

local LABEL_X, ROW_H = 8, O.ROW_H

---------------------------------------------------------------------------
-- A row for one entry of the settings registry (Core/Settings.lua). The label takes the left of the page and wraps;
-- the control sits on the right. A guild setting this character can't change shows its value greyed out, with the
-- permission it needs in the tooltip.
---------------------------------------------------------------------------
local SETTING_W = 170

local function CapabilityLabel(cap)
    for _, c in ipairs(IL.Perm.CAPABILITIES) do
        if c[1] == cap then return c[2] end
    end
    return cap
end

local function ValueText(def, v)
    if def.type == "boolean" then return v and L["Yes"] or L["No"] end
    if def.type == "choice" then
        for _, c in ipairs(def.choices) do
            if c[1] == v then return c[2] end
        end
    end
    if def.type == "money" then return IL.Util.Money(v) end
    if def.format then return def.format(v) end
    return tostring(v)
end

local function Commit(def, v)
    if v == nil or v == IL.Settings:Get(def.key) then return end
    if not IL.Settings:Set(def.key, v) then IL:Print(L["That value isn't allowed."]) end
end

function O.Setting(page, def)
    local S = IL.Settings
    local row = CreateFrame("Frame", nil, page)
    row:SetPoint("TOPLEFT", 0, page.y)
    row:SetPoint("RIGHT", page, "RIGHT", 0, 0)
    row:EnableMouse(true)
    local label = UI:Text(row, 0)
    label:SetPoint("LEFT", LABEL_X + (def.type == "boolean" and 28 or 0), 0)
    label:SetPoint("RIGHT", row, "RIGHT", -(SETTING_W + 16), 0)
    label:SetWordWrap(true)
    label:SetText(def.label)
    local h = math.max(ROW_H, math.ceil(label:GetStringHeight()) + 10)
    row:SetHeight(h)

    local ctrl, sync
    if def.type == "boolean" then
        ctrl = CreateFrame("CheckButton", nil, row, "UICheckButtonTemplate")
        UI:EUIWidget(ctrl, "check")
        ctrl:SetSize(24, 24)
        ctrl:SetPoint("LEFT", LABEL_X - 2, 0)
        ctrl:SetScript("OnClick", function(s) Commit(def, s:GetChecked() and true or false) end)
        sync = function(v) ctrl:SetChecked(v) end
    elseif def.type == "choice" then
        ctrl = UI:Dropdown(row, SETTING_W, 24, function() return ValueText(def, S:Get(def.key)) end, function()
            local items = {}
            for _, c in ipairs(def.choices) do
                items[#items + 1] = { text = c[2], checked = S:Get(def.key) == c[1],
                    onSelect = function() Commit(def, c[1]) end }
            end
            return items
        end)
        ctrl:SetPoint("RIGHT", row, "RIGHT", -8, 0)
        sync = function() ctrl:Refresh() end
    elseif def.type == "money" then
        -- Gold, silver and copper; saved when you press Enter or click away from any of the three.
        ctrl = UI:MoneyInput(row)
        ctrl:SetPoint("RIGHT", row, "RIGHT", -8, 0)
        for _, eb in ipairs(ctrl.boxes) do
            eb:SetScript("OnEnterPressed", function(s) s:ClearFocus() end)
            eb:HookScript("OnEditFocusLost", function() Commit(def, ctrl:GetCopper()) end)
        end
        sync = function(v)
            for _, eb in ipairs(ctrl.boxes) do if eb:HasFocus() then return end end
            ctrl:SetCopper(v)
        end
        function ctrl:SetActive(on)
            for _, eb in ipairs(self.boxes) do eb:SetEnabled(on) end
        end
    elseif def.type == "time" then
        ctrl = UI:Button(row, L["Set to Now"], 90, 22, function()
            UI:Confirm(L["Set to Now"], format(L["Set \"%s\" to now?"], def.label), function() Commit(def, GetServerTime()) end)
        end)
        ctrl:SetPoint("RIGHT", row, "RIGHT", -8, 0)
        local value = UI:Text(row, -1, "RIGHT")
        value:SetPoint("RIGHT", ctrl, "LEFT", -6, 0)
        value:SetTextColor(unpack(UI.colors.light))
        sync = function(v) value:SetText(ValueText(def, v)) end
    else
        local numeric = def.type == "number"
        ctrl = UI:Edit(row, numeric and 70 or SETTING_W, 22, { numeric = numeric, maxLetters = numeric and 7 or 200 })
        ctrl:SetPoint("RIGHT", row, "RIGHT", -8, 0)
        -- Enter or clicking away saves; Escape puts the value back.
        local function Save(s)
            if s.ilCancel then
                s.ilCancel = nil
            else
                local text = strtrim(s:GetText())
                Commit(def, numeric and tonumber(text) or text)
            end
            sync(S:Get(def.key))
        end
        ctrl:SetScript("OnEnterPressed", function(s) s:ClearFocus() end)
        ctrl:SetScript("OnEscapePressed", function(s)
            s.ilCancel = true
            s:ClearFocus()
        end)
        ctrl:HookScript("OnEditFocusLost", Save)
        sync = function(v) if not ctrl:HasFocus() then ctrl:SetText(tostring(v)) end end
        if numeric and (def.min or def.max) then
            local range = UI:Text(row, -1, "RIGHT")
            range:SetPoint("RIGHT", ctrl, "LEFT", -10, 0)
            range:SetText(format("%s - %s", def.min or "", def.max or ""))
            range:SetTextColor(0.55, 0.55, 0.55)
        end
    end

    local function Editable() return S:CanEdit(def.key) end
    UI:Tooltip(row, function(tip)
        if Editable() then return false end
        tip:AddLine(def.label, 1, 1, 1, true)
        tip:AddLine(format(L["Needs the permission: %s"], CapabilityLabel(def.capability or "admin.config")),
            1, 0.4, 0.4, true)
    end)
    O.AddRefresher(function()
        sync(S:Get(def.key))
        local on = Editable()
        if ctrl.SetActive then ctrl:SetActive(on) else ctrl:SetEnabled(on) end
        label:SetAlpha(on and 1 or 0.5)
    end)
    page.y = page.y - h
    return row
end
