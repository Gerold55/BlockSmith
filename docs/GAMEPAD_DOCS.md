# Controller support

Plug in a controller (Xbox, PlayStation, Switch Pro, anything SDL knows) and it is used automatically.
No setting to turn on. Controllers SDL doesn't know: put a `gamecontrollerdb.txt` next to the game.

## How it works
A controller does not have its own code paths. Button presses become the same key, mouse and scroll events a
keyboard and mouse make, so every screen, mod and client mod works with it. Held controls (walk, jump, sneak,
hotbar keys) answer `isActionDown()`.

Two binding sets: **game** (mouse captured) and **ui** (cursor free: menus, inventory, chests, pause).

| Button | Game | Menus |
|---|---|---|
| Left stick | walk | move cursor |
| Right stick | look | scroll |
| A | jump | click |
| X | pick block | right click |
| B | drop item | back |
| Y | inventory | close inventory |
| RT / LT | attack / use | - |
| LB / RB | hotbar prev / next | scroll up / down |
| Start | pause | back |
| View | player list | player list |
| L3 / R3 | sprint toggle / sneak toggle | - |
| D-pad | camera, chat, hide HUD, debug | cursor (slow) |

Walking is digital (full speed), like the movement keys. Gamepad input is ignored while the window isn't focused.

## Lua: `engine.gamepad`
```lua
local g = engine.gamepad
g.is_connected()  g.name()  g.is_active()   -- is_active: input in the last 5 s (show "Press A" prompts then)
g.is_ui()                                    -- cursor free right now
g.stick("left")  --> x, y  (-1..1, dead zone applied, y down-positive)
g.trigger("right") --> 0..1
g.button("a")  g.pressed("a")  g.released("a")   -- a b x y lb rb lt rt back start guide l3 r3 up down left right
g.get_events() --> { {button="a", pressed=true, action="jump"}, ... }   -- this frame
g.action_down("jump")
g.button_label("a") --> "A" or "Cross" (PlayStation)
```
Rebinding (per context, default "game"):
```lua
g.bind("y", "inventory")           g.bind("a", "click", "ui")
g.unbind("b")                      g.get_bindings("ui")   g.reset_bindings()
```
Actions: `forward back left right jump sneak sprint pick_block drop player_list hotbar1..9 attack use`,
`inventory chat command third_person hide_hud debug_info` (tap the key bound in Settings > Controls),
`pause back click right_click hotbar_prev hotbar_next scroll_up scroll_down sprint_toggle sneak_toggle`.
Any other name is yours: read it with `action_down` / `get_events`.

Options: `g.set_option(name, value)` / `get_option(name)`:
`enabled`, `deadzone` (0.2), `trigger_threshold` (0.45), `stick_threshold` (0.4), `look_speed` (160 deg/s),
`look_curve` (1.7), `cursor_speed` (1000 px/s), `invert_y`, `capture`.

Own screen with the controller: `g.set_capture(true)` stops all default mappings (no walking, looking, clicking);
read `stick`/`button`/`get_events` yourself; `set_capture(false)` gives it back.

Tests / input from elsewhere: `g.simulate({buttons={a=true}, lx=0, ly=-1, rx=0, ry=0, lt=0, rt=0})`, `g.simulate(nil)` removes it.

Not included: typing text (chat needs a keyboard), analog walking speed.

## Bedrock-style switching and vibration

