# Profiling the renderer: GPU fill rate vs CPU chunk meshing

A voxel game stutters for two very different reasons, and they need different cures:

| Symptom | Probably | Cure |
|---|---|---|
| Steady low FPS that gets better at a lower window size / render distance | **GPU, pixel work (fill rate)** | fewer or cheaper shaded pixels (shadows, bloom, shafts, overdraw) |
| Steady low FPS that does *not* change with window size | **GPU, vertex / draw work** | fewer vertices (greedy meshing), smaller vertices (packed layout) |
| Smooth, then a hitch every time you walk into new terrain or place/break a block | **CPU, chunk meshing / uploading** | cheaper mesher, smaller budget per frame, a worker thread |

BlockSmith has a built-in profiler (`source/RenderProfile.h`) that tells these apart. It is off by default and costs nothing when off.

## Switching it on

Windows (PowerShell), from the game folder:

```powershell
$env:BS_PROFILE = "1"
.\BlockSmith.exe
```

Linux / macOS:

```bash
BS_PROFILE=1 ./BlockSmith
```

Every 5 seconds the console prints a block like this:

```
[Profile] 5s: frame avg 8.31 ms max 15.02 ms (120 fps)
[Profile]   meshing: 31 chunks, avg 1.12 ms, max 3.40 ms per chunk; worst frame 4.90 ms (meshing+upload)
[Profile]   upload: 31, avg 0.09 ms, max 0.30 ms; 612.0 KB sent
[Profile]   cube faces 90210 -> 21877 quads (76% fewer); 131262 vertices out
[Profile]   GPU opaque chunks: full viewport avg 1.420 ms (270 samples)
[Profile]   GPU see-through chunks: full avg 0.060 ms
[Profile]   last frame: 357 chunks, 1180000 vertices drawn
```

How to read it:

* **frame avg / max** is the frame's own work, measured *before* the frame limiter / vsync waits, so it is not capped at 16.7 ms.
* **meshing ... worst frame** is the hitch the player feels: all meshing + uploading that happened inside one frame. Chunk meshing runs on the main thread, a few chunks per frame (`world.set_mesh_budget`). If *worst frame* is a large part of your frame budget while you walk, meshing is your spike. The per-chunk average and max show which chunks are expensive.
* **GPU opaque chunks** is measured with a GPU timer query around the chunk draw (it is read a few frames later, so nothing stalls).
* **vertices drawn** is what the GPU had to process for the chunks last frame.

## The fill-rate probe

```powershell
$env:BS_PROFILE = "1"
$env:BS_PROFILE_FILL = "1"
```

With the probe on, the chunk pass alternates every 120 frames between the full window and a quarter of its pixels (the picture is wrong while it runs; it is only a measurement). The profiler then prints

```
[Profile]   fill probe: a quarter of the pixels costs 31% of the time -> FILL-RATE bound (pixel work dominates)
```

* well under 50 %: the GPU time follows the pixel count, so you are **fill-rate bound**: look at what runs per pixel (the fragment shader, shadows, light volume, overdraw of see-through blocks, bloom).
* over 80 %: pixels barely matter, so you are **vertex / draw bound**: send fewer, smaller vertices.

## What was measured and changed (this build)

Greedy meshing and a packed vertex are both on by default; `BS_NO_GREEDY=1` switches greedy meshing off so you can compare on your own machine.

### Measured in the development container (same seed, same 50-second walk over new terrain, 4 shared CPU cores, software OpenGL)

| | before | after | change |
|---|---|---|---|
| vertices drawn per frame (357 chunks) | 4.41 M | 3.28 M | -26 % |
| bytes per vertex | 68 | 32 | -53 % |
| vertex memory for that (vertices x bytes, computed) | ~300 MB | ~105 MB | -65 % |
| meshing, average per chunk | 4.49 ms | 3.90 ms | -13 % |
| upload, average per chunk | 0.49 ms | 0.32 ms | -35 % |
| worst frame of meshing + upload | 59.7 ms | 41.4 ms | (noisy) |
| cube faces -> quads | 1.86 M -> 1.86 M | 1.90 M -> 1.31 M | -31 % quads |

What this does **not** show, and what is still open:

