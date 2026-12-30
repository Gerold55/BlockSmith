# Engine reference (every call)

This chapter is written by `docs/tools/gen_engine_reference.py` from the engine's source, so the names and
argument types are the real ones. `[name: type]` may be left out. Entity methods are called on an entity
(`self:walk(2)`). A call with no notes does what its name says; the chapters before this one show them in use.

| Table | Calls |
|---|---|
| `engine` | 335 |
| `entity` | 57 |
| `entities` | 37 |
| `world` | 11 |
| `ui` | 17 |
| `menu` | 5 |
| `chat` | 2 |
| `hotbar` | 26 |
| `sound` | 14 |
| `particles` | 6 |
| `sky` | 61 |
| `clouds` | 18 |
| `fog` | 11 |
| `underwater` | 8 |
| `lights` | 10 |
| `camera` | 29 |
| `client` | 20 |


## `engine`

#### `engine.accept_legacy_server([remember: boolean])`

```text
engine.accept_legacy_server([remember]) -> true. The player agreed to join an older server WITHOUT encryption
(what they send, a password token and chat included, can be read on the network). remember: don't ask again for this address.
```

*Defined in `EngineLua.cpp`.*

#### `engine.accept_server_identity([shown: string])`

```text
engine.accept_server_identity(fingerprint) -> true, or false + why. The fingerprint is
the one the player was shown and checked: the key is pinned only if the server being
asked about still has exactly that identity (a server that answers with another key
between the dialog and the click is refused, and the dialog shows the new fingerprint).
```

*Defined in `EngineLua.cpp`.*

#### `engine.accept_server_mods([remember: boolean])`

```text
engine.accept_server_mods([remember]) -> true. The player said yes to running the mods the server
sent (remember: don't ask again while the server's mods are exactly these).
```

*Defined in `EngineLua.cpp`.*

#### `engine.add_block_rule(d: table)`

```text
engine.add_block_rule{ id = "mygame:crystals", words = { "crystal", "gem" }, priority = 10,
                       hardness = 4, tool = "pick", needs_tool = true, light = 9, light_color = { 0.6, 0.4, 1 } }  -> id
```

*Defined in `BlockRulesLua.h`.*

#### `engine.add_model(model: value, x: number, y: number, z: number, [yaw: number], [scale: number])`

```text
engine.add_model(model, x, y, z [, yaw [, scale]]) -> id   (x,y,z = feet position, yaw in degrees)
---- Models in the world (mobs, decorations,...) ----
```

*Defined in `EngineLua.cpp`.*

#### `engine.add_player_velocity(x: number, y: number, z: number)`

```text
engine.add_player_velocity(vx, vy, vz): a push (knockback) to this game's own player - a joined player's
game may push them too (they move themselves).
```

*Defined in `EngineLua.cpp`.*

#### `engine.advanced_tooltips()`

*Defined in `EngineLua.cpp`.*

#### `engine.allow_firewall()`

```text
engine.allow_firewall() -> asks Windows again to let this game accept connections
  (for a "Fix: friends can't join" button). Returns ok, status: true, "allowed" (always,
  off Windows) / false, "failed" / false, "pending" (Windows is still applying it; the
  game records the result itself when it finishes - asking again meanwhile starts nothing)
```

*Defined in `EngineLua.cpp`.*

#### `engine.back_to_title()`

*Defined in `EngineLua.cpp`.*

#### `engine.call_block_callback(cb: string, x: integer, y: integer, z: integer, block: string,...)`

```text
engine.call_block_callback(callback, x, y, z, block [,...]) -> what the block's callback returned (nil if it has none):
runs on_blast, on_timer... of a block's definition (BlockCallbacks.h) for mods that fire them themselves
```

*Defined in `EngineLua.cpp`.*

#### `engine.can_place_multiblock(name: string, x: integer, y: integer, z: integer, facing: integer)`

```text
engine.can_place_multiblock(name, x, y, z, facing) -> true | false, reason
```

*Defined in `MultiblockLua.h`.*

#### `engine.can_waterlog(x: integer, y: integer, z: integer)`

*Defined in `BlockStateLua.h`.*

#### `engine.cancel_join()`

*Defined in `EngineLua.cpp`.*

#### `engine.cancel_tick(x: integer, y: integer, z: integer)`

*Defined in `BlockUpdates.h`.*

#### `engine.clear_all_block_frames()`

*Defined in `BlockFrames.h`.*

#### `engine.clear_block_frames(block: string)`

```text
engine.clear_block_frames("mod:belt")      engine.clear_all_block_frames()
```

*Defined in `BlockFrames.h`.*

#### `engine.clear_block_rules()`

```text
engine.clear_block_rules()                     no guessing at all: only what a block says itself counts
```

*Defined in `BlockRulesLua.h`.*

#### `engine.clear_block_spin(x: integer, y: integer, z: integer)`

```text
engine.clear_block_spin(x, y, z)       engine.clear_block_spins()
```

*Defined in `BlockSpin.h`.*

#### `engine.clear_block_spins()`

*Defined in `BlockSpin.h`.*

#### `engine.clear_ghost(key: string)`

```text
engine.clear_ghost(key)   engine.clear_ghosts()   engine.has_ghost(key)
```

*Defined in `EngineLua.cpp`.*

#### `engine.clear_ghosts()`

*Defined in `EngineLua.cpp`.*

#### `engine.clear_outline(key: string)`

```text
engine.clear_outline(key) / engine.clear_outlines()
```

*Defined in `EngineLua.cpp`.*

#### `engine.clear_outlines()`

*Defined in `EngineLua.cpp`.*

#### `engine.clock()`

```text
engine.clock(): seconds since the program started, from a monotonic clock. Mods have no `os` (the sandbox), so this is how
they time their own work (profiling, stress tests). It reveals nothing about the real date or time.
```

*Defined in `EngineLua.cpp`.*

#### `engine.close_settings()`

*Defined in `EngineLua.cpp`.*

#### `engine.create_server_profile(displayName: string)`

```text
engine.create_server_profile(displayName) -> folder name, or nil + error
```

*Defined in `EngineLua.cpp`.*

#### `engine.create_world(name: string, [seed: string], [options: table])`

```text
engine.create_world(name, seedText [, options]) -> folder name actually used, or nil + error
  options = { game_mode = "survival",... }: saved with the world, read by mods as
  engine.get_storage("world:game_mode")
```

*Defined in `EngineLua.cpp`.*

#### `engine.damage_player(name: string, amount: number, [reason: string])`

```text
engine.damage_player(name, amount [, reason]) -> true if it was passed on: the player's game applies it
(the survival mod: armour, invulnerability, death screen). push_player(name, vx, vy, vz): knockback.
```

*Defined in `ServerLuaApi.h`.*

#### `engine.decline_legacy_server()`

```text
engine.decline_legacy_server(): they don't want that: stop connecting
```

*Defined in `EngineLua.cpp`.*

#### `engine.decline_server_mods()`

```text
engine.decline_server_mods(): the player doesn't want them: leave the server
```

*Defined in `EngineLua.cpp`.*

#### `engine.decompress(bytes: string)`

```text
engine.decompress(bytes) -> the bytes unpacked (gzip, zlib or raw deflate; 8 MB at most), or nil, why
```

*Defined in `WorldFiles.h`.*

#### `engine.delete_server_profile(profile: string)`

```text
engine.delete_server_profile(name) -> true, or false + error (its world in saves/ is kept)
```

*Defined in `EngineLua.cpp`.*

#### `engine.delete_world(name: string)`

```text
engine.delete_world(name) -> true, or false + error message
```

*Defined in `EngineLua.cpp`.*

#### `engine.draw_text(text: string, x: number, y: number)`

*Defined in `EngineLua.cpp`.*

#### `engine.drop_item(item: string, [count: integer], [x: number], [y: number], [z: number], [vx: number], [vy: number], [vz: number], [delay: number])`

```text
engine.drop_item(item, count [, x, y, z [, vx, vy, vz [, pickup_delay]]]) -> true if dropped
  Into the world as an item to pick up. Without a position: thrown from your eyes the way
  you look, as Q does (pickup delay 2 s). Works joined to a server too (it makes it).
```

*Defined in `EngineLua.cpp`.*

#### `engine.edit_block_text(x: integer, y: integer, z: integer, side: string, lines: value)`

```text
engine.edit_block_text(x, y, z, side, lines) -> true if sent   ("front" / "back"; a player's
    own edit, checked like any player's: a block that holds text, not waxed, can_edit_text)
```

*Defined in `BlockTextLua.h`.*

#### `engine.enable_auto_jump([on: boolean])`

```text
engine.enable_auto_jump(default_on): offers the player the Auto-Jump setting (a game can also say
auto_jump = on | off in its game.conf, which the main menu knows before any mod is loaded)
```

*Defined in `EngineLua.cpp`.*

#### `engine.explain_block(name: string, [pattern: string])`

```text
engine.explain_block(name [, pattern])         -> { hardness, tool, needs_tool, light, light_color, light_absorb, tint, waving }
```

*Defined in `BlockRulesLua.h`.*

#### `engine.facing_from_yaw(yaw: number)`

```text
engine.facing_from_yaw(yaw) -> 0..3
```

*Defined in `MultiblockLua.h`.*

#### `engine.find_texture(name: string)`

```text
engine.find_texture(name) -> full path, or nil if no such picture (looks in the game's
  textures, the calling mod's folder and every loaded mod's folder)
```

*Defined in `EngineLua.cpp`.*

#### `engine.game_mode_allows(mode: string, what: string, [block: string])`

```text
engine.game_mode_allows(mode, "break" | "place" | "interact" |..., block)  -> bool   (what a given mode may do)
```

*Defined in `GameModesLua.h`.*

#### `engine.game_mode_can(what: string, [block: string])`

```text
engine.game_mode_can("fly")                            shorthand for the local player's mode
```

*Defined in `GameModesLua.h`.*

#### `engine.get_accessory(slot: string)`

```text
engine.get_accessory("hat") -> "mymod:top_hat" or nil          engine.list_accessories() -> { names }
```

*Defined in `Accessories.h`.*

#### `engine.get_active_world()`

*Defined in `EngineLua.cpp`.*

#### `engine.get_animation(name: string)`

```text
engine.get_animation(block) -> { frames, frame_time, cycle } of a block's animated picture, or nil when it has none
```

*Defined in `EngineLua.cpp`.*

#### `engine.get_animation_time()`

```text
engine.get_animation_time() -> seconds on the clock every animated picture follows (the same clock for all of them)
  tool_type, tool_speed, solid, item } or nil
```

*Defined in `EngineLua.cpp`.*

#### `engine.get_armor_status()`

```text
engine.get_armor_status() -> { models = true/false, worn = { head = "..." }, version = n }: for finding out why nothing shows
```

*Defined in `Equipment.h`.*

#### `engine.get_audio_devices()`

```text
Sound devices, for the Settings screen: engine.get_audio_devices() -> { outputs = { names }, default_output = name,
inputs = { names }, voice_output = the name voice chat plays through ("" = the game's own) }
```

*Defined in `EngineLua.cpp`.*

#### `engine.get_block_data(x: integer, y: integer, z: integer)`

```text
engine.get_block_data(x, y, z) -> nil, or
    { values = { key = "text",... },
      lists  = { name = { { item = "iron", count = 3, meta = "..." }, { item = "", count = 0 },... },... } }
    (an empty slot is item = "" and count = 0)
```

*Defined in `BlockDataLua.h`.*

#### `engine.get_block_def(name: string)`

```text
engine.get_block_def(name) -> { name, hardness (by hand, s), tool, needs_tool, drops,
  tool_type, tool_speed, solid, item } or nil
```

*Defined in `EngineLua.cpp`.*

#### `engine.get_block_description(name: string)`

*Defined in `EngineLua.cpp`.*

#### `engine.get_block_frames(block: string)`

```text
engine.get_block_frames("mod:belt") -> fps, count | nil
```

*Defined in `BlockFrames.h`.*

#### `engine.get_block_id(name: string)`

*Defined in `EngineCore.h`.*

#### `engine.get_block_name(...)`

*Defined in `EngineCore.h`.*

#### `engine.get_block_skin(x: integer, y: integer, z: integer)`

```text
engine.get_block_skin(x, y, z) -> block name or nil
```

*Defined in `BlockTextLua.h`.*

#### `engine.get_block_spin(x: integer, y: integer, z: integer)`

```text
engine.get_block_spin(x, y, z) -> ax, ay, az, rate, offset | nil
```

*Defined in `BlockSpin.h`.*

#### `engine.get_block_state(x: integer, y: integer, z: integer)`

```text
engine.get_block_state(x, y, z) -> table or nil (air / unloaded):
  { block = "oak_stairs",
    facing = "north"|"east"|"south"|"west"                (stairs)
    upside_down = bool                                     (stairs)
    shape = "straight"|"inner_left"|"inner_right"|"outer_left"|"outer_right"   (stairs: the
            shape it has now), shape_auto = bool (true: worked out from the stairs around it)
    axis = "x"|"y"|"z"                                     (rotation = "axis": logs)
    facing =..., mirror = true                            (mirrors: the way the glass faces)
    half = "bottom"|"top"|"double"                         (slabs)
    waterlogged = bool, can_waterlog = bool }
```

*Defined in `BlockStateLua.h`.*

#### `engine.get_block_text(x: integer, y: integer, z: integer)`

```text
engine.get_block_text(x, y, z) -> { front = { lines = {...}, color = "#rrggbb", glowing = bool },
                                     back = {... }, waxed = bool } or nil
```

*Defined in `BlockTextLua.h`.*

#### `engine.get_camera_mode()`

```text
engine.get_camera_mode() -> "first", "back" or "front"; engine.set_camera_mode(mode) (F5 cycles them)
```

*Defined in `EngineLua.cpp`.*

#### `engine.get_client_mods_folder()`

```text
engine.get_client_mods_folder() -> the full path of the clientmods folder in use
```

*Defined in `EngineLua.cpp`.*

#### `engine.get_client_settings()`

```text
engine.get_client_settings() and changes them with engine.set_client_setting(key, value).
Settings that client mods added: engine.get_client_settings() / engine.set_client_setting(id, value)
```

*Defined in `EngineLua.cpp`.*

#### `engine.get_connection_status()`

```text
engine.get_connection_status() -> { state, address, error, trust_pending, fingerprint }
```

*Defined in `EngineLua.cpp`.*

#### `engine.get_date()`

```text
engine.get_date() -> { year, month = 1..12, day = 1..31, hour = 0..23 }: this computer's local date
```

*Defined in `EngineLua.cpp`.*

#### `engine.get_dig_progress()`

```text
engine.get_dig_progress() -> progress (0..1), x, y, z - or nil when not digging
```

*Defined in `EngineLua.cpp`.*

#### `engine.get_fluid(x: integer, y: integer, z: integer)`

```text
engine.get_fluid(x, y, z)  -> nil, or { name, block, level, source, falling }
```

*Defined in `Fluids.cpp`.*

#### `engine.get_game_info()`

```text
engine.get_game_info() -> { selected, loaded, title, can_play }
```

*Defined in `EngineLua.cpp`.*

#### `engine.get_game_mode()`

```text
engine.get_game_mode() / engine.set_game_mode(name)    the local player's own mode (client only; see GameModesLua in EngineLua.cpp)
```

*Defined in `GameModesLua.h`.*

#### `engine.get_game_mode_def(name: string)`

```text
engine.get_game_mode_def(name) -> { name, title, ["break"] = bool, place, interact, attack, pickup, drop, fly, noclip,
                                    invulnerable, invisible, creative, flagged_break, flagged_place, spectate, builtin } | nil
```

*Defined in `GameModesLua.h`.*

#### `engine.get_graphics_presets()`

```text
engine.get_graphics_presets() -> { { name = "Fast", values = { render_distance = 6,... }, matches = true },... }
The presets of Settings > Video. `matches` is true when every setting is at the preset's
value now (a setting this graphics card can't take counts as matching when it is at its limit).
```

*Defined in `EngineLua.cpp`.*

#### `engine.get_icon_turn()`

*Defined in `EngineLua.cpp`.*

#### `engine.get_item_hold()`

```text
engine.get_item_hold() -> seconds the right button has been held on an item that has a release handler (0 = not holding)
```

*Defined in `EngineLua.cpp`.*

#### `engine.get_keybinds()`

```text
engine.get_keybinds() -> { { action, label, key, key_name, default_key },... } in display order
```

*Defined in `EngineLua.cpp`.*

#### `engine.get_lan_games()`

```text
engine.get_lan_games() -> { { address, host, motd, players, max_players },... }
```

*Defined in `EngineLua.cpp`.*

#### `engine.get_last_address()`

```text
engine.get_last_address() / engine.set_last_address(text): what was last typed into a connect box (settings.txt)
```

*Defined in `EngineLua.cpp`.*

