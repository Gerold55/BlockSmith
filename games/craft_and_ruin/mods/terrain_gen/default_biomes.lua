-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- default_biomes.lua - Craft & Ruin's world, written as DATA for the terrain pipeline in mapgen.lua.
-- Everything here is registered the way a mod would register it (terrain.register_biome / register_bed /
-- register_patch); a different game leaves this file out and registers its own, or a mod replaces any of it
-- (same id) or removes it (terrain.unregister_biome(id), terrain.remove_stage(id) ...).
--
-- A biome is: where it appears (`when`, `priority`), what grows (`decor`), what the ground is (`surface`),
-- the colours, and optional hooks for the odd thing (the badlands' bands, the volcano's crust).

local T = terrain
local rand, noise2d, band = T.rand, T.noise2d, T.band
local floor, abs = math.floor, math.abs

-- ---- what grows (per biome): trees = chance per column, cover = grass chance, flowers = patch chance, ...
local DECOR = {
    -- trees: the chance per column (the nearest trees stand at least 3 blocks apart); cover:
    -- grass chance; flowers: the chance that a 16x16 area has a patch of them; big: how much
    -- bigger the patches are
    -- tall: the share of the grass that grows two blocks tall; fern: the share that's fern;
    -- doubles / dpatch: patches of tall flowers (rose bush, peony, lilac, sunflower)
    plains          = { trees = 0.0012, cover = 0.30, flowers = 0.30, tall = 0.10, doubles = { "sunflower", "sunflower", "rose_bush", "peony" }, dpatch = 0.10 },
    forest          = { trees = 0.030, cover = 0.22, flowers = 0.22, tall = 0.08, fern = 0.04, doubles = { "rose_bush", "lilac", "peony" }, dpatch = 0.06 },
    birch_forest    = { trees = 0.030, cover = 0.22, flowers = 0.22, tall = 0.08, doubles = { "lilac", "peony" }, dpatch = 0.06 },
    dark_forest     = { trees = 0.036, cover = 0.10, flowers = 0.0, fern = 0.10, tall = 0.04 },
    flower_forest   = { trees = 0.014, cover = 0.30, flowers = 0.85, big = 1.5, tall = 0.06, doubles = { "rose_bush", "peony", "lilac" }, dpatch = 0.45 },
    taiga           = { trees = 0.030, cover = 0.20, flowers = 0.0, fern = 0.28, tall = 0.04 },
    snowy_taiga     = { trees = 0.016, cover = 0.0, flowers = 0.0 },
    snowy_plains    = { trees = 0.0008, cover = 0.0, flowers = 0.0 },
    snowy_grove     = { trees = 0.020, cover = 0.0, flowers = 0.0 },
    meadow          = { trees = 0.0012, cover = 0.35, flowers = 0.8, big = 1.6, tall = 0.18, doubles = { "rose_bush", "peony", "lilac" }, dpatch = 0.22 },
    windswept_hills = { trees = 0.003, cover = 0.15, flowers = 0.04, fern = 0.04 },
    savanna         = { trees = 0.0035, cover = 0.45, flowers = 0.06, tall = 0.45 },
    jungle          = { trees = 0.060, cover = 0.45, flowers = 0.08, tall = 0.22, fern = 0.10 },
    swamp           = { trees = 0.024, cover = 0.18, flowers = 0.035, tall = 0.10, fern = 0.06 },
    desert          = { trees = 0, cover = 0.012, flowers = 0 },
    badlands        = { trees = 0, cover = 0.010, flowers = 0 },
    mountains       = { trees = 0.004, cover = 0.10, flowers = 0.06 },
    basalt_hills    = { trees = 0.006, cover = 0.12, flowers = 0.02 },
    sulfur_flats    = { trees = 0, cover = 0, flowers = 0 },
    beach           = { trees = 0, cover = 0, flowers = 0 },
    ocean           = { trees = 0, cover = 0, flowers = 0 },
    deep_ocean      = { trees = 0, cover = 0, flowers = 0 },
    cold_ocean      = { trees = 0, cover = 0, flowers = 0 },
    warm_ocean      = { trees = 0, cover = 0, flowers = 0 },
    frozen_ocean    = { trees = 0, cover = 0, flowers = 0 },
    river           = { trees = 0, cover = 0, flowers = 0 },
    frozen_river    = { trees = 0, cover = 0, flowers = 0 },
}

