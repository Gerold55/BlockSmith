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
R.castle_chance = R.castle_chance or 0.3   -- the share of islands that are big, with a ruined castle
R.cloud_y = R.cloud_y or 22           -- the sea of cloud under the islands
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
block("cluster", "rift_cluster.png", { description = "Rift Crystal Cluster", model = "rift_cluster", hardness = 1.5, light = 8, light_color = { 0.6, 0.35, 1 },
    transparent = true, drops = "rift:rift_crystal" })
-- The portal's picture is a strip of 8 frames, the charging one 6: the engine plays them (animation = { frame_time }).
engine.register_block("rift:portal", 1, 1, 1, "rift_portal.png", nil, { description = "Rift Portal", transparent = true, walkable = false, hardness = -1,
    light = 11, light_color = { 0.55, 0.35, 1 }, in_creative = false, behavior = "solid", animation = { frame_time = 0.12 } })
-- Between dormant and active: the frame is waking, the opening crackles. It is not a portal yet: nothing travels through it.
engine.register_block("rift:portal_charging", 1, 1, 1, "rift_portal_charging.png", nil, { description = "Rift Portal (waking)", transparent = true, walkable = false, hardness = -1,
    light = 7, light_color = { 0.5, 0.3, 0.95 }, in_creative = false, behavior = "solid", animation = { frame_time = 0.08 } })
-- The sea of cloud under the islands: soft, see-through, you fall through it
engine.register_block("rift:cloud", 1, 1, 1, "rift_cloud.png", nil, { description = "Rift Cloud", transparent = true, walkable = false, hardness = 0.2,
    light = 10, light_color = { 0.85, 0.7, 1 }, behavior = "solid", animation = { frame_time = 0.5 } })

-- Falling water: a see-through curtain with a flowing picture (you fall through it). Mist hangs where it lands. Glowrock lights the undersides.
engine.register_block("rift:waterfall", 1, 1, 1, "rift_waterfall.png", nil, { description = "Rift Waterfall", transparent = true, walkable = false, hardness = -1,
    light = 2, in_creative = false, behavior = "solid", animation = { frame_time = 0.07 } })
engine.register_block("rift:mist", 1, 1, 1, "rift_mist.png", nil, { description = "Rift Mist", transparent = true, walkable = false, hardness = -1,
    light = 3, light_color = { 0.8, 0.8, 1 }, in_creative = false, behavior = "solid", animation = { frame_time = 0.4 } })
engine.register_block("rift:foam", 1, 1, 1, "rift_foam.png", nil, { description = "Rift Foam", transparent = true, walkable = false, hardness = -1,
    light = 6, light_color = { 0.85, 0.9, 1 }, in_creative = false, behavior = "solid", animation = { frame_time = 0.3 } })
engine.register_block("rift:beam", 1, 1, 1, "rift_beam.png", nil, { description = "Rift Beacon Beam", transparent = true, walkable = false, hardness = -1,
    light = 15, light_color = { 0.75, 0.5, 1 }, in_creative = false, behavior = "solid", animation = { frame_time = 0.12 } })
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
    for _, k in ipairs({ "castle", "tower" }) do MARK[k] = structures_lib._marker_name("loot:rift:chests/" .. k) end
