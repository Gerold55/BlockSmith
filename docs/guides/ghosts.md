# Ghosts: see a build before you put it down

A **ghost** is a region of blocks (what `structure.read` / `world.read_region` gives) drawn **see-through** wherever you say, in the player's own game
only. It is for placing things: the build follows your aim, turns, mirrors and glides, and nothing in the world changes until you confirm. It
is drawn the way a moving build is, by the world's own mesher, so stairs, doors, slabs, glass and plants look as they will.

```lua
local r = world.read_region({ 0, 64, 0 }, { 9, 70, 9 })
engine.set_ghost("mymod:preview", r)                       -- show this region (meshed once)
engine.move_ghost("mymod:preview", x, y, z)                -- where its lowest corner is; fractions are fine, so it can glide
engine.move_ghost("mymod:preview", x, y, z, 0.45, 1, 0.4, 0.4)   -- how solid (0..1, default 0.5) and the colour it leans toward (r, g, b):
                                                           --   blue-white by default; red for "can't go here"
engine.set_ghost("mymod:preview", r:rotate(90))            -- turned: give it a turned region (meshed once, then only moved)
engine.show_ghost("mymod:preview", false)                  -- hide it without losing it
engine.clear_ghost("mymod:preview")  engine.clear_ghosts()  engine.has_ghost("mymod:preview")
```

* A ghost shows only after `move_ghost` has told it where.
* Up to 64 ghosts, each at most the region limit (4,096,000 blocks). Blocks above the world's height are left out.
* A new world clears every ghost. The server has no ghosts (the calls do nothing there): call them from the player's game.
* Light is full daylight; biome colours (grass, leaves) are taken from where the ghost was first shown.

## A placement tool in a few lines
```lua
-- in the player's game, every frame
local hit = engine.get_pointed_block(48)
if hit then
    engine.show_ghost("mymod:preview", true)
    engine.move_ghost("mymod:preview", hit.x + hit.nx, hit.y + hit.ny, hit.z + hit.nz)
end
```
The WorldEdit mod's `//place` and `//grab` (mods/worldedit) are the full example: the server sends the blocks to the player's game, the
game shows the ghost, R turns it, F mirrors it, Page Up / Page Down raise and lower it, right-click puts it down, X cancels. The game
sends the server only "put it here, turned this many times": the server does the real placing (and the undo).

## For engine developers
`source/Ghost.h` (header-only): the registry `g_Ghosts`, the mesh builder and `drawGhosts`, called once a frame after the moving builds.
The voxel fragment shader has `uniform vec4 u_Ghost` (rgb = the colour it leans toward, a = how solid; alpha 0 means "not a ghost", the
default). Lua is in `EngineLua.cpp` (next to `engine.set_outline`).

## Limits right now
* Software rendering (no GPU) was used to check it draws; how good the see-through look is on real hardware is not checked.
* A very large ghost (tens of thousands of blocks) costs a mesh build the first time it is shown and again when it is turned.
* The ghost does not know whether the place is allowed (a claimed area, no room): the server decides when you put it down.
