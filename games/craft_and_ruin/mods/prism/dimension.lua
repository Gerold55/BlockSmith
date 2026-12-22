-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- The Prism Chasm dimension ("prism:chasm"): a vast sunlit cavern-world, Y 0..255 (Craft & Ruin, Dimension II).
--
--   y 168..255   the ROOF: solid rock (the cavern is UNDERGROUND, there is no sky), a forest of hanging stalactite beams, and ancient LIGHT-WELLS: stained-glass lenses (radius 7-11, one per 80-block cell, 90%).
--                Their light is drawn by the engine (lightwells.lua -> sky.set_light_wells), not made of blocks; where it lands the ground rises into a sunlit meadow (the portal arrives in one).
--   y 132..170   FLOATING ISLANDS (one in a 56-block cell, 75%, at two levels): moss-topped rock cones with a grove of gold and teal trees, a giant-mushroom
--                garden, a colonnaded temple or a crystal garden; roots and stalactites hang below; some pour a WATERFALL down to the ground. Islands at the same
--                level are joined by arched stone BRIDGES with parapets and lanterns.
--   y 66..122    the TERRACED GROUND: broad stepped plateaus joined by ramps, rivers and pools at y 72, waterfalls over the terrace edges, sinkholes down into the
--                cavern, in GROVES (dense gold/teal trees) and open meadows. Four surface biomes by climate noise:
--                  1 sun_spire_terraces  Prism-Stone, luminous moss, stepped crystal spires        (cool)
--                  2 gilded_orchard      moss and dirt, Vibrant Heartwood trees with gilded leaves, amber sap, lantern pods, giant mushrooms  (middle)
--                  3 quartz_cataracts    travertine, pearl sand, aqua pools, waterfalls          (wet, and everything below water level)
--                  4 shattered_solarium  pearl sand and white marble ruins: broken colonnades, bronze, solar glass  (warm)
--   aqueducts (a line of 33 blocks of arches carrying a stream), giant crystal formations, sunken temples and geodes are landmarks
--   y 0..64      the UMBRAL UNDER-ROOTS: dark-slate caverns lit by crystals, hanging bio-roots, void quartz veins (biome 5, "umbral_under_roots").
-- Everything is a pure function of (x, z) and the seed: every chunk draws its part of a tree, island, bridge or spire the same way.
-- Tune it from another mod BEFORE the world loads:   PRISM = { water = 72, ceiling = 200, aperture_cell = 96, island_chance = 0.7, ... }  (the keys at the top of this file).
PRISM = PRISM or {}
local P = PRISM
P.water = P.water or 72              -- the level of rivers and pools
P.ceiling = P.ceiling or 168         -- the underside of the roof (it varies up to +8)
P.aperture_cell = P.aperture_cell or 80
P.aperture_chance = P.aperture_chance or 0.9
P.island_cell = P.island_cell or 56
P.island_chance = P.island_chance or 0.75    -- 0 = no floating islands
P.bridge_chance = P.bridge_chance or 0.8     -- of the island pairs that could be joined (same level, close enough)
P.biome_names = { "sun_spire_terraces", "gilded_orchard", "quartz_cataracts", "shattered_solarium", "umbral_under_roots" }
local floor, sqrt, abs, max, min = math.floor, math.sqrt, math.abs, math.max, math.min

local function H(a, b, s)
    local h = (floor(a) * 73856093) ~ (floor(b) * 19349663) ~ (floor(s) * 83492791)
    h = (h ~ (h >> 13)) * 1274126177
    h = h ~ (h >> 16)
    return (h & 0xFFFFFF) / 0x1000000
end
P.hash = H
local function smooth(t) return t * t * (3 - 2 * t) end
local function vnoise(x, z, s)
    local x0, z0 = floor(x), floor(z)
    local fx, fz = smooth(x - x0), smooth(z - z0)
    local a, b, c, d = H(x0, z0, s), H(x0 + 1, z0, s), H(x0, z0 + 1, s), H(x0 + 1, z0 + 1, s)
    return a + (b - a) * fx + (c - a) * fz + (a - b - c + d) * fx * fz
end
local function clamp(v, a, b) return v < a and a or (v > b and b or v) end

-- ---- the skylights --------------------------------------------------------------------------------------------------------------
-- one candidate per cell (P.aperture_cell), jittered so two never touch: its centre and radius (13..21)
local function aperture_of(i, j)
    if H(i, j, 60) >= P.aperture_chance then return nil end
    local S = P.aperture_cell
    local r = 7 + floor(H(i, j, 63) * 5)
    local room = max(0, S - 2 * r - 12)
    return i * S + r + 6 + floor(H(i, j, 61) * room), j * S + r + 6 + floor(H(i, j, 62) * room), r
end
-- the distance (in radii; the rim is ragged) to the nearest skylight, and its centre and radius
local function aperture_near(wx, wz)
    local S = P.aperture_cell
    local cx, cz = floor(wx / S), floor(wz / S)
    local best, bx, bz, br
    for i = cx - 1, cx + 1 do for j = cz - 1, cz + 1 do
        local ax, az, r = aperture_of(i, j)
        if ax then
            local dx, dz = wx - ax, wz - az
            if dx * dx + dz * dz < (r * 2.2) ^ 2 then
                local rr = r * (1 + (vnoise(wx * 0.09, wz * 0.09, 64) - 0.5) * 0.28)     -- a ragged rim
                local d = sqrt(dx * dx + dz * dz) / rr
                if not best or d < best then best, bx, bz, br = d, ax, az, r end
            end
        end
    end end
    return best, bx, bz, br
end
P.aperture_near = aperture_near
-- the centre of the skylight nearest to x, z (the portal arrives under it): ax, az
function P.nearest_aperture(x, z)
    local S = P.aperture_cell
    local ci, cj = floor(x / S), floor(z / S)
    local best, bx, bz
    for i = ci - 3, ci + 3 do for j = cj - 3, cj + 3 do
        local ax, az = aperture_of(i, j)
        if ax then
            local d = (ax - x) ^ 2 + (az - z) ^ 2
            if not best or d < best then best, bx, bz = d, ax, az end
        end
    end end
    return bx, bz
end

