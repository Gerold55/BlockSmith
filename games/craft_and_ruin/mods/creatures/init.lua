-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- Creatures: animals, sea life, insects, a monster with a bow, and villagers who build their own towns.
--   * models/<name>.geo.json + <name>.animation.json, textures/ (made by the generator scripts, Bedrock style)
--   * lib.lua (helpers), items.lua (meat, leather, shears, spawn eggs), animals.lua, air.lua, water.lua,
--     thornling.lua, villagers.lua
--   creatures.spawn(kind, x, y, z), /summon creatures:<name>
-- sheep.lua: sheep in sixteen colours, shearing, and the sixteen wool blocks (beds are made of wool).
creatures = creatures or {}

local function load(file)
    local ok, err = pcall(dofile, g_CurrentModPath .. "/" .. file)
    if not ok then print("[Creatures] " .. file .. " failed: " .. tostring(err)) end
end
for _, f in ipairs({ "lib.lua", "items.lua", "sheep.lua", "animals.lua", "chicken.lua", "wolf.lua", "air.lua", "water.lua", "thornling.lua", "homes.lua", "villagers.lua", "villages.lua" }) do load(f) end

-- tags other mods can use (#wool, #meat, #fish ...): add to them from your own mod with tags.add("meat", "mymod:venison")
if tags and tags.load_file then
    local ok, err = pcall(tags.load_file, "tags.json")
    if not ok then print("[Creatures] tags.json failed: " .. tostring(err)) end
end

function creatures.spawn(kind, x, y, z, data) return entities.spawn(kind, x, y, z, data) end
print("[Creatures] Ready")