**Input mode.** The game follows the device you touched last. Move a stick or press a button and it is in
*controller* mode; press a key, click or move the mouse and it goes back to *keyboard* mode. (The cursor the
controller moves in menus doesn't count as the mouse.) Plug in / unplug is noticed too.

```lua
engine.gamepad.input_mode()          -- "controller" | "keyboard"   (show "A Select / B Back" prompts only in controller mode)
engine.gamepad.is_controller_mode()
function on_input_mode_changed(is_controller) end        -- global hooks, called by the engine
function on_gamepad_connected(connected, name) end
```

**Vibration.** Windows, through XInput: Xbox controllers, and PlayStation / Switch pads through Steam Input or
DS4Windows. Other systems and pads without XInput: calls are accepted and do nothing (GLFW has no vibration).
Only felt in controller mode, only while the window is focused.

```lua
g.rumble(strong, weak, seconds [, fade])   -- strong = big motor, weak = small motor, 0..1; fades out unless fade == false
g.haptic("hurt")      -- tick place break hit hurt death explosion land bow
g.stop_rumble()
g.set_vibration(true, 0.8)                 -- on/off and strength (put it in your own settings screen)
g.vibration_available()  g.get_rumble()    -- can this system vibrate / what the motors do right now
```
Built in: breaking and placing blocks. `apply_gamepad_survival.py` adds "hurt" to `survival.damage`; mods call
`g.haptic("hit")`, `"explosion"`, ... where they want it.

## Pointer, settings, PlayStation 5

**Pointer.** In menus, while a controller is in use, the mouse arrow is hidden and the game draws its own pixel
pointer (legacy console style; dips when A is held). The left stick (and D-pad, slower) moves it, A clicks.
`render_gamepad_cursor(W, H)` in `mods/base/controller.lua` draws it: a mod can replace it. Touch the mouse and the normal arrow returns.

**Settings > Controller.** One drop-down per button for the world and for menus (names follow the controller:
A / Cross), look speed, invert Y, swap sticks, dead zone, pointer speed, vibration on/off + strength, adaptive
triggers. "Reset All" restores the defaults. Saved in settings.txt (`ui_gp_*`) and applied at start-up by
`ControllerSettings.load()`.

**DualSense (PS5).** Windows, USB or Bluetooth, talked to directly over HID (api/DualSense.h): rumble motors, adaptive
triggers, light bar, player LEDs. While you play the triggers click like real triggers (RT harder than LT);
in menus they're slack.
```lua
g.is_dualsense()
g.trigger_effect("right", "weapon", 3, 5, 6)     -- "left" | "right" | "both"
--   "off" | "feedback", position 0-9, strength 1-8 | "weapon", start 2-7, end, strength 1-8
--   "vibration", position, amplitude 1-8, hz | "bow", start, end, strength, snap | "default" (back to the game's own)
g.set_lightbar(0, 120, 255)   g.set_lightbar(nil)   g.set_player_leds(0b00100)
g.set_option("adaptive_triggers", false)
```
Not included: the DualSense's audio-driven HD haptics (only the rumble motors) and the speaker / microphone.
An Xbox pad, or a PS pad run through Steam Input, still vibrates (XInput) but has no adaptive triggers.

## Breaking blocks, and any controller

**Feel of digging.** While you hold attack on a block (survival): the big motor thumps, slower and heavier for hard blocks
(stone) and quicker and lighter for soft ones (dirt), over a gritty buzz that grows as the block gives. When it breaks:
a sharp crack, then a short settle, heavier for harder blocks. Creative breaks get the crack too. Placing is a soft thud.
DualSense: the right trigger buzzes and stiffens while you dig, then lets go when the block breaks.
Mods: `g.dig(progress, seconds)` (every frame while digging), `g.break_block(seconds)`, `g.haptic("hit" | "hurt" | "land" | ...)`.

**Any controller.** Controllers the system knows work at once (Xbox, PlayStation, Switch, Stadia, 8BitDo...). Any other:
Settings > Controller > **Set Up Controller...** asks you to press each button, stick and D-pad direction once and
remembers it (gamepad_mappings.txt, SDL format, loaded at start-up). A newer `gamecontrollerdb.txt` next to the game is also read.
The Controller tab only exists while a controller is plugged in.
```lua
g.devices()             -- every joystick: { id, name, guid, is_gamepad, axes, buttons, hats, active }
g.use_device(id)        -- which one to use (nil = automatic)
g.raw(id)               -- unmapped axes / buttons / hats (for your own learning screen)
g.apply_mapping(id, { a = "b0", leftx = "a0", lefty = "~a1", dpup = "h0.1", lefttrigger = "a2", ... })
```
Vibration works on Xbox-style controllers (XInput) and the DualSense; other controllers play, but don't vibrate, unless run through Steam Input.

## Automatic controller detection

The game works out which controller it is from the controller's own ids (vendor / product, XInput) and its name, and adapts:

| | |
|---|---|
| `gamepad.family()` | `"xbox"`, `"playstation"`, `"nintendo"`, `"steam"`, `"stadia"`, `"generic"` (`""` = none) |
| `gamepad.kind()` | `"ps5"`, `"ps5_edge"`, `"ps4"`, `"ps3"`, `"xboxseries"`, `"xboxone"`, `"xbox360"`, `"switch_pro"`, `"joycon"`, `"steam_deck"`, `"stadia"`, `"8bitdo"`, `"generic"` |
| `gamepad.model()` | a name to show: "PlayStation 5 DualSense" |
| `gamepad.info()` | family, kind, model, vid, pid, known, `connection` ("usb" / "bluetooth"), and the features below |
| `gamepad.capabilities()` | `vibration`, `adaptive_triggers`, `lightbar`, `gyro`, `touchpad` - what works right now |

What it changes by itself
- **Button names** (`gamepad.button_label`): A/B/X/Y for Xbox, Cross/Circle/Square/Triangle for PlayStation, the Nintendo letters for a Switch controller.
- **Nintendo layout in menus**: the right button confirms and the bottom one goes back (`gamepad.set_option("swap_confirm", true|false)` overrides; nil = automatic).
- **Features**: adaptive triggers, light bar and DualSense vibration are only used on a DualSense; the Controller tab shows what was detected
  ("Detected: PlayStation 5 DualSense, usb - vibration, adaptive triggers, light bar") and only offers the adaptive-trigger setting when it exists.
- `gamepad.simulate{ identity = { name = "...", guid = "..." }, ... }` pretends to be a certain controller (tests).
