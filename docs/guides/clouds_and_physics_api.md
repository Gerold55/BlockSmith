# Clouds and player movement as API

Two things that used to be fixed numbers inside the C++ are now **data a game's Lua sets**. The engine keeps
the algorithm (drawing clouds, colliding and stepping a player); the *looks* and the *numbers* belong to the game.
Nothing changes in how the game plays until a mod changes a value: the defaults are the old built-in ones.

## Cloud looks

`clouds.set_weather(name, seconds)` fades the clouds to a **look**. The engine has no looks built in any more:
`mods/base/clouds.lua` registers the classic six (`clear`, `cloudy`, `rain`, `storm`/`thunder`, `snow`, `blizzard`).

```lua
clouds.register_look("ashfall", {
  threshold = 0.3,         -- higher = fewer clouds; above 1 = none; below 0 = one solid mass
  clump = 1.0,             -- 0 scattered puffs .. 1 big masses
  darken = 0.5,            -- 0..1
  thickness = 6, height = 140,         -- blocks
  speed = 1.5,                         -- a FACTOR on the drift speed (see "How fast clouds drift")
  cell_size = 2, opacity = 1, fade_start = 250, fade_end = 450,
  color = "#555555", night_color = { 0.05, 0.05, 0.08 },   -- {r,g,b} 0..1 or "#rrggbb"
})
clouds.set_weather("ashfall", 20)      -- fades over 20 seconds; false if no such look
```

| call | |
|---|---|
| `clouds.register_look(name, table)` | adds or replaces a look. Only the fields you give change when it is applied. |
| `clouds.get_look(name)` / `clouds.looks()` | read a look / the sorted list of names |
| `clouds.set{...}` | change the clouds **now** (same fields, plus `texture`); no fade |
| `clouds.get()` | the clouds as they are right now |
| `clouds.set_weather(name, seconds)` | fade to a registered look |
| `set_color`, `set_height`, `set_clump`... | the older single-value setters still work |

### How fast clouds drift (and why weather used to disagree)

* The **base speed** is one number the game sets: `clouds.set_scroll_speed(0.6)` (blocks per second; 0.6 is Minecraft's
  own, 0.03 blocks a tick, and `mods/base/clouds.lua` sets it). Weather **never changes it**.
* A look only has a **factor** on top, `speed` (1 = as is; the base mod uses 1 for clear / cloudy / snow, 1.25 rain, 1.6 storm,
  1.8 blizzard). Change the base and every weather follows it; the factors keep the storms a little quicker than fair weather.
* Two bugs are fixed with this. (1) The old weather presets each carried an absolute speed (1.0 to 3.5) and wrote it over whatever
  a mod had set, so adjusting the speed never matched the weather. (2) The clouds' position was `clock x speed`, so every change of speed
  (a weather change, or your own `set_scroll_speed`) moved the whole sky by `(new - old) x time` in one frame: clouds that
  suddenly raced or stalled. The drift is now added up each frame (`speed x dt`), so a change only changes how fast they go from now on.
* A look's `scroll_speed` field is ignored (use `speed`). `clouds.set{ scroll_speed = x }` sets the base like `set_scroll_speed`.

To change what rain looks like, register `"rain"` again from your mod (load it after `base`).
Looks are cleared when the mods reload and registered again as they load.
Values are clamped to sane ranges (a NaN is ignored). Engine side: `Clouds.h` (`CloudLook`, `Clouds::registerLook`).

## Player movement numbers

`mods/base/player_params.lua` calls `engine.set_player_params{...}` with the engine's classic values:

| field | default | meaning |
|---|---|---|
| `walk`, `sprint`, `sneak` | 4.3, 7.0, 1.3 | blocks per second |
| `fly`, `fly_sprint` | 10.9, 21.6 | creative flying |
| `fly_vertical`, `fly_glide` | 7.5, 12 | up/down speed while flying; how quickly flying speed builds up |
| `jump` | 8.0 | take-off speed |
| `gravity` | 22.0 | blocks per second per second |
| `water_gravity`, `water_drag` | 4.0, 0.85 | sinking in a swimmable fluid; vertical speed kept each step |
| `swim_up`, `swim_down`, `surface_kick` | 4, 3, 6.5 | Jump / Sneak in a fluid; the kick that climbs out onto a ledge |
| `step_height` | 0.6 | ledge height walked up without jumping |

`engine.get_player_params()` returns the values in force, `engine.reset_player_params()` restores the engine's own.
Only fields you give change; values outside their range (`playerPhysicsFields()` in `PlayerMovement.cpp`) are cut to it.

* **Multiplayer.** The server's numbers are sent to every joined player (shared key `engine:player_physics`) so
  client prediction and the server agree. A LAN host sends its own. Leaving a world resets them.
* Per-player, temporary changes (speed potion, slow falling) stay multipliers: `engine.set_player_physics(name, {speed = 1.5})`.
  A dimension's own gravity multiplier still applies on top.
* What stays in C++: the collision sweep, swimming/stepping logic and the player's size (they must be identical on client and server).

## Chunk meshing on worker threads

Terrain is generated on worker threads already (`ChunkGenerator`). Meshing (blocks to faces) was the part left on the main
thread; it now runs on `MeshWorker` threads (`MeshWorker.h`): the main thread copies the chunk and its eight neighbours
(about 3 MB, well under a millisecond), a worker builds the vertex lists, and the main thread uploads them. `BS_MESH_THREADS=0`
meshes on the main thread as before, a number sets the thread count (default: cores - 2, between 1 and 4).
A mod that registers a new block while a world is running is not supported (the workers read the block registry).

### Measured (Linux container, 4 shared cores, software GL: not your PC)

* Picture: `tests/render/mesh_equivalence.sh`, workers vs `BS_MESH_THREADS=0`: 0.052 % of pixels differ by more than 8/255, run-to-run noise is 0.046 %. Same picture.
* Main-thread time per frame spent on meshing + upload (worst frame in each 5 s window): workers 3.6 - 7.1 ms (one 19 ms window while the first chunks arrived), main thread 8.4 - 11.3 ms. The saving is real but the numbers are noisy and the container's frames take 250 ms (software drawing), so a spike is hard to see in them. What is left on the main thread is copying chunks for the workers and the GPU upload. Not measured on a real GPU or on Windows.
* `tests/render/api_probe.lua`: 14 checks of `clouds.*` and `engine.*_player_params` pass in a real world (looks registered, unknown look refused, NaN ignored, out-of-range clamped, lower gravity falls less in 0.5 s).
* Not tested: the server-to-client sync of the movement numbers on a joined client (the code is in `main.cpp`, `ServerMain.cpp`, `EngineLua.cpp`) and the dedicated server build with the new API.
