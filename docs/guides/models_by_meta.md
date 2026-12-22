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

## Models that join their neighbours (fences, walls, panes, wires)

A block can draw an **arm** towards each side that has a neighbour it joins. You write two models: the centre and ONE arm, written
pointing **north** (-z). The engine draws the centre, then the arm towards every joined side, turned for east, south and west
(and tipped for up and down). Nothing is stored in the block: it is worked out every time the block is drawn, so placing or breaking
a neighbour changes it at once. Example mod: `examples/connecting_models/`.

```lua
engine.register_block("fence", 0.4, 1.0, 0.4, "planks.png", nil, {
    model = "fence_post",                      -- always drawn
    connect_model = "fence_arm",               -- one arm, pointing north; turned for the other sides
    connects_to = { "solid", "fence" },        -- what it joins
    joins = "fence",                           -- a label other blocks can list: a gate says connects_to = { "fence" }
    selection_box = { 0.3, 0, 0.3, 0.7, 1, 0.7 },
})
```

* `connects_to` is a list. Each entry is **a block name**, **`"solid"`** (any plain full opaque block), or **a label** that other blocks
  carry in `joins`. A block always joins its own kind.
* `connect_model` takes the same forms as `model`. When one arm model will not do (a wire that looks different going up),
  give each side its own: `connect_models = { north = "...", east = "...", south = "...", west = "...", up = "...", down = "..." }`;
  a side left out uses `connect_model`.
* The arms are only *drawn*. What you aim at and bump into is still the one `selection_box` (and `collision_box`): make it the post,
  or a box as wide as the arms reach.
* The hotbar, inventory and hand show the centre model only.
* Neighbours in chunks that are not loaded do not connect (an arm can appear a moment later at a chunk edge).
* It combines with `model_by_meta` (the centre follows the meta) but not with `rotation = "facing"` for the arms: arms turn to their side,
  not with the block.

Checked in the real client (singleplayer, screenshots): a row of five fences drew rails between the posts; a lone fence had
none; an L corner joined; a fence beside a stone block grew an arm towards it; breaking the middle fence of the row removed the rails
on both sides at once. Not checked: over a network (the definition travels as the same property table, so it should arrive),
a server that does not draw anything needs none of it; Windows and OpenBSD builds; arms tipped up and down only seen once (a
horizontal rail turned up looks odd: give `connect_models.up` / `.down` their own models).

## Small helpers that came with it

```lua
engine.set_meta(x, y, z, meta [, flags])     -- change only the meta; returns false on air
engine.update_around(x, y, z [, radius])      -- radius 1 = engine.update_neighbors; radius 2 also wakes the neighbours of solid neighbours
engine.set_block(x, y, z, name, { emit = true })   -- also fires "block_placed" (player = nil)
engine.set_block(x, y, z, name, { update = false }) -- silent (already existed)
```

## The centre can change with the joined sides (`connect_center_models`)
A pane needs a centre post that **leaves out the faces an arm covers** (Minecraft does the same), or the post shows as a pole inside the glass. Give one
centre model per combination of joined sides, keyed by a number: bit 1 = north, 2 = east, 4 = south, 8 = west.

```lua
connect_center_models = { [0] = "pane_post_0", [1] = "pane_post_1", ..., [15] = "pane_post_15" },   -- [0]: nothing joined
```
Missing entries use `model`. Only the four sides count (up / down do not). Used by the glass panes in `games/craft_and_ruin/mods/fences/init.lua`.
