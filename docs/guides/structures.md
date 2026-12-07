# Structures, villages and biomes

Two base libraries (no survival mod needed):

* **`structures`** (`lualib/structures.lua`): buildings, ruins and villages as templates (text or JSON) with rules for where the world generator puts them.
* **`biomes`** (`lualib/biomes.lua`): what biomes exist and what they are like (climate, tags), as plain data other mods can ask.

Runnable example: `examples/structures_basics/`. Real use: `games/craft_and_ruin/mods/creatures/villages.lua`.
Tests: `tests/structures_test.lua` (plain Lua, no engine).

## A structure

```lua
structures.register("mymod:hut", {
    template = {
        palette = { ["#"] = "planks_oak", ["."] = "air", D = { "door_n", "door_e", "door_s", "door_w" } },
        layers = {                                   -- bottom layer first; rows run north to south, characters west to east
            { "#####", "#####", "#####" },
            { "#...#", "#...#", "##.##" },
            { "#####", "#####", "#####" },
        },
    },
    generate = { biomes = { "#village" }, spacing = 96, separation = 24, chance = 0.5, rotate = true },
})
```

Or the same table as JSON in your mod: `file = "structures/hut.json"` (`{ "palette": {...}, "layers": [[...]] }`). A flat list also works:
`template = { blocks = { { x, y, z, "name" }, ... } }`.

**The palette.** A character maps to
* a block name: `"planks_oak"`
* `"air"`: clears the block
* a list of four names: the block for each quarter turn, so a block that faces somewhere (door, stairs, sign) follows the building
* `"a|b|c"`: the first block that exists in this game (so your village works in games without `glass`)
* `"@kind"`: a spawn marker, see below
* a character left out of the palette must be a space, which leaves whatever was there

The template's *front* faces south (+z) at turn 0. The lowest layer is the floor and replaces the top layer of ground.

## Placing by hand

```lua
structures.place("mymod:hut", x, y, z, { rotation = 1, mirror = false, swap = { planks_oak = "planks_spruce" } })
structures.size("mymod:hut")     -- w, h, d
```

`swap` changes block names for this one placement (another look, same building).

## In the world generator

Your `generate_chunk` calls this once at the end:

```lua
structures.generate(chunk, chunk_x, chunk_z, { seed = world_seed, height = get_surface_height, biome = get_biome })
```

`height(x, z)` gives the y of the top block and `biome(x, z)` the biome name; `height` and `biome` default to the global functions
of those names, `seed` to 0. Craft & Ruin already does this. After that, any mod can add structures with `structures.register`.

Every chunk works out the same candidate positions from the world seed, so a building standing on a border is built whole, and nothing depends on the
order chunks are made in. `structures.find(id, x, z, radius, ctx)` uses the same maths to answer "where is the nearest?" (`/locate <id>` in game).

### The rules (`generate = {...}`)

| field | meaning |
|---|---|
| `spacing`, `separation` | at most one per `spacing` x `spacing` blocks square, placed at least `separation` blocks from the next square's one (Minecraft's structure sets work the same way) |
| `chance` | 0..1: the share of squares that get one |
| `biomes` | biome names or `#tags` (see below); leave out for anywhere |
| `rotate`, `mirror` | random quarter turn / left-right flip |
| `max_slope` | how much the ground may differ across the footprint (default 3) |
| `y = { min, max }` | height limits (surface: where the ground must be; underground: where it is put) |
| `ground = "underground"` | dungeon style: a random depth in `y`, under the surface |
| `foundation = "cobble"` | fills the gap under the floor on a slope |
| `offset_y` | sink (negative) or raise the floor |
| `salt` | change it to get a different arrangement of the same structure |

Everything under water or over `y.max` is skipped. Changing a structure someone else registered: `structures.override("creatures:village", { generate = { chance = 0.2 } })`.

## Villages

