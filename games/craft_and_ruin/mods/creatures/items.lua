-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- Items: meat, leather, feathers, fish, golden apples, shears, thorn bits, arrows, spawn eggs.
local C = creatures

local function item(name, picture, desc, extra)
    local opts = { description = desc, inventory_image = picture }
    for k, v in pairs(extra or {}) do opts[k] = v end
    engine.register_block(name, 1, 1, 1, picture, nil, opts)
end

local FOODS = {
    -- name, description, picture, food, saturation
    { "raw_porkchop", "Raw Porkchop", "creatures_raw_porkchop.png", 3, 1.8 },
    { "cooked_porkchop", "Cooked Porkchop", "creatures_cooked_porkchop.png", 8, 12.8 },
    { "raw_beef", "Raw Beef", "creatures_raw_beef.png", 3, 1.8 },
    { "cooked_beef", "Steak", "creatures_cooked_beef.png", 8, 12.8 },
    { "raw_mutton", "Raw Mutton", "creatures_raw_mutton.png", 2, 1.2 },
    { "cooked_mutton", "Cooked Mutton", "creatures_cooked_mutton.png", 6, 9.6 },
    { "raw_fish", "Raw Cod", "creatures_raw_fish.png", 2, 0.4 },
    { "raw_salmon", "Raw Salmon", "creatures_raw_salmon.png", 2, 0.4 },
    { "cooked_fish", "Cooked Fish", "creatures_cooked_fish.png", 5, 6 },
    { "raw_crab", "Raw Crab Claw", "creatures_raw_crab.png", 2, 1.0 },
    { "cooked_crab", "Cooked Crab Claw", "creatures_raw_crab.png", 6, 8 },
    { "golden_apple", "Golden Apple", "creatures_golden_apple.png", 4, 9.6 },
    { "raw_chicken", "Raw Chicken", "creatures_raw_chicken.png", 2, 1.2 },
    { "cooked_chicken", "Cooked Chicken", "creatures_cooked_chicken.png", 6, 7.2 },
}
for _, f in ipairs(FOODS) do item(f[1], f[3], f[2]) end
item("leather", "creatures_leather.png", "Leather")
item("feather", "creatures_feather.png", "Feather")
item("egg", "creatures_egg.png", "Egg")   -- laid by chickens (chicken.lua)
item("ink_sac", "creatures_ink_sac.png", "Ink Sac")
item("thorn_shard", "creatures_thorn_shard.png", "Thorn")
item("vine_fiber", "creatures_vine_fiber.png", "Vine Fiber")
item("leaf_cluster", "creatures_leaf_cluster.png", "Leaf Cluster")
item("ancient_sap", "creatures_ancient_sap.png", "Ancient Sap")
item("ray_barb", "creatures_ray_barb.png", "Ray Barb")
item("thorn_arrow", "creatures_thorn_arrow.png", "Thorn Arrow")
item("bone", "creatures_bone.png", "Bone")
item("bone_meal", "creatures_bone_meal.png", "Bone Meal")
item("shears", "creatures_shears.png", "Shears", { tool_type = "shears" })

-- Foods work if the survival mod is there (it also knows some of them by name already)
if survival and survival.register_food then
    for _, f in ipairs(FOODS) do survival.register_food(f[1], f[4], f[5]) end
end

-- Cooking: a raw food and a stick (a little fire on a stick), or the same with coal
if survival and survival.register_craft then
    for raw, cooked in pairs({ raw_porkchop = "cooked_porkchop", raw_beef = "cooked_beef", raw_mutton = "cooked_mutton",
                               raw_fish = "cooked_fish", raw_salmon = "cooked_fish", raw_crab = "cooked_crab", raw_chicken = "cooked_chicken" }) do
        survival.register_craft({ id = "creatures:" .. cooked .. "_from_" .. raw, type = "shapeless", output = cooked,
                                  recipe = { raw, "stick" } })
    end
    -- Thornling drops: Vine Fiber is string (bows and rods need it), Thorns make arrows
    survival.register_craft({ id = "creatures:string_from_vine_fiber", type = "shapeless", output = "string", count = 2, recipe = { "vine_fiber" } })
    survival.register_craft({ id = "creatures:thorn_arrow", output = "thorn_arrow", count = 4, recipe = { { "thorn_shard" }, { "stick" }, { "feather" } } })
    survival.register_craft({ id = "creatures:shears", output = "shears", recipe = { { "", "ore_iron" }, { "ore_iron", "" } } })
