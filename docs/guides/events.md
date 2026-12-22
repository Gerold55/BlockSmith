# Events

Listen to what happens in the game. One call, one function, no clashing with other mods.

```lua
events.on("block_broken", function(e)
    print(e.player .. " broke " .. e.block .. " at " .. e.x .. ", " .. e.y .. ", " .. e.z)
end)
```

That is the whole idea. `events` is part of the base mod, so it is there in every game. It is plain Lua (`lualib/events.lua`);
you do not need a survival mod, and nothing here needs C++.

Tests: `tests/events_player_test.lua` (the player events and `entity_spawned.reason`). Example: `examples/events_basics/`.

## The five things you need

```lua
local handle = events.on("player_join", function(e) ... end)   -- listen (returns a handle)
events.once("player_join", function(e) ... end)                -- the first time only
events.off(handle)                                             -- stop listening
local e = events.emit("mymod:something", { power = 3 })        -- make an event of your own happen
events.list()                                                  -- every event name
```

### What your function receives: one table, `e`

* `e.event` - the event's name.
* The values of the event, **by name**: `e.player`, `e.block`, `e.x`, `e.y`, `e.z`, ... (the table below says which).
  When an event has `x, y, z` you also get `e.pos = { x=, y=, z= }`.
* `e:cancel("why")` - say no (or `return false` from your function, in events that ask a question: the `veto` and `chat` kinds). In the other kinds `return false` just means "not mine" and the next listener runs.
* `e:handle()` - "I dealt with it" (or `return true`). For events where somebody can take over.
* `e.cancelled`, `e.handled`, `e.reason` - what listeners before you decided.

Listeners run one after another. Once one cancels or handles the event, the rest are skipped
(add `{ always = true }` if you want to see it anyway). An error in a listener is reported with the mod's name and the others carry on.

### Order

```lua
events.on("block_broken", fn, { priority = "early" })   -- first, early, normal (default), late, last (or a number: lower runs first)
```
Same priority: the one added first runs first.

## The five kinds of event

| Kind | Meaning | What you do |
|---|---|---|
| `notify` | Something happened. | Just react. |
| `handled` | You may take over. | `e:handle()` when you did it (right click on a block, a /command, digging drops). |
| `veto` | The game asks "may I?". | `e:cancel("reason")` to say no. |
| `chat` | A chat line before everyone sees it. | `e:cancel()` drops it, `e.text = "..."` changes it. |
| `collect` | The game asks "what fits?" (Tab completion in chat). | `e:add("word")` or `e:add({ "a", "b" })`; returning a list does the same. Every listener adds; nobody replaces. |

## All built-in events

"Old hook" is the global function the engine always called (`function on_block_broken(...) end`). Both keep working at the same time
(the old function is called first, then the listeners). Mods that use the old hooks do not need to change.

