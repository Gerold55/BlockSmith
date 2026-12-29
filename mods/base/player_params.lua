-- SPDX-License-Identifier: LGPL-2.1-or-later
-- Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
-- Player movement numbers. The engine moves players with a fixed algorithm (PlayerMovement.cpp: collision, swimming,
-- stepping), but HOW FAST and HOW HIGH are data, set here. They are the engine's classic values, so nothing changes
-- until you change them. The server's numbers are sent to every joined player, so everybody moves the same way.
--
--   engine.set_player_params{ walk = 4.3, sprint = 7, sneak = 1.3, fly = 10.9, fly_sprint = 21.6, fly_vertical = 7.5,
--     fly_glide = 12, jump = 8, gravity = 22, water_gravity = 4, water_drag = 0.85, swim_up = 4, swim_down = 3,
--     surface_kick = 6.5, step_height = 0.6, sneak_drop = 0, sneak_height = 1.8, glide_height = 1.8 }
--   engine.get_player_params()  /  engine.reset_player_params()
--
-- (Per-player, temporary changes - speed potions, slow falling - are multipliers: engine.set_player_physics(name, {speed=..}).
--  A dimension's gravity multiplier is its own setting.)
if engine.set_player_params then engine.set_player_params({
  walk = 4.3, sprint = 7.0, sneak = 1.3,
  fly = 10.9, fly_sprint = 21.6, fly_vertical = 7.5, fly_glide = 12.0,
  jump = 8.0, gravity = 22.0,
  water_gravity = 4.0, water_drag = 0.85, swim_up = 4.0, swim_down = 3.0, surface_kick = 6.5,
  step_height = 0.6,
  sneak_height = 1.8, glide_height = 1.8,   -- shorter than 1.8: sneaking or gliding players fit lower gaps
}) end