#### `engine.get_light(x: integer, y: integer, z: integer)`

```text
engine.get_light(x, y, z) -> sun, red, green, blue (0..15 each): the light at a block
```

*Defined in `EngineLua.cpp`.*

#### `engine.get_light_level(x: integer, y: integer, z: integer)`

```text
engine.get_light_level(x, y, z) -> 0..15: how bright it is there right now (the brightest
of block light and sunlight, sunlight lower at night) - for mob spawning, plant growth...
```

*Defined in `EngineLua.cpp`.*

#### `engine.get_loading_info()`

```text
engine.get_loading_info() -> the numbers and names the loading screen (loading.lua) shows:
  { progress 0..1, elapsed, world, game, multiplayer, address, spawn_placed, spawn_waiting, reloading, backdrop, chunks_done, chunks_total, radius,
    travel (true while crossing into another dimension), dimension, from_dimension }
```

*Defined in `EngineLua.cpp`.*

#### `engine.get_look(key: string)`

```text
engine.get_look(key) / engine.set_look(key, name or nil): what the player picked on the Skins screen (settings.txt, every world)
```

*Defined in `EngineLua.cpp`.*

#### `engine.get_metadata(x: integer, y: integer, z: integer)`

```text
engine.get_metadata(x, y, z) -> 0..255 (water: flow level in the low 3 bits, 8 = falling)
```

*Defined in `EngineLua.cpp`.*

#### `engine.get_mod_keybinds()`

```text
engine.get_mod_keybinds() -> { { action = "mod:<mod>/<id>", mod, mod_title, id, label, key, key_name, default_key },... }
The controls client mods registered (client.register_keybind), for the Controls screen:
```

*Defined in `EngineLua.cpp`.*

#### `engine.get_network_info()`

```text
engine.get_network_info() -> { hosting, joined, port, players, address, fingerprint }
```

*Defined in `EngineLua.cpp`.*

#### `engine.get_online_players()`

*Defined in `ServerLuaApi.h`.*

#### `engine.get_pack_files(file: string)`

```text
engine.get_pack_files(path) -> the text of `path` ("lang/fr_fr.json") in every pack in use that has it, the one that
  wins last (so applying them in order gives the right answer). Looked for in the pack and its assets/<name>/ folders.
```

*Defined in `EngineLua.cpp`.*

#### `engine.get_pack_generation()`

```text
engine.get_pack_generation() -> a number that changes whenever the packs in use change
```

*Defined in `EngineLua.cpp`.*

#### `engine.get_player_dimension(name: string)`

```text
engine.get_player_dimension(name) -> "overworld" | "mod:name", or nil if they aren't online
```

*Defined in `ServerLuaApi.h`.*

#### `engine.get_player_info(name: string)`

*Defined in `ServerLuaApi.h`.*

#### `engine.get_player_list()`

```text
engine.get_player_list() -> { title = "...", players = { { name, ping, host, you },... } }
  ping is in ms (-1 = not known yet). Used by player_list.lua (hold Tab).
```

*Defined in `EngineLua.cpp`.*

#### `engine.get_player_look()`

*Defined in `EngineLua.cpp`.*

#### `engine.get_player_mode(name: string)`

*Defined in `ServerLuaApi.h`.*

#### `engine.get_player_name()`

*Defined in `EngineLua.cpp`.*

#### `engine.get_player_params()`

```text
engine.get_player_params() -> table of the values in force
```

*Defined in `ServerLuaApi.h`.*

#### `engine.get_player_position()`

```text
engine.get_player_position() -> x, y, z (feet) of this game's player
```

*Defined in `EngineLua.cpp`.*

#### `engine.get_player_state()`

```text
engine.get_player_state() -> { x, y, z, vx, vy, vz, yaw, pitch, on_ground, moving,
  sprinting, sneaking, jumping, feet_fluid, head_fluid }   (fluid names or nil)
```

*Defined in `EngineLua.cpp`.*

#### `engine.get_server_game_mode()`

```text
engine.get_server_game_mode() -> "survival" / "creative" (what the server gave you), or nil
when you're not on a server (then your own game decides)
```

*Defined in `EngineLua.cpp`.*

#### `engine.get_server_info()`

```text
engine.get_server_info() fields
```

*Defined in `ServerLuaApi.h`.*

#### `engine.get_server_profile(profile: string)`

```text
engine.get_server_profile(name) -> { name=..., motd=..., game=..., port=...,... } (all strings)
```

*Defined in `EngineLua.cpp`.*

#### `engine.get_server_settings()`

```text
engine.get_server_settings() -> { motd, max_players, port }
---- Server settings (Settings > Server) ----
```

*Defined in `EngineLua.cpp`.*

#### `engine.get_server_status(address: string)`

```text
engine.get_server_status(address) -> nil if never pinged, else
  { state = "pinging"|"online"|"offline", motd, players, max_players, ping, names = {...},
    version, game, compatible, error }
```

*Defined in `EngineLua.cpp`.*

#### `engine.get_shader_pack()`

```text
engine.get_shader_pack() -> the chosen pack's id ("" = none), and why it is not running ("" = it is)
```

*Defined in `EngineLua.cpp`.*

#### `engine.get_shader_pack_options()`

```text
engine.get_shader_pack_options() -> the running pack's { { id, label, toggle, min, max, default, value },... }
```

*Defined in `EngineLua.cpp`.*

#### `engine.get_shared(key: string)`

```text
engine.get_shared(key) -> value, or "" if never set
```

*Defined in `EngineLua.cpp`.*

#### `engine.get_skin()`

*Defined in `EngineLua.cpp`.*

#### `engine.get_storage(key: string)`

```text
engine.get_storage(key) -> text or nil; engine.set_storage(key, text or nil)
  saved with the world (singleplayer and hosting; kept in memory when joined)
The world's storage as it is NOW (not as it was when this thread started: the world may be
opened after the threads are made, and another world may be opened later)
```

*Defined in `EngineCore.h`.*

#### `engine.get_swing()`

```text
engine.get_swing() -> 0..1 how far through the current swing (0.3 s), or -1 when not
swinging. The player model uses it to swing its arm in third person.
```

*Defined in `EngineLua.cpp`.*

#### `engine.get_texture_pack()`

*Defined in `EngineLua.cpp`.*

#### `engine.get_texture_packs()`

*Defined in `EngineLua.cpp`.*

#### `engine.get_ui_setting(key: string)`

*Defined in `EngineLua.cpp`.*

#### `engine.get_update_info()`

```text
engine.get_update_info() -> { enabled, checked, available, required, current, commit, latest,
  min_supported, download, notes, error }: is there a newer BlockSmith (UpdateCheck.h)
```

*Defined in `EngineLua.cpp`.*

#### `engine.get_video_settings()`

```text
engine.get_video_settings() -> { { id, value, min, max, step, options, note },... }
```

*Defined in `EngineLua.cpp`.*

#### `engine.get_world_mods(worldName: string)`

```text
engine.get_world_mods(world) -> { game = "...", mods = { { id, title, description,
    source = "Game"|"Global", required, enabled, default, choice },... } }
  Game mods are always on. For mods/ folder mods: `default` = on for the game (Mods
  screen), `choice` = the world's own (true / false, nil = follows the game),
  `enabled` = what the world runs. `loaded` = running right now.
---- Which mods a world runs (world list > Mods) ----
```

*Defined in `EngineLua.cpp`.*

#### `engine.get_worlds()`

*Defined in `EngineLua.cpp`.*

#### `engine.get_worn(slot: string)`

```text
engine.get_worn("head")                        -> the picture, or nil
```

*Defined in `Equipment.h`.*

#### `engine.give_item(name: string, [count: integer])`

```text
engine.give_item(name [, count]) -> true if it fit: into a slot holding the same item,
else the first empty slot
```

*Defined in `EngineLua.cpp`.*

#### `engine.has_ghost(key: string)`

*Defined in `EngineLua.cpp`.*

#### `engine.has_player_password()`

*Defined in `EngineLua.cpp`.*

#### `engine.has_server_build()`

*Defined in `EngineLua.cpp`.*

#### `engine.has_server_icon()`

```text
engine.has_server_icon() -> true if server_icon.png exists (Settings > Server)
```

*Defined in `EngineLua.cpp`.*

#### `engine.host_game([port: integer])`

```text
engine.host_game([port]) -> true, or false + error   (opens the current world to others)
```

*Defined in `EngineLua.cpp`.*

#### `engine.import_skin(path: string)`

*Defined in `EngineLua.cpp`.*

#### `engine.is_authority()`

```text
engine.is_authority() -> true in singleplayer and when hosting; false when joined to
  someone else's world/server (then their Lua decides, e.g. the weather)
```

*Defined in `EngineLua.cpp`.*

#### `engine.is_creative()`

```text
engine.is_creative() and the creative inventory follow the mode's "creative" flag
```

*Defined in `EngineLua.cpp`.*

#### `engine.is_debug_open()`

*Defined in `EngineLua.cpp`.*

#### `engine.is_fluid_source(x: integer, y: integer, z: integer)`

```text
engine.is_fluid_source(x, y, z) -> true for a full source of any fluid
```

*Defined in `Fluids.cpp`.*

#### `engine.is_flying()`

```text
engine.is_flying() / engine.set_flying(on): creative flying (double-tap Jump). Only
---- Shared values: decided by whoever runs the world, seen by every player ----
  someone else's world/server (then their Lua decides, e.g. the weather)
in a game mode that may fly; set_flying returns false otherwise. engine.set_fly_allowed(false) turns
double-tap flying off (e.g. for a parkour map), true turns it back on.
```

*Defined in `EngineLua.cpp`.*

#### `engine.is_hud_visible()`

*Defined in `EngineLua.cpp`.*

#### `engine.is_in_game()`

*Defined in `EngineLua.cpp`.*

#### `engine.is_inventory_open()`

*Defined in `EngineLua.cpp`.*

#### `engine.is_left_handed()`

```text
engine.is_left_handed(): the player's Main Hand setting
```

*Defined in `EngineLua.cpp`.*

#### `engine.is_opaque(x: integer, y: integer, z: integer)`

```text
engine.is_opaque(x, y, z) -> true for a solid block light can't pass (stone, dirt...):
not air, water, plants, leaves or glass. (Grass under one turns to dirt.)
```

*Defined in `EngineLua.cpp`.*

#### `engine.is_operator()`

```text
engine.is_operator() -> true in singleplayer and when hosting; on a server, whether you're one of its operators
```

*Defined in `EngineLua.cpp`.*

#### `engine.is_outdoors(x: integer, y: integer, z: integer)`

```text
engine.is_outdoors(x, y, z) -> true if nothing is above (rain reaches it)
```

*Defined in `EngineLua.cpp`.*

#### `engine.is_paused()`

```text
Pause menu controls (used by pause_menu.lua)
```

*Defined in `EngineLua.cpp`.*

#### `engine.is_placeable(name: string)`

```text
engine.is_placeable(name) -> true for a block that can be put down in the world (false for tools and other flat items, and for unknown names)
```

*Defined in `EngineLua.cpp`.*

#### `engine.is_player_operator(name: string)`

*Defined in `ServerLuaApi.h`.*

#### `engine.is_replaceable(x: integer, y: integer, z: integer)`

```text
engine.is_replaceable(x, y, z): air, a fluid or a plant - room to put something
```

*Defined in `EngineLua.cpp`.*

#### `engine.is_scanning_lan()`

```text
engine.is_scanning_lan() -> true while listening for LAN games
```

*Defined in `EngineLua.cpp`.*

#### `engine.is_server()`

```text
engine.is_server() -> false here, true on BlockSmithServer (for mods that run on both)
```

*Defined in `EngineLua.cpp`.*

#### `engine.is_third_person()`

*Defined in `EngineLua.cpp`.*

#### `engine.is_waterlogged(x: integer, y: integer, z: integer)`

```text
engine.is_waterlogged(x, y, z), engine.can_waterlog(x, y, z),
```

*Defined in `BlockStateLua.h`.*

#### `engine.is_world_generator()`

*Defined in `EngineCore.h`.*

#### `engine.item_has_glint(name: string, [meta: string])`

```text
engine.item_has_glint(name [, meta])                 -> true/false: what the engine will draw for that stack
```

*Defined in `ItemGlint.h`.*

#### `engine.join_server(address: string)`

```text
engine.join_server(address) -> true, or false + error (connecting continues in the background)
```

*Defined in `EngineLua.cpp`.*

#### `engine.key_name(key: integer)`

*Defined in `EngineLua.cpp`.*

#### `engine.kick_player(name: string, [reason: string])`

*Defined in `ServerLuaApi.h`.*

#### `engine.list_accessories()`

*Defined in `Accessories.h`.*

#### `engine.list_block_rules()`

*Defined in `BlockRulesLua.h`.*

#### `engine.list_blocks()`

```text
engine.list_blocks() -> { "stone", "dirt",... } every registered block (and item)
```

*Defined in `EngineLua.cpp`.*

#### `engine.list_fluids()`

```text
engine.list_fluids()       -> { { name, source, flowing, spread, tick,... },... }
```

*Defined in `Fluids.cpp`.*

#### `engine.list_game_modes()`

```text
engine.list_game_modes() -> { "adventure", "creative",... }
```

*Defined in `GameModesLua.h`.*

#### `engine.list_games()`

```text
engine.list_games() -> { { folder, title, description },... }
---- My Servers (server_manager.lua): dedicated servers set up from the game ----
```

*Defined in `EngineLua.cpp`.*

#### `engine.list_mods()`

```text
engine.list_mods() -> { { id, title, author, description, image, version, depends,
                          source, path, status, error, lua_files, is_folder },... }
---- Mods screen (used by mods_menu.lua) ----
status is "loaded", "error" or "not_loaded"
```

*Defined in `EngineLua.cpp`.*

#### `engine.list_mods_for_game(game: string)`

```text
engine.list_mods_for_game(game) -> { { id, title, description, source = "Game"|"Global", required },... }
```

*Defined in `EngineLua.cpp`.*

#### `engine.list_server_profiles()`

```text
engine.list_server_profiles() -> { "Survival", "Skyblock",... }   (folders in servers/)
```

*Defined in `EngineLua.cpp`.*

#### `engine.list_servers()`

```text
engine.list_servers() -> { { name = "Home", address = "192.168.1.20" },... }
---- Multiplayer (used by multiplayer.lua and pause_menu.lua) ----
```

*Defined in `EngineLua.cpp`.*

#### `engine.list_shader_packs()`

```text
engine.list_shader_packs() -> { { id, title, author, description, version, game, active },... }
---- Shader packs (ShaderPacks.h) ----
```

*Defined in `EngineLua.cpp`.*

#### `engine.list_skins()`

*Defined in `EngineLua.cpp`.*

#### `engine.list_texture_packs()`

```text
engine.list_texture_packs() -> { { id, title, author, description, path, image, images,
                                   replaces, active },... }
  The first entry is always the default textures (id = "").
---- Texture packs (used by texture_packs.lua) ----
```

*Defined in `EngineLua.cpp`.*

#### `engine.list_world_data([under: string])`

```text
engine.list_world_data("functions")  -> { "functions/custom/hello.mcfunction",... }  (every file below it)
```

*Defined in `WorldFiles.h`.*

#### `engine.list_worlds()`

```text
engine.list_worlds() -> { { name = "My World", seed = "123" },... }  newest first
---- World saves (used by world_select.lua) ----
```

*Defined in `EngineLua.cpp`.*

#### `engine.load_animations(path: string)`

*Defined in `EngineLua.cpp`.*

#### `engine.load_cosmetics(game: string, mod: string)`

```text
engine.load_cosmetics(game, mod) -> the mod's cosmetics.lua as a function and its folder, or nil. For the Skins screen on
Skins (Skins.h): engine.list_skins() -> { names } of the PNGs in skins/;  engine.get_skin() -> the picked name ("" = the game's own);
(copies a PNG from anywhere into skins/; it does not pick it). Picking sends it to the server and shows it on your model.
the title screen, which may show a game other than the one the menus were started with (loadfile only reaches that one).
```

*Defined in `EngineLua.cpp`.*

#### `engine.load_model(ref: value, [texture: string], [scale: number])`

```text
engine.load_model(path [, texture [, scale]])
  path    -.json (Bedrock geometry),.bbmodel (a Blockbench project, textures and all) or
.b3d (Luanti mesh), found in the mod's folder or models/
  texture - image for the model; defaults to the one inside a.bbmodel / named inside a.b3d
  scale   - size multiplier;.b3d models default to 0.1 (10 units = 1 block)
```

*Defined in `EngineLua.cpp`.*

#### `engine.menu_action(id: string)`

```text
engine.menu_action(id) -> true: what a title screen button does: "play" (the world list), "multiplayer", "settings",
"mods", "language", "texturepacks", "update" (the download page of a new version), "quit"
```

*Defined in `EngineLua.cpp`.*

