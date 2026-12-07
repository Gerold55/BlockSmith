# A complete mod from zero: amber_mod

This chapter builds a small but complete mod, one step at a time, and explains why each line is there. The finished mod is
`examples/amber_mod` (it loads without errors on a real server and its recipe, tag and block register; see "Checked" at the end).
Copy it into `mods/` to run it.

## Step 0: the folder

```
mods/amber_mod/
    mod.conf
    init.lua
```

```
title = Amber mod
description = A block, an item, a recipe, loot, a tag, an event, a timer and saved data.
version = 1.0.0
depends = base >= 1.0
```

`depends = base >= 1.0` means: load after the base mod, and refuse to load if base is older than 1.0. The folder name is your
mod's **namespace**: ids you register as `amber_mod:something` are yours.

## Step 1: a block

```lua
engine.register_block("amber_ore", 0.6, 0.2, 0.25, "stone", nil, {
    drops = "amber",
    light = 4,
})
```

`register_block(name, r, g, b, texture, overlay, properties)`:

* `name`: plain, **no prefix**. Pick one nobody has used (this game already has `ruby`, so the example uses amber).
* `r, g, b`: the colour (0 to 1) shown when there is no picture, and the tint of some effects.
* `texture`: the picture's name without `.png` (looked up in `textures/` of your mod, then the game's). `"stone"` reuses the stone picture.
* `overlay`: a second picture drawn on top (`nil` for none).
* `properties`: a table. `drops` (what breaking it gives), `light` (0 to 15), `model`, `rotation`, `walkable`, `cutout`, `in_creative`...
  The full list is in Part 3, chapter 3.

## Step 2: an item

```lua
engine.register_block("amber", 0.8, 0.1, 0.2, "amber", nil, { in_creative = true })
```

Items that are plain things you hold (a gem, a stick) are registered the same way. Tools, food and armour have their own
helpers (chapter 6 of Part 3, and `tools.register`).

## Step 3: a recipe

```lua
recipes.register_craft{ id = "amber_mod:amber_block", output = "amber_block",
                        recipe = { { "amber", "amber", "amber" }, { "amber", "amber", "amber" }, { "amber", "amber", "amber" } } }
recipes.register_craft{ id = "amber_mod:amber_from_block", type = "shapeless", output = "amber 9", recipe = { "amber_block" } }
```

Always give the recipe an `id`. It costs nothing, and it is how another mod can later change or remove your recipe
(`recipes.override("amber_mod:amber_block", { output = "amber_block 2" })`). Rows of names are the grid; `"#planks"` would
accept any block in the `planks` tag. See N5.

## Step 4: a tag

```lua
tags.add("gems", "amber")
```

A tag is a named set. Any mod can add to `gems` and any recipe can ask for `"#gems"`. Your amber now counts as a gem for every
mod that uses the tag. See N4.

## Step 5: loot

```lua
loot.add_entry("block:stone", { item = "amber", count = 1, chance = 0.002 })
```

Adds a rare extra drop to someone else's block without touching their files. `loot.set` replaces a whole table, `loot.remove_item`
takes an item out. See N6.

## Step 6: an event and saved data

```lua
local function count() return tonumber(engine.get_storage("amber_mod:found") or "0") or 0 end
events.on("block_broken", function(e)
    if e.block == "amber_ore" then engine.set_storage("amber_mod:found", tostring(count() + 1)) end
end)
```

* `events.on(name, fn)`: `fn` gets one table `e` with named fields (`e.block`, `e.x`, `e.y`, `e.z`, `e.player`). Any number of
  mods can listen to the same event; nobody has to chain anything. See N3.
* `engine.set_storage(key, text)` saves text with the world. **Values are text**: convert numbers with `tostring` / `tonumber`.
  Prefix the key with your mod's name so keys never clash.

## Step 7: a timer

```lua
clock.every(60, function() print(("[amber_mod] %d amber ore broken so far"):format(count())) end)
```

Every 60 game seconds. `clock.after(seconds, fn)` runs once. A repeating timer can stop itself by returning `false`. Timers are
**not saved**: they are started again every time the mod loads, which is exactly what this line does. See N20.

## Things to try next

* Make the ore generate underground: Part 2, recipe C2.
* Give amber a tool: Part 3 chapter 6, and `tools.register`.
* Make a rare mob drop it: `loot.add_entry("entity:creatures:pig", ...)` (see the loot guide).
* React to someone mining *fast*: keep a `clock.cooldown` per player in a table keyed by `e.player`.

## Checked

Loaded on the dedicated server with no error; afterwards `recipes.get("amber_mod:amber_block")` found the recipe,
`tags.has("gems", "amber")` was true and `amber_ore` had a block id. Not checked: breaking the ore by hand in a client, and
the 60 second message (the run was shorter than a minute).
