# Troubleshooting and FAQ

Every entry below is something that really went wrong while building BlockSmith's own mods and tests. Find the symptom, read the
cause, apply the fix.

## My mod does nothing

| Symptom | Cause | Fix |
|---|---|---|
| nothing printed, block missing | the mod is **off**: mods in `mods/` need switching on per world or per game | Mods screen, or the game's defaults; on a server check `disabled_mods` in `server.conf` |
| the console says `Failed to load mods/x/init.lua: ...` | a Lua error at the top of your file | read the line number in the message; the rest of the file did not run |
| it works after reopening the world, not after editing | Lua files are read when the world loads | reopen the world (server: type `reload`) |
| `attempt to index a nil value (global 'recipes')` | you used a library before it exists, or in a menu | libraries come from the base mod; add `depends = base`; menus do not have the game's Lua |
| `attempt to concatenate a nil value (global 'modPath')` | wrong name for your mod's folder variable | use `g_CurrentModPath` |

## Names and ids

| Symptom | Cause | Fix |
|---|---|---|
| `'x' is registered more than once - keeping id N and updating its settings` | the game or another mod already has a block with that name | choose another name (`amber`, not `ruby`) |
| `get_block_id` seems to always succeed | it returns **0** for an unknown name, and 0 is true in Lua | test `> 0` |
| a recipe/tag/loot table is silently not changed | a mistyped id does nothing (the target might arrive later) | `/explain <id>` shows who added or changed it |
| `set_block` put air where I wanted `glass` | this game has no block called `glass` | check the name with `engine.get_block_id(name) > 0` first |
| after `luanti.install()` a block has a different name | the Luanti layer drops the `mod:` prefix | use the plain name (`node`, not `mymod:node`) |

## Events and timing

| Symptom | Cause | Fix |
|---|---|---|
| `block_placed` never fires for my own `set_block` | it is for **players**; mods' edits fire nothing | `engine.set_block(x,y,z,name,{ emit = true })` |
| my timer stopped after a restart | timers are not saved | start it again in `init.lua` |
| `clock.after` never fires in a frozen world | game time stops with the tick clock | `{ real = true }` for wall-clock time |
| a time-limit error from the engine | one callback ran longer than about 5 s (a 20 000-call loop was enough) | spread the work: N25 pattern 2 |
| "the update limit was hit" (`tick_info().throttled`) | a feedback loop of block updates reached 64 calls in one tick | break the loop (a delay with `schedule_tick`), or bulk edit with `without_updates` |
| an error in my listener, but other mods still work | listeners are isolated on purpose | read the printed message; it names your mod |

## Blocks and the world

| Symptom | Cause | Fix |
|---|---|---|
| `set_block` far away does nothing | that chunk is not loaded (no player near; in the stress pack, rows placed in unloaded chunks never updated) | work near players, or do it when a player arrives |
| my machine does not wake the block 2 cells away | updates only reach the six neighbours | `engine.update_around(x, y, z, 2)` |
| a scheduled tick never ran | one pending tick per block; replaced blocks forget it | schedule again from the new block's callback |
| a block looks the same in every state | the picture is chosen by the block, not its meta | `model_by_meta` (N27), or one block per state |
| `set_block_data` seems to do nothing | the table must be `{ values = {...}, lists = {...} }`, not flat | `engine.set_block_data(x,y,z,{ values = { note = "hi" } })` |
| the block data vanished | block data goes with the block; replacing the block removes it | store what must survive in storage |
| a tall model block has a square outline | no `selection_box` and the model could not be measured | give `selection_box = { x0, y0, z0, x1, y1, z1 }` |

## Mobs and projectiles

| Symptom | Cause | Fix |
|---|---|---|
| mobs stand still on my server | nobody is within range; mobs freeze like unloaded chunks | join, or stand near them |
| a projectile flies through a mob | old versions measured to the mob's **feet** | current `projectiles` test the mob's hitbox; give your mob a real `hitbox` |
| `self.data` lost after a restart | it holds plain values only | no functions or mobs in it, store ids |

## Servers and clients

| Symptom | Cause | Fix |
|---|---|---|
| the menu shows no game-mode buttons | the menu runs before the game loads | declare `modes`, `default_mode`, `superflat` in `game.conf` |
| `engine.some_call` exists on a server but does nothing | the server answers unknown `engine.*` calls with a do-nothing function | use `rawget(engine, "name")` to test, or check the result |
| a mod works in singleplayer, not on a server | it used a client-only call, or relied on the player's own files | server mods only use server calls; ship pictures with the mod so players download them |

## The sandbox

| Symptom | Cause | Fix |
|---|---|---|
| `attempt to index a nil value (global 'os')` / `io` | mods have no `os`, `io`, `debug` | time with `clock.*`, save with storage and block data |
| `load` refuses my text | text from the network cannot be run | fetch **data** with `remote.fetch` (JSON) instead |

## Building the engine

| Symptom | Cause | Fix |
|---|---|---|
| MSVC `C2513` about `near` | `near` and `far` are macros in `windows.h` | rename the variable (`closeEnough`) |
| clang `LLVM ERROR: out of memory` compiling `main.cpp` | the compile needs about 1.5 GB (sol2 templates); OpenBSD's default per-process limit is 1.5 GB | `ulimit -d $(ulimit -Hd)`, or raise `datasize-cur` for your user in `/etc/login.conf`, then `make -j1` |

## Still stuck?

1. Run the stress pack (N19): `/stress`. A red test names the broken part.
2. Read the top comment of the library you use (chapter N28 has them all).
3. Write a 10-line mod that reproduces the problem and run it alone.
