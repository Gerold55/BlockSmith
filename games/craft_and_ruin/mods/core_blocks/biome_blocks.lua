-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
print("[Craft & Ruin] Registering biome block types...")

-- Blocks for Craft & Ruin's biomes (terrain_gen/mapgen.lua places them): taiga and jungle trees,
-- savanna acacias, snow and ice, badlands terracotta and red sand, and the volcanoes' basalt.
-- `description` is the name players see: pointing at the block, in the inventory, and in
-- /give's answer. /give takes the block's name ("basalt") or its full name ("core_blocks:basalt").

-- --- Spruce (taiga, snowy taiga, mountains) ---

-- Spruce Log
engine.register_block("log_spruce", 1.0, 1.0, 1.0, {
    top    = "cw_spruce_log_top.png",
    bottom = "cw_spruce_log_top.png",
    sides  = "cw_spruce_log.png"
}, nil, {
    description = "Spruce Log",
    hardness = 2.0,
    tool = "axe",
    groups = { flammable = 5, log = 1, wood = 1 },
    rotation = "axis",           -- lies along the face it is put against
    transparent = false,
    walkable = true,
    behavior = "solid"
})

-- Spruce Leaves (dark, coloured by the biome)
engine.register_block("leaves_spruce", 60, 120, 70, "spruce_leaves.png", nil, {
    description = "Spruce Leaves",
    hardness = 0.2,
    groups = { flammable = 30, leaves = 1 },
    transparent = true,
    cutout      = true,
    walkable    = true,
    behavior    = "solid",
    tint        = true
})

-- --- Jungle ---

-- Jungle Log
engine.register_block("log_jungle", 1.0, 1.0, 1.0, {
    top    = "log_jungle_top.png",
    bottom = "log_jungle_top.png",
    sides  = "log_jungle.png"
}, nil, {
    description = "Jungle Log",
    hardness = 2.0,
    tool = "axe",
    groups = { flammable = 5, log = 1, wood = 1 },
    rotation = "axis",           -- lies along the face it is put against
    transparent = false,
    walkable = true,
    behavior = "solid"
})

-- Jungle Leaves (vivid green, coloured by the biome)
engine.register_block("leaves_jungle", 60, 190, 40, "leaves_jungle.png", nil, {
    description = "Jungle Leaves",
    hardness = 0.2,
    groups = { flammable = 30, leaves = 1 },
    transparent = true,
    cutout      = true,
    walkable    = true,
    behavior    = "solid",
    tint        = true
})

-- --- Acacia (savanna) ---

-- Acacia Log (grey bark, orange wood)
engine.register_block("log_acacia", 1.0, 1.0, 1.0, {
    top    = "acacia_log_top.png",
    bottom = "acacia_log_top.png",
    sides  = "acacia_log.png"
}, nil, {
    description = "Acacia Log",
    hardness = 2.0,
    tool = "axe",
    groups = { flammable = 5, log = 1, wood = 1 },
    rotation = "axis",           -- lies along the face it is put against
    transparent = false,
    walkable = true,
    behavior = "solid"
})

-- Acacia Leaves (dry olive, coloured by the biome)
engine.register_block("leaves_acacia", 140, 160, 60, "acacia_leaves.png", nil, {
    description = "Acacia Leaves",
    hardness = 0.2,
    groups = { flammable = 30, leaves = 1 },
    transparent = true,
    cutout      = true,
    walkable    = true,
    behavior    = "solid",
    tint        = true
})

-- --- Dark oak (dark forests: the big, thick-trunked trees) ---

-- Dark Oak Log (dark bark, dark brown wood)
engine.register_block("log_dark_oak", 1.0, 1.0, 1.0, {
    top    = "dark_oak_log_top.png",
    bottom = "dark_oak_log_top.png",
    sides  = "dark_oak_log.png"
}, nil, {
    description = "Dark Oak Log",
    hardness = 2.0,
    tool = "axe",
    groups = { flammable = 5, log = 1, wood = 1 },
    rotation = "axis",           -- lies along the face it is put against
    transparent = false,
    walkable = true,
    behavior = "solid"
})

-- Dark Oak Planks
engine.register_block("planks_dark_oak", 1.0, 1.0, 1.0, "planks_dark_oak.png", nil, {
    description = "Dark Oak Planks",
    hardness = 2.0,
    tool = "axe",
    groups = { flammable = 5, planks = 1, wood = 1 },
    transparent = false,
    walkable = true,
    behavior = "solid"
})

