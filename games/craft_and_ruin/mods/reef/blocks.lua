-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- Blocks and items of the reef. (Runs in the world generator too, which needs the block ids.)
local function solid(name, desc, tex, extra)
    local p = { description = desc, hardness = 2.0, tool = "pickaxe", behavior = "solid", transparent = false, walkable = true }
    for k, v in pairs(extra or {}) do p[k] = v end
    engine.register_block(name, 1, 1, 1, tex, nil, p)
end
local function item(name, desc, tex, extra)
    local p = { description = desc, inventory_image = tex }
    for k, v in pairs(extra or {}) do p[k] = v end
    engine.register_block(name, 1, 1, 1, tex, nil, p)
end

solid("verdigris_masonry", "Verdigris Masonry", "reef_verdigris.png", { hardness = 2.5, groups = { stone = 1, verdigris = 1 } })
solid("deepslate_barnacle", "Deepslate Barnacle Stone", "reef_barnacle.png", { hardness = 3.0, groups = { stone = 1 } })
solid("pearl_geode", "Prismatic Pearl Geode", "reef_pearl_geode.png", { hardness = 3.0, light = 4, light_color = { 215, 190, 255 },
    drops = { { "reef:pearl_dust", 2, 4 } }, groups = { ore = 1 } })
solid("star_coral", "Bioluminescent Star-Coral", "reef_star_coral.png", { hardness = 1.0, light = 12, light_color = { 120, 255, 230 },
    groups = { coral = 1 } })
for _, c in ipairs({ { "purple", "Purple" }, { "pink", "Pink" }, { "orange", "Orange" }, { "cyan", "Cyan" } }) do
    solid("coral_" .. c[1], c[2] .. " Coral Block", "reef_coral_" .. c[1] .. ".png", { hardness = 1.0, groups = { coral = 1 } })
end
-- Sponges let you breathe: stand next to one under water (diving.lua)
solid("air_vent_sponge", "Glowing Air-Vent Sponge", "reef_sponge.png", { hardness = 0.6, tool = "", light = 9, light_color = { 120, 255, 220 },
    groups = { air_source = 2 } })
engine.register_block("waterlogged_oak", 1.0, 1.0, 1.0, { top = "reef_wet_oak_top.png", bottom = "reef_wet_oak_top.png", sides = "reef_wet_oak.png" }, nil, {
    description = "Waterlogged Oak Wood", hardness = 2.0, tool = "axe", rotation = "axis", behavior = "solid", walkable = true,
    groups = { log = 1, wood = 1 } })

-- Abyssal kelp: tall and tough. (Stands in the water, sways; 8 frames per picture.)
local function plant(name, desc, tex, extra)
    local p = { description = desc, transparent = true, walkable = false, selectable = true, pattern = "plantlike", tint = false,
                waterlogged = true, animation = { frame_time = 0.2 } }
    for k, v in pairs(extra or {}) do p[k] = v end
    engine.register_block(name, 0.2, 0.5, 0.35, tex, nil, p)
end
plant("abyssal_kelp", "Abyssal Kelp", "reef_abyssal_kelp.png", { drops = "reef:abyssal_fiber", hardness = 0 })
plant("abyssal_kelp_top", "Abyssal Kelp", "reef_abyssal_kelp_top.png", { in_creative = false, pick = "abyssal_kelp", drops = "reef:abyssal_fiber", hardness = 0, light = 5, light_color = { 80, 255, 200 } })

-- Items
item("reef:pearl_dust", "Pearl Dust", "reef_pearl_dust.png")
item("reef:luminous_gel", "Luminous Gel", "reef_luminous_gel.png")
item("reef:abyssal_fiber", "Abyssal Fiber", "reef_fiber.png")
item("reef:rope", "Rope", "reef_rope.png")
item("reef:canvas", "Canvas", "reef_canvas.png")

-- The diving bell: a copper-bound wooden bell, hung from a chain. Breathe near it (diving.lua).
local function face(t) return { texture = "#0", uv = t or { 0, 0, 16, 16 } } end
engine.register_model("reef_bell", { textures = { ["0"] = "reef_bell.png" }, elements = {
    { from = { 2, 1, 2 }, to = { 14, 13, 14 }, faces = { north = face(), south = face(), east = face(), west = face(), up = face(), down = face() } },
    { from = { 7, 13, 7 }, to = { 9, 16, 9 }, faces = { north = face({ 7, 0, 9, 3 }), south = face({ 7, 0, 9, 3 }), east = face({ 7, 0, 9, 3 }), west = face({ 7, 0, 9, 3 }) } } } })
engine.register_block("diving_bell", 0.8, 0.6, 0.4, "reef_bell.png", nil, {
    description = "Submersible Diving Bell", model = "reef_bell", hardness = 2.0, tool = "axe", transparent = true, walkable = true,
    light = 6, light_color = { 150, 255, 230 }, groups = { air_source = 4 },
    on_rightclick = function(pos, ...) if reef.bell_click then return reef.bell_click(pos, ...) end end })

-- The copper air tank: carry it in your hotbar and it feeds your breath when you run low under water (diving.lua).
if tools and tools.register then
    item("reef:air_tank", "Copper Air Reservoir Tank", "reef_air_tank.png")
    pcall(tools.register, { name = "reef:air_tank", type = "gear", durability = 240, image = "reef_air_tank.png" })
end

-- Recipes
if survival and survival.register_craft then
    survival.register_craft({ id = "reef:rope", output = "reef:rope", count = 1, recipe = { { "reef:abyssal_fiber" }, { "reef:abyssal_fiber" }, { "reef:abyssal_fiber" } } })
    survival.register_craft({ id = "reef:canvas", output = "reef:canvas", count = 1, recipe = { { "reef:abyssal_fiber", "reef:abyssal_fiber" }, { "reef:abyssal_fiber", "reef:abyssal_fiber" } } })
    survival.register_craft({ id = "reef:string", type = "shapeless", output = "string", count = 2, recipe = { "reef:abyssal_fiber" } })
    survival.register_craft({ id = "reef:air_tank", output = "reef:air_tank", count = 1,
        recipe = { { "copper_ingot", "glass", "copper_ingot" }, { "copper_ingot", "", "copper_ingot" }, { "copper_ingot", "copper_ingot", "copper_ingot" } } })
    survival.register_craft({ id = "reef:diving_bell", output = "diving_bell", count = 1,
        recipe = { { "copper_ingot", "reef:rope", "copper_ingot" }, { "planks_oak", "glass", "planks_oak" }, { "planks_oak", "planks_oak", "planks_oak" } } })
    survival.register_craft({ id = "reef:verdigris", output = "verdigris_masonry", count = 4, recipe = { { "stone", "stone" }, { "stone", "copper_ingot" } } })
end
if creative and creative.register_tab then
    pcall(creative.register_tab, { name = "Reef", icon = "star_coral", items = { "verdigris_masonry", "deepslate_barnacle", "pearl_geode", "star_coral",
        "coral_purple", "coral_pink", "coral_orange", "coral_cyan", "air_vent_sponge", "waterlogged_oak", "abyssal_kelp", "diving_bell",
        "reef:pearl_dust", "reef:luminous_gel", "reef:abyssal_fiber", "reef:rope", "reef:canvas", "reef:air_tank" } })
end
