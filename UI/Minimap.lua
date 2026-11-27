-- Minimap button (LibDBIcon) and the addon compartment entry.
local _, IL = ...
local L = IL.L

local function Tooltip(tt)
    tt:AddLine(L["Iron Ledger"])
    tt:AddLine(L["Click to open. Right-click for your next raid. Shift-click for options."], 0.8, 0.8, 0.8)
    local nextEvent = IL.Schedule and IL.Schedule.NextForMe and IL.Schedule:NextForMe()
    if nextEvent then
        tt:AddLine(" ")
        tt:AddDoubleLine(nextEvent.d.title, IL.Time.Server(nextEvent.d.start), 1, 0.82, 0, 1, 1, 1)
    end
end

local function Click(button)
    if IsShiftKeyDown() then
        IL.Options:Toggle()
    elseif button == "RightButton" then
        IL.UI:ShowPanel("schedule")
    else
        IL.UI:Toggle()
    end
end

function IronLedger_OnAddonCompartmentClick(_, button) Click(button) end
function IronLedger_OnAddonCompartmentEnter(_, frame)
    GameTooltip:SetOwner(frame, "ANCHOR_LEFT")
    Tooltip(GameTooltip)
    GameTooltip:Show()
end
function IronLedger_OnAddonCompartmentLeave() GameTooltip:Hide() end

IL:On("PLAYER_LOGIN", function()
    local LDB = LibStub("LibDataBroker-1.1", true)
    local icon = LibStub("LibDBIcon-1.0", true)
    if not LDB or not icon then return end
    local broker = LDB:NewDataObject("IronLedger", {
        type = "launcher", icon = "Interface\\AddOns\\IronLedger\\Media\\icon", label = L["Iron Ledger"],
        OnClick = function(_, button) Click(button) end,
        OnTooltipShow = Tooltip,
    })
    icon:Register("IronLedger", broker, IL.db.account.minimap)
end)
