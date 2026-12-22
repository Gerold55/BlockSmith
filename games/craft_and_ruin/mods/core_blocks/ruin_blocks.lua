-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- Brick blocks for ruins and old buildings: Ruin Bricks (plain, cracked, mossy, worn, ember-veined), Lime Bricks, Lime Small Bricks, Large Stone Bricks. Core blocks (they live here with the other blocks, not in the structures).
-- Every brick has a slab and stairs; the four ruin brick variants (plain, cracked, mossy, worn) are meant to be mixed in a wall so a ruin does not
-- look stamped. Use them in structures by name: "ruin_bricks_mossy", "stairs_lime_small_bricks", ...
local BRICKS = {
    { "lime_small_bricks",              "Lime Small Bricks",       "lime_small_bricks.png",              1.5 },
    { "ruin_bricks",         "Ruin Bricks",        "ruin_bricks.png",         1.5 },
    { "ruin_bricks_cracked", "Cracked Ruin Bricks", "ruin_bricks_cracked.png", 1.2 },
    { "ruin_bricks_mossy",   "Mossy Ruin Bricks",  "ruin_bricks_mossy.png",   1.2 },
    { "ruin_bricks_worn",    "Worn Ruin Bricks",   "ruin_bricks_worn.png",    1.2 },
    { "ruin_bricks_ember",             "Ember-Veined Ruin Bricks",     "ruin_bricks_ember.png",             2.0 },
    { "stone_bricks_large",             "Large Stone Bricks",            "stone_bricks_large.png",             1.5 },
    { "lime_bricks",              "Lime Bricks",        "lime_bricks.png",              1.5 },
}
-- (the three cracked/mossy/worn variants stay plain blocks; the others also come as slabs and stairs)
local SHAPED = { lime_small_bricks = true, ruin_bricks = true, ruin_bricks_ember = true, stone_bricks_large = true, lime_bricks = true }
for _, b in ipairs(BRICKS) do
    local name, desc, tex, hardness = b[1], b[2], b[3], b[4]
    local isruin = name:sub(1, 5) == "ruin_"
    local common = { tool = "pickaxe", needs_tool = true, harvest_level = 0, hardness = hardness, groups = { stone = 1 },
                     transparent = false, walkable = true, behavior = "solid" }
    if isruin then common.groups = { stone = 1, ruin = 1 } end
    local function def(extra) local d = { description = desc }; for k, v in pairs(common) do d[k] = v end; for k, v in pairs(extra or {}) do d[k] = v end; return d end
    engine.register_block(name, 1.0, 1.0, 1.0, tex, nil, def())
    if SHAPED[name] then
        engine.register_block("slab_" .. name, 1.0, 1.0, 1.0, tex, nil, def({ pattern = "slab", description = desc .. " Slab" }))
        engine.register_block("stairs_" .. name, 1.0, 1.0, 1.0, tex, nil, def({ pattern = "stairs", description = desc .. " Stairs" }))
    end
end
ruin_blocks = { names = {} }
for _, b in ipairs(BRICKS) do ruin_blocks.names[#ruin_blocks.names + 1] = b[1] end
