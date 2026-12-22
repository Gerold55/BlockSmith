-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- The Cherry Grove's own blocks and effects (part of Craft & Ruin's core blocks; the biome itself is in terrain_gen/default_biomes.lua):
--   pink_petals            a patch of fallen petals on the grass (a low plant: no collision, breaks at once, burns)
--   cherry petals          cherry leaves let petals drift down, more of them than other leaves do (core_blocks:cherry_petal)
engine.register_block("pink_petals", 1.0, 1.0, 1.0, "pink_petals.png", nil, {
    description = "Pink Petals", hardness = 0.0, groups = { flammable = 60, plant = 1 },
    transparent = true, walkable = false, selectable = true, pattern = "plantlike", tint = false
})

if particles and particles.register and ambient_fx then
    local done = false
    events.on("update", function()
        if done then return end
        done = true
        if not particles.has("core_blocks:cherry_petal") then
            particles.register("core_blocks:cherry_petal", { texture = "particle_petal.png", velocity = { 0, -0.35, 0 }, velocity_spread = { 0.6, 0.1, 0.6 },
                gravity = 0.4, drag = 1.8, life = 6, size = 0.1, amount = 1, spread = { 0.6, 0, 0.6 }, collide = true })
        end
        if not ambient_fx.has("core_blocks:cherry_petals") then
            ambient_fx.register("core_blocks:cherry_petals", { nodenames = { "leaves_cherry" }, needs_air_below = true,
                emitters = { { type = "core_blocks:cherry_petal", offset = { 0.5, -0.05, 0.5 }, rate = 0.3 } } })
        end
    end)
end