-- every lens within `range` blocks of x, z: { {x =, y = (its centre, in the roof), z =, r = radius}, ... }  (used by lightwells.lua)
function P.aperture_list(x, z, range)
    local S = P.aperture_cell
    local out = {}
    for i = floor((x - range) / S), floor((x + range) / S) do for j = floor((z - range) / S), floor((z + range) / S) do
        local ax, az, r = aperture_of(i, j)
        if ax and (ax - x) ^ 2 + (az - z) ^ 2 <= range * range then out[#out + 1] = { x = ax, y = P.ceiling_y(ax, az) - 1, z = az, r = r } end
    end end
    return out
end

-- ---- the land ------------------------------------------------------------------------------------------------------------------
local LEVELS = 7
-- surface height, biome (1..4), and whether it is a river column. Under a skylight the ground rises into a sunlit meadow (a mound out of the water if need be).
function P.column(wx, wz)
    local f = vnoise(wx * 0.005, wz * 0.005, 10) * 0.55 + vnoise(wx * 0.013, wz * 0.013, 11) * 0.3 + vnoise(wx * 0.03, wz * 0.03, 12) * 0.15
    local t = clamp((f - 0.22) / 0.56, 0, 0.999)
    local u = t * LEVELS
    local base = floor(u)
    local ramp = clamp((u - base - 0.55) / 0.45, 0, 1)
    local h = 68 + floor((base + ramp) * 6 + 0.5)
    local rv = abs(vnoise(wx * 0.009, wz * 0.009, 20) - 0.5)
    local river = rv < 0.026
    if river then h = min(h, P.water - 3 + floor(rv / 0.026 * 6)) end
    local lift = 0
    local d = aperture_near(wx, wz)
    if d and d < 1.5 then
        lift = smooth(clamp((1.5 - d) / 0.65, 0, 1))
        local target = P.water + 9
        if h < target then h = floor(h + (target - h) * lift + 0.5) end
        if lift > 0.2 then river = false end
    end
    local wet = vnoise(wx * 0.004, wz * 0.004, 30)
    local tmp = vnoise(wx * 0.004 + 40, wz * 0.004 - 40, 31)
    local biome
    if lift > 0.5 then biome = 2
    elseif wet > 0.6 or h < P.water + 1 then biome = 3
    elseif tmp > 0.62 then biome = 4
    elseif tmp < 0.38 then biome = 1
    else biome = 2 end
    return h, biome, river
end
function P.biome_at(wx, wz, y)
    if y and y < 62 then return "umbral_under_roots" end
    local _, b = P.column(wx, wz)
    return P.biome_names[b]
end
function P.ceiling_y(wx, wz) return P.ceiling + floor(vnoise(wx * 0.02, wz * 0.02, 50) * 8) end
function P.roof_top(wx, wz) return 255 end   -- the cavern is UNDERGROUND: solid rock all the way up; only light comes through the skylights

-- ---- floating islands -----------------------------------------------------------------------------------------------------------
-- one candidate per cell: { x, z, y (the top surface), r, k (0..1), level (0..3), kind, falls (a waterfall), fx, fz (its column) }.
-- Two levels (132 and 146): islands at the same level can be joined by a bridge.
local ISLAND_KINDS = { "grove", "mushrooms", "temple", "crystals" }
local function island_of(i, j)
    if H(i, j, 70) >= P.island_chance then return nil end
    local S = P.island_cell
    local r = 8 + floor(H(i, j, 71) * 8)
    local room = max(0, S - 2 * r - 6)
    local I = { i = i, j = j, r = r, k = H(i, j, 75), level = floor(H(i, j, 74) * 2) }
    I.x = i * S + r + 3 + floor(H(i, j, 72) * room); I.z = j * S + r + 3 + floor(H(i, j, 73) * room)
    I.y = 122 + I.level * 12
    I.kind = ISLAND_KINDS[1 + floor(I.k * 4) % 4]
    I.falls = r >= 10 and H(i, j, 77) < 0.55
    if I.falls then
        local ang = H(i, j, 78) * 6.2832
        I.nx, I.nz = math.cos(ang), math.sin(ang)                 -- outward; the curtain of water runs along the rim (tangent -nz, nx)
        I.fx, I.fz = I.x + I.nx * r * 0.86, I.z + I.nz * r * 0.86
    end
    return I
end
function P.islands_near(x0, z0, x1, z1)
    local S, out = P.island_cell, {}
    for i = floor(x0 / S) - 1, floor(x1 / S) + 1 do for j = floor(z0 / S) - 1, floor(z1 / S) + 1 do
        local I = island_of(i, j)
        if I and I.x + I.r + 2 >= x0 and I.x - I.r - 2 <= x1 and I.z + I.r + 2 >= z0 and I.z - I.r - 2 <= z1 then out[#out + 1] = I end
    end end
    return out
end
-- the bridges that touch x0..x1, z0..z1: pairs of islands at the same level, close enough. { A, B, x0, z0, dx, dz, L } (a unit direction and a length)
function P.bridges_near(x0, z0, x1, z1)
    local isl = P.islands_near(x0 - 48, z0 - 48, x1 + 48, z1 + 48)
    local out = {}
    for a = 1, #isl do for b = a + 1, #isl do
        local A, B = isl[a], isl[b]
        if A.level == B.level then
            local dx, dz = B.x - A.x, B.z - A.z
            local dist = sqrt(dx * dx + dz * dz)
            local gap = dist - 0.75 * (A.r + B.r)
            if gap >= 4 and gap <= 34 and H(A.i * 7 + B.i, A.j * 13 + B.j, 79) < P.bridge_chance then
                dx, dz = dx / dist, dz / dist
                local bx0, bz0 = A.x + dx * A.r * 0.75, A.z + dz * A.r * 0.75
                local lo, hi = min(bx0, bx0 + dx * gap) - 3, max(bx0, bx0 + dx * gap) + 3
                local lo2, hi2 = min(bz0, bz0 + dz * gap) - 3, max(bz0, bz0 + dz * gap) + 3
                if hi >= x0 and lo <= x1 and hi2 >= z0 and lo2 <= z1 then
                    out[#out + 1] = { A = A, B = B, x0 = bx0, z0 = bz0, dx = dx, dz = dz, L = gap, y = A.y, wood = H(A.i * 3 + B.i, A.j * 5 + B.j, 88) < 0.55 }
                end
            end
        end
    end end
    return out
end

-- ---- ids (the generator thread has engine.get_block_id) ---------------------------------------------------------------------------
local B
local function ids()
    if B then return B end
    local function id(n) local v = engine.get_block_id(n); return (v and v ~= 0) and v or nil end
    B = { air = id("air") or 0, water = id("water"), fwater = id("flowing_water"), dirt = id("dirt") or id("stone"),
        stone = id("prism:stone"), lime = id("prism:limestone"), trav = id("prism:travertine"), sand = id("prism:pearl_sand"), marble = id("prism:marble"),
        slate = id("prism:slate"), broot = id("prism:bio_root_stone"), vquartz = id("prism:void_quartz"), bronze = id("prism:bronze"), mbrick = id("prism:moss_brick"),
        moss = id("prism:moss"), solar = id("prism:solar_glass"), gilded = id("prism:gilded_glass"), aqua = id("prism:aqua_glass"), refr = id("prism:refracting"),
        heart = id("prism:heartwood"), leaves = id("prism:gilded_canopy"), cyan = id("prism:cyan_canopy"), cascade = id("prism:cascade"), violet = id("prism:violet_canopy"), lens_rose = id("prism:lens_rose"), lens_violet = id("prism:lens_violet"), lens_blue = id("prism:lens_blue"), lens_cyan = id("prism:lens_cyan"), lens_green = id("prism:lens_green"), lens_gold = id("prism:lens_gold"), bark = id("prism:dark_bark"), obs = id("obsidian"), lava = id("lava"), sap = id("prism:amber_sap"), pods = id("prism:lantern_pods"),
        capm = id("prism:cap_magenta"), capo = id("prism:cap_orange"), capc = id("prism:cap_cyan"), stem = id("prism:stem"),
        vine = id("prism:vine"), skylight = id("prism:skylight"), bedrock = id("bedrock"), planks = id("planks_dark_oak"), shaft = id("prism:shaft"), shaft_rose = id("prism:shaft_rose"), shaft_violet = id("prism:shaft_violet"), shaft_blue = id("prism:shaft_blue"), shaft_cyan = id("prism:shaft_cyan"), shaft_green = id("prism:shaft_green"), cam = id("prism:crystal_amethyst"), caq = id("prism:crystal_aqua"), cros = id("prism:crystal_rose"), roots = id("prism:roots"), cluster = id("prism:cluster"), beam = id("prism:beam"), pylon = id("prism:pylon") }
    for k, v in pairs(B) do if v == nil then B[k] = B.stone or 1 end end
    return B
end

-- ---- trees and mushrooms (one candidate per 11x11 cell; each chunk places the part inside it) -------------------------------------------
-- Groves (a slow noise) hold the trees thickly; between them are open meadows; nothing grows under a skylight (the meadow there is kept clear for the portal).
local TREE_CELL = 11
local TC, TCn = {}, 0
local function tree_of(i, j)          -- the tree of cell (i, j): { x, z, gy, kind, h, R, cap }
    local key = i * 100003 + j
    local c = TC[key]
    if c ~= nil then return c or nil end
    local x, z = i * TREE_CELL + floor(H(i, j, 80) * TREE_CELL), j * TREE_CELL + floor(H(i, j, 81) * TREE_CELL)
    local gy, biome, river = P.column(x, z)
    local t = nil
    local ad = aperture_near(x, z)
    if not (river or gy <= P.water + 1 or (ad and ad < 1.0)) then
        local g = vnoise(x * 0.018, z * 0.018, 55)
        local p = (g > 0.52) and 1.0 or ((g > 0.40) and 0.35 or 0.06)
        local r = H(i, j, 82)
        if biome == 2 then
            if r < 0.5 * p then t = { x = x, z = z, gy = gy, kind = "tree", h = 9 + floor(H(i, j, 83) * 8), R = 5.4, amber = H(i, j, 88) < 0.5, fol = floor(H(i, j, 89) * 3) }
            elseif r < 0.66 * p then t = { x = x, z = z, gy = gy, kind = "mushroom", h = 5 + floor(H(i, j, 83) * 6), R = 3 + floor(H(i, j, 84) * 3), cap = floor(H(i, j, 85) * 3) } end
        elseif biome == 1 and r < 0.12 then
            t = { x = x, z = z, gy = gy, kind = "spire", h = 8 + floor(H(i, j, 83) * 12), R = 3 }
        elseif (biome == 3 or biome == 4) and r < 0.06 then
            t = { x = x, z = z, gy = gy, kind = "mushroom", h = 4 + floor(H(i, j, 83) * 4), R = 3, cap = 2 }
        end
    end
    if TCn > 6000 then TC, TCn = {}, 0 end
    TC[key] = t or false; TCn = TCn + 1
    return t
end

-- the blocks one feature (a tree, mushroom or spire table t) has in the column wx, wz, as { y, id } added to out. `ground` is that column's surface.
local function feature_column(t, wx, wz, ground, out)
    local Bk = ids()
    local dx, dz = wx - t.x, wz - t.z
    local d2 = dx * dx + dz * dz
    if t.kind == "tree" then
        -- Gilded Orchard trees: a thick 2x2 trunk of dark striped bark with a root flare, a stepped dome of amber OR cyan foliage
        -- (each tree has one colour; neighbours differ, so the grove is two-coloured), glowing lantern fruit hanging underneath
        local tx, tz = dx, dz                              -- (0..1 = the trunk)
        local trunk = tx >= 0 and tx <= 1 and tz >= 0 and tz <= 1
        if trunk then for y = t.gy + 1, t.gy + t.h do out[#out + 1] = { y, Bk.bark } end end
        if not trunk and tx >= -1 and tx <= 2 and tz >= -1 and tz <= 2 and not ((tx == -1 or tx == 2) and (tz == -1 or tz == 2)) then
            out[#out + 1] = { t.gy + 1, Bk.bark }          -- root flare
        end
        local fx, fz = tx - 0.5, tz - 0.5
        local rr = sqrt(fx * fx + fz * fz)
        local fol = (t.fol == 2) and Bk.violet or (t.amber and Bk.leaves or Bk.cyan)
        local R0 = t.R or 5.4
        local tiers = { R0, R0 - 0.4, R0 - 1.2, R0 - 2.4, R0 - 3.8 }
        local lowest = nil
        for k, R in ipairs(tiers) do
            local y = t.gy + t.h + k - 1
            if rr <= R and y > ground and not (trunk and y <= t.gy + t.h) then
                out[#out + 1] = { y, (H(wx, wz + y * 7, 84) < 0.06) and Bk.sap or fol }
                if k == 1 or k == 2 then lowest = lowest and min(lowest, y) or y end
            end
        end
        if lowest and rr > 2.2 and H(wx, wz, 86) < 0.14 then
            for y = lowest - 1, lowest - 1 - floor(1 + H(wx, wz, 87) * 2), -1 do if y > ground then out[#out + 1] = { y, Bk.pods } end end
        end
    elseif t.kind == "mushroom" then
        local cap = (t.cap == 0 and Bk.capm) or (t.cap == 1 and Bk.capo) or Bk.capc
        if d2 == 0 then for y = t.gy + 1, t.gy + t.h do out[#out + 1] = { y, Bk.stem } end end
        local cy = t.gy + t.h + 1
        for y = cy - 1, cy + 1 do
            if d2 + (y - cy) ^ 2 * 3.2 <= t.R * t.R and (y >= cy or d2 > 1) and y > ground then out[#out + 1] = { y, cap } end
        end
    elseif t.kind == "spire" then
        local k = max(abs(dx), abs(dz))
        local top = t.h - k * 3
        if k <= 3 and top > 0 then
            for y = t.gy + 1, t.gy + top do out[#out + 1] = { y, (y == t.gy + top and k == 0) and Bk.cluster or Bk.stone } end
        end
    end
end
-- every block of structure features at one column, as a list of { y, id }  (`ground` is this column's surface)
local function feature_blocks(wx, wz, ground, biome, out)
    local ci, cj = floor(wx / TREE_CELL), floor(wz / TREE_CELL)
    for i = ci - 1, ci + 1 do for j = cj - 1, cj + 1 do
        local t = tree_of(i, j)
        if t then feature_column(t, wx, wz, ground, out) end
    end end
end

-- ---- giant crystals: a cell of 32x32 may hold a formation (a tall spike with two smaller ones leaning against it) -----------------
local function crystal_height(wx, wz)
    local S = 32
    local ci, cj = floor(wx / S), floor(wz / S)
    if H(ci, cj, 120) > 0.6 then return nil end
    local mx, mz = ci * S + 8 + floor(H(ci, cj, 121) * (S - 16)), cj * S + 8 + floor(H(ci, cj, 122) * (S - 16))
    local hmax = 9 + floor(H(ci, cj, 123) * 15)
    local kind = floor(H(ci, cj, 124) * 3)
    local best = 0
    local sites = { { mx, mz, hmax, 4.2 }, { mx + 4, mz + 2, floor(hmax * 0.6), 3.0 }, { mx - 3, mz - 3, floor(hmax * 0.45), 2.4 }, { mx + 1, mz - 5, floor(hmax * 0.35), 2.0 } }
    for _, st in ipairs(sites) do
        local d = sqrt((wx - st[1]) ^ 2 + (wz - st[2]) ^ 2)
        if d < st[4] then
            local hh = floor(st[3] * (1 - d / st[4]) ^ 0.9 + 0.5)
            if hh > best then best = hh end
        end
    end
    if best < 1 then return nil end
    return best, kind
end

-- ---- sunken temples: a cell of 64x64 may hold a colonnaded pavilion on a stepped platform (11x11), left half-ruined -----------------
local function temple_site(wx, wz)
    local S = 64
    local ci, cj = floor(wx / S), floor(wz / S)
    if H(ci, cj, 130) > 0.5 then return nil end
    local tx, tz = ci * S + 12 + floor(H(ci, cj, 131) * (S - 24)), cj * S + 12 + floor(H(ci, cj, 132) * (S - 24))
    local dx, dz = wx - tx, wz - tz
    if dx < -5 or dx > 5 or dz < -5 or dz > 5 then return nil end
    local gh, gb, gr = P.column(tx, tz)
    if gr or gb == 3 or gh <= P.water + 3 then return nil end
    return dx, dz, gh, ci, cj
end

-- ---- geodes: a cell of 48x48 (and a height band) may hold a hollow sphere of slate lined with amethyst, with a glowing heart ------------------
local function geode_near(wx, wz)
    local S = 48
    local ci, cj = floor(wx / S), floor(wz / S)
    for i = ci - 1, ci + 1 do for j = cj - 1, cj + 1 do
        if H(i, j, 160) < 0.55 then
            local gx, gz = i * S + 6 + floor(H(i, j, 161) * (S - 12)), j * S + 6 + floor(H(i, j, 162) * (S - 12))
            if (wx - gx) ^ 2 + (wz - gz) ^ 2 <= 25 then return gx, gz, 16 + floor(H(i, j, 163) * 26), 3.2 + H(i, j, 164) * 1.6 end
        end
    end end
end
-- ---- the aqueduct: a cell of 96x96 may hold a line of arches 33 long carrying a stream between two terraces -----------------------------
local function aqueduct_at(wx, wz)
    local S = 96
    local ci, cj = floor(wx / S), floor(wz / S)
    if H(ci, cj, 170) > 0.45 then return nil end
    local sx, sz = ci * S + 8 + floor(H(ci, cj, 171) * (S - 52)), cj * S + 8 + floor(H(ci, cj, 172) * (S - 20))
    local u, v = wx - sx, wz - sz
    if u < 0 or u > 32 or v < 0 or v > 2 then return nil end
    for k = 0, 2 do      -- none under a skylight (the sunlit meadow, and the portal in it, are kept clear)
        local d = aperture_near(sx + k * 16, sz + 1)
        if d and d < 1.9 then return nil end
    end
    return u, v, P.water + 15
end

-- ---- rock pillars: great columns of cave rock from the ground to the roof, flared at both ends (a cell of 44x44 may hold one) ---------------
local function pillar_at(wx, wz, h)
    local S = 44
    local ci, cj = floor(wx / S), floor(wz / S)
    for i = ci - 1, ci + 1 do for j = cj - 1, cj + 1 do
        if H(i, j, 180) < 0.2 then
            local px, pz = i * S + 10 + floor(H(i, j, 181) * (S - 20)), j * S + 10 + floor(H(i, j, 182) * (S - 20))
            local dx, dz = wx - px, wz - pz
            local r0 = 3 + H(i, j, 183) * 2.5
            if dx * dx + dz * dz < (r0 * 2.0) ^ 2 then
                local ad = aperture_near(px, pz)
                if not (ad and ad < 2.0) then
                    local rough = 1 + (vnoise(wx * 0.2, wz * 0.2, 184) - 0.5) * 0.5
                    return sqrt(dx * dx + dz * dz) / (r0 * rough), r0
                end
            end
        end
    end end
end
-- ---- ziggurats: a stepped limestone temple-mountain with a colonnade and a shrine on top (a cell of 128x128 may hold one; 31 wide, 8 steps) ----
local ZH = 15
local function ziggurat_at(wx, wz)
    local S = 128
    local ci, cj = floor(wx / S), floor(wz / S)
    if H(ci, cj, 190) > 0.55 then return nil end
    local zx, zz = ci * S + 20 + floor(H(ci, cj, 191) * (S - 40)), cj * S + 20 + floor(H(ci, cj, 192) * (S - 40))
    local dx, dz = wx - zx, wz - zz
    if abs(dx) > ZH or abs(dz) > ZH then return nil end
    local gh, gb, gr = P.column(zx, zz)
    if gr or gh <= P.water + 1 then return nil end
    local ad = aperture_near(zx, zz)
    if ad and ad < 2.2 then return nil end
    return dx, dz, gh
end

-- ---- the chunk ------------------------------------------------------------------------------------------------------------------
local function generate(chunk, cx, cz, seed)
    local Bk = ids()
    local gx0, gz0 = cx * 16, cz * 16
    local WATER = P.water
    local islands = P.islands_near(gx0, gz0, gx0 + 15, gz0 + 15)
    local bridges = (P.island_chance > 0) and P.bridges_near(gx0, gz0, gx0 + 15, gz0 + 15) or {}
    local feats = {}
    for x = 0, 15 do for z = 0, 15 do
        local wx, wz = gx0 + x, gz0 + z
        local h, biome, river = P.column(wx, wz)
        -- sinkholes down into the under-roots
        local sink = false
        do
            local S = 64
            local ci, cj = floor(wx / S), floor(wz / S)
            for i = ci - 1, ci + 1 do for j = cj - 1, cj + 1 do
                if H(i, j, 90) < 0.5 then
                    local sx, sz = i * S + 10 + floor(H(i, j, 91) * (S - 20)), j * S + 10 + floor(H(i, j, 92) * (S - 20))
                    local sr = 3.2 + H(i, j, 93) * 2
                    local gh = P.column(sx, sz)
                    if gh > WATER + 2 and (wx - sx) ^ 2 + (wz - sz) ^ 2 <= sr * sr then sink = true end
                end
            end end
        end
        -- surface and sub-surface blocks
        local top, sub
        if biome == 1 then top = (H(wx, wz, 94) > 0.18) and Bk.moss or Bk.stone; sub = Bk.dirt
        elseif biome == 2 then top = Bk.moss; sub = Bk.dirt
        elseif biome == 3 then top = (h <= WATER + 1) and Bk.sand or ((vnoise(wx * 0.06, wz * 0.06, 41) > 0.45) and Bk.moss or Bk.trav); sub = Bk.trav
        else top = (vnoise(wx * 0.05, wz * 0.05, 42) > 0.5) and Bk.moss or Bk.sand; sub = Bk.trav end
        if river then top = Bk.sand end
        -- the cavern below (y 6..58) and its floor
        local open = {}
        for y = 6, 58 do
            local n = vnoise(wx * 0.035 + y * 0.06, wz * 0.035 - y * 0.045, 71) * 0.6 + vnoise(wx * 0.09 - y * 0.05, wz * 0.09 + y * 0.07, 72) * 0.4
            local hall = (y >= 10 and y <= 34) and vnoise(wx * 0.02, wz * 0.02, 73) > 0.46
            open[y] = (n > 0.52) or hall
        end
        for y = 0, h do
            local id
            if y <= 5 then id = (H(wx, wz + y * 5, 95) < 0.05) and Bk.vquartz or Bk.slate
            elseif y <= 58 then
                if open[y] then id = nil
                else id = (H(wx + y, wz, 96) < 0.04 and Bk.vquartz) or (H(wx, wz + y, 97) < 0.12 and Bk.broot) or Bk.slate end
            elseif y <= 63 then id = Bk.slate
            elseif y == h then id = top
            elseif y >= h - 3 then id = sub
            else id = (y >= 64 and ((floor(y / 3) % 2 == 0) and Bk.trav or Bk.lime)) or Bk.slate end
            if sink and y >= 59 and y <= h then id = nil end
            if id then chunk:set_block(x, y, z, id) end
        end
        if sink then
            for y = 59, h do chunk:set_block(x, y, z, Bk.air) end
            if h >= 62 then chunk:set_block(x, h, z, Bk.air) end
        end
        -- geodes
        do
            local gx, gz, gy, gr = geode_near(wx, wz)
            if gx then
                for y = max(7, floor(gy - gr)), min(58, floor(gy + gr)) do
                    local d = sqrt((wx - gx) ^ 2 + (wz - gz) ^ 2 + (y - gy) ^ 2)
                    if d <= gr + 1.2 and not sink then
                        local id = (d > gr) and Bk.slate or ((d > gr - 1.1) and Bk.cam or ((d < 1.2) and Bk.pods or Bk.air))
                        chunk:set_block(x, y, z, id); open[y] = (id == Bk.air)
                    end
                end
            end
        end
        -- magma rivers through the under-roots (the Prism Underworld): a channel of lava 4 deep with a crust of obsidian basalt
        do
            local lr = abs(vnoise(wx * 0.012, wz * 0.012, 150) - 0.5)
            if lr < 0.036 and Bk.lava and not sink and h > 40 then
                for y = 8, 11 do chunk:set_block(x, y, z, Bk.lava); open[y] = false end
                for y = 12, 19 do chunk:set_block(x, y, z, Bk.air); open[y] = true end
                chunk:set_block(x, 7, z, Bk.obs)
                if lr > 0.027 then chunk:set_block(x, 11, z, Bk.obs); chunk:set_block(x, 12, z, Bk.obs); open[12] = false end
            end
        end
        -- cavern decoration: crystals on the floor, bio-roots from the roof
        for y = 7, 58 do
            if open[y] then
                if not open[y - 1] and y - 1 > 5 and H(wx, wz + y, 98) < 0.035 then chunk:set_block(x, y, z, Bk.cluster)
                elseif y < 58 and not open[y + 1] and H(wx + y, wz, 99) < 0.12 then
                    chunk:set_block(x, y, z, Bk.roots)
                    if H(wx, wz, 100) < 0.4 and open[y - 1] then chunk:set_block(x, y - 1, z, Bk.roots) end
                end
            end
        end
        -- water: rivers and pools
        if h < WATER then for y = h + 1, WATER do chunk:set_block(x, y, z, Bk.water) end end
        -- waterfalls over terrace edges: the lowest neighbour is 3+ blocks down
        if not river and h > WATER + 2 and H(wx, wz, 101) < (biome == 3 and 0.09 or 0.012) then
            for _, d in ipairs({ { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }) do
                local nh = P.column(wx + d[1], wz + d[2])
                if nh <= h - 3 and (x + d[1] >= 0 and x + d[1] <= 15 and z + d[2] >= 0 and z + d[2] <= 15) then
                    chunk:set_block(x, h, z, Bk.water)
                    for y = max(nh + 1, WATER), h do chunk:set_block_with_meta(x + d[1], y, z + d[2], Bk.fwater, 8) end
                    break
                end
            end
        end
        -- sunken temples (they take the ground over: foundations are filled, anything above the floor is carved away)
        local tdx, tdz, tg, tci, tcj = temple_site(wx, wz)
        if tdx and not sink then
            local ring = max(abs(tdx), abs(tdz))
            local top = (ring == 5 and tg) or (ring == 4 and tg + 1) or tg + 2
            for y = h + 1, top - 1 do chunk:set_block(x, y, z, Bk.lime) end
            for y = top + 1, max(h, top + 12) do chunk:set_block(x, y, z, Bk.air) end
            local tile = (ring == 5 and Bk.lime) or (ring == 4 and Bk.trav) or ((H(wx, wz, 133) < 0.3) and Bk.mbrick or (((tdx + tdz) % 2 == 0) and Bk.marble or Bk.lime))
            chunk:set_block(x, top, z, tile)
            local y0 = tg + 3
            local pillar = (abs(tdx) == 3 and (tdz == -3 or tdz == -1 or tdz == 1 or tdz == 3)) or (abs(tdz) == 3 and (tdx == -1 or tdx == 1))
            if pillar then
                local ch = (H(wx, wz, 134) < 0.7) and 5 or (2 + floor(H(wx, wz, 135) * 3))
                for y = y0, y0 + ch - 1 do chunk:set_block(x, y, z, Bk.marble) end
                if ch == 5 then chunk:set_block(x, y0 + 5, z, Bk.bronze) end
            elseif abs(tdx) <= 3 and abs(tdz) <= 3 and H(floor(wx / 2), floor(wz / 2), 136) < 0.55 then
                local roof_ok = abs(tdx) == 3 or abs(tdz) == 3 or true
                if roof_ok then chunk:set_block(x, y0 + 6, z, (H(wx, wz, 137) < 0.2) and Bk.gilded or Bk.lime) end
            end
            if tdx == 0 and tdz == 0 then
                chunk:set_block(x, y0, z, Bk.bronze); chunk:set_block(x, y0 + 1, z, Bk.solar); chunk:set_block(x, y0 + 2, z, Bk.sap)
            end
            if ring <= 2 and tdx ~= 0 and H(wx, wz, 138) < 0.1 then chunk:set_block(x, y0, z, Bk.cluster) end
        end
        -- the aqueduct: pillars every 6 blocks, arches between them, a deck with a stream in the middle
        do
            local au, av, ay = aqueduct_at(wx, wz)
            if au and h < ay - 2 and not sink then
                local pillar = (au % 6 <= 1) and (av == 0 or av == 2)
                if pillar then for y = h + 1, ay - 1 do chunk:set_block(x, y, z, Bk.trav) end end
                if not pillar and (au % 6 ~= 0 or true) then chunk:set_block(x, ay - 1, z, Bk.lime); if au % 6 == 2 or au % 6 == 5 then chunk:set_block(x, ay - 2, z, Bk.lime) end end
                if av == 1 then chunk:set_block(x, ay, z, Bk.water) else chunk:set_block(x, ay, z, Bk.trav); chunk:set_block(x, ay + 1, z, (au % 6 == 0) and Bk.bronze or Bk.lime) end
            end
        end
        -- surface features: trees, mushrooms, spires, ruins, crystals
        local ground = max(h, (h < WATER) and WATER or h)
        if h > WATER + 1 and not sink and not tdx then
            for k in pairs(feats) do feats[k] = nil end
            feature_blocks(wx, wz, h, biome, feats)
            for _, f in ipairs(feats) do chunk:set_block(x, f[1], z, f[2]) end
            local r = H(wx, wz, 102)
            if biome == 4 then
                local patch = vnoise(wx * 0.03, wz * 0.03, 40)
                if patch > 0.5 then
                    if (wx % 6 == 3 and wz % 6 == 3) and H(wx, wz, 103) < 0.85 then
                        local ph = 3 + floor(H(wx, wz, 104) * 4)
                        for y = h + 1, h + ph do chunk:set_block(x, y, z, Bk.marble) end
                        if H(wx, wz, 105) < 0.6 then chunk:set_block(x, h + ph + 1, z, Bk.lime) end
                        chunk:set_block(x, h, z, Bk.bronze)
                    elseif (wx % 6 == 3 or wz % 6 == 3) and H(wx, wz, 106) < 0.35 then
                        chunk:set_block(x, h, z, Bk.marble)
                        if H(wx, wz, 107) < 0.12 then chunk:set_block(x, h + 1, z, Bk.solar) end
                    elseif r < 0.12 then chunk:set_block(x, h, z, Bk.marble) end
                end
            end
            local cprob = (biome == 1 and 0.02) or (biome == 3 and 0.006) or 0.004
            if r > 0.5 and H(wx, wz, 108) < cprob and #feats == 0 then chunk:set_block(x, h + 1, z, Bk.cluster) end
            if #feats == 0 then
                local ch, kind = crystal_height(wx, wz)
                if ch and biome ~= 3 or (ch and biome == 3 and H(wx, wz, 125) < 0.5) then
                    local cid = (kind == 0 and Bk.cam) or (kind == 1 and Bk.caq) or Bk.cros
                    for y = h + 1, h + ch do chunk:set_block(x, y, z, cid) end
                end
            end
        end
        -- cave-rock pillars (ground to roof) and ziggurats
        do
            local pd, pr = pillar_at(wx, wz, h)
            if pd then
                local gy = max(h, WATER)
                local cyy = P.ceiling_y(wx, wz)
                for y = gy, cyy do
                    local t = (y - gy) / max(1, cyy - gy)
                    local flare = 0.8 + 0.9 * (2 * t - 1) ^ 2
                    if pd * 1.0 <= flare * 1.0 / 1.0 and pd < flare then
                        chunk:set_block(x, y, z, (H(wx, y, 185) < 0.08) and Bk.slate or ((floor(y / 4) % 2 == 0) and Bk.trav or Bk.lime))
                    end
                end
                if pd < 0.9 and H(wx, wz, 186) < 0.12 then
                    local gyy = gy + 1
                    for k = 0, 3 do chunk:set_block(x, gyy + 20 + k, z, Bk.moss) end
                end
            end
            local zdx, zdz, zg = ziggurat_at(wx, wz)
            if zdx and not sink then
                local ring = max(abs(zdx), abs(zdz))
                local step = floor((ZH - ring) / 2)
                local topy = zg + 1 + step
                for y = h + 1, topy - 1 do chunk:set_block(x, y, z, Bk.lime) end
                if topy > h then
                    chunk:set_block(x, topy, z, (ring % 2 == 0) and Bk.trav or Bk.marble)
                    for y = topy + 1, topy + 9 do chunk:set_block(x, y, z, Bk.air) end
                end
                local y0 = topy + 1
                if ring == ZH - 2 and (zdx + zdz) % 2 == 0 and step == 0 then          -- colonnade on the lowest terrace
                    for y = y0, y0 + 3 do chunk:set_block(x, y, z, Bk.marble) end
                    chunk:set_block(x, y0 + 4, z, Bk.bronze)
                end
                if ring == 1 and abs(zdx) == 1 and abs(zdz) == 1 then                    -- the shrine: four pillars, a roof, a crystal
                    for y = y0, y0 + 3 do chunk:set_block(x, y, z, Bk.marble) end
                end
                if ring <= 1 then chunk:set_block(x, y0 + 4, z, Bk.lime) end
                if zdx == 0 and zdz == 0 then chunk:set_block(x, y0, z, Bk.bronze); chunk:set_block(x, y0 + 1, z, Bk.cam); chunk:set_block(x, y0 + 2, z, Bk.cam); chunk:set_block(x, y0 + 5, z, Bk.cluster) end
                if ring == 6 and zdx == 0 then for y = y0, y0 + 1 do chunk:set_block(x, y, z, Bk.sap) end end   -- lanterns
            end
        end
        -- the roof: a thin slab with huge skylights. Round a skylight: a mossy lip on top, leaves hanging under it, and the rainbow pillar of light (slats of shaft)
        local cy = P.ceiling_y(wx, wz)
        local top = P.roof_top(wx, wz)
        local d, ax, az, ar = aperture_near(wx, wz)
        do
            -- The roof is ALWAYS solid. A "skylight" is an ancient light-well: a recessed lens set flush into the rock, from the middle out a glowing Solar Glass core,
            -- a ring of Gilded Glass, a Bronze Trim ring and a carved Limestone bezel (d is the distance in radii). Nothing opens to the outside.
            local lens = d and d < 1.0
            local lipped = d and d < 1.25
            for y = cy, top do
                local id = (y >= 250) and Bk.bedrock or ((y > cy + 3) and Bk.lime or Bk.trav)
                if lipped and y <= cy + 1 then id = Bk.lime end
                if lens and y <= cy + 1 then
                    -- from the middle out: a Solar Glass eye, a ring of STAINED GLASS in six hues (eight bronze spokes between the panes), a Bronze Trim ring,
                    -- a limestone bezel and a travertine rim. (like the big stained-glass rose windows of the concept art)
                    local ang = math.atan(wz - az, wx - ax)
                    local sector = floor((ang + 3.1416) / 6.2832 * 12)
                    local lens_hues = { Bk.lens_rose, Bk.lens_violet, Bk.lens_blue, Bk.lens_cyan, Bk.lens_green, Bk.lens_gold }
                    if d < 0.30 then id = Bk.solar
                    elseif d < 0.72 then
                        local sa = ((ang + 3.1416) / 6.2832 * 12) % 1
                        id = (sa < 0.12 or sa > 0.88 or (d > 0.5 and d < 0.54)) and Bk.bronze or lens_hues[(sector + floor(d * 4)) % 6 + 1]
                    elseif d < 0.80 then id = Bk.bronze
                    elseif d < 0.92 then id = Bk.lime
                    else id = Bk.trav end
                    if y == cy + 1 and d >= 0.72 then id = Bk.lime end
                end
                chunk:set_block(x, y, z, id)
            end
            if lens and d >= 0.88 then chunk:set_block(x, cy - 1, z, Bk.lime) end         -- the bezel stands a block proud of the roof
            if lipped and not lens then      -- leaves and vines hanging from the bezel
                local r = H(wx, wz, 109)
                if r < 0.4 then for k = 1, 2 + floor(H(wx, wz, 111) * 4) do chunk:set_block(x, cy - k, z, (r < 0.2) and Bk.cyan or Bk.leaves) end end
            elseif not d or d > 1.4 then     -- stalactites: a forest of 2x2 hanging stone beams, thickest round the lenses (like the concept art)
                local near = d and d < 3.4
                local c2x, c2z = floor(wx / 2), floor(wz / 2)
                if H(c2x, c2z, 110) < (near and 0.34 or 0.06) then
                    local len = 5 + floor(H(c2x, c2z, 111) ^ 1.6 * (near and 30 or 18)) - floor(H(wx, wz, 128) * 3)
                    for k = 1, len do chunk:set_block(x, cy - k, z, (k > len - 2) and Bk.lime or ((floor(k / 5) % 2 == 0) and Bk.trav or Bk.lime)) end
                end
            end
        end
        -- (the light itself is not made of blocks any more: lightwells.lua feeds the lenses to the engine's volumetric light-well shader)
        -- floating islands: a rock cone, dirt and moss on top, then what the island holds
        for _, I in ipairs(islands) do
            local dx, dz = wx - I.x, wz - I.z
            local dd = sqrt(dx * dx + dz * dz)
            local edge = I.r * (0.84 + 0.3 * vnoise(wx * 0.12, wz * 0.12, 112))
            if dd <= edge then
                local u = dd / edge
                local depth = floor((1 - u ^ 1.7) * I.r * 1.15) + 2
                for y = I.y - depth, I.y - 1 do
                    chunk:set_block(x, y, z, (y >= I.y - 2) and Bk.dirt or ((H(wx, y, 113) < 0.12) and Bk.mbrick or ((H(wx, y, 119) < 0.1) and Bk.broot or Bk.stone)))
                end
                chunk:set_block(x, I.y, z, (H(wx, wz, 120) < 0.12) and Bk.sand or Bk.moss)
                local under = I.y - depth - 1
                if u > 0.55 and H(wx, wz, 114) < 0.12 then
                    for y = under, under - floor(1 + H(wx, wz, 115) * 4), -1 do chunk:set_block(x, y, z, Bk.vine) end
                elseif u < 0.6 and H(wx, wz, 118) < 0.07 then
                    for y = under, under - floor(3 + H(wx, wz, 121) * 6), -1 do chunk:set_block(x, y, z, (y < under - 3) and Bk.lime or Bk.trav) end
                elseif u < 0.5 and H(wx, wz, 122) < 0.05 then
                    chunk:set_block(x, under, z, Bk.roots)
                end
                -- the island's own wonder
                for k in pairs(feats) do feats[k] = nil end
                if I.kind == "grove" then
                    local list = { { 0, 0, 9 + floor(I.k * 20) % 6, 5.4 }, { floor(I.r * 0.55), -floor(I.r * 0.3), 6 + floor(I.k * 50) % 3, 4.2 }, { -floor(I.r * 0.5), floor(I.r * 0.4), 6 + floor(I.k * 70) % 3, 4.2 } }
                    for n, tr in ipairs(list) do
                        if n == 1 or I.r >= 11 or n == 2 then
                            feature_column({ x = I.x + tr[1], z = I.z + tr[2], gy = I.y, kind = "tree", h = tr[3], R = tr[4], amber = ((I.i + I.j + n) % 2 == 0), fol = (I.i * 2 + I.j + n) % 3 }, wx, wz, I.y, feats)
                        end
                    end
                elseif I.kind == "mushrooms" then
                    feature_column({ x = I.x, z = I.z, gy = I.y, kind = "mushroom", h = 7 + floor(I.k * 40) % 4, R = 5 + floor(I.k * 30) % 2, cap = (I.i + I.j) % 3 }, wx, wz, I.y, feats)
                    feature_column({ x = I.x + floor(I.r * 0.55), z = I.z - floor(I.r * 0.35), gy = I.y, kind = "mushroom", h = 4, R = 3, cap = (I.i + I.j + 1) % 3 }, wx, wz, I.y, feats)
                    feature_column({ x = I.x - floor(I.r * 0.5), z = I.z + floor(I.r * 0.4), gy = I.y, kind = "mushroom", h = 3, R = 3, cap = (I.i + I.j + 2) % 3 }, wx, wz, I.y, feats)
                elseif I.kind == "crystals" then
                    local ring = { { 0, 0, 14 }, { 4, 2, 9 }, { -3, 3, 8 }, { 2, -4, 7 }, { -4, -2, 6 } }
                    for n, c in ipairs(ring) do
                        local cd = sqrt((wx - I.x - c[1]) ^ 2 + (wz - I.z - c[2]) ^ 2)
                        if cd < 2.6 then
                            local hh = floor((c[3] + floor(I.k * 11)) * (1 - cd / 2.6) ^ 0.9 + 0.5)
                            local cid = ((I.i + n) % 3 == 0 and Bk.cam) or ((I.i + n) % 3 == 1 and Bk.caq) or Bk.cros
                            for y = I.y + 1, I.y + hh do feats[#feats + 1] = { y, cid } end
                        end
                    end
                elseif I.kind == "temple" and dd <= 6.5 then
                    local tdx, tdz = dx, dz
                    local ring = max(abs(tdx), abs(tdz))
                    if ring <= 5 then
                        feats[#feats + 1] = { I.y, (ring == 5 and Bk.lime) or (ring == 4 and Bk.trav) or (((tdx + tdz) % 2 == 0) and Bk.marble or Bk.lime) }
                        local y0 = I.y + 1
                        local pillar = (abs(tdx) == 3 and (tdz == -3 or tdz == -1 or tdz == 1 or tdz == 3)) or (abs(tdz) == 3 and (tdx == -1 or tdx == 1))
                        if pillar then
                            local ch = (H(wx, wz, 134) < 0.75) and 5 or (2 + floor(H(wx, wz, 135) * 3))
                            for y = y0, y0 + ch - 1 do feats[#feats + 1] = { y, Bk.marble } end
                            if ch == 5 then feats[#feats + 1] = { y0 + 5, Bk.bronze } end
                        elseif abs(tdx) <= 3 and abs(tdz) <= 3 and H(floor(wx / 2), floor(wz / 2), 136) < 0.5 then
                            feats[#feats + 1] = { y0 + 6, (H(wx, wz, 137) < 0.2) and Bk.gilded or Bk.lime }
                        end
                        if tdx == 0 and tdz == 0 then
                            feats[#feats + 1] = { y0, Bk.bronze }; feats[#feats + 1] = { y0 + 1, Bk.solar }; feats[#feats + 1] = { y0 + 2, Bk.sap }
                        end
                    end
                end
                if #feats == 0 and u > 0.25 and H(wx, wz, 117) < 0.025 then feats[#feats + 1] = { I.y + 1, Bk.cluster } end
                for _, f in ipairs(feats) do chunk:set_block(x, f[1], z, f[2]) end
            end
            -- the waterfall: a curtain of water 3 wide on the island's lip, falling from there to the ground (or the lake)
            if I.falls then
                local rx, rz = wx - I.fx, wz - I.fz
                local along, across = rx * -I.nz + rz * I.nx, rx * I.nx + rz * I.nz
                if abs(along) <= 1.5 and abs(across) <= 0.7 then
                    chunk:set_block(x, I.y, z, Bk.water)
                    local gnd = max(h, WATER)
                    for y = I.y - 1, gnd + 3, -1 do chunk:set_block(x, y, z, Bk.cascade) end
                    for y = gnd + 2, gnd + 1, -1 do chunk:set_block_with_meta(x, y, z, Bk.fwater, 8) end
                end
            end
        end
        -- bridges between islands of the same level: an arched deck of limestone, 3 wide, with parapets and a lantern on every fourth post
        for _, Br in ipairs(bridges) do
            local px, pz = wx - Br.x0, wz - Br.z0
            local u = px * Br.dx + pz * Br.dz
            local v = -px * Br.dz + pz * Br.dx
            if u >= 0 and u <= Br.L then
                local vi = floor(v + 0.5)
                if vi >= -1 and vi <= 1 then
                    local t = u / Br.L
                    if Br.wood and Bk.planks then       -- a plank bridge: deck, a low rail of posts, hanging supports
                        chunk:set_block(x, Br.y, z, Bk.planks)
                        if abs(vi) == 1 then
                            if floor(u) % 2 == 0 then chunk:set_block(x, Br.y + 1, z, Bk.planks) end
                            if floor(u) % 6 == 0 then
                                chunk:set_block(x, Br.y + 2, z, Bk.sap)
                                for y = Br.y - 1, Br.y - 3, -1 do chunk:set_block(x, y, z, Bk.planks) end
                            end
                        end
                        goto nextbridge
                    end
                    local drop = floor(4.4 * (1 - math.sin(3.1416 * t)) ^ 1.4 + 0.5)
                    for y = Br.y - 1 - drop, Br.y - 1 do chunk:set_block(x, y, z, (y == Br.y - 1 - drop and drop > 0) and Bk.trav or Bk.lime) end
                    chunk:set_block(x, Br.y, z, (floor(u) % 4 == 0) and Bk.bronze or Bk.trav)
                    if abs(vi) == 1 then
                        chunk:set_block(x, Br.y + 1, z, Bk.lime)
                        if floor(u) % 4 == 0 then chunk:set_block(x, Br.y + 2, z, Bk.solar) end
                    end
                end
            end
            ::nextbridge::
        end
    end end
end
P.generate = generate
P.temple_site = temple_site
P.crystal_height = crystal_height
function P.lava_river(wx, wz) return abs(vnoise(wx * 0.012, wz * 0.012, 150) - 0.5) end

local sy = P.column(0, 0)
dimensions.register("prism:chasm", {
    generate_chunk = generate,
    has_skylight = true, has_ceiling = false, natural = false, bed_works = true,
    coordinate_scale = 1, ambient_light = 0.5, logical_height = 250,
    effects = "end", sky_color = "#425860", fog_color = "#425860",
    sky = { sky = false, sun = false, moon = false, clouds = false, weather = false },
    fixed_time = 0.5, gravity = 1.0,
    respawn = "overworld", spawn = { x = 0.5, y = max(sy, P.water) + 3, z = 0.5 },
    unload_after = 60,
    terrain_version = 4,
})
if skycolors and skycolors.register_dimension then
    skycolors.register_dimension("prism:chasm", { tint = { 0.7, 0.9, 0.95, 0.12 }, fog = { 0.26, 0.35, 0.38 }, sun = { 1.0, 0.92, 0.7 }, ambient = { 0.9, 0.97, 1.0 }, ambient_intensity = 1.5, min_light = 0.36 })
end
