# Luanti import aid (the optional mod `mods/luanti_compat`)

> **Not part of the engine.** The engine and the base game never load this. Enable the mod `luanti_compat` in the Mods screen of a world that runs a ported mod; it calls `luanti.install()` for you. Leave it off for new mods: use the native API.

Write or run mods in the Luanti (Minetest) spelling. It is a thin layer: every call ends in the APIs BlockSmith mods use directly
(registry, recipes, events, entities, engine functions). There is no second system and nothing to migrate later.

```lua
-- with the mod enabled, `luanti` and these globals exist already; this is what its init.lua does:
luanti = dofile(modPath .. "/luanti.lua")
luanti.install()                    -- also sets the globals core, minetest, vector, PseudoRandom: an old mod runs as it is
```

Test: `tests/luanti_test.lua` (43 checks). Checked on a real server too: a Luanti-style mod with `register_node`, `register_craftitem`,
`register_craft`, `register_chatcommand`, `register_globalstep`, `after`, `register_abm` loaded and ran.
Compare side by side: `luanti_comparison.md`.

## Names

Luanti items are `modname:item`. BlockSmith block and item names have no mod prefix, so the layer drops it:
`default:stone` is `stone`, `mymod:ruby` is `ruby`. `group:wood` and `#tag` stay as they are. This makes a Luanti game's recipes find the blocks
this game already has. The cost: two mods with the same item name under different prefixes clash. Use `core.register_alias` or rename one.
`core.registered_nodes` and `core.registered_items` still use the full Luanti names, as mods read them.

## What works

| Luanti | Becomes | Notes |
|---|---|---|
| `register_node` | `engine.register_block` | `tiles` (1 = all sides, 3 = top / bottom / sides, 6 uses the first 3), `description`, `groups`, `drop` (string or the `{items, rarity}` table), `light_source`, `drawtype` plantlike/torchlike/..., `walkable`, `on_construct / on_destruct / after_destruct / on_rightclick / on_punch / on_timer / on_place / after_place_node / after_dig_node / can_dig / on_blast` |
| `register_craftitem` | an item block | `inventory_image`, `description`, `stack_max`, `on_use` |
| `register_tool` | `tools.register` | type from the groupcaps (cracky pickaxe, choppy axe, crumbly shovel, snappy sword), level, speed, durability, damage. A rough mapping: tune by hand if it matters |
| `register_item`, `register_alias`, `override_item`, `unregister_item` | | |
| `register_craft`, `clear_craft{output=}` | `recipes.register_craft` | shaped, shapeless, cooking, fuel, `group:` |
| `register_abm`, `register_lbm` | `engine.register_abm / register_lbm` | the action gets `pos, node` |
| `register_chatcommand` | `chat.register_command` + the `chat_command` event | `func(name, param)` returning `ok, message`. `privs` is not checked |
| `register_globalstep`, `after` (cancellable), `register_on_joinplayer / leaveplayer / chat_message / dignode / placenode / shutdown / mods_loaded` | events | |
| `get_node(_or_nil)`, `set_node`, `add_node`, `swap_node`, `remove_node`, `dig_node`, `place_node` | `engine.get_block_name / set_block / set_block_meta` | `param2` is the block's metadata number; `param1` is always 0 |
| `get_item_group` | the definition, then `groups.level` | |
| `get_node_timer(pos)` | `engine.start_block_timer` | `start`, `stop`, `is_started`, `get_timeout` (the timeout is not saved) |
| `get_meta(pos)` | `engine.get_block_data / set_block_data` | `get/set_string`, `get/set_int`, `get/set_float`: values are stored as text |
| `add_item`, `add_entity` | `entities.drop_item / spawn` | `staticdata` is passed on as the spawn data |
| `get_player_by_name`, `get_connected_players` | a small player object | `get_player_name`, `is_player`, `get_pos`, `set_pos`, `get_look_dir`, `get_look_horizontal / vertical`, `send_chat_message`; not an inventory, no `set_properties` |
| `chat_send_player`, `chat_send_all`, `check_player_privs` | | privileges are "operator or not" |
| `vector.*`, `PseudoRandom`, `pos_to_string`, `string_to_pos`, `hash_node_position`, `serialize`, `deserialize`, `write_json`, `parse_json`, `get_mod_storage`, `is_yes` | plain Lua | `deserialize` runs with no globals; `PseudoRandom` has the same API but not the same numbers as Luanti |
| `sound_play`, `add_particle` | `sounds.play`, `particles.emit` | only when the sound event exists; a particle needs a texture |

