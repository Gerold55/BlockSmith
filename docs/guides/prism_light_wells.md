# Prism Light-Wells (the Prism Chasm's ceiling lenses)

The Chasm's roof is **solid rock to the top (bedrock above y 250). There is no sky and no opening.** The round features in the ceiling are *Prism Apertures*: ancient optical fixtures that store, amplify and refract light, the same light-weaving technology as the 5x5 Sun-Well portal. They throw prismatic god-rays down into the cavern.

## 1. Structure (worldgen, `prism/dimension.lua`)

A circular lens, radius 7-11 (ragged by 14%), set flush in the roof underside `y = cy` (`PRISM.ceiling` 168 + noise 0-8), `d` = distance in radii:

| d | y = cy, cy+1 | Block |
|---|---|---|
| 0.00-0.42 | core | Solar Glass (glows, light 8) |
| 0.42-0.58 | ring | Gilded Glass |
| 0.58-0.72 | ring | Bronze Trim |
| 0.72-0.88 | inner bezel | Carved Limestone |
| 0.88-1.00 | outer bezel, stands 1 block proud | Travertine + Limestone |
| 1.00-1.25 | lip | Limestone; leaves and vines hang from it |

Everything above (`cy+2` .. 255) is stone, the top 6 layers bedrock. Section through the middle:

```
 bedrock  ################################
 stone    ################################
 stone    ####|        solid         |####
 cy+1     ####|LL BB GG SS SS GG BB LL|####     S Solar Glass core
 cy       ####|LL BB GG SS SS GG BB LL|####     G Gilded Glass  B Bronze  L Limestone
 cy-1       tt[L                    L]tt         bezel stands 1 block proud
            vines       . rays .       vines
```
Plan (radius 9 example): core 4 wide, glass ring, bronze ring, limestone bezel.

**Placement:** one candidate per 80x80 cell (`PRISM.aperture_cell`), 90% (`aperture_chance`), jittered so two never touch. The ground under a lens rises into a sunlit meadow (kept clear of trees and aqueducts) and **the Sun-Well portal arrives in the nearest one** (`PRISM.nearest_aperture`). Floating islands sit at y 122 / 134, rock pillars and ziggurats avoid lenses.

**Lens layers (v4), from the middle out:** Solar Glass eye (d<0.30), then a ring of **stained glass** in six hues (`prism:lens_rose|violet|blue|cyan|green|gold`, twelve sectors, a bronze ring between two bands, bronze spokes between the panes), a Bronze Trim ring, a Limestone bezel one block proud of the rock, a Travertine rim. The ceiling round every lens is a forest of 2x2 hanging stone beams (chance 0.34 within 3.4 radii, 0.06 elsewhere, 5..35 blocks long), as in the concept art.

**The light is no longer made of blocks.** It is the engine's *light-well shader*, which draws a tilted cone from each lens (section 2). The worldgen places no `prism:shaft*` blocks any more (they are still registered, old worlds and mods can use them). Terrain version 4.

## 2. The light-well shader (built in)

**Files:** `source/LightWells.h` (header-only, so `CMakeLists.txt` is unchanged; GLSL inside), `sky.set_light_wells` in `source/EngineLua.cpp`, the drawing call in `source/main.cpp` (right after the sun shafts), the look numbers documented in `mods/base/lightwells.lua`, the feeder `games/craft_and_ruin/mods/prism/lightwells.lua`. Vulkan blobs were regenerated (`LightWells` x2 in `ShaderBlobs.h`).

