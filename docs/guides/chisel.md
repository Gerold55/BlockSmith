# Chiseled blocks: an API for Chisel & Bits style mods

Any block can be cut into an **8 x 8 x 8 grid of small cubes ("bits")**. Each bit is empty or made of some material (another
block's name). The engine draws, collides with and aims at the result by itself; a mod only decides *how players cut* (tools,
brushes, UI) and *what happens to the pieces* (a bag, drops, item entities).

Module: `lualib/chisel.lua` (`local chisel = require("chisel")`). Engine side: `api/ChiselShape.h`.
Example mod: `mods/chisel_bits/` (a chisel, a trowel, a bag, brush sizes). Tests: `tests/chisel_test.lua`,
`mods/stress_pack/stress_chisel/`.

## The 60-second version

```lua
local chisel = require("chisel")
chisel.register_block("chiseled")            -- once, in the game or mod that wants it

engine.set_block(x, y, z, "stone")
chisel.cut(x, y, z, 0, 0, 0, 4)              -- remove a 4x4x4 corner (bits 0..3 on each axis); returns { stone = 64 }
local s = chisel.get(x, y, z)                -- the shape (a copy you can edit)
s:fill(0, 0, 0, 7, 1, 7, "dirt")             -- a box of bits, inclusive
chisel.set(x, y, z, s)                       -- write it back: it is redrawn for every player
```

Bits are numbered 0..7 on each axis (x east, y up, z south). Block names must be real blocks; the shape stores names, not ids,
so it survives id changes.

## How it is stored (you never need this unless you write tools)

A chiseled block is a block registered with `pattern = "chisel"`. Its shape lives in the block's **text** (the storage signs
use): `front.lines[1..8]` hold one 64-character layer each, `back.lines` hold the material palette, comma separated.
That is why a chiseled block is saved with the chunk, sent to joining players with the chunk, updated for everybody when it
changes, and vanishes when the block is replaced - all for free. `chisel.get/set` read and write it; mods should not.

## Reference

| Call | Does |
|---|---|
| `chisel.block` | the block name chiseled blocks have (default `"chiseled"`) |
| `chisel.register_block(name, props)` | registers the chiseled block (once); `props` override the defaults |
| `chisel.is_chiseled(x,y,z)` | is it one? |
| `chisel.can_chisel(name)` / `chisel.allow(name)` / `chisel.disallow(name)` | which blocks may be chiseled (plain full blocks by default; no plants, fluids, doors, signs) |
| `chisel.convert(x,y,z)` | full block -> chiseled block with every bit its own material |
| `chisel.get(x,y,z)` | the shape or `nil` |
| `chisel.shape_full(m)`, `chisel.shape_empty()` | new shapes |
| `chisel.set(x,y,z,shape [,{keep=true}])` | write. Empty -> air (unless `keep`); a shape that is one material all over -> that plain block again |
| `shape:get/put(bx,by,bz[,m])`, `:fill(x1,y1,z1,x2,y2,z2[,m])`, `:count()`, `:is_empty()`, `:is_full()`, `:materials()`, `:copy()` | editing |
| `chisel.remove_bit / add_bit(x,y,z,bx,by,bz[,m])` | one bit |
| `chisel.cut(x,y,z,bx,by,bz[,size])` / `chisel.place(...,material[,size])` | a size^3 brush; may reach into the neighbouring blocks. `cut` returns `{ material = bits }` |
| `chisel.bit_at(hit [,mode])` | which bit the player points at (`"remove"`: the hit one, `"add"`: the empty spot in front) |
| event `"chisel:changed"` `{x,y,z,bits}` | after a change made through the library |

## Building a Chisel & Bits mod

1. **Items.** Register a chisel and a bit/trowel item (blocks with `inventory_image`, see `mods/chisel_bits`).
2. **Input (player's game).** `engine.register_item_use("chisel", fn)`; in `fn`, `engine.get_pointed_block()` gives the
   block *and* the exact point (`hx,hy,hz`) and face (`nx,ny,nz`). Send them with `engine.send_to_server(channel, text)`.
3. **Apply (where the world runs).** In `on_mod_message(name, channel, data)` check the player is close enough and holds the
   tool, then call `chisel.bit_at(hit)` and `chisel.cut`. Guard with `not engine.is_authority or engine.is_authority()` so it
   works in singleplayer, on a host and on a dedicated server.
4. **Pieces.** `chisel.cut` tells you what was removed: put it in a bag, spawn item entities, or throw it away.
5. **Undo, selections, blueprints:** `chisel.get` returns a plain copy; keep it and `chisel.set` it later.

## Limits (read these)

- **8 x 8 x 8** bits per block, **12 materials** per block (`chisel.MAX_MATERIALS`; a 13th is refused).
- **Collision and aiming** use merged boxes (greedy). If a very detailed shape needs more than 64 boxes, collision rounds it
  up to 4x4x4 pieces of 2 bits: you never fall through, it just feels slightly bulkier than it looks.
- **Light:** a chiseled block is treated as see-through for light, so light fills the whole cell even where bits are solid.
- **Held / inventory picture:** the chiseled block is drawn as a plain cube in hands and inventory; use your own item art.
- **Drops:** the chiseled block drops nothing by default (`drops = ""`); the mod decides.
- **Transparent materials** (glass, leaves) are drawn in the transparent pass; faces between identical materials are removed.
- Block text is 8 lines of 64 characters per chiseled block, saved with the chunk: thousands of chiseled blocks make a
  bigger save, like thousands of signs.

## What was and was not verified

Verified: the library and encoding (`tests/chisel_test.lua`); 4 stress checks on a real dedicated server (shape round trip,
server-side collision boxes, hole in the shape, tool messages); the mesh, aiming and collision in the singleplayer client
(screenshots); the example mod's server message handler.
**Not verified:** a chiseled block reaching a *joined* client over the network and updating live (it uses the same path signs use,
plus a remesh in `applyNetworkText`, but a real join test could not be completed); the chisel/trowel items driven by real
mouse input; Windows and OpenBSD builds.
