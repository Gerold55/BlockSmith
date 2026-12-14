-- SPDX-License-Identifier: LGPL-2.1-or-later
-- Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
-- Light wells: volumetric shafts of coloured light that fall from a point (a ceiling lens, a stained-glass window).
-- The engine draws them in one screen pass (source/LightWells.h) and a game feeds it the list of lenses:
--
--   sky.set_light_wells{ wells = { { x = 10, y = 168, z = 4, radius = 8, length = 70, dir = {0.1, -1, 0.05}, phase = 1.3, intensity = 1 } } }
--
-- Refresh the list at least every 3 seconds (a mod that stops calling it can't leave beams behind). Up to 12 wells.
-- The numbers below can be given in the same call (only the ones you give change); sky.get_light_wells() reads them back and
-- sky.reset_light_wells() restores the engine's own. This file changes nothing until you edit it.
--
--   strength 0..3        overall amount (0 = off)
--   gain 0..2            brightness of the light in the air                       (0.075)
--   widen 0..2           how much wider the beam is at its far end                (0.55)
--   softness 0..1        0 = hard edge, 1 = fades from the middle                 (0.55)
--   striation 0..1       how streaky the light is                                 (0.55)
--   dispersion 0..1      how far the colours split across the beam (0 = one colour) (1)
--   pool_gain 0..4       brightness of the lit patch where the light lands        (0.55)
--   mote_gain 0..8       brightness of the dust motes                             (1.4)
--   fog_density 0..0.1   haze that dims the beams with distance                   (0.0042)
--   flow_speed 0..2      how fast the streaks drift                               (0.08)
--   steps 4..48          samples inside each beam (more = smoother, slower)       (14)
--   resolution_divisor 1..4   drawn at 1/n of the screen size (2 = half)          (2)
--   blur 0.5..3          softness of the upscale                                  (1.2)
--   core_color, mid_color, rim_color  {r,g,b} 0..2: gold core / prism cyan #4ECDC4 / magenta-violet rim
if sky.set_light_wells then
  sky.reset_light_wells()
end
