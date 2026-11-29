# Client mods: everything they can use

A client mod is `clientmods/<name>/init.lua` (+ `mod.conf`). It runs only in the player's own game, inside a sandbox. This page is the one-stop list of what that sandbox contains. Every function links to its full entry in MODDING.md section 20 ("Client mods") and the UI section.

## What is NOT there
No `io`, no `os.execute`/`os.remove`, no `require`, no `engine.*`, `world.*`, `entities.*`, `survival.*`: a client mod can look and ask, never change the world. Only what is listed below exists. `load` refuses text it did not get from the mod's own files.

## Plain Lua
`math`, `string`, `table`, `utf8`, `os.clock/date/difftime/time`, and the basics: `pairs ipairs next select type tostring tonumber pcall xpcall error assert print warn rawget rawset rawequal rawlen setmetatable getmetatable collectgarbage`.

## Callbacks (`client.register_*`)
| Function | Your function gets | When |
|---|---|---|
| `register_on_update(fn)` | `dt` | every frame in a world |
| `register_on_hud(fn)` | `W, H` | every frame, draw with `ui.*` on top of the HUD |
| `register_on_key(fn)` | `key, action, mods` | a key pressed / released while playing |
| `register_on_chat_message(fn)` | `text` | a line is added to chat |
| `register_on_right_click_block(fn)` | `x, y, z, block` | you right-click a block |
| `register_on_dig_block(fn)` | `x, y, z, block` | you break a block |
| `register_on_join(fn)` | `{ mode, address, world }` | you enter a world (`"singleplayer"`, `"lan_host"`, `"server"`) |
| `register_on_leave(fn)` | | you leave it |
| `register_chat_command(name, { params, description, func })` | `param` | you type `.name ...` in chat; return `true, "text"` or `false, "error"` |

