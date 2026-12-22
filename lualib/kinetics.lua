-- SPDX-License-Identifier: LGPL-2.1-or-later
-- Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
--
-- kinetics: rotational power for machine mods (the layer a Create-style mod stands on).
--
-- Blocks that turn (shafts, cogwheels, gearboxes, belts' pulleys, water wheels, hand cranks, motors, presses, mills...) form NETWORKS:
-- a connected set of parts where every part turns at a speed fixed by the sources and by the gear ratios between them. This module only
-- works out WHO turns HOW FAST and whether the network can carry its load; what a part then DOES (press, saw, drive a belt, spin a model)
-- is your mod's job, told through callbacks. Nothing here changes any existing API; it is a new library.
--
--   local kin = require("kinetics")
--   kin.register("mech:shaft_y", { links = kin.shaft("y") })                               -- a plain axle along y
--   kin.register("mech:cog_small_y", { links = kin.cog("y", 8) })                       -- a cogwheel with 8 teeth, turning about y
--   kin.register("mech:cog_large_y", { links = kin.cog("y", 16) })                         -- meshes with the small one: half the speed, opposite way
--   kin.register("mech:crank", { links = kin.shaft("x"), source = { speed = 32, capacity = 1024 } })   -- gives power: 32 turns/min, 1024 stress units
--   kin.register("mech:press", { links = kin.shaft("y"), stress = 8, on_speed = function(pos, speed, net) ... end })
--
--   kin.start()                         -- in the game: watches blocks being placed/broken and refreshes the networks (server side only)
--   kin.dirty(x, y, z)                  -- tell it a block changed some other way
--   kin.speed_at(x, y, z) -> signed turns per minute (0 when idle, jammed or overstressed)    kin.network_at(x, y, z) -> net
--
-- NUMBERS. Speed is in turns per minute (RPM), signed: the sign is the direction (looking along +axis; meshed gears flip it).
-- Stress is Create's idea: a source has a CAPACITY (stress units it can carry at once, already multiplied by its speed: capacity = units
-- at 1 RPM x speed in Create; here you give the total), a consumer has an IMPACT = stress x |speed|. If the sum of impacts is more than the
-- sum of capacities the network is OVERSTRESSED and stops (every part reports speed 0 and net.overstressed = true) until you take load off.
-- If two sources, or a gear loop, force one part to two different speeds the network is JAMMED (net.jammed = true, speed 0).
--
-- LINKS. A part says which neighbours it passes the turning to:   links = function(pos, name) -> { {x=,y=,z=, ratio=1, flip=false, mesh=false}, ... }
-- A link only counts when the neighbour links back (so a shaft end facing a wall does nothing). For a plain link the speed is carried
-- over times `ratio`, with the sign flipped when `flip`. A `mesh` link joins two cogs side by side: the ratio is teeth_here / teeth_there
-- and it always flips, taken from the cogs' `teeth` (kin.cog sets it), so you never work it out yourself.
--
-- A source can be fixed, `source = { speed, capacity }`, or live, `source = function(pos) return { speed = , capacity = } or nil end` (a water wheel
-- looking at the water, a crank looking at a player). Live sources are asked again every `interval` seconds. `kin.set_source(x,y,z, speed, cap)`
-- overrides one block until `kin.clear_source`.
--
-- Pure part (no engine needed, used by the tests): kin.solve(get_node, x, y, z) where get_node(x,y,z) -> node (as kin.node(name, pos)) or nil.

local kin = rawget(_G, "kinetics") or {}
_G.kinetics = kin
kin.version = 1
kin.interval = 0.5          -- seconds between refreshes of live networks
kin.max_nodes = 2048        -- a network bigger than this is cut off (the rest does not turn) so a runaway build cannot freeze the server

local defs = {}
local AX = { x = { 1, 0, 0 }, y = { 0, 1, 0 }, z = { 0, 0, 1 } }
local PERP = { x = { { 0, 1, 0 }, { 0, -1, 0 }, { 0, 0, 1 }, { 0, 0, -1 } }, y = { { 1, 0, 0 }, { -1, 0, 0 }, { 0, 0, 1 }, { 0, 0, -1 } },
               z = { { 1, 0, 0 }, { -1, 0, 0 }, { 0, 1, 0 }, { 0, -1, 0 } } }

local function key(x, y, z) return x .. "," .. y .. "," .. z end

-- helpers that build `links` ---------------------------------------------------------------------------------------------------------
function kin.shaft(axis)
    local a = AX[axis]; if not a then error("kinetics.shaft(axis): axis is x, y or z", 2) end
    -- a callable table: the links function that also carries its axis (kinetics.register picks it up, and `animate` turns the block about it)
    return setmetatable({ axis = axis }, { __call = function(_, p)
        return { { x = p.x + a[1], y = p.y + a[2], z = p.z + a[3] }, { x = p.x - a[1], y = p.y - a[2], z = p.z - a[3] } }
    end })
