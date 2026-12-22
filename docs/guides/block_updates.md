# Block updates: neighbours, scheduled ticks, observers

The engine has no redstone. It gives you three small things; a power, pipe or "bud" mod is built from them
(`examples/power_mod/` is one in about 70 lines).

```lua
engine.register_block("my_lamp", 1, 1, 0.5, "lamp.png", nil, {
    on_neighbor_change = function(pos, info)          -- a block next to me was placed, removed or replaced
        print("something changed to my " .. info.side .. ": " .. info.old .. " -> " .. info.new)
    end,
    on_state_change = function(pos, info) end,        -- the same, and also when only its state (metadata) changed (an observer)
    on_scheduled_tick = function(pos)                 -- I asked to be woken: engine.schedule_tick
        engine.set_block(pos.x, pos.y, pos.z, "my_lamp_off")
    end,
})
engine.schedule_tick(x, y, z, 10)                      -- in 10 ticks (20 ticks = 1 second)
```

Callbacks are Luanti-style: a function in the block's definition that gets `pos`. They work with no survival mod, on a
dedicated server, in singleplayer and when hosting. Luanti people: this is `on_neighbor...`-style notifications plus node timers,
but in whole ticks, saved with the world, and with a fixed order.

## `info`

| Field | Meaning |
|---|---|
| `info.from` | `{x,y,z}` of the block that changed |
| `info.side` | where it is, seen from you: `"west"`, `"east"`, `"down"`, `"up"`, `"north"`, `"south"` |
| `info.old`, `info.new` | block names before and after (`"air"` for nothing) |
| `info.old_meta`, `info.meta` | metadata before and after |

`on_neighbor_change` fires when the *block* changed (placed, dug, replaced). `on_state_change` fires for that **and** when only
the metadata changed (a door opened, a lever flipped). A bud/observer block uses `on_state_change` and looks at `info.side`.

## Functions

| Call | What it does |
|---|---|
| `engine.schedule_tick(x,y,z, delay [, priority])` | wake that block in `delay` ticks; `true`, or `false` if one is already waiting there (cancel first to change it). Saved with the world. If the block is replaced meanwhile, the tick is forgotten. |
| `engine.cancel_tick(x,y,z)` / `engine.scheduled_tick(x,y,z)` | cancel / how many ticks are left (or nil) |
| `engine.update_neighbors(x,y,z)` | tell the six neighbours as if this block had been replaced (you changed something the engine cannot see) |
| `engine.notify_state_change(x,y,z)` | tell them as if its state changed (after you changed its block data) |
| block option `update_diagonals = true` | this block also hears about changes in the 8 cells one step up/down on its four sides (`info.diagonal = true`, `info.side = "diagonal"`): for wires that climb steps |
| `engine.without_updates(function() ... end)` | edits inside tell nobody. This is the "no update" flag: use it for big edits and when you already know the answer |
| `engine.tick_control{ rate=, frozen=, step= }` | the clock: speed (20 is normal), freeze, advance by hand |
| `engine.tick_info()` | `{ rate, frozen, tick, scheduled, queued, last_updates, throttled, limits }` |
| `engine.update_limits{ per_tick=, loop_limit=, queue_limit= }` | the safety limits below |

Operators also get a chat command: `/ticks` (show), `/ticks freeze`, `/ticks step 5`, `/ticks rate 5`, `/ticks run`.
Slow it down or step it to watch a circuit work, one tick at a time.

## The order (you can rely on it)

Like Luanti's server step, every tick (20 a second) runs in this order:
1. **Global steps**: `events.on("update")` / `on_update` mod code.
2. **ABMs and random ticks** (`engine.register_abm`, `engine.register_random_tick`).
3. **Block timers** (`start_block_timer`), then **scheduled ticks that are due** (earliest first, then higher `priority`, then asked-for order).
4. **The changes made since**, oldest first. For each change its six neighbours are told: west, east, down, up, north, south.
   If a callback changes more blocks, those go to the end of the line: they run in the same tick while there is budget left, otherwise next tick.
5. **Mobs / entities** (`on_step`).

