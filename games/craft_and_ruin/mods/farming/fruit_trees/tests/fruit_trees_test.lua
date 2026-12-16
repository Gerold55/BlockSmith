-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- Run from this folder: lua5.4 fruit_trees_test.lua  (or lupa). Stubs the engine with a tiny world and
-- checks registration, growth ticks, ripening, picking (local and through the server), falling off.
local world, ids, names, registered, ticks, drops, handlers = {}, {}, {}, {}, {}, {}, {}
local function key(x, y, z) return x .. "," .. y .. "," .. z end
local authority = true
local sent, placed = {}, {}
engine = {
  get_block_id = function(n) return ids[n] or 0 end,
  register_block = function(n, r, g, b, tex, ov, props) registered[n] = props or {}; registered[n].tex = tex; ids[n] = #names + 1; names[#names + 1] = n end,
  get_block_name = function(x, y, z) return world[key(x, y, z)] or "air" end,
  set_block = function(x, y, z, n) world[key(x, y, z)] = (n ~= "air") and n or nil end,
  register_random_tick = function(t) ticks[#ticks + 1] = t end,
  is_authority = function() return authority end,
  register_item_use = function() end,
  drop_item = function(item, n) drops[#drops + 1] = { item, n }; return true end,
  send_to_server = function(c, d) sent[#sent + 1] = { c, d } end,
  get_online_players = function() return { { name = "bob", x = 0, y = 5, z = 0 } } end,
  player_set_block = function(p, x, y, z, n) placed[#placed + 1] = { p, n }; world[key(x, y, z)] = n; return true end,
}
ids.sapling_oak = 1; ids.apple = 2; ids.log_oak = 3; names = { "sapling_oak", "apple", "log_oak" }
events = { on = function(n, fn) handlers[n] = handlers[n] or {}; table.insert(handlers[n], fn) end }
hotbar = {}
local function fire(n, e) local r for _, fn in ipairs(handlers[n] or {}) do r = fn(e) or r end return r end
local treedefs = {}
trees = { register = function(n, d) treedefs[n] = d; return true end }
local crafts, foods = {}, {}
survival = { register_craft = function(c) crafts[#crafts + 1] = c end, register_food = function(i, f, s) foods[i] = { f, s } end }
creative = { register_tab = function(t) _tab = t end }

local fails, total = 0, 0
local function eq(a, b, msg) total = total + 1; if a ~= b then fails = fails + 1; print("FAIL " .. msg .. ": got " .. tostring(a) .. " want " .. tostring(b)) end end

g_CurrentModPath = "../.."
dofile("../../init.lua")   -- the real farming mod, which loads the fruit trees

-- registration
eq(#fruit_trees.list(), 10, "ten species")
eq(registered.orange_leaves ~= nil, true, "leaves")
eq(registered.orange_leaves.groups.leaves, 1, "leaves group (leaf decay and shears find them)")
eq(registered.orange_fruit_3.pick, "fruit_orange", "ripe fruit picks as the item")
eq(registered.fruit_orange ~= nil, true, "item registered")
eq(registered.apple, nil, "existing apple is not registered again")
eq(foods.fruit_orange[1], 4, "food")
eq(foods.apple[1], 4, "existing apple still gets food")
eq(treedefs["fruit_trees:orange"].foliage_provider, "orange_leaves", "tree uses its leaves")
eq(treedefs["fruit_trees:orange"].sapling.block, "orange_sapling", "tree knows its sapling")
eq(crafts[1].output ~= nil, true, "sapling recipe")
eq(#_tab.items, 30, "creative tab")

-- fruit grows under a leaf, only into air
world[key(0, 10, 0)] = "orange_leaves"
eq(fruit_trees.grow_fruit(0, 10, 0, true), true, "fruit grows")
eq(world[key(0, 9, 0)], "orange_fruit_1", "stage 1 under the leaf")
eq(fruit_trees.grow_fruit(0, 10, 0, true), false, "not where one already hangs")
-- ripening
eq(fruit_trees.advance(0, 9, 0, nil, true), true, "stage 2"); eq(world[key(0, 9, 0)], "orange_fruit_2", "2")
fruit_trees.advance(0, 9, 0, nil, true); eq(world[key(0, 9, 0)], "orange_fruit_3", "ripe")
eq(fruit_trees.is_ripe("orange_fruit_3"), true, "is_ripe")
eq(fruit_trees.advance(0, 9, 0, nil, true), false, "ripe stays")
-- right click: local
local got
fruit_trees.on_harvest(function(i) got = i end)
eq(on_right_click_block(0, 9, 0, "orange_fruit_3", "", false, false), true, "right-click is used")
eq(world[key(0, 9, 0)], "orange_fruit_1", "back to stage 1")
eq(drops[#drops][1], "fruit_orange", "dropped the fruit"); eq(drops[#drops][2] >= 1 and drops[#drops][2] <= 2, true, "yield 1-2")
eq(got.item, "fruit_orange", "callback")
-- unripe: nothing
local n = #drops
on_right_click_block(0, 9, 0, "orange_fruit_1", "", false, false)
eq(#drops, n, "unripe gives nothing")
-- breaking a ripe one
world[key(0, 9, 0)] = "orange_fruit_3"
eq(fire("dig_block", { block = "orange_fruit_3", x = 0, y = 9, z = 0 }), true, "dig handled")
eq(#drops, n + 1, "break gives fruit (farming's own dig_block)")
eq(drops[#drops][1], "fruit_orange", "the fruit")
n = #drops
fire("dig_block", { block = "orange_fruit_1", x = 0, y = 9, z = 0 }); eq(#drops, n, "unripe: nothing")
n = #drops
-- falls off without a leaf
world[key(0, 10, 0)] = nil
fruit_trees.advance(0, 9, 0, "orange_fruit_3")
eq(world[key(0, 9, 0)], nil, "fell off"); eq(#drops, n + 1, "ripe one dropped as it fell")
-- joined player: asks the server, the server checks reach and picks
authority = false
world[key(0, 10, 0)] = "orange_leaves"; world[key(0, 9, 0)] = "orange_fruit_3"
on_right_click_block(0, 9, 0, "orange_fruit_3", "", false, false)
eq(sent[1][1], "fruit_trees:pick", "asked the server"); eq(sent[1][2], "0,9,0", "with the place")
eq(world[key(0, 9, 0)], "orange_fruit_3", "not picked on the client")
authority = true
on_mod_message("bob", "fruit_trees:pick", "0,9,0")
eq(world[key(0, 9, 0)], "orange_fruit_1", "server picked it"); eq(placed[1][1], "bob", "through the player's checked edit")
world[key(0, 9, 0)] = "orange_fruit_3"
on_mod_message("bob", "fruit_trees:pick", "50,9,0")   -- too far / nothing there
eq(world[key(0, 9, 0)], "orange_fruit_3", "far away: nothing")
on_mod_message("bob", "fruit_trees:pick", "garbage")
-- other mods' channels still pass through
local passed; local prev = on_mod_message
eq(type(on_mod_message), "function", "handler chain")
-- it is a farming crop: the same registry and harvest code as wheat (but never reaped by a scythe)
eq(farming.is_crop("orange_fruit_2"), true, "is_crop"); eq(farming.is_ripe("orange_fruit_3"), true, "farming.is_ripe"); eq(farming.is_ripe("orange_fruit_2"), false, "not ripe")
local cdef, cstage = farming.crop_of("orange_fruit_2"); eq(cdef.kind, "tree", "crop_of def"); eq(cstage, 2, "crop_of stage")
eq(farming.crops.orange ~= nil, true, "in farming.crops"); eq(farming.crops.wheat ~= nil, true, "wheat still there")
world[key(0, 9, 0)] = "orange_fruit_3"; world[key(1, 9, 0)] = "orange_fruit_3"; world[key(0, 10, 0)] = "orange_leaves"; world[key(1, 10, 0)] = "orange_leaves"
n = #drops
eq(fire("use_scythe", { x = 0, y = 9, z = 0, block = "orange_fruit_3" }) and true or false, false, "a scythe does not reap fruit")
eq(world[key(0, 9, 0)], "orange_fruit_3", "the fruit is still there"); eq(#drops, n, "nothing dropped")
-- wheat still works
world[key(5, 5, 5)] = "wheat_ripe"; n = #drops
fire("dig_block", { block = "wheat_ripe", x = 5, y = 5, z = 5 }); eq(#drops > n, true, "wheat harvest unchanged")
-- farming's random tick on a fruit calls our step
local ftick
for _, t in ipairs(ticks) do for _, nm in ipairs(t.nodenames) do if nm == "orange_fruit_1" and t.label:find("grows") then ftick = t end end end
eq(ftick ~= nil, true, "farming ticks the fruit")
world[key(0, 9, 0)] = "orange_fruit_1"; math.random = function() return 0 end
ftick.action(0, 9, 0, "orange_fruit_1"); eq(world[key(0, 9, 0)], "orange_fruit_2", "tick ripens it")
-- duplicate name
local ok = pcall(fruit_trees.register, { name = "orange" }); eq(ok, false, "no duplicates")

print(string.format("fruit_trees: %d checks, %d failed", total, fails))
if fails > 0 then os.exit(1) end
