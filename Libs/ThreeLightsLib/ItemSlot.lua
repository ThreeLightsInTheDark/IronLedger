--[[
ThreeLightsLib: the item slot (UI:ItemSlot), a square icon button that shows one item and takes an item dropped on
it from the bags.
]]
local _, ns = ...
local UI = ns.UI

local EDGE = { 0.4, 0.4, 0.4 }

-- The item the cursor holds (picked up from a bag, the bank or the character window), or nil.
local function CursorItem()
    local kind, id, link = GetCursorInfo()
    if kind == "item" then return id, link end
end

---------------------------------------------------------------------------
-- A square slot for one item: its icon and tooltip. A bag item dropped on it (dragged there, or clicked on it while
-- the cursor holds the item) goes to opts.onDrop, and the cursor is cleared so the item stays in the bag.
-- opts (all optional):
--   onDrop(itemID, link, slot)   takes an item dropped on the slot; without it the slot takes no drops
--   onClick(slot, mouseButton)   a click while the cursor holds no item
--   hint                         tooltip text while the slot is empty
--   tooltip(tip, slot)           adds lines under the item's tooltip
--   plus                         an empty slot shows a "+"
-- slot:SetItem(itemID or nil) shows an item (slot.itemID is the one shown), slot:SetCount(text or nil) writes small
-- text in its corner, and slot:SetEdge(colorName or nil) colors its border with one of UI.colors (a warning, say).
---------------------------------------------------------------------------
function UI:ItemSlot(parent, size, opts)
    opts = opts or {}
    local slot = CreateFrame("Button", nil, parent, "BackdropTemplate")
    slot:SetSize(size or 24, size or 24)
    slot:SetBackdrop({ bgFile = UI.WHITE, edgeFile = UI.WHITE, edgeSize = 1 })
    slot:SetBackdropColor(0, 0, 0, 0.5)
    slot:SetBackdropBorderColor(EDGE[1], EDGE[2], EDGE[3], 1)
    slot:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    slot.icon = slot:CreateTexture(nil, "ARTWORK")
    slot.icon:SetPoint("TOPLEFT", 1, -1)
    slot.icon:SetPoint("BOTTOMRIGHT", -1, 1)
    slot.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    slot.count = UI:Text(slot, "small", "RIGHT")
    slot.count:SetPoint("BOTTOMRIGHT", -1, 1)
    slot.plus = UI:Text(slot, "normal", "CENTER")
    slot.plus:SetPoint("CENTER")
    slot.plus:SetText("+")
    slot.plus:SetTextColor(unpack(UI.colors.dim))
    slot.plus:SetShown(opts.plus == true)

    function slot:SetItem(itemID)
        self.itemID = itemID
        self.icon:SetTexture(itemID and select(5, C_Item.GetItemInfoInstant(itemID)) or nil)
        self.plus:SetShown(opts.plus == true and not itemID)
    end

    function slot:SetCount(text)
        self.count:SetText(text or "")
    end

    function slot:SetEdge(colorName)
        local c = colorName and UI.colors[colorName] or EDGE
        self:SetBackdropBorderColor(c[1], c[2], c[3], 1)
    end

    local function Drop(s)
        local id, link = CursorItem()
        if not id or not opts.onDrop then return false end
        ClearCursor()
        opts.onDrop(id, link, s)
        return true
    end

    slot:SetScript("OnReceiveDrag", Drop)
    slot:SetScript("OnClick", function(s, button)
        if Drop(s) then return end
        if opts.onClick then opts.onClick(s, button) end
    end)
    slot:SetScript("OnEnter", function(s)
        if not (s.itemID or opts.hint) then return end
        GameTooltip:SetOwner(s, "ANCHOR_TOP")
        if s.itemID then
            GameTooltip:SetItemByID(s.itemID)
            if opts.tooltip then opts.tooltip(GameTooltip, s) end
        else
            GameTooltip:AddLine(opts.hint, 1, 1, 1, true)
        end
        GameTooltip:Show()
    end)
    slot:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return slot
end