-- Dark Oak Leaves (deep green, coloured by the biome)
engine.register_block("leaves_dark_oak", 70, 120, 55, "dark_oak_leaves.png", nil, {
    description = "Dark Oak Leaves",
    hardness = 0.2,
    groups = { flammable = 30, leaves = 1 },
    transparent = true,
    cutout      = true,
    walkable    = true,
    behavior    = "solid",
    tint        = true
})

-- Dark Oak Sapling (grows into the tree in tree_types/trees/dark_oak.json)
engine.register_block("sapling_dark_oak", 1.0, 1.0, 1.0, "sapling_dark_oak.png", nil, {
    description = "Dark Oak Sapling",
    hardness = 0.0,
    groups = { flammable = 60, plant = 1, sapling = 1 },
    transparent = true,
    walkable = false,
    selectable = true,
    pattern = "plantlike",
    tint = false
})

-- --- Mangrove, cherry and balsa (swamps, flower forests and meadows, jungles) ---

engine.register_block("log_mangrove", 1.0, 1.0, 1.0, {
    top = "mangrove_log_top.png", bottom = "mangrove_log_top.png", sides = "mangrove_log.png"
}, nil, {
    description = "Mangrove Log", hardness = 2.0, tool = "axe",
    groups = { flammable = 5, log = 1, wood = 1 },
    rotation = "axis", transparent = false, walkable = true, behavior = "solid"
})
engine.register_block("planks_mangrove", 1.0, 1.0, 1.0, "planks_mangrove.png", nil, {
    description = "Mangrove Planks", hardness = 2.0, tool = "axe",
    groups = { flammable = 5, planks = 1, wood = 1 }, transparent = false, walkable = true, behavior = "solid"
})
engine.register_block("leaves_mangrove", 70, 120, 55, "mangrove_leaves.png", nil, {
    description = "Mangrove Leaves", hardness = 0.2, groups = { flammable = 30, leaves = 1 },
    transparent = true, cutout = true, walkable = true, behavior = "solid", tint = true
})
engine.register_block("sapling_mangrove", 1.0, 1.0, 1.0, "sapling_mangrove.png", nil, {
    description = "Mangrove Sapling", hardness = 0.0, groups = { flammable = 60, plant = 1, sapling = 1 },
    transparent = true, walkable = false, selectable = true, pattern = "plantlike", tint = false
})

engine.register_block("log_cherry", 1.0, 1.0, 1.0, {
    top = "cherry_log_top.png", bottom = "cherry_log_top.png", sides = "cherry_log.png"
}, nil, {
    description = "Cherry Log", hardness = 2.0, tool = "axe",
    groups = { flammable = 5, log = 1, wood = 1 },
    rotation = "axis", transparent = false, walkable = true, behavior = "solid"
})
engine.register_block("planks_cherry", 1.0, 1.0, 1.0, "planks_cherry.png", nil, {
    description = "Cherry Planks", hardness = 2.0, tool = "axe",
    groups = { flammable = 5, planks = 1, wood = 1 }, transparent = false, walkable = true, behavior = "solid"
})
engine.register_block("leaves_cherry", 1.0, 1.0, 1.0, "cherry_leaves.png", nil, {
    description = "Cherry Leaves", hardness = 0.2, groups = { flammable = 30, leaves = 1 },
    transparent = true, cutout = true, walkable = true, behavior = "solid", tint = false
})
engine.register_block("sapling_cherry", 1.0, 1.0, 1.0, "sapling_cherry.png", nil, {
    description = "Cherry Sapling", hardness = 0.0, groups = { flammable = 60, plant = 1, sapling = 1 },
    transparent = true, walkable = false, selectable = true, pattern = "plantlike", tint = false
})

engine.register_block("log_balsa", 1.0, 1.0, 1.0, {
    top = "balsa_log_top.png", bottom = "balsa_log_top.png", sides = "balsa_log.png"
}, nil, {
    description = "Balsa Log", hardness = 1.0, tool = "axe",
    groups = { flammable = 5, log = 1, wood = 1 },
    rotation = "axis", transparent = false, walkable = true, behavior = "solid"
})
engine.register_block("planks_balsa", 1.0, 1.0, 1.0, "planks_balsa.png", nil, {
    description = "Balsa Planks", hardness = 1.0, tool = "axe",
    groups = { flammable = 5, planks = 1, wood = 1 }, transparent = false, walkable = true, behavior = "solid"
})
engine.register_block("leaves_balsa", 110, 165, 60, "balsa_leaves.png", nil, {
    description = "Balsa Leaves", hardness = 0.2, groups = { flammable = 30, leaves = 1 },
    transparent = true, cutout = true, walkable = true, behavior = "solid", tint = true
})
engine.register_block("sapling_balsa", 1.0, 1.0, 1.0, "sapling_balsa.png", nil, {
    description = "Balsa Sapling", hardness = 0.0, groups = { flammable = 60, plant = 1, sapling = 1 },
    transparent = true, walkable = false, selectable = true, pattern = "plantlike", tint = false
})

