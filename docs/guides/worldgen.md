# Adding to the world: `worldgen`

`lualib/worldgen.lua` (the global `worldgen`, loaded by the base mod) lets any mod add **ores, plants, rocks, pools, buildings** to a world without replacing the world's generator.
It works on top of whatever made the terrain: Craft & Ruin's, the engine's simple mapgen, or your own `generate_chunk`.

It has two faces that mix freely:

* **Minecraft-like**: a *feature* (what) + *placement steps* (where) = a *placed feature*, sorted into *stages* (when).
* **Luanti-like**: `register_ore`, `register_decoration`, `register_on_generated`, with the usual field names.

## When it runs, and what it needs

The engine calls the hook `structure.register_on_generated` for every **new** chunk, after the terrain and the caves, on the world generator threads.
`worldgen` installs itself there. Chunks loaded from a save are not touched again.

**The same world every time.** Everything is worked out from the world seed and the position, never from which chunk happened to be made first. A feature bigger than a chunk
is started by the chunks around it too: each chunk asks its neighbours "do you start something that reaches me?" and draws the part that falls inside it. No tree is cut off at a
border. This needs to know the ground height and biome of chunks that do not exist yet, so it uses the game's own **`get_surface_height(x, z)`** and **`get_biome(x, z)`**
(Craft & Ruin has both; so does anything that uses `structures.generate`). A game without them can set `worldgen.height_provider = function(x, z)... end` and
`worldgen.biome_provider`; without any, features start inside their own chunk and are clipped at the border (`reach = 0`).

## 1. A first example

```lua
local P = worldgen.placement

worldgen.register_placed("mymod:ruby_ore", {
    stage = "underground_ores",
    feature = { type = "ore", block = "mymod:ruby_ore", size = 6, shape = "vein" },
    placement = { P.count(4), P.in_square(), P.height_range(5, 40), P.biome({ "#mountain" }) },
})

worldgen.register_placed("mymod:boulders", {
    stage = "surface_structures",
    feature = { type = "structure", structure = "mymod:boulder" },          -- a structures.lua template
    placement = { P.rarity(6), P.in_square(), P.heightmap(), P.biome({ "forest", "taiga" }) },
})
```

Read the placement list top to bottom. It starts with **one position, the corner of the chunk being made**. `count(4)` makes four copies, `in_square()` moves each to a random column of the chunk,
`height_range(5, 40)` gives each a random height, `biome(...)` throws away the ones in the wrong biome. What is left is where the feature is placed.

## 2. Features

`worldgen.register_feature(id, def)` or inline `feature = {... }`. `def.type` is one of:

| type | fields |
|---|---|
| `ore` | `block` (or `blocks = {...}`), `wherein` ("stone" or a list), `size` (8), `shape` = `scatter` / `blob` / `vein` / `sheet`, `spread` (scatter cube, 3), `discard_on_air` (0..1) |
| `simple_block` | `block` / `blocks`, `on = {ground}`, `only_in_air` (true), `height`, `height_max` (a stack: cactus, sugar cane), `next_to = {blocks}`, `next_to_count` |
| `patch` | like `simple_block`, plus `tries` (24), `xz_spread` (6), `y_spread` (2): flowers, mushrooms |
| `disk` | `block`, `radius = {2, 4}`, `half_height` (1), `targets`: sand / gravel / clay disks at the shore |
| `structure` | `structure = "mymod:ruin"`, `rotate` (true), `offset_y` |
| `random_selector` | `features = { { feature, weight },... }`, `default`: one of several, e.g. three kinds of tree |
| `sequence` | `features = {... }`: all of them in turn |
| (none) | `place = function(w, pos, rng, def)... end`: your own; `return true` if it placed something |

Ores only replace the blocks in `wherein`, one block at a time, so a vein through air or water just has gaps. They never write outside the chunk being made (the neighbour's
own turn draws its part).

## 3. Placement steps

`worldgen.placement` (`P`). Each takes the list of positions and returns a new list.

