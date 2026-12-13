-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- villages.lua - villages that are already there when you find them.
--
-- The buildings are templates (structures/*.json and Lua tables below); the village is one `structures.register_village`
-- call. The world generator (terrain_gen) builds them; villagers are spawned from "@creatures:villager" markers the first time
-- the place is near a player, then the usual Hearthfolk take over (see villagers.lua).
--
-- Change it from any mod, no copying needed:
--   structures.override("creatures:village", { count = { 8, 14 } })
--   structures.override("creatures:village", { generate = { chance = 0.3 } })      -- fewer villages
if not (structures and structures.register_village) then return end

structures.register("creatures:village_house", { file = "structures/house.json", generate = { max_slope = 3, foundation = "cobble" } })

structures.register("creatures:village_well", {
    template = {
        palette = { c = "cobble", w = "water", L = "log_oak", ["#"] = "planks_oak", ["."] = "air", ["@"] = "@creatures:villager" },
        layers = {
            { "ccccc", "ccccc", "ccwcc", "ccccc", "ccccc" },
            { "cLcLc", "c...c", "L.w.L", "c...c", "cLcLc" },
            { "     ", " L.L ", "  .@ ", " L.L ", "     " },
            { "#####", "#####", "#####", "#####", "#####" },
        },
    },
    generate = { max_slope = 3, foundation = "cobble" },
})

structures.register("creatures:village_farm", {
    template = {
        palette = { f = "farmland_wet", w = "water", L = "log_oak", c = "wheat_stage_2", ["."] = "air" },
        layers = {
            { "LLLLLLL", "LfffffL", "LffwffL", "LfffffL", "LLLLLLL" },
            { "       ", " ccccc ", " cc.cc ", " ccccc ", "       " },
        },
    },
    generate = { max_slope = 2, foundation = "dirt" },
})

structures.register("creatures:village_hut", {
    template = {
        palette = { ["#"] = "planks_oak", L = "log_oak", c = "cobble", ["."] = "air", t = "gs_torch|air", ["@"] = "@creatures:villager" },
        layers = {
            { "ccccc", "ccccc", "ccccc", "ccccc" },
            { "L###L", "#.@.#", "#...#", "L#.#L" },
            { "L###L", "#...#", "#.t.#", "L###L" },
            { "#####", "#####", "#####", "#####" },
        },
    },
    generate = { max_slope = 3, foundation = "cobble" },
})

structures.register_village("creatures:village", {
    center = "creatures:village_well",
    buildings = { { "creatures:village_house", 5 }, { "creatures:village_farm", 3 }, { "creatures:village_hut", 3 } },
    count = { 6, 11 }, radius = 40, path = "gravel",
    generate = {
        biomes = { "#village" },
        spacing = 384, separation = 160, chance = 0.7,
    },
    styles = {
        { biomes = { "desert" }, swap = { planks_oak = "terracotta_yellow", log_oak = "terracotta_orange" } },
        { biomes = { "taiga", "snowy_plains" }, swap = { planks_oak = "planks_spruce", log_oak = "log_spruce" } },
    },
})

-- who lives there: a marker asks for a villager; the Hearthfolk's own logic grows the village from there
structures.on_marker("creatures:villager", function(x, y, z)
    local jobs = { "creatures:villager_farmer", "creatures:villager_guard", "creatures:villager_forager", "creatures:villager_elder" }
    local kind = jobs[(math.abs(x * 31 + z * 17) % #jobs) + 1]
    if entities and entities.spawn then entities.spawn(kind, x + 0.5, y + 0.1, z + 0.5, {}) end
end)
