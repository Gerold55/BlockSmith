-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- The Prism Chasm dimension ("prism:chasm"): a huge sunken cavern-sky world, Y 0..255 (Craft & Ruin, Dimension II).
--
--   y 226..255   the CEILING: carved limestone and travertine with long stalactites, pierced by round SUN-APERTURES (radius 8-11, one in a
--                72-block cell, 70%): sunlight pours through them as columns of light (a prism:beam block runs down the middle).
--   y 66..110    the TERRACED MID-ZONE: stepped plateaus joined by short ramps, rivers and pools at y 72, waterfalls over the terrace edges,
--                sinkholes down into the cavern. Four surface biomes by climate noise:
--                  1 sun_spire_terraces  Prism-Stone, luminous moss, stepped crystal spires        (cool)
--                  2 gilded_orchard      moss and dirt, Vibrant Heartwood trees with gilded leaves, amber sap, lantern pods, giant mushrooms  (middle)
--                  3 quartz_cataracts    travertine, pearl sand, aqua pools, waterfalls          (wet, and everything below water level)
--                  4 shattered_solarium  pearl sand and white marble ruins: broken colonnades, bronze, solar glass  (warm)
--   y 135..200   FLOATING FLORA ISLANDS: moss-topped rocks with a tree or a giant mushroom, roots hanging underneath.
--   aqueducts (a line of 33 blocks of arches carrying a stream, one cell of 96 in about 45%) and geodes (amethyst-lined hollow spheres in the under-roots) are landmarks
--   y 0..64      the UMBRAL UNDER-ROOTS: dark-slate caverns lit by crystals, hanging bio-roots, void quartz veins (biome 5, "umbral_under_roots").
-- Everything is a pure function of (x, z) and the seed: every chunk draws its part of a tree, island or spire the same way.
-- Tune it from another mod BEFORE the world loads:   PRISM = { water = 72, ceiling = 150, aperture_cell = 72, ... }  (the keys at the top of this file).
PRISM = PRISM or {}
local P = PRISM
P.water = P.water or 72              -- the level of rivers and pools
P.ceiling = P.ceiling or 150         -- the underside of the ceiling (it varies up to +6)
P.aperture_cell = P.aperture_cell or 52
P.aperture_chance = P.aperture_chance or 0.8
P.island_cell = P.island_cell or 56
P.island_chance = P.island_chance or 0   -- no floating islands: this is a roofed cavern (the Floating Apex Spire is a single landmark, later)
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

-- ---- the land ------------------------------------------------------------------------------------------------------------------
local LEVELS = 11
-- surface height, biome (1..4), and whether it is a river column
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
    local wet = vnoise(wx * 0.004, wz * 0.004, 30)
    local tmp = vnoise(wx * 0.004 + 40, wz * 0.004 - 40, 31)
    local biome
    if wet > 0.6 or h < P.water + 1 then biome = 3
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
function P.ceiling_y(wx, wz) return P.ceiling + floor(vnoise(wx * 0.02, wz * 0.02, 50) * 6) end

-- sun-apertures: one candidate per cell, jittered; returns the distance (in radii) to the nearest one and its centre
local function aperture_near(wx, wz)
    local S = P.aperture_cell
    local cx, cz = floor(wx / S), floor(wz / S)
    local best, bx, bz, br
    for i = cx - 1, cx + 1 do for j = cz - 1, cz + 1 do
        if H(i, j, 60) < P.aperture_chance then
            local ax, az = i * S + 8 + floor(H(i, j, 61) * (S - 16)), j * S + 8 + floor(H(i, j, 62) * (S - 16))
            local r = 5 + floor(H(i, j, 63) * 4)     -- openings of radius 5..8: the world is roofed, sunlight falls in broad shafts
            local d = sqrt((wx - ax) ^ 2 + (wz - az) ^ 2) / r
            if not best or d < best then best, bx, bz, br = d, ax, az, r end
        end
    end end
    return best, bx, bz, br
end
P.aperture_near = aperture_near

-- floating islands
function P.islands_near(x0, z0, x1, z1)
    local S, out = P.island_cell, {}
    for i = floor(x0 / S) - 1, floor(x1 / S) + 1 do for j = floor(z0 / S) - 1, floor(z1 / S) + 1 do
        if H(i, j, 70) < P.island_chance then
            local r = 5 + floor(H(i, j, 71) * 9)
            out[#out + 1] = { x = i * S + r + 2 + floor(H(i, j, 72) * (S - 2 * r - 4)), z = j * S + r + 2 + floor(H(i, j, 73) * (S - 2 * r - 4)),
                y = 140 + floor(H(i, j, 74) * 58), r = r, k = H(i, j, 75), i = i, j = j }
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
        heart = id("prism:heartwood"), leaves = id("prism:gilded_canopy"), cyan = id("prism:cyan_canopy"), bark = id("prism:dark_bark"), obs = id("obsidian"), lava = id("lava"), sap = id("prism:amber_sap"), pods = id("prism:lantern_pods"),
        capm = id("prism:cap_magenta"), capo = id("prism:cap_orange"), capc = id("prism:cap_cyan"), stem = id("prism:stem"),
        vine = id("prism:vine"), shaft = id("prism:shaft"), cam = id("prism:crystal_amethyst"), caq = id("prism:crystal_aqua"), cros = id("prism:crystal_rose"), roots = id("prism:roots"), cluster = id("prism:cluster"), beam = id("prism:beam"), pylon = id("prism:pylon") }
    for k, v in pairs(B) do if v == nil then B[k] = B.stone or 1 end end
    return B