## What is accepted and does nothing

Logged once as a warning and never an error, so an old mod still loads:
`register_on_dieplayer`, `register_on_respawnplayer`, `register_on_punchnode`, `register_on_punchplayer`, `register_on_craft`,
`register_on_player_receive_fields`, `register_on_generated`, `register_decoration`, `register_ore`, `register_biome`, `register_privilege`,
`register_on_newplayer`, `register_on_item_eat`, `register_on_cheat`, `set_timeofday`, `create_detached_inventory`, `show_formspec`,
`add_particlespawner`, hp-change and inventory-action hooks, authentication hooks, mod channels, `override_chatcommand`, `unregister_chatcommand`.
Several of these have a BlockSmith equivalent that is not wired yet (mapgen: `terrain.register_biome`, `register_ore`, structures; particles: `particles.add_emitter`;
UI: `ui` / `ui_kit` instead of formspecs). They are listed in the audit below.

## Audit: Luanti `core.*` against BlockSmith

| Area | Status |
|---|---|
| Registration of nodes, items, tools, crafts, aliases, overrides | done (above) |
| Entities (`register_entity`: `initial_properties`, `on_activate`, `get_staticdata`, `on_step`, `on_punch`, `on_rightclick`) | **gap**: BlockSmith has `entities.register` with a different shape (see `luanti_comparison.md`). A mapping is the next step |
| Object methods (`ObjRef`: `set_properties`, `get_inventory`, `set_hp`, `punch`, `add_velocity`...) | **gap**: only the player subset above; entities use their own `self:set_scale`, `set_velocity`... |
| Inventories (`get_inventory`, detached inventories, `InvRef`, `ItemStack`) | **gap**: BlockSmith containers and hotbar are not InvRefs |
| Formspecs (`show_formspec`, `on_player_receive_fields`) | **gap by design**: BlockSmith uses `ui` / `ui_kit`; no formspec parser |
| Privileges (`register_privilege`, `check_player_privs`, `/grant`) | **partial**: operator or not |
| Mapgen (`register_biome`, `register_ore`, `register_decoration`, `register_on_generated`, mapgen aliases, VoxelManip) | **gap**: the data-driven terrain pipeline exists (`docs/guides/mapgen.md`); a `register_biome / ore / decoration` mapping is a next step. No VoxelManip |
| Liquids (`liquidtype`, `liquid_*`) | **gap**: BlockSmith fluids use `engine.register_fluid` |
| Node boxes, mesh nodes, `paramtype2` (facedir, wallmounted, color) | **gap**: BlockSmith has its own shapes (slabs, stairs, parts, inline models) and rotation |
| Sounds (`sound_play`, node `sounds`) | **partial**: `sound_play` maps to sound events; `default.node_sound_*` tables are not provided |
| Particles (`add_particle`, `add_particlespawner`) | **partial**: `add_particle` maps; spawners do not |
| HUD (`hud_add`, `hud_change`) | **gap**: BlockSmith has `hud.*` with its own types |
| Time and weather (`get_timeofday`, `set_timeofday`) | **gap** |
| Settings (`core.settings`) | **gap**: a stub that returns the default |
| Mod channels, `core.request_http_api`, `core.get_modpath` | **gap**: `get_modpath` returns nil (mods load their own files with `require`) |
| `core.get_translator`, `core.translate` | **gap** |

## Limits worth knowing
- Server side: these calls run where the game rules run (a server, hosting, singleplayer). A joined player's game does not run them.
- A mod that uses a "gap" above loads, but that part does not work. The warning lists what was ignored.
- Nothing here reads a Luanti mod's `depends.txt` or `mod.conf`: BlockSmith's `mod.conf` is used.
