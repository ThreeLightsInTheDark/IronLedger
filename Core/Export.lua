--[[
Copy-paste exports (CSV and JSON). Modules register an export with its columns and a function returning rows.
The formats are documented in docs/EXPORT-FORMATS.md, since a Discord bridge may parse them.
]]
local _, IL = ...
local Export = {}
IL.Export = Export

Export.list = {}

-- def: { id, label, columns = { "name", ... }, capability, rows = function() -> { { name = value, ... }, ... } }
function Export:Register(def)
    Export.list[#Export.list + 1] = def
end

local function CsvField(v)
    v = v == nil and "" or tostring(v)
    if v:find('[,"\n]') then v = '"' .. v:gsub('"', '""') .. '"' end
    return v
end

local function JsonValue(v)
    local kind = type(v)
    if kind == "number" then return format("%.10g", v) end
    if kind == "boolean" then return tostring(v) end
    if v == nil then return "null" end
    local s = tostring(v):gsub('[%c"\\]', function(ch)
        if ch == '"' then return '\\"' end
        if ch == "\\" then return "\\\\" end
        if ch == "\n" then return "\\n" end
        return format("\\u%04x", ch:byte())
    end)
    return '"' .. s .. '"'
end

-- WoW color codes and hyperlinks don't belong in exported text.
local function Plain(v)
    if type(v) ~= "string" then return v end
    return (v:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|H.-|h(.-)|h", "%1"))
end

function Export:Csv(def)
    local lines = { table.concat(def.columns, ",") }
    for _, row in ipairs(def.rows()) do
        local fields = {}
        for i, col in ipairs(def.columns) do fields[i] = CsvField(Plain(row[col])) end
        lines[#lines + 1] = table.concat(fields, ",")
    end
    return table.concat(lines, "\n")
end

function Export:Json(def)
    local items = {}
    for _, row in ipairs(def.rows()) do
        local fields = {}
        for _, col in ipairs(def.columns) do fields[#fields + 1] = JsonValue(col) .. ":" .. JsonValue(Plain(row[col])) end
        items[#items + 1] = "{" .. table.concat(fields, ",") .. "}"
    end
    return '{"export":' .. JsonValue(def.id) .. ',"guild":' .. JsonValue(IL.guildKey) .. ',"generated":'
        .. GetServerTime() .. ',"rows":[' .. table.concat(items, ",") .. "]}"
end
