-- Times are stored as server epoch seconds (GetServerTime) and shown in server time and local time.
local _, IL = ...
local L = IL.L
local Time = {}
IL.Time = Time

local WEEK = 7 * 24 * 3600
local offset, offsetAt

-- Seconds to add to an epoch time so date() shows the server's wall clock instead of the computer's. Rounded to 15
-- minutes and refreshed hourly, which covers daylight saving changes.
function Time.ServerOffset()
    local now = GetServerTime()
    if not offset or now - offsetAt > 3600 then
        local c = C_DateAndTime.GetCurrentCalendarTime()
        local wall = time({ year = c.year, month = c.month, day = c.monthDay, hour = c.hour, min = c.minute,
            sec = date("*t", now).sec })
        offset, offsetAt = floor((wall - now) / 900 + 0.5) * 900, now
    end
    return offset
end

function Time.Server(ts, fmt)
    return date(fmt or "%a %d %b %H:%M", ts + Time.ServerOffset())
end

function Time.Local(ts, fmt)
    return date(fmt or "%a %d %b %H:%M", ts)
end

-- Server wall clock to epoch seconds.
function Time.FromServer(year, month, day, hour, minute)
    return time({ year = year, month = month, day = day, hour = hour, min = minute, sec = 0 }) - Time.ServerOffset()
end

-- Server wall-clock date of an epoch time: { year, month, day }.
function Time.DayOf(ts)
    local t = date("*t", ts + Time.ServerOffset())
    return { year = t.year, month = t.month, day = t.day }
end

-- "YYYY-MM-DD", which compares in date order.
function Time.DayKey(d) return format("%04d-%02d-%02d", d.year, d.month, d.day) end

-- The day that is `offset` days after d (date() normalises month and year rollovers).
function Time.AddDays(d, offset)
    local t = date("*t", time({ year = d.year, month = d.month, day = d.day + offset, hour = 12 }))
    return { year = t.year, month = t.month, day = t.day }
end

function Time.DayLabel(d)
    return date("%a %d %b %Y", time({ year = d.year, month = d.month, day = d.day, hour = 12 }))
end

-- "HH:MM" for minutes after midnight.
function Time.Clock(minutes) return format("%02d:%02d", floor(minutes / 60), minutes % 60) end

-- How long until ts, short: "1h 20m", "45m", or "" once it has passed.
function Time.Left(ts)
    local d = ts - GetServerTime()
    if d <= 0 then return "" end
    if d < 3600 then return format(L["%dm"], math.ceil(d / 60)) end
    return format(L["%dh %dm"], floor(d / 3600), floor(d % 3600 / 60))
end

-- Both clocks, or one when the computer is set to the server's time zone.
function Time.Both(ts)
    local server, here = Time.Server(ts), Time.Local(ts)
    if server == here then return server end
    return format(L["%s server (%s local)"], server, here)
end

-- Start of the raid week containing ts (the weekly reset before it).
function Time.WeekStart(ts)
    local now = GetServerTime()
    local nextReset = now + (C_DateAndTime.GetSecondsUntilWeeklyReset() or 0)
    return nextReset - WEEK * math.ceil((nextReset - ts) / WEEK)
end

function Time.Ago(ts)
    local d = GetServerTime() - ts
    if d < 60 then return L["just now"] end
    if d < 3600 then return format(L["%dm ago"], floor(d / 60)) end
    if d < 86400 then return format(L["%dh ago"], floor(d / 3600)) end
    return format(L["%dd ago"], floor(d / 86400))
end
