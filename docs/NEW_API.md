# BlockSmith: what's new for modders

This covers the source layout, models written in code, Luanti-style block callbacks, weather registration (and weather
glass), mod-to-mod APIs, and how to add engine functions without touching `EngineLua.cpp` or `main.cpp`.

## Where things are now

| File | What it holds |
|---|---|
| `source/EngineCore.h` | The engine's shared state and helpers (everything `main.cpp` used to define before `main()`), as `inline` definitions so two `.cpp` files can share them |
| `source/main.cpp` | The window, sessions (loading/reloading mods) and the main loop |
| `source/EngineLua.cpp` | The `engine.*`, `ui.*`, `sky.*`, `sound.*`... Lua API (`registerEngineLua`) |
| `api/ModApi.h`, `api/modules/*.cpp` | **Add new Lua functions here**: one file per feature, picked up by CMake automatically |
| `source/BlockCallbacks.h` | Luanti-style per-block callbacks |
| `source/LuaJson.h` | Lua table -> JSON (used by models written in code) |

## 1. Models written in code (no entity, no file)

A block's `model` can be a file, a name registered with `engine.register_model`, or a table:

```lua
-- Bedrock style: bones and cubes, 16 units per block, x mirrored like Blockbench's Bedrock export
engine.register_block("slab_model", 0.8, 0.8, 0.8, "stone.png", nil, {
    model = { bones = { { name = "main", cubes = { { origin = {-8,0,-8}, size = {16,8,16}, uv = {0,0} } } } } },
})

-- Minecraft block-model style: elements 0..16
engine.register_model("pillar", {
    textures = { ["0"] = "stone" },
    elements = { { from = {6,0,6}, to = {10,16,10}, faces = { north = {texture="#0"}, up = {texture="#0"} } } },
})
engine.register_block("pillar_block", 0.8, 0.8, 0.8, "stone.png", nil, { model = "pillar" })
```

* `engine.register_model(name, fileOrTable)`; entities take `model = "name"` / a table too, and `engine.load_model(...)`
  accepts a name or a table.
* The JSON loader (also for model *files*) now accepts: comments (`//`, `/* */`), trailing commas, a BOM, Bedrock
  geometry (both formats), a bare `{ "bones": [...] }` or `{ "cubes": [...] }`, Blockbench projects and **plain
  Minecraft block models** (`elements` / `textures` / `faces`, `#0` references, missing `uv`).
* Textures: a Minecraft-style model names them in `textures`; otherwise the block's name + `.png` is used.

## 2. Luanti-style block callbacks

Put them right in the definition (see `source/BlockCallbacks.h`). `pos = {x,y,z}`, `node = {name, param2}`, players are
passed by name, `itemstack = {name, count}`, `pointed = {type="node", under=pos, above=pos}`.

| Callback | When | Return |
|---|---|---|
| `on_place(itemstack, placer, pointed)` | before the normal placing | `true` = you placed it yourself |
| `on_construct(pos)` / `after_place_node(pos, placer, itemstack)` | after it was placed (any way / by a player) | |
| `on_rightclick(pos, node, clicker, itemstack, pointed)` | right-click on it (Sneak + item in hand places instead) | `true` = handled |
| `on_punch(pos, node, puncher)` | left-click starts | |
| `can_dig(pos, player)` | before digging (also in multiplayer: the server asks) | `false` = refuse |
| `on_dig(pos, node, digger)` | survival dig | `true` = you handled the drops |
| `on_destruct(pos)` / `after_destruct(pos, oldnode)` | about to go / gone (on a server both run after) | |
| `on_blast(pos)` | an explosion reaches it | `true` = it stays |
| `on_timer(pos, elapsed)` | `engine.start_block_timer(x,y,z,secs)` ran out | `true` = run again |

`engine.registered_blocks[name]` holds every definition (like `minetest.registered_nodes`).
`engine.call_block_callback("on_blast", x, y, z, blockname)` runs one yourself. The global hooks
(`on_block_placed`, `on_right_click_block`, ...) still work and run after the block's own.
Notes: `on_rightclick` / `on_place` / `on_punch` / `on_timer` run where the world is played (singleplayer, host);
node timers are not saved with the world (restart them from `on_construct` or an LBM).

## 3. Weather

```lua
weather.register("ashfall", {
    light = 0.75, sky_tint = {0.4,0.38,0.36,0.5}, rain = 0.2,
    precipitation = { type = "ash", intensity = 0.6, fall_speed = 2.5, streaks = false, size = 0.05 },
    chance = 5, duration = {60, 120},
    requires = function(x, z) return is_volcanic(x, z) end,           -- the cycle only picks it where this is true
    variants = { { when = function(x, z) return is_cold(x, z) end, use = "snow" } },
    on_start = function(prev) end, on_end = function(next) end, on_tick = function(dt) end,
})
weather.register_variant("rain", function(x, z) return desert(x, z) end, "dust")
weather.register_alias("storm", "thunder")
```

