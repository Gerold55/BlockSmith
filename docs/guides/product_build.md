# Shipping one game inside the engine (a "product build")

A product build is BlockSmith with exactly one game in it. The game is packed into the program file, the things you
switch off are not available to players, and its multiplayer only talks to copies of itself. Your normal BlockSmith
build is not changed by any of this.

## 1. Fill in the file

Copy `products\example.conf`, for instance to `products\mygame.conf`:

```
game  = mygame                  # games\mygame
title = My Game                 # the window title
id    = com.yourname.mygame     # your game's network name - make it your own
version  = 1
exe_name = MyGame

mods           = off
client_mods    = off
online_content = off
texture_packs  = off
shader_packs   = off
multiplayer    = on
# include_mods = one, two       # folders in mods\ the game needs (mods\base is always included)
# icon = products/mygame.ico
```

## 2. Build it

From the BlockSmith folder, after your normal build has worked at least once:

```
.\tools\make_game.ps1 products\mygame.conf
```

It builds into `build_product\` (your `build\` folder is left alone) and writes:

| What | What it is |
| --- | --- |
| `ship\MyGame.exe` | the program, with the game inside it |
| `ship\BlockSmithServer.exe` | your game's server, with the game inside it. The program starts it for LAN and hosted play, so keep the name |
| `ship\` other files | DLLs, fonts, icons, skins, licences |
| `ship\engine-source.zip` | the engine's source (see Licence below). No games, settings or keys are in it |
| `products\mygame.conf.key` | the key to your pack. **Keep it, and give it to nobody** |

`ship\` is deleted and made again each time. Test it on a PC that does not have BlockSmith.

## What the switches do

| Setting `off` | In the built game |
| --- | --- |
| `mods` | no Mods buttons; anything a player drops into `mods\` is never read. A game or mod put in `games\` is never read either |
| `client_mods` | the `clientmods\` folder is never read |
| `online_content` | no Online content button; every engine download is refused |
| `texture_packs` | no Resource Packs screen; `texturepacks\` is never read |
| `shader_packs` | no Shader Packs screen; `shaderpacks\` is never read |
| `multiplayer` | no hosting or joining, and no server program is shipped |

These are decided when the program is built. No setting file, command line or environment variable turns them back on.
A product build also never checks for new BlockSmith versions, takes no mods from a server, and has no Change Game button.

A game's own Lua can ask what it was built with:

```lua
local p = engine.product()          -- nil in normal BlockSmith
if p and not p.multiplayer then ... end
```

`product_has("mods")` (from `mods/base/product.lua`) is the short form for menus.

## Multiplayer

Two copies connect only when both `id` and `version` are the same. BlockSmith, and other games built this way, are
refused in both directions, and the old unencrypted join is not available. Raise `version` when an old copy should
no longer join a new one.

## What this does and does not protect

* **The pack stops casual copying and editing, not a determined person.** The key has to be inside the program for the
  program to open the game, so someone skilled can get it out. The pack is authenticated: a changed pack is rejected.
* **Network separation is not secrecy.** The `id` can be read out of the program, and the engine's source is public to
  whoever you give the program to, so someone could build a copy that claims to be yours.
* Player worlds and settings are ordinary files next to the program.
* The window icon at run time is `icons\blocksmith.png`; replace it in `ship\` with your own. `icon =` sets the
  icon of the `.exe` file.

## Licence

The engine is LGPL 2.1 or later. A closed game can be shipped on it, but whoever receives the program must be able to
get the engine's source, with any changes made to it, and `ship\engine-source.zip` is there for that. The licence also
says a player must be able to use a changed engine with the game. A build from that zip has no game in it, and the
game in your program is locked with your key, so ask a lawyer whether this meets the licence before anything is sold.
If you hold the copyright to all of the engine code, you can also give a developer other terms in writing.
Third-party parts keep their own licences (`THIRD_PARTY.md`). The game's own files stay under their own licence.