#### `engine.message_player(name: string, text: string, [r: number], [g: number], [b: number])`

*Defined in `ServerLuaApi.h`.*

#### `engine.modpkg_convert(path: string, [opts: table])`

```text
engine.modpkg_convert(zip_path [, opts]) -> { ok, kind, id, out, files, notes = { "what was left out / guessed",... }, error }
Turns an ordinary.zip (a GitHub download, a resource pack, a loose mod) into a package: finds the mod / texture pack / game
inside, tidies names, leaves out what a package may not hold, fills in the config file's missing lines (ModPackage.h, convertZip).
opts: { keep = true (write <game>/packages/<id>.bsmod, else cache/packages/), kind = "mod"|"texturepack"|"game", id, title, author,
        version, license, description }.  Read-only on the zip; the new package is then judged like any other (engine.modpkg_inspect).
```

*Defined in `EngineLua.cpp`.*

#### `engine.modpkg_inspect(path: string)`

```text
engine.modpkg_inspect(path) -> { ok, kind = "mod" | "texturepack" | "game", id, title, author, version, license, description,
  depends, engine, homepage, sha256, files = {... }, file_count, bytes, problems = {... }, warnings = {... }, installed,
  installed_from_package, installed_version, update = "new" | "update" | "same" | "older" }   (reads the package, writes nothing)
```

*Defined in `EngineLua.cpp`.*

#### `engine.modpkg_install(path: string)`

```text
engine.modpkg_install(path) -> id, kind, or nil + why      engine.modpkg_uninstall(id, kind) -> true, or false + why
```

*Defined in `EngineLua.cpp`.*

#### `engine.modpkg_installed([kind: string])`

```text
engine.modpkg_installed(kind) -> { id = version,... }     engine.modpkg_pack(id, kind [, out_path]) -> path, or nil + why
```

*Defined in `EngineLua.cpp`.*

#### `engine.modpkg_pack(id: string, [kind: string], [out: string])`

*Defined in `EngineLua.cpp`.*

#### `engine.modpkg_uninstall(id: string, [kind: string])`

*Defined in `EngineLua.cpp`.*

#### `engine.move_ghost(key: string, x: number, y: number, z: number, [alpha: number], [r: number], [gr: number], [b: number])`

```text
engine.move_ghost(key, x, y, z [, alpha [, r, g, b]])   where its lowest corner is (can be fractions: it glides), how see-through
                                                   (0..1, default 0.5) and the colour it leans toward (default blue-white; red: "can't go here")
```

*Defined in `EngineLua.cpp`.*

#### `engine.move_model(id: integer, x: number, y: number, z: number, [yaw: number])`

```text
engine.move_model(id, x, y, z [, yaw])
```

*Defined in `EngineLua.cpp`.*

#### `engine.multiblock_info(x: integer, y: integer, z: integer)`

```text
engine.multiblock_info(x, y, z) -> nil, or { group, part (1-based), facing, complete,
    origin = {x,y,z}, parts = { { part, block, x, y, z, present },... } }
```

*Defined in `MultiblockLua.h`.*

#### `engine.my_function(x: integer)`

```text
ModApi - how the engine offers Lua APIs without anyone editing main.cpp.
  A feature is one file in api/modules/ (*.cpp). It registers itself:
      #include "ModApi.h"
      MODAPI_MODULE(my_feature, [](sol::table& engine, modapi::Host& host) {
```

*Defined in `ModApi.h`.*

#### `engine.notify_state_change(x: integer, y: integer, z: integer)`

*Defined in `BlockUpdates.h`.*

#### `engine.open_mods_folder([which: string])`

```text
engine.open_mods_folder(["client"]): the mods folder, or "client" = the client mods folder
```

*Defined in `EngineLua.cpp`.*

#### `engine.open_server_profile_folder(profile: string)`

*Defined in `EngineLua.cpp`.*

#### `engine.open_settings()`

```text
engine.open_settings() - from the pause menu (the title screen's Settings button opens it too)
---- Settings (used by settings_menu.lua and pause_menu.lua) ----
```

*Defined in `EngineLua.cpp`.*

#### `engine.open_shader_packs_folder()`

*Defined in `EngineLua.cpp`.*

#### `engine.open_texture_packs_folder()`

*Defined in `EngineLua.cpp`.*

#### `engine.open_update_page()`

```text
engine.open_update_page() -> true if the browser was asked to open the new version's
  download page (only on the title-screen pages, and only the checked https link from
  the version file: UpdateCheck.h)
```

*Defined in `EngineLua.cpp`.*

#### `engine.open_url(url: string)`

```text
engine.open_url(url) -> true if it was handed to the player's browser: http(s) addresses of plain URL characters only (WebLink.h);
call it from a click ("Get" in Online content), never on its own
```

*Defined in `EngineLua.cpp`.*

#### `engine.override_block(name: string, props: table)`

```text
engine.override_block(name, { hardness, tool, needs_tool, drops, tool_type, tool_speed,
  in_creative, waterlog, always_wet, current }) - change a block another mod registered ( override_item)
```

*Defined in `EngineLua.cpp`.*

#### `engine.pause()`

*Defined in `EngineLua.cpp`.*

#### `engine.pick_file([title: string], [what: string], [ext: string])`

```text
engine.pick_file([title [, what [, ext]]]) -> the full path of the file the player chose in the system's own Open window, or nil
(cancelled) and a reason when there is no such window. Waits for the answer: call it from a click. e.g. engine.pick_file("Choose a skin", "PNG pictures", "png"); several kinds: "bsmod;zip"
```

*Defined in `EngineLua.cpp`.*

#### `engine.ping_server(address: string)`

```text
engine.ping_server(address)   starts checking a server (answer comes within ~5 s)
---- Server list status (multiplayer.lua) ----
```

*Defined in `EngineLua.cpp`.*

#### `engine.place_block(x: integer, y: integer, z: integer, name: string, [state: table])`

```text
engine.place_block(x, y, z, block [, state]) -> true: a block with a state at once
```

*Defined in `BlockStateLua.h`.*

#### `engine.place_multiblock(name: string, x: integer, y: integer, z: integer, facing: integer, [extra: integer])`

```text
engine.place_multiblock(name, x, y, z, facing [, extra_meta]) -> true | false, reason
    Puts every part down at once, or none: all cells must be loaded and free (air, water, plants).
    facing 0 north (-Z), 1 east (+X), 2 south (+Z), 3 west (-X): the way the placer looks.
    extra_meta is added to every part's metadata (bits above the facing: a door's hinge...).
```

*Defined in `MultiblockLua.h`.*

#### `engine.play_world(name: string)`

```text
engine.play_world(name) -> true, or false + error message
```

*Defined in `EngineLua.cpp`.*

#### `engine.player_input(name: string)`

```text
engine.player_input(name) -> { forward, back, left, right, jump, sneak, sprint, yaw, pitch } (booleans, degrees) or nil:
the keys that player holds now and where they look. Works for the local player and for joined players (riding uses it).
```

*Defined in `ServerLuaApi.h`.*

#### `engine.player_set_block(name: string, x: integer, y: integer, z: integer, block: string, [meta: integer])`

```text
engine.player_set_block(name, x, y, z, block [, meta]) -> true, or false[, reason to show them]:
changes a block for a joined player with exactly the checks their own edits get (within
reach - with a block of slack, for a 3x3 patch -, spawn protection, can_edit_block).
For server-side actions that must only reward what was really allowed: make the change
first, then give what it yields only when this returns true. It's false (no reason) when
the block and metadata are already exactly that: nothing changed, so nothing was earned.
```

*Defined in `ServerLuaApi.h`.*

#### `engine.product()`

```text
engine.product() -> nil in BlockSmith; in a single-game build what it has:
  { game, title, mods, client_mods, online_content, texture_packs, shader_packs, multiplayer }  (true / false)
Menus use it to leave out the buttons for what isn't there.
```

*Defined in `EngineLua.cpp`.*

#### `engine.push_player(name: string, x: number, y: number, z: number)`

*Defined in `ServerLuaApi.h`.*

#### `engine.quit()`

*Defined in `EngineLua.cpp`.*

#### `engine.quit_to_menu()`

*Defined in `EngineLua.cpp`.*

#### `engine.read_world_data(name: string)`

```text
engine.read_world_data("functions/custom/hello.mcfunction") -> text  (or nil, why)
```

*Defined in `WorldFiles.h`.*

#### `engine.register_accessory(t: table)`

```text
engine.register_accessory{ name = "mymod:top_hat", model = <engine.load_model(...)>, bone = "head",
                           offset = { 0, 32, 0 },       -- where the model's origin goes, in PIXELS of the player model (1 px = 1/16 block)
                           rotation = { 0, 0, 0 },      -- degrees (x, y, z)
                           scale = 1,                   -- or { x, y, z }
                           texture = "top_hat.png" }    -- optional: a picture instead of the model's own (found like any texture)
a session that starts over wears nothing: Equipment::install already cleared the slots
```

*Defined in `Accessories.h`.*

#### `engine.register_block(...)`

```text
engine.register_block("lamp", 1, 1, 0.5, "lamp.png", nil, {
    on_construct     = function(pos) end,                                  -- it was placed (any way)
    after_place_node = function(pos, placer, itemstack) end,               -- a player placed it
    on_place         = function(itemstack, placer, pointed) return true end,-- replaces the normal placing
    on_rightclick    = function(pos, node, clicker, itemstack, pointed) return true end,
    on_punch         = function(pos, node, puncher) end,                   -- left-click (start of digging)
    can_dig          = function(pos, player) return false end,            -- false: it can't be dug
    on_dig           = function(pos, node, digger) return true end,        -- true: you handled the drops
    on_destruct      = function(pos) end,                                  -- about to go
    after_destruct   = function(pos, oldnode) end,                         -- gone
    on_blast         = function(pos) end,                                  -- an explosion reached it
    on_timer         = function(pos, elapsed) return true end,             -- blocks.get_timer(pos):start(secs)
The old engine.register_block(name, r, g, b, texture, overlay, props) form still works.
```

*Defined in `EngineLua.cpp`.*

#### `engine.register_fluid(t: table)`

```text
engine.register_fluid{
    name = "lava",                 -- required
    source = "lava",               -- source block (default: name)
    flowing = "flowing_lava",      -- flowing block (default: none -> source block + metadata)
    spread = 3,                    -- blocks across flat ground, 1..7 (default 7)
    tick = 1.5,                    -- seconds per flow step (default 0.25)
    slope_distance = 2,            -- how far it looks for a drop (default 4)
    infinite = false,              -- 2 sources + gap = new source (default true)
    swimmable = true,              -- players swim in it (default true)
    swim_speed = 1.0,              -- blocks/s while in it (default 2.2)
...any other string fields (e.g. bucket = "lava_bucket") are kept and returned by
    engine.list_fluids(), for other mods to use, plus mod_path (the registering mod's folder).
```

*Defined in `Fluids.cpp`.*

#### `engine.register_fluid_reaction(t: table)`

```text
engine.register_fluid_reaction{ fluid = "lava", touching = "water",
                                source_becomes = "obsidian", flowing_becomes = "cobblestone" }
```

*Defined in `Fluids.cpp`.*

#### `engine.register_game_mode(name: string, [def: table])`

```text
engine.register_game_mode(name, { title = "Ghost", from = "survival", ["break"] = false, noclip = true, invisible = true,... })
```

*Defined in `GameModesLua.h`.*

#### `engine.register_item(...)`

```text
engine.register_item(name, def): a flat item that is never put down: { image = "apple.png", description =... }
```

*Defined in `EngineLua.cpp`.*

#### `engine.register_item_release(item: string, fn: function)`

```text
engine.register_item_release(item, function(info)... end)
  The other half of holding right-click with `item` in the hand (a bow, a fishing rod, a spyglass...).
  Called once when the button is let go, or when the hold is broken (another slot, a screen opens).
  info = { item, slot, count, held = seconds the button was held, cancelled = true when it was broken
           rather than let go, sneaking, player = {x,y,z} (feet) }
  The hold starts on the right-click press, before/alongside engine.register_item_use's handler.
  Client-side like register_item_use: send the shot to the server yourself (engine.send_to_server).
```

*Defined in `EngineLua.cpp`.*

#### `engine.register_item_use(item: string, fn: function, [opts: table])`

```text
engine.register_item_use(item, function(pointed)... end)
  Right-clicking with `item` in the active hotbar slot calls fn instead of placing it.
  pointed = { item, slot, count,
              under = {x,y,z,name} (block looked at, or nil),
              above = {x,y,z}      (the space in front of it),
              fluid = {x,y,z,name,source} (water looked at first, or nil),
              player = {x,y,z} (feet) }
  Return true when the click was used (false lets the block be placed as normal).
  Optional third argument { cooldown = seconds }: after a use that returned true the item is on cooldown (see hotbar.set_cooldown).
```

*Defined in `EngineLua.cpp`.*

#### `engine.register_model(name: string, model: value)`

```text
engine.register_model(name, model): name a model once, then give it to blocks and entities as model = "name".
  model: a file path (.json Bedrock/Minecraft block model,.bbmodel,.b3d), or a table written in the code:
    { elements = { { from = {0,0,0}, to = {16,8,16}, faces = { up = {uv = {0,0,16,16}, texture = "#0"} } } },
      textures = { ["0"] = "my_block" } }                          -- Minecraft block-model style
    { bones = { { name = "main", cubes = { { origin = {-8,0,-8}, size = {16,8,16}, uv = {0,0} } } } } } -- Bedrock style
```

*Defined in `EngineLua.cpp`.*

#### `engine.register_multiblock(name: string, def: table)`

```text
engine.register_multiblock(name, { parts = { { block = "bed_foot" }, { block = "bed_head", forward = 1 } } })
    Register the blocks first. The first part is the anchor: where the group is placed, and the
    cell the others are measured from. A part: block, right / up / forward (cells, default 0),
    meta_mask / meta_value (which metadata bits tell it from another part using the same block).
```

*Defined in `MultiblockLua.h`.*

#### `engine.register_player_model(t: table)`

```text
engine.register_player_model{ name, model, user_skins = true }   a body players may choose
```

*Defined in `Accessories.h`.*

#### `engine.reload_mods()`

```text
engine.reload_mods() -> true, or false + why: saves the world, starts every mod again
from scratch and opens the world again where you were (a mod developer's "apply my
changes"). Only in your own world, with nobody else connected.
```

*Defined in `EngineLua.cpp`.*

#### `engine.remove_block_rule(id: string)`

```text
engine.remove_block_rule(id)  -> bool          engine.list_block_rules() -> { { id, builtin, priority, words,... },... }
```

*Defined in `BlockRulesLua.h`.*

#### `engine.remove_model(id: integer)`

*Defined in `EngineLua.cpp`.*

#### `engine.request_harvest(item: string, x: integer, y: integer, z: integer)`

```text
engine.request_harvest(item, x, y, z) -> true if asked: joined to a server, asks it to use
  `item` (the scythe) on that block. The server works out what that does from its own
  world, checks the player may change those blocks, and makes the change and whatever it
  yields together (its mods' on_player_harvest). Nothing happens here; the blocks and
  items arrive from the server. Not joined: false (the game does it itself).
```

*Defined in `EngineLua.cpp`.*

#### `engine.reset_block_rules()`

```text
engine.reset_block_rules()                     the engine's starting rules again
```

*Defined in `BlockRulesLua.h`.*

#### `engine.reset_keybinds()`

*Defined in `EngineLua.cpp`.*

#### `engine.reset_player_params()`

```text
engine.reset_player_params(): back to the engine's own numbers
```

*Defined in `ServerLuaApi.h`.*

#### `engine.respawn_player([x: number], [y: number], [z: number], [dimension: string])`

```text
engine.respawn_player(x, y, z): back to a spawn point. When joined, the server
moves you to its spawn instead (the coordinates are ignored).
Like Minecraft, respawning is in the overworld (wherever you died), unless `dimension`
says otherwise (a respawn anchor's): engine.respawn_player(x, y, z [, dimension])
```

*Defined in `EngineLua.cpp`.*

#### `engine.resume()`

*Defined in `EngineLua.cpp`.*

#### `engine.rotate_block(x: integer, y: integer, z: integer, [turns: integer])`

```text
engine.rotate_block(x, y, z [, turns]) -> true: stairs and mirrors a quarter turn clockwise
    seen from above (turns may be negative); logs lying down swap X and Z
```

*Defined in `BlockStateLua.h`.*

#### `engine.save_server_profile(profile: string, settings: table)`

```text
engine.save_server_profile(name, settings) -> true, or false + error
```

*Defined in `EngineLua.cpp`.*

#### `engine.save_servers(list: table)`

```text
engine.save_servers(list)
```

*Defined in `EngineLua.cpp`.*

#### `engine.save_world()`

*Defined in `EngineLua.cpp`.*

