# Reading and commenting the code

BlockSmith is meant to be read, copied and changed by modders. This guide is a map of where things live, and the rules
every file follows so you can find out what a piece of code does without asking.

## Where things live

| Folder | What is in it | You would look here to... |
|---|---|---|
| `source/` | The engine, in C++: rendering, world, physics of players and mobs, networking, the Lua bindings (`EngineLua.cpp`, `*Lua.h`) | find out what an `engine.*` function really does |
| `lualib/` | Libraries in Lua, each loaded with `require` and made a global by `mods/base/init.lua`: `registry`, `events`, `recipes`, `loot`, `tags`, `physics`, `particles_ext`, `sounds`, `effects`, `itemdata`, `structures`... | learn an API by reading it (each file starts with a header that says what it is for) |
| `mods/base/` | The base mod: menus, chat, HUD, loading screen, explosions, ranged weapons. Its `init.lua` lists the load order | change or replace a screen or a system |
| `games/<game>/mods/` | The mods of one game (Craft & Ruin: `core_blocks`, `survival`, `creatures`, `ranged_weapons`...) | see a real mod; copy one as a start |
| `examples/` | Small runnable mods, one per library (`physics_basics`, `ranged_basics`...) | the shortest working use of an API |
| `docs/guides/` | One guide per library; they become chapters N1-N16 of `docs/MODDING.md` | learn before you read code |
| `tests/` | Tests for the libraries, run with `lua tests/x_test.lua` from the `tests` folder | see exactly what an API promises |

`docs/modding/` and `docs/MODDING.html` are generated from the guides by `python3 docs/tools/build_modding.py`;
edit the guides, not the generated files.

## The comment rules

Every Lua file that a modder can call into follows these, and new code should too:

1. **A header at the top** that says what the file is for, in plain words, then the calls it adds with their arguments.
   If you only read the first 30 lines, you know what the module does and how to call it.
2. **Every public function has a comment above it**: what it does, what the arguments mean, what it returns, and
   what happens on a bad argument (most calls return `false, "why"` rather than raise an error).
3. **Numbers and magic constants say where they come from and what unit they are in**: `-- blocks per second`,
   `-- degrees, yaw 0 = +x`. A tunable lives in a named table (`ranged.settings`) so it can be changed from outside.
4. **Comments say why, not just what.** `x = x + 1  -- add one` helps nobody; `-- the owner is ignored for 0.25 s so
   an arrow does not hit its own shooter` does.
5. **Things that look wrong but are right get a comment.** Order that matters, a workaround for another system, a
   limit that protects the server.
6. **No hidden randomness in world generation**: a comment marks any place that must stay deterministic.
7. **Examples in `examples/` are commented line by line** for the first-time modder; the libraries are commented for the
   one who wants to know how it works inside.

## Which comments exist today

The libraries written with the native API (`registry`, `tags`, `recipes`, `loot`, `events`, `physics`, `effects`,
`itemdata`, `structures`, `ranged`...) have a full header and a comment on each public call. `basic_mapgen.lua` and
`mods/base/init.lua` now have a reading guide at the top and a comment on every function. `mods/luanti_compat/luanti.lua` (optional) is a
frozen compatibility layer and is left as it is. The older menu scripts in `mods/base/` (world selection, settings,
multiplayer) have fewer comments; when you change one, add the header and function comments as you go. That is the
rule for all contributions: **leave a file better commented than you found it.**
