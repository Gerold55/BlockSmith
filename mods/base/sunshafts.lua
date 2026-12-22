-- SPDX-License-Identifier: LGPL-2.1-or-later
-- Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
-- Sun shafts (beams of sunlight in the air; lighting quality High). EVERY number of the look is set here, so a game or
-- mod can change it without touching C++:  sky.set_sun_shafts{ air_scatter = 0.8, steps = 24 }
-- Only the fields you give change; sky.get_sun_shafts() reads them back; sky.reset_sun_shafts() restores the engine's own.
-- The values below are the engine's defaults (this file changes nothing until you edit it).
--
--   cost / quality
--     steps               1..64     samples along each view ray (more = smoother beams, slower)
--     trace_steps         1..96     blocks stepped through on each ray toward the sun
--     trace_distance      4..256    how far toward the sun the shade check reaches, blocks
--     max_distance        4..256    how far into the air beams are looked for, blocks
--     water_max_distance  4..256    the same under water
--     resolution_divisor  1..4      glow drawn at 1/n of the screen size (2 = half; 4 is cheapest)
--     blur                0.5..4    softness of the upscale
--   air
--     air_scatter  0..0.95  how much light scatters forward (toward the sun) rather than evenly
--     air_scale    0..2     strength of that forward scatter
--     air_base     0..1     the even glow the air always has
--     sky_gain     0..1     brightness looking at open sky      ground_gain 0..1  brightness looking at the ground
--   sun_shine  0..1   the tight bright core around the sun       sun_halo  0..1   the wide faint halo around it
--                     (open sky only; players scale both with Settings > Video > Sun Shine, Advanced)
--   water
--     water_scatter, water_scale, water_base, water_gain   the same for water
--     water_depth_fade  0..4  how fast beams fade with depth       water_travel_fade 0..4  with distance to the eye
--     water_color  {r,g,b}  tint of beams in water     water_absorb {r,g,b} 0..4  how fast red/green/blue die out
--   strength  0..2  overall amount (the world's mod usually sets this: sky.set_sun_shafts(0.5))
if sky.set_sun_shafts then
  sky.set_sun_shafts{
    strength = 0.8,
    steps = 24, trace_steps = 32, trace_distance = 80, max_distance = 110, water_max_distance = 24,
    resolution_divisor = 2, blur = 1.5,
    air_scatter = 0.55, air_scale = 0.30, air_base = 0.004, sky_gain = 0.022, ground_gain = 0.05,
    sun_shine = 0.07, sun_halo = 0.012,
    water_scatter = 0.35, water_scale = 0.08, water_base = 0.03, water_gain = 16,
    water_depth_fade = 0.4, water_travel_fade = 0.8,
    water_color = { 0.55, 0.9, 1.0 }, water_absorb = { 0.16, 0.06, 0.045 },
  }
end
