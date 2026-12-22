-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- The Verdigris Reef (Craft & Ruin): the deep ocean expansion.
--
--   blocks.lua    verdigris masonry, bioluminescent star coral (+4 colours), deepslate barnacle stone, pearl geodes, air-vent sponges,
--                 waterlogged oak, abyssal kelp, the diving bell; pearl dust, abyssal fiber, rope, canvas, the copper air tank
--   worldgen.lua  what the deep ocean now holds: coral spires, kelp forests, barnacle outcrops with geodes, sponge beds and four sunken
--                 landmarks (observatory, viaduct, coral shrine, dock with crane and diving bell), each with salvage
--   diving.lua    breathing: air-vent sponges, diving bells and copper air tanks refill your air under water
--   loot.lua      the "reef:chests/salvage" loot table
--   fauna.lua     (stage 2) Abyssal Tide-Glider, Deep Jelly-Drifter, Sunken Reef Guardian: models, brains, spawning, eggs
--   enchanting.lua right-click a diving bell with pearl dust: enchants the tool you hold
--   boats.lua     Reef Skiff and Driftwood Raft (transport mod)
-- Docs: docs/guides/reef.md.  Plain Lua on the public API: copy any part for your own mod.
reef = reef or {}
local function load(file)
    local ok, err = pcall(dofile, g_CurrentModPath .. "/" .. file)
    if not ok then print("[Reef] " .. file .. " failed: " .. tostring(err)) end
end
for _, f in ipairs({ "blocks.lua", "loot.lua", "worldgen.lua", "diving.lua", "fauna.lua", "enchanting.lua", "boats.lua" }) do load(f) end
print("[Reef] Ready")
