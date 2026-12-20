# invcore - item screens that feel instant and can't be cheated

`lualib/invcore.lua` holds the *rules* of an item screen as plain functions, and the small protocol that lets a player's game show
the result of a click **immediately** while the server stays the only authority. The same file runs on both sides.

```lua
local invcore = require("invcore")
local m = invcore.new({ max = function(name) return 64 end, accepts = function(id, stack) return true end,
                        shift_to = function(id) return { "h1", "h2" } end })
m:set("s1", { name = "cobble", count = 12 })
invcore.click(m, "s1", "left", false)      -- pick up; right = half / one; shift = move; invcore.drag(...) spreads; invcore.bin(...)
```

Slots are plain ids you choose (`s1`.. storage, `h1`.. hotbar, `e:head` equipment, `g1`.. crafting grid, `out` result).
`rules.output[id] = function(m, button, shift)` makes a take-only slot (a crafting result) whose behaviour is the game's own code.

## The protocol (Minecraft's "state id" idea)
| Side | Call | |
|---|---|---|
| client | `invcore.predict(m, {op="click", id, button, shift})` | applies the click now, queues it, returns the message to send (nil = wait for the server) |
| server | `invcore.serve(m, msg)` -> `ok, reply` | accepts only a message made against the current `rev`; anything else is refused with the true screen |
| client | `invcore.confirm(m, reply)` | accepted: drop the guess. Refused/pushed: the screen becomes the snapshot |
| server | `invcore.touch(m)` | the server changed the screen itself (a machine finished): bump `rev`, send the snapshot |

Hostile messages (wrong type, unknown op, a drag over 64 slots, an old `rev`) change nothing. The client only guesses what it can know
from data (`invcore.rules_from_data{ max, accepts, readonly, output, shift }`); code rules (a crafting result) wait one round trip.
`invcore.items(m, ids)` gives the list a forms `slots` widget wants.

## Tested
`tests/invcore_test.py` (or `lua invcore_test.lua`): 44 checks - pick/put/swap/merge/half/one, tools never stack, equipment rules,
shift-move, drag-spread, output slots, prediction vs server, refusal roll-back, stale messages, hostile messages, and a laggy line
(300 random clicks, 6 ticks each way, one rule the client doesn't know): both sides end on the same screen and no item is created or lost.

## What this is not (yet)
Today a player's inventory and hotbar live in the player's own game (`lualib/playerdata.lua` backs them up to a server). The
server-authoritative inventory needs engine work first: see `docs/design/thin_client_and_game_pack.md`, "Inventory authority".
