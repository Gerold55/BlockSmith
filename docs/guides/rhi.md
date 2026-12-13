# RHI: the rendering layer

`source/rhi/Rhi.h` is a small layer between drawing code and the graphics API. It is step 1 of
`docs/guides/vulkan_backend.md`. It has an OpenGL implementation (the default) and a Vulkan one (`docs/guides/vulkan_backend.md`, opt-in); the
same calls drive both. Its job is to let a second backend (Vulkan) be added later without rewriting every effect.

It is **header-only** (all `inline`), so it needs no change to `CMakeLists.txt`.

## What is in it

| Piece | Replaces |
|---|---|
| `rhi::Program` (`create(name, vs, fs)`, `use()`, `setInt/Float/Vec2/Vec3/Vec4/Mat4(name, ...)`) | `glCreateShader/glCompileShader/glLinkProgram`, `glGetUniformLocation` + `glUniform*` (locations are cached) |
| `rhi::Texture2D` (`allocate(w,h,Format,Filter)`, `bind(unit)`, `copyFromTarget`) | `glGenTextures/glTexImage2D/glTexParameteri/glBindTexture/glCopyTexSubImage2D` |
| `rhi::RenderTarget` (`setColor(tex)`, `bind()`, `bindScreen()`) | `glGenFramebuffers/glBindFramebuffer/glFramebufferTexture2D/glViewport` |
| `rhi::PassState` + `rhi::apply()` (`Blend::None/Alpha/Additive/Screen`, depth test/write, cull) | `glEnable/glDisable/glBlendFunc/glDepthMask` |
| `rhi::StateScope` | saving and restoring program, viewport, depth/blend/cull around a pass |
| `rhi::FullscreenPass` (`begin()`, `draw()`) | the empty VAO + `glDrawArrays(GL_TRIANGLES, 0, 3)` full-screen triangle |

Not covered yet: vertex buffers with real data, 2D-array and 3D textures, multi-draw, queries, readback.
Those are the next pieces (the world and entity renderers need them).

## Rules for code that uses it

1. No `gl*` calls in a ported module. If you need something the layer lacks, add it to `Rhi.h`.
2. Uniforms by name through `Program::set*` (a Vulkan backend turns these into one uniform block per program).
3. Describe state with `PassState`, do not toggle it by hand.
4. Nobody outside `rhi/` holds a raw `GLuint`. (`nativeGL()` exists only for modules not ported yet.)

## Ported so far

* **Bloom** (`source/Bloom.cpp/.h`): no GL calls left, was 94.
* **SunShafts** (`source/SunShafts.cpp/.h`): no GL calls. One leftover: `VoxelVolume::bind(GLuint program, ...)` still takes the raw program via `nativeGL()` until the voxel volume is ported.
* **Clouds** (`source/Clouds.cpp/.h`): no GL calls; uses the new `VertexBuffer`, `Texture2D::uploadRGBA8` and `Wrap::Repeat`.
* **Skybox** (`source/Skybox.cpp/.h`): no GL calls (was 70 lines of them). The sky cube is a `VertexBuffer`; the two shaders are `Program`s. `SkyLayer::tex` (pictures from `sky.set_layer`) is now an `rhi::Texture2D` owned by the layer, so deleting a layer, clearing layers and reloading mods free the picture by themselves (the `glDeleteTextures` calls in EngineLua.cpp/EngineCore.h are gone). `setSkyLookUniforms` is a template that takes an `rhi::Program` or an `rhi::ProgramView`; the world's big shader is still raw OpenGL and main.cpp passes it as `rhi::ProgramView(shaderProgram)`. The public `Skybox::cubemapTexture` (never used) was removed.

* **WeatherEffects**, **FontRenderer**, **ChatSystem**, **Hotbar**, **Inventory** (the Lua `ui.*` drawing backend) and **MainMenu**: no GL calls. Programs are `rhi::Program`, vertex data is `rhi::VertexBuffer` (the 13-float voxel-icon layout is `rhi::setVoxelIconLayout`), the glyph atlas is an `rhi::Texture2D`. `Inventory`'s state guard is now `rhi::FullStateGuard`. Transitional leftovers: textures from the texture-pack loader and menu pictures are still raw names handled by `bindNativeTexture`/`createNativeTextureRGBA8`/`deleteNativeTexture`; the world's big shader and caller-supplied UI shaders are passed as `ProgramView`; `SignText.h` still uses raw GL. Other UI/world modules (Mirrors, Spotlights, world renderer) are not ported yet.

