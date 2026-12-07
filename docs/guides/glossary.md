# Glossary

**ABM** (active block modifier): a rule that looks at blocks on a timer (`engine.register_abm`), e.g. grass spreading.
**Adapter**: a small table of functions that connects rules written without the engine to the real engine (circuits' `W`).
**Block data**: what one block remembers (`values` and item `lists`), saved with the chunk; gone when the block is replaced.
**Callback**: a function you give the engine to call later.
**Chunk**: a section of the world that is generated, saved and loaded as one piece.
**Client / client mod**: the player's own game, and scripts that run in it (screens, keys). Not the game rules.
**Dimension**: a separate world (overworld, nether...) a player can move between.
**Event**: a named notice (`block_broken`) that any number of listeners receive. Most are *notify* (they cannot stop it); *veto* events can be cancelled.
**Game**: a folder in `games/` that defines blocks, items, mobs, terrain and rules; mods add to it. Craft & Ruin is one.
**Game time / real time**: ticks of the world (stop when frozen) versus wall-clock seconds. See N20.
**Hook**: the older way of reacting: a global function the engine calls (`on_block_broken`); only one mod can define it.
**Id**: a name of the form `mod:name` for registry things (recipes, loot, tags, events...). Blocks and items use plain names.
**Layer**: engine, base, game, mod, world: each can change what the earlier ones added, and it is recorded. See N2.
**Loot table**: data describing what drops, with chances, counts and conditions.
**Meta**: a number 0 to 255 saved with each block (facing, level, state). Can choose the model (`model_by_meta`).
**Mod**: a folder with `mod.conf` and `init.lua`. **Modpack**: a folder holding several mods that switch on together.
**Namespace**: the part before the colon in an id; by convention your mod's folder name.
**Override**: change a thing someone else registered without editing their files (`registry.override`, `recipes.override`).
**Registry**: the list of everything of one kind (blocks, recipes, effects...) with the same calls: register, get, list, override...
**Sandbox**: the limits mods run under: no `os`, `io`, `debug`; time limits; no running downloaded text.
**Scheduled tick**: "call this block's `on_scheduled_tick` after N ticks" (`engine.schedule_tick`); one pending per block.
**Server side**: the place where the game rules run: singleplayer, a LAN host, or a dedicated server.
**Storage**: text values saved with a world (`engine.set_storage` / `get_storage`).
**Tag**: a named set of ids (`#logs`); recipes and code can ask "is this in the set?".
**Tick**: one step of the world; 20 a second.
**Update (block update)**: telling a block's six neighbours that it changed, so machines can react.
