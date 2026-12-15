-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- Particles (part of Craft & Ruin's core blocks): Minecraft-style particle pictures (in
-- core_blocks/textures/), and the little effects blocks make by themselves.
--
-- The engine draws particles (ParticleSystem.h) and makes these on its own, with the pictures
-- particle_*.png from core_blocks/textures/:
--   * bits of a block when it breaks (also when other players break one), chips while digging
--   * dust kicked up when sprinting, and a puff when you land from a fall
--   * a splash when you drop into water, and bubbles while your head is under
--   * crit sparks when a mob is hit, and a white "poof" when one dies
-- This file adds the ambient ones (particles.register_ambient), Minecraft's "animate tick":
--   * torches: a flame flickering at the top, and smoke rising
--   * lava: now and then a glowing blob pops out and falls back, leaving a wisp of smoke
--   * leaves: one floats down every so often
--   * water: drips from the ceiling under it
-- ...and a few ready-made effects for other mods: particle_effects.hearts(x, y, z),
-- .happy(x, y, z), .smoke(x, y, z), .flame(x, y, z), .notes(x, y, z), .sparks(x, y, z).
-- The torch, lava, furnace, leaf and drip effects, and particle_effects.*, run on the server side for everyone, singleplayer
-- included (ambient_fx); the client-only code at the end of this file is only a fallback for engines without it.

