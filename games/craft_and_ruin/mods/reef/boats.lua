-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- Reef skiff and raft: boats for the open sea, made with the transport mod's boat code (same controls: right-click water to launch, right-click
-- to board, W forward, Shift to leave). Different look; the model is the oak boat's hull recoloured (tools/fauna.py). A new hull shape is a
-- new tools/ model away.
--   Skiff: oak planks around canvas and rope (see the recipe below).   Raft: 5 oak planks + 2 rope.
if not (transport and transport.register_boat and entities and entities.register) then return end
transport.register_boat("reef_skiff", { description = "Reef Skiff", planks = "planks_oak" })
transport.register_boat("reef_raft", { description = "Driftwood Raft", planks = "planks_oak" })
if survival and survival.register_craft then
    survival.register_craft({ id = "reef:skiff", output = "boat_reef_skiff", count = 1,
        recipe = { { "planks_oak", "reef:canvas", "planks_oak" }, { "planks_oak", "reef:rope", "planks_oak" }, { "planks_oak", "planks_oak", "planks_oak" } } })
    survival.register_craft({ id = "reef:raft", output = "boat_reef_raft", count = 1,
        recipe = { { "reef:rope", "planks_oak", "reef:rope" }, { "planks_oak", "planks_oak", "planks_oak" } } })
end
if creative and creative.register_tab then pcall(creative.register_tab, { name = "Reef Boats", icon = "boat_reef_skiff", items = { "boat_reef_skiff", "boat_reef_raft" } }) end
