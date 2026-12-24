# Anti-Aliasing and Anisotropic Filtering (v86)

Two new options in **Settings > Video**, on both the OpenGL and Vulkan renderers.

| Setting id | Values | Meaning |
|---|---|---|
| `anisotropic` | 0 Off, 1 = 2x, 2 = 4x, 3 = 8x, 4 = 16x | Mipmapped block textures sampled anisotropically: sharper, less shimmering ground/walls at a distance. Clamped to what the GPU supports. |
| `anti_aliasing` | 0 Off, 1 FXAA, 2 FXAA High | Post-process edge smoothing after the 3D scene, before the HUD (so UI text stays crisp). |

Both default to Off, so nothing changes until a player turns them on.

## Lua

Existing API, no new functions:

```lua
engine.set_video_setting("anisotropic", 3)     -- 8x
engine.set_video_setting("anti_aliasing", 1)   -- FXAA
```

## Notes

* Anisotropic filtering builds a full mip chain for the block texture array (CPU-side, alpha-aware so leaves/glass edges do not darken).
* FXAA is a single fullscreen pass (`source/Fxaa.h`, header-only). On Vulkan it needs the SPIR-V in `source/rhi/vulkan/ShaderBlobs.h` (regenerate with `tools/vulkan_shaders.py ... --merge` after changing the shader).
* FXAA softens pixel-art slightly by design; use "FXAA" (low) if that bothers you.
