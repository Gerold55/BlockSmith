-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- Blocks, items and recipes of the Prism Chasm. (Runs in the world generator too, which needs the block ids.)
-- Picture files are prism_<name>.png, made by tools/make_textures.py.
local function box(from, to, faces) return { from = from, to = to, faces = faces } end
local function all(tex) local f = {}; for _, s in ipairs({ "north", "east", "south", "west", "up", "down" }) do f[s] = { texture = tex } end return f end
local function tops(top, side) return { north = { texture = side }, east = { texture = side }, south = { texture = side }, west = { texture = side }, up = { texture = top }, down = { texture = side } } end
local function model(id, textures, elements) engine.register_model(id, { textures = textures, elements = elements }) end

local function solid(name, desc, tex, extra)
    local p = { description = desc, hardness = 2.0, tool = "pickaxe", behavior = "solid", transparent = false, walkable = true }
    for k, v in pairs(extra or {}) do p[k] = v end
    engine.register_block("prism:" .. name, 1, 1, 1, tex, nil, p)
end
local function item(name, desc, tex, extra)
    local p = { description = desc, inventory_image = tex }
    for k, v in pairs(extra or {}) do p[k] = v end
    engine.register_block("prism:" .. name, 1, 1, 1, tex, nil, p)
end
local function T(n) return "prism_" .. n .. ".png" end

-- Which blocks light passes through freely (the rays, shafts and beams are light themselves). Shared by the portal, the lenses and the Sun Magnifier.
PRISM = PRISM or {}
PRISM.light_blocks = { air = true, ["prism:shaft"] = true, ["prism:shaft_rose"] = true, ["prism:shaft_violet"] = true, ["prism:shaft_blue"] = true, ["prism:shaft_cyan"] = true,
    ["prism:shaft_green"] = true, ["prism:beam"] = true, ["prism:beam_1"] = true, ["prism:beam_2"] = true, ["prism:beam_3"] = true }
function PRISM.is_light(n) return n ~= nil and (PRISM.light_blocks[n] == true or n:sub(1, 10) == "prism:ray_") end
function PRISM.is_beam(n) return n == "prism:beam" or (n ~= nil and n:sub(1, 12) == "prism:beam_1") or n == "prism:beam_2" or n == "prism:beam_3" end

-- ---- stone and sand ----------------------------------------------------------------------------------------------------------
solid("stone", "Prism-Stone", T("stone"), { groups = { stone = 1, prism = 1 } })
solid("tile", "Prism-Stone Tile", T("tile"), { groups = { stone = 1, prism = 1 } })
solid("limestone", "Carved Limestone", T("limestone"), { groups = { stone = 1, prism = 1 } })
solid("travertine", "Travertine", T("travertine"), { groups = { stone = 1, prism = 1 } })
solid("pearl_sand", "Pearl Sand", T("pearl_sand"), { hardness = 0.6, tool = "shovel", groups = { sand = 1 } })
solid("marble", "White Marble", T("marble"), { groups = { stone = 1, prism = 1 } })
solid("slate", "Dark Slate", T("slate"), { hardness = 2.5, groups = { stone = 1, prism = 1 } })
solid("bio_root_stone", "Bio-Roots", T("bio_root_stone"), { hardness = 1.5, light = 3, light_color = { 0.6, 0.35, 0.9 }, groups = { prism = 1 } })
solid("void_quartz", "Void Quartz", T("void_quartz"), { hardness = 3.0, harvest_level = 2, light = 5, light_color = { 0.55, 0.3, 1 }, groups = { prism = 1 } })
solid("bronze", "Bronze Trim", T("bronze"), { hardness = 2.5, groups = { metal = 1, prism = 1 } })
solid("moss_brick", "Luminous Moss-Brick", T("moss_brick"), { hardness = 1.8, light = 6, light_color = { 0.45, 1.0, 0.75 }, groups = { stone = 1, prism = 1 } })
engine.register_block("prism:moss", 1, 1, 1, { top = T("moss"), bottom = T("slate"), sides = T("moss_side") }, nil,
    { description = "Luminous Moss", hardness = 0.8, tool = "shovel", behavior = "solid", walkable = true, light = 4, light_color = { 0.4, 0.95, 0.7 }, groups = { dirt = 1, prism = 1 } })

