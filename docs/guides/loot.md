# Loot tables

What a block, a mob or a chest gives you, in one place. Nothing to migrate: `drops = "item"` on a block and
`drops = { { "item", fewest, most } }` on a mob keep working. Loot tables are what they turn into, and what other mods can change.

Module: `lualib/loot.lua` (global `loot`). Example: `examples/loot_basics/`. Test: `tests/loot_test.lua`.
It does not need a survival mod.

## The short ways

```lua
engine.register_block("ruby_ore", 1,1,1, "ruby_ore.png", nil, { drops = "ruby" })             -- one thing (already worked)
entities.register("mymod:boar", { drops = { { "pork", 1, 3 }, { "leather", 0, 2 } } })        -- { item, fewest, most } (already worked)
-- new: a block can list drops too, each line with its own chance and conditions
engine.register_block("leaves", 1,1,1, "leaves.png", nil, { drops = {
    { "stick", 1, 2 }, { "apple", 1, 1, chance = 0.05 } } })
```

## Changing someone else's loot (this is why it exists)

Targets are `"block:<name>"`, `"entity:<name>"` (the name the mob was registered with, e.g. `entity:creatures:pig`)
or the id of a table of your own. Works from any mod, also one loaded before the game (override layers: see overrides.md).

```lua
loot.add_entry("block:iron_ore", { item = "flint", count = { 1, 3 }, chance = 0.25 })
loot.remove_item("block:gravel", "flint")         -- a name, or "#tag"
loot.set("block:stone", "cobble")                 -- replace everything
```

## Full tables (chests, fishing, bosses)

```lua
loot.register("mymod:chests/dungeon", {
    pools = {
        { rolls = { 2, 4 }, entries = {          -- roll 2 to 4 times, pick ONE entry per roll by weight
            { item = "bread", count = { 1, 3 }, weight = 10 },
            { item = "diamond", weight = 1 },
            { empty = true, weight = 4 },
        } },
        { each = true, entries = { { item = "torch", count = { 2, 6 } } } },   -- each = every entry on its own
    },
})
local stacks = loot.roll("mymod:chests/dungeon", { luck = 1 })   -- { { item = "bread", count = 2 }, ... }
```

An entry: `item = "name"`, `item = "#tag"` (one random member), `loot = "other:table"` (roll that one too) or `empty = true`;
`count = 3` or `{ min, max }`, `weight = 1`.
A pool: `rolls` (number or `{ min, max }`), `bonus_rolls` (extra rolls per point of `luck`), `each = true`, `chance`, `when`.

## Conditions (all must hold)

| Key | Meaning |
|---|---|
| `chance = 0.25` | or `{ base = 0.05, per_level = 0.02, enchant = "looting" }` |
| `tool = "pickaxe"` | tool type, item name or `#tag`; `not_tool` is the opposite |
| `min_level = 2` | tool harvest level |
| `enchant = "silk_touch"` | needs it (a list means any of them); `no_enchant` is the opposite |
| `killer = "player"` | mobs killed by a player only |
| `bonus = { enchant = "fortune", per_level = 1 }` | adds 0..level*per_level to the count |
| `when = function(ctx) ... end` | anything else |

`ctx`: `tool`, `tool_type`, `tool_level`, `enchants`, `luck`, `killer_is_player`, `pos`, `block`, `random`.
The engine fills it in when a block is dug or a mob dies; when you call `loot.roll` yourself pass what matters.

## JSON

```json
{ "block:coal_ore": [["coal", 1, 2], { "item": "diamond", "chance": 0.01 }],
  "mymod:fishing": { "pools": [ { "entries": [ { "item": "raw_fish", "weight": 60 } ] } ] } }
```
`loot.load_file("loot.json")` (relative to your mod). `when` functions are Lua only.

## Changing a table that does not exist yet

`loot.set("creatures:shear/white", ...)` from a mod that loads *before* the game's mods is fine: your change is kept
and applied on top once the table is registered, whichever mod registers it. A table nobody ever registers is created
from your `set` when loading finishes. (`block:` and `entity:` targets are made at once.)

## Looking

`loot.describe("block:iron_ore")` returns `{ { item, min, max, chance, note, by } ... }` (for tooltips or a recipe book),
`loot.targets()` lists everything with a table, `/explain` and `registry.explain` work on table ids.

## How it hooks in

Blocks and mobs are only asked when something changed them (a list `drops`, `add_entry`, `set`...). Otherwise the engine
does what it always did, so nothing existing is slower or different. Tool strength rules ("stone by hand gives nothing") are
checked first, then loot. A block's own `on_dig` or the global `on_dig_block` can still handle the drops itself.

