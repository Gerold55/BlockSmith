do
local t, state = 0, "menu"
local function P(...) local p = table.pack(...); for i = 1, p.n do p[i] = tostring(p[i]) end; print("[SHOT] " .. table.concat(p, " ")) end
events.on("update", function(e)
  t = t + e.dt
  if state == "menu" and t > 4 then
    engine.play_world(engine.create_world("shot", "1234", {}) or "shot"); state, t = "loading", 0
  elseif state == "loading" and engine.is_in_game and engine.is_in_game() and t > 6 then
    state, t = "settle", 0; pcall(function() engine.set_player_physics(engine.get_player_name(), {gravity = 0}); sky.set_time(0.75); sky.set_time_speed(0) end)
    local x, y, z = engine.get_player_position(); VX, VY, VZ = 40.5, 110, 40.5
  elseif state == "settle" then
    engine.set_player_position(VX, VY, VZ); engine.set_player_look(45, -35)
    if t > 25 then P("scene 1"); state, t = "shoot", 0 end
  elseif state == "shoot" then
    engine.set_player_position(VX, VY, VZ)
    if t > 3 then P("done"); state = "done" end
  end
end)
end
