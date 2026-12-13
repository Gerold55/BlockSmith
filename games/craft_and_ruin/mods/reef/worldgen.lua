-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- The deep ocean: what the Verdigris Reef puts on the sea floor. A world-generator stage (terrain.register_stage) that runs once per chunk
-- after the standard ones. Everything is built INSIDE its chunk, so nothing depends on the order chunks are made in.
--   * every deep chunk: abyssal kelp forests, air-vent sponges, little coral tufts, barnacle outcrops (some with pearl geodes)
--   * about 1 chunk in 5: a coral spire (a bioluminescent megastructure with table-coral plates)
--   * about 1 chunk in 14: a sunken landmark: the Observatory, the Drowned Viaduct, the Deep Coral Shrine or the Submerged Dock & Crane
-- Tune it:  reef.config = { deep = 16, spire_chance = 0.2, landmark_chance = 0.07 }  (before the world is made; see docs/guides/reef.md)
reef.config = reef.config or { deep = 16, spire_chance = 0.20, landmark_chance = 0.07, scatter = 1.0 }
if not (terrain and terrain.register_stage and terrain.column) then return end
local floor, sqrt, abs, max, min, cos, sin, pi = math.floor, math.sqrt, math.abs, math.max, math.min, math.cos, math.sin, math.pi

-- a deterministic number 0..1 from three integers
local function H(a, b, salt)
    local h = (floor(a) * 73856093) ~ (floor(b) * 19349663) ~ (floor(salt) * 83492791)
    h = (h ~ (h >> 13)) * 1274126177
    h = h ~ (h >> 16)
    return (h & 0xFFFFFF) / 0x1000000
end
reef.hash = H
-- true if chunk (cx, cz) is one that may hold a landmark (it still needs flat deep seabed when generated)
function reef.landmark_chunk(cx, cz) return H(cx, cz, 1) < reef.config.landmark_chance end

local B
local function ids()
    if B then return B end
    local function id(n, fallback)
        local v = engine.get_block_id(n)
        if (not v or v == 0) and fallback then v = engine.get_block_id(fallback) end
        return (v and v ~= 0) and v or nil
    end
    local st_ok, S = pcall(require, "structures")
    local mark = st_ok and S and S._marker_name and S._marker_name("loot:reef:chests/salvage")
    B = { ver = id("verdigris_masonry", "stone"), bar = id("deepslate_barnacle", "stone"), geo = id("pearl_geode"), star = id("star_coral"),
          corals = { id("coral_purple"), id("coral_pink"), id("coral_orange"), id("coral_cyan") }, sponge = id("air_vent_sponge"),
          oak = id("waterlogged_oak", "log_oak"), planks = id("planks_oak"), kelp = id("abyssal_kelp"), kelp_top = id("abyssal_kelp_top"),
          bell = id("diving_bell"), glass = id("glass"), water = id("water"), bars = id("iron_bars", "chain"),
          mark = mark and id(mark), stone = id("stone"), sand = id("sand"), gravel = id("gravel"), clay = id("clay") }
    return B
end

reef.landmarks = { "observatory", "viaduct", "shrine", "dock" }

