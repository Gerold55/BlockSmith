# Game pack: shipping Craft & Ruin locked, the engine open

The engine (LGPL) always builds and runs exactly as before. The game pack is an **optional,
private release step** that you run only when you make a sellable build.

## What it does
- `bspack pack` encrypts everything under `games/<id>/` (Lua, textures, sounds, models, configs)
  into one `.bspak` file (XChaCha20-Poly1305, one nonce per file, index encrypted too).
- `bspack fuse` appends that pack to the engine exe and writes the key into the exe, so the
  result is a single `CraftAndRuin.exe`. Alternatively ship `BlockSmith.exe` + `<game>.bspak`
  (the key must still be fused into the exe, so only your build can open the pack).
- At start the engine looks for a fused pack, then a `*.bspak` beside the exe/cwd. Files of a
  packed game are read only from the pack; loose copies on disk are ignored ("locked").
- Public builds hold no key, so they cannot open a pack. Without a pack, nothing changes.
- Lua APIs are untouched: mods see the same virtual paths.

## Workflow (your machine only)
```
cmake -S tools/bspack -B build_bspack && cmake --build build_bspack --config Release
bspack keygen craft.key                     # ONCE. Back it up. NEVER commit or share it.
(build engine normally)
bspack pack . craft_and_ruin craft.bspak --key-file craft.key
bspack fuse build/Release/BlockSmith.exe craft.bspak CraftAndRuin.exe --key-file craft.key
```
`tools/make_release.ps1` / `tools/make_release.sh` do the three steps. Skip the script and
nothing about your normal dev build changes. Dev override: env `BLOCKSMITH_PACK_KEY` (64 hex).
`bspack list|extract|key-of` inspect packs (need the key).

## One-time setup in the source tree
`python tools/vfs_convert.py` (idempotent) switches file reads to the VFS layer
(`source/Vfs.h`). Then rebuild game and server. CMakeLists.txt is not touched.

## Honest limits
- The key sits inside the shipped exe (XOR-masked). It stops casual extraction, not a
  determined reverse engineer; the game is in memory while running. Ship a stripped Release exe.
- Windows: exe path comes from argv[0]; run it normally (not via odd launchers).
- Joiners (v46): see "Servers" below. Their game gets block definitions + media only; the game's
  own screens/HUD that still run client-side Lua (survival inventory, HUD, ...) are not available
  to a joiner until they are ported to server-driven forms/HUD data (next phase).

## Servers (protected game)
`protect_game = auto` in server.conf (auto = on when the game runs from a pack; true/false force).
When on, every joiner (owner or not) is offered only: block definitions (data), pictures, sounds,
models, `game.conf`, plus the host's own client mods. Never game Lua, data tables or mods.
The joiner keeps all of it in memory only (nothing is written to games/ on their PC) and it is
dropped when they leave. The client also refuses any offer that carries scripts. Joining needs no
ownership check. Older engines that can't take the memory-only offer are refused with a message.
