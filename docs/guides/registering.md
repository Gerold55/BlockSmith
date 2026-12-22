# Registering blocks and items

One call, one table. The order of the settings never matters, and a new setting never changes the call.

```lua
engine.register_block("ruby_block", {
    texture     = "ruby_block.png",       -- one picture, or { top = "..", bottom = "..", sides = ".." }
    color       = { 1, 1, 1 },            -- optional tint (0..1, or 0..255); default white
    description = "Block of Ruby",
    hardness    = 5, tool = "pickaxe",
    groups      = { ruby = 1 },
})

engine.register_item("ruby", {            -- a flat item that is never put down
    image       = "ruby.png",
    description = "Ruby",
})
```

`texture` (alias `textures`), `color` and `overlay` are read by the engine; **every other key is the
block's setting**, exactly as before (`hardness`, `groups`, `model`, `on_rightclick`, ...). The table
you pass is what `engine.registered_blocks[name]` returns.

## Items and the 3D icon
- A block shows as a 3D cube in the inventory and hotbar; blocks with a `model` (fences, walls, gates)
  show that model, turned like Minecraft's. Do **not** give those an `inventory_image`.
- `image = "x.png"` (same as `inventory_image`) makes a flat picture. Because a flat picture means "an item",
  such a block is not put down on right-click. `register_item` sets that for you.
- `placeable = true` overrides it: a block with a flat picture that *is* placed (iron bars). `placeable = false`
  makes any block un-placeable.

## The old form still works
`engine.register_block(name, r, g, b, texture, overlay, props)` is unchanged, so no mod has to change.
New code should use the table form. A wrong call gives a readable error, e.g.
`engine.register_block(name, def): the second argument must be a table ...`.

## Fix in this change: fences could not be placed
Fences had a flat `inventory_image`, which the engine reads as "item, not a block", so right-click did
nothing. Fences, gates and walls now use their 3D model as the icon, and bars use `placeable = true`.

## Logs and other rotated blocks (`rotation = "axis"`)
A log is placed along the face you click (top/bottom face: upright; a side: lying that way), like Minecraft.
Fixed: a block put down always starts with its own rotation. Before, the cell kept the rotation of
whatever was there before (digging a lying log left that rotation in the air), so the next log
could come out lying the wrong way at random.
