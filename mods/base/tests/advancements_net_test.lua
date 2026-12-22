-- SPDX-License-Identifier: LGPL-2.1-or-later
-- Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
-- Run: lua5.4 advancements_net_test.lua (from this folder). A server fires the client-side triggers for a joined player
-- (after checking them), and a joined game receives its state with on_server_message.
local store, sent, role = {}, {}, "server"
local function eq(a, b, m) if a ~= b then error((m or "") .. " expected " .. tostring(b) .. " got " .. tostring(a), 2) end end
engine = {
  get_storage = function(k) return store[k] end, set_storage = function(k, v) store[k] = v end,
  is_server = function() return role == "server" end, is_authority = function() return role == "server" end,
  is_in_game = function() return role == "server" or role == "client" end,
  get_player_name = function() return "Me" end,
  send_to_player = function(n, ch, d) sent[#sent + 1] = { n, ch, d }; return true end,
  send_to_server = function(ch, d) sent[#sent + 1] = { "server", ch, d }; return true end,
  get_online_players = function() return { { name = "Bob" } } end,
  get_player_info = function(n) return { name = n, x = 100, y = 10, z = 100 } end,
  get_connection_status = function() return { state = "joined" } end,
}
advancements = {}
dofile("../advancements.lua")
advancements.register("t:wood", { title = "Wood", criteria = { got = { trigger = "inventory_changed", conditions = { item = "log" } } } })
advancements.register("t:far", { title = "Far", criteria = { here = { trigger = "location", conditions = { biome = "desert" } } } })

-- the client's reports are checked and fired for that player
on_mod_message("Bob", "advancements:report", "inventory_changed|count=1;item=log")
eq(advancements.has("Bob", "t:wood"), true, "inventory report grants")
on_mod_message("Amy", "advancements:report", "location|biome=desert;x=900;z=900")
eq(advancements.has("Amy", "t:far"), false, "a position far from the player is refused")
on_mod_message("Amy", "advancements:report", "location|biome=desert;x=105;z=95")
eq(advancements.has("Amy", "t:far"), true, "a close one is accepted")
on_mod_message("Cat", "advancements:report", "block_broken|block=log")      -- not a client trigger
on_mod_message("Cat", "advancements:report", "garbage")
eq(#advancements.completed("Cat"), 0)
-- the pull
sent = {}; on_mod_message("Bob", "advancements:hello", "1")
eq(sent[1][1], "Bob"); eq(sent[1][2], "advancements")
local text = sent[1][3]
-- progress is kept per player in the world's storage
local n = 0; for k in pairs(store) do if k:find("Bob") or k:lower():find("advancements") then n = n + 1 end end
assert(n > 0, "progress saved in storage")
-- a joined game reads it
role = "client"
on_server_message("advancements", text)
eq(advancements.available(), true)
-- and asks for it once it has joined, then reports instead of firing
sent = {}; on_update(0.1); eq(sent[1][2], "advancements:hello"); on_update(0.1); eq(#sent, 1, "only once")
print("advancements net tests passed")