end
if loot_ok and loot and loot.register then
    loot.register("rift:chests/castle", { pools = {
        { rolls = { 3, 5 }, entries = {
            { item = "rift:rift_crystal", count = { 2, 5 }, weight = 12 }, { item = "bread", count = { 2, 5 }, weight = 10 },
            { item = "arrow", count = { 6, 16 }, weight = 8 }, { item = "ore_gold", count = { 1, 3 }, weight = 6 },
            { item = "ore_diamond", count = { 1, 2 }, weight = 2 }, { item = "rift:riftstone_bricks", count = { 4, 12 }, weight = 6 }, { empty = true, weight = 4 } } },
        { chance = 0.35, rolls = 1, entries = { { item = "rift:rift_core", weight = 1 } } } } })
    loot.register("rift:chests/tower", { pools = {
        { rolls = { 1, 3 }, entries = {
            { item = "rift:rift_crystal", count = { 1, 3 }, weight = 10 }, { item = "arrow", count = { 4, 10 }, weight = 8 },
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
R.biome_names = { "lush", "lush", "lush", "snow", "desert", "jungle", "birch", "crystal", "badlands" }

-- The island of a cell (or nil). Everything about it is a pure function of the cell, so a chunk can ask about its neighbours' islands.
-- Big islands (castle = true) carry a ruined castle; the others pillars and trees.
local function island_of(cx, cz)
    local sz = R.cell
    if cx == 0 and cz == 0 then return { ox = 0, oz = 0, R = 15, top = 80, T = 9, spawn = true, cx = cx, cz = cz } end
    if H(cx, cz, 1) > R.island_chance then return nil end
    local I = { cx = cx, cz = cz }
    I.castle = H(cx, cz, 14) < R.castle_chance
    -- sizes from a handful of blocks to a whole castle: tiny rocks, small, medium and large islands
    local sc = H(cx, cz, 16)
    if I.castle then I.R = 21 + H(cx, cz, 4) * 8
    elseif sc < 0.28 then I.R = 3 + H(cx, cz, 4) * 3
    elseif sc < 0.6 then I.R = 6 + H(cx, cz, 4) * 5
    else I.R = 11 + H(cx, cz, 4) * 8 end
    I.biome = R.biome_names[1 + math.floor(H(cx, cz, 17) * #R.biome_names)]
    if I.R >= 6.5 and H(cx, cz, 18) < 0.55 then I.relic = ({ "cabin", "well", "road", "cabin", "arch" })[1 + math.floor(H(cx, cz, 19) * 5)] end
    I.rx, I.rz = math.floor((H(cx, cz, 23) - 0.5) * I.R * 0.7), math.floor((H(cx, cz, 24) - 0.5) * I.R * 0.7)
    I.ox = cx * sz + sz // 2 + math.floor((H(cx, cz, 2) - 0.5) * 18)
    I.oz = cz * sz + sz // 2 + math.floor((H(cx, cz, 3) - 0.5) * 18)
    if math.sqrt(I.ox * I.ox + I.oz * I.oz) < I.R + 24 then return nil end       -- keep clear of the spawn island
    I.top = R.min_y + math.floor(H(cx, cz, 5) * (R.max_y - R.min_y)) + (I.castle and 6 or 0)
    I.T = 4 + I.R * (0.5 + H(cx, cz, 6) * 0.9)
    I.pool = (I.castle or H(cx, cz, 7) > 0.5) and I.R > 9
    I.fall = H(cx, cz, 8) * math.pi * 2
    I.gate = H(cx, cz, 15) * math.pi * 2
    I.ruin = (not I.castle) and I.R > 7 and H(cx, cz, 9) > 0.55
    I.crystals = H(cx, cz, 13) > 0.4
    return I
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

-- Little satellite rocks drifting round the main island of a cell: two per cell at most, 2..5 blocks wide
local function satellites(cx, cz)
    local out = {}
    for k = 1, 2 do
        if H(cx, cz, 140 + k) < 0.7 then
            local sz = R.cell
            local I = { cx = cx * 31 + k * 7919 + 1, cz = cz * 17 + k * 104729 + 3, satellite = true }
            I.R = 2.5 + H(cx, cz, 143 + k) * 3
            I.ox = cx * sz + math.floor(H(cx, cz, 145 + k) * sz)
            I.oz = cz * sz + math.floor(H(cx, cz, 147 + k) * sz)
            if math.sqrt(I.ox * I.ox + I.oz * I.oz) > 40 then
                I.top = R.min_y - 10 + math.floor(H(cx, cz, 149 + k) * (R.max_y - R.min_y + 30))
                I.T = 3 + I.R * 1.2
                I.biome = R.biome_names[1 + math.floor(H(cx, cz, 151 + k) * #R.biome_names)]
                I.fall, I.gate, I.rx, I.rz = 0, 0, 0, 0
                out[#out + 1] = I
            end
        end
    end
    return out
end

R.island_of = island_of          -- (for tools and tests: where is the island of a cell)

local ids
local function load_ids()
    if ids then return ids end
    local function id(n) return engine.get_block_id(n) end
    ids = { grass = id("grass"), dirt = id("dirt"), stone = id("stone"), water = id("water"), log = id("log_oak"), leaves = id("leaves_oak"),
        rs = id("rift:riftstone"), rm = id("rift:riftstone_mossy"), rb = id("rift:riftstone_bricks"), key = id("rift:keystone"),
        cluster = id("rift:cluster"), ped = id("rift:pedestal"), cloud = id("rift:cloud"), wfall = id("rift:waterfall"), foam = id("rift:foam"), beam = id("rift:beam"), mist = id("rift:mist"),
        glow = id("rift:glowrock"), mk_castle = MARK.castle and id(MARK.castle), mk_tower = MARK.tower and id(MARK.tower) }
    -- the ground of each kind of island (a block that doesn't exist in this game falls back to the next name, then to stone)
    local function pick(...) for _, n in ipairs({ ... }) do local i = id(n); if i and i ~= 0 then return i end end return ids.stone end
    local function tree(logn, leafn, lo, hi) return { log = pick(logn), leaves = leafn and pick(leafn) or nil, lo = lo, hi = hi } end
    ids.wall, ids.wall2, ids.plank = pick("cobblestone", "stone_bricks", "stone"), pick("mossy_cobblestone", "cobblestone", "stone"), pick("planks_oak", "log_oak")
    ids.path, ids.torch = pick("gravel", "cobblestone"), id("torch")
    ids.bio = {
        lush     = { top = ids.grass, sub = ids.dirt, tree = tree("log_oak", "leaves_oak", 3, 5), tree_p = 0.012 },
        snow     = { top = pick("snow_block", "grass"), sub = ids.dirt, tree = tree("log_spruce", "leaves_spruce", 4, 7), tree_p = 0.014 },
        desert   = { top = pick("sand"), sub = pick("sand"), tree = tree("cactus", nil, 2, 4), tree_p = 0.012 },
        jungle   = { top = ids.grass, sub = ids.dirt, tree = tree("log_jungle", "leaves_jungle", 5, 8), tree_p = 0.02 },
        birch    = { top = ids.grass, sub = ids.dirt, tree = tree("log_birch", "leaves_birch", 4, 6), tree_p = 0.014 },
        crystal  = { top = ids.rm, sub = ids.rs, tree = nil, tree_p = 0, crystals = 0.04 },
        badlands = { top = pick("red_sand", "sand"), sub = pick("terracotta", "clay", "dirt"), tree = tree("dead_bush", nil, 1, 1), tree_p = 0.02 },
    }
    return ids
end

local function generate_rift(chunk, cx, cz, seed)
    local B = load_ids()
    local sz = R.cell
    local gx0, gz0 = cx * 16, cz * 16
    local cell_x0, cell_z0 = math.floor(gx0 / sz), math.floor(gz0 / sz)
    local isl = {}
    for ix = cell_x0 - 1, cell_x0 + 1 do for iz = cell_z0 - 1, cell_z0 + 1 do
        local i = island_of(ix, iz); if i then isl[#isl + 1] = i end
        for _, sat in ipairs(satellites(ix, iz)) do isl[#isl + 1] = sat end
    end end
    local function put(x, y, z, b) if y >= 0 and y < 256 then chunk:set_block(x, y, z, b) end end
    for x = 0, 15 do for z = 0, 15 do
        local wx, wz = gx0 + x, gz0 + z
        -- the sea of cloud, rolling a little
        -- billowing: broad swells plus round puffs on top (the square of the noise makes bumps with flat valleys between them)
        local pf = vnoise(wx * 0.07, wz * 0.07, 83)
        -- wide banks with clear gaps between them, instead of one carpet: thickness fades to nothing where the noise is low
        local bank = math.max(0, vnoise(wx * 0.018, wz * 0.018, 85) - 0.28) / 0.72
        local cthick = math.floor((2 + vnoise(wx * 0.025, wz * 0.025, 81) * 6 + pf * pf * 9 + vnoise(wx * 0.17, wz * 0.17, 82) * 2.5) * (bank ^ 0.6) + 0.5)
        local cloud_top = R.cloud_y + math.max(cthick, 3)           -- (the waterfalls always land at least this high)
        if cthick >= 1 then for y = R.cloud_y, R.cloud_y + cthick do put(x, y, z, B.cloud) end end
        -- fog: a deep, uneven haze above the sea that thickens downwards, so the far islands fade into it
        for y = R.cloud_y + cthick + 1, R.cloud_y + cthick + 26 do
            local dens = vnoise(wx * 0.045 + y * 0.03, wz * 0.045 - y * 0.02, 86) * (1 - (y - R.cloud_y - cthick) / 28) * 1.25
            if dens > 0.55 and H(wx, wz + y * 13, 87) > 0.25 then put(x, y, z, B.mist) end
        end
        local wf_col, wf_I = false, nil
        for _, I in ipairs(isl) do
            local dx, dz = wx - I.ox, wz - I.oz
            local d = math.sqrt(dx * dx + dz * dz)
            local Re = I.R * (0.85 + 0.3 * vnoise(wx * 0.12, wz * 0.12, 21))
            if I.spawn then Re = I.R end
            if d <= Re then
                local f = d / Re
                local surf = I.top + (I.spawn and 0 or math.floor(vnoise(wx * 0.09, wz * 0.09, 22) * 3 - 1))
                local depth = math.floor(I.T * (1 - f) ^ 1.3) + 2
                local pool = I.pool and f < 0.3
                -- the body: riftstone below, a skin of dirt, grass on top
                for y = surf - depth, surf - 3 do
                    put(x, y, z, (H(wx, wz * 7 + y, 31) > 0.82) and B.rm or B.rs)
                end
                local P = B.bio[I.biome or "lush"]
                put(x, surf - 2, z, P.sub); put(x, surf - 1, z, P.sub)
                -- the underside: glowing riftstone set in the rock, and hanging spikes of it, so the bottoms are lit
                local under = surf - depth
                if H(wx, wz, 120) > 0.88 then put(x, under, z, B.glow) end
                if f < 0.8 and H(wx, wz, 121) > 0.93 then
                    local len = 2 + math.floor(H(wx, wz, 122) * 5)
                    for k = 1, len do put(x, under - k, z, k == len and B.glow or B.rs) end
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
                    if I.relic and f < 0.85 then
                        local rdx, rdz = dx - I.rx, dz - I.rz
                        local rel = I.relic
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
                        end
                    end
                end
                -- ruins: pillars standing in a ring
                if I.ruin and not I.spawn then
                    for k = 0, 4 do
                        local a = H(I.cx, I.cz, 50) * 6.28 + k * 1.2566
                        local px, pz = math.floor(I.ox + math.cos(a) * I.R * 0.55 + 0.5), math.floor(I.oz + math.sin(a) * I.R * 0.55 + 0.5)
                        if wx == px and wz == pz then
                            local h = 3 + math.floor(H(I.cx, I.cz, 60 + k) * 7)
                            for y = surf + 1, surf + h do put(x, y, z, (H(wx, y, 61) > 0.7) and B.rm or B.rb) end
                            put(x, surf + h + 1, z, B.key)
                        end
                    end
                end
                -- a ruined castle on the big islands
                if I.castle and f < 0.95 then
                    local h, floor_, windows, chest = castle_at(I, dx, dz, wx, wz)
                    if floor_ then put(x, surf, z, B.rb) end
                    if chest and R.castle_loot then local mk = chest == "castle" and B.mk_castle or B.mk_tower; if mk then put(x, surf + 1, z, mk) end end
                    for k = 1, h do
                        local skip = windows and (k == 5 or k == 6) and ((wx * 3 + wz * 2) % 5 == 0)
                        if not skip then put(x, surf + k, z, (H(wx, surf + k * 3 + wz, 61) > 0.62) and B.rm or B.rb) end
                    end
                    if h >= 12 and H(wx, wz, 62) > 0.93 then put(x, surf + h + 1, z, B.key) end
                end
                -- a waterfall: the pool is channelled to the rim (3 wide) and pours off the edge
                if I.pool then
                    local ang = math.atan(dz, dx)
                    local dd = ((ang - I.fall + math.pi) % (2 * math.pi)) - math.pi
                    if math.abs(dd) < 1.2 and d * math.abs(math.sin(dd)) < 2.2 and f > 0.28 and not I.castle then put(x, surf, z, B.water)
                    elseif math.abs(dd) < 1.2 and d * math.abs(math.sin(dd)) < 2.2 and f > 0.8 then put(x, surf, z, B.water) end
                end
            elseif I.pool and d <= Re + 3 then
                local ang = math.atan(dz, dx)
                local dd = ((ang - I.fall + math.pi) % (2 * math.pi)) - math.pi
                if math.abs(dd) < 1.2 and d * math.abs(math.sin(dd)) < 2.2 then
                    local surf = I.top + math.floor(vnoise(wx * 0.09, wz * 0.09, 22) * 3 - 1)
                    for y = cloud_top - 3, surf do put(x, y, z, B.wfall) end                      -- all the way down into the clouds
                    wf_col = true; wf_I = I
                    put(x, cloud_top + 1, z, B.foam)                                               -- froth where it hits the cloud
                    if H(wx, wz, 130) > 0.4 then put(x, cloud_top + 2, z, B.foam) end
                end
            end
        end
        -- mist where the waterfalls land: a veil over the cloud around each fall's foot
        if not wf_col then
            for _, I in ipairs(isl) do
                if I.pool then
                    local bx = I.ox + math.cos(I.fall) * (I.R * 1.0 + 2)
                    local bz = I.oz + math.sin(I.fall) * (I.R * 1.0 + 2)
                    local dm = math.sqrt((wx - bx) ^ 2 + (wz - bz) ^ 2)
                    if dm < 6.5 then
                        local hgt = math.floor(4.5 * (1 - dm / 6.5)) + 1
                        local foam_h = (dm < 4.2 and H(wx, wz, 131) > 0.35) and 1 or 0           -- a ragged ring of froth round the foot
                        if foam_h == 1 then put(x, cloud_top + 1, z, B.foam) end
                        for y = cloud_top + 1 + foam_h, cloud_top + hgt + foam_h do put(x, y, z, B.mist) end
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
        -- loose pieces of old stonework drifting in the sky
        for ix = cell_x0 - 1, cell_x0 + 1 do for iz = cell_z0 - 1, cell_z0 + 1 do
            for k = 1, 3 do
                local sz2 = 2 + math.floor(H(ix, iz, 70 + k) * 3)
                local bx = ix * sz + math.floor(H(ix, iz, 80 + k) * sz)
                local bz = iz * sz + math.floor(H(ix, iz, 90 + k) * sz)
                local by = R.min_y - 10 + math.floor(H(ix, iz, 100 + k) * (R.max_y - R.min_y + 50))
                if wx >= bx and wx < bx + sz2 and wz >= bz and wz < bz + sz2 then
                    for y = by, by + sz2 - 1 do put(x, y, z, (H(wx, y, 110) > 0.7) and B.rm or B.rb) end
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
-- (the portal block's metadata says which way it faces: 0 along x, 1 along z)
local function fx(name, x, y, z, amount, face)
    if not (particles and particles.spawn) then return end
    local ox, oz = 0.5, 0.5
    if face then
        local meta = engine.get_metadata and engine.get_metadata(x, y, z) or 0
        local side = (math.random() < 0.5 and -1 or 1) * (0.55 + math.random() * 0.3)
        if meta == 1 then ox = 0.5 + side else oz = 0.5 + side end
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
    -- spray rising from the mist where a waterfall lands, and drops flying off the falling water itself
    particles.register_ambient({ nodenames = { "rift:mist" }, action = function(x, y, z)
        if math.random() < 0.6 then fx("rift:spray", x, y, z, 1) end
    end })
    -- glowing bubbles drift up beside the falls and round the froth
    particles.register_ambient({ nodenames = { "rift:waterfall", "rift:foam" }, action = function(x, y, z)
        if math.random() < 0.35 then fx("rift:bubble", x, y, z, 1) end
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
        if engine.get_block_name(x, y, z) == "rift:portal_charging" then engine.set_block_meta(x, y, z, "rift:portal", ax == "x" and 0 or 1) end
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
local RIFT_LOOK = { tint = { 0.6, 0.18, 0.95, 0.7 }, fog = { 0.34, 0.2, 0.62 }, sun = { 0.75, 0.55, 1 }, ambient = { 0.85, 0.72, 1.0 }, ambient_intensity = 1.6, min_light = 0.4 }
local have_sc = skycolors and skycolors.register_dimension
if have_sc then skycolors.register_dimension("rift:rift", RIFT_LOOK) end
function R.apply_sky(inside)
    if not sky then return end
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
        if sky.set_aurora then sky.set_aurora({ strength = 0, fade = 2 }) end
        if sky.set_stars then sky.set_stars(0.06) end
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
        if (not engine.is_server or not engine.is_server()) and dimensions.current() == "rift:rift" then R.apply_sky(true) end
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
