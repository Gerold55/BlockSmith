# Vulkan backend

BlockSmith can draw with Vulkan instead of OpenGL. It lives inside the RHI (`source/rhi/`), so game code, mods and Lua do not change:
every `rhi::` class has an OpenGL branch and a Vulkan branch and picks one with `vk::usingVulkan()`.

## Choosing the renderer

| How | Example | Wins over |
|---|---|---|
| command line | `BlockSmith --renderer vulkan` | everything |
| environment | `BS_RENDERER=vulkan` | settings.txt |
| settings.txt | `renderer = vulkan` (`opengl`, `vulkan` or `auto`; the Settings screen saves `0` / `1`) | default |
| Settings > Video > Graphics API | OpenGL / Vulkan (applies after a restart; shows which one is running) | default |

Default is OpenGL. `auto` currently means OpenGL as well: Vulkan is new and has only been run on a software driver so far,
so it stays opt-in until it has been run on real GPUs.
Vulkan needs **Vulkan 1.3** (dynamic rendering, synchronization2, shaderClipDistance). If the driver is older, or anything in start-up
fails, the engine prints `[Graphics] Vulkan could not start (reason): using OpenGL instead` and opens a normal OpenGL window.

## Files

| File | Role |
|---|---|
| `source/rhi/Rhi.h` | the public RHI (OpenGL and Vulkan branches in one class) |
| `source/rhi/RhiTypes.h` | enums shared by both sides |
| `source/rhi/VkCore.h` | instance/device, memory allocator, upload ring, images + layout tracking, swapchain, frames in flight |
| `source/rhi/VkDraw.h` | programs, vertex layouts, pipelines, draw calls, render targets, GPU timer |
| `source/rhi/VkShaderTable.h` | what a compiled shader blob contains |
| `source/rhi/vulkan/ShaderBlobs.h` | **generated**: the 26 engine programs as SPIR-V |
| `source/rhi/vulkan/vulkan_core.h` ... | vendored Khronos headers 1.3.275 (no Vulkan SDK needed to build, no link dependency: the loader is opened at run time through GLFW) |
| `tools/vulkan_shaders.py` | the GLSL 330 -> SPIR-V converter |

Everything is header-only because `CMakeLists.txt` lists sources explicitly.

## How it is built (the Vulkan-specific decisions)

* **Frames in flight: 2.** Each frame has its own command pool, fence, upload ring and descriptor pools.
* **One upload ring per frame** holds staging data, streamed vertices and uniform blocks. Uniforms are one std140 UBO per draw, bound with a
  *dynamic offset*, so a draw costs one `vkCmdBindDescriptorSets` offset change instead of a descriptor update.
* **Memory:** a block sub-allocator (32 MB host / 128 MB device blocks) with separate pools for buffers and images, so the number of
  `vkAllocateMemory` calls stays tiny. Static vertex buffers are device-local, filled through a staged copy.
* **Deferred destruction:** anything the GPU might still read is freed through `later()`, which runs when the frame that could use it has
  finished (between frames that is the last submitted one; mixing this up was a real bug, see below).
* **Pipelines** are looked up per draw by a key (program, vertex layout, topology, blend, depth test/write/func, cull, front face, formats)
  and cached; the cache is saved to `cache/vulkan_pipelines.bin` (override with `BS_VK_CACHE`) so the second launch compiles nothing.
  Viewport, scissor, blend constants, depth bias and line width are *dynamic* so they never make a new pipeline.
* **Dynamic rendering + synchronization2**: no render passes or framebuffers. Layout transitions are tracked per image and done lazily
  just before use (a render target goes to the sampled layout when its pass ends; uploads put it back).
* **Conventions that keep the OpenGL look:** the screen pass uses a negative-height viewport (so winding and orientation match GL);
  off-screen targets use a positive viewport and a flipped front face; the vertex shader's depth is remapped from GL's -1..1 to Vulkan's 0..1;
  `gl_FragCoord` is corrected through a push constant. Vertex inputs a buffer does not supply read a constant (0,0,0,1) like GL does.
* **Swapchain:** B8G8R8A8_UNORM, FIFO when vsync is on, MAILBOX/IMMEDIATE when off; recreated on resize or vsync change. Depth is D32_SFLOAT.
* **GPU timer** uses timestamp queries.

## Shaders: the pipeline

The engine's shaders stay GLSL 330 text in C++ (that is what the OpenGL side compiles, and mods can read them). For Vulkan they are
converted offline:

