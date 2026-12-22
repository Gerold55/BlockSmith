# Wall-mounted blocks (torches, signs, lanterns)

The wall torch in `core_blocks/torch.lua` is the reference pattern for any block that
sticks to the side of another block and falls off when its support goes away.

## The four parts

1. **Block with `rotation = "facing"`** - the low 2 bits of the meta say which way it faces
   (0 north/-z, 1 east, 2 south, 3 west). The model and the selection box turn with it.
   Author the model for one side only (the torch is written for a south wall) and let
   `rotation` do the rest.
2. **Placement with `engine.register_item_use(item, fn(pointed))`** - return `false` to
   keep the normal placing (torch on a floor), `true` when you handled the click.
   For a side face, pick the facing from `pointed.above - pointed.under`, check
   `engine.is_replaceable(above)` and `engine.is_opaque(under)`, then call
   `engine.set_block_meta(x, y, z, "torch_wall", facing)`. Outside creative take one item
   from the hotbar.
3. **`on_neighbor_change(pos, info)`** - fires when a neighbour is placed, removed or replaced.
   If `info.from` is the support cell and it is now replaceable, set the block to air and
   `engine.drop_item`. Guard with `engine.is_authority()` so only the server does it.
4. **`drops`** - the wall variant drops the normal item.

## Particles on a leaning model

`ambient_fx` emitters accept a function for `offset`: `function(x, y, z, name, meta)` returning
`{ox, oy, oz}`. The torch uses it to move the flame 0.14 toward its wall.

## Limits

Custom `register_item_use` placement does not go through `before_block_edit`, so protection
mods must also hook `block_broken`. The hotbar and hand show the flat sprite, not the 3D model.
