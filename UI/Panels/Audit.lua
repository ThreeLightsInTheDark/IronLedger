-- The council audit (officers): how each council member has voted.
local _, IL = ...
local L = IL.L
local UI = IL.UI

local A = {}

local function AuditRows()
    local stats = {}
    local function S(g)
        stats[g] = stats[g] or { guid = g, served = 0, sub = 0, recused = 0, votes = 0, escalated = 0 }
        return stats[g]
    end
    for _, rec in ipairs(IL.LootHistory:Records()) do
        for g, kind in pairs(rec.d.seats or {}) do
            local s = S(g)
            if (rec.d.recused or {})[g] then
                s.recused = s.recused + 1
            else
                s.served = s.served + 1
                if kind == "sub" then s.sub = s.sub + 1 end
            end
        end
        local votes = IL.LootHistory:Votes(rec.id)
        for _, round in ipairs(votes or {}) do
            for voter in pairs(round) do S(voter).votes = S(voter).votes + 1 end
        end
    end
    local rows = {}
    for _, s in pairs(stats) do rows[#rows + 1] = s end
    table.sort(rows, function(a, b) return a.served > b.served end)
    return rows
end

UI:RegisterPanel({
    id = "audit", group = "loot", title = L["Council Audit"], order = 25, capability = "loot.edit",
    listens = { "loot", "lootVotes" },
    build = function(f)
        local head = UI:Heading(f, L["Council Participation This Tier"])
        head:SetPoint("TOPLEFT", 4, -4)
        A.list = UI:List(f, {
            sortable = true,
            columns = {
                UI:PlayerColumn(L["Member"], 200, function(r) return r.guid end),
                { title = L["Decisions Voted On"], width = 130, get = function(r) return tostring(r.served) end },
                { title = L["As Substitute"], width = 110, get = function(r) return tostring(r.sub) end },
                { title = L["Stepped Aside"], width = 110, get = function(r) return tostring(r.recused) end },
                { title = L["Votes Cast"], width = 0, get = function(r) return tostring(r.votes) end },
            },
        })
        A.list:SetPoint("TOPLEFT", 4, -26)
        A.list:SetPoint("BOTTOMRIGHT", -4, 4)
        A.frame = f
    end,
    refresh = function() if A.frame then A.list:SetRows(AuditRows()) end end,
})
