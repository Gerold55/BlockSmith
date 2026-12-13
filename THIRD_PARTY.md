# Third-party components

These are not covered by the engine's LGPL; each keeps its own license. Check each project's current license
before you redistribute; this list was written from what the repository contains and what the build downloads or links,
and has NOT been legally reviewed.

| Component | Where | License (as stated by the project) |
|---|---|---|
| glad (OpenGL loader) | `deps/glad.c`, `deps/glad/`, `deps/KHR/` | generated code, public domain / MIT (Khronos headers: Apache-2.0 or MIT) |
| GLFW | `deps/GLFW`, linked | zlib/libpng |
| Khronos Vulkan headers 1.3.275 | `source/rhi/vulkan/vulkan_core.h`, `vk_platform.h`, `vk_video/` | Apache-2.0 or MIT (see NOTICE.txt there) |
| stb_image, stb_truetype, stb_vorbis | `libs/` | public domain or MIT (your choice) |
| ENet 1.3.18 | downloaded by CMake | MIT |
| OpenAL Soft | system package or downloaded | LGPL-2.0-or-later |
| Lua 5.4 | system package / vcpkg | MIT |
| sol2 | system package / vcpkg | MIT |
| GLM | system package / vcpkg | MIT (Happy Bunny) |
| nlohmann/json | system package / vcpkg | MIT |
| libsodium | system package / vcpkg | ISC |
| libcurl (optional, non-Windows) | system package | curl license (MIT-like) |
| Monocraft font | `fonts/` | SIL Open Font License 1.1 (see `fonts/readme.txt`) |

Textures, sounds and models that were not made by the author (if any) are not listed here; if the game folder contains
any, list them here with their license so `games/craft_and_ruin/LICENSE` stays accurate.