## Reading the world and yourself
| Function | Returns |
|---|---|
| `client.get_block(x, y, z)` | name, meta (nil out of range / not loaded; limited by the server's block range) |
| `client.get_surface(x, z)` | y, name of the highest block in a column |
| `client.get_light_level(x, y, z)` | 0-15 |
| `client.get_block_color(name)` | r, g, b (0-1): the average colour of a block's top, for maps |
| `client.get_block_def(name)`, `client.list_blocks()` | like the `engine.` versions |
| `client.get_player_state()`, `get_player_position()`, `get_player_name()` | you |
| `client.is_creative()`, `client.is_left_handed()` | |
| `client.is_debug_open()` | true while the F3 info is on screen (move your HUD out of its way) |
| `client.get_dig_progress()` | progress 0-1, x, y, z while digging in survival |
| `client.get_hotbar_slot(i)`, `get_active_slot()`, `get_hotbar_size()` | name, count / slot / size |
| `client.get_time()` | time of day 0-1 |
| `client.get_players()` | `{ { name, x, y, z, yaw }, ... }` (empty if the server doesn't allow it) |
| `client.get_server_info()` | `{ mode, address, world }` |
| `client.get_rules()` | what the server allows: `{ allowed, chat, players, block_range, messages }` |
| `client.key_name(code)` | a key's name |

## Chat, narrator, the server's mods
- `client.display_chat_message(text [, r, g, b])` - a line in your own chat only.
- `client.send_chat_message(text)` - send chat or a `/command` as if typed; false if the server doesn't allow it.
- `client.narrate(text [, interrupt])` - speak through the narrator (accessibility).
- `client.send_to_server(channel, data)` - data-only message to the server's mods (`on_mod_message`); false, why if not allowed.

## The mod itself
`client.get_current_modname()`, `client.get_mod_names()`, `client.get_modpath(name)`, `client.get_mod_storage()` (during load; `:get/:set/:get_string/:get_int...`, kept between sessions), `client.dofile("file.lua")` (your own files, during load).

## Network input (off until the player allows it in Settings > Network)
`client.udp_listen(port)`, `client.udp_receive(port)`, `client.udp_reply(...)`, `client.udp_status()` - see "Network input" in MODDING.md.

## Drawing: `ui.*`
Shapes: `draw_rect`, `draw_rect_outline`, `draw_rounded_rect`, `draw_line`, `draw_circle`, `draw_ring`, `draw_pie`, `draw_triangle`, `draw_polygon`, `draw_gradient`.
Text: `draw_text(text, x, y, scale, r, g, b [, a])` (y = baseline), `text_width(text [, scale])`, `text_height([scale])`.
Pictures: `draw_image(path, x, y, w, h [, u0, v0, u1, v1])`, `get_image_size(path)`, `draw_block_icon(name, x, y, size)`, `draw_server_icon`, `world_thumbnail`.
Buttons: `draw_button(x, y, w, h [, state [, danger]])`, `get_button_text_color([hovered])`.
Clipping: `push_clip(x, y, w, h)` / `pop_clip()`.
Input (for screens): `get_mouse()`, `get_mouse_pos()`, `get_mouse_events()`, `is_mouse_down([button])`, `get_scroll()`, `get_typed_text()`, `get_key_events()`, `is_key_down(key)`, `set_cursor(name)`, `get_clipboard()` / `set_clipboard(text)` (the player must have just pressed a key/clicked).
Other: `ui.get_time()`, `ui.get_all_blocks()`, `ui.get_block_info(name)`, constants `ui.keys.*` (118 keys), `ui.mods.SHIFT/CONTROL/ALT/SUPER`, `ui.actions.PRESS/RELEASE/REPEAT`.

## Sound: `sound.*`
`play(name [, { pos = {x,y,z}, gain, pitch, loop, group, max_distance }])` -> handle, `stop(h)`, `fade(h, gain, seconds)`, `set_gain(h, g)`, `set_pitch(h, p)`, `set_position(h, x, y, z)`, `is_playing(h)`, `exists(name)`, `is_available()`, `get_volume(group)`. Sounds come from the mod's folder or its `sounds/`.

## Voice chat: `client.voice`
Available / server: `available()`, `server_supported()`, `config()` -> `{ mode, range, rate, frame_ms, codec }`, `list_input_devices()`.
Microphone: `start_capture{ device, source = "device"|"inject", rate, codec }` -> true | false, why; `stop_capture()`, `is_capturing()`, `set_transmit(bool)` (push to talk), `set_vad(threshold | false [, hangover_ms])`, `set_input_gain(g)`, `set_loopback(bool)`, `get_level()` (0-1 meter), `rms(pcm)`.
Mute / volume: `set_muted`, `is_muted`, `set_deafened`, `is_deafened`, `set_output_volume(v)`, `set_player_volume(name, v)`, `mute_player(name, bool)`, `is_player_muted(name)`.
Who is talking: `is_speaking(name)`, `get_state(name)`, `get_players()` -> `{ name = { speaking, muted, ... } }`, `stats()` -> `{ sent, received, bytes_out, bytes_in, dropped }`.
Audio in: `inject(pcm)` (a soundboard / radio into your own outgoing voice, with `source = "inject"`). `open_menu()`, `ui_get(key)` / `ui_set(key, value)` (the voice menu's saved choices).

## Settings on the Settings screen
`client.register_setting(id, def)` (while your mod loads) adds a setting to the Settings screen. It returns a handle: `s:get()`, `s:set(value)`. `client.get_setting(id)` reads one of your own.

```lua
local size = client.register_setting("hud_size", {
    label = "Voice List Size", type = "slider", default = 100, min = 50, max = 200, step = 10, suffix = "%",
    category = "video",                  -- controls | video | sound | player | network - or a name of your own
    on_change = function(value) end,     -- when the player changes it (not at start-up)
})
client.register_setting("nick", { label = "Nickname", type = "text", default = "bob",
    category = "voice", category_label = "Voice Chat", section = "Names" })   -- a new "Voice Chat" category
```
| field | |
|---|---|
| `type` | `"toggle"` (true/false), `"slider"` (`min`, `max`, `step`, `suffix`), `"choice"` (`choices = { "a", "b" }` or `{ { value = "a", label = "Option A" } }`), `"text"` (`max_length`, `hint`) |
| `default` | the starting value |
| `category` | an existing category (`controls`, `video`, `sound`, `player`, `network`) or your own name: it appears as a new category in the sidebar, titled `category_label` |
| `section` | the heading over your settings in that category (default: your mod's name) |
| `advanced` | shown only with "Advanced" on |
| `on_change(value)` | called with the new value (a boolean, number or string) |

Values are saved in `clientmods/settings.conf` and come back the next time the game starts. `get()` returns a boolean for toggles, a number for sliders, a string for choices and text.

## Rules a client mod lives by
- The server decides: `client_mods`, `client_mods_players`, `client_mods_messages` and the block range limit what `get_players`, `get_block` and `send_to_server` return.
- Client mods the server provides come with the server's mod list: players need nothing downloaded by hand, and they run under the same rules.
- Everything is per player: nothing here changes the world or other players.