| Event | Kind | You get | Old hook | When |
|---|---|---|---|---|
| `before_block_edit` | veto | `player`, `x`, `y`, `z`, `old_block`, `new_block`, `old_meta`, `new_meta` | `can_edit_block` | a player wants to change a block (servers and LAN): cancel to refuse, with a reason |
| `before_pick_up` | veto | `item`, `count` | `can_pick_up_item` | cancel to stop the player picking an item up now |
| `block_broken` | notify | `x`, `y`, `z`, `block`, `meta`, `player` | `on_block_broken` | a player broke a block (it is already gone) |
| `block_placed` | notify | `x`, `y`, `z`, `block`, `player` | `on_block_placed` | a player placed a block |
| `chat_command` | handled | `text`, `player`, `is_operator`, `reply` | `on_chat_command` | a /command was typed; e.reply("text") answers; e:handle() when it was yours |
| `dig_block` | handled | `x`, `y`, `z`, `block`, `item` | `on_dig_block` | survival digging: e:handle() when you gave the drops yourself |
| `dimension_change` | notify | `to`, `from` | `on_dimension_change` | this game's player is now in another dimension |
| `server_action` | handled | `action`, `a`, `b` | `on_server_action` | the server asks THIS game to do something to its player: `kill` (a = reason), `clear`, `damage` (a = amount, b = cause), `give`; handle it when you did it |
| `chat_complete` | collect | `words`, `word` | `on_chat_complete` | Tab in chat: `e.words` = the words before the one being typed (without the `/`), `e.word` = what is typed so far; add what fits with `e:add("x")` or `e:add({ "x", "y" })` (or return a list) |
| `render_hud` | notify | `W`, `H` | `render_hud` | every frame in game, to draw your own HUD pieces (`e.W`, `e.H` = window size in pixels) |
| `creative_opened` | notify | | `on_creative_opened` | the creative inventory screen opened |
| `creative_closed` | notify | | `on_creative_closed` | the creative inventory screen closed |
| `game_mode` | notify | `mode`, `is_operator` | `on_game_mode` | the server set your game mode (nil = you left the server) |
| `entity_spawned` | notify | `id`, `kind`, `x`, `y`, `z`, `reason` | `on_entity_spawned` | a mob/entity appeared (not dropped items). `reason` is `"spawn"` (`entities.spawn`), `"natural"` (the world spawned it) or `"loaded"` (it came back from a save, after its `on_spawn`) |
| `player_hpchange` | notify | `player`, `change`, `hp`, `reason` | `on_player_hpchange` | the player's health changed (survival): `change` < 0 damage, > 0 healing, `hp` the new health, `reason` text such as `"drowned"` or `"heal"` |
| `player_died` | notify | `player`, `reason`, `x`, `y`, `z` | `on_player_died` | the player died (after the drops fell) |
| `player_respawned` | notify | `player`, `x`, `y`, `z` | `on_player_respawned` | the player came back |
| `entity_hurt` | notify | `id`, `kind`, `amount`, `attacker` | `on_entity_hurt` | an entity took damage (a punch or `entity:damage`); `attacker` is a player name or `""`; it may die right after |
| `entity_died` | notify | `id`, `kind`, `killer`, `x`, `y`, `z` | `on_entity_died` | an entity died and its drops fell (it is already gone) |
| `block_changed` | notify | `x`, `y`, `z`, `old`, `new`, `old_meta`, `new_meta` | `on_block_changed` | ANY block changed (player, mod or world). Comes from the block update queue, so it runs a tick later and in order; edits made with `{ update = false }` or inside `engine.without_updates` do not appear |
| `block_tick` | notify | `x`, `y`, `z`, `block` | `on_block_tick` | a scheduled tick (`engine.schedule_tick`) ran for this block, after the block's own `on_scheduled_tick` |
| `item_crafted` | notify | `player`, `item`, `count`, `recipe` | `on_item_crafted` | somebody took a crafting result in a survival screen (`recipe` = the recipe id) |
| `hotbar_full` | handled | `item`, `count` | `on_hotbar_full` | a dug item did not fit; handle it if you stored it |
| `mod_message` | notify | `player`, `channel`, `data` | `on_mod_message` | a player's game sent the server's mods a message |
| `pick_block` | handled | `x`, `y`, `z`, `item`, `meta`, `block` | `on_pick_block` | middle mouse on a block |
| `player_change_dimension` | notify | `player`, `from`, `to` | `on_player_change_dimension` | a player went to another dimension (where the world runs) |
| `player_chat` | chat | `player`, `text` | `on_player_chat` | a chat line before everyone sees it; cancel it or change e.text |
| `player_click` | handled | `button` | `on_player_click` | before digging or placing; button is "left" or "right" |
| `player_drop` | handled | `item`, `count` | `on_player_drop` | Q: handle it to stop the drop |
| `player_harvest` | notify | `player`, `item`, `x`, `y`, `z` | `on_player_harvest` | a joined player harvested with a scythe (the server decides) |
| `player_join` | notify | `player`, `info` | `on_player_join` | someone joined; info has operator, mode, new_account |
| `player_leave` | notify | `player`, `x`, `y`, `z` | `on_player_leave` | someone left |
| `right_click_block` | handled | `x`, `y`, `z`, `block`, `item`, `sneaking`, `repeating` | `on_right_click_block` | right click on a block with `item` in hand |
| `server_message` | notify | `channel`, `data` | `on_server_message` | the server's mods sent this game a message |
| `server_start` | notify | - | `on_server_start` | the server started (or you started hosting) |
| `server_stop` | notify | - | `on_server_stop` | the server is stopping |
| `shared_changed` | notify | `key`, `value` | `on_shared_changed` | a shared value changed (engine.set_shared) |
| `update` | notify | `dt` | `on_update` | every frame |
| `use_hoe` | handled | `x`, `y`, `z`, `block` | `on_use_hoe` | right click with a hoe |
| `use_scythe` | handled | `x`, `y`, `z`, `block` | `on_use_scythe` | left click with a scythe; handle it if it reaped |

`events.describe("block_broken")` gives the same information in code; `events.explain_text("block_broken")` also says who listens.

## Examples

Keep people from placing TNT in a protected area:
```lua
events.on("before_block_edit", function(e)
    if e.new_block == "tnt" and e.x > 0 and e.x < 100 then e:cancel("TNT is not allowed in spawn") end
end)
```

Swear filter and a prefix:
```lua
events.on("player_chat", function(e)
    e.text = e.text:gsub("heck", "****")
end)
```

A command:
```lua
events.on("chat_command", function(e)
    if e.text == "hello" then
        e.reply("Hello " .. e.player .. "!")
        e:handle()
    end
end)
```

## Your own events

Names with a namespace belong to you. Describing them is optional but shows up in `events.list()`.

```lua
events.register("mymod:explosion", { description = "something blew up", fields = { "x", "y", "z", "power" }, mode = "veto" })

-- you, where it happens:
local e = events.emit("mymod:explosion", { x = 1, y = 2, z = 3, power = 4 })
if e.cancelled then return end          -- somebody said no

-- anybody, anywhere (even before your mod loaded):
events.on("mymod:explosion", function(e) if e.power > 10 then e:cancel("too big") end end)
```
Built-in names have no colon; a typo like `"block_brokn"` gives an error with "did you mean block_broken".

## For people who know Luanti (Minetest)

