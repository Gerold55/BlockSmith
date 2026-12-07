# Concepts that trip people up

Short answers to the questions modders ask most. Each one is a place where BlockSmith behaves in a way that is deliberate but
not obvious. Read this chapter once, and come back when something surprises you.

## 1. Where does my code run?

BlockSmith runs the **game rules in one place**: the singleplayer game, the host of a LAN game, or the dedicated server. That
place is "the server side". Players who *join* a game run only the engine and (optionally) their own client mods; they do **not**
run the game's Lua.

| Code | Runs where | Can use |
|---|---|---|
| a mod in `mods/` or `games/<game>/mods/` | the server side only | `engine.set_block`, `entities`, `events`, `loot`... |
| a client mod in `clientmods/` | each player's own game | drawing, keys, the screen |
| menus (`world_select.lua`...) | the player's game, before any world | screens only; the game's Lua is **not loaded yet** |

Consequence: a menu cannot call into your game mod. Anything a menu needs to know before a world opens goes into
`game.conf` (`modes`, `default_mode`, `superflat`).

## 2. When does my mod load?

1. The engine starts and loads only the **base** mod (the menus).
2. When you open a world, the game and the mods switched on for that world load, in dependency order.
3. `init.lua` runs top to bottom, **once**. Registrations belong here.
4. After *every* mod has run, `registry.on_mods_loaded(fn)` callbacks run: the place to change things registered by mods that
   loaded after yours.

A mod in `mods/` is **off** until switched on (per game defaults or per world); a mod in a game's own `mods/` folder is always
on. A dedicated server loads every mod in `mods/` except those named in `disabled_mods` in `server.conf`.

## 3. Four places to keep state, and how to choose

| Where | Holds | Survives restart | Use for |
|---|---|---|---|
| the block's **name** (`lamp_on`) | which state it is | yes | a few states, and each state needs its own drops/picture |
| the block's **meta** (0 to 255) | a small number | yes | levels, facing, delay; with `model_by_meta` it can change the picture too |
| the block's **data** (`set_block_data`) | `values` (text) and `lists` (item slots) | yes (saved with the chunk) | chests, machines, signs; gone when the block is replaced |
| **world storage** (`set_storage`) | text by key | yes | counters, settings, anything global; numbers must be converted with `tonumber` |
| **mob data** (`self.data`) | a table of plain values | yes | one mob's owner, tamed, counters |
| a **local variable** in your file | anything | **no** | caches, handles to timers |

Rule of thumb: if you can say how many states it has, use the meta; if it has contents, use block data; if it belongs to the
world as a whole, use storage. Anything that must come back after a restart must be in one of the first five.

## 4. Names and ids

* **Blocks and items have plain names** (`stone`, `amber_ore`): no `mod:` prefix. Pick a name unlikely to clash (the game
  already has `ruby`, `lava`...) or the second registration *updates* the first and prints "registered more than once".
* **Registry things have ids `mod:name`**: recipes, loot tables, tags' owners, effects, events you register, structures,
  biomes. The part before the colon must be your mod's folder name.
* `engine.get_block_id("nope")` returns **0**, not `nil`. In Lua `0` is true, so `if engine.get_block_id(x) then` is always
  true. Test `> 0`.

## 5. Time: ticks, seconds, and the clock

The world runs **20 ticks a second**. `events.on("update", function(e) ... end)` runs every tick with `e.dt` (seconds).
Do not count seconds yourself: use `clock.after(seconds, fn)` / `clock.every(seconds, fn)` (game time: it stops when the
world's tick clock is frozen) or `{ real = true }` for wall-clock time. Details: chapter N20.

Your callback has a **5 second watchdog** per call: a loop that runs longer is stopped with an error. Spread big work over
many ticks (a few thousand blocks per tick is fine).

## 6. The sandbox: what mods cannot do

Mods run in a sandbox so that a downloaded mod cannot harm a computer. There is **no `os`, no `io`, no `debug`**, and `load`
refuses remote text. You can still read your own mod's files (`dofile`, `engine.read_mod_file`), use JSON, fetch data from
approved sites (`remote.*`), and keep data with storage. For the time use `clock.*`.

## 7. Chunks: edits outside the loaded world

The world is made of chunks, and only the ones near players (and a spawn area) are loaded. `engine.set_block` far
from every player has nothing to change and does not do what you hope. If you must work somewhere nobody is, load it first
(structures and the world-edit commands do this for you) or do the work when a player arrives.

## 8. Updates: who gets told about a change

When a block changes, its **six neighbours** are told (`on_neighbor_change`, `on_state_change`), after the changes of this tick
are done, in a fixed order. The neighbours' neighbours are **not** told. If a machine needs to reach through a solid block, use
`engine.update_around(x, y, z, 2)`. A chain of changes that keeps triggering itself is cut off after 64 calls in one tick
(`engine.tick_info().throttled` tells you). Use `engine.without_updates` for bulk edits and `{ update = false }` for one.

## 9. Mobs freeze when nobody is near

Mobs (and projectiles, which are mobs) only run `on_step` while a player is within range, like Minecraft's unloaded chunks.
On a dedicated server with nobody online, the world is still. Tests that need moving mobs need a player.

## 10. Errors: what stops and what carries on

An error inside an event listener, a timer or a callback is **printed with the mod's name and the rest carries on**; it never
stops other mods. An error at the top level of `init.lua` stops *that file* (the mod is marked failed; others still load).
A mistyped id in `recipes.remove("typo")` does nothing and says nothing (the recipe might arrive later): use `/explain <id>`.
