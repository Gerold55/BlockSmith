-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- exotic_trees - three more trees and their wood: the Weeping Willow (swamps; hanging vines, fen moss), the Rainbow Eucalyptus
-- (jungles, forests, swamps) and the Baobab (savannas). Each has a log, planks, leaves, a sapling, slabs, stairs and a sign.
-- Docs: docs/guides/exotic_trees.md

local function block(name, texture, def)
    if engine.get_block_id and engine.get_block_id(name) ~= 0 then return end        -- a game or mod already made it
    local c = def.color                                                              -- the colour of tinted blocks (the picture is grey)
    def.color = nil
    engine.register_block(name, c and c[1] or 1.0, c and c[2] or 1.0, c and c[3] or 1.0, texture, nil, def)
end

local WOODS = {
    willow = {
        title = "Willow", log_title = "Willow Log", hardness = 1.5,
        plank = "planks_willow.png", log = "willow_log.png", top = "willow_log_top.png", leaves = "willow_leaves.png",
        leaves_title = "Willow Leaves", sapling = "sapling_willow.png", sign = "sign_willow.png",
    },
    eucalyptus = {
        title = "Rainbow", log_title = "Rainbow Log", hardness = 2.0,
        plank = "planks_eucalyptus.png", log = "eucalyptus_log.png", top = "eucalyptus_log_top.png", leaves = "eucalyptus_leaves.png",
        leaves_title = "Fragrant Leaves", sapling = "sapling_eucalyptus.png", sign = "sign_eucalyptus.png",
    },
    baobab = {
        title = "Baobab", log_title = "Baobab Log", hardness = 2.5,
        plank = "planks_baobab.png", log = "baobab_log.png", top = "baobab_log_top.png", leaves = "baobab_leaves.png",
        leaves_title = "Baobab Leaves", sapling = "sapling_baobab.png", sign = "sign_baobab.png",
    },
}
local ORDER = { "willow", "eucalyptus", "baobab" }