-- more of it: sea plants, mushrooms, the space between trees, bushes
local function more(id, t) for k, v in pairs(t) do DECOR[id][k] = v end end
more("ocean",      { kelp = true, seagrass = 0.16 })
more("cold_ocean", { kelp = true, seagrass = 0.16 })
more("deep_ocean", { kelp = true, seagrass = 0.16 })
more("warm_ocean", { seagrass = 0.16 })
more("river",      { seagrass = 0.08 })
more("swamp",       { mushrooms = 0.03 })
more("taiga",       { mushrooms = 0.03 })
more("dark_forest", { mushrooms = 0.03, tree_gap = 3 })
more("jungle",      { tree_gap = 3, bush = { chance = 0.03, tree = "craft_and_ruin:jungle_bush" } })
more("desert",      { reeds = false })

-- ---- colours of the grass and the leaves (the engine blends them between places)
local GRASS = {
    plains = { 145, 189, 89 }, forest = { 121, 192, 90 }, birch_forest = { 136, 187, 103 },
    dark_forest = { 80, 122, 50 }, flower_forest = { 121, 192, 90 },
    taiga = { 134, 183, 117 }, snowy_taiga = { 128, 180, 126 }, snowy_plains = { 128, 180, 126 },
    snowy_grove = { 128, 180, 126 }, meadow = { 131, 191, 99 }, windswept_hills = { 138, 182, 124 },
    savanna = { 191, 183, 85 }, desert = { 191, 183, 85 }, badlands = { 144, 129, 77 },
    jungle = { 89, 201, 60 }, swamp = { 106, 112, 57 }, mountains = { 138, 182, 124 },
    basalt_hills = { 120, 126, 86 }, sulfur_flats = { 160, 150, 80 },
    beach = { 145, 189, 89 }, ocean = { 142, 185, 113 }, river = { 142, 185, 113 },
    deep_ocean = { 142, 185, 113 }, cold_ocean = { 134, 183, 117 }, warm_ocean = { 150, 189, 95 },
    frozen_ocean = { 128, 180, 126 }, frozen_river = { 128, 180, 126 },
}
local FOLIAGE = {
    taiga = { 104, 142, 100 }, snowy_taiga = { 96, 161, 123 }, snowy_plains = { 96, 161, 123 },
    snowy_grove = { 96, 161, 123 }, dark_forest = { 52, 92, 30 },
    mountains = { 104, 150, 110 }, savanna = { 174, 164, 42 }, desert = { 174, 164, 42 },
    badlands = { 158, 129, 77 }, jungle = { 48, 187, 11 }, swamp = { 106, 112, 57 },
}


-- ---- the ground: top block, the block under it, how deep (nil = grass, dirt, 3)
local function patch_of(wx, wz, scale, salt) return noise2d(wx, wz, 2, 0.5, scale, salt) end
local function bare_patch(b, top, wx, wz)         -- the grass bare of its green in a patch of coarse dirt
    if top == b.grass and noise2d(wx, wz, 1, 0.5, 0.09, 49.0) > 0.965 then return b.coarse end   -- v44: rare, like Minecraft
    return top
