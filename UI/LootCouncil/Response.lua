-- The raider's response popup: one row per item, with the response buttons, a BiS box, a note and the timer.
local _, IL = ...
local L = IL.L
local UI = IL.UI
local S = IL.LCSession

local frame
local ROW_H = 58
local BUTTONS = { "major", "minor", "offspec", "transmog", "pass" }

local function Left(item)
    if item.state ~= "responding" or not item.left then return 0 end
    local view = IL.LootCouncil:View()
    if view and view.paused then return item.left end
    return math.max(0, math.floor(item.left - (GetTime() - (item.leftAt or GetTime()))))
end

local function MakeRow(i)
    local row = CreateFrame("Frame", nil, frame, "BackdropTemplate")
    row:SetHeight(ROW_H - 4)
    row:SetPoint("TOPLEFT", 8, -34 - (i - 1) * ROW_H)
    row:SetPoint("TOPRIGHT", -8, -34 - (i - 1) * ROW_H)
    UI:Skin(row)
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(36, 36)
    row.icon:SetPoint("LEFT", 8, 0)
    row.name = UI:Text(row, "normal")
    row.name:SetPoint("TOPLEFT", row.icon, "TOPRIGHT", 8, 0)
    row.name:SetWidth(260)
    -- Hovering the icon or the name shows the item, beside the mouse and following it.
    local hover = CreateFrame("Frame", nil, row)
    hover:SetPoint("TOPLEFT", row.icon)
    hover:SetPoint("BOTTOMLEFT", row.icon)
    hover:SetPoint("RIGHT", row.name, "RIGHT")
    hover:SetScript("OnEnter", function(s)
        if row.item then
            GameTooltip:SetOwner(s, "ANCHOR_NONE")
            UI.TooltipAtCursor()
            GameTooltip:SetHyperlink(row.item.link)
            GameTooltip:Show()
        end
    end)
    hover:SetScript("OnUpdate", function(s) if GameTooltip:IsOwned(s) then UI.TooltipAtCursor() end end)
    hover:SetScript("OnLeave", function() GameTooltip:Hide() end)
    row.status = UI:Text(row, "small")
    row.status:SetPoint("TOPLEFT", row.name, "BOTTOMLEFT", 0, -4)
    row.status:SetWidth(260)
    row.buttons = {}
    local prev
    for _, choice in ipairs(BUTTONS) do
        local b = UI:Button(row, S.LABELS[choice], 96, 22, function()
            IL.LootCouncil:Respond(row.item.n, choice, row.bis:GetChecked(), strtrim(row.note:GetText()) ~= "" and row.note:GetText() or nil)
        end)
        if prev then b:SetPoint("LEFT", prev, "RIGHT", 4, 0) else b:SetPoint("TOPLEFT", 330, -6) end
        row.buttons[choice] = b
        prev = b
    end
    row.bis = UI:Check(row, L["Best in Slot"])
    row.bis:SetPoint("TOPLEFT", 330, -30)
    row.note = UI:Edit(row, 300, 18, { maxLetters = 120 })
    row.note:SetPoint("LEFT", row.bis.label, "RIGHT", 10, 0)
    local ph = UI:Text(row.note, "small")
    ph:SetPoint("LEFT", 2, 0)
    ph:SetText(L["Note for the council (optional)"])
    ph:SetTextColor(unpack(UI.colors.dim))
    row.note:HookScript("OnTextChanged", function(s) ph:SetShown(s:GetText() == "") end)
    return row
end

local function Refresh()
    local view = IL.LootCouncil:View()
    if not frame or not frame:IsShown() or not view then return end
    frame.rows = frame.rows or {}
    local open = 0
    for i, item in ipairs(view.items) do
        local row = frame.rows[i] or MakeRow(i)
        frame.rows[i] = row
        row.item = item
        local _, _, _, _, icon = C_Item.GetItemInfoInstant(item.link)
        row.icon:SetTexture(icon or 134400)
        row.name:SetText(item.link)
        local responding = item.state == "responding"
        if responding then open = open + 1 end
        for choice, b in pairs(row.buttons) do
            b:SetActive(responding)
            b:SetSelected(item.mine and item.mine.choice == choice)
        end
        local status
        if item.state == "awarded" and item.winner then
            status = format(L["Awarded to %s"], IL.Roster:Colored(item.winner))
        elseif responding then
            status = format(L["%ds left"], Left(item))
            if view.paused then status = L["Paused (Boss Fight)"] end
            if item.mine then
                status = status .. "  |  " .. S.LABELS[item.mine.choice] .. (item.mine.confirmed and " " .. UI.Color("good", "(" .. L["recorded"] .. ")") or " " .. UI.Color("dim", "(" .. L["sending..."] .. ")"))
            end
        elseif item.state == "unwanted" then
            status = L["Nobody Wanted It"]
        else
            status = L["The council is deciding"]
            if item.mine then status = status .. "  |  " .. format(L["you chose %s"], S.LABELS[item.mine.choice]) end
        end
        row.status:SetText(status)
        row:Show()
    end
    for i = #view.items + 1, #frame.rows do frame.rows[i]:Hide() end
    frame:SetHeight(44 + #view.items * ROW_H)
    frame.title:SetText(format(L["Loot Council: %s"], view.boss or ""))
    if open == 0 then
        C_Timer.After(8, function()
            local v = IL.LootCouncil:View()
            if frame and v == view then
                local still = false
                for _, item in ipairs(v.items) do if item.state == "responding" then still = true end end
                if not still then frame:Hide() end
            end
        end)
    end
end

local function Create()
    frame = CreateFrame("Frame", "IronLedgerResponse", UIParent, "BackdropTemplate")
    frame:SetWidth(880)
    frame:SetPoint("TOP", 0, -140)
    UI:Layer(frame, "child")
    frame:SetClampedToScreen(true)
    frame:SetMovable(true)
    frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", frame.StartMoving)
    frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
    UI:Skin(frame, "window", true)
    frame.title = UI:Text(frame, "title")
    frame.title:SetPoint("TOPLEFT", 10, -8)
    local close = UI:Button(frame, "X", 22, 20, function() frame:Hide() end)
    close:SetPoint("TOPRIGHT", -6, -6)
    UI:WindowChrome(frame, frame.title, close) -- the game's title bar and close button under its art
    frame.ticker = C_Timer.NewTicker(1, function() if frame:IsShown() then Refresh() end end)
end

function UI:ShowResponses()
    if not frame then Create() end
    frame:Show()
    Refresh()
end

IL:Listen("LC_OPEN", function(view)
    if view.eligible[IL.Roster.me] and not view.remote then UI:ShowResponses() end
end)
IL:Listen("CHANGED", function(changed) if changed.lc then Refresh() end end)
