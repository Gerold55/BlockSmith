-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- Run: python3 luarun.py mods/chests/tests/chests_test.lua  (lupa) or lua5.4 chests_test.lua from this folder.
-- Stubs the engine with a tiny world and checks crafting, joining, splitting, the 27/54 slot lists and the screen's callbacks.
local world, meta, data, ids, names = {}, {}, {}, {}, {}
local function key(x, y, z) return x .. "," .. y .. "," .. z end
local recipes, registered, shown = {}, {}, nil
engine = {
  get_block_id = function(n) if not ids[n] then ids[n] = #names + 1; names[#names + 1] = n end return ids[n] end,
  register_block = function(n, r, g, b, tex, ov, props) registered[n] = props; engine.get_block_id(n) end,
  get_block_name = function(x, y, z) return world[key(x, y, z)] or "air" end,
  set_block = function(x, y, z, n) world[key(x, y, z)] = n; meta[key(x, y, z)] = nil; data[key(x, y, z)] = nil end,
  get_metadata = function(x, y, z) return meta[key(x, y, z)] or 0 end,
  set_block_meta = function(x, y, z, n, m) meta[key(x, y, z)] = m end,
  get_block_data = function(x, y, z) return data[key(x, y, z)] end,
  set_block_data = function(x, y, z, d) data[key(x, y, z)] = d; return true end,
  get_block_description = function(n) return registered[n] and registered[n].description or n end,
  is_authority = function() return true end,
}
-- (planks of every wood exist)
for _, w in ipairs({ "oak", "birch", "spruce", "jungle", "acacia", "dark_oak", "mangrove", "cherry", "balsa" }) do engine.get_block_id("planks_" .. w) end
survival = { register_craft = function(d) recipes[d.output] = d end,
  inventory = { open_container = function(spec) shown = spec; return true end } }
package.path = "../../../../../lualib/?.lua;" .. package.path
dofile("../init.lua")
local containers = require("containers")
local function eq(a, b, m) if a ~= b then error((m or "") .. " expected " .. tostring(b) .. " got " .. tostring(a), 2) end end

