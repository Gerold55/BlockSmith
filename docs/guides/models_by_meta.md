# Models that change: one block, many looks (`model_by_meta`) and vertical facing

Until now a block had **one** model. A wire with 16 power levels needed 16 blocks, a repeater with 4 delays needed 4 more. A
block's meta (a number 0 to 255 that the world saves for every block) can now choose the model:

```lua
engine.register_model("plate", { textures = { a = "stone" }, elements = { { from = {0,0,0}, to = {16,1,16}, faces = ... } } })
engine.register_model("pole",  { ... })
engine.register_model("tower", { ... })

engine.register_block("shape_block", 0.5, 0.5, 0.5, "stone", nil, {
    model = "plate",                                    -- the default look (meta without an entry)
    model_by_meta = { [0] = "plate", [1] = "pole", [2] = "tower" },
    selection_box = { 0, 0, 0, 1, 1, 1 },               -- give it: the box is measured from ONE model otherwise
})

engine.set_meta(x, y, z, 2)        -- the block at x,y,z is now a tower, no new block, no name to repeat
```

Rules:

* `model_by_meta` maps a meta value to anything `model` accepts: a registered model name, a model file, or a model written out as a table.
* A meta with no entry uses `model`. If you give only `model_by_meta`, the first entry is the default.
* It is the **client's** drawing that uses it; the server never needs the pictures. Block definitions reach joining players
  as the same property table, so it should arrive with them (checked in singleplayer only, not over a network).
* Do **not** combine it with `rotation = "facing"` on the same block: facing uses the low two bits of the meta for the turn.
  Use one or the other, or store the turn somewhere else (block name or block data).
* Give a `selection_box` (what you aim at, and what the outline wraps). Without one, the engine measures the first model it draws.

Checked in the real client: a block with three entries drew a flat plate, a short pole and a tall tower with a cap for metas
0, 1 and 2 (screenshot). Not yet: the item in the hand and hotbar always uses the default model.

## Vertical facing

`rotation = "facing_all"` has always stored 6 directions in the meta: 0 north, 1 east, 2 south, 3 west, **4 up, 5 down**. The
model now tips to match (the front of the model, its north side in the file, points up or down), and the box you aim at is
turned with it. Pistons, observers, dispensers and anything else with a front can point up or down.

```lua
engine.register_block("my_dispenser", 0.5, 0.5, 0.5, "stone", nil, { model = "dispenser", rotation = "facing_all" })
```

Checked in the real client: arrows with metas 0 to 5 point in six different directions (screenshot). Not checked: how the engine
sets meta 4 and 5 when a player places the block looking steeply up or down (the placement code was not changed).

## Not done yet: neighbour-aware models

A fence or a redstone-style wire that **connects to its neighbours** still needs one block per shape, or a mod that tells the
block its connections in the meta (then `model_by_meta` picks the shape: 16 metas cover 4 sides). The engine computing this
itself is on the roadmap.

## Small helpers that came with it

```lua
engine.set_meta(x, y, z, meta [, flags])     -- change only the meta; returns false on air
engine.update_around(x, y, z [, radius])      -- radius 1 = engine.update_neighbors; radius 2 also wakes the neighbours of solid neighbours
engine.set_block(x, y, z, name, { emit = true })   -- also fires "block_placed" (player = nil)
engine.set_block(x, y, z, name, { update = false }) -- silent (already existed)
```
