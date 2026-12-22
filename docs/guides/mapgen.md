# Map generation and biomes

World generation is made of data you can change, in the same two places it always was:

| Where | What it is | Used for |
|---|---|---|
| **A game's `generate_chunk`** (Craft & Ruin: `games/craft_and_ruin/mods/terrain_gen`) | The game owns the whole world: `generate_chunk(chunk, cx, cz)`, `set_world_seed`, `get_biome(x, z)`, `get_surface_height(x, z)`. | Minecraft-style worlds: many noise fields, rivers, volcanoes, structures. |
| **The engine's simple mapgen** (`engine.set_mapgen_style("v6" \| "v7" \| "superflat")`, `engine.register_biome`) | Luanti-style: a style picks the land shape, registered biomes pick the blocks by heat and humidity. | Small games and mods that just want terrain. A game's own `generate_chunk` always wins over it. |

Nothing about *which biomes exist* is built into the engine. Both places read registered definitions.

## Craft & Ruin: everything is a registration

Craft & Ruin's world generator (`games/craft_and_ruin/mods/terrain_gen/mapgen.lua`) is a small pipeline that knows nothing about
any particular biome. All of Craft & Ruin's content is registered in `default_biomes.lua`, the same way a mod would do it. A game
can leave that file out and register its own world; a mod can replace (same id) or remove any piece.

| Thing | Register | What it is |
|---|---|---|
| **Biome** | `terrain.register_biome(id, def)` | where it appears (`when`, `priority`), what grows (`decor`), the ground (`surface`), colours, hooks |
| **Column field** | `terrain.register_field(name, fn)` | your own number per column, usable in any `when` |
| **Sea bed rule** | `terrain.register_bed(id, def)` | what lies under water (first matching rule wins) |
| **Underground patch** | `terrain.register_patch(id, def)` | blobs of any block in the stone: dirt, gravel, ores... |
| **Stage** | `terrain.register_stage(id, def)` | a step of the generator (ground, lava, water, plants, reeds, patches, trees, structures); add, replace or remove any |
| **Shaper** | `terrain.register_shaper(id, def)` | reshape every column after the land is worked out |
| **Trees** | JSON files, `trees.register_json` | trunk and foliage placers; `placement` says which biomes |
| **Structures** | `structures.register` | buildings and villages (`docs/guides/structures.md`) |

Each has `unregister_*` / `remove_*`. Ores are patches with ore defaults: `terrain.register_ore(id, { block, count, radius, y })`.

### Settings: `terrain.configure{ ... }`

Call it from a mod (every generator thread runs the same mods, so they all agree). Chunks already built stay as they were.