-- Named particle types (the server can show them to players too: particles.emit("core_blocks:flame", { pos = ... })).
-- Registered here, before the check below, so they exist on a server as well as in a player's game.
if particles and particles.register then
    local smoke = {}
    for i = 3, 8 do smoke[#smoke + 1] = "particle_smoke_" .. (i - 1) .. ".png" end
    local function reg(id, def) if not particles.has(id) then particles.register(id, def) end end
    reg("core_blocks:smoke",  { texture = smoke, amount = 6, spread = { 0.2, 0.1, 0.2 }, velocity = { 0, 0.5, 0 },
                                velocity_spread = { 0.15, 0.1, 0.15 }, gravity = -0.4, drag = 1, life = 1.4, size = 0.22,
                                size_end = 0.12, color = { 0.4, 0.4, 0.4 }, collide = false })
    reg("core_blocks:flame",  { texture = "particle_flame.png", velocity = { 0, 0.05, 0 }, gravity = 0, life = 0.5, size = 0.12,
                                size_end = 0.03, glow = true, collide = false })
    reg("core_blocks:heart",  { texture = "particle_heart.png", amount = 5, spread = { 0.4, 0.3, 0.4 }, velocity = { 0, 0.6, 0 },
                                gravity = 0, drag = 1, life = 1.2, size = 0.16, collide = false })
    reg("core_blocks:happy",  { texture = "particle_happy.png", amount = 8, spread = { 0.5, 0.5, 0.5 },
                                velocity_spread = { 0.3, 0.3, 0.3 }, gravity = 0, drag = 2, life = 1.0, size = 0.12, glow = true,
                                collide = false })
    reg("core_blocks:note",   { texture = "particle_note.png", velocity = { 0, 0.8, 0 }, gravity = 0, drag = 2, life = 1.0,
                                size = 0.16, glow = true, collide = false })
    reg("core_blocks:spark",  { texture = "particle_spark.png", amount = 12, velocity = { 0, 1.5, 0 },
                                velocity_spread = { 2.5, 1.5, 2.5 }, gravity = 10, life = 0.6, size = 0.08, glow = true, bounce = true })
end

-- ---------------------------------------------------------------------------
-- Ready-made effects (any mod may call these - on a server too)
-- ---------------------------------------------------------------------------
-- They use the named types above through particles.emit, which shows them to every player near the spot: the one in this
-- game, one who joined a server, a LAN guest. (A dedicated server has no particles.spawn, so these must not use it.)
particle_effects = particle_effects or {}
local function fx(id, x, y, z, opts)
    opts = opts or {}
    opts.pos = { x, y, z }
    if particles and particles.emit then particles.emit(id, opts) end
end
function particle_effects.smoke(x, y, z, amount)  fx("core_blocks:smoke", x, y, z, { amount = amount or 6 }) end
function particle_effects.flame(x, y, z)          fx("core_blocks:flame", x, y, z) end
function particle_effects.hearts(x, y, z, amount) fx("core_blocks:heart", x, y, z, { amount = amount or 5 }) end
function particle_effects.happy(x, y, z, amount)  fx("core_blocks:happy", x, y, z, { amount = amount or 8 }) end
function particle_effects.notes(x, y, z, color)   fx("core_blocks:note", x, y, z, { color = color or { math.random(), math.random(), math.random() } }) end
function particle_effects.sparks(x, y, z, amount) fx("core_blocks:spark", x, y, z, { amount = amount or 12 }) end

-- ambient_fx runs where the game rules run (singleplayer, a host, a dedicated server), finds torches, lava and lit furnaces
-- near each player and starts an emitter for them, so singleplayer and multiplayer share one code path.
if particles and particles.register and ambient_fx then
    local function reg(id, def) if not particles.has(id) then particles.register(id, def) end end
    local smoke = {}
    for i = 3, 8 do smoke[#smoke + 1] = "particle_smoke_" .. (i - 1) .. ".png" end
    reg("core_blocks:torch_flame", { texture = "particle_flame.png", velocity = { 0, 0.03, 0 }, gravity = 0, life = 0.6,
                                     size = 0.1, size_end = 0.02, glow = true, collide = false, amount = 1 })
    reg("core_blocks:torch_smoke", { texture = smoke, velocity = { 0, 0.35, 0 }, velocity_spread = { 0.04, 0.05, 0.04 },
                                     gravity = -0.3, drag = 0.5, life = 1.4, size = 0.18, size_end = 0.08,
                                     color = { 0.42, 0.42, 0.42 }, collide = false, amount = 1 })
    reg("core_blocks:lava_pop",    { texture = "particle_lava.png", velocity = { 0, 4, 0 }, velocity_spread = { 0.6, 1, 0.6 },
                                     spread = { 0.5, 0, 0.5 }, gravity = 14, life = 1.6, size = 0.11, size_end = 0.05,
                                     glow = true, bounce = true, amount = 1 })
    reg("core_blocks:lava_smoke",  { texture = smoke, velocity = { 0, 0.4, 0 }, gravity = -0.3, drag = 0.6, life = 1.5,
                                     size = 0.15, size_end = 0.08, color = { 0.3, 0.3, 0.3 }, collide = false, amount = 1,
                                     spread = { 0.5, 0, 0.5 } })
    local function once(id, def) if not ambient_fx.has(id) then ambient_fx.register(id, def) end end
    -- (a wall torch leans out: its tip is 0.14 of a block away from the wall, and the wall is on the side it faces away from)
    local WALL = { [0] = { 0, 1 }, [1] = { -1, 0 }, [2] = { 0, -1 }, [3] = { 1, 0 } }
    local function torch_offset(y)
        return function(x, _, z, name, meta)
            if name ~= "torch_wall" then return { 0.5, y, 0.5 } end
            local w = WALL[(meta or 0) % 4]
            return { 0.5 + w[1] * 0.14, y + 0.05, 0.5 + w[2] * 0.14 }
        end
    end
    once("core_blocks:torches", { match = "torch", emitters = {
        { type = "core_blocks:torch_flame", offset = torch_offset(0.72), rate = 3 },
        { type = "core_blocks:torch_smoke", offset = torch_offset(0.8), rate = 3 } } })
    once("core_blocks:lava", { nodenames = { "lava", "flowing_lava" }, needs_air_above = true, emitters = {
        { type = "core_blocks:lava_pop",   offset = { 0.5, 1, 0.5 }, rate = 0.5 },
        { type = "core_blocks:lava_smoke", offset = { 0.5, 1.05, 0.5 }, rate = 0.3 } } })
    -- Volcano smoke and hot-spring steam (biome effects live in core_blocks). Smoke: a slow, wide, rising grey column from crater lava and from
    -- magma blocks; steam: soft white wisps over hot-spring pools (water next to a sulfur crust rim).
    reg("core_blocks:volcano_smoke", { texture = smoke, velocity = { 0, 1.5, 0 }, velocity_spread = { 0.35, 0.4, 0.35 }, spread = { 1.2, 0, 1.2 },
                                       gravity = -0.15, drag = 0.25, life = 5, size = 0.5, size_end = 1.7, color = { 0.24, 0.24, 0.25 },
                                       collide = false, amount = 1 })
    reg("core_blocks:steam", { texture = smoke, velocity = { 0, 0.6, 0 }, velocity_spread = { 0.12, 0.15, 0.12 }, spread = { 0.4, 0, 0.4 },
                               gravity = -0.1, drag = 0.4, life = 2.8, size = 0.3, size_end = 1.0, color = { 0.94, 0.96, 0.96 },
                               collide = false, amount = 1 })
    once("core_blocks:volcano_crater", { nodenames = { "lava", "flowing_lava" }, needs_air_above = true,
        when = function(x, y, z) return terrain and terrain.volcano_far and (terrain.volcano_far(x, z, 1.0) or 9) < 1.0 end,
        emitters = { { type = "core_blocks:volcano_smoke", offset = { 0.5, 1.1, 0.5 }, rate = 0.35 } } })
    once("core_blocks:magma_wisps", { nodenames = { "magma_block" }, needs_air_above = true, emitters = {
        { type = "core_blocks:lava_smoke", offset = { 0.5, 1.05, 0.5 }, rate = 0.4 } } })
    once("core_blocks:hot_springs", { nodenames = { "water" }, needs_air_above = true,
        when = function(x, y, z)
            for _, d in ipairs({ { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }) do
                if engine.get_block_name(x + d[1], y, z + d[2]) == "sulfur_crust" then return true end
            end
            return false
        end,
        emitters = { { type = "core_blocks:steam", offset = { 0.5, 1.05, 0.5 }, rate = 1.2 } } })
    for _, word in ipairs({ "furnace_lit", "furnace_active", "controller_lit" }) do
        once("core_blocks:lit_" .. word, { match = word, needs_air_above = true, emitters = {
            { type = "core_blocks:torch_smoke", offset = { 0.5, 1.05, 0.5 }, rate = 1 } } })
    end
end

-- Leaves that drift down and water that drips through a ceiling, for every player (ambient_fx runs where the rules run).
-- Registered on the first update, when every block of every mod is known.
if particles and particles.register and ambient_fx then
    local done = false
    events.on("update", function()
        if done then return end
        done = true
        local function reg(id, def) if not particles.has(id) then particles.register(id, def) end end
        local function once(id, def) if not ambient_fx.has(id) then ambient_fx.register(id, def) end end
        for _, name in ipairs(engine.list_blocks and engine.list_blocks() or {}) do
            if name:find("leaves", 1, true) then
                local id = "core_blocks:leaf_" .. name:gsub(":", "_")
                reg(id, { block = name, velocity = { 0, -0.4, 0 }, velocity_spread = { 0.5, 0.1, 0.5 }, gravity = 0.6, drag = 1.6,
                          life = 5, size = 0.09, amount = 1, spread = { 0.5, 0, 0.5 } })
                once("core_blocks:leaves_" .. name:gsub(":", "_"), { nodenames = { name }, needs_air_below = true,
                     emitters = { { type = id, offset = { 0.5, -0.05, 0.5 }, rate = 0.12 } } })
            end
        end
        reg("core_blocks:drip", { texture = "particle_drip.png", velocity = { 0, -0.2, 0 }, gravity = 12, life = 3, size = 0.06,
                                  amount = 1, spread = { 0.3, 0, 0.3 } })
        once("core_blocks:dripping_water", { nodenames = { "water" },
             when = function(x, y, z)       -- water above a ceiling drips through it: a solid block under, air below that
                 local below = engine.get_block_name(x, y - 1, z)
                 return below ~= "air" and not below:find("water", 1, true) and engine.get_block_name(x, y - 2, z) == "air"
             end,
             emitters = { { type = "core_blocks:drip", offset = { 0.5, -1.02, 0.5 }, rate = 0.15 } } })
    end)
end

-- Everything above runs on the SERVER SIDE (singleplayer, a host and a dedicated server all use ambient_fx), so one player
-- and many players see the same thing. The client-only version below is kept as a fallback for an engine without
-- ambient_fx / particles.add_emitter, and is not used otherwise.
if ambient_fx and particles and particles.add_emitter then
    print("[Particles] Ready (core_blocks): torch, lava, leaf, drip and furnace effects run through ambient_fx")
    return
end
if not particles or not particles.spawn or not particles.register_ambient then
    print("[Particles] this engine has no particles.* API")
    return
end

local SMOKE = {}
for i = 0, 7 do SMOKE[#SMOKE + 1] = "particle_smoke_" .. i .. ".png" end
local SMOKE_SHORT = { SMOKE[3], SMOKE[4], SMOKE[5], SMOKE[6], SMOKE[7], SMOKE[8] }   -- small puffs
local rnd = math.random

local function name_has(name, words)
    for _, w in ipairs(words) do if name:find(w, 1, true) then return true end end
    return false
end
local function air(x, y, z) return engine.get_block_name(x, y, z) == "air" end

-- ---------------------------------------------------------------------------
-- What blocks do by themselves (looked at ~3 times a second each, near the player)
-- ---------------------------------------------------------------------------
local function torch_tick(x, y, z)
    -- Minecraft: every look, a puff of smoke and a flame at the tip
    local tx, ty, tz = x + 0.5, y + 0.72, z + 0.5
    particles.spawn{ pos = { tx, ty + 0.08, tz }, texture = SMOKE_SHORT, velocity = { 0, 0.35, 0 },
                     velocity_spread = { 0.04, 0.05, 0.04 }, gravity = -0.3, drag = 0.5, life = rnd(10, 18) / 10,
                     size = 0.18, size_end = 0.08, color = { 0.42, 0.42, 0.42 }, collide = false }
    particles.spawn{ pos = { tx, ty, tz }, texture = "particle_flame.png", velocity = { 0, 0.03, 0 }, gravity = 0,
                     life = 0.45 + rnd() * 0.3, size = 0.1, size_end = 0.02, glow = true, collide = false }
end

local function lava_tick(x, y, z)
    if not air(x, y + 1, z) or rnd() > 0.06 then return end
    -- a glowing blob jumps out and falls back (bouncing once), with a wisp of smoke
    particles.spawn{ pos = { x + rnd(), y + 1, z + rnd() }, texture = "particle_lava.png",
                     velocity = { (rnd() - 0.5) * 1.2, 3 + rnd() * 2, (rnd() - 0.5) * 1.2 }, gravity = 14,
                     life = 1.6, size = 0.11, size_end = 0.05, glow = true, bounce = true }
    if rnd() < 0.5 then
        particles.spawn{ pos = { x + rnd(), y + 1.05, z + rnd() }, texture = SMOKE_SHORT, velocity = { 0, 0.4, 0 },
                         gravity = -0.3, drag = 0.6, life = 1.5, size = 0.15, size_end = 0.08,
                         color = { 0.3, 0.3, 0.3 }, collide = false }
    end
end

local function leaves_tick(x, y, z, name)
    if rnd() > 0.04 or not air(x, y - 1, z) then return end
    -- a leaf drifts down, swaying, and lies on the ground a moment
    particles.spawn{ pos = { x + rnd(), y - 0.05, z + rnd() }, block = name, velocity = { 0, -0.4, 0 },
                     velocity_spread = { 0.5, 0.1, 0.5 }, gravity = 0.6, drag = 1.6, life = 4 + rnd() * 2,
                     size = 0.09 }
end

local function water_tick(x, y, z)
    -- water above a ceiling drips through it (Minecraft): water here, a solid block under, air below that
    if rnd() > 0.05 or air(x, y - 1, z) or engine.get_block_name(x, y - 1, z):find("water", 1, true) then return end
    if not air(x, y - 2, z) then return end
    particles.spawn{ pos = { x + 0.2 + rnd() * 0.6, y - 1.02, z + 0.2 + rnd() * 0.6 }, texture = "particle_drip.png",
                     velocity = { 0, -0.2, 0 }, gravity = 12, life = 3, size = 0.06 }
end

local function lit_furnace_tick(x, y, z)
    if not air(x, y + 1, z) or rnd() > 0.3 then return end
    particle_effects.smoke(x + 0.5, y + 1.05, z + 0.5, 1)
end

-- Every block is known only once all mods have loaded (core_blocks loads first): register then
local registered = false
events.on("update", function(e)
    local dt = e.dt
    if not registered then
        registered = true
        local torches, lava, leaves, water, lit = {}, {}, {}, {}, {}
        for _, name in ipairs(engine.list_blocks and engine.list_blocks() or {}) do
            if name:find("torch", 1, true) then torches[#torches + 1] = name
            elseif name == "lava" or name == "flowing_lava" then lava[#lava + 1] = name
            elseif name:find("leaves", 1, true) then leaves[#leaves + 1] = name
            elseif name == "water" then water[#water + 1] = name
            elseif name_has(name, { "controller_lit", "furnace_lit", "furnace_active" }) then lit[#lit + 1] = name end
        end
        if #torches > 0 then particles.register_ambient{ label = "torches", nodenames = torches, action = torch_tick } end
        if #lava > 0 then particles.register_ambient{ label = "lava", nodenames = lava, action = lava_tick } end
        if #leaves > 0 then particles.register_ambient{ label = "leaves", nodenames = leaves, action = leaves_tick } end
        if #water > 0 then particles.register_ambient{ label = "dripping water", nodenames = water, action = water_tick } end
        if #lit > 0 then particles.register_ambient{ label = "smoking furnaces", nodenames = lit, action = lit_furnace_tick } end
        print(string.format("[Particles] ambient: %d torch, %d lava, %d leaf, %d water, %d furnace block(s)",
                            #torches, #lava, #leaves, #water, #lit))
    end
end)

print("[Particles] Ready (core_blocks)")
