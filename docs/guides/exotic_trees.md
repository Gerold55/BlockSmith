# Exotic Trees (Craft & Ruin, `exotic_trees` mod)

Three trees with their own wood. Everything is in `games/craft_and_ruin/mods/exotic_trees/`; nothing else is edited.

| tree | where it grows | blocks | extras |
|---|---|---|---|
| Weeping Willow | swamps | `log_willow`, `planks_willow`, `leaves_willow`, `sapling_willow` | `weeping_vines` hang from the canopy, `fen_moss` under it |
| Rainbow Eucalyptus | jungles (common), forests, swamps | `log_eucalyptus` ("Rainbow Log"), `planks_eucalyptus`, `leaves_eucalyptus` ("Fragrant Leaves"), `sapling_eucalyptus` | `fragrant_leaf` |
| Baobab | savannas | `log_baobab` (2 x 2 trunk), `planks_baobab`, `leaves_baobab`, `sapling_baobab` | `baobab_seed`, `fiber_cord` |

Each wood also has `slab_`, `stairs_` and `sign_` blocks. With the survival mod: 1 log -> 4 planks, planks -> workbench / sticks / slabs / stairs / signs.
Leaves drop their sapling and the extras (chance 5-8 %).

Grow one by hand: `trees.grow("craft_and_ruin:willow", x, y, z, { force = true })` (also `:eucalyptus`, `:baobab`).
Change where they grow: the `placement` tables at the end of `init.lua`. The textures are stand-ins made by `tools/make_exotic_tree_textures.py`; replace the pngs in `textures/`.

Not done: chests, fences and lecterns in these woods (their wood lists live in other mods); weeping vines hang only as part of a willow tree (they can't be placed to climb).
