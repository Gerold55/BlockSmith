-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- forgecraft/forgecraft_materials.lua: the materials the game ships. Our own numbers; another mod adds one with forgecraft.add_material{...}.
-- tier "basic": made by hand from the item itself (wood, stone, bone). tier "smeltery": metals melted and cast (stage 2).
-- `melt` is the melting point the smeltery will use (stage 2); `source` is the item a part is made from by hand.
return function(F)
    F.add_material{ name = "wood", title = "Wood", color = { 150, 111, 65 }, source = "planks_oak", tier = "basic",
        head = { durability = 35, speed = 2, attack = 0, level = 0 }, handle = { modifier = 1.0, durability = 25 }, binding = { durability = 5 } }
    F.add_material{ name = "stone", title = "Stone", color = { 130, 130, 130 }, source = "cobble", tier = "basic",
        head = { durability = 120, speed = 4, attack = 1, level = 1 }, handle = { modifier = 0.5, durability = -50 }, binding = { durability = 10 } }
    F.add_material{ name = "bone", title = "Bone", color = { 232, 226, 205 }, source = "bone", tier = "basic",
        head = { durability = 190, speed = 2.5, attack = 1, level = 1 }, handle = { modifier = 1.05, durability = 50 }, binding = { durability = 20 } }

    F.add_material{ name = "copper", title = "Copper", color = { 200, 110, 60 }, source = "copper_ingot", tier = "smeltery", fluid = true, melt = 700,
        head = { durability = 180, speed = 5, attack = 1, level = 1 }, handle = { modifier = 1.05, durability = 30 }, binding = { durability = 30 } }
    F.add_material{ name = "iron", title = "Iron", color = { 205, 205, 215 }, source = "iron_ingot", tier = "smeltery", fluid = true, melt = 800,
        head = { durability = 250, speed = 6, attack = 2, level = 2 }, handle = { modifier = 0.85, durability = 60 }, binding = { durability = 60 } }
    F.add_material{ name = "bronze", title = "Bronze", color = { 190, 140, 60 }, tier = "smeltery", fluid = true, melt = 760,
        head = { durability = 400, speed = 6.5, attack = 2.5, level = 2 }, handle = { modifier = 1.1, durability = 80 }, binding = { durability = 80 } }
    F.add_material{ name = "gold", title = "Gold", color = { 250, 214, 55 }, source = "gold_ingot", tier = "smeltery", fluid = true, melt = 600,
        head = { durability = 60, speed = 12, attack = 0, level = 0 }, handle = { modifier = 0.6, durability = 25 }, binding = { durability = 20 } }
    F.add_material{ name = "steel", title = "Steel", color = { 120, 130, 150 }, tier = "smeltery", fluid = true, melt = 1100,
        head = { durability = 700, speed = 8, attack = 3.5, level = 3 }, handle = { modifier = 1.15, durability = 150 }, binding = { durability = 150 } }
    F.add_material{ name = "diamond", title = "Diamond", color = { 80, 225, 215 }, source = "diamond", tier = "smeltery",
        head = { durability = 1500, speed = 8, attack = 3, level = 3 }, handle = { modifier = 1.1, durability = 100 }, binding = { durability = 100 } }
    -- the Rift's own metal: made from Rift crystal in the smeltery (stage 2), the best head in the game
    F.add_material{ name = "riftsteel", title = "Riftsteel", color = { 150, 100, 255 }, tier = "smeltery", fluid = true, melt = 1300,
        head = { durability = 1100, speed = 9, attack = 4, level = 4 }, handle = { modifier = 1.2, durability = 120 }, binding = { durability = 120 },
        traits = { head = { "rift_glow" } } }

    F.add_tool_type("pickaxe", { head = "pickaxe_head", cost = { head = 2, handle = 1, binding = 1 } })
    F.add_tool_type("axe",     { head = "axe_head",     cost = { head = 2, handle = 1, binding = 1 } })
    F.add_tool_type("shovel",  { head = "shovel_head",  cost = { head = 1, handle = 1, binding = 1 } })
    F.add_tool_type("sword",   { head = "sword_blade",  cost = { head = 2, handle = 1, binding = 1 } })
end
