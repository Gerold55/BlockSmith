-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- ranged_weapons: things to throw, shoot and cast, made with the base mod's ranged.lua (docs/guides/ranged.md).
--
--   snowball      right-click throws it (it must be a snowball item from the snow mod). A tiny sting and a shove.
--   bow           hold right-click to draw, let go to shoot. A full draw is fast, flat and strong; a short one is weak and
--                 wobbly. Needs an arrow in the hotbar (not in creative). Arrows fly along their flight, stick in
--                 blocks, stay there (saved with the world) and are picked up by walking up to them.
--   arrow         flint on a stick with a feather.
--   fishing_rod   right-click casts the bobber where you look; it floats on water; when it dips (a bite) right-click
--                 again to reel in a catch from loot.fish(). A mob under the hook is dragged to you. Change slot and the line
--                 comes in.
--   string, flint materials (string from wool, flint from gravel)
--
-- Tuning (change in another mod): ranged.projectiles["ranged_weapons:arrow"].damage, ranged.bows.bow.draw_time ...

if not ranged then return end

local function has(name) return engine.get_block_id and engine.get_block_id(name) ~= 0 end
local function item(name, desc, tex, extra)
    if has(name) then return end
    local o = { hardness = 0.0, description = desc, transparent = true, walkable = false, inventory_image = tex }
    for k, v in pairs(extra or {}) do o[k] = v end
    engine.register_block(name, 1.0, 1.0, 1.0, "textures/" .. tex, nil, o)
end

item("arrow", "Arrow", "arrow.png", { groups = { arrow = 1 } })
item("bow", "Bow", "bow.png", { groups = { bow = 1 },
    -- the picture follows the draw: the string comes back and an arrow appears (engine options draw_images + draw_time)
    draw_images = { "bow_pull_0.png", "bow_pull_1.png", "bow_pull_2.png" }, draw_time = 1.0 })
item("fishing_rod", "Fishing Rod", "fishing_rod.png", { groups = { fishing_rod = 1 } })
item("string", "String", "string.png")
item("flint", "Flint", "flint.png")

-- ---- sounds and particles (events, so players who joined a server hear and see them too) ----------------------
if sounds and sounds.register then
    local function ev(id, def) if not sounds.has(id) then sounds.register(id, def) end end
    ev("ranged_weapons:twang", { file = "default_dig_snappy", gain = 0.7, pitch = { 1.5, 1.8 }, group = "effects", max_distance = 40, subtitle = "Bow twangs" })
    ev("ranged_weapons:thud",  { file = "default_dig_choppy.1", gain = 0.6, pitch = { 1.3, 1.6 }, group = "effects", max_distance = 28, subtitle = "Arrow hits" })
    ev("ranged_weapons:swish", { file = "default_grass_footstep.1", gain = 0.6, pitch = { 1.5, 1.9 }, group = "effects", max_distance = 20, subtitle = "Something is thrown" })
end
if particles and particles.register then
    if not particles.has("ranged_weapons:line") then
        particles.register("ranged_weapons:line", { texture = "particle_line.png", life = 0.16, size = 0.03, gravity = 0, amount = 1, collide = false })
    end
    if not particles.has("ranged_weapons:splash") then
        particles.register("ranged_weapons:splash", { texture = "particle_splash.png", amount = 8, velocity = { 0, 2.6, 0 },
            velocity_spread = { 0.9, 0.8, 0.9 }, gravity = 9, life = 0.7, size = 0.07, collide = false })
    end
end
local snd = function(name) return (sounds and sounds.has and sounds.has(name)) and name or nil end

-- ---- what flies -----------------------------------------------------------------------------------
ranged.register_projectile("ranged_weapons:arrow", {
    entity = { model = "arrow.geo.json", texture = "arrow_entity.png", hitbox = { 0.2, 0.2 } },
    size = 0.12, gravity = 16, drag = 0.015, damage = 6, speed = 50, lifetime = 20,
    stick = true, stuck_lifetime = 120, pickup = "arrow",
    hit_sound = snd("ranged_weapons:thud"), stick_sound = snd("ranged_weapons:thud"),
})
ranged.register_projectile("ranged_weapons:snowball", {
    entity = { model = "snowball.geo.json", texture = "snowball_entity.png", hitbox = { 0.2, 0.2 } },
    size = 0.2, gravity = 14, drag = 0.01, damage = 0.2, speed = 18, lifetime = 10, stick = false,
    hit_particle = "ranged_weapons:splash", hit_sound = snd("ranged_weapons:swish"),
})

-- ---- what uses it ---------------------------------------------------------------------------------
if has("snowball") then
    ranged.register_throwable("snowball", { projectile = "ranged_weapons:snowball", speed = 18, cooldown = 0.25, spread = 1, sound = snd("ranged_weapons:swish") })
end
ranged.register_ammo("arrow", { projectile = "ranged_weapons:arrow", damage = 1 })
ranged.register_bow("bow", { ammo = { "arrow" }, draw_time = 1.0, speed = 58, damage = 6, spread = 4, sound = snd("ranged_weapons:twang") })

ranged.register_rod("fishing_rod", {
    bobber = { entity = { model = "bobber.geo.json", texture = "bobber_entity.png", hitbox = { 0.2, 0.2 } }, size = 0.22 },
    cast_speed = 14, max_line = 28, wait = { 5, 22 }, bite_time = { 0.9, 1.7 },
    line = "ranged_weapons:line", splash = "ranged_weapons:splash",
    sound_cast = snd("ranged_weapons:swish"), sound_bite = snd("sounds:water_splash"), sound_catch = snd("sounds:water_splash"),
})

-- ---- crafting -------------------------------------------------------------------------------------
if survival and survival.register_craft then
    survival.register_craft({ id = "ranged_weapons:arrow", output = "arrow", count = 4,
        recipe = { { "flint" }, { "stick" }, { "feather" } } })
    survival.register_craft({ id = "ranged_weapons:bow", output = "bow",
        recipe = { { "", "stick", "string" }, { "stick", "", "string" }, { "", "stick", "string" } } })
    survival.register_craft({ id = "ranged_weapons:fishing_rod", output = "fishing_rod",
        recipe = { { "", "", "stick" }, { "", "stick", "string" }, { "stick", "", "string" } } })
    survival.register_craft({ id = "ranged_weapons:string", type = "shapeless", output = "string", count = 4, recipe = { "wool_white" } })
    survival.register_craft({ id = "ranged_weapons:flint", type = "shapeless", output = "flint", recipe = { "gravel" } })
end