#### `engine.schedule_tick(x: integer, y: integer, z: integer, delay: number, [priority: integer])`

*Defined in `BlockUpdates.h`.*

#### `engine.scheduled_tick(x: integer, y: integer, z: integer)`

*Defined in `BlockUpdates.h`.*

#### `engine.send_chat(text: string)`

```text
engine.send_chat(text) -> sends a chat message to everyone (multiplayer only). True if sent.
```

*Defined in `EngineLua.cpp`.*

#### `engine.send_to_all(channel: string, data: value)`

```text
engine.send_to_all(channel, data) -> how many players got it (everyone online, the host too)
```

*Defined in `ServerLuaApi.h`.*

#### `engine.send_to_player(name: string, channel: string, data: value)`

```text
engine.send_to_player(name, channel, data) -> true if they're online: a message for that
player's game (its on_server_message(channel, data)). data is text; numbers are turned
into text. channel: letters, digits and _:. -, your mod's name first ("hud").
```

*Defined in `ServerLuaApi.h`.*

#### `engine.send_to_server(channel: string, data: value)`

```text
engine.send_to_server(channel, data) -> true if sent: a message for the server's mods
(their on_mod_message(name, channel, data)). In singleplayer, or when hosting, this
game is the server: its own on_mod_message gets it (next frame), with your name.
data is text (numbers become text); at most 4 KB; a flood is dropped by the server.
```

*Defined in `EngineLua.cpp`.*

#### `engine.set_accessory(slot: string, [name: string])`

```text
engine.set_accessory("hat", "mymod:top_hat")   put it on (in the slot "hat": one accessory per slot, you choose the slot names)
```

*Defined in `Accessories.h`.*

#### `engine.set_active_world(name: string)`

*Defined in `EngineLua.cpp`.*

#### `engine.set_ambient_occlusion(on: boolean)`

*Defined in `EngineLua.cpp`.*

#### `engine.set_armor_bones(slot: string, names: table)`

```text
engine.set_armor_bones("head", { "head" })     which bones of the model a slot covers (defaults for the Craft & Ruin player)
```

*Defined in `Equipment.h`.*

#### `engine.set_armor_inflate(slot: string, v: number)`

*Defined in `Equipment.h`.*

#### `engine.set_armor_models(outer: value, [inner: value])`

```text
engine.set_armor_models(engine.load_model("models/armor_outer.json"), engine.load_model("models/armor_inner.json"))
```

*Defined in `Equipment.h`.*

#### `engine.set_attack_speed(item: string, perSecond: number)`

```text
engine.set_attack_speed(item, hits_per_second): turns the attack cooldown on (AttackCharge.h). "" is an empty
hand and everything not listed; 0 takes an item off the list.
```

*Defined in `ServerLuaApi.h`.*

#### `engine.set_block(...)`

*Defined in `EngineCore.h`.*

#### `engine.set_block_crack(key: string, x: integer, y: integer, z: integer, progress: number, [seconds: number])`

```text
engine.set_block_crack(key, x, y, z, progress [, seconds]) - show the digging cracks on a block (progress
  0..1) for `seconds` (default 1); progress <= 0 takes it away. Only this player sees it.
```

*Defined in `EngineLua.cpp`.*

#### `engine.set_block_data(x: integer, y: integer, z: integer, data: value)`

```text
engine.set_block_data(x, y, z, data or nil) -> true   replaces everything; nil (or an empty table) removes it.
    Numbers and booleans in `values` are saved as text. Too much is cut: 24 values (keys 32 bytes, values 256),
    6 lists of up to 64 slots, item names 64 bytes, a stack up to 4096, stack meta 128 bytes.
```

*Defined in `BlockDataLua.h`.*

#### `engine.set_block_frames(block: string, list: table, fps: number)`

```text
engine.set_block_frames("mod:belt", { "belt_f0", "belt_f1",... }, frames_per_second)   names from engine.register_model
```

*Defined in `BlockFrames.h`.*

#### `engine.set_block_meta(x: integer, y: integer, z: integer, blockName: string, meta: integer)`

```text
engine.set_block_meta(x, y, z, name, meta): block and metadata in one change
```

*Defined in `EngineLua.cpp`.*

#### `engine.set_block_name_display(on: boolean)`

```text
engine.set_block_name_display(on): the name of the block pointed at, and of the held
  item after switching (on by default). engine.get_block_description(name) -> "Oak Log"
```

*Defined in `EngineLua.cpp`.*

#### `engine.set_block_skin(x: integer, y: integer, z: integer, skin: value)`

```text
engine.set_block_skin(x, y, z, "stone" or nil) -> true   (block skin / camouflage: the block there is drawn as that plain
    full block while it stays itself; nil takes the skin off. Kept in the first front line of the block's text.)
```

*Defined in `BlockTextLua.h`.*

#### `engine.set_block_spin(x: integer, y: integer, z: integer, ax: number, ay: number, az: number, rate: number, [offset: number])`

```text
engine.set_block_spin(x, y, z, ax, ay, az, degrees_per_second [, offset_degrees])   it turns about the world axis (ax,ay,az) through the block's middle
```

*Defined in `BlockSpin.h`.*

#### `engine.set_block_state(x: integer, y: integer, z: integer, state: table)`

```text
engine.set_block_state(x, y, z, { facing =..., upside_down =..., shape =..., axis =...,
    half =..., waterlogged =... }) -> true   (only what's given changes; the block stays).
    shape = "auto" goes back to joining with the stairs around it.
```

*Defined in `BlockStateLua.h`.*

#### `engine.set_block_text(x: integer, y: integer, z: integer, text: value)`

```text
engine.set_block_text(x, y, z, text or nil) -> true   (where the world runs: any text, any
    block - a mod's own label; nil removes it)
```

*Defined in `BlockTextLua.h`.*

#### `engine.set_bone_aliases(model: value, names: table)`

*Defined in `Accessories.h`.*

#### `engine.set_camera_mode(mode: string)`

*Defined in `EngineLua.cpp`.*

#### `engine.set_client_setting(key: string, value: value)`

*Defined in `EngineLua.cpp`.*

#### `engine.set_clipboard(text: string)`

```text
engine.set_clipboard(text): puts text on this computer's clipboard
```

*Defined in `EngineLua.cpp`.*

#### `engine.set_creative(on: boolean)`

```text
engine.set_creative(bool) / engine.is_creative()
  creative: blocks break instantly, placing is free, the creative menu opens
  survival: hold to dig (hardness, tools), placing uses up the stack, no creative menu
  On a server, the server decides (only its operators can change modes): switching to
  anything but the mode the server gave you is refused and returns false.
```

*Defined in `EngineLua.cpp`.*

#### `engine.set_dig_crack_texture(path: string, [stages: integer])`

```text
engine.set_dig_crack_texture(file, stages): the crack drawn on a block being dug, a
  vertical strip of `stages` square pictures (first stage at the top), like
  Minecraft's destroy stages. "" goes back to the plain darkening box.
  Leave out `stages` to count them from the picture (height / width),
  crack_anylength.png - which the engine also uses by itself if the game has one.
```

*Defined in `EngineLua.cpp`.*

#### `engine.set_dig_delay(seconds: number, [instant: number])`

```text
engine.set_dig_delay(seconds [, instant_seconds]) - the pause before the next block can be dug: after an
  ordinary block, and after one that breaks at once (both 0.25 unless changed)
```

*Defined in `EngineLua.cpp`.*

#### `engine.set_dig_speed(factor: number)`

```text
engine.set_dig_speed(factor) - this player digs that many times as fast (1 = normal)
```

*Defined in `EngineLua.cpp`.*

#### `engine.set_entity_reach(blocks: number)`

```text
engine.set_entity_reach(blocks): how far this player can hit or use an entity (default 4.5; 1.. 6)
```

*Defined in `EngineLua.cpp`.*

#### `engine.set_first_person_arm(t: table)`

```text
engine.set_first_person_arm({ right = "bone", left = "bone", color = { r, g, b } }):
which bone of g_PlayerModel is the arm shown when the hand is empty (with everything
attached to it), and the colour of the plain arm used if the model has none
```

*Defined in `EngineLua.cpp`.*

#### `engine.set_first_person_hand(on: boolean)`

```text
engine.set_first_person_hand(on): show the held block / arm in first person (default on)
---- Survival building blocks (mods/survival uses these; any game can) ----
  creative: blocks break instantly, placing is free, the creative menu opens
  survival: hold to dig (hardness, tools), placing uses up the stack, no creative menu
  On a server, the server decides (only its operators can change modes): switching to
  anything but the mode the server gave you is refused and returns false.
---- First-person hand (FirstPerson.h) ----
```

*Defined in `EngineLua.cpp`.*

#### `engine.set_first_person_offset([x: number], [y: number], [z: number], [pitch: number], [yaw: number], [roll: number], [offhand: boolean])`

```text
engine.set_first_person_offset(x, y, z [, pitch, yaw, roll [, offhand]]): move what is in the hand (or, with
offhand = true, in the other one) from where it rests; no arguments puts the main hand back
```

*Defined in `EngineLua.cpp`.*

#### `engine.set_fluid_settling(on: boolean)`

```text
engine.set_fluid_settling(true): in newly generated terrain, renewable fluids (water) flow into any
```

*Defined in `Fluids.cpp`.*

#### `engine.set_fly_allowed(on: boolean)`

*Defined in `EngineLua.cpp`.*

#### `engine.set_flying(on: boolean)`

*Defined in `EngineLua.cpp`.*

#### `engine.set_footstep_distance(blocks: number)`

```text
engine.set_footstep_distance(blocks): how far you walk between footstep sounds (1.3)
```

*Defined in `EngineLua.cpp`.*

#### `engine.set_fov(fov: number)`

*Defined in `EngineLua.cpp`.*

#### `engine.set_game_mode(name: string)`

*Defined in `GameModesLua.h`.*

#### `engine.set_game_mode_block_allowed(what: string, block: string, [on: boolean])`

```text
engine.set_game_mode_block_allowed("break" | "place", block, on)
```

*Defined in `GameModesLua.h`.*

#### `engine.set_game_mode_blocks(t: table)`

```text
engine.set_game_mode_blocks{ break = { "glass", "flower_red" }, place = { "torch" } }   what adventure-style modes may dig / place
```

*Defined in `GameModesLua.h`.*

#### `engine.set_ghost(key: string, region: value)`

```text
engine.set_ghost(key, region) / engine.move_ghost(key, x, y, z [, alpha [, r, g, b]]) / engine.clear_ghost(key) / engine.clear_ghosts()
before anything is changed. Turn it by giving a turned region (region:rotate(90)). Up to 64 ghosts.
```

*Defined in `EngineLua.cpp`.*

#### `engine.set_glint(t: table)`

```text
engine.set_glint{ color = {0.55, 0.25, 1.0}, strength = 0.4, speed = 1.0 }   the look (all optional; these are the defaults)
```

*Defined in `ItemGlint.h`.*

#### `engine.set_hand_hidden(on: boolean)`

```text
engine.set_hand_hidden(on): no first-person hands or held items (rowing, say)
```

*Defined in `EngineLua.cpp`.*

#### `engine.set_held_item_raised(on: boolean, [offhand: boolean])`

```text
engine.set_held_item_raised(on [, offhand]): what you hold is being raised (a guard): others see the item's
item_display.third_person_raised pose
```

*Defined in `EngineLua.cpp`.*

#### `engine.set_hud_visible(on: boolean)`

```text
engine.set_hud_visible(on) / engine.is_hud_visible(): the HUD, crosshair and hand (F1)
```

*Defined in `EngineLua.cpp`.*

#### `engine.set_icon_turn(turn: value, [block: string])`

```text
engine.set_icon_turn(turn) - which way block icons (hotbar, inventory, every screen) are turned:
  vertical strip of `stages` square pictures (first stage at the top), like
  Minecraft's destroy stages. "" goes back to the plain darkening box.
  Leave out `stages` to count them from the picture (height / width),
  crack_anylength.png - which the engine also uses by itself if the game has one.
  ordinary block, and after one that breaks at once (both 0.25 unless changed)
"left" = the engine's own view (a block's +Z face on the left), "right" = that face on the
right, or any number of degrees. engine.set_icon_turn(turn, block) turns that one block's icon further
(180 shows a face on its -Z side). engine.get_icon_turn() -> degrees. All back on leaving a world.
```

*Defined in `EngineLua.cpp`.*

#### `engine.set_inventory_open(open: boolean)`

```text
engine.set_inventory_open(bool) / engine.is_inventory_open(): a mod's inventory screen
  (frees the mouse while open; clicks go to handle_inventory_click)
```

*Defined in `EngineLua.cpp`.*

#### `engine.set_item_glint(name: string, [on: boolean])`

```text
engine.set_item_glint("golden_apple", true)          every golden apple shimmers (false turns it off again)
```

*Defined in `ItemGlint.h`.*

#### `engine.set_item_picture(item: string, [other: string])`

```text
engine.set_item_picture(item [, other]): while set, this player sees `item` (hotbar, inventory, hand) with
the picture of the item `other`; without `other` it has its own again
```

*Defined in `EngineLua.cpp`.*

#### `engine.set_keybind(action: string, key: integer)`

```text
engine.set_keybind(action, key) -> true, or false + reason
```

*Defined in `EngineLua.cpp`.*

#### `engine.set_last_address(address: string)`

*Defined in `EngineLua.cpp`.*

#### `engine.set_look(key: string, [value: string])`

*Defined in `EngineLua.cpp`.*

#### `engine.set_mainhand_view_hidden(on: boolean)`

*Defined in `EngineLua.cpp`.*

#### `engine.set_mod_enabled(id: string, on: boolean)`

```text
engine.set_mod_enabled(id, on) -> true, or false + reason: on by default for the selected
  game's worlds (a world's own choice wins). Applies when a world is opened.
```

*Defined in `EngineLua.cpp`.*

#### `engine.set_mod_keybind(mod: string, id: string, key: integer)`

```text
engine.set_mod_keybind(mod, id, key) -> true, or false + reason
```

*Defined in `EngineLua.cpp`.*

#### `engine.set_model_replacement(model: string, [other: string])`

```text
engine.set_model_replacement(model, other): creatures using `model` are drawn with `other` in THIS game
(a player's own preference: nobody else sees it). Without `other` it goes back to the real one.
```

*Defined in `EngineLua.cpp`.*

#### `engine.set_model_transform(id: integer, t: table)`

```text
engine.set_model_transform(id, { pitch = degrees, stretch = {x, y, z}, glow = true })  (fields left out keep)
```

*Defined in `EngineLua.cpp`.*

#### `engine.set_model_visible(id: integer, visible: boolean)`

*Defined in `EngineLua.cpp`.*

#### `engine.set_moon_texture(path: string)`

*Defined in `EngineLua.cpp`.*

#### `engine.set_offhand_view_hidden(on: boolean)`

```text
engine.set_offhand_view_hidden(on): the off hand and what it holds are left out of your own view (a game
```

*Defined in `EngineLua.cpp`.*

#### `engine.set_outline(key: string, a: value, b: value, color: value)`

```text
engine.set_outline(key, p1, p2 [, color]): an outline box drawn round the blocks from p1 to
p2 (positions { x, y, z }, corners included, in any order) in this game - a selection, a
plot, a build site. Seen faintly through walls. color "#rrggbb" or { r, g, b [, a] } (0..1),
default white. Setting the same key again moves it. Up to 64 at once.
```

*Defined in `EngineLua.cpp`.*

#### `engine.set_picture(name: string, w: integer, h: integer, pixels: string)`

```text
engine.set_picture(name, width, height, pixels): makes or replaces a picture this game draws with,
from width * height * 4 bytes of red, green, blue, alpha (rows from the top). The name starts with "@".
```

*Defined in `EngineLua.cpp`.*

#### `engine.set_place_repeat(seconds: number)`

```text
engine.set_place_repeat(seconds): holding right-click places / uses again this often
(Minecraft: 0.2). 0 = one per click.
```

*Defined in `EngineLua.cpp`.*

#### `engine.set_player_controls(t: table)`

```text
engine.set_player_controls{ move = bool, jump = bool, sprint = bool, sneak = bool }
  e.g. sprint = false when hungry, everything false while dead. Missing = unchanged.
```

*Defined in `EngineLua.cpp`.*

#### `engine.set_player_dimension(name: string, dimension: string, [x: number], [y: number], [z: number])`

```text
engine.set_player_dimension(name, dimension [, x, y, z]) -> true: they're now in that
dimension at x, y, z (its world is loaded first; no position: its `spawn`).
on_player_change_dimension runs.
```

*Defined in `ServerLuaApi.h`.*

#### `engine.set_player_gliding(name: string, on: boolean)`

```text
engine.set_player_gliding(name, on): gliding on wings (looking steers; ends on landing or in a fluid).
```

*Defined in `ServerLuaApi.h`.*

