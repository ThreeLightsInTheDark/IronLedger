--[[
ThreeLightsLib: thin scrollbars (UI:AttachScrollbar, UI:RowScrollbar). Taken from ProfessionsForever.

A 4-pixel track and thumb at the right edge, shown only when the content overflows, with a wider invisible grab area
on the thumb; under the Forever skin, the game's own thin bar with its arrow buttons. Two kinds:
  UI:AttachScrollbar  for a scroll frame: smooth wheel scrolling by pixels, and it retires the template's own bar.
                      Either the frame has a scroll child (a text box, a reading pane), or the caller draws what
                      shows itself, following the scroll offset, and tells the bar how much overflows.
  UI:RowScrollbar     for content the caller draws a row at a time (lists, boxes of cards): the caller keeps the
                      offset in rows and the bar shows and drags it.
]]
local _, ns = ...
local UI = ns.UI

local STEP, THUMB_MIN, TRACK_W, HIT_W, RIGHT_INSET = 45, 30, 4, 14, 2

-- How far rows and scroll frames stop short of the right edge, leaving the bar's column clear.
UI.BAR_GUTTER = RIGHT_INSET + TRACK_W + 4

-- Under the game's art (the Forever skin) a bar is the game's own thin one (MinimalScrollBar): an 8 wide thumb in
-- three pieces, lit on hover, with a small arrow button above and below the track that scrolls a step.
local ART_W, ARROW_W, ARROW_H, ARROW_GAP = 8, 10, 9, 2
local THUMB = "minimal-scrollbar-small-thumb-"
local allBars = {}

local function Restyle(track)
    local art = UI:UsesGameArt()
    local thumb, pad = track.thumb, art and ARROW_H + ARROW_GAP or 0
    track:SetWidth(art and ART_W or TRACK_W)
    -- The game's bar is twice as wide as ours. In a panel it sits nearly against the edge, which leaves the rows
    -- beside it a gap; in a window it sits inside the window frame's own border.
    -- host.libBarInset: the host's own distance, for a window that boxes its list.
    local inset = art and (track.host.libBarInset or track.host.libKind == "window" and 10 or 1) or RIGHT_INSET
    track:SetPoint("TOPRIGHT", track.host, "TOPRIGHT", -inset, -(track.top + pad))
    track:SetPoint("BOTTOMRIGHT", track.host, "BOTTOMRIGHT", -inset, track.bottom + pad)
    track.bg:SetColorTexture(1, 1, 1, 0.02)
    track.bg:SetShown(not art)
    -- The game's rail: an end piece at the top and the bottom with the middle between.
    if art and not track.rail then
        local function Rail(atlas)
            local t = track:CreateTexture(nil, "BACKGROUND")
            t:SetAtlas(atlas)
            t:SetWidth(ART_W)
            local info = C_Texture.GetAtlasInfo(atlas)
            t:SetHeight(ART_W * info.height / info.width)
            return t
        end
        local top, bottom = Rail("minimal-scrollbar-track-top"), Rail("minimal-scrollbar-track-bottom")
        local middle = Rail("!minimal-scrollbar-track-middle")
        top:SetPoint("TOP")
        bottom:SetPoint("BOTTOM")
        middle:SetPoint("TOPLEFT", top, "BOTTOMLEFT")
        middle:SetPoint("BOTTOMRIGHT", bottom, "TOPRIGHT")
        track.rail = { top, middle, bottom }
    end
    for _, t in ipairs(track.rail or {}) do t:SetShown(art) end
    thumb.grip:SetShown(not art)
    if art and not thumb.caps then
        local function Piece(name)
            local t = thumb:CreateTexture(nil, "ARTWORK")
            t:SetWidth(ART_W)
            local info = C_Texture.GetAtlasInfo(THUMB .. name)
            t:SetHeight(ART_W * info.height / info.width)
            t.name = name
            return t
        end
        local top, bottom, middle = Piece("top"), Piece("bottom"), Piece("middle")
        top:SetPoint("TOPRIGHT")
        bottom:SetPoint("BOTTOMRIGHT")
        middle:SetPoint("TOPRIGHT", top, "BOTTOMRIGHT")
        middle:SetPoint("BOTTOMRIGHT", bottom, "TOPRIGHT")
        thumb.caps = { top, middle, bottom }
        thumb.Paint = function(state)
            for _, t in ipairs(thumb.caps) do t:SetAtlas(THUMB .. t.name .. state) end
        end
        for dir, name in pairs({ [1] = "top", [-1] = "bottom" }) do
            local b = CreateFrame("Button", nil, track)
            b:SetSize(ARROW_W, ARROW_H)
            if dir == 1 then b:SetPoint("BOTTOM", track, "TOP", 0, ARROW_GAP) else b:SetPoint("TOP", track, "BOTTOM", 0, -ARROW_GAP) end
            b.tex = b:CreateTexture(nil, "ARTWORK")
            b.tex:SetAllPoints()
            local atlas = "minimal-scrollbar-arrow-" .. name
            b.tex:SetAtlas(atlas)
            b:SetScript("OnEnter", function(s) if s.live then s.tex:SetAtlas(atlas .. "-over") end end)
            b:SetScript("OnLeave", function(s) s.tex:SetAtlas(atlas) end)
            b:SetScript("OnMouseDown", function(s) if s.live then s.tex:SetAtlas(atlas .. "-down") end end)
            b:SetScript("OnMouseUp", function(s) s.tex:SetAtlas(s.live and s:IsMouseOver() and atlas .. "-over" or atlas) end)
            b:SetScript("OnClick", function(s) if s.live and track.step then track.step(dir) end end)
            -- Gray while there is nothing further that way, as the game's are.
            b.SetLive = function(s, live)
                s.live = live
                s.tex:SetDesaturated(not live)
                s.tex:SetAlpha(live and 1 or 0.45)
                if not live then s.tex:SetAtlas(atlas) end
            end
            b:SetLive(false)
            track[dir == 1 and "up" or "down"] = b
        end
    end
    if thumb.caps then
        for _, t in ipairs(thumb.caps) do t:SetShown(art) end
        track.up:SetShown(art)
        track.down:SetShown(art)
        if art then thumb.Paint("") end
    end
    track.art = art
    if art and not track:IsShown() then
        track:Show()
        thumb:Hide()
    end
