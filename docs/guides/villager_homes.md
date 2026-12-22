# Village homes: design them by hand

The houses the Hearthfolk builders put up are **JSON files** in `games/craft_and_ruin/mods/creatures/homes/`. Open one in any text editor, change it, and the next house a village builds looks different. Add your own by dropping in a file and listing it in `homes/index.json`.

Six designs come with the game:

| file | house | beds | chosen when |
|---|---|---|---|
| `cottage.json` | Starter Cottage, 5x5 | 1 | always possible (weight 3) |
| `duplex.json` | Family Duplex, two storeys with a stair and balcony | 4 | the village has 4+ people |
| `lodge.json` | Timber Lodge, spruce logs and a porch | 2 | likelier in forest, taiga, snowy biomes |
| `stilt.json` | Coastal Stilt-House on logs, thatch roof, steps | 2 | water within about 10 blocks |
| `cavern.json` | Cavern Dwelling, stone bricks, iron-bar windows | 2 | the plot is stone or high up |
| `sanctum.json` | Rift Crystal Sanctum | 3 | Rift blocks exist, 8+ buildings, 10+ people, 15% chance |

## The format

A design is a **palette** (a letter for each block) and **layers** (a picture of the house, one floor slice at a time):

```json
{
 "id": "cottage",
 "name": "Starter Cottage",
 "weight": 3,
 "beds": [ { "x": 2, "y": 0, "z": 2, "facing": "south" } ],
 "palette": {
  "C": "$cobble",
  "P": "$plank",
  "G": "$glass",
  "D": { "door": "$door", "facing": "south" },
  "N": { "block": "$stair", "facing": "north" },
  "~": "air"
 },
 "layers": [
  { "phase": "shell", "y": 0, "x0": 0, "z0": 0, "rows": [
    ".......",
    ".LCCCL.",
    ".C...C.",
    ".LCDCL."
  ] }
 ]
}
```

* **rows** run **north to south** (the first row is `z0`), the letters **west to east** (the first letter is `x0`). `.` (or a space) means "leave this alone", so a layer only has to draw what is in that slice.
* **y**: `0` is the first block above the ground (where you stand), `-1` is the floor level, `1` and up are the walls and roof.
* **x0, z0**: where the top left letter sits. A hip roof that hangs over the walls uses `-1`. The centre of the design is (3, 3): that is the point it turns around, so keep the house about there.
* **The front of the house faces south** (`+z`). When the village builds it, the whole design is turned to face the street, **and everything in it turns with it**: stairs, doors, beds, logs lying on their side.

### Palette entries

| entry | meaning |
|---|---|
| `"cobble"` | a block by name (any block from any mod, e.g. `"rift:lantern"`) |
| `"$plank"` | a **material**: the block depends on the biome (below) |
| `"air"` | carve this cell out (a window opening, a doorway) |
| `{ "block": "stairs_wood", "facing": "north", "upside_down": true }` | a block with state: stairs (`facing`, `upside_down`, `shape`), slabs (`half`), logs (`axis`), mirrors... exactly what `engine.place_block` takes |
| `{ "door": "door_oak", "facing": "south", "hinge": "right", "open": false }` | a door. Give the **lower** half's cell; the upper half is made for you, so leave the cell above it empty (`.`) |
| glass panes | just use `"glass_pane"`: panes join their neighbours by themselves, so they come out right however the house turns |

Beds are not in the layers: list them under `"beds"` with the cell of the first (head) half and `facing`, the direction the second half lies in. Each bed is a bed in the village (more beds means more births) and a place for a villager to sleep. Keep both cells free of walls.

### Phases (the order the builders work in)

| phase | |
|---|---|
| `found` | foundation and floor |
| `shell` | walls, windows, doors, ceilings |
| `scaffold` | **scaffolding** round the house. It goes up before the roof and **comes down again by itself** at the end |
| `roof` | the roof |
| `inside` | furniture |

Layers are built phase by phase, lowest `y` first, so you can watch a house grow: stones first, then walls, scaffolding going up, the roof, and finally the scaffolding being taken away. Anything you put in a `scaffold` layer is removed again when the house is done.

### Materials (`$name`)

`plank plank2 log log2 cobble brick glass bars floor roof thatch fence stair door stool hearth pot` and for Rift homes `rift_wall rift_trim rift_roof rift_crystal`. Desert villages swap planks and logs for terracotta, taiga and snowy ones for spruce, savannas for acacia, jungles for jungle wood. A block that isn't in the game falls back to something plain (glass panes to glass, and so on). Use a plain block name where you don't want the swap.

### Choosing

```json
 "weight": 3,
 "biomes": { "taiga": 6, "forest": 6 },
 "requires": { "near_water": true, "stone": true, "rift_blocks": true, "min_population": 4, "min_built": 8 },
 "chance": 0.15
```

All optional. Builders roll among the designs that fit the plot, by `weight` (a biome entry replaces the weight there). `requires` rules out designs that don't fit; `chance` is the odds the design is even considered.

## From Lua

```lua
creatures.homes.register_json(decoded_table)        -- the same table a file holds
creatures.homes.register("mymod:hut", {             -- or build one with code
    name = "Hut", beds = 1,
    needs = function(ctx) return 2 end,            -- ctx = { biome, pop, beds, built, near_water, stone }
    build = function(B, pal)
        B.fill("found", 1, -1, 1, 5, -1, 5, pal("$floor"))
        B.walls("shell", 1, 1, 5, 5, 0, 2, pal("$plank"))
        B.set("shell", 3, 0, 5, "stairs_wood", { kind = "state", state = { facing = "south" } })
        B.hip("roof", 0, 0, 6, 6, 3, pal("$roof"))
        B.bed(2, 0, 2, 2)                            -- facing 0 north, 1 east, 2 south, 3 west
    end })
```

`B.set / fill / ring / walls / hip / scaffold` are the helpers the six built-in designs were first written with.

## Notes

* The plot is levelled over 9x9 blocks (x and z from -1 to 7 of the design), so a design should stay inside that.
* Edits take effect when the world loads; villages already built keep their houses.
* A mistake (a letter missing from the palette, an unknown phase) is printed to the log as `[Homes] ...` and that part is skipped.
* Verified in the Linux client only; Windows is untested.

## Slabs, stairs and scaffolding (changed Dec 2026)

- **Materials `slab`, `slab2`, `stair`, `stair2`, `cobble_slab`, `cobble_stair`** are real slab and stairs blocks now (the old `stair` pointed at a block that does not exist, so stairs became planks). A slab goes in a palette with its half: `"S": { "block": "$slab", "half": "top" }` (`bottom` is the default); stairs take `"facing"` and turn with the house.
- **Scaffolding never overwrites the house.** A scaffolding block is only placed on air, and when the scaffolding comes down only blocks that still ARE scaffolding are removed (top first), so a roof edge or porch that ended up on the same spot stays.
- **Builders climb.** For work above the walls the builder walks to the corner pole, climbs to the plates (see scaffolding.md, entities that climb), works from there, and climbs down before the clean-up.

