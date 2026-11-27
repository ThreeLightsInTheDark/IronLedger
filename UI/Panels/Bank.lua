-- The guild bank ledger.
local _, IL = ...
local L = IL.L
local UI = IL.UI

local K = {}

UI:RegisterPanel({
    id = "bank", group = "economy", title = L["Bank"], order = 63,
    listens = { "bank" },
    build = function(f)
        local head = UI:Heading(f, L["Guild Bank and Bank Characters"])
        head:SetPoint("TOPLEFT", 4, -4)
        K.holders = UI:List(f, {
            selectable = true,
            columns = {
                UI:PlayerColumn(L["Holder"], 150, function(r) return r.id ~= "guild" and r.id or nil end,
                    { fallback = function() return L["Guild Bank"] end }),
                { title = L["Gold"], width = 90, get = function(r) return IL.Util.Money(r.d.money), unpack(UI.colors.gold) end },
                { title = L["Updated"], width = 0, get = function(r) return IL.Time.Ago(r.d.ts), 0.7, 0.7, 0.7 end },
            },
            onClick = function(r) K.sel = r.id; K.refresh() end,
        })
        -- Holders on the left, the selected holder's items on the right; both lists start under the search row.
        K.holders:SetPoint("TOPLEFT", 4, -56)
        K.holders:SetPoint("BOTTOMLEFT", 4, 4)
        K.holders:SetWidth(320)
        K.search = UI:Edit(f, 240, 22, { placeholder = L["Search Items"],
            onChange = function(t) K.filter = strlower(t); K.refresh() end })
        K.search:SetPoint("TOPLEFT", 4 + 320 + 12, -28)
        K.items = UI:List(f, {
            sortable = true,
            columns = {
                { title = L["Item"], width = 0, get = function(r) return r.name end, link = function(r) return "item:" .. r.id end },
                { title = L["Count"], width = 70, get = function(r) return tostring(r.count) end },
            },
        })
        K.items:SetPoint("TOPLEFT", K.holders, "TOPRIGHT", 12, 0)
        K.items:SetPoint("BOTTOMRIGHT", -4, 110)
        K.log = UI:Text(f, "small")
        K.log:SetPoint("TOPLEFT", K.items, "BOTTOMLEFT", 4, -6)
        K.log:SetPoint("RIGHT", -4, 0)
        K.log:SetWordWrap(true)
        K.log:SetJustifyV("TOP")
        K.log:SetHeight(100)
        K.frame = f
    end,
    refresh = function() K.refresh() end,
})

function K.refresh()
    if not K.frame then return end
    local holders = IL.Bank:Holders()
    if not K.sel and holders[1] then K.sel = holders[1].id end
    K.holders.selected = nil
    local rec
    for _, h in ipairs(holders) do if h.id == K.sel then K.holders.selected, rec = h, h end end
    K.holders:SetRows(holders)
    local rows = {}
    if rec then
        for id, count in pairs(rec.d.items) do
            local name = C_Item.GetItemNameByID(id) or ("item:" .. id)
            if not K.filter or K.filter == "" or strlower(name):find(K.filter, 1, true) then
                rows[#rows + 1] = { id = id, name = name, count = count }
            end
        end
    end
    table.sort(rows, function(a, b) return a.name < b.name end)
    K.items:SetRows(rows)
    K.log:SetText(rec and rec.d.log and (L["Recent log: "] .. table.concat(rec.d.log, "; ")) or "")
    K.holders.empty:SetText(L["Nothing recorded yet. Open the guild bank (with bank permission), or log in a bank character."])
end
