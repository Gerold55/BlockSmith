# Animated block models (v61)

A model block (a block with a `model`) can turn about an axis through its middle: a shaft, a cogwheel, a fan, a water wheel, a windmill hub. The client draws it with the
same single draw call as a still one: no entity per block, so a hall of spinning machinery costs what a hall of still machinery costs.

## From a server mod (what you normally use)
```lua
local ba = require("blockanim")
ba.start()                                   -- once, in the mod's init: join sync, broken blocks, and the receiving end in every player's game
ba.spin(x, y, z, "y", 90)                    -- 90 degrees a second about y ("x" "y" "z" or { ax, ay, az }); a rate of 0 stops it
ba.spin(x, y, z, "x", -30, 22.5)             -- turning the other way, started 22.5 degrees round (meshing cogs are half a tooth apart)
ba.stop(x, y, z)    ba.get(x, y, z)    ba.count()
```
The server remembers them, tells every player, tells whoever joins (a moment after they arrive), and stops a spin when its block is broken. (It travels as an ordinary mod
message on the channel `blockanim`: no network change.) The spin is **not saved**: after a restart the mod starts it again (kinetics does, when it solves the network).

## Pictures that move (a saw blade, a screen)
A JSON block model can have one of its textures cycle through several pictures:
```json
"textures":  { "w": "saw_0" },
"animation": { "w": { "frames": ["saw_0", "saw_1", "saw_2"], "frame_time": 0.05 } }
```
`frames` are picture names (found like any model texture, so texture packs can replace them), `frame_time` is seconds per picture.

## Blocks that don't all look the same
```lua
engine.register_block("stone_bricks", 1, 1, 1, "bricks.png", nil, {
    texture_variants = { "bricks_2.png", "bricks_3.png" } })
```
Each full block shows one of the pictures, picked by where it is (so it stays the same). It applies wherever a full block
shows the main picture. A texture pack that replaces only the main picture replaces the others too.

## Mobs that open doors
`self:set_path_through({ "door_bottom", "door_top" })` lets that one mob's paths lead through those blocks; your mod opens them
as it gets there (`engine.get_block_name` ahead of it). `nil` turns it off.

## With kinetics
`kinetics.register("mech:shaft_y", { links = kin.shaft("y"), animate = true })` and the block turns with its speed: 1 turn per minute = 6 degrees a second, about the part's axis,
reversing with the direction. `animate = { axis = "z", rpm_to_deg = 6, offset = 0 or function(pos) }` to change any of that; cogs get half a tooth of offset on alternate cells by default.
A part that stops, or goes, stops its picture.

## The engine functions (this game's picture only: client side, nothing sent or saved)
```lua
engine.set_block_spin(x, y, z, ax, ay, az, degrees_per_second [, offset_degrees])
engine.clear_block_spin(x, y, z)    engine.clear_block_spins()
engine.get_block_spin(x, y, z) -> ax, ay, az, rate, offset | nil
```
The angle is a function of the clock, so a block drawn twice in a frame still turns at the right speed, a rate change carries on from the angle it had, and equal rates stay in step.
A spin belongs to the block that was drawn there first: if the cell becomes a different model block the spin is dropped.

## Making a model that turns true
Put the model's middle on the block's middle (Blockbench: pivot at 8, 8, 8 in a 16 block). A shaft is a thin box through the middle along its axis; a cog is a ring of teeth in the plane
across it. The block's collision and selection boxes do not turn (a spinning fan is still a cube you can click).

## Limits
* Only blocks with a `model`: a plain cube is part of the chunk's mesh. Make the spinning part a model block.
* Arms of `connect_models` are not turned (a spinning block should not have them). The inventory icon and the hand are still.
* Moving parts inside a moving assembly (a windmill on a ship) are not animated yet: spin the whole assembly (`a:set_spin`, v60) instead.

## Checked
On a Linux server and a joined Linux client (software OpenGL): five fence gates, still, and turning about y, x and z, forwards, backwards and fast: all drawn at different angles in
successive screenshots; one stopped on the server stopped on the client; `tests/blockanim_test.lua` (19 checks) and `tests/kinetics_test.lua` (24). Not checked: Windows / Vulkan, the join sync
on a slow connection, thousands of spinning blocks at once, the picture inside mirrors.


## Several pictures for one block: `texture_variants`

`texture_variants = { "bricks_2.png", "bricks_3.png" }` in `engine.register_block`'s properties makes each full cube face use the block's own picture or one of these, chosen by where the block is, so big walls do not repeat. A texture pack that replaces the main picture but not a variant gets its main picture everywhere.
