-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- The Light-Weaving Portal: a sunken, flat (horizontal) 5x5 sun-well.
--   Build: dig a 7x7 square one block down; line its edge (the 24 blocks of the ring) with Carved Limestone, Bronze Trim, Gilded Prism-Glass, Solar Glass
--   or a Focus Lens Pedestal; the 5x5 inside stays open. Then USE a Prism Focus Lens on the inside (right-click the floor of the basin).
--   The basin fills with a shimmering light pool; step down into it and wait (3 seconds, at once in creative) to cross to the Prism Chasm.
--   Corner pylons, steps and glass inlay are decoration (they are in the picture; the game does not require them).
--   Ruined sun-wells wait in the overworld (about 1 chunk in 120, on flat land): ring blocks missing, moss on the stones, pylons broken.
-- Settings (PRISM.*):  portal_delay 3 (seconds in the pool)   ruin_chance 0.008 (per chunk; 0 = none)
-- /prism gives the parts (creative testing).
PRISM = PRISM or {}
local P = PRISM
P.portal_delay = P.portal_delay or 3
P.ruin_chance = P.ruin_chance or 0.008
local floor = math.floor

local FRAME = { "prism:limestone", "prism:bronze", "prism:gilded_glass", "prism:solar_glass", "prism:tile" }
P.FRAME = FRAME

-- Builds a finished sun-well like the guide's picture, pool plane at y = G-1, centred on x, z, on level ground G:
--   ring 5..4  stepped limestone rim (ring 4 flush with the ground, ring 3 one step down, the basin floor one more)
--   ring 3     the 24-block rim of the 5x5 pool (limestone bricks with a bronze trim)
--   floor      Refracting Prism-Stone with Gilded Glass tiles at the 4 corners and 4 edge-middles; a Bronze Lens Pedestal stands in the centre
--   corners    four Bronze Mirror Pylons, one 1x2 pylon (3 high on its limestone plinth), on the corners of the rim
local function build_well(x, G, z, opts)
    opts = opts or {}
    local set = opts.set or engine.set_block
    local function S(px, py, pz, b) set(px, py, pz, b) end
    for dx = -5, 5 do for dz = -5, 5 do
        local ring = math.max(math.abs(dx), math.abs(dz))
        for h = 1, 6 do if ring <= 4 then S(x + dx, G + h, z + dz, "air") end end
        if ring <= 3 then S(x + dx, G, z + dz, "air") end
        if ring == 4 then S(x + dx, G, z + dz, "prism:limestone") end
        if ring == 3 then   -- the channel around the pool: bronze corners, and between them tiles of Gilded Glass and turquoise Prism-Stone
            local corner = math.abs(dx) == 3 and math.abs(dz) == 3
            local along = (math.abs(dx) == 3) and dz or dx
            S(x + dx, G - 1, z + dz, corner and "prism:bronze" or ((along % 2 == 0) and "prism:gilded_glass" or "prism:tile"))
            S(x + dx, G - 2, z + dz, "prism:limestone")
        end
        if ring <= 2 then
            S(x + dx, G - 1, z + dz, "air")
            local edge = (math.abs(dx) == 2 or math.abs(dz) == 2)
            local glass = edge and ((math.abs(dx) == 2 and math.abs(dz) % 2 == 0) or (math.abs(dz) == 2 and math.abs(dx) % 2 == 0))   -- corners and the middles
            S(x + dx, G - 2, z + dz, glass and "prism:gilded_glass" or "prism:tile")
        end
    end end
    S(x, G - 1, z, "prism:lens_socket")                                              -- the focal pedestal, in the middle (the portal leaves it standing)
    S(x, G - 2, z, "prism:bronze")
    for _, c in ipairs({ { -4, -4 }, { 4, -4 }, { -4, 4 }, { 4, 4 } }) do          -- the four corner pylons, 3 blocks tall
        S(x + c[1], G, z + c[2], "prism:limestone")
        S(x + c[1], G + 1, z + c[2], "prism:pylon"); S(x + c[1], G + 2, z + c[2], "prism:pylon_top")
    end
end
P.build_well = build_well

