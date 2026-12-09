# Woods of Craft & Ruin

Every wood is the same set of pieces, so adding one is mostly copy and paste.

| Wood | Where it grows | Tree shape | Look |
|---|---|---|---|
| Dark oak | dark forests | giant 2x2 trunk, wide flat crown | very dark bark and planks |
| Mangrove | swamps (beside swamp oak) | crooked trunk, round crown | red-brown bark, red planks |
| Cherry | flower forests, meadows | crooked trunk, wide pink crown | purple-grey bark, pink planks, pink leaves (not biome-tinted) |
| Balsa | jungles, a little in savannas | tall straight trunk | pale wood, bright leaves; softer than the rest (hardness 1) |

Each wood has: log (axis rotation), planks, leaves (decay and drop saplings and apples like oak),
sapling, slab, stairs, sign, fence and fence gate, plus the usual recipes (planks, sticks, workbench,
slabs, stairs, signs, fences).

## Adding a wood
1. Textures in `core_blocks/textures/`: `<w>_log.png`, `<w>_log_top.png`, `planks_<w>.png`,
   `<w>_leaves.png`, `sapling_<w>.png`, `sign_<w>.png`. `/tmp`-style helper used for these four woods
   recolours the oak textures with a dark-to-light colour ramp (see the `ramp()` idea: map each pixel's
   brightness onto two colours).
2. Blocks `log_<w>`, `planks_<w>`, `leaves_<w>`, `sapling_<w>` in `core_blocks/biome_blocks.lua`.
3. A line in `woods` in `core_blocks/building_blocks.lua` (slab, stairs, sign) and in `fences/init.lua`
   (fence, gate; add the wood to `fences/tools/make_textures.py` and run it for the pictures).
4. A tree file `tree_types/trees/<w>.json` and its name in `tree_types/init.lua`. `"sapling"` makes
   the sapling block grow it; `"placement"` lists the biomes it generates in.
5. Add `leaves_<w>` to the leaf list in `terrain_gen/mapgen.lua` so trees can overwrite each other's
   leaves, and the wood name to `woods` in `survival/inventory.lua` for the starting recipes.

## Known limits
- A single sapling grows even the giant dark oak (Minecraft needs a 2x2 of saplings).
- Mangrove has no roots/propagules and cherry no petals yet.
- Acacia has leaves and logs but still no planks, slab or sapling.
- Natural generation in the right biomes was not looked at in a world; only grown by `trees.grow`.