#### `engine.set_player_hidden(on: boolean, [keepSkin: boolean])`

```text
engine.set_player_hidden(on) - this player's body and hand are drawn for nobody (armour and held things still show)
```

*Defined in `EngineLua.cpp`.*

#### `engine.set_player_look(yaw: number, pitch: number)`

```text
engine.set_player_look(yaw, pitch): where the player looks, in degrees (yaw -90 = north,
  -Z; 0 = east, +X; pitch 90 = straight up). engine.get_player_look() -> yaw, pitch
```

*Defined in `EngineLua.cpp`.*

#### `engine.set_player_mode(name: string, mode: string)`

*Defined in `ServerLuaApi.h`.*

#### `engine.set_player_model([name: string])`

```text
engine.set_player_model(name or nil): which body this player is seen with (told to everyone)
```

*Defined in `Accessories.h`.*

#### `engine.set_player_name(name: string)`

```text
engine.set_player_name(name) -> true, or false + error
```

*Defined in `EngineLua.cpp`.*

#### `engine.set_player_operator(name: string, op: boolean)`

```text
engine.set_player_operator(name, true|false) - let a joined player use operator commands, until they leave
```

*Defined in `ServerLuaApi.h`.*

#### `engine.set_player_params(t: table)`

```text
engine.set_player_params{ walk = 4.3, sprint = 7, sneak = 1.3, fly = 10.9, fly_sprint = 21.6, fly_vertical = 7.5,
  fly_glide = 12, jump = 8, gravity = 22, water_gravity = 4, water_drag = 0.85, swim_up = 4, swim_down = 3,
  surface_kick = 6.5, step_height = 0.6 }: the numbers behind how every player moves (PlayerMovement.h). Only the
fields you give change. Out-of-range values are cut to the allowed range. The server's values are sent to joined players,
so everybody moves the same way. Returns the values now in force. (mods/base/player_params.lua sets the game's defaults.)
```

*Defined in `ServerLuaApi.h`.*

#### `engine.set_player_password(password: string)`

```text
engine.set_player_password(password) - "" removes it. Only a hash is stored (settings.txt),
and it never leaves this PC: servers get a per-server challenge answer instead (Auth.h),
which protects your name there (Settings > Player) and is no use on any other server.
```

*Defined in `EngineLua.cpp`.*

#### `engine.set_player_physics(name: string, [t: table])`

```text
engine.set_player_physics(name, { speed = 1, jump = 1, gravity = 1, swim = 1 }): multipliers for how that player moves
(the effects library uses it). Missing fields are 1. Works for the host / single player and for joined players.
```

*Defined in `ServerLuaApi.h`.*

#### `engine.set_player_position(x: number, y: number, z: number)`

```text
engine.set_player_position(x, y, z) -> true; false when joined to a server
```

*Defined in `EngineLua.cpp`.*

#### `engine.set_pvp(t: table)`

```text
engine.set_pvp{ reach = 4.5, min_interval = 0.25 }: how far a player can hit (blocks) and the least time between
one player's hits (seconds). Whether a hit does anything is on_player_hit's business.
```

*Defined in `ServerLuaApi.h`.*

#### `engine.set_server_setting(id: string, value: string)`

```text
engine.set_server_setting(id, value) -> true, or false + error. Applies straight away
while hosting (the port only next time you host).
```

*Defined in `EngineLua.cpp`.*

#### `engine.set_shader_pack(id: string)`

```text
engine.set_shader_pack(id) -> true, or false + the reason (a compile error). "" = none. Applies at once.
(the player's choice, like the lighting: only a click in Settings changes it - mods can't, a server's included)
```

*Defined in `EngineLua.cpp`.*

#### `engine.set_shader_pack_option(id: string, value: number)`

```text
engine.set_shader_pack_option(id, value): changes it at once (from a click in Settings, like set_shader_pack)
```

*Defined in `EngineLua.cpp`.*

#### `engine.set_shared(key: string, value: string)`

```text
engine.set_shared(key, value) -> true; false when joined (only the server sets them)
```

*Defined in `EngineLua.cpp`.*

#### `engine.set_skin([name: string])`

```text
engine.set_skin(name or nil) -> true, or false when there is no such skin;  engine.import_skin(path) -> name, or nil and why
```

*Defined in `EngineLua.cpp`.*

#### `engine.set_smooth_lighting(on: boolean)`

```text
engine.set_smooth_lighting(on) / engine.set_ambient_occlusion(on): how chunks are shaded
(both on by default). Every chunk is redrawn.
```

*Defined in `EngineLua.cpp`.*

#### `engine.set_storage(...)`

*Defined in `EngineCore.h`.*

#### `engine.set_sun_texture(path: string)`

*Defined in `EngineLua.cpp`.*

#### `engine.set_texture_pack(id: string)`

```text
engine.set_texture_pack(id) -> true, or false + reason. "" = default. Applies immediately.
```

*Defined in `EngineLua.cpp`.*

#### `engine.set_texture_packs(list: table)`

```text
engine.set_texture_packs({ id,... }) -> true, or false + reason: several at once, the first one wins. {} = default.
```

*Defined in `EngineLua.cpp`.*

#### `engine.set_texture_replacement(texture: string, [other: string])`

```text
engine.set_texture_replacement(texture, other): the same for a creature's skin
```

*Defined in `EngineLua.cpp`.*

#### `engine.set_third_person_crosshair(on: boolean)`

```text
engine.set_third_person_crosshair(on): whether the crosshair shows with the camera behind the player (on)
showing that item some other way, such as a small map in the corner)
```

*Defined in `EngineLua.cpp`.*

#### `engine.set_third_person_item(on: boolean, [r: string], [l: string])`

```text
engine.set_third_person_item(on [, right_bone [, left_bone]]): show what's held in the
player model's hand in F5 (default on), and which bone is the hand (its bottom end)
```

*Defined in `EngineLua.cpp`.*

#### `engine.set_title_labels(labels: table)`

```text
engine.set_title_labels({ singleplayer = "...", multiplayer =..., settings =..., credits =...,
  quit =..., texturepacks =..., mods =... }): the words on the title screen's buttons
  (what the language support, lang.lua, uses). Names not given keep their text.
```

*Defined in `EngineLua.cpp`.*

#### `engine.set_ui_setting(key: string, [value: string])`

```text
engine.set_ui_setting(key, value) (nil removes it). Keys: a-z, 0-9, _ (up to 32);
```

*Defined in `EngineLua.cpp`.*

#### `engine.set_video_setting(id: string, value: integer)`

```text
engine.set_video_setting(id, value) -> true, or false + reason. Applies immediately.
```

*Defined in `EngineLua.cpp`.*

#### `engine.set_voice_output_device(name: string)`

```text
engine.set_voice_output_device(name) -> true, or false + why. "" = the game's own device. Remembered.
```

*Defined in `EngineLua.cpp`.*

#### `engine.set_waterlogged(x: integer, y: integer, z: integer, on: boolean)`

```text
engine.set_waterlogged(x, y, z, bool) -> true if it changed
```

*Defined in `BlockStateLua.h`.*

#### `engine.set_world_mod(worldName: string, id: string, [on: boolean])`

```text
engine.set_world_mod(world, id, on) -> true, or false + reason. on = true / false, or
  nil to follow the game's default again. Used the next time the world is opened.
```

*Defined in `EngineLua.cpp`.*

#### `engine.set_worn(slot: string, [texture: string])`

```text
engine.set_worn("head", "iron_layer_1.png")    this player wears that picture on the head ("" or nil takes it off)
```

*Defined in `Equipment.h`.*

#### `engine.show_ghost(key: string, on: boolean)`

```text
engine.show_ghost(key, on) hides or shows it without losing it. engine.has_ghost(key): a see-through copy of a region (Ghost.h), in this game only: placing a build, seen moving and turning
```

*Defined in `EngineLua.cpp`.*

#### `engine.start_game()`

*Defined in `EngineLua.cpp`.*

#### `engine.start_server_profile(profile: string)`

```text
engine.start_server_profile(name) -> true, or false + error (opens the server's window)
```

*Defined in `EngineLua.cpp`.*

#### `engine.stop_hosting()`

*Defined in `EngineLua.cpp`.*

#### `engine.stop_server_profile(profile: string)`

*Defined in `EngineLua.cpp`.*

#### `engine.swing_hand()`

```text
engine.swing_hand(): play the hand swing (e.g. when a mod's item is used)
```

*Defined in `EngineLua.cpp`.*

#### `engine.take_dropped_package()`

```text
engine.take_dropped_package() -> path or nil: a.bsmod dropped on the window (once)
```

*Defined in `EngineLua.cpp`.*

#### `engine.take_world_error()`

```text
engine.take_world_error() -> why the last world was closed or couldn't be opened, once
  (e.g. its world generator failed), else nil
```

*Defined in `EngineLua.cpp`.*

#### `engine.teleport_player(name: string, x: number, y: number, z: number)`

*Defined in `ServerLuaApi.h`.*

#### `engine.tick_control(t: table)`

*Defined in `BlockUpdates.h`.*

#### `engine.tick_info()`

*Defined in `BlockUpdates.h`.*

#### `engine.update_limits(t: table)`

*Defined in `BlockUpdates.h`.*

#### `engine.update_neighbors(x: integer, y: integer, z: integer)`

*Defined in `BlockUpdates.h`.*

#### `engine.without_updates(fn: function,...)`

*Defined in `BlockUpdates.h`.*

#### `engine.write_schematic_file(name: string, text: string)`

```text
engine.write_schematic_file(name, text) -> true, path  (or false, why): schematics/<game>/<name>.json, the
one place a mod may write a file, so a build can be shared or shipped with a game
```

*Defined in `EngineLua.cpp`.*


## Entity methods

#### `self:add_velocity(x, y, z)`

*Defined in `EntityLua.h`.*

#### `self:attach_to(parent, x, y, z, follow_yaw)`

```text
Attach to another entity (it then rides along; offset x = forwards, y = up, z = right, turned with the parent). detach() frees it.
```

*Defined in `EntityLua.h`.*

#### `self:can_see(x, y, z)`

```text
Can it see that point? (a ray from its eyes through the blocks)
```

*Defined in `EntityLua.h`.*

#### `self:can_see_player(name)`

```text
Can it see that player's head?
```

*Defined in `EntityLua.h`.*

#### `self:damage(amount, attacker)`

```text
Hurts it like a hit (red flash, knockback away from the attacker if given); 0 health = it dies
```

*Defined in `EntityLua.h`.*

#### `self:detach()`

*Defined in `EntityLua.h`.*

#### `self:distance_to(x, y, z)`

*Defined in `EntityLua.h`.*

#### `self:find_land(radius)`

```text
The nearest dry land it can get to (x, y, z), or nil. (wander already heads there when it's
in water.)
```

*Defined in `EntityLua.h`.*

#### `self:get_animation()`

*Defined in `EntityLua.h`.*

#### `self:get_attached()`

*Defined in `EntityLua.h`.*

#### `self:get_children()`

*Defined in `EntityLua.h`.*

#### `self:get_dimension()`

*Defined in `EntityLua.h`.*

#### `self:get_health()`

```text
Health
```

*Defined in `EntityLua.h`.*

#### `self:get_held_item()`

*Defined in `EntityLua.h`.*

#### `self:get_hitbox_scale()`

*Defined in `EntityLua.h`.*

#### `self:get_max_health()`

*Defined in `EntityLua.h`.*

#### `self:get_model()`

*Defined in `EntityLua.h`.*

#### `self:get_offhand_item()`

*Defined in `EntityLua.h`.*

#### `self:get_pos()`

```text
Where it is, and moving it
```

*Defined in `EntityLua.h`.*

#### `self:get_rotation()`

*Defined in `EntityLua.h`.*

#### `self:get_scale()`

*Defined in `EntityLua.h`.*

#### `self:get_velocity()`

*Defined in `EntityLua.h`.*

#### `self:get_worn(slot)`

*Defined in `EntityLua.h`.*

#### `self:get_yaw()`

*Defined in `EntityLua.h`.*

#### `self:go_to(x, y, z, speed)`

```text
Finds a way there (round trees and walls, up 1-block steps, never through gaps it can't
fit) and follows it. Fine to call every tick: it only plans again when the goal moves.
Returns false if there's no way at all.
```

*Defined in `EntityLua.h`.*

#### `self:is_alive()`

*Defined in `EntityLua.h`.*

#### `self:is_blocked()`

```text
Walked into something it couldn't step or jump over (this tick)
```

*Defined in `EntityLua.h`.*

#### `self:is_in_water()`

*Defined in `EntityLua.h`.*

#### `self:is_moving()`

*Defined in `EntityLua.h`.*

#### `self:is_on_ground()`

*Defined in `EntityLua.h`.*

#### `self:look_at(x, z)`

```text
Turns to face a point (yaw only)
```

*Defined in `EntityLua.h`.*

#### `self:nearest_player(max)`

```text
Nearby players and entities
```

*Defined in `EntityLua.h`.*

#### `self:path_state()`

```text
"following", "arrived", "partial" (got as near as it could), "stuck" or "none"
```

*Defined in `EntityLua.h`.*

#### `self:remove()`

*Defined in `EntityLua.h`.*

#### `self:set_animation(name, speed, loop)`

```text
Looks
```

*Defined in `EntityLua.h`.*

#### `self:set_bone_rotation(bone, x, y, z)`

```text
Turns one bone of the model by this much (degrees), on top of whatever animation plays; 0, 0, 0 lets go
```

*Defined in `EntityLua.h`.*

#### `self:set_dimension(dim, x, y, z)`

*Defined in `EntityLua.h`.*

#### `self:set_glowing(on)`

```text
A colour washed over the model, each 0..1; a = how much (1, 1, 1, 0.7 is a white flash). a = 0 or nothing takes it off.
```

*Defined in `EntityLua.h`.*

#### `self:set_health(h)`

*Defined in `EntityLua.h`.*

#### `self:set_held_item(item)`

*Defined in `EntityLua.h`.*

#### `self:set_hitbox_scale(f)`

*Defined in `EntityLua.h`.*

#### `self:set_max_drop(blocks)`

```text
self:set_max_drop(blocks): how far down its paths will jump (nil: the type's own max_drop, 3 unless it says)
```

*Defined in `EntityLua.h`.*

#### `self:set_model(model, texture)`

```text
A model / texture just for this one (file names like the type's own; nil keeps what it has, "" goes back to the type's)
```

*Defined in `EntityLua.h`.*

#### `self:set_nametag(text)`

*Defined in `EntityLua.h`.*

#### `self:set_offhand_item(item)`

```text
the other hand: "item@bone", where bone is the model's arm that does not hold the first item
```

*Defined in `EntityLua.h`.*

#### `self:set_persistent(on)`

```text
self:set_persistent(true): a mob that would despawn stays, and is saved with the world
```

*Defined in `EntityLua.h`.*

#### `self:set_pos(x, y, z)`

*Defined in `EntityLua.h`.*

#### `self:set_rotation(pitch, roll)`

*Defined in `EntityLua.h`.*

#### `self:set_scale(f, hitbox)`

```text
Per-instance look: a size factor on the model (0.5 = a baby; the hitbox stays the type's), and a tilt in degrees
set_scale(f, true) scales the hitbox too (a baby is smaller to hit and fits through gaps); set_scale(f) only the model
```

*Defined in `EntityLua.h`.*

#### `self:set_tint(r, g, b, a)`

*Defined in `EntityLua.h`.*

#### `self:set_velocity(x, y, z)`

*Defined in `EntityLua.h`.*

#### `self:set_worn(slot, picture)`

*Defined in `EntityLua.h`.*

#### `self:set_yaw(deg)`

*Defined in `EntityLua.h`.*

#### `self:set_pushable(on: boolean)`

`false`: players and mobs bumping into this entity no longer move it (a mount while it is ridden, for example). `true` puts that back.

#### `self:stop()`

*Defined in `EntityLua.h`.*

#### `self:walk(speed)`

```text
Walks forward (the way it faces) at `speed` blocks/s; 0 stops. Jumps 1-block steps.
```

*Defined in `EntityLua.h`.*

#### `self:walk_to(x, z, speed, near)`

```text
Turns towards a point and walks there; true once it's within `near` blocks
```

*Defined in `EntityLua.h`.*

#### `self:wander(radius, speed)`

```text
Walks to a random spot it can reach within `radius` blocks; false if none was found
```

*Defined in `EntityLua.h`.*


## `entities`

#### `entities.apply(slot, name, level)`

*Defined in `ToolsLua.h`.*

#### `entities.can_apply(target, name, level)`

*Defined in `ToolsLua.h`.*

#### `entities.can_apply_meta(meta, tool_name, name, level)`

*Defined in `ToolsLua.h`.*

#### `entities.clear(slot)`

*Defined in `ToolsLua.h`.*

#### `entities.damage_player(name, amount, reason)`

