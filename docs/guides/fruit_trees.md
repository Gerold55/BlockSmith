# Fruit trees (Craft & Ruin)

Fruit trees work like the ones in Pam's HarvestCraft: a sapling grows into a small tree, its leaves
grow fruit that ripens in three stages, and you pick the ripe fruit with a **right-click**. The tree
stays and fruits again.

Part of the **farming** mod (`games/craft_and_ruin/mods/farming/fruit_trees/`), so all crops live together.

## Playing

| Species | Fruit item | Food (hunger / saturation) | Found in |
|---|---|---|---|
| Apple | `apple` (the existing one) | 4 / 2.4 | forest, plains, meadow, flower forest |
| Pear | `fruit_pear` | 4 / 2.4 | forest, meadow, plains |
| Plum | `fruit_plum` | 3 / 2.4 | forest, birch forest, meadow |
| Cherry | `fruit_cherry` | 2 / 1.2 | flower forest, meadow |
| Peach | `fruit_peach` | 4 / 3.0 | plains, meadow, savanna |
| Orange | `fruit_orange` | 4 / 2.4 | savanna, plains |
| Lemon | `fruit_lemon` | 2 / 1.2 | savanna, jungle |
| Lime | `fruit_lime` | 2 / 1.2 | jungle, swamp |
| Banana | `fruit_banana` | 3 / 2.4 | jungle |
| Mango | `fruit_mango` | 5 / 4.0 | jungle, savanna |

* **Wild trees** are planted by the terrain mod in those biomes (a few among the ordinary trees).
* **Saplings** (`<name>_sapling`): fruit leaves drop them (like any leaves), or craft
  **fruit + oak sapling** (shapeless). Plant on grass or dirt with room above; it grows on random
  ticks, in light.
* **Fruit** hangs under the leaves, in three pictures: small green, half ripe, ripe.
* **Right-click** a ripe fruit: 1-2 fruit drop and it goes back to the first stage. Breaking it
  gives the fruit too. Cut the leaf over it away and it falls off.
* In multiplayer the joined player's click is sent to the server (`fruit_trees:pick`), which checks the
  player is within 8 blocks and uses the same checked edit as any block change (spawn protection etc.).

## Adding a species (modders)

```lua
fruit_trees.register{
    name = "fig", description = "Fig",
    food = { 3, 2.4 },                       -- survival.register_food; omit = not edible
    texture = "fig.png",                     -- the item
    stage_textures = { "fig_1.png", "fig_2.png", "fig_3.png" },
    sapling_texture = "fig_sapling.png",
    yield = { 1, 3 },
    fruit_chance = 0.06, grow_chance = 0.12, sapling_chance = 0.2,
    tree = { height = 3, height_rand = 2, radius = 2 },
    placement = { { biome = "savanna", weight = 1 } },
}
```

This registers `fig_leaves`, `fig_fruit_1..3`, `fig_sapling`, the item `fruit_fig` (or `item = "..."`;
an item that already exists is used as it is), the tree `fruit_trees:fig` and the sapling recipe.

Other functions: `fruit_trees.get / list / is_fruit / is_ripe / species_of`,
`fruit_trees.harvest(x, y, z [, player])`, `fruit_trees.on_harvest(fn)`,
`fruit_trees.grow_fruit(x, y, z)` and `fruit_trees.advance(x, y, z)` (the random ticks' steps).

## Tests

`games/craft_and_ruin/mods/farming/fruit_trees/tests/fruit_trees_test.lua` (38 checks, plain Lua with a stub engine).