end

-- The track inside `parent` (insets { top, bottom }) and its thumb. track.SetBottom(b) moves the track's bottom inset.
-- track.step(direction), set by the caller, scrolls one step up (1) or down (-1) for the art's arrow buttons.
local function NewBar(parent, insets)
    insets = insets or {}
    local top = insets.top or 4
    local track = CreateFrame("Frame", nil, parent)
    track.host, track.top, track.bottom = parent, top, insets.bottom or top
    track:SetFrameLevel(parent:GetFrameLevel() + 5)
    track:Hide()
    track.bg = track:CreateTexture(nil, "BACKGROUND")
    track.bg:SetAllPoints()
    local thumb = CreateFrame("Button", nil, track)
    thumb:SetWidth(HIT_W)
    thumb:SetFrameLevel(track:GetFrameLevel() + 1)
    local grip = thumb:CreateTexture(nil, "ARTWORK")
    grip:SetPoint("TOPRIGHT")
    grip:SetPoint("BOTTOMRIGHT")
    grip:SetWidth(TRACK_W)
    grip:SetColorTexture(1, 1, 1, 0.27)
    thumb.grip, track.thumb = grip, thumb
    thumb:SetScript("OnEnter", function() grip:SetColorTexture(1, 1, 1, 0.45) if track.art then thumb.Paint("-over") end end)
    thumb:SetScript("OnLeave", function() grip:SetColorTexture(1, 1, 1, 0.27) if track.art then thumb.Paint("") end end)
    track.SetBottom = function(b)
        track.bottom = b
        Restyle(track)
    end
    track.SetTop = function(t)
        track.top = t
        Restyle(track)
    end
    allBars[#allBars + 1] = track
    Restyle(track)
    return track, thumb
end
UI:OnSkinChanged(function()
    for _, track in ipairs(allBars) do Restyle(track) end
end)

-- Places the thumb for a view `view` tall over content that overflows by `over`, scrolled `at` (same units).
local function PlaceThumb(track, thumb, view, over, at)
    if track.up then
        track.up:SetLive(over > 0 and at > 0.001)
        track.down:SetLive(over > 0 and at < over - 0.001)
    end
    if over <= 0 then
        -- The game's own bar stays, with its arrows, when everything fits; ours goes.
        track:SetShown(track.art == true)
        thumb:Hide()
        return
    end
    track:Show()
    thumb:Show()
    local trackH = track:GetHeight()
    local thumbH = math.max(THUMB_MIN, trackH * view / (view + over))
    thumb:SetHeight(thumbH)
    thumb:ClearAllPoints()
    thumb:SetPoint("TOPRIGHT", track, "TOPRIGHT", 0, -(at / over * (trackH - thumbH)))
end

-- Dragging the thumb: onMove(fraction) with 0 at the top and 1 at the bottom of its travel.
local function DragThumb(track, thumb, onMove, onStart)
    thumb:SetScript("OnMouseDown", function(s, button)
        if button ~= "LeftButton" then return end
        local startFrac = onStart()
        local _, startY = GetCursorPosition()
        startY = startY / s:GetEffectiveScale()
        s:SetScript("OnUpdate", function(self)
            if not IsMouseButtonDown("LeftButton") then self:SetScript("OnUpdate", nil) return end
            local travel = track:GetHeight() - self:GetHeight()
            if travel <= 0 then return end
            local _, y = GetCursorPosition()
            onMove(math.max(0, math.min(1, startFrac + (startY - y / self:GetEffectiveScale()) / travel)))
        end)
    end)
    thumb:SetScript("OnMouseUp", function(s) s:SetScript("OnUpdate", nil) end)
end

---------------------------------------------------------------------------
-- Replaces a scroll frame's template bar with a thin one. `nativeBar` is the template bar to retire (or nil),
-- `trackParent` holds the track (default the scroll frame), `insets` is { top, bottom } inside it, and `child` is the
-- scroll child. Without a child the caller draws what shows at each scroll offset, and calls scroll.barSetRange(extra)
-- with the height that overflows after each layout.
-- scroll.barScrollTo(v) scrolls at once; scroll.barSetBottom(b) and scroll.barSetTop(t) move the track's bottom
-- and top insets, for a frame whose edges move.
---------------------------------------------------------------------------
function UI:AttachScrollbar(scroll, nativeBar, trackParent, insets, child)
    local track, thumb = NewBar(trackParent or scroll, insets)
    scroll.barSetBottom, scroll.barSetTop = track.SetBottom, track.SetTop
    local range = child
    if not range then
        range = CreateFrame("Frame", nil, scroll)
        range:SetSize(1, 1)
        range:Hide()
    end

    local function MaxScroll() return math.max(0, range:GetHeight() - scroll:GetHeight()) end
    local function UpdateThumb()
        PlaceThumb(track, thumb, scroll:GetHeight(), MaxScroll(), scroll:GetVerticalScroll())
    end
    track:SetScript("OnSizeChanged", UpdateThumb)

    -- The smoothing frame only runs (and is shown) while the scroll position eases toward its target.
    local target, smoothing = 0, false
    local smoother = CreateFrame("Frame", nil, scroll)
    smoother:Hide()
    local function Stop()
        smoothing = false
        smoother:Hide()
    end
    local function Set(v)
        scroll:SetVerticalScroll(v)
        UpdateThumb()
    end
    smoother:SetScript("OnUpdate", function(_, elapsed)
        local cur = scroll:GetVerticalScroll()
        target = math.max(0, math.min(MaxScroll(), target))
        local diff = target - cur
        if math.abs(diff) < 0.3 then
            Stop()
            Set(target)
            return
        end
        Set(cur + diff * math.min(1, 12 * elapsed))
    end)
    scroll:EnableMouseWheel(true)
    scroll:SetScript("OnMouseWheel", function(s, delta)
        local maxScroll = MaxScroll()
        if maxScroll <= 0 then return end
        local base = smoothing and target or s:GetVerticalScroll()
        target = math.max(0, math.min(maxScroll, base - delta * STEP))
        if not smoothing then
            smoothing = true
            smoother:Show()
        end
    end)

    track.step = function(direction) scroll:GetScript("OnMouseWheel")(scroll, direction) end
    DragThumb(track, thumb, function(frac)
        target = frac * MaxScroll()
        Set(target)
    end, function()
        Stop()
        local m = MaxScroll()
        return m > 0 and scroll:GetVerticalScroll() / m or 0
    end)

    scroll:HookScript("OnScrollRangeChanged", UpdateThumb)
    scroll:HookScript("OnVerticalScroll", UpdateThumb)

    scroll.barScrollTo = function(v)
        Stop()
        target = math.max(0, math.min(MaxScroll(), v))
        Set(target)
    end
    if not child then
        scroll.barSetRange = function(extra)
            -- With nothing to scroll the range must be strictly below the view, or float rounding leaves a sliver of
            -- range and the bar stays.
            if extra > 0 then
                range:SetHeight(scroll:GetHeight() + extra)
            else
                range:SetHeight(1)
                scroll.barScrollTo(0)
            end
            UpdateThumb()
        end
    end

    if nativeBar then
        nativeBar:EnableMouse(false)
        nativeBar:HookScript("OnShow", nativeBar.Hide)
        nativeBar:Hide()
    end
end

---------------------------------------------------------------------------
-- A bar for content drawn a row at a time. After each layout call bar:Update(offset, total, fit): the first row shown,
-- how many rows there are and how many fit. Dragging the thumb calls onScroll(offset) with the new first row.
---------------------------------------------------------------------------
function UI:RowScrollbar(parent, onScroll, insets)
    local track, thumb = NewBar(parent, insets)
    local bar = { offset = 0, total = 0, fit = 1 }
    function bar:Update(offset, total, fit)
        self.offset, self.total, self.fit = offset, total, fit
        PlaceThumb(track, thumb, fit, total - fit, offset)
    end
    track:SetScript("OnSizeChanged", function() bar:Update(bar.offset, bar.total, bar.fit) end)
    track.step = function(direction)
        local new = math.max(0, math.min(bar.total - bar.fit, bar.offset - direction))
        if new ~= bar.offset then onScroll(new) end
    end
    DragThumb(track, thumb, function(frac)
        local new = math.floor(frac * (bar.total - bar.fit) + 0.5)
        if new ~= bar.offset then onScroll(new) end
    end, function()
        local over = bar.total - bar.fit
        return over > 0 and bar.offset / over or 0
    end)
    return bar
end
