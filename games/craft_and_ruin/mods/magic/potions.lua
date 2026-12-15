-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- Potions: an empty bottle (craft it from glass) and a bottle of each effect. Right-click to drink; the empty bottle comes back.
-- (Drinking runs where the hotbar is: single player and hosting.)  Add your own: see magic.register_potion.
local function item(name, picture, desc)
    engine.register_block(name, 1, 1, 1, picture, nil, { description = desc, inventory_image = picture })
end
item("magic:bottle", "magic_bottle.png", "Glass Bottle")

-- magic.register_potion("night_vision", { level = 1, duration = 180, ingredients = { "carrot", "gold_ingot" } })
magic.potions = {}
function magic.register_potion(effect, def)
    local name = "magic:potion_" .. effect
    local title = (effects.get_def and effects.get_def(effect) and effects.get_def(effect).title) or effect
    item(name, "magic_potion_" .. effect .. ".png", "Potion of " .. title .. (def.level and def.level > 1 and (" " .. effects.level_text(def.level)) or ""))
    effects.register_potion(name, { effect = effect, level = def.level or 1, duration = def.duration or 120, returns = "magic:bottle" })
    magic.potions[effect] = name
    if survival and survival.register_craft and def.ingredients then
        local r = { "magic:bottle" }
        for _, i in ipairs(def.ingredients) do r[#r + 1] = i end
        survival.register_craft({ id = "magic:potion_" .. effect, type = "shapeless", output = name, count = 1, recipe = r })
    end
end

if survival and survival.register_craft then
    survival.register_craft({ id = "magic:bottle", output = "magic:bottle", count = 3,
        recipe = { { "glass", "", "glass" }, { "", "glass", "" } } })
end
local P = magic.register_potion
-- (ingredients are items Craft & Ruin really has; every recipe is a different pair)
P("night_vision",    { duration = 180, ingredients = { "gold_ingot", "wheat_seeds" } })
P("strength",        { duration = 120, ingredients = { "iron_ingot", "coal" } })
P("regeneration",    { duration = 45,  ingredients = { "golden_apple" } })
P("speed",           { duration = 120, ingredients = { "feather", "wheat" } })
P("invisibility",    { duration = 180, ingredients = { "feather", "gold_ingot" } })
P("fire_resistance", { duration = 180, ingredients = { "coal", "gunpowder" } })
P("water_breathing", { duration = 180, ingredients = { "raw_fish", "bone_meal" } })
P("jump_boost",      { duration = 120, ingredients = { "feather", "wheat_seeds" } })
P("slow_falling",    { duration = 90,  ingredients = { "feather", "bone_meal" } })
P("instant_health",  { duration = 1,   ingredients = { "golden_apple", "bone_meal" } })
P("poison",          { duration = 30,  ingredients = { "bone_meal", "gunpowder" } })
P("weakness",        { duration = 90,  ingredients = { "bone_meal", "coal" } })
