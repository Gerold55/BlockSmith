-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- mapgen.lua - Craft & Ruin's terrain
--
-- Layered like the biome generators of the big block games: a handful of smooth noise fields
-- (continentalness: sea or land, erosion: flat, hilly or mountainous, peaks, temperature,
-- humidity, rivers) are worked out every 4 blocks and blended. Continentalness goes through a
-- height curve (deep ocean floor -> shelf -> coast -> inland), erosion decides how rugged the
-- land is, and the climate picks the biome.
--
--   Oceans (deep, cold, frozen, warm), rivers, beaches and stony shores; plains, forests, birch
--   forests, dark forests and flower forests; hills, windswept hills, meadows and snowy groves on
--   the mountain slopes, and tall mountains with stone faces and snowy peaks; taiga and snowy
--   plains; savannas, deserts, badlands with banded terracotta mesas, jungles and swamps; and the
--   basalt hills, the remains of an old volcano with a lava lake in its crater.
--
-- Everything that grows is placed from the position in the world, never from the chunk being
-- made: a tree standing on a chunk border is built whole by both chunks, so there are no bare
-- seams along chunk edges, and no tree is ever cut in half. Underground, patches of dirt, gravel
-- and andesite are mixed into the stone the same way. Caves are carved by the engine afterwards
-- (CaveGenerator.cpp), with the same world seed.
--
-- For other mods:
--   get_biome(x, z)                 -> "plains", "forest", "birch_forest", "dark_forest",
--                                      "flower_forest", "taiga", "snowy_plains", "snowy_taiga",
--                                      "windswept_hills", "meadow", "snowy_grove", "mountains",
--                                      "savanna", "desert", "badlands", "jungle", "swamp",
--                                      "basalt_hills", "beach", "river", "frozen_river", "ocean",
--                                      "deep_ocean", "cold_ocean", "warm_ocean", "frozen_ocean"
--   get_biome_parameters(x, z)      -> continentalness, temperature, humidity, river (as before)
--   get_surface_height(x, z)        -> the y of the top block (sea level is 62)
--   find_volcano(x, z)              -> the nearest volcano's x, z, rim y and radius (or nil)

local world_seed = 1337

-- Which version of the terrain this makes. Raise it when saved, unedited chunks should be
-- regenerated; leave it unchanged for updates intended to affect only newly generated chunks.
-- Chunks anyone built in are always kept as they are.
--   1: the first biome generator        2: terrain shaped every 4 blocks and blended (smoother)
--   3: flowers in patches (far fewer)
--   4: height curve, more biomes, trees and plants placed across chunk borders, underground patches
terrain_version = 4

local SEA = 62
local floor, abs, min, max, sin, sqrt = math.floor, math.abs, math.min, math.max, math.sin, math.sqrt
local cos = math.cos

engine.set_sun_texture("cw_sun.png")

local volcano_cache = {}          -- (where the volcanoes are depends on the seed)
local grid_cache, grid_cached = {}, 0   -- the terrain's shape every 4 blocks (see grid_point)

-- ---------------------------------------------------------------------------
-- Settings. terrain.configure{ ... } (call it from a mod, before the world is generated) changes how the whole world
-- is made; every generator thread runs the same mods, so they all agree. A chunk that is already built stays as it was.
--   sea_level 62          the height of the water surface
--   land_level 0          where the land's height curve sits (its coast, the old "62"). 0 = follow sea_level (the land
--                         moves with the sea); a number = the land stays put and sea_level only floods or exposes it
--   ocean_depth 1         scales how far the sea floor lies below the coast: 2 = twice as deep. Land is not touched,
--                         so deep oceans need no tall mountains
--   land_height 1         scales the broad rise of the land above the coast (plains to inland highlands)
--   mountain_height 1     scales the hills and mountains on top of that (0.5 = half as tall)
--   climate_scale 1       bigger = larger climate zones (temperature, humidity);  climate_spread 1.6 = how extreme they get
--   continent_scale 1     bigger = larger oceans and continents;  erosion_scale 1 = bigger mountain / hill regions
--   river_width 0.07      0 = no rivers
--   volcano_chance 0.5    per 640-block cell;  volcano_cell 640;  0 = no volcanoes
--   border_dither 0       0..1: ragged biome borders (that share of border columns borrows the neighbour's ground)
--   border_blend 0        0..1: a gradual blend: the nearer a column is to another biome (on land), the likelier its ground
--                         (grass / sand / stone / ...) is that biome's, in soft clumps - no hard line between biomes
--   border_width 6        how many blocks wide that blend is (2..16)
-- ---------------------------------------------------------------------------
terrain = terrain or {}
local DEFAULT_SEA = 62
local CFG = { sea_level = 62, land_level = 0, ocean_depth = 1, land_height = 1, mountain_height = 1, climate_scale = 1, climate_spread = 1.6, continent_scale = 1, erosion_scale = 1,
              river_width = 0.07, volcano_chance = 0.5, volcano_cell = 640, border_dither = 0,
              border_blend = 0, border_width = 6 }
terrain.config = CFG
terrain.SEA = SEA
function terrain.configure(t)
    for k, v in pairs(t or {}) do
        if CFG[k] == nil then error("terrain.configure: unknown setting '" .. tostring(k) .. "'", 2) end
        if type(v) ~= "number" or v ~= v then error("terrain.configure: " .. k .. " must be a number", 2) end
        CFG[k] = v
    end
    if CFG.sea_level < 8 or CFG.sea_level > 200 then error("terrain.configure: sea_level must be 8 to 200", 2) end
    if CFG.land_level ~= 0 and (CFG.land_level < 8 or CFG.land_level > 200) then error("terrain.configure: land_level must be 0 (follow the sea) or 8 to 200", 2) end
    for _, k in ipairs({ "ocean_depth", "land_height", "mountain_height" }) do
        if CFG[k] < 0 then error("terrain.configure: " .. k .. " must not be negative", 2) end
    end
    if CFG.border_blend < 0 or CFG.border_blend > 1 then error("terrain.configure: border_blend must be 0 to 1", 2) end
    if CFG.border_width < 2 or CFG.border_width > 16 then error("terrain.configure: border_width must be 2 to 16", 2) end
    if CFG.volcano_cell < 200 then error("terrain.configure: volcano_cell must be at least 200", 2) end
    for _, k in ipairs({ "climate_scale", "continent_scale", "erosion_scale" }) do
        if CFG[k] <= 0 then error("terrain.configure: " .. k .. " must be above 0", 2) end
    end
    SEA = floor(CFG.sea_level)
    terrain.SEA = SEA
    volcano_cache = {}
    grid_cache, grid_cached = {}, 0
end

-- Called before any generate_chunk, and again whenever another world is opened in the same
-- game session: everything worked out for the last seed is forgotten, or the new world
-- would get the old one's volcanoes (and chunks from different generator threads wouldn't match)
function get_world_seed() return world_seed end

function set_world_seed(seed)
    if seed and seed ~= world_seed then
        world_seed = seed
        volcano_cache = {}
        grid_cache, grid_cached = {}, 0
    end
end

-- ---------------------------------------------------------------------------
-- Noise
-- ---------------------------------------------------------------------------

-- Seeded coordinate hash used by smooth noise and discrete placement.
function get_rand(x, z, seed_offset)
    local val = sin((x + world_seed * 0.1) * 12.9898 + (z + world_seed * 0.1) * 78.233 + seed_offset) * 43758.5453
    return val - floor(val)
end

-- Mix coordinates nonlinearly before thresholding, or placement forms diagonal bands.
function hash_rand(x, z, salt)
    local salt_offset = floor(salt * 100 + 0.5) * 0.618033988749895
    return get_rand(floor(x), floor(z), salt_offset)
end

local function fade(t) return t * t * t * (t * (t * 6.0 - 15.0) + 10.0) end
local function lerp(t, a, b) return a + t * (b - a) end
local function clamp01(v) return v < 0 and 0 or (v > 1 and 1 or v) end
local function smoothstep(e0, e1, x)
    local t = clamp01((x - e0) / (e1 - e0))
    return t * t * (3 - 2 * t)
end

local function smooth_noise2d(x, z, seed_offset)
    local X, Z = floor(x), floor(z)
    local u, v = fade(x - X), fade(z - Z)
    local n00 = get_rand(X, Z, seed_offset)
    local n10 = get_rand(X + 1, Z, seed_offset)
    local n01 = get_rand(X, Z + 1, seed_offset)
    local n11 = get_rand(X + 1, Z + 1, seed_offset)
    return lerp(v, lerp(u, n00, n10), lerp(u, n01, n11))
end

local function octave_noise2d(x, z, octaves, persistence, scale, seed_offset)
    local total, frequency, amplitude, maxValue = 0, scale, 1, 0
    for i = 1, octaves do
        total = total + smooth_noise2d(x * frequency, z * frequency, seed_offset + i * 1.5) * amplitude
        maxValue = maxValue + amplitude
        amplitude = amplitude * persistence
        frequency = frequency * 2
    end
    return total / (maxValue > 0 and maxValue or 1)
end

