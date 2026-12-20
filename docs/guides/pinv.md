# pinv - the player's inventory kept by the server

`lualib/pinv.lua` (opt-in, additive; needs `invcore.lua`). Nothing changes until a game or mod calls `pinv.enable()` on the server.

Today inventories live in the player's own game (playerdata.lua backs them up). With pinv the **server** holds storage (27), hotbar (9),
offhand and equipment, saves it with the world, and the player's game keeps only a **mirror** of hotbar + offhand (so the bar, the hand
and the held item work). A modified game can't give itself items.

```lua
pinv.enable()                                   -- server side, once
local inv = pinv.get("Alex")                    -- nil if not online
inv:add("cobble", 70)  inv:take("cobble", 10)  inv:count("cobble")     -- add returns what did not fit
inv:stack("h1")  inv:set("s3", { name = "iron", count = 2 })  inv:held()  inv:active()  inv:contents()  inv:clear()
pinv.register_equipment("helmet_iron", "head")  pinv.set_stack_size("egg", 16)  pinv.on_change(function(player, id, stack) end)
pinv.open_screen("Alex")                        -- the survival screen as a form: every click decided on the server
```
Slot ids: `s1..s27` storage, `h1..h9` hotbar, `o` offhand, `e:<slot>` equipment (`pinv.equipment_slots`), `g1..g4`/`out` crafting
(only while the screen is open; crafting uses `recipes.match`, fires `item_crafted`, closing returns grid and pointer to the inventory).

## What the server does by itself
* loads on `player_join`, saves within a second of any change and on leave/stop (`engine.set_storage "pinv:<name>"`), and sends the
  mirror within a tenth of a second of a change;
* **placing**: takes the placed block out of the held slot on `block_placed` (survival only);
* **breaking** (`block_broken`, survival): decides the drops - loot tables (`loot._block_drops`), else the block's `drops`; a block that
  needs a tool gives nothing without that tool type in hand. A game can replace the rule: `pinv.drop_rule = function(player, e, inv) return { {item, n}, ... } end`.
  The player's game does not drop anything itself any more while it is a mirror (so nothing is dropped twice);
* **pickups**: dropped item entities are picked up by the server (as always); for a managed player they go into the server inventory
  (all of it, or what fits with the rest left at their feet; nothing fits = the item stays on the ground);
* **/give, `engine.give_item` for other players, /clear**: go to the server inventory instead of being sent to the player's game;
* **drops (Q)**: the player's game says it dropped something; the server only spawns it if the items really are theirs and takes them
  out of the inventory (otherwise refuses and corrects the player's bar);
* learns the selected hotbar slot from the player's game (`pinv:active`, 1..9, anything else ignored).

Engine side (apply_v49.py): `GameServer::actionHook` / `dropGate` (Net.h/.cpp, set in server/ServerMain.cpp and calling `pinv._action` /
`pinv._drop`), the dedicated server gets a real `engine.get_block_def` (it returned nothing there), and the game skips its own dig drops
while `pinv.status() == "mirror"`.

## Verified
* `tests/pinv_test.py` (60 checks, from the repo's tests folder): off until enabled, add/take/overflow, save + restore (odd characters),
  damaged/hostile saves, selected slot, block placement use, the mirror, the screen (pick up, craft, take result, shift-craft, close).
* Real Linux run: dedicated server (packed game) + a guest with no game installed: the server gave a stone stack and dirt on join,
  the guest's real hotbar showed 33 stone + 7 dirt and the hand model held the stone.
* Real Linux run of the routing (v49): a dirt stack dropped at the player's feet was picked up INTO the server inventory (slot 2); a Q-style
  drop from the guest passed the server's drop gate; a block the guest dug made the server add the drop to its inventory and the guest's
  bar showed it. (Not run: tools with wear, eating, a full inventory in the real game - those are in the unit tests only.)

## Not done yet (so do not rely on it for a whole game)
* **Tool wear and the `tools` API** (harvest levels, `on_dig`, wear) still run in the player's game; the server's drop rule only knows
  "needs a tool of this type". Give your game an exact `pinv.drop_rule` and move wear to the server.
* **Eating, potions, `effects` drinking, hoes/seeds, bows** change the hotbar in the player's game (`hotbar.set_slot`); the next server
  snapshot undoes it. They must call the server (`pinv`) instead.
* **The LAN host's own server** (source/ServerMain.cpp) and singleplayer are not routed yet - pinv serves players of a dedicated server.
* Client-side prediction for the screen; Craft & Ruin's own mods (`survival`, `backpack`, chests...) still use `survival.inventory`.

## Using items on the server (v50)

Right-clicking an item (a potion, a bandage, a wand) is decided by the server for a managed player.

* **Existing games change nothing.** Every `engine.register_item_use(item, fn)` and `effects.register_potion(...)` a game already has is
  also remembered by pinv. When a remote player right-clicks, the server runs the same function against *that player's* server-held
  inventory: `hotbar.get_slot / set_slot / get_slot_meta / set_slot_meta / get_active_slot / get_offhand`, `engine.give_item`,
  `engine.get_player_name` and `engine.swing_hand` act on their inventory for the length of the call (`pinv.as`).
* `pinv.register_use(item, function(player, pointed) ... return true end)` is the same thing for a new game. `pointed` has
  `item, slot, count, sneaking, under{x,y,z,name}, above{x,y,z}, player{x,y,z}`; `under` is dropped when it is more than 12 blocks away.
* `pinv.as(player, fn, ...)` runs any function with that player's inventory behind the `hotbar.*` calls.
* The player's game is told (`pinv:uses`) which items have a server use and sends the click (`pinv:use`) instead of acting itself.
  Held-down clicks are not forwarded; the server accepts at most one use per player per 0.15 s and only for the item really in their hand.
* **Tool wear:** when a managed player breaks a block with a tool the `tools` API knows (it has durability), the server calls
  `tools._dig` through `pinv.as`: the tool wears, its enchantments act, and "no harvest" / "an enchantment dropped the items" are
  respected. `pinv.tool_wear = false` switches that off.

Not yet on the server: items with a held-down use (`engine.register_item_release`, bows), eating (hunger lives in the survival
mod's client state) and `hotbar.set_slot` calls made by client-only screens.

Tests: `tests/pinv_test.lua` (76 checks).
