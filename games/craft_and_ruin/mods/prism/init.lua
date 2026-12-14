-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- The Prism Chasm (Craft & Ruin): Dimension II. A sunken luminous wilderness under a ceiling of sun-apertures, reached through the Light-Weaving Portal,
-- a sunken 5x5 sun-well you dig, line with limestone and bronze, and ignite with a Prism Focus Lens.
--   blocks.lua     the palette: stones, glass, living materials, crystals, pylons, the lens pedestal, the portal block; recipes
--   dimension.lua  "prism:chasm": terraces, four surface biomes, floating islands, ceiling apertures, the Umbral Under-Roots
--   portal.lua     the horizontal portal, its arrival well, ruined sun-wells in the overworld, /prism
-- Docs: docs/guides/prism.md.
PRISM = PRISM or {}
local function load(file)
    local ok, err = pcall(dofile, g_CurrentModPath .. "/" .. file)
    if not ok then print("[Prism] " .. file .. " failed: " .. tostring(err)) end
end
for _, f in ipairs({ "blocks.lua", "beams.lua", "dimension.lua", "lightwells.lua", "portal.lua", "magnifier.lua", "dungeons.lua", "vault.lua" }) do load(f) end
-- more dungeons as data: every file named in dungeons/index.json (see docs/guides/prism.md, "Adding dungeons (JSON)")
if PRISM.dungeons then PRISM.dungeons.load_index("dungeons/index.json") end
print("[Prism] Ready")
