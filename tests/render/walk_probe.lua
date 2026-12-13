do
local t, state = 0, "menu"
local function P(...) local p = table.pack(...); for i = 1, p.n do p[i] = tostring(p[i]) end; print("[SHOT] " .. table.concat(p, " ")) end
events.on("update", function(e)
  t = t + e.dt
  if state == "menu" and t > 4 then
    engine.play_world(engine.create_world("shot", "1234", {}) or "shot"); state, t = "loading", 0
  elseif state == "loading" and engine.is_in_game and engine.is_in_game() and t > 6 then
    state, t = "walk", 0; PX, PY, PZ = engine.get_player_position()
  elseif state == "walk" then
    PX = PX + 12 * math.min(e.dt, 0.1)           -- 12 blocks/second across new terrain
    engine.set_player_position(PX, PY, PZ)
    if t > 50 then P("done"); state = "done" end
  end
end)
end