-- ---- glass (all see-through, all drop themselves) ----------------------------------------------------------------------------
local function glass(name, desc, tex, light, color)
    engine.register_block("prism:" .. name, 1, 1, 1, tex, nil, { description = desc, hardness = 0.4, transparent = true, walkable = true, behavior = "solid",
        light = light, light_color = color, drops = "prism:" .. name, groups = { glass = 1, prism = 1 }, sound = "glass" })
end
glass("refracting", "Refracting Prism-Stone", T("refracting"), 5, { 0.85, 0.9, 1.0 })
glass("gilded_glass", "Gilded Prism-Glass", T("gilded_glass"), 0, nil)
glass("solar_glass", "Solar Glass", T("solar_glass"), 8, { 1.0, 0.85, 0.5 })
glass("aqua_glass", "Aqua Glass", T("aqua_glass"), 3, { 0.5, 0.85, 1.0 })
-- the cascade: the white-blue curtain of a waterfall off a floating island (a see-through, glowing block you can walk through; the water starts at its foot)
engine.register_block("prism:cascade", 1, 1, 1, T("cascade"), nil, { description = "Cascade", hardness = -1, transparent = true, walkable = false, selectable = false, behavior = "solid",
    light = 6, light_color = { 0.7, 0.95, 1.0 }, groups = { prism = 1 } })
-- the ceiling lenses are made of stained glass: six hues that glow (the roof is solid rock; these panes are what the light-wells shine through)
local LENS = { rose = { 1.0, 0.6, 0.85 }, violet = { 0.7, 0.55, 1.0 }, blue = { 0.5, 0.7, 1.0 }, cyan = { 0.4, 1.0, 0.95 }, green = { 0.55, 1.0, 0.65 }, gold = { 1.0, 0.85, 0.45 } }
for hue, col in pairs(LENS) do
    engine.register_block("prism:lens_" .. hue, 1, 1, 1, T("lens_" .. hue), nil, { description = "Stained Lens-Glass (" .. hue .. ")", hardness = 0.6, walkable = true, behavior = "solid",
        light = 12, light_color = col, drops = "prism:lens_" .. hue, groups = { glass = 1, prism = 1 }, sound = "glass" })
end

-- giant crystals (the big spikes of the chasm) and the sun shaft: see-through cubes
glass("crystal_amethyst", "Amethyst Prism Crystal", T("crystal_amethyst"), 10, { 0.75, 0.55, 1.0 })
glass("crystal_aqua", "Aqua Prism Crystal", T("crystal_aqua"), 10, { 0.45, 0.9, 1.0 })
glass("crystal_rose", "Rose Prism Crystal", T("crystal_rose"), 10, { 1.0, 0.6, 0.85 })
-- Sun Shaft: a see-through wall of drifting light. The plain one (gold) is what a Sun Magnifier burns; the chasm's skylights are rings of six hues stacked
-- up their height (rose, violet, blue, cyan, green, gold: a rainbow beam) so the light falling into the cavern is the picture's prismatic beams.
local SHAFT_LIGHT = { [""] = { 1.0, 0.95, 0.75 }, _rose = { 1.0, 0.72, 0.86 }, _violet = { 0.8, 0.68, 1.0 }, _blue = { 0.65, 0.8, 1.0 }, _cyan = { 0.6, 0.98, 1.0 }, _green = { 0.7, 1.0, 0.78 } }
for suf, col in pairs(SHAFT_LIGHT) do
    engine.register_block("prism:shaft" .. suf, 1, 1, 1, T("shaft" .. suf), nil, { description = "Sun Shaft", transparent = true, selectable = false, walkable = false, hardness = -1,
        light = suf == "" and 15 or 11, light_color = col, in_creative = false, behavior = "solid" })
end

