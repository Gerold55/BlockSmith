-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- The Rift: a fractured dimension of floating islands, waterfalls and forgotten ruins (Craft & Ruin).
--
-- WHAT IS HERE
--   blocks   rift:riftstone, rift:riftstone_mossy, rift:riftstone_bricks   the dense stone of the frame (and of the islands' undersides)
--            rift:keystone / rift:keystone_lit                              the Ancient Keystone: goes in the frame's top row, glows once the portal is awake
--            rift:pedestal                                                  Runed Pedestal, decoration that holds a crystal
--            rift:cluster                                                   Rift Crystal Cluster: mine it for Rift Crystals (found on pedestals and on the islands)
--            rift:portal                                                    the portal itself (you never place it)
--   items    rift:rift_crystal, rift:rift_core                              the core is crafted from crystals + Copperflow parts + a rare material
--   dimension  "rift:rift"                                                  floating islands over a purple void, same x/z as where you came from
--   portal   "rift:portal"                                                  a 7x7 frame (5x5 inside), standing either way, with a Keystone in it; use a Rift Core on it
--   structures  rift:ruined_portal, rift:overgrown_portal, rift:dormant_portal   found in the overworld
--   command  /rift                                                          gives you one of everything (creative testing)
-- Everything is a setting at the top of this file (RIFT = {...}) or a function you can replace from another mod. Guide: docs/guides/rift.md
local modPath = g_CurrentModPath or "."

RIFT = RIFT or {}
local R = RIFT
R.cell = R.cell or 72                 -- an island's square: at most one island each
R.cloud_sea = (R.cloud_sea == true)   -- an optional carpet of cloud far below the islands (off: the sky's own dark abyss shows instead)
R.fall_len = R.fall_len or 400        -- waterfalls pour this far (the default: all the way down into the void)
R.fall_floor = R.fall_floor or 3      -- ... and end here, where the world ends, in a last bit of froth and spray
R.cloud_y = R.cloud_y or 8           -- the sea of cloud under the islands
R.moon_size = R.moon_size or 2.6
R.mob_chance = R.mob_chance or 0.25     -- the chance that a mob standing in a portal goes through (rolled again every R.mob_reroll seconds)
R.mob_reroll = R.mob_reroll or 20
R.mob_block = R.mob_block or {}         -- entity names that never go through, e.g. R.mob_block["creatures:villager"] = true
R.island_chance = R.island_chance or 0.85
R.min_y, R.max_y = R.min_y or 64, R.max_y or 170     -- how high islands float
R.void_y = R.void_y or -24            -- fall below this and you are carried back up
R.portal_delay = R.portal_delay or 3  -- seconds standing in the portal
R.ruin_structures = (R.ruin_structures ~= false)

-- ---- shapes -------------------------------------------------------------------------------------------------------------------
local function box(from, to, faces) return { from = from, to = to, faces = faces } end
local function all(tex) local f = {}; for _, s in ipairs({ "north", "east", "south", "west", "up", "down" }) do f[s] = { texture = tex } end return f end
local function tops(top, side) return { north = { texture = side }, east = { texture = side }, south = { texture = side }, west = { texture = side }, up = { texture = top }, down = { texture = side } } end
local function model(id, textures, elements) engine.register_model(id, { textures = textures, elements = elements }) end

model("rift_pedestal", { top = "rift_pedestal_top", side = "rift_pedestal_side" }, {
    box({ 1, 0, 1 }, { 15, 3, 15 }, tops("#top", "#side")),            -- a wide foot
    box({ 3, 3, 3 }, { 13, 12, 13 }, tops("#top", "#side")),           -- the column
    box({ 1, 12, 1 }, { 15, 16, 15 }, tops("#top", "#side")) })        -- a cap with the glowing rune on top
model("rift_cluster", { ["0"] = "rift_cluster", g = "rift_crystal" }, {
    box({ 6, 0, 6 }, { 10, 11, 10 }, all("#g")), box({ 3, 0, 8 }, { 6.5, 7, 11.5 }, all("#g")), box({ 9.5, 0, 3 }, { 13, 8, 6.5 }, all("#g")) })

-- ---- blocks -------------------------------------------------------------------------------------------------------------------
local function block(name, texture, props)
    props = props or {}
    props.hardness = props.hardness or 2.0
    props.tool, props.needs_tool, props.harvest_level = props.tool or "pickaxe", true, props.harvest_level or 1
    if props.behavior == nil then props.behavior = "solid" end
    props.walkable = (props.walkable ~= false)
    engine.register_block("rift:" .. name, 1, 1, 1, texture, nil, props)
end
block("riftstone", "rift_riftstone.png", { description = "Riftstone", groups = { stone = 1, riftstone = 1 } })
block("riftstone_mossy", "rift_riftstone_mossy.png", { description = "Mossy Riftstone", groups = { stone = 1, riftstone = 1 }, drops = "rift:riftstone_mossy" })
block("riftstone_bricks", "rift_riftstone_bricks.png", { description = "Riftstone Bricks", groups = { stone = 1, riftstone = 1 } })
block("keystone", "rift_keystone.png", { description = "Ancient Keystone", hardness = 3.0, groups = { riftstone = 1 }, light = 3, light_color = { 0.35, 0.5, 1 } })
block("keystone_lit", "rift_keystone_lit.png", { description = "Ancient Keystone (awake)", hardness = 3.0, groups = { riftstone = 1 },
    light = 9, light_color = { 0.55, 0.45, 1 }, drops = "rift:keystone", pick = "rift:keystone", in_creative = false })
block("pedestal", "rift_pedestal_side.png", { description = "Runed Pedestal", model = "rift_pedestal", light = 4, light_color = { 0.6, 0.35, 1 } })
block("cluster", "rift_cluster.png", { description = "Rift Crystal Cluster", model = "rift_cluster", hardness = 1.5, light = 11, light_color = { 0.6, 0.35, 1 },
    transparent = true, drops = "rift:rift_crystal" })
-- The portal's picture is a strip of 8 frames, the charging one 6: the engine plays them (animation = { frame_time }).
-- The opening is a thin glass-like sheet in the middle of the block (2/16 thick), not a full cube: pattern "sheet", along x
-- (meta 0) or along z (meta 4). The engine draws the animated strip on both faces.
local function portal_block(name, desc, tex, light, color, frame_time)
    engine.register_block(name, 1, 1, 1, tex, nil, { description = desc, transparent = true, walkable = false, hardness = -1,
        light = light, light_color = color, in_creative = false, behavior = "solid", animation = { frame_time = frame_time },
        pattern = "sheet", selection_box = { 0, 0, 0.4375, 1, 1, 0.5625 } })
end
portal_block("rift:portal", "Rift Portal", "rift_portal.png", 11, { 0.55, 0.35, 1 }, 0.12)
-- Between dormant and active: the frame is waking, the opening crackles. It is not a portal yet: nothing travels through it.
portal_block("rift:portal_charging", "Rift Portal (waking)", "rift_portal_charging.png", 7, { 0.5, 0.3, 0.95 }, 0.08)
-- The sea of cloud under the islands: soft, see-through, you fall through it
engine.register_block("rift:cloud", 1, 1, 1, "rift_cloud.png", nil, { description = "Rift Cloud", transparent = true, walkable = false, hardness = 0.2,
    light = 10, light_color = { 0.85, 0.7, 1 }, behavior = "solid", animation = { frame_time = 0.5 } })

-- (Old worlds only: waterfalls used to be these blocks. New ones are falling Rift water - see "fall" in the mapgen. Kept so saved worlds still load.)
engine.register_block("rift:waterfall", 1, 1, 1, "rift_waterfall.png", nil, { description = "Rift Waterfall", transparent = true, selectable = false, walkable = false, hardness = -1,
    light = 2, in_creative = false, behavior = "solid", animation = { frame_time = 0.07 } })
-- Rift water: its own fluid (the mesher tints a block, not a dimension), violet-teal like the waterfalls. Flows and swims like water; lava turns it to stone like water.
local rw_args = { 0.62, 0.5, 1.0 }
engine.register_block("rift:water", rw_args[1], rw_args[2], rw_args[3], { top = "ws_water_source_animated.png", bottom = "ws_water_source_animated.png", sides = "ws_water_source_animated.png" }, nil,
    { description = "Rift Water", groups = { liquid = 1, water = 1 }, transparent = true, walkable = false, selectable = false, behavior = "liquid", tint = false })
engine.register_block("rift:flowing_water", rw_args[1], rw_args[2], rw_args[3], { top = "ws_water_flowing_animated.png", bottom = "ws_water_flowing_animated.png", sides = "ws_water_flowing_animated.png" }, nil,
    { description = "Flowing Rift Water", groups = { liquid = 1, water = 1 }, transparent = true, walkable = false, selectable = false, behavior = "liquid", tint = false, in_creative = false })
if engine.register_fluid then
    engine.register_fluid{ name = "rift:water", source = "rift:water", flowing = "rift:flowing_water", spread = 7, tick = 0.25, slope_distance = 4, infinite = true, swimmable = true, swim_speed = 2.2 }
    if engine.register_fluid_reaction then
        engine.register_fluid_reaction{ fluid = "lava", touching = "rift:water", source_becomes = "obsidian", flowing_becomes = "cobblestone" }
    end
end
engine.register_block("rift:mist", 1, 1, 1, "rift_mist.png", nil, { description = "Rift Mist", transparent = true, selectable = false, walkable = false, hardness = -1,
    light = 3, light_color = { 0.8, 0.8, 1 }, in_creative = false, behavior = "solid", animation = { frame_time = 0.4 } })
engine.register_block("rift:foam", 1, 1, 1, "rift_foam.png", nil, { description = "Rift Foam", transparent = true, selectable = false, walkable = false, hardness = -1,
    light = 6, light_color = { 0.85, 0.9, 1 }, in_creative = false, behavior = "solid", animation = { frame_time = 0.3 } })
-- A thin, bright column like a Minecraft beacon's (3 pixels wide, centred), not a full-width block of haze
model("rift_beam", { ["0"] = "rift_beam_thin" }, { box({ 6.5, 0, 6.5 }, { 9.5, 16, 9.5 }, all("#0")) })
engine.register_block("rift:beam", 1, 1, 1, "rift_beam_thin.png", nil, { description = "Rift Beacon Beam", model = "rift_beam", transparent = true, selectable = false, walkable = false, hardness = -1,
    light = 15, light_color = { 0.75, 0.5, 1 }, in_creative = false, behavior = "solid" })
-- The Rift's own living materials (so no grass, oak or sand shows up in the dimension): moss that glows, dark soil, Void Timber, glow-leaves, roots.
model("rift_root", { ["0"] = "rift_root" }, { box({ 0, 0, 8 }, { 16, 16, 8 }, all("#0")), box({ 8, 0, 0 }, { 8, 16, 16 }, all("#0")) })
model("rift_post", { ["0"] = "rift_timber" }, { box({ 6, 0, 6 }, { 10, 16, 10 }, all("#0")) })
model("rift_rail", { ["0"] = "rift_timber_planks" }, { box({ 6.5, 0, 6.5 }, { 9.5, 9, 9.5 }, all("#0")) })
block("moss", "rift_moss.png", { description = "Luminescent Moss", hardness = 1.0, light = 6, light_color = { 0.35, 0.95, 0.8 }, groups = { riftstone = 1 } })
block("soil", "rift_soil.png", { description = "Rift Soil", hardness = 0.8 })
block("timber", "rift_timber.png", { description = "Void Timber", hardness = 2.0, groups = { wood = 1 } })
block("timber_planks", "rift_timber_planks.png", { description = "Void Timber Planks", hardness = 1.5, groups = { wood = 1 } })
block("glowleaf", "rift_glowleaf.png", { description = "Glow-leaves", hardness = 0.3, light = 6, light_color = { 0.4, 0.9, 0.85 }, transparent = true })
block("sailcloth", "rift_sailcloth.png", { description = "Tattered Sailcloth", hardness = 0.3, transparent = true, walkable = false, groups = { cloth = 1 } })
block("root", "rift_root.png", { description = "Hanging Root", hardness = 0.2, model = "rift_root", transparent = true, walkable = false })
block("post", "rift_timber.png", { description = "Void Timber Post", model = "rift_post", hardness = 1.5, transparent = true })
block("rail", "rift_timber_planks.png", { description = "Void Timber Rail", model = "rift_rail", hardness = 1.0, transparent = true })
-- Rift Crystal Ore: a rare vein deep in the OVERWORLD's stone (below), so you can get Rift Crystals, Riftstone and the first Rift Core without having been in the Rift yet.
block("crystal_ore", "rift_crystal_ore.png", { description = "Rift Crystal Ore", hardness = 3.0, harvest_level = 2, groups = { stone = 1 }, drops = "rift:rift_crystal", light = 6, light_color = { 0.6, 0.35, 1 } })
-- The Hollow Abyss's own blocks: crystals warmed by the lava (they give off a pink-orange light), raw crystal, mushrooms, vents, a lantern.
model("rift_cluster_hot", { ["0"] = "rift_cluster_hot", g = "rift_crystal_hot" }, {
    box({ 6, 0, 6 }, { 10, 11, 10 }, all("#g")), box({ 3, 0, 8 }, { 6.5, 7, 11.5 }, all("#g")), box({ 9.5, 0, 3 }, { 13, 8, 6.5 }, all("#g")) })
model("rift_cross", { ["0"] = "rift_spore" }, { box({ 0, 0, 8 }, { 16, 16, 8 }, all("#0")), box({ 8, 0, 0 }, { 8, 16, 16 }, all("#0")) })
model("rift_lantern_m", { ["0"] = "rift_lantern" }, { box({ 0, 0, 8 }, { 16, 16, 8 }, all("#0")), box({ 8, 0, 0 }, { 8, 16, 16 }, all("#0")) })
block("cluster_hot", "rift_cluster_hot.png", { description = "Lava-lit Rift Crystal Cluster", model = "rift_cluster_hot", hardness = 1.5, light = 12,
    light_color = { 1.0, 0.5, 0.78 }, transparent = true, drops = "rift:rift_crystal" })
block("crystal_ore_hot", "rift_crystal_ore_hot.png", { description = "Lava-lit Rift Crystal Ore", hardness = 3.0, harvest_level = 2, groups = { stone = 1 },
    drops = "rift:rift_crystal", light = 9, light_color = { 1.0, 0.5, 0.75 } })
block("geode", "rift_geode.png", { description = "Raw Rift Crystal", hardness = 2.5, light = 10, light_color = { 0.65, 0.35, 1 }, drops = "rift:rift_crystal" })
engine.register_block("rift:mushroom_stem", 1, 1, 1, "rift_mushroom_stem.png", nil, { description = "Spore Mushroom Stem", hardness = 0.4, behavior = "solid", walkable = true })
engine.register_block("rift:mushroom_cap", 1, 1, 1, "rift_mushroom_cap.png", nil, { description = "Glowing Mushroom Cap", hardness = 0.4, behavior = "solid", walkable = true,
    light = 9, light_color = { 0.7, 0.4, 1 } })
engine.register_block("rift:spore", 1, 1, 1, "rift_spore.png", nil, { description = "Glow-spore Mushrooms", hardness = 0.1, behavior = "solid", walkable = false, transparent = true,
    model = "rift_cross", light = 7, light_color = { 0.7, 0.4, 1 } })
engine.register_block("rift:lantern", 1, 1, 1, "rift_lantern.png", nil, { description = "Rift Lantern", hardness = 0.5, behavior = "solid", walkable = false, transparent = true,
    model = "rift_lantern_m", light = 14, light_color = { 1.0, 0.75, 0.45 } })
block("vent", "rift_vent.png", { description = "Steam Vent Basalt", hardness = 2.5, light = 8, light_color = { 1.0, 0.55, 0.2 } })
block("glowrock", "rift_glowrock.png", { description = "Glowing Riftstone", light = 10, light_color = { 0.62, 0.38, 1 }, hardness = 1.5 })

-- Castle chests: loot markers turn into chests (filled from these tables) the first time a player is near.
R.castle_loot = R.castle_loot ~= false
local loot_ok, loot = pcall(require, "loot")
local st_ok, structures_lib = pcall(require, "structures")
-- Craft & Ruin has no storage screen yet, so the castles' chest is a loot cache: right-click and it bursts open, the contents pop out as items.
-- (it is a real container block, so a game with a chest screen can override on_open or set structures.loot_container to its own chest)
local cont_ok, containers = pcall(require, "containers")
if cont_ok and containers and containers.register then
    containers.register("rift:chest", { description = "Rift Chest", texture = { top = "rift_chest_top.png", sides = "rift_chest_side.png" },
        lists = { main = 27 }, light = 3, hardness = 3,
        on_open = function(x, y, z, block, player)
            local c = containers.at(x, y, z)
            local list = c:contents("main")
            if #list == 0 then return false end
            for _, st in ipairs(list) do
                if engine.drop_item then engine.drop_item(st.item, st.count, x + 0.5, y + 1.0, z + 0.5, (math.random() - 0.5) * 2, 3, (math.random() - 0.5) * 2) end
            end
            c:clear()
            if particles and particles.spawn then particles.spawn("rift:burst", { pos = { x + 0.5, y + 1, z + 0.5 }, amount = 10 }) end
            return true
        end })
    if containers.install then containers.install() end
    if st_ok and structures_lib and structures_lib.loot_container == "chest" and (engine.get_block_id("chest") or 0) == 0 then structures_lib.loot_container = "rift:chest" end
end
local MARK = {}
if st_ok and structures_lib and structures_lib._marker_name then
    for _, k in ipairs({ "castle", "tower", "abyss" }) do MARK[k] = structures_lib._marker_name("loot:rift:chests/" .. k) end
end
if loot_ok and loot and loot.register then
    loot.register("rift:chests/castle", { pools = {
        { rolls = { 3, 5 }, entries = {
            { item = "rift:rift_crystal", count = { 2, 5 }, weight = 12 }, { item = "bread", count = { 2, 5 }, weight = 10 },
            { item = "arrow", count = { 6, 16 }, weight = 8 }, { item = "bone", count = { 2, 6 }, weight = 9 }, { item = "ore_gold", count = { 1, 3 }, weight = 6 },
            { item = "ore_diamond", count = { 1, 2 }, weight = 2 }, { item = "rift:riftstone_bricks", count = { 4, 12 }, weight = 6 }, { empty = true, weight = 4 } } },
        { chance = 0.35, rolls = 1, entries = { { item = "rift:rift_core", weight = 1 } } } } })
    loot.register("rift:chests/abyss", { pools = {           -- the Hollow Abyss's sunken bastion: crystals first of all
        { rolls = { 3, 6 }, entries = {
            { item = "rift:rift_crystal", count = { 3, 7 }, weight = 14 }, { item = "obsidian", count = { 2, 6 }, weight = 8 },
            { item = "bone", count = { 1, 4 }, weight = 6 }, { item = "ore_gold", count = { 1, 4 }, weight = 7 },
            { item = "ore_diamond", count = { 1, 2 }, weight = 3 }, { item = "arrow", count = { 6, 14 }, weight = 5 }, { empty = true, weight = 3 } } },
        { chance = 0.25, rolls = 1, entries = { { item = "rift:rift_core", weight = 1 } } } } })
    loot.register("rift:chests/tower", { pools = {
        { rolls = { 1, 3 }, entries = {
            { item = "rift:rift_crystal", count = { 1, 3 }, weight = 10 }, { item = "arrow", count = { 4, 10 }, weight = 8 }, { item = "bone", count = { 1, 4 }, weight = 8 },
            { item = "bread", count = { 1, 3 }, weight = 8 }, { item = "ore_gold", weight = 3 }, { empty = true, weight = 5 } } } } })
end

local function item(name, desc, tex, extra)
    local o = { hardness = 0.0, description = desc, transparent = true, walkable = false, inventory_image = tex }
    for k, v in pairs(extra or {}) do o[k] = v end
    engine.register_block("rift:" .. name, 1, 1, 1, "textures/" .. tex, nil, o)
end
item("rift_crystal", "Rift Crystal", "rift_crystal.png", { groups = { rift_crystal = 1 } })
item("rift_core", "Rift Core", "rift_core.png", { groups = { rift_core = 1 }, glint = true })

-- ---- the dimension ------------------------------------------------------------------------------------------------------------
-- A value from three integers that is the same everywhere and on every thread (Lua 5.4 integer maths).
local function H(a, b, s)
    local n = (a * 73856093) ~ (b * 19349663) ~ (s * 83492791)
    n = (n ~ (n >> 13)) * 1274126177
    n = n ~ (n >> 16)
    return (n & 0xffffff) / 16777216
end
local function smooth(t) return t * t * (3 - 2 * t) end
local function vnoise(x, z, s)              -- smooth value noise, 0..1
    local x0, z0 = math.floor(x), math.floor(z)
    local fx, fz = smooth(x - x0), smooth(z - z0)
    local a, b, c, d = H(x0, z0, s), H(x0 + 1, z0, s), H(x0, z0 + 1, s), H(x0 + 1, z0 + 1, s)
    return (a + (b - a) * fx) + ((c + (d - c) * fx) - (a + (b - a) * fx)) * fz
end

-- Each island has a biome: its ground, trees and ruins follow it, like a piece of an older world that broke off.
R.biome_names = { "lush", "lush", "lush", "birch", "jungle", "snow", "desert", "badlands", "crystal", "crystal", "citadel", "void" }

-- ---- the islands: five sizes, each on its own grid --------------------------------------------------------------------------------
-- Every layer is a grid of cells; a cell holds at most one island of that layer, kept inside its cell, so islands of one size never
-- overlap. Different sizes overlap freely in the plan view (the archipelago is layered in height): where a smaller island would
-- pierce a bigger one it is lifted above it or slid under its belly. Everything about an island is a pure function of its layer and
-- cell, so a chunk can ask about the islands round it. Change a layer's numbers (R.layers) to get a sparser or denser sky.
--   cell      the grid's size in blocks          chance   share of cells that hold an island
--   r0, r1    the radius range (blocks)          y0, y1   how high the top may float
--   bridge    the longest gap a rope bridge may cross to the next island (nil = no bridges)
R.layers = R.layers or {
    { name = "giant",  cell = 256, chance = 0.85, r0 = 44,  r1 = 62,  y0 = 92, y1 = 128, seed = 200, bridge = 100 },
    { name = "large",  cell = 128, chance = 0.88, r0 = 22,  r1 = 34,  y0 = 78, y1 = 150, seed = 300, bridge = 70 },
    { name = "medium", cell = 64,  chance = 0.88, r0 = 10,  r1 = 19,  y0 = 64, y1 = 170, seed = 400, bridge = 34 },
    { name = "small",  cell = 32,  chance = 0.82, r0 = 4.5, r1 = 9,   y0 = 60, y1 = 176, seed = 500 },
    { name = "tiny",   cell = 16,  chance = 0.70, r0 = 2,   r1 = 4,   y0 = 56, y1 = 182, seed = 600 },
}
R.castle_chance = R.castle_chance or 0.5    -- the share of giant and large islands that carry a ruined castle
local SPAWN = { ox = 0, oz = 0, R = 15, top = 80, T = 9, spawn = true, a = 1, cr = 1, sr = 0, reach = 24, falls = {}, relics = {}, hill = 0, name = "spawn" }
R.spawn_island = SPAWN

local raw_cache, fin_cache, cache_n = {}, {}, 0
local function layer_hash(L, cx, cz, k) return H(cx, cz, L.seed + k) end

-- the island of a cell, before it is moved clear of the bigger ones
local function raw_island(li, cx, cz)
    local key = li * 1000003 + cx * 2003 + cz * 7 + (cx * cz) % 97
    local ckey = li .. ":" .. cx .. ":" .. cz
    local hit = raw_cache[ckey]
    if hit ~= nil then return hit or nil end
    local L = R.layers[li]
    local function h(k) return layer_hash(L, cx, cz, k) end
    local I
    if h(1) <= L.chance then
        I = { layer = li, lname = L.name, cx = cx, cz = cz, key = ckey }
        local big = li <= 2
        I.R = math.min(L.r0 + h(4) * (L.r1 - L.r0), (L.cell / 2 - 4) / 1.3)
        I.castle = big and h(14) < R.castle_chance
        -- an elongated shape: stretched along I.rot, kept inside the cell
        local asp = (I.R >= 8 and not I.castle) and (1 + h(30) * 0.9) or 1
        local a = math.sqrt(asp)
        a = math.min(a, math.max(1, (L.cell / 2 - 4) / (I.R * 1.3)))
        I.a = a
        I.rot = h(31) * math.pi
        I.cr, I.sr = math.cos(I.rot), math.sin(I.rot)
        I.reach = I.R * 1.3 * a + 3
        I.biome = I.castle and (h(17) < 0.6 and "citadel" or "lush") or R.biome_names[1 + math.floor(h(17) * #R.biome_names)]
        local room = math.max(0, L.cell - 2 * I.reach)
        I.ox = cx * L.cell + L.cell // 2 + math.floor((h(2) - 0.5) * room)
        I.oz = cz * L.cell + L.cell // 2 + math.floor((h(3) - 0.5) * room)
        I.top = L.y0 + math.floor(h(5) * (L.y1 - L.y0)) + (I.castle and 8 or 0)
        I.T = math.min(4 + I.R * (0.5 + h(6) * 0.9), I.top - 6)
        I.pool = (I.castle or h(7) > 0.45) and I.R > 9
        I.gate = h(15) * math.pi * 2
        I.fall = h(8) * math.pi * 2
        I.falls = {}
        if I.pool then
            local n = li == 1 and 3 or (li == 2 and 2 or 1)
            for k = 0, n - 1 do I.falls[#I.falls + 1] = I.fall + k * (2 * math.pi / n) + (h(40 + k) - 0.5) * 0.6 end
        end
        I.ruin = (not I.castle) and I.R > 7 and h(9) > 0.45
        I.crystals = h(13) > 0.4
        -- hills: the ground rolls by up to this many blocks (flat round a lake and under a castle)
        I.hill = I.R >= 10 and I.R * (I.castle and 0.10 or 0.17) or (I.R >= 5 and 1.5 or 0)
        -- relics of an older world, spread over the island: a ruined house, well, road, archway, tower or shrine
        I.relics = {}
        if I.R >= 6.5 and not I.castle then
            local n = li == 1 and 4 or (li == 2 and 2 or 1)
            local kinds = { "cabin", "well", "road", "arch", "tower", "shrine", "cabin", "tower" }
            for k = 1, n do
                if h(50 + k) < (n == 1 and 0.6 or 0.9) then
                    local ang, rad = h(60 + k) * math.pi * 2, I.R * (0.35 + h(70 + k) * 0.3)
                    I.relics[#I.relics + 1] = { kind = kinds[1 + math.floor(h(80 + k) * #kinds)], rx = math.floor(math.cos(ang) * rad), rz = math.floor(math.sin(ang) * rad) }
                end
            end
        end
    end
    raw_cache[ckey] = I or false
    return I
end

-- the island of a cell, moved clear of the bigger layers (or nil)
local function island_of(li, cx, cz)
    local ckey = li .. ":" .. cx .. ":" .. cz
    local hit = fin_cache[ckey]
    if hit ~= nil then return hit or nil end
    cache_n = cache_n + 1
    if cache_n > 30000 then raw_cache, fin_cache, cache_n = {}, {}, 0 end
    local I0 = raw_island(li, cx, cz)
    local I
    if I0 then
        I = {}; for k, v in pairs(I0) do I[k] = v end
        -- keep the spawn island's neighbourhood clear (the beacon, the portal)
        if math.sqrt(I.ox * I.ox + I.oz * I.oz) < I.reach * 0.85 + 26 then I = nil end
    end
    if I then
        local height = I.castle and 44 or (I.R >= 8 and 22 or 12)
        for lj = 1, li - 1 do                                       -- every bigger layer
            local LJ = R.layers[lj]
            for bx = math.floor((I.ox - LJ.cell) / LJ.cell), math.floor((I.ox + LJ.cell) / LJ.cell) do
                for bz = math.floor((I.oz - LJ.cell) / LJ.cell), math.floor((I.oz + LJ.cell) / LJ.cell) do
                    local B = raw_island(lj, bx, bz)
                    if B then
                        local dist = math.sqrt((B.ox - I.ox) ^ 2 + (B.oz - I.oz) ^ 2)
                        if dist < B.reach * 0.92 + I.reach * 0.92 then
                            local btop = B.top + (B.castle and 44 or 24) + B.hill
                            local bbot = B.top - B.T - 3
                            if I.top + height >= bbot and I.top - I.T <= btop then
                                local below = bbot - height - 2
                                if below - I.T >= 16 and H(cx, cz, I.layer + 900) < 0.5 then I.top = math.floor(below)
                                else I.top = math.floor(btop + 6 + math.floor(I.T * 0.6)) end
                            end
                        end
                    end
                end
            end
        end
        if I.top > 226 then I = nil end
    end
    fin_cache[ckey] = I or false
    return I
end
R.island_of = island_of          -- (for tools and tests: R.island_of(layer, cx, cz) = the island of a cell, layer 1 = giant ... 5 = tiny)

-- every island whose reach touches the square x0..x1 / z0..z1 (a margin covers the waterfalls and the mist round their feet)
local function islands_near(x0, z0, x1, z1)
    local out = {}
    if x1 >= -SPAWN.reach and x0 <= SPAWN.reach and z1 >= -SPAWN.reach and z0 <= SPAWN.reach + 12 then out[1] = SPAWN end
    for li, L in ipairs(R.layers) do
        for cx = math.floor((x0 - 14) / L.cell), math.floor((x1 + 14) / L.cell) do
            for cz = math.floor((z0 - 14) / L.cell), math.floor((z1 + 14) / L.cell) do
                local I = island_of(li, cx, cz)
                if I and I.ox + I.reach + 12 >= x0 and I.ox - I.reach - 12 <= x1 and I.oz + I.reach + 12 >= z0 and I.oz - I.reach - 12 <= z1 then out[#out + 1] = I end
            end
        end
    end
    return out
end

-- Rope bridges between neighbouring islands of the same big layer: from rim to rim, three planks wide, sagging in the middle.
local function bridges_near(x0, z0, x1, z1)
    local out = {}
    for li, L in ipairs(R.layers) do
        if L.bridge then
            for cx = math.floor(x0 / L.cell) - 1, math.floor(x1 / L.cell) + 1 do
                for cz = math.floor(z0 / L.cell) - 1, math.floor(z1 / L.cell) + 1 do
                    local A = island_of(li, cx, cz)
                    if A then
                        for _, nb in ipairs({ { 1, 0 }, { 0, 1 } }) do
                            local B = island_of(li, cx + nb[1], cz + nb[2])
                            if B then
                                local ddx, ddz = B.ox - A.ox, B.oz - A.oz
                                local dist = math.sqrt(ddx * ddx + ddz * ddz)
                                local gap = dist - (A.R + B.R) * 1.1
                                if gap > 3 and gap < L.bridge and math.abs(A.top - B.top) <= 24 and H(cx, cz, L.seed + 90 + nb[1]) < 0.75 then
                                    local ux, uz = ddx / dist, ddz / dist
                                    local sx0, sz0 = A.ox + ux * A.R * 0.9, A.oz + uz * A.R * 0.9
                                    local sx1, sz1 = B.ox - ux * B.R * 0.9, B.oz - uz * B.R * 0.9
                                    local len = math.sqrt((sx1 - sx0) ^ 2 + (sz1 - sz0) ^ 2)
                                    if math.max(sx0, sx1) >= x0 - 3 and math.min(sx0, sx1) <= x1 + 3 and math.max(sz0, sz1) >= z0 - 3 and math.min(sz0, sz1) <= z1 + 3 then
                                        out[#out + 1] = { x0 = sx0, z0 = sz0, ux = ux, uz = uz, len = len, y0 = A.top + 1, y1 = B.top + 1, sag = math.min(5, len * 0.05) }
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end
    end
    return out
end

-- A castle's stonework at one column: the height of the wall there (0 = none), whether it is a paved floor, and whether it has windows.
-- Walls on a ring, four square towers on the ring, a keep in the middle; all of it broken by noise, with a gate in the ring.
local function castle_at(I, dx, dz, wx, wz)
    local d = math.sqrt(dx * dx + dz * dz)
    local rw = I.R * 0.66
    local h, floor_, windows = 0, false, false
    local function broken(base, sc, s2) return base - math.floor(vnoise(wx * sc, wz * sc, s2) * (base * 0.8)) end
    if math.abs(d - rw) < 1.5 then
        local ang = math.atan(dz, dx)
        local gate = math.abs(((ang - I.gate + math.pi) % (2 * math.pi)) - math.pi) < 0.1
        if not gate then h = broken(7, 0.35, 71); if H(wx, wz, 72) > 0.9 then h = h - 3 end end
    end
    for k = 0, 3 do
        local a = I.gate + 0.7854 + k * 1.5708
        local ox, oz = dx - math.floor(math.cos(a) * rw + 0.5), dz - math.floor(math.sin(a) * rw + 0.5)
        local m = math.max(math.abs(ox), math.abs(oz))
        if m <= 3 then
            if m == 3 then h = math.max(0, broken(14 + math.floor(H(I.cx, I.cz, 20 + k) * 8), 0.45, 74)); windows = true
            else h = 0; floor_ = true end
        end
    end
    local m = math.max(math.abs(dx), math.abs(dz))
    if m <= 7 then
        if m == 7 then
            h = broken(12 + math.floor(H(I.cx, I.cz, 30) * 6), 0.3, 75); windows = true
            if dz == 7 and math.abs(dx) <= 1 then h = 0 end                       -- a doorway
        elseif m < 7 then floor_ = true; h = 0
            if (math.abs(dx) == 3 and math.abs(dz) == 3) then h = broken(9, 0.5, 77) end    -- four broken pillars inside
        end
    end
    local chest
    if floor_ and h == 0 then
        if dx == 0 and dz == 0 then chest = "castle" end
        for k = 0, 3 do
            local a = I.gate + 0.7854 + k * 1.5708
            if dx == math.floor(math.cos(a) * rw + 0.5) and dz == math.floor(math.sin(a) * rw + 0.5) then chest = "tower" end
        end
    end
    return h, floor_, windows, chest
end

R.islands_near, R.bridges_near = islands_near, bridges_near      -- (for tools and tests)
local ids
local function load_ids()
    if ids then return ids end
    local function id(n) return engine.get_block_id(n) end
    ids = { grass = id("grass"), dirt = id("dirt"), stone = id("stone"), water = id("rift:water") or id("water"), log = id("log_oak"), leaves = id("leaves_oak"),
        rs = id("rift:riftstone"), rm = id("rift:riftstone_mossy"), rb = id("rift:riftstone_bricks"), key = id("rift:keystone"),
        cluster = id("rift:cluster"), ped = id("rift:pedestal"), cloud = id("rift:cloud"), wfall = id("rift:waterfall"), fwater = id("rift:flowing_water"), foam = id("rift:foam"), beam = id("rift:beam"), mist = id("rift:mist"),
        glow = id("rift:glowrock"), moss = id("rift:moss"), soil = id("rift:soil"), timber = id("rift:timber"), tplank = id("rift:timber_planks"), gleaf = id("rift:glowleaf"), root = id("rift:root"), post = id("rift:post"), rail = id("rift:rail"), sail = id("rift:sailcloth"), mk_castle = MARK.castle and id(MARK.castle), mk_tower = MARK.tower and id(MARK.tower), mk_abyss = MARK.abyss and id(MARK.abyss) }
    -- Everything in the Rift is built from Rift materials; nothing from the overworld (no grass, oak, cobble, sand, snow).
    local function tree(lo, hi) return { log = ids.timber, leaves = ids.gleaf, lo = lo, hi = hi } end
    ids.wall, ids.wall2, ids.plank = ids.rb, ids.rm, ids.tplank
    ids.path, ids.torch, ids.log, ids.leaves = ids.rs, id("torch"), ids.timber, ids.gleaf
    ids.bio = {
        lush     = { top = ids.moss, sub = ids.soil, tree = tree(3, 5), tree_p = 0.012, crystals = 0.006 },
        snow     = { top = ids.rm, sub = ids.rs, tree = nil, tree_p = 0, crystals = 0.03 },            -- the pale crystal fields
        desert   = { top = ids.rs, sub = ids.rs, tree = nil, tree_p = 0, crystals = 0.02 },            -- bare riftstone
        jungle   = { top = ids.moss, sub = ids.soil, tree = tree(5, 8), tree_p = 0.02, crystals = 0.004 },
        birch    = { top = ids.moss, sub = ids.soil, tree = tree(4, 6), tree_p = 0.014 },
        crystal  = { top = ids.rm, sub = ids.rs, tree = nil, tree_p = 0, crystals = 0.04 },
        badlands = { top = ids.soil, sub = ids.rs, tree = nil, tree_p = 0, crystals = 0.02 },
        citadel  = { top = ids.rm, sub = ids.rs, tree = nil, tree_p = 0, crystals = 0.006, spires = true },     -- the Sunken Citadel: mossy stone, tall broken spires
        void     = { top = ids.rs, sub = ids.rs, tree = nil, tree_p = 0, crystals = 0.07 },   -- the Abyssal Void: barren dark stone, crystal shards
    }
    ids.fence = ids.post
    ids.ped_ok = ids.ped and ids.ped ~= 0
    return ids
end

-- ---- sky pirate ships ----------------------------------------------------------------------------------------------------------
-- Now and then (R.ship_chance per grid cell) an old wooden ship hangs in the sky between the islands, kept up by a crystal "sky engine"
-- under the keel: a hull of Void Timber with a pointed bow, a rail, a mast with a tattered sail, a broken stern cabin with a loot
-- chest and a lantern, and a crystal figurehead. Pure functions of (cell): every chunk draws its own part of the same ship.
R.ship_chance = R.ship_chance or 0.6
local ship_cache = {}
local function ship_for(ix, iz)
    local key = ix .. "," .. iz
    local c = ship_cache[key]
    if c ~= nil then return c or nil end
    local out = false
    if R.ship_chance > 0 and H(ix, iz, 300) < R.ship_chance then
        local sz = R.cell
        local L = 17 + math.floor(H(ix, iz, 301) * 8)
        local half = math.floor(L / 2)
        -- up to 10 tries at a spot in the open sky: clear of every island, above or below it (never through one)
        for try = 0, 9 do
            local cx = ix * sz + math.floor(H(ix, iz, 302 + try * 7) * sz)
            local cz = iz * sz + math.floor(H(ix, iz, 303 + try * 7) * sz)
            local cy = R.min_y + 14 + math.floor(H(ix, iz, 304 + try * 7) * (R.max_y - R.min_y - 24))
            local ok = true
            for _, I in ipairs(islands_near(cx - 24, cz - 24, cx + 24, cz + 24)) do
                local d = math.sqrt((I.ox - cx) ^ 2 + (I.oz - cz) ^ 2)
                local low, high = I.top - (I.T or 20) - 6, I.top + (I.hill or 0) + (I.castle and 44 or 24) + 6
                if d < (I.reach or I.R) * 0.95 + half + 4 and cy + 14 > low and cy - 3 < high then ok = false; break end
            end
            if ok then
                out = { L = L, half = half, ax = H(ix, iz, 306) > 0.5, flip = H(ix, iz, 307) > 0.5, cx = cx, cz = cz, cy = cy, key = key }
                break
            end
        end
    end
    ship_cache[key] = out
    return out or nil
end
-- the block of ship S at (rx along the keel, bow at +, ry up from the keel, rz across), or nil
local function ship_block(B, S, rx, ry, rz)
    local half = S.half
    local ar = math.abs(rz)
    local w = 3
    if rx > half - 5 then w = math.max(0, 3 - (rx - (half - 5))) end      -- the bow narrows to a point
    if rx < -half + 1 then w = 2 end                                       -- the stern is a little narrower
    local function hole(chance) return H(rx * 7 + S.cx, ry * 3 + S.cy, rz * 11 + S.cz) > 1 - chance end
    local ans
    if ry == 0 then
        if ar <= math.max(0, w - 2) and rx > -half + 1 then ans = B.tplank end
    elseif ry == 1 then
        if ar <= w - 1 then ans = B.tplank end
    elseif ry == 2 then
        if ar == w then ans = B.tplank elseif ar < w then ans = B.timber end        -- darker boards for the deck itself
        if hole(0.07) and ar < w then ans = nil end                         -- a plank or two gone from the deck
    elseif ry == 3 then
        if ar == w and w > 0 and not hole(0.18) then ans = B.tplank end
        if rx == half and w == 0 then ans = B.cluster end                  -- the figurehead: a crystal at the tip of the bow
    elseif ry == 4 then
        if ar == w and w > 1 and rx % 2 == 0 and rx > -half + 4 then ans = B.rail end
    end
    -- the stern cabin: four blocks long, broken open at the top
    if rx >= -half and rx <= -half + 4 and ry >= 3 and ry <= 6 then
        local wall = (rx == -half) or (ar == 2 and rx > -half and ry <= 5 and w >= 2) or (rx == -half + 4 and ar >= 1)
        if wall and not (rx == -half + 4 and ar == 0) and not hole(0.15) then ans = (ry == 6) and B.tplank or B.tplank end
        if ry == 6 and ar <= 2 and rx >= -half and rx <= -half + 3 and not hole(0.3) then ans = B.timber end    -- the roof, mostly there
        if ry == 3 and rx == -half + 2 and rz == 0 then ans = (B.mk_tower and B.mk_tower ~= 0) and B.mk_tower or B.glow end   -- the chest (a loot marker)
        if ry == 5 and rx == -half + 2 and rz == 0 then ans = B.glow end                                          -- a lantern from the roof
        if ry >= 3 and ry <= 5 and rx > -half and rx < -half + 4 and ar < 2 and not (ry == 3 and rx == -half + 2 and rz == 0) and ry ~= 5 then ans = nil end
    end
    -- mast, yard, sail and rigging
    if rx == 2 then
        if rz == 0 and ry >= 3 and ry <= 13 then ans = B.timber end
        if ry == 12 and ar <= 3 then ans = B.timber end                                                           -- the yard
        if ry == 13 and rz == 0 then ans = B.glow end                                                             -- masthead lantern
    end
    if rx == 3 and ry >= 6 and ry <= 11 and ar <= 3 and H(S.cz + rz, S.cy + ry, S.cx + 5) > 0.16 then ans = B.sail end   -- the sail, in tatters
    if rx == 2 and ar == 3 and ry >= 8 and ry <= 11 and H(rz, ry, S.cx) > 0.35 then ans = B.root end                -- ropes hanging from the yard
    -- below: the sky engine keeps it up (a crystal under the keel), a few roots and ropes dangle
    if ry == -1 and rx == 0 and rz == 0 then ans = B.cluster end
    if ry == -1 and rx ~= 0 and ar <= 0 and H(rx, S.cx, S.cz) > 0.82 and rx > -half + 1 and rx < half - 3 then ans = B.root end
    return ans
end

R.ship_for = ship_for   -- (for tools and tests)
local function generate_rift(chunk, cx, cz, seed)
    local B = load_ids()
    local sz = R.cell
    local gx0, gz0 = cx * 16, cz * 16
    local cell_x0, cell_z0 = math.floor(gx0 / sz), math.floor(gz0 / sz)
    local isl = islands_near(gx0, gz0, gx0 + 15, gz0 + 15)
    local bridges = bridges_near(gx0, gz0, gx0 + 15, gz0 + 15)
    local function put(x, y, z, b) if y >= 0 and y < 256 then chunk:set_block(x, y, z, b) end end
    -- A waterfall is Rift water itself: flowing water with the "falling" bit set (drawn full height, faces between cells hidden), not a separate see-through block
    local function fall(x, y, z) if y >= 0 and y < 256 then chunk:set_block_with_meta(x, y, z, B.fwater, 8) end end
    for x = 0, 15 do for z = 0, 15 do
        local wx, wz = gx0 + x, gz0 + z
        -- the sea of cloud, rolling a little
        -- billowing: broad swells plus round puffs on top (the square of the noise makes bumps with flat valleys between them)
        local pf = vnoise(wx * 0.07, wz * 0.07, 83)
        -- wide banks with clear gaps between them, instead of one carpet: thickness fades to nothing where the noise is low
        local bank = math.max(0, vnoise(wx * 0.018, wz * 0.018, 85) - 0.28) / 0.72
        local cthick = math.floor((2 + vnoise(wx * 0.025, wz * 0.025, 81) * 6 + pf * pf * 9 + vnoise(wx * 0.17, wz * 0.17, 82) * 2.5) * (bank ^ 0.6) + 0.5)
        local cloud_top = R.cloud_y + math.max(cthick, 3)           -- (the waterfalls always land at least this high)
        if R.cloud_sea and cthick >= 1 then for y = R.cloud_y, R.cloud_y + cthick do put(x, y, z, B.cloud) end end
        -- fog: a deep, uneven haze above the sea that thickens downwards, so the far islands fade into it
        for y = R.cloud_y + cthick + 1, R.cloud_sea and (R.cloud_y + cthick + 26) or 0 do
            local dens = vnoise(wx * 0.045 + y * 0.03, wz * 0.045 - y * 0.02, 86) * (1 - (y - R.cloud_y - cthick) / 28) * 1.25
            if dens > 0.55 and H(wx, wz + y * 13, 87) > 0.25 then put(x, y, z, B.mist) end
        end
        local wf_col, wf_I = false, nil
        for _, I in ipairs(isl) do
            local dx, dz = wx - I.ox, wz - I.oz
            local uu, vv = dx * I.cr + dz * I.sr, -dx * I.sr + dz * I.cr          -- along / across an elongated island
            local d = math.sqrt((uu / I.a) ^ 2 + (vv * I.a) ^ 2)
            local Re = I.R * (0.82 + 0.3 * vnoise(wx * 0.12, wz * 0.12, 21) + (I.R >= 10 and 0.3 * (vnoise(wx * 0.035, wz * 0.035, 27) - 0.5) or 0))
            if I.spawn then Re = I.R end
            if d <= Re then
                local f = d / Re
                local surf = I.top
                if not I.spawn then
                    local g = (I.pool or I.castle) and smooth(math.max(0, math.min(1, (f - 0.7) / 0.25))) or smooth(math.max(0, math.min(1, (f - 0.1) / 0.45)))
                    surf = I.top + math.floor((vnoise(wx * 0.045, wz * 0.045, 25) - 0.5) * 2 * I.hill * g + (vnoise(wx * 0.09, wz * 0.09, 22) * 3 - 1) * (I.hill > 0 and 1 or 0.6))
                end
                local depth = math.floor(I.T * (1 - f) ^ 1.3 * (0.8 + 0.4 * vnoise(wx * 0.08, wz * 0.08, 28))) + 2
                local pool = I.pool and f < 0.3
                -- the body: riftstone below, a skin of dirt, grass on top
                for y = math.floor(surf - depth), math.floor(surf - 3) do
                    put(x, y, z, (H(wx, wz * 7 + y, 31) > 0.82) and B.rm or B.rs)
                end
                local P = B.bio[I.biome or "lush"]
                put(x, surf - 2, z, P.sub); put(x, surf - 1, z, P.sub)
                -- the underside: glowing riftstone set in the rock, and hanging spikes of it, so the bottoms are lit
                local under = surf - depth
                if H(wx, wz, 120) > 0.88 then put(x, under, z, B.glow) end
                -- stalactites: long tapering spikes of riftstone, longer on the bigger islands, tipped with glowing crystal
                if f < 0.85 and H(wx, wz, 121) > (0.93 - 0.03 * math.min(1, I.R / 20)) then
                    local len = 2 + math.floor(H(wx, wz, 122) * (4 + I.R * 0.45) * (1.1 - f))
                    for k = 1, len do put(x, under - k, z, k == len and B.glow or B.rs) end
                end
                -- hanging roots dangling from the rim and underside
                if f > 0.45 and H(wx, wz, 123) > 0.86 then
                    local len = 2 + math.floor(H(wx, wz, 124) * 7)
                    for k = 1, len do put(x, under - k, z, B.root) end
                end
                if pool then
                    put(x, surf - 1, z, B.rs); put(x, surf, z, B.water)
                else
                    put(x, surf, z, P.top)
                    -- decoration: crystals, and the biome's trees (cactus, spruce, jungle giants...), only where they stay inside this chunk
                    local h = H(wx, wz, 41)
                    local cl = P.crystals or (I.crystals and 0.008 or 0)
                    if not I.spawn and h > 1 - cl and f < 0.8 then put(x, surf + 1, z, B.cluster)
                    elseif P.tree and not I.spawn and h < P.tree_p and f < 0.75 and x >= 3 and x <= 12 and z >= 3 and z <= 12 then
                        local T = P.tree
                        local th = T.lo + math.floor(H(wx, wz, 42) * (T.hi - T.lo + 1))
                        for t = 1, th do put(x, surf + t, z, T.log) end
                        if T.leaves then
                            local rad = th >= 5 and 2 or 2
                            for lx = -rad, rad do for lz = -rad, rad do for ly = th - 1, th + 1 do
                                if math.abs(lx) + math.abs(lz) + math.abs(ly - th) <= 3 and not (lx == 0 and lz == 0 and ly <= th) then put(x + lx, surf + ly, z + lz, T.leaves) end
                            end end end
                        end
                    elseif I.spawn and h < 0.012 and f < 0.75 and x >= 2 and x <= 13 and z >= 2 and z <= 13 then
                        local th = 3 + math.floor(H(wx, wz, 42) * 3)
                        for t = 1, th do put(x, surf + t, z, B.log) end
                        for lx = -2, 2 do for lz = -2, 2 do for ly = th - 1, th + 1 do
                            if math.abs(lx) + math.abs(lz) + math.abs(ly - th) <= 3 and not (lx == 0 and lz == 0 and ly <= th) then put(x + lx, surf + ly, z + lz, B.leaves) end
                        end end end
                    end
                    -- a relic of an older world: the ruined house, well, road or archway this island carries
                    for _, RL in ipairs(I.relics or {}) do
                      if f < 0.85 and not (I.pool and f < 0.34) then
                        local rdx, rdz = dx - RL.rx, dz - RL.rz
                        local rel = RL.kind
                        if rel == "cabin" and math.abs(rdx) <= 3 and math.abs(rdz) <= 2 then
                            put(x, surf, z, B.plank)
                            for k = 1, 5 do put(x, surf + k, z, 0) end
                            local edge = math.abs(rdx) == 3 or math.abs(rdz) == 2
                            local door = rdz == 2 and rdx == 0
                            if edge and not door then
                                local hh = 3 - math.floor(vnoise(wx * 0.6, wz * 0.6, 150) * 3.2)       -- the roof is gone, the walls broken down
                                if math.abs(rdx) == 3 and math.abs(rdz) == 2 then hh = hh + 1 end
                                for k = 1, math.max(0, hh) do put(x, surf + k, z, (H(wx, wz + k, 151) > 0.6) and B.wall2 or B.wall) end
                            end
                            if rdx == -2 and rdz == -1 and B.torch and B.torch ~= 0 then put(x, surf + 1, z, B.torch) end
                        elseif rel == "well" and math.abs(rdx) <= 1 and math.abs(rdz) <= 1 then
                            if rdx == 0 and rdz == 0 then put(x, surf, z, B.water); put(x, surf - 1, z, B.water)
                            else put(x, surf + 1, z, B.wall); if H(wx, wz, 152) > 0.5 then put(x, surf + 2, z, B.wall2) end end
                        elseif rel == "road" and math.abs(rdz) <= 1 and math.abs(rdx) < I.R * 0.9 and vnoise(wx * 0.4, wz * 0.4, 153) > 0.25 then
                            put(x, surf, z, (H(wx, wz, 154) > 0.5) and B.path or B.wall)              -- a cobbled road, worn through in places
                        elseif rel == "arch" and math.abs(rdz) == 0 and math.abs(rdx) <= 2 then
                            if math.abs(rdx) == 2 then for k = 1, 5 do put(x, surf + k, z, B.wall) end
                            else put(x, surf + 5, z, B.wall2); if H(wx, wz, 155) > 0.4 then put(x, surf + 6, z, B.wall2) end end
                        elseif rel == "tower" and math.abs(rdx) <= 2 and math.abs(rdz) <= 2 then
                            -- a ruined square tower: walls up to a broken top, a doorway, arrow slits
                            local edge = math.abs(rdx) == 2 or math.abs(rdz) == 2
                            put(x, surf, z, B.wall)
                            if edge and not (rdz == 2 and rdx == 0) then
                                local hh = 9 + math.floor(H(RL.rx, RL.rz, 156) * 6) - math.floor(vnoise(wx * 0.5, wz * 0.5, 157) * 6)
                                for k = 1, hh do
                                    if not ((k == 4 or k == 8) and (rdx == 0 or rdz == 0)) then put(x, surf + k, z, (H(wx, wz + k, 151) > 0.6) and B.wall2 or B.wall) end
                                end
                            end
                        elseif rel == "shrine" and math.abs(rdx) <= 3 and math.abs(rdz) <= 3 then
                            -- four pillars round a pedestal with a crystal, on a paved square
                            put(x, surf, z, B.rb)
                            if math.abs(rdx) == 3 and math.abs(rdz) == 3 then
                                for k = 1, 5 do put(x, surf + k, z, (H(wx, wz + k, 158) > 0.7) and B.rm or B.rb) end
                                put(x, surf + 6, z, B.key)
                            elseif rdx == 0 and rdz == 0 then
                                if B.ped_ok then put(x, surf + 1, z, B.ped) end
                                put(x, surf + 2, z, B.cluster)
                            end
                        end
                      end
                    end
                end
                -- ruins: pillars standing in a ring (more of them, and taller, on bigger islands and in the citadel biome)
                if I.ruin and not I.spawn then
                    local n = 5 + math.floor(I.R / 6)
                    local tall = (B.bio[I.biome or "lush"].spires) and 13 or 7
                    for k = 0, n - 1 do
                        local a = H(I.cx, I.cz, 50) * 6.28 + k * (6.2832 / n)
                        local px, pz = math.floor(I.ox + math.cos(a) * I.R * 0.58 + 0.5), math.floor(I.oz + math.sin(a) * I.R * 0.58 + 0.5)
                        if wx == px and wz == pz and not (I.pool and f < 0.34) then
                            local h = 3 + math.floor(H(I.cx, I.cz, 60 + k) * tall)
                            for y = surf + 1, surf + h do put(x, y, z, (H(wx, y, 61) > 0.7) and B.rm or B.rb) end
                            put(x, surf + h + 1, z, B.key)
                        end
                    end
                end
                -- a ruined castle on the big islands
                if I.castle and f < 0.88 then
                    local h, floor_, windows, chest = castle_at(I, dx, dz, wx, wz)
                    if floor_ then put(x, surf, z, B.rb) end
                    if chest and R.castle_loot then local mk = chest == "castle" and B.mk_castle or B.mk_tower; if mk then put(x, surf + 1, z, mk) end end
                    for k = 1, h do
                        local skip = windows and (k == 5 or k == 6) and ((wx * 3 + wz * 2) % 5 == 0)
                        if not skip then put(x, surf + k, z, (H(wx, surf + k * 3 + wz, 61) > 0.62) and B.rm or B.rb) end
                    end
                    if h >= 12 and H(wx, wz, 62) > 0.93 then put(x, surf + h + 1, z, B.key) end
                end
                -- waterfalls: the pool is channelled to the rim (3 wide) and pours off the edge, once per fall of the island
                if I.pool then
                    local ang = math.atan(dz, dx)
                    for _, fa in ipairs(I.falls) do
                        local dd = ((ang - fa + math.pi) % (2 * math.pi)) - math.pi
                        local hw = 1.6 + math.min(3.4, I.R / 9)
                        if math.abs(dd) < 1.2 and d * math.abs(math.sin(dd)) < hw and f > (I.castle and 0.6 or 0.28) then put(x, surf, z, B.water)
                        end
                    end
                end
            elseif I.pool and d <= Re + 3 then
                local ang = math.atan(dz, dx)
                for _, fa in ipairs(I.falls) do
                    local dd = ((ang - fa + math.pi) % (2 * math.pi)) - math.pi
                    local hw = 1.6 + math.min(3.4, I.R / 9)
                    local sd = d * math.abs(math.sin(dd))
                    if math.abs(dd) < 1.2 and sd < hw then
                        local surf = I.top + math.floor(vnoise(wx * 0.09, wz * 0.09, 22) * 3 - 1)
                        local fb = math.max(R.fall_floor, I.top - R.fall_len)
                        for y = fb, surf do                                                            -- the fall: water all the way down
                            local depth = surf - y
                            -- a full curtain near the pool, then it thins to strands (fewer blocks to draw) all the way to the void
                            -- (full width only for the first few blocks below the pool, then a thin 1-2 block stream: far fewer water faces to draw)
                            local core = sd <= 0.9
                            if depth <= 6 then fall(x, y, z)
                            elseif not core then -- nothing: the stream is narrow
                            elseif depth <= 40 then fall(x, y, z)
                            else
                                local seg = math.floor(y / 5)
                                local keep = math.max(0.2, 1 - (depth - 40) / 220)
                                if H(wx, wz + seg, 132) < keep then fall(x, y, z) end
                            end
                        end
                    end
                end
            end
        end
        -- rope bridges between neighbouring islands: three planks wide, hanging a little in the middle, with posts and rails
        for _, b in ipairs(bridges) do
            local rx, rz = wx - b.x0, wz - b.z0
            local t = (rx * b.ux + rz * b.uz) / b.len
            if t >= 0 and t <= 1 then
                local perp = rx * b.uz - rz * b.ux
                if math.abs(perp) <= 1.5 then
                    local y = math.floor(b.y0 + (b.y1 - b.y0) * t - math.sin(t * math.pi) * b.sag + 0.5)
                    local along = math.floor(t * b.len)
                    put(x, y, z, B.plank)
                    if math.abs(perp) > 0.9 then
                        if along % 8 == 0 then for k = 1, 4 do put(x, y + k, z, B.post) end
                        elseif along % 2 == 0 then put(x, y + 1, z, B.rail) end
                    end
                end
            end
        end
        -- separate cumulus clouds drifting between the islands, far apart (about two per cell at most)
        for ix = cell_x0 - 1, cell_x0 + 1 do for iz = cell_z0 - 1, cell_z0 + 1 do
            for k = 1, 2 do
                if H(ix, iz, 160 + k) < 0.55 then
                    local ccx = ix * sz + math.floor(H(ix, iz, 162 + k) * sz)
                    local ccz = iz * sz + math.floor(H(ix, iz, 164 + k) * sz)
                    local ccy = R.cloud_y + 14 + math.floor(H(ix, iz, 166 + k) * (R.max_y - R.cloud_y - 30))
                    local rr = 7 + H(ix, iz, 168 + k) * 9
                    local ddx, ddz = (wx - ccx) / rr, (wz - ccz) / (rr * 0.7)
                    local d2 = ddx * ddx + ddz * ddz
                    if d2 < 1 then
                        local hh = math.floor(math.sqrt(1 - d2) * rr * 0.3 * (0.7 + vnoise(wx * 0.2, wz * 0.2, 170) * 0.6))
                        for y = ccy - hh, ccy + hh do put(x, y, z, B.cloud) end
                    end
                end
            end
        end end
        -- the beacon on the spawn island: a base, a glowing core and a beam of light all the way up to the top of the sky
        if wx >= -1 and wx <= 1 and wz >= 8 and wz <= 10 then
            put(x, 81, z, B.rb)
            if wx == 0 and wz == 9 then
                put(x, 82, z, B.glow); put(x, 83, z, B.glow)
                for y = 84, 250 do put(x, y, z, B.beam) end
            end
        end
        -- sky pirate ships
        if R.ship_chance > 0 then
            for ix = cell_x0 - 1, cell_x0 + 1 do for iz = cell_z0 - 1, cell_z0 + 1 do
                local S = ship_for(ix, iz)
                if S then
                    local dx, dz = wx - S.cx, wz - S.cz
                    local rx, rz = dx, dz
                    if not S.ax then rx, rz = dz, dx end
                    if S.flip then rx = -rx end
                    if rx >= -S.half and rx <= S.half and rz >= -3 and rz <= 3 then
                        for ry = -1, 13 do
                            local b = ship_block(B, S, rx, ry, rz)
                            if b and b ~= 0 then put(x, S.cy + ry, z, b) end
                        end
                    end
                end
            end end
        end
        -- loose pieces of old stonework and rock drifting in the sky (anti-gravity debris), lots of them; some carry a crystal
        for ix = cell_x0 - 1, cell_x0 + 1 do for iz = cell_z0 - 1, cell_z0 + 1 do
            for k = 1, 10 do
                local sz2 = 1 + math.floor(H(ix, iz, 70 + k) * H(ix, iz, 71 + k) * 4)
                local bx = ix * sz + math.floor(H(ix, iz, 80 + k) * sz)
                local bz = iz * sz + math.floor(H(ix, iz, 90 + k) * sz)
                local by = R.min_y - 20 + math.floor(H(ix, iz, 100 + k) * (R.max_y - R.min_y + 80))
                if wx >= bx and wx < bx + sz2 and wz >= bz and wz < bz + sz2 then
                    for y = by, by + sz2 - 1 do put(x, y, z, (H(wx, y, 110) > 0.7) and B.rm or ((H(wx, y, 111) > 0.8) and B.rs or B.rb)) end
                    if sz2 >= 2 and wx == bx and wz == bz and H(ix, iz, 112 + k) > 0.6 then put(x, by + sz2, z, B.cluster) end
                end
            end
        end end
    end end
end

dimensions.register("rift:rift", {
    generate_chunk = generate_rift,
    has_skylight = true, natural = false, bed_works = false,
    coordinate_scale = 1, ambient_light = 0.6, logical_height = 250,
    effects = "end", sky_color = "#3b2275", fog_color = "#4c2f8c",
    sky = { sky = true, sun = false, moon = true, clouds = false, weather = false },
    fixed_time = 0.06, gravity = 0.92,
    respawn = "overworld", spawn = { x = 0.5, y = 82, z = 0.5 },
    unload_after = 60,
})

-- ---- the portal ---------------------------------------------------------------------------------------------------------------
local FRAME = { "rift:riftstone", "rift:riftstone_mossy", "rift:riftstone_bricks", "rift:keystone", "rift:keystone_lit" }
-- A frame is only a Rift Portal if it has an Ancient Keystone in it: you cannot make one out of stone alone.
local function has_keystone(s)
    local function k(x, y, z) local n = engine.get_block_name(x, y, z); return n == "rift:keystone" or n == "rift:keystone_lit" end
    local x, y, z, ax = s.x, s.y, s.z, s.axis
    for i = -1, s.w do
        local px, pz = x + (ax == "x" and i or 0), z + (ax == "z" and i or 0)
        if k(px, y + s.h, pz) then return true end
    end
    return false
end
R.has_keystone = has_keystone

local function wake_keystones(s)
    local ax = s.axis
    for i = -1, s.w do
        for j = -1, s.h do
            if i == -1 or i == s.w or j == -1 or j == s.h then
                local px, pz = s.x + (ax == "x" and i or 0), s.z + (ax == "z" and i or 0)
                local py = s.y + j
                if engine.get_block_name(px, py, pz) == "rift:keystone" then engine.set_block(px, py, pz, "rift:keystone_lit") end
            end
        end
    end
end

-- Builds the arrival portal on the far side: a platform (a small floating island in the Rift, a stone dais on the ground in the
-- overworld), a full frame with an awake keystone, two pedestals with crystals. Returns the shape.
local function arrive_builder(trip)
    local x, z = math.floor(trip.aim_x), math.floor(trip.aim_z)
    local in_rift = trip.to == "rift:rift"
    local G
    if in_rift then
        G = math.max(R.min_y, math.min(R.max_y, math.floor(trip.aim_y))) - 1
        for dx = -9, 9 do for dz = -9, 9 do
            local d = math.sqrt(dx * dx + dz * dz)
            if d <= 8.5 then
                local depth = math.floor((1 - d / 8.5) * 7) + 2
                for y = G - depth, G - 3 do engine.set_block(x + dx, y, z + dz, "rift:riftstone") end
                engine.set_block(x + dx, G - 2, z + dz, "dirt"); engine.set_block(x + dx, G - 1, z + dz, "dirt")
                engine.set_block(x + dx, G, z + dz, d < 2.6 and "rift:riftstone_bricks" or "grass")
                for y = G + 1, G + 9 do engine.set_block(x + dx, y, z + dz, "air") end
            end
        end end
    else
        local y = math.min(250, math.floor(trip.aim_y) + 20)
        while y > 2 do
            local n = engine.get_block_name(x, y, z)
            if n ~= "air" and not n:find("leaves") and not (engine.get_fluid and engine.get_fluid(x, y, z)) then break end
            y = y - 1
        end
        G = y
        for dx = -6, 6 do for dz = -5, 5 do
            engine.set_block(x + dx, G, z + dz, ((dx + dz) % 5 == 0) and "rift:riftstone_mossy" or "rift:riftstone_bricks")
            for h = 1, 10 do engine.set_block(x + dx, G + h, z + dz, "air") end
            engine.set_block(x + dx, G - 1, z + dz, "rift:riftstone")
        end end
    end
    -- the frame stands along x: inside is x-2 .. x+2, G+1 .. G+5; the frame bottom row is the platform itself at G
    local s = portals.create("rift:portal", trip.to, x - 2, G + 1, z, "x", 5, 5)
    engine.set_block(x, G + 6, z, "rift:keystone_lit")
    for _, px in ipairs({ x - 5, x + 5 }) do
        engine.set_block(px, G + 1, z + 1, "rift:pedestal"); engine.set_block(px, G + 2, z + 1, "rift:cluster")
    end
    return s
end

-- ---- particles ------------------------------------------------------------------------------------------------------------------
-- Named types (Particles are drawn by each player's own game; on a server they are sent as checked messages: particles.emit).
if particles and particles.register then
    particles.register("rift:spark", { texture = "rift_particle_spark.png", color = "#e2c8ff", color_end = "#7a3cff", life = 1.6, size = 0.2, size_end = 0.03,
        velocity = { 0, 0.5, 0 }, velocity_spread = { 0.9, 0.4, 0.9 }, spread = { 0.45, 0.45, 0.2 }, gravity = -0.2, glow = true, amount = 1 })
    particles.register("rift:mote", { texture = "rift_particle_mote.png", color = "#c9a0ff", color_end = "#5a2cd0", life = 2.6, size = 0.16, size_end = 0.0,
        velocity = { 0, 0.2, 0 }, velocity_spread = { 1.0, 0.3, 1.0 }, spread = { 0.5, 0.5, 0.3 }, gravity = 0, drag = 0.3, glow = true, amount = 1 })
    particles.register("rift:burst", { texture = "rift_particle_spark.png", color = "#ffffff", color_end = "#9b5cff", life = 0.9, size = 0.3, size_end = 0.03,
        velocity = { 0, 0.5, 0 }, velocity_spread = { 3, 3, 3 }, spread = { 0.4, 0.4, 0.4 }, gravity = 2, drag = 1.2, glow = true, amount = 6 })
    particles.register("rift:spray", { texture = "rift_particle_mote.png", color = "#f4f6ff", color_end = "#b9a8ff", life = 2.2, size = 0.5, size_end = 0.9,
        velocity = { 0, 0.9, 0 }, velocity_spread = { 0.5, 0.4, 0.5 }, spread = { 0.5, 0.4, 0.5 }, gravity = -0.1, drag = 0.4, glow = false, amount = 1 })
    particles.register("rift:bubble", { texture = "rift_particle_mote.png", color = "#d8f4ff", color_end = "#7fc8ff", life = 3.0, size = 0.12, size_end = 0.04,
        velocity = { 0, 0.6, 0 }, velocity_spread = { 0.3, 0.2, 0.3 }, spread = { 0.9, 0.5, 0.9 }, gravity = 0, drag = 0.2, glow = true, amount = 1 })
    particles.register("rift:crackle", { texture = "rift_particle_crackle.png", color = "#f4e8ff", color_end = "#8a4cff", life = 0.5, size = 0.22, size_end = 0.03,
        velocity = { 0, 0, 0 }, velocity_spread = { 2, 2, 2 }, spread = { 0.45, 0.45, 0.1 }, gravity = 0, glow = true, amount = 2 })
end
-- Particles are drawn before see-through blocks, so ones inside the portal are dimmed by it: they are made on its two faces instead.
-- (the portal block's metadata says which way it faces: 0 along x, 4 along z)
local function fx(name, x, y, z, amount, face)
    if not (particles and particles.spawn) then return end
    local ox, oz = 0.5, 0.5
    if face then
        local meta = engine.get_metadata and engine.get_metadata(x, y, z) or 0
        local side = (math.random() < 0.5 and -1 or 1) * (0.55 + math.random() * 0.3)
        if meta == 4 or meta == 1 then ox = 0.5 + side else oz = 0.5 + side end
    end
    particles.spawn(name, { pos = { x + ox, y + 0.5, z + oz }, amount = amount })
end
-- In the player's own game: the portal's blocks throw sparks and drifting motes, the waking ones crackle.
if particles and particles.register_ambient then
    particles.register_ambient({ nodenames = { "rift:portal" }, action = function(x, y, z)
        R.ambient_calls = (R.ambient_calls or 0) + 1
        local r = math.random()
        if r < 0.45 then fx("rift:spark", x, y, z, 1, true) elseif r < 0.7 then fx("rift:mote", x, y, z, 1, true) end
    end })
    particles.register_ambient({ nodenames = { "rift:portal_charging" }, action = function(x, y, z)
        fx("rift:crackle", x, y, z, 2, true); if math.random() < 0.3 then fx("rift:burst", x, y, z, 2, true) end
    end })
    -- Waterfalls are Rift water now, so there is no per-block particle load: a little spray only where a fall ENDS (falling water with nothing below it),
    -- and only near you. (Cheap on purpose: the old mist/foam/bubble effects ran on every curtain block and were a big part of the frame time.)
    particles.register_ambient({ nodenames = { "rift:flowing_water" }, action = function(x, y, z)
        if math.random() > 0.25 then return end
        local px, py, pz = engine.get_player_position()
        if px and (x - px) ^ 2 + (y - py) ^ 2 + (z - pz) ^ 2 > 24 * 24 then return end
        local below = engine.get_block_name(x, y - 1, z)
        if below == "rift:flowing_water" or below == "rift:water" then return end
        fx("rift:spray", x, y, z, 1)
    end })
    particles.register_ambient({ nodenames = { "rift:keystone_lit", "rift:cluster" }, action = function(x, y, z)
        if math.random() < 0.15 then fx("rift:mote", x, y, z, 1) end
    end })
end
-- On a dedicated server the game mods don't run on the players' side, so the server sends the same effects to those near each portal.
local fx_timer = 0
local function server_fx(dt)
    fx_timer = fx_timer + dt
    if fx_timer < 0.5 or not (particles and particles.emit) then return end
    fx_timer = 0
    for _, p in ipairs(engine.get_online_players() or {}) do
        local dim = p.dimension or "overworld"
        for _, s in ipairs(portals.list(dim) or {}) do
            if s.name == "rift:portal" and (s.x - p.x) ^ 2 + (s.z - p.z) ^ 2 < 40 * 40 then
                for _ = 1, 3 do
                    local i, j = math.random(0, s.w - 1), math.random(0, s.h - 1)
                    local x, y, z = s.x + (s.axis == "x" and i or 0), s.y + j, s.z + (s.axis == "z" and i or 0)
                    pcall(particles.emit, math.random() < 0.6 and "rift:spark" or "rift:mote", { pos = { x + 0.5, y + 0.5, z + 0.5 }, to = p.name, dimension = dim })
                end
            end
        end
    end
end

-- ---- mobs walking through -----------------------------------------------------------------------------------------------------
-- A mob standing in the portal rolls once: with R.mob_chance it will go through (after the usual short delay), otherwise it stays on this side until the
-- roll is made again R.mob_reroll seconds later. Mods can change R.mob_chance, add names to R.mob_block, or replace R.mob_can_travel(entity).
R.clock = 0
local mob_roll = {}
function R.mob_can_travel(e)
    local name = e.name or e.type or ""
    R.dbg_mob_asked = (R.dbg_mob_asked or 0) + 1
    if R.mob_block[name] then return false end
    local r = mob_roll[e.id]
    if not r or R.clock - r.t > R.mob_reroll then
        r = { ok = math.random() < R.mob_chance, t = R.clock }
        mob_roll[e.id] = r
    end
    return r.ok
end

portals.register("rift:portal", {
    frame = FRAME, block = "rift:portal",
    from = "overworld", to = "rift:rift",
    orientations = { "x", "z" }, min_size = { 5, 5 }, max_size = { 5, 5 },
    delay = R.portal_delay, creative_delay = 0, cooldown = 3,
    destination = "same", arrive = "find_or_build", search_radius = 24,
    build = arrive_builder, mobs = true, mob_cooldown = 30,
    can_use = function(player, trip)                 -- players always may; a mob by the chance above
        if player then return true end
        return trip.entity ~= nil and R.mob_can_travel(trip.entity)
    end,
})

-- ---- waking a frame: use a Rift Core on it ------------------------------------------------------------------------------------
-- The player's game sends the click; the server checks it (a frame, a keystone, the player is near) and lights the portal.
if engine.register_item_use then
    engine.register_item_use("rift:rift_core", function(pointed)
        local at = pointed and (pointed.above or pointed.under)
        if not at then return false end
        -- the player's game checks the frame it can see, so the core is only spent on a frame that will wake
        local sh = portals.shape_at("rift:portal", at.x, at.y, at.z)
        if sh and has_keystone(sh) and not (engine.is_creative and engine.is_creative()) and pointed.slot and hotbar and hotbar.set_slot then
            if (pointed.count or 1) > 1 then hotbar.set_slot(pointed.slot, "rift:rift_core", pointed.count - 1) else hotbar.set_slot(pointed.slot, "", 0) end
        end
        if engine.send_to_server then engine.send_to_server("rift:activate", string.format("%d %d %d", at.x, at.y, at.z)) end
        return true
    end)
end

local prev_msg = on_mod_message
function on_mod_message(name, channel, data, ...)
    if channel == "rift:activate" then
        local x, y, z = tostring(data):match("^(%-?%d+) (%-?%d+) (%-?%d+)$")
        x, y, z = tonumber(x), tonumber(y), tonumber(z)
        local info = engine.get_player_info and engine.get_player_info(name)
        if x and info and (x - info.x) ^ 2 + (y - info.y) ^ 2 + (z - info.z) ^ 2 < 100 then
            local s = portals.shape_at("rift:portal", x, y, z)
            if not s then
                engine.message_player(name, "The Rift Core hums, but there is no frame here. Build a 7x7 frame of Riftstone (a 5x5 opening) and aim at the inside.")
            elseif not has_keystone(s) then
                engine.message_player(name, "The frame is silent. It needs an Ancient Keystone in its top row.")
            elseif portals.light(x, y, z, "rift:portal") then
                R.begin_waking(s)
                engine.message_player(name, "The frame hums... the portal is waking.")
            end
        end
        return
    end
    if prev_msg then return prev_msg(name, channel, data, ...) end
end

-- The "Activating" state: after a Rift Core is used the opening crackles with white-hot cracks (rift:portal_charging, which is
-- not a portal: nothing can travel through it), and the keystones flicker. After R.wake_time seconds it becomes the real portal.
R.wake_time = R.wake_time or 2.5
R.waking = R.waking or {}
local function frame_cells(s, fn)
    local ax = s.axis
    for i = -1, s.w do for j = -1, s.h do
        if i == -1 or i == s.w or j == -1 or j == s.h then fn(s.x + (ax == "x" and i or 0), s.y + j, s.z + (ax == "z" and i or 0)) end
    end end
end
local function set_keys(s, lit)
    frame_cells(s, function(x, y, z)
        local n = engine.get_block_name(x, y, z)
        if n == "rift:keystone" or n == "rift:keystone_lit" then engine.set_block(x, y, z, lit and "rift:keystone_lit" or "rift:keystone") end
    end)
end
function R.begin_waking(s)
    local ax = s.axis
    for i = 0, s.w - 1 do for j = 0, s.h - 1 do
        engine.set_block(s.x + (ax == "x" and i or 0), s.y + j, s.z + (ax == "z" and i or 0), "rift:portal_charging")
    end end
    R.waking[#R.waking + 1] = { s = s, t = 0, dim = dimensions.current(), lit = false }
    if particles and particles.emit then
        for i = 0, s.w - 1 do
            pcall(particles.emit, "rift:burst", { pos = { s.x + (ax == "x" and i or 0) + 0.5, s.y + s.h * 0.5, s.z + (ax == "z" and i or 0) + 0.5 }, dimension = dimensions.current() })
        end
    end
end
local function finish_waking(s)
    local ax = s.axis
    for i = 0, s.w - 1 do for j = 0, s.h - 1 do
        local x, y, z = s.x + (ax == "x" and i or 0), s.y + j, s.z + (ax == "z" and i or 0)
        if engine.get_block_name(x, y, z) == "rift:portal_charging" then engine.set_block_meta(x, y, z, "rift:portal", ax == "x" and 0 or 4) end
    end end
    set_keys(s, true)
    if particles and particles.emit then   -- it opens with a flash of sparks
        for i = 0, s.w - 1 do for j = 0, s.h - 1, 2 do
            pcall(particles.emit, "rift:burst", { pos = { s.x + (ax == "x" and i or 0) + 0.5, s.y + j + 0.5, s.z + (ax == "z" and i or 0) + 0.5 }, dimension = dimensions.current() })
        end end
    end
end
local function tick_waking(dt)
    for k = #R.waking, 1, -1 do
        local w = R.waking[k]
        w.t = w.t + dt
        dimensions.run_in(w.dim, function()
            local flick = math.floor(w.t / 0.25) % 2 == 0
            if w.t >= R.wake_time then finish_waking(w.s)
            elseif flick ~= w.lit then w.lit = flick; set_keys(w.s, flick) end
        end)
        if w.t >= R.wake_time then table.remove(R.waking, k) end
    end
end

-- falling out of the world: back up onto the spawn island, a little shaken
local prev_update = on_update
local void_timer = 0
function on_update(dt, ...)
    void_timer = void_timer + (tonumber(dt) or 0)
    R.clock = R.clock + (tonumber(dt) or 0)
    if engine.is_server and engine.is_server() and engine.get_online_players then server_fx(tonumber(dt) or 0) end
    if next(R.waking) and (not engine.is_authority or engine.is_authority()) then tick_waking(tonumber(dt) or 0) end
    if void_timer > 0.5 and engine.get_online_players and (not engine.is_authority or engine.is_authority()) then
        void_timer = 0
        for _, p in ipairs(engine.get_online_players() or {}) do
            if p.dimension == "rift:rift" and p.y < R.void_y then
                engine.teleport_player(p.name, 0.5, 84, 0.5)
                if engine.message_player then engine.message_player(p.name, "The Rift lets you go... back to the old island.") end
            end
        end
    end
    if prev_update then return prev_update(dt, ...) end
end

-- the sky inside: a violet dusk, stars, a violet-pink aurora and an eclipse where the moon would be (the player's own game).
-- Other mods (the weather mod's aurora and tint) set the sky too, so it is put back every second while you are in the Rift.
-- The colours of the Rift's sky, light and fog: handed to the skycolors mod (it fades them in and out). Without it they are set directly below.
local RIFT_LOOK = {
    fog = { 0.22, 0.14, 0.42 }, sun = { 0.75, 0.55, 1 }, ambient = { 0.85, 0.72, 1.0 }, ambient_intensity = 1.6, min_light = 0.4,
    -- the sky itself (sky.set_palette / set_nebula / set_vortex): dusk-to-midnight purple, a teal haze on the horizon, drifting
    -- nebula clouds and the great vortex over the archipelago
    sky = {
        palette = { zenith = "#0f0830", mid = "#3a1a78", horizon = "#7a5cc0", below = "#1c1040" },
        nebula  = { strength = 0.6, colors = { "#8a3df0", "#2fb5c4" }, scale = 1.0, speed = 1.0 },
        vortex  = { strength = 1.0, direction = 30, elevation = 38, size = 26, colors = { "#8a2be2", "#ff7be8" }, spin = 1 },
    },
}
local have_sc = skycolors and skycolors.register_dimension
if have_sc then skycolors.register_dimension("rift:rift", RIFT_LOOK) end
function R.apply_sky(inside)
    if not sky then return end
    if weather and weather.suppress_in then weather.suppress_in("rift:rift", true); if weather.reapply_sky then weather.reapply_sky() end end      -- no rain-grey light or fog in the Rift
    if inside then
        if sky.set_aurora then sky.set_aurora({ strength = 1.2, colors = { "#b05cff", "#ff7ad9" }, night_only = false, haze = 1.6, light = 0.8, speed = 0.6 }) end
        if sky.set_stars then sky.set_stars(0.22, 1) end
        if sky.set_moon_textures then sky.set_moon_textures({ "textures/rift_moon.png" }) end
        if sky.set_moon_phase then sky.set_moon_phase(0) end
        if sky.set_moon_size then sky.set_moon_size(R.moon_size) end
        if not have_sc then       -- no skycolors mod: set the colours ourselves
            if sky.set_sky_tint then sky.set_sky_tint(0.6, 0.18, 0.95, 0.7) end
            if sky.set_fog_color then sky.set_fog_color(0.34, 0.2, 0.62) end
            if sky.set_sun_color then sky.set_sun_color(0.75, 0.55, 1) end
            if sky.set_ambient_color then sky.set_ambient_color(0.85, 0.72, 1.0) end
            if sky.set_ambient_intensity then sky.set_ambient_intensity(1.6) end
            if sky.set_min_light then sky.set_min_light(0.4) end
        end
    else
        -- the engine keeps every aurora setting not given, so put all of the Rift's back to the ordinary ones
        if sky.set_aurora then sky.set_aurora({ strength = 0, fade = 2, night_only = true, haze = 1, light = 1, speed = 1, size = 1, direction = 0, style = "smooth", colors = { "#4cf2d1", "#8c57ff" } }) end
        if aurora and aurora.set_options then aurora.set_options({}) end     -- (the aurora mod looks again at once)
        if sky.set_stars then sky.set_stars(0.06, 0.9) end                  -- (the engine's own star density and brightness)
        if sky.set_moon_phase then sky.set_moon_phase(-1) end               -- (-1: the phase follows the days again)
        if sky.set_moon_size then sky.set_moon_size(1) end
        if not have_sc then
            if sky.set_sky_tint then sky.set_sky_tint(0, 0, 0, 0) end
            if sky.set_ambient_intensity then sky.set_ambient_intensity(1) end
            if sky.set_min_light then sky.set_min_light(0.02) end
            if sky.set_fog_color and sky.clear_fog_color then sky.clear_fog_color() end
            if sky.set_sun_color then sky.set_sun_color(1.0, 0.95, 0.8) end
            if sky.set_ambient_color then sky.set_ambient_color(0.2, 0.2, 0.25) end
        end
        if sky.set_moon_textures then          -- the ordinary moon again (the weather mod's eight phases)
            local t = {}
            for i = 1, 8 do t[i] = "textures/moon_" .. i .. "_classic.png" end
            sky.set_moon_textures(t)
        end
    end
end
local prev_dim = on_dimension_change
function on_dimension_change(to, from, ...)
    if to == "rift:rift" then R.apply_sky(true) elseif from == "rift:rift" then R.apply_sky(false) end
    if prev_dim then return prev_dim(to, from, ...) end
end
local sky_timer = 0
local prev_update2 = on_update
function on_update(dt, ...)
    sky_timer = sky_timer + (tonumber(dt) or 0)
    if sky_timer > 1 then
        sky_timer = 0
        if (not engine.is_server or not engine.is_server()) and engine.is_in_game and engine.is_in_game() then
            if dimensions.current() == "rift:rift" then R.sky_clean = false; R.apply_sky(true)
            elseif not R.sky_clean then R.sky_clean = true; R.apply_sky(false) end      -- (once a world opens outside the Rift: nothing of the Rift's sky stays from before)
        end
    end
    if prev_update2 then return prev_update2(dt, ...) end
end

-- ---- recipes ------------------------------------------------------------------------------------------------------------------
if survival and survival.register_craft then
    local function have(...) for _, n in ipairs({ ... }) do if engine.get_block_id(n) == 0 then return false end end return true end
    local Cr, Ch, Co = "rift:rift_crystal", "copperflow:charged", "copperflow:dust_0"
    local rare = (have("diamond") and "diamond") or (have("ore_diamond") and "ore_diamond") or (have("ore_gold") and "ore_gold") or "ore_gold"
    -- Rift Core: crystals round a Charged Block, Copperflow dust and a rare material
    survival.register_craft({ id = "rift:rift_core", output = "rift:rift_core", count = 1,
        recipe = { { Cr, Co, Cr }, { Co, rare, Co }, { Cr, Ch, Cr } } })
    -- Getting started from the overworld: Rift Crystals fused with obsidian make Riftstone (a Keystone is Riftstone Bricks round a crystal)
    local ob = (have("obsidian") and "obsidian") or (have("stone") and "stone") or "cobblestone"
    survival.register_craft({ id = "rift:riftstone", output = "rift:riftstone", count = 4, recipe = { { ob, Cr, ob } } })
    survival.register_craft({ id = "rift:keystone", output = "rift:keystone", count = 1,
        recipe = { { "rift:riftstone_bricks", Cr, "rift:riftstone_bricks" }, { "rift:riftstone_bricks", "rift:riftstone_bricks", "rift:riftstone_bricks" } } })
    survival.register_craft({ id = "rift:riftstone_bricks", output = "rift:riftstone_bricks", count = 4, recipe = { { "rift:riftstone", "rift:riftstone" }, { "rift:riftstone", "rift:riftstone" } } })
    survival.register_craft({ id = "rift:pedestal", output = "rift:pedestal", count = 2, recipe = { { "rift:riftstone_bricks" }, { "rift:riftstone_bricks" }, { "rift:riftstone_bricks" } } })
end

-- ---- natural portals in the overworld -----------------------------------------------------------------------------------------
-- Frames standing in the open, weathered, broken, overgrown. Template rows run north..south, columns west..east, the first layer is the floor.
-- Each of the 7 frame rows is 7 characters; `.` = air (missing), B bricks, M mossy, K keystone, S plain riftstone.
local function portal_template(rows, extra)
    local layers = { { "SSSSSSS", "SSSSSSS", "SSSSSSS", "SSSSSSS", "SSSSSSS" } }          -- a dais under it
    for i = #rows, 1, -1 do
        local r = rows[i]
        local line = {}
        for z = 1, 5 do line[z] = (z == 3) and r or string.rep(" ", 7) end
        layers[#layers + 1] = line
    end
    if extra then for _, e in ipairs(extra) do layers[e.layer][e.row] = e.text end end
    return { palette = { S = "rift:riftstone", B = "rift:riftstone_bricks", M = "rift:riftstone_mossy", K = "rift:keystone", ["."] = "air",
        P = "rift:pedestal", C = "rift:cluster", V = "leaves_oak|air" }, layers = layers }
end
if structures and structures.register and R.ruin_structures then
    -- the frame's rows listed top to bottom
    local ruined = portal_template({ "MBBKB..", "B.....M", "M......", "B.....B", "B......", "M.....B", "BMBBB.B" },
        { { layer = 2, row = 1, text = "P     P" } , { layer = 3, row = 1, text = " C     " } })
    local overgrown = portal_template({ "VMMKMMV", "M.....M", "V.....M", "M.....V", "M.....M", "V.....M", "MMMBMMM" },
        { { layer = 2, row = 5, text = "  P P  " } })
    local dormant = portal_template({ "BBBKBBB", "B.....B", "B.....B", "B.....B", "B.....B", "B.....B", "BBBBBBB" },
        { { layer = 2, row = 1, text = "P     P" }, { layer = 3, row = 1, text = "C     C" } })
    structures.register("rift:ruined_portal", { template = ruined, generate = { spacing = 224, separation = 96, chance = 0.55, max_slope = 3, foundation = "rift:riftstone", rotate = true, salt = 11 } })
    structures.register("rift:overgrown_portal", { template = overgrown, generate = { spacing = 288, separation = 120, chance = 0.45, biomes = { "forest", "dark_forest", "jungle", "swamp", "flower_forest", "birch_forest", "taiga" }, max_slope = 3, foundation = "rift:riftstone", rotate = true, salt = 12 } })
    structures.register("rift:dormant_portal", { template = dormant, generate = { spacing = 512, separation = 200, chance = 0.4, max_slope = 2, foundation = "rift:riftstone", rotate = true, salt = 13 } })
end

-- ---- /rift ---------------------------------------------------------------------------------------------------------------------
if chat and chat.register_command then
    chat.register_command("rift", "/rift", "Get one of every Rift part (creative testing)")
    events.on("chat_command", function(e)
        if e.text:match("^(%S+)") ~= "rift" then return end
        e:handle()
        for _, n in ipairs({ "riftstone", "riftstone_bricks", "riftstone_mossy", "keystone", "pedestal", "cluster", "rift_crystal", "rift_core" }) do engine.give_item("rift:" .. n, 16) end
        e.reply("Rift parts given. Build a 7x7 frame of Riftstone with a Keystone on top and use a Rift Core on the inside.")
    end)
end
if creative and creative.register_tab then
    creative.register_tab({ name = "The Rift", icon = "rift_core.png", items = { "rift:riftstone", "rift:riftstone_mossy", "rift:riftstone_bricks", "rift:keystone", "rift:pedestal", "rift:cluster", "rift:rift_crystal", "rift:rift_core" } })
end


-- ---- the loading screen for the trip in: a violet gradient, drifting motes, lore for tips -----------------------------------------------
-- (loading.lua is the base mod's; any mod can give its own dimension a screen the same way)
if loading and loading.register_dimension then
    loading.register_dimension("rift:rift", {
        title = "Entering The Rift", subtitle = "The Fractured Dimension",
        gradient = { { 0.30, 0.14, 0.52 }, { 0.03, 0.01, 0.10 } },
        theme = { accent = { 0.80, 0.62, 1.0 }, bar_fill = { 0.30, 0.16, 0.55 }, bar_top = { 0.45, 0.95, 0.80 },
                  bar_empty = { 0.05, 0.03, 0.10 }, card = { 0.06, 0.03, 0.12 }, muted = { 0.72, 0.64, 0.90 } },
        icon = "rift:glowrock", motes = { 0.75, 0.55, 1.0 }, tip_title = "FROM THE RUINS",
        tips = {
            "The islands of the Rift float on nothing: below them is only the abyss. Mind the edge.",
            "Rift Crystals grow in clusters on the islands. They are the key to the Rift Core.",
            "Castles and towers on the big islands guard chests of crystals and strange things.",
            "Rope bridges join neighbouring islands. They sag, but they hold.",
            "Fall far enough and the Rift carries you back up. It doesn't always put you down kindly.",
            "Light a Rift portal frame in the overworld to come back home.",
        },
    })
end


-- ---- the way in from the overworld: Rift Crystal Ore deep underground (rare), plus Copperflow parts in the Rift's own chests ---------------------
-- (Rift Crystals no longer lie about in ordinary stone: they are found in the Hollow Abyss, below.)
if loot_ok and loot and loot.add_entry then
    -- important Copperflow parts only the Rift's ruins hand out (if Copperflow is in the game)
    local CF = { { "copperflow:resonance_off", 4 }, { "copperflow:booster_off", 4 }, { "copperflow:transmitter_1_off", 4 },
                 { "copperflow:receiver_1_off", 4 }, { "copperflow:charged", 5 }, { "copperflow:hand_controller", 2 }, { "copperflow:dust_0", 8 } }
    for _, tbl in ipairs({ "rift:chests/castle", "rift:chests/tower" }) do
        for _, e in ipairs(CF) do
            if engine.get_block_id(e[1]) ~= 0 then pcall(loot.add_entry, tbl, { item = e[1], count = e[1] == "copperflow:dust_0" and { 4, 12 } or { 1, 2 }, weight = e[2] }, 1) end
        end
    end
end


-- ---- THE HOLLOW ABYSS: a rare underground biome in the OVERWORLD, where the Rift Crystals are found ------------------------------------------
-- A great cavern deep under the ground (one cell in five, 176 blocks apart, only under dry land): a lake of lava in the middle with a rope bridge across, waterfalls pouring off the ledges
-- into pools, glowing crystal clusters and veins of Rift Crystal Ore in the walls, stalactites, steam where fire meets water, and a sunken bastion with a loot chest.
-- Everything is a setting: RIFT.abyss_chance (0 = none), RIFT.abyss_cell (spacing). Decided by hashing, so every chunk agrees with its neighbours.
R.abyss_chance = R.abyss_chance or 0.2
R.abyss_cell = R.abyss_cell or 176
if terrain and terrain.register_stage and terrain.column and R.abyss_chance > 0 then
    local floor, sqrt, cos, sin = math.floor, math.sqrt, math.cos, math.sin
    local cache = {}
    local function abyss_of(ix, iz)
        local key = ix * 100003 + iz
        local A = cache[key]
        if A ~= nil then return A or nil end
        A = false
        if H(ix, iz, 300) < R.abyss_chance then
            local cell = R.abyss_cell
            local ox = ix * cell + 50 + floor(H(ix, iz, 301) * (cell - 100))
            local oz = iz * cell + 50 + floor(H(ix, iz, 302) * (cell - 100))
            local col = terrain.column(ox, oz)
            if col and col.y and col.y >= 60 then               -- dry land only (the sea is at 62)
                local rot = H(ix, iz, 303) * 3.14159
                A = { ox = ox, oz = oz, R = 26 + H(ix, iz, 304) * 14, a = 1 + H(ix, iz, 305) * 0.5, cr = cos(rot), sr = sin(rot),
                      fy = 9 + floor(H(ix, iz, 306) * 3), ch = 18 + floor(H(ix, iz, 307) * 6), wf = H(ix, iz, 308) * 6.28 }
                -- the bastion stands on a ledge to one side
                local dist = A.R * 0.62 / A.a
                A.bx, A.bz = floor(ox - A.sr * dist + 0.5), floor(oz + A.cr * dist + 0.5)
                A.fx, A.fz = floor(ox + A.sr * dist + 0.5), floor(oz - A.cr * dist + 0.5)          -- the forge: the opposite ledge
                local gu, gv = 0.55 * A.R * A.a, 0.45 * A.R / A.a                                     -- the geode: a ledge towards one end
                A.gx, A.gz = floor(ox + A.cr * gu - A.sr * gv + 0.5), floor(oz + A.sr * gu + A.cr * gv + 0.5)
                A.lf = A.wf + 1.7                                                                     -- the lava fall, between the two waterfalls
            end
        end
        cache[key] = A
        return A or nil
    end
    R.abyss_of = abyss_of                                                          -- (for tools and tests)
    local ids2
    local function abyss_ids()
        if ids2 then return ids2 end
        local B = load_ids()
        local function id(n) local v = engine.get_block_id(n); return (v and v ~= 0) and v or nil end
        ids2 = { B = B, stone = id("stone") or B.rs, chot = id("rift:cluster_hot") or B.cluster, ohot = id("rift:crystal_ore_hot"), geode = id("rift:geode") or B.rs,
                 mstem = id("rift:mushroom_stem"), mcap = id("rift:mushroom_cap"), spore = id("rift:spore"), lantern = id("rift:lantern"), vent = id("rift:vent") or B.rs, lava = id("lava"), water = id("water"), obsidian = id("obsidian") or B.rs, ore = id("rift:crystal_ore") or B.rs,
                 torch = id("torch") }
        return ids2
    end
    -- the shape of the cavern at a column: floor height, ceiling height, how far from the middle (0..1), or nil
    local function shape(A, wx, wz)
        local dx, dz = wx - A.ox, wz - A.oz
        local u, v = dx * A.cr + dz * A.sr, -dx * A.sr + dz * A.cr
        local f = sqrt((u / A.a) ^ 2 + (v * A.a) ^ 2) / (A.R * (0.88 + 0.24 * vnoise(wx * 0.07, wz * 0.07, 310)))
        if f >= 1 then return nil end
        local fl = A.fy - 5 + floor(f * f * 13 + vnoise(wx * 0.15, wz * 0.15, 312) * 2.5)
        local top = A.fy + 2 + floor(A.ch * (sqrt(1 - f * f) ^ 0.7) + vnoise(wx * 0.1, wz * 0.1, 311) * 3)
        if top < fl + 4 then return nil end
        return fl, top, f, u, v
    end
    terrain.register_stage("rift_hollow_abyss", { order = 1250, scope = "chunk", run = function(s)
        local chunk, x0, z0 = s.chunk, s.x0, s.z0
        local cell = R.abyss_cell
        local ix0, iz0 = floor((x0 + 8) / cell), floor((z0 + 8) / cell)
        local list = {}
        for ix = ix0 - 1, ix0 + 1 do for iz = iz0 - 1, iz0 + 1 do
            local A = abyss_of(ix, iz)
            if A and math.abs(A.ox - (x0 + 8)) < A.R * A.a * 1.6 + 16 and math.abs(A.oz - (z0 + 8)) < A.R * A.a * 1.6 + 16 then list[#list + 1] = A end
        end end
        if #list == 0 then return end
        local X = abyss_ids(); local B = X.B
        local function put(lx, y, lz, id) if id and y >= 1 and y < 120 then chunk:set_block(lx, y, lz, id) end end
        for _, A in ipairs(list) do
            local LV = A.fy - 1                                                   -- the lava's surface
            local wfx, wfz = {}, {}
            for k = 0, 1 do                                                         -- two waterfalls, off the ledges
                local ang = A.wf + k * 3.4
                wfx[k + 1], wfz[k + 1] = A.ox + cos(ang) * A.R * 0.8, A.oz + sin(ang) * A.R * 0.8
            end
            for lx = 0, 15 do for lz = 0, 15 do
                local wx, wz = x0 + lx, z0 + lz
                local fl, top, f, u, v = shape(A, wx, wz)
                -- the bastion's platform overrides the floor under it
                local bdx, bdz = wx - A.bx, wz - A.bz
                local in_bastion = math.abs(bdx) <= 5 and math.abs(bdz) <= 5
                local PL = A.fy + 1
                if fl then
                    for y = fl + 1, top do put(lx, y, lz, 0) end                      -- the hollow itself
                    -- floor: lava lake in the basin, moss and stone on the ledges, a ring of obsidian where they meet
                    if fl < LV then
                        for y = fl + 1, LV do put(lx, y, lz, X.lava) end
                        put(lx, fl, lz, X.obsidian)
                    elseif fl <= LV + 1 and f > 0.4 then
                        put(lx, fl, lz, X.obsidian)
                    else
                        put(lx, fl, lz, (H(wx, wz, 313) > 0.45) and B.moss or X.stone)
                        local hh = H(wx, wz, 314)
                        if hh > 0.93 and fl + 1 < top then put(lx, fl + 1, lz, (f < 0.8) and X.chot or B.cluster)       -- crystal clusters on the ledges (the lava lights the near ones)
                        elseif hh < 0.045 and f > 0.5 and fl + 1 < top and X.spore then put(lx, fl + 1, lz, X.spore) end
                    end
                    -- steam where the lava meets the ledges
                    if fl >= LV - 1 and fl <= LV + 2 and f > 0.4 and f < 0.62 and H(wx, wz, 315) > 0.7 then
                        for y = LV + 1, LV + 3 do put(lx, y, lz, B.mist) end
                    end
                    -- stalactites, with a glowing tip
                    if H(wx, wz, 316) > 0.93 then
                        local len = 1 + floor(H(wx, wz, 317) * 6)
                        for k = 0, len - 1 do put(lx, top - k, lz, (k == len - 1 and len >= 3) and B.glow or B.rs) end
                    end
                    -- veins of Rift Crystal Ore in the ceiling and the walls
                    if vnoise(wx * 0.18, wz * 0.18 + 40, 318) > 0.74 then local o = (f < 0.7 and X.ohot) or X.ore; put(lx, top + 1, lz, o); put(lx, top + 2, lz, o) end
                    if f > 0.8 and H(wx, wz, 319) > 0.88 then put(lx, fl + 1 + floor(H(wx, wz, 320) * 4), lz, X.ore) end
                    -- the rope bridge across the lake: three planks wide, rails and posts
                    if math.abs(v) <= 1.5 and f < 0.82 then
                        local yb = A.fy + 3
                        if yb > fl then
                            put(lx, yb, lz, B.plank)
                            if math.abs(v) > 0.9 then
                                if floor(u) % 8 == 0 then for k = 1, 4 do put(lx, yb + k, lz, B.post) end
                                    put(lx, yb + 5, lz, X.lantern or X.torch)
                                elseif floor(u) % 2 == 0 then put(lx, yb + 1, lz, B.rail) end
                            end
                        end
                    end
                    -- waterfalls: a curtain from the ceiling to a little pool at the foot
                    for k = 1, 2 do
                        local dd = sqrt((wx - wfx[k]) ^ 2 + (wz - wfz[k]) ^ 2)
                        if dd < 1.0 then
                            for y = fl + 1, top do chunk:set_block_with_meta(lx, y, lz, B.fwater, 8) end
                        elseif dd < 3.6 and fl >= LV + 1 then
                            put(lx, fl, lz, X.water)
                        elseif dd >= 3.6 and dd < 4.4 and H(wx, wz, 340) > 0.8 and X.lantern then
                            put(lx, fl + 1, lz, B.post); put(lx, fl + 2, lz, X.lantern)               -- lanterns round the pool, so the fall can be seen
                        elseif dd < 5 and H(wx, wz, 321) > 0.6 then
                            put(lx, fl + 1, lz, B.mist); put(lx, fl + 2, lz, B.mist)
                        end
                    end
                    -- steam vents: cracked basalt that breathes steam
                    if f > 0.4 and f < 0.78 and fl >= LV + 1 and H(wx, wz, 330) > 0.985 then
                        put(lx, fl, lz, X.vent)
                        for y = fl + 1, fl + 4 do put(lx, y, lz, B.mist) end
                    end
                    -- giant glowing mushrooms on the damp ledges (kept inside the chunk so their caps don't cross its edge)
                    if f > 0.5 and f < 0.88 and fl >= LV + 1 and lx >= 3 and lx <= 12 and lz >= 3 and lz <= 12 and H(wx, wz, 331) > 0.992 and X.mstem then
                        local th = 3 + floor(H(wx, wz, 332) * 4)
                        if fl + th + 2 < top then
                            for t = 1, th do put(lx, fl + t, lz, X.mstem) end
                            for cx = -2, 2 do for cz = -2, 2 do
                                if math.abs(cx) + math.abs(cz) <= 3 then put(lx + cx, fl + th + 1, lz + cz, X.mcap) end
                                if math.abs(cx) + math.abs(cz) <= 1 then put(lx + cx, fl + th + 2, lz + cz, X.mcap) end
                            end end
                        end
                    end
                    -- the lava fall: a column of lava off a ledge, with a basalt apron where it lands
                    local lfx, lfz = A.ox + cos(A.lf) * A.R * 0.82, A.oz + sin(A.lf) * A.R * 0.82
                    local ld = sqrt((wx - lfx) ^ 2 + (wz - lfz) ^ 2)
                    if ld < 1.3 and X.lava then
                        for y = fl + 1, top do put(lx, y, lz, X.lava) end
                    elseif ld < 2.6 then
                        put(lx, fl, lz, X.obsidian)
                    end
                end
                -- the sunken bastion: a ruined square keep on a paved platform, torches, a chest
                if in_bastion and top then
                    for y = PL + 1, PL + 9 do put(lx, y, lz, 0) end
                    for y = PL - 6, PL - 1 do put(lx, y, lz, X.stone) end
                    put(lx, PL, lz, B.rb)
                    local edge = math.abs(bdx) == 5 or math.abs(bdz) == 5
                    local door = bdz == -5 and math.abs(bdx) <= 1
                    if edge and not door then
                        local hh = 6 - floor(vnoise(wx * 0.5, wz * 0.5, 322) * 4)
                        for k = 1, hh do put(lx, PL + k, lz, (H(wx, wz + k, 323) > 0.6) and B.rm or B.rb) end
                    elseif not edge and math.abs(bdx) == 4 and math.abs(bdz) == 4 and X.torch then
                        put(lx, PL + 1, lz, B.key); put(lx, PL + 2, lz, X.lantern or X.torch)
                    elseif bdx == 0 and bdz == 2 and B.mk_abyss then
                        put(lx, PL + 1, lz, B.mk_abyss)                                   -- the loot chest (a marker: filled when you come near)
                    end
                end
                -- the molten forge: a furnace of brick round a pool of lava, a chimney, hot basalt, lanterns on posts
                local fdx, fdz = wx - A.fx, wz - A.fz
                if top and math.abs(fdx) <= 4 and math.abs(fdz) <= 4 then
                    local PLf = A.fy + 1
                    local adx, adz = math.abs(fdx), math.abs(fdz)
                    for y = PLf + 1, PLf + 10 do put(lx, y, lz, 0) end
                    for y = PLf - 6, PLf - 1 do put(lx, y, lz, X.stone) end
                    put(lx, PLf, lz, B.rb)
                    if adx <= 1 and adz <= 1 then
                        if adx == 1 or adz == 1 then put(lx, PLf + 1, lz, B.rb); put(lx, PLf + 2, lz, B.rb)
                        else put(lx, PLf, lz, X.obsidian); put(lx, PLf + 1, lz, X.lava) end
                    end
                    if fdz == 4 then for k = 1, 4 do put(lx, PLf + k, lz, (H(wx, wz + k, 333) > 0.6) and B.rm or B.rb) end end
                    if fdz == 4 and fdx == 0 then for k = 5, 9 do put(lx, PLf + k, lz, B.rb) end end
                    if adx == 4 and fdz ~= 4 then for k = 1, 2 do put(lx, PLf + k, lz, B.rb) end end
                    if adx == 3 and adz == 3 then put(lx, PLf + 1, lz, B.post); put(lx, PLf + 2, lz, B.post); put(lx, PLf + 3, lz, X.lantern or X.torch) end
                    if adx == 2 and fdz == -3 then put(lx, PLf + 1, lz, X.vent) end
                end
                -- the great crystal geode: a hollow dome of raw crystal with a pedestal and a crystal inside, an opening on one side
                local gdx, gdz = wx - A.gx, wz - A.gz
                if top and gdx * gdx + gdz * gdz <= 49 then
                    local PL2 = A.fy + 2
                    local cy = PL2 + 3
                    for y = PL2 - 6, PL2 - 1 do put(lx, y, lz, X.stone) end
                    if gdx * gdx + gdz * gdz <= 20 then put(lx, PL2 - 1, lz, B.rb) end
                    for y = PL2, PL2 + 10 do
                        local d3 = sqrt(gdx * gdx + gdz * gdz + (y - cy) ^ 2)
                        if d3 <= 6.3 then
                            local door = math.abs(gdx) <= 1 and gdz < 0 and y <= PL2 + 3
                            if d3 > 4.6 and not door then put(lx, y, lz, (H(wx, y, 334) > 0.7) and (X.ohot or X.geode) or X.geode)
                            else put(lx, y, lz, 0) end
                        end
                    end
                    if gdx == 0 and gdz == 0 then
                        if B.ped_ok then put(lx, PL2, lz, B.ped) end
                        put(lx, PL2 + 1, lz, X.chot)
                    elseif math.abs(gdx) == 2 and math.abs(gdz) == 2 then put(lx, PL2, lz, X.chot) end
                end
            end end
        end
    end })
end

-- The Aether Jelly-Drifter (mob, drops, spawn eggs)
local jok, jerr = pcall(dofile, g_CurrentModPath .. "/jelly.lua")
if not jok then print("[Rift] jelly.lua failed: " .. tostring(jerr)) end
