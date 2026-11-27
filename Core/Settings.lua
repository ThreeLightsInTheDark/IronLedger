-- Settings. Guild-scope settings are synced records (one per setting) that need a capability to change; personal
-- settings are stored for this account only. Modules register their settings in their own files.
local _, IL = ...
local L = IL.L
local Settings = IL:NewModule("Settings")

Settings.defs = {}
Settings.order = {}

-- def: { default, scope = "guild" | "personal", type = "boolean" | "number" | "money" | "string" | "choice" | "time",
--        label, group, capability (guild scope, default admin.config), choices = { {value, label}, ... }, min, max }
function Settings:Register(key, def)
    def.key = key
    def.scope = def.scope or "guild"
    Settings.defs[key] = def
    Settings.order[#Settings.order + 1] = key
end

function Settings:OnInit()
    IL.Sync:RegisterDataset("settings", {
        class = "high", capability = "admin.config",
        -- Each setting can name its own capability; settings this version doesn't know need admin.config.
        canWrite = function(sender, rec)
            local def = Settings.defs[rec.id]
            return IL.Perm:Has(sender, def and def.capability or "admin.config")
        end,
        validate = function(rec)
            local def = Settings.defs[rec.id]
            if not def then return true end
            local v = rec.d.v
            if def.type == "boolean" then return type(v) == "boolean" end
            if def.type == "time" then return type(v) == "number" and v >= 0 end
            if def.type == "number" or def.type == "money" then  -- money is in copper
                return type(v) == "number" and (not def.min or v >= def.min) and (not def.max or v <= def.max)
            end
            if def.type == "choice" then
                for _, c in ipairs(def.choices) do
                    if c[1] == v then return true end
                end
                return false
            end
            return type(v) == "string" and #v <= 200
        end,
    })
end

function Settings:Get(key)
    local def = Settings.defs[key]
    local v
    if def.scope == "personal" then
        v = IL.guild and IL.guild.prefs[key]
    else
        local rec = IL.Sync:Get("settings", key)
        if rec and rec.ver and not rec.del then v = rec.d.v end
    end
    if v == nil then return def.default end
    return v
end

function Settings:CanEdit(key)
    local def = Settings.defs[key]
    return def.scope == "personal" or IL.Perm:Me(def.capability or "admin.config")
end

function Settings:Set(key, value)
    local def = Settings.defs[key]
    if def.scope == "personal" then
        IL.guild.prefs[key] = value
        IL:Changed("settings")
        return true
    end
    return IL.Sync:Put("settings", key, { v = value })
end

-- Core settings.
Settings:Register("syncInterval", {
    default = 300, type = "number", min = 60, max = 3600, group = L["Sync"],
    label = L["Seconds between sync checks"],
})
Settings:Register("tierStart", {
    default = 0, type = "time", group = L["General"],
    label = L["Start of the current raid tier (loot and attendance count from here)"],
    format = function(v) return v == 0 and L["not set"] or IL.Time.Server(v) end,
})
Settings:Register("retentionDays", {
    default = 120, type = "number", min = 14, max = 730, group = L["General"],
    label = L["Days to keep finished events, orders and posts"],
})
