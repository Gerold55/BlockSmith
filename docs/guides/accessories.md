# Accessories: hats, visible backpacks, capes

Cosmetic models on the player's body that **everybody sees**: a hat, a backpack on the back, glasses, a cape, wings, a tail.
The engine draws them (`api/Accessories.h`); the `accessories` library (`lualib/accessories.lua`) makes them easy. Armour
(`engine.set_worn`) paints the body's own bones; an accessory is a separate model fixed to **one bone**, so it turns with the
head, swings with an arm, leans with the body.

## A hat in a few lines

```lua
local accessories = require("accessories")
accessories.register{ name = "mymod:top_hat", slot = "hat", anchor = "hat",
    boxes = { { from = { -5, 0, -5 }, size = { 10, 1, 10 }, uv = { 0, 0 } },       -- brim
              { from = { -3, 1, -3 }, size = { 6, 7, 6 },   uv = { 0, 12 } } },    -- crown
    texture = "top_hat.png", texture_size = { 64, 32 } }
accessories.wear("mymod:top_hat")      -- put it on     accessories.remove("hat") takes it off
```

No model file needed: `boxes` become a Minecraft/Bedrock style box model (`uv` is the box's corner on the picture, the usual
cross layout). Or give a model you made in Blockbench: `model = engine.load_model("models/hat.json", "hat.png")`.

* **Sizes are pixels** of the player model: 16 px = 1 block, the player is 32 px tall. The model faces **-Z**, so the back is **+Z**.
* **Slots** are names you choose (`hat`, `back`, `face`, `cape`, `wings`...). One accessory per slot; wearing another replaces it.
  Up to about 10 slots at the same time (the network carries 16 worn things, armour included).
* **Anchors** place the model's own (0,0,0): `hat` `head` `face` `back` `cape` `chest` `waist` `shoulder_left/right` `hand_left/right`
  `feet`. Override with `bone = "head"`, `offset = {x,y,z}` (pixels), `rotation = {x,y,z}` (degrees), `scale = n`.
  Bones of the Craft & Ruin player: `root lower_body upper_body upper_arm_right lower_arm_right upper_arm_left lower_arm_left head
  upper_right_leg lower_right_leg upper_left_leg lower_left_leg`.

## Putting things on by rule

```lua
accessories.bind("back", function()
    local pack = backpack and backpack.worn()
    return pack and ("backpack:" .. pack) or nil
end, { id = "backpack:worn", priority = 10 })
```
A rule is asked twice a second and says which accessory its slot should show (nil = none). The highest priority wins, so a mod can
override another's rule; a rule that errors is skipped. When the rule stops giving a name, the accessory comes off.

`accessories.choose(slot, name)` is the player's own pick (kept with the world; any rule wins over it). The example mod's
`/wear top_hat` uses it.

## What Craft & Ruin does with it

The backpack mod gives every backpack a worn model (a sack for the 27-slot pack, a bigger one with a bedroll for the 54-slot pack).
`backpack.register("quiver_pack", { slots = 18, worn = { boxes = {...}, texture = "quiver_worn.png", texture_size = {64, 32} } })`
gives a pack of your own its look; `worn = false` draws nothing.

### Making a neat model (the backpack's way)

The two backpacks are real multi-part models: sack, lid, flap, buckled strap, front and side pockets, a bedroll under the large one,
and shoulder and chest straps on the front. `games/craft_and_ruin/mods/backpack/tools/make_worn_model.py` builds each model
(`models/*_worn.json`) and paints its picture (leather grain, stitching, woven straps, brass buckles) from a list of boxes. Copy it for
your own, or model in Blockbench and export Bedrock geometry; then:
`accessories.register{ name = "mymod:pack", slot = "back", anchor = "back", model = engine.load_model("pack.json", "pack.png") }`.
Tips: use `inflate` (0.1 to 0.3) on a second box to round an edge; put things you want on the FRONT of the body at least 6 px in front of
the back anchor (z = -6 or less) and one pixel deep, a thicker box that overlaps the body can hide its front face; check it from behind,
from the side and from the front, in daylight, on a sprinting player (the pack leans with the body).

## Engine calls (what the library uses)

`engine.register_accessory{ name, model, bone, offset, rotation, scale, texture }` · `engine.set_accessory(slot, name | nil)` ·
`engine.get_accessory(slot)` · `engine.list_accessories()`.

## Multiplayer

What you wear goes to the server and on to everyone (the same message as armour, `Net.cpp`). **Each game draws what it knows**:
the accessory must be registered on every client (a game mod does that, because servers send their mods). A name a client does
not know is skipped and said once in the console. On a dedicated server (no models) the library's calls do nothing, so one file loads everywhere.

## Tests and example

`tests/accessories_test.lua` (the library against a stub). `examples/accessories`: a top hat, glasses and a cape, `/wear`.
Checked in a real client (third person, front and back): top hat, glasses and the large backpack were drawn in the right places.
