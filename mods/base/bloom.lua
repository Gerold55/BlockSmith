-- SPDX-License-Identifier: LGPL-2.1-or-later
-- Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
-- Bloom (bright things glow). EVERY number of the look is set here, so a game or mod can change it without touching C++:
--   sky.set_bloom{ strength = 0.8, up_weight = 1.0, tint = {1, 0.9, 0.8} }
-- Only the fields you give change; sky.get_bloom_params() reads them back; sky.reset_bloom() restores the engine's own.
-- (sky.set_bloom(0.8, 0.7) still works: strength, threshold.) The player decides whether bloom is on at all
-- (Settings > Video, Advanced) and has their own "Bloom Amount" slider that multiplies the strength.
-- The values below are the engine's defaults (this file changes nothing until you edit it).
--
--   strength              0..2     how much things glow
--   threshold             0..0.99  how bright a pixel must be to glow
--   levels                1..5     copies in the blur chain: fewer = tighter, cheaper glow; 5 = wide soft halo
--   up_weight             0..2     how much each wider level adds to the next (the halo's strength)
--   composite_scale       0..2     overall scale onto the frame (strength is multiplied by this)
--   brightness_mix        0..1     brightness measured as luminance (0) .. the brightest channel (1)
--   knee_power            1..4     how sharply the glow rises above the threshold (2 = smooth, 4 = only the brightest)
--   rolloff               0..1     soft roll-off so very bright glow never clips (0 = linear)
--   tint                  {r,g,b}  0..2 colour cast of the glow (default a touch warm)
--   traced_min_threshold  0..1     with traced lighting on (Shaders Low/High) the threshold is at least this
--   traced_strength_scale 0..2     ... and the strength is multiplied by this
if sky.set_bloom then
  sky.set_bloom{
    strength = 0.6, threshold = 0.75,
    levels = 5, up_weight = 0.8, composite_scale = 0.55, brightness_mix = 0.5, knee_power = 2, rolloff = 1,
    tint = { 1.0, 0.97, 0.92 },
    traced_min_threshold = 0.88, traced_strength_scale = 0.7,
  }
end
