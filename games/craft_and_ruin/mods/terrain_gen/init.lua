-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- games/craft_and_ruin/mods/terrain_gen/init.lua

print("[Mod] Initializing terrain_gen mod...")

-- Load mapgen logic
dofile(g_CurrentModPath .. "/mapgen.lua")
-- Craft & Ruin's own biomes, stages and patches, registered as data (a different game leaves this out and registers its own)
dofile(g_CurrentModPath .. "/default_biomes.lua")
-- What the biomes are like, as data: structures, spawns and other mods ask the registry (lualib/biomes.lua)
dofile(g_CurrentModPath .. "/biomes.lua")