-- The skylight plug: the roof of the chasm cannot be passed. Light comes through, nothing else does (unbreakable, cannot be selected).
engine.register_block("prism:skylight", 1, 1, 1, T("skylight"), nil, { description = "Skylight", transparent = true, selectable = false, walkable = true, hardness = -1,
    light = 15, light_color = { 1.0, 0.95, 0.8 }, in_creative = false, behavior = "solid" })

-- ---- the living wilderness ---------------------------------------------------------------------------------------------------
engine.register_block("prism:heartwood", 1, 1, 1, { top = T("heartwood_top"), bottom = T("heartwood_top"), sides = T("heartwood") }, nil,
    { description = "Vibrant Heartwood", hardness = 2.0, tool = "axe", rotation = "axis", behavior = "solid", walkable = true, light = 3, light_color = { 1.0, 0.75, 0.35 }, groups = { log = 1, wood = 1, prism = 1 } })
solid("gilded_canopy", "Gilded Leaves", T("gilded_canopy"), { hardness = 0.3, tool = "", transparent = true, tint = false, light = 4, light_color = { 1.0, 0.8, 0.3 }, groups = { prism = 1 } })
solid("cyan_canopy", "Cyan Foliage", T("cyan_canopy"), { hardness = 0.3, tool = "", transparent = true, tint = false, light = 3, light_color = { 0.4, 1.0, 0.9 }, groups = { prism = 1 } })
solid("violet_canopy", "Violet Foliage", T("violet_canopy"), { hardness = 0.3, tool = "", transparent = true, tint = false, light = 3, light_color = { 0.85, 0.45, 1.0 }, groups = { prism = 1 } })
engine.register_block("prism:dark_bark", 1, 1, 1, { top = T("dark_bark_top"), bottom = T("dark_bark_top"), sides = T("dark_bark") }, nil,
    { description = "Dark Striped Bark", hardness = 2.2, tool = "axe", rotation = "axis", behavior = "solid", walkable = true, light = 2, light_color = { 1.0, 0.7, 0.3 }, groups = { log = 1, wood = 1, prism = 1 } })
solid("amber_sap", "Amber Sap", T("amber_sap"), { hardness = 0.5, tool = "", transparent = true, light = 11, light_color = { 1.0, 0.7, 0.2 }, groups = { prism = 1 } })
solid("cap_magenta", "Magenta Giant Cap", T("cap_magenta"), { hardness = 0.4, tool = "axe", light = 7, light_color = { 0.95, 0.35, 0.85 }, groups = { prism = 1 } })
solid("cap_orange", "Amber Giant Cap", T("cap_orange"), { hardness = 0.4, tool = "axe", light = 7, light_color = { 1.0, 0.6, 0.2 }, groups = { prism = 1 } })
solid("cap_cyan", "Cyan Giant Cap", T("cap_cyan"), { hardness = 0.4, tool = "axe", light = 7, light_color = { 0.3, 0.9, 1.0 }, groups = { prism = 1 } })
solid("stem", "Giant Stem", T("stem"), { hardness = 0.5, tool = "axe", groups = { prism = 1 } })
model("prism_cross", { ["0"] = "prism_vine" }, { box({ 0, 0, 8 }, { 16, 16, 8 }, all("#0")), box({ 8, 0, 0 }, { 8, 16, 16 }, all("#0")) })
model("prism_roots_m", { ["0"] = "prism_roots" }, { box({ 0, 0, 8 }, { 16, 16, 8 }, all("#0")), box({ 8, 0, 0 }, { 8, 16, 16 }, all("#0")) })
model("prism_pod_m", { ["0"] = "prism_lantern_pod" }, { box({ 0, 0, 8 }, { 16, 16, 8 }, all("#0")), box({ 8, 0, 0 }, { 8, 16, 16 }, all("#0")) })
solid("vine", "Overgrowth Vine-Block", T("vine"), { hardness = 0.2, tool = "", model = "prism_cross", transparent = true, walkable = false, groups = { prism = 1 } })
solid("roots", "Hanging Bio-Roots", T("roots"), { hardness = 0.2, tool = "", model = "prism_roots_m", transparent = true, walkable = false, light = 6, light_color = { 0.4, 1.0, 0.9 }, groups = { prism = 1 } })
solid("lantern_pods", "Lantern Pods", T("lantern_pod"), { hardness = 0.2, tool = "", model = "prism_pod_m", transparent = true, walkable = false, light = 14, light_color = { 1.0, 0.85, 0.45 }, groups = { prism = 1 } })

