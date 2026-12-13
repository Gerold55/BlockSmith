-- SPDX-License-Identifier: LGPL-2.1-or-later
-- Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
-- mapgen.lua - a world generator made of registrations: noises, climate parameters, terrain shapers, biomes, decorations.
--
-- Nothing about the terrain is built in. The engine gives you smooth noise (noise.new, in C++); this library gives you the
-- places to describe the world with it, the way Minecraft 1.18 does (a biome is a region of a multi-dimensional climate space,
-- terrain height comes from splines of those numbers) - but every part is a registry that mods can add to, change or remove,
-- and you may invent your own climate numbers.
--
--   1. NOISES          mapgen.register_noise("mymod:magic", { scale = 400, octaves = 3, persistence = 0.5 })
--   2. PARAMETERS      mapgen.register_parameter("mymod:magic", { noise = "mymod:magic" })        -- or fn = function(x, y, z) ... end
--                      (temperature, humidity, continentalness, erosion, weirdness are registered by mapgen.defaults() - you can skip it)
--   3. SHAPERS         mapgen.register_shaper("mymod:islands", { order = 50, shape = function(col, p, x, z) col.height = ... end })
--   4. BIOMES          biomes.register("mymod:glowfields", { parameters = { magic = { 0.4, 1 }, temperature = { 0, 1 } }, surface = {...} })
--   4b. DENSITIES      mapgen.register_density("mymod:islands", { y = { 100, 160 }, fn = function(x, y, z) return ... end })   -- real 3D shapes
--   5. DECORATIONS     mapgen.register_decoration("mymod:glowtree", { biomes = { "mymod:glowfields" }, density = 0.02, place = fn })
--   6. GENERATE        function generate_chunk(chunk, cx, cz) mapgen.generate(chunk, cx, cz) end        (or call parts of it yourself)
--
-- Everything reads the world seed from mapgen.set_seed(seed) (call it from set_world_seed). The same seed always gives the same world.
--
-- The column record `col` that shapers fill in: { height = top solid y, sea = sea level, fluid = "water", biome = id, params = climate }.

local registry = require("registry")
local biomes = require("biomes")
local mapgen = {}
mapgen.version = 1

local Noises = registry.kind("noise")
local Params = registry.kind("climate")
local Shapers = registry.kind("shaper")
local Decos = registry.kind("decoration")
local Densities = registry.kind("density")

mapgen.sea_level = 62
mapgen.bottom_block = "bedrock"        -- y = 1 (nil: nothing special)
mapgen.stone = "stone"
mapgen.fluid = "water"
mapgen.grid = 4                        -- climate is sampled every N blocks and blended: speed. 1 = exact (slower)

local seed = 0
if registry.allow_namespace then registry.allow_namespace("mapgen") end
local stale = 0     -- bumped by reset_cache: sorted lists are rebuilt
local noise_cache = {}                 -- id -> noise object for the current seed
local function name_hash(s) local h = 5381; for i = 1, #s do h = (h * 33 + s:byte(i)) % 2147483647 end; return h end

function mapgen.set_seed(s)
    if s ~= seed then seed = s or 0; noise_cache = {}; mapgen.reset_cache() end
end
function mapgen.get_seed() return seed end

-- ---- 1. noises ---------------------------------------------------------------------------------------------------
function mapgen.register_noise(id, def, opts)
    if type(def) ~= "table" then error("mapgen.register_noise(id, { scale = , octaves = , ... })", 2) end
    if def.scale ~= nil and (type(def.scale) ~= "number" or def.scale <= 0) then error("mapgen.register_noise: scale is a number of blocks above 0", 2) end
    return Noises.register(id, def, opts)
end
-- a function (x, z) or (x, y, z) -> number for a registered noise
function mapgen.noise(id)
    local n = noise_cache[id]
    if n then return n end
    local def = Noises.get(id)
    if not def then error("mapgen: no noise called '" .. tostring(id) .. "'", 2) end
    local field = noise.new({
        seed = (seed + (def.seed_offset or name_hash(id))) % 2147483647, scale = def.scale or 100, octaves = def.octaves or 1,
        persistence = def.persistence or 0.5, lacunarity = def.lacunarity or 2, offset = def.offset or 0, amplitude = def.amplitude or 1 })
    if def.dims == 3 then n = function(x, y, z) return field:get3d(x, y, z) end
    else n = function(x, y, z) return field:get2d(x, z or y) end end
    noise_cache[id] = n
    return n
