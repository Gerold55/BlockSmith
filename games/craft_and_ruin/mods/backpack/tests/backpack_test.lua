-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- Run from this folder: lua5.4 backpack_test.lua  (or lupa). Stubs the engine and the survival inventory.
local storage, registered, recipes, said, equip = {}, {}, {}, {}, {}
local shown, equipdefs, binds, sources = nil, {}, {}, {}
engine = {
  get_storage = function(k) return storage[k] end, set_storage = function(k, v) storage[k] = v end,
  register_block = function(n, r, g, b, tex, ov, props) registered[n] = props end,
  get_block_id = function(n) return (n == "chest") and 5 or 0 end,
  get_block_description = function(n) return registered[n] and registered[n].description or n end,
  is_authority = function() return true end,
}
chat = { send = function(m) said[#said + 1] = m end }
ui = { keys = { B = 66 }, actions = { PRESS = 1, RELEASE = 0 } }
keybinds = { register = function(id, def, fn) binds[id] = { def = def, fn = fn } end }
survival = {
  register_craft = function(d) recipes[d.output] = d end,
  register_equipment = function(item, slot) equipdefs[item] = slot end,
  set_tooltip = function() end,
  inventory = {
    get_equipment = function(slot) return equip[slot] end,
    stack_max = function(n) return n == "ender_pearl" and 16 or 64 end,
    open_container = function(spec) shown = spec; return true end,
    get_screen = function() return shown and "container" or nil end,
    set_open = function(want) if not want and shown then local s = shown; shown = nil; if s.on_close then s.on_close() end end end,
    add_stack_source = function(src) sources[#sources + 1] = src end,
  },
}
dofile("../init.lua")
local function eq(a, b, m) if a ~= b then error((m or "") .. " expected " .. tostring(b) .. " got " .. tostring(a), 2) end end

-- two backpacks, worn in the backpack slot, with a recipe each
eq(equipdefs.backpack, "backpack"); eq(equipdefs.large_backpack, "backpack")
assert(registered.backpack.inventory_image == "backpack.png")
eq(recipes.backpack.recipe[2][2], "chest"); eq(recipes.large_backpack.recipe[2][2], "backpack")
eq(binds.open_backpack.def.default, 66)

-- nothing worn: B tells you, no screen
eq(backpack.size(), 0)
binds.open_backpack.fn(1)
eq(shown, nil); assert(said[1]:find("Wear a backpack"))

-- worn: 27 slots, items kept
equip.backpack = "backpack"
eq(backpack.size(), 27)
binds.open_backpack.fn(1)
assert(shown); eq(shown.size, 27); eq(shown.title, "Backpack")
shown.set(1, { name = "apple", count = 12 })
shown.set(2, { name = "wand", count = 1, meta = "a;b\tc%d" })
eq(shown.get(1).count, 12)
-- B again closes it, and the data is in the world's storage
binds.open_backpack.fn(1)
eq(shown, nil)
backpack.open()
eq(shown.get(1).name, "apple"); eq(shown.get(2).meta, "a;b\tc%d", "meta survives the saving")
eq(shown.get(3), nil)
-- no backpack inside a backpack
eq(shown.accepts({ name = "backpack", count = 1 }), false); eq(shown.accepts({ name = "large_backpack", count = 1 }), false)
eq(shown.accepts({ name = "apple", count = 1 }), true)
shown.set(1, nil)
eq(shown.get(1), nil)
backpack.close()

-- add(): stacks first, 64 max, what does not fit is returned
eq(backpack.add("apple", 10), 0)
local c = backpack.contents(); eq(#c, 2)                          -- the wand and the apples
eq(backpack.add("stone", 27 * 64), 128, "25 free slots take 1600, 128 are returned")
eq(backpack.add("stone", 1), 1, "full")

-- a smaller pack shows fewer slots; the rest wait
storage["backpack:slots"] = nil
equip.backpack = "large_backpack"; eq(backpack.size(), 54)
backpack.open(); eq(shown.size, 54); shown.set(54, { name = "gold", count = 3 }); backpack.close()
equip.backpack = "backpack"; backpack.open(); eq(shown.size, 27); backpack.close()
eq(backpack.contents()[1].name, "gold", "hidden slot content is kept")
equip.backpack = "large_backpack"; backpack.open(); eq(shown.get(54).count, 3); backpack.close()

-- a pack with a filter
backpack.register("quiver", { description = "Quiver", slots = 9, accepts = function(s) return s.name == "arrow" end })
equip.backpack = "quiver"; backpack.open()
eq(shown.size, 9); eq(shown.accepts({ name = "arrow", count = 1 }), true); eq(shown.accepts({ name = "apple", count = 1 }), false)
backpack.close()
eq(backpack.add("apple", 5), 5); eq(backpack.add("arrow", 5), 0)

-- the player's own stack source: listed for the death drop, cleared with the inventory
eq(#sources, 1)
local listed = sources[1].stacks(); assert(#listed >= 2)
sources[1].clear(); eq(#backpack.contents(), 0)

-- joined to a server: the inventory lives in the player's own game, so the backpack opens there too
engine.is_authority = function() return false end
equip.backpack = "backpack"
assert(backpack.open(), "opens on a joined game"); backpack.close()
print("backpack tests passed")
