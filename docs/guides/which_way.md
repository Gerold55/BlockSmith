# Old way or native way? A decision guide

BlockSmith grew in layers, so many jobs have an older way and a native way. **Both work and the old ones are not going away**,
but when you start a new mod take the native way: it lets many mods cooperate, it records who changed what, and it is what the
rest of the book assumes.

## The decision table

| You want to... | Native way (use this) | Older way (still works) |
|---|---|---|
| React to a block break / place / join / chat | `events.on("block_broken", fn)` | defining a global `on_block_broken` (only one mod can, and you must chain the previous one) |
| Tell other mods something happened | `events.register("mymod:boom", ...)` then `events.emit` | nothing: you had to call their functions |
| Add a crafting / cooking / fuel recipe | `recipes.register_craft{ id = ..., ... }` or a JSON file | direct engine recipe calls |
| Change a recipe another mod added | `recipes.override(id, {...})` / `recipes.remove(id)` | edit the other mod's file |
| Change what a block or mob drops | `loot.add_entry / set / remove_item` | a custom `on_block_broken` that spawns items |
| Group blocks (all logs, all planks) | `tags.add("logs", ...)` and `"#logs"` in recipes | repeating the list in every mod |
| Run something later or on repeat | `clock.after / clock.every` | counting `dt` in `on_update` by hand |
| Time your own code | `clock.time(fn)`, `clock.stopwatch()` | `os.clock` (not available in mods) |
| Save data for a world | `engine.set_storage` (text values) | writing files (no `io` in mods) |
| Save data for one mob | `self.data.x = 1` (saved by `entity_ext`) | an `on_save` / `on_spawn` pair |
| Save data for one block | `engine.set_block_data` (`values` and `lists`) | encoding it into the meta (0-255 only) |
| Change another mod's block | `registry.override(id, { hardness = 3 })` | re-registering it with the same name |
| Make a block that changes shape/state | its **meta** with `model_by_meta` (many looks, one block) | one block per state (`lamp_on`, `lamp_off`) |
| Wake neighbours after a change | `engine.update_neighbors`, `engine.update_around(x,y,z,2)` | polling every block with an ABM |
| Edit many blocks at once | `engine.without_updates(function() ... end)` | calling `set_block` and hoping |
| Change only a block's meta | `engine.set_meta(x, y, z, meta)` | `engine.set_block_meta(x, y, z, name, meta)` (needs the name again) |
| Fire the "block placed" event for your own edits | `engine.set_block(..., { emit = true })` | calling every listener yourself |
| Use Luanti code you already have | the optional `luanti_compat` mod while you port it | n/a |

## How to tell which one a chapter is teaching

* Part 1 (L), Part 2 (C) and Part 3 describe the engine calls (`engine.*`) and the first cookbook. Many recipes there use the
  older way **on purpose** because the chapter is about something else (a screen, a mob). Their "Newer way" boxes say what to
  use today.
* Part 4 (N) is the native API. When two chapters disagree, **Part 4 wins**.

## One rule of thumb

If the old way needs you to *chain* something ("call the previous function"), "poll" something (ask every tick), or
"re-register" something (to change it), a native way exists that does not.