end

-- Spawn eggs (singleplayer / hosting): right-click the ground
C.EGGS = {
    { "pig", "creatures:pig", "Pig" }, { "cow", "creatures:cow", "Cow" }, { "golden_cow", "creatures:golden_cow", "Golden Apple Cow" },
    { "sheep", "sheep:white", "Sheep" }, { "horse", "creatures:horse_chestnut", "Horse" }, { "polar_bear", "creatures:polar_bear", "Polar Bear" },
    { "chicken", "creatures:chicken", "Chicken" }, { "wolf", "creatures:wolf", "Wolf" },
    { "bee", "creatures:bee", "Bee" }, { "bat", "creatures:bat", "Bat" }, { "butterfly", "creatures:butterfly_monarch", "Butterfly" },
    { "firefly", "creatures:firefly", "Firefly" }, { "parrot", "creatures:parrot_scarlet", "Parrot" }, { "frog", "creatures:frog_temperate", "Frog" },
    { "crab", "creatures:crab", "Crab" }, { "fish", "creatures:fish_cod", "Cod" }, { "squid", "creatures:squid", "Squid" },
    { "dolphin", "creatures:dolphin", "Dolphin" }, { "stingray", "creatures:stingray", "Stingray" }, { "penguin", "creatures:penguin", "Penguin" },
    { "thornling", "creatures:thornling", "Forest Thornling" }, { "thornling_ruins", "creatures:thornling_ruins", "Ruins Thornling" },
    { "thornling_blossom", "creatures:thornling_blossom", "Blossom Thornling" }, { "thornling_withered", "creatures:thornling_withered", "Withered Thornling" }, { "villager", "creatures:villager", "Hearthfolk Villager" },
}
local egg_items = {}
for _, e in ipairs(C.EGGS) do
    local name = "egg_" .. e[1]
    egg_items[#egg_items + 1] = name
    item(name, "creatures_egg_" .. e[1] .. ".png", e[3] .. " Spawn Egg")
    engine.register_item_use(name, function(pointed)
        if pointed.repeat_click or not pointed.above then return false end
        if not (entities and entities.spawn) then return false end
        local a = pointed.above
        local made = entities.spawn(e[2], a.x + 0.5, a.y, a.z + 0.5, { egg = true })
        if made == nil and not C.is_server then return false end
        if C.consume_held and not C.is_creative() then C.consume_held(name) end
        return true
    end)
end

if creative and creative.register_tab then
    local list = { "shears", "golden_apple", "raw_porkchop", "cooked_porkchop", "raw_beef", "cooked_beef", "raw_mutton", "cooked_mutton",
                   "raw_fish", "raw_salmon", "cooked_fish", "raw_crab", "cooked_crab", "raw_chicken", "cooked_chicken", "egg", "leather", "feather", "ink_sac", "thorn_shard", "vine_fiber", "leaf_cluster", "ancient_sap", "ray_barb", "thorn_arrow" }
    for _, n in ipairs(egg_items) do list[#list + 1] = n end
    creative.register_tab({ name = "Creatures", icon = "egg_pig", items = list })
end

-- What a fishing line pulls out (loot.fish picks fish / junk / treasure like Java Edition, then an item by weight).
-- Change it with loot.add_entry("gameplay:fishing/fish", { item = "mymod:trout", weight = 20 }) or loot.set.
if loot and loot.register then
    loot.register("gameplay:fishing/fish", { entries = { { item = "raw_fish", weight = 60 }, { item = "raw_salmon", weight = 25 },
                                                          { item = "raw_crab", weight = 15 } } })
    loot.register("gameplay:fishing/junk", { entries = { { item = "leather", weight = 10 }, { item = "feather", weight = 10 },
                                                          { item = "ink_sac", count = { 1, 2 }, weight = 5 } } })
    loot.register("gameplay:fishing/treasure", { entries = { { item = "golden_apple", weight = 1 }, { item = "shears", weight = 1 } } })
end

-- Bones: dropped by animals (see animals.lua), found in the Rift's castle chests, and ground into bone meal (3 per bone).
if survival and survival.register_craft then
    survival.register_craft({ id = "creatures:bone_meal", output = "bone_meal", count = 3, recipe = { { "bone" } } })
end
