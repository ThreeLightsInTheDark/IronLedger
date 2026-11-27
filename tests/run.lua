--[[
Runs offline test files: luajit tests/run.lua tests/test_*.lua
Each test file calls test(name, fn). fn gets a fresh World (tests/wowstub.lua). A test fails on an assertion error
or on any Lua error a simulated client caught.
]]
package.path = "./tests/?.lua;" .. package.path
local World = require("wowstub")

local results = { pass = 0, fail = 0 }
local current

function test(name, fn)
    local w = World.new()
    local ok, err = xpcall(function() fn(w) end, debug.traceback)
    if ok and #w.errors > 0 then ok, err = false, "client error:\n" .. w.errors[1] end
    if ok then
        results.pass = results.pass + 1
    else
        results.fail = results.fail + 1
        print(("FAIL  %s: %s\n      %s"):format(current, name, tostring(err):gsub("\n", "\n      ")))
    end
end

function eq(actual, expected, msg)
    if actual ~= expected then
        error(("%s: expected %s, got %s"):format(msg or "value", tostring(expected), tostring(actual)), 2)
    end
end

function truthy(v, msg)
    if not v then error((msg or "expected a true value") .. ", got " .. tostring(v), 2) end
end

function falsy(v, msg)
    if v then error((msg or "expected a false value") .. ", got " .. tostring(v), 2) end
end

for _, file in ipairs(arg) do
    current = file:match("([^/]+)%.lua$")
    local before = results.pass + results.fail
    local chunk, err = loadfile(file)
    if not chunk then
        print("FAIL  " .. current .. ": " .. err)
        results.fail = results.fail + 1
    else
        local ok, e = xpcall(chunk, debug.traceback)
        if not ok then
            print("FAIL  " .. current .. ": " .. e)
            results.fail = results.fail + 1
        end
    end
    print(("      %-24s %d test(s)"):format(current, results.pass + results.fail - before))
end
print(("%d passed, %d failed"):format(results.pass, results.fail))
os.exit(results.fail == 0 and 0 or 1)
