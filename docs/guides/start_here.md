# Start here: the path for a new modder

If you have never made a mod, read this chapter first and then follow the path. Every step names the chapter to open, and
every step ends with something you can see working. Do not read the book front to back: it is a reference you dip into.

## What a mod is

A mod is a **folder** with two files in it:

```
mods/my_first_mod/
    mod.conf        # the name, a line about it, what it needs
    init.lua        # the code: runs once when the world loads
```

`mod.conf`:
```
title = My first mod
description = Adds one block.
depends = base >= 1.0
```

`init.lua`:
```lua
engine.register_block("my_block", 0.9, 0.4, 0.1, "stone", nil, {})
print("my_first_mod loaded")
```

Put the folder in `mods/`, switch it on (Mods screen of the world; on a server it loads by itself unless listed in
`disabled_mods`), open the world, and `my_block` exists. **That is the whole idea.** Everything else is more things you can
register and more events you can listen to.

## The path

| Step | You will learn | Read | You can see |
|---|---|---|---|
| 1 | How a mod starts, where files go | L1, L2 | your block in the creative inventory |
| 2 | Blocks, items, names, metadata | L4, Part 3 chapter 3 | blocks with faces, light, drops |
| 3 | Reacting to the game | **N3 Events** | a message when a block breaks |
| 4 | Recipes, loot, tags as data | N5, N6, N4 | a crafting recipe, a drop from stone |
| 5 | Doing things later and repeatedly | **N20 The clock** | a timer that fires every minute |
| 6 | Saving your data | L8, N23 | a counter that survives a restart |
| 7 | Making a whole mod | **N24 A complete mod** | the finished example, running |
| 8 | Mobs, physics, projectiles | N8, N9, N16 | something that moves and gets hit |
| 9 | Your own machines | N7 Block updates, N18 Circuits | a lever, a wire and a lamp |
| 10 | Games, worlds, dimensions | Part 3 chapters 5, 22; N12, N13 | your own terrain |

Stuck at any point? **N26 Troubleshooting** lists the problems people actually hit, with the cause and the fix.

## Four rules that save hours

1. **Read the console.** Mistakes are printed with the mod's name. An empty console means your code did not run (check the
   Mods screen), not that it ran fine.
2. **Start small and add one thing at a time.** Register one block, see it, then add the recipe.
3. **Ask the engine what it thinks.** `/explain <id>` says who added, changed or removed a thing. `/ticks` shows the tick
   clock. The stress pack (N19) tests the whole API on your build with `/stress`.
4. **Prefer the native API** (`events`, `recipes`, `loot`, `tags`, `clock`...) to the older global hooks. Chapter N22 shows
   which way to take for each job.

## Where things live

| Folder | What |
|---|---|
| `mods/<name>/` | your mods (and everyone's): the place to work |
| `games/<game>/mods/` | the mods that always come with one game |
| `lualib/` | the base libraries (`events`, `recipes`, `clock`...): read their top comment, they document themselves |
| `docs/guides/` | the chapters of this book as plain files |
| `examples/` | small runnable mods, one per library: copy one and change it |
| `tests/` | the library tests: plain Lua, `lua <name>_test.lua` |