-- The light show of a lit pool. Two parts, both real blocks (so they are lit, saved and seen by everyone):
--   the rays: four soft rays of light run between the crystals on the pylon tops (y = G + 2), round the pool;
--   the sunbeam: a tall, soft column of light stands over the Focus Lens Pedestal and climbs into the sky, strongest at the pool and fading as it rises
--   (four strengths: prism:beam, beam_1 .. beam_3; P.beam_height blocks in all). It only stands where the sky above is clear, and only in air.
-- x, z is the pool's centre, G the ground level.
P.beam_height = P.beam_height or 46
local BEAM_TIERS = { { 8, "prism:beam" }, { 18, "prism:beam_1" }, { 30, "prism:beam_2" }, { 1000, "prism:beam_3" } }
local function beam_at(h) for _, t in ipairs(BEAM_TIERS) do if h < t[1] then return t[2] end end end
P.beam_block_at = beam_at
function P.set_light_show(cx, G, cz, lit)
    local function put(x, y, z, name)
        local n = engine.get_block_name(x, y, z)
        if lit then if n == "air" then engine.set_block(x, y, z, name, { update = false }) end
        elseif n == name then engine.set_block(x, y, z, "air", { update = false }) end
    end
    for i = -3, 3 do
        put(cx + i, G + 2, cz - 4, "prism:ray_x"); put(cx + i, G + 2, cz + 4, "prism:ray_x")
        put(cx - 4, G + 2, cz + i, "prism:ray_z"); put(cx + 4, G + 2, cz + i, "prism:ray_z")
    end
    if not lit then   -- also clear what older versions drew (diagonal spokes) and the whole climb of the beam
        for i = 1, 3 do
            put(cx + i, G + 2, cz + i, "prism:ray_m4"); put(cx - i, G + 2, cz - i, "prism:ray_m4")
            put(cx + i, G + 2, cz - i, "prism:ray_m8"); put(cx - i, G + 2, cz + i, "prism:ray_m8")
        end
        for h = 0, P.beam_height + 8 do
            local n = engine.get_block_name(cx, G + h, cz)
            if PRISM.is_beam(n) then engine.set_block(cx, G + h, cz, "air", { update = false }) end
        end
        return
    end
    -- the sunbeam comes down through the Focus Lens Pedestal in the middle: no pedestal, no beam
    if engine.get_block_name(cx, G - 1, cz) == "prism:lens_socket" then
        for h = 0, P.beam_height - 1 do
            if G + h > 254 then break end
            put(cx, G + h, cz, beam_at(h))
        end
    end
end

-- Breaking the Focus Lens Pedestal stops the sunbeam over it (the rays between the pylons stay; they belong to the pylons)
local prev_broken_beam = on_block_broken
function on_block_broken(x, y, z, block, ...)
    if block == "prism:lens_socket" then
        for h = 1, P.beam_height + 8 do
            if PRISM.is_beam(engine.get_block_name(x, y + h, z)) then engine.set_block(x, y + h, z, "air", { update = false }) end
        end
    end
    if prev_broken_beam then return prev_broken_beam(x, y, z, block, ...) end
end