terrain.register_stage("reef", { order = 1260, scope = "chunk", run = function(s)
    local C = reef.config
    local chunk, cx, cz, x0, z0 = s.chunk, s.cx, s.cz, s.x0, s.z0
    local SEA = terrain.SEA or 62
    local mid = terrain.column(x0 + 8, z0 + 8)
    if not mid or not mid.y or SEA - mid.y < C.deep then return end
    local X = ids()
    if not (X.ver and X.star and X.water) then return end
    local function put(lx, y, lz, id) if id and lx >= 0 and lx <= 15 and lz >= 0 and lz <= 15 and y >= 1 and y < 250 then chunk:set_block(lx, y, lz, id) end end
    local function floor_y(lx, lz) return terrain.column(x0 + lx, z0 + lz).y end
    local function in_water(lx, lz) local c = terrain.column(x0 + lx, z0 + lz); return c.y < SEA - 6 end
    local function coral(wx, wz, y, tier)               -- the colour of coral at a height
        local r = H(wx * 3 + y, wz, 21)
        if r < 0.16 then return X.star end
        local list = X.corals
        local k = ((tier or 0) + floor(r * 7)) % 4 + 1
        return list[k] or X.star
    end

    local r = H(cx, cz, 1)
    local used = false

    -- ---- the sunken landmarks ------------------------------------------------------------------------------------------------
    if r < C.landmark_chance then
        local ys, ok = {}, true
        local base, top = 999, 0
        for dx = -6, 6, 3 do for dz = -6, 6, 3 do
            if not in_water(8 + dx, 8 + dz) then ok = false end
            local y = floor_y(8 + dx, 8 + dz)
            base, top = min(base, y), max(top, y)
        end end
        if ok and top - base <= 5 then
            used = true
            local kind = reef.landmarks[floor(H(cx, cz, 2) * #reef.landmarks) + 1]
            local function P(dx, y, dz, id) put(8 + dx, y, 8 + dz, id) end
            local function ruined(dx, y, dz, ch) return H(cx * 16 + dx + y * 7, cz * 16 + dz, 33) < ch end
            local function solid_block(dx, y, dz, id, ch) if not ruined(dx, y, dz, ch or 0.1) then P(dx, y, dz, id) else P(dx, y, dz, X.water) end end
            -- level the ground: stone up to the floor level, water cleared above it
            local function pad(shape)
                for dx = -7, 7 do for dz = -7, 7 do
                    if shape(dx, dz) then
                        local fy = floor_y(8 + dx, 8 + dz)
                        for y = base, fy do P(dx, y, dz, X.bar) end
                        for y = fy + 1, min(fy + 6, SEA - 1) do if y > base then P(dx, y, dz, X.water) end end
                    end
                end end
            end
            if kind == "observatory" then
                pad(function(dx, dz) return dx * dx + dz * dz <= 45 end)
                for dx = -6, 6 do for dz = -6, 6 do
                    local d2 = dx * dx + dz * dz
                    if d2 <= 42 then P(dx, base + 1, dz, X.ver) end
                    if d2 <= 6 then P(dx, base + 1, dz, X.star) elseif d2 <= 14 then P(dx, base + 1, dz, X.bar) end   -- the astronomical dial
                    if d2 >= 30 and d2 <= 42 then solid_block(dx, base + 2, dz, X.ver, 0.25) end                     -- a low wall round the edge
                end end
                for k = 0, 7 do                                                                                    -- eight columns
                    local a = k * pi / 4
                    local px, pz = floor(5 * cos(a) + 0.5), floor(5 * sin(a) + 0.5)
                    local hh = (k % 3 == 0) and 4 or 7
                    for y = 2, hh do solid_block(px, base + y, pz, X.ver, 0.05) end
                    if hh == 7 then P(px, base + 8, pz, X.star) end
                end
                for dx = -6, 6 do for dz = -6, 6 do for y = 0, 6 do                                                  -- the dome
                    local d = sqrt(dx * dx + dz * dz + y * y)
                    if d >= 4.7 and d <= 5.8 and not (abs(dx) <= 1 and dz >= 3 and y <= 3) then
                        if dx == 0 or dz == 0 or abs(dx) == abs(dz) then P(dx, base + 8 + y, dz, ruined(dx, y, dz, 0.15) and X.water or X.star)
                        elseif X.glass and not ruined(dx, y, dz, 0.35) then P(dx, base + 8 + y, dz, X.glass) end
                    end
                end end end
                for dx = -1, 1 do for dz = -1, 1 do P(dx, base + 2, dz, X.ver) end end                                  -- the pedestal
                P(0, base + 3, 0, X.mark or X.star)
                P(1, base + 3, 1, X.star); P(-1, base + 3, -1, X.star)
            elseif kind == "viaduct" then
                pad(function(dx, dz) return abs(dz) <= 3 end)
                local pillars = { -6, -2, 2, 6 }
                local open = { [0] = 0, [1] = 4, [2] = 5 }
                for dx = -7, 7 do
                    local dp = 9
                    for _, p in ipairs(pillars) do dp = min(dp, abs(dx - p)) end
                    for _, dz in ipairs({ -2, 2 }) do
                        for y = 1, 8 do
                            if dp == 0 or y > (open[dp] or 5) then solid_block(dx, base + y, dz, X.ver, 0.08) end
                        end
                    end
                    for dz = -2, 2 do                                                                                -- the deck, broken in the middle
                        if not (dx >= 1 and dx <= 3 and abs(dz) <= 1) then solid_block(dx, base + 9, dz, X.ver, 0.22) end
                    end
                end
                for _, dx in ipairs({ -6, 2 }) do P(dx, base + 10, 2, X.star) end                                       -- a few glowing lamps
                P(6, base + 10, -2, X.mark or X.star)
            elseif kind == "shrine" then
                pad(function(dx, dz) return abs(dx) <= 5 and abs(dz) <= 5 end)
                for dx = -5, 5 do for dz = -5, 5 do
                    P(dx, base + 1, dz, X.ver)
                    if abs(dx) <= 3 and abs(dz) <= 3 then P(dx, base + 2, dz, X.ver) end
                    if abs(dx) <= 1 and abs(dz) <= 1 then P(dx, base + 3, dz, X.bar) end
                end end
                P(0, base + 4, 0, X.star); P(0, base + 5, 0, X.star)
                P(2, base + 3, 3, X.mark or X.star)
                for _, c in ipairs({ { -5, -5 }, { 5, -5 }, { -5, 5 }, { 5, 5 } }) do                                   -- giant glowing coral at the corners
                    local hh = 6 + floor(H(cx + c[1], cz + c[2], 5) * 5)
                    for y = 2, hh do
                        for dx = -1, 1 do for dz = -1, 1 do
                            if abs(dx) + abs(dz) <= (y < hh * 0.6 and 2 or 1) then P(c[1] + dx, base + y, c[2] + dz, coral(cx * 16 + c[1] + dx, cz * 16 + c[2] + dz, y, 1)) end
                        end end
                    end
                end
            else -- dock and crane
                pad(function(dx, dz) return abs(dx) <= 6 and abs(dz) <= 4 end)
                for dx = -6, 6, 3 do for dz = -3, 3, 3 do                                                             -- the piles
                    for y = 1, 7 do P(dx, base + y, dz, X.oak) end
                end end
                for dx = -6, 6 do for dz = -3, 3 do                                                                   -- the deck
                    if not ruined(dx, 7, dz, 0.2) then P(dx, base + 8, dz, X.planks or X.oak) end
                end end
                for y = 9, 16 do P(5, base + y, -3, X.oak) end                                                        -- the crane's mast
                for dx = -4, 5 do P(dx, base + 16, -3, X.oak) end                                                     -- and boom
                if X.bars then for y = 12, 15 do P(-4, base + y, -3, X.bars) end end                                  -- the chain
                P(-4, base + 11, -3, X.bell or X.star)                                                                -- the bell it lowers
                P(0, base + 9, 2, X.mark or X.star)
                P(-3, base + 9, 2, X.sponge or X.star)
            end
        end
    end

    -- ---- a coral spire ------------------------------------------------------------------------------------------------------
    if not used and r >= 0.5 and H(cx, cz, 3) < C.spire_chance then
        local sx, sz = 6 + floor(H(cx, cz, 4) * 4), 6 + floor(H(cx, cz, 5) * 4)
        local fy = floor_y(sx, sz)
        local hmax = min(SEA - fy - 4, 26)
        if hmax >= 10 then
            local hh = 12 + floor(H(cx, cz, 6) * (hmax - 11))
            hh = min(hh, hmax)
            local tier = floor(H(cx, cz, 7) * 4)
            for y = 0, hh do
                local t = y / hh
                local rad = 0.8 + 3.0 * (1 - t) ^ 0.8
                local ri = floor(rad + 1)
                for dx = -ri, ri do for dz = -ri, ri do
                    local wob = (H(cx * 16 + sx + dx, cz * 16 + sz + dz + y * 3, 8) - 0.5) * 1.6
                    if sqrt(dx * dx + dz * dz) <= rad + wob then
                        put(sx + dx, fy + y, sz + dz, coral(x0 + sx + dx, z0 + sz + dz, y, tier + floor(t * 3)))
                    end
                end end
            end
            for _, f in ipairs({ 0.35, 0.55, 0.75 }) do                                                            -- table-coral plates
                local y = fy + floor(hh * f)
                local pr = 5 - f * 3
                for dx = -5, 5 do for dz = -5, 5 do
                    local d = sqrt(dx * dx + dz * dz)
                    if d <= pr and d >= 1.5 and H(x0 + sx + dx, z0 + sz + dz, 9 + f * 10) < 0.92 then
                        put(sx + dx, y, sz + dz, d > pr - 1 and X.star or coral(x0 + sx + dx, z0 + sz + dz, y, tier + 1))
                    end
                end end
            end
            put(sx, fy + hh + 1, sz, X.star)
        end
    end

    -- ---- scatter: kelp forests, sponges, tufts and barnacle outcrops (columns picked by their own hash) -----------------------
    local scat = C.scatter or 1
    for lx = 0, 15 do for lz = 0, 15 do
        local wx, wz = x0 + lx, z0 + lz
        local u = H(wx, wz, 10) / scat
        if u < 0.06 then
            local c = terrain.column(wx, wz)
            local fy = c.y
            local depth = SEA - fy
            if depth >= 8 and chunk:get_block(lx, fy + 1, lz) == X.water then
                if u < 0.024 and X.kelp then
                    local hh = min(depth - 2, 4 + floor(H(wx, wz, 11) * 9))
                    for k = 1, hh do
                        local id = (k == hh) and X.kelp_top or X.kelp
                        if chunk.set_block_with_meta then chunk:set_block_with_meta(lx, fy + k, lz, id, 1) else chunk:set_block(lx, fy + k, lz, id) end
                    end
                elseif u < 0.034 and X.sponge then
                    put(lx, fy + 1, lz, X.sponge)
                    if H(wx, wz, 12) < 0.4 then put(lx, fy + 2, lz, X.sponge) end
                elseif u < 0.048 then
                    local hh = 1 + floor(H(wx, wz, 13) * 3)
                    for k = 1, hh do put(lx, fy + k, lz, coral(wx, wz, k, 0)) end
                    if H(wx, wz, 14) < 0.3 then put(lx, fy + hh + 1, lz, X.star) end
                else
                    local rad = 1.5 + H(wx, wz, 15) * 1.2
                    local ri = floor(rad + 1)
                    local has_geo = X.geo and H(wx, wz, 16) < 0.3
                    for dx = -ri, ri do for dz = -ri, ri do for dy = 0, ri do
                        if sqrt(dx * dx + dz * dz + dy * dy * 1.4) <= rad then
                            local deep = dx * dx + dz * dz + dy * dy <= 1
                            put(lx + dx, fy + dy, lz + dz, (has_geo and deep and dy >= 1) and X.geo or X.bar)
                        end
                    end end end
                end
            end
        end
    end end
end })
print("[Reef] world generation stage registered")