**Weather glass** - blocks that react to the weather, and blocks that let it through:

```lua
weather.register_reaction("glass", {
    blocks = { default = "glass", rain = "glass_wet", thunder = "glass_wet", snow = "glass_frosted", blizzard = "glass_frosted" },
    exposed_only = true,           -- only with open sky above (a glass roof, not a window indoors)
})
engine.register_block("grate", 0.4, 0.4, 0.4, "grate.png", nil, { weather = "pass" })   -- rain falls through
```

## 4. Mod-to-mod APIs

```lua
engine.register_api("mymod", { do_thing = function() end }, "what it is")   -- in the providing mod
local api = engine.get_api("mymod"); if api then api.do_thing() end           -- in another mod
engine.has_api("mymod"); engine.list_apis(); engine.api_doc("mymod")
```

## 5. Adding engine functions (C++)

Copy `api/modules/_template.cpp.txt` to `api/modules/my_feature.cpp` and re-run CMake. One line is enough:

```cpp
MODAPI_FUNCTION(add_two, "engine.add_two(a, b) -> a + b", [](double a, double b) { return a + b; });
```

The text shows up in `lua_api.txt`, `engine.api_doc("add_two")` and `engine.has_api("add_two")`.

## Model blocks (a block drawn from a model file)

```lua
engine.register_block("laptop", 1, 1, 1, "laptop.png", nil, {
    model = "models/laptop.json",   -- file in the mod's folder, a registered model name, or a table written in the code
    rotation = "facing",            -- turns to face the player who places it
    on_rightclick = function(pos, node, clicker, itemstack, pointed) ... return true end,
})
```

* No entity is needed and there is no cube around the model. The model is drawn for every such block in the loaded
  chunks - placed by hand, by a mod, or saved in the world.
* Bedrock / Blockbench / Minecraft-block-model files are read as they are (16 units per block, origin in the middle of the
  cell's floor, front towards north). Run `engine.model_adapt(src, opts)` only if a file needs cleaning up.
* What you aim at, and the outline, is measured from the model. `selection_box = {...}` overrides it, `selection_box = false`
  gives the whole cell.
* Walking into it still uses the whole cell (set `walkable = false` to walk through).

## 8. Multi-part blocks (doors, beds, tall things)

Several blocks that belong together: placed together, broken together. Like Minecraft's beds and doors, every part is
an ordinary block; which way the whole faces is in each part's metadata (bits 0-1: 0 north, 1 east, 2 south, 3 west -
the way the placer looked), so nothing extra is saved.

```lua
engine.register_block("bed_foot", ...)  engine.register_block("bed_head", ..., { drops = "bed_foot" })
engine.register_multiblock("bed", { parts = {
    { block = "bed_foot" },                    -- the first part: the block you hold, where it is placed
    { block = "bed_head", forward = 1 },       -- one cell ahead of it, the way the placer looks
} })
```

* A part: `block`, `right` / `up` / `forward` (cells, turned with the facing; `forward` is the way the placer looks),
  and `meta_mask` / `meta_value` when two parts are the same block told apart by metadata bits (a door's halves:
  `{ block = "door", up = 1, meta_mask = 8, meta_value = 8 }`).
* **Placing:** holding the first part's block and right-clicking puts every part down, or none (all cells must be free;
  not on top of the player). `place = false` in the group leaves placing to the mod (doors do: hinges).
  `engine.place_multiblock(name, x, y, z, facing [, extra_meta])` -> `true` | `false, reason`, and
  `engine.can_place_multiblock(...)`, do it from Lua. `engine.facing_from_yaw(yaw)` -> 0..3.
* **Breaking:** breaking, exploding or replacing one part removes the others quietly - the part you broke drops what it
  drops (give the head `drops = "bed_foot"`: one bed). The engine does this for the player, WorldEdit, explosions, fluids.
* **Repair:** a leftover part (its partner's chunk wasn't loaded when it broke) is removed when its chunk loads.
* `engine.multiblock_info(x, y, z)` -> `nil` or `{ group, part, facing, complete, origin, parts = { {part, block, x, y, z, present} } }`.
  Works in the game and on dedicated servers.
* Blocks that don't fill their cell: `collision_box = true` (with `selection_box`, or the measured model box) makes you
  collide with only that box too - a bed is `selection_box = {0,0,0,1,0.5625,1}` (9/16 high). Model blocks with
  `rotation = "facing"` turn by the low two metadata bits, so a part can keep its own state in the others.
* Doors (`mods/doors`) and beds (`mods/beds`, sixteen colours, sleeping at night, respawn point via
  `survival.set_spawn_provider`) are built on this. Sleeping and `on_rightclick` run where the world is played
  (singleplayer, host), like the other block callbacks; placing and breaking beds works everywhere.
