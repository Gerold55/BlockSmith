-- armor: four sets of armour, WORN on the player model (you, in F5 and in mirrors, and everyone else on a server), in Minecraft's
-- armour layout: <name>_layer_1.png (helmet, chestplate, boots) and <name>_layer_2.png (leggings), 64 x 32.
-- Built on lualib/armor.lua - add your own sets from any mod:  armor.register_set("ruby", { texture = "ruby", ... })
-- The armour models (models/armor_outer.json, armor_inner.json) were made for the Craft & Ruin player with gen_armor_models.py.
local armor = require("armor")

-- Minecraft's armour points (and gloves: a pair of hand guards, 1 or 2 points)
armor.register_set("leather", { material = "leather",    texture = "leather", defense = { head = 1, chest = 3, legs = 2, feet = 1, glove = 1 } })
armor.register_set("iron",    { material = "iron_ingot", texture = "iron",    defense = { head = 2, chest = 6, legs = 5, feet = 2, glove = 1 }, title = "Iron" })
armor.register_set("gold",    { material = "gold_ingot", texture = "gold",    defense = { head = 2, chest = 5, legs = 3, feet = 1, glove = 1 }, title = "Gold" })
armor.register_set("diamond", { material = "diamond",    texture = "diamond", defense = { head = 3, chest = 8, legs = 6, feet = 3, glove = 2 } })

armor.register_set("netherite", { material = "netherite_ingot", texture = "netherite", defense = { head = 3, chest = 8, legs = 6, feet = 3, glove = 2 } })

armor.install{ models = { outer = "models/armor_outer.json", inner = "models/armor_inner.json" } }
print("[Armor] Ready")