## Craft & Ruin's own loot tables (what you can change)

Besides every block's and mob's own drops (`block:<name>`, `entity:<name>`, as above), the game has a few tables of its own.
All of them are ordinary loot tables: `loot.add_entry`, `loot.remove_item`, `loot.set` and `/explain <id>` work on them.

| Table id | When it rolls | Default |
|---|---|---|
| `leafdecay:decay/<leaves>` (e.g. `leafdecay:decay/leaves_oak`) | a leaf decays, or is broken by hand | 5% sapling of that tree, 2% 1-2 sticks, oak only: 0.5% apple (only items the game has) |
| `creatures:shear/<colour>` (e.g. `creatures:shear/red`) | a sheep of that colour is sheared | 1-3 wool of that colour |
| `block:<plant>` | a plant pops off because its support went away | what breaking it gives (usually itself) |

```lua
-- Oak leaves also drop a feather sometimes:
loot.add_entry("leafdecay:decay/leaves_oak", { item = "feather", chance = 0.01 })
-- No sticks from leaves at all:
for _, id in ipairs({ "leaves_oak", "leaves_birch", "leaves_spruce", "leaves_jungle", "leaves_acacia" }) do
    loot.remove_item("leafdecay:decay/" .. id, "stick")
end
-- Shearing gives 2-5 wool:
loot.set("creatures:shear/white", { { "wool_white", 2, 5 } })
```
A leaf table is made the first time it is needed, so changes made at load time are applied on top of it. The older
`leafdecay.register_drops(leaves, list)` and `leafdecay.settings.drops` still work and fill the same table.
(Why a table per kind of leaves: a birch leaf and an oak leaf drop different saplings.)

## Chests, fishing and disabled blocks

```lua
loot.fill(x, y, z, "mymod:chest/hut")            -- fills the container block there (a chest from containers.lua) from a loot table
loot.fill(x, y, z, "mymod:chest/hut", { list = "main", ctx = { luck = 1 }, random = my_seeded_random })
```
The stacks go into random free slots (a stack bigger than one slot is split). A container block placed by a script has no slots
until something sets them up; `loot.fill` makes them from the container's definition. It writes block data, so it needs the
running world - not the world generator.

In a structure template, `"@loot:mymod:chest/hut"` as a palette entry puts `structures.loot_container` (default `"chest"`; set it to
your container block) there and fills it the first time the area is loaded near a player, so every chest differs:

```lua
structures.register("mymod:hut", { template = { palette = { ["#"] = "planks", c = "@loot:mymod:chest/hut" }, layers = { { "#c#" } } } })
```

**Fishing.** `loot.fish{ luck = 0 }` returns what a line pulls out: it first picks the kind (fish 85, junk 10, treasure 5 - each
level of luck moves chance from junk to treasure), then an item from `loot.fishing .. "/fish"`, `"/junk"` or `"/treasure"`
(default `"gameplay:fishing/..."`; Craft & Ruin registers all three, change them with `loot.add_entry`). This is only the catch:
the rod, the bobber and the bite are the game's - call `loot.fish` when the bite happens.

**Disabled blocks** (`registry.disable("block", name)`) drop nothing when dug - not even themselves - and a block whose `drops` item is
disabled drops nothing either.

## When marker chests fill (render distance)

The generator only places an invisible marker; the world turns it into a chest and fills it. That runs as an ABM, which works only
near players - by default `structures.marker_radius = 8` chunks around each player (about the render distance), so a chest is real
and full before it can come into view. Set `structures.marker_radius` in your game before the first `@loot:` template is used to
change it (higher = work further out). Any ABM can take its own `radius = <chunks>` too:

```lua
engine.register_abm{ nodenames = { "mymod:thing" }, interval = 5, chance = 1, radius = 10, action = function(x, y, z) end }
```

A chunk nobody is near stays as the generator left it (markers and all) until a player walks within the radius; nothing can open a
chest there, so nothing is lost.

## The loot browser

- `/loot` lists every loot table; `/loot <part of a name>` filters; with one match (or an exact name) it prints what that table drops,
  with counts, chances and conditions; `/loot item:<item>` says which tables can give an item.
- From Lua: `loot.browse(query)` returns the lines, `loot.where(item)` the tables that can give it, `loot.describe(table)` the rows.
- With the JEI mod switched on, every item that a loot table can give shows a "Loot: <table>" card (chance in the note) next to its
  crafting recipes - a recipe-book style "where do I find it".

## Not yet

Nothing is open here. (The fishing rod and bobber are in the `ranged` library.)
