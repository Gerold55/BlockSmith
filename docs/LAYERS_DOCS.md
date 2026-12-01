### Layers and snow

`pattern = "layers"` makes a block that is 1 to 16 layers high, each layer `1/max` of a block. Snow is the example.

```lua
engine.register_block("moss_layer", 1, 1, 1, "textures/moss.png", nil, {
    pattern = "layers", layers = { max = 8, soft = true },
    walkable = true, behavior = "solid", hardness = 0.1,
})
```

- **Metadata** bits 0-3 are the layer count minus one. Use `engine.get_block_state(x, y, z).layers` / `.max_layers`, `engine.set_block_state(x, y, z, { layers = 3 })` or `engine.place_block(x, y, z, name, { layers = 3 })`.
- **Shape**: the selection box, collision, item icon and held block all follow the layer count.
- **`soft = true`** (default): the top layer has no collision, like Minecraft's snow. One layer is walked straight through; n layers stop you (n-1)/max of a block up. `soft = false` collides with the whole shape.
- **Placing**: with the same block in hand, clicking the top of it (or its cell) adds a layer. A single soft layer gives way to any block you put there.
- Never waterloggable, lets light through.

`lualib/layers.lua` adds the behaviour: `require("layers")`.

| | |
|-|-|
| `layers.register(name, def)` | registers the block (`description`, `texture`, `max`, `soft`, `hardness`, `tool`, `drops`, `support`, `melt`) and its ABMs: falls apart without support, melts near block light |
| `layers.is_layers(name)`, `layers.max(name)` | |
| `layers.get(x, y, z)` | `name, count` or nil |
| `layers.set(x, y, z, name, n)` | n layers (0 = air) |
| `layers.add(x, y, z, name, n)` | adds layers, returns how many didn't fit |
| `layers.remove(x, y, z, n)` | takes layers, returns how many |
| `layers.on_melt(fn)` | `fn(x, y, z, name, left)` |

Breaking drops one item per layer. On a server the count comes from `can_edit_block`, so the mod wires two hooks (see the header of `layers.lua`; the snow mod does it).

**Snow mod** (`games/craft_and_ruin/mods/snow`): `snow` layers, `snowball`, `packed_ice`, `blue_ice`; snowy grass follows the snow above it; ice melts near block light 12+; snowfall piles `snow.settings.accumulate` layers (4; `snow.settings.stack_chance` is the chance of a new layer on top of snow already there) wherever `weather.is_cold(x, z)` and it rains or snows, near every player (`rate` columns per second within `radius`). `snow.add_layers(x, y, z, n)`, `snow.can_snow(x, y, z)`, `snow.is_snowy(x, y, z)`, `snow.on_snowfall(fn)`. Recipes: 4 snowballs = snow block, snow block = 4 snowballs, 3 snow blocks = 6 snow layers, 9 ice = packed ice, 9 packed = blue ice.
