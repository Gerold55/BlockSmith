-- SPDX-License-Identifier: LGPL-2.1-or-later
-- Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
-- clock.lua - the engine's own clock for mods: one place to ask "what time is it?", to time your own work,
-- and to run something later or on repeat. Every mod can use it (the base mod makes it the global `clock`).
--
-- Two kinds of time, and you choose:
--   REAL time   seconds that pass on the wall, whatever the game does. Use it to measure speed (profiling, timeouts).
--   GAME time   game ticks (20 a second). It follows the world: it stops when the tick clock is frozen
--               (engine.tick_control{frozen=true}), runs faster or slower with the tick rate, and is what
--               block updates and redstone-like machines use. Use it for gameplay (cooldowns, delays, cooking).
--
--   clock.now()                 real seconds since the engine started (monotonic; says nothing about the date)
--   clock.ms()                  the same in milliseconds
--   clock.ticks()               game ticks so far (a whole number)         clock.tick_rate()   ticks per second (20)
--   clock.game_seconds()        game ticks / 20
--   clock.day() / clock.time_of_day() / clock.clock_text()   the sky's day number, 0..1 time of day, "07:30"
--   clock.time(fn, ...)         run fn, return milliseconds, then fn's results
--   local w = clock.stopwatch() w:elapsed() (seconds)  w:ms()  w:lap() (seconds since the last lap)  w:reset()
--   clock.after(seconds, fn [, { real = true }])    run fn once later   -> handle
--   clock.every(seconds, fn [, { real = true, first = seconds }])      -> handle   (fn returns false to stop)
--   clock.after_ticks(n, fn)    clock.every_ticks(n, fn)   the same, counted in game ticks
--   handle:cancel()   handle.active   handle:remaining()   (seconds)
--   local cd = clock.cooldown(seconds [, { real = true }])  cd:ready()  cd:use() (true if it was ready)  cd:left()
--
-- Timers need the "update" event of the events library (every tick). A callback that errors is reported and
-- a repeating timer carries on. Timers are not saved: after a restart, start them again (mods usually do it on load).

local clock = {}

local TICKS_PER_SECOND = 20

local function raw_now() local f = rawget(engine, "clock"); local v = f and f(); return type(v) == "number" and v or 0 end
local function tick_info() local f = rawget(engine, "tick_info"); local t = f and f(); return type(t) == "table" and t or {} end

function clock.now() return raw_now() end
function clock.ms() return raw_now() * 1000 end
function clock.ticks() return math.floor(tonumber(tick_info().tick) or 0) end
function clock.tick_rate() return tonumber(tick_info().rate) or TICKS_PER_SECOND end
function clock.game_seconds() return clock.ticks() / TICKS_PER_SECOND end

local function sky_call(name, default)
    local sky = rawget(_G, "sky") or rawget(engine, "sky")
    local f = type(sky) == "table" and sky[name]
    if type(f) ~= "function" then return default end
    local ok, v = pcall(f)
    if ok and v ~= nil then return v end
    return default
end
function clock.day() return sky_call("get_day", 0) end
function clock.time_of_day() return sky_call("get_time", 0.75) end
function clock.clock_text() return sky_call("get_clock", "12:00") end

function clock.time(fn, ...)
    local t0 = raw_now()
    local r = table.pack(fn(...))
    return (raw_now() - t0) * 1000, table.unpack(r, 1, r.n)
end

-- ---- stopwatch -----------------------------------------------------------------------------------------------------
local Stopwatch = {}
Stopwatch.__index = Stopwatch
function Stopwatch:elapsed() return raw_now() - self.t0 end
function Stopwatch:ms() return (raw_now() - self.t0) * 1000 end
function Stopwatch:lap() local n = raw_now(); local d = n - self.last; self.last = n; return d end
function Stopwatch:reset() self.t0 = raw_now(); self.last = self.t0 end
function clock.stopwatch() local w = setmetatable({}, Stopwatch); w:reset(); return w end

-- ---- timers ----------------------------------------------------------------------------------------------------------
local timers = {}
local hooked = false

local Handle = {}
Handle.__index = Handle
function Handle:cancel() self.active = false end
function Handle:remaining()
    if not self.active then return 0 end
    if self.real then return math.max(0, self.due - raw_now()) end
    return math.max(0, (self.due - clock.ticks()) / TICKS_PER_SECOND)
end

local function step()
    if #timers == 0 then return end
    local now_real, now_ticks = raw_now(), clock.ticks()
    local keep = {}
    for _, h in ipairs(timers) do
        if h.active then
            local due = h.real and now_real >= h.due or (not h.real and now_ticks >= h.due)
            if due then
                local ok, res = pcall(h.fn, h)
                if not ok then print("[clock] a timer callback failed: " .. tostring(res)) end
                if h.every and h.active and not (ok and res == false) then
                    -- next time: from the planned time, so a repeat does not drift (but never in the past by more than one period)
                    h.due = h.due + h.period
                    if h.real then if h.due < now_real then h.due = now_real end
                    elseif h.due < now_ticks then h.due = now_ticks end
                else
                    h.active = false
                end
            end
        end
        if h.active then keep[#keep + 1] = h end
    end
    timers = keep
end

local function hook()
    if hooked then return end
    hooked = true
    require("events").on("update", step)
end

local function add(period_units, fn, every, real, first_units)
    if type(fn) ~= "function" then error("[clock] the callback must be a function", 3) end
    hook()
    local base = real and raw_now() or clock.ticks()
    local h = setmetatable({ fn = fn, every = every, real = real, active = true, period = math.max(period_units, real and 0.001 or 1) }, Handle)
    h.due = base + (first_units or h.period)
    timers[#timers + 1] = h
    return h
end

function clock.after(seconds, fn, opts)
    opts = opts or {}
    if opts.real then return add(seconds, fn, false, true) end
    return add(math.max(1, math.ceil(seconds * TICKS_PER_SECOND)), fn, false, false)
end
function clock.every(seconds, fn, opts)
    opts = opts or {}
    if opts.real then return add(seconds, fn, true, true, opts.first) end
    local first = opts.first and math.max(1, math.ceil(opts.first * TICKS_PER_SECOND)) or nil
    return add(math.max(1, math.ceil(seconds * TICKS_PER_SECOND)), fn, true, false, first)
end
function clock.after_ticks(n, fn) return add(math.max(1, math.floor(n)), fn, false, false) end
function clock.every_ticks(n, fn) return add(math.max(1, math.floor(n)), fn, true, false) end

-- ---- cooldown ----------------------------------------------------------------------------------------------------------
local Cooldown = {}
Cooldown.__index = Cooldown
function Cooldown:left()
    if self.real then return math.max(0, self.ready_at - raw_now()) end
    return math.max(0, (self.ready_at - clock.ticks()) / TICKS_PER_SECOND)
end
function Cooldown:ready() return self:left() <= 0 end
function Cooldown:use()
    if not self:ready() then return false end
    if self.real then self.ready_at = raw_now() + self.seconds
    else self.ready_at = clock.ticks() + math.ceil(self.seconds * TICKS_PER_SECOND) end
    return true
end
function clock.cooldown(seconds, opts)
    return setmetatable({ seconds = seconds, real = opts and opts.real or false, ready_at = -math.huge }, Cooldown)
end

clock._timers = function() return #timers end   -- for tests
_G.clock = clock
return clock
