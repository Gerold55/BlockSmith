-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- Run from this folder: lua5.4 xp_test.lua (or lupa). Checks the level curve, add/take/set, saving, the earning hooks, and routing to a joined player.
local storage, sent, touched = {}, {}, {}
local role = "local"        -- local: the player's own game | server
local modes = { Bob = "survival", Amy = "creative" }
engine = {
  get_storage = function(k) return storage[k] end, set_storage = function(k, v) storage[k] = v end,
  is_server = function() return role == "server" end,
  is_authority = function() return true end,
  get_player_name = function() return "Me" end,
  is_creative = function() return false end,
  get_player_mode = function(n) return modes[n] or "survival" end,
  send_to_player = function(n, ch, d) sent[#sent + 1] = { n, ch, d }; return true end,
}
entities = { _defs = { ["t:cow"] = {}, ["t:zombie"] = { damage = 3 }, ["t:boss"] = { xp = 50 }, ["t:range"] = { xp = { 10, 12 } } } }
playerdata = { touch = function(id) touched[#touched + 1] = id end, register = function() end }
survival = survival or {}; survival.xp_enabled = true   -- (XP is off by default now; the test needs it on)
dofile("../xp.lua")
local X = survival.xp
local function eq(a, b, m) if a ~= b then error((m or "") .. " expected " .. tostring(b) .. " got " .. tostring(a), 2) end end

-- Minecraft's curve: totals to reach a level
eq(X.total_for(0), 0); eq(X.total_for(1), 7); eq(X.total_for(5), 55); eq(X.total_for(10), 160); eq(X.total_for(15), 315)
eq(X.total_for(16), 352); eq(X.total_for(20), 550); eq(X.total_for(30), 1395); eq(X.total_for(31), 1507); eq(X.total_for(40), 2920)
for _, l in ipairs({ 0, 1, 7, 15, 16, 30, 31, 50 }) do eq(X.level_for(X.total_for(l)), l); eq(X.level_for(X.total_for(l + 1) - 1), l) end

-- add, level callbacks, progress
local levels, gains = {}, {}
X.on_level(function(l, old) levels[#levels + 1] = old .. ">" .. l end)
X.on_gain(function(n, why) gains[#gains + 1] = n .. why end)
X.load(); eq(X.points(), 0); eq(X.level(), 0)
X.add(6, "t"); eq(X.level(), 0); eq(X.progress(), 6 / 7)
X.add(2, "t"); eq(X.level(), 1); eq(levels[1], "0>1"); eq(gains[1], "6t")
X.add(100); eq(X.level(), 7)
assert(#touched > 0, "the player data is told")
eq(storage["survival:xp"], "108")
X.add(-1000); eq(X.points(), 0, "never below zero")
X.set_level(10); eq(X.points(), 160); eq(X.level(), 10)
X.set_points(165); eq(X.take_levels(3), true); eq(X.level(), 7); eq(X.points(), X.total_for(7) + 5, "the progress stays")
eq(X.take_levels(50), false); eq(X.level(), 7)
X.set_points(10 ^ 9); eq(X.points(), X.MAX_POINTS)

-- saving and loading
X.set_points(321); eq(storage["survival:xp"], "321")
X.set_points(0); storage["survival:xp"] = "321"; X.load(); eq(X.points(), 321, "loaded back")
storage["survival:xp"] = "junk"; X.load(); eq(X.points(), 0)
X.set_points(0)

-- earning: ores (random inside the range), nothing for other blocks or creative players, mobs by definition
math.randomseed(7)
local before = X.points()
for _ = 1, 20 do _G.on_block_broken(0, 0, 0, "ore_diamond", 0, "Me") end
assert(X.points() - before >= 60 and X.points() - before <= 140, "20 diamonds: 3-7 each")
local p = X.points(); _G.on_block_broken(0, 0, 0, "stone", 0, "Me"); _G.on_block_broken(0, 0, 0, "ore_iron", 0, "Me"); eq(X.points(), p)
-- on the world's side the player's game is told by a message
role = "server"; sent = {}
_G.on_block_broken(1, 1, 1, "ore_emerald", 0, "Bob"); eq(#sent, 1); eq(sent[1][1], "Bob"); eq(sent[1][2], "survival:xp"); assert(tonumber(sent[1][3]) >= 3)
sent = {}; _G.on_block_broken(1, 1, 1, "ore_emerald", 0, "Amy"); eq(#sent, 0, "creative players get none")
_G.on_entity_died(1, "t:zombie", "Bob", 0, 0, 0); eq(sent[1][3], "5", "hits back: 5")
sent = {}; _G.on_entity_died(1, "t:boss", "Bob", 0, 0, 0); eq(sent[1][3], "50")
sent = {}; _G.on_entity_died(1, "t:range", "Bob", 0, 0, 0); assert(tonumber(sent[1][3]) >= 10 and tonumber(sent[1][3]) <= 12)
sent = {}; _G.on_entity_died(1, "t:cow", "Bob", 0, 0, 0); assert(tonumber(sent[1][3]) >= 1 and tonumber(sent[1][3]) <= 3)
sent = {}; _G.on_entity_died(1, "t:cow", "", 0, 0, 0); eq(#sent, 0, "no killer, no xp")
-- the player's own game takes the message
role = "local"; X.set_points(0)
_G.on_server_message("survival:xp", "12"); eq(X.points(), 12)
_G.on_server_message("survival:xp", "100000"); eq(X.points(), 12, "absurd awards are ignored")
_G.on_server_message("survival:xp", "x"); eq(X.points(), 12)
-- singleplayer: the local player's gain is added at once
X.set_points(0); _G.on_block_broken(0, 0, 0, "ore_coal", 0, "Me"); assert(X.points() <= 2)
-- a mod's own ore and kill
X.register_block("mymod:ruby", 4, 4); X.set_points(0); _G.on_block_broken(0, 0, 0, "mymod:ruby", 0, "Me"); eq(X.points(), 4)
-- the draw functions are safe without a screen
eq(X.draw(0, 0, 100, 16), 0)
print("xp tests passed")
