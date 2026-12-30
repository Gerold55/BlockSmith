-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- The Rift's REALMS: a few massive, whole islands (radius 125-185, three to four times a giant island) that are not broken into pieces.
-- Where the archipelago is the shattered part of the Rift, a realm is a piece of the old world that stayed together, with a biome of its own:
--   "citadel"  THE SUNKEN CITADEL   a flooded city inside a ridge of cliffs: drowned streets under teal murk, broken towers, spires, arches, temples,
--                                    runic monoliths, a causeway of paving from the cliff gate to the Great Citadel (curtain wall, four corner towers,
--                                    a keep with a spire of light) in the middle, and waterfalls where the flood spills over the rim.
--   "grove"    THE CRYSTAL GROVES   rolling ground of luminescent moss under wisteria trees with hanging blossoms, a river that winds through it and
--                                    pours off the island at both ends, glowing flowers and grass, rings of ancient standing stones, giant crystal
--                                    formations, bioluminescent mist close to the ground.
-- Everything is a pure function of the world position (like the islands), so every chunk agrees with its neighbours.
-- Settings (before this file runs, or from another mod):  RIFT.realm_enabled (false = none), RIFT.realm_chance, RIFT.realm_cell, RIFT.realm_kinds
-- Tools/tests:  RIFT.realm_of(cx, cz), RIFT.realms_near(x0, z0, x1, z1), RIFT.realm_at(x, z), RIFT.realm_surface_at(x, z)
-- Add a biome:  RIFT.realm_builders.<kind> = function(Rm, X, put, fall, x, z, wx, wz) ... end  (and add the kind to RIFT.realm_kinds)
local R = RIFT
local U = R.util
assert(U and U.H and U.vnoise and U.smooth, "realms.lua needs RIFT.util (set by rift/init.lua)")
local H, vnoise, smooth = U.H, U.vnoise, U.smooth
local floor, sqrt, cos, sin, atan, abs, max, min, pi = math.floor, math.sqrt, math.cos, math.sin, math.atan, math.abs, math.max, math.min, math.pi
local function clamp(v, a, b) return v < a and a or (v > b and b or v) end

R.realm_enabled = (R.realm_enabled ~= false)
R.realm_cell = R.realm_cell or 640            -- one realm at most per square this big
R.realm_chance = R.realm_chance or 0.4
R.realm_kinds = R.realm_kinds or { "citadel", "grove" }
R.realm_builders = R.realm_builders or {}

-- ---- blocks -----------------------------------------------------------------------------------------------------------------------
local function box(from, to, faces) return { from = from, to = to, faces = faces } end
local function all(tex) local f = {}; for _, s in ipairs({ "north", "east", "south", "west", "up", "down" }) do f[s] = { texture = tex } end return f end
local function model(id, textures, elements) engine.register_model(id, { textures = textures, elements = elements }) end
local function cross(id, tex) model(id, { ["0"] = tex }, { box({ 0, 0, 8 }, { 16, 16, 8 }, all("#0")), box({ 8, 0, 0 }, { 8, 16, 16 }, all("#0")) }) end
local function solid(name, texture, props)
    props = props or {}
    props.hardness = props.hardness or 2.0
    props.tool, props.needs_tool, props.harvest_level = props.tool or "pickaxe", (props.needs_tool ~= false), props.harvest_level or 1
    props.behavior, props.walkable = "solid", true
    engine.register_block("rift:" .. name, 1, 1, 1, texture, nil, props)
end
local function plant(name, model_id, tex, props)
    props = props or {}
    props.model, props.transparent, props.walkable, props.behavior, props.hardness = model_id, true, false, "solid", props.hardness or 0.1
    engine.register_block("rift:" .. name, 1, 1, 1, tex, nil, props)
end
cross("rift_wvine", "rift_wisteria_vine"); cross("rift_bloom", "rift_glowbloom"); cross("rift_gglass", "rift_glowgrass")
solid("rune_stone", "rift_rune_stone.png", { description = "Runed Standing Stone", hardness = 4.0, harvest_level = 2, groups = { stone = 1, riftstone = 1 }, light = 7, light_color = { 0.65, 0.4, 1 } })
solid("rune_bricks", "rift_rune_bricks.png", { description = "Rune-threaded Bricks", hardness = 2.5, groups = { stone = 1, riftstone = 1 }, light = 5, light_color = { 0.6, 0.4, 1 } })
solid("grove_log", { top = "rift_grove_bark_top.png", bottom = "rift_grove_bark_top.png", sides = "rift_grove_bark.png" },
    { description = "Grove Wood", hardness = 2.0, tool = "axe", needs_tool = false, harvest_level = 0, groups = { wood = 1 } })
