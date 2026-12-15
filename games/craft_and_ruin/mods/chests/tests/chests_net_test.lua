-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- Run from this folder: lua5.4 chests_net_test.lua (or lupa). Plays the SERVER's side and two joined players' sides in one Lua state:
-- messages the server sends are fed to on_server_message, messages a player sends go to on_mod_message with that player's name.
local world, meta, data, ids, names = {}, {}, {}, {}, {}
local function key(x, y, z) return x .. "," .. y .. "," .. z end
local registered, shown = {}, nil
local sent_to, sent_server = {}, {}
local players = { bob = { x = 0.5, y = 5, z = 0.5 }, amy = { x = 1.5, y = 5, z = 0.5 } }
local authority = true
engine = {
  get_block_id = function(n) return ids[n] or 0 end,
  register_block = function(n, r, g, b, tex, ov, props) registered[n] = props; if not ids[n] then ids[n] = #names + 1; names[#names + 1] = n end end,
  get_block_name = function(x, y, z) return world[key(x, y, z)] or "air" end,
  set_block = function(x, y, z, n) world[key(x, y, z)] = n; meta[key(x, y, z)] = nil; data[key(x, y, z)] = nil end,
  get_metadata = function(x, y, z) return meta[key(x, y, z)] or 0 end,
  set_block_meta = function(x, y, z, n, m) meta[key(x, y, z)] = m end,
  get_block_data = function(x, y, z) return data[key(x, y, z)] end,
  set_block_data = function(x, y, z, d) data[key(x, y, z)] = d; return true end,
  get_block_description = function(n) return registered[n] and registered[n].description or n end,
  is_authority = function() return authority end,
  get_player_info = function(name) return players[name] end,
  send_to_player = function(name, ch, d) sent_to[#sent_to + 1] = { name, ch, d }; return true end,
  send_to_server = function(ch, d) sent_server[#sent_server + 1] = { ch, d }; return true end,
}
for _, n in ipairs({ "planks_oak", "planks_birch", "apple", "stone", "gold" }) do engine.register_block(n, 1, 1, 1, "x.png", nil, {}) end
survival = { register_craft = function() end,
  inventory = { open_container = function(spec) shown = spec; return true end, set_open = function(w) if not w and shown then local s = shown; shown = nil; if s.on_close then s.on_close() end end end } }
package.path = "../../../../../lualib/?.lua;" .. package.path
package.loaded.clock = { after = function(_, fn) fn() end }      -- (the lid steps at once)
dofile("../init.lua")
local containers = require("containers")
local function eq(a, b, m) if a ~= b then error((m or "") .. " expected " .. tostring(b) .. " got " .. tostring(a), 2) end end
local function take(to, ch) for i, m in ipairs(sent_to) do if (not to or m[1] == to) and m[2] == ch then table.remove(sent_to, i); return m[3] end end end

world[key(0, 5, 0)] = "chest"; meta[key(0, 5, 0)] = 2
_G.on_block_placed(0, 5, 0, "chest", "me")
containers.at(0, 5, 0):add("main", "apple", 5)

-- bob (joined) opens it: the server answers with the slots and the lid opens
_G.on_mod_message("bob", "chests:open", "0,5,0")
local msg = take("bob", "chests:screen"); assert(msg, "bob got the screen")
eq(world[key(0, 5, 0)], "chest_open", "the lid opens for the first viewer")
authority = false                                                    -- from here on this state is a joined player's game
_G.on_server_message("chests:screen", msg)
authority = true
assert(shown and shown.size == 27 and shown.get(1).name == "apple" and shown.get(1).count == 5)
local bob_screen = shown

-- bob moves the apples out and stone in: the server's chest changes
bob_screen.set(1, nil)
bob_screen.set(2, { name = "stone", count = 3 })
for _, m in ipairs(sent_server) do _G.on_mod_message("bob", m[1], m[2]) end; sent_server = {}
eq(containers.at(0, 5, 0):count("main", "apple"), 0); eq(containers.at(0, 5, 0):count("main", "stone"), 3)

-- amy opens it too: she sees the new contents, the lid stays as it is
_G.on_mod_message("amy", "chests:open", "0,5,0")
local amsg = take("amy", "chests:screen"); assert(amsg:find("stone,3"), "amy sees bob's move")
authority = false; _G.on_server_message("chests:screen", amsg); authority = true
local amy_screen = shown
-- bob puts gold in slot 3: amy is told
bob_screen.set(3, { name = "gold", count = 2 })
for _, m in ipairs(sent_server) do _G.on_mod_message("bob", m[1], m[2]) end; sent_server = {}
local upd = take("amy", "chests:slot"); assert(upd and upd:find("gold,2"), "amy hears about slot 3")
authority = false; _G.on_server_message("chests:slot", upd); authority = true
eq(amy_screen.get(3).name, "gold")

-- two players grab the same stack: the second is refused and told the truth
authority = false
-- (amy's view is current; make bob's move first, then amy's stale one)
authority = true
containers.at(0, 5, 0):set_stack("main", 2)                          -- the stone is gone behind amy's back
_G.on_mod_message("amy", "chests:set", "0,5,0|2|stone,3,|")          -- amy "takes" the stone she saw
local truth = take("amy", "chests:slot"); assert(truth and truth:match("^0,5,0|2|$"), "amy is told slot 2 is empty: " .. tostring(truth))
eq(containers.at(0, 5, 0):count("main", "stone"), 0)

-- sanity: not a viewer, too far, a made-up item, a huge stack, a bad slot
_G.on_mod_message("zed", "chests:set", "0,5,0|4|apple,5,|"); eq(containers.at(0, 5, 0):count("main", "apple"), 0)
players.amy.x = 40; _G.on_mod_message("amy", "chests:set", "0,5,0|4|apple,5,|"); eq(containers.at(0, 5, 0):count("main", "apple"), 0, "too far"); players.amy.x = 1.5
_G.on_mod_message("amy", "chests:set", "0,5,0|4||nothing_real,1,"); eq(containers.at(0, 5, 0):count("main", "nothing_real"), 0)
_G.on_mod_message("amy", "chests:set", "0,5,0|4||apple,500,"); eq(containers.at(0, 5, 0):count("main", "apple"), 0)
_G.on_mod_message("amy", "chests:set", "0,5,0|99||apple,1,"); _G.on_mod_message("amy", "chests:set", "0,5,0|x||apple,1,")
players.zed = { x = 100, y = 5, z = 0 }; _G.on_mod_message("zed", "chests:open", "0,5,0"); eq(take("zed", "chests:screen"), nil, "out of reach: no screen")
_G.on_mod_message("amy", "chests:open", "nonsense"); _G.on_mod_message("amy", "chests:open", "9,9,9")

-- the lid closes only when the last viewer leaves
_G.on_mod_message("bob", "chests:close", "0,5,0"); eq(world[key(0, 5, 0)], "chest_open", "amy still looks")
_G.on_player_leave("amy"); eq(world[key(0, 5, 0)], "chest", "the last viewer left: lid closed")

-- breaking the chest closes screens
_G.on_mod_message("bob", "chests:open", "0,5,0"); take("bob", "chests:screen")
_G.on_block_broken(0, 5, 0, "chest_open", 2, "bob")
assert(take("bob", "chests:gone"), "bob is told the chest is gone")

-- the host's own screen and a guest at the same chest: the guest hears the host's moves
world[key(0, 5, 0)] = "chest"; meta[key(0, 5, 0)] = 2; _G.on_block_placed(0, 5, 0, "chest", "me")
assert(chests.open(0, 5, 0)); local host = shown
_G.on_mod_message("bob", "chests:open", "0,5,0"); take("bob", "chests:screen")
host.set(5, { name = "gold", count = 7 })
local hm = take("bob", "chests:slot"); assert(hm and hm:find("^0,5,0|5|gold,7"), "the guest hears the host: " .. tostring(hm))
print("chests net tests passed")
