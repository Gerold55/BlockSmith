# Graphics settings and low-spec play

BlockSmith is meant to run on bad PCs. Settings > Video has the same kind of "Fast / Fancy"
switches Minecraft has, plus three presets that set them all at once.

## What the player sees (Settings > Video)

| Setting | Choices | What it does |
|---|---|---|
| **Graphics Preset** | Low-end / Fast / Balanced / Fancy | Sets view distance, leaves, particles, clouds and the shader options together. None is lit while the settings are mixed. |
| Render Distance | 2 - 16 chunks | How far the world is drawn. The biggest single cost. |
| Max Framerate | 30 - 260 fps (260 = Unlimited) | Frame limit while VSync is off. Saves power and heat. |
| **Leaves** | Fast / Fancy | Fast: no faces between two leaf blocks, so a tree is a hollow shell. Far fewer triangles, nearly the same look from outside. |
| **Particles** | All / Decreased / Minimal | Keeps 100% / 50% / 15% of every particle (block bits, smoke, sparks, mod particles). Rain and snow are thinned too (100% / 60% / 35%). |
| **Clouds** | Off / Fast / Fancy | Fast draws 9 cloud tiles instead of 49. Off draws none. |
| Waving Water, Leaves & Plants | On / Off | (Shaders section) Off: everything stands still. |
| **Ambient Occlusion** | On / Off | Soft dark corners where blocks meet, baked into the chunk meshes when they are built. Off: flat faces, and chunks are built faster. Changing it builds every chunk again. |
| Shaders, Bloom, Mirrors, ... | | Unchanged; the presets switch them. |

What each preset sets:

| | Low-end | Fast | Balanced | Fancy |
|---|---|---|---|---|
| Render distance | 4 (capped) | 6 | 10 | 14 |
| Leaves | Fast | Fast | Fancy | Fancy |
| Particles | Minimal | Minimal | Decreased | All |
| Clouds | Off | Fast | Fancy | Fancy |
| Shaders (traced lighting and shadows) | Off | Off | Off | High |
| Ambient Occlusion | Off | On | On | On |
| Waving, Bloom, Filmic, Mirrors, Water reflections, Connected glass | Off | Off (mirrors/connected glass as set) | see table above | On |
| Max framerate | 60 | unchanged | unchanged | unchanged |

**Low-end** is for old laptops and integrated graphics: a short view, no traced lighting ("shadows"),
no baked corner shading, nothing that waves, no bloom or reflections. (BlockSmith has no screen-space
AO pass: its AO is the Ambient Occlusion setting above, and its shadows are the **Shaders** setting.)
A computer that cannot run the Shaders also starts with Ambient Occlusion off, the first time it starts.
| Clouds | Fast | Fancy | Fancy |
| Waving | Off | On | On |
| Shaders / Bloom / Filmic / Water reflections | Off | Off | High / On / On / On |
| Mirrors | Off | On | On |

A setting this graphics card can't run (Shaders High on a weak card) is skipped, and the preset
counts as chosen when every other setting matches.

### First start on a weak computer

If the graphics check (GpuCheck.h) finds that the card can't run the Shaders, the **first**
start sets the light values for you: Fast leaves, Decreased particles, Fast clouds, Waving off,
render distance 6. It happens once (`graphics_defaults = 1` is written to `settings.txt`) and
only for settings the player hasn't set. Everything stays changeable afterwards.

## settings.txt keys

```
leaves = 0            # 0 = Fast, 1 = Fancy (default 1)
connected_glass = 0     # 1 = glass blocks join up, no frame between them (default 0; see glass.md)
particles = 0         # 0 = All, 1 = Decreased, 2 = Minimal (default 0)
clouds = 2            # 0 = Off, 1 = Fast, 2 = Fancy (default 2)
max_fps = 260         # 30..260, 260 = no limit (default 260)
graphics_defaults = 1 # written after the first-start check; delete the line to run it again
```

## For modders

* The settings are the player's choice. `engine.set_video_setting("leaves", 0)` from a mod is
  refused ("Only the player can change this, in Settings"), like the other look settings.
* `engine.get_video_settings()` lists the four new settings (`leaves`, `particles`, `clouds`,
  `max_fps`) with their `options` and a `note`.
* `engine.get_graphics_presets()` returns `{ { name = "Fast", values = { render_distance = 6, ... }, matches = true }, ... }`.
  A client mod that draws its own settings can show the presets from this.