* **VoxelVolume**, **SceneCopy**, **Spotlights**, **PauseMenu** and **SignText** (step 4): no GL calls. New in `Rhi.h`: `Texture3D` (the voxel volume: `allocateR8`, `updateR8` for a box inside a bigger array, `bind(unit)`), `ProgramView`/`Program::setIVec3/setIntArray/setVec3Array/setVec4Array`, `selectTextureUnit`, `blendEnabled`, `setPolygonOffset`. `VoxelVolume::bind` and `Spotlights::upload` now take an `rhi::ProgramView` (the world's big shader is wrapped at the call site). The spotlight beams are an `rhi::Program` plus a cone `VertexBuffer`. `ParticleSystem` is **not** ported yet: it uploads the world's vertex format through `ChunkMesh::uploadVertices`, so it goes with the world renderer (ChunkMesh, Model, FirstPerson, PlayerAvatars, main.cpp).

* **World renderer, stages 1-2 (step 5)**: **ChunkMesh**, **WorldRenderer**, **ParticleSystem**, **Model** (`Mesh`, `AnimatedModel`), **FirstPerson** and **PlayerAvatars**: no gl* calls. New in `Rhi.h`: `VertexBuffer::setLayoutBytes/setDataBytes/allocateBytes/updateBytes/drawTrianglesMulti` and `AttrType` (the packed chunk vertex: UByte/Short/Half attributes; batched arenas), `VertexBuffer` is movable, `Uniform` handles (`ProgramView::find`, `setInt/setFloat/setVec3/setMat4...`, `ProgramView::getInt`), `CullState` with `saveCull/restoreCull/cullBackFaces`, `setFrontFaceClockwise`, `clearDepth`, `Blend::Multiply`, `Texture2D::uploadRGBA32F/updateRGBA32F`. The world shader is still a raw program wrapped in `rhi::ProgramView` at call sites (stage 3). Model textures are still raw names made with `createNativeTextureRGBA8`.
* **Still raw GL (steps 5, stage 3-4)**: `BlockSmithShaders.cpp` and the shader compile code in `EngineCore.h`, the remaining VAO/state/clear calls in `main.cpp` and `EngineCore.h`, `EngineLua.cpp`, `GpuCheck.cpp`, `RenderProfile.h`.

New in `Rhi.h` for these: `Wrap` (`Clamp`, `Repeat`, `RepeatU` = repeat sideways, clamp up/down), `uploadRGBA8`, `VertexAttribute`/`VertexBuffer`, `cullEnabled/setCull/setDepthWrite`, `setDepthFuncLessEqual`, `setBlend`, and `ProgramView` (a non-owning wrapper so ported code can set uniforms on a not-yet-ported program; goes away with that program).

Next candidates, in order: WeatherEffects, then the UI modules (Hotbar,
Inventory, MainMenu, ChatSystem, FontRenderer), then Mirrors/Spotlights, then the world renderer.

## How a port is checked

`tests/render/rhi_equivalence.sh REFERENCE_BINARY NEW_BINARY` renders one fixed scene with the effect on,
with a binary built before the port and one built after, plus a run with the effect off.

Measured for Bloom (software GL, 1280x720, strong bloom so the effect is easy to see):

| Comparison | Pixels differing by more than 8 |
|---|---|
| bloom on vs bloom off | 9.2% (so the scene does exercise bloom) |
| old build vs new build | 0.048% |
| old build vs old build (control) | 0.043% |
| new vs new, same session | 0.005% |

The old-vs-new difference is the same size as old-vs-old, so it is run-to-run noise: the port draws
the same picture.

A first version of this test passed while bloom was not even on (the engine refuses bloom changes from
Lua: "Only the player can change this"). The script now writes `settings.txt` for the run and checks
that bloom changes at least 0.2% of the picture, and fails otherwise. `BS_GPU_CHECK=off` (new, in
`main.cpp`) lets the test run on a software renderer, where bloom is normally refused.

Same test for the other two (`rhi_equivalence.sh REF NEW sunshafts|clouds`, software GL):

| | noise (ref vs ref) | ref vs new | effect on vs off |
|---|---|---|---|
| sunshafts | 0.418% | 0.378% (max 61) | 90.2% |
| clouds | 0.000% | 0.004% (about 37 pixels, max 63) | 64.9% |
| skybox | 0.000% | 0.000% (max 0: identical pixels) | 79.3% |
| weather | 0.020% (max 82) | noise 0.025% | 95.9% |
| ui (chat, font, hotbar icons) | 0.028% (max 69) | noise 0.007% | 35.5% |
| menu (title screen) | 0.000% new-vs-new with `BS_MENU_TIME=5` | 0.000% | 99.2% (menu vs world) |
| bloom (after adding the Lua numbers, defaults unchanged) | 0.050% | 0.042% (max 77) | 9.2% |

The skybox scene turns on a sky palette, nebula, vortex, aurora and a picture layer. The nebula, vortex and aurora move with the wall clock, which made a first run look broken (the reference differed from itself by 2.7%), so the test freezes them (speed 0); with that the new sky is pixel-identical to the old one.

Sun shafts: the difference is inside the noise. Clouds: the noise is zero, so the 37 differing pixels
are a real, tiny difference I could not explain (probably edge pixels); it is not visible but it is not zero.

## Lua control of the looks

Sun shafts and the cloud shape take every number from Lua (defaults and ranges are listed in
`mods/base/sunshafts.lua` and `mods/base/clouds.lua`):

```lua
sky.set_sun_shafts{ air_scatter = 0.8, steps = 24, water_color = {0.4, 0.8, 1} }  -- only given fields change
sky.set_sun_shafts(0.7)                  -- a number = strength
local t = sky.get_sun_shafts(); sky.reset_sun_shafts()
clouds.set_shape{ tile_cells = 256, wind_x = 1, wind_z = 0.5, shade_top = 1 }
local s = clouds.get_shape(); clouds.reset_shape()
```

Out-of-range values are clamped, NaN is ignored, unknown names are reported once on the console, and both
reset when mods reload. Checked by `tests/render/api_probe.lua` (defaults, set, clamp, NaN, reset: all pass).

Bloom works the same way (`mods/base/bloom.lua` lists every field, range and default):

```lua
sky.set_bloom{ strength = 0.8, threshold = 0.7, levels = 4, up_weight = 1.0, composite_scale = 0.55,
               brightness_mix = 0.5, knee_power = 2, rolloff = 1, tint = {1, 0.97, 0.92},
               traced_min_threshold = 0.88, traced_strength_scale = 0.7 }   -- only given fields change
sky.set_bloom(0.8, 0.7)          -- the old form still works: strength, threshold
local t = sky.get_bloom_params(); sky.reset_bloom()
```

These were constants inside the shader or main.cpp (0.55 composite scale, 0.8 up weight, the warm tint, the
0.88/0.7 used with traced lighting, the squared knee, the luminance/max-channel mix, the soft roll-off, 5 levels).

**Settings:** the player's own switch still decides whether bloom is on, and there is a new **Bloom Amount**
slider (Settings > Video, Advanced; `bloom_amount` in settings.txt, 0-200 %, default 100). It multiplies whatever
strength the game set, so a player who finds the glow too strong can turn it down without touching the game's
Lua. Like the other lighting options, a mod cannot change it (`engine.set_video_setting` says "Only the player
can change this, in Settings").

## Not verified

* Windows (MSVC) build of the new header and of Bloom.
* A real GPU: only software rendering (llvmpipe) was used.
* Speed: the layer adds a hash lookup per uniform set the first time only; not measured.


Weather bolts are time-based and were not pixel-tested. The title screen animates with the wall clock; `BS_MENU_TIME=<seconds>` freezes it. The Inventory/MainMenu ports were compared before the hook existed (noise 14%, so inconclusive), then checked by eye on a screenshot; there is no pre-port pixel comparison for the menu.

## Two backends, one API

Every class here (`Program`, `Texture2D/3D`, `RenderTarget`, `VertexBuffer`, `FullscreenPass`, `StateScope`, ...) branches on
`vk::usingVulkan()`. Handles that are passed around as plain numbers are GL names on OpenGL and table indices on Vulkan; never
interpret one yourself. New things to know when you write a module:

* **No `gl*` calls outside `source/rhi/`**, including `api/` (a stray `glUniform` there crashed the Vulkan build: the OpenGL
  function pointers do not exist then). `grep -rnE '\bgl[A-Z]\w+\(' api source | grep -v rhi/` should find nothing.
* **A shader needs a Vulkan blob.** Build programs with `rhi::Program::create(name, vert, frag)`; for Vulkan the exact text is looked up
  by hash in `source/rhi/vulkan/ShaderBlobs.h`. After adding or editing a shader, run the game once with
  `BS_DUMP_SHADERS=dir` (or write the dump files) and `python3 tools/vulkan_shaders.py dir source/rhi/vulkan/ShaderBlobs.h`.
* **Uniforms by name** (`setFloat("u_Name", ...)`) work on both; samplers are set with `setInt("u_Tex", unit)` and the picture
  bound to that unit (`bindNativeTexture`, `bindNativeTextureArray`, `Texture2D::bind`).
* **Render targets:** `RenderTarget::setColor(Texture2D)`, optionally `setDepth(Texture2D)` (a `Format::Depth24` texture) for 3D
  drawing into a picture (the mirror pass does this); `complete()` tells you if the card accepts it.
* **Objects that live in globals** must not free GPU objects in a static destructor (the context is gone by then): `abandon()` them or
  keep them behind a heap pointer.
