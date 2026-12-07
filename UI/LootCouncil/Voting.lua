--[[
The council window: the session's items on the left; for the selected item, the candidate table (voters, the host
and the Final Authority see it), votes, and the host's controls. Also the "start a session" prompt when the Master
Looter opens a corpse, and the trade helper for awarded items.
]]
local _, IL = ...
local L = IL.L
local UI = IL.UI
local S = IL.LCSession
local LC = IL.LootCouncil

local win
local selected = 1

local STATE = {
    responding = L["Responses Open"], voting = L["Voting"], decided = L["Decided - Award It"],
    awarded = L["Awarded"], escalated = L["With the Final Authority"], held = L["Held"], unwanted = L["Nobody Wanted It"],
}

local function ViewItem()
    local v = LC:View()
    return v and v.items[selected]
end

local function HostItem()
    local s = LC:Session()
    local v = LC:View()
    if s and v and s.id == v.sid then return s.items[selected] end
end

local function Cands()
    local item = ViewItem()
    if not item then return nil end
    if item.esc and not item.esc.decided and not item.cands then return item.esc.cands, true end
    return item.cands and item.cands.cands, false
end

---------------------------------------------------------------------------
-- Candidate table
---------------------------------------------------------------------------
local function VotesFor(guid)
    local item = ViewItem()
    local votes = item and item.cands and item.cands.votes or {}
    local n, names = 0, {}
    for voter, cand in pairs(votes) do
        if cand == guid then
            n = n + 1
            names[#names + 1] = IL.Roster:Name(voter)
        end
    end
    return n, names
end

local function Columns()
    local cols = {
        UI:PlayerColumn(L["Candidate"], 190, function(c) return c.guid end, { label = true }),
        { title = L["Response"], width = 120, get = function(c)
            local text = S.LABELS[c.choice]
            if c.cat ~= c.choice then text = text .. " (" .. S.LABELS[c.cat] .. ")" end
            if c.late then text = text .. " " .. UI.Color("dim", L["late"]) end
            local rank = S.RANK[c.cat]
            return text, rank <= 2 and 0.4 or 0.9, rank <= 2 and 0.9 or 0.9, 0.4
        end },
        { title = L["BiS"], width = 34, get = function(c) return c.bis and UI.Color("gold", "*") or "" end },
    }
    for _, def in ipairs(LC.columns) do
        local col = { title = def.title, width = def.width or 70, link = def.link, icon = def.icon,
            get = function(c) return def.get(c, ViewItem(), UI.ItemIconText) end }
        if def.id == "eq" then
            -- Hovering what a candidate wears compares it with the drop: the drop's tooltip first, then the
            -- candidate's item, or both of them for a ring or trinket.
            col.link = function(c)
                local item, worn = ViewItem(), def.link(c)
                if not item or type(worn) ~= "table" or #worn == 0 then return worn end
                return { item.link, worn[1], worn[2] }
            end
            col.linkLabels = function() return { L["The Drop"], L["Candidate Has Equipped"], L["Candidate Has Equipped"] } end
        end
        cols[#cols + 1] = col
    end
    cols[#cols + 1] = { title = L["Note"], width = 0, get = function(c) return c.note or "", unpack(UI.colors.light) end }
    cols[#cols + 1] = { title = L["Votes"], width = 50, get = function(c)
        local n = VotesFor(c.guid)
        return n > 0 and tostring(n) or "", unpack(UI.colors.gold)
    end }
    -- Voters vote with this button; the candidate they voted for this round shows Voted.
    cols[#cols + 1] = { title = "", width = 70, button = function(c)
        local item = ViewItem()
        if not item or item.seat ~= "voter" or not item.cands or item.cands.state ~= "voting" then return nil end
        local mine = item.myVote and item.myVote.round == item.cands.round and item.myVote.cand == c.guid
        return mine and L["Voted"] or L["Vote"], true, mine
    end, onClick = function(c)
        local item = ViewItem()
        if item then LC:Vote(item.n, c.guid) end
        IL:Changed("lc")
    end }
    return cols
end

local function OnCandidateClick(c)
    local item = ViewItem()
    if not item then return end
    -- The Final Authority decides with a click on a row; voters use the Vote button.
    local _, authority = Cands()
    if not authority then return end
    UI:Prompt(L["Final Authority Award"], format(L["Award to %s as Final Authority. Reason:"], IL.Roster:Name(c.guid)), "", function(reason)
        LC:AuthorityDecide(item.n, c.guid, reason)
    end)
end

---------------------------------------------------------------------------
-- Host controls
---------------------------------------------------------------------------
local function ReasonMenu(owner, n)
    local items = {}
    for _, reason in ipairs(LC.REASONS) do
        items[#items + 1] = { text = reason, onSelect = function() LC:Award(n, reason) end }
    end
    items[#items + 1] = { text = L["Other Reason..."], onSelect = function()
        UI:Prompt(L["Award Reason"], L["Reason for the award"], "", function(reason) LC:Award(n, reason) end)
    end }
    UI:OpenMenu(owner, items, 220)
end

local function RefreshHost()
    local h = win.host
    local s, item = LC:Session(), HostItem()
    local isHost = item ~= nil
    for _, b in pairs(h) do b:SetShown(isHost) end
    win.takeover:SetShown(LC:CanTakeOver())
    if not isHost then return end
    h.close:SetActive(item.state == "voting")
    h.escalate:SetActive(S.CanEscalate(item) or item.state == "held")
    h.roll:SetActive(item.state == "held" or ((item.tooFew or item.deadlock) and item.state == "voting"))
    h.award:SetActive(item.state == "decided")
    h.reopen:SetActive(item.state == "decided" or item.state == "awarded")
    h.finish:SetActive(s ~= nil)
end

local function Status()
    local item, v = ViewItem(), LC:View()
    if not item then return "" end
    local parts = { STATE[item.state] or item.state }
    if v.paused then parts[#parts + 1] = L["paused (boss fight)"] end
    local c = item.cands
    if c then
        local voted = 0
        for _ in pairs(c.votes or {}) do voted = voted + 1 end
        parts[#parts + 1] = format(L["round %d"], c.round)
        parts[#parts + 1] = format(L["%d of %d voted"], voted, #c.voters)
        parts[#parts + 1] = format(L["%d votes to win"], c.majority and (math.floor(#c.voters / 2) + 1) or c.threshold)
        if c.tooFew then parts[#parts + 1] = UI.Color("bad", L["too few voters"]) end
        if c.deadlock then parts[#parts + 1] = UI.Color("bad", L["deadlock - escalation available"]) end
    end
    if item.seat == "recused" then parts[#parts + 1] = UI.Color("alert", L["you are recused for this item"]) end
    if item.winner then parts[#parts + 1] = format(L["Winner: %s"], IL.Roster:Colored(item.winner)) end
    return table.concat(parts, "  |  ")
end

local function Refresh()
    if not win or not win:IsShown() then return end
    local v = LC:View()
    local rows = {}
    if v then
        for _, item in ipairs(v.items) do rows[#rows + 1] = item end
    end
    win.items.selected = v and v.items[selected]
    win.items:SetRows(rows)
    local cands = Cands()
    win.cands:SetRows(cands or {})
    local item = ViewItem()
    if item and not cands then
        win.cands.empty:SetText(item.seat == "recused" and L["You are recused for this item."]
            or L["The candidate table goes to this item's voters only."])
    end
    win.status:SetText(Status())
    win.title:SetText(v and format(L["Loot Council: %s"], v.boss or "") or L["Loot Council"])
    local trades = IL.MasterLoot:Trades()
    win.trades:SetText(#trades > 0 and format(L["%d awarded item(s) waiting to be traded"], #trades) or "")
    RefreshHost()
end

local ITEMS_W, ITEMS_MIN, NOTE_W, NOTE_MIN = 260, 180, 140, 40
-- Around the two lists: window edges and the gap between them (24); inside a list: 4 before the first column, 8 spare
-- on the flexible one, 24 for the scroll bar and 2 at the edge (38).
local FRAME_PAD, LIST_PAD = 24, 38

-- Wide enough for the item list, every candidate column (other modules add theirs) and a readable note, but never
-- wider than the screen. On a narrow screen the note and then the item list give up space first; a column that still
-- doesn't fit is hidden by the list rather than drawn past the edge.
local function FitWidth()
    local fixed = 0
    for _, col in ipairs(win.cands.columns) do fixed = fixed + col.width end
    local width = math.min(FRAME_PAD + ITEMS_W + fixed + NOTE_W + LIST_PAD, UIParent:GetWidth() - 40)
    win:SetWidth(width)
    win.items:SetWidth(math.max(ITEMS_MIN, math.min(ITEMS_W, width - FRAME_PAD - fixed - NOTE_MIN - LIST_PAD)))
end

local function Create()
    win = CreateFrame("Frame", "IronLedgerCouncil", UIParent, "BackdropTemplate")
    win:SetSize(1000, 460)
    win:SetPoint("CENTER", 0, 60)
    UI:Layer(win, "child")
    win:SetClampedToScreen(true)
    win:SetMovable(true)
    win:EnableMouse(true)
    win:RegisterForDrag("LeftButton")
    win:SetScript("OnDragStart", win.StartMoving)
    win:SetScript("OnDragStop", win.StopMovingOrSizing)
    UI:Skin(win, "window", true)
    tinsert(UISpecialFrames, "IronLedgerCouncil")
    win.title = UI:Text(win, "title")
    win.title:SetPoint("TOPLEFT", 10, -8)
    local close = UI:TitleBar(win, win.title)
    win.takeover = UI:Button(win, L["Take Over the Session"], 170, 20, function() LC:TakeOver() end)
    win.takeover:SetPoint("RIGHT", close, "LEFT", -8, 0)
    UI:Tooltip(win.takeover, L["The host has left. As a Master Looter standby you can continue the session."])

    win.items = UI:List(win, {
        selectable = true, rowHeight = 22,
        columns = {
            { title = L["Item"], width = 0, get = function(item) return item.link end, link = function(item) return item.link end },
            { title = L["State"], width = 96, get = function(item) return STATE[item.state] or item.state, unpack(UI.colors.light) end },
        },
        onClick = function(item) selected = item.n; Refresh() end,
    })
    win.items:SetPoint("TOPLEFT", 8, -34)
    win.items:SetPoint("BOTTOMLEFT", 8, 40)
    win.items:SetWidth(ITEMS_W)

    win.cands = UI:List(win, { columns = Columns(), rowHeight = 22, onClick = OnCandidateClick,
        tooltip = function(tt, c)
            local _, names = VotesFor(c.guid)
            tt:AddLine(IL.Roster:Name(c.guid))
            if #names > 0 then tt:AddLine(format(L["Votes: %s"], table.concat(names, ", ")), 1, 1, 1, true) end
            for _, link in ipairs(c.eq or {}) do tt:AddLine(format(L["Wears %s"], link)) end
            local v = LC:View()
            local won = IL.LootHistory:Counts(IL.Roster:Main(c.guid), v and v.team)
            for _, o in ipairs(won.others) do
                tt:AddLine(format(L["Won %d this tier on %s"], o.n, IL.Teams:Name(o.team)), unpack(UI.colors.light))
            end
            return true
        end })
    win.cands:SetPoint("TOPLEFT", win.items, "TOPRIGHT", 8, 0)
    win.cands:SetPoint("BOTTOMRIGHT", -8, 64)
    win.status = UI:Text(win, "small")
    win.status:SetPoint("TOPLEFT", win.cands, "BOTTOMLEFT", 2, -6)
    win.status:SetPoint("RIGHT", -8, 0)

    local h = {}
    h.close = UI:Button(win, L["Close Round"], 100, 22, function() LC:CloseRound(selected) end)
    h.escalate = UI:Button(win, L["Escalate"], 90, 22, function()
        UI:Prompt(L["Escalate"], L["Why is the council stuck? (sent to the Final Authority)"], "", function(text)
            if LC:Escalate(selected, text) == false then
                IL:Print(L["No Final Authority or deputy is available. The item is held; you can retry or roll."])
            end
        end)
    end)
    h.roll = UI:Button(win, L["Roll Fallback"], 100, 22, function()
        UI:Confirm(L["Roll Fallback"], L["Roll among the top candidates?"], function() LC:RollFallback(selected) end)
    end)
    h.award = UI:Button(win, L["Award..."], 90, 22, function(s) ReasonMenu(s, selected) end)
    h.reopen = UI:Button(win, L["Winner Declined"], 110, 22, function()
        UI:Confirm(L["Winner Declined"], L["Reopen this item without the winner?"], function() LC:Reopen(selected) end)
    end)
    h.finish = UI:Button(win, L["End Session"], 100, 22, function()
        UI:Confirm(L["End Session"], L["End the loot council session?"], function() LC:EndSession() end)
    end)
    local prev
    for _, key in ipairs({ "close", "escalate", "roll", "award", "reopen", "finish" }) do
        if prev then h[key]:SetPoint("LEFT", prev, "RIGHT", 6, 0) else h[key]:SetPoint("BOTTOMLEFT", win.cands, "BOTTOMLEFT", 0, -56) end
        prev = h[key]
    end
    win.host = h
    win.trades = UI:Text(win, "small")
    win.trades:SetPoint("BOTTOMLEFT", 10, 14)
    win.trades:SetTextColor(unpack(UI.colors.warn))
end

function UI:ShowCouncil()
    if not win then Create() end
    FitWidth()
    win:Show()
    Refresh()
end

IL:Listen("CHANGED", function(changed) if changed.lc or changed.trades then Refresh() end end)
IL:Listen("LC_SEAT", function(item) if item.seat == "voter" then selected = item.n; UI:ShowCouncil() end end)
IL:Listen("LC_ESC", function(item) selected = item.n; UI:ShowCouncil() end)
IL:Listen("LC_OPEN", function(view) if view.host == IL.Roster.me then UI:ShowCouncil() end end)
IL.commands.council = function() UI:ShowCouncil() end

---------------------------------------------------------------------------
-- Start prompt for the Master Looter, and the trade helper.
---------------------------------------------------------------------------
local prompt
IL:Listen("LC_LOOT_READY", function(items)
    if LC:Session() then return end
    if not prompt then
        prompt = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
        prompt:SetSize(320, 84)
        prompt:SetPoint("TOP", 0, -100)
        UI:Layer(prompt, "child")
        UI:Skin(prompt, "window", true)
        prompt.text = UI:Text(prompt, "normal")
        prompt.text:SetPoint("TOPLEFT", 10, -10)
        -- Only the teams this character may host for: any with lc.ml, else those it's the Master Looter of.
        prompt.team = UI:TeamDropdown(prompt, 150, function() return prompt.teamId end,
            function(id) prompt.teamId = id end, { filter = function(t) return LC:CanHost(IL.Roster.me, t.id) end })
        prompt.team:SetPoint("BOTTOMLEFT", 10, 10)
        local start = UI:Button(prompt, L["Start Council"], 130, 22, function()
            IL.MasterLoot:StartFromLoot(prompt.teamId)
            prompt:Hide()
        end)
        start:SetPoint("BOTTOMRIGHT", -10, 10)
        local x = UI:Button(prompt, "X", 20, 18, function() prompt:Hide() end)
        x:SetPoint("TOPRIGHT", -4, -4)
    end
    if not (prompt.teamId and LC:CanHost(IL.Roster.me, prompt.teamId)) then prompt.teamId = IL.MasterLoot:DefaultTeam() end
    prompt.team:Refresh()
    prompt.text:SetText(format(L["%d item(s) for the loot council"], #items))
    prompt:Show()
end)
IL:Listen("LC_LOOT_CLOSED", function() if prompt then prompt:Hide() end end)

local tradeHelper
IL:Listen("LC_TRADE", function(t)
    if not t then
        if tradeHelper then tradeHelper:Hide() end
        return
    end
    if not tradeHelper then
        tradeHelper = UI:Button(UIParent, "", 260, 26)
        UI:Layer(tradeHelper, "child")
        tradeHelper:SetPoint("BOTTOM", TradeFrame or UIParent, "TOP", 0, 4)
    end
    tradeHelper:SetLabel(format(L["Put %s in the trade"], t.link))
    tradeHelper:SetScript("OnClick", function() IL.MasterLoot:PutInTrade(t) end)
    tradeHelper:Show()
end)