```bash
# 1. dump every program the engine builds (run any scene; add the bloom / sunshafts / spotlight settings to reach all of them)
BS_DUMP_SHADERS=/tmp/shd ./BlockSmith
# 2. convert + compile + validate + write the header
python3 tools/vulkan_shaders.py /tmp/shd source/rhi/vulkan/ShaderBlobs.h
```

The tool needs `glslangValidator` and `spirv-val`. It turns loose uniforms into one std140 block (set 0, binding 0, offsets computed and
recorded so `setFloat("name")` still works), flattens uniform structs such as `PointLight`, puts samplers in set 1 sorted by name, gives every
in/out an explicit location and applies the Vulkan fixups above. Each blob is keyed by the FNV-1a hash of the exact GL text
(`rhi::shaderHash`).

**If you change the text of a shader you must re-run the tool.** A text with no blob gives an invalid program and a message in the log
(the game keeps running; whatever used it is not drawn). `tools/vulkan_shader_sources/` keeps the 450 sources of the 26 programs for reading.

## Debugging

| Variable | Effect |
|---|---|
| `BS_VK_VALIDATION=1` | enable the Khronos validation layer (needs it installed); messages are printed as `[VkValidation]` |
| `BS_VK_TRACE=1` | one line per presented frame |
| `BS_VK_DEVICE=n` | pick the nth GPU |
| `BS_VK_CACHE=path` | pipeline cache file |
| `BS_VK_SHOT=file.ppm` | write the swapchain image at frame `BS_VK_SHOT_FRAME` (default 200) |
| `BS_VK_SHOT_ON=trigger` | write it at the next present once the file `trigger` exists (the file is deleted) |
| `BS_DUMP_SHADERS=dir` | write every shader the engine compiles |

`tests/render/rhi_equivalence.sh REF NEW <mode>` with `VKMODE=1` renders the scene with OpenGL (reference) and with Vulkan (new) and
compares them against the run-to-run noise. Needs Xvfb, Pillow and, for software Vulkan, `mesa-vulkan-drivers` plus `VK_ICD_FILENAMES`.

## What has and has not been verified

Verified (software Vulkan, Mesa lavapipe 1.4, validation layer on):
the main menu; the 3D world with the HUD and first-person hand; spot lights; bloom; plus the scenes listed in the ROADMAP entry.

**Verified on real hardware (Dec 2026): GTX 1650, NVIDIA driver 621.160, Windows, MSVC build:** it starts and loads into a world
(player report). Visual quality and speed on that GPU have not been compared in detail yet.

**Not verified:** AMD/Intel, resizing/minimising, vsync toggling at run time, long sessions, mirrors on a real GPU,
the GPU self-check on Vulkan (skipped: every setting is allowed). Treat Vulkan as experimental.

### Lesson: the "crash after World ready" (null function pointer) was an undelivered file, not the backend
The first real-GPU run crashed on the first gameplay frame. The crash handler (which now names the access kind and walks the
stack even when the program counter is 0) pointed at `BlockSmithShaders.cpp`: the player's tree still had the old raw-OpenGL
version of that file, because it (and `BlockSmithShaders.h`, `RenderProfile.h`) had never been put in a delivered zip. The pass only
runs when lighting quality > 0, which my software-Vulkan test setup turned off, so no test reached it.
To avoid this again: before packing a delivery, list every file changed since the last one and compare with the previous
zips, e.g. `find source api docs tools tests -newer /tmp/last_delivery.stamp -type f` (touch the stamp after each delivery),
and check that no `gl*(` call exists outside `source/rhi/` (`grep -rnE '\bgl[A-Z][A-Za-z0-9]*\(' source | grep -v source/rhi/`).
`BS_VK_TRACE` prints a line per presented frame: leave it unset in normal play.

---

# Original exploration (kept for the reasoning)


Status: **study only, no code written.** Numbers below were counted from the source tree.
Not verified: nothing here was run on a real GPU or on Windows (the build container has the Vulkan
headers and `glslangValidator`, but no Vulkan driver, so a Vulkan frame cannot be rendered there).

## How tied to OpenGL is the engine today?

| Measure | Count |
|---|---|
| `gl*` call sites (source/, api/) | ~2,500 (88 distinct functions) |
| Files calling GL directly | 37 (main.cpp 424, MainMenu 150, Hotbar 119, EngineCore.h 115, Mirrors 98, Bloom 94, Skybox 93, Inventory 92 ...) |
| Shader programs (GLSL 330 core, inline strings) | 23 `glCreateProgram` |
| Uniform setters (`glUniform*`) | ~450, set by name, per draw |
| VAO binds / buffer uploads | 146 `glBindVertexArray`, 52 `glBindBuffer`, 35 `glBufferData` |
| Draw calls | 52 `glDrawArrays`, 3 `glMultiDrawArrays` (chunk batching), 2 `glDrawElements` |
| Render state toggles | `glEnable` 104, `glDisable` 97, `glDepthMask` 45, `glBlendFunc` 45 |
| Framebuffers | 15 binds, 3 created (bloom, mirrors, scene copy) |
| Textures | 2D, 2D-array (block atlas), 3D (voxel volume), RGBA32F data texture (chunk batching) |