-- --- Cold places (snowy plains, snowy taiga, mountain peaks) ---

-- Snow Block (dug with a shovel; sand sounds come from the name "snow")
engine.register_block("snow_block", 1.0, 1.0, 1.0, "snow.png", nil, {
    description = "Snow Block",
    groups = { snow = 1 },
    transparent = false,
    walkable = true,
    behavior = "solid",
    hardness = 0.2,
    tool = "shovel"
})

-- Snowy Grass Block (grass under snow: drops dirt when dug, like Minecraft)
engine.register_block("snowy_grass", 1.0, 1.0, 1.0, {
    top    = "snow.png",
    bottom = "cw_dirt.png",
    sides  = "snowy_grass_side.png"
}, nil, {
    description = "Snowy Grass Block",
    groups = { dirt = 1, grass = 1, soil = 1 },
    transparent = false,
    walkable = true,
    behavior = "solid",
    hardness = 0.6,
    tool = "shovel",
    drops = "dirt"
})

-- Ice (frozen lakes and rivers: see-through, tints the light passing through it)
engine.register_block("ice", 0.8, 0.9, 1.0, "ice.png", nil, {
    description = "Ice",
    groups = { ice = 1, slippery = 1 },
    transparent = true,
    walkable = true,
    behavior = "solid",
    hardness = 0.5,
    tool = "pickaxe",
    light_filter = { 0.8, 0.9, 1.0 }
})

-- --- Dry places (desert, savanna, badlands) ---

-- Red Sand (badlands; falls like sand)
engine.register_block("red_sand", 0.8, 0.45, 0.2, "red_sand.png", nil, {
    description = "Red Sand",
    hardness = 0.5,
    tool = "shovel",
    groups = { falling = 1, sand = 1 },
    walkable = true,
    tint = false,
    gravity = true
})

-- Coarse Dirt (savanna patches, mesa tops)
engine.register_block("coarse_dirt", 1.0, 1.0, 1.0, "coarse_dirt.png", nil, {
    description = "Coarse Dirt",
    groups = { dirt = 1, soil = 1 },
    transparent = false,
    walkable = true,
    behavior = "solid",
    hardness = 0.5,
    tool = "shovel"
})

-- Dead Bush (cross-plane plantlike pattern without biome tinting)
engine.register_block("dead_bush", 1.0, 1.0, 1.0, "dead_bush.png", nil, {
    description = "Dead Bush",
    hardness = 0.0,
    groups = { flammable = 60, plant = 1 },
    transparent = true,
    walkable = false,
    selectable = true,
    pattern = "plantlike",
    tint = false
})