end
local SURFACE = {
    desert  = function(b) return b.sand, b.sand, 5 end,
    badlands = function(b) return b.red_sand, b.red_sand, 2 end,
    beach = function(b, col, wx, wz, slope)
        local top, under = b.sand, b.sand
        if slope >= 3 then top, under = b.stone, b.stone            -- a stony shore where it's steep
        elseif col.t_eff < 0.27 then top = b.snowy_grass; under = b.dirt end
        return top, under, 3
    end,
    savanna = function(b, col, wx, wz)
        if noise2d(wx, wz, 1, 0.5, 0.12, 45.0) > 0.96 then return b.coarse end   -- v44
    end,
    windswept_hills = function(b, col, wx, wz)
        local patch = patch_of(wx, wz, 0.07, 48.0)
        if col.y > T.SEA + 46 or patch > 0.64 then return b.stone, b.stone
        elseif patch > 0.5 then return b.gravel, b.gravel
        elseif patch < 0.12 then return b.coarse end   -- v44
    end,
    mountains = function(b, col, wx, wz, slope)
        local y = col.y
        local top, under
        local snowline = 128 - (0.5 - col.temp) * 40
        local rocky = noise2d(wx, wz, 2, 0.5, 0.08, 43.0)
        -- steep faces are bare rock
        if y >= snowline then top, under = b.snow, b.snow
        elseif y > T.SEA + 42 or rocky > 0.62 or slope >= 4 then
            top = (rocky > 0.5) and b.stone or b.andesite
            under = b.stone
            if rocky < 0.32 and slope < 4 then top = b.gravel end
        elseif col.t_eff < 0.27 then top = b.snowy_grass end
        return top, under
    end,
    basalt_hills = function(b, col, wx, wz)
        local patch = patch_of(wx, wz, 0.09, 46.0)
        local top, under, depth
        if col.vd < 1.0 then
            -- the cone: basalt and stone, green creeping up the lower slopes
            top, under, depth = b.basalt, b.basalt, 9
            if patch > 0.66 then top = b.stone
            elseif patch < 0.30 then top = b.andesite end
            if col.vd > 0.85 and noise2d(wx, wz, 2, 0.5, 0.11, 47.0) > 0.72 then top = b.grass end
        else
            -- around it: grassland strewn with basalt, ash and gravel
            -- around the cone: the foot of the old volcano is bare basalt, ash and gravel; grass only creeps in at the very edge
            top, under, depth = b.basalt, b.basalt, 4
            if patch > 0.70 then top = b.stone
            elseif patch < 0.20 then top = b.ash
            elseif patch < 0.34 then top = b.gravel
            elseif patch < 0.44 then top = b.coarse
            elseif col.vd > 1.35 and patch > 0.50 then top, under, depth = b.grass, b.dirt, 3 end
        end
        if col.lava_to then top = b.magma end            -- the bed of the lava, glowing
        return top, under, depth
    end,
    -- the saltpeter and sulfur flats: a bare crust of yellow sulfur and white saltpeter in patches, coarse dirt and gravel between
    sulfur_flats = function(b, col, wx, wz)
        local n = patch_of(wx, wz, 0.07, 62.0)
        local top
        if n > 0.44 then top = b.saltpeter_crust                 -- mostly the white crust
        elseif n < 0.20 then top = b.sulfur_crust
        elseif n < 0.30 then top = b.gravel
        elseif n < 0.38 then top = b.basalt
        else top = b.coarse end
        if col.lava_to then top = b.magma end
        return top, b.gravel, 3
    end,
    taiga = function(b, col, wx, wz)
        return (col.t_eff < 0.27) and b.snowy_grass or nil
    end,
    plains = function(b, col, wx, wz)
        local top = (col.t_eff < 0.27) and b.snowy_grass or b.grass
        return bare_patch(b, top, wx, wz)
    end,
    meadow = function(b, col, wx, wz, slope) if slope >= 5 then return b.stone end end,
    forest = function(b, col, wx, wz) return bare_patch(b, b.grass, wx, wz) end,
    dark_forest = function(b, col, wx, wz) return bare_patch(b, b.grass, wx, wz) end,
}
local function snowy_grass(b) return b.snowy_grass end
SURFACE.snowy_plains, SURFACE.snowy_taiga, SURFACE.snowy_grove = snowy_grass, snowy_grass, snowy_grass