| Setting | Default | |
|---|---|---|
| `sea_level` | 62 | height of the water surface |
| `land_level` | 0 | where the land's height curve sits. `0` = follow `sea_level` (land and sea move together); a number = the land stays there and `sea_level` only floods or exposes it |
| `ocean_depth` | 1 | scales how far the sea floor lies below the coast. `2` = twice as deep; land is untouched, so deep oceans need no tall mountains |
| `land_height` | 1 | scales the broad rise of the land above the coast |
| `mountain_height` | 1 | scales hills and mountains on top of the land (`0.5` = half as tall) |
| `climate_scale` | 1 | bigger = larger temperature / humidity zones |
| `climate_spread` | 1.6 | how extreme the climates get (more hot deserts and snowy places) |
| `continent_scale` | 1 | bigger = larger oceans and continents |
| `erosion_scale` | 1 | bigger = larger mountain and hill regions |
| `river_width` | 0.07 | 0 = no rivers |
| `volcano_chance`, `volcano_cell` | 0.5, 640 | chance per cell; 0 = no volcanoes |
| `border_dither` | 0 | 0..1: ragged biome borders (that share of border columns borrows the neighbour's ground) |
| `border_blend` | 0 | 0..1: gradual blending across borders. Columns near another biome borrow its ground, with a chance that falls off with distance (noise-clumped, not a hard line) |
| `border_width` | 6 | 2..16: how many columns the blend reaches into a biome |

`terrain.set_base_height({ {continentalness, height}, ... })` replaces the height curve. Unknown names or non-numbers are refused with a clear error.
The sea and the shape of the land are separate: for a Minecraft-like world with deep oceans and modest hills, try `terrain.configure{ ocean_depth = 2, mountain_height = 0.6 }`; for a flooded world, `terrain.configure{ sea_level = 80, land_level = 62 }`.
Craft & Ruin's own rules (snow line, stony ground, snowy groves) and the structures library are measured from the sea, so they follow `sea_level`. Heights you write as plain numbers in your own rules (`y = {64, 90}`) do not; use `terrain.SEA + n` there.

### A biome

```lua
terrain.register_biome("crystal_flats", {
    priority = 2000,                       -- highest first; the newest wins a tie
    when = { y = {64, 90}, t_eff = {0.30, 0.55}, crystal = {0.68, 1} },   -- ranges on column fields, or function(col, x, z) -> bool
    decor = {                              -- what grows
        trees = 0.012, tree_gap = 2, tree_group = "crystal_flats",   -- chance per column; which trees.lua group
        bush = { chance = 0.03, tree = "mymod:small_crystal" },
        cover = 0.3, flowers = 0.2, tall = 0.1, fern = 0.05,         -- grass, flower patches, tall grass, ferns
        mushrooms = 0.03, reeds = false,                             -- (reeds: false = none at the water's edge)
        kelp = true, seagrass = 0.16,                                -- for water biomes
    },
    surface = function(b, col, wx, wz, slope) return b.gravel, b.stone, 4 end,   -- top, under, depth (nil = grass, dirt, 3)
    bed     = function(b, col, wx, wz, water_depth) return b.sand, b.sand end,    -- under water
    grass_color = { 145, 189, 89 }, foliage_color = { 104, 142, 100 },
    aurora = true,                         -- the aurora may show here
    -- hooks for the odd things:
    on_ground = function(s) end,           -- after the column is filled (the badlands' bands)
    on_lava_edge = function(s) end,        -- next to lava (obsidian crust)
    plants = function(s, roll, on_ground) return false end,   -- true = "I placed the plants"
    can_grow_tree = function(s, ok) return ok end,
})
```

`when` ranges use the column's fields: `y`, `temp`, `t_eff` (temperature after altitude), `hum`, `c` (continentalness: negative is sea),
`mountain`, `hills`, `bad` (badlands), `swamp`, `river`, `vd` (volcano distance), plus any field you register.
Describe a biome for other mods (tags, climate ranges used by villages and spawning) with `biomes.declare` (`docs/guides/structures.md`).

### A stage

```lua
terrain.register_stage("my_pillars", { order = 450, run = function(s)    -- scope "column" (default)
    -- s.chunk s.b (block ids) s.lx s.lz s.wx s.wz s.col s.y s.biome s.def s.decor s.water s.frozen s.slope s.cols s.top s.under
end })
terrain.register_stage("my_ruins", { order = 1150, scope = "chunk", run = function(s) end })   -- once per chunk: s.chunk s.cx s.cz s.x0 s.z0
terrain.remove_stage("reeds")
```

Order numbers: ground 100, lava 200, water 300, plants 400, reeds 500; patches 1000, trees 1100, structures 1200. Everything must depend
only on world position and the seed (never on which chunk is asked first), so chunk borders and every thread agree.

## Making your own game's world

A game does not need Craft & Ruin's file. It defines `generate_chunk(chunk, cx, cz)` and (optionally) `set_world_seed(seed)`, and can use
`noise.new{...}` (C++ noise), `trees.place_in_chunk`, `structures.generate`, and the biome registry:

```lua
local n = noise.new{ seed = 1, scale = 120, octaves = 4 }
function generate_chunk(chunk, cx, cz)
    for lx = 0, 15 do for lz = 0, 15 do
        local wx, wz = cx * 16 + lx, cz * 16 + lz
        local h = 60 + math.floor(n:get2d(wx, wz) * 20)
        for y = 0, h do chunk:set_block(lx, y, lz, engine.get_block_id(y == h and "grass" or "stone")) end
    end end
end
```

## The engine's simple mapgen: more than heat and humidity

```lua
engine.set_mapgen_style("v7")
engine.register_climate("fertility", { scale = 500, octaves = 2 })     -- a new 0..100 axis; or fn = function(x, z)
engine.register_biome({ name = "lush_valley", node_top = "grass", node_filler = "dirt", node_stone = "stone",
    heat_point = 50, humidity_point = 60, parameters = { fertility = {70, 100} }, tags = {"forest"},
    trees = { "mymod:oak" }, tree_chance = 0.01 })       -- trees: names of JSON trees (trees.lua); tested in a real engine run
engine.get_climate(x, z)   -- { heat=, humidity=, fertility=, ... }
```

The closest biome wins; each extra `parameters` axis adds to the distance (outside its range only), so you can add as many axes as you like.

## Example and tests
`examples/biome_basics`, `tests/terrain_biomes_test.lua`, and `tests/terrain_chunks_test.lua` (checks Craft & Ruin's chunks against `terrain_golden.txt`, so a refactor cannot change the world). The C++ `noise.new{...}:get2d(x, z)` and `noise.hash` helpers (source/NoiseLua.h) are available to every mod for your own fields.


## Ore and patch shapes

`register_patch` / `register_ore` take an optional `shape`:

| shape | looks like | parameters |
|---|---|---|
| `"blob"` (default) | rounded lump | `radius`, `count` |
| `"vein"` | thin winding tube (capped at length 14) | `length`, `radius` |
| `"scatter"` | loose single blocks in a cluster | `size`, `radius` |
| `"sheet"` | flat layer | `radius`, `thickness` |
| `"river"` | ribbon winding across chunks, a long seam | `width` (0..1, noise band), `scale` |

All accept `y = {min, max}` and `block`. Example:

```lua
terrain.register_ore("coal_seam", { block = "coal_ore", shape = "vein", length = 12, radius = 1, count = 6, y = {min = 5, max = 80} })
terrain.register_patch("clay_river", { block = "clay", shape = "river", width = 0.15, scale = 90, y = {min = 40, max = 70} })
```

Shapes are deterministic per seed and cross chunk borders seamlessly. Covered by `tests/terrain_shapes_test.lua` (Lua level; not yet inspected visually in a client).

## Where ores appear: biomes, depth, volcanoes (new)

Every `register_ore` / `register_patch` can say WHERE it may appear. All fields are optional and combine; each is tested at the patch's centre.

| field | meaning |
|---|---|
| `biomes = { "desert", "#volcanic", "*" }` | only in these biomes (a name, a `#tag` from `biomes.lua`, or `*`) |
| `not_biomes = { "ocean", "#cold" }` | never in these |
| `depth = { 6, 40 }` | blocks BELOW THE SURFACE (instead of absolute `y = { lo, hi }`): coal near the top, diamonds deep |
| `volcano = true / false / { 0, 1.6 }` | near a volcano (within 2.2 radii), away from all volcanoes, or in a distance range (in radii) |
| `chance = 0.5` | only this share of the patches |
| `when = function(info)` | your own test; `info = { x, y, z, biome, surface, biome_tags }` |

```lua
-- sulfur only in volcanic biomes, 3 to 30 blocks under the surface, near a volcano
terrain.register_ore("sulfur", { block = "sulfur_ore", count = 6, radius = 2, depth = { 3, 30 }, biomes = { "#volcanic" }, volcano = true })
-- ruby only in cold mountains, deep, rare
terrain.register_ore("ruby", { block = "ruby_ore", shape = "vein", count = 2, depth = { 40, 90 }, biomes = { "#cold", "#mountain_slope" }, chance = 0.4 })
```
`terrain.list_ores()` returns what is registered (`{ { id, def }, ... }`) for guides or a prospecting item. A patch whose centre fails the tests is skipped whole, so ore veins never cross a biome rule half way; the result is the same from every chunk that touches the patch.

## Saltpeter and sulfur flats (`sulfur_flats`)
A biome that always rings a volcano: it starts where the basalt hills end (1.6 volcano radii) and runs out to about 2.15-2.55 radii (a volcano has clear ground to about 2.5 radii, so it never meets sea or mesas).
* `terrain.volcano_far(x, z [, max])` -> distance to the nearest volcano in its radii (nil if none within `max`, default 3). Use it to ring a volcano with your own biome.
* Ground: patches of **Saltpeter Crust** and **Sulfur Crust**, coarse dirt and gravel between; **Sulfur Ore** and **Saltpeter Ore** veins in the 9 blocks under the surface. Both ores and crusts drop the items `sulfur` / `saltpeter`.
* Blocks and items live in `core_blocks/biome_blocks.lua` (textures from `core_blocks/tools/make_brimstone_textures.py`); gunpowder can also be crafted from coal + saltpeter + sulfur (3 powder).
* Biome id for mods and `/locatebiome`-style tools: `sulfur_flats` (tags `volcanic`, `hot`, `brimstone`). Checked in a real run on seed 1234: all four sides of the volcano at (-422, -175) have the ring.

## Volcanoes (changed Dec 2026)
Residual volcanoes are now real mountains: cone radius 34-47 blocks, 52-72 high with the top blown off, a small lava lake in the bowl of the crater and a short trickle of lava over a gap in the rim. The foot of the cone (basalt hills) is bare basalt, stone, ash, gravel and coarse dirt; grass only creeps in at the outer edge. The saltpeter and sulfur flats ring it, but never over a mountain or mesa. Checked on seed 1234 at (989, -325): rim 108, top 111, lava in the crater.

### Look of the volcano and the flats (reference picture, Dec 2026)
Jagged ridges on the cone (a ridge noise), three thin lava streams winding down the slopes from gaps in the rim, a small lava lake in the crater. In the flats: mostly white saltpeter crust with yellow sulfur patches, hot-spring pools (water ringed with yellow sulfur crust), bare dead trunks and dead bushes. Not done yet: smoke and steam particles, terraced steps in the crust, green-tinted acid water.