-- ---- crystals ----------------------------------------------------------------------------------------------------------------
model("prism_cluster_m", { ["0"] = "prism_cluster" }, {
    box({ 6, 0, 6 }, { 10, 12, 10 }, all("#0")), box({ 3, 0, 8 }, { 6.5, 8, 11.5 }, all("#0")), box({ 9.5, 0, 3 }, { 13, 9, 6.5 }, all("#0")) })
solid("cluster", "Sun-Fused Prism Crystals", T("cluster"), { hardness = 1.5, model = "prism_cluster_m", transparent = true, light = 12, light_color = { 0.9, 0.85, 1.0 },
    drops = { { "prism:sun_crystal", 1, 3 } }, groups = { prism = 1 } })
item("sun_crystal", "Sun-Fused Crystal", T("sun_crystal"))
item("focus_lens", "Prism Focus Lens", T("focus_lens"))

-- ---- sun-beams, pylons, the lens socket --------------------------------------------------------------------------------------
-- The sunbeam over the portal is SOFT light: two boxes (one turned 45 degrees, so the column is round, not square) whose picture is bright in the middle and fades to nothing at
-- the edges, in four strengths: the beam is strongest at the pool and fades as it climbs into the sky (prism:beam, then beam_1 .. beam_3). No top or bottom: stacked
-- blocks make one unbroken column with no wall between them.
for tier = 0, 3 do
    local tex = tier == 0 and "prism_beam" or ("prism_beam" .. tier)
    local function face() local f = {}; for _, d in ipairs({ "north", "east", "south", "west" }) do f[d] = { texture = "#0", uv = { 0, 0, 16, 16 } } end return f end
    local a = box({ 2, 0, 2 }, { 14, 16, 14 }, face())
    local b = box({ 2.6, 0, 2.6 }, { 13.4, 16, 13.4 }, face()); b.rotation = { origin = { 8, 8, 8 }, axis = "y", angle = 45 }
    model("prism_beam" .. tier .. "_m", { ["0"] = tex }, { a, b })
    engine.register_block(tier == 0 and "prism:beam" or ("prism:beam_" .. tier), 1, 1, 1, T(tier == 0 and "beam" or ("beam" .. tier)), nil, { description = "Sunbeam", model = "prism_beam" .. tier .. "_m",
        transparent = true, blend = true, selectable = false, walkable = false, hardness = -1, light = ({ 15, 12, 9, 6 })[tier + 1], light_color = { 1.0, 0.95, 0.75 }, in_creative = false, behavior = "solid" })
end
-- A Bronze Mirror Pylon: ONE block you place, two cells tall (a multi-part block like a door: the engine places the upper half
-- itself and breaking either half removes both). Lower half: limestone foot, bronze column, glass panel; upper half: the same column and a limestone cap.
model("prism_pylon_m", { ["0"] = "prism_limestone", ["1"] = "prism_bronze", ["2"] = "prism_gilded_glass" }, {
    box({ 2, 0, 2 }, { 14, 3, 14 }, all("#0")), box({ 4, 3, 4 }, { 12, 16, 12 }, all("#1")), box({ 5, 4, 3.5 }, { 11, 16, 12.5 }, all("#2")) })
-- the top half: a slim bronze post carrying a PRISM, a faceted crystal (two boxes, one turned 45 degrees: an eight-pointed star) that the rays leave from, under a limestone cap
local function crystal_el(a, b, c, d, e, f, rot)
    local el = box({ a, b, c }, { d, e, f }, all("#3")); if rot then el.rotation = { origin = { 8, 8, 8 }, axis = "y", angle = rot } end; return el
