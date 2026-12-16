# Questing: a quest book for your world

`mods/questing` is a **separate mod** (not part of Craft & Ruin) from the advancements. Advancements are achievements that pop up by themselves. Quests are a book: chapters of goals drawn as a map, tasks you work through, rewards you claim. It is modelled on Better Questing for Minecraft. The mod is game-independent (it only needs the base mod); Craft & Ruin adds a starter questline and an inventory adapter.

Open the book with **J** (change it in Settings > Controls), `/quests`, or the **Quest Book** item (`/quest book`, right click).

## What a player sees
- A tab per **chapter**; each chapter is a **map** of quests joined by lines. Grey = locked, yellow = not started, blue = in progress, green with `!` = done, claim your reward, dark green = completed. Hidden quests stay off the map until their requirements are done.
- Click a quest: its description, its **tasks** with progress, its **rewards**. Item tasks that hand things in have a **Hand in** button; checkbox tasks a **Tick** button; reward choices are picked before **Claim reward**.
- A toast shows when a quest is done.

## Writing quests (Lua)
```lua
questing.register_chapter("mymod:start", { title = "Getting Started", icon = "log_oak", order = 1 })
questing.register_quest("mymod:wood", {
    chapter = "mymod:start", title = "Timber!", description = "Collect some logs.", icon = "log_oak",
    x = 0, y = 0,                         -- place on the map (grid units)
    tasks = { { type = "item", item = "log_*", count = 4 } },
    rewards = { items = { { "apple", 2 } } },
})
questing.register_quest("mymod:iron", {
    chapter = "mymod:start", title = "Iron", x = 1, y = 0, requires = { "mymod:wood" },
    tasks = { { type = "break", block = "ore_iron", count = 5 }, { type = "item", item = "iron_ingot", count = 3, consume = true } },
    rewards = { choose = { { "iron_ingot", 3 }, { "coal", 16 } }, callback = function(player, id) end },
})
```
Or as a file: `questing.register_json("quests/start.json")` with `{ "chapter": { "id", "title", ... }, "quests": [ { "id", "chapter", ... } ] }` (the same fields; no callbacks). A quest that cannot be read is reported in the log and skipped.

### Quest fields
`chapter`, `title`, `description`, `icon`, `x`, `y`; `requires = { ids }` with `requires_mode = "all" | "any"`; `hidden` (not on the map until requirements are done); `optional` (not counted in the chapter); `repeatable = seconds` (or `true`): starts again that many seconds of play after it was claimed; `task_logic = "all" | "any"`; `tasks`; `rewards = { items = {...}, choose = {...}, callback }`.

### Built-in tasks
| type | fields | counts |
|---|---|---|
| `item` | `item` (`log_*` patterns), `count`, `consume` | what you hold (detect) or what you hand in (consume) |
| `kill` | `entity` (pattern, default any), `count` | each kill by the player |
| `break` / `place` | `block` (pattern), `count` | blocks broken / placed |
| `craft` | `item`, `count` | items taken from a crafting result |
| `location` | `x, y, z, radius` and / or `biome`, `dimension`, `min_y`, `max_y` | being there (checked every second) |
| `checkbox` | `text` | the player ticks it |

`text = "..."` on any task replaces the name shown.

### Your own task type
```lua
questing.register_task_type("mymod:visit_king", {
    describe = function(task) return "Meet the king" end,
    target   = function(task) return task.count or 1 end,       -- default: task.count
    match    = function(task, data, have) if data.npc == task.npc then return 1 end end,   -- amount to add; nil = not for this task
    -- mode = "set": the report says how many there are now (like items held); manual = true: the player ticks it
})
questing.report(player, "mymod:visit_king", { npc = "king" })   -- from your own code
```

## API
`register_chapter`, `register_quest`, `register_json`, `register_task_type`, `report(player, type, data)`, `state(player, id)` (`locked | available | active | complete | claimed`), `progress(player, id)`, `is_done`, `claim(player, id [, choice])`, `complete(player, id)` and `reset(player [, id])` (operators), `on_complete(fn)`, `on_claim(fn)`, `get_quest`, `get_chapter`, `list_chapters`, `list_quests([chapter])`, `set_inventory{ count, take, give }`, `open([chapter, quest])`, `unload(player)`. Operators: `/quest complete <player> <id>`, `/quest reset <player> [id]`, `/quest list`.

## How it works, and what to trust
The server (or the single player's own game) owns all progress and saves it with the world (`engine.set_storage`). The player's game answers only three questions: *how many X do you hold?*, *take N of X*, *here are your rewards* (it gives them). One code path for single player and multiplayer. Because the engine has no inventory on the server, in multiplayer an item task trusts the player's game about what it holds; hand-in amounts are cut to what the server asked for, and a "taken" nobody asked for counts for nothing. Everything else (kills, blocks, crafting, places) is decided on the server. To take items from somewhere else (a backpack mod), call `questing.set_inventory`.

## What was checked
`tests/questing_test.lua` (45 checks: states, requirements and hidden quests, claim and choice rewards, hand-in and the refusals, detect, repeat, locations, custom tasks, storage round trip, JSON, bad input). Screens in the real game: see the notes in the delivery. Not covered: two real players on a server, a quest editor in the game (quests are written in Lua or JSON), party or team progress.