-- ---- hooks for the odd things
local HOOKS = {
    badlands = {
        -- the whole cliff is banded terracotta, down to a little below sea level; mesa tops are red sand
        -- with now and then a patch of coarse dirt
        on_ground = function(s)
            local b, y = s.b, s.y
            for ly = math.max(1, T.SEA - 5), y do
                if ly < y or y > T.SEA + 12 then s.chunk:set_block(s.lx, ly, s.lz, band(b, ly, s.wx, s.wz)) end
            end
            if y > T.SEA + 12 then
                s.chunk:set_block(s.lx, y, s.lz, (noise2d(s.wx, s.wz, 1, 0.5, 0.15, 44.0) > 0.62) and b.coarse or b.red_sand)
            end
        end,
        plants = function(s, r)
            if r < s.decor.cover and s.b.dead_bush ~= 0 then s.chunk:set_block(s.lx, s.y + 1, s.lz, s.b.dead_bush) end
            return true
        end,
    },
    desert = {
        plants = function(s, r)
            local b, wx, wz = s.b, s.wx, s.wz
            if r < s.decor.cover then
                if rand(wx, wz, 9.1) < 0.35 and b.cactus ~= 0 then
                    local ch = 1 + floor(rand(wx, wz, 9.9) * 3)
                    for h = 1, ch do s.chunk:set_block(s.lx, s.y + h, s.lz, b.cactus) end
                elseif b.dead_bush ~= 0 then
                    s.chunk:set_block(s.lx, s.y + 1, s.lz, b.dead_bush)
                end
            end
            return true
        end,
    },
    sulfur_flats = {
        -- veins of sulfur and saltpeter ore in the ground under the crust (the crusts themselves are mined too)
        on_ground = function(s)
            local b, wx, wz, y = s.b, s.wx, s.wz, s.y
            if s.water then return end
            -- hot springs: a pool of (acid green) water ringed with bright yellow sulfur, like the ones on the white terraces
            local pool = noise2d(wx, wz, 2, 0.5, 0.04, 66.0)
            if not s.col.lava_to and b.water ~= 0 then
                if pool > 0.64 then
                    s.chunk:set_block(s.lx, y, s.lz, b.water); s.chunk:set_block(s.lx, y - 1, s.lz, b.water)
                    return
                elseif pool > 0.58 then
                    s.chunk:set_block(s.lx, y, s.lz, b.sulfur_crust)
                end
            end
            local kind = noise2d(wx, wz, 1, 0.5, 0.045, 63.0) > 0.5          -- which ore this part of the flats has more of
            for ly = math.max(2, y - 9), y - 1 do
                local r = rand(wx, wz, 64.0 + ly * 0.173)
                if r < 0.05 then
                    local sulfur = (rand(wx, wz, 65.0 + ly * 0.29) < (kind and 0.3 or 0.7))
                    s.chunk:set_block(s.lx, ly, s.lz, sulfur and b.sulfur_ore or b.saltpeter_ore)
                end
            end
        end,
        plants = function(s, r)
            if s.col.lava_to then return true end
            local b = s.b
            if r < 0.0025 and b.log_oak ~= 0 and s.top ~= b.water then                       -- a dead, bare trunk
                for h = 1, 3 + floor(rand(s.wx, s.wz, 67.1) * 4) do s.chunk:set_block(s.lx, s.y + h, s.lz, b.log_oak) end
            elseif r < 0.02 and b.dead_bush ~= 0 then s.chunk:set_block(s.lx, s.y + 1, s.lz, b.dead_bush) end
            return true
        end,
        can_grow_tree = function(t, ok) return false end,
    },
    basalt_hills = {
        -- ground right next to lava has crusted into obsidian here and there
        on_lava_edge = function(s)
            local cols, lx, lz = s.cols, s.lx, s.lz
            local by_lava = cols[lx - 1][lz].lava_to or cols[lx + 1][lz].lava_to
                         or cols[lx][lz - 1].lava_to or cols[lx][lz + 1].lava_to
            if by_lava and rand(s.wx, s.wz, 13.3) < 0.45 then s.chunk:set_block(lx, s.y, lz, s.b.obsidian) end
        end,
        plants = function(s, r)
            if s.top == s.b.grass then return false end          -- (grassy ground grows plants like anywhere)
            if not s.col.lava_to then
                if r < 0.0015 and s.b.log_oak ~= 0 and s.col.vd > 1.0 then
                    for h = 1, 3 + floor(rand(s.wx, s.wz, 67.3) * 3) do s.chunk:set_block(s.lx, s.y + h, s.lz, s.b.log_oak) end
                elseif r < 0.02 and s.b.dead_bush ~= 0 then s.chunk:set_block(s.lx, s.y + 1, s.lz, s.b.dead_bush) end
            end
            return true
        end,
        -- no trees on the cone itself
        can_grow_tree = function(t, ok) return ok and not (t.col.vd < 1.15) end,
    },
}

