-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- blacksmith: smelting, the furnace, the basic tools and the anvil that forges the better ones. (Stage 1 of the blacksmith mod;
-- see docs/guides/blacksmith.md for the whole picture, the API for other mods, and what comes next: repair, strengthening, enchanting.)
--
--   ore  --(furnace + fuel)-->  ingot  --(anvil, with sticks)-->  iron / golden / diamond tools
--   planks / cobble  --(workbench)-->  wooden / stone tools
--
-- Everything is data: the tiers, the tool list, the recipes and the fuels are tables below (BS.*), so another mod can add a material
-- with  blacksmith.add_material{...}  and get the whole set of tools, recipes and the anvil requirement for free.

local furnaces = require("furnaces")
local containers = require("containers")
blacksmith = blacksmith or {}
local BS = blacksmith
BS.anvil_station = "anvil"           -- recipes with this station are craftable only at an anvil
BS.tool_types = { "pickaxe", "axe", "shovel", "sword", "hoe" }
BS.unforged_durability = 0.75        -- an anvil-made iron (or better) tool lasts this much of the forged one...
BS.unforged_speed = 0.85             -- ...and digs this much as fast

-- ---- helpers --------------------------------------------------------------------------------------------------------------
local function has_item(name) return engine.get_block_def and engine.get_block_def(name) ~= nil end
local function item(name, picture, extra)                     -- a plain item: a picture, never placed as a block
    if has_item(name) then return end
    local opts = { inventory_image = picture, description = (extra and extra.description) or name }
    for k, v in pairs(extra or {}) do opts[k] = v end
    engine.register_block(name, 1, 1, 1, picture, nil, opts)
end

-- ---- materials: items the tools are made from -------------------------------------------------------------------------------
item("coal", "coal.png", { description = "Coal" })
item("diamond", "diamond.png", { description = "Diamond" })
item("iron_ingot", "iron_ingot.png", { description = "Iron Ingot" })
item("gold_ingot", "gold_ingot.png", { description = "Gold Ingot" })
item("copper_ingot", "copper_ingot.png", { description = "Copper Ingot" })

-- Ores drop what they are mined for (coal and diamonds), the metal ones drop themselves to be smelted.
if registry and registry.override then
    pcall(registry.override, "ore_coal", { drops = "coal" })
    pcall(registry.override, "ore_diamond", { drops = "diamond" })
end

-- ---- smelting ---------------------------------------------------------------------------------------------------------------
for ore, ingot in pairs({ ore_iron = "iron_ingot", ore_gold = "gold_ingot", ore_copper = "copper_ingot" }) do
    if has_item(ore) then furnaces.register_recipe({ input = ore, output = ingot, time = 10 }) end
end
if has_item("sand") and has_item("glass") then furnaces.register_recipe({ input = "sand", output = "glass", time = 8 }) end
for item_name, seconds in pairs({ coal = 80, planks_oak = 15, stick = 5, coal_block = 800 }) do
    if has_item(item_name) then furnaces.register_fuel(item_name, seconds) end
end
BS.smelts = function(item_name) return furnaces.recipe_for(item_name) ~= nil end

furnaces.register("blacksmith:furnace", {
    description = "Furnace",
    texture = { top = "blacksmith_furnace_top.png", sides = "blacksmith_furnace_side.png" },
    lit_texture = { top = "blacksmith_furnace_top.png", sides = "blacksmith_furnace_side_on.png" },
    light = 13,
})
furnaces.install()

-- ---- the anvil -------------------------------------------------------------------------------------------------------------
local function faces(side, top)
    local f = {}
    for _, s in ipairs({ "north", "east", "south", "west", "down" }) do f[s] = { texture = side } end
    f.up = { texture = top }
    return f
end
engine.register_model("blacksmith_anvil", { textures = { side = "blacksmith_anvil_side", top = "blacksmith_anvil_top" }, elements = {
    { from = { 2, 0, 3 }, to = { 14, 3, 13 }, faces = faces("#side", "#side") },        -- the foot
    { from = { 4, 3, 5 }, to = { 12, 9, 11 }, faces = faces("#side", "#side") },        -- the waist
    { from = { 1, 9, 2 }, to = { 15, 16, 14 }, faces = faces("#side", "#top") },        -- the face you hit on
} })
engine.register_block("blacksmith:anvil", 1, 1, 1, "blacksmith_anvil_side.png", nil, {
    description = "Anvil", model = "blacksmith_anvil", transparent = true, walkable = true, behavior = "solid",
    hardness = 5, tool = "pickaxe", needs_tool = true, harvest_level = 1, groups = { anvil = 1, metal = 1 },
})
survival.register_workbench("blacksmith:anvil", "anvil")     -- right-click: the forging screen (a 3x3 grid, anvil recipes work there)

