# BlockSmith roadmap and progress tracker

This is the master list. I tick things off as they are **built, tested and documented**; nothing is ticked on
"written but untested". Rules each item is held to are in `docs/ARCHITECTURE.md` (section 11 checklist).

Legend: `[x]` done and tested - `[~]` in progress - `[ ]` not started - `(!)` decision or risk noted

## Design direction (decided)

The guiding text is **`docs/MANIFESTO.md`** (mission, simplicity first, creator freedom, native first, Luanti compatibility as a migration aid only). Every item below is judged by its one question: *does this make BlockSmith better?*

**BlockSmith is its own engine and its own game.** It is not Minecraft and it is not Luanti.
- **Java Edition is the baseline for how it feels** (movement, combat, blocks, mobs, survival), a starting point, never a copy. Where we have a better idea or a different identity, ours wins. Everything that decides feel is data a mod can change.
- **Moddability is Luanti-level**: everything in mods, Lua + JSON, override layers, registries, works on a server.
- **Native APIs come first.** BlockSmith is its own engine. The Luanti spelling is only an optional import aid (the separate mod `mods/luanti_compat`, off unless a world enables it; nothing in the engine or base game loads it): frozen, bug fixes only, nothing is shaped to fit it.
- A feature is judged by: does it play well and familiar, is it easy to mod, is it better than what either project does, and is it recognisably BlockSmith.

Every module follows the same definition of done:
1. Engine part (if any) is a generic mechanism, game rules live in Lua
2. Lua API with the registry pattern, Lua *and* JSON where it makes sense
3. Works on a dedicated server, not only singleplayer
4. Tested (Linux run; Windows cross-compile check for C++ changes)
5. Guide page + runnable example + clear error messages
6. Migrated content (Craft & Ruin, creatures, farming, beds) uses it

---

## Milestone A - Foundation (tasks #120-#125)

### A1. Registry (#120)  [x] done, tested on Linux (plain Lua, game, dedicated server) + mingw syntax check
- [x] Audit: where things are registered today (bare ids like `log_oak`, `engine.register_block` positional, `survival.register_craft`)
- [x] `lualib/registry.lua`: `registry.kind(name)` makes a registry; `register / get / require / raw / has / list / count / owner / history / alias / on_register`
- [x] Ids: `namespace:name` enforced for new kinds; bare legacy ids accepted for block/entity kinds
- [x] Owner tracking: each entry records mod, layer, source (file:line where the sandbox allows it, else mod folder)
- [x] Clear errors: duplicate id names both mods, missing namespace gives the fix, `require` suggests close ids
- [x] `get` returns a copy; `raw` for the engine/override side
- [x] Global `registry` and `mods` available to every mod without `require` (base init loads it first)
- [x] Engine: "all mods loaded" moment (`registry.on_mods_loaded`, global `on_mods_loaded`) in client, host and dedicated server (and generator worker states)
- [x] Engine: `mod.conf` version ranges (`depends = base >= 1.2 < 2`) parsed in ModOrder.h; unmet versions reported
- [x] Lua: `mods.list / get / loaded / version / current / check`
- [x] Base API version (`registry.version`, `mods/base/mod.conf` 1.0.0) and `registry.deprecated`
- [x] Engine registrations mirrored read-only: `engine.register_block`, `entities.register` (blocks/entities know their owner)
- [x] Tests: `tests/registry_test.lua`, real game run, dedicated server run, bad-dependency mod, example mod
- [x] Docs: `docs/guides/registry.md` + `examples/registry_basics/`
- [x] Mods screen shows the dependency problems (`mods.problems`), checked in the real client (warning-coloured line); items have their own kind (`items.lua`, kind `item`, guide `docs/guides/items.md`, test `tests/items_test.lua`)

### A2. Override layers (#121)  [x] done, tested (plain Lua, real dedicated server, real game client)
- [x] Layers: engine < base < game < mods < world; layer detected from mod path; `layer = world` in mod.conf makes a world pack
- [x] Patches stored per id with layer + load order; by-id calls wait until every mod has loaded (`on_mods_loaded`), then route
- [x] `override(id, fields, {final, merge, layer})`, `REMOVE` sentinel, deep merge option
- [x] `wrap(id, field, fn)` keeps the original callable (stackable)
- [x] `disable(id)` / `enable(id)`; disabled things leave `list`/`get`, blocks get hidden flags
- [x] `explain(id)` / `explain_text(id)` with history of every change; `/explain <id>` chat command
- [x] Collision warnings naming both mods; `final` ignores later changes and names who tried
- [x] Standalone global mods override items from games and other mods (verified on the real server and client)
- [x] Block overrides reach the engine (block registered again, id kept); entity and tool adapters likewise
- [x] Items: tool fields routed to the tool, the rest to the block (`registry.set_fields`)
- [x] Orphan overrides warn with "did you mean ...?"
- [x] Data form: `registry.load_overrides` / `load_overrides_file("overrides.json")`
- [x] Per-world: world packs (`layer = world`) are chosen per world through the existing per-world mod list
- [x] Tests: `tests/override_test.lua`; docs: `docs/guides/overrides.md`; example: `examples/tweak_pack/`
- [x] Mods-screen "What changed?" button (`registry.changes_by`), checked in the real client; food/armour/tooltip data via `items.register/set`; disabled blocks and items vanish from recipes and loot
- [ ] Not yet: "What changed?" shows only registry-known data (older calls show nothing) and, on the title screen, only what the always-loaded mods registered; survival cannot un-register equipment/tooltips (food only)