-- A curve through points { x, y }, eased between them
local function curve(points, x)
    if x <= points[1][1] then return points[1][2] end
    for i = 2, #points do
        local a, b = points[i - 1], points[i]
        if x <= b[1] then
            local t = (x - a[1]) / (b[1] - a[1])
            t = t * t * (3 - 2 * t)
            return a[2] + (b[2] - a[2]) * t
        end
    end
    return points[#points][2]
end

-- ---------------------------------------------------------------------------
-- The shape of the land
-- ---------------------------------------------------------------------------

-- (kept for other mods: fog and weather use it)
function get_biome_parameters(world_x, world_z)
    local wx = world_x + (world_seed % 1000)
    local wz = world_z + (world_seed % 1000)
    local continentalness = octave_noise2d(wx, wz, 3, 0.5, 0.0011 * CFG.continent_scale, 1.0) * 2.0 - 1.0
    local temperature     = octave_noise2d(wx, wz, 3, 0.5, 0.0017 * CFG.climate_scale, 2.0)
    local humidity        = octave_noise2d(wx, wz, 3, 0.5, 0.0017 * CFG.climate_scale, 4.0)
    local river           = abs(octave_noise2d(wx, wz, 2, 0.5, 0.0055, 3.0) * 2.0 - 1.0)
    return continentalness, temperature, humidity, river
end

-- Continentalness -> the height of the ground before anything else is added: a deep ocean
-- floor, a continental shelf that rises towards the coast, a low coastal strip, then inland
-- ground that climbs slowly.
local BASE_HEIGHT = {
    { -1.00, 18 }, { -0.60, 24 }, { -0.42, 34 }, { -0.28, 49 }, { -0.18, 57 }, { -0.10, 61 },
    { -0.03, 63.5 }, { 0.06, 65 }, { 0.25, 69 }, { 0.55, 75 }, { 1.00, 82 },
}

-- ---------------------------------------------------------------------------
-- The terrain's shape is worked out every 4 blocks and blended in between: slopes come out smooth
-- and even instead of every column making its own small bumps - and it's much less work.
-- The sharp things are made per column, after blending: river banks, coasts, the mesas'
-- stepped cliffs (and the volcanoes, in column()).
-- ---------------------------------------------------------------------------
local GRID = 4
terrain = terrain or {}
terrain.volcanoes = true          -- false: none in this world
-- terrain.set_base_height({ {continentalness, height}, ... }): the ground's height before anything else is added
function terrain.set_base_height(points) BASE_HEIGHT = points; terrain.base_height_version = (terrain.base_height_version or 0) + 1 end

-- Everything the shape needs, at one grid point
local function grid_point(gx, gz)
    local key = gx * 1000003 + gz
    local g = grid_cache[key]
    if g then return g end
    local world_x, world_z = gx * GRID, gz * GRID
    local c, temp, hum, river = get_biome_parameters(world_x, world_z)
    -- the noise stays near the middle; spread it out so hot, cold, dry and wet places all happen
    temp = clamp01((temp - 0.5) * CFG.climate_spread + 0.5)
    hum = clamp01((hum - 0.5) * CFG.climate_spread + 0.5)
    local wx = world_x + (world_seed % 1000)
    local wz = world_z + (world_seed % 1000)

    -- erosion: low = mountains, middle = hills, high = flat
    local erosion = octave_noise2d(wx, wz, 2, 0.5, 0.0024 * CFG.erosion_scale, 7.0)
    local inland = smoothstep(-0.12, 0.10, c)                 -- 0 at sea, 1 well inland
    local mountain = smoothstep(0.42, 0.30, erosion) * inland
    local hills = smoothstep(0.55, 0.40, erosion) * inland     -- (a wide band: hills rise gently out of the flats)

    -- warm and dry, with its own noise: the badlands' mesas
    local bad = smoothstep(0.62, 0.70, temp) * smoothstep(0.40, 0.32, hum)
              * smoothstep(0.46, 0.54, octave_noise2d(wx, wz, 2, 0.5, 0.004, 11.0)) * inland
    -- warm, wet and low: swamps
    local swamp = smoothstep(0.62, 0.72, hum) * smoothstep(0.36, 0.44, temp) * smoothstep(0.64, 0.56, temp)
                * (1 - mountain) * (1 - hills * 0.7)

    -- the land itself: the height curve, gentle rolls, a little detail. Flatter near the coast
    -- and out at sea, livelier inland.
    -- below the coast the ocean_depth scale applies, above it land_height; the whole curve sits at land_level
    -- (the sea by default), so the water surface and the shape of the land are two separate things
    local rel = curve(BASE_HEIGHT, c) - DEFAULT_SEA
    rel = rel * (rel < 0 and CFG.ocean_depth or CFG.land_height)
    local height = (CFG.land_level ~= 0 and floor(CFG.land_level) or SEA) + rel
    local rolling = 3 + inland * 4
    height = height + (octave_noise2d(wx, wz, 4, 0.5, 0.008, 5.0) * 2.0 - 1.0) * rolling
                    + (octave_noise2d(wx, wz, 2, 0.5, 0.03, 6.0) * 2.0 - 1.0) * (0.5 + inland * 0.9)

    if hills > 0 then
        height = height + CFG.mountain_height * hills * (8 + (octave_noise2d(wx, wz, 3, 0.5, 0.011, 8.0) * 2.0 - 1.0) * 13.0)
    end
    local peaks = 0
    if mountain > 0 then
        -- ridged noise: sharp crests and valleys between them; a second, slower field raises some
        -- ranges into jagged peaks and leaves others as broad, lower massifs
        local ridge = 1 - abs(octave_noise2d(wx, wz, 4, 0.5, 0.0055, 9.0) * 2.0 - 1.0)
        local crag = (octave_noise2d(wx, wz, 2, 0.5, 0.07, 10.0) * 2.0 - 1.0) * 3.0
        peaks = smoothstep(0.35, 0.65, octave_noise2d(wx, wz, 2, 0.5, 0.0038, 13.0))
        height = height + CFG.mountain_height * mountain * (16 + ridge * ridge * (50 + peaks * 70) + crag * (1 + peaks))
    end
    local plateau = 0
    if bad > 0 then plateau = smoothstep(0.42, 0.58, octave_noise2d(wx, wz, 3, 0.5, 0.011, 12.0)) end

    g = { c = c, temp = temp, hum = hum, river = river, inland = inland, mountain = mountain,
          hills = hills, bad = bad, swamp = swamp, height = height, plateau = plateau, peaks = peaks }
    if grid_cached > 60000 then grid_cache, grid_cached = {}, 0 end   -- (keeps the memory small)
    grid_cache[key] = g
    grid_cached = grid_cached + 1
    return g
end

local SHAPE_FIELDS = { "c", "temp", "hum", "river", "inland", "mountain", "hills", "bad", "swamp", "height", "plateau", "peaks" }

-- Everything about one column: its height and what decides its biome
local function base_column(world_x, world_z)
    -- blend the four grid points around this column
    local gx, gz = floor(world_x / GRID), floor(world_z / GRID)
    local fx, fz = (world_x - gx * GRID) / GRID, (world_z - gz * GRID) / GRID
    local g00, g10 = grid_point(gx, gz), grid_point(gx + 1, gz)
    local g01, g11 = grid_point(gx, gz + 1), grid_point(gx + 1, gz + 1)
    local v = {}
    for _, k in ipairs(SHAPE_FIELDS) do
        v[k] = lerp(fz, lerp(fx, g00[k], g10[k]), lerp(fx, g01[k], g11[k]))
    end
    local c, temp, hum, river = v.c, v.temp, v.hum, v.river
    local inland, mountain, hills, bad, swamp = v.inland, v.mountain, v.hills, v.bad, v.swamp
    local height = v.height

    if bad > 0 then
        -- mesas: flat-topped plateaus with steep, stepped sides, standing up out of the flats
        local raised = SEA + 4 + v.plateau * 42 + (height - SEA) * 0.3
        local step = 6
        local t = raised / step
        local terraced = (floor(t) + smoothstep(0.86, 1.0, t - floor(t))) * step
        height = lerp(bad, height, terraced)
    end
    if swamp > 0 then
        -- Marshland: grassy ground flush with the water, broken up by lots of small, shallow ponds with
        -- sharp edges (mostly 1 block deep, a few 2) and the odd hummock: land and water mixed at a small scale.
        local n = octave_noise2d(world_x, world_z, 3, 0.55, 0.055, 61.0)
        local pool = smoothstep(0.50, 0.535, n)
        local bumps = (octave_noise2d(world_x, world_z, 2, 0.5, 0.12, 62.0) - 0.5) * 1.6
        local ground = SEA + 0.45 + (height - SEA) * 0.12 + bumps
        local bed = SEA - 1.3 - ((n > 0.67) and 1.0 or 0.0)
        height = lerp(swamp, height, lerp(pool, ground, bed))
    end

    -- Rivers (not up through the mountains: those keep their ridges). They cut a valley into
    -- the land around them, so banks slope down to the water instead of ending in a wall.
    local is_river = false
    if c > -0.08 and river < CFG.river_width and mountain < 0.6 and bad < 0.5 then
        local f = (CFG.river_width - river) / CFG.river_width                       -- 0 at the valley's edge, 1 in its middle
        local bank = lerp(smoothstep(0, 0.6, f), height, min(height, SEA + 1))
        local bed = SEA - 1 - clamp01((f - 0.35) / 0.65) * 3
        height = (f > 0.35) and lerp(clamp01((f - 0.35) / 0.3), bank, bed) or bank
        if height < SEA - 3 then height = SEA - 3 end
        is_river = height < SEA
    end

    local y = min(floor(height), 240)
    -- higher is colder (snow on the peaks)
    local t_eff = temp - max(0, y - (SEA + 26)) * 0.0045   -- (the snow line is 26 above the sea)
    return {
        y = y, c = c, temp = temp, t_eff = t_eff, hum = hum, mountain = mountain, hills = hills,
        bad = bad, swamp = swamp, river = is_river, inland = inland, peaks = v.peaks,
        volcanic = 0, vd = 99, lava_to = nil, height = height,
    }
end

-- ---------------------------------------------------------------------------
-- Volcanoes: what's left of them, the basalt hills. One may stand in each 640 x 640 area, on
-- low inland ground. A steep cone whose top was blown off - a broken, jagged rim around a
-- crater with a lava pool, the rim broken open on one side where a lava river pours out and
-- runs down the slope, spreading at the foot. Around it, the basalt hills.
-- ---------------------------------------------------------------------------
local function volcano_of(ci, cj)
    local key = ci * 100003 + cj
    local v = volcano_cache[key]
    if v ~= nil then return v or nil end
    v = false
    if hash_rand(ci, cj, 50.1) < CFG.volcano_chance then
        local cx = floor(ci * CFG.volcano_cell + 120 + hash_rand(ci, cj, 50.3) * (CFG.volcano_cell - 240))
        local cz = floor(cj * CFG.volcano_cell + 120 + hash_rand(ci, cj, 50.7) * (CFG.volcano_cell - 240))
        local b = base_column(cx, cz)
        local ok = b.c > 0.0 and b.mountain < 0.1 and b.bad < 0.1 and b.swamp < 0.3 and not b.river
                   and b.y >= SEA + 2 and b.y <= SEA + 30
        -- clear ground all round its foot: no mesas, mountains or sea right next to it
        if ok then
            for k = 0, 7 do
                local a = k * math.pi / 4
                local n = base_column(floor(cx + math.cos(a) * 90), floor(cz + math.sin(a) * 90))
                if n.bad > 0.1 or n.mountain > 0.15 or n.y < SEA then ok = false; break end
            end
        end
        if ok then
            local ang = hash_rand(ci, cj, 51.1) * math.pi * 2
            local R = 34 + floor(hash_rand(ci, cj, 51.5) * 14)            -- the cone's radius at its foot (a real mountain: 34 to 47 blocks)
            local H = 52 + floor(hash_rand(ci, cj, 51.9) * 20)            -- ...and how high it would have been
            local rc = R * 0.32                                            -- the crater
            local cap = floor(H * (1 - rc / R) ^ 0.8)                      -- where the top was blown off
            v = { x = cx, z = cz, R = R, H = H, rc = rc, base = b.y, cap = cap,
                  dx = math.cos(ang), dz = math.sin(ang),                  -- which way the lava river runs
                  lava = b.y + cap - 7 }                                   -- the crater's lava pool: only a small lake in the middle of the bowl
        end
    end
    volcano_cache[key] = v
    return v or nil
end

-- The nearest volcano close enough to shape this column, and how far it is (in its radii)
local function near_volcano(x, z)
    if terrain and terrain.volcanoes == false then return nil end
    local ci, cj = floor(x / CFG.volcano_cell), floor(z / CFG.volcano_cell)
    local best, bestd
    for i = ci - 1, ci + 1 do
        for j = cj - 1, cj + 1 do
            local v = volcano_of(i, j)
            if v then
                local d = sqrt((x - v.x) ^ 2 + (z - v.z) ^ 2) / v.R
                if d < 1.7 and (not bestd or d < bestd) then best, bestd = v, d end
            end
        end
    end
    return best, bestd
end

-- terrain.volcano_far(x, z [, max]) -> how far the nearest volcano is, in its radii, or nil if none is within `max` (default 3).
-- Unlike the column's `vd` (only set within 1.7 radii, where the volcano shapes the land) this reaches further out, so a biome can
-- ring a volcano: the saltpeter and sulfur flats use it. Cheap: it only looks at the volcano cells next to this one.
function terrain.volcano_far(x, z, max)
    if terrain.volcanoes == false then return nil end
    max = max or 3
    local ci, cj = floor(x / CFG.volcano_cell), floor(z / CFG.volcano_cell)
    local bestd
    for i = ci - 1, ci + 1 do
        for j = cj - 1, cj + 1 do
            local v = volcano_of(i, j)
            if v then
                local d = sqrt((x - v.x) ^ 2 + (z - v.z) ^ 2) / v.R
                if d < max and (not bestd or d < bestd) then bestd = d end
            end
        end
    end
    return bestd
end

-- find_volcano(x, z) -> the nearest volcano's centre x, z, the y of its rim and its radius, or
-- nil if there's none within about 1000 blocks (for mods: structures, quests, maps...)
function find_volcano(x, z)
    local ci, cj = floor(x / CFG.volcano_cell), floor(z / CFG.volcano_cell)
    local best, bestd
    for i = ci - 2, ci + 2 do
        for j = cj - 2, cj + 2 do
            local v = volcano_of(i, j)
            if v then
                local d = (x - v.x) ^ 2 + (z - v.z) ^ 2
                if not bestd or d < bestd then best, bestd = v, d end
            end
        end
    end
    if not best then return nil end
    return best.x, best.z, best.base + best.cap, best.R
end

local function column_raw(x, z)
    local col = base_column(x, z)
    local v, d = near_volcano(x, z)
    if not v then return col end
    -- the ground around it rises to meet the volcano (its own hills fade out)
    local around = smoothstep(1.7, 1.0, d)
    local h = lerp(around, col.height, v.base + (col.height - v.base) * 0.35)
    -- the cone: steep sides, a low apron at the foot
    local cone = 0
    if d < 1 then cone = v.H * (1 - d) ^ 0.8 end
    if d < 1.45 then cone = cone + 3 * smoothstep(1.45, 0.9, d) end
    -- the top blown off: cut flat at `cap`, broken up into jagged columns along the rim
    local rough = hash_rand(x, z, 52.3)
    local cap = v.cap + ((rough < 0.3) and floor(hash_rand(x, z, 52.7) * 5) or 0)
    local r = d * v.R
    if cone > cap then cone = cap end
    if cone > 4 then                                               -- jagged, broken ridges (the peaks are never smooth)
        local ridge = octave_noise2d(x, z, 3, 0.55, 0.09, 56.7)
        cone = cone + (ridge - 0.5) * 9 * smoothstep(0.0, 0.5, 1 - d)
    end
    h = h + cone
    if r < v.rc then                                               -- the crater: a bowl inside the rim
        h = v.base + v.cap - 9 * (1 - (r / v.rc) ^ 2) - 1
    end
    -- the lava streams: three thin ones run from the crater out through gaps in the rim and down the slopes, winding a little
    local px, pz = x - v.x, z - v.z
    local lava_to, flow = nil, false
    if r < v.rc then
        if h < v.lava then lava_to = v.lava end                     -- the pool in the crater
    else
        local base_ang = (math.atan2 or math.atan)(v.dz, v.dx)
        for k = 0, 2 do
            local a = base_ang + k * 2.1 + (hash_rand(v.x, v.z, 54.1 + k) - 0.5) * 0.6
            local dx, dz = math.cos(a), math.sin(a)
            local along = px * dx + pz * dz
            local across = px * dz - pz * dx + sin(along * 0.11 + k * 1.7) * 3.0
            local width = 1.0 + hash_rand(v.x, v.z, 53.1 + k) * 0.7
            local len = v.R * (0.75 + 0.45 * hash_rand(v.x, v.z, 55.3 + k))
            if along > 0 and along < len and abs(across) < width then
                local bed = floor(h) - 2
                if r < v.rc + 3 then bed = min(bed, v.lava - 1) end       -- the gap in the rim
                h = bed
                lava_to = bed + 1
                flow = true
                break
            end
        end
    end
    col.height = h
    col.y = min(floor(h), 240)
    col.volcanic = 1
    col.vd = d
    col.flow = flow
    if lava_to and lava_to > col.y then col.lava_to = lava_to end
    -- no rivers or swamps through a volcano
    col.river = false
    col.swamp = 0
    return col
end

-- SHAPERS: after the land is worked out (and the volcanoes raised) every registered shaper may reshape the
-- column: terrain.register_shaper("flatten_spawn", { order = 10, fn = function(col, x, z) ... end });
-- terrain.set_height(col, h) changes the height the right way (surface y and the cold of altitude follow).
terrain = terrain or {}
local SHAPERS, shapers_dirty = {}, false
function terrain.register_shaper(id, def)
    for i = #SHAPERS, 1, -1 do if SHAPERS[i].id == id then table.remove(SHAPERS, i) end end
    SHAPERS[#SHAPERS + 1] = { id = id, order = def.order or 100, fn = def.fn }
    shapers_dirty = true
end
function terrain.remove_shaper(id)
    for i = #SHAPERS, 1, -1 do if SHAPERS[i].id == id then table.remove(SHAPERS, i) end end
end
function terrain.set_height(col, h)
    col.height = h
    col.y = min(floor(h), 240)
    col.t_eff = col.temp - max(0, col.y - (SEA + 26)) * 0.0045
end
local function column(x, z)
    local col = column_raw(x, z)
    if #SHAPERS > 0 then
        if shapers_dirty then
            table.sort(SHAPERS, function(p, q) return p.order < q.order end)
            shapers_dirty = false
        end
        for i = 1, #SHAPERS do SHAPERS[i].fn(col, x, z) end
    end
    return col
end

function get_surface_height(x, z) return column(x, z).y end
-- (the old name)
function get_terrain_height(x, z) return column(x, z).y end

-- Which biome a column is
-- ---------------------------------------------------------------------------
-- Biomes are DATA. A biome is registered with terrain.register_biome(id, def); the map generator asks every
-- registered biome in turn (highest `priority` first, the newest first among equals) whether it
-- wants this column, and the first yes wins. Nothing below knows what a "desert" is.
--
--   def.when      function(col, x, z) -> bool, or a table of ranges on the column's fields:
--                 { temp = {0.6, 1}, hum = {0, 0.45}, y = {63, 255} }   (a field may also be a function)
--   def.priority  number (default 0); def.decor = { trees, cover, flowers, ... } (see BIOMES below)
--   def.surface   function(b, col, wx, wz, slope) -> top, under, depth   (optional; b = block ids)
--   def.bed       function(b, col, wx, wz, water_depth) -> top, under     (optional; under water)
--   def.grass_color / def.foliage_color = { r, g, b }; def.aurora = true (the aurora may show here)
--   hooks (all optional): def.on_ground(s) after the column is filled; def.on_lava_edge(s); def.plants(s, roll, on_ground)
--   -> true when it placed the plants itself; def.can_grow_tree(s, ok) -> bool
--
-- Column fields: y, height, temp, t_eff, hum, c (continentalness), mountain, hills, bad, swamp, river,
-- vd (distance to a volcano), plus anything added with terrain.register_field(name, fn(col, x, z)).
-- ---------------------------------------------------------------------------
terrain = terrain or {}
local BIOMES = {}
local max_trees_cache
local RULES, RULE_BY_ID, FIELDS, rules_dirty = {}, {}, {}, false
local rule_counter = 0

function terrain.register_field(name, fn) FIELDS[name] = fn end

local function compile_when(w)
    if type(w) == "function" then return w end
    if type(w) ~= "table" then return function() return true end end
    local list = {}
    for k, v in pairs(w) do list[#list + 1] = { k, v } end
    return function(col, x, z)
        for i = 1, #list do
            local key, want = list[i][1], list[i][2]
            local have = col[key]
            if have == nil and FIELDS[key] then have = FIELDS[key](col, x, z); col[key] = have end
            if type(want) == "function" then
                if not want(have, col, x, z) then return false end
            elseif type(want) == "table" then
                if type(have) ~= "number" or have < want[1] or have > want[2] then return false end
            elseif have ~= want then
                return false
            end
        end
        return true
    end
end

function terrain.register_biome(id, def)
    def = def or {}
    for i = #RULES, 1, -1 do if RULES[i].id == id then table.remove(RULES, i) end end
    rule_counter = rule_counter + 1
    local rule = { id = id, when = compile_when(def.when), priority = def.priority or 0, def = def, order = rule_counter }
    RULES[#RULES + 1] = rule
    RULE_BY_ID[id] = rule
    rules_dirty = true
    if def.decor then BIOMES[id] = def.decor; max_trees_cache = nil end
    if def.bed then
        local fn = def.bed
        terrain.register_bed("biome:" .. id, { priority = 100, when = function(biome) return biome == id end,
            fn = function(b, col, wx, wz, wdepth) return fn(b, col, wx, wz, wdepth) end })
    end
    return true
end

function terrain.unregister_biome(id)
    if terrain.unregister_bed then terrain.unregister_bed("biome:" .. id) end
    BIOMES[id] = nil; max_trees_cache = nil
    for i = #RULES, 1, -1 do if RULES[i].id == id then table.remove(RULES, i) end end
    RULE_BY_ID[id] = nil
    rules_dirty = true
end

function terrain.get_biome_def(id) return RULE_BY_ID[id] and RULE_BY_ID[id].def end
function terrain.list_biomes()
    local out = {}
    for _, r in ipairs(RULES) do out[#out + 1] = r.id end
    table.sort(out)
    return out
end

local function biome_of(col, x, z)
    if rules_dirty then
        table.sort(RULES, function(p, q)
            if p.priority ~= q.priority then return p.priority > q.priority end
            return p.order > q.order
        end)
        rules_dirty = false
    end
    for i = 1, #RULES do
        local r = RULES[i]
        if r.when(col, x, z) then return r.id end
    end
    return "plains"
end

function get_biome(x, z)
    return biome_of(column(x, z), x, z)
end

-- ---------------------------------------------------------------------------
-- Blocks (ids looked up once; a missing block falls back to a basic one)
-- ---------------------------------------------------------------------------
local B
local function ids()
    if B then return B end
    local function id(name, fallback)
        local v = engine.get_block_id(name) or 0
        if v == 0 and fallback then v = engine.get_block_id(fallback) or 0 end
        return v
    end
    B = {
        stone = id("stone"), bedrock = id("bedrock", "stone"), grass = id("grass"), dirt = id("dirt"),
        sand = id("sand"), gravel = id("gravel", "stone"), water = id("water"), clay = id("clay", "dirt"),
        snow = id("snow_block", "stone"), snowy_grass = id("snowy_grass", "grass"), ice = id("ice", "water"),
        red_sand = id("red_sand", "sand"), coarse = id("coarse_dirt", "dirt"), andesite = id("andesite", "stone"),
        dead_bush = id("dead_bush"), cactus = id("cactus"), short_grass = id("short_grass"),
        lily = id("lily_pad"), reed = id("reed"), reed_top = id("reed_top"),
        cattail = id("cattail"), cattail_top = id("cattail_top"),
        log_oak = id("log_oak"), leaves_oak = id("leaves_oak"), log_birch = id("log_birch", "log_oak"),
        leaves_birch = id("leaves_birch", "leaves_oak"), log_spruce = id("log_spruce", "log_oak"),
        leaves_spruce = id("leaves_spruce", "leaves_oak"), log_jungle = id("log_jungle", "log_oak"),
        leaves_jungle = id("leaves_jungle", "leaves_oak"), log_acacia = id("log_acacia", "log_oak"),
        leaves_acacia = id("leaves_acacia", "leaves_oak"), leaves_dark_oak = id("leaves_dark_oak", "leaves_oak"),
        leaves_mangrove = id("leaves_mangrove", "leaves_oak"), leaves_cherry = id("leaves_cherry", "leaves_oak"), leaves_balsa = id("leaves_balsa", "leaves_oak"),
        mushroom_red = id("mushroom_red"), mushroom_brown = id("mushroom_brown"),
        basalt = id("basalt", "stone"), obsidian = id("obsidian", "stone"), magma = id("magma_block", "stone"),
        ash = id("volcanic_ash", "gravel"), lava = id("lava", "magma_block"),
        -- the saltpeter and sulfur flats around the volcanoes (mods/brimstone); stone / coarse dirt if that mod is missing
        sulfur_crust = id("sulfur_crust", "coarse_dirt"), saltpeter_crust = id("saltpeter_crust", "coarse_dirt"),
        sulfur_ore = id("sulfur_ore", "stone"), saltpeter_ore = id("saltpeter_ore", "stone"),
        -- the plants mod: tall plants (a bottom and a top block), ferns, kelp and seagrass
        tall_grass = id("tall_grass"), tall_grass_top = id("tall_grass_top"),
        large_fern = id("large_fern"), large_fern_top = id("large_fern_top"), fern = id("fern"),
        rose_bush = id("rose_bush"), rose_bush_top = id("rose_bush_top"),
        peony = id("peony"), peony_top = id("peony_top"),
        lilac = id("lilac"), lilac_top = id("lilac_top"),
        sunflower = id("sunflower"), sunflower_top = id("sunflower_top"),
        kelp = id("kelp"), kelp_top = id("kelp_top"), seagrass = id("seagrass"),
        flowers = {}, terracotta = {},
    }
    -- what a tree may grow into: air, plants, other leaves
    B.soft = { [0] = true }
    for _, k in ipairs({ "short_grass", "tall_grass", "tall_grass_top", "large_fern", "large_fern_top", "fern",
                         "rose_bush", "rose_bush_top", "peony", "peony_top", "lilac", "lilac_top",
                         "sunflower", "sunflower_top", "dead_bush", "leaves_oak", "leaves_birch", "leaves_spruce", "leaves_jungle",
                         "leaves_acacia", "leaves_dark_oak", "leaves_mangrove", "leaves_cherry", "leaves_balsa", "mushroom_red", "mushroom_brown" }) do
        if B[k] ~= 0 then B.soft[B[k]] = true end
    end
    -- flowers, by how common they are (poppies and the yellow ones everywhere, tulips, bluets and
    -- the rest now and then); a name listed twice is twice as likely
    B.flower_by_name = {}
    for _, f in ipairs({ { "poppy", 4 }, { "flower_poppy", 4 }, { "flower_daisy", 4 }, { "flower_azure_bluet", 2 },
                         { "flower_tulip_red", 1 }, { "flower_tulip_pink", 1 }, { "flower_tulip_white", 1 },
                         { "flower_bluebell", 1 }, { "flower_allium", 0.5 }, { "dandelion", 4 },
                         { "cornflower", 1.5 }, { "lily_of_the_valley", 0.6 } }) do
        local v = engine.get_block_id(f[1]) or 0
        if v ~= 0 and not B.flower_by_name[f[1]] then
            B.flower_by_name[f[1]] = v
            B.flowers[#B.flowers + 1] = { id = v, weight = f[2] }
            B.soft[v] = true
        end
    end
    local total = 0
    for _, f in ipairs(B.flowers) do total = total + f.weight end
    B.flower_weight = total
    -- the badlands' bands, bottom to top, repeating
    for _, n in ipairs({ "terracotta", "terracotta_orange", "terracotta_orange", "terracotta_yellow",
                         "terracotta", "terracotta_white", "terracotta_light_gray", "terracotta_red",
                         "terracotta", "terracotta_brown", "terracotta_orange", "terracotta" }) do
        local v = engine.get_block_id(n) or 0
        B.terracotta[#B.terracotta + 1] = (v ~= 0) and v or B.red_sand
    end
    return B
end

-- ---------------------------------------------------------------------------
-- Trees. Built from where they stand in the WORLD: any chunk a tree reaches into builds its part
-- of it (generate_chunk below), so a tree on a border is whole and the same from both sides. The
-- x, z given here are relative to the chunk being made and may lie outside it (0..15): what
-- falls outside is skipped, and its own chunk builds it.
-- ---------------------------------------------------------------------------
local cur_x0, cur_z0 = 0, 0          -- the chunk being made: its world corner

local function inside(x, y, z) return x >= 0 and x <= 15 and z >= 0 and z <= 15 and y >= 1 and y <= 255 end

-- ---------------------------------------------------------------------------
-- Flowers grow in patches: each 16x16 area may have one patch (radius 2-4, bigger in flower
-- forests and meadows) of a single kind, thick in the middle and thinning out; outside the
-- patches, now and then a lone flower. Same answer from any chunk (it only depends on world x/z).
local FLOWER_CELL = 16
local function pick_flower(b, roll)
    local t = roll * b.flower_weight
    for _, f in ipairs(b.flowers) do
        t = t - f.weight
        if t < 0 then return f.id end
    end
    return b.flowers[#b.flowers].id
end

local function flower_at(wx, wz, def, b)
    if (def.flowers or 0) <= 0 or #b.flowers == 0 then return nil end
    local grow = def.big or 1
    local reach = floor(4 * grow + 0.999)
    local c0x, c1x = floor((wx - reach) / FLOWER_CELL), floor((wx + reach) / FLOWER_CELL)
    local c0z, c1z = floor((wz - reach) / FLOWER_CELL), floor((wz + reach) / FLOWER_CELL)
    for ci = c0x, c1x do
        for cj = c0z, c1z do
            if hash_rand(ci, cj, 61.1) < def.flowers then
                local px = ci * FLOWER_CELL + 4 + hash_rand(ci, cj, 61.3) * (FLOWER_CELL - 8)
                local pz = cj * FLOWER_CELL + 4 + hash_rand(ci, cj, 61.5) * (FLOWER_CELL - 8)
                local radius = (2 + hash_rand(ci, cj, 61.9) * 2) * grow
                local dx, dz = wx - px, wz - pz
                local d = sqrt(dx * dx + dz * dz)
                if d < radius and hash_rand(wx, wz, 62.3) < 0.45 * (1 - d / radius) + 0.08 then
                    if def.flower and b.flower_by_name[def.flower] then return b.flower_by_name[def.flower] end
                    return pick_flower(b, hash_rand(ci, cj, 61.7))
                end
            end
        end
    end
    if hash_rand(wx, wz, 62.9) < 0.0015 * def.flowers / 0.3 then   -- a lone one
        return pick_flower(b, hash_rand(wx, wz, 63.1))
    end
    return nil
end

-- Tall flowers (two blocks): patches of one kind, like the small flowers but sparser. `def.doubles`
-- is the list of kinds the biome has, `def.dpatch` the chance a 16x16 area has a patch.
local function double_at(wx, wz, def, b)
    if not def.doubles or (def.dpatch or 0) <= 0 then return nil end
    for ci = floor((wx - 5) / FLOWER_CELL), floor((wx + 5) / FLOWER_CELL) do
        for cj = floor((wz - 5) / FLOWER_CELL), floor((wz + 5) / FLOWER_CELL) do
            if hash_rand(ci, cj, 64.1) < def.dpatch then
                local px = ci * FLOWER_CELL + 4 + hash_rand(ci, cj, 64.3) * (FLOWER_CELL - 8)
                local pz = cj * FLOWER_CELL + 4 + hash_rand(ci, cj, 64.5) * (FLOWER_CELL - 8)
                local radius = 3 + hash_rand(ci, cj, 64.9) * 2.5
                local d = sqrt((wx - px) ^ 2 + (wz - pz) ^ 2)
                if d < radius and hash_rand(wx, wz, 65.3) < 0.28 * (1 - d / radius) + 0.05 then
                    local kind = def.doubles[1 + floor(hash_rand(ci, cj, 64.7) * #def.doubles)]
                    if b[kind] and b[kind] ~= 0 then return kind end
                end
            end
        end
    end
    return nil
end

-- ---------------------------------------------------------------------------
-- What grows where: trees per column, plants, and the surface
-- ---------------------------------------------------------------------------
local function max_bush()                 -- the highest bush chance of any biome
    local m = 0
    for _, d in pairs(BIOMES) do
        if d.bush and d.bush.chance > m then m = d.bush.chance end
    end
    return m
end
local function max_trees()                -- the highest `trees` of any biome: for a quick first check
    if not max_trees_cache then
        max_trees_cache = 0.065
        for _, d in pairs(BIOMES) do
            if (d.trees or 0) > max_trees_cache then max_trees_cache = d.trees end
        end
    end
    return max_trees_cache
end

local TREE_REACH = 6                 -- the widest a tree reaches from its trunk

local function band(b, y, wx, wz)
    -- the bands wave slightly up and down across the badlands
    local shift = floor(octave_noise2d(wx, wz, 1, 0.5, 0.02, 41.0) * 4)
    local n = #b.terracotta
    return b.terracotta[((y + shift) % n) + 1]
end


-- what a game's own biome / stage code needs from here
terrain.noise2d = octave_noise2d
terrain.rand = hash_rand
terrain.ids = ids
terrain.band = band
terrain.column = column
terrain.lerp, terrain.smoothstep = lerp, smoothstep

-- ---------------------------------------------------------------------------
-- The surface, the sea bed and the patches under the ground: all registered data, nothing named here
-- ---------------------------------------------------------------------------
local EMPTY = { trees = 0, cover = 0, flowers = 0 }
local function decor_of(biome) return BIOMES[biome] or EMPTY end

-- The surface of dry land: top block, the blocks under it, and how many there are.
-- A biome's def.surface(b, col, wx, wz, slope) returns any of the three (nil = grass, dirt, 3).
local function ground(b, biome, col, wx, wz, slope)
    local rule = RULE_BY_ID[biome]
    local t, u, d
    if rule and rule.def.surface then t, u, d = rule.def.surface(b, col, wx, wz, slope) end
    return t or b.grass, u or b.dirt, d or 3
end

-- What lies on the bed of a body of water: rules, highest priority first, the first that answers wins.
--   terrain.register_bed(id, { priority = 0, when = function(biome, col, water_depth) -> bool,
--                              fn = function(b, col, wx, wz, water_depth) -> top, under })
-- (a biome's own def.bed(b, col, wx, wz, water_depth) is a shortcut for the same thing)
local BEDS, beds_dirty, bed_counter = {}, false, 0
function terrain.register_bed(id, def)
    for i = #BEDS, 1, -1 do if BEDS[i].id == id then table.remove(BEDS, i) end end
    bed_counter = bed_counter + 1
    BEDS[#BEDS + 1] = { id = id, priority = def.priority or 0, when = def.when, fn = def.fn, order = bed_counter }
    beds_dirty = true
end
function terrain.unregister_bed(id)
    for i = #BEDS, 1, -1 do if BEDS[i].id == id then table.remove(BEDS, i) end end
end
local function water_bed(b, biome, col, wx, wz)
    if beds_dirty then
        table.sort(BEDS, function(p, q)
            if p.priority ~= q.priority then return p.priority > q.priority end
            return p.order > q.order
        end)
        beds_dirty = false
    end
    local wdepth = SEA - col.y
    for i = 1, #BEDS do
        local r = BEDS[i]
        if not r.when or r.when(biome, col, wdepth) then
            local t, u = r.fn(b, col, wx, wz, wdepth)
            if t then return t, u or t end
        end
    end
    return b.sand, b.sand
end

-- Underground: patches of dirt, gravel and andesite mixed into the stone. Each chunk is the
-- source of a few patches; a chunk builds the patches of itself and its eight neighbours that
-- reach into it, so a patch on a border is whole, and the same from both sides.
--   terrain.register_patch(id, { block = "dirt", count = 7, radius = 3.4, y = { 4, 120 }, replace = "stone" })
local PATCHES = {}
function terrain.register_patch(id, def)
    for i, p in ipairs(PATCHES) do
        if p.id == id then PATCHES[i] = { id = id, def = def }; return end
    end
    PATCHES[#PATCHES + 1] = { id = id, def = def }
end
function terrain.unregister_patch(id)
    for i = #PATCHES, 1, -1 do if PATCHES[i].id == id then table.remove(PATCHES, i) end end
end

-- ores are patches with ore-like defaults (shape = "blob" | "vein" | "scatter" | "sheet" | "river", see above):  terrain.register_ore("iron", { block = "iron_ore", count = 8, radius = 1.8, y = { 2, 60 } })
function terrain.register_ore(id, def)
    local d = {}
    for k, v in pairs(def) do d[k] = v end
    d.radius = d.radius or 1.8
    d.count = d.count or 6
    terrain.register_patch("ore:" .. id, d)
end
function terrain.unregister_ore(id) terrain.unregister_patch("ore:" .. id) end
-- terrain.list_ores() -> { { id = "iron", def = {...} }, ... }: what is registered (for a map, a guide, a prospecting item)
function terrain.list_ores()
    local out = {}
    for _, p in ipairs(PATCHES) do if p.id:sub(1, 4) == "ore:" then out[#out + 1] = { id = p.id:sub(5), def = p.def } end end
    return out
end

local function block_named(b, name)
    local v = b[name]
    if v == nil then v = engine.get_block_id(name) or 0 end
    return v
end

-- Shapes of a patch / ore (`shape = ...` in register_patch / register_ore):
--   "blob"     (default) an egg of `radius`, `count` of them per chunk
--   "vein"     a snaking tube: `length` (8, at most 14) long, `radius` (1.2) thick, in a random direction
--   "scatter"  `size` (6) single blocks scattered within `radius` (3) of a point
--   "sheet"    a flat disc of `radius`, `thickness` (1) thick: clay and gravel layers
--   "river"    a winding ribbon of material that runs on for hundreds of blocks (not per chunk, so `count` is ignored):
--              `width` (0.035: of the 0..1 noise; bigger = wider), `scale` (0.012: smaller = longer bends), `thickness` (3),
--              and the ribbon's height wanders between y[1] and y[2]
local function patch_shape_blob(put, px, py, pz, r)
    local ri = floor(r) + 1
    for dx = -ri, ri do for dz = -ri, ri do for dy = -ri, ri do
        -- an egg lying on its side: longer than it is tall
        if (dx * dx + dz * dz) / (r * r) + (dy * dy) / (r * r * 0.5) <= 1 then put(px + dx, py + dy, pz + dz) end
    end end end
end

local function patch_shape_vein(put, d, px, py, pz, h1, h2, h3)
    local len = min(14, (d.length or 8) * (0.6 + h3 * 0.8))
    local rad = d.radius or 1.2
    local a, pitch = h1 * 6.2831853, (h2 - 0.5) * 1.2
    local dx, dy, dz = cos(a) * cos(pitch), sin(pitch), sin(a) * cos(pitch)
    local t = 0
    while t <= len do
        -- the tube wanders a little as it goes
        local wob = sin(t * 0.9 + h1 * 10) * 0.8
        local cx, cy, cz = px + dx * t - dz * wob, py + dy * t + sin(t * 0.7 + h2 * 9) * 0.5, pz + dz * t + dx * wob
        local rr = rad * (0.75 + 0.25 * sin(t * 1.3 + h3 * 7))
        local ri = floor(rr) + 1
        for ox = -ri, ri do for oy = -ri, ri do for oz = -ri, ri do
            if ox * ox + oy * oy + oz * oz <= rr * rr + 0.3 then put(floor(cx + 0.5) + ox, floor(cy + 0.5) + oy, floor(cz + 0.5) + oz) end
        end end end
        t = t + 0.6
    end
end

local function patch_shape_scatter(put, d, px, py, pz, r, salt, sx, sz, k)
    for i = 1, d.size or 6 do
        local a = hash_rand(sx * 5 + i, sz * 3 + k, 81.1 + salt) * 6.2831853
        local dd = hash_rand(sx * 3 + k, sz * 5 + i, 81.3 + salt) * r
        local dy = (hash_rand(sx * 7 + i, sz * 7 + k, 81.5 + salt) - 0.5) * r * 1.2
        put(px + floor(cos(a) * dd + 0.5), py + floor(dy + 0.5), pz + floor(sin(a) * dd + 0.5))
    end
end

local function patch_shape_sheet(put, d, px, py, pz, r)
    local ri = floor(r) + 1
    local th = d.thickness or 1
    for dx = -ri, ri do for dz = -ri, ri do
        if dx * dx + dz * dz <= r * r then
            for dy = 0, th - 1 do put(px + dx, py + dy, pz + dz) end
        end
    end end
end

-- a ribbon that winds through the world: where a noise field is near its middle value
local function patch_rivers(chunk, x0, z0, id, into, d, kind)
    local width, scale, thick = d.width or 0.035, d.scale or 0.012, d.thickness or 3
    local ylo, yhi = (d.y and d.y[1]) or 8, (d.y and d.y[2]) or 40
    local seed = 90.0 + kind * 3.3
    for lx = 0, 15 do
        for lz = 0, 15 do
            local wx, wz = x0 + lx, z0 + lz
            local n = octave_noise2d(wx + world_seed % 1000, wz + world_seed % 1000, 2, 0.5, scale, seed)
            if abs(n - 0.5) < width then
                local cy = ylo + octave_noise2d(wx + world_seed % 1000, wz + world_seed % 1000, 2, 0.5, scale * 1.7, seed + 1.1) * (yhi - ylo)
                -- thicker in the middle of the ribbon, thin at its edges
                local depth = thick * (1 - abs(n - 0.5) / width)
                for dy = -floor(depth / 2), floor(depth / 2 + 0.5) do
                    local y = floor(cy) + dy
                    if y >= 1 and y <= 250 and chunk:get_block(lx, y, lz) == into then chunk:set_block(lx, y, lz, id) end
                end
            end
        end
    end
end

-- WHERE an ore / patch may appear (all optional, any combination; every one is tested at the patch's centre):
--   biomes = { "desert", "#volcanic", "*" }   only in these biomes (a name or "#tag" of terrain/biomes.lua, see biomes.matches)
--   not_biomes = { "ocean", "#cold" }         never in these
--   depth = { 6, 40 }                         blocks BELOW THE SURFACE (instead of the absolute y = { lo, hi }): coal near the top, rare ore deep down
--   volcano = true | false | { 0, 1.6 }       near a volcano (true = within 2.2 of its radii), away from every volcano, or within a distance range (in radii)
--   chance = 0.5                              only this share of the patches (0..1)
--   when = function(info) return true end     your own test; info = { x, y, z, biome, surface, biome_tags }
-- Example:  terrain.register_ore("sulfur", { block = "sulfur_ore", count = 6, radius = 2, depth = { 3, 30 }, biomes = { "#volcanic" }, volcano = true })
local function biome_match(id, want)
    if biomes and biomes.matches then return biomes.matches(id, want) end
    if type(want) == "string" then want = { want } end
    for _, w in ipairs(want) do if w == "*" or w == id then return true end end
    return false
end
local function patch_site(d, px, pz, py, chance_roll)    if d.chance and chance_roll >= d.chance then return nil end
    local col, biome
    if d.biomes or d.not_biomes or d.depth or d.when then
        col = column(px, pz)
        if d.biomes or d.not_biomes or d.when then biome = biome_of(col, px, pz) end
    end
    if d.biomes and not biome_match(biome, d.biomes) then return nil end
    if d.not_biomes and biome_match(biome, d.not_biomes) then return nil end
    if d.depth then
        py = floor(col.y) - d.depth[1] - floor((chance_roll * 997) % 1 * (d.depth[2] - d.depth[1]) + 0.5)
        if py < 1 then return nil end
    end
    if d.volcano ~= nil then
        local far = terrain.volcano_far(px, pz, 3)
        if d.volcano == true then if not far or far > 2.2 then return nil end
        elseif d.volcano == false then if far then return nil end
        elseif type(d.volcano) == "table" then if not far or far < d.volcano[1] or far > d.volcano[2] then return nil end end
    end
    if d.when and not d.when({ x = px, y = py, z = pz, biome = biome, surface = col and col.y, biome_tags = biome and biomes and biomes.tags and biomes.tags(biome) }) then return nil end
    return py
end

local function stone_patches(chunk, chunk_x, chunk_z, b)
    local x0, z0 = chunk_x * 16, chunk_z * 16
    for kind, entry in ipairs(PATCHES) do        -- (rivers: once per chunk)
        local d = entry.def
        if d.shape == "river" then
            local id = block_named(b, d.block)
            if id and id ~= 0 then patch_rivers(chunk, x0, z0, id, block_named(b, d.replace or "stone"), d, kind) end
        end
    end
    for sx = chunk_x - 1, chunk_x + 1 do
        for sz = chunk_z - 1, chunk_z + 1 do
            for kind, entry in ipairs(PATCHES) do
                local d = entry.def
                local shape = d.shape or "blob"
                local id = block_named(b, d.block)
                local into = block_named(b, d.replace or "stone")
                local count, radius = d.count or 5, d.radius or 3
                local ylo, yhi = (d.y and d.y[1]) or 2, (d.y and d.y[2]) or 100
                if id and id ~= 0 and shape ~= "river" then
                    for k = 1, count do
                        local salt = kind * 7.0 + k * 0.13
                        local px = sx * 16 + floor(hash_rand(sx * 31 + k, sz * 17 + kind, 80.1 + salt) * 16)
                        local pz = sz * 16 + floor(hash_rand(sx * 17 + kind, sz * 31 + k, 80.3 + salt) * 16)
                        local py = ylo + floor(hash_rand(sx * 13 + k, sz * 29 + kind, 80.7 + salt) * (yhi - ylo))
                        local r = radius * (0.6 + hash_rand(sx * 7 + k, sz * 11 + kind, 80.9 + salt) * 0.7)
                        if d.biomes or d.not_biomes or d.depth or d.volcano ~= nil or d.chance or d.when then
                            py = patch_site(d, px, pz, py, hash_rand(sx * 19 + k, sz * 23 + kind, 83.1 + salt))
                        end
                        if py then
                        local reach = floor(r) + 1
                        if shape == "vein" then reach = 14 + floor(d.radius or 1.2) + 2 end
                        if px + reach >= x0 and px - reach <= x0 + 15 and pz + reach >= z0 and pz - reach <= z0 + 15 then
                            local function put(x, y, z)
                                local lx, lz = x - x0, z - z0
                                if lx >= 0 and lx <= 15 and lz >= 0 and lz <= 15 and y >= 1 and y <= 250
                                   and chunk:get_block(lx, y, lz) == into then chunk:set_block(lx, y, lz, id) end
                            end
                            if shape == "vein" then
                                patch_shape_vein(put, d, px, py, pz, hash_rand(sx * 3 + k, sz * 5 + kind, 82.1 + salt),
                                    hash_rand(sx * 5 + k, sz * 3 + kind, 82.3 + salt), hash_rand(sx * 9 + k, sz * 7 + kind, 82.5 + salt))
                            elseif shape == "scatter" then patch_shape_scatter(put, d, px, py, pz, radius, salt, sx, sz, k)
                            elseif shape == "sheet" then patch_shape_sheet(put, d, px, py, pz, r)
                            else patch_shape_blob(put, px, py, pz, r) end
                        end
                        end
                    end
                end
            end
        end
    end
end

-- ---------------------------------------------------------------------------
-- The generator is a list of STAGES. Each is registered, can be replaced (same id) or removed, and a
-- game can add its own anywhere in the order:
--   terrain.register_stage(id, { order = 350, scope = "column", run = function(s) ... end })
--   terrain.remove_stage(id)      terrain.list_stages() -> { { id =, order =, scope = }, ... }
-- scope "column": run for every column of the chunk, in order; `s` describes the column:
--   s.chunk s.b (block ids) s.lx s.lz (0..15) s.wx s.wz (world) s.col s.y (surface) s.biome (id) s.def (the biome's
--   registered def) s.decor s.water s.frozen s.slope s.cols (columns of the chunk and a ring around it)
--   and, once the ground stage ran: s.top s.under s.depth
-- scope "chunk": run once after all the columns; s.chunk, s.cx, s.cz, s.x0, s.z0, s.b
-- The standard stages (registered right below) are: ground 100, lava 200, water 300, plants 400,
-- reeds 500 (columns); patches 1000, trees 1100, structures 1200 (chunk).
-- ---------------------------------------------------------------------------
local STAGES, stages_dirty = {}, true
function terrain.register_stage(id, def)
    for i = #STAGES, 1, -1 do if STAGES[i].id == id then table.remove(STAGES, i) end end
    STAGES[#STAGES + 1] = { id = id, order = def.order or 500, scope = def.scope or "column", run = def.run }
    stages_dirty = true
end
function terrain.remove_stage(id)
    for i = #STAGES, 1, -1 do if STAGES[i].id == id then table.remove(STAGES, i) end end
end
function terrain.list_stages()
    local out = {}
    table.sort(STAGES, function(p, q) return p.order < q.order end)
    for _, st in ipairs(STAGES) do out[#out + 1] = { id = st.id, order = st.order, scope = st.scope } end
    return out
end

local function set_meta(s, y, id, meta)
    if s.chunk.set_block_with_meta then s.chunk:set_block_with_meta(s.lx, y, s.lz, id, meta)
    else s.chunk:set_block(s.lx, y, s.lz, id) end
end

local function rand_dither(s)
    s.dither = nil
    local wx, wz = s.wx, s.wz
    local r = hash_rand(wx, wz, 70.1)
    if r >= CFG.border_dither then return false end
    local dist = 1 + floor(hash_rand(wx, wz, 70.3) * 3)
    local dx, dz = 0, 0
    if hash_rand(wx, wz, 70.5) < 0.5 then dx = (hash_rand(wx, wz, 70.7) < 0.5) and dist or -dist
    else dz = (hash_rand(wx, wz, 70.7) < 0.5) and dist or -dist end
    local ocol = column(wx + dx, wz + dz)
    if ocol.y < SEA then return false end
    local ob = biome_of(ocol, wx + dx, wz + dz)
    if ob == s.biome then return false end
    s.dither = { biome = ob, col = ocol }
    return true
end

-- border_blend: look outwards (8 directions) for the nearest land column of another biome; the closer it is, the more likely
-- this column takes its ground, in soft clumps (smooth noise) with a ragged edge (hash). Sets s.dither like rand_dither does.
local BLEND_DIRS = { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 }, { 0.707, 0.707 }, { -0.707, 0.707 }, { 0.707, -0.707 }, { -0.707, -0.707 } }
local function blend_ground(s)
    s.dither = nil
    local W = floor(CFG.border_width)
    local wx, wz = s.wx, s.wz
    local best, bestd, bestcol = nil, W + 1, nil
    for _, dir in ipairs(BLEND_DIRS) do
        local d = 2
        while d <= W and d < bestd do
            local ox, oz = floor(wx + dir[1] * d + 0.5), floor(wz + dir[2] * d + 0.5)
            local ocol = column(ox, oz)
            if ocol.y >= SEA then
                local ob = biome_of(ocol, ox, oz)
                if ob ~= s.biome then best, bestd, bestcol = ob, d, ocol; break end
            end
            d = d + 2
        end
    end
    if not best then return false end
    local p = CFG.border_blend * (1 - (bestd - 1) / W)
    local v = 0.65 * octave_noise2d(wx, wz, 2, 0.5, 0.11, 71.5) + 0.35 * hash_rand(wx, wz, 71.9)
    if v >= p * 0.9 then return false end
    s.dither = { biome = best, col = bestcol }
    return true
end

-- ground: bedrock, the top block, the blocks under it, stone
terrain.register_stage("ground", { order = 100, run = function(s)
    local b, col, y = s.b, s.col, s.y
    local top, under, depth = ground(b, s.biome, col, s.wx, s.wz, s.slope)
    if s.water then top, under = water_bed(b, s.biome, col, s.wx, s.wz)
    elseif (CFG.border_dither > 0 and rand_dither(s)) or (CFG.border_blend > 0 and blend_ground(s)) then
        -- a ragged border: this column borrows the ground of a neighbouring biome a few blocks away
        local o = s.dither
        top, under, depth = ground(b, o.biome, o.col, s.wx, s.wz, s.slope)
    end
    s.top, s.under, s.depth = top, under, depth
    local chunk, lx, lz = s.chunk, s.lx, s.lz
    chunk:set_block(lx, 0, lz, b.bedrock)
    for ly = 1, y do
        local id
        if ly == y then id = top
        elseif ly > y - depth then id = under
        else id = b.stone end
        chunk:set_block(lx, ly, lz, id)
    end
    if s.def.on_ground then s.def.on_ground(s) end
end })

-- lava: the crater lake and the channels down the slopes. Only where it's held in (the ground on every
-- side is as high, or is more of the flow): elsewhere the channel is a glowing magma bed, so lava never
-- pours out over the hillside.
terrain.register_stage("lava", { order = 200, run = function(s)
    local col, cols, lx, lz = s.col, s.cols, s.lx, s.lz
    local held = false
    if col.lava_to and not s.water then
        held = true
        for _, d in ipairs({ { -1, 0 }, { 1, 0 }, { 0, -1 }, { 0, 1 } }) do
            local n = cols[lx + d[1]][lz + d[2]]
            -- a lower neighbour is fine if it's more of the same river (it carries it on down)
            if n.y < col.lava_to and not (n.lava_to and (n.flow or n.lava_to >= col.lava_to - 1)) then held = false end
        end
    end
    if held then
        for ly = s.y + 1, col.lava_to do s.chunk:set_block(lx, ly, lz, s.b.lava) end
    elseif not s.water and s.def.on_lava_edge then
        s.def.on_lava_edge(s)
    end
end })

-- water, frozen over where it's cold; sea plants (kelp, seagrass, cattails, lily pads) per biome decor
terrain.register_stage("water", { order = 300, run = function(s)
    if not s.water then return end
    local b, col, cols, lx, lz, wx, wz, y = s.b, s.col, s.cols, s.lx, s.lz, s.wx, s.wz, s.y
    local chunk, decor = s.chunk, s.decor
    for wy = y + 1, SEA do chunk:set_block(lx, wy, lz, b.water) end
    if s.frozen and b.ice ~= 0 then chunk:set_block(lx, SEA, lz, b.ice) end
    if not s.frozen and y >= 1 then
        -- seagrass on the sea floor (not on bare stone), and kelp forests: both stand in the water
        -- (meta 1 = waterlogged), and sway
        local wdepth = SEA - y
        local top = s.top
        local floor_ok = (top == b.sand or top == b.gravel or top == b.dirt or top == b.clay)
        if floor_ok and wdepth >= 2 then
            if b.kelp ~= 0 and wdepth >= 4 and decor.kelp
               and octave_noise2d(wx, wz, 2, 0.5, 0.025, 77.0) > 0.56 and hash_rand(wx, wz, 14.1) < 0.14 then
                local h = min(wdepth - 1, 3 + floor(hash_rand(wx, wz, 14.7) * 11))
                for k = 1, h do
                    set_meta(s, y + k, (k == h) and b.kelp_top or b.kelp, 1)
                end
            elseif b.seagrass ~= 0 and decor.seagrass and hash_rand(wx, wz, 14.3) < decor.seagrass then
                set_meta(s, y + 1, b.seagrass, 1)
            end
        end
        -- cattails in shallow water next to the bank
        if SEA - y == 1 and col.c > -0.3 and hash_rand(wx, wz, 11.2) < 0.25 and b.cattail ~= 0 then
            local bank = cols[lx - 1][lz].y >= SEA or cols[lx + 1][lz].y >= SEA
                      or cols[lx][lz - 1].y >= SEA or cols[lx][lz + 1].y >= SEA
            if bank then
                set_meta(s, y + 1, b.cattail, 1)
                chunk:set_block(lx, y + 2, lz, b.cattail_top ~= 0 and b.cattail_top or b.cattail)
            end
        end
        -- (a few lily pads: they come in loose clusters on the pools, not on every bit of water)
        if col.swamp > 0.5 and b.lily ~= 0 and SEA - y <= 3
           and octave_noise2d(wx, wz, 1, 0.5, 0.08, 63.0) > 0.58 and hash_rand(wx, wz, 12.7) < 0.07 then
            set_meta(s, SEA, b.lily, 1)
        end
    end
end })

-- plants on dry land (the ring of columns around the chunk lets them reach every edge). A biome may take
-- over completely with def.plants(s, roll, on_ground) -> true.
terrain.register_stage("plants", { order = 400, run = function(s)
    local y = s.y
    if s.water or y >= 250 then return end
    local b, wx, wz, lx, lz, chunk, decor, biome, top = s.b, s.wx, s.wz, s.lx, s.lz, s.chunk, s.decor, s.biome, s.top
    local r = hash_rand(wx, wz, 1.1)
    local on_ground = top == b.grass or top == b.snowy_grass or top == b.coarse
    if s.def.plants and s.def.plants(s, r, on_ground) then return end
    if on_ground and top ~= b.snowy_grass then
        local tall_kind = nil          -- a two-block plant standing here (its name)
        local d = (y + 2 < 255) and double_at(wx, wz, decor, b)
        if d then tall_kind = d end
        local pick = (not tall_kind) and flower_at(wx, wz, decor, b) or nil
        if not tall_kind and not pick and r < (decor.cover or 0) then
            pick = b.short_grass
            local f = hash_rand(wx, wz, 2.2)
            local k = hash_rand(wx, wz, 5.5)
            if decor.mushrooms and f < decor.mushrooms then
                pick = (f < decor.mushrooms / 2 and b.mushroom_brown ~= 0) and b.mushroom_brown or b.mushroom_red
            elseif decor.fern and k < decor.fern and b.fern ~= 0 then
                pick = b.fern
                if k < decor.fern * 0.3 and b.large_fern ~= 0 and y + 2 < 255 then tall_kind = "large_fern" end
            elseif decor.tall and k < (decor.fern or 0) + decor.tall and b.tall_grass ~= 0 and y + 2 < 255 then
                tall_kind = "tall_grass"
            end
        end
        if tall_kind then
            chunk:set_block(lx, y + 1, lz, b[tall_kind])
            chunk:set_block(lx, y + 2, lz, b[tall_kind .. "_top"])
        elseif pick and pick ~= 0 then chunk:set_block(lx, y + 1, lz, pick) end
    end
end })

-- reeds at the water's edge (decor.reeds = false: none in this biome)
terrain.register_stage("reeds", { order = 500, run = function(s)
    local y, b, cols, lx, lz, wx, wz = s.y, s.b, s.cols, s.lx, s.lz, s.wx, s.wz
    if s.water or y >= 250 then return end
    if y == SEA and s.decor.reeds ~= false and not s.frozen and b.reed ~= 0 and hash_rand(wx, wz, 8.8) < 0.15 then
        local wet = cols[lx - 1][lz].y < SEA or cols[lx + 1][lz].y < SEA
                 or cols[lx][lz - 1].y < SEA or cols[lx][lz + 1].y < SEA
        if wet then
            local rh = 2 + floor(hash_rand(wx, wz, 7.7) * 2)
            for h = 1, rh do
                s.chunk:set_block(lx, y + h, lz, (h == rh and b.reed_top ~= 0) and b.reed_top or b.reed)
            end
        end
    end
end })

terrain.register_stage("patches", { order = 1000, scope = "chunk", run = function(s)
    stone_patches(s.chunk, s.cx, s.cz, s.b)
end })

-- trees: every trunk standing within reach of this chunk, whichever chunk it is in, in the same order from every
-- chunk. A quick dice roll first; only the few trees that pass it have their column worked out.
-- Biome decor: trees = chance per column, tree_gap (2), tree_group (the biome's own id: which trees.lua
-- placement group to pick from), bush = { chance =, tree = "name" }; def.can_grow_tree(s, ok) -> bool.
terrain.register_stage("trees", { order = 1100, scope = "chunk", run = function(s)
    if not trees then return end
    local chunk, chunk_x, chunk_z, b, x0, z0 = s.chunk, s.cx, s.cz, s.b, s.x0, s.z0
    local cols = s.cols
    for wx = x0 - TREE_REACH, x0 + 15 + TREE_REACH do
        for wz = z0 - TREE_REACH, z0 + 15 + TREE_REACH do
            local roll = hash_rand(wx, wz, 3.3)
            local bush_roll = hash_rand(wx, wz, 3.9)
            if roll < max_trees() or bush_roll < max_bush() then
                local lx, lz = wx - x0, wz - z0
                local col = (lx >= 0 and lx <= 15 and lz >= 0 and lz <= 15) and cols[lx][lz] or column(wx, wz)
                local y = col.y
                if y >= SEA and y + 20 < 256 and not (col.lava_to) then
                    local biome = biome_of(col, wx, wz)
                    local decor = decor_of(biome)
                    local rule = RULE_BY_ID[biome]
                    local slope = max(abs(column(wx - 1, wz).y - y), abs(column(wx + 1, wz).y - y),
                                      abs(column(wx, wz - 1).y - y), abs(column(wx, wz + 1).y - y))
                    local top = ground(b, biome, col, wx, wz, slope)
                    local on_ground = top == b.grass or top == b.snowy_grass or top == b.coarse
                    local kind
                    local may = on_ground or top == b.snow
                    if rule and rule.def.can_grow_tree then
                        may = rule.def.can_grow_tree({ col = col, biome = biome, wx = wx, wz = wz, y = y, top = top, b = b }, may)
                    end
                    if (decor.trees or 0) > 0 and roll < decor.trees and may then
                        kind = "tree"
                    elseif decor.bush and on_ground and bush_roll < decor.bush.chance then
                        kind = "bush"
                    end
                    if kind == "tree" then
                        -- not right beside a tree that wins the spot (its dice are lower)
                        local gap = decor.tree_gap or 2          -- (wide trees stand further apart)
                        for dx = -gap, gap do
                            for dz = -gap, gap do
                                if (dx ~= 0 or dz ~= 0) and kind then
                                    local n = hash_rand(wx + dx, wz + dz, 3.3)
                                    if n < roll and n < decor.trees then kind = nil end
                                end
                            end
                        end
                    end
                    if kind then
                        local name
                        if kind == "bush" then name = decor.bush.tree
                        else name = trees.pick(decor.tree_group or biome, hash_rand(wx, wz, 4.4)) end
                        if name then
                            trees.place_in_chunk(chunk, chunk_x, chunk_z, name, wx, y + 1, wz, world_seed)
                        end
                    end
                end
            end
        end
    end
end })

-- buildings, ruins and villages (lualib/structures.lua): the mods that registered some are built here, whole across chunk borders
terrain.register_stage("structures", { order = 1200, scope = "chunk", run = function(s)
    if structures and structures.generate then
        structures.generate(s.chunk, s.cx, s.cz, { seed = world_seed, height = get_surface_height, biome = get_biome })
    end
end })

function generate_chunk(chunk, chunk_x, chunk_z)
    local b = ids()
    local x0, z0 = chunk_x * 16, chunk_z * 16
    cur_x0, cur_z0 = x0, z0
    if stages_dirty then
        table.sort(STAGES, function(p, q) return p.order < q.order end)
        stages_dirty = false
    end

    -- every column of the chunk, plus a ring around it (for "is there water next to me")
    local cols = {}
    for lx = -1, 16 do
        cols[lx] = {}
        for lz = -1, 16 do
            cols[lx][lz] = column(x0 + lx, z0 + lz)
        end
    end

    local col_stages, chunk_stages = {}, {}
    for _, st in ipairs(STAGES) do
        if st.scope == "chunk" then chunk_stages[#chunk_stages + 1] = st else col_stages[#col_stages + 1] = st end
    end

    local s = { chunk = chunk, b = b, cols = cols, cx = chunk_x, cz = chunk_z, x0 = x0, z0 = z0, seed = world_seed }
    for lx = 0, 15 do
        for lz = 0, 15 do
            local wx, wz = x0 + lx, z0 + lz
            local col = cols[lx][lz]
            local y = col.y
            local biome = biome_of(col, wx, wz)
            local rule = RULE_BY_ID[biome]
            s.lx, s.lz, s.wx, s.wz, s.col, s.y, s.biome = lx, lz, wx, wz, col, y, biome
            s.def = rule and rule.def or EMPTY
            s.decor = decor_of(biome)
            s.water = y < SEA
            s.frozen = col.t_eff < 0.27
            s.slope = max(abs(cols[lx - 1][lz].y - y), abs(cols[lx + 1][lz].y - y),
                          abs(cols[lx][lz - 1].y - y), abs(cols[lx][lz + 1].y - y))
            s.top, s.under, s.depth = nil, nil, nil
            for i = 1, #col_stages do col_stages[i].run(s) end
        end
    end
    for i = 1, #chunk_stages do chunk_stages[i].run(s) end
end

-- ===========================================================================
-- Biome colours. The engine asks every few blocks of each new chunk and blends in between;
-- grass and tinted leaves take the colour of the place.
-- ===========================================================================
local DEFAULT_GRASS = { 145, 189, 89 }
local function biome_def(x, z)
    local rule = RULE_BY_ID[biome_of(column(x, z), x, z)]
    return rule and rule.def or EMPTY
end

function get_grass_color(x, z)
    local c = biome_def(x, z).grass_color or DEFAULT_GRASS
    return c[1], c[2], c[3]
end

function get_foliage_color(x, z)
    local f = biome_def(x, z).foliage_color
    if f then return f[1], f[2], f[3] end
    local r, g, bb = get_grass_color(x, z)
    return r * 0.8, g * 0.85, bb * 0.8
end

-- Rain falls as snow in snowy biomes and high on the mountains (the weather mod asks this)
local function hook_weather()
    if type(weather) ~= "table" then return false end
    weather.is_cold = function(x, z)
        -- (no position - e.g. asked on the dedicated server, which has no player of its own)
        if type(x) ~= "number" or type(z) ~= "number" or x ~= x or z ~= z then return false end
        local col = column(floor(x), floor(z))
        return col.t_eff < 0.27 or (col.mountain > 0.55 and col.y >= 128 - (0.5 - col.temp) * 40)
    end
    return true
end
-- The aurora mod (if it's on): now and then on a clear night, seen in the snowy biomes only
local function hook_aurora()
    if type(aurora) ~= "table" or not aurora.set_options then return false end
    aurora.set_options({
        chance = 0.12,                -- about one night in eight
        where = function(x, _, z)
            if type(x) ~= "number" or type(z) ~= "number" or x ~= x or z ~= z then return false end
            return biome_def(floor(x), floor(z)).aurora == true
        end,
    })
    return true
end
local weather_hooked, aurora_hooked = hook_weather(), hook_aurora()
if not (weather_hooked and aurora_hooked) then
    -- the weather and aurora mods load after this one: hook them on the first update
    local prev = on_update
    local done = false
    function on_update(...)
        if not done then
            done = true
            if not weather_hooked then hook_weather() end
            if not aurora_hooked then hook_aurora() end
        end
        if prev then return prev(...) end
    end
end
