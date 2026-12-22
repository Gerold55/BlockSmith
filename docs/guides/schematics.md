# Schematics: copy the world as data

`schematics` (`lualib/schematics.lua`, global, loaded by the base mod) captures a box of the world into a **schematic**: a plain table
you can turn, mirror, save, send, ship in a mod, and put down somewhere else. It is the base of WorldEdit-style tools
([worldedit.md](worldedit.md)), "paste this building" mods and structure makers.

```lua
local s = schematics.capture({ 0, 64, 0 }, { 9, 70, 9 })                 -- the box between two corners (any order)
local placed, undo = schematics.place(s, 100, 64, 100, { rotation = 1 })  -- its lowest corner goes to 100,64,100
schematics.place(undo, 100, 64, 100)                                      -- ...and put it all back
```

## What is kept
Per block: its **name**, its **state** (facing, stair shape, slab half, log axis, upside-down, waterlogged), its **metadata** number, the
**text** on it (signs) and its **block data** (chest contents, as far as the engine reports them). Air is kept too, so a paste clears the
space. Leave air out with `capture(.., { air = false })`, or paste with `{ skip_air = true }` to keep what is already there.

## Turning and mirroring
`schematics.rotate(s, turns)` (quarter turns clockwise seen from above; negative turns the other way), `schematics.flip(s, "x"|"z")`,
`schematics.flip_y(s)`. They return a **new** schematic, so the original is untouched; `place` takes the same as options
(`rotation`, `mirror = "x"|"z"`). Stairs, chests, mirrors and anything with a `facing` state turn with the building; logs swap X and Z; a
mirror swaps stair corners (`inner_left` <-> `inner_right`); `flip_y` turns slabs and stairs upside down.

Blocks that keep their facing **in the metadata number** (some doors, custom blocks) can't be guessed. Teach the library:
```lua
schematics.register_rotator("mydoors:door", function(meta, turns, mirror)
    return (meta & ~3) | (((meta & 3) + turns) % 4)      -- bits 0-1 are the facing
end)
```

## Place options
`rotation`, `mirror`, `skip_air`, `swap = { stone = "brick" }` (another look), `replace_only = { "dirt" }` (only where these are now),
`check = function(x, y, z, block) return false end` (leave that spot: use it for [protection](protection.md)), `undo = false`,
`per_tick = 4000` and `on_done = function(placed, undo)`.

**Big pastes:** with `per_tick` the work is spread over frames and `place` returns a handle `{ done, placed, cancel() }`, so the game keeps running.

## Files and saving
```lua
local text = schematics.encode(s)            -- JSON
local s2, why = schematics.decode(text)      -- nil + a sentence when it is not a valid schematic (it never runs anything)
schematics.save("my_house", s)               -- kept with the world: schematics.load / list / delete
local hut = schematics.decode(engine.read_mod_file("schematics/hut.json"))     -- one your mod ships
```
The file is JSON: `format`, `version`, `size`, a `palette` of names, `runs` (run-length encoded cells, x fastest then z then y) and sparse
`extras` for blocks with state. A 64x32x64 block of stone is two numbers. `decode` checks the size (each side up to 2048, 16 million blocks
in all), that every run points into the palette, that the cells add up, and that every extra is inside the box.

## Other calls
`new(w, h, d)`, `size`, `count`, `palette`, `each(s, fn)`, `get_cell`, `set_cell`, `map(s, fn)` (a new schematic from a rule),
`missing(s)` (blocks this game does not know), `busy()`.

## Other worlds
`capture` and `place` read and write through two functions, `get(x, y, z) -> block, extra` and `put(x, y, z, block, extra)`. Give your own
in the options to work on a chunk being generated, on a copy, or on a fake world in a test (that is how `tests/schematics_test.lua` runs
without a game).

## Limits right now
* Blocks in chunks that are not loaded cannot be read or written (the engine answers "air"): stay near the players.
* Saved schematics live in the world's storage (about 4 MB each), not in files you can copy between worlds; `encode` gives you the text to
  export. A file export/import to a `schematics/` folder needs a new engine call and is not done.
* Entities (mobs, item frames, paintings) are not part of a schematic.
* `structures.register` templates are drawn as text; converting a schematic to one is not done.

Test: `tests/schematics_test.lua` (plain Lua).
