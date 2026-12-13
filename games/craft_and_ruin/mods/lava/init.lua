-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- Lava: an example of adding a fluid with the engine's fluid API (Fluids.h).
-- Copy this mod as the starting point for your own fluids (molten metals, oil, honey...).
--
-- A fluid is:
--   1. two blocks: the source and the flowing block (the flowing block can have no texture
--      of its own - fluids are drawn with their source block's textures)
--   2. engine.register_fluid{...}: how it flows
--   3. optional reactions with other fluids, and a bucket

-- 1. Blocks -----------------------------------------------------------------
local fluid_block = {
    walkable = false,       -- you sink into it
    selectable = false,     -- the crosshair goes through it (buckets still find it)
    transparent = false,    -- lava is opaque; set true for see-through fluids
    animation = { frame_time = 0.2 },   -- lava.png is a strip of 16 frames: it flows
}
engine.register_block("lava", 1.0, 1.0, 1.0, "lava.png", nil, fluid_block)
engine.register_block("flowing_lava", 1.0, 1.0, 1.0, "lava.png", nil, {
    description = "Flowing Lava",
    groups = { hot = 1, lava = 1, liquid = 1 },
    walkable = false, selectable = false, transparent = false,
    in_creative = false,    -- only appears by flowing
    animation = { frame_time = 0.2 },
})

-- 2. How it flows (every field except name is optional; these are Minecraft's lava numbers)
engine.register_fluid{
    name = "lava",
    source = "lava",               -- source block
    flowing = "flowing_lava",      -- flowing block
    spread = 3,                    -- runs 3 blocks across flat ground (water: 7)
    tick = 1.5,                    -- one flow step every 1.5 s (water: 0.25)
    slope_distance = 2,            -- looks 2 blocks ahead for a drop (water: 4)
    infinite = false,              -- no infinite lava pools
    swimmable = true,
    swim_speed = 1.0,              -- thick: slow to move through (water: 2.2)

    -- Extra fields are free-form, for other mods to read with engine.list_fluids().
    -- The buckets mod looks for these two:
    bucket = "lava_bucket",
    bucket_image = "lava_bucket.png",
}

-- 3. Reactions: lava that touches water hardens. A lava source becomes obsidian, flowing
-- lava becomes cobblestone (if the game has no such block, stone is used).
engine.register_fluid_reaction{
    fluid = "lava", touching = "water",
    source_becomes = "obsidian",
    flowing_becomes = "cobblestone",
}

-- The bucket: if the buckets mod already loaded, register it now. (If it loads after this
-- mod, it finds `bucket` in the fluid definition above by itself.)
if buckets and buckets.register then
    buckets.register("lava", "lava_bucket", "lava_bucket.png")
end

print("[Lava] Ready")
