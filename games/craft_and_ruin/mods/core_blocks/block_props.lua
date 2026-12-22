-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- core_blocks/block_props.lua: hardness, digging tool and groups for Craft & Ruin's blocks, in one place.
-- Loaded by the last line of init.lua, after every block is registered. Edit the numbers here.
--
--   hardness   seconds to dig by hand (-1: can't be dug). A tool of the right kind digs faster (tools API).
--   tool       the kind of tool that digs it well: "pickaxe", "axe", "shovel" (none: any hand is fine)
--   needs_tool true: dug without that tool it breaks but drops nothing
--   level      the lowest tool level that gets the drops (the tools API: a tool's level comes from its tier, which your game
--              defines with tools.register_tier). Without any tool of that level, the block drops nothing.
--   groups     what the block IS, so other mods can ask (groups.has("oak_planks", "wood")) instead of listing names
--
-- Names that aren't listed but start like a known family (log_, planks_, leaves_, sapling_, terracotta...)
-- get the family's values, so the biome blocks are covered without listing every one.

if not (engine.get_block_def and groups and hardness) then
    print("[Craft & Ruin] block_props: this engine has no groups/hardness API, skipping")
    return
end

-- ---------------------------------------------------------------------------
-- The families (also used for names that match a pattern below)
-- ---------------------------------------------------------------------------
local F = {
    stone    = { hardness = 1.5, tool = "pickaxe", needs_tool = true, level = 0, groups = { stone = 1 } },
    cobble   = { hardness = 2.0, tool = "pickaxe", needs_tool = true, level = 0, groups = { stone = 1, cobble = 1 } },
    ore      = { hardness = 3.0, tool = "pickaxe", needs_tool = true, level = 0, groups = { stone = 1, ore = 1 } },
    dirt     = { hardness = 0.5, tool = "shovel", groups = { dirt = 1, soil = 1 } },
    grass    = { hardness = 0.6, tool = "shovel", groups = { dirt = 1, soil = 1, grass = 1 } },
    sand     = { hardness = 0.5, tool = "shovel", groups = { sand = 1, falling = 1 } },
    gravel   = { hardness = 0.6, tool = "shovel", groups = { gravel = 1, falling = 1 } },
    snow     = { hardness = 0.2, tool = "shovel", groups = { snow = 1 } },
    ice      = { hardness = 0.5, tool = "pickaxe", groups = { ice = 1, slippery = 1 } },
    clay     = { hardness = 0.6, tool = "shovel", groups = { clay = 1 } },
    log      = { hardness = 2.0, tool = "axe", groups = { log = 1, wood = 1, flammable = 5 } },
    planks   = { hardness = 2.0, tool = "axe", groups = { planks = 1, wood = 1, flammable = 5 } },
    leaves   = { hardness = 0.2, groups = { leaves = 1, flammable = 30 } },
    plant    = { hardness = 0.0, groups = { plant = 1, flammable = 60 } },
    flower   = { hardness = 0.0, groups = { plant = 1, flower = 1, flammable = 60 } },
    sapling  = { hardness = 0.0, groups = { plant = 1, sapling = 1, flammable = 60 } },
    terracotta = { hardness = 1.25, tool = "pickaxe", needs_tool = true, level = 0, groups = { terracotta = 1, stone = 1 } },
}

-- ---------------------------------------------------------------------------
-- Exact names
-- ---------------------------------------------------------------------------
local function ore(level, extra)
    local p = { hardness = 3.0, tool = "pickaxe", needs_tool = true, level = level, groups = { stone = 1, ore = 1 } }
    for k, v in pairs(extra or {}) do p[k] = v end
    return p
end

local EXACT = {
    stone = F.stone, stonebricks = F.stone, andesite = F.stone, basalt = F.stone,
    cobble = F.cobble,
    sulfur_ore = ore(0, { hardness = 2.5, groups = { stone = 1, ore = 1, brimstone = 1 } }), saltpeter_ore = ore(0, { hardness = 2.5, groups = { stone = 1, ore = 1, brimstone = 1 } }),
    sulfur_crust = { hardness = 0.8, tool = "shovel", groups = { brimstone = 1 } }, saltpeter_crust = { hardness = 0.8, tool = "shovel", groups = { brimstone = 1 } },
    ore_coal = ore(0), ore_copper = ore(1), ore_iron = ore(1), ore_gold = ore(2), ore_diamond = ore(2), ore_emerald = ore(2),

    dirt = F.dirt, coarse_dirt = F.dirt, grass = F.grass, snowy_grass = F.grass,
    sand = F.sand, red_sand = F.sand, gravel = F.gravel, volcanic_ash = F.sand,
    snow_block = F.snow, ice = F.ice, clay = F.clay,

    stick = { hardness = 0, groups = { stick = 1, flammable = 5 } },
    workbench = { hardness = 2.5, tool = "axe", groups = { workbench = 1, wood = 1, flammable = 5 } },

    cactus = { hardness = 0.4, groups = { cactus = 1, plant = 1 } },
    short_grass = { hardness = 0, groups = { plant = 1, grass = 1, flammable = 60, replaceable = 1 } },
    dead_bush = { hardness = 0, groups = { plant = 1, flammable = 60 } },
    cattail = F.plant, cattail_top = F.plant, reed = F.plant, reed_top = F.plant,
    poppy = F.flower,

    obsidian = { hardness = 50, tool = "pickaxe", needs_tool = true, level = 3, groups = { stone = 1, obsidian = 1 } },
    magma_block = { hardness = 0.5, tool = "pickaxe", needs_tool = true, level = 0, groups = { stone = 1, hot = 1 } },
    bedrock = { hardness = -1, groups = { unbreakable = 1 } },

    water = { groups = { liquid = 1, water = 1 } }, flowing_water = { groups = { liquid = 1, water = 1 } },
    lava = { groups = { liquid = 1, lava = 1, hot = 1 } }, flowing_lava = { groups = { liquid = 1, lava = 1, hot = 1 } },
}

-- ---------------------------------------------------------------------------
-- Name patterns, for the blocks that aren't listed above (first match wins)
-- ---------------------------------------------------------------------------
local PATTERNS = {
    { "^log_",         F.log },
    { "^planks_",      F.planks },
    { "^leaves_",      F.leaves },
    { "^sapling_",     F.sapling },
    { "^flower_",      F.flower },
    { "^terracotta",   F.terracotta },
    { "^ore_",         F.ore },
}

-- ---------------------------------------------------------------------------
-- Apply
-- ---------------------------------------------------------------------------
local function apply(name, p)
    local props = {}
    if p.hardness ~= nil then props.hardness = p.hardness end
    if p.tool then props.tool = p.tool end
    if p.needs_tool ~= nil then props.needs_tool = p.needs_tool end
    if next(props) then pcall(engine.override_block, name, props) end
    if p.groups then groups.add(name, p.groups) end
    if p.level and tools and tools.set_requirement then tools.set_requirement(name, p.tool or "pickaxe", p.level) end
end

local count = 0
for _, name in ipairs(engine.list_blocks()) do
    local p = EXACT[name]
    if not p then
        for _, rule in ipairs(PATTERNS) do
            if name:find(rule[1]) then p = rule[2]; break end
        end
    end
    if p then apply(name, p); count = count + 1 end
end


-- ---------------------------------------------------------------------------
-- Names players see. A block with no `description` is named from its id with the words in the same order
-- ("log_acacia" -> "Log Acacia"). These rules put the material first for the families below ("Acacia Log"). They only touch
-- blocks that still have that automatic name, so a block with its own description (or a translation) is left alone.
-- "%s" is the rest of the id, in capitals ("dark_oak" -> "Dark Oak").
-- ---------------------------------------------------------------------------
local NAME_RULES = {
    { "^log_(.+)$",        "%s Log" },
    { "^planks_(.+)$",     "%s Planks" },
    { "^leaves_(.+)$",     "%s Leaves" },
    { "^sapling_(.+)$",    "%s Sapling" },
    { "^door_(.+)$",       "%s Door" },
    { "^ore_(.+)$",        "%s Ore" },
    { "^flower_(.+)$",     "%s" },
    { "^slab_(.+)$",       "%s Slab" },
    { "^stairs_(.+)$",     "%s Stairs" },
    { "^terracotta_(.+)$", "%s Terracotta" },
    { "^(.+)_spawn_egg$",  "%s Spawn Egg" },
}

local function title_case(id)
    local words = {}
    for w in id:gmatch("[^_:]+") do words[#words + 1] = w:sub(1, 1):upper() .. w:sub(2) end
    return table.concat(words, " ")
end

local renamed = 0
local function rename_pass()
    if not engine.get_block_description then return end
    for _, name in ipairs(engine.list_blocks()) do
        if engine.get_block_description(name) == title_case(name) then       -- still the automatic name
            for _, rule in ipairs(NAME_RULES) do
                local rest = name:match(rule[1])
                if rest then
                    pcall(engine.override_block, name, { description = rule[2]:format(title_case(rest)) })
                    renamed = renamed + 1
                    break
                end
            end
        end
    end
end
rename_pass()

-- Blocks that mods loaded after this one register (doors, smeltery...) get their names on the first frame, before the language
-- support records the names it translates from.
local renamed_later = false
events.on("update", function(e)
    local dt = e.dt
    if not renamed_later then renamed_later = true; rename_pass() end
end)

-- Titles for the groups, for menus and tooltips
for name, title in pairs({
    stone = "Stone", ore = "Ore", wood = "Wood", log = "Logs", planks = "Planks", leaves = "Leaves", plant = "Plants",
    flower = "Flowers", sapling = "Saplings", dirt = "Dirt", soil = "Soil", sand = "Sand", falling = "Falls", liquid = "Liquid",
    flammable = "Burns", unbreakable = "Unbreakable", hot = "Hot",
}) do groups.register(name, { title = title }) end

print("[Craft & Ruin] block_props: hardness, tools and groups set on " .. count .. " blocks, " .. renamed .. " renamed")
