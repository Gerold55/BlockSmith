-- SPDX-License-Identifier: LGPL-2.1-or-later
-- Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
-- worldgen.lua - add to any world: ores, plants, rocks, lakes, buildings. Without replacing the world's generator.
--
-- Two ways in, and they mix:
--
--   MINECRAFT-LIKE: a FEATURE (what to build) + PLACEMENT steps (where) = a PLACED FEATURE, in a STAGE (when)
--
--       worldgen.register_placed("mymod:ruby_ore", {
--           stage = "underground_ores",
--           feature = { type = "ore", block = "mymod:ruby_ore", size = 6, shape = "vein" },
--           placement = { P.count(4), P.in_square(), P.height_range(5, 40), P.biome({ "#mountain" }) },
--       })
--       -- P = worldgen.placement
--
--   LUANTI-LIKE: the same registrations you may know from core.register_ore / register_decoration / register_on_generated
--
--       worldgen.register_ore({ ore_type = "scatter", ore = "mymod:ruby_ore", wherein = "stone", clust_scarcity = 12 * 12 * 12,
--                               clust_num_ores = 4, clust_size = 3, y_min = 5, y_max = 40 })
--       worldgen.register_decoration({ deco_type = "simple", place_on = { "grass" }, fill_ratio = 0.01, decoration = "flower_red",
--                                      biomes = { "plains" }, y_min = 1, y_max = 120 })
--       worldgen.register_on_generated(function(w, info) ... end)    -- w = a view of the new chunk, info = { minp, maxp, seed, ... }
--
-- WHEN IT RUNS: after a new chunk's terrain and caves (the engine's structure.register_on_generated hook), on the world
-- generator threads, for every chunk once. Whichever mod made the terrain: Craft & Ruin's, the simple mapgen, or yours.
--
-- SAME WORLD EVERY TIME: everything is worked out from the world seed and the position alone, never from which chunk was made
-- first. A feature that is bigger than a chunk is placed from the chunks around it too (each chunk asks its neighbours "do you
-- have something that reaches me?" and draws the part that falls inside), so there are no cut-off trees or ore veins at borders.
-- That needs the terrain's height at positions in neighbouring chunks that do not exist yet, so it uses the game's own
-- `get_surface_height(x, z)` and `get_biome(x, z)` (Craft & Ruin has both; a game without them can set worldgen.height_provider /
-- worldgen.biome_provider, or accept that features then only start inside their own chunk and get clipped at the border).
--
-- ------------------------------------------------------------------------------------------------------------------------
-- STAGES (Minecraft's order; add your own with worldgen.register_stage)
--   lakes, local_modifications, underground_structures, surface_structures, strongholds,
--   underground_ores, underground_decoration, fluid_springs, vegetal_decoration, top_layer_modification
--
-- FEATURES  worldgen.register_feature(id, def)  or inline in a placed feature.  def.type is one of:
--   "ore"             block, wherein ("stone" or a list; default stone), size (blocks, 8), shape ("scatter" | "blob" | "vein" | "sheet"),
--                     spread (scatter: the size of the cube, 3), discard_on_air (0..1: skip a block that touches air; needs a readable neighbour)
--   "simple_block"    block (or blocks = { ... } picked at random), on = { ground blocks } (optional), only_in_air (true), height / height_max (stack)
--   "patch"           block / blocks, tries (24), xz_spread (6), y_spread (2), on, only_in_air  - a scatter of simple blocks (flowers, mushrooms)
--   "disk"            block, radius { min, max } (2..4), half_height (1), targets = { blocks it may replace } (default dirt, grass, stone, sand, gravel)
--   "structure"       structure = "mymod:ruin" (a structures.lua template), rotate (true), offset_y (0)
--   "random_selector" features = { { feature, weight }, ... }, default = feature     - picks one each time
--   "sequence"        features = { feature, ... }                                      - all of them, in order
--   (anything)        place = function(w, pos, rng, def) end   your own: return true if it placed something
--
-- PLACEMENT STEPS (worldgen.placement = P): each takes a list of positions and gives a new list; the first list is one position, the corner
-- of the chunk being made. Write your own: any function(ctx, positions) -> positions   (ctx = { rng, seed, cx, cz, height(x, z, kind), biome(x, z) })
--   P.count(n | {min,max} | fn(ctx))   n copies of every position (a fraction like 2.4 means 2, and a 40% chance of a third)
--   P.rarity(n)                        keeps a position with the chance 1/n
--   P.in_square()                      moves it to a random column of the chunk
--   P.heightmap(kind)                  y = the first free block above the ground there: "surface" (the default: the solid ground),
--                                      "ocean_floor" (same), "world_surface" (above the water if the ground is under it)
--   P.height_range(min, max [, "uniform" | "trapezoid"])   a random y between (min = max: exactly there); trapezoid favours the middle
--   P.y_filter(min, max)               drops positions outside that height
--   P.biome(list)                      keeps positions whose biome matches ("mymod:cherry", "#forest", or a list)
--   P.not_biome(list)                  the opposite
--   P.random_offset(dx, dy, dz)        moves each by a random amount in -d..d (a number, or {min, max})
--   P.filter(fn(ctx, x, y, z) -> bool) keeps positions where your function says yes
--   P.chance_by(fn(ctx, x, y, z) -> 0..1)   keeps a position with the chance your function gives (noise, distance to a spawn ...)
--
-- A PLACED FEATURE:  stage, feature, placement = { ... }, order (0; lower first), dimensions ({ "overworld" } or "*"),
--   reach (chunks the feature can stretch into from its start; default 1, or 0 when the game gives no heights), radius (blocks it can reach from
--   its start, default 16), enabled (true)
--
-- CHANGING WHAT OTHERS ADDED:  worldgen.set_enabled(id, false)   worldgen.modify(id, function(def) def.placement[1] = P.count(8) end)
--   worldgen.remove(id)   worldgen.get(id)   worldgen.list([stage])   (a mod can do this for another mod's ores and trees: after every mod has loaded, use
--   registry.on_mods_loaded(function() ... end))
--
-- THE VIEW  w  (given to features, on_generated callbacks and your own functions): the chunk being made, in WORLD coordinates
--   w:set(x, y, z, block)         false outside this chunk (ignored): nothing here ever writes into a neighbour
--   w:set_if_air(x, y, z, block)  w:get_id(x, y, z) -> id | nil outside   w:is(x, y, z, block | { blocks }) -> true | false | nil outside
--   w:fill(x1, y1, z1, x2, y2, z2, block)   w:replace(x1, y1, z1, x2, y2, z2, from, to)      (clipped to the chunk; from: a block or a list)
--   w:in_chunk(x, z)   w.minp  w.maxp  { x, y, z }   w.seed   w.dimension   w:surface(x, z) -> y of the top non-air block (in this chunk)
-- `block`: a name ("stone", "mymod:ruby_ore"), "a|b" (the first that exists), or an id number.
--
-- THE RANDOM NUMBERS  rng:next() 0..1   rng:int(a, b)   rng:chance(p)   rng:pick(list)   rng:range(a, b)   worldgen.rng(seed, a, b, c) makes one.
--
-- Plain Lua; tested in tests/worldgen_test.lua. Guide: docs/guides/worldgen.md.

local worldgen = {}
worldgen.version = 1
worldgen.sea_level = 62                -- "world_surface" heights, and where a lake would be
worldgen.min_y, worldgen.max_y = 1, 255

local floor, ceil, sqrt = math.floor, math.ceil, math.sqrt
local PI = math.pi
local MOD = 2147483647

-- ---------------------------------------------------------------------------------------------------------------- random numbers
local function mix(a, b, c, d)
    local h = 20150711
    for _, v in ipairs({ a or 0, b or 0, c or 0, d or 0 }) do
        h = (h * 48271 + (floor(v) % MOD) + 12345) % MOD
        h = (h * 16807 + 7) % MOD
    end
    return h
end

local Rng = {}
Rng.__index = Rng
function Rng:next()
    self.s = (self.s * 48271) % MOD
    return self.s / MOD
end
function Rng:int(a, b) if b == nil then a, b = 0, a - 1 end return a + floor(self:next() * (b - a + 1)) end
function Rng:range(a, b) return a + (b - a) * self:next() end
function Rng:chance(p) return self:next() < p end
function Rng:pick(list) return list[self:int(1, #list)] end
function worldgen.rng(seed, a, b, c)
    local r = setmetatable({ s = mix(seed or 0, a, b, c) }, Rng)
    if r.s == 0 then r.s = 1 end
    r:next(); r:next()
    return r
end
local function hash_name(s) local h = 5381; for i = 1, #s do h = (h * 33 + s:byte(i)) % MOD end return h end

-- ---------------------------------------------------------------------------------------------------------------- blocks
local id_cache = {}
local function block_id(name)
    if type(name) == "number" then return name end
    local v = id_cache[name]
    if v == nil then
        v = 0
        if name ~= "air" then
            for option in tostring(name):gmatch("[^|]+") do
                local id = (engine and engine.get_block_id and engine.get_block_id(option)) or 0
                if id ~= 0 then v = id; break end
            end
        end
        id_cache[name] = v
    end
    return v
end
worldgen.block_id = block_id
function worldgen._reset_ids() id_cache = {} end

local function id_set(list)
    local s = {}
    if list == nil then return s end
    if type(list) ~= "table" then list = { list } end
    for _, n in ipairs(list) do s[block_id(n)] = true end
    return s
end

-- ---------------------------------------------------------------------------------------------------------------- the view
local View = {}
View.__index = View
local TOP = 255
function View:in_chunk(x, z) return x >= self.minp.x and x <= self.maxp.x and z >= self.minp.z and z <= self.maxp.z end
function View:set(x, y, z, block)
    if y < worldgen.min_y or y > worldgen.max_y or not self:in_chunk(x, z) then return false end
    self.chunk:set_block(x - self.minp.x, y, z - self.minp.z, block_id(block))
    return true
end
function View:get_id(x, y, z)
    if y < 0 or y > TOP or not self:in_chunk(x, z) then return nil end
    return self.chunk:get_block(x - self.minp.x, y, z - self.minp.z)
end
function View:set_if_air(x, y, z, block)
    if self:get_id(x, y, z) == 0 then return self:set(x, y, z, block) end
    return false
end
function View:is(x, y, z, blocks)
    local id = self:get_id(x, y, z)
    if id == nil then return nil end
    if type(blocks) ~= "table" then return id == block_id(blocks) end
    for _, b in ipairs(blocks) do if id == block_id(b) then return true end end
    return false
end
function View:fill(x1, y1, z1, x2, y2, z2, block)
    local id = block_id(block)
    for x = math.max(math.min(x1, x2), self.minp.x), math.min(math.max(x1, x2), self.maxp.x) do
        for z = math.max(math.min(z1, z2), self.minp.z), math.min(math.max(z1, z2), self.maxp.z) do
            for y = math.max(math.min(y1, y2), worldgen.min_y), math.min(math.max(y1, y2), worldgen.max_y) do
                self.chunk:set_block(x - self.minp.x, y, z - self.minp.z, id)
            end
        end
    end
end
function View:replace(x1, y1, z1, x2, y2, z2, from, to)
    local set, id = id_set(from), block_id(to)
    for x = math.max(math.min(x1, x2), self.minp.x), math.min(math.max(x1, x2), self.maxp.x) do
        for z = math.max(math.min(z1, z2), self.minp.z), math.min(math.max(z1, z2), self.maxp.z) do
            for y = math.max(math.min(y1, y2), worldgen.min_y), math.min(math.max(y1, y2), worldgen.max_y) do
                if set[self.chunk:get_block(x - self.minp.x, y, z - self.minp.z)] then self.chunk:set_block(x - self.minp.x, y, z - self.minp.z, id) end
            end
        end
    end
end
function View:surface(x, z)
    if not self:in_chunk(x, z) then return nil end
    for y = TOP, worldgen.min_y, -1 do
        if self.chunk:get_block(x - self.minp.x, y, z - self.minp.z) ~= 0 then return y end
    end
    return nil
end

local function new_view(chunk, cx, cz, dimension, seed)
    return setmetatable({ chunk = chunk, cx = cx, cz = cz, dimension = dimension, seed = seed,
        minp = { x = cx * 16, y = 0, z = cz * 16 }, maxp = { x = cx * 16 + 15, y = TOP, z = cz * 16 + 15 } }, View)
end
worldgen._new_view = new_view

-- ---------------------------------------------------------------------------------------------------------------- stages
local stage_names = { "lakes", "local_modifications", "underground_structures", "surface_structures", "strongholds",
    "underground_ores", "underground_decoration", "fluid_springs", "vegetal_decoration", "top_layer_modification" }
local stage_rank = {}
local function rebuild_ranks() stage_rank = {}; for i, n in ipairs(stage_names) do stage_rank[n] = i end end
rebuild_ranks()
function worldgen.stages() local t = {}; for i, n in ipairs(stage_names) do t[i] = n end return t end
-- worldgen.register_stage("my_stage", { after = "underground_ores" })  (or before = ...)
function worldgen.register_stage(name, opts)
    assert(type(name) == "string", "worldgen.register_stage(name, { after = stage | before = stage })")
    if stage_rank[name] then return end
    opts = opts or {}
    local at = #stage_names + 1
    if opts.after and stage_rank[opts.after] then at = stage_rank[opts.after] + 1
    elseif opts.before and stage_rank[opts.before] then at = stage_rank[opts.before] end
    table.insert(stage_names, at, name)
    rebuild_ranks()
end

-- ---------------------------------------------------------------------------------------------------------------- providers
local function height_at(x, z)
    local f = worldgen.height_provider or _G["get_surface_height"]
    return f and f(x, z) or nil
end
local function biome_at(x, z)
    local f = worldgen.biome_provider or _G["get_biome"]
    return f and f(x, z) or nil
end
local function have_heights() return (worldgen.height_provider or _G["get_surface_height"]) ~= nil end

local biomes_lib
local function biome_matches(id, list)
    if biomes_lib == nil then
        local ok, lib = pcall(require, "biomes")
        biomes_lib = ok and lib or false
    end
    if not id then return false end
    if biomes_lib then return biomes_lib.matches(id, list) end
    if type(list) ~= "table" then list = { list } end
    for _, b in ipairs(list) do if b == id then return true end end
    return false
end

-- ---------------------------------------------------------------------------------------------------------------- placement steps
local P = {}
worldgen.placement = P

local function amount(n, ctx)
    if type(n) == "function" then n = n(ctx) end
    if type(n) == "table" then return ctx.rng:int(n[1], n[2]) end
    local whole = floor(n)
    if n > whole and ctx.rng:chance(n - whole) then whole = whole + 1 end
    return whole
end
function P.count(n)
    return function(ctx, list)
        local out = {}
        for _, p in ipairs(list) do
            for _ = 1, amount(n, ctx) do out[#out + 1] = { x = p.x, y = p.y, z = p.z } end
        end
        return out
    end
end
function P.rarity(n)
    return function(ctx, list)
        local out = {}
        for _, p in ipairs(list) do if ctx.rng:chance(1 / n) then out[#out + 1] = p end end
        return out
    end
end
function P.in_square()
    return function(ctx, list)
        local out = {}
        for _, p in ipairs(list) do out[#out + 1] = { x = p.x + ctx.rng:int(0, 15), y = p.y, z = p.z + ctx.rng:int(0, 15) } end
        return out
    end
end
function P.heightmap(kind)
    kind = kind or "surface"
    return function(ctx, list)
        local out = {}
        for _, p in ipairs(list) do
            local h = ctx.height(p.x, p.z, kind)
            if h then out[#out + 1] = { x = p.x, y = h + 1, z = p.z } end
        end
        return out
    end
end
function P.height_range(lo, hi, shape)
    if hi == nil then hi = lo end
    return function(ctx, list)
        local out = {}
        for _, p in ipairs(list) do
            local y
            if shape == "trapezoid" then y = floor((ctx.rng:range(lo, hi) + ctx.rng:range(lo, hi)) / 2 + 0.5) else y = ctx.rng:int(lo, hi) end
            out[#out + 1] = { x = p.x, y = y, z = p.z }
        end
        return out
    end
end
function P.y_filter(lo, hi)
    return function(ctx, list)
        local out = {}
        for _, p in ipairs(list) do if p.y >= (lo or -math.huge) and p.y <= (hi or math.huge) then out[#out + 1] = p end end
        return out
    end
end
function P.biome(list)
    return function(ctx, positions)
        local out = {}
        for _, p in ipairs(positions) do if biome_matches(ctx.biome(p.x, p.z), list) then out[#out + 1] = p end end
        return out
    end
end
function P.not_biome(list)
    return function(ctx, positions)
        local out = {}
        for _, p in ipairs(positions) do if not biome_matches(ctx.biome(p.x, p.z), list) then out[#out + 1] = p end end
        return out
    end
end
local function span(d) if type(d) == "table" then return d[1], d[2] end d = d or 0 return -d, d end
function P.random_offset(dx, dy, dz)
    return function(ctx, list)
        local out = {}
        local ax, bx = span(dx); local ay, by = span(dy); local az, bz = span(dz)
        for _, p in ipairs(list) do
            out[#out + 1] = { x = p.x + ctx.rng:int(ax, bx), y = p.y + ctx.rng:int(ay, by), z = p.z + ctx.rng:int(az, bz) }
        end
        return out
    end
end
function P.filter(fn)
    return function(ctx, list)
        local out = {}
        for _, p in ipairs(list) do if fn(ctx, p.x, p.y, p.z) then out[#out + 1] = p end end
        return out
    end
end
function P.chance_by(fn)
    return function(ctx, list)
        local out = {}
        for _, p in ipairs(list) do if ctx.rng:chance(fn(ctx, p.x, p.y, p.z) or 0) then out[#out + 1] = p end end
        return out
    end
end

-- ---------------------------------------------------------------------------------------------------------------- features
local builders = {}      -- type -> function(def) -> place(w, pos, rng)
worldgen.feature_types = builders
local features = {}      -- id -> def

local function resolve_feature(f)
    if type(f) == "string" then
        local d = features[f]
        if not d then error("worldgen: no feature called '" .. f .. "' (worldgen.register_feature it first)", 0) end
        f = d
    end
    if type(f) == "function" then return f end
    if type(f) ~= "table" then error("worldgen: a feature is an id, a table or a function", 0) end
    if f._place then return f._place end
    local place
    if type(f.place) == "function" then
        place = function(w, pos, rng) return f.place(w, pos, rng, f) end
    elseif builders[f.type] then
        place = builders[f.type](f)
    else
        error("worldgen: a feature needs a type (" .. "ore, simple_block, patch, disk, structure, random_selector, sequence" .. ") or a place function", 0)
    end
    f._place = place
    return place
end

function worldgen.register_feature(id, def)
    assert(type(id) == "string" and type(def) == "table", "worldgen.register_feature(id, def)")
    if features[id] and not def.override then error("worldgen.register_feature: '" .. id .. "' already exists (set override = true to replace it)", 2) end
    features[id] = def
    return def
end

-- shared by blocks that can be one name or a list
local function picker(def, key, plural)
    local list = def[plural]
    if type(list) == "table" and #list > 0 then return function(rng) return rng:pick(list) end end
    local one = def[key]
    return function() return one end
end

-- ---- ore
local function ore_cells(shape, size, spread, rng, x, y, z)
    local cells = {}
    if shape == "scatter" then
        local s = math.max(1, spread or 3)
        for _ = 1, size do cells[#cells + 1] = { x + rng:int(0, s - 1) - floor(s / 2), y + rng:int(0, s - 1) - floor(s / 2), z + rng:int(0, s - 1) - floor(s / 2) } end
    elseif shape == "blob" then
        local r = (3 * size / (4 * PI)) ^ (1 / 3)
        local ri = ceil(r)
        for dx = -ri, ri do for dy = -ri, ri do for dz = -ri, ri do
            local d2 = dx * dx + dy * dy + dz * dz
            if d2 <= r * r * (0.75 + 0.5 * rng:next()) then cells[#cells + 1] = { x + dx, y + dy, z + dz } end
        end end end
    elseif shape == "vein" then
        local cx, cy, cz = x, y, z
        local dx, dy, dz = rng:range(-1, 1), rng:range(-0.4, 0.4), rng:range(-1, 1)
        for _ = 1, size do
            cells[#cells + 1] = { floor(cx + 0.5), floor(cy + 0.5), floor(cz + 0.5) }
            dx, dy, dz = dx + rng:range(-0.5, 0.5), dy + rng:range(-0.3, 0.3), dz + rng:range(-0.5, 0.5)
            local len = sqrt(dx * dx + dy * dy + dz * dz)
            if len < 0.01 then dx, dy, dz, len = 1, 0, 0, 1 end
            cx, cy, cz = cx + dx / len, cy + dy / len, cz + dz / len
        end
    elseif shape == "sheet" then
        local thick = size >= 8 and 2 or 1
        local r = sqrt(size / thick / PI) + 0.5
        local ri = ceil(r)
        for dx = -ri, ri do for dz = -ri, ri do
            if dx * dx + dz * dz <= r * r * (0.8 + 0.4 * rng:next()) then
                for t = 0, thick - 1 do cells[#cells + 1] = { x + dx, y + t, z + dz } end
            end
        end end
    else
        error("worldgen: an ore shape is scatter, blob, vein or sheet (not '" .. tostring(shape) .. "')", 0)
    end
    return cells
end
builders.ore = function(def)
    local wherein = id_set(def.wherein or "stone")
    local size = def.size or 8
    local shape = def.shape or "scatter"
    local pick = picker(def, "block", "blocks")
    local discard = def.discard_on_air or 0
    return function(w, pos, rng)
        local block = block_id(pick(rng))
        if block == 0 then return false end
        local any = false
        for _, c in ipairs(ore_cells(shape, size, def.spread, rng, pos.x, pos.y, pos.z)) do
            local x, y, z = c[1], c[2], c[3]
            local id = w:get_id(x, y, z)
            if id and wherein[id] then
                local skip = false
                if discard > 0 and rng:chance(discard) then
                    for _, n in ipairs({ { 1, 0, 0 }, { -1, 0, 0 }, { 0, 1, 0 }, { 0, -1, 0 }, { 0, 0, 1 }, { 0, 0, -1 } }) do
                        if w:get_id(x + n[1], y + n[2], z + n[3]) == 0 then skip = true; break end
                    end
                end
                if not skip then w:set(x, y, z, block); any = true end
            end
        end
        return any
    end
end

-- ---- simple_block / patch
local function ground_ok(w, x, y, z, on)
    if not on then return true end
    local g = w:is(x, y - 1, z, on)
    if g ~= nil then return g end
    -- the ground is in a neighbouring chunk: go by what the biome's surface is, if it says
    local b = biome_at(x, z)
    if b then
        local ok, lib = pcall(require, "biomes")
        local d = ok and lib.get and lib.get(b)
        local top = d and d.surface and (d.surface.top or (d.surface[1] and (d.surface[1].block or d.surface[1][1])))
        if top then
            for _, n in ipairs(on) do if n == top then return true end end
            return false
        end
    end
    return true
end
builders.simple_block = function(def)
    local pick = picker(def, "block", "blocks")
    local on = def.on and (type(def.on) == "table" and def.on or { def.on }) or nil
    local only_air = def.only_in_air ~= false
    local h1, h2 = def.height or 1, def.height_max or def.height or 1
    local next_to = def.next_to and (type(def.next_to) == "table" and def.next_to or { def.next_to }) or nil
    local need = def.next_to_count or 1
    return function(w, pos, rng)
        if not ground_ok(w, pos.x, pos.y, pos.z, on) then return false end
        if next_to then                 -- Luanti's spawn_by: some of the four neighbours must be these blocks (neighbours outside the chunk can't be read: those pass)
            local found, unknown = 0, 0
            for _, d in ipairs({ { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }) do
                local r = w:is(pos.x + d[1], pos.y, pos.z + d[2], next_to)
                if r == nil then unknown = unknown + 1 elseif r then found = found + 1 end
            end
            if found + unknown < need then return false end
        end
        local n = rng:int(h1, h2)
        local block = pick(rng)
        local placed = false
        for i = 0, n - 1 do
            if only_air then placed = w:set_if_air(pos.x, pos.y + i, pos.z, block) or placed
            else placed = w:set(pos.x, pos.y + i, pos.z, block) or placed end
        end
        return placed
    end
end
builders.patch = function(def)
    local one = builders.simple_block(def)
    local tries, xz, yy = def.tries or 24, def.xz_spread or 6, def.y_spread or 2
    return function(w, pos, rng)
        local any = false
        for _ = 1, tries do
            local p = { x = pos.x + rng:int(-xz, xz), y = pos.y + rng:int(-yy, yy), z = pos.z + rng:int(-xz, xz) }
            if one(w, p, rng) then any = true end
        end
        return any
    end
end

-- ---- disk
builders.disk = function(def)
    local targets = id_set(def.targets or { "dirt", "grass", "stone", "sand", "gravel" })
    local r1, r2 = 2, 4
    if def.radius then r1, r2 = def.radius[1], def.radius[2] end
    local half = def.half_height or 1
    return function(w, pos, rng)
        local block = block_id(def.block)
        local r = rng:int(r1, r2)
        local any = false
        for dx = -r, r do for dz = -r, r do
            if dx * dx + dz * dz <= r * r then
                for dy = -half, half do
                    local id = w:get_id(pos.x + dx, pos.y - 1 + dy, pos.z + dz)
                    if id and targets[id] then w:set(pos.x + dx, pos.y - 1 + dy, pos.z + dz, block); any = true end
                end
            end
        end end
        return any
    end
end

-- ---- structure
builders.structure = function(def)
    return function(w, pos, rng)
        if not (structures and structures.place) then return false end
        local rot = def.rotate == false and 0 or rng:int(0, 3)
        structures.place(def.structure, pos.x, pos.y + (def.offset_y or 0), pos.z, { rotation = rot, set = function(x, y, z, name) w:set(x, y, z, name) end })
        return true
    end
end

-- ---- selector / sequence
builders.random_selector = function(def)
    local list, total = {}, 0
    for _, e in ipairs(def.features or {}) do
        local f, wt = e.feature or e[1], e.weight or e[2] or 1
        list[#list + 1] = { place = resolve_feature(f), weight = wt }
        total = total + wt
    end
    local default = def.default and resolve_feature(def.default)
    return function(w, pos, rng)
        local roll = rng:next() * total
        for _, e in ipairs(list) do
            roll = roll - e.weight
            if roll <= 0 then return e.place(w, pos, rng) end
        end
        if default then return default(w, pos, rng) end
        return false
    end
end
builders.sequence = function(def)
    local list = {}
    for _, f in ipairs(def.features or {}) do list[#list + 1] = resolve_feature(f) end
    return function(w, pos, rng)
        local any = false
        for _, p in ipairs(list) do if p(w, pos, rng) then any = true end end
        return any
    end
end

-- ---------------------------------------------------------------------------------------------------------------- placed features
local placed = {}             -- id -> def
local order = {}              -- sorted ids, rebuilt when needed
local dirty = true
local counter = 0

function worldgen.register_placed(id, def)
    assert(type(id) == "string" and type(def) == "table", "worldgen.register_placed(id, { stage, feature, placement })")
    if placed[id] and not def.override then error("worldgen.register_placed: '" .. id .. "' already exists (override = true replaces it)", 2) end
    if def.feature == nil then error("worldgen.register_placed('" .. id .. "'): a feature (an id, a table with a type, or a function)", 2) end
    def.stage = def.stage or "vegetal_decoration"
    if not stage_rank[def.stage] then error("worldgen.register_placed('" .. id .. "'): no stage called '" .. def.stage .. "' (" .. table.concat(stage_names, ", ") .. ")", 2) end
    def.placement = def.placement or {}
    counter = counter + 1
    def._n = counter
    def._id = id
    def._place = nil
    placed[id] = def
    dirty = true
    return def
end
function worldgen.get(id) return placed[id] end
function worldgen.remove(id) local had = placed[id] ~= nil; placed[id] = nil; dirty = true; return had end
function worldgen.set_enabled(id, on) if placed[id] then placed[id].enabled = on and true or false return true end return false end
function worldgen.modify(id, fn) local d = placed[id]; if not d then return false end fn(d); d._place = nil; dirty = true; return true end
function worldgen.list(stage)
    local out = {}
    for id, d in pairs(placed) do if not stage or d.stage == stage then out[#out + 1] = id end end
    table.sort(out)
    return out
end

local function sorted()
    if dirty then
        order = {}
        for _, d in pairs(placed) do order[#order + 1] = d end
        table.sort(order, function(a, b)
            local ra, rb = stage_rank[a.stage], stage_rank[b.stage]
            if ra ~= rb then return ra < rb end
            if (a.order or 0) ~= (b.order or 0) then return (a.order or 0) < (b.order or 0) end
            return a._id < b._id
        end)
        dirty = false
    end
    return order
end

local warned = {}
local function warn(key, text)
    if warned[key] then return end
    warned[key] = true
    print("[worldgen] " .. text)
end

local function dimension_ok(def, dim)
    local d = def.dimensions
    if d == nil then return dim == "overworld" or dim == "" end
    if d == "*" then return true end
    if type(d) == "string" then d = { d } end
    for _, n in ipairs(d) do if n == dim then return true end end
    return false
end

-- ---------------------------------------------------------------------------------------------------------------- the generator
local callbacks = {}
function worldgen.register_on_generated(fn)
    assert(type(fn) == "function", "worldgen.register_on_generated(function(w, info) end)")
    callbacks[#callbacks + 1] = fn
end

local function height_kind(x, z, kind)
    local h = height_at(x, z)
    if not h then return nil end
    if kind == "world_surface" and h < worldgen.sea_level then return worldgen.sea_level end
    return h
end

-- runs one placed feature for the chunk being made
local function run_placed(def, w, cx, cz, dim, seed)
    local ok, place = pcall(resolve_feature, def._feature_override or def.feature)
    if not ok then
        if not def._warned then def._warned = true; print("[worldgen] " .. def._id .. ": " .. tostring(place)) end
        return
    end
    local reach = def.reach
    if reach == nil then reach = have_heights() and 1 or 0 end
    local radius = def.radius or 16
    local salt = hash_name(def._id)
    for dcx = -reach, reach do
        for dcz = -reach, reach do
            local acx, acz = cx + dcx, cz + dcz
            local rng = worldgen.rng(seed, acx, acz, salt)
            local ctx = { rng = rng, seed = seed, cx = acx, cz = acz, dimension = dim, height = height_kind, biome = biome_at }
            local list = { { x = acx * 16, y = 0, z = acz * 16 } }
            for _, step in ipairs(def.placement) do
                list = step(ctx, list)
                if #list == 0 then break end
            end
            for _, pos in ipairs(list) do
                if pos.x >= w.minp.x - radius and pos.x <= w.maxp.x + radius and pos.z >= w.minp.z - radius and pos.z <= w.maxp.z + radius then
                    local fok, err = pcall(place, w, pos, rng)
                    if not fok and not def._warned then def._warned = true; print("[worldgen] " .. def._id .. " raised an error: " .. tostring(err)) end
                end
            end
        end
    end
end

function worldgen.run(chunk, cx, cz, dimension, seed)
    dimension = (dimension == nil or dimension == "") and "overworld" or dimension
    seed = seed or worldgen.seed or 0
    local w = new_view(chunk, cx, cz, dimension, seed)
    for _, def in ipairs(sorted()) do
        if def.enabled ~= false and dimension_ok(def, dimension) then run_placed(def, w, cx, cz, dimension, seed) end
    end
    if #callbacks > 0 then
        local info = { minp = w.minp, maxp = w.maxp, seed = seed, blockseed = mix(seed, cx, cz, 7), chunk = { cx, cz }, dimension = dimension }
        for _, fn in ipairs(callbacks) do
            local ok, err = pcall(fn, w, info)
            if not ok then warn(tostring(fn), "an on_generated callback raised an error: " .. tostring(err)) end
        end
    end
end

-- ---------------------------------------------------------------------------------------------------------------- Luanti-style registrations
local luanti_n = 0
local function anon(prefix) luanti_n = luanti_n + 1; return "worldgen:" .. prefix .. "_" .. luanti_n end

local function clamp_y(lo, hi)
    lo = math.max(lo or worldgen.min_y, worldgen.min_y)
    hi = math.min(hi or worldgen.max_y, worldgen.max_y)
    return lo, hi
end
local function area_scale(lo, hi) return 256 * (hi - lo + 1) end

-- worldgen.register_ore{ ore_type, ore, wherein, clust_scarcity, clust_num_ores, clust_size, y_min, y_max, biomes, stage }
function worldgen.register_ore(def)
    assert(type(def) == "table" and def.ore, "worldgen.register_ore{ ore = \"block\", ... }")
    for _, k in ipairs({ "noise_threshold", "noise_params", "np_puff_top", "np_stratum_thickness", "column_height_max" }) do
        if def[k] ~= nil then warn("ore_" .. k, "register_ore: '" .. k .. "' is not supported yet and was ignored") end
    end
    local shapes = { scatter = "scatter", blob = "blob", vein = "vein", sheet = "sheet", puff = "scatter", stratum = "sheet" }
    local lo, hi = clamp_y(def.y_min, def.y_max)
    local scarcity = def.clust_scarcity or (8 * 8 * 8)
    local placement = { P.count(area_scale(lo, hi) / scarcity), P.in_square(), P.height_range(lo, hi) }
    if def.biomes then placement[#placement + 1] = P.biome(def.biomes) end
    local id = def.id or anon("ore")
    worldgen.register_placed(id, {
        stage = def.stage or "underground_ores", order = def.order, enabled = def.enabled, dimensions = def.dimensions,
        feature = { type = "ore", block = def.ore, wherein = def.wherein, size = def.clust_num_ores or 1, shape = shapes[def.ore_type or "scatter"] or "scatter",
                    spread = def.clust_size or 3 },
        placement = placement, radius = 8,
    })
    return id
end

-- worldgen.register_decoration{ deco_type = "simple" | "schematic", place_on, fill_ratio, decoration | schematic, height, height_max,
--                              biomes, y_min, y_max, spawn_by, num_spawn_by, flags, rotation, stage }
function worldgen.register_decoration(def)
    assert(type(def) == "table", "worldgen.register_decoration{ ... }")
    if def.noise_params ~= nil then warn("deco_np", "register_decoration: noise_params is not supported yet: its 'offset' was used as fill_ratio") end
    local fill = def.fill_ratio or (def.noise_params and def.noise_params.offset) or 0.02
    local lo, hi = clamp_y(def.y_min, def.y_max)
    local placement = { P.count(fill * 256), P.in_square(), P.heightmap("surface") }
    if def.y_min or def.y_max then placement[#placement + 1] = P.y_filter(lo, hi + 1) end
    if def.biomes then placement[#placement + 1] = P.biome(def.biomes) end
    local feature
    if def.deco_type == "schematic" then
        feature = { type = "structure", structure = def.schematic, rotate = def.rotation == "random", offset_y = def.place_offset_y or 0 }
    else
        feature = { type = "simple_block", block = type(def.decoration) == "string" and def.decoration or nil,
                    blocks = type(def.decoration) == "table" and def.decoration or nil, on = def.place_on, height = def.height, height_max = def.height_max,
                    next_to = def.spawn_by, next_to_count = def.num_spawn_by,
                    only_in_air = not (type(def.flags) == "string" and def.flags:find("force_placement", 1, true)) }
    end
    local id = def.id or anon("deco")
    worldgen.register_placed(id, {
        stage = def.stage or "vegetal_decoration", order = def.order, enabled = def.enabled, dimensions = def.dimensions,
        feature = feature, placement = placement, radius = 12,
    })
    return id
end

-- ---------------------------------------------------------------------------------------------------------------- hooking in
-- the engine calls structure.register_on_generated functions for every new chunk (after terrain and caves)
function worldgen.install()
    if worldgen._installed then return true end
    if structure and structure.register_on_generated then
        structure.register_on_generated(function(chunk, cx, cz, dimension, seed) worldgen.run(chunk, cx, cz, dimension, seed) end)
        worldgen._installed = true
        return true
    end
    return false
end
worldgen.install()

return worldgen