-- ---- the biomes: where they appear (priority runs high -> low: water first, then the special landforms,
-- then the climate bands). Nothing found = plains.
local function reg(id, priority, when, extra)
    local def = { priority = priority, when = when, decor = DECOR[id], surface = SURFACE[id],
                  grass_color = GRASS[id], foliage_color = FOLIAGE[id] }
    for k, v in pairs(HOOKS[id] or {}) do def[k] = v end
    for k, v in pairs(extra or {}) do def[k] = v end
    T.register_biome(id, def)
end
local SNOWY_AURORA = { aurora = true }
reg("frozen_river", 1000, function(c) return c.y < T.SEA and c.river and c.t_eff < 0.27 end)
reg("river",        990,  function(c) return c.y < T.SEA and c.river end)
reg("frozen_ocean", 980,  function(c) return c.y < T.SEA and c.t_eff < 0.27 end, SNOWY_AURORA)
reg("deep_ocean",   970,  function(c) return c.y < T.SEA and T.SEA - c.y > 24 end)
reg("warm_ocean",   960,  function(c) return c.y < T.SEA and c.temp > 0.62 end)
reg("cold_ocean",   950,  function(c) return c.y < T.SEA and c.temp < 0.38 end)
reg("ocean",        940,  function(c) return c.y < T.SEA end)
reg("basalt_hills", 930,  function(c) return c.vd < 1.6 end)
-- the saltpeter and sulfur flats: always around a volcano, in a ring just outside the basalt hills (1.6 radii), out to between
-- about 2.15 and 2.55 radii (a volcano has clear ground to about 2.5 radii, so the ring never meets the sea or a mesa)
reg("sulfur_flats", 925,  function(c, x, z)
    local d = T.volcano_far(x, z, 2.6)
    if not d or d < 1.6 or c.mountain > 0.3 or c.bad > 0.3 then return false end   -- (never over a mountain or a mesa that happens to be near)
    return d < 2.15 + 0.4 * noise2d(x, z, 2, 0.5, 0.012, 61.0)
end)
reg("beach",        920,  function(c) return c.c < -0.04 and c.y <= T.SEA + 1 and c.mountain < 0.2 and c.bad < 0.4 end)
reg("mountains",    910,  function(c) return c.mountain > 0.55 and c.y > 92 end)
reg("badlands",     900,  function(c) return c.bad > 0.4 end)
reg("swamp",        890,  function(c) return c.swamp > 0.5 end)
reg("snowy_grove",  880,  function(c) return c.mountain > 0.3 and c.y > T.SEA + 20 and c.t_eff < 0.30 end, SNOWY_AURORA)
reg("meadow",       870,  function(c) return c.mountain > 0.3 and c.y > 82 end)
reg("windswept_hills", 860, function(c) return c.hills > 0.7 and c.y > 80 and c.t_eff < 0.56 end)
reg("snowy_taiga",  850,  function(c) return c.t_eff < 0.29 and c.hum > 0.45 end, SNOWY_AURORA)
reg("snowy_plains", 840,  function(c) return c.t_eff < 0.29 end, SNOWY_AURORA)
reg("taiga",        830,  function(c) return c.t_eff < 0.40 and c.hum > 0.40 end)
reg("plains",       820,  function(c) return c.t_eff < 0.40 end)
reg("desert",       810,  function(c) return c.t_eff > 0.60 and c.hum < 0.45 end)
reg("jungle",       800,  function(c) return c.t_eff > 0.60 and c.hum > 0.60 end)
reg("savanna",      790,  function(c) return c.t_eff > 0.60 or (c.t_eff > 0.54 and c.hum < 0.48) end)
reg("dark_forest",  780,  function(c) return c.hum > 0.64 and c.t_eff < 0.54 end)
reg("birch_forest", 770,  function(c, x, z) return c.hum > 0.46 and noise2d(x, z, 1, 0.5, 0.0035, 31.0) > 0.62 end)
reg("flower_forest",760,  function(c, x, z) return c.hum > 0.46 and c.hum < 0.62 and noise2d(x, z, 1, 0.5, 0.0035, 31.0) < 0.17 end)
reg("forest",       750,  function(c) return c.hum > 0.46 end)