Mod load order: global mods first, then the game's mods (alphabetical, `depends` respected). Luanti loads the game's mods first; that is the one difference.

Because a block you change inside a callback is handled *later*, not inside your function, there is no deep recursion and
no surprise re-entry.

## Safety limits (loops cannot hang the game)

* A block is told at most **64 times per tick** (`loop_limit`). A clock that feeds itself is skipped for the rest of that tick
  and a warning names the block: `[Block updates] the block power_wire at 1,2,3 was told about changes more than 64 times in one tick - a loop?`
* A tick runs at most **4096 notifications** (`per_tick`); the rest wait for the next tick, with a warning.
* More than **50000** waiting: the newest are dropped, with a warning. (If you edit thousands of blocks, wrap it in
  `engine.without_updates`.)
* A callback that runs longer than the mod time limit is stopped like any other mod code.

The good habit, like in every redstone-style system: give feedback a **delay**. `engine.schedule_tick(pos, 1)` inside
`on_neighbor_change` turns "react now" into "react next tick", which is what makes repeaters and clocks safe.

## What the engine does not do

* Blocks are not told about changes **in chunks that are not loaded**.
* Changes made directly while generating terrain (world generators) do not notify anyone.
* `block data` (chests, furnaces) changes tell nobody by themselves: call `engine.notify_state_change` if neighbours should know.
* Scheduled ticks are saved in `scheduled_ticks.txt` in the world's folder (per dimension), not inside each chunk.
* Random ticks, ABMs, LBMs and timers (`on_timer`) are separate and unchanged; `/ticks` steers only the updates described here.

## Per-block state

A block can remember things: its metadata (a number, 0-255, see `engine.set_block_meta`) and its **block data** (a table of text values
and item lists, saved with the chunk: `engine.get_block_data` / `set_block_data`, or `require("containers")`). Block data is
kept where the world runs and is not sent to other players. For shape-like state (stairs facing, slab half, waterlogging)
use `engine.get_block_state` / `set_block_state`.

## Later additions

- **Silent edits, one call:** `engine.set_block(x, y, z, "stone", { update = false })` and
  `engine.set_block_meta(x, y, z, name, meta, { update = false })` change a block without telling anybody (the same as wrapping the call
  in `engine.without_updates`, which stays the way to do many edits at once). Flag from `lualib/setblock.lua`; ignored in the world generators' own Lua states.
- **Block data tells the neighbours, if you ask:** `engine.set_block_data(x, y, z, data, true)` also sends a state change (`on_state_change`
  of the neighbours). Off by default: a furnace writing its data every tick would wake everything around it.
- **Unloaded neighbours:** a change next to a chunk that is not loaded used to be lost for the blocks over there. It now waits
  (newest per block, at most 20000, five minutes - `engine.update_limits{ wait_ticks = 6000 }`) and is delivered when the chunk loads.
- **Events:** `block_changed` (any block) and `block_tick` on the event bus, see `docs/guides/events.md`.

## Luanti comparison

| Luanti | Here |
|---|---|
| `minetest.get_node_timer(pos):start(s)` + `on_timer` | `engine.start_block_timer` + `on_timer` (seconds, not saved) **or** `engine.schedule_tick` + `on_scheduled_tick` (ticks, saved, ordered) |
| `minetest.check_for_falling(pos)` / `nodeupdate` | `on_neighbor_change` |
| `register_abm` / `register_lbm` | `engine.register_abm` / `register_lbm` (already there) |
| `on_construct`, `on_destruct`, `after_destruct` | the same names (already there) |
| `minetest.swap_node(pos, node)` (no callbacks) | `engine.set_block(x, y, z, name, { update = false })` or `engine.without_updates(function() ... end)` |

Example: `examples/power_mod/`. Test: run it in a world and use `/ticks step`.

## A stopwatch for mods

The sandbox has no `os`. `engine.clock()` returns monotonic seconds since the engine started (it says nothing about the real date): use it to time your own work, e.g. `local t = engine.clock(); ...; print((engine.clock() - t) * 1000 .. " ms")`. The game and the dedicated server both have it.
