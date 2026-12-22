-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- Enchantments for Craft & Ruin: plain tables on the enchantments library (see MODDING.md "Enchantments"). Put one on the tool in your
-- hand with /enchant <name> [level]. Each is saved in the item's data, so it follows the item.
if not enchantments then return end
local function once(name, def) if not enchantments.exists(name) then enchantments.register(name, def) end end

once("sharpness",  { title = "Sharpness", max_level = 5, types = { "sword", "axe" }, exclusive = "damage",
    damage = function(level) return level * 1.5 end })
once("fire_aspect",{ title = "Fire Aspect", max_level = 2, types = { "sword" }, exclusive = "damage",
    on_hit = function(ctx)
        local e = entities and entities.get and entities.get(ctx.target)
        if e and e.set_fire then e:set_fire(4 * ctx.level) end
        ctx.damage = ctx.damage + ctx.level
    end })
once("lifesteal",  { title = "Lifesteal", max_level = 3, types = { "sword", "axe" },
    on_hit = function(ctx)
        if survival and survival.heal and math.random() < 0.25 * ctx.level then survival.heal(1) end
    end })
once("efficiency", { title = "Efficiency", max_level = 5, applies_to = function(tool) return tool.type ~= "sword" end,
    speed = function(level) return 1 + level * 0.4 end })
once("unbreaking", { title = "Unbreaking", max_level = 3, durability = function(level) return 1 + level end })
once("silk_touch", { title = "Silk Touch", types = { "pickaxe", "shovel", "axe" }, exclusive = "drops",
    on_dig = function(ctx) ctx.set_drops({ { ctx.block, 1 } }) end })
once("fortune",    { title = "Fortune", max_level = 3, types = { "pickaxe" }, exclusive = "drops",
    on_dig = function(ctx)
        local d = ctx.default_drops[1]
        if d then ctx.set_drops({ { d[1], d[2] * (1 + math.random(0, ctx.level)) } }) end
    end })
once("lumberjack", { title = "Lumberjack", max_level = 2, types = { "axe" },
    speed = function(level) return 1 + level * 0.5 end })