end

-- ---- trees and mushrooms (one candidate per 7x7 cell; each chunk places the part inside it) ----------------------------------------------
local TREE_CELL = 7
local function tree_of(i, j)          -- the tree of cell (i, j): { x, z, gy, kind, h, R, cap }
    local x, z = i * TREE_CELL + floor(H(i, j, 80) * TREE_CELL), j * TREE_CELL + floor(H(i, j, 81) * TREE_CELL)
    local gy, biome, river = P.column(x, z)
    if river or gy <= P.water + 1 then return nil end
    local r = H(i, j, 82)
    if biome == 2 then
        if r < 0.38 then return { x = x, z = z, gy = gy, kind = "tree", h = 7 + floor(H(i, j, 83) * 6), R = 4.6, amber = H(i, j, 88) < 0.5 }
        elseif r < 0.5 then return { x = x, z = z, gy = gy, kind = "mushroom", h = 4 + floor(H(i, j, 83) * 5), R = 3 + floor(H(i, j, 84) * 3), cap = floor(H(i, j, 85) * 3) } end
    elseif biome == 1 and r < 0.05 then
        return { x = x, z = z, gy = gy, kind = "spire", h = 8 + floor(H(i, j, 83) * 10), R = 3 }
    elseif (biome == 3 or biome == 4) and r < 0.03 then
        return { x = x, z = z, gy = gy, kind = "mushroom", h = 4 + floor(H(i, j, 83) * 4), R = 3, cap = 2 }
    end
    return nil
end