* **Particles you spawn are thinned by the player's choice.** Don't rely on every particle of a
  `particles.spawn` or spawner being made. Effects that look right at 15% (smoke, sparks,
  dust) work best; if something must be exact (a gameplay marker), use a block or entity instead.
* A block counts as *leaves* when its `props.waving` is `"leaves"`, or it has no `waving` and its
  name contains `leaves` and it is a plain cube. Only those get the Fast-leaves culling.
  `props.waving = "none"` opts a block out.

## For engine developers

* `source/GraphicsOptions.h` holds the globals (`g_FastLeaves`, `g_ParticleKeep`, `g_WeatherKeep`,
  `g_CloudsMode`, `g_MaxFps`) and `limitFrameRate()`. Nothing in it is saved or networked.
* `EngineCore.h`: `kVideoSettings` (limits), `currentVideoSetting`, `applyVideoSetting`,
  `graphicsPresets()`, `applyLowSpecDefaultsOnce()`.
* Changing **Leaves** calls `World::markAllDirty()`: every chunk is meshed again, so the change
  shows within a few seconds.
* `ChunkMesh.cpp` `isFaceHidden`: `g_FastLeaves && self.isLeaves && nb.isLeaves` hides the face.
* The dedicated server doesn't read any of these (it draws nothing).

## Tips for the lowest requirements

1. Pick **Fast** (or let the first-start check do it).
2. Turn **VSync** on and leave Max Framerate alone, or set it to 30-60 on a laptop.
3. Render distance is worth more than everything else together: each step out is a ring of chunks.
4. Keep Shaders **Off**; they need a graphics card that can trace light.

## View Bobbing (Settings > Video > Hand)

Like Minecraft: while you walk on the ground the whole view sways a little with your steps (a small up-and-down, side-to-side and tilt), and the hand swings with it. It follows how fast you walk, fades out in the air and while flying, and is off in third person and when paused. Switch it off for a steady camera and hand. The setting id is `view_bobbing` (0/1, default 1; `engine.get_video_settings()` lists it). Only what is drawn moves: where you aim, dig and place is not affected. Code: `FirstPersonView::cameraBob()` in `source/FirstPerson.cpp`, applied to the view matrix in `source/main.cpp`.


## The look: Low / Medium / High (final colour pass)

Lighting Quality also picks how the finished picture is graded (`source/BlockSmithShaders.cpp`, `lookForTier`):

| | Low (lighting off) | Medium (lighting 1) | High (lighting 2) |
|---|---|---|---|
| Colour pass | not drawn | saturation 1.20, contrast 1.04 | saturation 1.30, contrast 1.07 |
| Warm sunlight tint | - | slight | stronger |
| Sunset split-toning (golden lights, violet shadows) | - | half strength | full |
| Soft highlight shoulder, vignette | - | light | stronger |

Bloom, sun shafts, filmic and water reflections stay separate settings (High's preset turns them all on).

## Far land, sun beams and water (Lighting High)

- **Distance pop-in fixed:** the traced shadows *and* the corner darkening (traced ambient occlusion) now fade out together between 92 and 110 blocks (the 256-block light volume always covers at least 112 blocks around you). Before, the corner darkening cut off abruptly at the edge of the volume and the shadows faded earlier, so far land looked flat and "switched on" as you walked up to it.
- **Sun beams:** default look is stronger and reaches much further (`max_distance` 48 -> 110 blocks, `strength` 0.5 -> 0.8, more scatter and gain). Games still tune it with `sky.set_sun_shafts{...}`. Beams are light next to shade: they show where light passes through leaves, canopy edges, roofs and cave mouths, and open sky only gets a faint glow (no blob around the sun).
- **Water mirror:** with Water Reflections on, water is calmer (waves 45%) and reflects at more angles (Fresnel 0.08 + 0.92*(1-cos)^3) at up to 97%, so a lake shows a sharp picture of the trees and shore. The picture comes from the screen, so what is off-screen is not reflected (the sky is used there).


## Sun Shine (Shaders High)

On High the sun gets a slight shine: a small bright core right around it and a wide, faint halo (open sky only, only while the sun is up, and weaker in rain).

- **Players:** Settings > Video, with **Advanced** switched on: **Sun Shine**, 0-200 % (100 = as the game set it, 0 = no shine). It is `sun_shine` in `settings.txt`. Only the player's own click changes it, like Bloom Amount.
- **Game makers / modders:** `sky.set_sun_shafts{ sun_shine = 0.07, sun_halo = 0.012 }` (each 0..1) set the core and the halo; the player's slider multiplies both. Defaults are in `mods/base/sunshafts.lua`.
