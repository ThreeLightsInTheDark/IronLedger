--[[
Fake frames for the UI smoke test (tests/test_ui.lua). A widget answers any method: the ones the UI reads values
from are written out below, Set* and unknown methods do nothing, Create* makes another widget, Get* returns 0 and
Is* returns false. Nothing is drawn; the point is that building and refreshing every window runs without a Lua
error.

UIStub.install(client) adds CreateFrame and the frame globals to a client's environment (tests/wowstub.lua) and
returns the list of every widget made, so a test can click the buttons.
]]
local UIStub = {}

local M = {}

local function Run(w, script, ...)
    local fn = w.scripts[script]
    if fn then fn(w, ...) end
end

function M:SetScript(name, fn) self.scripts[name] = fn end
function M:GetScript(name) return self.scripts[name] end
function M:HookScript(name, fn)
    local old = self.scripts[name]
    self.scripts[name] = old and function(...) old(...) fn(...) end or fn
end
function M:Show()
    local was = self.shown
    self.shown = true
    if not was then Run(self, "OnShow") end
end
function M:Hide()
    local was = self.shown
    self.shown = false
    if was then Run(self, "OnHide") end
end
function M:SetShown(on) if on then self:Show() else self:Hide() end end
function M:IsShown() return self.shown end
function M:IsVisible()
    local w = self
    while w do
        if not w.shown then return false end
        w = w.parent
    end
    return true
end
function M:SetText(text)
    self.stubText = tostring(text or "")
    if self.kind == "EditBox" then Run(self, "OnTextChanged", false) end
end
function M:GetText() return self.stubText end
function M:SetNumber(n) self:SetText(n) end
function M:GetNumber() return tonumber(self.stubText) or 0 end
function M:SetSize(w, h) self.w, self.h = w, h end
function M:SetWidth(w) self.w = w end
function M:SetHeight(h) self.h = h end
function M:GetWidth() return self.w end
function M:GetHeight() return self.h end
function M:GetSize() return self.w, self.h end
function M:GetStringWidth() return #self.stubText * 6 end
function M:GetStringHeight() return 12 end
function M:GetUnboundedStringWidth() return #self.stubText * 6 end
function M:GetParent() return self.parent end
function M:SetParent(p) self.parent = p end
function M:GetName() return self.name end
function M:SetChecked(on) self.checked = on and true or false end
function M:GetChecked() return self.checked end
function M:SetEnabled(on) self.enabled = on and true or false end
function M:Enable() self.enabled = true end
function M:Disable() self.enabled = false end
function M:IsEnabled() return self.enabled end
function M:IsObjectType(kind) return self.kind == kind end
function M:GetObjectType() return self.kind end
function M:GetPoint() return "CENTER", nil, "CENTER", 0, 0 end
function M:GetNumPoints() return 1 end
function M:GetEffectiveScale() return 1 end
function M:GetScale() return 1 end
function M:GetAlpha() return 1 end
function M:SetValue(v)
    self.value = v
    Run(self, "OnValueChanged", v)
end
function M:GetValue() return self.value or 0 end
function M:SetMinMaxValues(lo, hi) self.min, self.max = lo, hi end
function M:GetMinMaxValues() return self.min or 0, self.max or 0 end
function M:GetCenter() return 400, 300 end
function M:GetLeft() return 100 end
function M:GetRight() return 100 + self.w end
function M:GetTop() return 500 end
function M:GetBottom() return 500 - self.h end
function M:GetRect() return 100, 500 - self.h, self.w, self.h end
function M:GetColorRGB() return 1, 1, 1 end
function M:GetFont() return "Fonts\\FRIZQT__.TTF", 12, "" end
function M:SetFont() return true end
function M:GetDrawLayer() return "ARTWORK", 0 end
function M:GetRegions() end
function M:GetChildren() end
function M:GetID() return self.id or 0 end
function M:SetID(id) self.id = id end
function M:Click(button) Run(self, "OnClick", button or "LeftButton") end
function M:SetFocus()
    self.focus = true
    Run(self, "OnEditFocusGained")
end
function M:ClearFocus()
    local had = self.focus
    self.focus = false
    if had then Run(self, "OnEditFocusLost") end
end
function M:HasFocus() return self.focus or false end

local function Fallback(make)
    return function(_, key)
        if M[key] then return M[key] end
        if type(key) ~= "string" then return nil end
        if key:match("^Create") then return function(self) return make(key:sub(7), nil, self) end end
        if key:match("^Get") then return function() return 0 end end
        if key:match("^Is") or key:match("^Has") or key:match("^Can") then return function() return false end end
        if key:match("^%u") then return function() end end
        return nil  -- lowercase keys are the addon's own fields
    end
end

-- Children that a template gives a named frame, as _G[name .. suffix].
local TEMPLATE_PARTS = {
    OptionsSliderTemplate = { "Low", "High", "Text" },
    FauxScrollFrameTemplate = { "ScrollBar" },
    UIPanelScrollFrameTemplate = { "ScrollBar" },
}

function UIStub.install(client)
    local env, api = client.env, client.api
    local widgets = {}
    local mt = {}
    local function Make(kind, name, parent)
        local w = setmetatable({ kind = kind, name = name, parent = parent, scripts = {}, shown = true, stubText = "",
            w = 100, h = 20, enabled = true }, mt)
        widgets[#widgets + 1] = w
        if name then env[name] = w end
        return w
    end
    mt.__index = Fallback(Make)

    local oldCreate = api.CreateFrame
    api.CreateFrame = function(kind, name, parent, template)
        local w = Make(kind, name, parent)
        -- A frame made without a parent may be an event frame: it registers with the logic stub, which delivers the
        -- simulated events to its OnEvent script.
        if not parent and not name and not template then
            local events = oldCreate(kind, name, parent, template)
            w.RegisterEvent, w.UnregisterEvent = events.RegisterEvent, events.UnregisterEvent
        end
        if kind == "ScrollFrame" then w.ScrollBar = Make("Slider", nil, w) end
        if template == "NineSlicePanelTemplate" then w.TopLeftCorner = Make("Texture", nil, w) end
        if template == "InputBoxTemplate" then
            for _, key in ipairs({ "Left", "Middle", "Right" }) do w[key] = Make("Texture", nil, w) end
        end
        if name and template then
            for _, part in ipairs(TEMPLATE_PARTS[template] or {}) do Make("Frame", name .. part, w) end
        end
        return w
    end
    for _, name in ipairs({ "UIParent", "GameTooltip", "ColorPickerFrame", "ItemRefTooltip", "Minimap",
        "ChatFrame1EditBox" }) do
        Make("Frame", name)
    end
    env.ColorPickerFrame.SetupColorPickerAndShow = function() end
    return widgets
end

return UIStub