solid("wisteria", "rift_wisteria.png", { description = "Wisteria Blossoms", hardness = 0.3, tool = "axe", needs_tool = false, harvest_level = 0, transparent = true, light = 5, light_color = { 0.7, 0.45, 1 } })
plant("wisteria_vine", "rift_wvine", "rift_wisteria_vine.png", { description = "Hanging Wisteria", light = 6, light_color = { 0.7, 0.45, 1 } })
plant("glowbloom", "rift_bloom", "rift_glowbloom.png", { description = "Glow-bloom", light = 8, light_color = { 0.6, 0.5, 1 } })
plant("glowgrass", "rift_gglass", "rift_glowgrass.png", { description = "Glow-grass", light = 4, light_color = { 0.3, 0.9, 0.8 } })

local ids
local function realm_ids()
    if ids then return ids end
    local B = R.load_ids()
    local function id(n, fb) local v = engine.get_block_id(n); if v and v ~= 0 then return v end return fb end
    ids = { B = B, rs = B.rs, rm = B.rm, rb = B.rb, glow = B.glow, moss = B.moss, soil = B.soil, water = B.water, mist = B.mist, root = B.root, post = B.post,
            ped = B.ped_ok and B.ped or nil, cluster = B.cluster, fwater = B.fwater, lantern = id("rift:lantern", nil), geode = id("rift:geode", B.glow),
            key_lit = id("rift:keystone_lit", B.key), mk_castle = B.mk_castle, mk_tower = B.mk_tower, mk_abyss = B.mk_abyss,
            rune = id("rift:rune_stone", B.rb), runeb = id("rift:rune_bricks", B.rb), glog = id("rift:grove_log", B.timber), wis = id("rift:wisteria", B.gleaf),
            wvine = id("rift:wisteria_vine", B.root), bloom = id("rift:glowbloom", nil), gglass = id("rift:glowgrass", nil), spore = id("rift:spore", nil) }
    return ids
end

