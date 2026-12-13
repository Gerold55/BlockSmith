-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- plants - the vegetation that isn't a full block:
--   on land:   tall grass, large fern, rose bush, peony, lilac and sunflower (two blocks tall),
--              fern, short grass, saplings and every flower (one block)
--   in water:  kelp (a column that grows up from the sea floor, swaying) and seagrass
--
-- The terrain mod (terrain_gen) plants them when it makes the world. Other mods can add their
-- own flowers and tall plants:
--   plants.register_flower("mymod:violet", { description = "Violet", texture = "violet.png" })
--   a one-block flower, like Luanti's plantlike node: crossed pictures, walk-through, replaced when you
--   build on it, drops itself, and it pops off as an item when the block under it goes away.
--   def: description, texture (also its picture in the hotbar and inventory), color = { r, g, b } (default white), tint = true (takes the
--        biome's grass colour), light = 0..15, drops = "item" (default: itself; "" = nothing), groups = { ... },
--        sounds = { ... } (default: soft leaf sounds), in_creative = false, support = function(below_name, x, y, z)
--        -> true if it can stand on that block (default: any solid block that isn't water or lava), attached = false
--        (stays in the air), sweep = false (no 2-second ground check, only the instant one).
--   plants.register_plant(name, def) is the same for a plant that isn't a flower (no flower group).
--   plants.is_flower(name), plants.flowers (every one-block plant by name)
--   plants.register_double("mymod:thistle", { description = "Thistle", bottom = "a.png", top = "b.png" })
--   registers the bottom ("mymod:thistle", the one you place and carry) and the top
--   ("mymod:thistle_top", only ever made with it). Placing the bottom makes the top above it;
--   breaking either half removes both.
--   def: description, bottom, top (pictures), tint = true (takes the biome's grass colour: the
--        pictures should then be grey), drops = "" (nothing; default: itself), light = 0..15

plants = plants or {}
local pair = {}      -- block name -> { other = the other half, upper = true for a top }

local function props(def, extra)
    local p = {
        description = def.description,
        transparent = true, walkable = false, selectable = true,
        pattern = "plantlike", tint = def.tint or false,
    }
    if def.light then p.light = def.light end
    for k, v in pairs(extra or {}) do p[k] = v end
    return p
end

function plants.register_double(name, def)
    local top = name .. "_top"
    local drops = def.drops
    engine.register_block(name, 1, 1, 1, def.bottom, nil, props(def, { drops = drops }))
    engine.register_block(top, 1, 1, 1, def.top, nil, props(def, { drops = "", in_creative = false, pick = name }))
    pair[name] = { other = top, upper = false }
    pair[top] = { other = name, upper = true }
end

function plants.is_double(name) return pair[name] ~= nil end

-- ---------------------------------------------------------------------------
-- Two blocks tall
-- ---------------------------------------------------------------------------
plants.register_double("tall_grass", { description = "Tall Grass", bottom = "plants_tall_grass_bottom.png",
                                       top = "plants_tall_grass_top.png", tint = true, drops = "" })
plants.register_double("large_fern", { description = "Large Fern", bottom = "plants_large_fern_bottom.png",
                                       top = "plants_large_fern_top.png", tint = true, drops = "" })
plants.register_double("rose_bush", { description = "Rose Bush", bottom = "plants_rose_bush_bottom.png", top = "plants_rose_bush_top.png" })
plants.register_double("peony", { description = "Peony", bottom = "plants_peony_bottom.png", top = "plants_peony_top.png" })
plants.register_double("lilac", { description = "Lilac", bottom = "plants_lilac_bottom.png", top = "plants_lilac_top.png" })
plants.register_double("sunflower", { description = "Sunflower", bottom = "plants_sunflower_bottom.png", top = "plants_sunflower_top.png" })

-- ---------------------------------------------------------------------------
-- One-block plants and flowers (the same as Luanti's drawtype = "plantlike")
-- ---------------------------------------------------------------------------
plants.flowers = {}          -- block name -> its definition (flowers and the other one-block plants)

-- Soft leaf sounds (what the sounds mod would give a flower; spelled out so every plant has them)
local LEAF_SOUNDS = {
    footstep = { name = "default_leaves_footstep", gain = 0.4 },
    dig      = { name = "default_leaves_footstep", gain = 0.5 },
    dug      = { name = "default_leaves_dug",      gain = 0.8 },
    place    = { name = "default_place",           gain = 0.6 },
}

-- What a plant stands on: any solid block (grass, dirt, sand, stone, a full snow block...) - not air, water or lava
local function default_support(below)
    if below == "air" or below:find("water", 1, true) or below:find("lava", 1, true) then return false end
    local d = engine.get_block_def and engine.get_block_def(below)
    if d and d.solid == false then
        return below == "snow"                     -- (snow layers count: plants stand in the snow)
    end
    return true
end

local function plant_supported(f, x, y, z)
    local below = engine.get_block_name(x, y - 1, z)
    if f.support then return f.support(below, x, y, z) and true or false end
    return default_support(below)
end

-- The plant has nothing to stand on: it goes, and drops itself (like Luanti's attached_node)
local function pop_plant(x, y, z, name, f)
    engine.set_block(x, y, z, "air")
    -- what a plant drops when it pops is what breaking it by hand gives: its loot table "block:<name>" (no tool)
    local stacks = loot and loot.roll("block:" .. name, {})
    if not stacks then
        local item = f.drops
        if item == nil then item = name end
        stacks = item ~= "" and { { item = item, count = 1 } } or {}
    end
    for _, st in ipairs(stacks) do
        if engine.drop_item then engine.drop_item(st.item, st.count, x + 0.5, y + 0.3, z + 0.5) end
    end
end

function plants.is_flower(name) return plants.flowers[name] ~= nil end

-- A one-block plant. Flowers are the same with groups { flower = 1 } (plants.register_flower).
-- (No inventory_image here: a block that has one is an ITEM - carried but never placed. A plantlike block already
-- shows its own picture in the hotbar and inventory.)
function plants.register_plant(name, def)
    def = def or {}
    local c = def.color or { 1, 1, 1 }
    -- A block whose colour leans BLUE is drawn by the world shader as water: its picture slides down the block over and
    -- over (that was the cornflower). Flowers are never water, so a blue-leaning colour is swapped for white here
    -- (the picture itself keeps its colours; this number is only the block's average colour).
    do
        local r, g, b = c[1], c[2], c[3]
        if b > r and b > g then c = { 1, 1, 1 } end
    end
    local texture = def.texture or (name .. ".png")
    local p = props(def, {
        hardness = 0.0,
        groups = def.groups or { flammable = 60, plant = 1, attached_node = 1 },
        sounds = def.sounds or LEAF_SOUNDS,
    })
    p.description = def.description or name
    if def.drops ~= nil then p.drops = def.drops end
    if def.in_creative == false then p.in_creative = false end
    if def.inventory_image then p.inventory_image = def.inventory_image end      -- (makes it an item)
    if def.extra then for k, v in pairs(def.extra) do p[k] = v end end
    -- (a plant another mod already made, like the ones in core_blocks, is updated instead)
    if engine.get_block_id and (engine.get_block_id(name) or 0) ~= 0 and engine.override_block then
        engine.override_block(name, p)
    else
        engine.register_block(name, c[1], c[2], c[3], texture, nil, p)
    end
    local f = { name = name, drops = def.drops, support = def.support, attached = def.attached ~= false }
    plants.flowers[name] = f
    -- Without ground it pops off: at once when the block under it is dug (on_block_broken, below), and within a
    -- couple of seconds for anything else (burnt, washed away...). sweep = false skips the second check (grass:
    -- there is a lot of it).
    if f.attached and def.sweep ~= false and engine.register_abm then
        engine.register_abm({
            label = name .. " needs ground", nodenames = { name }, interval = 2, chance = 1,
            action = function(x, y, z)
                if not engine.is_authority() then return end
                if not plant_supported(f, x, y, z) then pop_plant(x, y, z, name, f) end
            end,
        })
    end
end

function plants.register_flower(name, def)
    def = def or {}
    local g = def.groups
    if not g then g = { flammable = 60, flower = 1, plant = 1, attached_node = 1 } end
    local copy = {}
    for k, v in pairs(def) do copy[k] = v end
    copy.groups = g
    plants.register_plant(name, copy)
end

-- Flowers. Add yours the same way: plants.register_flower("name", { description = ..., texture = "picture.png" })
local flower_list = {
    -- name,                 description,         picture,                    colour (the block's average, for maps)
    { "poppy",               "Poppy",             "cw_flower_poppy.png" },
    { "flower_daisy",        "Daisy",             "cw_flower_daisy.png" },
    { "flower_bluebell",     "Bluebell",          "cw_flower_bluebell.png" },
    { "flower_azure_bluet",  "Azure Bluet",       "cw_flower_azure_bluet.png" },
    { "flower_allium",       "Allium",            "cw_flower_allium.png" },
    { "flower_tulip_white",  "White Tulip",       "cw_flower_tulip_white.png" },
    { "flower_tulip_red",    "Red Tulip",         "cw_flower_tulip_red.png" },
    { "flower_tulip_pink",   "Pink Tulip",        "cw_flower_tulip_pink.png" },
    { "dandelion",           "Dandelion",         "plants_dandelion.png",          { 1, 1, 0.3 } },
    { "cornflower",          "Cornflower",        "plants_cornflower.png" },
    { "lily_of_the_valley",  "Lily of the Valley", "plants_lily_of_the_valley.png" },
}
for _, f in ipairs(flower_list) do
    plants.register_flower(f[1], { description = f[2], texture = f[3], color = f[4] })
end

-- Other one-block plants
plants.register_plant("fern", { description = "Fern", texture = "plants_fern.png", color = { 120, 200, 85 }, tint = true,
                                groups = { flammable = 60, plant = 1, fern = 1, attached_node = 1 } })
plants.register_plant("short_grass", { description = "Short Grass", texture = "cw_grass.png", color = { 120, 200, 85 }, tint = true,
                                       groups = { flammable = 60, grass = 1, plant = 1, replaceable = 1, attached_node = 1 },
                                       sweep = false })
for _, s in ipairs({ { "oak", "Oak" }, { "birch", "Birch" } }) do
    plants.register_plant("sapling_" .. s[1], { description = s[2] .. " Sapling", texture = "sapling_" .. s[1] .. ".png",
                                                groups = { flammable = 60, plant = 1, sapling = 1, attached_node = 1 }, sweep = false })
end

-- ---------------------------------------------------------------------------
-- In the water: they stand in it (the engine draws the water around a waterlogged plant)
-- and sway. Each picture is a strip of 8 frames.
-- ---------------------------------------------------------------------------
engine.register_block("seagrass", 0.2, 0.55, 0.25, "plants_seagrass.png", nil, props({ description = "Seagrass" }, {
    waterlogged = true, animation = { frame_time = 0.18 },
}))
engine.register_block("kelp", 0.2, 0.5, 0.2, "plants_kelp.png", nil, props({ description = "Kelp" }, {
    waterlogged = true, animation = { frame_time = 0.18 },
}))
engine.register_block("kelp_top", 0.2, 0.5, 0.2, "plants_kelp_top.png", nil, props({ description = "Kelp" }, {
    waterlogged = true, animation = { frame_time = 0.18 }, in_creative = false, pick = "kelp", drops = "kelp",
}))

-- ---------------------------------------------------------------------------
-- Placing and breaking two-block plants
-- ---------------------------------------------------------------------------
events.on("block_placed", function(e)
    local x = e.x
    local y = e.y
    local z = e.z
    local block = e.block
    local d = pair[block]
    if d and not d.upper then
        if engine.is_replaceable(x, y + 1, z) then
            engine.set_block(x, y + 1, z, d.other)
        else
            -- no room for the top half: nothing is placed, and the plant goes back to the hand
            engine.set_block(x, y, z, "air")
            if engine.give_item and not (engine.is_creative and engine.is_creative()) then engine.give_item(block, 1) end
        end
    end
end)

events.on("block_broken", function(e)
    local x = e.x
    local y = e.y
    local z = e.z
    local block = e.block
    local meta = e.meta
    local d = pair[block]
    if d then
        local oy = d.upper and y - 1 or y + 1
        if engine.get_block_name(x, oy, z) == d.other then engine.set_block(x, oy, z, "air") end
    end
    -- a plant standing on what was just dug pops off at once
    local above = engine.get_block_name(x, y + 1, z)
    local f = plants.flowers[above]
    if f and f.attached and not plant_supported(f, x, y + 1, z) then pop_plant(x, y + 1, z, above, f) end
end)

print("[Plants] tall grass, ferns, flowers, kelp and seagrass ready")
