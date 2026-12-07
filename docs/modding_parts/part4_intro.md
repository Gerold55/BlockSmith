# Part 4: The native API

> **New to modding? Start with chapter N21, then follow its path.** Confused about which way to do something? N22. Something not working? N26.

BlockSmith is its own engine. Part 3 describes the engine's functions (`engine.*`) one by one. This part describes the
**base libraries** that sit on top of them: the same small set of ideas, used the same way everywhere, so that mods can
work together without knowing each other and without editing each other's files.

These are the libraries to reach for first. Older chapters still work and are not going away; where an older way has a
better modern replacement, the old chapter says so and points here.

## N0. The native API at a glance

### The five ideas

1. **Everything has an id, `mod:name`.** Blocks, recipes, loot tables, tags, mobs, effects. The part before the colon is the
   name of your mod, so two mods never fight over a name, and anybody can refer to your thing by that id later.
2. **Registries.** Every kind of thing is kept in a registry that works the same way: `register`, `get`, `has`, `list`,
   `override`, `wrap`, `disable`, `explain`. Learn one, know all. (Chapter N1.)
3. **Layers.** The engine, the base mod, the game, other mods and the world each add things on top of the one before. A later
   layer can change or remove what an earlier one added, without touching its files, and everything is recorded:
   `/explain <id>` tells you who added, changed and removed a thing. (Chapters N1 and N2.)
4. **Data or code, your choice.** Tags, recipes, loot tables, particles, sounds, structures and biomes can be written as JSON
   files or as Lua tables, with the same fields. A modpack author can change them with no Lua at all.
5. **Events instead of hooks.** `events.on("block_broken", function(e) ... end)` lets any number of mods listen at once.
   Nobody overwrites anybody, so there is no chaining to get wrong. (Chapter N3.)

### Which library for what

| You want to... | Use | Chapter |
|---|---|---|
| React to something that happened (a block broken, a player joined, chat) | `events.on` | N3 |
| Add or change *anything* by id, from any mod, in any order | `registry`, `registry.override` | N1, N2 |
| Say "all logs", "any planks", "every flower" | `tags` (`#planks`, `group:wood`) | N4 |
| Make something craftable, smeltable or burnable; remove or change a recipe | `recipes` | N5 |
| Decide what blocks, mobs and chests drop | `loot` | N6 |
| Run code when a neighbour changes, after a delay, or when a block is observed | block updates | N7 |
| Give mobs saved data, projectiles, breeding, riding | entity libraries | N8 |
| Throw props, roll barrels, drop debris with real collision | `physics` | N9 |
| Show particles, play named sounds, order animations | `particles`, `sounds` | N10 |
| Give speed, poison, regeneration, potions; store data on an item | `effects` | N11 |
| Change how the world is generated; add biomes | mapgen and biomes | N12 |
| Add structures, ruins and villages | `structures`, `biomes` | N13 |
| Run a mod written for Luanti, or write in its spelling | `luanti` compatibility | N14 |

### Where the pieces live

| Layer | Folder | What it is |
|---|---|---|
| Engine | C++ | `engine.*`, `entities.*`: blocks, chunks, rendering, networking, collision |
| Base API | `mods/base` and `lualib/` | the libraries in this part; every game and mod can rely on them |
| Game | `games/<game>/mods/` | a whole game (Craft & Ruin is one), built only from the layers above |
| Mods | `mods/` | extras that add to or change a game, and work on a server |

A game is just the mods that ship with it. Craft & Ruin uses exactly the libraries in this part, so everything you can do
to the game from a mod is what its own mods do.

### Old way and new way

| Older way | Now | Why |
|---|---|---|
| `function on_block_broken(...)` and chaining the previous one by hand | `events.on("block_broken", fn)` | no overwriting; named values |
| `survival.register_craft{...}` | `recipes.register("mymod:x", {...})` | an id, so it can be removed or changed |
| `drops = {...}` on a block (still fine) | `loot.add_entry("block:iron_ore", {...})` | change drops of blocks you do not own |
| `groups = { wood = 1 }` (still fine) | `tags.add("wood", "mymod:ebony")` and `"#wood"` ingredients | sets that mods extend |
| `name:find("log")` | `tags.has("log", name)` | works for blocks with any name |

Nothing is removed: every older call keeps working. When both exist, the old one is a thin wrapper over the new one.

### Every chapter has a runnable example

The folder `examples/` holds small complete mods (`recipes_basics`, `loot_basics`, `events_basics`, `tags_basics`,
`registry_basics`, `physics_basics`, `fx_basics`, `ambient_candles`, `effects_basics`, `structures_basics`, `biome_basics`, `mobs_plus`,
`power_mod`, `tweak_pack`). Copy one into `mods/`, start the game, and read the console. The tests in `tests/` show every call
with its result: `lua tests/recipes_test.lua`.

