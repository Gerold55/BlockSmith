-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- Run: lua tests/resonance_test.lua   (from the mod folder)
package.path = "./?.lua;" .. package.path
local C = dofile("resonance_core.lua")
local n = 0
local function check(c, msg) n = n + 1; if not c then error("FAILED: " .. msg, 2) end end
check(C.material_of("iron_sword") == "iron" and C.material_of("tools:diamond_pickaxe") == "diamond", "material from the name")
check(C.material_of("wooden_sword") == nil and C.capacity("stick") == 0, "no material, no slots")
check(C.capacity("iron_sword") == 1 and C.capacity("bronze_axe") == 2 and C.capacity("diamond_sword") == 3, "capacities 1/2/3")
check(C.shard_of_item("resonance:shard_void_rift") == "void_rift" and not C.is_shard("coal"), "shards by item")
local cases = {
    { "sun_fused", "iron_sword", "sun_edge" }, { "sun_fused", "diamond_sword", "solar_flare" },
    { "verdigris_pearl", "bronze_pickaxe", "tide_stride" }, { "verdigris_pearl", "diamond_axe", "abyssal_anchor" },
    { "void_rift", "iron_sword", "rift_reach" }, { "cyan_lantern", "copper_pickaxe", "canopy_swiftness" },
}
for _, c in ipairs(cases) do
    local a = C.plan(c[2], c[1], {})
    check(a and a.id == c[3], c[1] .. " + " .. c[2] .. " = " .. c[3])
end
check(select(2, C.plan("iron_sword", "verdigris_pearl", {})) == "no_match", "wrong pairing")
check(select(2, C.plan("iron_sword", "sun_fused", { sun_edge = true })) == "has", "no repeats")
check(select(2, C.plan("iron_sword", "void_rift", { sun_edge = true })) == "full", "iron holds one")
check(C.plan("bronze_sword", "verdigris_pearl", { x = true }), "bronze holds two")
check(select(2, C.plan("bronze_sword", "verdigris_pearl", { x = true, y = true })) == "full", "...and no more")
check(select(2, C.plan("iron_pickaxe", "sun_fused", {}, "pickaxe")) == "wrong_type", "sun-edge is for blades")
check(select(2, C.plan("wooden_sword", "sun_fused", {})) == "no_material", "wood can't")
check(select(2, C.plan("", "sun_fused", {})) == "no_tool" and select(2, C.plan("iron_sword", nil, {})) == "no_shard", "empty slots")
check(select(2, C.ready("iron_sword", "sun_fused", {}, false, 9)) == "no_lens", "lens needed")
check(select(2, C.ready("iron_sword", "sun_fused", {}, true, 2)) == "no_motes", "motes needed")
check(C.ready("iron_sword", "sun_fused", {}, true, C.MOTE_COST).id == "sun_edge", "ready")
C.register_shard({ id = "x", title = "X" }); C.register_attunement({ id = "xa", title = "XA", shard = "x", material = "iron" })
check(C.plan("iron_axe", "x", {}).id == "xa", "a mod's own attunement")
print("resonance_test: " .. n .. " checks passed")