```text
entities.damage_player(name, amount [, reason]), entities.drop_item(item, count, x, y, z)
```

*Defined in `EntityLua.h`.*

#### `entities.describe(slot)`

*Defined in `ToolsLua.h`.*

#### `entities.drop_item(item, count, x, y, z)`

*Defined in `EntityLua.h`.*

#### `entities.exists(name)`

*Defined in `ToolsLua.h`.*

#### `entities.find_path(name, x1, y1, z1, x2, y2, z2)`

*Defined in `EntityLua.h`.*

#### `entities.get(name)`

```text
entities.get(id), entities.get_all([name]), entities.in_radius(x, y, z, r [, name])
```

*Defined in `ToolsLua.h`.*

#### `entities.get_all(name)`

*Defined in `EntityLua.h`.*

#### `entities.get_attack_damage(item, player)`

```text
entities.get_attack_damage(item, player) -> damage   (replace it to change weapons)
```

*Defined in `EntityLua.h`.*

#### `entities.get_data(slot, name, key)`

*Defined in `ToolsLua.h`.*

#### `entities.get_players()`

```text
entities.get_players() -> { {name=, x=, y=, z=},... }
```

*Defined in `EntityLua.h`.*

#### `entities.harvest_bonus(slot)`

*Defined in `ToolsLua.h`.*

#### `entities.has(slot, name)`

*Defined in `ToolsLua.h`.*

#### `entities.has_type(tool_name, slot, kind)`

*Defined in `ToolsLua.h`.*

#### `entities.in_radius(x, y, z, r, name)`

*Defined in `EntityLua.h`.*

#### `entities.items_near(x, y, z, r)`

```text
The dropped items lying within r: { { id =, item =, count =, x =, y =, z = },... } (the authority only)
```

*Defined in `EntityLua.h`.*

#### `entities.level(slot, name)`

*Defined in `ToolsLua.h`.*

#### `entities.line_of_sight(x1, y1, z1, x2, y2, z2)`

*Defined in `EntityLua.h`.*

#### `entities.list(tool_name)`

*Defined in `ToolsLua.h`.*

#### `entities.move_box(dimension, x, y, z, width, height, dx, dy, dz, step)`

```text
A walkable route for a kind of entity: { {x=,y=,z=},... } and whether it reaches the end
Moves a free box through the blocks (the physics library uses it): feet position, width, height, the move, and the
ledge height it climbs. Returns the new position and what stopped it.
```

*Defined in `EntityLua.h`.*

#### `entities.nearest_player(x, y, z, max)`

```text
entities.nearest_player(x, y, z [, max]) -> name, x, y, z, distance
```

*Defined in `EntityLua.h`.*

#### `entities.of(slot)`

*Defined in `ToolsLua.h`.*

#### `entities.read(meta)`

```text
the stack's data text <-> { name = level }
```

*Defined in `ToolsLua.h`.*

#### `entities.register(name, def)`

```text
entities.register(name, def)        a kind of mob (hitbox, health, model, on_step,...)
The friendly API
```

*Defined in `EntityLua.h`.*

#### `entities.register_on_apply(fn)`

*Defined in `ToolsLua.h`.*

#### `entities.remove(slot, name)`

*Defined in `ToolsLua.h`.*

#### `entities.roll(tool_name, power, random)`

```text
What an enchanting table could offer for a tool at a given power: enchantments that fit, picked by weight, each at the
highest level whose cost the power covers. `random` is a function(n) -> 1..n (math.random by default).
```

*Defined in `ToolsLua.h`.*

#### `entities.roman(n)`

*Defined in `ToolsLua.h`.*

#### `entities.set_data(slot, name, key, value)`

*Defined in `ToolsLua.h`.*

#### `entities.spawn(name, x, y, z, data)`

```text
entities.spawn(name, x, y, z [, data]) -> self    (the authority only; nil elsewhere)
```

*Defined in `EntityLua.h`.*

#### `entities.take_item(id)`

```text
Takes one of a dropped item away (a mob picking it up)
```

*Defined in `EntityLua.h`.*

#### `entities.title(name, level)`

*Defined in `ToolsLua.h`.*

#### `entities.types_of(tool_name, slot)`

```text
The types a tool counts as: its own, changed by enchantments with sets_type / adds_types (in name order)
```

*Defined in `ToolsLua.h`.*

#### `entities.with(meta, name, level)`

*Defined in `ToolsLua.h`.*


## `world`

#### `world.get_cave_settings()`

*Defined in `EngineLua.cpp`.*

#### `world.get_caves_enabled()`

*Defined in `EngineLua.cpp`.*

#### `world.get_falling_blocks()`

```text
world.get_falling_blocks() -> { { name, x, y, z },... }: sand, gravel... in the air now.
```

*Defined in `EngineLua.cpp`.*

#### `world.get_loaded_chunks()`

*Defined in `EngineLua.cpp`.*

#### `world.get_pending_chunks()`

*Defined in `EngineLua.cpp`.*

#### `world.get_render_distance()`

*Defined in `EngineLua.cpp`.*

#### `world.set_cave_settings(t: table)`

```text
world.set_cave_settings({ tunnels = true, tunnel_frequency = 1, tunnel_width = 1, ravines = true,
  ravine_frequency = 1, caverns = true, cavern_size = 1, noodles = true, lava_level = 10, max_y = 200 })
```

*Defined in `EngineLua.cpp`.*

#### `world.set_caves_enabled(on: boolean)`

```text
world.set_caves_enabled(false) turns off the built-in caves (e.g. if your mapgen makes its own)
```

*Defined in `EngineLua.cpp`.*

#### `world.set_load_budget(ms: number)`

*Defined in `EngineLua.cpp`.*

#### `world.set_mesh_budget(ms: number)`

*Defined in `EngineLua.cpp`.*

#### `world.set_render_distance(chunks: integer)`

*Defined in `EngineLua.cpp`.*


## `ui`

#### `ui.draw_button(x: number, y: number, w: number, h: number, [state: string], [danger: boolean])`

```text
ui.draw_button(x, y, w, h [, state [, danger]]) -> true if drawn: the game's button picture
  (menu/button.png, else mods/base/menu/button.png, else the engine's built-in one),
  9-slice, like the title screen. state: "normal", "hover", "disabled" or "selected".
  danger = true tints it red (delete buttons). Draw the label on top yourself.
```

*Defined in `EngineLua.cpp`.*

#### `ui.draw_image(path: string, x: number, y: number, w: number, h: number,...)`

```text
ui.draw_image(path, x, y, w, h, { u0, v0, u1, v1, tint = {r, g, b [, a]}, alpha,
                                  rotation = degrees (around the centre), flip_x, flip_y })
  A picture (png/jpg) on screen, in pixels. u0..v1 pick part of the image (0..1), e.g. one
  icon from a sheet. Found in the mod's folder / textures/ like block textures.
```

*Defined in `EngineLua.cpp`.*

#### `ui.draw_model_preview(x: number, y: number, w: number, h: number, yaw: number, model: string, [texture: string], [height: number])`

```text
ui.draw_model_preview(x, y, w, h, yaw, model [, texture [, height]])  any model (a mob, a vehicle...) turned in 3D inside
  that rectangle. `height` = how tall the model is in pixels, to frame it (32 = a person). false = it did not load.
```

*Defined in `EngineLua.cpp`.*

#### `ui.draw_player_preview(x: number, y: number, w: number, h: number, yaw: number, [skin: string], [look: table])`

```text
ui.draw_player_preview(x, y, w, h, yaw [, skin])   The player model (g_PlayerModel) in 3D inside that rectangle, turned `yaw` degrees
  about its own vertical axis (0 = facing the viewer), wearing the skin in skins/<skin>.png (nil = the skin you wear, "" = the model's own).
  Optional 7th argument { head_yaw = degrees, head_pitch = degrees (+ = looks down) } turns the head on top of that (like Minecraft's inventory model following the mouse).
  The same table takes `worn`, to dress the model (Equipment.h: the game's armour models, and accessories):
    worn = true                               what this player wears (engine.set_worn)
    worn = { head = "iron_layer_1.png",... } these pictures instead, by slot (an armour stand, "try it on")
  Without `worn` the model is shown undressed.
  Works on the title screen and in menus. Returns false when the game has no player model. Turn it with the clock for a spinning preview:
  ui.draw_player_preview(x, y, w, h, ui.get_time() * 40)
```

*Defined in `EngineLua.cpp`.*

#### `ui.draw_server_icon(address: string, x: number, y: number, size: number)`

```text
ui.draw_server_icon(address, x, y, size) -> true if drawn, false if that server has no icon
```

*Defined in `EngineLua.cpp`.*

#### `ui.draw_text(text: string, x: number, y: number,...)`

```text
ui.draw_text(text, x, y, r, g, b)                    (old style, scale 1)
```

*Defined in `EngineLua.cpp`.*

#### `ui.get_button_text_color([hovered: boolean])`

```text
ui.get_button_text_color([hovered]) -> r, g, b: the label colour the game asked for in game.conf
```

*Defined in `EngineLua.cpp`.*

#### `ui.get_font()`

*Defined in `EngineLua.cpp`.*

#### `ui.get_image_size(path: string)`

```text
ui.get_image_size(path) -> width, height in pixels (nil if it can't be loaded)
```

*Defined in `EngineLua.cpp`.*

#### `ui.get_mouse()`

```text
ui.get_mouse() -> x, y, left_down, right_down   (framebuffer pixels, same as clicks)
```

*Defined in `EngineLua.cpp`.*

#### `ui.get_mouse_pos()`

*Defined in `EngineLua.cpp`.*

#### `ui.load_font(file: string)`

```text
ui.load_font(file) -> handle (1, 2,...) or nil, "why": a TrueType (.ttf /.otf) file from the game's folder or the mod's folder
  (fonts/MyFont.ttf). The same file gives the same handle. ui.set_font(handle) makes ui.draw_text / text_width / text_height
  use it from now on; ui.set_font() (or 0) goes back to the main font (the game's `font =` in game.conf, else the engine's).
  ui.get_font() -> the handle in use (0 = the main font). Draw with the font you want, then set it back.
```

*Defined in `EngineLua.cpp`.*

#### `ui.set_font([handle: integer])`

*Defined in `EngineLua.cpp`.*

#### `ui.skin_image(who: string)`

```text
ui.skin_image(name) -> path, w, h   A player's skin as a picture for ui.draw_image (nil if unknown). Yours, other
  players' (multiplayer), or the game's own skin when they have none. The face is the part (8,8)-(16,16) of a 64 wide
  skin, the hat layer (40,8)-(48,16): see player_list.lua.
```

*Defined in `EngineLua.cpp`.*

#### `ui.text_height([scale: number])`

```text
ui.text_height(scale)     -> height of capital letters above the baseline, in pixels.
```

*Defined in `EngineLua.cpp`.*

#### `ui.text_width(text: string, [scale: number])`

```text
ui.text_width(text, scale) -> exact width in pixels that ui.draw_text will use.
Menus should measure with these instead of guessing letter sizes.
```

*Defined in `EngineLua.cpp`.*

#### `ui.world_thumbnail(worldName: string)`

```text
ui.world_thumbnail(world) -> a path for ui.draw_image (the world's thumbnail.png), or nil
  if it has none. A newer picture (the world was played since) is loaded fresh.
```

*Defined in `EngineLua.cpp`.*


## `menu`

#### `menu.get_active_game()`

*Defined in `EngineLua.cpp`.*

#### `menu.get_games()`

*Defined in `EngineLua.cpp`.*

#### `menu.get_menu_games()`

```text
menu.get_menu_games() -> the games as the title screen lists them (the order menu.select_game uses):
  { { folder, title, author, description, header (logo picture path or ""), icon, has_panorama, splashes },... }
```

*Defined in `EngineLua.cpp`.*

#### `menu.select_game(index: integer)`

```text
menu.select_game(index) -> true: pick a game on the title screen (the index in menu.get_menu_games())
```

*Defined in `EngineLua.cpp`.*

#### `menu.set_active_game(folderName: string)`

*Defined in `EngineLua.cpp`.*


## `chat`

#### `chat.register_command(name: string, usage: string, description: string)`

*Defined in `EngineLua.cpp`.*

#### `chat.send_parts(parts: table)`

One chat message made of pieces `{ text, color = {r,g,b}, click = { action, value }, hover }`. Click actions: `open_url`, `run_command`, `suggest_command`, `copy_to_clipboard`.

#### `chat.send(text: string, [r: number], [g: number], [b: number])`

*Defined in `EngineLua.cpp`.*


## `hotbar`

#### `hotbar.clear_cooldown([item: string])`

```text
hotbar.clear_cooldown(item). While it runs the item cannot be used or placed and its hotbar slot shows a grey sweep.
```

*Defined in `EngineLua.cpp`.*

#### `hotbar.get_active_slot()`

*Defined in `EngineLua.cpp`.*

#### `hotbar.get_cooldown(item: string)`

*Defined in `EngineLua.cpp`.*

#### `hotbar.get_offhand()`

```text
hotbar.get_offhand() -> name, count, meta   ("" and 0 when empty)
The offhand: one more stack, held in the other hand (the Swap Hands key moves it with the active slot's).
Right-click uses the offhand when the main hand has nothing to do with it (empty, or a tool that neither places nor has a use).
```

*Defined in `EngineLua.cpp`.*

#### `hotbar.get_offhand_rect(W: number, H: number)`

```text
hotbar.get_offhand_rect(W, H) -> x, y, size  where its slot is drawn (it is only drawn while something is in it)
```

*Defined in `EngineLua.cpp`.*

#### `hotbar.get_rect(W: number, H: number)`

```text
hotbar.get_rect(W, H) -> x, y, w, h: where the bar is drawn (pixels, top-left), so HUD
mods can put hearts and hunger right above it
```

*Defined in `EngineLua.cpp`.*

#### `hotbar.get_size()`

*Defined in `EngineLua.cpp`.*

#### `hotbar.get_slot(slotIndex: integer)`

```text
hotbar.get_slot(slot) -> name, count, meta   ("" and 0 when empty)
```

*Defined in `EngineLua.cpp`.*

#### `hotbar.get_slot_block(slotIndex: integer)`

*Defined in `EngineLua.cpp`.*

#### `hotbar.get_slot_count()`

*Defined in `EngineLua.cpp`.*

#### `hotbar.get_slot_meta(slotIndex: integer)`

```text
hotbar.get_slot_meta(slot) -> text ("" when none),  hotbar.set_slot_meta(slot, text)
```

*Defined in `EngineLua.cpp`.*

#### `hotbar.is_creative_open()`

*Defined in `EngineLua.cpp`.*

#### `hotbar.set_active_slot(slotIndex: integer)`

*Defined in `EngineLua.cpp`.*

#### `hotbar.set_cooldown(item: string, seconds: number)`

```text
Item cooldowns (ItemCooldowns.h): hotbar.set_cooldown(item, seconds) starts one (0 ends it), hotbar.get_cooldown(item) -> left, total,
```

*Defined in `EngineLua.cpp`.*

#### `hotbar.set_creative_open(open: boolean)`

```text
hotbar.set_creative_open(on): opens or closes the creative inventory, freeing the mouse
while it (or a mod's screen) is open. The survival inventory uses it to go back to it.
```

*Defined in `EngineLua.cpp`.*

#### `hotbar.set_offhand(blockName: string, [count: integer], [meta: string])`

```text
hotbar.set_offhand(name [, count [, meta]]) name "" or "air" empties it
```

*Defined in `EngineLua.cpp`.*

#### `hotbar.set_position(x: number, y: number)`

*Defined in `EngineLua.cpp`.*

#### `hotbar.set_selected_texture(path: string)`

*Defined in `EngineLua.cpp`.*

#### `hotbar.set_size(size: integer)`

*Defined in `EngineLua.cpp`.*

#### `hotbar.set_slot(slotIndex: integer, blockName: string, [count: integer], [meta: string])`

```text
hotbar.set_slot(slot, name [, count])  - name "" or "air" clears the slot
Left out, the stack keeps its data if it is still the same item.
```

*Defined in `EngineLua.cpp`.*

#### `hotbar.set_slot_meta(slotIndex: integer, meta: string)`

*Defined in `EngineLua.cpp`.*

#### `hotbar.set_slot_size(size: number)`

*Defined in `EngineLua.cpp`.*

#### `hotbar.set_texture(path: string)`

*Defined in `EngineLua.cpp`.*

#### `hotbar.set_texture_scale(s: number)`

*Defined in `EngineLua.cpp`.*

#### `hotbar.swap_offhand()`

```text
hotbar.swap_offhand()                       the active slot's stack <-> the offhand's
```

*Defined in `EngineLua.cpp`.*

#### `hotbar.toggle_creative()`

```text
(frees the mouse while it's open and captures it again after, like the inventory key)
```

*Defined in `EngineLua.cpp`.*