end
model("prism_pylon_top_m", { ["0"] = "prism_limestone", ["1"] = "prism_bronze", ["2"] = "prism_gilded_glass", ["3"] = "prism_pylon_crystal" }, {
    box({ 5, 0, 5 }, { 11, 4, 11 }, all("#1")), box({ 5.5, 4, 5.5 }, { 10.5, 5, 10.5 }, all("#0")),
    crystal_el(4.5, 5, 4.5, 11.5, 12, 11.5), crystal_el(4.5, 5, 4.5, 11.5, 12, 11.5, 45),
    box({ 3, 12, 3 }, { 13, 16, 13 }, all("#0")), box({ 5, 12, 5 }, { 11, 14, 11 }, all("#1")) })
solid("pylon", "Bronze Mirror Pylon", T("bronze"), { hardness = 2.5, model = "prism_pylon_m", transparent = true, light = 8, light_color = { 1.0, 0.9, 0.6 } })
solid("pylon_top", "Bronze Mirror Pylon (top)", T("bronze"), { hardness = 2.5, model = "prism_pylon_top_m", transparent = true, light = 8, light_color = { 1.0, 0.9, 0.6 },
    drops = "prism:pylon", in_creative = false })
if engine.register_multiblock then
    engine.register_multiblock("prism:pylon", { parts = { { block = "prism:pylon" }, { block = "prism:pylon_top", up = 1 } } })
end
-- The Prism Focus Lens socket: a pedestal with a lens-shaped hollow. Put a lens in it (use the lens on it) and the basin ignites.
model("prism_socket_m", { top = "prism_socket_top", side = "prism_pedestal" }, {
    box({ 1, 0, 1 }, { 15, 3, 15 }, tops("#side", "#side")), box({ 3, 3, 3 }, { 13, 11, 13 }, tops("#side", "#side")), box({ 1, 11, 1 }, { 15, 14, 15 }, tops("#top", "#side")) })
solid("lens_socket", "Focus Lens Pedestal", T("pedestal"), { hardness = 2.5, model = "prism_socket_m", transparent = true, light = 5, light_color = { 0.8, 0.9, 1.0 } })

-- ---- the portal block (flat sheet in the basin) and its waking state; metadata 2 = flat (see portals.lua) --------------------------
local function portal_block(name, desc, tex, light, color, frame_time)
    engine.register_block(name, 1, 1, 1, tex, nil, { description = desc, transparent = true, walkable = false, hardness = -1, light = light, light_color = color,
        in_creative = false, behavior = "solid", animation = { frame_time = frame_time }, pattern = "sheet", selection_box = { 0, 0.75, 0, 1, 0.875, 1 } })
end
portal_block("prism:portal", "Light-Weaving Portal", T("portal"), 13, { 1.0, 0.95, 0.8 }, 0.12)
portal_block("prism:portal_charging", "Light-Weaving Portal (igniting)", T("portal_charging"), 9, { 1.0, 0.9, 0.7 }, 0.08)