end

-- a cogwheel: passes the turning along its axle like a shaft, and meshes with cogs beside it (same axis, side by side)
function kin.cog(axis, teeth)
    local a = AX[axis]; if not a then error("kinetics.cog(axis, teeth): axis is x, y or z", 2) end
    teeth = tonumber(teeth) or 8
    -- a callable table: it is the links function and also carries the teeth and axis, so `{ links = kin.cog("y", 8) }` is all you write
    return setmetatable({ teeth = teeth, axis = axis }, { __call = function(_, p)
        local out = { { x = p.x + a[1], y = p.y + a[2], z = p.z + a[3] }, { x = p.x - a[1], y = p.y - a[2], z = p.z - a[3] } }
        for _, d in ipairs(PERP[axis]) do out[#out + 1] = { x = p.x + d[1], y = p.y + d[2], z = p.z + d[3], mesh = true } end
        return out
    end })
end

-- a gearbox/transposer: turns the power through a right angle, 1:1; `flip` reverses the direction between the a-axis and the b-axis side
-- (a link's flip counts in both directions, so a loop that passes the box both ways still agrees with itself)
function kin.corner(axis_a, axis_b, flip)
    local a, b = AX[axis_a], AX[axis_b]; if not a or not b then error("kinetics.corner(axis_a, axis_b [, flip])", 2) end
    return function(p)
        return { { x = p.x + a[1], y = p.y + a[2], z = p.z + a[3] }, { x = p.x - a[1], y = p.y - a[2], z = p.z - a[3] },
                 { x = p.x + b[1], y = p.y + b[2], z = p.z + b[3], flip = flip == true }, { x = p.x - b[1], y = p.y - b[2], z = p.z - b[3], flip = flip == true } }
    end
end

function kin.register(name, def)
    if type(name) ~= "string" or type(def) ~= "table" then error("kinetics.register(name, { links = fn, source = {..}|fn, stress = n, on_speed = fn })", 2) end
    local links, teeth, axis = def.links, def.teeth, def.axis
    local callable = type(links) == "function" or (type(links) == "table" and getmetatable(links) and getmetatable(links).__call)
    if not callable then error("kinetics.register: `links` is a function(pos) -> list of neighbours (use kinetics.shaft / kinetics.cog)", 2) end
    if type(links) == "table" then teeth = teeth or links.teeth; axis = axis or links.axis end
    defs[name] = { links = links, teeth = tonumber(teeth) or def.teeth, axis = axis or def.axis, source = def.source, stress = tonumber(def.stress) or 0,
                   on_speed = def.on_speed, animate = def.animate, name = name }
end
function kin.def(name) return defs[name] end
function kin.registered(name) return defs[name] ~= nil end

-- overrides for sources (a crank somebody is turning) ----------------------------------------------------------------------------------
local overrides = {}
function kin.set_source(x, y, z, speed, capacity) overrides[key(x, y, z)] = { speed = tonumber(speed) or 0, capacity = tonumber(capacity) or 0 } ; kin.dirty(x, y, z) end
function kin.clear_source(x, y, z) overrides[key(x, y, z)] = nil; kin.dirty(x, y, z) end

-- kin.node(name, pos): what the solver needs to know about one block (nil when it is not a kinetic part)
function kin.node(name, p)
    local d = name and defs[name]; if not d then return nil end
    local src = overrides[key(p.x, p.y, p.z)]
    if not src and d.source then
        if type(d.source) == "function" then src = d.source(p) else src = d.source end
    end
    return { def = d, pos = p, links = d.links(p, name), teeth = d.teeth, axis = d.axis, source = src, stress = d.stress }
end

-- THE SOLVER --------------------------------------------------------------------------------------------------------------------------
-- kin.solve(get_node, x, y, z) -> net or nil (nothing kinetic there)
--   net = { count, nodes = { ["x,y,z"] = { x, y, z, speed, name } }, sources = n, speed (the network's speed at its first source, signed),
--           capacity, load, overstressed, jammed, truncated }
local function links_back(n, other)
    for _, l in ipairs(other.links) do if l.x == n.pos.x and l.y == n.pos.y and l.z == n.pos.z then return l end end
    return nil
end

function kin.solve(get_node, x, y, z)
    local start = get_node(x, y, z); if not start then return nil end
    local nodes, order, jam, truncated = {}, {}, false, false
    local cache = {}
    local function node_at(px, py, pz)
        local k = key(px, py, pz); local c = cache[k]
        if c == nil then c = get_node(px, py, pz) or false; cache[k] = c end
        return c or nil
    end
    -- 1. the connected set (both ends must agree)
    local seen = { [key(x, y, z)] = start }; local queue, qi = { start }, 1
    while qi <= #queue do
        local n = queue[qi]; qi = qi + 1; order[#order + 1] = n
        if #order >= kin.max_nodes then truncated = true; break end
        for _, l in ipairs(n.links) do
            local k = key(l.x, l.y, l.z)
            if not seen[k] then
                local o = node_at(l.x, l.y, l.z)
                if o and links_back(n, o) then
                    local ok = true
                    if l.mesh then -- cogs only mesh with cogs of the same axis
                        ok = o.teeth and n.teeth and o.axis == n.axis
                    end
                    if ok then seen[k] = o; queue[#queue + 1] = o end
                end
            end
        end
    end
    -- 2. speeds, starting from every source
    local sources, capacity, speed = 0, 0, 0
    local state = {}      -- key -> speed
    local function ratio_to(n, o, l)
        if l.mesh then return -(n.teeth / o.teeth) end            -- meshed: the smaller cog turns faster, the other way
        local bl = links_back(n, o) or {}                          -- the neighbour's own link back: a flip or ratio on either end counts, in both directions
        local r = l.ratio or (bl.ratio and 1 / bl.ratio) or 1
        if l.flip or bl.flip then r = -r end
        return r
    end
    local first = true
    for _, n in ipairs(order) do
        if n.source and (tonumber(n.source.speed) or 0) ~= 0 then
            sources = sources + 1; capacity = capacity + (tonumber(n.source.capacity) or 0)
            local k = key(n.pos.x, n.pos.y, n.pos.z)
            if state[k] and math.abs(state[k] - n.source.speed) > 1e-6 then jam = true
            elseif not state[k] then
                state[k] = n.source.speed
                if first then speed = n.source.speed; first = false end
                local stack = { n }
                while #stack > 0 do
                    local c = table.remove(stack); local ck = key(c.pos.x, c.pos.y, c.pos.z); local cs = state[ck]
                    for _, l in ipairs(c.links) do
                        local lk = key(l.x, l.y, l.z); local o = seen[lk]
                        if o and links_back(c, o) and (not l.mesh or (o.teeth and o.axis == c.axis)) then
                            local want = cs * ratio_to(c, o, l)
                            if state[lk] == nil then state[lk] = want; stack[#stack + 1] = o
                            elseif math.abs(state[lk] - want) > 1e-6 then jam = true end
                        end
                    end
                end
            end
        end
    end
    -- 3. the load
    local load = 0
    for _, n in ipairs(order) do
        local s = state[key(n.pos.x, n.pos.y, n.pos.z)]
        if s and n.stress and n.stress > 0 then load = load + n.stress * math.abs(s) end
    end
    local over = (not jam) and load > capacity + 1e-9
    local net = { count = #order, nodes = {}, sources = sources, speed = speed, capacity = capacity, load = load, overstressed = over, jammed = jam, truncated = truncated }
    for _, n in ipairs(order) do
        local k = key(n.pos.x, n.pos.y, n.pos.z)
        local s = (jam or over) and 0 or (state[k] or 0)
        net.nodes[k] = { x = n.pos.x, y = n.pos.y, z = n.pos.z, speed = s, name = n.def.name }
    end
    if jam or over then net.speed = 0 end
    return net
end

-- IN THE GAME -------------------------------------------------------------------------------------------------------------------------
-- (server side; singleplayer and multiplayer share it). Nodes are found when placed, when a random tick visits them, or via kin.track.
local known, last, dirty_set, live = {}, {}, {}, {}
local started = false
local function world_node(x, y, z)
    local get = rawget(engine, "get_block_name")
    if not get then return nil end
    local ok, name = pcall(get, x, y, z)
    if not ok or not name then return nil end
    return kin.node(name, { x = x, y = y, z = z })
end
kin.world_node = world_node

function kin.track(x, y, z)
    local k = key(x, y, z); known[k] = { x, y, z }
    local n = world_node(x, y, z)
    if n and type(n.def.source) == "function" then live[k] = true end
    dirty_set[k] = true
end
function kin.untrack(x, y, z) local k = key(x, y, z); known[k] = nil; live[k] = nil; dirty_set[k] = true end
function kin.dirty(x, y, z)
    dirty_set[key(x, y, z)] = true
    for _, d in ipairs({ { 1, 0, 0 }, { -1, 0, 0 }, { 0, 1, 0 }, { 0, -1, 0 }, { 0, 0, 1 }, { 0, 0, -1 } }) do dirty_set[key(x + d[1], y + d[2], z + d[3])] = true end
end

local net_of = {}      -- node key -> last net (for speed_at / network_at)
function kin.network_at(x, y, z) return net_of[key(x, y, z)] end
function kin.speed_at(x, y, z) local n = net_of[key(x, y, z)]; local e = n and n.nodes[key(x, y, z)]; return e and e.speed or 0 end

-- `animate = true` (or { axis = "y", rpm_to_deg = 6, offset = fn(pos) }) on a registered part: the block (it must be a model block) turns with its speed.
-- Meshing cogs are given half a tooth of offset on alternate cells so their teeth interleave. Uses lualib/blockanim.lua (server -> every player).
kin.degrees_per_rpm = 6      -- 1 turn per minute = 6 degrees per second
function kin.animate_part(d, e)
    local ba = rawget(_G, "blockanim"); if not ba then local ok, m = pcall(require, "blockanim"); ba = ok and m or nil end
    if not ba then return end
    local cfg = type(d.animate) == "table" and d.animate or {}
    local axis = cfg.axis or d.axis
    if type(axis) == "function" then axis = axis({ x = e.x, y = e.y, z = e.z }) end
    if not axis then return end
    if e.speed == 0 then ba.stop(e.x, e.y, e.z); return end
    local offset = 0
    if type(cfg.offset) == "function" then offset = cfg.offset({ x = e.x, y = e.y, z = e.z }) or 0
    elseif type(cfg.offset) == "number" then offset = cfg.offset
    elseif d.teeth and ((e.x + e.y + e.z) % 2 == 1) then offset = 180 / d.teeth end
    ba.spin(e.x, e.y, e.z, axis, e.speed * (cfg.rpm_to_deg or kin.degrees_per_rpm), offset)
end

local function apply(net)
    for k, e in pairs(net.nodes) do
        net_of[k] = net
        local prev = last[k]
        local state = (net.jammed and "jammed") or (net.overstressed and "overstressed") or "ok"
        if not prev or prev.speed ~= e.speed or prev.state ~= state then
            last[k] = { speed = e.speed, state = state }
            local d = defs[e.name]
            if d and d.animate then kin.animate_part(d, e) end
            if d and d.on_speed then
                local ok, err = pcall(d.on_speed, { x = e.x, y = e.y, z = e.z }, e.speed, net)
                if not ok then print("[kinetics] on_speed of " .. tostring(e.name) .. " failed: " .. tostring(err)) end
            end
        end
    end
end

-- resolve every network that touches a dirty or live block
function kin.step()
    local todo = {}
    for k in pairs(dirty_set) do todo[k] = true end
    for k in pairs(live) do todo[k] = true end
    dirty_set = {}
    local done = {}
    for k in pairs(todo) do
        if not done[k] then
            local x, y, z = k:match("^(-?%d+),(-?%d+),(-?%d+)$")
            x, y, z = tonumber(x), tonumber(y), tonumber(z)
            local net = x and kin.solve(world_node, x, y, z)
            if net then
                for nk in pairs(net.nodes) do done[nk] = true end
                for nk, e in pairs(net.nodes) do if not known[nk] then known[nk] = { e.x, e.y, e.z } end end
                apply(net)
            else
                done[k] = true
                if last[k] then       -- the part is gone: stop its picture, forget it
                    local ba = rawget(_G, "blockanim"); if ba then pcall(ba.stop, x, y, z) end
                    last[k] = nil; net_of[k] = nil; known[k] = nil; live[k] = nil
                end
            end
        end
    end
end

function kin.start(opts)
    if started then return end
    if not (engine and engine.is_authority and engine.is_authority()) then return end   -- the server decides; a joined client only draws
    started = true
    if opts and opts.interval then kin.interval = opts.interval end
    local ev = rawget(_G, "events")
    if ev and ev.on then
        local function pos_of(e) local p = e.pos or e; return p.x, p.y, p.z end
        ev.on("block_placed", function(e) local x, y, z = pos_of(e); if x then local n = world_node(x, y, z); if n then kin.track(x, y, z) else kin.dirty(x, y, z) end end end)
        ev.on("block_broken", function(e) local x, y, z = pos_of(e); if x then kin.untrack(x, y, z); kin.dirty(x, y, z) end end)
        local acc = 0
        ev.on("update", function(e)
            acc = acc + (e.dt or 0)
            if acc >= kin.interval then acc = 0; local ok, err = pcall(kin.step); if not ok then print("[kinetics] step failed: " .. tostring(err)) end end
        end)
    end
    -- parts that were already in the world (a loaded save) are found by random ticks
    local names = {}
    for n in pairs(defs) do names[#names + 1] = n end
    local reg = rawget(engine, "register_random_tick")
    if reg and #names > 0 then pcall(reg, { nodenames = names, action = function(pos) kin.track(pos.x, pos.y, pos.z) end }) end
end

return kin