## `sound`

#### `sound.exists(name: string)`

*Defined in `EngineLua.cpp`.*

#### `sound.fade(h: integer, gain: number, [seconds: number])`

```text
sound.fade(handle, gain, seconds): to 0 stops it at the end
```

*Defined in `EngineLua.cpp`.*

#### `sound.get_music()`

*Defined in `EngineLua.cpp`.*

#### `sound.get_volume(group: string)`

*Defined in `EngineLua.cpp`.*

#### `sound.is_available()`

*Defined in `EngineLua.cpp`.*

#### `sound.is_playing(h: integer)`

*Defined in `EngineLua.cpp`.*

#### `sound.play(name: string, [opts: table])`

```text
sound.play(name [, { pos = {x,y,z}, gain, pitch, loop, group, max_distance }]) -> handle / nil
  name: "my_mod_click" plays my_mod_click.ogg/.wav (or a random.1/.2/... variant)
  from any mod's folder or sounds/ folder. With `pos` it's heard from that place.
  group: "effects" (default), "ambient", "music" or "ui" - each has its own volume.
```

*Defined in `EngineLua.cpp`.*

#### `sound.play_music(name: string, [opts: table])`

```text
sound.play_music(name [, { fade = 2, loop = false, gain = 1 }]) - streamed, crossfades
```

*Defined in `EngineLua.cpp`.*

#### `sound.set_gain(h: integer, gain: number)`

*Defined in `EngineLua.cpp`.*

#### `sound.set_pitch(h: integer, pitch: number)`

*Defined in `EngineLua.cpp`.*

#### `sound.set_position(h: integer, x: number, y: number, z: number)`

*Defined in `EngineLua.cpp`.*

#### `sound.set_volume(group: string, v: number)`

```text
sound.set_volume(group, 0..1) / sound.get_volume(group): "master", "music", "effects",
  "ambient", "ui" (the Settings sliders change the same values)
```

*Defined in `EngineLua.cpp`.*

#### `sound.stop(h: integer)`

*Defined in `EngineLua.cpp`.*

#### `sound.stop_music([fade: number])`

*Defined in `EngineLua.cpp`.*


## `particles`

#### `particles.add_spawner(def: table)`

```text
particles.add_spawner{...the same, plus rate = 10 (a second), time = 0 (seconds, 0 =
    until removed), follow_player = false, life = {min, max}, size = {min, max} } -> id
```

*Defined in `EngineLua.cpp`.*

#### `particles.count()`

*Defined in `EngineLua.cpp`.*

#### `particles.line(def: table)`

```text
particles.line{ from = {x,y,z}, to = {x,y,z}, step = 0.5,...the same as spawn }: one particle every `step` blocks along the line
  (a fast meteor or arrow leaves an unbroken trail instead of one puff per frame). At most 400 per call.
```

*Defined in `EngineLua.cpp`.*

#### `particles.register_ambient(def: table)`

```text
particles.register_ambient{ nodenames = {...}, action = function(x, y, z, block) end }:
    blocks near the player are picked at random every frame (Minecraft's "animate
    tick": each block within 16 about 3 times a second); action runs for these kinds,
    e.g. torches puffing smoke, lava popping. Particles never leave this game.
```

*Defined in `EngineLua.cpp`.*

#### `particles.remove_spawner(id: integer)`

```text
particles.remove_spawner(id)
```

*Defined in `EngineLua.cpp`.*

#### `particles.spawn(def: table)`

```text
particles.spawn{ pos = {x,y,z}, velocity = {x,y,z}, gravity = 12 (or acceleration = {x,y,z}),
    drag = 0, life = 1, size = 0.1, size_end, color = "#ff8800" / {r,g,b}, color_end,
    texture = "particle_flame.png" (or { frames... } played over its life), or
    block = "stone" (bits of that block), glow = false, collide = true, bounce = false,
    sky = false (true: for far-away / high-up effects - meteors, storm clouds: no distance fog, always bright, its own
    3000-particle budget so weather cannot starve it, never smaller than min_pixels = 2 on screen, size up to 64, speed up to 600),
    amount = 1, spread = {x,y,z} (random around pos), velocity_spread = {x,y,z} }
```

*Defined in `EngineLua.cpp`.*


## `sky`

#### `sky.add_light(x: number, y: number, z: number, r: number, g: number, b: number, radius: number, intensity: number)`

```text
Moving lights (not tied to a block): sky.add_light(x, y, z, r, g, b, radius, intensity) -> id,
Up to 16 show at once. For lights that stay put, use a block with `light` instead.
```

*Defined in `EngineLua.cpp`.*

#### `sky.add_time(hours: number)`

```text
sky.add_time(hours): moves the clock on (or back, negative)
```

*Defined in `EngineLua.cpp`.*

#### `sky.clear_fog_color()`

```text
sky.clear_fog_color(): back to the fog the engine works out itself (after set_fog_color)
```

*Defined in `EngineLua.cpp`.*

#### `sky.clear_layers()`

*Defined in `EngineLua.cpp`.*

#### `sky.clear_light_wells()`

*Defined in `EngineLua.cpp`.*

#### `sky.clear_palette()`

*Defined in `EngineLua.cpp`.*

#### `sky.flash(strength: number, [seconds: number])`

```text
sky.flash(strength 0..1, seconds): a lightning flash
```

*Defined in `EngineLua.cpp`.*

#### `sky.get_aurora()`

```text
sky.get_aurora() -> the same fields, plus `shown` (the strength on screen mid-fade)
```

*Defined in `EngineLua.cpp`.*

#### `sky.get_bloom()`

```text
sky.get_bloom() -> on, strength, threshold   sky.get_bloom_params() -> table of everything
```

*Defined in `EngineLua.cpp`.*

#### `sky.get_bloom_params()`

*Defined in `EngineLua.cpp`.*

#### `sky.get_clock()`

```text
sky.get_clock(): "07:15", the time of day on a 24-hour clock
```

*Defined in `EngineLua.cpp`.*

#### `sky.get_day()`

```text
sky.get_day(): days since the world began (0 = the first; +1 at each midnight)
```

*Defined in `EngineLua.cpp`.*

#### `sky.get_day_length()`

*Defined in `EngineLua.cpp`.*

#### `sky.get_layers()`

*Defined in `EngineLua.cpp`.*

#### `sky.get_light()`

*Defined in `EngineLua.cpp`.*

#### `sky.get_light_wells()`

```text
sky.get_light_wells() -> table (strength, count, every look number); sky.clear_light_wells(); sky.reset_light_wells().
```

*Defined in `EngineLua.cpp`.*

#### `sky.get_moon_phase()`

*Defined in `EngineLua.cpp`.*

#### `sky.get_moon_size()`

*Defined in `EngineLua.cpp`.*

#### `sky.get_precipitation()`

```text
sky.get_precipitation() -> { type, intensity }
```

*Defined in `EngineLua.cpp`.*

#### `sky.get_rain_intensity()`

*Defined in `EngineLua.cpp`.*

#### `sky.get_stars()`

*Defined in `EngineLua.cpp`.*

#### `sky.get_sun_shafts()`

```text
sky.get_sun_shafts() -> table of everything; sky.reset_sun_shafts() -> the engine's defaults.
```

*Defined in `EngineLua.cpp`.*

#### `sky.get_time()`

*Defined in `EngineLua.cpp`.*

#### `sky.get_time_speed()`

*Defined in `EngineLua.cpp`.*

#### `sky.lightning_bolt(x: number, z: number, [topY: number], [seconds: number])`

```text
sky.lightning_bolt(x, z [, top_y [, seconds]]): a bolt from the clouds (or top_y) down to
the ground at x, z, flickering for `seconds` (0.45). Only drawn: no fire, no damage (mods
decide that on the server). Pair it with sky.flash for the light.
```

*Defined in `EngineLua.cpp`.*

#### `sky.move_light(id: integer, x: number, y: number, z: number, [r: number], [g: number], [b: number], [radius: number], [intensity: number])`

```text
sky.move_light(id, x, y, z [, r, g, b, radius, intensity]), sky.remove_light(id).
```

*Defined in `EngineLua.cpp`.*

#### `sky.remove_layer(id: string)`

```text
sky.remove_layer(id), sky.clear_layers(), sky.get_layers() -> { id,... }. Not saved: mods set them again when a world loads.
```

*Defined in `EngineLua.cpp`.*

#### `sky.remove_light(id: integer)`

*Defined in `EngineLua.cpp`.*

#### `sky.reset()`

*Defined in `EngineLua.cpp`.*

#### `sky.reset_bloom()`

```text
sky.reset_bloom() -> the engine's defaults
```

*Defined in `EngineLua.cpp`.*

#### `sky.reset_light_wells()`

*Defined in `EngineLua.cpp`.*

#### `sky.reset_sun_shafts()`

*Defined in `EngineLua.cpp`.*

#### `sky.set_ambient_color(r: number, g: number, b: number)`

*Defined in `EngineLua.cpp`.*

#### `sky.set_ambient_intensity(intensity: number)`

*Defined in `EngineLua.cpp`.*

#### `sky.set_aurora(arg: value)`

```text
sky.set_aurora(def): the aurora in this game's sky (like the rest of sky.*, what each
player's game shows; mods decide when and where). Fields, all optional - left out keeps
what's set:
  strength 0 = none.. 1 = strong (up to 2), fade = seconds to get there (default 0),
  colors = { low, high }: the bottom of the curtains and the top ("#rrggbb" or {r,g,b}),
  speed = 1 (how fast it ripples), size = 1 (how big its folds are), direction = 0
  (where it hangs, compass degrees: 0 north, 90 east), night_only = true,
  style = "smooth" (the default) or "pixel" (square sky pixels and flat steps of colour),
  pixels = 80 (the pixel style's grid: pixels across 90 degrees), haze = 1 (the soft glow
  round the curtains, 0..3), light = 1 (how much it lights the land below, 0..3).
A number is short for { strength = n }. Not saved: mods set it again when a world loads.
```

*Defined in `EngineLua.cpp`.*

#### `sky.set_block_light_strength(v: number)`

```text
sky.set_block_light_strength(v): how strong torches and other light sources are (default 1)
```

*Defined in `EngineLua.cpp`.*

#### `sky.set_bloom(arg: value, [threshold: number])`

```text
sky.set_bloom(strength [, threshold])  or  sky.set_bloom{ strength = 0.6, threshold = 0.75, up_weight = 0.8,... }:
how much bright things glow (default 0.6, 0..2) and how bright they must be (0..1, default 0.75) - when the
player has Bloom on (Settings; their Bloom Amount slider multiplies the strength). The table can change every
other number of the look too (all with defaults and ranges: mods/base/bloom.lua); only the fields you give
change; out-of-range values are clamped, NaN is ignored, unknown fields are reported once on the console.
```

*Defined in `EngineLua.cpp`.*

#### `sky.set_brightness(v: number)`

```text
sky.set_brightness(v): 0 = moody, 1 = bright, like Minecraft's brightness slider (default 0.35)
```

*Defined in `EngineLua.cpp`.*

#### `sky.set_celestial(v: number)`

```text
sky.set_celestial(v): how much of the sun, moon and stars shows (1 all, 0 none): bad weather hides them
```

*Defined in `EngineLua.cpp`.*

#### `sky.set_day_length(seconds: number)`

```text
sky.set_day_length(seconds): how long a whole day lasts (default 1200 = 20 minutes). sky.get_day_length()
```

*Defined in `EngineLua.cpp`.*

#### `sky.set_fog_color(r: number, g: number, b: number)`

*Defined in `EngineLua.cpp`.*

#### `sky.set_held_light(on: boolean)`

```text
sky.set_held_light(on): holding a light source lights up around the player (default on)
```

*Defined in `EngineLua.cpp`.*

#### `sky.set_layer(id: string, t: table)`

```text
sky.set_layer(id, def): a PICTURE in the sky, drawn over the sky and under the world (so mods can paint their own moons,
  planets, vortexes, a whole sky). Calling it again with the same id changes that layer (fields left out keep what is set).
  texture   = "textures/x.png" (found like any mod picture; required the first time)
  mode      = "sprite" (default: a picture of a set size in one place) or "dome" (an equirectangular picture wrapped round
              the whole sky: left edge = north, width = 360 degrees, top = straight up)
  direction = compass degrees (0 north = -z, 90 east = +x), elevation = degrees up   (sprite)
  size      = the sprite's width in degrees (default 24); aspect = width / height (default: the picture's)
  rotation  = degrees, spin = degrees per second (a dome turns round the sky)
  color     = tint ("#rrggbb" or {r,g,b}), strength = brightness (default 1)
  blend     = "add" (default: adds light, good for glows, stars, nebulae) or "alpha" (normal transparency: planets, silhouettes)
  pulse     = how much the brightness breathes (0..1), pulse_speed = radians per second
  frame_time = seconds per frame for a vertical strip of square frames (0 = first frame only)
  order     = drawing order, lowest first (default 0)
```

*Defined in `EngineLua.cpp`.*

#### `sky.set_light(level: number)`

```text
sky.set_light(level): sunlight on the world, 1 = normal, 0.5 = stormy, 0 = black
```

*Defined in `EngineLua.cpp`.*

#### `sky.set_light_wells(arg: value)`

```text
sky.set_light_wells{ strength = 1, wells = { {x=, y=, z=, radius=8, length=70, dir={dx,dy,dz}, phase=0, intensity=1},... },
                     gain =...,... }: volumetric shafts of coloured light that fall from a point (LightWells.h) -
a ceiling lens, a stained-glass window. Up to 12 wells; the list has to be refreshed at least every 3 seconds or the
beams switch off by themselves. Only the fields you give change (the look numbers are listed in mods/base/lightwells.lua).
```

*Defined in `EngineLua.cpp`.*

#### `sky.set_min_light(v: number)`

```text
sky.set_min_light(v): the darkest anything gets, 0..1 (default 0.02; 0 = pitch black caves)
---- Block light look (Light.h) ----
```

*Defined in `EngineLua.cpp`.*

#### `sky.set_moon_phase(phase: integer)`

*Defined in `EngineLua.cpp`.*

#### `sky.set_moon_size(s: number)`

```text
sky.set_moon_size(scale): the moon's size on screen, 1 = the usual (0.2.. 8)
```

*Defined in `EngineLua.cpp`.*

#### `sky.set_moon_textures(paths: table)`

*Defined in `EngineLua.cpp`.*

#### `sky.set_nebula(arg: value)`

```text
sky.set_nebula({ strength = 0..1, colors = { a, b }, scale = 1, speed = 1 }): soft drifting nebula clouds. strength 0 = off.
```

*Defined in `EngineLua.cpp`.*

#### `sky.set_palette(t: table)`

```text
sky.set_palette({ zenith, mid, horizon, below }): the sky's colours from straight up down to the horizon ("#rrggbb" or
  {r,g,b}); fields left out keep what is set. Replaces the day/night sky and the fog's idea of it (so distant land melts
  into the same colours). sky.clear_palette() goes back to the normal sky.
```

*Defined in `EngineLua.cpp`.*

#### `sky.set_precipitation(t: table)`

```text
sky.set_precipitation{ type = "rain"|"snow"|any, intensity = 0..1, fall_speed, size,
    length, sway, wind_x, wind_z, color = {r,g,b,a}, texture = "ash.png", radius,
    height, max_particles, streaks = bool, sheets = bool, tile }
  sheets = true (with a texture): a standing picture in every column round the camera, sliding down
  `type` starts from that preset; other fields change only what you give, so
  sky.set_precipitation{ intensity = 0.3 } just thins out the current rain.
  other = { type = "snow",... } and column = function(x, z, y) return type end: two kinds at once,
  each column (y = its top) getting the type the function names, or nothing for nil / false.
---- Weather effects (drawn by WeatherEffects; DECIDED by Lua, see mods/weather) ----
```

*Defined in `EngineLua.cpp`.*

#### `sky.set_rain_intensity(intensity: number)`

*Defined in `EngineLua.cpp`.*

#### `sky.set_sky_tint(r: number, g: number, b: number, a: number)`

```text
sky.set_sky_tint(r, g, b, a): colour laid over the sky (a = 0 off, 1 = all that colour)
```

*Defined in `EngineLua.cpp`.*

#### `sky.set_stars(density: number, [brightness: number], [size: number])`

```text
Stars: sky.set_stars(density, brightness, size). density 0..1 (default 0.06), brightness 0 = off (default 0.9),
size 0.3..2 (default 1)
```

*Defined in `EngineLua.cpp`.*

#### `sky.set_sun_color(r: number, g: number, b: number)`

*Defined in `EngineLua.cpp`.*

#### `sky.set_sun_intensity(intensity: number)`

*Defined in `EngineLua.cpp`.*

#### `sky.set_sun_shafts(arg: value)`

