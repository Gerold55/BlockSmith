# A game's own font and screens

BlockSmith's title screen, Settings and the other menus live in the base mod (`mods/base`). They are the **fallback**: every game gets them. A game can
bring its own font and its own look for any of these screens without touching the base mod.

## The game's font

In `games/<game>/game.conf`:

```
font = fonts/MyFont.ttf
```

The path is inside the game's folder (no absolute paths, no `..`). While that game is selected on the title screen, or being played, the engine's text
(menus, chat, hotbar names, name tags) is drawn with it. A game without a `font` line, or whose file can't be read as a TrueType font, keeps the
engine's own font (`fonts/PixeloidSans.ttf`). Letters: ASCII and Latin-1 (é ü ñ ©), like the main font.

More fonts for your own screens (a title in one font, the body in another):

```lua
local title = ui.load_font("fonts/Title.ttf")     -- a handle, or nil, "why"
ui.set_font(title)
ui.draw_text("My Game", 100, 80, 3, 1, 1, 1)
ui.set_font()                                       -- back to the main font
```

`ui.text_width` and `ui.text_height` measure with the font that is set. See `ui.load_font`, `ui.set_font`, `ui.get_font` in `docs/MODDING.md`.

## The game's screens

Put Lua files in `games/<game>/menu/` named after the screen:

| file | screen |
|---|---|
| `main_menu.lua` | the title screen |
| `settings_menu.lua` | Settings |
| `pause_menu.lua` | the Esc menu |
| `world_select.lua`, `multiplayer.lua`, `mods_menu.lua`, `language_menu.lua`, `texture_packs.lua` | the other screens |
| `loading.lua` | the loading screen |

Each runs right **after** the base mod has set its screens up, so it can change a little:

```lua
main_menu.copyright = "My Studio 2026"
main_menu.add_button{ id = "wiki", label = "Wiki", action = function() end, before = "quit" }
main_menu.theme.splash = { 1, 0.6, 0.2, 1 }
```

or wrap / replace a screen's hooks:

```lua
local base_render = render_settings
function render_settings(W, H)
    base_render(W, H)
    ui.draw_text("My Game settings", 20, 40, 1.2, 1, 0.8, 0.2)
end
```

or draw a whole screen itself (`render_main_menu(W, H)` and `handle_main_menu_click(mx, my, W, H)`).

* Pick another game on the title screen and the previous game's changes are undone first: each game starts from the base mod's screens.
* A game with no `menu/*.lua` shows the base mod's screens, exactly as before.
* Allowed to change: the tables `main_menu`, `settings_menu`, `pause_menu`, `loading`, `world_select`, `mods_menu`, `language_menu`, `texture_packs`,
  `multiplayer` (fields, buttons, theme) and the global hooks `render_*`, `handle_*`, `on_*_opened` of these screens. Other globals stay set.
* `menu_skin_game` holds the game's folder name while its file runs.
* An error in a file is printed (`[Menu] ...`) and listed with the load problems; the base screens go on working.
* The same files also apply while you play that game (so its Settings and pause menu look the same inside a world).
* Files in `menu/` that are not Lua (`header.png`, `splashes.txt`, `button.png`) work as before.

`docs/examples/game_menu_skin/` is a complete small example.

## Reference

| call | |
|---|---|
| `ui.load_font(file)` | → `handle` (1, 2 ...) or `nil, "why"`: loads a TrueType file from the game's folder or the mod's folder (`fonts/MyFont.ttf`; no absolute paths, no `..`). The same file gives the same handle. At most 16. |
| `ui.set_font([handle])` | `ui.draw_text`, `ui.text_width` and `ui.text_height` use that font from now on; no argument (or 0) goes back to the main font (the game's `font =`, else the engine's). |
| `ui.get_font()` | → the handle in use (0 = the main font). |
| `menu.run_game_script(folder, name)` | runs `games/<folder>/menu/<name>.lua` and returns `true`; `false, "why"` if it failed; `nil` if the game has no such file. The engine calls it for you. |
| `on_menu_game_changed(folder)` | the global hook the engine calls (defined by `mods/base/menu_games.lua`) when the selected / played game changes. |
