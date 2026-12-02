# Engine modules: adding Lua API without touching main.cpp

One-time setup: `python apply_modapi.py` (CMake glob + the hooks in main.cpp). After that a new engine feature is one file.

```cpp
// api/modules/my_feature.cpp
#include "ModApi.h"
#include "World.h"
MODAPI_MODULE(my_feature, [](sol::table& engine, modapi::Host& host) {
    engine["count_air"] = [&host](int x, int y, int z) {
        World* w = host.world();            // host: world(), player(), hotbar(), window, lua
        return w ? (w->getBlockAt(glm::ivec3(x, y, z)) == 0 ? 1 : 0) : 0;
    };
});
```
Re-run cmake (the glob) and build. `engine.api_modules()` lists what each module added; `engine.has_api("count_air")` checks one.
Modules can also `modapi::addFrameHook(fn)` (every frame).

## Hooks mods can define (global Lua functions)
| Hook | When |
|---|---|
| `on_key(key, action, mods)` | a key, while playing (mouse captured) |
| `on_mouse_button(button, action, mods)` | a mouse button, while playing |
| `can_dig_block(x, y, z, block, item)` -> `false` | a block is about to be dug (by the player, or `engine.dig_block`): refuse it |

## Modules shipped now
- `world_query`: `engine.get_pointed_block([range])`, `engine.raycast(ox,oy,oz,dx,dy,dz[,range])`, `engine.find_blocks(x1,y1,z1,x2,y2,z2,name[,max])`
- `player_actions`: `engine.dig_block(x,y,z)`, `engine.get_held_item()`
- `keybinds`: `engine.register_keybind(id,label,key)`, `engine.is_keybind_down(id)` (shown in Settings > Controls > Mod Controls, rebindable)
- `introspection`: `engine.api_version`, `engine.api_modules()`, `engine.has_api(name)`

Still in main.cpp by nature: anything that draws with a new shader or adds a network packet.
