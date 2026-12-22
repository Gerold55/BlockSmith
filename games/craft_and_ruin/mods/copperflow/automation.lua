-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- copperflow/automation.lua - the three parts that make machines SELF-RUNNING, like a redstone clock, a T flip-flop and a comparator
-- reading a chest. Written with ONLY the public part API (C.register_kind) and the capabilities library, so they are also an example.
--
--   return function(C, env)  registers the kinds. `env` (only W and cap are needed):
--     env.W, env.cap     the same adapter the core uses; the capabilities library
--   and returns M, the settings and registries of the parts.
--
--   Pulse Clock   copperflow:clock_<n>_off / clock_<n>_on     n = half period in redstone ticks (M.clock_periods: 1 2 4 10 20).
--                 It is ON for n ticks, then OFF for n ticks, forever - wire it to a dropper, a funnel lock, a drawbridge, a lamp.
--                 A signal INTO the clock stops it (off). Right-click: the next period.
--   Toggler       copperflow:toggler_off / toggler_on         a T flip-flop: every time its input goes from off to on it flips.
--                 (a memory cell: one button press = on, the next = off). meta = facing like a relay: input from the back and sides,
--                 output out of the front (the arrow on top).
--   Fill Gauge    copperflow:gauge_<0..15>   meta = the way its front points (0 north 1 east 2 south 3 west 4 up 5 down, like the dropper).
--                 It reads the container its front touches (any chest, furnace, funnel, dropper ... that offers "item") and puts out
--                 a signal from 0 (empty / nothing there) to 15 (every slot full), 1 as soon as there is anything: the comparator.
--                 Feed it to an Analyzer to switch at a level, e.g. stop a funnel when a chest is full.
return function(C, env)
    local W, cap = env.W, env.cap
    local M = { clock_periods = { 1, 2, 4, 10, 20 }, gauge_period = 4, settle = 2 }
    local FACE = { [0] = { 0, -1 }, [1] = { 1, 0 }, [2] = { 0, 1 }, [3] = { -1, 0 } }
    local SIDE_NAME = { [0] = "north", [1] = "east", [2] = "south", [3] = "west" }
    local OPP = { north = "south", south = "north", east = "west", west = "east", up = "down", down = "up" }
    local function powered(ctx, x, y, z) return ctx.input(x, y, z) > 0 end
    local function key(x, y, z) return x .. "," .. y .. "," .. z end
    local function state_match(prefix)
        return function(rest)
            local n, st = rest:match("^" .. prefix .. "_(%d+)_(%a+)$")
            if n and (st == "on" or st == "off") then return tonumber(n), st == "on" end
        end
    end

    -- ---- the clock ------------------------------------------------------------------------------------------------------------
    local due = {}                                   -- key -> the game tick the next flip is due (a stray extra tick is ignored)
    local function clock_name(n, on) return "copperflow:clock_" .. n .. "_" .. (on and "on" or "off") end
    local function period(n) return math.max(1, n) * 2 end        -- redstone ticks -> game ticks
    C.register_kind("clock", { match = state_match("clock"), joins = true,
        out = function(ctx, x, y, z, d, n, on) return on and 15 or 0, true end })
    local clock = C.extensions.clock
    local function arm(x, y, z, n)
        local now = W.now()
        local k = key(x, y, z)
        if due[k] and due[k] > now and due[k] - now <= period(n) + 1 then return end      -- already running
        due[k] = now + period(n)
        W.schedule(x, y, z, period(n))
    end
    clock.on_change = function(ctx, x, y, z, info, n, on)
        if powered(ctx, x, y, z) then
            if on then ctx.set_name(x, y, z, clock_name(n, false)) end
            due[key(x, y, z)] = nil
            return
        end
        arm(x, y, z, n)
    end
    clock.on_tick = function(ctx, x, y, z, n, on)
        local k = key(x, y, z)
        if powered(ctx, x, y, z) then due[k] = nil; if on then ctx.set_name(x, y, z, clock_name(n, false)) end return end
        local now = W.now()
        if due[k] and now < due[k] then W.schedule(x, y, z, due[k] - now); return end       -- an early, stray tick
        ctx.set_name(x, y, z, clock_name(n, not on))
        due[k] = now + period(n)
        W.schedule(x, y, z, period(n))
    end
    clock.on_use = function(ctx, x, y, z, n, on, held)
        if held then return false end
        local list, at = M.clock_periods, 1
        for i, v in ipairs(list) do if v == n then at = i end end
        local nn = list[at % #list + 1]
        ctx.put(x, y, z, clock_name(nn, on), W.meta(x, y, z))
        due[key(x, y, z)] = nil
        arm(x, y, z, nn)
        if env.say then env.say("Pulse clock: on " .. nn .. " ticks, off " .. nn .. " ticks") end
        return true
    end

    -- ---- the toggler (T flip-flop) ----------------------------------------------------------------------------------------------
    -- It has a FRONT like a relay: it takes its input from the back and the sides and gives its output only out of the front, so
    -- its own output never comes back round the wire and holds the input high (then the next press would not be a rising edge).
    local was = {}                                   -- key -> was the input on at the last look
    local function front_dir(x, y, z) return C.FACING_TO_DIR[W.meta(x, y, z) % 8] or 5 end
    C.register_kind("toggler", { match = function(rest) if rest == "toggler_off" then return 0, false elseif rest == "toggler_on" then return 0, true end end,
        joins = true,
        out = function(ctx, x, y, z, d, n, on) if on and d == front_dir(x, y, z) then return 15, true end return 0, false end })
    C.extensions.toggler.on_change = function(ctx, x, y, z, info, n, on)
        local k = key(x, y, z)
        local now = ctx.input(x, y, z, front_dir(x, y, z)) > 0
        local before = was[k]
        was[k] = now
        if info == nil then return end                -- (just placed or loaded: look, do not flip)
        if now and not before then ctx.set_name(x, y, z, on and "copperflow:toggler_off" or "copperflow:toggler_on") end
    end

    -- ---- the fill gauge ---------------------------------------------------------------------------------------------------------
    local function gauge_name(level) return "copperflow:gauge_" .. level end
    C.register_kind("gauge", { match = function(rest) local n = rest:match("^gauge_(%d+)$"); n = tonumber(n); if n and n >= 0 and n <= 15 then return n, n > 0 end end,
        joins = true, out = function(ctx, x, y, z, d, n, on) return n, true end })
    local function front(x, y, z)
        local m = W.meta(x, y, z)
        if m == 4 then return 0, 1, 0, "down" elseif m == 5 then return 0, -1, 0, "up" end
        local d = m % 4
        return FACE[d][1], 0, FACE[d][2], OPP[SIDE_NAME[d]]
    end
    M.front = front
    -- 0 when nothing is there or it is empty, 1..15 by how full: the sum of count / stack size over the slots, scaled like the comparator
    local function level_of(x, y, z)
        if not cap then return 0 end
        local dx, dy, dz, side = front(x, y, z)
        local h = cap.get({ x = x + dx, y = y + dy, z = z + dz }, "item", side)
        if not h then return 0 end
        local size = h.size()
        if size <= 0 then return 0 end
        local fill, any = 0, false
        for slot = 1, size do
            local s = h.get(slot)
            if s and s.count > 0 then
                any = true
                local max = (h.max_stack and h.max_stack(slot, s)) or 64
                if max < 1 then max = 64 end
                fill = fill + math.min(1, s.count / max)
            end
        end
        if not any then return 0 end
        return math.max(1, math.min(15, math.floor(fill / size * 14 + 1.0001)))
    end
    M.level_of = level_of
    local function look(ctx, x, y, z, n)
        local want = level_of(x, y, z)
        if want ~= n then ctx.put(x, y, z, gauge_name(want), W.meta(x, y, z)) end
        W.schedule(x, y, z, M.gauge_period)
    end
    C.extensions.gauge.on_change = function(ctx, x, y, z, info, n) look(ctx, x, y, z, n) end
    C.extensions.gauge.on_tick = function(ctx, x, y, z, n) look(ctx, x, y, z, n) end
    C.extensions.gauge.on_use = function(ctx, x, y, z, n, on, held)
        if held then return false end
        local m = (W.meta(x, y, z) + 1) % 6
        ctx.put(x, y, z, W.name(x, y, z), m)
        if env.say then env.say("Gauge reads: " .. ({ [0] = "north", "east", "south", "west", "up", "down" })[m]) end
        return true
    end
    return M
end
