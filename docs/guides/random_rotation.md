# Random texture rotation (v63)

Minecraft turns the picture of grass and dirt by a random quarter turn so a field does not show a grid. BlockSmith does the same, and it is an API: any
game or mod switches it on per block.

```lua
engine.register_block("dirt", 1, 1, 1, "dirt.png", nil, { random_rotation = "top_bottom" })
engine.register_block("grass", 120, 200, 85, { top = "grass_top.png", bottom = "dirt.png", sides = "grass_side.png", random_rotation = true })
engine.override_block("stone", { random_rotation = "all" })      -- a block another mod registered
engine.get_random_rotation("dirt")                               --> "top_bottom"
engine.get_texture_turn(x, y, z, "top")                          --> 0..3 quarter turns that face gets (for decals, particles, items that must match)
```

| value | turned faces |
|---|---|
| `true`, `"top"` | the top |
| `"bottom"` / `"sides"` | the bottom / the four sides |
| `"top_bottom"` | top and bottom (what Craft & Ruin uses on dirt and grass) |
| `"all"` | every face |
| `false`, `"none"`, absent | none (the default: every existing block looks exactly as before) |

* The turn depends only on the block's position and face: the same on the server, on every client and after every reload, and it is not saved. It needs no
  shader (the Vulkan shaders are precompiled): the picture's corners are turned in the mesh, so it works in OpenGL and Vulkan alike.
* Pick **top / top_bottom** for dirt, grass, sand, gravel, stone; leave **sides** off for pictures with a "down" (grass sides, bookshelves, logs' bark). Turn the
  sides only for textures that look the same turned (rough stone).
* A grass block's overlay picture turns with its base (they share the face).
* Turned faces are not merged by the greedy mesher (a face that happens to get no turn still is), so a very large field has somewhat more quads than before.
  Switch it on where it helps.
* Only whole cubes. Models, plants, liquids, doors and turned shapes are not touched. Inventory icons are unchanged.

Not checked: Windows / Vulkan; the cost on very large worlds.
