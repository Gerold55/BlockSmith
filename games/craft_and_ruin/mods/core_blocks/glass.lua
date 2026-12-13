-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- Glass (Craft & Ruin). Smelt sand in a furnace to get it (blacksmith mod: sand -> glass).
--
-- The picture is a thin frame with a clear middle. With Settings > Video > "Connected Glass" ON the engine draws
-- each face from one of 16 pictures chosen by which neighbours are glass too, so the frame disappears between
-- joined blocks and a wall, window or dome of glass reads as one big sheet. Off: every block keeps its own frame.
--
-- connected_texture = true is the engine option behind it. Use it on your own glass:
--   engine.register_block("mymod:green_glass", 0.6, 1, 0.7, "green_glass.png", nil,
--       { transparent = true, connected_texture = true, ... })
-- The picture's frame can be any thickness (the engine measures the left edge) and should be opaque with a clear middle.
-- Only full cubes use it; a block that turns (rotation) or a model keeps its normal picture.
engine.register_block("glass", 0.9, 1.0, 1.0, "cw_glass.png", nil, {
    description = "Glass",
    groups = { glass = 1 },
    transparent = true,
    connected_texture = true,
    walkable = true,
    behavior = "solid",
    hardness = 0.3,
    drops = "glass",          -- (Minecraft's glass drops nothing; here it drops itself so building with it is painless)
    sound = "glass",
})
