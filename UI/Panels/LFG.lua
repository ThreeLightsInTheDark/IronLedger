-- Looking for Group: every member's LFG and LFM posts, newest first, each up for a few hours. Click a post to whisper
-- or invite its poster, or to take your own down.
local _, IL = ...
local L = IL.L
local UI = IL.UI
local G = IL.Groups

local P = {}

-- Role icons inline in text (the group finder's own atlas art); size defaults to 14.
local ROLE_ATLAS = { tank = "groupfinder-icon-role-micro-tank", healer = "groupfinder-icon-role-micro-heal",
    dps = "groupfinder-icon-role-micro-dps" }

function UI.RoleMark(role, size)
    size = size or 14
    return ROLE_ATLAS[role] and ("|A:" .. ROLE_ATLAS[role] .. ":" .. size .. ":" .. size .. "|a") or ""
end

-- A dropdown of dungeons (IL.DUNGEONS) with their level ranges. get() and set(key).
function UI:DungeonDropdown(parent, w, get, set)
    return UI:Dropdown(parent, w, 22, function() return IL.DungeonName(get()) end, function()
        local items = {}
        for _, d in ipairs(IL.DUNGEONS) do
            local levels = IL.DungeonLevels(d.key)
            items[#items + 1] = { text = d.name .. (levels ~= "" and UI.Color("dim", "  " .. levels) or ""),
                checked = get() == d.key, onSelect = function() set(d.key) end }
        end
        return items
    end)
end

---------------------------------------------------------------------------
-- Post form: LFG (my role) or LFM (roles needed), dungeon, note, how long it stays up.
---------------------------------------------------------------------------
local F = {}

local function SavePost()
    local d = { kind = F.kind, dungeon = F.dungeon, note = strtrim(F.note:GetText()) }
    if d.note == "" then d.note = nil end
    if F.dungeon == "other" then
        d.other = strtrim(F.other:GetText())
        if d.other == "" then return IL:Print(L["Type the dungeon's name, or pick one from the list."]) end
    end
    if F.kind == "lfg" then
        d.role = F.role
    else
        d.need = {}
        local total = 0
        for _, role in ipairs(G.ROLES) do
            d.need[role] = tonumber(F.need[role]:GetText()) or 0
            total = total + d.need[role]
        end
        if total == 0 then return IL:Print(L["Say which roles you still need."]) end
    end
    if G:Post(d, F.hours, F.editing) then F.win:Hide() end
end

-- kind: "lfg" or "lfm"; post: one of mine to change.
local function OpenForm(kind, post)
    if not F.win then
        local win = UI:FormWindow("IronLedgerLFGPost", "", 460, 300)
        F.win = win
        local form = UI:Form(win, 110)
        F.dungeonDD = form:Place(UI:DungeonDropdown(win, 260, function() return F.dungeon end, function(key)
            F.dungeon = key
            F.other:SetShown(key == "other")
        end), L["Dungeon"])
        F.other = UI:Edit(win, 200, 22, { maxLetters = 40, placeholder = L["Dungeon Name"] })
        F.other:SetPoint("LEFT", F.dungeonDD, "RIGHT", 8, 0)
        F.roleRow = form.y
        F.roleLabel = form:Label(L["My Role"], F.roleRow)
        F.roleDD = form:Place(UI:Dropdown(win, 140, 22, function() return F.role and (UI.RoleMark(F.role) .. " " .. G.LABELS[F.role]) or "" end,
            function()
                local items = {}
                for _, role in ipairs(IL.Roster:AllowedRoles(IL.Roster.me, G.ROLES)) do
                    items[#items + 1] = { text = UI.RoleMark(role) .. " " .. G.LABELS[role], checked = F.role == role,
                        onSelect = function() F.role = role end }
                end
                return items
            end))
        -- LFM: the roles still needed, in the same row as LFG's role.
        F.needLabel = form:Label(L["Still Needed"], F.roleRow)
        F.need = {}
        for i, role in ipairs(G.ROLES) do
            local x = form.x + (i - 1) * 90
            local mark = UI:Text(win, "normal")
            mark:SetPoint("LEFT", win, "TOPLEFT", x, F.roleRow - 11)
            mark:SetText(UI.RoleMark(role, 20))
            local eb = UI:Edit(win, 40, 22, { numeric = true, maxLetters = 1 })
            eb:SetPoint("TOPLEFT", win, "TOPLEFT", x + 22, F.roleRow)
            eb.mark = mark
            F.need[role] = eb
        end
        F.note = form:Edit(L["Note"], 300, { maxLetters = 120 })
        F.hoursDD = form:Dropdown(L["Keep It Up For"], 140, function() return F.hours and format(L["%d hour(s)"], F.hours) or "" end,
            function()
                local items = {}
                for _, h in ipairs(G.HOURS) do
                    items[#items + 1] = { text = format(L["%d hour(s)"], h), checked = F.hours == h,
                        onSelect = function() F.hours = h end }
                end
                return items
            end)
        F.ok = form:Buttons(L["Post"], SavePost)
    end
    local d = post and post.d or {}
    F.kind, F.editing = kind, post and post.id
    F.dungeon, F.role, F.hours = d.dungeon or "lbrs", IL.Roster:FixRole(IL.Roster.me, d.role or "dps"), 2
    F.win.title:SetText(kind == "lfg" and L["Looking for Group"] or L["Looking for More"])
    F.ok:SetLabel(post and L["Save"] or L["Post"])
    F.other:SetText(d.other or "")
    F.other:SetShown(F.dungeon == "other")
    F.note:SetText(d.note or "")
    local lfm = kind == "lfm"
    F.roleDD:SetShown(not lfm)
    F.roleLabel:SetShown(not lfm)
    F.needLabel:SetShown(lfm)
    for _, role in ipairs(G.ROLES) do
        F.need[role]:SetShown(lfm)
        F.need[role].mark:SetShown(lfm)
        F.need[role]:SetText(tostring(d.need and d.need[role] or 0))
    end
    for _, dd in ipairs({ F.dungeonDD, F.roleDD, F.hoursDD }) do dd:Refresh() end
    F.win:Show()
end

local function PostMenu(p)
    local items = {}
    if G:IsMine(p) then
        items[#items + 1] = { text = L["Edit"], onSelect = function() OpenForm(p.d.kind, p) end }
        items[#items + 1] = { text = L["Take It Down"], onSelect = function() G:RemovePost(p.id) end }
    elseif IL.Roster:IsOnline(p.d.char) then
        items[#items + 1] = { text = format(L["Whisper %s"], IL.Roster:Name(p.d.char)), onSelect = function()
            ChatFrameUtil.SendTell(IL.Roster:Get(p.d.char).name)
        end }
        items[#items + 1] = { text = format(L["Invite %s"], IL.Roster:Name(p.d.char)), onSelect = function()
            G:Invite(p.d.char)
        end }
    end
    if #items > 0 then UI:OpenMenu(P.list, items, 200) end
end

UI:RegisterPanel({
    id = "lfg", group = "groups", title = L["Looking for Group"], order = 1,
    listens = { "lfgPosts", "roster" },
    build = function(f)
        local head = UI:Heading(f, L["Looking for Group"])
        head:SetPoint("TOPLEFT", 4, -4)
        P.lfg = UI:Button(f, L["I'm Looking for a Group"], 190, 22, function() OpenForm("lfg") end)
        P.lfg:SetPoint("TOPLEFT", 4, -26)
        P.lfm = UI:Button(f, L["My Group Needs More"], 170, 22, function() OpenForm("lfm") end)
        P.lfm:SetPoint("LEFT", P.lfg, "RIGHT", 8, 0)
        P.list = UI:List(f, {
            sortable = true,
            rowHeight = 22,
            columns = {
                UI:PlayerColumn(L["Player"], 170, function(p) return p.d.char end),
                { title = L["Wants"], width = 130, get = function(p)
                    return G.LABELS[p.d.kind], unpack(p.d.kind == "lfm" and UI.colors.gold or UI.colors.light)
                end },
                { title = L["Dungeon"], width = 210, get = function(p) return IL.DungeonName(p.d.dungeon, p.d.other) end },
                { title = L["Roles"], width = 140, get = function(p)
                    if p.d.kind == "lfg" then return UI.RoleMark(p.d.role) .. " " .. G:PostRoles(p) end
                    local parts = {}
                    for _, role in ipairs(G.ROLES) do
                        local n = p.d.need and p.d.need[role] or 0
                        if n > 0 then parts[#parts + 1] = n .. UI.RoleMark(role) end
                    end
                    return table.concat(parts, "  ")
                end },
                { title = L["Note"], width = 0, get = function(p) return p.d.note or "", unpack(UI.colors.light) end },
                { title = L["Left"], width = 70, sort = function(p) return p.d.expires end, get = function(p) return IL.Time.Left(p.d.expires), unpack(UI.colors.dim) end },
            },
            tooltip = function(tt, p)
                tt:AddLine(IL.Roster:Colored(p.d.char))
                tt:AddLine(G.LABELS[p.d.kind] .. ": " .. IL.DungeonName(p.d.dungeon, p.d.other), 1, 1, 1)
                local levels = IL.DungeonLevels(p.d.dungeon)
                if levels ~= "" then tt:AddLine(format(L["Levels %s"], levels), unpack(UI.colors.light)) end
                if p.d.note then tt:AddLine(p.d.note, 0.8, 0.8, 0.8, true) end
                tt:AddLine(format(L["Posted %s"], IL.Time.Ago(p.ts)), unpack(UI.colors.dim))
                tt:AddLine(G:IsMine(p) and L["Click to change it or take it down."] or L["Click to whisper or invite."],
                    0.6, 0.8, 1)
            end,
            onClick = PostMenu,
        })
        P.list:SetPoint("TOPLEFT", 4, -56)
        P.list:SetPoint("BOTTOMRIGHT", -4, 4)
        P.list.empty:SetText(L["Nobody is looking for a group right now. Post one and guild members see it at once."])
        -- Posts count down and expire while the page is open; nothing runs while it's closed.
        local function Start()
            if not P.ticker then P.ticker = C_Timer.NewTicker(30, P.refresh) end
        end
        f:HookScript("OnShow", Start)
        Start()  -- a new frame is already shown, so OnShow doesn't fire for the first opening
        f:HookScript("OnHide", function()
            if P.ticker then P.ticker:Cancel() end
            P.ticker = nil
        end)
        P.frame = f
    end,
    refresh = function() P.refresh() end,
})

function P.refresh()
    if not P.frame then return end
    P.list:SetRows(G:Posts())
end