for _, w in ipairs(ORDER) do
    local d = WOODS[w]
    block("log_" .. w, { top = d.top, bottom = d.top, sides = d.log }, {
        description = d.log_title, hardness = d.hardness, tool = "axe", groups = { flammable = 5, log = 1, wood = 1 },
        rotation = "axis", transparent = false, walkable = true, behavior = "solid" })
    block("planks_" .. w, d.plank, {
        description = d.title .. " Planks", hardness = d.hardness, tool = "axe", groups = { flammable = 5, planks = 1, wood = 1 },
        transparent = false, walkable = true, behavior = "solid" })
    block("leaves_" .. w, d.leaves, {
        description = d.leaves_title, hardness = 0.2, groups = { flammable = 30, leaves = 1 },
        transparent = true, cutout = true, walkable = true, behavior = "solid", tint = true, color = { 100, 160, 60 } })
    block("sapling_" .. w, d.sapling, {
        description = d.title .. " Sapling", hardness = 0.0, groups = { flammable = 60, plant = 1, sapling = 1 },
        transparent = true, walkable = false, selectable = true, pattern = "plantlike", tint = false })
    -- slabs and stairs (the same way core_blocks makes the other woods')
    local common = { walkable = true, behavior = "solid", tool = "axe", hardness = d.hardness }
    local slab, stairs = { pattern = "slab", description = d.title .. " Slab" }, { pattern = "stairs", description = d.title .. " Stairs" }
    for k, v in pairs(common) do slab[k] = v; stairs[k] = v end
    block("slab_" .. w, d.plank, slab)
    block("stairs_" .. w, d.plank, stairs)
    if signs and signs.register and not (engine.get_block_id and engine.get_block_id("sign_" .. w) ~= 0) then
        signs.register("sign_" .. w, { texture = d.plank, inventory_image = d.sign, description = d.title .. " Sign" })
    end
end

-- the other things the trees give
local vine = { description = "Weeping Vines", hardness = 0.0, groups = { flammable = 60, plant = 1 }, drops = "weeping_vines",
    transparent = true, walkable = false, selectable = true, pattern = "plantlike", tint = true, color = { 100, 160, 60 } }
block("weeping_vines", "weeping_vines.png", vine)
block("weeping_vines_end", "weeping_vines_end.png", vine)
block("fen_moss", "fen_moss.png", {
    description = "Fen Moss", hardness = 0.3, tool = "shovel", groups = { flammable = 20, moss = 1 },
    transparent = false, walkable = true, behavior = "solid" })
for name, pic in pairs({ fragrant_leaf = "Fragrant Leaf", baobab_seed = "Baobab Seed", fiber_cord = "Fiber Cord" }) do
    block(name, name .. ".png", { description = pic, inventory_image = name .. ".png" })
end

-- ---- recipes (at the inventory or a workbench), only with the survival mod ------------------------------------------
if survival and survival.register_craft then
    local function has(n) return engine.get_block_id and engine.get_block_id(n) ~= 0 end
    for _, w in ipairs(ORDER) do
        local p = "planks_" .. w
        survival.register_craft({ id = "exotic_trees:" .. p, output = p, count = 4, recipe = { { "log_" .. w } } })
        if has("workbench") then
            survival.register_craft({ id = "exotic_trees:workbench_from_" .. p, output = "workbench", count = 1, recipe = { { p, p }, { p, p } } })
        end
        if has("stick") then
            survival.register_craft({ id = "exotic_trees:sticks_from_" .. p, output = "stick", count = 4, recipe = { { p }, { p } } })
        end
        survival.register_craft({ id = "exotic_trees:slab_" .. w, output = "slab_" .. w, count = 6, recipe = { { p, p, p } } })
        survival.register_craft({ id = "exotic_trees:stairs_" .. w, output = "stairs_" .. w, count = 4,
            recipe = { { p, "", "" }, { p, p, "" }, { p, p, p } } })
        if has("sign_" .. w) and has("stick") then
            survival.register_craft({ id = "exotic_trees:sign_" .. w, output = "sign_" .. w, count = 3,
                recipe = { { p, p, p }, { p, p, p }, { "", "stick", "" } } })
        end
    end
end

-- what the leaves drop besides the sapling
if leafdecay and leafdecay.register_drops then
    local function drops(leaves, sapling, extra)
        local list = { { item = sapling, chance = 0.05 } }
        for _, e in ipairs(extra) do list[#list + 1] = e end
        pcall(leafdecay.register_drops, leaves, list)
    end
    drops("leaves_willow", "sapling_willow", { { item = "weeping_vines", chance = 0.08 } })
    drops("leaves_eucalyptus", "sapling_eucalyptus", { { item = "fragrant_leaf", chance = 0.08 } })
    drops("leaves_baobab", "sapling_baobab", { { item = "baobab_seed", chance = 0.06 }, { item = "fiber_cord", chance = 0.06 } })
end

-- ---- the trees ---------------------------------------------------------------------------------------------------------
if trees and trees.register then
    -- willow: strands of weeping vines hang from the edge of the canopy
    if trees.register_decorator then
        trees.register_decorator("weeping_vines", function(ctx, deco)
            -- vines hang from the underside of the canopy, mostly at its edge: short near the trunk, long and uneven outside,
            -- the last block of a strand is the frayed tip
            local have, lowest, maxd = {}, {}, 1
            local function key(x, y, z) return x .. "," .. y .. "," .. z end
            for _, b in ipairs(ctx.blocks) do
                have[key(b.x, b.y, b.z)] = true
                if b.kind == "leaves" then
                    local k = b.x .. "," .. b.z
                    if lowest[k] == nil or b.y < lowest[k].y then lowest[k] = b end
                    maxd = math.max(maxd, math.sqrt(b.x * b.x + b.z * b.z))
                end
            end
            local chance, longest = tonumber(deco.chance) or 0.6, tonumber(deco.max_length) or 6
            local out = {}
            for _, b in pairs(lowest) do
                local edge = math.sqrt(b.x * b.x + b.z * b.z) / maxd            -- 0 at the trunk, 1 at the rim
                if ctx.r.float() < chance * (0.25 + 0.75 * edge) then
                    local roll = ctx.r.float()
                    local len = 1 + math.floor(roll * roll * longest * (0.35 + 0.65 * edge))        -- many short, a few long
                    for i = 1, len do
                        local y = b.y - i
                        if have[key(b.x, y, b.z)] then break end
                        out[#out + 1] = { x = b.x, y = y, z = b.z, kind = "leaves",
                                          block = (i == len and len > 1) and "weeping_vines_end" or (deco.block or "weeping_vines") }
                    end
                end
            end
            for _, e in ipairs(out) do ctx.blocks[#ctx.blocks + 1] = e end
        end)
    end
    local function reg(name, def) local ok, err = pcall(trees.register, "craft_and_ruin:" .. name, def); if not ok then print("[exotic_trees] " .. name .. ": " .. tostring(err)) end end
    reg("willow", {
        trunk_provider = "log_willow", foliage_provider = "leaves_willow", dirt_provider = "dirt",
        trunk_placer = { type = "bending", base_height = 5, height_rand_a = 2, bend_length_min = 1, bend_length_max = 2 },
        foliage_placer = { type = "blob", radius = 3, height = 3 },
        decorators = { { type = "weeping_vines", chance = 0.7, max_length = 7 },
                       { type = "alter_ground", provider = "fen_moss", radius = 2, chance = 0.45 } },
        sapling = { block = "sapling_willow", register = false, growth_chance = 0.2 },
        placement = { { biome = "swamp", weight = 70 } },
    })
    reg("eucalyptus", {
        trunk_provider = "log_eucalyptus", foliage_provider = "leaves_eucalyptus", dirt_provider = "dirt",
        trunk_placer = { type = "straight", base_height = 10, height_rand_a = 4 },
        foliage_placer = { type = "blob", radius = 2, height = 3 },
        sapling = { block = "sapling_eucalyptus", register = false, growth_chance = 0.2 },
        placement = { { biome = "jungle", weight = 30 }, { biome = "forest", weight = 8 }, { biome = "swamp", weight = 12 } },
    })
    reg("baobab", {
        trunk_provider = "log_baobab", foliage_provider = "leaves_baobab", dirt_provider = "dirt",
        trunk_placer = { type = "giant", base_height = 6, height_rand_a = 2 },
        foliage_placer = { type = "acacia", radius = 3 },
        sapling = { block = "sapling_baobab", register = false, growth_chance = 0.15 },
        placement = { { biome = "savanna", weight = 22 } },
    })
end
print("[exotic_trees] ready")