-- ---- where the realms are ---------------------------------------------------------------------------------------------------------
local realm_cache = {}
local function realm_of(cx, cz)
    local ckey = cx .. ":" .. cz
    local hit = realm_cache[ckey]
    if hit ~= nil then return hit or nil end
    local Rm = false
    if R.realm_enabled and #R.realm_kinds > 0 and H(cx, cz, 900) < R.realm_chance then
        local cell = R.realm_cell
        local Rr = 125 + H(cx, cz, 902) * 60
        local a = 1 + H(cx, cz, 903) * 0.2
        local reach = Rr * 1.16 * a + 8
        local room = max(0, cell - 2 * reach)
        local ox = cx * cell + floor(cell / 2) + floor((H(cx, cz, 905) - 0.5) * room)
        local oz = cz * cell + floor(cell / 2) + floor((H(cx, cz, 906) - 0.5) * room)
        if sqrt(ox * ox + oz * oz) >= reach + 70 then                              -- never on top of the spawn island
            local kind = R.realm_kinds[1 + floor(H(cx, cz, 901) * #R.realm_kinds)]
            local rot = H(cx, cz, 904) * pi
            Rm = { cx = cx, cz = cz, key = ckey, sid = (cx * 131 + cz * 977) % 100003, kind = kind, R = Rr, a = a, cr = cos(rot), sr = sin(rot), reach = reach, ox = ox, oz = oz,
                   top = 100 + floor(H(cx, cz, 907) * 24), T = 38 + floor(H(cx, cz, 908) * 20), hmax = 40,
                   gate = H(cx, cz, 909) * pi * 2, ph = H(cx, cz, 910) * 6.28, seed = floor(H(cx, cz, 911) * 1000) }
            if kind == "citadel" then
                Rm.hmax = 62
                Rm.falls = {}
                for k = 0, 2 do Rm.falls[#Rm.falls + 1] = Rm.gate + 1.05 + k * 2.0944 end
            elseif kind == "grove" then
                Rm.hmax = 34
                Rm.hill = 8 + H(cx, cz, 912) * 6
                Rm.ramp = 0.16 * Rm.R + H(cx, cz, 913) * 8
            end
            Rm.name = (R.realm_names and R.realm_names[kind]) or kind
        end
    end
    realm_cache[ckey] = Rm
    return Rm or nil
end
R.realm_of = realm_of
R.realm_names = R.realm_names or { citadel = "The Sunken Citadel", grove = "The Crystal Groves" }

function R.realms_near(x0, z0, x1, z1)
    local out, cell = {}, R.realm_cell
    if not R.realm_enabled then return out end
    local m = cell / 2
    for cx = floor((x0 - m) / cell), floor((x1 + m) / cell) do
        for cz = floor((z0 - m) / cell), floor((z1 + m) / cell) do
            local Rm = realm_of(cx, cz)
            if Rm and x1 >= Rm.ox - Rm.reach and x0 <= Rm.ox + Rm.reach and z1 >= Rm.oz - Rm.reach and z0 <= Rm.oz + Rm.reach then out[#out + 1] = Rm end
        end
    end
    return out
end

-- the outline: f < 1 is inside (0 at the middle), Re the radius there, u/v the position along/across the island's long axis
local function shape(Rm, wx, wz)
    local dx, dz = wx - Rm.ox, wz - Rm.oz
    local u, v = dx * Rm.cr + dz * Rm.sr, -dx * Rm.sr + dz * Rm.cr
    local Re = Rm.R * (0.9 + 0.2 * vnoise(wx * 0.011, wz * 0.011, 910) + 0.12 * (vnoise(wx * 0.04, wz * 0.04, 911) - 0.5))
    return sqrt((u / Rm.a) ^ 2 + (v * Rm.a) ^ 2) / Re, u, v, dx, dz, Re
end

function R.realm_at(wx, wz)
    for _, Rm in ipairs(R.realms_near(wx, wz, wx, wz)) do
        local f = shape(Rm, wx, wz)
        if f < 1 then return Rm, f end
    end
end

-- an island of the sky is removed where it would cut into a realm (unless it floats clear above the realm's tallest stonework)
function R.realm_clears_island(I)
    for _, Rm in ipairs(R.realms_near(I.ox - I.reach, I.oz - I.reach, I.ox + I.reach, I.oz + I.reach)) do
        local f, _, _, _, _, Re = shape(Rm, I.ox, I.oz)
        if f * Re < Re + I.reach and (I.top - I.T) < Rm.top + Rm.hmax + 10 then return true end
    end
    return false
end

-- ---- parts every realm shares -------------------------------------------------------------------------------------------------------
-- the rock under the ground: a thick body that tapers to the underside, set with glowing stone, long hanging spikes and roots
local function body(Rm, X, p, wx, wz, f, surf)
    local depth = floor(Rm.T * (1 - f) ^ 0.9 * (0.8 + 0.4 * vnoise(wx * 0.05, wz * 0.05, 930))) + 6
    local under = min(Rm.top - depth, surf - 3)
    for y = under, surf - 3 do p(y, (H(wx, wz * 7 + y, 931) > 0.84) and X.rm or X.rs) end
    if H(wx, wz, 120) > 0.9 then p(under, X.glow) end
    if f < 0.9 and H(wx, wz, 121) > 0.93 then
        local len = 2 + floor(H(wx, wz, 122) * (6 + Rm.T * 0.3) * (1.1 - f))
        for k = 1, len do p(under - k, k == len and X.glow or X.rs) end
    end
    if f > 0.5 and H(wx, wz, 123) > 0.88 then
        local len = 2 + floor(H(wx, wz, 124) * 9)
        for k = 1, len do p(under - k, X.root) end
    end
end

-- a waterfall's column over the void: a full curtain for the first six blocks, then a thin stream that thins to strands
local function fall_down(fall, x, z, wx, wz, ytop, sd)
    local fb = max(R.fall_floor, ytop - R.fall_len)
    for y = fb, ytop do
        local depth = ytop - y
        if depth <= 6 then fall(x, y, z)
        elseif sd > 0.9 then -- the stream is narrow
        elseif depth <= 40 then fall(x, y, z)
        else
            local keep = max(0.2, 1 - (depth - 40) / 220)
            if H(wx, wz + floor(y / 5), 132) < keep then fall(x, y, z) end
        end
    end
end

-- ================================================================================================================================
-- THE CRYSTAL GROVES
-- ================================================================================================================================
-- the ground, the river and the rim at a column (a table, or nil outside the island)
local function grove_ground(Rm, wx, wz)
    local f, u, v = shape(Rm, wx, wz)
    if f >= 1.08 then return nil end
    local top = Rm.top
    local c = Rm.ramp * sin(u * 0.017 + Rm.ph) + (vnoise(u * 0.03, Rm.seed, 925) - 0.5) * 16
    local w = 2.6 + 2.2 * vnoise(u * 0.04, Rm.seed + 7, 926)
    local dist = abs(v - c)
    local k = 1 - smooth(clamp((dist - w) / 8, 0, 1))
    local h = Rm.hill * vnoise(wx * 0.02, wz * 0.02, 920) ^ 1.3 + 2.5 * vnoise(wx * 0.07, wz * 0.07, 921)
    local rim = 5 * smooth(clamp((f - 0.88) / 0.12, 0, 1))
    local surf = (top + h - rim) * (1 - k) + (top - 3) * k
    return { surf = floor(surf + 0.5), f = f, k = k, w = w, dist = dist }
end

local TS = 9
local tree_cache, tree_n = {}, 0
local function grove_tree(Rm, tcx, tcz)
    local key = Rm.key .. ":" .. tcx .. ":" .. tcz
    local hit = tree_cache[key]
    if hit ~= nil then return hit or nil end
    tree_n = tree_n + 1
    if tree_n > 20000 then tree_cache, tree_n = {}, 0 end
    local T = false
    local sd = Rm.sid
    local tx, tz = tcx * TS + floor(H(tcx, tcz, sd * 7 + 941) * TS), tcz * TS + floor(H(tcx, tcz, sd * 7 + 942) * TS)
    -- thick groves, open meadows and clearings: the density follows a slow noise
    local dens = 0.06 + 0.5 * smooth(clamp((vnoise(tx * 0.014, tz * 0.014, 938 + Rm.seed % 50) - 0.38) / 0.32, 0, 1))
    if H(tcx, tcz, sd * 7 + 940) < dens then
        local g = grove_ground(Rm, tx, tz)
        if g and g.f < 0.9 and g.k < 0.02 and g.surf >= Rm.top then
            local h = 8 + floor(H(tcx, tcz, sd * 7 + 943) * 8)
            local lx, lz = floor(H(tcx, tcz, sd * 7 + 944) * 3) - 1, floor(H(tcx, tcz, sd * 7 + 945) * 3) - 1
            T = { x = tx, z = tz, base = g.surf, h = h, lx = lx * 2, lz = lz * 2, rx = 4.5 + H(tcx, tcz, sd * 7 + 946) * 2.5, ry = 2.6 + H(tcx, tcz, sd * 7 + 947) * 1.2 }
            T.cx, T.cz, T.cy = tx + T.lx, tz + T.lz, g.surf + h
        end
    end
    tree_cache[key] = T
    return T or nil
end

local FS = 44
local feat_cache, feat_n = {}, 0
-- a giant crystal formation: a tall spire with smaller ones round it
local function grove_formation(Rm, fcx, fcz)
    local key = Rm.key .. ":F" .. fcx .. ":" .. fcz
    local hit = feat_cache[key]
    if hit ~= nil then return hit or nil end
    feat_n = feat_n + 1
    if feat_n > 8000 then feat_cache, feat_n = {}, 0 end
    local F, sd = false, Rm.sid
    if H(fcx, fcz, sd * 5 + 950) < 0.40 then
        local fx, fz = fcx * FS + 8 + floor(H(fcx, fcz, sd * 5 + 951) * (FS - 16)), fcz * FS + 8 + floor(H(fcx, fcz, sd * 5 + 952) * (FS - 16))
        local g = grove_ground(Rm, fx, fz)
        if g and g.f < 0.88 and g.k < 0.02 and g.surf >= Rm.top then
            F = { x = fx, z = fz, base = g.surf, spires = { { x = fx, z = fz, h = 10 + floor(H(fcx, fcz, sd * 5 + 953) * 10), r = 2.8 } } }
            local n = 3 + floor(H(fcx, fcz, sd * 5 + 954) * 3)
            for i = 1, n do
                local a, rad = H(fcx, fcz, sd * 5 + 955 + i) * 6.28, 3.5 + H(fcx, fcz, sd * 5 + 970 + i) * 2.5
                F.spires[#F.spires + 1] = { x = fx + floor(cos(a) * rad + 0.5), z = fz + floor(sin(a) * rad + 0.5), h = 4 + floor(H(fcx, fcz, sd * 5 + 980 + i) * 6), r = 1.9 }
            end
        end
    end
    feat_cache[key] = F
    return F or nil
end

local SS = 40
-- a ring of ancient standing stones
local function grove_stones(Rm, scx, scz)
    local key = Rm.key .. ":S" .. scx .. ":" .. scz
    local hit = feat_cache[key]
    if hit ~= nil then return hit or nil end
    feat_n = feat_n + 1
    local S, sd = false, Rm.sid
    if H(scx, scz, sd * 5 + 990) < 0.45 then
        local sx, sz = scx * SS + 9 + floor(H(scx, scz, sd * 5 + 991) * (SS - 18)), scz * SS + 9 + floor(H(scx, scz, sd * 5 + 992) * (SS - 18))
        local g = grove_ground(Rm, sx, sz)
        if g and g.f < 0.86 and g.k < 0.05 and g.surf >= Rm.top then
            S = { x = sx, z = sz, stones = {} }
            local n, rad, rot = 3 + floor(H(scx, scz, sd * 5 + 993) * 3), 5 + H(scx, scz, sd * 5 + 994) * 1.5, H(scx, scz, sd * 5 + 995) * 6.28
            for i = 0, n - 1 do
                local a = rot + i * 6.2832 / n
                local x, z = sx + floor(cos(a) * rad + 0.5), sz + floor(sin(a) * rad + 0.5)
                local gg = grove_ground(Rm, x, z)
                S.stones[#S.stones + 1] = { x = x, z = z, base = gg and gg.surf or g.surf, h = 5 + floor(H(scx, scz, sd * 5 + 996 + i) * 5) }
            end
            if H(scx, scz, sd * 5 + 1002) < 0.6 then S.stones[#S.stones + 1] = { x = sx, z = sz, base = g.surf, h = 10 + floor(H(scx, scz, sd * 5 + 1003) * 4) } end
        end
    end
    feat_cache[key] = S
    return S or nil
end

local function grove_column(Rm, X, put, fall, x, z, wx, wz)
    local function p(y, id) if id then put(x, y, z, id) end end
    local g = grove_ground(Rm, wx, wz)
    if not g then return nil end
    local top, f = Rm.top, g.f
    local waterY = top - 1
    if f >= 1 then
        -- beyond the rim: only the river's fall, where it leaves the island
        if g.k > 0.5 and g.dist <= g.w * 0.9 + 0.5 then fall_down(fall, x, z, wx, wz, waterY, g.dist) end
        return top + Rm.hmax
    end
    local surf = g.surf
    body(Rm, X, p, wx, wz, f, surf)
    p(surf - 2, X.soil); p(surf - 1, X.soil)
    local wet = g.k > 0.15 and surf <= top
    p(surf, wet and X.soil or ((H(wx, wz, 932) > 0.9 or vnoise(wx * 0.05, wz * 0.05, 933) > 0.78) and X.rm or X.moss))
    local water = g.k > 0 and surf < waterY
    if water then for y = surf + 1, waterY do p(y, X.water) end end
    -- bioluminescent mist, low over the ground and the river
    local my = max(surf, water and waterY or surf) + 1
    if vnoise(wx * 0.04, wz * 0.04, 975) > (water and 0.5 or 0.62) and H(wx, wz, 976) > 0.6 then p(my + 1, X.mist); if H(wx, wz, 977) > 0.7 then p(my + 2, X.mist) end end
    if water or f > 0.97 then return top + Rm.hmax end
    -- the meadow
    local r = H(wx, wz, 950)
    if r < 0.09 then p(surf + 1, X.bloom) elseif r < 0.20 then p(surf + 1, X.gglass) elseif r < 0.215 then p(surf + 1, X.spore)
    elseif H(wx, wz, 951) > 0.996 then p(surf + 1, X.cluster) end
    -- giant crystal formations
    local fcx0, fcz0 = floor(wx / FS), floor(wz / FS)
    for fcx = fcx0 - 1, fcx0 + 1 do for fcz = fcz0 - 1, fcz0 + 1 do
        local F = grove_formation(Rm, fcx, fcz)
        if F and abs(wx - F.x) <= 9 and abs(wz - F.z) <= 9 then
            for _, sp in ipairs(F.spires) do
                local d = sqrt((wx - sp.x) ^ 2 + (wz - sp.z) ^ 2)
                if d < sp.r then
                    local hh = floor(sp.h * (1 - d / sp.r) ^ 1.1 + 0.5)
                    if hh >= 1 then
                        for y = max(F.base, surf) + 1, F.base + hh do p(y, X.geode) end
                        if d < 0.8 then p(F.base + hh + 1, X.cluster) end
                    end
                end
            end
        end
    end end
    -- standing stones
    local scx0, scz0 = floor(wx / SS), floor(wz / SS)
    for scx = scx0 - 1, scx0 + 1 do for scz = scz0 - 1, scz0 + 1 do
        local S = grove_stones(Rm, scx, scz)
        if S and abs(wx - S.x) <= 9 and abs(wz - S.z) <= 9 then
            for _, st in ipairs(S.stones) do
                if wz == st.z and (wx == st.x or wx == st.x + 1) then
                    for y = max(st.base, surf - 1) + 1, st.base + st.h do p(y, (y == st.base + st.h) and X.rb or X.rune) end
                end
            end
        end
    end end
    -- the wisteria trees: a leaning trunk of dark wood, a wide flat crown of blossom, strands of it hanging down
    local tcx0, tcz0 = floor(wx / TS), floor(wz / TS)
    for tcx = tcx0 - 1, tcx0 + 1 do for tcz = tcz0 - 1, tcz0 + 1 do
        local T = grove_tree(Rm, tcx, tcz)
        if T then
            if abs(wx - T.x) <= 2 and abs(wz - T.z) <= 2 then
                for t = 1, T.h do
                    if T.x + floor(T.lx * t / T.h + 0.5) == wx and T.z + floor(T.lz * t / T.h + 0.5) == wz and T.base + t > surf then p(T.base + t, X.glog) end
                end
            end
            local ddx, ddz = wx - T.cx, wz - T.cz
            local rho2 = (ddx * ddx + ddz * ddz) / (T.rx * T.rx)
            if rho2 < 1 then
                local ry = T.ry
                for dy = -floor(ry), floor(ry) do
                    if rho2 + (dy / ry) ^ 2 < 1 and H(wx * 7 + dy, wz, 947) > 0.12 and T.cy + dy > surf then p(T.cy + dy, X.wis) end
                end
                if rho2 > 0.2 and H(wx, wz, 948) < 0.3 then
                    local bot = T.cy - floor(ry * sqrt(1 - rho2))
                    local len = 2 + floor(H(wx, wz, 949) * 6)
                    for k = 1, len do if bot - k > surf then p(bot - k, X.wvine) end end
                end
            end
        end
    end end
    return top + Rm.hmax
end

-- ================================================================================================================================
-- THE SUNKEN CITADEL
-- ================================================================================================================================
-- What stands at a column: the paved floor's height (py), the wall from py+k0 to py+k1, and small extras. One table, reused.
local S = {}
local function sreset() S.py, S.k0, S.k1, S.win, S.band, S.deco, S.dh, S.chest, S.keytop = nil, 1, 0, false, false, nil, 0, nil, false end
local function broken(base, wx, wz, s) return max(0, base - floor(vnoise(wx * 0.5, wz * 0.5, s) * base * 0.8)) end

-- the Great Citadel: curtain wall (gate towards the causeway), four corner towers, a keep with a spire of light
local function great(Rm, wx, wz, gu, gv, top)
    local m = max(abs(gu), abs(gv))
    if m >= 25 then S.py = top + 1; return end                 -- a step down, a paved apron
    S.py = top + 3
    local sd = Rm.sid
    -- corner towers
    for _, sx in ipairs({ -1, 1 }) do for _, sz in ipairs({ -1, 1 }) do
        local tm = max(abs(gu - 22 * sx), abs(gv - 22 * sz))
        if tm <= 3 then
            if tm == 3 then S.k1 = broken(20 + floor(H(sx + 2, sz + 2, sd + 990) * 10), wx, wz, 74); S.win = true
            elseif tm == 0 then S.chest = "tower" end
            return
        end
    end end
    if m == 22 or m == 23 then                                   -- the curtain wall, broken, with a gateway
        if gu >= 22 and abs(gv) <= 3 then S.k0, S.k1 = 7, 9
        else S.k1 = broken(9, wx, wz, 71) end
        return
    end
    if m <= 8 then                                               -- the keep
        if m >= 7 then
            S.k1 = broken(30 + floor(H(1, 1, sd + 991) * 8), wx, wz, 75); S.win = true
            if gu >= 7 and abs(gv) <= 1 then S.k0 = 5 end                -- the doorway
        elseif abs(gu) <= 1 and abs(gv) <= 1 then S.k1 = 50 - floor(vnoise(wx * 0.6, wz * 0.6, 79) * 6); S.band, S.keytop = true, true
        elseif abs(gu) == 4 and abs(gv) == 4 then S.k1 = broken(13, wx, wz, 77)
        elseif gu == -4 and gv == 0 then S.chest = "castle"
        elseif gu == 4 and gv == 0 then S.deco = "altar" end
        return
    end
    if (abs(gu) == 14 and gv == 0) or (gu == 0 and abs(gv) == 14) then S.deco, S.dh = "monolith", 4 end
end

-- a district of the drowned city (28 x 28): what stands in it depends on the district's hash
local function district(Rm, wx, wz, top)
    local dx0, dz0 = floor(wx / 28), floor(wz / 28)
    local sd = Rm.sid
    local t = H(dx0, dz0, sd * 3 + 960)
    if t < 0.26 then return end
    local cx, cz = dx0 * 28 + 14 + floor((H(dx0, dz0, sd * 3 + 961) - 0.5) * 5), dz0 * 28 + 14 + floor((H(dx0, dz0, sd * 3 + 962) - 0.5) * 5)
    local lx, lz = wx - cx, wz - cz
    if H(dx0, dz0, sd * 3 + 963) < 0.5 then lx, lz = lz, lx end
    local m = max(abs(lx), abs(lz))
    if m > 11 then return end
    local hh = H(dx0, dz0, sd * 3 + 964)
    if t < 0.44 then                                              -- a broken tower
        if m <= 4 then
            S.py = top + 1
            if m == 3 then S.k1 = broken(9 + floor(hh * 20), wx, wz, 81); S.win = true; if lz == 3 and lx == 0 then S.k0 = 4 end end
        end
    elseif t < 0.56 then                                          -- a spire
        if m <= 3 then
            S.py = top + 1
            if abs(lx) <= 1 and abs(lz) <= 1 then
                local total = 26 + floor(hh * 20)
                if lx == 0 and lz == 0 then S.k1 = total - floor(vnoise(wx * 0.6, wz * 0.6, 82) * 5) else S.k1 = floor(total * 0.55) - floor(vnoise(wx * 0.6, wz * 0.6, 83) * 6) end
                S.band = true
            end
        end
    elseif t < 0.68 then                                          -- a colonnade
        if abs(lx) <= 11 and abs(lz) <= 3 then
            S.py = top + 1
            if abs(lz) == 3 and lx % 4 == 0 and abs(lx) <= 8 then S.k1 = max(1, broken(6 + floor(H(wx, wz, 84) * 5), wx, wz, 85)) end
        end
    elseif t < 0.78 then                                          -- an arch
        if abs(lx) <= 6 and abs(lz) <= 2 then
            S.py = top + 1
            if abs(lx) == 5 and abs(lz) <= 1 then S.k1 = 10 + floor(H(wx, wz, 86) * 4)
            elseif abs(lx) < 5 and abs(lz) <= 1 and vnoise(wx * 0.4, wz * 0.4, 87) > 0.3 then S.k0, S.k1 = 12, 13 end
        end
    elseif t < 0.9 then                                           -- a plaza with a monolith and four lamps
        if m <= 7 then
            S.py = top + 1
            if lx == 0 and lz == 0 then S.deco, S.dh = "monolith", 7 + floor(hh * 4)
            elseif abs(lx) == 7 and abs(lz) == 7 then S.deco = "lamp" end
        end
    else                                                          -- a temple on steps
        if m <= 9 then
            S.py = (m <= 8) and top + 2 or top + 1
            if abs(lx) == 6 and abs(lz) == 6 then S.k1 = broken(8 + floor(hh * 5), wx, wz, 88)
            elseif lz == -8 and abs(lx) <= 8 then S.k1 = broken(6, wx, wz, 89); S.win = true
            elseif lx == 0 and lz == 0 then S.deco = "altar"
            elseif lx == 0 and lz == -6 then S.chest = "abyss"
            elseif abs(lx) == 6 and lz == 0 then S.deco, S.dh = "monolith", 4 end
        end
    end
end

local function citadel_column(Rm, X, put, fall, x, z, wx, wz)
    local function p(y, id) if id then put(x, y, z, id) end end
    local f, _, _, dx, dz = shape(Rm, wx, wz)
    if f >= 1.08 then return nil end
    local top = Rm.top
    local d, ang = sqrt(dx * dx + dz * dz), atan(dz, dx)
    -- where the flood spills over the rim
    local channel, fallsd
    for _, fa in ipairs(Rm.falls) do
        local dd = ((ang - fa + pi) % (2 * pi)) - pi
        local sd = d * abs(sin(dd))
        if abs(dd) < 1.2 and sd < 3.2 then channel, fallsd = true, sd end
    end
    if f >= 1 then
        if channel then fall_down(fall, x, z, wx, wz, top, fallsd) end
        return top + Rm.hmax
    end
    local g = Rm.gate
    local gu, gv = dx * cos(g) + dz * sin(g), -dx * sin(g) + dz * cos(g)
    local nz = vnoise(wx * 0.05, wz * 0.05, 970)
    -- the ground: a flooded basin, ringed by a ridge of cliffs that is highest about nine tenths of the way out
    local bed
    if f < 0.8 then bed = top - 5 + floor(nz * 3)
    else
        local t = (f - 0.8) / 0.2
        local hgt = t < 0.5 and (-5 + 14 * smooth(t / 0.5)) or (9 - 7 * smooth((t - 0.5) / 0.5))
        bed = top + floor(hgt + (nz - 0.5) * 3 + 0.5)
    end
    if channel and f > 0.7 then bed = min(bed, top - 2) end
    local road = gu > 26 and abs(gv) <= 2
    if gu > 0 and abs(gv) <= 3 and f >= 0.8 and not channel then bed = top + 1; road = road or abs(gv) <= 2 end      -- the gate in the ridge
    -- what stands here
    sreset()
    local m = max(abs(gu), abs(gv))
    if m <= 26 then great(Rm, wx, wz, gu, gv, top)
    elseif road then
        S.py = top + 1
        if gu % 8 == 0 and abs(gv) == 2 then S.deco = "lamp"
        elseif gu % 16 == 8 and abs(gv) == 2 then S.deco, S.dh = "monolith", 5
        elseif abs(gu - 40) <= 1 or abs(gu - 70) <= 1 then
            if abs(gv) == 2 then S.k1 = 11 end
        end
    elseif f < 0.76 and not channel then district(Rm, wx, wz, top) end
    -- the ground and the rock under it
    local py = S.py
    local surf = bed
    if py and py > bed then surf = py end
    body(Rm, X, p, wx, wz, f, bed)
    p(bed - 2, X.rs); p(bed - 1, X.rs)
    local floor_block = (f >= 0.8) and X.rm or ((H(wx, wz, 977) > 0.97) and X.glow or ((H(wx, wz, 979) > 0.7) and X.rm or X.rb))
    p(bed, floor_block)
    if py then
        for y = bed + 1, py do p(y, (H(wx, y * 5 + wz, 980) > 0.8) and X.rm or X.rb) end
    elseif bed < top then
        for y = bed + 1, top do p(y, X.water) end
        if f < 0.76 and H(wx, wz, 978) > 0.986 then for y = bed + 1, top + floor(H(wx, wz, 981) * 3) do p(y, X.rb) end end        -- a broken pillar standing in the water
    elseif f > 0.85 and H(wx, wz, 982) > 0.985 then p(bed + 1, X.cluster) end
    -- teal murk lying on the water and the streets
    local my = max(surf, top) + 1
    if vnoise(wx * 0.04, wz * 0.04, 975) > 0.56 and H(wx, wz, 976) > 0.55 then p(my, X.mist); if H(wx, wz, 983) > 0.7 then p(my + 1, X.mist) end end
    if not py then return top + Rm.hmax end
    -- the stonework
    local wall_py = py
    for k = S.k0, S.k1 do
        local skip = S.win and (k % 8 == 5 or k % 8 == 6) and ((wx * 3 + wz * 2) % 5 == 0)
        if not skip then
            local blk
            if S.band and k % 9 == 0 then blk = X.glow
            else
                local r = H(wx, wall_py + k * 3 + wz, 990)
                blk = (r < 0.035) and X.runeb or ((r < 0.05) and X.glow or ((r < 0.40) and X.rm or X.rb))
            end
            p(wall_py + k, blk)
        end
    end
    if S.keytop and S.k1 > 0 then p(wall_py + S.k1 + 1, X.key_lit) end
    if S.deco == "monolith" then for k = 1, S.dh do p(wall_py + k, X.rune) end
    elseif S.deco == "lamp" then p(wall_py + 1, X.post); p(wall_py + 2, X.post); p(wall_py + 3, X.lantern or X.glow)
    elseif S.deco == "altar" then p(wall_py + 1, X.ped or X.rb); p(wall_py + 2, X.cluster) end
    if S.chest and R.castle_loot then
        local mk = S.chest == "castle" and X.mk_castle or (S.chest == "tower" and X.mk_tower or X.mk_abyss)
        if mk then p(wall_py + 1, mk) end
    end
    return top + Rm.hmax
end

R.grove_ground = grove_ground          -- (for tools and tests)
R.realm_builders.grove = grove_column
R.realm_builders.citadel = citadel_column

-- ---- the hooks the dimension's generator calls ----------------------------------------------------------------------------------------
-- Draws every realm that covers this column; returns the height above which sky decoration (ships, debris, cumulus) may sit, or nil if none does.
function R.realm_column(realms, put, fall, x, z, wx, wz)
    local X, clear = realm_ids(), nil
    for _, Rm in ipairs(realms) do
        local build = R.realm_builders[Rm.kind]
        if build then
            local c = build(Rm, X, put, fall, x, z, wx, wz)
            if c and (not clear or c > clear) then clear = c end
        end
    end
    return clear
end

-- the height of the ground (or the water) a visitor would stand on at a column, for the portal's arrival platform
function R.realm_surface_at(wx, wz)
    local Rm, f = R.realm_at(wx, wz)
    if not Rm then return nil end
    if Rm.kind == "grove" then
        local g = grove_ground(Rm, wx, wz)
        return max(g.surf, Rm.top - 1), Rm
    end
    return Rm.top + 1, Rm
end

-- the nearest realm of a kind to a column (for /riftrealm): searches outwards through the realm grid
function R.nearest_realm(wx, wz, kind)
    local cell, best, bd = R.realm_cell, nil, nil
    local c0x, c0z = floor(wx / cell), floor(wz / cell)
    for rad = 0, 12 do
        for cx = c0x - rad, c0x + rad do for cz = c0z - rad, c0z + rad do
            if max(abs(cx - c0x), abs(cz - c0z)) == rad then
                local Rm = realm_of(cx, cz)
                if Rm and (not kind or Rm.kind == kind) then
                    local dd = (Rm.ox - wx) ^ 2 + (Rm.oz - wz) ^ 2
                    if not bd or dd < bd then best, bd = Rm, dd end
                end
            end
        end end
        if best and rad >= 1 then break end
    end
    return best
end

-- /riftrealm [citadel|grove]: operators (and everyone in creative) travel to the nearest realm of that kind
if chat and chat.register_command then
    chat.register_command("riftrealm", "/riftrealm [citadel|grove]", "Travel to the nearest massive realm of the Rift (creative testing)")
    events.on("chat_command", function(e)
        if e.text:match("^(%S+)") ~= "riftrealm" then return end
        e:handle()
        local kind = e.text:match("^%S+%s+(%S+)")
        local name = engine.get_player_name and engine.get_player_name()
        local px, _, pz = 0, 0, 0
        if engine.get_player_position then px, _, pz = engine.get_player_position() end
        px, pz = px or 0, pz or 0
        local Rm = R.nearest_realm(px, pz, kind)
        if not Rm then e.reply((kind and ("No realm of kind '" .. kind .. "' near you.")) or "No realm found."); return end
        local y = (Rm.kind == "grove") and (Rm.top + 14) or (Rm.top + 12)
        local tx, tz = Rm.ox, Rm.oz
        if Rm.kind == "citadel" then tx, tz = floor(Rm.ox + cos(Rm.gate) * 60), floor(Rm.oz + sin(Rm.gate) * 60) end        -- on the causeway
        local cur = engine.get_player_dimension and engine.get_player_dimension(name)
        if cur ~= "rift:rift" and engine.set_player_dimension then engine.set_player_dimension(name, "rift:rift", tx + 0.5, y, tz + 0.5)
        elseif engine.teleport_player then engine.teleport_player(name, tx + 0.5, y, tz + 0.5) end
        e.reply(("To %s at %d, %d."):format(Rm.name, tx, tz))
    end)
end
