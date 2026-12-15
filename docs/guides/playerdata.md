# Player data on servers (`lualib/playerdata.lua`)

Inventories, health and hunger live in each player's own game (see "One API, different execution contexts" in `docs/MODDING.md`). On a
server that used to mean they were gone when you left: mod storage is memory-only for a joined game. `playerdata` keeps them where the
world is kept, the way Minecraft keeps playerdata on the server.

## For players

On a server (dedicated, or a friend's LAN game), what you carry comes back the next time you join: your storage, hotbar, off-hand,
equipment, backpack and its contents, and your health and hunger. It is kept by the server per player name, so it follows you to any computer.
It is saved up to 2 seconds after it changes, and when you close the inventory. Singleplayer and the host's own game always saved their own.
A server without this (an old one) just starts you with nothing, as before; the game says so in the log after 20 seconds.

## For modders

```lua
local playerdata = require("playerdata")
playerdata.register("mymod:pouch", {
    save  = function() return playerdata.encode{ coins = tostring(coins), hat = hat_name } end,  -- text (or nil: nothing to keep)
    load  = function(text) local t = playerdata.decode(text); coins = tonumber(t.coins) or 0 end,   -- what the server kept
    ready = function() return my_mod_started end,   -- optional: false until your mod can take the data
})
playerdata.touch("mymod:pouch")      -- send it now instead of at the next look (every 2 s)
```

| | |
|---|---|
| `playerdata.register(id, { save, load [, ready] })` | one piece of a player's state. `id`: letters, digits and `_ : . -`, your mod's name first, up to 48 characters. |
| `playerdata.touch(id)` / `synced()` / `status()` / `on_synced(fn)` | send now; has the server's data been loaded; `"idle"`, `"waiting"`, `"synced"` or `"off"`; a callback |
| `playerdata.encode(t)` / `decode(text)` | a flat table of strings <-> escaped text, one line per key |
| `playerdata.stack(s)` / `unstack(text)` | an item stack `{ name, count, meta }` <-> `name,count,meta` (escaped) |
| `playerdata.get(player, id)` / `set(player, id, text)` | the world's side: read or write one player's piece (`nil` removes it), e.g. from an admin command |

How it works: once every registered piece is `ready`, a joined game sends `playerdata:hello`; the server answers with a `playerdata:item` for each
piece it kept and `playerdata:end`; the game calls each `load(text)`; from then on it sends any piece whose `save()` text changed (in chunks
of 3000 characters on `playerdata:put`, which the server puts back together). A piece the server had nothing for (a new player) is sent
right after syncing. The world's side stores `playerdata:<name>:<id>` with the world's mod storage (a dedicated server's saves, or the LAN host's world),
so it survives restarts. Names are compared in lower case.

Limits: a piece is up to 64 KB and a player has up to 24 pieces; anything else is dropped. Messages come from a player's game, which holds its own
things, so a modified game can write anything into its own pieces: do not keep anything here that other players must be able to rely on.

Craft & Ruin registers `survival:inventory` (storage, equipment, hotbar, off-hand, selected slot), `survival:vitals` (health, hunger,
saturation, air; a player who left while dead comes back alive with at least one heart) and `backpack:contents`.

## Tests

`cd tests && lua5.4 playerdata_test.lua` (or lupa): the helpers, waiting until every piece is ready, a new player's first upload, a 10 000
character piece in chunks, leaving and rejoining, two players, the server's limits and junk messages, a server that never answers.
Run for real (Linux, software GL, localhost): a dedicated server, a joined client that was given items (hotbar, storage, a worn backpack with
bread in it), the server restarted, and the client joined again with everything back. Not run: health and hunger by hand, two clients at
once, a real Windows server, losing the connection mid-upload (the last change within 2 seconds is lost).
