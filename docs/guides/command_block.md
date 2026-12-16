# Command Block

A mod in `mods/command_block/` (works with any game; for operators). Three blocks that run a small command language, plus `/cb` for
one-off commands in chat. The language is also an API: other mods can run commands with `commandblock.run` and add their own.

## The blocks

| Block | Runs when |
|---|---|
| **Command Block** (orange, impulse) | you press *Save and run*, `/cb trigger x y z`, or a mod calls `commandblock.trigger(x, y, z)` |
| **Chain Command Block** (green) | the block behind it has run. The chain follows the *Next block* direction, up to 64 blocks. *Wait (s)* delays the rest of the chain. *Only if the one before worked* skips it (and everything after that is conditional) when the earlier block failed |
| **Repeating Command Block** (purple) | while *Active* is ticked, every *Every (s)* seconds (at least 0.5) |

Right-click one (as an operator) to open its screen: five lines of commands, a name, the chain direction and the extras for that kind.
The last result is shown under the lines (green = worked, red = failed). A line starting with `#` is a comment. A block stops at its
first line that fails. Break them with a pickaxe (they are slow to mine). Anyone who is not an operator is told "Command blocks are for
operators"; the server checks this on every click, not the client.

## The language

`~` is where the block is (`~ ~1 ~` is one above it; in `/cb` it is where you stand). Numbers can be written `~3`, `~-2`.

* **Selectors**: `@p` nearest player, `@a` all, `@r` random player, `@s` whoever the command is running as, `@e[type=zombie,r=20,limit=3,sort=nearest]`
  mobs (`type` may be the short name: `zombie` finds `creatures:zombie`), or a player's name. Options: `type`, `r` (max distance), `rm` (min distance),
  `limit`, `sort` (nearest, furthest, random), `name`.
* **Variables**: `set n 5`, `add n 1`, `random n 1 6`, and `${n}` anywhere later. `${x} ${y} ${z} ${player}` are built in. Names starting
  `g.` are shared by every block (`set g.score 0`). Maths: `set n (3+4)*2`.
* **execute**: `execute as @a at @s if block ~ ~-1 ~ grass run effect @s speed 5` – any number of `as`, `at`, `positioned x y z`, `if`/`unless`
  before `run`. Conditions: `block x y z name`, `entity <selector>`, `player <selector>`, `var name == value` (`!= > >= < <=`), `time day|night`.
* **repeat 5 summon zombie ~ ~ ~** (`${i}` is 1, 2, 3...), **after 3 explode ~ ~ ~ 4**, **if <condition> then <command>**.

`help` lists the commands, `help fill` explains one.

| Commands | |
|---|---|
| Messages | `say`, `tell`, `title`, `actionbar`, `echo` |
| Blocks | `setblock`, `getblock`, `fill` (also `fill ... <new> replace <old>`), `clone`, `structure place`, `fire` |
| Players | `tp`, `give`, `heal`, `hurt`, `kill`, `effect` (give / clear), `gamemode`, `push`, `launch`, `gravity` |
| Mobs and items | `summon`, `swarm`, `drop`, `rain_of` (mobs or `item:apple` falling from the sky), `kill @e[...]` |
| World | `explode`, `lightning`, `particle`, `sound`, `time`, `weather` |
| The crazy ones | `meteor` (a burning rock falls, then a fiery blast), `storm` (thunder and lightning around the players), `shockwave` (throws players away from a point), `nuke` (the biggest blast, with a shockwave) |
| Logic | `set`, `add`, `random`, `execute`, `repeat`, `after`, `if` |

## Limits (so one block cannot freeze a server)

`commandblock.limits`: 8 levels of commands running commands, 400 commands per trigger, 32768 blocks per fill, 40 spawns per command,
200 targets, 200 repeats, 3600 s waits, 500 waiting timers. A command that errors is reported, never crashes the game.

## For mod authors

```lua
commandblock.run("effect @p speed 30 2", { pos = {x, y, z}, player = "Alex", reply = print })   -- ok, message
commandblock.register("shout", { usage = "shout <text>", desc = "Say it loudly",
    run = function(ctx, a) commandblock.host.broadcast(a.rest:upper()); return true, "" end })     -- a.rest = the text after the name
commandblock.trigger(x, y, z)            -- run a command block (and its chain)
commandblock.get(x, y, z) / commandblock.set(x, y, z, { l1 = "say hi" })    -- what a block remembers
commandblock.host.explode = function(x, y, z, opts) ... end                  -- change what a command does in your game
```

The files: `cmd_core.lua` (the language, no game calls), `cmd_commands.lua` (the commands), `cmd_host.lua` (every game call in one place,
`commandblock.host`), `blocks.lua` (blocks, screen, chains, repeating, `/cb`). Two effects are registered for `gravity`:
`command_block:lowgravity` and `command_block:highgravity`.

Texture generator: `python mods/command_block/tools/make_textures.py` (Pillow).

## Tests

`lua mods/command_block/tests/command_core_test.lua` runs 126 checks of the language against a fake game: parsing, selectors, coordinates,
variables and maths, every command's arguments, `execute`/`if`/`repeat`/`after`, the limits. Also run in the real game: blocks placed and
triggered, a three-block chain with a conditional link, a repeating block counting, `effect`, `summon`, `gravity`, `tp`, `explode`,
`meteor`, `storm`, `shockwave`, `time`, `particle`, and the screen opening with saved lines and the red/green result.
Not tried: a dedicated server with a second (non-operator) player, and the screen on Windows/Vulkan.

## Editing without the screen (chat)

If a game has no form screen, or you just prefer typing, right-click a command block (it is remembered) or use `/cb select <x> <y> <z>`, then:

| Command | What it does |
|---|---|
| `/cb show` | lists the block's lines and settings |
| `/cb line <1-5> <command>` | sets a line (`/cb line 1 say hello`) |
| `/cb clear <1-5\|all>` | empties a line or all of them |
| `/cb name <text>` · `/cb dir <up\|down\|north\|south\|east\|west>` | name, chain direction |
| `/cb delay <s>` · `/cb period <s>` | chain wait, repeat interval (at least 0.5) |
| `/cb active <on\|off>` · `/cb cond <on\|off>` | repeat on/off, "only if the one before worked" |
| `/cb run` | runs the selected block (and its chain) |

When the form screen is missing, right-clicking a block prints this help and the block's lines in chat instead. Operators only. Tests: `mods/command_block/tests/command_edit_test.lua`.