* The container has **no real GPU**. Its "GPU time" is a CPU software rasteriser, so the fill-rate probe's answer there ("vertex / draw bound": a quarter of the pixels cost 105 % of the time) says nothing about a GTX 1650. Run `BS_PROFILE=1 BS_PROFILE_FILL=1` on your own machine for that.
* **Meshing spikes are not fixed, only trimmed.** Meshing still runs on the main thread, and the worst frame still costs 40+ ms here while new terrain streams in (the container shares its 4 cores with the software GPU, so the real number on your PC will differ). The cost is dominated by the per-block loop, not by how many vertices come out, so fewer vertices barely help it. The real cure is meshing on a worker thread (see "Next steps").
* Greedy merging only reaches **31 %** fewer quads, because most faces (about 1.1 M of 1.6 M in the first walking blocks) have corners that differ: ambient occlusion at every step and edge, and biome tint blends. Those stay single quads on purpose so the picture is unchanged.

### Is the picture the same?

`tests/render/greedy_equivalence.sh` renders one fixed scene (same seed, camera, frozen clock) with greedy meshing on, off, and on again. Result: greedy-on vs greedy-on (the noise floor from waving plants) 0.023 % of pixels differ by more than 8/255; greedy-on vs greedy-off 0.046 % (426 of 921,600 pixels, the biggest cluster is a couple of flower sprites, which are plants and never merged). No block face differs visibly.

## Next steps (not done)