-- ---- tiers and tools ---------------------------------------------------------------------------------------------------------
-- A material is: the tier numbers (the tools API's), the item the tools are made of, and whether they need the anvil.
BS.materials = {}
local STICK = "stick"
local SHAPES = {
    pickaxe = function(m) return { { m, m, m }, { "", STICK, "" }, { "", STICK, "" } } end,
    axe     = function(m) return { { m, m }, { m, STICK }, { "", STICK } } end,
    shovel  = function(m) return { { m }, { STICK }, { STICK } } end,
    sword   = function(m) return { { m }, { m }, { STICK } } end,
    hoe     = function(m) return { { m, m }, { "", STICK }, { "", STICK } } end,
}
local TYPE_DAMAGE = { pickaxe = 2, axe = 3, shovel = 1.5, sword = 4 }
for name, def in pairs({
    pickaxe = { damage = 2 }, axe = { damage = 3 }, shovel = { damage = 1.5 }, sword = { damage = 4, wear_per_dig = 2, wear_per_hit = 1 },
}) do tools.register_type(name, def) end

-- blacksmith.add_material{ name = "iron", item = "iron_ingot", level = 2, speed = 6, durability = 250, damage = 2, anvil = true,
--                          repair = "iron_ingot", hoes = true, unforged = true }
-- unforged = true: an anvil-made tool is weaker than the same metal forged in the smeltery (forgecraft, parts-based tools):
-- BS.unforged_durability / BS.unforged_speed of the numbers (the level stays). Tools of wood and stone are never "unforged".
function BS.add_material(m)
    assert(m.name and m.item, "blacksmith.add_material{ name, item, level, speed, durability, damage }")
    BS.materials[m.name] = m
    local dur_k, speed_k = m.unforged and BS.unforged_durability or 1, m.unforged and BS.unforged_speed or 1
    tools.register_tier(m.name, { level = m.level or 0, speed = (m.speed or 2) * speed_k, durability = math.floor((m.durability or 59) * dur_k + 0.5),
                                  damage = m.damage or 0, repair = m.repair or m.item })
    local station = m.anvil and BS.anvil_station or nil
    for _, kind in ipairs(BS.tool_types) do
        local tool_name = m.name .. "_" .. kind
        local picture = tool_name .. ".png"
        if kind == "hoe" then
            if m.hoes and not has_item(tool_name) then      -- a hoe belongs to the farming mod (it tills): same kind of item
                engine.register_block(tool_name, 1, 1, 1, picture, nil, { inventory_image = picture, tool_type = "hoe", description = (m.title or m.name) .. " Hoe" })
            end
        else
            tools.register{ name = tool_name, type = kind, tier = m.name, image = picture }
        end
        if kind ~= "hoe" or m.hoes then
            survival.register_craft({ id = "blacksmith:" .. tool_name, output = tool_name, recipe = SHAPES[kind](m.item), station = station })
        end
    end
end

BS.add_material{ name = "wooden",  title = "Wooden",  item = "#planks",    level = 0, speed = 2,  durability = 59,   damage = 0, repair = "planks_oak" }
BS.add_material{ name = "stone",   title = "Stone",   item = "cobble",     level = 1, speed = 4,  durability = 131,  damage = 1, repair = "cobble" }
BS.add_material{ name = "iron", unforged = true,    title = "Iron",    item = "iron_ingot", level = 2, speed = 6,  durability = 250,  damage = 2, anvil = true, hoes = true }
BS.add_material{ name = "golden", unforged = true,  title = "Golden",  item = "gold_ingot", level = 0, speed = 12, durability = 32,   damage = 0, anvil = true, hoes = true }
BS.add_material{ name = "diamond", unforged = true, title = "Diamond", item = "diamond",    level = 3, speed = 8,  durability = 1561, damage = 3, anvil = true, hoes = true }

-- ---- the other recipes -----------------------------------------------------------------------------------------------------
local C = "cobble"
survival.register_craft({ id = "blacksmith:furnace", output = "blacksmith:furnace", recipe = { { C, C, C }, { C, "", C }, { C, C, C } } })
local I = "iron_ingot"
survival.register_craft({ id = "blacksmith:anvil", output = "blacksmith:anvil", recipe = { { I, I, I }, { "", I, "" }, { I, I, I } } })
if has_item("iron_block") then
    survival.register_craft({ id = "blacksmith:iron_block", output = "iron_block", recipe = { { I, I, I }, { I, I, I }, { I, I, I } } })
    survival.register_craft({ id = "blacksmith:iron_from_block", output = I, count = 9, recipe = { { "iron_block" } } })
end

-- ---- feeding a furnace by hand (works with or without a furnace screen) --------------------------------------------------------
-- Right-click a furnace holding something that smelts, or something that burns, and one goes in; with an empty hand, the
-- finished items come out. (With a container screen installed, any other click opens it as usual.)
local function say(text) if chat and chat.send then chat.send(text) end end
events.on("right_click_block", function(e)
    local def = furnaces.defs[e.block]
    if not def or def.name ~= "blacksmith:furnace" then return false end
    local held = e.item
    local slot = hotbar and hotbar.get_active_slot and hotbar.get_active_slot()
    local function take_one()
        if engine.is_creative and engine.is_creative() then return true end
        if not (slot and hotbar.get_slot) then return false end
        local _, count = hotbar.get_slot(slot)
        if (count or 0) <= 1 then hotbar.set_slot(slot, "", 0) else hotbar.set_slot(slot, held, count - 1) end
        return true
    end
    if held and held ~= "" and held ~= "air" and not e.sneaking then
        local list = (furnaces.recipe_for(held) and "input") or (furnaces.fuel_time(held) > 0 and "fuel") or nil
        if list then
            if furnaces.insert(e.x, e.y, e.z, list, held, 1) == 0 then take_one() else say("The furnace's " .. list .. " slot is full.") end
            return true
        end
        return false
    end
    local item_name, n = furnaces.take_output(e.x, e.y, e.z)
    if item_name and n and n > 0 then
        engine.give_item(item_name, n)
        return true
    end
    return false
end)

if creative and creative.register_tab then
    local list = { "blacksmith:furnace", "blacksmith:anvil", "coal", "diamond", "iron_ingot", "gold_ingot", "copper_ingot" }
    for _, m in ipairs({ "wooden", "stone", "iron", "golden", "diamond" }) do
        for _, k in ipairs(BS.tool_types) do if has_item(m .. "_" .. k) then list[#list + 1] = m .. "_" .. k end end
    end
    creative.register_tab({ name = "Blacksmith", icon = "iron_pickaxe.png", items = list })
end

print("[Blacksmith] Ready: furnace, anvil, ingots, " .. #BS.tool_types .. " tool kinds in 5 materials (iron and better need the anvil)")
