-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- api.lua - the fruit tree API (part of the farming mod: every fruit tree is a farming crop, registered with
-- farming.register_crop - so farming.crops / is_crop / is_ripe / crop_of, the harvest drops, the delivery of
-- drops and the scythe all treat fruit like any other crop) (docs/guides/fruit_trees.md)
-- ---------------------------------------------------------------------------
-- A fruit tree is a small tree whose leaves bear fruit. The way Pam's HarvestCraft does it:
--   * a fruit sapling (<name>_sapling) grows on a random tick into a small tree (the tree API: trees.lua)
--   * the tree's own leaves (<name>_leaves) now and then grow a fruit under them: a block that
--     hangs from the leaf and ripens through three pictures (<name>_fruit_1, _2, _3 = ripe)
--   * RIGHT-CLICK a ripe fruit: you get fruit and it goes back to the first stage - the tree stays
--     and fruits again. Breaking a ripe fruit gives the fruit too (the tree keeps growing more)
--   * cut the leaf away and the fruit under it falls off
--   * leaves drop the sapling like any leaves (leafdecay), fruit + an oak sapling makes one too
--
--   fruit_trees.register{
--       name = "orange", description = "Orange",
--       item = "orange",                 -- the fruit item (default "fruit_<name>"); one that exists is used as it is
--       food = { 4, 2.4 },               -- hunger points and saturation (survival.register_food); nil = not edible
--       texture = "ft_orange.png",       -- the fruit's picture (also its inventory picture)
--       stage_textures = { "ft_orange_1.png", "ft_orange_2.png", "ft_orange_3.png" },
--       sapling_texture = "ft_orange_sapling.png",
--       yield = { 1, 2 },                -- fruit per pick (least, most)
--       fruit_chance = 0.06,             -- per random tick of a leaf with air under it
--       grow_chance = 0.12,              -- per random tick of an unripe fruit: next stage
--       sapling_chance = 0.2,            -- per random tick of the sapling
--       tree = { height = 3, radius = 2 },   -- the trunk (3 + 0..1 tall by default) and the leaf ball
--       trunk = "log_oak",
--       can_grow_on = { "grass", "dirt", "coarse_dirt" },
--       placement = { { biome = "forest", weight = 2 } },   -- worldgen: how often the terrain plants it
--   }
--   -> name of the tree it made: "fruit_trees:<name>"
--
--   fruit_trees.get(name) / list() / is_fruit(block) / is_ripe(block) / species_of(block)
--   fruit_trees.harvest(x, y, z [, player])     -> how many fruit it gave, or nil (not ripe)
--   fruit_trees.on_harvest(function(info) end)  info = { name, item, count, x, y, z, player }
--   fruit_trees.grow_fruit(x, y, z) / advance(x, y, z)   -- the random ticks' own steps (tests, mods)
-- ---------------------------------------------------------------------------
fruit_trees = fruit_trees or {}
local ft = fruit_trees
assert(farming and farming.register_crop, "fruit_trees: the farming mod's crop API is needed (load this from farming/init.lua)")
local species, order = {}, {}
local leaves_of = {}         -- leaves block -> species
local callbacks = {}

local function authority() return not engine.is_authority or engine.is_authority() end
local function exists(name) return engine.get_block_id and (engine.get_block_id(name) or 0) ~= 0 end

function ft.get(name) return species[name] end
function ft.list() local out = {} for i, n in ipairs(order) do out[i] = n end return out end
local function stage_of(block)
    local def, stage = farming.crop_of(block)
    if def and def.kind == "tree" then return species[def.name], stage end
