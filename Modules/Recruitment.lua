-- Recruitment and trials (spec 3.10): applicants and trial raiders with dates and officer-only notes. The data
-- only ever reaches members with recruit.view.
local _, IL = ...
local L = IL.L
local Recruit = IL:NewModule("Recruitment")

Recruit.STATUSES = { "applicant", "trial", "accepted", "declined" }
Recruit.LABELS = { applicant = L["Applicant"], trial = L["On Trial"], accepted = L["Accepted"], declined = L["Declined"] }

function Recruit:OnInit()
    -- id = new id; d = { name, class, role, status, trialStart, trialEnd, contact, notes = { { ts, by, text } } }
    IL.Sync:RegisterDataset("recruits", {
        class = "officer", capability = "recruit.view", visibleTo = "recruit.view",
        validate = function(rec)
            return type(rec.d.name) == "string" and #rec.d.name <= 60 and IL.Util.Contains(Recruit.STATUSES, rec.d.status)
                and type(rec.d.notes) == "table"
        end,
    })
end

function Recruit:List(status)
    local list = IL.Sync:Query("recruits", function(r) return not status or r.d.status == status end)
    table.sort(list, function(a, b) return a.d.name < b.d.name end)
    return list
end

function Recruit:Add(name, class, role, contact)
    local id = IL.Sync:NewId()
    return IL.Sync:Put("recruits", id, { name = name, class = class, role = role, contact = contact,
        status = "applicant", notes = {} }) and id
end

local function Edit(id, fn)
    local r = IL.Sync:Get("recruits", id)
    if not r then return false end
    local d = IL.Util.Copy(r.d)
    fn(d)
    return IL.Sync:Put("recruits", id, d)
end

function Recruit:SetStatus(id, status, trialDays)
    return Edit(id, function(d)
        d.status = status
        if status == "trial" then
            d.trialStart = GetServerTime()
            d.trialEnd = GetServerTime() + (trialDays or 14) * 86400
        end
    end)
end

function Recruit:Note(id, text)
    return Edit(id, function(d) d.notes[#d.notes + 1] = { ts = GetServerTime(), by = IL.Roster.me, text = text } end)
end

function Recruit:Delete(id)
    return IL.Sync:Delete("recruits", id)
end

-- Trials ending within days (or already over).
function Recruit:TrialsDue(days)
    local now, out = GetServerTime(), {}
    for _, r in ipairs(Recruit:List("trial")) do
        if r.d.trialEnd and r.d.trialEnd - now < (days or 3) * 86400 then out[#out + 1] = r end
    end
    return out
end

function Recruit:OnGuildReady()
    if not IL.Perm:Me("recruit.view") then return end
    C_Timer.After(30, function()
        local due = Recruit:TrialsDue(3)
        if #due > 0 then IL:Print(format(L["%d trial(s) end within 3 days. See Recruitment."], #due)) end
    end)
end
