### Block data, containers and furnaces

A block can remember things: a chest's slots, a furnace's fuel and progress, a label. This is **block data**. It is saved with the
chunk, goes when the block is replaced, lives where the world is decided (singleplayer, a hosted game, the dedicated server) and is
**not** sent to other players with the chunk.

**The engine (two functions)**

| | |
|---|---|
| `engine.get_block_data(x, y, z)` | `nil`, or `{ values = { key = "text" }, lists = { name = { { item = "iron", count = 3, meta = "..." }, { item = "", count = 0 } } } }` (an empty slot is `item = ""`) |
| `engine.set_block_data(x, y, z, data)` | replaces everything. `nil` or an empty table removes it. Numbers and booleans in `values` are saved as text. Cut to: 24 values (keys 32 bytes, values 256), 6 lists of up to 64 slots, item names 64 bytes, stacks up to 4096, stack meta 128 bytes. Returns false on a joined game |

**containers.lua** - `local containers = require("containers")`

```lua
containers.register("chest", { description = "Chest", texture = { top = "chest_top.png", sides = "chest_side.png" },
                               lists = { main = 27 } })    -- a block with a 27-slot list called "main"
containers.install()                                       -- once: placing sets the lists up, breaking drops the contents

local c = containers.at(x, y, z)       -- a handle on any block's data
c:add("main", "cobble", 70)            -- returns how many did not fit
c:take("main", "cobble", 10)           -- returns how many were taken
c:stack("main", 1)                     -- item, count, meta (nil when empty)        c:set_stack("main", 1, "iron", 3)
c:contents("main")  c:count("main", "cobble")  c:is_empty("main")  c:size("main")  c:resize("main", 9)  c:clear()
c:get("owner")  c:set("owner", "Gerold")  c:number("fuel", 0)
c:drop_all()                           -- everything on the ground
containers.swap(x, y, z, "other_block")  -- another block in the cell, data kept (set_block of a different block removes the data)
containers.set_stack_size("bucket", 1)   -- how many fit in a slot (default 64)
```
A right-click on a container calls the listeners of `containers.on_open(fn)` - `fn(x, y, z, block, player)`, return `true` if a screen was
opened. With none, the contents are written in chat. The `containers` mod below registers the listener that opens the screen.

**furnaces.lua** - `local furnaces = require("furnaces")`

```lua
furnaces.register_recipe({ input = "iron_ore", output = "iron_ingot", count = 1, time = 10 })   -- time = seconds per item
furnaces.register_fuel("coal", 80)                                                              -- seconds one item burns
furnaces.register("furnace", { description = "Furnace", texture = { top = "t.png", sides = "front.png" },
                               lit_texture = { top = "t.png", sides = "front_on.png" }, speed = 1, fuel_efficiency = 1, light = 13 })
furnaces.install()
```
`register` makes `furnace` and `furnace_lit` (swapped while it burns, with the data kept) and a cooking step once a second while a player is
near. A furnace has three one-slot lists, `input`, `fuel` and `output`, and the values `burn`, `burn_total` and `cook`.
`furnaces.recipe_for(item)`, `furnaces.fuel_time(item)`, `furnaces.is_lit(x, y, z)`, `furnaces.progress(x, y, z)` (the arrow, 0..1),
`furnaces.burn_left(x, y, z)` (the flame, 0..1), `furnaces.insert(x, y, z, list, item, count)`, `furnaces.take_output(x, y, z)`,
`furnaces.on_smelt(fn)` (`fn(x, y, z, input, output, count)`), `furnaces.step(x, y, z, dt)` (one step by hand).

**The `containers` mod** (`games/craft_and_ruin/mods/containers`) is a chest and a furnace on these libraries, with recipes and fuels for the
items the game has (cobble to stone, sand to glass, clay to brick, ores to ingots, logs to charcoal; coal, logs, planks and sticks burn).
Add yours from any mod: `furnaces.register_recipe{...}`. Debug commands: `/container list`, `/container put <list> <item> [n]`
(creative players), `/container take <list> [item] [n]` act on the container you right-clicked last.

**Good to know**
- Breaking a container by hand drops its contents (not in creative). Destroyed any other way - an explosion, water, `set_block` - the data goes.
- A furnace only works while a player is within the active area, and takes at most 5 seconds of work at a time: no catching up for time spent away.
- On a joined game the data functions return nil/false: the screen asks the server by mod messages (below).

**The container screen** (`containers_mod/screen.lua`, loaded by the mod)
Right-click opens a `ui_kit` form (`lualib/ui_kit.lua`, same look as the other engine screens; the mod now needs that file): the container's slots on top, your inventory and hotbar below.
Left click picks up / places / swaps a stack, right click takes half or places one, shift-click moves a stack to the other side
(furnace: smeltable items to input, fuel to fuel, never into output). The furnace screen draws the flame and the progress arrow.
Give a block your own layout with `screen = { title=, height=, slots = { {list, index, x, y}, ... }, draw = fn }` in its definition; a
plain chest gets a 9x3 grid.

Messages (text, so the same code works in singleplayer and on a server):
- client -> server `containers:open "x,y,z"`, `containers:set` (slot change), `containers:close`
- server -> client `containers:state` (full contents, pushed every 0.5 s while open), `containers:result` (accepted / refused)

Every slot change is compare-and-set: the server applies it only if the slot still holds the stack the client expected, so two
players in one chest never duplicate or lose items. The server also checks reach (8 blocks), that the block is still a container, and
that the item is accepted by the slot (`accepts`). Player inventories stay client-owned in this engine, so a modified client can still
invent items for itself; the screen does not add protection against that.

Not included: drag-and-drop between slots (clicks only, though kit's `f:item` supports it), drag-to-spread, double-click gather, throwing the pointer stack out of the window (it returns to your inventory on close), and the thin client (no game Lua) cannot open the screen yet.