end
function ft.is_fruit(block) return stage_of(block) ~= nil end
function ft.is_ripe(block) local sp = stage_of(block) return sp ~= nil and farming.is_ripe(block) end
function ft.species_of(block) local sp = stage_of(block) if sp then return sp.name end local l = leaves_of[block] return l and l.name end
function ft.on_harvest(fn) callbacks[#callbacks + 1] = fn end

local function roll(sp) return sp.yield[1] + math.random(0, math.max(0, sp.yield[2] - sp.yield[1])) end

function ft.register(def)
    assert(type(def) == "table" and def.name, "fruit_trees.register{ name = ... }")
    local n = def.name
    assert(not species[n] and not farming.crops[n], "fruit_trees.register: " .. n .. " is already registered")
    local sp = {
        name = n, description = def.description or n:sub(1, 1):upper() .. n:sub(2),
        yield = def.yield or { 1, 2 },
        fruit_chance = def.fruit_chance or 0.06, grow_chance = def.grow_chance or 0.12,
        leaves = n .. "_leaves", sapling = n .. "_sapling",
        stages = { n .. "_fruit_1", n .. "_fruit_2", n .. "_fruit_3" },
        trunk = def.trunk or "log_oak",
    }
    sp.item = def.item or ("fruit_" .. n)
    sp.tree_name = "fruit_trees:" .. n
    species[n] = sp; order[#order + 1] = n

    -- the fruit item (an existing item of that name, like the apple, is left as it is)
    sp.item_is_new = not exists(sp.item)
    if sp.item_is_new then
        local pic = def.texture or ("ft_" .. n .. ".png")
        engine.register_block(sp.item, 1, 1, 1, pic, nil, { description = sp.description, inventory_image = pic, in_creative = true })
    end
    if def.food and survival and survival.register_food then survival.register_food(sp.item, def.food[1], def.food[2]) end

    -- leaves: the oak leaves' look (tinted by the biome), bearing fruit
    engine.register_block(sp.leaves, 75, 180, 30, def.leaves_texture or "cw_oak_leaves.png", nil, {
        description = sp.description .. " Leaves", hardness = 0.2, groups = { flammable = 30, leaves = 1 },
        transparent = true, cutout = true, walkable = true, behavior = "solid", tint = true, in_creative = true,
    })
    leaves_of[sp.leaves] = sp

    -- the fruit is a farming crop: three stages hanging under a leaf, ripe = the last. Its growth step is
    -- ours (ft.advance) instead of the farmland one; harvest, drops, breaking and the scythe are farming's.
    local textures = {}
    for i = 1, 3 do textures[i] = (def.stage_textures or {})[i] or ("ft_" .. n .. "_" .. i .. ".png") end
    farming.register_crop({
        name = n, kind = "tree", stages = sp.stages, textures = textures,
        pick = sp.item, harvest = { { sp.item, sp.yield[1], sp.yield[2] } }, scythe_replants = false,       -- fruit is picked by hand (right-click); a scythe is for crops that regrow from seed
        block_props = { description = sp.description .. " (fruit)", tint = false, groups = { fruit = 1 } },
        tick = function(x, y, z, name) ft.advance(x, y, z, name) end,
    })

    -- the sapling
    engine.register_block(sp.sapling, 1, 1, 1, def.sapling_texture or ("ft_" .. n .. "_sapling.png"), nil, {
        description = sp.description .. " Sapling", hardness = 0, groups = { flammable = 60, plant = 1, sapling = 1 },
        transparent = true, walkable = false, selectable = true, pattern = "plantlike", tint = false, in_creative = true,
    })

    -- the tree
    local t = def.tree or {}
    trees.register(sp.tree_name, {
        trunk_provider = sp.trunk, foliage_provider = sp.leaves, dirt_provider = "dirt",
        trunk_placer = { type = "straight", base_height = t.height or 3, height_rand_a = t.height_rand or 2 },
        foliage_placer = { type = "blob", radius = t.radius or 2, height = t.leaf_height or 3 },
        can_grow_on = def.can_grow_on or { "grass", "dirt", "coarse_dirt" },
        sapling = { block = sp.sapling, register = false, growth_chance = def.sapling_chance or 0.2 },
        placement = def.placement,
    })

    -- recipe
    if survival and survival.register_craft and exists("sapling_oak") then
        survival.register_craft({ id = "farming:" .. sp.sapling, type = "shapeless", output = sp.sapling, recipe = { sp.item, "sapling_oak" } })
    end

    -- the leaves bear fruit
    engine.register_random_tick({ label = n .. " leaves bear fruit", nodenames = { sp.leaves },
        action = function(x, y, z) ft.grow_fruit(x, y, z) end })
    return sp.tree_name
end

-- A leaf with air under it may grow a fruit there
function ft.grow_fruit(x, y, z, force)
    local sp = leaves_of[engine.get_block_name(x, y, z)]
    if not sp then return false end
    if not force and math.random() > sp.fruit_chance then return false end
    if engine.get_block_name(x, y - 1, z) ~= "air" then return false end
    engine.set_block(x, y - 1, z, sp.stages[1])
    return true
end

-- An unripe fruit may ripen a stage; one with no leaf over it falls off (a ripe one gives its fruit).
-- (farming's random tick calls this for the fruit; `force` skips the chance)
function ft.advance(x, y, z, name, force)
    name = name or engine.get_block_name(x, y, z)
    local sp, stage = stage_of(name)
    if not sp then return false end
    if engine.get_block_name(x, y + 1, z) ~= sp.leaves then
        engine.set_block(x, y, z, "air")
        if stage == #sp.stages and authority() then farming.deliver({ { sp.item, 1, x, y, z } }) end
        return true
    end
    if stage >= #sp.stages then return false end
    if not force and math.random() > sp.grow_chance then return false end
    engine.set_block(x, y, z, sp.stages[stage + 1])
    return true
end

-- Picks a ripe fruit: the fruit is delivered (farming's drops), the block goes back to stage 1. `player`: the
-- server, for a joined player (their edit is checked: reach, spawn protection...)
function ft.harvest(x, y, z, player)
    local name = engine.get_block_name(x, y, z)
    local sp, stage = stage_of(name)
    if not sp or stage < #sp.stages then return nil end
    if player and engine.player_set_block then
        if not engine.player_set_block(player, x, y, z, sp.stages[1]) then return nil end
    else
        engine.set_block(x, y, z, sp.stages[1])
    end
    local n = roll(sp)
    farming.deliver({ { sp.item, n, x, y, z } })
    for _, fn in ipairs(callbacks) do pcall(fn, { name = sp.name, item = sp.item, count = n, x = x, y = y, z = z, player = player }) end
    return n
end

-- ---------------------------------------------------------------------------
-- Hooks: right-click picks (singleplayer and the host here; a joined player asks the server)
-- ---------------------------------------------------------------------------
local CHANNEL = "fruit_trees:pick"

local previous_right_click = on_right_click_block
function on_right_click_block(x, y, z, block, held, sneaking, is_repeat, ...)
    if ft.is_fruit(block) then
        if ft.is_ripe(block) and not is_repeat then
            if authority() then ft.harvest(x, y, z)
            elseif engine.send_to_server then engine.send_to_server(CHANNEL, x .. "," .. y .. "," .. z) end
        end
        return true                                -- (a fruit is never built against)
    end
    if previous_right_click then return previous_right_click(x, y, z, block, held, sneaking, is_repeat, ...) end
end

local previous_message = on_mod_message
function on_mod_message(name, channel, data, ...)
    if channel == CHANNEL then
        local x, y, z = tostring(data):match("^(-?%d+),(-?%d+),(-?%d+)$")
        if not x then return end
        x, y, z = tonumber(x), tonumber(y), tonumber(z)
        -- reach: the player must be near the fruit
        local near = false
        for _, p in ipairs(engine.get_online_players and engine.get_online_players() or {}) do
            if p.name == name then
                local dx, dy, dz = p.x - x, p.y - y, p.z - z
                near = dx * dx + dy * dy + dz * dz <= 8 * 8
            end
        end
        if near then ft.harvest(x, y, z, name) end
        return
    end
    if previous_message then return previous_message(name, channel, data, ...) end
end

-- (breaking a fruit is farming's own dig_block: a ripe one gives its harvest, an unripe one nothing)

print("[FruitTrees] API ready")
