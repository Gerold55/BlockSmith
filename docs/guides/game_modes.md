# Game modes (survival, creative, adventure, spectator, and your own)

A game mode is a named set of abilities. The engine knows four: `survival`, `creative`, `adventure` and `spectator`. A game or mod can add more.
The same rules run in singleplayer and on a server (the server refuses what a mode forbids, the client just doesn't offer it).

| mode | what it is |
|---|---|
| survival | the normal rules |
| creative | fly, break and place anything, infinite items |
| adventure | look and use things (doors, chests, buttons) but **not** break or place blocks, except blocks you list |
| spectator | fly through blocks, invisible to others, can't touch the world |

## The abilities (flags)

`break`, `place`, `interact`, `attack`, `pickup`, `drop`, `fly`, `noclip`, `invulnerable`, `invisible`, `creative`, `flagged_break`, `flagged_place`, `spectate`.

The engine itself enforces **break, place, interact, fly, noclip, invisible** (and `creative` = the creative inventory). `attack`, `pickup`, `drop` and
`invulnerable` are data the engine keeps for you: the survival mod reads them, and your mod can ask `engine.game_mode_can("attack")` and act on it.

## Lua

```lua
engine.register_game_mode("ghost", { from = "adventure", title = "Ghost", fly = true, invisible = true })   -- start from another mode, change flags
engine.set_game_mode("adventure")            -- the local player's mode (on a server only an operator / the server can change it)
engine.get_game_mode()                       -- "adventure"
engine.list_game_modes()                     -- { "adventure", "creative", "ghost", "spectator", "survival" }
engine.get_game_mode_def("ghost")            -- table of its flags

engine.game_mode_can("fly")                  -- can the local player do this now?
engine.game_mode_can("break", "stone")       -- block-specific for break / place
engine.game_mode_allows("adventure", "place", "torch")

-- adventure maps: list the only blocks adventure players may break or place
engine.set_game_mode_blocks{ break = { "glass", "adventure:lever" }, place = { "torch" } }
engine.set_game_mode_block_allowed("break", "stone", true)
```

`/gamemode <name>` accepts any registered mode (`survival`, `creative`, `adventure`, `spectator`, or `a` / `sp` / numbers 0-3 as in Minecraft). A dedicated
server's `server.conf` `gamemode =` accepts them too.

## Spectator

Spectator players move through blocks (no collision, no gravity, Jump = up, Sneak = down), cannot dig, hit, place or use anything and do not appear to other
players. Teleporting and following players is up to your mod (`engine.set_player_position`).

## Tests

`tests/game_modes_test.cpp` (plain C++, `g++ -std=c++17 -I source tests/game_modes_test.cpp`).
