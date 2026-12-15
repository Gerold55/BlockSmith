# Custom skins

Players can wear their own skin instead of the one in the game.

**Add one**
- Drag a `.png` onto the game window: it is copied into the `skins` folder (next to the game) and worn at once.
- Or type `/skin import <path to the .png>`.

**The screen**: title screen > **Skins**, or Esc > **Skins...** in a game. It lists your skins; pointing at one (or clicking it) shows it on the player model in 3D, slowly turning (drag in the preview to turn it yourself). Lua mods can draw the same preview anywhere with `ui.draw_player_preview(x, y, w, h, yaw [, skin])` (it falls back to returning false when the game has no player model). **Wear this skin** wears it, **Game's skin** goes back to the game's own. The screen lives in `mods/base/skin_menu.lua`, so it works on the title screen, where only the menus are loaded (it loads the active game's player model itself).

**Choose** (or by chat): `/skin list` (the one you wear is in `[brackets]`), `/skin <name>`, `/skin reset` (the game's own skin).

A skin is a PNG of at most 40000 bytes, 8 to 256 pixels a side, drawn for the player model's texture layout. Your choice is saved in `settings.txt` (`ui_skin = <name>`; the skin files are not in it). Other players see your skin: it is sent to the server when you join or host, and again each time you change it (the server accepts one change every 3 seconds). Your own model (first-person arm, F5) wears it too.

**For modders** (`engine`): `list_skins()` -> names; `get_skin()`; `set_skin(name or nil)` -> true/false; `import_skin(path)` -> name, or nil and the reason (copies, does not wear). Define a global `on_skin_imported(name, err)` to hear about window drops (the player mod's `skins.lua` shows how). Engine side: `source/Skins.h`.

**Checked in the real game:** the Skins screen (list, click to select, preview), import, bad-file refusal, list, select, the first-person arm taking the new picture. **Not checked:** the Wear button click, scrolling a long list, skins that are not the 64 x 64 layout (the preview assumes it), the window drop itself (no window manager in the test), sending to a server and other players seeing it, the F5 body, Windows paths with spaces in `/skin import`. On the title screen (software GL): the Skins button, the screen, and the 3D model wearing the picked skin (one still frame; the turning and the drag-to-turn were not watched).
