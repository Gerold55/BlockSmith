-- SPDX-License-Identifier: LGPL-2.1-or-later
-- Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
--
-- glue: which blocks are stuck together, and what the whole thing weighs, where it balances and how hard it can push.
-- This is the first layer of "assemblies" (ships, aircraft, rockets: docs/design/assemblies_and_space.md). It only *reads*
-- the world: it finds a glued structure and describes it. Moving it needs the engine's assembly body (a later step); until then
-- a game can already use it for "is this a rocket?", build checks, weight limits and blueprints.
--
--   glue.register("mymod:hull", { mass = 4, glue = true })                       -- a block that sticks to its neighbours
--   glue.register("mymod:engine", { mass = 12, thrust = { dir = "up", force = 80 }, fuel = 0 })
--   glue.register("mymod:seat", { mass = 3, seat = true })      glue.register("mymod:tank", { mass = 6, fuel = 200 })
--   glue.mark(x, y, z) / glue.unmark(x, y, z) / glue.marked(x, y, z)             -- blocks glued by hand (an item "glue" can call these)
--   local s, why = glue.scan(get, x, y, z, { max_blocks = 4096, mode = "auto" | "marked" | "both" })
--        get(x, y, z) -> block name (nil/"air" = empty), meta        -> a structure, or nil + the reason
--   s = { origin = {x,y,z}, blocks = { {dx, dy, dz, name, meta}, ... }, count, mass, com = {x,y,z}, min = {..}, max = {..}, size = {w,h,d},
--         counts = { name = n }, thrust = { up = n, down = n, north = n, south = n, east = n, west = n }, fuel, seats }
--   glue.rotate(s, quarter_turns)    -- about the vertical axis; thrust directions turn with it
--   glue.fits(s, get, ox, oy, oz [, free])  -> true | false, x, y, z of the first block in the way (free(name) -> true when empty)
--   glue.encode(s) -> text   glue.decode(text) -> s    (a blueprint that can be saved and sent: data only)
--   glue.thrust_to_weight(s, gravity) -> number   (1 = it just hovers)
--
-- A structure is the connected set of glued blocks (6 neighbours). "auto": every neighbouring pair of registered glue blocks sticks;
-- "marked": only blocks somebody glued by hand; "both" (default): either. Registered blocks default to glue = true.
-- Tests: tests/glue_test.lua. Docs: docs/design/assemblies_and_space.md.

local glue = rawget(_G, "glue") or {}
_G.glue = glue
glue.version = 1

local defs, marks = {}, {}
local DIRS = { { 1, 0, 0 }, { -1, 0, 0 }, { 0, 1, 0 }, { 0, -1, 0 }, { 0, 0, 1 }, { 0, 0, -1 } }
local SIDE_OF = { up = "up", down = "down", east = "east", west = "west", north = "north", south = "south" }
local ROT = { north = "east", east = "south", south = "west", west = "north", up = "up", down = "down" }   -- a quarter turn clockwise from above

function glue.register(name, def)
    if type(name) ~= "string" or type(def) ~= "table" then error("glue.register(name, { mass = 1, glue = true, thrust = { dir, force }, fuel = 0, seat = false })", 2) end
    local d = { mass = tonumber(def.mass) or 1, glue = def.glue ~= false, fuel = tonumber(def.fuel) or 0, seat = def.seat == true }
    if def.thrust then
        local dir = SIDE_OF[def.thrust.dir or "up"]
        if not dir then error("glue.register: thrust.dir is up, down, north, south, east or west", 2) end
        d.thrust = { dir = dir, force = tonumber(def.thrust.force) or 0 }
    end
    if d.mass < 0 then error("glue.register: mass cannot be negative", 2) end
    defs[name] = d
end
function glue.get(name) return defs[name] end

local function key(x, y, z) return x .. "," .. y .. "," .. z end
function glue.mark(x, y, z) marks[key(x, y, z)] = true end
function glue.unmark(x, y, z) marks[key(x, y, z)] = nil end
function glue.marked(x, y, z) return marks[key(x, y, z)] == true end
function glue.clear_marks() marks = {} end

local function solid(name) return name ~= nil and name ~= "" and name ~= "air" end

