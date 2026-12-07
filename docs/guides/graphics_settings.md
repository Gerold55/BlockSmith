# Graphics settings and low-spec play

BlockSmith is meant to run on bad PCs. Settings > Video has the same kind of "Fast / Fancy"
switches Minecraft has, plus three presets that set them all at once.

## What the player sees (Settings > Video)

| Setting | Choices | What it does |
|---|---|---|
| **Graphics Preset** | Fast / Balanced / Fancy | Sets view distance, leaves, particles, clouds and the shader options together. None is lit while the settings are mixed. |
| Render Distance | 2 - 16 chunks | How far the world is drawn. The biggest single cost. |
| Max Framerate | 30 - 260 fps (260 = Unlimited) | Frame limit while VSync is off. Saves power and heat. |
| **Leaves** | Fast / Fancy | Fast: no faces between two leaf blocks, so a tree is a hollow shell. Far fewer triangles, nearly the same look from outside. |
| **Particles** | All / Decreased / Minimal | Keeps 100% / 50% / 15% of every particle (block bits, smoke, sparks, mod particles). Rain and snow are thinned too (100% / 60% / 35%). |
| **Clouds** | Off / Fast / Fancy | Fast draws 9 cloud tiles instead of 49. Off draws none. |
| Waving Water, Leaves & Plants | On / Off | (Shaders section) Off: everything stands still. |
| Shaders, Bloom, Mirrors, ... | | Unchanged; the presets switch them. |

What each preset sets:

| | Fast | Balanced | Fancy |
|---|---|---|---|
| Render distance | 6 | 10 | 14 |
| Leaves | Fast | Fancy | Fancy |
| Particles | Minimal | Decreased | All |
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
