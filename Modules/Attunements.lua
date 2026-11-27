-- Attunements (spec 3.10): each character's own client reports which raids it is attuned for, from the
-- requirements in Data/Raids.lua (items held, quests completed).
local _, IL = ...
local Attune = IL:NewModule("Attunements")

function Attune:OnInit()
    -- id = char GUID; d = { raids = { [raid key] = true | false }, ts }
    IL.Sync:RegisterDataset("attune", {
        class = "member",
        validate = function(rec) return type(rec.d.raids) == "table" end,
    })
end

local function Check(req)
    for _, id in ipairs(req.items or {}) do
        if C_Item.GetItemCount(id, true) == 0 then return false end
    end
    for _, id in ipairs(req.quests or {}) do
        if not C_QuestLog.IsQuestFlaggedCompleted(id) then return false end
    end
    return true
end

function Attune:Scan()
    if not IL.ready then return end
    local raids = {}
    for _, raid in ipairs(IL.RAIDS) do
        if raid.attune then raids[raid.key] = Check(raid.attune) end
    end
    local old = IL.Sync:Get("attune", IL.Roster.me)
    if old and IL.Util.Canon(old.d.raids) == IL.Util.Canon(raids) then return end
    IL.Sync:Put("attune", IL.Roster.me, { raids = raids, ts = GetServerTime() })
end

function Attune:OnGuildReady()
    local queued
    local function Queue()
        if queued then return end
        queued = true
        C_Timer.After(5, function()
            queued = false
            Attune:Scan()
        end)
    end
    Queue()
    IL:On("BAG_UPDATE_DELAYED", Queue)
    IL:On("QUEST_TURNED_IN", Queue)
end

-- true / false, or nil when the character hasn't reported.
function Attune:Status(char, raidKey)
    local rec = IL.Sync:Get("attune", char)
    if not rec then return nil end
    return rec.d.raids[raidKey]
end

-- Raids that have attunement requirements.
function Attune:Raids()
    local out = {}
    for _, raid in ipairs(IL.RAIDS) do
        if raid.attune then out[#out + 1] = raid end
    end
    return out
end
