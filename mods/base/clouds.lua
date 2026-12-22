-- SPDX-License-Identifier: LGPL-2.1-or-later
-- Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
-- Cloud looks: the weather looks the clouds fade to with clouds.set_weather(name, seconds).
-- The engine has NONE built in any more: every look is data registered here, so a game or mod can change,
-- replace or add one (register the same name again) without touching C++.
--
--   threshold: higher = fewer clouds, above 1 = none, below 0 = every cell (one solid mass)
--   clump:     0 = scattered puffs, 1 = bunched into big masses
--   darken:    0..1, storm darkening      thickness / height: blocks      speed: factor on the base drift speed (1 = as is)
--   color / night_color: {r, g, b} (0..1) or "#rrggbb"
--
-- Add your own from any mod:  clouds.register_look("ashfall", { threshold = 0.3, clump = 1, darken = 0.5, color = "#555555" })
-- then clouds.set_weather("ashfall", 20)  (fades over 20 seconds).

local looks = {
  clear    = { threshold = 1.05, clump = 0.0, darken = 0.0, thickness = 2.0, height = 150, color = { 1, 1, 1 },
               night_color = { 0.15, 0.18, 0.28 }, speed = 1.0 },
  cloudy   = { threshold = 0.5, clump = 0.3, darken = 0.1, thickness = 3.0, height = 150, color = { 0.92, 0.92, 0.92 },
               night_color = { 0.12, 0.14, 0.22 }, speed = 1.0 },
  rain     = { threshold = 0.36, clump = 0.6, darken = 0.35, thickness = 4.0, height = 145, color = { 0.62, 0.62, 0.62 },
               night_color = { 0.08, 0.09, 0.15 }, speed = 1.25 },
  -- One huge, dark, low, thick storm cloud over everything
  storm    = { threshold = -0.01, clump = 1.0, darken = 0.7, thickness = 9.0, height = 128, color = { 0.30, 0.31, 0.34 },
               night_color = { 0.04, 0.04, 0.07 }, speed = 1.6 },
  -- Snow clouds bunch together into big soft-grey masses
  snow     = { threshold = 0.4, clump = 1.0, darken = 0.15, thickness = 5.0, height = 140, color = { 0.86, 0.87, 0.90 },
               night_color = { 0.14, 0.15, 0.20 }, speed = 1.0 },
  blizzard = { threshold = 0.2, clump = 1.0, darken = 0.3, thickness = 7.0, height = 135, color = { 0.75, 0.77, 0.80 },
               night_color = { 0.10, 0.11, 0.15 }, speed = 1.8 },
}
looks.thunder = looks.storm        -- (same look, the name the weather mod uses)

-- How fast the clouds drift, blocks per second: Minecraft's own (0.03 blocks a tick). This is the game's number, set once:
-- weather never changes it (a look only scales it with `speed`), so changing it here changes every weather the same way.
clouds.set_scroll_speed(0.6)

for name, look in pairs(looks) do clouds.register_look(name, look) end

-- ------------------------------------------------------------------------------------------------------------------
-- The SHAPE of the sky: how the cloud pattern is made and drawn. Looks (above) change the weather; the shape changes
-- what the clouds are made of. Change any of it from any mod:  clouds.set_shape{ wind_x = 0, wind_z = 1 }  (clouds drift
-- south), clouds.get_shape() reads it back, clouds.reset_shape() restores the engine's own. Only the fields you give change.
-- The values below are the engine's defaults (listing them changes nothing); out-of-range numbers are clamped.
--
--   pattern
--     seed 0           changes the pattern (0 = the classic one)     tile_cells 16..256  the pattern repeats every n cells
--     large_group 1..128 / medium_group / small_group   how many cells wide each layer of noise is
--     stretch_x 1..8   1 = round blobs, 2 = the classic long streaks
--     scatter_large, scatter_small            weights of the layers for scattered puffs (look clump = 0)
--     bunch_large, bunch_medium, bunch_small  weights for bunched masses (look clump = 1)
--   drawing
--     shade_top, shade_bottom, shade_east_west, shade_north_south   brightness of each face, 0..1.5
--     texture_scale     blocks per repeat of a clouds.set_texture picture
--     day_slope, day_offset   night colour -> day colour as the sun rises: clamp(sunHeight * slope + offset, 0, 1)
--     fancy_radius, fast_radius   tiles drawn around you with Settings > Clouds Fancy / Fast (1..6)
--   drift
--     wind_x, wind_z    the direction the clouds drift (only the direction counts, 0,0 = no drift); speed is clouds.set_scroll_speed
if clouds.set_shape then
  clouds.set_shape{
    seed = 0, tile_cells = 128, large_group = 24, medium_group = 16, small_group = 8, stretch_x = 2,
    scatter_large = 0.45, scatter_small = 0.55, bunch_large = 0.6, bunch_medium = 0.3, bunch_small = 0.1,
    shade_top = 1.0, shade_bottom = 0.65, shade_east_west = 0.85, shade_north_south = 0.75,
    texture_scale = 16, day_slope = 2.0, day_offset = 0.5, fancy_radius = 3, fast_radius = 1,
    wind_x = 1, wind_z = 0,
  }
end