end

-- ---- 2. climate parameters ---------------------------------------------------------------------------------------
-- def: { noise = "id" } or { fn = function(x, y, z, p) -> number } (p = the parameters worked out so far, in `order`)
function mapgen.register_parameter(id, def, opts)
    if type(def) ~= "table" or (def.noise == nil and def.fn == nil) then error("mapgen.register_parameter(id, { noise = id } or { fn = function(x, y, z) end })", 2) end
    return Params.register(id, def, opts)
end
local function short(id) return (id:gsub("^.*:", "")) end    -- "mapgen:temperature" -> "temperature"

local param_list, param_stamp = {}, -1
local function params_sorted()
    local stamp = Params.count() * 1000 + stale
    if stamp ~= param_stamp then
        param_list = {}
        for _, id in ipairs(Params.list()) do param_list[#param_list + 1] = { id = id, def = Params.get(id), name = short(id) } end
        table.sort(param_list, function(a, b)
            local oa, ob = a.def.order or 0, b.def.order or 0
            if oa ~= ob then return oa < ob end
            return a.id < b.id
        end)
        param_stamp = stamp
    end
    return param_list
end

-- every climate number at a place. 2D parameters ignore y.
function mapgen.climate_at(x, z, y)
    local p = {}
    for _, e in ipairs(params_sorted()) do
        local v
        if e.def.fn then v = e.def.fn(x, y or mapgen.sea_level, z, p)
        else v = mapgen.noise(e.def.noise)(x, y or mapgen.sea_level, z) end
        if e.def.curve then v = e.def.curve(v) end
        p[e.name] = v
    end
    return p
end

-- ---- splines -----------------------------------------------------------------------------------------------------
-- mapgen.spline({ {-1, 40}, {-0.2, 55}, {0.3, 70}, {1, 140} }) -> function(x) -> y   (smooth between the points; flat beyond)
function mapgen.spline(points, linear)
    table.sort(points, function(a, b) return a[1] < b[1] end)
    local n = #points
    if n == 0 then error("mapgen.spline: give at least one point", 2) end
    return function(x)
        if x <= points[1][1] then return points[1][2] end
        if x >= points[n][1] then return points[n][2] end
        for i = 1, n - 1 do
            local a, b = points[i], points[i + 1]
            if x <= b[1] then
                local t = (x - a[1]) / (b[1] - a[1])
                if not linear then t = t * t * (3 - 2 * t) end
                return a[2] + (b[2] - a[2]) * t
            end
        end
    end
end

-- ---- 3. shapers --------------------------------------------------------------------------------------------------
-- def: { order = 0, shape = function(col, p, x, z) end }   they run in `order` (low first), each changing `col`
function mapgen.register_shaper(id, def, opts)
    if type(def) ~= "table" or type(def.shape) ~= "function" then error("mapgen.register_shaper(id, { order = n, shape = function(col, p, x, z) end })", 2) end
    return Shapers.register(id, def, opts)
end
local shaper_list, shaper_stamp = {}, -1
local function shapers_sorted()
    local stamp = Shapers.count() * 1000 + stale
    if stamp ~= shaper_stamp then
        shaper_list = {}
        for _, id in ipairs(Shapers.list()) do shaper_list[#shaper_list + 1] = { id = id, def = Shapers.get(id) } end
        table.sort(shaper_list, function(a, b)
            local oa, ob = a.def.order or 0, b.def.order or 0
            if oa ~= ob then return oa < ob end
            return a.id < b.id
        end)
        shaper_stamp = stamp
    end
    return shaper_list
end

-- ---- biome lookup -------------------------------------------------------------------------------------------------
local biome_cache_stamp, biome_defs = -1, {}
local function biome_list()
    local ids = biomes.list()
    if #ids * 1000 + stale ~= biome_cache_stamp then
        biome_defs = {}
        for _, id in ipairs(ids) do local d = biomes.get(id); if d and (d.parameters or d.temperature) then biome_defs[#biome_defs + 1] = { id = id, def = d } end end
        biome_cache_stamp = #ids * 1000 + stale
    end
    return biome_defs
end

function mapgen.biome_for(p, y)
    local best, best_d
    for _, e in ipairs(biome_list()) do
        local d = e.def
        if not (y and d.y and (y < d.y[1] or y > d.y[2])) then
            local c = {}
            for k, v in pairs(p) do c[k] = v end
            c.y = nil
            local id, dist = biomes.distance(d, c)
            if best == nil or dist < best_d - 1e-9 or (math.abs(dist - best_d) <= 1e-9 and d.weight > best.def.weight) then best, best_d = e, dist end
        end
    end
    return best and best.id or nil
end

function mapgen.biome_at(x, z, y) return mapgen.biome_for(mapgen.climate_at(x, z, y), y) end

-- ---- 3b. densities (true 3D shapes: floating islands, overhangs, caves, arches) -------------------------------------------
-- def: { y = { min, max }, mode = "add" | "carve", order = 0, fn = function(x, y, z, col, p) -> number }
-- Inside the y range, every block where fn() > 0 becomes solid ("add") or air ("carve"), on top of the height-based land.
-- Blocks of an "add" shape with air above get the biome's surface layers (grass on a floating island).
function mapgen.register_density(id, def, opts)
    if type(def) ~= "table" or type(def.fn) ~= "function" or type(def.y) ~= "table" then
        error("mapgen.register_density(id, { y = { min, max }, mode = \"add\" or \"carve\", fn = function(x, y, z, col, p) end })", 2)
    end
    if def.mode ~= nil and def.mode ~= "add" and def.mode ~= "carve" then error("mapgen.register_density: mode is \"add\" or \"carve\"", 2) end
    return Densities.register(id, def, opts)
end

-- ---- 5. decorations ----------------------------------------------------------------------------------------------
-- def: { biomes = {names or #tags}, density = chance per column (0..1), radius = how far from its column it can reach (default 6),
--        place_on = { block names } (optional), y = { min, max },
--        place = function(w, x, y, z, rng) end   w:set(x, y, z, "block") w:get(x, y, z) (world coordinates, anywhere: clipped to the chunk),
--        or  structure = "mymod:rock" (a template from structures.lua), rotate = true }
function mapgen.register_decoration(id, def, opts)
    if type(def) ~= "table" or (type(def.place) ~= "function" and type(def.structure) ~= "string") then
        error("mapgen.register_decoration(id, { density = , place = function(w, x, y, z, rng) end } or { structure = id })", 2)
    end
    return Decos.register(id, def, opts)
end

-- ---- blocks -------------------------------------------------------------------------------------------------------
local ids_cache = {}
local function block_id(name)
    local v = ids_cache[name]
    if v == nil then
        v = 0
        if name == "air" then v = 0
        else
            for option in tostring(name):gmatch("[^|]+") do
                local id = (engine and engine.get_block_id and engine.get_block_id(option)) or 0
                if id ~= 0 then v = id; break end
            end
        end
        ids_cache[name] = v
    end
    return v
end
function mapgen._reset_ids() ids_cache = {} end

-- ---- the generator ---------------------------------------------------------------------------------------------
local function make_column(x, z)
    local p = mapgen.climate_at(x, z)
    local col = { height = mapgen.sea_level - 8, sea = mapgen.sea_level, fluid = mapgen.fluid, params = p }
    for _, s in ipairs(shapers_sorted()) do s.def.shape(col, p, x, z) end
    col.height = math.floor(col.height + 0.5)
    col.biome = mapgen.biome_for(p, col.height)
    return col
end

-- (forget the columns worked out so far: call it after changing shapers, parameters or biomes while a world is being made)
local ccache, ccount = {}, 0
function mapgen.reset_cache() ccache, ccount = {}, 0; stale = stale + 1 end

-- the column's description, cached for the chunk being made (decorations ask for neighbours' columns too)
function mapgen.column(x, z)
    local key = x * 65536 + z
    local c = ccache[key]
    if not c then
        if ccount > 40000 then ccache, ccount = {}, 0 end
        c = make_column(x, z); ccache[key] = c; ccount = ccount + 1
    end
    return c
end
function mapgen.surface_height(x, z) return mapgen.column(x, z).height end
function mapgen.get_biome(x, z) return mapgen.column(x, z).biome end

local function layers_of(biome)
    local d = biome and biomes.get(biome)
    local s = d and d.surface
    if not s then return { { "grass", 1 }, { "dirt", 3 } }, mapgen.stone end
    local out = {}
    if s[1] and type(s[1]) == "table" then
        for i, l in ipairs(s) do out[i] = { l.block or l[1], l.depth or l[2] or 1 } end
    else  -- { top = "grass", filler = "dirt", depth_top = 1, depth = 3 }
        out[1] = { s.top or "grass", s.depth_top or 1 }
        out[2] = { s.filler or "dirt", s.depth or 3 }
    end
    return out, s.stone or mapgen.stone
end

local function writer(chunk, x0, z0)
    local w = {}
    function w:set(x, y, z, name)
        local lx, lz = x - x0, z - z0
        if lx < 0 or lx > 15 or lz < 0 or lz > 15 or y < 1 or y > 255 then return false end
        chunk:set_block(lx, y, lz, block_id(name)); return true
    end
    function w:get(x, y, z)
        local lx, lz = x - x0, z - z0
        if lx < 0 or lx > 15 or lz < 0 or lz > 15 or y < 1 or y > 255 then return 0 end
        return chunk:get_block(lx, y, lz)
    end
    function w:set_if_air(x, y, z, name) if self:get(x, y, z) == 0 then return self:set(x, y, z, name) end return false end
    return w
end

local function matches_list(list, biome)
    if list == nil then return true end
    return biomes.matches(biome, list)
end

function mapgen.generate(chunk, chunk_x, chunk_z)
    local x0, z0 = chunk_x * 16, chunk_z * 16
    local bottom = mapgen.bottom_block and block_id(mapgen.bottom_block) or 0
    for lx = 0, 15 do
        for lz = 0, 15 do
            local col = mapgen.column(x0 + lx, z0 + lz)
            local layers, stone = layers_of(col.biome)
            local stone_id = block_id(stone)
            local top = col.height
            -- layers from the top down: each takes `depth` blocks, then the stone
            local y, li = top, 1
            local remaining = layers[1] and layers[1][2] or 0
            local fluid = block_id(col.fluid)
            while y >= 1 do
                local id
                if y == 1 and bottom ~= 0 then id = bottom
                elseif layers[li] then
                    id = block_id(layers[li][1])
                    remaining = remaining - 1
                    if remaining <= 0 then li = li + 1; remaining = layers[li] and layers[li][2] or 0 end
                else id = stone_id end
                chunk:set_block(lx, y, lz, id)
                y = y - 1
            end
            if col.sea and top < col.sea and fluid ~= 0 then
                for fy = top + 1, col.sea do chunk:set_block(lx, fy, lz, fluid) end
            end
        end
    end
    -- 3D shapes
    local dens = {}
    for _, id in ipairs(Densities.list()) do dens[#dens + 1] = Densities.get(id) end
    if #dens > 0 then
        table.sort(dens, function(a, b) return (a.order or 0) < (b.order or 0) end)
        for _, d in ipairs(dens) do
            local add = d.mode ~= "carve"
            local y1, y2 = math.max(2, d.y[1]), math.min(255, d.y[2])
            for lx = 0, 15 do for lz = 0, 15 do
                local wx, wz = x0 + lx, z0 + lz
                local col = mapgen.column(wx, wz)
                local layers, stone = layers_of(col.biome)
                local stone_id = block_id(stone)
                local placed_top
                for y = y1, y2 do
                    if d.fn(wx, y, wz, col, col.params) > 0 then
                        if add then if chunk:get_block(lx, y, lz) == 0 or y > col.height then chunk:set_block(lx, y, lz, stone_id) end
                        else chunk:set_block(lx, y, lz, 0) end
                    end
                end
                if add then   -- skin: surface layers where the shape meets air
                    for y = y2, y1, -1 do
                        if chunk:get_block(lx, y, lz) == stone_id and (y == 255 or chunk:get_block(lx, y + 1, lz) == 0) then
                            local yy = y
                            for _, l in ipairs(layers) do
                                for _ = 1, l[2] do
                                    if yy >= y1 and chunk:get_block(lx, yy, lz) == stone_id then chunk:set_block(lx, yy, lz, block_id(l[1])) end
                                    yy = yy - 1
                                end
                            end
                        end
                    end
                end
            end end
        end
    end
    -- decorations
    local w = writer(chunk, x0, z0)
    local list = {}
    for _, id in ipairs(Decos.list()) do list[#list + 1] = { id = id, def = Decos.get(id) } end
    table.sort(list, function(a, b) return (a.def.order or 0) < (b.def.order or 0) or ((a.def.order or 0) == (b.def.order or 0) and a.id < b.id) end)
    for _, e in ipairs(list) do
        local d = e.def
        local r = d.radius or 6
        local salt = d.salt or name_hash(e.id)
        for wx = x0 - r, x0 + 15 + r do
            for wz = z0 - r, z0 + 15 + r do
                if noise.hash(wx, salt, wz, seed) < (d.density or 0.01) then
                    local col = mapgen.column(wx, wz)
                    local gy = col.height
                    local ok = matches_list(d.biomes, col.biome) and gy >= (col.sea or 0) + (d.above_sea or 0)
                    if ok and d.y then ok = gy >= d.y[1] and gy <= d.y[2] end
                    if ok and d.place_on then
                        ok = false
                        local layers = layers_of(col.biome)
                        local topname = layers[1] and layers[1][1]
                        for _, n in ipairs(d.place_on) do if n == topname then ok = true; break end end
                    end
                    if ok then
                        local rng = { x = wx, z = wz, salt = salt }
                        function rng.random() rng.n = (rng.n or 0) + 1; return noise.hash(wx, rng.n, wz, seed + salt) end
                        if d.place then d.place(w, wx, gy + 1, wz, rng)
                        elseif d.structure and structures then
                            local rot = d.rotate and math.floor(rng.random() * 4) or 0
                            structures.place(d.structure, wx, gy + (d.offset_y or 1), wz, { rotation = rot, set = function(x, y, z, name) w:set(x, y, z, name) end })
                        end
                    end
                end
            end
        end
    end
    if structures and structures.generate then
        structures.generate(chunk, chunk_x, chunk_z, { seed = seed, height = mapgen.surface_height, biome = mapgen.get_biome })
    end
end

-- ---- the usual numbers ---------------------------------------------------------------------------------------------
-- mapgen.defaults(): temperature, humidity, continentalness, erosion, weirdness as 2D noises, and a base terrain shaper that
-- builds land from continentalness (sea .. inland) and roughness from erosion. A game that wants something else skips this and
-- registers its own - or registers it and changes bits with mapgen.override_*.
function mapgen.defaults()
    if mapgen._defaults then return end
    mapgen._defaults = true
    for _, spec in ipairs({
        { "temperature", 900, 4 }, { "humidity", 800, 4 }, { "continentalness", 1200, 5 },
        { "erosion", 700, 4 }, { "weirdness", 500, 3 },
    }) do
        mapgen.register_noise("mapgen:" .. spec[1], { scale = spec[2], octaves = spec[3], persistence = 0.5 })
        mapgen.register_parameter("mapgen:" .. spec[1], { noise = "mapgen:" .. spec[1], order = -10 })
    end
    mapgen.register_shaper("mapgen:base", { order = -100, shape = function(col, p)
        local c = p.continentalness or 0
        local e = p.erosion or 0
        local base = mapgen.spline({ { -1, mapgen.sea_level - 40 }, { -0.35, mapgen.sea_level - 10 }, { -0.1, mapgen.sea_level }, { 0.1, mapgen.sea_level + 4 }, { 0.5, mapgen.sea_level + 18 }, { 1, mapgen.sea_level + 40 } })(c)
        local rough = mapgen.spline({ { -1, 1.8 }, { 0, 1 }, { 1, 0.35 } })(e)
        col.height = col.sea + (base - mapgen.sea_level) * rough
        col.peaks = rough
    end })
end

mapgen.Noises, mapgen.Params, mapgen.Shapers, mapgen.Decorations, mapgen.Densities = Noises, Params, Shapers, Decos, Densities
return mapgen