Takeaways:

1. There is **no rendering abstraction**. Game code (HUD, menus, inventory, clouds, particles) issues
   GL calls itself. Vulkan cannot be "a second implementation" until those calls go through a layer.
2. GL is **immediate and stateful**: set a uniform by name, bind a VAO, draw. Vulkan needs pipelines
   (baked state), descriptor sets and explicit synchronisation. Our blend/depth toggles must become a
   small set of named pipeline variants.
3. The Lua UI API (`EngineLua.cpp`, 72 GL calls) draws through the same path, so mods are unaffected
   if the layer sits below it.
4. The chunk batching added recently (arenas + `glMultiDrawArrays`) maps well to Vulkan
   (`vkCmdDrawIndirect` / one big vertex buffer), so that work is not wasted.

## Options

| Option | What it is | Verdict |
|---|---|---|
| A. Native Vulkan behind a small RHI | New `Renderer` interface; GL and Vulkan implement it | The real answer; large |
| B. Translate GL to Vulkan (Zink / ANGLE) | Ship nothing; users can already run Mesa Zink on Linux | Free, but not controllable on Windows |
| C. Stay on GL | Works on GTX 1650, Windows, OpenBSD | Cheapest; no Vulkan benefits |

Why do it at all: lower driver CPU cost for many draw calls, multithreaded command recording,
Metal via MoltenVK on macOS (GL is deprecated there), and a path to compute shaders for light/mesh work.
Honest expectation: the engine is already mostly GPU/fill-bound or meshing-bound (see the profiling
guide), so a Vulkan port will **not by itself raise FPS** on the user's machine. Measure first.

## Proposed plan (option A), in order

1. **RHI seam, GL only (no behaviour change).** `Buffer`, `Texture`, `Pipeline` (shader + blend/depth/cull),
   `Framebuffer`, `CommandList`. Port one module at a time, starting with the simplest self-contained
   ones (Bloom, SunShafts, Clouds), and verify with the existing pixel-equivalence scripts in
   `tests/render/` after every module. This step is useful even if Vulkan is never finished.
2. **Shaders to one source.** Convert the 23 inline GLSL 330 strings to GLSL 450 with explicit
   `layout(set,binding)`; compile to SPIR-V with glslang at build time (GL 4.6 can also load SPIR-V, but
   we target GL 3.3, so GL keeps compiling the GLSL text). Replace loose uniforms with one UBO per
   program or a push-constant block (450 setter calls become ~23 structs).
3. **Window/swapchain.** GLFW with `GLFW_NO_API`, `glfwCreateWindowSurface`, swapchain resize, vsync/max_fps.
4. **Vulkan resources.** Memory via VMA-style sub-allocation (reuse the arena allocator idea),
   staging ring for per-frame uploads (UI vertices, particles), mipmapped 2D-array atlas.
5. **Frame graph, minimal.** Order of passes: shadow/volume update, scene, mirrors, bloom, UI. Explicit
   layout transitions and barriers between them; scene-copy (`SceneCopy.h`) becomes an image copy.
6. **Parity checks** against GL screenshots; then selectable via a launch option (`--renderer vulkan`
   or `video.renderer`), defaulting to GL.

Rough effort: step 1 is the bulk (37 files, ~2,500 call sites); steps 2 to 6 each smaller. Treat this as
a multi-week project, not a patch. Windows, OpenBSD (Vulkan drivers are not generally available there,
so GL must stay) and the dedicated server (no renderer at all) must keep working.

## Risks

* No Vulkan device in the container: every Vulkan frame has to be tested on the user's machine.
* Name-based uniforms and per-draw state are used everywhere; missed ones show up as visual bugs.
* Mods: GLSL is not exposed to Lua today (checked: no shader API), so no mod breakage expected.
* Doubles the surface to maintain until GL is dropped (not planned).

## Recommendation

Do step 1 (RHI seam on GL) first, in small zips with pixel tests. It reduces risk for any future
backend and is independently useful. Decide on Vulkan only after a profile on the GTX 1650 shows
driver/CPU submit cost is actually the limit (the `BS_PROFILE=1` output you still owe me would answer that).