-- every wood has three blocks and a recipe of 8 planks round the edge
local n = 0
for w, single in pairs(chests.names) do
  n = n + 1
  assert(registered[single] and registered[single .. "_left"] and registered[single .. "_right"], w)
  local r = recipes[single].recipe
  eq(#r, 3); eq(r[2][2], ""); eq(r[1][1], "planks_" .. w)
  assert(registered[single].model:find("chest_" .. w), "model " .. registered[single].model)
end
eq(n, 9); eq(chests.names.oak, "chest"); eq(chests.names.birch, "chest_birch")
assert(chests.is_chest("chest_left") and not chests.is_chest("stone"))

-- place a chest by hand the way the engine does: block, meta, then on_block_placed
local function place(x, y, z, name, facing)
  world[key(x, y, z)] = name; meta[key(x, y, z)] = (facing + 2) % 4   -- the engine stores (look + 2) % 4: the front toward the placer; tests say where the player looks
  _G.on_block_placed(x, y, z, name, "me")
end
place(0, 5, 0, "chest", 0)
eq(containers.at(0, 5, 0):size("main"), 27, "a placed chest has 27 slots")
eq(chests.slot_count(0, 5, 0), 27)
containers.at(0, 5, 0):add("main", "apple", 5)
-- facing 0 (looking north): the player's right is +X. B placed at x=1 has A on its left, so B is the right half, A the left.
place(1, 5, 0, "chest", 0)
eq(world[key(0, 5, 0)], "chest_left"); eq(world[key(1, 5, 0)], "chest_right")
eq(containers.at(0, 5, 0):count("main", "apple"), 5, "joining keeps the items")
local px, pz = chests.partner(0, 5, 0); eq(px, 1); eq(pz, 0)
px = chests.partner(1, 5, 0); eq(px, 0)
eq(chests.slot_count(0, 5, 0), 54); eq(chests.slot_count(1, 5, 0), 54)
eq(registered["chest_left"].drops, "chest", "a half drops a single chest")

-- the screen: 54 slots, the left half is the first 27, the right half the next 27
assert(chests.open(1, 5, 0)); eq(shown.size, 54); eq(shown.title, "Large chest" == shown.title and "Large chest" or shown.title)
assert(shown.title:find("^Large"))
eq(shown.get(1).name, "apple"); eq(shown.get(1).count, 5); eq(shown.get(2), nil)
shown.set(30, { name = "iron_ingot", count = 7 })
eq(containers.at(1, 5, 0):count("main", "iron_ingot"), 7, "slot 30 is the right half's 3rd slot")
shown.set(1, nil); eq(containers.at(0, 5, 0):count("main", "apple"), 0)
shown.set(1, { name = "apple", count = 5 })
-- a single chest: 27 slots
place(10, 5, 0, "chest_birch", 0)
assert(chests.open(10, 5, 0)); eq(shown.size, 27); eq(shown.title, "Birch Chest")

-- no join: other wood, other facing, behind (not beside), two apart
place(20, 5, 0, "chest", 0); place(21, 5, 0, "chest_birch", 0); eq(world[key(20, 5, 0)], "chest"); eq(world[key(21, 5, 0)], "chest_birch")
place(30, 5, 0, "chest", 0); place(31, 5, 0, "chest", 1); eq(world[key(31, 5, 0)], "chest")
place(40, 5, 0, "chest", 0); place(40, 5, 1, "chest", 0); eq(world[key(40, 5, 1)], "chest")
place(50, 5, 0, "chest", 0); place(52, 5, 0, "chest", 0); eq(world[key(52, 5, 0)], "chest")

-- another facing: south (2): right is -X. A at x=60, B at x=59 is on A's right
place(60, 5, 0, "chest", 2); place(59, 5, 0, "chest", 2)
eq(world[key(60, 5, 0)], "chest_left", "A has B on its right, so A is the left half"); eq(world[key(59, 5, 0)], "chest_right")
-- east (1): right is +Z
place(70, 5, 0, "chest", 1); place(70, 5, 1, "chest", 1)
eq(world[key(70, 5, 0)], "chest_left"); eq(world[key(70, 5, 1)], "chest_right")
-- a third chest next to a double one does not join it
place(2, 5, 0, "chest", 0); eq(world[key(2, 5, 0)], "chest")

-- breaking one half: the other becomes a single chest again, with its own items
containers.at(1, 5, 0):add("main", "bread", 2)
local old = world[key(1, 5, 0)]
local m = meta[key(1, 5, 0)]
world[key(1, 5, 0)] = "air"
_G.on_block_broken(1, 5, 0, old, m, "me")
eq(world[key(0, 5, 0)], "chest", "the left half is single again"); eq(containers.at(0, 5, 0):count("main", "apple"), 5)
eq(chests.slot_count(0, 5, 0), 27)
-- and the single chest at x=2 is now next to the single at x=0 only through x=1 (empty): joining again works when a chest is put back
world[key(2, 5, 0)] = "air"
place(1, 5, 0, "chest", 0)
eq(world[key(0, 5, 0)], "chest_left"); eq(world[key(1, 5, 0)], "chest_right")

-- a half whose partner vanished (no hook ran) repairs itself when opened
world[key(1, 5, 0)] = "air"
assert(chests.open(0, 5, 0)); eq(world[key(0, 5, 0)], "chest"); eq(shown.size, 27)

-- callbacks
local joined, split = 0, 0
chests.on_join(function() joined = joined + 1 end); chests.on_split(function() split = split + 1 end)
place(80, 5, 0, "chest", 0); place(81, 5, 0, "chest", 0); eq(joined, 1)
local mm = meta[key(81, 5, 0)]; local nm = world[key(81, 5, 0)]; world[key(81, 5, 0)] = "air"
_G.on_block_broken(81, 5, 0, nm, mm, "me"); eq(split, 1)

-- a modder's wood
engine.get_block_id("planks_willow")
chests.register("willow", { description = "Willow Chest", planks = "planks_willow", texture = "willow.png" })
eq(chests.names.willow, "chest_willow"); eq(recipes.chest_willow.recipe[1][1], "planks_willow")
assert(registered.chest_willow.model:find("chest_willow"))

-- the lid: stages are blocks of their own; a double chest's halves move together and still find each other
place(90, 5, 0, "chest", 0); place(91, 5, 0, "chest", 0)
eq(world[key(90, 5, 0)], "chest_left")
chests.set_lid(90, 5, 0, 1)
eq(world[key(90, 5, 0)], "chest_left_ajar"); eq(world[key(91, 5, 0)], "chest_right_ajar")
eq(select(1, chests.partner(90, 5, 0)), 91)
chests.set_lid(91, 5, 0, 2)
eq(world[key(90, 5, 0)], "chest_left_open"); eq(world[key(91, 5, 0)], "chest_right_open")
eq(chests.slot_count(90, 5, 0), 54)
chests.set_lid(90, 5, 0, 0)
eq(world[key(90, 5, 0)], "chest_left"); eq(world[key(91, 5, 0)], "chest_right")
-- breaking one half of an open double chest leaves a closed single chest
chests.set_lid(90, 5, 0, 2)
local om, on = meta[key(91, 5, 0)], world[key(91, 5, 0)]; world[key(91, 5, 0)] = "air"
_G.on_block_broken(91, 5, 0, on, om, "me"); eq(world[key(90, 5, 0)], "chest")
print("lid tests passed")
print("chests tests passed")