-- every block of structure features at one column, as a list of { y, id }  (`ground` is this column's surface)
local function feature_blocks(wx, wz, ground, biome, out)
    local Bk = ids()
    local ci, cj = floor(wx / TREE_CELL), floor(wz / TREE_CELL)
    for i = ci - 1, ci + 1 do for j = cj - 1, cj + 1 do
        local t = tree_of(i, j)
        if t then
            local dx, dz = wx - t.x, wz - t.z
            local d2 = dx * dx + dz * dz
            if t.kind == "tree" then
                -- Gilded Orchard trees: a thick 2x2 trunk of dark striped bark with a root flare, a stepped dome of amber OR cyan foliage
                -- (each tree has one colour; neighbours differ, so the grove is two-coloured), glowing lantern fruit hanging underneath
                local tx, tz = wx - t.x, wz - t.z                 -- (0..1 = the trunk)
                local trunk = tx >= 0 and tx <= 1 and tz >= 0 and tz <= 1
                if trunk then for y = t.gy + 1, t.gy + t.h do out[#out + 1] = { y, Bk.bark } end end
                if not trunk and tx >= -1 and tx <= 2 and tz >= -1 and tz <= 2 and not ((tx == -1 or tx == 2) and (tz == -1 or tz == 2)) then
                    out[#out + 1] = { t.gy + 1, Bk.bark }          -- root flare
                end
                local fx, fz = tx - 0.5, tz - 0.5
                local rr = sqrt(fx * fx + fz * fz)
                local fol = t.amber and Bk.leaves or Bk.cyan
                local tiers = { 4.6, 4.2, 3.4, 2.4, 1.2 }
                local lowest = nil
                for k, R in ipairs(tiers) do
                    local y = t.gy + t.h + k - 1
                    if rr <= R and y > ground and not (trunk and y <= t.gy + t.h) then
                        out[#out + 1] = { y, (H(wx, wz + y * 7, 84) < 0.06) and Bk.sap or fol }
                        if k == 1 or k == 2 then lowest = lowest and min(lowest, y) or y end
                    end
                end
                if lowest and rr > 2.2 and H(wx, wz, 86) < 0.22 then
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
    end end
end

-- ---- giant crystals: a cell of 32x32 may hold a formation (a tall spike with two smaller ones leaning against it) -----------------
local function crystal_height(wx, wz)
    local S = 32
    local ci, cj = floor(wx / S), floor(wz / S)
    if H(ci, cj, 120) > 0.55 then return nil end
    local mx, mz = ci * S + 8 + floor(H(ci, cj, 121) * (S - 16)), cj * S + 8 + floor(H(ci, cj, 122) * (S - 16))
    local hmax = 7 + floor(H(ci, cj, 123) * 9)
    local kind = floor(H(ci, cj, 124) * 3)
    local best = 0
    local sites = { { mx, mz, hmax, 3.4 }, { mx + 3, mz + 2, floor(hmax * 0.6), 2.4 }, { mx - 2, mz - 3, floor(hmax * 0.45), 2.0 } }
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
    return u, v, P.water + 15
end

-- ---- the chunk ------------------------------------------------------------------------------------------------------------------
local function generate(chunk, cx, cz, seed)
    local Bk = ids()
    local gx0, gz0 = cx * 16, cz * 16
    local WATER = P.water
    local islands = P.islands_near(gx0, gz0, gx0 + 15, gz0 + 15)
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
        -- the ceiling
        local cy = P.ceiling_y(wx, wz)
        local d, ax, az, ar = aperture_near(wx, wz)
        local open_sky = d and d < 1.0
        if not open_sky then
            local thick = (d and d < 1.18) and 3 or 0              -- a thick rim of limestone round each aperture
            for y = cy - thick, 255 do
                local id = (d and d < 1.18 and y == cy - thick) and ((H(wx, wz, 109) < 0.5) and Bk.gilded or Bk.solar) or ((y > cy + 3) and Bk.lime or Bk.trav)
                if d and d < 1.18 and y < cy then id = Bk.lime end
                chunk:set_block(x, y, z, id)
            end
            -- stalactites
            if H(wx, wz, 110) < 0.045 and not (d and d < 1.3) then
                local len = 3 + floor(H(wx, wz, 111) * 9)
                for k = 1, len do chunk:set_block(x, cy - k, z, Bk.trav) end
            end
        else
            for y = cy, 255 do chunk:set_block(x, y, z, Bk.air) end
            if d and d <= 1.0 then
                for y = max(h, WATER) + 1, cy + 2 do chunk:set_block(x, y, z, Bk.shaft) end      -- the whole opening is a column of golden light down to the ground
            end
        end
        -- floating islands
        for _, I in ipairs(islands) do
            local dx, dz = wx - I.x, wz - I.z
            local dd = sqrt(dx * dx + dz * dz * 1.0)
            local edge = I.r * (0.85 + 0.2 * vnoise(wx * 0.15, wz * 0.15, 112))
            if dd <= edge then
                local depth = floor((1 - dd / edge) * I.r * 0.9) + 2
                for y = I.y - depth, I.y - 1 do chunk:set_block(x, y, z, (y == I.y - 1) and Bk.dirt or ((H(wx, y, 113) < 0.15) and Bk.mbrick or Bk.stone)) end
                chunk:set_block(x, I.y, z, Bk.moss)
                if dd > edge * 0.8 and H(wx, wz, 114) < 0.35 then for y = I.y - depth - 1, I.y - depth - 1 - floor(1 + H(wx, wz, 115) * 4), -1 do chunk:set_block(x, y, z, Bk.vine) end end
                -- the centre: a tree or a mushroom
                local tx2, tz2 = dx, dz
                local d2 = tx2 * tx2 + tz2 * tz2
                local mush = I.k > 0.5
                if not mush then
                    local th = 4 + floor(I.k * 6)
                    if d2 == 0 then for y = I.y + 1, I.y + th do chunk:set_block(x, y, z, Bk.heart) end end
                    if d2 <= 12 then for y = I.y + th - 2, I.y + th + 2 do if d2 + (y - I.y - th) ^ 2 * 1.5 <= 11 and not (d2 == 0 and y <= I.y + th) then chunk:set_block(x, y, z, H(wx, wz + y, 116) < 0.08 and Bk.sap or Bk.leaves) end end end
                else
                    local mh = 3 + floor(I.k * 6)
                    if d2 == 0 then for y = I.y + 1, I.y + mh do chunk:set_block(x, y, z, Bk.stem) end end
                    local capid = (I.i + I.j) % 3 == 0 and Bk.capm or ((I.i + I.j) % 3 == 1 and Bk.capo or Bk.capc)
                    for y = I.y + mh, I.y + mh + 2 do if d2 + (y - I.y - mh - 1) ^ 2 * 3 <= 12 and (y > I.y + mh or d2 > 1) then chunk:set_block(x, y, z, capid) end end
                end
                if d2 > 4 and H(wx, wz, 117) < 0.03 then chunk:set_block(x, I.y + 1, z, Bk.cluster) end
            end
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
    effects = "end", sky_color = "#34564e", fog_color = "#34564e",
    sky = { sky = false, sun = false, moon = false, clouds = false, weather = false },
    fixed_time = 0.5, gravity = 1.0,
    respawn = "overworld", spawn = { x = 0.5, y = max(sy, P.water) + 3, z = 0.5 },
    unload_after = 60,
    terrain_version = 2,
})
if skycolors and skycolors.register_dimension then
    skycolors.register_dimension("prism:chasm", { tint = { 1.0, 0.82, 0.5, 0.16 }, fog = { 0.20, 0.33, 0.30 }, sun = { 1.0, 0.92, 0.7 }, ambient = { 1.0, 0.93, 0.82 }, ambient_intensity = 1.35, min_light = 0.30 })
end
