-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- Run: lua5.4 biomefinder_test.lua   (stubs get_biome with a world of stripes + a forest island at (500,-300))
local handlers, sent = {}, {}
engine = { get_player_position = function() return 0, 70, 0 end, get_player_look = function() return 0, 0 end }
chat = { register_command = function() end, send = function(t) sent[#sent + 1] = t end }
events = { on = function(n, f) handlers[n] = f end }
get_surface_height = function() return 70 end
get_biome = function(x, z)
    if (x - 500) ^ 2 + (z + 300) ^ 2 < 40 ^ 2 then return "forest" end
    return "plains"
end
dofile((arg and arg[0] or ""):gsub("tests/[^/]*$", "") .. "init.lua")
local function eq(a, b, m) if a ~= b then error((m or "") .. " expected " .. tostring(b) .. " got " .. tostring(a), 2) end end

eq(biomefinder.resolve("Deep Ocean"), "deep_ocean"); eq(biomefinder.resolve("sav"), "savanna"); eq(biomefinder.resolve("s"), nil, "ambiguous")
local x, z, d = biomefinder.find_now("forest", 0, 0)
assert(x, "found")
eq(get_biome(x, z), "forest")

assert(d < math.sqrt(500 ^ 2 + 300 ^ 2) - 40 + 24 * 1.5, "close to the true nearest: " .. d)
assert(not biomefinder.find_now("jungle", 0, 0, { radius = 600 }), "nothing within a small radius")
eq(biomefinder.direction(10, 0), "east"); eq(biomefinder.direction(0, -10), "north"); eq(biomefinder.direction(-5, 5), "south-west")
assert(math.abs(biomefinder.turn(0, 10, 0) - 90) < 1e-6, "target to the +z side is 90 to the right of yaw 0")
-- a spread search needs several steps
local s = biomefinder.find("forest", 0, 0, { per_step = 50 }); local n = 0
while not s:step() do n = n + 1 end
assert(n > 3, "spread over frames: " .. n)
-- command flow
handlers.chat_command({ text = "findbiome forest", reply = function(t) sent[#sent + 1] = t end })
for _ = 1, 400 do handlers.update({}) end
local found = false; for _, m in ipairs(sent) do if m:find("Nearest forest") then found = true end end
assert(found, "reported: " .. table.concat(sent, " | "))
assert(biomefinder.target and biomefinder.target.name == "forest")
-- ---- survey: the nearest spot of every biome
local sv = biomefinder.survey(0, 0, { radius = 640, step = 32 })
while not sv:step(500) do end
local list = sv:result()
assert(#list == 2 and list[1].name == "plains" and list[2].name == "forest", "survey finds both biomes")
assert(list[2].d > 400 and list[2].d < 640, "forest is about 580 away: " .. list[2].d)
-- ---- the compass item and dial (stubbed ui)
local drawn, registered, used = 0, {}, nil
engine.register_block = function(n) registered[n] = true end
engine.register_item_use = function(n, f) used = f end
engine.player_input = function() return { sneak = false } end
engine.get_player_name = function() return "ann" end
hotbar = { get_active_slot = function() return 1 end, get_slot_block = function() return "biomefinder:compass" end }
ui = { draw_circle = function() drawn = drawn + 1 end, draw_ring = function() end, draw_text = function() drawn = drawn + 1 end, draw_triangle = function() end,
       draw_rect = function() end, get_time = function() return os.clock() end }
g_CurrentModPath = "."
assert(loadfile("compass.lua"))()
assert(registered["biomefinder:compass"], "item registered")
biomefinder.compass.radius = 640
for _ = 1, 40 do handlers.render_hud({ W = 800, H = 600 }) end
assert(drawn > 0, "dial drawn")
used({}); assert(biomefinder.target and biomefinder.target.name == "forest", "right-click picks the nearest other biome")
used({}); assert(biomefinder.target.name == "forest", "only one other biome: it stays picked")
local c = biomefinder.color("some_modded_biome"); assert(#c == 3 and c[1] >= 0 and c[1] <= 1, "stable colours for new biomes")
print("compass tests passed")
print("biomefinder tests passed")