| step | does |
|---|---|
| `P.count(n)` / `{min, max}` / `fn(ctx)` | n copies of each position (`2.4` = two, and a 40% chance of a third) |
| `P.rarity(n)` | keeps each with the chance 1/n |
| `P.in_square()` | moves it to a random column of the chunk |
| `P.heightmap(kind)` | y = first free block above the ground (`"surface"`, `"ocean_floor"`, `"world_surface"` = above the water) |
| `P.height_range(min, max [, "trapezoid"])` | a random height (trapezoid favours the middle: Minecraft's diamonds) |
| `P.y_filter(min, max)` | drops positions outside that height |
| `P.biome(list)` / `P.not_biome(list)` | biome names, `#tags`, or a list |
| `P.random_offset(dx, dy, dz)` | each moved by -d..d |
| `P.filter(fn)` / `P.chance_by(fn)` | your own yes/no, or your own chance (distance to spawn, a noise...) |

Your own step is any `function(ctx, positions) -> positions`. `ctx = { rng, seed, cx, cz, height(x, z, kind), biome(x, z) }`.

## 4. Stages

Minecraft's order: `lakes`, `local_modifications`, `underground_structures`, `surface_structures`, `strongholds`, `underground_ores`, `underground_decoration`,
`fluid_springs`, `vegetal_decoration`, `top_layer_modification`. Inside a stage: by `order`, then by id. Add your own: `worldgen.register_stage("my_stage", { after = "underground_ores" })`.

A placed feature's other fields: `dimensions` (`{ "overworld" }` by default; `"*"` for all, or a list), `reach` (how many chunks around its start it can stretch into; 1),
`radius` (how far in blocks, 16: **make it smaller for ores and small features, it saves time**), `enabled`, `order`.

## 5. ```lua
worldgen.register_ore({ ore_type = "scatter", ore = "mymod:ruby_ore", wherein = "stone",
    clust_scarcity = 12 * 12 * 12, clust_num_ores = 4, clust_size = 3, y_min = 5, y_max = 40, biomes = { "mountains" } })

worldgen.register_decoration({ deco_type = "simple", place_on = { "grass" }, fill_ratio = 0.01, decoration = { "flower_red", "flower_yellow" },
    biomes = { "plains" }, y_min = 1, y_max = 120, height = 1, height_max = 2, spawn_by = { "water" }, num_spawn_by = 1 })

worldgen.register_decoration({ deco_type = "schematic", schematic = "mymod:cherry_tree", place_on = { "grass" }, fill_ratio = 0.003, rotation = "random" })

worldgen.register_on_generated(function(w, info)          -- info = { minp, maxp, seed, blockseed, chunk = { cx, cz }, dimension }
    -- w:set / get_id / is / fill / replace...: world coordinates, only the chunk being made
end)
```

How the numbers map: `clust_scarcity` is "one cluster per this many blocks": a chunk gets `16*16*(y_max-y_min+1) / clust_scarcity` clusters. `fill_ratio` is the share of columns that
get the decoration. `ore_type`: `scatter`, `blob`, `vein`, `sheet` (`puff` becomes scatter, `stratum` becomes sheet). Not supported yet, and said so once in the log: `noise_params`,
`noise_threshold` (noise-driven ores and decorations; `noise_params.offset` is used as `fill_ratio`), `sidelen`, `param2`. Not VoxelManip: `w` is the chunk being made, nothing else.

`place_on` is checked against the real block when the start lies in the chunk being made; when it lies in a neighbour's chunk the biome's `surface.top` is used if the biome has one.

## 6. Changing what other mods added

```lua
registry.on_mods_loaded(function()          -- after every mod has registered
    worldgen.set_enabled("othermod:ruby_ore", false)
    worldgen.modify("othermod:boulders", function(def) def.placement[1] = P.rarity(2) end)   -- twice as many
    worldgen.remove("othermod:cactus")
    print(table.concat(worldgen.list("underground_ores"), ", "))
end)
```

## 7. The view `w`, and random numbers

`w` is the chunk being made in **world coordinates**. `w:set(x, y, z, block)` returns false outside the chunk (ignored), `w:get_id`, `w:is(x, y, z, block | list)` (`nil` outside),
`w:set_if_air`, `w:fill(x1, y1, z1, x2, y2, z2, block)`, `w:replace(..., from, to)`, `w:surface(x, z)`, `w:in_chunk(x, z)`, `w.minp`, `w.maxp`, `w.seed`, `w.dimension`.
A block is a name, `"a|b"` (the first that exists) or an id.

Never use `math.random` in a feature: use the `rng` you are given (`rng:next()`, `rng:int(a, b)`, `rng:chance(p)`, `rng:pick(list)`, `rng:range(a, b)`), or `worldgen.rng(seed, a, b, c)`
for your own. They depend only on the world seed and the position, which is what makes the world come out the same whatever the order chunks are made in.

## 8. Tests, limits

`tests/worldgen_test.lua` (plain Lua with a fake chunk): numbers, steps, the four ore shapes, order-independence and borders, ore and decoration counts, stages, enable/modify/remove,
dimensions, errors. Not there yet: `lake` and `spring` features (they need to read fluids around them in neighbouring chunks), noise-driven ores and decorations, cave and ravine carvers
(the engine's own carver still runs first; add your own with `mapgen.register_density{ mode = "carve" }`), a feature that depends on what an earlier feature built in a *neighbour* chunk.
A joined player's game does not generate chunks: the server does.

## The engine hook directly

`structure.register_on_generated(function(chunk, cx, cz, dimension, seed) end)` runs for every new chunk, on the
world generator threads, with the same `chunk` object as `generate_chunk` (`get_block`, `set_block`,
`set_block_with_meta`). Those threads have their own Lua: they load the same mod files, but `print`, the world, the
player and entities do nothing there. Anything the function calls must be defined while the mod files load.