-- ---- the sea bed (the first rule that answers wins; highest priority first)
T.register_bed("swamp", { priority = 900, when = function(_, col) return col.swamp > 0.5 end, fn = function(b, col, wx, wz)
    local bed = noise2d(wx * 0.05, wz * 0.05, 2, 0.5, 1.0, 99.0)
    return (bed < 0.6) and b.dirt or ((bed < 0.85) and b.gravel or b.clay), b.dirt
end })
local function bed_noise(wx, wz) return noise2d(wx * 0.05, wz * 0.05, 2, 0.5, 1.0, 99.0) end
T.register_bed("river", { priority = 800, when = function(biome) return biome == "river" or biome == "frozen_river" end,
    fn = function(b, col, wx, wz)
        local bed = bed_noise(wx, wz)
        return (bed < 0.55) and b.sand or ((bed < 0.8) and b.gravel or b.clay), b.sand
    end })
T.register_bed("warm_ocean", { priority = 700, when = function(biome) return biome == "warm_ocean" end,
    fn = function(b, col, wx, wz) return (bed_noise(wx, wz) < 0.88) and b.sand or b.clay, b.sand end })
T.register_bed("cold_ocean", { priority = 600, when = function(biome) return biome == "frozen_ocean" or biome == "cold_ocean" end,
    fn = function(b, col, wx, wz, wdepth)
        local bed = bed_noise(wx, wz)
        local top = (bed < 0.55) and b.gravel or ((bed < 0.8) and b.sand or b.clay)
        if wdepth > 10 and bed > 0.6 then top = b.stone end
        return top, (top == b.stone) and b.stone or b.gravel
    end })
T.register_bed("shallows", { priority = 500, when = function(_, _, wdepth) return wdepth <= 3 end,
    fn = function(b) return b.sand, b.sand end })
T.register_bed("deep_ocean", { priority = 400, when = function(biome) return biome == "deep_ocean" end,
    fn = function(b, col, wx, wz)
        local bed = bed_noise(wx, wz)
        return (bed < 0.5) and b.gravel or ((bed < 0.8) and b.stone or b.clay), b.stone
    end })
T.register_bed("default", { priority = -100, fn = function(b, col, wx, wz)
    local bed = bed_noise(wx, wz)
    local top = (bed < 0.45) and b.gravel or ((bed < 0.75) and b.sand or b.stone)
    return top, (top == b.stone) and b.stone or b.dirt
end })

-- ---- underground: patches of dirt, gravel and andesite mixed into the stone
T.register_patch("dirt",     { block = "dirt",     count = 7, radius = 3.4, y = { 4, 120 } })
T.register_patch("gravel",   { block = "gravel",   count = 6, radius = 3.4, y = { 2, 90 } })
T.register_patch("andesite", { block = "andesite", count = 9, radius = 4.2, y = { 2, 110 } })

print("[Mapgen] Craft & Ruin biomes: plains, forests, taiga, snow, hills, mountains, savanna, desert, badlands, jungle, swamp, basalt hills, saltpeter and sulfur flats, oceans and rivers")
