# Patterns and performance

Habits that keep a mod fast and easy to live with, with measured numbers from the stress pack (N19) on a dedicated server
(Linux, one run: treat them as orders of magnitude, not promises).

## What costs how much (measured)

| Work | Measured | So |
|---|---|---|
| place 2 112 blocks in one go (`engine.set_block`) | under 1 ms in the harness's clock resolution | block edits are cheap: batch them with `engine.without_updates` |
| 300 recipes registered | 2 ms | register as much as you like |
| 2 000 tag entries, then 20 000 lookups | 12 ms for the lookups | tag lookups are cheap, do not cache them |
| 5 000 loot rolls | 52 ms | about 10 microseconds a roll |
| 2 000 events with 50 listeners each | 34 ms | emit freely, but keep listeners short |
| 500 particle emits | 9 ms | fine; the limit is what the player's screen can show |
| 2 000 item-data writes | 57 ms | write when it changes, not every tick |
| 2 000 `biomes.pick` calls | about 625 ms | 0.3 ms each: **do not call it per block**; call it per column or per chunk |
| 100 mobs spawned | about 0 ms | spawning is cheap; their per-tick `on_step` is what costs |

The one hard limit: **a single callback may run at most about 5 seconds** before it is stopped.

## Pattern 1: bulk edits

```lua
engine.without_updates(function()
    for x = x0, x1 do for z = z0, z1 do engine.set_block(x, y, z, "stone") end end
end)
engine.update_around(x0, y, z0, 2)   -- tell the world once, where it matters
```

Inside `without_updates` nobody is told about each block. Without it, every block wakes six neighbours and then their listeners.

## Pattern 2: spread big work over ticks

```lua
local queue, i = build_a_list_of_jobs(), 1
clock.every_ticks(1, function()
    for _ = 1, 200 do
        local job = queue[i]; if not job then return false end    -- returning false ends the timer
        do_job(job); i = i + 1
    end
end)
```

200 jobs a tick is 4 000 a second and never trips the watchdog.

## Pattern 3: state in the right place

Pick from N23's table: the meta for a few levels, block data for contents, storage for world-wide numbers. The most common
mistake is keeping state in a Lua variable that is lost when the world reloads.

## Pattern 4: one listener per job, small and named

```lua
local function on_broken(e) ... end          -- a named function can be removed again and shows in error messages
events.on("block_broken", on_broken)
```

## Pattern 5: be a good neighbour

* Prefix your ids and storage keys with your mod name.
* Change other mods' things with `registry.override`, `recipes.override`, `loot.add_entry`, never by copying their file.
* Do your clean-up in `registry.on_mods_loaded` when you depend on what other mods registered.
* Do not call `print` every tick; the console is for things people need to read.

## Pattern 6: machines built from block updates

Use the block's neighbour callbacks (`on_neighbor_change`, `on_state_change`) to *notice*, `engine.schedule_tick` to *delay*, and
`engine.update_around` to *tell*. One pending tick per block; a tick is forgotten if the block is replaced. The circuits mod
(N18) is a full example: rules in a file with no engine calls (testable on a fake world), a thin adapter binding it to the engine.

## Pattern 7: test what you can without the engine

Keep rules in plain Lua tables and functions; test them with `lua mytest.lua`. Then test the binding on a real server with the
stress harness (`stress.test("mymod.thing", function(t) ... end)`, N19). Both kinds of test caught different mistakes in the
circuits mod.