```text
sky.set_sun_shafts(strength): how much the air glows where sunlight gets through
(0 = none, default 0.5, up to 2) - when the player's lighting quality is High
the air glows; the table can also change every other number of the look (all of them, with defaults and ranges,
are listed in mods/base/sunshafts.lua). Only the fields you give change. Numbers outside the range are
clamped, NaN is ignored, an unknown field is reported once on the console.
```

*Defined in `EngineLua.cpp`.*

#### `sky.set_time(time: number, [forward: boolean])`

```text
sky.set_time(t [, forward]): forward = true moves on to the next time it's t (so the day
The time of day (DayTime.h): 0..1 - 0.25 midnight, 0.5 sunrise, 0.75 midday, 0 sunset.
sky.set_time jumps to that time (the clock keeps running from there). On a server the
server's clock wins: it's sent every few seconds (its own Lua or 'time set' change it).
count goes up, like Minecraft's /time set); without it, t on the same day
```

*Defined in `EngineLua.cpp`.*

#### `sky.set_time_speed(speed: number)`

```text
sky.set_time_speed(s): 1 normal, 2 twice as fast, 0 = time stands still. sky.get_time_speed()
```

*Defined in `EngineLua.cpp`.*

#### `sky.set_vortex(arg: value)`

```text
sky.set_vortex({ strength = 0..1, direction = compass degrees (0 north = -z, 90 east = +x), elevation = degrees up,
  size = degrees (its outer radius), colors = { arm, bright }, spin = 1 }): a black core with a bright rim and spiral arms.
```

*Defined in `EngineLua.cpp`.*


## `clouds`

#### `clouds.get()`

*Defined in `EngineLua.cpp`.*

#### `clouds.get_look(name: string)`

```text
clouds.get_look(name) -> table or nil; clouds.looks() -> sorted list of names
```

*Defined in `EngineLua.cpp`.*

#### `clouds.get_shape()`

*Defined in `EngineLua.cpp`.*

#### `clouds.looks()`

*Defined in `EngineLua.cpp`.*

#### `clouds.register_look(name: string, t: table)`

```text
clouds.register_look(name, { threshold, clump, darken, thickness, height, speed, cell_size, opacity,
    fade_start, fade_end, color = {r,g,b} | "#rrggbb", night_color =... }): a named look clouds.set_weather(name, seconds)
    fades to. Only the fields you give change (threshold: higher = fewer clouds, above 1 = none; below 0 = one solid mass).
    Registering a name again replaces it.
    speed = a FACTOR on the drift speed for this look (1 = the base speed; storms 1.5). The base speed is
    clouds.set_scroll_speed(blocksPerSecond) / clouds.set{ scroll_speed = } and is never changed by weather.
    (A look's scroll_speed is ignored: use speed.)
```

*Defined in `EngineLua.cpp`.*

#### `clouds.reset_shape()`

*Defined in `EngineLua.cpp`.*

#### `clouds.set(t: table)`

```text
clouds.set{...the same fields... }: change the clouds now (no fade). clouds.get() -> the clouds as they are now.
```

*Defined in `EngineLua.cpp`.*

#### `clouds.set_cell_size(c: number)`

*Defined in `EngineLua.cpp`.*

#### `clouds.set_clump(v: number)`

```text
clouds.set_clump(0..1): 0 scattered puffs, 1 bunched into big masses
```

*Defined in `EngineLua.cpp`.*

#### `clouds.set_color(r: number, g: number, b: number)`

*Defined in `EngineLua.cpp`.*

#### `clouds.set_height(y: number)`

*Defined in `EngineLua.cpp`.*

#### `clouds.set_night_color(r: number, g: number, b: number)`

*Defined in `EngineLua.cpp`.*

#### `clouds.set_scroll_speed(v: number)`

*Defined in `EngineLua.cpp`.*

#### `clouds.set_shape(t: table)`

```text
clouds.set_shape{... }: the SHAPE of the sky - how the pattern is made and drawn (looks change the weather,
the shape changes what the clouds are made of). Only the fields you give change. All fields, ranges and the
engine's defaults are listed in mods/base/clouds.lua. Numbers outside the range are clamped, NaN is ignored,
an unknown field is reported once on the console. clouds.get_shape() -> table; clouds.reset_shape() -> defaults.
```

*Defined in `EngineLua.cpp`.*

#### `clouds.set_texture(path: string)`

*Defined in `EngineLua.cpp`.*

#### `clouds.set_thickness(t: number)`

*Defined in `EngineLua.cpp`.*

#### `clouds.set_threshold(t: number)`

*Defined in `EngineLua.cpp`.*

#### `clouds.set_weather(name: string, [seconds: number])`

```text
clouds.set_weather(name, seconds) -> true if a look of that name is registered (clouds.register_look; the base
mod registers "clear" (none), "cloudy", "rain", "thunder"/"storm" (one huge dark mass), "snow", "blizzard")
```

*Defined in `EngineLua.cpp`.*


## `fog`

#### `fog.clear_veil()`

*Defined in `EngineLua.cpp`.*

#### `fog.set_day_color(r: number, g: number, b: number)`

*Defined in `EngineLua.cpp`.*

#### `fog.set_density(d: number)`

*Defined in `EngineLua.cpp`.*

#### `fog.set_enabled(on: boolean)`

*Defined in `EngineLua.cpp`.*

#### `fog.set_exponential(on: boolean)`

*Defined in `EngineLua.cpp`.*

#### `fog.set_night_color(r: number, g: number, b: number)`

*Defined in `EngineLua.cpp`.*

#### `fog.set_rain_scale(s: number)`

*Defined in `EngineLua.cpp`.*

#### `fog.set_range(s: number, e: number)`

*Defined in `EngineLua.cpp`.*

#### `fog.set_relative(s: number, e: number)`

```text
fog.set_relative(startFraction, endFraction): the haze begins / ends at these fractions of the render distance
(0.75, 1.0 = Minecraft-like). Follows the Render distance setting, so 16 chunks gives a 256-block view.
```

*Defined in `EngineLua.cpp`.*

#### `fog.set_sunset_color(r: number, g: number, b: number)`

*Defined in `EngineLua.cpp`.*

#### `fog.set_veil(s: number, e: number, r: number, g: number, b: number, [strength: number])`

```text
fog.set_veil(start, end, r, g, b [, strength]): see FogVeil in EngineCore.h. Distances in blocks; strength 0..1
is how far the fog's colour goes to r, g, b.
```

*Defined in `EngineLua.cpp`.*


## `underwater`

#### `underwater.get_water_color()`

```text
underwater.get_water_color() -> r, g, b (0..1): the water block's own colour (its texture
and tint), e.g. to build biome water colours from in get_water_color(x, z)
```

*Defined in `EngineLua.cpp`.*

#### `underwater.set_deep_color(r: number, g: number, b: number)`

*Defined in `EngineLua.cpp`.*

#### `underwater.set_fade(inSeconds: number, outSeconds: number)`

*Defined in `EngineLua.cpp`.*

#### `underwater.set_full_depth(d: number)`

*Defined in `EngineLua.cpp`.*

#### `underwater.set_shallow_color(r: number, g: number, b: number)`

*Defined in `EngineLua.cpp`.*

#### `underwater.set_tint_strength(s: number)`

*Defined in `EngineLua.cpp`.*

#### `underwater.set_visibility(shallow: number, deep: number)`

*Defined in `EngineLua.cpp`.*

#### `underwater.use_water_color()`

```text
underwater.use_water_color() - back to colours taken from the water block (the default)
```

*Defined in `EngineLua.cpp`.*


## `lights`

#### `lights.add_spot(t: table)`

```text
lights.add_spot{ x, y, z, pan, tilt, color, dimmer, intensity, angle, softness, range,
                 beam, strobe, gobo, gobo_rotation, gobo_spin, shadows } -> id
```

*Defined in `EngineLua.cpp`.*

#### `lights.aim(id: integer, x: number, y: number, z: number)`

```text
lights.aim(id, x, y, z): pan and tilt to point at that spot
```

*Defined in `EngineLua.cpp`.*

#### `lights.clear()`

*Defined in `EngineLua.cpp`.*

#### `lights.get(id: integer)`

*Defined in `EngineLua.cpp`.*

#### `lights.get_haze()`

```text
lights.get_haze() -> amount, color
```

*Defined in `EngineLua.cpp`.*

#### `lights.get_quality()`

```text
lights.get_quality() -> "off" | "low" | "high": the player's lighting setting (traced
shadows), so a mod can go easy on lights where it's off
```

*Defined in `EngineLua.cpp`.*

#### `lights.list()`

*Defined in `EngineLua.cpp`.*

#### `lights.remove(id: integer)`

```text
lights.remove(id), lights.list() -> ids, lights.clear(), lights.set_haze(amount [, color]),
```

*Defined in `EngineLua.cpp`.*

#### `lights.set(id: integer, t: table)`

```text
lights.set(id, {...any of those... }), lights.get(id) -> table, lights.aim(id, x, y, z),
```

*Defined in `EngineLua.cpp`.*

#### `lights.set_haze(amount: number, [color: value])`

*Defined in `EngineLua.cpp`.*


## `camera`

#### `camera.ease(name: string, t: number)`

```text
camera.ease(name, t) -> number, camera.eases() -> names, camera.shot_length(def)
```

*Defined in `CameraLua.h`.*

#### `camera.eases()`

*Defined in `CameraLua.h`.*

#### `camera.follow(fn: function, [opts: table])`

```text
camera.follow(function() return x, y, z, yaw, pitch [, roll [, fov]] end [, { blend_in =, + the flags }])
                                                     the camera goes where the function says each frame (nil = the player's)
```

*Defined in `CameraLua.h`.*

#### `camera.free(on: value, [opts: table])`

```text
camera.free(true [, { speed = 8,... }]) / camera.free(false)       a detached free-flying camera (WASD, jump = up, sneak = down)
```

*Defined in `CameraLua.h`.*

#### `camera.get_duration()`

*Defined in `CameraLua.h`.*

#### `camera.get_mode()`

```text
camera.get_mode() -> "player" | "shot" | "orbit" | "fixed" | "driven" | "free"
```

*Defined in `CameraLua.h`.*

#### `camera.get_pose()`

```text
camera.get_pose() -> { x, y, z, yaw, pitch, roll, fov }     the camera that is drawn right now
```

*Defined in `CameraLua.h`.*

#### `camera.get_shot(name: string)`

*Defined in `CameraLua.h`.*

#### `camera.get_time()`

*Defined in `CameraLua.h`.*

#### `camera.is_active()`

```text
camera.is_active(), camera.is_playing(), camera.get_time(), camera.get_duration(), camera.skip()
```

*Defined in `CameraLua.h`.*

#### `camera.is_playing()`

*Defined in `CameraLua.h`.*

#### `camera.list_shot_files()`

```text
camera.list_shot_files() -> names
```

*Defined in `CameraLua.h`.*

#### `camera.list_shots()`

*Defined in `CameraLua.h`.*

#### `camera.load_shot_file(name: string)`

*Defined in `CameraLua.h`.*

#### `camera.lock_input(on: boolean)`

```text
camera.lock_input(on)                                lock the player's movement and looking without moving the camera
```

*Defined in `CameraLua.h`.*

#### `camera.orbit(d: table)`

```text
camera.orbit{ center = {x, y, z}, radius = 8, height = 3, speed = 12 (degrees/second), start = 0, fov, blend_in, + the flags }
```

*Defined in `CameraLua.h`.*

#### `camera.pause([on: boolean])`

*Defined in `CameraLua.h`.*

#### `camera.play(what: value)`

```text
camera.play{ keys = { {t = 0, pos = {x, y, z}, look = {x, y, z}, fov = 70, ease = "in_out_sine"},
                      {t = 4, pos = {...}, yaw = 90, pitch = -10, roll = 0},... },
             path = "smooth" | "linear", loop = false, speed = 1, blend_in = 0.6, blend_out = 0.6,
             lock_input = true, hide_hud = false, hide_hand = true, hide_body = false, bars = 0.12, skippable = false,
             on_finish = function(finished) end }                       -> true | false, why
```

*Defined in `CameraLua.h`.*

#### `camera.register_shot(name: string, d: table)`

```text
camera.register_shot(name, def) / camera.get_shot(name) -> def | nil / camera.list_shots() / camera.remove_shot(name)
```

*Defined in `CameraLua.h`.*

#### `camera.remove_shot(name: string)`

*Defined in `CameraLua.h`.*

#### `camera.save_shot_file(name: string, text: string)`

*Defined in `CameraLua.h`.*

#### `camera.seek(t: number)`

*Defined in `CameraLua.h`.*

#### `camera.set(d: table)`

```text
camera.set{ pos = {x, y, z}, look = {x, y, z} | yaw =, pitch =, roll =, fov =, blend_in =, + the flags }    hold a pose
```

*Defined in `CameraLua.h`.*

#### `camera.set_speed(s: number)`

*Defined in `CameraLua.h`.*

#### `camera.shake(trauma: number, [opts: table])`

```text
camera.shake(trauma [, { decay =, max_angle =, max_roll =, max_move =, frequency = }])      trauma 0..1, adds up and fades
```

*Defined in `CameraLua.h`.*

#### `camera.shot_length(d: table)`

*Defined in `CameraLua.h`.*

#### `camera.skip()`

*Defined in `CameraLua.h`.*

#### `camera.stop([blend: number])`

```text
camera.stop([blend_seconds]) / camera.pause(on) / camera.seek(seconds) / camera.set_speed(x)
```

*Defined in `CameraLua.h`.*

#### `camera.validate_shot(d: table)`

*Defined in `CameraLua.h`.*


## `client`

#### `client.display_chat_message(text: string, [r: number], [g: number], [b: number])`

*Defined in `ClientMods.cpp`.*

#### `client.get_block(x: integer, y: integer, z: integer)`

```text
client.get_block(x, y, z) -> name, meta  (nil when not loaded or out of the allowed range)
```

*Defined in `EngineCore.h`.*

#### `client.get_block_color(name: string)`

```text
client.get_block_color(name) -> r, g, b (0..1): the average colour of its top picture,
tinted like the block (for maps). Worked out once per block.
```

*Defined in `EngineCore.h`.*

#### `client.get_current_modname()`

*Defined in `ClientMods.cpp`.*

#### `client.get_light_level(x: integer, y: integer, z: integer)`

```text
client.get_light_level(x, y, z) -> 0..15 like engine.get_light_level (nil out of range)
```

*Defined in `EngineCore.h`.*

#### `client.get_mod_names()`

*Defined in `ClientMods.cpp`.*

#### `client.get_modpath([name: string])`

*Defined in `ClientMods.cpp`.*

#### `client.get_players()`

```text
client.get_players() -> { { name, x, y, z, yaw },... } other players (empty if the server says no)
```

*Defined in `EngineCore.h`.*

#### `client.get_rules()`

*Defined in `ClientMods.cpp`.*

#### `client.get_server_info()`

```text
client.get_server_info() -> { mode = "singleplayer" | "lan_host" | "server", address }
```

*Defined in `EngineCore.h`.*

#### `client.get_setting(id: string)`

*Defined in `ClientSettings.h`.*

#### `client.get_surface(x: integer, z: integer)`

```text
client.get_surface(x, z) -> y, name: the highest block in that column (for maps), or nil
```

*Defined in `EngineCore.h`.*

#### `client.narrate(text: string, [interrupt: boolean])`

*Defined in `EngineCore.h`.*

#### `client.register_setting(id: string, t: table)`

*Defined in `ClientSettings.h`.*

#### `client.send_chat_message(text: string)`

```text
client.send_chat_message(text) -> true if sent: chat (or a /command) as if the player typed
it. Only if the server allows it.
```

*Defined in `EngineCore.h`.*

#### `client.send_to_server(channel: string, data: value)`

```text
client.send_to_server(channel, data) -> true if sent: a message to the server's mods (they
get it in on_mod_message, from this player, and check it like anything a player's game
sends). Only if the server allows it (client_mods_messages).
```

*Defined in `ClientMods.cpp`.*

#### `client.udp_listen(port: integer)`

*Defined in `ClientMods.cpp`.*

#### `client.udp_receive(port: integer, [max: integer])`

*Defined in `ClientMods.cpp`.*

#### `client.udp_reply(port: integer, to: string, toPort: integer, data: string)`

*Defined in `ClientMods.cpp`.*

#### `client.udp_status()`

```text
Network input (UdpInput.h): only if the player turned it on in Settings, only on the ports
they allow. Packets are data (strings of bytes); nothing in them is ever run.
  client.udp_status() -> { mode = "off"|"local"|"network", ports = { allowed }, listening = { ports }, received }
  client.udp_listen(port) -> true, or false + why
  client.udp_receive(port [, max]) -> { { data, from, port, time },... } (since the last call)
  client.udp_reply(port, address, to_port, data) -> true, or false + why (only to who just sent here)
```

*Defined in `ClientMods.cpp`.*

