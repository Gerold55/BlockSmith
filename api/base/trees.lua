-- SPDX-License-Identifier: LGPL-2.1-or-later
-- Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
-- trees.lua - the tree and sapling API
-- ---------------------------------------------------------------------------
-- A tree is DATA: a table, or a .json file in your mod, that says what the trunk and the leaves
-- are made of, how the trunk grows and how the leaves are laid out - in the shape that tree
-- definitions in the big block games use (trunk placer, foliage placer, providers).
--
--   trees.register(name, def)             -- def: the table below
--   trees.register_json(file [, name])    -- def from a .json file in your mod (read while it loads)
--   trees.grow(name, x, y, z [, opts])    -- grows one in the world: x, y, z is the first trunk block
--                                            (the air above the ground). -> true, or false + why
--   trees.build(name, x, y, z [, seed])   -- the blocks it would make: { { x, y, z, kind, block }, ... }
--   trees.place_in_chunk(chunk, cx, cz, name, x, y, z [, seed])
--                                         -- in generate_chunk: the part of it inside this chunk. Call
--                                            it from every chunk the tree reaches, the same way, and
--                                            the tree comes out whole
--   trees.for_biome(biome) -> { { name, weight }, ... }; trees.pick(biome, roll) -> a name
--   trees.register_sapling(block, { tree = name, ... })   -- a sapling block that grows into the tree
--   trees.register_decorator(type, function(ctx, deco) end)   -- your own extra step
--   trees.list(), trees.get(name), trees.set_soft(blocks)
--
-- The definition (every key except the providers is optional):
--   trunk_provider    = "log_oak"                        a block name, or
--                       { weighted = { { block = "a", weight = 3 }, { block = "b" } } }, or a list
--   foliage_provider  = "leaves_oak"                     the same
--   trunk_placer      = { type = "straight", base_height = 4, height_rand_a = 2, height_rand_b = 0 }
--       type: straight | forking (leans over, like acacia) | bending (a crooked trunk) |
--             giant (2 x 2) | fancy (tall, with branches that each carry leaves)
--       forking:  lean_start_min = 1 (rows before it may lean), branch_chance = 0.5
--       bending:  bend_length_min = 1, bend_length_max = 3, min_height_for_leaves = 1
--       fancy:    branch_count = 3, branch_length = 3
--   foliage_placer    = { type = "blob", radius = 2, offset = 0, height = 4 }
--       type: blob | spruce | pine | acacia | fancy (a ball) | bush | dark_oak | jungle
--       radius, height may also be { min = 2, max = 3 } or [2, 3] (chosen by the tree's dice)
--   can_grow_on       = { "grass", "dirt", "coarse_dirt" }    what a sapling can grow on
--   dirt_provider     = "dirt"                           the ground under the trunk (default: unchanged)
--   decorators        = { { type = "alter_ground", provider = "coarse_dirt", radius = 2 } }
--   sapling           = { block = "sapling_oak", register = false, description = "Oak Sapling",
--                         texture = "sapling_oak.png", growth_chance = 0.25, min_light = 9 }
--   placement         = { { biome = "forest", weight = 10 }, { biome = "plains", weight = 1 } }
--                       (which biomes a world generator should plant it in, and how often among them)
--
-- Trees are made from the position they stand at, so every chunk, thread and run builds the same
-- tree in the same place.

trees = trees or {}
-- the engine's file reader for a mod's own data files lives in the structure table; also as engine.read_mod_file
if rawget(engine, "read_mod_file") == nil and structure and structure.read_mod_file then engine.read_mod_file = structure.read_mod_file end

local ok_json, json = pcall(require, "json")
if not ok_json then json = nil end

local defs, order = {}, {}
local by_biome = {}
local decorators = {}
local soft_names = { air = true, short_grass = true, tall_grass = true, tall_grass_top = true, fern = true, large_fern = true,
                     large_fern_top = true, dead_bush = true, dandelion = true, poppy = true, flower_daisy = true,
                     cornflower = true, lily_of_the_valley = true, rose_bush = true, rose_bush_top = true, peony = true,
                     peony_top = true, lilac = true, lilac_top = true, sunflower = true, sunflower_top = true,
                     mushroom_red = true, mushroom_brown = true, snow = true }

local floor, abs, max, min = math.floor, math.abs, math.max, math.min

-- ---------------------------------------------------------------------------
-- Dice: the same numbers for the same tree, anywhere
-- ---------------------------------------------------------------------------
local function mix(a, b, c, d)
    local h = (a * 374761393 + b * 668265263 + c * 2147483647 + d * 1274126177) & 0xFFFFFFFF
    h = ((h ~ (h >> 13)) * 1274126177) & 0xFFFFFFFF
    return (h ~ (h >> 16)) & 0xFFFFFFFF
end
local function new_rng(seed)
    local s = (seed ~ 0x9E3779B9) & 0xFFFFFFFF
    if s == 0 then s = 0x1234567 end
    local r = {}
    function r.next()
        s = s ~ ((s << 13) & 0xFFFFFFFF); s = s ~ (s >> 17); s = s ~ ((s << 5) & 0xFFFFFFFF)
        return s
    end
    function r.float() return r.next() / 4294967296 end
    function r.int(n) if n <= 1 then return 0 end return r.next() % n end          -- 0 .. n-1
    function r.range(a, b) if b <= a then return a end return a + r.next() % (b - a + 1) end
    for _ = 1, 3 do r.next() end
    return r
end
local function name_hash(s)
    local h = 5381
    for i = 1, #s do h = (h * 33 + s:byte(i)) & 0xFFFFFFFF end
    return h
end

-- ---------------------------------------------------------------------------
-- Providers and numbers
-- ---------------------------------------------------------------------------
local function provider(v, what)
    if type(v) == "string" then return function() return v end end
    if type(v) ~= "table" then error(what .. ": a block name, or { weighted = {...} }", 0) end
    if type(v.block) == "string" then local b = v.block; return function() return b end end
    local list = v.weighted or v
    if type(list) ~= "table" or #list == 0 then error(what .. ": a block name, or { weighted = {...} }", 0) end
    local items, total = {}, 0
    for _, e in ipairs(list) do
        if type(e) == "string" then items[#items + 1] = { e, 1 }; total = total + 1
        elseif type(e) == "table" and type(e.block) == "string" then
            local w = tonumber(e.weight) or 1
            items[#items + 1] = { e.block, w }; total = total + w
        else error(what .. ": every entry is a block name or { block = ..., weight = ... }", 0) end
    end
    return function(r)
        local t = r.float() * total
        for _, it in ipairs(items) do t = t - it[2]; if t < 0 then return it[1] end end
        return items[#items][1]
    end, items
end
local function names_of(v, out)
    out = out or {}
    if type(v) == "string" then out[#out + 1] = v
    elseif type(v) == "table" then
        if type(v.block) == "string" then out[#out + 1] = v.block end
        for _, e in ipairs(v.weighted or v) do names_of(e, out) end
    end
    return out
end
local function number(v, default)
    if v == nil then return function() return default end end
    if type(v) == "number" then return function() return v end end
    if type(v) == "table" then
        local lo, hi = tonumber(v.min or v[1]), tonumber(v.max or v[2])
        if lo and hi then return function(r) return r.range(floor(lo), floor(hi)) end end
    end
    error("a number, or { min = a, max = b }", 0)
end

-- ---------------------------------------------------------------------------
-- Building blocks into a list
-- ---------------------------------------------------------------------------
local function add(ctx, kind, x, y, z, name) ctx.blocks[#ctx.blocks + 1] = { x = x, y = y, z = z, kind = kind, block = name } end
local function trunk(ctx, x, y, z) add(ctx, "log", x, y, z, ctx.trunk(ctx.r)) end
local function leaf(ctx, x, y, z) add(ctx, "leaves", x, y, z, ctx.foliage(ctx.r)) end

-- A square of leaves of the given radius, corners left out with a chance (giant: the 2 x 2 middle)
local function disc(ctx, cx, y, cz, r, corners, giant)
    local ext = giant and 1 or 0
    for dx = -r, r + ext do
        for dz = -r, r + ext do
            local cx_ = (dx < 0) and -dx or (dx > ext and dx - ext or 0)
            local cz_ = (dz < 0) and -dz or (dz > ext and dz - ext or 0)
            local corner = cx_ == r and cz_ == r
            if not (corner and (corners == 0 or (corners and ctx.r.float() < corners))) then leaf(ctx, cx + dx, y, cz + dz) end
        end
    end
end

-- ---- Trunk placers: lay the trunk, return the places leaves attach to { x, y (the top log), z, giant } ----
local trunk_placers = {}

local function height_of(ctx, p)
    return max(1, (tonumber(p.base_height) or 4) + ctx.r.int((tonumber(p.height_rand_a) or 0) + 1) + ctx.r.int((tonumber(p.height_rand_b) or 0) + 1))
end

function trunk_placers.straight(ctx, p)
    local h = height_of(ctx, p)
    for y = 0, h - 1 do trunk(ctx, 0, y, 0) end
    return { { x = 0, y = h - 1, z = 0 } }
end

function trunk_placers.giant(ctx, p)
    local h = height_of(ctx, p)
    for y = 0, h - 1 do trunk(ctx, 0, y, 0); trunk(ctx, 1, y, 0); trunk(ctx, 0, y, 1); trunk(ctx, 1, y, 1) end
    return { { x = 0, y = h - 1, z = 0, giant = true } }
end

local DIRS = { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }

function trunk_placers.forking(ctx, p)
    local h = height_of(ctx, p)
    local d = DIRS[1 + ctx.r.int(4)]
    local start = max(tonumber(p.lean_start_min) or 1, h - 1 - ctx.r.int(4))
    local x, z = 0, 0
    local out = {}
    for y = 0, h - 1 do
        if y >= start then x, z = x + d[1], z + d[2] end
        trunk(ctx, x, y, z)
    end
    out[1] = { x = x, y = h - 1, z = z }
    if ctx.r.float() < (tonumber(p.branch_chance) or 0.5) then
        local bd = { -d[1], -d[2] }
        local by = h - 2 - ctx.r.int(2)
        local bx, bz = 0, 0
        for k = 1, 2 + ctx.r.int(2) do
            bx, bz = bx + bd[1], bz + bd[2]
            if k % 2 == 0 then by = by + 1 end
            trunk(ctx, bx, by, bz)
        end
        out[2] = { x = bx, y = by, z = bz }
    end
    return out
end

function trunk_placers.bending(ctx, p)
    local h = height_of(ctx, p)
    for y = 0, h - 1 do trunk(ctx, 0, y, 0) end
    local d = DIRS[1 + ctx.r.int(4)]
    local len = ctx.r.range(tonumber(p.bend_length_min) or 1, tonumber(p.bend_length_max) or 3)
    local x, y, z = 0, h - 1, 0
    for i = 1, len do
        x, z = x + d[1], z + d[2]
        if i > 1 then y = y + 1 end
        trunk(ctx, x, y, z)
        if i == 1 then y = y + 1; trunk(ctx, x, y, z) end
    end
    return { { x = x, y = y, z = z } }
end

function trunk_placers.fancy(ctx, p)
    local h = height_of(ctx, p)
    for y = 0, h - 1 do trunk(ctx, 0, y, 0) end
    local out = { { x = 0, y = h - 1, z = 0 } }
    local n, len = tonumber(p.branch_count) or 3, tonumber(p.branch_length) or 3
    for k = 0, n - 1 do
        local a = ctx.r.float() * math.pi * 2
        local by = floor(h * (0.5 + 0.12 * k))
        local bx, bz = 0, 0
        for step = 1, len do
            bx, bz = floor(math.cos(a) * step + 0.5), floor(math.sin(a) * step + 0.5)
            trunk(ctx, bx, by + floor(step / 2), bz)
        end
        out[#out + 1] = { x = bx, y = by + floor(len / 2), z = bz }
    end
    return out
end

-- ---- Foliage placers: lay leaves around one attachment ----
local foliage_placers = {}

function foliage_placers.blob(ctx, p, a)
    local r, ht, o = p.radius(ctx.r), p.height(ctx.r), p.offset(ctx.r)
    local top = a.y + 1 + o
    for i = 0, ht - 1 do
        local rad = (i < ht / 2) and max(0, r - 1) or r
        disc(ctx, a.x, top - i, a.z, rad, (rad == 1 and i == 0) and 0 or 0.5, a.giant)
    end
end

function foliage_placers.spruce(ctx, p, a)
    local widest, ht, o = p.radius(ctx.r), p.height(ctx.r), p.offset(ctx.r)
    local rad, grow = 0, true
    for i = 0, ht - 1 do
        disc(ctx, a.x, a.y + 1 + o - i, a.z, rad, 0, a.giant)
        if grow then
            rad = rad + 1
            if rad >= widest then grow = false end
        else
            rad = (rad > 1) and rad - 1 or 1
            if rad == 1 then grow = true; widest = max(2, widest - ((ctx.r.float() < 0.3) and 1 or 0)) end
        end
    end
    leaf(ctx, a.x, a.y + 2 + o, a.z)
end

function foliage_placers.pine(ctx, p, a)
    local widest, ht, o = p.radius(ctx.r), p.height(ctx.r), p.offset(ctx.r)
    for i = 0, ht - 1 do
        local rad = min(widest, floor((i + 1) / 2) + 0)
        disc(ctx, a.x, a.y + 1 + o - i, a.z, rad, 0, a.giant)
    end
    leaf(ctx, a.x, a.y + 2 + o, a.z)
end

function foliage_placers.acacia(ctx, p, a)
    local r, o = p.radius(ctx.r), p.offset(ctx.r)
    disc(ctx, a.x, a.y + 1 + o, a.z, r + 1, 0.6, a.giant)
    disc(ctx, a.x, a.y + 2 + o, a.z, r, 0.5, a.giant)
end

function foliage_placers.fancy(ctx, p, a)
    local rx, ry, o = p.radius(ctx.r), max(1, floor(p.height(ctx.r) / 2)), p.offset(ctx.r)
    local cy = a.y + o
    for dy = -ry, ry do
        for dx = -rx, rx do
            for dz = -rx, rx do
                local d = (dx * dx + dz * dz) / (rx * rx + 0.5) + (dy * dy) / (ry * ry + 0.5)
                if d < 1.0 and (d < 0.7 or ctx.r.float() < 0.65) then leaf(ctx, a.x + dx, cy + dy, a.z + dz) end
            end
        end
    end
end

function foliage_placers.bush(ctx, p, a)
    local r, o = p.radius(ctx.r), p.offset(ctx.r)
    disc(ctx, a.x, a.y + o, a.z, r, 0.5, a.giant)
    disc(ctx, a.x, a.y + 1 + o, a.z, max(0, r - 1), 0.3, a.giant)
end

function foliage_placers.dark_oak(ctx, p, a)
    local r, o = p.radius(ctx.r), p.offset(ctx.r)
    disc(ctx, a.x, a.y - 1 + o, a.z, r, 0.6, a.giant)
    disc(ctx, a.x, a.y + o, a.z, r + 1, 0.7, a.giant)
    disc(ctx, a.x, a.y + 1 + o, a.z, r, 0.5, a.giant)
    disc(ctx, a.x, a.y + 2 + o, a.z, max(1, r - 1), 0.3, a.giant)
end

function foliage_placers.jungle(ctx, p, a)
    local r, o = p.radius(ctx.r), p.offset(ctx.r)
    disc(ctx, a.x, a.y - 1 + o, a.z, r, 0.5, a.giant)
    disc(ctx, a.x, a.y + o, a.z, r, 0.5, a.giant)
    disc(ctx, a.x, a.y + 1 + o, a.z, max(1, r - 1), 0.4, a.giant)
    disc(ctx, a.x, a.y + 2 + o, a.z, 1, 0, a.giant)
end

-- ---- Decorators ----
decorators.alter_ground = function(ctx, d)
    local prov = provider(d.provider or "dirt", "alter_ground")
    local rad = tonumber(d.radius) or 1
    for dx = -rad, rad do
        for dz = -rad, rad do
            if ctx.r.float() < (tonumber(d.chance) or 0.8) then add(ctx, "ground", dx, -1, dz, prov(ctx.r)) end
        end
    end
end

function trees.register_decorator(kind, fn)
    if type(kind) ~= "string" or type(fn) ~= "function" then error("trees.register_decorator(type, function(ctx, deco))", 2) end
    decorators[kind] = fn
end

-- ---------------------------------------------------------------------------
-- Registering
-- ---------------------------------------------------------------------------
local function normalize(name, d)
    if type(d) ~= "table" then error("trees.register " .. name .. ": a definition table", 0) end
    local n = { name = name, raw = d }
    n.trunk = provider(d.trunk_provider or "log_oak", name .. ".trunk_provider")
    n.foliage = provider(d.foliage_provider or "leaves_oak", name .. ".foliage_provider")
    n.foliage_names = names_of(d.foliage_provider or "leaves_oak")
    n.dirt = d.dirt_provider and provider(d.dirt_provider, name .. ".dirt_provider") or nil
    local tp = d.trunk_placer or { type = "straight" }
    if not trunk_placers[tp.type or "straight"] then error(name .. ": no trunk_placer type '" .. tostring(tp.type) .. "'", 0) end
    n.trunk_placer, n.tp = trunk_placers[tp.type or "straight"], tp
    local fp = d.foliage_placer or { type = "blob" }
    local ftype = fp.type or "blob"
    if not foliage_placers[ftype] then error(name .. ": no foliage_placer type '" .. tostring(ftype) .. "'", 0) end
    n.foliage_placer = foliage_placers[ftype]
    local defaults = { blob = { 2, 4, 0 }, spruce = { 3, 8, 0 }, pine = { 2, 8, 0 }, acacia = { 2, 2, 0 }, fancy = { 4, 6, 0 },
                       bush = { 2, 2, 0 }, dark_oak = { 3, 4, 0 }, jungle = { 3, 4, 0 } }
    local df = defaults[ftype]
    n.fp = { radius = number(fp.radius, df[1]), height = number(fp.height, df[2]), offset = number(fp.offset, df[3]) }
    n.decos = {}
    for i, deco in ipairs(d.decorators or {}) do
        if not decorators[deco.type] then error(name .. ": no decorator '" .. tostring(deco.type) .. "'", 0) end
        n.decos[i] = deco
    end
    n.grow_on = {}
    for _, g in ipairs(d.can_grow_on or { "grass", "dirt", "coarse_dirt", "snowy_grass", "podzol" }) do n.grow_on[g] = true end
    return n
end

function trees.register(name, def)
    if type(name) ~= "string" or name == "" then error("trees.register(name, def): a name", 2) end
    local ok, n = pcall(normalize, name, def)
    if not ok then error(n, 2) end
    if not defs[name] then order[#order + 1] = name end
    defs[name] = n
    for _, pl in ipairs(def.placement or {}) do
        if type(pl.biome) == "string" then
            local list = by_biome[pl.biome] or {}
            by_biome[pl.biome] = list
            list[#list + 1] = { name = name, weight = tonumber(pl.weight) or 1 }
        end
    end
    if type(def.sapling) == "table" and (def.sapling.block or def.sapling.register ~= nil) then
        trees.register_sapling(def.sapling.block, { tree = name, description = def.sapling.description, texture = def.sapling.texture,
                               growth_chance = def.sapling.growth_chance, min_light = def.sapling.min_light,
                               register = def.sapling.register, can_grow_on = def.can_grow_on })
    end
    return true
end

function trees.register_json(file, name)
    if not json then error("trees.register_json: lualib/json.lua is missing", 2) end
    local text, why = engine.read_mod_file(file)
    if not text then error("trees.register_json: " .. tostring(why), 2) end
    local def, err = json.decode(text)
    if not def then error("trees.register_json " .. file .. ": " .. tostring(err), 2) end
    local n = name or def.name or file:match("([^/]+)%.json$")
    trees.register(n, def)
    return n
end

function trees.list() local out = {} for i, n in ipairs(order) do out[i] = n end return out end
function trees.get(name) return defs[name] and defs[name].raw end
function trees.exists(name) return defs[name] ~= nil end
function trees.for_biome(biome) return by_biome[biome] or {} end
function trees.pick(biome, roll)
    local list = by_biome[biome]
    if not list or #list == 0 then return nil end
    local total = 0
    for _, e in ipairs(list) do total = total + e.weight end
    local t = (roll or math.random()) * total
    for _, e in ipairs(list) do t = t - e.weight; if t < 0 then return e.name end end
    return list[#list].name
end
function trees.set_soft(names) for _, n in ipairs(names) do soft_names[n] = true end end

-- ---------------------------------------------------------------------------
-- Building
-- ---------------------------------------------------------------------------
function trees.build(name, x, y, z, seed)
    local d = defs[name]
    if not d then error("trees.build: no tree called " .. tostring(name), 2) end
    local r = new_rng(mix(floor(x), floor(y), floor(z), (seed or 0) ~ name_hash(name)))
    local ctx = { blocks = {}, r = r, trunk = d.trunk, foliage = d.foliage, def = d }
    local attach = d.trunk_placer(ctx, d.tp)
    for _, a in ipairs(attach) do d.foliage_placer(ctx, d.fp, a) end
    for _, deco in ipairs(d.decos) do decorators[deco.type](ctx, deco) end
    if d.dirt then add(ctx, "ground", 0, -1, 0, d.dirt(r)) end
    -- logs last in the list wins where they cross leaves: apply leaves first, then logs
    local list = {}
    for _, kind in ipairs({ "ground", "leaves", "log" }) do
        for _, b in ipairs(ctx.blocks) do if b.kind == kind then list[#list + 1] = { x = x + b.x, y = y + b.y, z = z + b.z, kind = kind, block = b.block } end end
    end
    return list
end

-- ---------------------------------------------------------------------------
-- In the world
-- ---------------------------------------------------------------------------
local function soft(name) return soft_names[name] or name:find("leaves", 1, true) ~= nil end

function trees.can_grow(name, x, y, z, seed)
    local d = defs[name]
    if not d then return false, "no tree called " .. tostring(name) end
    local below = engine.get_block_name(x, y - 1, z)
    if not d.grow_on[below] then return false, "it can't grow on " .. below end
    for _, b in ipairs(trees.build(name, x, y, z, seed)) do
        if b.kind == "log" then
            local cur = engine.get_block_name(b.x, b.y, b.z)
            if not soft(cur) then return false, "something is in the way" end
        end
    end
    return true
end

function trees.grow(name, x, y, z, opts)
    opts = opts or {}
    x, y, z = floor(x), floor(y), floor(z)
    if not opts.force then
        local ok, why = trees.can_grow(name, x, y, z, opts.seed)
        if not ok then return false, why end
    end
    for _, b in ipairs(trees.build(name, x, y, z, opts.seed)) do
        local cur = engine.get_block_name(b.x, b.y, b.z)
        if b.kind == "leaves" then
            if soft(cur) then engine.set_block(b.x, b.y, b.z, b.block) end
        elseif b.kind == "log" then
            if soft(cur) then engine.set_block(b.x, b.y, b.z, b.block) end
        elseif b.kind == "ground" then
            if cur == "grass" or cur == "dirt" or cur == "coarse_dirt" or cur == "snowy_grass" or cur == "podzol" then
                engine.set_block(b.x, b.y, b.z, b.block)
            end
        end
    end
    return true
end

-- ---------------------------------------------------------------------------
-- In a chunk being generated (also on the generator threads)
-- ---------------------------------------------------------------------------
local id_cache = {}
local function id_of(name)
    local v = id_cache[name]
    if v == nil then
        v = engine.get_block_id(name) or 0
        if v ~= 0 then id_cache[name] = v else return 0 end
    end
    return v
end
local soft_ids, soft_count = {}, -1
local function soft_id(id)
    -- rebuilt when the list of soft names changed (rarely)
    local n = 0
    for _ in pairs(soft_names) do n = n + 1 end
    if n ~= soft_count then
        soft_count = n
        soft_ids = {}
        for name in pairs(soft_names) do local v = id_of(name); if v ~= 0 or name == "air" then soft_ids[v] = true end end
        for _, d in pairs(defs) do
            for _, nm in ipairs(d.foliage_names) do local v = id_of(nm); if v ~= 0 then soft_ids[v] = true end end
        end
    end
    return soft_ids[id] == true
end

local warned_missing = {}
function trees.place_in_chunk(chunk, cx, cz, name, x, y, z, seed)
    local x0, z0 = cx * 16, cz * 16
    -- a quick look: can the tree reach this chunk at all (its widest is about 12 blocks)?
    if x < x0 - 12 or x > x0 + 27 or z < z0 - 12 or z > z0 + 27 then return 0 end
    local n = 0
    if not defs[name] then
        -- not an error that should repeat for every tree: say it once
        if not warned_missing[name] then
            warned_missing[name] = true
            print("[Trees] no tree called " .. tostring(name) .. " on the world generator (" .. #order .. " known)"
                .. (#order == 0 and ": the generator threads could not read the tree files - rebuild the game" or ""))
        end
        return 0
    end
    soft_id(0)
    for _, b in ipairs(trees.build(name, x, y, z, seed)) do
        local lx, lz = b.x - x0, b.z - z0
        if lx >= 0 and lx <= 15 and lz >= 0 and lz <= 15 and b.y >= 1 and b.y <= 255 then
            local id = id_of(b.block)
            if id ~= 0 then
                local cur = chunk:get_block(lx, b.y, lz)
                if b.kind == "ground" then
                    -- only soil is changed (grass, dirt...), never sand, stone or water
                    if cur == id_of("grass") or cur == id_of("dirt") or cur == id_of("coarse_dirt") or cur == id_of("snowy_grass") then
                        chunk:set_block(lx, b.y, lz, id); n = n + 1
                    end
                elseif soft_ids[cur] then
                    chunk:set_block(lx, b.y, lz, id); n = n + 1
                end
            end
        end
    end
    return n
end

-- ---------------------------------------------------------------------------
-- Saplings
-- ---------------------------------------------------------------------------
local saplings = {}
function trees.register_sapling(block, s)
    s = s or {}
    if type(block) ~= "string" or type(s.tree) ~= "string" then error("trees.register_sapling(block, { tree = name, ... })", 2) end
    saplings[block] = s
    if s.register ~= false and (engine.get_block_id(block) or 0) == 0 then
        engine.register_block(block, 0.3, 0.7, 0.25, s.texture or (block .. ".png"), nil, {
            description = s.description or "Sapling", transparent = true, walkable = false, selectable = true,
            pattern = "plantlike", tint = false,
        })
    end
    engine.register_random_tick({
        label = "sapling " .. block .. " grows",
        nodenames = { block },
        action = function(x, y, z)
            if (s.min_light or 9) > (engine.get_light_level(x, y + 1, z) or 15) then return end
            if math.random() > (s.growth_chance or 0.25) then return end
            engine.set_block(x, y, z, "air")                       -- the sapling makes room for the trunk
            local ok = trees.grow(s.tree, x, y, z)
            if not ok then engine.set_block(x, y, z, block)         -- no room (or wrong ground): it waits
            elseif advancements and advancements.trigger then advancements.trigger("*", "tree_grown", { tree = s.tree, x = x, y = y, z = z }) end
        end,
    })
end
function trees.sapling_of(block) return saplings[block] end

print("[Trees] tree API ready")
