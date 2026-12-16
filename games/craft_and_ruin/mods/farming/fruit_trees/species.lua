-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- Fruit trees, part of the farming mod (see api.lua and docs/guides/fruit_trees.md).
-- Add your own species from another mod: fruit_trees.register{ name = "...", ... }
local dir = (g_CurrentModPath or ".") .. "/fruit_trees"
dofile(dir .. "/api.lua")

local P = function(b, w) return { biome = b, weight = w } end
local SPECIES = {
    { name = "apple",  food = { 4, 2.4 }, item = "apple", placement = { P("forest", 2), P("plains", 1), P("meadow", 3), P("flower_forest", 3) } },
    { name = "pear",   food = { 4, 2.4 }, placement = { P("forest", 1), P("meadow", 2), P("plains", 1) } },
    { name = "plum",   food = { 3, 2.4 }, placement = { P("forest", 1), P("birch_forest", 2), P("meadow", 2) } },
    { name = "cherry", food = { 2, 1.2 }, placement = { P("flower_forest", 3), P("meadow", 2) } },
    { name = "peach",  food = { 4, 3.0 }, placement = { P("plains", 1), P("meadow", 2), P("savanna", 1) } },
    { name = "orange", food = { 4, 2.4 }, placement = { P("savanna", 2), P("plains", 1) } },
    { name = "lemon",  food = { 2, 1.2 }, placement = { P("savanna", 2), P("jungle", 1) } },
    { name = "lime",   food = { 2, 1.2 }, placement = { P("jungle", 2), P("swamp", 1) } },
    { name = "banana", food = { 3, 2.4 }, tree = { height = 4, height_rand = 2, radius = 2 }, placement = { P("jungle", 3) } },
    { name = "mango",  food = { 5, 4.0 }, tree = { height = 4, height_rand = 1, radius = 2 }, placement = { P("jungle", 2), P("savanna", 1) } },
}
local names = {}
for _, def in ipairs(SPECIES) do
    fruit_trees.register(def)
    local sp = fruit_trees.get(def.name)
    names[#names + 1] = sp.sapling
    names[#names + 1] = sp.item
    names[#names + 1] = sp.leaves
end
if creative and creative.register_tab then
    creative.register_tab({ name = "Fruit Trees", icon = "fruit_orange", items = names })
end
print("[FruitTrees] " .. #SPECIES .. " fruit trees")