1. **Mesh on a worker thread.** The one change that removes the spikes. `ChunkMesh::generateMeshData` only reads `ChunkData` and the block registry; it needs a snapshot of the chunk and its neighbours' border cells, and `uploadMesh` stays on the main thread.
2. **Index buffers.** A quad is 6 vertices today; with 4 vertices and 6 indices every mesh shrinks by another third (and the GPU's vertex cache is used). The blend-sorted pass and `drawBlendSorted` would need to sort indices instead.
3. **AO-aware merging.** Merge faces whose corner values form a straight ramp instead of requiring them to be equal; this is what would raise the 31 %.
4. **Culling.** 3.3 M vertices are still drawn every frame at this view distance; cave/occlusion culling and per-chunk face-direction culling cut that before the GPU sees it.

## Greedy meshing

Neighbouring full-cube faces that look identical (same picture, tint, shade and light at all four corners) and lie in one plane become **one** large quad, and the picture repeats across it. Faces whose corners differ (smooth light and ambient occlusion at edges, biome colour changes), waving plants and leaves, water, glass, rotated blocks, slabs and models are left alone, so the image does not change. Code: `ChunkMesh.cpp`, "Greedy meshing" inside `generateMeshData`.

## Vertex layout

A chunk vertex went from 68 bytes (17 floats) to 32 bytes:

| field | before | now |
|---|---|---|
| position | 3 x float | 3 x float (kept exact: falling blocks, items and particles share the format) |
| picture coordinates | 2 x float | 2 x half float |
| texture layers (base, overlay) | 2 x float | 2 x int16 |
| tint colour + face shade | 4 x float | 4 x uint8 (normalised) |
| light (sky, r, g, b) | 4 x float | 4 x uint8 (normalised) |
| tint flags | 2 x float | 2 x uint8 |

The CPU-side `Vertex` struct is unchanged (mods and the first-person hand do not see the difference); the conversion happens when a mesh is sent to the GPU (`PackedVertex` in `ChunkMesh.cpp`), and the vertex shader is the same.

## Batched chunk drawing

Before, every visible chunk cost: a VAO bind, a `model` matrix upload, a fade uniform and a `glDrawArrays`
(about 350 of each per frame at view distance 16). Now the **opaque** geometry of the world's chunks lives in
a few shared vertex buffers ("arenas", 32 MB each, `chunkarena` in `ChunkMesh.cpp`) and each frame draws every arena with a
single `glMultiDrawArrays`.

* The only things that differed per chunk were its position and its fade-in. They are a row of a small
  `RGBA32F` **data texture** (`u_ChunkData`, texture unit 15, 4096 rows = 4096 chunks at once); every vertex
  carries its chunk's row number (attribute 9, 2 bytes that were padding in the 32-byte vertex).
  The vertex shader adds the origin when `u_Batched = 1`; the fade-in is passed to the fragment shader per chunk (`flat ChunkFade`).
* The world already uses ONE texture array, so no texture changes were needed between chunks.
* Not batched (drawn as before, one by one): water and glass (they are sorted every frame), the tint pass, falling blocks, items
  and anything that is not a world chunk, and chunks that find no room (more than 16 arenas = 512 MB) or no slot (more than 4096 chunks).
* OpenGL 3.3 has no UBO big enough to hold thousands of chunks, so a texture is used (a UBO is limited to 16-64 KB;
  this table is 64 KB). `BS_NO_BATCH=1` switches batching off, to compare.
* `BS_PROFILE=1` now also prints the opaque pass's draw calls, how many chunks were batched, and the CPU time spent submitting it.

### Measured (Linux container, software GL, so NOT a GPU number)

| | draw calls (opaque pass) | chunks batched |
|---|---|---|
| `BS_NO_BATCH=1` | 283-296 per frame | 0 |
| batched | 12 per frame | 275-290 |

The "CPU submit" time in this container is 217-235 ms batched vs 238-264 ms unbatched, but software GL runs the
rasteriser inside the draw call, so that figure is pixel work, not driver overhead. The gain on a real GPU (GTX 1650) is **not measured**;
~300 draws a frame is modest for a desktop driver, so expect a small CPU saving, not a big fps change. The picture is unchanged:
`tests/render/batch_equivalence.sh` (0.005 % of pixels differ, under the 0.048 % noise floor).
Not batched: water/glass/tint passes. Windows build not tried.

## Hitch tracer: which part of the frame was slow

`BS_HITCH=1` (also on with `BS_PROFILE=1`) prints one line for every frame slower than 30 ms (`BS_HITCH_MS=20` changes the limit):

```
[Hitch] t=123.4s frame 44.6 ms: events 0.1 | client_mods 0.2 | lua_update 41.2 | world_logic 0.4 | chunk_upload 0.1 | scene_draw 1.1 | draw_ui 0.3 | present 1.8
```

Each name is the time since the one before it. `lua_update` = the mods' `on_update` (and Lua garbage collection that falls in it),
`chunk_upload` = meshing pickup and uploads, `scene_draw` = the world's draw calls, `draw_ui` = HUD and screens, `present` = waiting on
the swap chain / vsync / GPU. `t` is seconds since start: hitches exactly N seconds apart mean a timer (a mod, autosave, GC).
It needs no `[Profile]` output, so it works with the console redirected or the log written to a file.

Inside the playing frame the tracer splits `world_logic` further: `entities_abm` (entities, ABMs/LBMs, block updates, background
dimensions), `net_misc`, `loading`, `world_update` (chunk queue, load and unload), `play_pre` (autosave, chunk updates),
`play_input_phys` (input, physics, block interaction), `camera`, then `world_logic` for what is left (dimension switching and the
rest of the logic up to meshing pickup). A phase that shows 40+ ms every few frames while you stand still is the one to look at.

### Frame hitches that move between phases (worker thread priority)

If a `[Hitch]` line shows a near-constant ~30-45 ms that lands in a *different* phase each time (sometimes `world_logic`, sometimes `lua_update`, sometimes `entities_abm`) while you stand still, the main thread is not doing work - it is being descheduled by the OS because chunk-generation and meshing threads fill every logical core (common on 4-core/8-thread laptops). The engine therefore runs those workers at below-normal priority (`source/WorkerPriority.h`). `BS_WORKER_PRIORITY=0` turns that off so you can compare two logs.

## GPU whole frame (Vulkan)

With `BS_PROFILE=1` on Vulkan the report has a line `GPU whole frame: avg X ms`: the graphics card's time from the first draw to the end of the UI. If X is above 16.7 ms on a 60 Hz screen, the game is **GPU-bound**: with vsync on, the frame waits for the next refresh and the game sits at 30 fps, and the `present` phase of the `[Hitch]` lines (20 ms or more) is only that wait. Lower render distance, Shaders, Ambient Occlusion or Bloom then, not thread settings. (Checked to print on a software Vulkan driver only; the numbers there mean nothing.)