-- ---- recipes -----------------------------------------------------------------------------------------------------------------
if survival and survival.register_craft then
    local function have(n) return (engine.get_block_id(n) or 0) ~= 0 end
    local stone = have("stone") and "stone" or "cobblestone"
    survival.register_craft({ id = "prism:limestone", output = "prism:limestone", count = 4, recipe = { { "prism:stone", "prism:stone" }, { "prism:stone", "prism:stone" } } })
    survival.register_craft({ id = "prism:tile", output = "prism:tile", count = 4, recipe = { { "prism:stone", "prism:stone" }, { "prism:stone", "prism:sun_crystal" } } })
    survival.register_craft({ id = "prism:stone", output = "prism:stone", count = 2, recipe = { { stone, "prism:sun_crystal" } } })
    survival.register_craft({ id = "prism:bronze", output = "prism:bronze", count = 2, recipe = { { "copper_ingot", "copper_ingot" }, { "prism:limestone", "prism:limestone" } } })
    survival.register_craft({ id = "prism:gilded_glass", output = "prism:gilded_glass", count = 2, recipe = { { "gold_ingot", "glass", "gold_ingot" } } })
    survival.register_craft({ id = "prism:solar_glass", output = "prism:solar_glass", count = 2, recipe = { { "glass", "prism:sun_crystal", "glass" } } })
    survival.register_craft({ id = "prism:pylon", output = "prism:pylon", count = 1,
        recipe = { { "prism:limestone", "prism:limestone", "prism:limestone" }, { "prism:bronze", "prism:gilded_glass", "prism:bronze" }, { "prism:limestone", "prism:limestone", "prism:limestone" } } })
    survival.register_craft({ id = "prism:lens_socket", output = "prism:lens_socket", count = 1,
        recipe = { { "prism:limestone", "prism:sun_crystal", "prism:limestone" }, { "", "prism:limestone", "" }, { "prism:bronze", "prism:bronze", "prism:bronze" } } })
    survival.register_craft({ id = "prism:focus_lens", output = "prism:focus_lens", count = 1,
        recipe = { { "gold_ingot", "prism:sun_crystal", "gold_ingot" }, { "prism:sun_crystal", "glass", "prism:sun_crystal" }, { "gold_ingot", "prism:sun_crystal", "gold_ingot" } } })
    survival.register_craft({ id = "prism:mirror_a", output = "prism:mirror_a", count = 1,
        recipe = { { "prism:bronze", "glass", "prism:bronze" }, { "prism:bronze", "glass", "prism:bronze" }, { "prism:limestone", "prism:limestone", "prism:limestone" } } })
    survival.register_craft({ id = "prism:splitter", output = "prism:splitter", count = 1,
        recipe = { { "prism:bronze", "prism:sun_crystal", "prism:bronze" }, { "prism:sun_crystal", "glass", "prism:sun_crystal" }, { "prism:limestone", "prism:limestone", "prism:limestone" } } })
    survival.register_craft({ id = "prism:sun_lens_e", output = "prism:sun_lens_e", count = 1,
        recipe = { { "gold_ingot", "prism:sun_crystal", "gold_ingot" }, { "prism:bronze", "glass", "prism:bronze" }, { "prism:limestone", "prism:limestone", "prism:limestone" } } })
end
if creative and creative.register_tab then
    local names = {}
    for _, n in ipairs({ "stone", "tile", "limestone", "travertine", "pearl_sand", "marble", "slate", "bio_root_stone", "void_quartz", "bronze", "moss_brick", "moss", "refracting", "crystal_amethyst", "crystal_aqua", "crystal_rose", "gilded_glass",
        "solar_glass", "aqua_glass", "heartwood", "gilded_canopy", "cyan_canopy", "dark_bark", "amber_sap", "cap_magenta", "cap_orange", "cap_cyan", "stem", "vine", "roots", "lantern_pods", "cluster", "sun_crystal",
        "focus_lens", "pylon", "lens_socket", "mirror_a", "splitter", "sun_lens_e", "seal_off", "vault_gate", "limestone_brick", "ancient_gear", "runic_blueprint" }) do names[#names + 1] = "prism:" .. n end
    pcall(creative.register_tab, { name = "Prism Chasm", icon = "prism:cluster", items = names })
end


-- ---- Volatile Lantern Fruit: over-ripe pods go off when they are knocked off carelessly (Gilded Orchard) -------------------
-- Breaking one sets it off 3 times in 10 (a real blast: it damages you and the blocks around). Sneak while you pick it and it
-- comes off gently, every time. prism.pod_blast = { chance = 0.3, power = 2.2 } is the tuning table.
prism = prism or {}
prism.pod_blast = prism.pod_blast or { chance = 0.3, power = 2.2 }
if events and events.on then
    events.on("block_broken", function(e)
        if e.block ~= "prism:lantern_pods" then return end
        if not (explosions and explosions.explode) then return end
        local gentle = false
        if engine.player_input and e.player then local ok, i = pcall(engine.player_input, e.player); gentle = ok and i and i.sneak or false end
        if gentle or math.random() >= prism.pod_blast.chance then return end
        explosions.explode(e.x + 0.5, e.y + 0.5, e.z + 0.5, { power = prism.pod_blast.power, breaks_blocks = true, drops = 0.2, fire = false, damage = 0.7, knockback = 0.8 })
    end)
end
