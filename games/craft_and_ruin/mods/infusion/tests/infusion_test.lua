-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- Run with lupa or any Lua 5.4:  lua tests/infusion_test.lua   (from the mod folder)
package.path = "./?.lua;" .. package.path
local C = dofile("infusion_core.lua")
local n = 0
local function check(c, msg) n = n + 1; if not c then error("FAILED: " .. msg, 2) end end
local function fresh(liquid) local s = C.new_state(); if liquid then assert(C.pour(s, liquid)) end return s end

-- liquids and their containers
check(C.liquid_of_item("water_bucket") == "spring_water" and select(2, C.liquid_of_item("water_bucket")) == "bucket", "water bucket: spring water, bucket comes back")
check(C.liquid_of_item("prism:amber_sap") == "amber_sap", "the Prism Chasm sap block is amber sap")
check(C.liquid_of_item("amber_sap") == "amber_sap" and select(2, C.liquid_of_item("amber_sap")) == false, "sap is used up")
check(C.liquid_of_item("infusion:verdigris_brine") == "verdigris_brine", "verdigris brine is a liquid")
check(C.liquid_of_item("stone") == nil, "stone is no liquid")
-- step 1: pour
local s = fresh()
check(select(1, C.add_reagent(s, "infusion:amber_venom")) == "rejected", "reagent before liquid")
check(C.pour(s, "spring_water"), "pour water")
check(not C.pour(s, "amber_sap"), "only one liquid at a time")
check(not C.pour(fresh(), "lava"), "unknown liquid")
check(not C.accepts(s, "infusion:bramble_resin"), "bramble resin belongs to the sap")
check(C.accepts(s, "infusion:gloom_moth_dust"), "gloom-moth dust goes in water")
-- the six poster recipes: liquid + reagents -> essence
local poster = {
    { "spring_water", { "infusion:truffle", "infusion:honey" }, "hearty" },
    { "spring_water", { "infusion:gloom_moth_dust" }, "cave_glow" },
    { "amber_sap", { "infusion:bramble_resin" }, "ironbark" },
    { "amber_sap", { "infusion:cinder_beetle_gland" }, "ember_shield" },
    { "verdigris_brine", { "star_coral" }, "tide_stride" },
    { "spring_water", { "infusion:amber_venom" }, "purging" },
}
for _, p in ipairs(poster) do
    local st = fresh(p[1]); local res, rec
    for i, item in ipairs(p[2]) do res, rec = C.add_reagent(st, item); if i < #p[2] then check(res == "accepted", p[3] .. ": partial pool accepted") end end
    check(res == "infused" and rec.id == p[3] and st.essence == rec, p[3] .. " infused")
    check(rec.text and #rec.text > 5, p[3] .. " has a description")
end
-- two-reagent recipe: order does not matter, repeats are refused
s = fresh("spring_water"); C.add_reagent(s, "infusion:honey")
check(select(1, C.add_reagent(s, "infusion:honey")) == "rejected", "same reagent twice")
check(select(1, C.add_reagent(s, "infusion:truffle")) == "infused", "honey then truffle")
-- the wrong liquid for a reagent
s = fresh("amber_sap"); check(select(1, C.add_reagent(s, "infusion:amber_venom")) == "rejected", "venom needs spring water")
-- a pool that can't become anything is cleared, the liquid stays
C.register_recipe({ id = "t_two", title = "T", liquid = "spring_water", reagents = { "a", "b" }, effect = "speed" })
C.register_recipe({ id = "t_two2", title = "T2", liquid = "spring_water", reagents = { "a", "c" }, effect = "speed" })
s = fresh("spring_water"); check(C.add_reagent(s, "a") == "accepted", "a goes in")
local r2, why = C.add_reagent(s, "infusion:honey")
check(r2 == "rejected" and why:find("cloudy") and #s.reagents == 0 and s.liquid == "spring_water", "a + honey go nowhere: cloudy, reagents lost, liquid stays")
-- once an essence is ready: nothing more goes in, nothing more can be poured, dipping empties the cauldron
s = fresh("spring_water"); C.add_reagent(s, "infusion:amber_venom")
check(select(1, C.add_reagent(s, "infusion:truffle")) == "rejected", "full cauldron refuses reagents")
check(not C.pour(s, "spring_water"), "full cauldron refuses liquid")
check(C.describe(s):find("Purging") and C.describe(s):find("5"), "describe names the essence and the doses")
local flask, rec = C.dip(s)
check(flask == "infusion:flask_purging_5" and rec.id == "purging", "dip gives a 5-dose flask")
check(s.liquid == nil and s.essence == nil and #s.reagents == 0, "dip empties the cauldron")
check(C.dip(s) == nil, "nothing to dip")
check(select(2, C.dip(fresh("amber_sap"))):find("add reagents"), "dip before the crystal reacted")
-- doses: the default and a per-essence value
check(C.charges(C.by_id.hearty) == 5, "default 5 doses")
C.register_recipe({ id = "t_small", title = "Small", liquid = "amber_sap", reagents = { "x" }, effect = "speed", charges = 3 })
check(C.take_flask(C.by_id.t_small) == "infusion:flask_t_small_3", "a 3-dose essence")
-- the basin's old names still work
check(C.add_liquid == C.pour and C.is_reagent("star_coral") and not C.is_reagent("stone"), "old names, is_reagent")
print("infusion tests: " .. n .. " checks passed")