if portals and portals.register then
    portals.register("prism:portal", {
        frame = FRAME, block = "prism:portal",
        from = "overworld", to = "prism:chasm",
        orientations = { "y" }, min_size = { 5, 5 }, max_size = { 5, 5 },
        igniters = { "prism:focus_lens" }, keep = { "prism:lens_socket" },
        -- when the pool lights, rays of light run between the four pylon tops (the picture's beams) and a sunbeam stands over the pedestal
        on_fill = function(shape, lit) P.set_light_show(shape.x + 2, shape.y + 1, shape.z + 2, lit) end,
        -- "Must have unobstructed sky access or an aligned sun-shaft. Portal will not activate if blocked."
        can_light = function(shape, x, y, z)
            if dimensions and dimensions.current and dimensions.current() == "prism:chasm" then return true end   -- the chasm's light comes from its ancient lenses, not a sky
            local cx, cz = shape.x + 2, shape.z + 2
            for yy = shape.y + 1, math.min(shape.y + 200, 255) do
                local n = engine.get_block_name(cx, yy, cz)
                if not (PRISM.is_light(n) or n == "prism:gilded_glass" or n == "prism:solar_glass" or n == "prism:refracting" or n == "prism:pylon" or n == "prism:pylon_top" or n == "prism:sun_magnifier") then
                    return false, "The sun-well is blocked from the sky. Clear the way above it, or open a sun-shaft (a Sun Magnifier on the surface above the pool's middle burns one)."
                end
            end
            return true
        end,
        delay = P.portal_delay, creative_delay = 0, cooldown = 3,
        -- Into the chasm you arrive under the nearest SKYLIGHT (its pillar of rainbow light falls on a sunlit meadow: the sun-well stands in it, and its own sunbeam
        -- climbs up to the opening). Back out you arrive where you stood.
        destination = function(trip)
            if trip.to == "prism:chasm" and P.nearest_aperture then
                local ax, az = P.nearest_aperture(trip.x, trip.z)
                if ax then return ax + 0.5, 100, az + 0.5 end
            end
            return trip.x, trip.y, trip.z
        end,
        arrive = "find_or_build", search_radius = 24,
        build = function(trip)
            local x, z = floor(trip.aim_x), floor(trip.aim_z)
            local G
            if trip.to == "prism:chasm" then
                local h = PRISM.column(x, z)
                G = math.max(h, (P.water or 72) + 2)
                for dx = -4, 4 do for dz = -4, 4 do for y = G - 6, G - 1 do engine.set_block(x + dx, y, z + dz, "prism:travertine") end end end
            else
                local y = math.min(250, floor(trip.aim_y) + 20)
                while y > 2 do
                    local n = engine.get_block_name(x, y, z)
                    if n ~= "air" and not n:find("leaves") and not (engine.get_fluid and engine.get_fluid(x, y, z)) then break end
                    y = y - 1
                end
                G = y
            end
            build_well(x, G, z)
            return portals.create("prism:portal", trip.to, x - 2, G - 1, z - 2, "y", 5, 5)
        end,
        mobs = false,
    })
end

-- ---- ruined sun-wells in the overworld ----------------------------------------------------------------------------------------
if terrain and terrain.register_stage and terrain.column and P.ruin_chance > 0 then
    local ids
    terrain.register_stage("prism_sun_well_ruin", { order = 1270, scope = "chunk", run = function(s)
        local chunk, cx, cz, x0, z0 = s.chunk, s.cx, s.cz, s.x0, s.z0
        local H = PRISM.hash
        if not H or H(cx, cz, 200) >= P.ruin_chance * 6 or H(cx, cz, 201) >= 0.1666 then return end
        local SEA = terrain.SEA or 62
        local mid = terrain.column(x0 + 8, z0 + 8)
        if not mid or not mid.y or mid.y <= SEA + 1 or mid.y > 130 then return end
        local G = mid.y
        for _, o in ipairs({ { -5, -5 }, { 5, 5 }, { -5, 5 }, { 5, -5 } }) do         -- level land only
            local c = terrain.column(x0 + 8 + o[1], z0 + 8 + o[2])
            if not c or not c.y or math.abs(c.y - G) > 2 then return end
        end
        if not ids then
            local function id(n) return engine.get_block_id(n) end
            ids = { air = id("air"), lime = id("prism:limestone"), bronze = id("prism:bronze"), gilded = id("prism:gilded_glass"), socket = id("prism:lens_socket"),
                    moss = id("prism:moss"), refr = id("prism:refracting"), pylon = id("prism:pylon"), pylon_top = id("prism:pylon_top"), mbrick = id("prism:moss_brick"), tile = id("prism:tile"), dirt = id("dirt") }
            for k, v in pairs(ids) do if not v or v == 0 then ids[k] = ids.lime or 1 end end
        end
        local function put(lx, y, lz, b) if lx >= 0 and lx <= 15 and lz >= 0 and lz <= 15 and y >= 1 and y < 250 then chunk:set_block(lx, y, lz, b) end end
        local function gone(a, b, salt, p) return H(cx * 16 + a, cz * 16 + b, salt) < p end
        for dx = -5, 5 do for dz = -5, 5 do
            local ring = math.max(math.abs(dx), math.abs(dz))
            local lx, lz = 8 + dx, 8 + dz
            if ring <= 4 then for h = 1, 4 do put(lx, G + h, lz, ids.air) end end
            if ring <= 3 then
                put(lx, G, lz, ids.air); put(lx, G - 1, lz, ring <= 2 and ids.air or ids.lime); put(lx, G - 2, lz, ring <= 2 and (((math.abs(dx) == 2 and math.abs(dz) % 2 == 0) or (math.abs(dz) == 2 and math.abs(dx) % 2 == 0)) and ids.gilded or ids.tile) or ids.lime)
                if ring == 3 and not gone(dx, dz, 202, 0.35) then
                    local corner = math.abs(dx) == 3 and math.abs(dz) == 3
                    local along = (math.abs(dx) == 3) and dz or dx
                    put(lx, G - 1, lz, corner and ids.bronze or ((along % 2 == 0) and ids.gilded or ids.tile))
                end
                if ring <= 2 and gone(dx, dz, 203, 0.4) then put(lx, G - 1, lz, ids.moss) end   -- moss in the basin
            elseif ring == 4 then
                if not gone(dx, dz, 204, 0.3) then put(lx, G, lz, ((dx + dz) % 4 == 0) and ids.bronze or ids.lime) end
                if gone(dx, dz, 205, 0.25) then put(lx, G + 1, lz, ids.moss) end
            end
        end end
        put(8, G - 1, 8, ids.socket)
        for _, c in ipairs({ { -4, -4 }, { 4, -4 }, { -4, 4 }, { 4, 4 } }) do
            if not gone(c[1], c[2], 206, 0.3) then
                put(8 + c[1], G, 8 + c[2], ids.lime)
                local tall = 1 + floor(H(cx * 16 + c[1], cz * 16 + c[2], 207) * 2)
                put(8 + c[1], G + 1, 8 + c[2], ids.pylon); if tall >= 2 then put(8 + c[1], G + 2, 8 + c[2], ids.pylon_top) end
            end
        end
    end })
end

-- ---- /prism --------------------------------------------------------------------------------------------------------------------
if chat and chat.register_command and events and events.on and engine.give_item then
    chat.register_command("prism", "/prism", "Gives the parts of a Light-Weaving Portal (testing)")
    events.on("chat_command", function(e)
        if (e.text or ""):match("^(%S+)") ~= "prism" then return end
        if e.handle then e:handle() end
        for _, it in ipairs({ { "prism:limestone", 40 }, { "prism:tile", 24 }, { "prism:bronze", 8 }, { "prism:gilded_glass", 12 }, { "prism:lens_socket", 1 }, { "prism:sun_magnifier", 1 }, { "prism:pylon", 8 }, { "prism:focus_lens", 1 }, { "prism:sun_crystal", 8 } }) do
            engine.give_item(it[1], it[2])
        end
        if e.reply then e.reply("Dig a 7x7 hole one block deep, ring it with the blocks, then right-click the floor of the basin with the Focus Lens.") end
    end)
end

-- ---- the loading screen for the trip in ------------------------------------------------------------------------------------------
if loading and loading.register_dimension then
    loading.register_dimension("prism:chasm", {
        title = "Entering The Prism Chasm", subtitle = "Dimension II",
        gradient = { { 0.30, 0.42, 0.40 }, { 0.05, 0.10, 0.12 } },
        theme = { accent = { 1.0, 0.88, 0.55 }, bar_fill = { 0.25, 0.55, 0.52 }, bar_top = { 1.0, 0.85, 0.4 }, bar_empty = { 0.05, 0.1, 0.1 }, card = { 0.06, 0.1, 0.1 }, muted = { 0.75, 0.85, 0.8 } },
        icon = "prism:cluster", motes = { 1.0, 0.9, 0.6 }, tip_title = "WHERE LIGHT BECAME LIVING STONE",
        tips = {
            "The Chasm is underground. The only thing that comes through the rock is light, falling through the skylights. Where it reaches, things grow.",
            "The Gilded Orchard's trees hang Lantern Pods: they glow without a torch.",
            "Sink-holes lead down to the Umbral Under-Roots, lit only by crystals.",
            "A Prism Focus Lens lights a sun-well. Light one here to come home.",
        },
    })
end