### A3. Tags (#122)  [x] done, tested (plain Lua, real dedicated server, real game client)
Audit first (what already existed): `groups` API (api/GroupsLua.h: per-block groups with levels, `group:name` ingredients, `groups.list/matches/expand`) -
so tags were built ON TOP of groups, not beside them: no duplicate system, nothing to migrate. Luanti-simple by design.
- [x] `tags.add / remove / has / list / of / names / matches / expand / register / title / description`
- [x] Block `groups = {..}` and `tags = {..}` (blocks and mobs) make an item a member automatically; `#name` == `group:name`
- [x] Nested tags (`#logs`), patterns (`charcoal_*`), ids that do not exist yet, cycle protection
- [x] Order independent: global mods can add to tags before the game registers anything
- [x] Layers + load order for adds/removes; `tags.explain / explain_text`; `/explain #tag`
- [x] JSON files: `tags.load_file("tags.json")` (many tags per file, or one)
- [x] Built in: `#tools`, `#tool/<type>`
- [x] Craft & Ruin: creatures ships `#wool #meat #raw_meat #cooked_meat #fish #animal_drops`; groups (log, planks, leaves, flower...) are already tags
- [x] Tags are a registry kind (override title/description)
- [x] Tests `tests/tags_test.lua`, guide `docs/guides/tags.md`, example `examples/tags_basics/`
- [ ] Not yet: tags in recipe ingredients (A4/#123), loot conditions (A5/#124), tool/block rules (join as those move over)
- [ ] Not shipped on purpose: a long Minecraft-style list of core tags. Craft & Ruin's existing groups already cover logs/planks/leaves/stone/dirt/sand/ice/flowers

### A4. Recipes (#123)  [x] done, tested (plain Lua, real dedicated server, real game client)
Audit first (what already existed): recipes were stored privately inside the survival mod (`survival.register_craft`, exact names only,
no ids, no removal), furnace recipes/fuel inside `lualib/furnaces.lua`, and `lualib/crafts.lua` collected both for JEI. Nothing was
reusable without the survival mod. So `lualib/recipes.lua` is base API now, independent of any crafting screen, and the three old
places were turned into thin adapters over it (no duplicate storage).
- [x] Recipe registry with ids (Luanti calls get an id made for them), Lua forms: `register_craft` (Luanti spelling) and `register(id, def)`
- [x] Types: shaped (rows, or `pattern` + `key`), shapeless, cooking, fuel, plus `register_type` for custom ones (brewing, grinding...)
- [x] Ingredients: item names, `#tag`, `group:name`, empty cells; `replacements` (bucket stays); `station`; mirror on/off
- [x] JSON: `recipes.load_file` / `recipes.load` (map of id -> recipe, or a list)
- [x] `remove`, `restore`, `override` by id; `remove_output(item)` that works from a mod loading BEFORE the game
- [x] Lookup: `get / list{filters} / for_output / uses_of`; for screens: `match`, `craft` (take/give plan), `cooking_for`, `fuel_time`
- [x] Exact recipes tried before tag recipes
- [x] Unknown-item check after loading: names recipe, mod and "did you mean"
- [x] survival.register_craft / find_recipe / list_recipes now use it (replacements honoured by the screen); furnaces.lua and crafts.lua too
- [x] Survival not required: recipes register and resolve with no survival mod installed
- [x] Tests `tests/recipes_test.lua`, guide `docs/guides/recipes.md`, example `examples/recipes_basics/`
- [ ] Not yet: recipe book / unlock hooks (needs a screen); item-with-data ingredients (B3); loot-style conditions

### A5. Loot tables (#124)  [x] done, tested (plain Lua, real dedicated server)
Audit first: block drops were one name in the engine (`drops` prop, handled in main.cpp survivalDig), mob drops a list read in EntityLua.h kill().
Both are kept; `lualib/loot.lua` turns them into tables only when asked, so nothing existing changes.
- [x] Loot registry (registry kind "loot"): pools, entries, count ranges, weights, rolls, `each`, nested `loot =`, `#tag` entries, `empty`
- [x] Conditions: chance (with looting), tool/not_tool/min_level, enchant/no_enchant (silk touch), killer, bonus (fortune), `when`
- [x] Lua + JSON (`loot.load_file`); `loot.add_entry / remove_item / set`; layers apply (a global mod can change a game's drops)
- [x] Used by blocks (`block:name`) and mobs (`entity:name`) through two small engine hooks; `drops = "item"` stays as shorthand
- [x] Block `drops = { list }` allowed in register_block; creatures keep their list unchanged (no migration needed)
- [x] `loot.roll`, `describe`, `targets`; chests/fishing can call `loot.roll` themselves
- [x] Tests `tests/loot_test.lua`, guide `docs/guides/loot.md`, example `examples/loot_basics/`
- [x] FOUND AND FIXED in the real client: block loot tables never applied in the engine (main.cpp built an invalid function from `cond ? proxy : lua_nil`), so every `loot.set("block:...")` was ignored when digging. Now checked by a real survival dig: disabled block 0 drops, enabled block 1 drop
- [x] Disabled blocks (and blocks whose `drops` item is disabled) drop nothing: `loot._block_drops` answers `{}`; plain-Lua test
- [x] Chest filling: `loot.fill(x, y, z, table)` (random free slots, big stacks split) and the structure marker `@loot:<table>` (places `structures.loot_container`, fills it when the area first loads near a player); tests `tests/loot_fill_test.lua`
- [x] Fishing: `loot.fish{ luck }` (fish/junk/treasure like Java, then an item by weight from `<loot.fishing>/fish|junk|treasure`); Craft & Ruin registers the three tables. Only the catch: no rod/bobber yet
- [x] Marker chests fill within `structures.marker_radius` (8 chunks) of any player, via the new per-ABM `radius`; loot browser: `/loot`, `loot.browse/where`, JEI "Loot:" cards (fishing rod: see ranged)
- [x] First-person arm rolled to show the back and outer sides like Minecraft (face visibility checked against its transform); third-person held items: flat items lie flat in the fist, tools point forward and up (the hand bone frame is mirrored, handled). Not verified: tool pose (no screenshot), other-player view over a network; the first-person hand marks are still being tuned with the author
- [x] Neighbour-aware models (#153): `connects_to` / `joins` / `connect_model(s)`: a fence, wall or wire draws one arm per joined neighbour, worked out at draw time (example `examples/connecting_models`, chapter "Models that change"). Arms are drawn only: aim and collision use the block's box
- [x] **Block skins / camouflage** (#160): `engine.set_block_skin/get_block_skin`: a plain block can wear another plain block's look while staying itself (kept in block text: saved, synced, remeshed like sign text; mesher draws it with the skin's textures). Copperflow cube parts (lamp, sensors, lantern, echo, charged, beacon/warning) are disguised by right-clicking with a block, revealed with an empty hand. Checked in the real client; not checked: join sync, save reload, models (transmitter/receiver) cannot be disguised yet. Guide `docs/guides/block_skins.md`
- [x] **Copperflow Stage 1** (#158, #159): Craft & Ruin's own power mod, built to the user's block lineup (`games/craft_and_ruin/mods/copperflow`): dust and conduit drawn like redstone (dot + an arm per joined neighbour), conduit carries twice as far, relay, analyzer (compare/subtract), signal router (split/rotate), resonance and echo sensors, pressure and signal plate, tripline hooks, actuator / gripping / heavy (36) / rotary actuators, copper, beacon and warning lamps, crystal lantern, signal transmitter/receiver (16 channels) and hand controller, plus proximity/door sensors for automatic doors; copper ore now generates. 97 fake-world checks and a real dedicated-server probe (`tests/probes/copperflow`); guide `docs/guides/copperflow.md`. Follow-up fixes: the extended actuator body now carries a shaft stub so the shaft reaches the head without a gap (checked in a real client screenshot), and the Relay has its own coil look (taller coil = longer delay) instead of a flat repeater slab. Not checked: the look on screen, mouse clicks, survival crafting, Windows/OpenBSD
- [ ] Copperflow later stages: Relay Tower, Rift Receiver; Conveyor Belt, Item Pipe, Item Sorter; Elevator, Drawbridge and Quarry Drill controllers; Resonance Crystal, Ancient Network Core, Dimensional Beacon, World Signal Nexus; wire arms up and down steps (needs an engine join check for neighbours one block up/down); a per-item channel for the hand controller
- [x] Performance settings (Settings > Video): Fast/Fancy **leaves**, **particles** (All/Decreased/Minimal, also thins rain and snow), **clouds** (Off/Fast/Fancy), **max framerate**, and **Fast / Balanced / Fancy presets**; a computer that can't run the Shaders starts with the light values once (`graphics_defaults`). Guide `docs/guides/graphics_settings.md`, header `source/GraphicsOptions.h`. Goal: really good performance and the lowest system requirements possible
- [x] Chiseled blocks (Chisel & Bits API): `pattern = "chisel"` blocks hold an 8x8x8 bit grid in their text; engine meshes, collides (server too), aims and outlines them; `lualib/chisel.lua` + example `mods/chisel_bits`; guide `docs/guides/chisel.md`. Not yet verified: live sync to a joined client, real mouse input on the tools

### A6. Event bus (#125)  [x] done, tested (plain Lua, real dedicated server)
Audit first: the engine already calls ~50 global hooks (`on_block_broken`, `can_edit_block`...) - only one mod can own each name, and
mods chain by hand. Nothing was removed; `lualib/events.lua` sits on top and bridges 26 of them (the ones with a clear meaning).
- [x] `events.on / once / off / emit / register / list / describe / handlers / explain_text`; priorities first..last; `always`
- [x] Named-field ctx table `e` (e.player, e.block, e.pos...), `e:cancel(reason)`, `e:handle()`, `return false/true` shortcuts
- [x] Four kinds: notify, handled, veto, chat (text can be changed)
- [x] Old global hooks keep working (called first, results combined); only events somebody listens to are wired (no cost otherwise)
- [x] Namespaced custom events with `events.register`; typo in a built-in name -> "did you mean"
- [x] Listener errors reported with mod name, others carry on; repeated errors silenced after 3
- [x] Tests `tests/events_test.lua`, guide `docs/guides/events.md` (table of all events + Luanti comparison table), example `examples/events_basics/`
- [x] Player objects: `players.get(name)` / `players.list()` (`lualib/players.lua`), and `e.who` in every event that has `e.player`
- [x] New events: `entity_spawned`, `entity_hurt`, `entity_died` (engine hooks in EntityLua.h), `block_changed`, `block_tick` (BlockUpdates.h), `item_crafted` (survival screens)
- [x] Luanti-named wrapper: `core.register_on_craft`. Checked in a real singleplayer client run (spawn/hurt/died/tick/changed all fired)
- [ ] Not yet: player die/respawn/hpchange events (and their Luanti names), `entity_spawned` for mobs loaded from a save, joined-client run of the new events, craft event only where the survival screens are used

---

## Milestone B - Engine mechanisms

### B1. Block update primitives (#126)  [x] done, tested on a real dedicated server (neighbours, order, ticks, freeze/step, silent edits, saving); plain-Lua test not possible (engine code)
Audit first: already there: ABMs, LBMs, random ticks, node timers (`on_timer`, seconds, not saved), `on_construct/on_destruct`, block data, block state.
Missing and now added (`source/BlockUpdates.h`, one hook in `World`: `onBlockChanged`):
- [x] Neighbour update: `on_neighbor_change(pos, info)`, defined order (W,E,D,U,N,S), changes queue FIFO
- [x] Observer-style `on_state_change` (also for metadata-only changes)
- [x] Scheduled ticks `engine.schedule_tick / cancel_tick / scheduled_tick`, priority, ordered, saved (`scheduled_ticks.txt` per world/dimension)
- [x] Update-control: `engine.without_updates(fn)`; `update_neighbors`, `notify_state_change`
- [x] Loop guard (per block per tick), per-tick budget, queue limit, clear warnings (rate limited)
- [x] `/ticks` (freeze, run, step, rate, show) + `engine.tick_control / tick_info / update_limits`
- [x] Per-block state: already covered by metadata + block data + block state (see guide); NOT synced to other players
- [x] Proof: `examples/power_mod/` (lever, wire, lamp; ~70 lines). DECISION taken: optional example, not shipped in any game by default
- [x] Docs `docs/guides/block_updates.md`, example
- [x] `engine.set_block(x, y, z, name, { update = false })` (and `set_block_meta`) - `lualib/setblock.lua`, plain-Lua test `tests/setblock_test.lua`
- [x] `engine.set_block_data(..., true)` tells the neighbours (opt-in: off by default so a furnace does not wake its surroundings)
- [x] Changes next to an unloaded chunk wait (newest per block, 20000, 5 min) and are delivered when it loads
- [x] Checked in a real singleplayer client: silent edit gives no event, data write with notify gives exactly one state change
- [ ] Not yet: ticks saved inside chunks (still one world file; they survive a restart, but are not copied with a chunk), unloaded-neighbour delivery was not exercised in a run (needs a chunk border at the loaded edge), plain-Lua test of the C++ queue (needs the engine), joined-client play

### B2. Entity upgrades (#127)  [x] partly done - see "Not yet"; tests: plain Lua (libraries), real server (saved data), real client (scale/tilt screenshot)
Audit first: entities had saved text via on_save, riding only inside the creatures mod (host only, keys read directly), no per-mob look,
no projectile helper. New: `lualib/entity_ext.lua`, `projectiles.lua`, `breeding.lua`, `riding.lua`; C++: per-instance scale/pitch/roll (protocol 13).
- [x] Per-instance data table `self.data`, saved, no on_save/on_spawn needed (old saves still load)
- [x] Per-instance scale, pitch, roll (`self:set_scale / set_rotation`), synced to joined players (protocol 13), saved
- [x] Projectile helper type (`projectiles.register / shoot`): gravity, speed, damage, owner, block/mob/player hit callbacks
- [x] Breeding + babies: `breeding.apply` (food, love, cooldown, baby scale, growing up)
- [x] Riding generalised out of the creatures mod: `riding.apply / mount / dismount` + events (singleplayer / hosting)
- [x] Docs `docs/guides/entities_ext.md`, example `examples/mobs_plus/`, tests `tests/entity_libs_test.lua`
- [x] Baby hitbox scaling: `self:set_scale(f, true)` / `set_hitbox_scale` (hitbox, pushing, raycast, path-finding use it; saved); `breeding` babies use it (`baby_hitbox = false` opts out)
- [x] Per-mob model and texture: `self:set_model(model, texture)` (protocol 15; client builds and caches each pair; saved)
- [x] Mob-on-mob attachment: `self:attach_to(parent, x, y, z)`, `detach`, `get_attached`, `get_children` (engine: follows parent position + yaw each step)
- [x] Saddle slot: `riding.apply(def, { saddle = item })`, `riding.saddled / set_saddle`, saddled look, drops the saddle
- [x] Riding on dedicated servers / joined games: `engine.player_input(name)` (held keys + look, local and joined players), rider held still with `set_player_physics` 0 and carried by `engine.teleport_player` each step; verified with a real server + real client (W moves horse and rider together, Shift dismounts)
- [x] Shared flying/swimming helpers: `lualib/navigation.lua` (`nav.fly_to / swim_to / pick_air / pick_water / wander_*`, `self:fly_to / swim_to`), test `tests/navigation_test.lua`
- [x] Projectile movement in the real engine: an arrow shot on a dedicated server flew and hit a block with the rider far away (`tests/probes/ride_server`)
- [ ] Not yet: the creatures mod still keeps its own copies of the flying/swimming helpers and its own riding (moving it onto the new libraries is #132)

### B3. Item data and effects (#128)  [x]
- [x] Item data (name, lore, own keys; durability and enchantments read from the same text), stackable rules: `itemdata`
- [x] Effects registry: apply, tick, expire, stack rules (stronger/refresh/extend/replace/none), saved, HUD list. Speed/jump/gravity move the player for real (engine physics multipliers, synced client<->server, protocol 14). Icons: HUD text list only; picture icons wait for #130
- [x] Enchantment registry on top (already existed in the tools API: documented, `tools.read_wear` added)
- [x] Potions-ready (`effects.register_potion`, `effects.potion_meta`, `effects.drink`)
- [x] Docs (`docs/guides/effects.md`) + example (`examples/effects_basics`) + tests

### B4. Structures and biomes (#129)  [x]
- [x] Structure registry (template + rules: spacing/separation/chance/biomes/slope/foundation), Lua + JSON data (no NBT/.mts import yet), hand placement, `/locate`
- [x] Biome registry with climate parameters and tags (`biomes`); Craft & Ruin's 26 biomes declared as data. Its own generator still decides placement (migration is #132)
- [x] Natural villages for creatures mod (`creatures/villages.lua`: well, houses, farms, huts, gravel paths, desert/taiga looks, villager markers). Checked: generation in the real mapgen. Not checked with a joined player: markers turning into villagers
- [x] Docs (`docs/guides/structures.md`) + example (`examples/structures_basics`) + tests

### B6. Data-driven mapgen (#135)  [x] reworked to follow the game's and engine's existing mapgen  (before B5)
Goal: biomes and terrain are not hardcoded; players define what biomes are, their climate and where they appear.
- [x] Craft & Ruin: `terrain.register_biome/unregister_biome/register_field/list_biomes` - biome choice is registered data (priority, `when` ranges or function, decor, surface, bed); built-ins registered the same way; output identical to before (0 diffs over 95k columns)
- [x] Engine simple mapgen (Luanti-style): `engine.register_biome` gains `parameters` (any extra axes) + `tags`; `engine.register_climate`, `engine.get_climate`
- [x] C++ `noise.*` for all mods (source/NoiseLua.h) kept; separate lualib/mapgen.lua removed (wrong shape)
- [x] Docs (`docs/guides/mapgen.md`) + example (`examples/biome_basics`) + tests (`tests/terrain_biomes_test.lua`)
- [x] Craft & Ruin generator is a pipeline of registered stages; all of its content lives in `default_biomes.lua` (biomes, surfaces, sea beds, patches, colours, hooks); trees are JSON (tree_types, incl. jungle_bush); `terrain.register_stage/shaper/bed/patch`, `terrain.volcanoes`, `set_base_height`; chunk output verified identical (`tests/terrain_chunks_test.lua`, 582 chunks)
- [x] Engine simple mapgen: biomes can plant JSON trees (`trees`, `tree_chance`)
- [x] `terrain.configure{}`: sea level, climate/continent/erosion scale, climate spread, river width, volcano chance/cell, border dither; `terrain.register_ore`; simple-mapgen trees verified in a real server run
- [x] Sea level separate from land height: `land_level`, `ocean_depth`, `land_height`, `mountain_height`; Craft & Ruin's altitude rules and `structures` measured from `terrain.SEA` (test: `tests/terrain_sea_test.lua`; checked with height sampling only, not yet a screenshot run)
- [x] Border blending (`border_blend`, `border_width`) and ore/river shapes (vein, scatter, sheet, river) — Lua-tested; visual check in a client still to do

### B5. Presentation (#130)  [x]
Found already built: `particles.spawn/add_spawner/register_ambient` (client), animated block/item textures (world, hotbar, inventory, hand), `sound.play` + per-block sound sets. Added what was missing:
- [x] Particle types as data (`particles.register`, JSON) + `particles.emit/add_emitter` so a server mod shows particles to the players near a place (lualib/particles_ext.lua, lualib/fxnet.lua; data-only messages, checked and clamped by the receiver)
- [x] Sound event registry (`sounds.register`, JSON): variants, pitch range, volume group, subtitles, `sounds.play` from a server (lualib/sounds.lua)
- [x] Animated textures: frame order + per-frame time (`animation = { frames = { 0, 1, { 2, 0.4 } } }`; engine loader, compiles; the GL upload path was not run here)
- [x] Status effects can carry a particle; Craft & Ruin registers its particle types (core_blocks:flame, smoke, heart, happy, note, spark)
- [x] Docs (`docs/guides/presentation.md`), example (`examples/fx_basics`), tests (`tests/fx_test.lua`, 32 checks)
- [ ] Later: Craft & Ruin's own effects (torch smoke, lava pops) only run where game mods run: move them to the server side (#132); block/entity events -> sound events; interpolated frames

---

## Milestone C - Compatibility, migration, docs

### C1. Luanti compatibility (#131)  [x] import aid only, frozen at part 1 (see Design direction)
- [x] Audit of Luanti API vs ours (written list of gaps): `docs/guides/luanti_compat.md`
- [x] `mods/luanti_compat` (moved out of `lualib/` and the base mod; optional; `luanti.install()` gives `core` / `minetest`): register_node / craftitem / tool / item / alias / craft, ABM / LBM, chat commands, globalstep, after, on_join / leave / chat / dignode / placenode, node timers + meta, a player object, vector, serialize, PseudoRandom (43 tests; a Luanti-style mod loaded on a real server)
- (not planned now) entity / mapgen / inventory / formspec mappings: only if someone needs to import a specific Luanti mod
- [ ] Converter output targets the compat layer (#108 test run; the converter is not in this workspace)

### C2. Migration (#132)  [~] slices 1-5 done
- [x] Slice 1: every old-style hook that has an event moved to `events.on` in 17 content mods (update, block placed / broken, dig, right click, pick block, hotbar full, hoe, scythe, harvest, player click, game mode, chat command, mod / server messages, shared changed, before-edit, before-pick-up). Checked on a real server with a before / after probe: same results, plus one bug fixed (breaking the bottom of a tall plant left the top half: another mod's hook replaced the plants one)
- [x] `events.lua`: `return false` cancels only in `veto` / `chat` events; in the others it means "not mine" (like the old hooks)
- [x] (was: "not events yet") done in slice 5, see below
- [x] Slice 2: every Craft & Ruin recipe (survival, snow, beds, doors, farming, creatures) now has a stable id (`survival:planks_oak`, `beds:bed_red_from_reed`, `creatures:cooked_fish_from_raw_salmon`...), so it can be removed or changed with `recipes.remove / override`. Before, the late-registered ones (beds, doors) had anonymous `_runtime_:` ids. Checked on a real server: the set of recipes (shape, output, station) is identical before and after; remove, restore, override and match checked by id
- [x] Bug fixed on the way: `recipes.override(id, { output = "bread 2" })`, `count`, `station`, `cooktime`, `burntime` and a new `pattern` were stored as written and the recipe vanished from lookups; they are now read the same way `register` reads them (tests added)
- [x] Docs: `docs/guides/recipes.md` rewritten for modders (ids, every field, JSON, cookbook, the list of all Craft & Ruin recipe ids, moving old code over, troubleshooting); example `examples/recipes_basics` uses ids and overrides
- [ ] Not changed: `survival.register_craft` stays as a thin alias (old mods keep working); it already forwarded to `recipes`, so there was nothing else to move
- [x] Slice 3: leaf decay drops, sheep shearing and popped plants now go through loot tables (`leafdecay:decay/<leaves>`, `creatures:shear/<colour>`, `block:<plant>`) that any mod can change with `loot.add_entry / remove_item / set`; leaf decay asks the tags `#leaves` / `#log` instead of looking for words in block names; `#logs` is now a real tag. Checked on a real server (probe in `tests/probes/loot_migration`): same drop rates as before (5% sapling, 2% sticks over 20000 rolls), same tag members as the old name rule
- [x] Bug fixed on the way: `loot.set("someone:table", ...)` from a mod that loads before the table's owner made the owner's `loot.register` fail (it broke `sheep.lua` in my test); the change is now kept on top and the table is made when loading ends if nobody registers it (test added)
- [x] `games/craft_and_ruin/mods/core_blocks/block_props.lua` (never loaded: dead hardness/tool/group tables) deleted at your request. (!) Still open: `mods/base/recipes.lua` is a second copy of `lualib/recipes.lua` (kept identical)
- [x] Slice 4: torch, lava and lit-furnace effects now reach players who joined a server: new library `ambient_fx` (`lualib/ambient_fx.lua`, `ambient_fx.register/override/disable`) runs on the server, finds the blocks around each player and starts a per-player particle emitter (removed when the block goes, the player walks off or leaves). Door sounds go through `sounds.play`; the water splash is a sound event (`sounds:water_splash`) the server plays for joined players. The server got `engine.list_blocks` and `engine.find_blocks` (shared `source/BlockSearch.h`, one search for game and server). Checked on a real server with a pretend player (`tests/probes/ambient_fx`: 6 emitters started, 2 removed on breaking a torch, all removed on leaving) and `tests/ambient_fx_test.lua`. Not checked: a real joined client drawing the particles/hearing the sounds (no GL/audio here); leaves-falling and dripping water stay local-only; no lava-pop/crackle sound files exist
- [x] Slice 5: the remaining hooks are events: `server_action` (handled), `chat_complete` (new mode `collect`: `e:add("word")` / `e:add({...})` or return a list; old `on_chat_complete` hooks are still collected), `render_hud` (every frame, `e.W`, `e.H`), `creative_opened`, `creative_closed`. Converted: HUD library, survival, ultimine, beds, game_showcase, animsync (`render_hud`), survival (`server_action`), chat + weather (`chat_complete`), inventory (`creative_*`). Old global hooks keep working (called first). Test: `tests/events_test.lua`; docs: `docs/guides/events.md`.
- (!) Found: `on_world_loaded`, `on_world_save`, `on_engine_init`, `on_frame_render`, `on_mouse_click` are NEVER called by the engine (grep over source/api/server finds no call). The functions that defined them (creatures/villagers.lua, inventory/init.lua) did nothing and were removed (villages already save themselves when they change). So there are no events for them; if you want real "world loaded / saved" events that is new engine work.
- (!) Found, not fixed: jungle chunks log `trees.build: no tree called craft_and_ruin:jungle_bush` in the world generator threads (seen with the old and the current client build). `tree_types` registers it without error (checked with a pcall probe), and `tests/terrain_chunks_test.lua` passes, so it is something about the generator threads; the threads hide mod load errors, which makes it hard to see. Bushes are skipped, nothing else breaks
- [x] Waving water, leaves and plants (vertex shader, Settings > **Shaders** > "Waving Water, Leaves & Plants", on by default, works at every Shaders level; the old "Lighting" setting and section are now called "Shaders"). Every wave is a function of the world position and the clock only, so chunk borders and the two halves of a tall plant move together (no cracks, no z-fighting); water only sinks, plants stay rooted; lighting, shadows and fog use the true position. Blocks pick their motion by name/pattern (water, lily pad, leaves, plantlike blocks, `_top` halves) or with the new block property `waving = "none" | "water" | "leaves" | "plant"`. Checked in the real client: leaves move (9% of the pixels differ between two moments, 0.07% with waving off); not checked: how it looks on a real GPU, and plant/water motion in isolation. Docs: `docs/guides/presentation.md`
- (!) `mods/ultimine` (global) and Craft & Ruin's own `ultimine` both answer `/ultimine`; before, the game's weaker one hid the global one; now the global one answers first. Decide which to keep

### C3. Docs and tooling (#133)  [ ]
- [ ] Per-module guide pages (`docs/guides/`)
- [ ] Runnable examples (`examples/`)
- [ ] Reference generated from source comments
- [ ] `new-mod` template + short "your first mod" guide
- [x] MODDING.html: Part 4 "The native API" (N0-N15: one chapter per guide), cookbook C29-C31, "Newer way" pointers in six older chapters, sidebar, part cards and search entries; built by `docs/tools/build_modding.py` (safe to re-run). The older chapters were not regenerated: the original generator is not in this workspace, so Part 3's function index does not list the new libraries (search does)
- [ ] Creatures mod documented
- [ ] Mod browser / dependency UI (later)

---

## Older open items (kept here so they are not lost)
- [ ] #68 animated textures (counted in B5)
- [ ] #108 converter test on minetest_game mods (counted in C1)
- [ ] Extra fancy-graphics settings (clouds, particles, leaves)
- [ ] "Low-end PC" request (message was cut off: needs clarifying)
- [ ] MODDING.html polish
- [ ] Creatures mod: dedicated server test, MSVC build check

## Found along the way (to fix, not yet done)
- [x] FIXED: dedicated server errors in lang.lua / tree_types / advancements. Cause: the server answers every unknown `engine.*` call with a do-nothing function, so `engine.read_mod_file` existed but returned nothing. The server now installs the real reader before that fallback; lang.lua also tolerates the empty block list. Server start is clean.
- Lesson for later modules: base libraries must not test "does engine.x exist" on a server (it always does); use `rawget(engine, "x")` or check the result.
- `source/ServerMain.cpp` is a stale copy (it also carries an unused `engine.clock` I added by mistake; the real one is in `server/`); the real server file is `server/ServerMain.cpp` (CMake builds that one). Worth deleting the stale file once you confirm.
- The Lua sandbox hides line numbers (`debug`), so registry "source" is the mod folder, not file:line.
- ModOrder and ModInfo both print "depends on X, which isn't installed" (duplicate line, harmless).

## Known limits right now (honest list)
- Riding works in singleplayer/host only
- Spawn eggs singleplayer/host only
- No natural villages, no villager trading
- Creatures mod not covered by the docs yet
- Never built with MSVC from this Linux box (cross-compile check only)

## Decisions waiting for you
1. (decided for now, tell me to change) Reference power mod is an optional example (`examples/power_mod/`), not shipped in games.
2. (decided) Update order follows Luanti's server step: global steps, ABMs/random ticks, block timers + scheduled ticks + neighbour updates, then mobs. Neighbours are told W,E,D,U,N,S, FIFO. Only difference: global mods load before game mods.

## Change log (newest first)

- **Loot + effects on servers.** Marker chests fill within 8 chunks of a player (per-ABM `radius`); `/loot` browser + JEI loot cards; `particle_effects.*` now go through `particles.emit` (work on a dedicated server; before, they were missing there); falling leaves and ceiling drips reach joined players (`ambient_fx` `needs_air_below` / `when`). Docs: block ids go to 65535 (the book still said 255).
- API gaps closed: `model_by_meta` (one block, many models), vertical `facing_all` (metas 4/5 tip model and box), `engine.set_meta`, `engine.update_around(x,y,z,2)`, `set_block(..., { emit = true })`, projectile hits use the mob's hitbox, piston `push_limit`. Still open: neighbour-aware models, animated piston moves. Verified: unit tests, dedicated-server stress run, one client screenshot (model_by_meta and facing_all)
- the modding book grew by 9 chapters: N21 start here, N22 old vs native, N23 concepts, N24 a complete mod (`examples/amber_mod`), N25 patterns and performance, N26 troubleshooting, N27 models by meta, N28 generated library reference (33 libraries), N29 glossary
- the engine's own clock: global `clock` (`lualib/clock.lua`): real + game time, stopwatch, after/every (cancelable), cooldowns; guide `docs/guides/clock.md`, `tests/clock_test.lua`, stress test `updates.clock_library` (passes on a dedicated server, 24 ticks in 1.2 s)
- Luanti layer taken out of the engine: `lualib/luanti.lua` is now the optional mod `mods/luanti_compat` (not required by base, not loaded unless a world enables it); `luanti` global gone from base; its 43 tests moved with it
- circuits (redstone-like mod) + stress pack: 42/43 tests pass on a dedicated server, 1 skipped; `engine.clock` added to the dedicated server; 8 engine gaps and the real-run findings in `docs/CIRCUITS_FINDINGS.md`
- #135 mapgen reworked the way the game and engine already do it: Craft & Ruin's biome choice is now registered data (terrain.register_biome/register_field, 0 diffs vs the old code over 95k columns); engine.register_biome gained parameters/tags + engine.register_climate/get_climate; the separate lualib/mapgen.lua was removed; C++ noise.* kept
- #129 structures + biomes done (lualib/structures.lua, biomes.lua; creatures villages; terrain_gen calls structures.generate and declares biomes; /locate)
- #128 item data + effects done (lualib/effects.lua, itemdata.lua; PhysicsMul in PlayerMovement, set_player_physics, protocol 14; guide, example, tests)
- update order switched to Luanti-style (globalsteps, ABMs, timers/ticks/neighbours, then mobs)
- #127 entity upgrades (partly): entity_ext/projectiles/breeding/riding libs, per-mob scale+tilt (protocol 13), guide, example, tests
- #126 block updates done (source/BlockUpdates.h, World::onBlockChanged hook, /ticks, guide, power example)
- #125 event bus done (lualib/events.lua; 26 built-in events bridging the old hooks; guide with Luanti table, example, tests)
- #124 loot tables done (lualib/loot.lua; hooks in main.cpp survivalDig and EntityLua.h kill; guide, example, tests)
- #123 recipes done (lualib/recipes.lua; survival/furnaces/crafts are adapters)
- #122 tags done (on top of groups; guide, example, tests)
- #121 override layers done (patches, layers, wrap/disable/explain, final, world packs, data overrides)
- #120 registry done (lualib/registry.lua, ModInfoLua.h, ModOrder.h version ranges, guide, example, tests)
- roadmap created

### Extra: Physics bodies (requested after #130)  [x]
- [x] `entities.move_box` (engine: EntityManager::moveBox, swept per axis, all collision shapes, fluids) + `lualib/physics.lua` (`physics.move`, `physics.body.*`: gravity, drag, friction, bounce, buoyancy, step height, sleeping, entity follow)
- [x] Docs `docs/guides/physics.md`, example `examples/physics_basics`, tests `tests/physics_test.lua` (22 checks) and a real-server probe (a body falls onto a placed block and rests on top)
- [x] Body-to-body collision (`collide`, `mass`, `on_collide`; spatial grid, impulse + separation through the blocks, sleeping bodies are walls until hit), rotation (`yaw/pitch/roll`, `spin`, `align = "velocity"`, `rolling`, pushed to the entity), saved bodies (`physics.body.register/spawn`, JSON in world storage, autosave, restore, unknown types kept) - 57 checks in `tests/physics_test.lua`
- [x] The server does have the player's look direction: `engine.get_player_info(name).look` (unit vector) and `engine.player_input(name)`; the old "random direction" note was out of date (the example already uses it)
- [ ] Not done: tumbling boxes (rotation is visual only), friction between bodies

### Ranged: throwing, bows and fishing  [x]
- [x] Engine: `engine.register_item_release(item, fn(info))` (right-click let go, or the hold broken: other slot, a screen, chat, pause; `info.held`, `info.cancelled`) and `engine.get_item_hold()` (seconds held, for a draw bar). Next to `register_item_use`, client-side
- [x] `mods/base/ranged.lua` (global `ranged`): `register_projectile` (physics body + visual entity, sticks in blocks and is saved, pick-up, trail/hit particles and sounds, hit callbacks), `register_throwable`, `register_ammo`, `register_bow` (draw time, power, spread, critical), `register_rod` (bobber floats, bite, reel, loot.fish, mobs on the hook, line breaks), `shoot`, `shoot_from_player`; the world takes the player's real eye/look from `engine.get_player_info` and rate-limits acts
- [x] Craft & Ruin mod `ranged_weapons`: snowball throwing, `bow` + `arrow`, `fishing_rod`, `string`, `flint`, models, textures, sounds, particles, recipes
- [x] Physics additions that came with it: `body:freeze()/unfreeze()` (pinned bodies), `body:set_saved()`
- [x] Docs `docs/guides/ranged.md`, example `examples/ranged_basics`, tests `tests/ranged_test.lua` (48 checks), a dedicated-server probe (arrow, mob hit, stick, fishing bite)
- [ ] Not done: ammo outside the hotbar (no inventory API), bow durability/enchantments, a real client run of the draw bar and the release handler (only unit-tested and run on a server with a pretend player), crossbow/trident/ender-pearl style items

### Circuits (redstone-like mod) and the stress pack  [x]
- [x] `mods/circuits`: a separate mod, not part of the game. Wire (16 levels), lever, button, torch (delay + burn-out), lamp, repeater (delay 1-4), observer, piston and sticky piston. Rules in `core.lua` with no engine calls, 51 unit checks on a fake world; bound to the engine by `init.lua`. Real dedicated server: wire 15/13/11, lamp, repeater delay, torch inversion, pistons (push 12, refuse 13, sticky pull) all checked.
- [x] `mods/stress_pack`: one modpack, 12 mods, 43 tests against the running engine (registry, tags, recipes, loot, events, block updates, entities, physics, ranged, effects, item data, structures, biomes, Luanti layer, circuits). Dedicated server run: **42 passed, 0 failed, 1 skipped** (projectile test needs a player: mobs freeze with none near). `/stress`, or `stress:autorun=1` in world storage.
- [x] Engine: `engine.clock()` (monotonic seconds) in the game and in the dedicated server; the sandbox has no `os`.
- [x] Docs: `docs/guides/circuits.md`, `docs/guides/stress_pack.md`, `docs/CIRCUITS_FINDINGS.md` (8 engine gaps + what the real run found).
- [ ] Not verified: Windows; the observer, piston facing and all visuals in the real client; two parallel wire rows side by side did not light their lamps (cause unknown); contraptions that rely on Java's exact update order.
- [ ] Gaps found, not fixed: a block's picture cannot depend on its meta (16 wire blocks), no per-neighbour models, no vertical facing, no wall attachment on placement, instant unaware piston moves, projectile hits measured to the mob's feet, `block_placed` not fired for mods' own `set_block`.

### Start-up: no game loaded at launch  [x]
- [x] The first session of a launch loads only the base mod (the menus). The game and the other mods load when a world is opened (the existing reload), so start-up no longer grows with the games installed. `load_game_at_start = true` in settings.txt restores the old behaviour.
- [x] Trees: `trees.place_in_chunk` says once (instead of one error per tree) when the generator has no such tree; with an old binary that is the hint to rebuild.
- [ ] Not done: the Mods screen / Settings > Controls list a game's mods and keybinds only after a world has been opened once in the launch.

- Thornling redesign (concept art): 4 variants (Forest/Ruins/Blossom/Withered), drops (Thorn, Vine Fiber, Leaf Cluster, Ancient Sap), bow attack, hurt/death animations. Generator: games/craft_and_ruin/mods/creatures/tools/thornling.py. Known gaps: eyes do not truly glow (no emissive entity textures yet); no ruins structures yet, so Ruins variant spawns on stonebricks only.

- Bow draw animation: block/item options `draw_images = { "a.png", "b.png", ... }` and `draw_time` swap the picture by how long right-click has been held (hand, hotbar). Used by the Craft & Ruin bow (bow_pull_0..2.png). Verified in a real Linux client; not checked on Windows/OpenBSD. Not yet shown in the inventory screen, dropped items or other players' third-person hand.

- The Rift dimension (Craft & Ruin mod `rift`): Riftstone family, Ancient Keystone, Rift Core + crystals, Runed Pedestal, 7x7 portal waking with a Rift Core, floating-island dimension with waterfalls/ruins/aurora sky, 3 natural ruined portal structures, /rift. Guide: docs/guides/rift.md. Todo: Activating state, animated portal, Monumental variation, Rift mobs.

- Rift: animated portal (engine `animation = { frame_time }` strips), Activating state, ruined castles on big islands, cloud sea + long waterfalls, brighter violet sky, eclipse moon. Engine: `sky.set_moon_size(scale)` / `get_moon_size()`. Note: animated block textures already existed in the engine, so #68 is done for blocks.
- Rift portal particles (both faces, burst on waking) and chance-based mob travel through the portal (`RIFT.mob_chance`, `mob_reroll`, `mob_block`). Verified in a Linux singleplayer client; server `particles.emit` path, joined servers, Windows/OpenBSD unverified.
- Rift: flowing animated waterfalls, mist + spray at their feet, billowing brighter cloud sea, loot chests in castles (`rift:chest`, tables `rift:chests/*`), glowing riftstone on island undersides. Verified in a Linux singleplayer client. Not done: swimming in waterfalls, a real chest screen (Craft & Ruin has none), mist/spray on dedicated-server clients.
- skycolors mod (sky/sun/shade/fog by biome and dimension, fading), `sky.clear_fog_color()`; Rift: seamless portal pictures, varied island sizes and biomes, relic ruins, fog banks and separate clouds, spawn beacon, foam and bubbles at waterfalls. Verified in a Linux singleplayer client; only some biomes were seen on screen; desert tint is subtle; dedicated servers, Windows and OpenBSD unverified.
- Copperflow: a part (lamp...) placed next to an already powered wire now looks at its surroundings once when placed (it stayed dark until the wire changed). Checked in the real client: a conduit run carries exactly 30 blocks (also across chunk borders and round a U bend), a lamp beside the 30th piece lights. A dust piece anywhere in a conduit run cuts the rest down to dust range (15).
- Copperflow: Note Block (rising-edge note, right-click tuning 0-24, instrument from the block below, six synthesised instruments) and its own creative tab. Rules tests 109/109; checked in a real client that it follows power and tunes; the sound itself could not be heard here (no audio device).

- Copperflow: Conduit Booster (one-way, one-tick refresher: restores a dust/conduit line to full strength; fixes "a conduit halfway along dust does not extend it"). Tests 112/112. Not yet seen in a real client.

- Sky API: `sky.set_palette` / `clear_palette` / `set_nebula` / `set_vortex` (parameters only, no Rift code in the engine; the fog follows the palette), skycolors looks take `sky = {...}`; Rift sky rebuilt to the concept art (purple gradient, teal horizon haze, nebula, vortex). Verified in a Linux client. Todo: textured sky layers (sprites) and several vortices/nebulae at once, so mods can paint their own; big islands, four biomes, structures per docs plan.
- Rift pass 2: textured sky layers (`sky.set_layer`/`remove_layer`/`clear_layers`/`get_layers`, engine + skycolors `sky.layers`), five-layer island system (giant to tiny) with bridges; Rift-only materials (moss, soil, Void Timber, glow-leaves, roots, posts), cloud sea off by default (abyss instead), wider capped waterfalls, longer stalactites, darker fog. Verified in a Linux client (castle, giant, bridge, aerial scenes); textured layers only exercised with a test picture; dedicated servers, Windows and OpenBSD unverified. Not tuned: chunk-generation speed, far-island silhouette brightness in fog.
- Dimension loading screen (engine: LOADING state on a local dimension trip, `get_loading_info().travel/dimension/from_dimension`; `loading.register_dimension`, a Rift look), bones + bone meal (animal drops, Rift chests, craft). Verified in a Linux singleplayer client (loading screen, bone ids); the screen is not shown to players joined to a server, and nothing uses bone meal on crops yet. Not built: Rift-only portable items (Rift Shard, Void Silk, Voidsteel, lantern, compass, Anchor Pearl), regional biomes from the design sheets.
- Rift access from the overworld: Rift Crystal Ore (rare, y 2-30), crafts for Riftstone and the Ancient Keystone; Copperflow parts in the Rift's castle/tower chests. Verified in a Linux client: the ore generates (about 1200 blocks in a 129x129x33 area at count 3; reduced to 1 afterwards, not re-measured); the crafts and the chest loot were not tried in the crafting screen or by opening a chest.
- Hollow Abyss: rare underground overworld biome (lava lake, rope bridge, waterfalls, crystal veins/clusters, stalactites, sunken bastion with loot) now the source of Rift Crystals; plain crystal ore patches removed. Verified in a Linux client by screenshots of one cavern (bridge, bastion, floor): it generates and the shapes are right; dark, the waterfalls are barely visible, and the bridge posts' torches were not seen lit. Not tested: how often it is found, caves/rivers breaking into it, saving and reloading, dedicated servers.
- Hollow Abyss pass 2: brighter (lanterns, lava-lit crystal variants, glowing mushrooms/moss), plus molten forge, crystal geode, lava fall, steam vents, giant mushrooms. Verified by screenshots of one cavern in a Linux client (bridge, forge, geode, bastion, lava fall, waterfall). Not done: the lava-crusted burrower mob; lava spreading from the lava fall and forge pool over time was not watched; steam vents have no particles yet.
- Portals: a frame with water inside (built at a shore or pond, or flooded) now counts as open, so lighting it replaces the water with the portal; lava and other blocks still stop it. Cause of the "water in the portal" report: the frame's inside was water, which the old check refused (only air/fire), so it never lit. Verified in a Linux client: a water-filled frame lights and shows the portal; whether that was the exact situation in the report is inferred from the screenshot.
- Portal "water" bug (real cause): the engine draws a see-through block whose metadata bit 0 is set as waterlogged, and the portal used metadata 1 for frames along z, so every z-axis portal drew water (x-axis ones, like the Rift's arrival portal, were fine). Portal axis metadata is now 0 x / 4 z / 2 flat (1 from old worlds still reads as z; relight an old portal to fix its look). Verified in a Linux client with a z-axis frame lit in the overworld (no water). The earlier "water inside the frame lights" change stays. Rule for mods: never use an odd metadata value on a transparent block unless you mean waterlogged.
- Rift beacon beam: the beam, waterfalls, foam and mist are now `selectable = false` (the crosshair passes through, nothing to break or outline, same mechanism water uses); beam texture redrawn as a bright core with a soft violet halo. Not verified in a client: my screenshot attempt failed (the spot did not load), so the look of the new texture and the crosshair pass-through are untested; the engine's selectable flag itself is unchanged and used by water. The beam is still a full-width block column, not the thinner model of a Minecraft beacon.
- Beacon beam readability: the first redraw was too faint; the texture is now brighter and more opaque (violet body at least alpha 150, white-hot core). Not verified in a client. Known limit: leaves or any solid block between you and the beam still hide it (the beam is an ordinary see-through block, not drawn through other geometry); the spawn island itself has no trees.
- Beacon beam redesigned after a side-by-side with Minecraft's: a thin (3/16) bright centred column (model + `rift_beam_thin.png`, light 15) instead of a full-width translucent block; no longer animated. Verified in a Linux client: it renders as a thin crisp violet line on a glowrock block. Not done: a glowing orb/ring at the base, drawing it through leaves or fog (needs an engine change), and the old animated `rift_beam.png` is unused now.
- Portal "awakening" bug: the Rift's wake-up step (`finish_waking`) still wrote the old metadata 1 for frames along z, which the engine draws as waterlogged, so the water came back right after lighting. Now 4. Verified in a Linux client: a z-axis frame lit through `begin_waking` ends as the animated violet portal on dry ground. Portals already awake in old worlds keep their old metadata until relit.
- Blacksmith stage 1 (`mods/blacksmith`, docs/guides/blacksmith.md): Craft & Ruin had ores but no ingots, furnace or tools. Added iron/gold/copper ingots, coal and diamond items (ore drops), a furnace (right-click feeding, plus the library's screen where one exists), the Anvil, and wooden/stone/iron/golden/diamond pickaxe, axe, shovel, sword (+ iron/golden/diamond hoes) with 5 tool tiers; iron and better are anvil-only through a new `station = "anvil"` screen in survival (`survival.register_workbench(block, "anvil")`), and `blacksmith.add_material{}` for other mods. Verified: plain-Lua test (20 tools, stations, tables, pictures) and a real Linux client (items exist, recipes only at the right station, harvest levels, smelting, blocks draw). Not verified: hand-clicking the furnace/anvil, tool wear in play, servers, Windows, OpenBSD. Not built yet: repair/combine, strengthening, enchanting (stages 2-4), armour, a container screen for the furnace in this tree (none exists here).

- Fences, fence gates (4 woods), cobble/stone-brick walls, iron bars (mod `fences`, guide docs/guides/fences.md). Engine: `collision_height` block property (fences you can't jump). Todo: verify the jump block and gate click in play; taller wall posts under stacked walls; more woods/stones (acacia, mossy, rift timber); glass panes could reuse `register_bars`.
- Rift: sky pirate ships (`RIFT.ship_chance`), waterfalls down to the void (`RIFT.fall_floor`), aurora/sky/weather restored on leaving (aurora `night_only` leak, moon phase, stars, weather suppressed in the Rift), mapgen fix for fractional island tops. Todo: more explorable things (jellyfish, docks, sky-bridges), floating-water report not reproduced.
- [x] Rift water (own fluid, violet-teal) and waterfalls that thin out into streaks and mist on the way to the void. Verified in the Linux client by screenshot; swimming/flow and bucket use not tested; Windows/OpenBSD unverified.
- [x] Copperflow: disguised parts keep their skin when they switch state (lamp on/off etc). Checked in the real client for lamp_off -> lamp_on; pushing a disguised part with an actuator still loses the skin.
- [x] Forgecraft stage 1 (`mods/forgecraft`, docs/guides/forgecraft.md): our own Tinkers'-style parts-based tools. 10 materials with head/handle/binding stats, 4 tool types, a forged tool per type and head material whose stats come from its parts (kept in the stack via two hidden enchantments; new `hidden = true` flag in the tools API + tooltip), `/forge` for operators, pictures, plain-Lua test and a real Linux client check. Anvil-made iron/golden/diamond tools are now weaker than forged ones. Not built: the smeltery (stage 2), part items/builder/tool station (3), modifiers/traits (4), migrating the old iron tools (5). Not checked: saves, drops, servers, Windows, OpenBSD.
- [x] Forgecraft stage 2 (#165, `mods/forgecraft/smeltery*.lua`, docs/guides/smeltery.md): a Tinkers'-style smeltery. Seared bricks/glass/tank/drain/faucet/casting table/basin and a controller; a hollow seared box (up to 9 wide, 12 high, open top) that reports what is wrong with coordinates; lava in a seared tank as fuel; one slot per inside block, each item heats to its melting point and melts (ores give 2 ingots); liquids kept in mB; bronze, steel and riftsteel alloy by themselves; drain + faucet pour into an ingot cast on a table or a block basin; tin ore, tin/bronze/steel/riftsteel ingots and metal blocks. Rules are plain Lua with `tests/smeltery_test.lua`; real Linux client probe `tests/probes/smeltery`. Also fixed `containers.swap` (it called `set_block_meta` without the block name, so facing was lost). Not checked: mouse clicks in the screen, buckets, hand placement, collapse, saves, servers, Windows, OpenBSD.
- [x] Forgecraft stage 3 (#166, `mods/forgecraft/parts*.lua`, `part_builder.lua`, `tool_station.lua`, `forge_ui.lua`; docs/guides/forgecraft.md): 60 part items (6 kinds x 10 materials) with pictures, a part builder for wood/stone/bone/diamond, 6 part casts so the smeltery's casting table makes metal parts (a head 288 mB, others 144), a tool station screen that builds forged tools from three parts with a live stats preview. The two screens share a Tinkers'-style panel library. Rules are plain Lua with `tests/forgecraft_parts_test.lua`; real Linux client probe `tests/probes/forgecraft_parts` (built parts, cast an iron head and a gold ingot, built a tool). Not checked: mouse clicks in the screens, crafting the new recipes in the grid, servers, saves, Windows, OpenBSD. Stages 4 (modifiers/traits) and 5 (move anvil iron tools onto the smeltery) remain.
- [x] Sky left over after quitting to the menu from the Rift (stars, moon, aurora, tint, light, clouds): engine.quit_to_menu now resets the sky and weather state; the Rift mod restores its sky once on world open. Reproduced and checked in the Linux client. Not reproduced: any fault in a plain Rift -> overworld portal trip in singleplayer (sky identical before/after).
- [x] Dark oak, mangrove, cherry and balsa woods (docs/guides/woods.md): logs, planks, leaves, saplings, slabs, stairs, signs, fences, trees (dark forest / swamp / flower forest + meadow / jungle). Checked in the Linux client: all four trees grow and the blocks render with their textures. Not checked: natural generation in a fresh world, sapling growth by ticking, drops from leaves, Windows/OpenBSD/server. Todo: 2x2 sapling rule, mangrove roots, cherry petals, acacia planks/sapling.
- [x] Registration: `engine.register_block(name, def)` (one table, any order; `texture`/`color`/`overlay` plus every other setting) and `engine.register_item(name, def)`; the old positional form still works (docs/guides/registering.md). New `placeable` setting. Fixed: fences/walls/gates could not be placed (a flat `inventory_image` meant "item") and now show their 3D model as the inventory icon; iron bars stay flat but placeable. Checked in the Linux client (new/old forms, error message, placeable flags, hotbar icons) and the server code compiles; actual right-click placement of a fence and a dedicated-server run not exercised. Todo: move the existing mods to the table form (#132), 3D icons for plain `inventory_image` blocks if wanted.
- [x] Logs rotated wrongly at random: placing now always writes the block's own meta (the cell kept the rotation of a dug lying log). Compiles; not exercised with a real right-click placement (no way to inject one here). Windows/OpenBSD/server unverified.
- [x] Glass, glass panes and **Connected Glass** (`mods/core_blocks/glass.lua`, `fences` `register_pane`, engine `connected_texture`; docs/guides/glass.md): glass uses the frame texture, smelts from sand, panes join glass/panes/solid blocks. Settings > Video > Connected Glass (off by default; player-only; saved as `connected_glass` in settings.txt) makes glass cubes draw 16 pictures per face by which in-plane neighbours are glass, so the frame vanishes between joined blocks. Verified in the Linux client by screenshots (wall + hollow cube with the setting off and on, panes placed). Not checked: top/bottom/side face orientation of the joins (only the face looking at the camera was compared), panes keep their per-block frame (connection applies to cubes only), the Settings screen row clicked by hand, saves, servers, Windows, OpenBSD. Todo: tinted/stained glass, pane texture without the frame, joins to other glass types.
- [x] Smeltery fuel: lava buckets could not be put into a seared tank (the bucket's own right-click ran first and poured the lava beside the tank). `buckets.pass_through(block)` now lets the click reach a block that handles buckets itself; the seared tanks use it (forgecraft lists buckets as an optional dependency so it loads after). Syntax-checked only: not clicked in a real client.
- [x] Aether Jelly-Drifter (#167, `mods/rift/jelly.lua`, docs/guides/jelly_drifter.md) from the user's concept sheet: a pulsing hover mob with a ribbed see-through bell, glowing core, 8 articulated tentacles and orbiting satellites; Juvenile (1 block, shy, grows up), Mature (3x4, retaliates), Elder (5x6); drops Aether Gel, Rift Shard, Vessel Filament (string); spawn eggs; natural spawns in the Rift only. Model/animations/pictures are made by `rift/tools/jelly.py`. Verified in the Linux client: all three sizes spawn, render at the right scale, hover and animate (screenshots). Not verified: natural spawning inside the Rift itself, the sting/chase/flee/grow-up/death behaviour in play, drops, eggs by right-click, servers, Windows, OpenBSD. Not like the concept: the bell is a cage (entities cannot blend alpha), the core is only partly visible, the crystal tentacle tips are plain pale boxes, and the bell is boxy (no rounded dome). Gel and Shard have no recipes yet.
- [x] Rift portal opening is now a thin glass-like sheet (2/16 thick, centred in the cell) instead of a full cube: new engine block pattern `pattern = "sheet"` (ChunkMesh.cpp `emitSheet`; meta bit 4 = along z; both faces drawn, blended, animated strip works). Used by `rift:portal` and `rift:portal_charging`. Verified in the Linux client with two hand-built frames (along x and along z): the sheet sits in the middle of the frame and animates. Not verified: a portal lit through the real Rift Core flow, walking through it, the charging state, the outline box for the z orientation (the selection box is fixed along x), servers, Windows, OpenBSD. Note: model blocks cannot animate their picture (models use plain 2D textures), which is why this is its own pattern.
- [x] Rift waterfalls folded into the water code, fewer particles (frame rate): the mapgen now places falls as `rift:flowing_water` with the falling bit (no `rift:waterfall`/`rift:foam` blocks, no mist veil at the foot; the old blocks stay registered for saved worlds). Ambient effects: the per-block mist/waterfall/foam/bubble particles are replaced by one sparse spray on the end of a fall within 24 blocks. Verified in the Linux client: travelled to the Rift, 945 falling-water cells found in a 180x180 area and shown as columns (screenshot). Not measured: actual FPS change (no GPU here), whether fluid ticks ever disturb a fall when you break/add blocks next to it, the spray itself, cavern falls in play, servers, Windows, OpenBSD. Falls look more solid/teal than the old animated curtain.
- [x] Glass pane redone Minecraft-style (`fences` `register_pane`): thin 2px sheet, big faces show a slice of the glass picture, the thin top/bottom/arm ends use a solid rim (`cw_glass_pane_edge.png`) instead of the see-through middle of the glass. Verified by screenshot (row of panes and an L). Connected Glass still applies to cubes only.
- [x] Glass pane standing on the ground drew a flat full-width sheet: a pane "joins" the solid block below/above it and the engine tips the arm model up/down. `register_pane` now gives up/down a tiny stub (`connect_models`). Verified from above in the Linux client: a lone pane is a 2x2 post. Not re-checked with the pane under a ceiling or between stacked panes; the same up/down tipping may affect fences/walls/bars (not looked at).
- [ ] Next batch (asked for): saddles, armor stands, paintings, flower pots, minecarts (+rails), boats, backpacks. Staged; none started beyond the survey (saddle slot exists in the entity API, nothing else exists yet).
- [x] Glass pane post: its four 2px-wide faces showed a squeezed frame column (looked like a solid light bar); they now use a patch from the clear middle of the glass picture. Checked by screenshot only that three panes in a row draw as clear glass with thin frames. Not confirmed this matches what the user saw (their screenshots were from their own game).
- [x] Rift water cost: the falls were up to 10 blocks wide and 400 long (8068 flowing-water blocks within 90 blocks of the portal). Now full width for 6 blocks, then a 1-2 block stream (1527 blocks, -81%); cavern falls thinner too. Checked: block counts are stable over 2 minutes (the fluid simulation is not spreading or growing). Not measured: frame rate (no GPU here), so whether it reaches your target is unknown; the liquid shader/wave cost per water face was not profiled.
- [x] Texture/model corruption after a mod reload (e.g. Village Homes -> The Rift -> Village Homes on the same run): the model-block cache (beds, panes, fences, rails...) was keyed by block id and kept across reloads, but ids restart and the textures are deleted, so blocks drew another block's model or a dead texture (log: GL_INVALID_OPERATION in AnimatedModel::draw, ModelItem GL error bed_orange). The cache is now global and cleared in resetForReload (EngineCore.h `g_BlockModelCache`). Compiled on Linux only; the reload sequence itself was not reproduced here, and Windows is unchecked. Other caches that may hold stale ids were not audited.

- [x] Furnishings mod (batch 1 of the "next batch"): flower pots (13 flowers, plant/take back), saddle + riding on horses and pigs (creatures now use the riding library; a horse needs a saddle), armor stand entity (turn, 4 poses, pick up), gunpowder (craft + Rift chests). Guide: docs/guides/furnishings.md. Seen working in a Linux client; the interactions are listed in the guide with what is NOT done (armor not shown on stands, no saddled look, no use-up of items on dedicated servers).
- [x] Feeding animals (breeding) now uses up the food item: the creatures mod sets breeding.consume (the library default did nothing). Also used for saddles.

- [x] Transport mod: boats (6 woods, float and steer), rails (join neighbours: lines, corners, T), booster rail, minecart that follows the track and turns corners. Guide: docs/guides/transport.md. Cart run, corner, booster and a floating boat checked in a Linux client; no slopes, no powered/detector rails yet.
- [x] Paintings (in furnishings): 11 pictures in four sizes, hung on wall sides, right-click to change, punch to take down.
- [ ] Backpacks: NOT started. Craft & Ruin has no storage screen at all (no chest screen; the survival inventory has an empty "backpack" slot but nothing fills it). Needs a container screen first (chests too).

- Fixes: rails and flower pots could not be placed (a block with `inventory_image` counts as an item unless `placeable = true`; both now set it). Boats floated too deep (hitbox height 0.6 made the engine sink the hull; now 0.3). Glass pane arms redrawn with explicit UVs (visual check against Minecraft still pending).
- Boats: hull and seat use the game's own plank textures; two paddles that stroke while you steer (`boat.animation.json`: idle / paddle); the rider sits (new `pose = "chair"` option of `riding.apply`, uses `player_anim.sit`, local player only). Hitbox lowered so the hull floats.
- Minecart and boats: set `knockback = false` (the engine pushes "pushable" bodies away from the player, which slid a ridden cart off its rails and made boats jitter); cart rider now sits.
- Boats steer like Minecraft's: A/D turn the boat, W drives along its heading, speed eases in/out, camera stays free (`riding.apply` option `turn_rate`, `accel`, `decel`). The rider rows (new player pose `sit_paddle`, `player_anim.sit("paddle", true)`) while driving.
- Boats now have real oars (rowlocks, grips at the rider's hands, blades) that stroke in time with the rider's arms (`sit_oars` / `sit_paddle` poses); minecart rider sits with knees up inside the cart (`sit_cart` pose, no legs sticking out).
- Riding: leaving the game or quitting to the title while riding releases the rider (no more frozen player seated on the rail); a vehicle pose with no vehicle is dropped.
- Glass pane arms rebuilt like Minecraft's: one box per arm, the glass picture's left half on one face and the flipped half on the other so the frame bar sits at the block edge, clear 2px post, rims top and bottom.
- Scaffolding block + `climbing` library (mods/scaffolding): climb/stack/stand on top; docs/guides/scaffolding.md. Tested climbing, sliding and standing on the deck in a Linux client. Not done: collapse without support; climbing for joined players on a dedicated server.
- Village homes (mods/creatures/homes.lua + homes/*.json): six designs (Starter Cottage, Family Duplex, Timber Lodge, Coastal Stilt-House, Cavern Dwelling, Rift Crystal Sanctum) as hand-editable JSON layers with palette, materials per biome, real stairs/doors/panes/beds that turn with the house; builders pick by biome, water, stone, population; visible construction (foundation, walls, scaffolding up then down, roof, furniture). docs/guides/villager_homes.md. Tested in a Linux client. Not done: community buildings, village growth AI, ruins.
- Glass pane / iron bars z-fighting: models stop 0.02 short of neighbours (no coplanar faces), arms lose the end faces that sat on the post/neighbour, the up/down "speck" models are empty, bars use the same picture-slice UVs as the pane (no squeezed texture) and no longer tip into a flat sheet on the ground. Checked in a Linux screenshot for the pane (underwater test spot); bars not seen clearly.
- Villager looks (creatures/tools/villagers2.py): articulated models (shoulder/elbow, hip/knee), hair/braid/beard/glasses, per-job outfits and tools for farmer, builder, lumberjack (forager), guard, elder, plus new blacksmith, cleric, apprentice youth and toddler; life stages toddler -> youth -> adult trade. docs/guides/villager_looks.md. Previewed offline and in a Linux client; blacksmith/cleric are not yet assigned by the village AI.
- Glass pane: the glint of the glass picture is drawn on one long face only (the other face and the post use cw_glass_pane_clear.png, the picture without its glint), so the two glints 2px apart no longer read as a doubled, glitching shape. Not verified in a render this time.
- Pane and iron bars: joints close (sides run the full block and arms start at the block edge, no hairline gap between neighbours); the top/bottom rims are thin plates 0.02 inside the block so nothing shares a plane with the block above or below. Not verified in a render.

- Glass pane (round 5): the pane's flat faces were almost fully transparent (only the 1px frame showed, reading as grey ribbons). `cw_glass_pane_clear.png` now has a faint blue translucent interior, like Minecraft's panes. Frame, rim plates and iron bars unchanged.

- Glass pane (round 6): the centre post's side faces are now fully transparent (`cw_pane_none.png`), so a pane joined to neighbours no longer shows a pole in the middle of the sheet. A lone pane shows only its rims.
- Torch (Craft & Ruin): `core_blocks/torch.lua` - standing torch block (model, light 14 warm, coal-over-stick recipe x4, creative tab). Flame/smoke from `particles.lua`; the engine lights the area while it is held (`sky.set_held_light`). Wall-mounted torches not done yet.

- Magic (Craft & Ruin, `mods/magic`): 20 status effects (night vision, strength, weakness, resistance, fire resistance, water breathing, invisibility, glowing, hunger, saturation, blindness, nausea, levitation, mining fatigue, wither, absorption, luck, bad luck, instant health/damage) with real hooks into damage, attack, digging and mob sight; 8 enchantments; 12 potions; `/effect`, `/effects`, `/enchant`. `effects.alias` added to the library. Open: enchanting table/anvil/brewing stand, armour/bow enchants, invisible player model, client-side screen effects on dedicated servers. See docs/guides/magic.md.

- The Verdigris Reef (Craft & Ruin, `mods/reef`) stage 1: new blocks (verdigris masonry, star coral + 4 colours, barnacle stone, pearl geode, air-vent sponge, waterlogged oak, abyssal kelp, diving bell), items (pearl dust, fiber, rope, canvas, copper air tank), deep-ocean generation stage (spires, kelp forests, sponge beds, barnacle outcrops; Observatory, Viaduct, Coral Shrine, Dock & Crane with salvage chests), diving (sponge/bell/tank air refill; `survival.set_air` added). Stage 2 written: see the next entry. See docs/guides/reef.md.

- Glass panes like Minecraft (round 7): new engine block property `connect_center_models` (centre model per joined-sides mask; BlockDefs.cpp / Types.h / EngineCore.h). Panes now draw a post that omits the faces an arm covers, so no pole inside the sheet; a lone pane keeps its four faces. Needs the rebuilt engine.

- Biome Finder (Craft & Ruin, `mods/biomefinder`): `/biome` (where you are, climate numbers), `/biomes`, `/findbiome <name> [tp]` (spiral search over `get_biome`, spread across frames; reports coordinates, distance and compass direction), HUD biome line + arrow to the target (`/biomehud on|off`). Lua API `biomefinder.find/find_now/resolve/names/register_name`. Tested with a stubbed world (tests/biomefinder_test.lua); not run in-game yet. See docs/guides/biomefinder.md.

- Reef stage 2 (`mods/reef`): Abyssal Tide-Glider, Deep Jelly-Drifter, Sunken Reef Guardian (models/animations from `tools/fauna.py`, brains in `fauna.lua`; guardians placed once per landmark, remembered in world storage), Reef Skiff + Driftwood Raft (transport boats, recoloured hull), enchanting at the diving bell with pearl dust (`enchanting.lua`), luminous gel, spawn eggs. `creatures.swimmer` is now exported. Open: landmarks as editable JSON templates; new boat hull shapes; guardian tuning; visuals unverified underwater.
- The Prism Chasm (Craft & Ruin, `mods/prism`) stage 1: Dimension II (`prism:chasm`) with five biomes, terraces/rivers/waterfalls, floating islands, umbral cavern, ~35 blocks + textures, horizontal Light-Weaving Portal (sunken sun-well, Focus Lens) incl. rare ruined overworld wells. Open: stage 2 structures (Solar-Forge Kiln, Aqueduct, Observatory, Canopy Altar), stage 3 fauna + Solaris Sentinel, stage 4 Runic Infusion/Lectern + Rift Core synthesis. Unverified on Windows/dedicated server. See docs/guides/prism.md.
- Sunken Prism Vault (`mods/prism/vault.lua`, `beams.lua`): overworld dungeon with surface ruin, stair, Refraction Atrium, bouncing visible light rays (Sun Lens, Bronze Mirrors, Prism Splitter, Sun Seal, Vault Gates), Vault Watcher boss, loot, Portal Chamber with a finished sun-well; craftable mirrors/splitter/lens. Open: Ancient Runic Blueprint has no use yet, boss fight and natural generation unverified in a fresh world, portal does not yet require sky access, ray re-evaluation only on click. Portal now matches the guide picture (pedestal in the pool, 1x2 mirror pylons, glass inlay, sky/sun-shaft rule via portals `keep` + `can_light`); pylons are not angled inward. Engine: see-through model blocks drawn after terrain glass/water, far to near.
- Biome Compass (`biomefinder:compass`): hold it for a dial of every nearby biome (direction + distance dots), a list with arrows, right-click to pick one to follow. Boats carry two people (`riding` option `seats`). Unverified: Windows, multiplayer (two people in one boat is covered by a unit test only, not played with two real clients).
- View Bobbing: the camera now sways with your steps like Minecraft (the hand already did); Settings > Video > Hand > View Bobbing turns both off. Not yet checked: how it feels on Windows / at low frame rates, and it has no strength slider.
- Glass panes moved from `mods/fences` to `mods/core_blocks/panes.lua` (`glass_panes.register`, `fences.register_pane` kept as an alias; pane textures now in core_blocks). Engine: model blocks that are `transparent` (panes) now draw with alpha blending, no face culling and no depth writes, fixing opaque grey panes, vanishing arm faces and z-fighting. Checked in a software-GL screenshot run only; not on Windows.
- Panes (round 6): arm faces show half of cw_glass.png (frame + glint) on one side and a glint-free copy (`cw_glass_pane_plain.png`) on the other; the bottom rim plate is gone (seen from above it showed as a ledge once culling was off); lighter rim texture. Checked in a software-GL render (pane between two blocks, pane arm at a block); not on Windows.
- Paintings over signs: `furnishings.hang_over_sign(x,y,z)`; right-click a wall sign holding a painting hangs a 2x2 painting in front of it (stands 0.14 off the wall, clear of the board). A plain right-click on that painting clicks the sign behind (sneak changes the picture, punch takes it down). New sign action `/sign toggle x1 y1 z1 x2 y2 z2` opens/closes a box of blocks (64 max): a hidden doorway. `/sign teleport` works the same way. Checked: hanging + toggle open/close run in a Linux client; the click pass-through on a dedicated server and the held-painting right-click were NOT exercised in game (only the functions were called). mods/base/signs.lua now is the full signs library (the clickable-sign code had been sitting unloaded in core_blocks/signs.lua; that stray copy was removed).
- [x] Smeltery visuals (#165 follow-up): the molten metal is now INSIDE the smelting box like Tinkers' Construct. The smeltery places real, non-solid "liquid" blocks (`forgecraft:liquid_<metal>_1..4`, quarter-block heights, glowing, not selectable/walkable) in the empty inside cells, filling from the floor up (one layer = inside width x depth x 576 mB; each layer shows the metal on top of it). They refresh only when the level or top metal changes, are ignored by the structure check, and are removed when the smeltery collapses, the controller is broken, or the liquid is drained. Drawing order: seared glass no longer has `cutout` (that drew it in the opaque pass with no blending, so it looked solid grey and hid the liquid); it blends like normal glass and is drawn after the liquid. Real Linux client check: gold visible through seared glass from outside and from above. Not checked: casting table/basin liquid layer order, large smelteries (performance), saves/servers, Windows, OpenBSD.
- [x] Smeltery pour (#165 follow-up): the faucet now shows the metal falling (faucet and basin swap to "pouring" variants with a molten column; the table needs none) and returns to normal when the pour ends. Also fixed Lua 5.5 errors found in a Windows log: `signs.lua` assigned to a for-loop variable; smeltery tooltips passed fractional numbers to `%d`. Real Linux client check: iron poured into a basin shows the stream. Not checked: Windows, casting table stream look, servers, a faucet beside a smeltery after a save/reload mid-pour.
- [x] Smeltery faucet redesigned to the Tinkers' shape (arm out of the drain, nozzle down, stream from the nozzle); it now turns when placed. Real Linux client check from one angle. Not checked: all four directions, Windows, servers.
- [x] Smeltery faucet rebuilt from the user's own model (faucet.geo.json: base 8x2x8 with two 2x2 rails = open channel); the metal runs along the channel and falls from its end. Real Linux client check (above view). Not checked: all four directions, Windows, servers.
- [x] Prism portal redesign to the concept images: flat swirling pool (engine mesher: sheet meta 2), turquoise Prism-Stone Tile + gilded-glass channel, rays between pylon tops + sunbeam on ignition (portals on_fill hook), open-ended beam models (no centre faces). Real Linux client check of a built well and of the vault chamber lighting. Not checked: natural vault generation, Watcher fight, Windows, servers. The pool's swirl repeats per block (one big swirl across 5x5 is not done).
- [x] Prism light rays: breaking the Focus Lens Pedestal stops the sunbeam; mirrors turn in 22.5-degree steps (8 positions, right-click) with 45-degree diagonal rays (`prism:ray_m4..15`); a lit pedestal links to every other pedestal within 12 blocks (straight or L-shaped rays). Linux client check of the mirror shapes and a diagonal ray; the pedestal links are only unit-tested (beams_test), not yet seen in the game. Open: true 22.5-degree rays, Sun Lens facing 8 ways, pedestal links refresh on the next lens/mirror click after a pedestal is placed.
- [x] Glass panes: one thin sheet per run (no post, no frame bar at every joint, no doubled far face), edge strip closing the ends of a run. Sun Magnifier: surface block that burns a sun-shaft down to a buried sun-well; open-air wells already need no mirrors. Linux client: pane runs look continuous; buried well blocked -> lit after the shaft. Not checked: panes next to walls/solid blocks, tinted panes, Windows/server. Open: the shaft is 1 block wide and hand-aligned.
- [x] mods/prism_demo: /prismdemo open|buried|vault|tp|kit builds an open sun-well, a buried portal room with a Sun Magnifier, or the whole Sunken Prism Vault round the player. Linux client check of the vault + chamber; buried room verified by the light check only.

- [x] Prism: JSON dungeons (`mods/prism/dungeons.lua`, `dungeons/*.json`, `dungeons/index.json`, `tests/dungeons_test.lua`): ops fill/room/set/mark/stair/shaft/surface/well, palettes, per-dungeon cell size/chance/ground range, validation with readable errors, block limit; the Sunken Prism Vault now uses the same placement. Example `prism:moss_crypt`. `/prismdemo dungeon|find|goto <id>`.
- [x] Prism fix: natural vault rooms were never carved (air id 0 was skipped by the chunk stage), now carved; vault chance 0.03, `PRISM.vault.find`. Checked by block scans in a real Linux client (atrium/sanctum/portal chamber hollow, watcher seed placed). Not checked: Vault Watcher fight on a natural vault, walking the whole stair, other chunk-border cases, Windows/server. Moss Crypt verified by block scan only (screenshots missed it).
- [x] Prism Chasm: portal spokes and the tall column over the portal removed (they read as stray bars), terrace/band/geode/aqueduct/fog changes to dimension.lua (terrain_version 2). Underworld below Y 0 is not possible (engine height 0..255).
- [x] Glass panes rebuilt with Minecraft's geometry (`core_blocks/panes.lua`): real 2px-thick arms that stop at the centre (no end faces, no overlap), per-mask centre models that draw only the open post halves, clear middle-of-picture faces (no frame bars at joints). Checked in the Linux client (side views of a run, corner, T and cross; top view of a corner and a lone post). Not checked: tinted panes, panes against walls/iron bars, stacked panes, Windows; the user's own screenshot was not available to compare. Previous version kept in the chat as /tmp/panes_sheet_backup.lua only.
- [x] Scaffolding and fences nearer Minecraft: scaffolding is the plate + four legs (braces removed) with new bamboo lattice/leg/item pictures (`scaffolding/tools/make_assets.py`), climb 4 b/s, fall cap 3 b/s, sneak on the plate sinks in. Fences: rails at y 12..15 and 6..9 (the lower rail was 5..8), pictures cut from the planks where each part sits (no more squeezed grain), arms without end faces, gate and open gate rebuilt to Minecraft's shape, walls use the same mapping. Checked by Linux client screenshots (run, corner, closed/open gate, 4-high tower). Not done: scaffolding stability/collapse by distance, the unstable "bottom" frame, placing onto the top of a tower from the side, gate swing direction/sound, Windows.

- Portals: jumping or hopping out of a portal for under 0.6 s no longer resets the wait; `/portaldebug` logs, twice a second, where you stand against each portal (portal kind seen, time waited, cooldown, game mode) and the outcome of every trip. Use it when a portal "does nothing".

- **Scaffolding, Minecraft-like (done):** no collision box any more, so you walk into the frame from the side; the plate is a floor made by the scaffolding mod (land on it from above, Space jumps, Shift sinks in, fast falls can't skip through). Mobs and items don't stand on it yet.

- **Scaffolding placing + jitter (done):** right-click scaffolding with scaffolding to add on top of the column (top face: out along your look; Sneak: normal); sliding down no longer pushes into the floor (that was the up-and-down jiggle).

- **Scaffolding support (done):** breaking the bottom (or the ground under it) collapses every piece it held, with Minecraft's 7-block sideways limit; pieces drop as items.

- **Loading screen stays alive while mods load (done):** starting a game or switching games runs every mod synchronously; between mod files the engine now pumps window events and redraws the loading screen (bar + "Loading mods: <mod>"), ~20 times a second, so Windows no longer marks the window "Not responding". `g_LoadingStatus` is the extra line. Limit: a single mod file that takes seconds on its own still blocks until it finishes; the quick menu-only start-up doesn't draw. Verified in a Linux software-GL client (screenshot mid-load); not checked on Windows.

- **Scaffolding top + collapse order (done):** climbing out of the top now settles you onto the top plate whatever your stance (before, you had to be exactly right or you slipped back into the frame); a collapse removes pieces one at a time from the bottom up (`climbing.collapse_delay`, 0.12 s; 0 = all at once), each dropping its item. Verified in a Linux client with simulated input (climb to 5.00 and hold it; 4-high tower collapsed bottom to top); not checked with a real keyboard/mouse.