**How it works (one fullscreen pass at half size, then a soft additive upscale):**
1. The depth buffer is copied; for every pixel the view ray ends at the scene (or 600 blocks away on open air), so beams pass *behind* pillars and islands and are cut by them.
2. Each well (up to 12) is a cone: apex disc at the lens, axis `dir` (tilted a little, each lens its own way), length `length`, radius `radius` growing by `widen` along its length. The ray is clipped against the cone's bounding cylinder analytically and only that stretch is marched (`steps` samples); pixels that miss every cone cost almost nothing.
3. At each sample: soft edge (`softness`), fade in under the lens and out along the length (`(1 - s/L)^1.15`), long drifting **striations** (angle-based noise, `striation`), slow bands travelling down the beam, an extra-bright hot spot right under the lens.
4. **Dispersion:** the colour depends on the distance from the axis: warm gold core, prism cyan `#4ECDC4` in the middle, magenta-violet at the rim (`core_color`, `mid_color`, `rim_color`), shifted along the length so the beam slowly cycles. `dispersion = 0` makes it one colour.
5. **Dust motes:** a hashed 3D grid (about 1.1 blocks) drifting down; a few cells light up and twinkle inside the beam (`mote_gain`).
6. **Pools / caustics:** where the cone meets something solid (an island, a temple roof, the meadow) that surface gets a pool of coloured light with a moving caustic pattern (`pool_gain`).
7. Hazing: everything is dimmed by `exp(-distance * fog_density)` so far beams sink into the cave haze like the world does; a soft shoulder `g/(1+1.6g)` stops overlaps burning out.

It reads nothing from the voxel world and works at every lighting quality. The wells have to be refreshed at least every 3 seconds: `lightwells.lua` of the Prism mod does it five times a second while the player is in `prism:chasm` and clears them on leaving, so a crash or a mod that stops cannot leave beams behind.

**Using it from another mod:**
```lua
sky.set_light_wells{
  wells = { { x = 10, y = 168, z = 4, radius = 8, length = 70, dir = { 0.1, -1, 0.05 }, phase = 1.3, intensity = 1 } },
  gain = 0.15, striation = 0.7,           -- any look number, only the ones given change
}
sky.get_light_wells(); sky.clear_light_wells(); sky.reset_light_wells()
```
Prism tuning: `PRISM.light_tilt` (0.16 = about 9 degrees), `PRISM.light_range` (300), `PRISM.light_reach` (1.02 of the way to the meadow).

**Checked:** Linux client on software OpenGL and on Mesa lavapipe (Vulkan, validation layer on, no errors in the log): beams, motes, dispersion, and beams cut by pillars were seen in screenshots. **Not checked:** a real GPU (cost of the pass: 12 cones x 14 steps at half size, expected small, not measured; lower `steps` / raise `resolution_divisor` if needed), multiplayer, Windows.

## 3. Notes for texture artists

- **Core (Solar Glass):** a bright white-gold faceted lens, not a flat panel: concentric facets, a hot centre, faint cyan (#4ECDC4) on the facet edges. It must look lit from within and slightly overexposed, never like daylight or a hole.
- **Gilded Glass ring:** amber glass with thin dark lead lines, so it reads as inlaid glass in a frame.
- **Bronze Trim ring:** dark green-brown patina with bright worn edges and rivet dots; sets the "ancient machinery" tone.
- **Limestone bezel:** weathered, mossy at the underside, with carved radial notches (like a clock/astrolabe). Straight geometric lines are what say "built", not "cave opening".
- Looking up from below, the player must see the rim, ring and bezel *before* the light. Keep the surrounding roof rock dark, so the lens is the brightest thing in the cave.
- Rays: soft core, pastel rainbow fringe, faint dust sparkles. Nothing blue-sky or cloud coloured.

## Keeping the frame rate steady (adaptive quality)

The beams are the one pass in the Chasm whose cost depends on what you look at, so they watch the frame rate themselves.
Every frame they measure how long the frame took. When frames run clearly over the target for a moment, they drop one of four
quality levels; when there has been room for a while, they climb back (each climb that is followed by a drop makes the next
climb wait twice as long, up to a minute, so it settles instead of flickering).

| level | steps | image size |
|---|---|---|
| 0 | as set (`steps`) | 1/`resolution_divisor` |
| 1 | 70 % | same |
| 2 | 50 % | one step smaller |
| 3 | 35 % | two steps smaller |

Lua (`sky.set_light_wells{...}`): `adaptive` (1 = on, the default; 0 = always full quality) and `target_fps` (24..240, default 60).
Prism mod: `PRISM.light_off = true` switches the beams off completely, for comparing frame rates.

With `BS_PROFILE=1` the report has a line `GPU light wells: avg .. ms; adaptive quality level N`. If that line stays small
(under about 2 ms) the beams are not what limits the frame rate.