function glue.scan(get, x, y, z, opts)
    opts = opts or {}
    local max, mode = opts.max_blocks or 4096, opts.mode or "both"
    x, y, z = math.floor(x), math.floor(y), math.floor(z)
    local first = get(x, y, z)
    if not solid(first) then return nil, "nothing there" end
    local function member(px, py, pz, name)
        if not solid(name) then return false end
        local auto = defs[name] and defs[name].glue
        local hand = marks[key(px, py, pz)]
        if mode == "auto" then return auto == true elseif mode == "marked" then return hand == true end
        return auto == true or hand == true
    end
    if not member(x, y, z, first) then return nil, "that block is not glued to anything" end
    local seen, queue, blocks = { [key(x, y, z)] = true }, { { x, y, z } }, {}
    local head = 1
    while head <= #queue do
        local p = queue[head]; head = head + 1
        local name, meta = get(p[1], p[2], p[3])
        blocks[#blocks + 1] = { p[1] - x, p[2] - y, p[3] - z, name, meta or 0 }
        if #blocks > max then return nil, "too big (more than " .. max .. " blocks)" end
        for _, d in ipairs(DIRS) do
            local nx, ny, nz = p[1] + d[1], p[2] + d[2], p[3] + d[3]
            local k = key(nx, ny, nz)
            if not seen[k] then
                local nn = get(nx, ny, nz)
                -- two neighbours stick when both are members (by hand, a block sticks to anything glued)
                if member(nx, ny, nz, nn) then seen[k] = true; queue[#queue + 1] = { nx, ny, nz } end
            end
        end
    end
    local s = { origin = { x, y, z }, blocks = blocks }
    glue._describe(s)
    return s
end

function glue._describe(s)
    local mass, cx, cy, cz, fuel, seats = 0, 0, 0, 0, 0, 0
    local mn, mx = { math.huge, math.huge, math.huge }, { -math.huge, -math.huge, -math.huge }
    local counts, thrust = {}, { up = 0, down = 0, north = 0, south = 0, east = 0, west = 0 }
    for _, b in ipairs(s.blocks) do
        local d = defs[b[4]] or { mass = 1, fuel = 0 }
        mass = mass + d.mass
        cx, cy, cz = cx + (b[1] + 0.5) * d.mass, cy + (b[2] + 0.5) * d.mass, cz + (b[3] + 0.5) * d.mass
        fuel = fuel + (d.fuel or 0)
        if d.seat then seats = seats + 1 end
        if d.thrust then thrust[d.thrust.dir] = thrust[d.thrust.dir] + d.thrust.force end
        counts[b[4]] = (counts[b[4]] or 0) + 1
        for i = 1, 3 do mn[i] = math.min(mn[i], b[i]); mx[i] = math.max(mx[i], b[i]) end
    end
    s.count, s.mass, s.fuel, s.seats, s.counts, s.thrust = #s.blocks, mass, fuel, seats, counts, thrust
    s.com = mass > 0 and { cx / mass, cy / mass, cz / mass } or { 0, 0, 0 }
    if #s.blocks == 0 then mn, mx = { 0, 0, 0 }, { 0, 0, 0 } end
    s.min, s.max = mn, mx
    s.size = { mx[1] - mn[1] + 1, mx[2] - mn[2] + 1, mx[3] - mn[3] + 1 }
end

function glue.rotate(s, turns)
    turns = (math.floor(turns or 1)) % 4
    local out = { origin = { s.origin[1], s.origin[2], s.origin[3] }, blocks = {} }
    for i, b in ipairs(s.blocks) do
        local dx, dz = b[1], b[3]
        for _ = 1, turns do dx, dz = -dz, dx end            -- one quarter turn about the vertical axis
        out.blocks[i] = { dx, b[2], dz, b[4], b[5] }
    end
    glue._describe(out)
    -- thrust directions turn with the structure (recomputed from the rotated blocks)
    local thrust = { up = 0, down = 0, north = 0, south = 0, east = 0, west = 0 }
    for _, b in ipairs(out.blocks) do
        local d = defs[b[4]]
        if d and d.thrust then
            local dir = d.thrust.dir
            for _ = 1, turns do dir = ROT[dir] end
            thrust[dir] = thrust[dir] + d.thrust.force
        end
    end
    out.thrust = thrust
    return out
end

function glue.fits(s, get, ox, oy, oz, free)
    free = free or function(name) return not solid(name) end
    local own = {}
    for _, b in ipairs(s.blocks) do own[key(b[1] + s.origin[1], b[2] + s.origin[2], b[3] + s.origin[3])] = true end
    for _, b in ipairs(s.blocks) do
        local px, py, pz = ox + b[1], oy + b[2], oz + b[3]
        if not own[key(px, py, pz)] and not free(get(px, py, pz)) then return false, px, py, pz end
    end
    return true
end

function glue.thrust_to_weight(s, gravity)
    gravity = gravity or 1
    if s.mass <= 0 then return 0 end
    return s.thrust.up / (s.mass * gravity)
end

local function esc(v) return (tostring(v):gsub("[%%;|\n]", function(c) return string.format("%%%02X", c:byte()) end)) end
local function unesc(v) return (v:gsub("%%(%x%x)", function(h) return string.char(tonumber(h, 16)) end)) end
function glue.encode(s)
    local out = { "glue1" }
    for _, b in ipairs(s.blocks) do out[#out + 1] = string.format("%d|%d|%d|%s|%d", b[1], b[2], b[3], esc(b[4]), b[5] or 0) end
    return table.concat(out, ";")
end
function glue.decode(text)
    if type(text) ~= "string" or text:sub(1, 6) ~= "glue1;" and text ~= "glue1" then return nil, "not a glue blueprint" end
    local s = { origin = { 0, 0, 0 }, blocks = {} }
    for item in text:sub(7):gmatch("[^;]+") do
        local dx, dy, dz, name, meta = item:match("^(%-?%d+)|(%-?%d+)|(%-?%d+)|([^|]*)|(%-?%d+)$")
        if not dx then return nil, "damaged blueprint" end
        s.blocks[#s.blocks + 1] = { tonumber(dx), tonumber(dy), tonumber(dz), unesc(name), tonumber(meta) }
        if #s.blocks > 65536 then return nil, "blueprint too big" end
    end
    glue._describe(s)
    return s
end

return glue
