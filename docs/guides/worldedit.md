# WorldEdit: build tools for players and mods

`worldedit` (`lualib/worldedit.lua`, global, loaded by the base mod) gives builders chat commands and gives mods the same operations as
a Lua API. It is built on [schematics](schematics.md) and [protection](protection.md): every change is checked block by block against
claimed areas, recorded for undo, and spread over frames so big jobs don't freeze the game.

**Type the commands with two slashes** (`//set stone`), so they never clash with another mod's `/command`. By default only operators may
use them (see "Who may" below).

| command | does |
|---|---|
| `//pos1`, `//pos2` `[x y z]` | the two corners: where you stand, or the numbers you give |
| `//size` | size of the selection |
| `//set <block>` | fill the selection |
| `//replace <from> <to>` | change one block into another |
| `//walls <block>`, `//hollow <block>` | the four sides / all six sides only |
| `//sphere <r> <block> [hollow]` | a ball around pos1 (or you) |
| `//cylinder <x\|y\|z> <length> <r> <block> [hollow]` | a cylinder from pos1 along an axis |
| `//copy`, `//cut`, `//paste [airskip]` | clipboard. It remembers where you stood: paste puts it down relative to where you stand now |
| `//rotate <90\|180\|270>`, `//flip <x\|y\|z>` | turn or mirror the clipboard (the anchor turns with it) |
| `//move <dir> <n>`, `//stack <dir> <n>` | slide the selection / repeat it. Directions: up down north south east west, or `here` (the way you look) |
| `//undo [n]`, `//redo [n]` | your last 20 edits |
| `//save <name>`, `//load <name>`, `//schems`, `//delschem <name>` | the clipboard as a named schematic kept with the world |
| `//wedit` | the list |

## For mods
```lua
worldedit.set_pos("Alex", 1, 0, 64, 0); worldedit.set_pos("Alex", 2, 9, 70, 9)     -- e.g. from your own wand item
local n, why = worldedit.set("Alex", "stone")        -- the number of blocks it will change, or nil and a sentence
worldedit.replace("Alex", "dirt", "grass")
worldedit.sphere("Alex", x, y, z, 5, "glass", true)
worldedit.copy("Alex", px, py, pz); worldedit.rotate("Alex", 90); worldedit.paste("Alex", x, y, z, { skip_air = true })
worldedit.undo("Alex")

-- your own edit: decide each block yourself (world coordinates). Undoable, protected, spread over frames.
local lo, hi = worldedit.region("Alex")
worldedit.edit("Alex", "make it mossy", lo, hi, function(x, y, z, block)
    if block == "stone_brick" and math.random() < 0.3 then return "stone_brick_mossy" end
end)
```
Also `walls`, `hollow`, `cylinder`, `cut`, `move`, `stack`, `redo`, `history(player)`, `get_clipboard` / `set_clipboard`, `save` / `load`, `run_pending()`
(finish every spread-out job now: for tests and scripts).

## Who may
`worldedit.config`: `require_operator = true`, `permission = function(player) return ... end` (replaces the operator check: a builder
group, creative mode only ...), `max_blocks = 500000` (per edit), `per_tick = 8000` (blocks per frame), `history = 20`,
`respect_protection = true`.

## Protection
Each block is checked with `protection.check(x, y, z, player, "edit")`, so a claimed area stays safe from everybody it doesn't belong to
(operators too, if you set `protection.config.operators_bypass = false`). **Undo does not check**: it puts back what was there.

## Limits right now
* Selection is by command or `set_pos`; there is no wand item in the engine (a game mod can add one that calls `worldedit.set_pos`).
* Blocks in unloaded chunks can't be read or changed: edit near players.
* Entities are not copied. No `//generate`, brushes, or `//fill` of fluids.
* A pure joined-client game has no world server to run it: the commands run where the world runs (singleplayer, LAN host, dedicated server).

Test: `tests/worldedit_test.lua` (plain Lua, the engine faked). Checked in the real game: `//pos1 //pos2 //size //set //copy //paste //rotate //save //schems //undo //sphere //wedit //delschem`.