```lua
structures.register_village("mymod:village", {
    center = "mymod:well",                                            -- a structure id
    buildings = { { "mymod:house", 5 }, { "mymod:farm", 3 } },        -- { id, weight }
    count = { 6, 11 }, radius = 40, path = "gravel",
    generate = { biomes = { "#village" }, spacing = 384, separation = 160, chance = 0.7 },
    styles = { { biomes = { "desert" }, swap = { planks_oak = "terracotta_yellow" } } },   -- another look in other biomes
})
```

Buildings are placed round the centre without overlapping, each on its own ground height, turned to face the centre, skipped if the ground is too steep
(`generate.max_slope` of the building) or wet. Paths run from each building to the centre.

## Spawn markers

Villagers cannot be created while the world is being generated. Put `"@creatures:villager"` in a palette instead: a (see-through) marker block is built. The
first time a player is near it, the marker turns into air and your function runs:

```lua
structures.on_marker("creatures:villager", function(x, y, z) entities.spawn("creatures:villager_farmer", x + 0.5, y, z + 0.5, {}) end)
```

Use it for mobs, chests (`engine.set_block(x, y, z, "chest")` and fill it), signs, anything that needs the running game.
*Limit:* this relies on ABMs, which run near players only; it has been checked structurally, not with a joined player, in this build.

## Biomes

```lua
biomes.register("mymod:cherry_grove", {
    title = "Cherry Grove",
    temperature = { 0.0, 0.4 }, humidity = { 0.5, 1.0 },       -- -1..1, a number or { min, max }
    continentalness = { 0.1, 1 }, erosion = { -1, 0.3 },       -- optional
    tags = { "forest" },
    surface = { top = "grass", filler = "dirt", stone = "stone", depth = 3 },   -- optional: used by the simple mapgen
})
biomes.has_tag("plains", "village")            biomes.list({ tag = "forest" })
biomes.matches("desert", { "#village", "plains" })
biomes.pick({ temperature = 0.2, humidity = 0.8 }) --> "mymod:cherry_grove"   (closest fit; `weight` breaks ties)
```

* A game that already names its biomes plainly declares them with `biomes.declare("plains", {...})` (Craft & Ruin does, in `terrain_gen/biomes.lua`).
* The registry does **not** choose where biomes appear: the game's terrain code does. `biomes.pick` is there for games that want data-driven choice
  (the simple mapgen, new games); today Craft & Ruin's own generator still has its own table and the registry describes it.
* With a `surface`, the biome is also given to `engine.register_biome` for the engine's simple Luanti-style mapgen.

## From Luanti and Minecraft

| Luanti | here |
|---|---|
| `core.register_biome{ name, node_top, heat_point, humidity_point }` | `biomes.register(id, { surface = {...}, temperature = ..., humidity = ... })` |
| `core.register_decoration{ deco_type = "schematic", schematic = ..., place_on = ..., biomes = ..., sidelen, fill_ratio }` | `structures.register(id, { template = ..., generate = { biomes, spacing, chance } })` |
| `core.place_schematic(pos, schematic, rotation)` | `structures.place(id, x, y, z, { rotation = n })` |
| `core.create_schematic` / `.mts` files | not supported; write the template as text or JSON (an importer for `.mts` is not built) |
| Minecraft structure sets (`spacing`, `separation`, `salt`) | the same names in `generate` |
| Minecraft jigsaw villages | `structures.register_village`: simple ring placement, not jigsaw pieces |

## Known limits

* Rotating turns the blocks' positions, not their built-in facing: use the 4-name palette lists for doors, stairs and signs. (Craft & Ruin's door and bed are multi-part blocks, so the village leaves doorways open.)
* One block per cell: no per-block data (chest contents, sign text) in templates; use a marker for those.
* Villages are placed on one flat reference per building; they do not flatten the whole village.
* The finished structure may overwrite trees and the like that stand in its way; the foundation fill is capped at 12 blocks.
