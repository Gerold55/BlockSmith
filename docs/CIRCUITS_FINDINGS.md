# Circuits: what a redstone-like mod found missing in the engine

`mods/circuits` is a redstone-like mod written **only against the engine's public API**, as a stress test: if the mod needed a
trick, that is a gap in the engine, and it is written down here. The rules live in `mods/circuits/core.lua` (no engine calls,
51 checks in `mods/circuits/tests/circuits_test.lua`); `mods/circuits/init.lua` binds them to the engine.

## What worked with no engine change

Checked on a real dedicated server (not only on the fake world): a lever sends 15 down a wire that loses 1 per block (15, 13, 11 ...
after 0, 2, 4 blocks), a lamp lights from the wire, a repeater (delay 3) turns on after its 6 game ticks, a torch goes out when the
block it stands on is powered, a piston extends, pushes a block and retracts when the lever goes off.

| Need | What the mod used |
|---|---|
| Hear that a neighbour changed | `on_neighbor_change` / `on_state_change` (with `info.from`) |
| Delays that are saved and ordered | `engine.schedule_tick` + `on_scheduled_tick`; 1 redstone tick = 2 game ticks |
| A block's own state | its name (`circuits:lamp_on`), and the facing in the meta |
| Safe feedback loops | the engine's loop limit; the torch burn-out rule is the mod's own |
| Drop the right item for every state | `drops` / `pick` on each state block |
| Thin shapes | `engine.register_model` (Minecraft-style elements) |
| Turning with the player | `rotation = "facing"` on a model block |
| Moving blocks | `engine.set_block_meta` (block and meta in one change) |

## Status of the gaps (updated)

| # | Gap | Status |
|---|---|---|
| 1 | no mod clock | **fixed** (`engine.clock`, `clock` library) |
| 2 | a block's picture cannot depend on its meta | **fixed**: `model_by_meta` (N27). The circuits mod still uses 16 wire blocks; it can move to one block |
| 3 | a model cannot change with its neighbours | open (needs a connection rule in the mesher) |
| 4 | updates stop at the neighbour | **fixed**: `engine.update_around(x, y, z, 2)` |
| 5 | no vertical facing | **fixed**: `facing_all` metas 4 and 5 tip the model and its box |
| 6 | no attachment info when placing | `on_place` already receives `pointed.under/above`; the mod does not use it yet |
| 7 | instant, unaware piston moves | open |
| 8 | quasi-connectivity | on purpose, switchable |
| + | piston limit fixed at 12 | **fixed**: `push_limit` option / `circuits_push_limit` setting |
| + | `set_block_meta` needs the name again | **fixed**: `engine.set_meta` |
| + | `block_placed` not fired for mod edits | **fixed**: `{ emit = true }` |
| + | projectile hits measured to the mob's feet | **fixed**: hits use the mob's hitbox |

## Gaps found (and what the mod does about each)

1. **No clock for mods.** The sandbox has no `os`, so a mod could not time its own work (stress tests, profiling).
   **Fixed:** `engine.clock()` (seconds, monotonic, reveals nothing about the real date) in the game and in the dedicated server.
2. **A block's picture cannot depend on its meta.** Wire needs 16 power levels, so the mod registers 16 blocks, 16 models and
   16 textures (`wire_0` .. `wire_15`). Works, but a tint or texture chosen from the meta (or a block state) would be one block.
3. **A model cannot change with its neighbours.** Redstone wire joins the wire beside it; here every wire is the same plus-shaped plate.
   The rules know the connections (`core.points`); only the picture does not. Needs per-state or per-neighbour models.
4. **Power travels through solid blocks, but updates stop at the neighbour.** A lever beside a block must wake the torch on the other
   side of that block, two cells away. The mod does it by hand (`W.update_around` calls `engine.update_neighbors` on each solid
   neighbour). Works; a built-in "update radius 2" would be faster and simpler.
5. **No vertical facing for model blocks.** `rotation = "facing"` turns a model around Y only; `facing_all` stores up and down in the meta
   but the model is not tipped over. Pistons and observers therefore point sideways only.
6. **No attachment information when placing.** A lever, button or torch cannot be put on a wall: the mod's parts stand on the floor.
   (`on_place` receives the pointed block and face; the mod does not use it yet.)
7. **Moving blocks are instant and unaware.** A piston swaps blocks in one step: no animation, no "moving block" that players and mobs
   can be pushed by, and block data (a chest) makes the block immovable instead of travelling with it.
8. **Quasi-connectivity is reproduced on purpose** (a piston is also powered by what would power the cell above it, and only notices on
   its next update). It is switchable: `circuits.core` is made with `{ quasi = false }` to turn it off.

## Found by running it in the real engine (stress pack, dedicated server)

The same mod and the whole stress pack ran on the real dedicated server: **42 passed, 0 failed, 1 skipped** (the skip is explained below).
Real-engine runs found these (the first list is about the engine and the libraries, not about the tests):

- **`engine.clock` was missing from the dedicated server** (it was in the game build only). Now in both; stress timings were all 0 ms until then.
- **Mobs freeze when no player is near**, projectiles included (`EntityManager::kActiveRange`). Like Minecraft's unloaded chunks, and on
  purpose, but a mod that fires projectiles from a command block on an empty server will see nothing move. `entities.projectile`
  therefore skips itself with no player online.
- **Projectile hits are measured to the mob's feet** (`entities.in_radius` uses the entity origin, not its hitbox): a bolt through the
  middle of a 1.2 m mob misses it unless the projectile radius is about the mob's height. Known limit, listed in the roadmap.
- **`block_placed` is not fired by a mod's own `engine.set_block`** (only by players); mods that need the event must emit it.
- **A 20 000-call loop in one `on_update` hits the 5 s watchdog** (`biomes.pick` ran at about 0.3 ms a call). Spread work over ticks.
- **Parallel wires one cell apart did not light their lamps** while the same rows two cells apart did (6/6). Cause not found yet:
  see "Not verified". The stress test now builds the rows two cells apart.
- The Luanti layer strips the mod prefix (`stress_luanti:node` becomes `node`): by design, but a test or mod that looks the block
  up by the full name finds nothing.
- `engine.get_block_id(name)` returns `0` for an unknown block, which is truthy in Lua: test `> 0`.
- Block data is `{ values = {...}, lists = {...} }`, not a flat table; numbers become text.

Mistakes in the first versions of the tests (wrong area, wrong namespaces, a block that this game does not have) were fixed and are
not engine findings. 4 of the first 18 failures were real; the rest were the tests'.

## Not verified

- Two parallel wire rows next to each other: the lamps stayed dark (see above). Not yet explained. It may be a rule in the mod (a wire
  also connects sideways to a wire beside it and the levers fed the neighbour's line) or an update-order effect.

- Observer behaviour is tested on the fake world only; the real-engine run did not include one.
- Which way `rotation = "facing"` points the model's front (towards or away from the player) is assumed from the engine source; it was not
  checked with a player placing blocks. `FACING_TO_DIR` in `core.lua` is the single place to change if it is the other way round.
- Update order is the engine's (documented, deterministic), not Java's. Simple circuits behave alike; contraptions that depend on Java's
  exact neighbour order (flying machines, tileable clocks) are not claimed to work.
- Everything ran on Linux only.