| Luanti | Here |
|---|---|
| `core.register_on_joinplayer(function(player) ... end)` | `events.on("player_join", function(e) ... e.player ... end)` (a player name, not an object) |
| `core.register_on_leaveplayer` | `events.on("player_leave", ...)` |
| `core.register_on_chat_message(function(name, message) return true end)` | `events.on("player_chat", ...)`; `e:cancel()` instead of `return true` |
| `core.register_on_placenode(pos, node, placer)` | `events.on("block_placed", ...)` (`e.pos`, `e.block`, `e.player`) |
| `core.register_on_dignode(pos, node, digger)` | `events.on("block_broken", ...)` |
| `core.register_globalstep(function(dtime) end)` | `events.on("update", function(e) ... e.dt ... end)` |
| `core.register_on_shutdown` | `events.on("server_stop", ...)` |
| `core.register_on_newplayer` | `events.on("player_join", ...)` and check `e.info.new_account` |
| `core.register_on_mods_loaded` | `registry.on_mods_loaded(fn)` |
| `core.is_protected` / `register_on_protection_violation` | `events.on("before_block_edit", ...)` and `e:cancel("reason")` |
| `core.register_on_item_pickup` | `events.on("before_pick_up", ...)` (can cancel) |
| `core.register_on_dieplayer`, `on_respawnplayer`, `on_punchnode`, `on_craft`, `on_player_hpchange` | not yet (they come with #127 entities and #128 items) |

Differences you will notice: you get one table `e` and read fields by name; to say no you call `e:cancel()` (or `return false`)
instead of returning `true`; players are names (strings) for now. The Luanti names themselves (`core.register_on_*`)
arrive as a ready-made compatibility module in a later step; they will be thin wrappers over the events above.

## Old global hooks

`function on_block_broken(x, y, z, block, meta, player) ... end` still works, and still only one mod can own each name (the last
one to define it wins, unless it chains to the previous one by hand). That is the reason events exist. If you are updating a mod:
replace `function on_x(a, b) ... end` with `events.on("x", function(e) ... e.a, e.b ... end)`, and `return true` / `return false`
stay the same inside the function.

A hook defined after loading has finished (a mod loaded late, a reload) is picked up by `events.rebind()`; the engine does this itself.

## Cost

Events nobody listens to cost nothing. An event is only wired in when a mod listens to it, so `update` (every frame) only runs
your function if you ask for it. Keep `update` listeners short.

## Player objects: `e.who`

`e.player` stays the plain name. `e.who` is the player object (`lualib/players.lua`), made when you first ask for it:

```lua
events.on("block_broken", function(e) e.who:message("you broke " .. e.block); print(e.who:pos()) end)
local p = players.get("Gerold")        -- nil when nobody has that name online
p:pos()  p:position()  p:look()  p:dimension()  p:mode()  p:is_operator()  p:message(text)  p:kick(why)  p:teleport(x, y, z)
players.list()  players.names()  players.each(fn)
```
A handle always asks the engine, so it never goes stale. `e.who` is nil for events without a player. On a joined game the server
API is not there: `players.get` returns nil.

## Luanti names

`core.register_on_craft` (listens to `item_crafted`), `core.register_on_dieplayer(fn(player, reason))`, `core.register_on_respawnplayer(fn(player))` and
`core.register_on_player_hpchange(fn(player, hp_change, reason))` now work. `reason` is a table `{ type = "fall" | "drown" | "node_damage" | "set_hp", text = ... }`.
They are notifications: `register_on_player_hpchange(fn, true)` cannot change the damage (a warning is logged), and a true result from an
`on_respawnplayer` does not stop the normal respawn. `on_punchnode`, `on_punchplayer` and `on_item_eat` still do nothing.

**Where the player events run:** the player's health lives in the survival mod of the game the player plays, so `player_hpchange`, `player_died` and
`player_respawned` come in singleplayer, for a host, and in a joined player's OWN game. A dedicated server does not see them (it asks the player's game to
`kill` / `damage` with `server_action`). If you want a server to know, send a mod message from the listener (`engine.send_to_server`).

**Your own crafting screen:** `item_crafted` is emitted by Craft & Ruin's survival screens. If you build another crafting UI, emit it yourself:
`events.emit("item_crafted", { player = name, item = "mymod:thing", count = 1, recipe = "mymod:thing_recipe" })`.

## Not yet

A client-joined run of the new events (they were run in a singleplayer client; a joined client gets `block_changed` / `entity_*` only where the world
runs), events for blocks' own callbacks one block at a time (`on_construct`: see the block callbacks; neighbours: see block updates), punch and eat events.


## Hooks that do not exist (and so have no event)

`on_world_loaded`, `on_world_save`, `on_engine_init`, `on_frame_render` and `on_mouse_click` appear in some old mods but the engine never
calls them, so nothing happens if you define them. Use `update` for per-frame work, `render_hud` for drawing, and save your data whenever it
changes (`engine.set_storage`).

### Example: tab completion for your /command

```lua
events.on("chat_complete", function(e)
    if (e.words[1] or ""):lower() == "home" and #e.words == 1 then e:add({ "set", "go", "list" }) end
end)
```