-- --- Terracotta (the badlands' banded cliffs) ---
-- Stone sounds, given here (the name "terracotta" doesn't pick any by itself)

engine.register_block("terracotta", 1.0, 1.0, 1.0, "terracotta.png", nil, {
    description = "Terracotta",
    needs_tool = true,
    harvest_level = 0,
    groups = { stone = 1, terracotta = 1 },
    transparent = false,
    walkable = true,
    behavior = "solid",
    hardness = 1.25,
    tool = "pickaxe",
    sounds = {
        footstep = { name = "default_stone_footstep", gain = 0.5 },
        dig      = { name = "default_stone_dig", gain = 0.6 },
        dug      = { name = "default_stone_dug", gain = 0.9 },
        place    = { name = "default_place", gain = 0.8 },
    },
})

engine.register_block("terracotta_orange", 1.0, 1.0, 1.0, "terracotta_orange.png", nil, {
    description = "Orange Terracotta",
    needs_tool = true,
    harvest_level = 0,
    groups = { stone = 1, terracotta = 1 },
    transparent = false,
    walkable = true,
    behavior = "solid",
    hardness = 1.25,
    tool = "pickaxe",
    sounds = {
        footstep = { name = "default_stone_footstep", gain = 0.5 },
        dig      = { name = "default_stone_dig", gain = 0.6 },
        dug      = { name = "default_stone_dug", gain = 0.9 },
        place    = { name = "default_place", gain = 0.8 },
    },
})

engine.register_block("terracotta_yellow", 1.0, 1.0, 1.0, "terracotta_yellow.png", nil, {
    description = "Yellow Terracotta",
    needs_tool = true,
    harvest_level = 0,
    groups = { stone = 1, terracotta = 1 },
    transparent = false,
    walkable = true,
    behavior = "solid",
    hardness = 1.25,
    tool = "pickaxe",
    sounds = {
        footstep = { name = "default_stone_footstep", gain = 0.5 },
        dig      = { name = "default_stone_dig", gain = 0.6 },
        dug      = { name = "default_stone_dug", gain = 0.9 },
        place    = { name = "default_place", gain = 0.8 },
    },
})

engine.register_block("terracotta_white", 1.0, 1.0, 1.0, "terracotta_white.png", nil, {
    description = "White Terracotta",
    needs_tool = true,
    harvest_level = 0,
    groups = { stone = 1, terracotta = 1 },
    transparent = false,
    walkable = true,
    behavior = "solid",
    hardness = 1.25,
    tool = "pickaxe",
    sounds = {
        footstep = { name = "default_stone_footstep", gain = 0.5 },
        dig      = { name = "default_stone_dig", gain = 0.6 },
        dug      = { name = "default_stone_dug", gain = 0.9 },
        place    = { name = "default_place", gain = 0.8 },
    },
})

engine.register_block("terracotta_red", 1.0, 1.0, 1.0, "terracotta_red.png", nil, {
    description = "Red Terracotta",
    needs_tool = true,
    harvest_level = 0,
    groups = { stone = 1, terracotta = 1 },
    transparent = false,
    walkable = true,
    behavior = "solid",
    hardness = 1.25,
    tool = "pickaxe",
    sounds = {
        footstep = { name = "default_stone_footstep", gain = 0.5 },
        dig      = { name = "default_stone_dig", gain = 0.6 },
        dug      = { name = "default_stone_dug", gain = 0.9 },
        place    = { name = "default_place", gain = 0.8 },
    },
})

engine.register_block("terracotta_brown", 1.0, 1.0, 1.0, "terracotta_brown.png", nil, {
    description = "Brown Terracotta",
    needs_tool = true,
    harvest_level = 0,
    groups = { stone = 1, terracotta = 1 },
    transparent = false,
    walkable = true,
    behavior = "solid",
    hardness = 1.25,
    tool = "pickaxe",
    sounds = {
        footstep = { name = "default_stone_footstep", gain = 0.5 },
        dig      = { name = "default_stone_dig", gain = 0.6 },
        dug      = { name = "default_stone_dug", gain = 0.9 },
        place    = { name = "default_place", gain = 0.8 },
    },
})

engine.register_block("terracotta_light_gray", 1.0, 1.0, 1.0, "terracotta_light_gray.png", nil, {
    description = "Light Gray Terracotta",
    needs_tool = true,
    harvest_level = 0,
    groups = { stone = 1, terracotta = 1 },
    transparent = false,
    walkable = true,
    behavior = "solid",
    hardness = 1.25,
    tool = "pickaxe",
    sounds = {
        footstep = { name = "default_stone_footstep", gain = 0.5 },
        dig      = { name = "default_stone_dig", gain = 0.6 },
        dug      = { name = "default_stone_dug", gain = 0.9 },
        place    = { name = "default_place", gain = 0.8 },
    },
})

-- --- Stone and soil ---

-- Andesite (rocky mountain slopes)
engine.register_block("andesite", 1.0, 1.0, 1.0, "andesite.png", nil, {
    description = "Andesite",
    needs_tool = true,
    harvest_level = 0,
    groups = { stone = 1 },
    transparent = false,
    walkable = true,
    behavior = "solid",
    hardness = 1.5,
    tool = "pickaxe"
})

-- Clay (river and swamp beds; dirt sounds come from the name "clay")
engine.register_block("clay", 1.0, 1.0, 1.0, "cw_clay.png", nil, {
    description = "Clay",
    groups = { clay = 1 },
    transparent = false,
    walkable = true,
    behavior = "solid",
    hardness = 0.6,
    tool = "shovel"
})

-- --- Volcanoes (the basalt hills) ---

-- Basalt (columns on the sides, the column ends on top)
engine.register_block("basalt", 1.0, 1.0, 1.0, {
    top    = "basalt_top.png",
    bottom = "basalt_top.png",
    sides  = "basalt_side.png"
}, nil, {
    description = "Basalt",
    needs_tool = true,
    harvest_level = 0,
    groups = { stone = 1 },
    transparent = false,
    walkable = true,
    behavior = "solid",
    hardness = 1.25,
    tool = "pickaxe"
})

-- Obsidian (lava's edges, crusted over; very slow to dig)
engine.register_block("obsidian", 1.0, 1.0, 1.0, "obsidian.png", nil, {
    description = "Obsidian",
    needs_tool = true,
    harvest_level = 3,
    groups = { obsidian = 1, stone = 1 },
    transparent = false,
    walkable = true,
    behavior = "solid",
    hardness = 50,
    tool = "pickaxe"
})

-- Magma Block (the glowing bed of the lava rivers: gives off a dim orange light)
engine.register_block("magma_block", 1.0, 1.0, 1.0, "magma.png", nil, {
    description = "Magma Block",
    needs_tool = true,
    harvest_level = 0,
    groups = { hot = 1, stone = 1 },
    transparent = false,
    walkable = true,
    behavior = "solid",
    hardness = 0.5,
    tool = "pickaxe",
    light = 3,
    light_color = { 1.0, 0.45, 0.15 }
})


-- --- The saltpeter and sulfur flats (the ring of bare ground around the basalt hills; terrain_gen/default_biomes.lua) ---
-- Two crusts cover the ground, two ores are buried under it. The items sulfur and saltpeter are what the ores and crusts give;
-- together with coal they make gunpowder (see furnishings).
engine.register_block("sulfur", 1, 1, 1, "sulfur.png", nil, { description = "Sulfur", inventory_image = "sulfur.png" })
engine.register_block("saltpeter", 1, 1, 1, "saltpeter.png", nil, { description = "Saltpeter", inventory_image = "saltpeter.png" })

local function brimstone_block(name, texture, desc, drop, hardness, tool)
    engine.register_block(name, 1.0, 1.0, 1.0, texture, nil, {
        description = desc, hardness = hardness, tool = tool, needs_tool = (tool == "pickaxe"), harvest_level = 0,
        groups = { stone = 1, brimstone = 1 }, transparent = false, walkable = true, behavior = "solid", drops = drop,
    })
end
brimstone_block("sulfur_crust",     "sulfur_crust.png",     "Sulfur Crust",     "sulfur",    0.8, "shovel")
brimstone_block("saltpeter_crust",  "saltpeter_crust.png",  "Saltpeter Crust",  "saltpeter", 0.8, "shovel")
brimstone_block("sulfur_ore",       "sulfur_ore.png",       "Sulfur Ore",       "sulfur",    2.5, "pickaxe")
brimstone_block("saltpeter_ore",    "saltpeter_ore.png",    "Saltpeter Ore",    "saltpeter", 2.5, "pickaxe")

-- Volcanic Ash (falls like sand)
engine.register_block("volcanic_ash", 0.4, 0.4, 0.4, "volcanic_ash.png", nil, {
    description = "Volcanic Ash",
    groups = { falling = 1, sand = 1 },
    walkable = true,
    tint = false,
    gravity = true,
    hardness = 0.5,
    tool = "shovel"
})

-- --- Lava (the volcanoes' crater pools and rivers) ---
-- The lava mod (mods/lava) has the same lava. When it's not running in this world, Craft &
-- Ruin brings its own, so the volcanoes always have their lava. It glows by itself (the name).
if (engine.get_block_id("lava") or 0) == 0 then
    -- Lava Source
    engine.register_block("lava", 1.0, 1.0, 1.0, "cr_lava.png", nil, {
        description = "Lava",
        groups = { hot = 1, lava = 1, liquid = 1 },
        transparent = false,
        walkable = false,
        selectable = false,
        animation = { frame_time = 0.2 }    -- cr_lava.png is a strip of 16 frames
    })

    -- Flowing Lava (only appears by flowing)
    engine.register_block("flowing_lava", 1.0, 1.0, 1.0, "cr_lava.png", nil, {
        description = "Flowing Lava",
        groups = { hot = 1, lava = 1, liquid = 1 },
        transparent = false,
        walkable = false,
        selectable = false,
        in_creative = false,
        animation = { frame_time = 0.2 }
    })

    -- How it flows: Minecraft's lava (slow, short, not infinite)
    if engine.register_fluid then
        engine.register_fluid{
            name = "lava",
            source = "lava",
            flowing = "flowing_lava",
            spread = 3,
            tick = 1.5,
            slope_distance = 2,
            infinite = false,
            swimmable = true,
            swim_speed = 1.0
        }
    end

    -- Lava that touches water hardens: a source into obsidian, flowing lava into stone
    if engine.register_fluid_reaction then
        engine.register_fluid_reaction{
            fluid = "lava",
            touching = "water",
            source_becomes = "obsidian",
            flowing_becomes = "stone"
        }
    end
end

print("[Craft & Ruin] Biome blocks registered")

-- Plural name, as the guides write it: #logs is every block in the group "log" (a mod can add its own with tags.add("logs", "mymod:ebony_log"))
if tags and tags.add then tags.add("logs", "#log") end
