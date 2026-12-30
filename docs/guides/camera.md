# Camera: shots, cutscenes and the camera editor

The camera API lets a mod take the camera away from the player: play a path through keyframes, orbit a point, hold a pose, follow a function, fly a free
camera, shake the screen, or just lock the player's controls. It is client-side and runs the same in singleplayer and on a server. Pure logic lives in
`source/CameraDirector.h` (tested by `tests/camera_test.cpp`), the Lua API in `source/CameraLua.h`.

## A shot (keyframes)

```lua
camera.play{
  keys = {
    { t = 0, pos = {x, y, z}, look = {x, y + 1, z}, fov = 60 },                 -- look at a point ...
    { t = 4, pos = {x + 8, y + 4, z}, yaw = 90, pitch = -10, roll = 5, fov = 80, ease = "in_out_sine" },   -- ... or give yaw / pitch (degrees)
    { t = 8, pos = {x, y + 10, z + 8}, look = {x, y, z} },
  },
  path = "smooth",            -- "smooth" (Catmull-Rom through the keys) or "linear"
  loop = false, speed = 1,
  blend_in = 0.6, blend_out = 0.6,                 -- seconds to glide from / back to the player's own view
  lock_input = true,          -- the player stands still and can't look
  hide_hud = true, hide_hand = true, hide_body = false,
  bars = 0.12,                -- letterbox bars, fraction of the screen height at top and bottom
  skippable = true,           -- Escape skips it
  on_finish = function(finished) end,              -- finished = false if it was stopped early
}
```

Eases: `linear in_quad out_quad in_out_quad in_cubic out_cubic in_out_cubic in_out_sine smooth step` (`camera.eases()`). A key's `ease` shapes the move
**into** that key. A shot with one key just holds that pose until you `camera.stop()`.

Name and reuse shots: `camera.register_shot("intro", def)`, then `camera.play("intro")`. Also `get_shot`, `list_shots`, `remove_shot`, `shot_length(def)`,
`validate_shot(def)` (returns the problem text or nil).

## Other modes

```lua
camera.orbit{ center = {x, y, z}, radius = 8, height = 3, speed = 12, fov = 70 }   -- circle a point (degrees per second)
camera.set{ pos = {x, y, z}, look = {x, y, z}, fov = 70, blend_in = 0.5 }           -- hold a pose
camera.follow(function() return x, y, z, yaw, pitch [, roll [, fov]] end)           -- the camera goes where your function says; return nil for the player's view
camera.free(true, { speed = 8 })                                                   -- detached free camera (WASD, Jump up, Sneak down); camera.free(false)
camera.shake(0.6, { decay = 1.2, max_angle = 4, max_roll = 3, max_move = 0.15 })    -- trauma 0..1, adds up and fades
camera.lock_input(true)                                                            -- lock movement and looking without moving the camera
```

Control: `camera.stop([blend_seconds])`, `pause(on)`, `seek(seconds)`, `set_speed(x)`, `skip()`.
Ask: `camera.get_pose()` (`x y z yaw pitch roll fov` of what is drawn), `get_mode()` (`player shot orbit fixed driven free`), `is_active()`, `is_playing()`,
`get_time()`, `get_duration()`.

Notes: the world loads around the *player*, so keep a shot's path within render distance of where the player stands (teleport the player first for a far
shot). While the camera is detached the player's own body is drawn (third-person) so you can see them.

## Saving shots

```lua
camera.save_shot("intro", def_or_registered_name)    -- writes camera_shots/intro.json next to the game (name: letters, digits, _ and -)
local shot = camera.load_shot("intro")               -- reads it and registers it, so camera.play("intro") works
camera.list_shot_files()
```

The file is plain JSON (`{"keys":[{"t":0,"pos":[x,y,z],"yaw":0,"pitch":0,"fov":70}, ...],"path":"smooth",...}`), so it can ship inside a mod and be loaded
with `camera.register_shot(name, json.decode(text))`.

## The camera editor mod

`mods/camera_editor` (off by default; add `camera_editor = true` to the game's `mods/game_mods_<game>.txt`). Keys (rebindable in Settings > Controls):

* **F7** open the editor (also `/camera`)
* **F8** free camera on / off (`/camera free`)
* **F9** add a keyframe where the camera is

In the editor: add / delete / go to / re-set keys, edit each key's time, position, yaw, pitch, roll, FOV and easing, shot options (path, loop, HUD, lock,
bars, blend, speed), rescale the length, **Preview** (Escape skips), **Save** and **Load**. `/camera play <name>` plays a saved shot, `/camera stop` ends any shot.
The editor's model (`mods/camera_editor/shot_model.lua`) has no engine calls and is tested with plain Lua: `lua mods/camera_editor/tests/model_test.lua`.

## Reading the field of view

`engine.get_fov()` returns the field of view in degrees, so a zoom can put it back:

```lua
local before = engine.get_fov()
engine.set_fov(before / 8)      -- look far
engine.set_fov(before)          -- and back
```
