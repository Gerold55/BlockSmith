-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- Run: lua5.4 skycolors_test.lua   (stubs the engine; checks registration, lookup priority and the fade)
engine = { is_server = function() return false end, is_in_game = function() return true end, get_player_position = function() return 0, 70, 0 end }
local calls = {}
sky = setmetatable({}, { __index = function(_, k) return function(...) calls[#calls + 1] = { k, ... } end end })
dimensions = { current = function() return DIM end }
get_biome = function() return BIOME end
DIM, BIOME = "overworld", "plains"
dofile((arg and arg[0] or ""):gsub("tests/[^/]*$", "") .. "init.lua")
local function eq(a, b, m) if a ~= b then error((m or "") .. " expected " .. tostring(b) .. " got " .. tostring(a), 2) end end
eq(skycolors.look_for("overworld", "plains"), nil, "plains has no look")
assert(skycolors.look_for("overworld", "desert").tint[4] > 0.1)
skycolors.register_dimension("x:y", { fog = { 1, 0, 0 }, tint = { 0, 0, 1, 0.5 } })
eq(skycolors.look_for("x:y", "desert").fog[1], 1, "dimension wins over biome")
-- a tick in the desert: the tint fades in
DIM, BIOME = "overworld", "desert"
for _ = 1, 100 do on_update(0.1) end
assert(skycolors.current().tint[4] > 0.12, "tint reached the desert's")
BIOME = "plains"
for _ = 1, 300 do on_update(0.1) end
assert(skycolors.current().tint[4] < 0.01, "tint faded out again: " .. skycolors.current().tint[4])
-- the fog look snaps in a dimension and is cleared when leaving
DIM = "x:y"; for _ = 1, 20 do on_update(0.1) end
DIM = "overworld"; calls = {}; for _ = 1, 20 do on_update(0.1) end
local cleared = false; for _, c in ipairs(calls) do if c[1] == "clear_fog_color" then cleared = true end end
assert(cleared, "fog cleared on leaving")
print("skycolors tests passed")
