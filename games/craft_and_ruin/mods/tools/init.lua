-- mods/tools/init.lua

-- 1. Tiers (Minecraft durabilities, speeds, harvest levels, repair items)
tools.register_tier("wood",    { level = 0, speed = 2,  durability = 59,   damage = 0, repair = "planks" })
tools.register_tier("stone",   { level = 1, speed = 4,  durability = 131,  damage = 1, repair = "cobblestone" })
tools.register_tier("iron",    { level = 2, speed = 6,  durability = 250,  damage = 2, repair = "iron_ingot" })
tools.register_tier("gold",    { level = 0, speed = 12, durability = 32,   damage = 0, repair = "gold_ingot" })
tools.register_tier("diamond", { level = 3, speed = 8,  durability = 1561, damage = 3, repair = "diamond" })

-- 2. Tool types
tools.register_type("pickaxe", { damage = 2 })
tools.register_type("axe",     { damage = 6 })
tools.register_type("shovel",  { damage = 1.5 })
tools.register_type("sword",   { damage = 4, wear_per_dig = 2, wear_per_hit = 1 })

-- 3. Register each tool explicitly with its own texture image
local tool_defs = {
    -- Wood
    { name = "wood_pickaxe",    type = "pickaxe", tier = "wood",    image = "wood_pickaxe.png",    mat = "planks" },
    { name = "wood_axe",        type = "axe",     tier = "wood",    image = "wood_axe.png",        mat = "planks" },
    { name = "wood_shovel",     type = "shovel",  tier = "wood",    image = "wood_shovel.png",     mat = "planks" },
    { name = "wood_sword",      type = "sword",   tier = "wood",    image = "wood_sword.png",      mat = "planks" },

    -- Stone
    { name = "stone_pickaxe",   type = "pickaxe", tier = "stone",   image = "stone_pickaxe.png",   mat = "cobblestone" },
    { name = "stone_axe",       type = "axe",     tier = "stone",   image = "stone_axe.png",       mat = "cobblestone" },
    { name = "stone_shovel",    type = "shovel",  tier = "stone",   image = "stone_shovel.png",    mat = "cobblestone" },
    { name = "stone_sword",     type = "sword",   tier = "stone",   image = "stone_sword.png",     mat = "cobblestone" },

    -- Iron
    { name = "iron_pickaxe",    type = "pickaxe", tier = "iron",    image = "iron_pickaxe.png",    mat = "iron_ingot" },
    { name = "iron_axe",        type = "axe",     tier = "iron",    image = "iron_axe.png",        mat = "iron_ingot" },
    { name = "iron_shovel",     type = "shovel",  tier = "iron",    image = "iron_shovel.png",     mat = "iron_ingot" },
    { name = "iron_sword",      type = "sword",   tier = "iron",    image = "iron_sword.png",      mat = "iron_ingot" },

    -- Gold
    { name = "gold_pickaxe",    type = "pickaxe", tier = "gold",    image = "gold_pickaxe.png",    mat = "gold_ingot" },
    { name = "gold_axe",        type = "axe",     tier = "gold",    image = "gold_axe.png",        mat = "gold_ingot" },
    { name = "gold_shovel",     type = "shovel",  tier = "gold",    image = "gold_shovel.png",     mat = "gold_ingot" },
    { name = "gold_sword",      type = "sword",   tier = "gold",    image = "gold_sword.png",      mat = "gold_ingot" },

    -- Diamond
    { name = "diamond_pickaxe", type = "pickaxe", tier = "diamond", image = "diamond_pickaxe.png", mat = "diamond" },
    { name = "diamond_axe",     type = "axe",     tier = "diamond", image = "diamond_axe.png",     mat = "diamond" },
    { name = "diamond_shovel",  type = "shovel",  tier = "diamond", image = "diamond_shovel.png",  mat = "diamond" },
    { name = "diamond_sword",   type = "sword",   tier = "diamond", image = "diamond_sword.png",   mat = "diamond" },
}

local function make_recipe(kind, m)
    if kind == "pickaxe" then
        return { { m, m, m }, { "", "stick", "" }, { "", "stick", "" } }
    elseif kind == "axe" then
        return { { m, m }, { m, "stick" }, { "", "stick" } }
    elseif kind == "shovel" then
        return { { m }, { "stick" }, { "stick" } }
    elseif kind == "sword" then
        return { { m }, { m }, { "stick" } }
    end
end

for _, t in ipairs(tool_defs) do
    tools.register({
        name   = t.name,
        type   = t.type,
        tier   = t.tier,
        image  = t.image,
        recipe = make_recipe(t.type, t.mat),
    })
end

-- 4. Block & group harvest requirements
tools.set_group_requirement("stone", "pickaxe", 0)
tools.set_group_requirement("ore",   "pickaxe", 1)
tools.require_levels({
    gold_ore    = 2,
    diamond_ore = 2,
    obsidian    = 3,
})

-- 5. Break feedback
tools.register_on_break(function(slot, name)
    chat.send("Your " .. name:gsub("_", " ") .. " broke!")
end)