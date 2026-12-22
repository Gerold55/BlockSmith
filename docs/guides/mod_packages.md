# Packages and Online content (mods, texture packs, games)

**For:** creators who want to share a mod, texture pack or game, and players who want to install one without copying folders.

A **package** is a normal `.zip` renamed `.bsmod`. It holds one folder, and the config file inside says what it is:

| inside the folder | it is a | installs to |
|---|---|---|
| `mod.conf` | mod | `mods/<id>/` |
| `pack.conf` | texture pack | `texturepacks/<id>/` |
| `game.conf` | game (with its own `mods/` inside) | `games/<id>/` |

(Exactly one of the three.) The game installs it from **Online content** on the title screen or from **Install from file**
(or drop the file on the window, on the title screen or the Mods screen), after showing what is inside.

```
fancy_axes.bsmod
  fancy_axes/mod.conf      required: title, version, author, license
  fancy_axes/init.lua
  fancy_axes/textures/axe.png
```

## The config file (mod.conf / pack.conf / game.conf)

| key | |
|---|---|
| `title`, `version`, `author`, `license` | **required** (version: numbers and dots, like `1.2.0`; license: `MIT`, `LGPL-2.1-or-later`, `All Rights Reserved`...) |
| `description`, `depends`, `icon`, `image` | as on the Mods screen |
| `engine = 0.1` | lowest engine version that runs it (checked on install) |
| `homepage` | shown on the card |

The id is the folder name: lower case letters, digits and `_`, 2-32 characters, starting with a letter. Names the game uses
itself (`base`, `games`, `saves`...) are refused.

## What a package may contain (and what is refused)

Only data: `lua json txt md conf png jpg ogg wav bbmodel obj b3d`. A texture pack may not contain Lua. The id `default` is the built-in texture pack's. Refused, with the reason shown on the install card:
paths with `..`, absolute paths, drive letters or backslashes; hidden files (`.something`); odd characters; symbolic links;
two files whose names differ only by case; more than one top-level folder; encrypted or zip64 or multi-part zips; compression
other than stored/deflate; more than 2000 files, 16 MB a file, 96 MB total or a 64 MB zip. Every file is unpacked and checked
(declared size and CRC-32) while the package is inspected, so a "zip bomb" or damaged file is found before anything is written.

Installing extracts to `cache/modpkg/` first and only then moves the folder into `mods/`; a failed install leaves `mods/` as it was.
Installed mods get a `.bsmod` marker (version, SHA-256). Only marked mods are updated or removed by the game: a mod folder you made
yourself is never overwritten. The previous copy of an updated mod is kept in `cache/modpkg/backup/`, a removed one goes to
`cache/modpkg/removed/` rather than being deleted.

The card warns (it does not block) when the Lua mentions things worth a look: `http`, `os.execute`, `io.open`, `loadstring`,
`debug.`, `send_to_server`. Mods run in the game's Lua sandbox (no `os`, no `io`) either way.

## Installing from a file, and zip files that are not packages yet

**Install from file** (Online content, title screen) opens the system's own file window: pick a `.bsmod` **or an ordinary `.zip`**
for a mod, a texture pack or a game. You can also drop either on the window. A `.bsmod` shows its card straight away.

Most zips people share are not packages yet: a GitHub download wraps everything in `name-main/`, a loose mod has no `mod.conf`, a
Minecraft-style resource pack has `pack.mcmeta`, names have spaces, there is a `__MACOSX` folder. The game **converts** such a zip
first, and the card says what it changed ("Made from the zip ...: - 2 hidden files were left out - license was not given: set to
Unknown"). Nothing is installed until you press Install, and the zip itself is never changed.

**Convert zip** (next to Install from file) turns a zip into a `.bsmod` and saves it in the game's `packages/` folder, to share
or keep; its card opens so you can install it right away. On a converted card, **Keep .bsmod** saves a copy the same way.

How the converter decides what is inside (first match wins):

1. the shallowest `mod.conf`, `pack.conf` or `game.conf` (at most 3 folders deep): that folder is the package
2. `pack.mcmeta` (a Minecraft-style resource pack): a texture pack; its description becomes the pack's description
3. `init.lua`: a mod
4. only pictures and no Lua: a texture pack
5. otherwise it can't tell, and says so (with the command line you can pass `--kind`)

What it does: takes the folder it found as the package (the wrapper folder goes away) and leaves everything outside it; leaves out
what a package may not hold (`.git`, `__MACOSX`, `.DS_Store`, programs, scripts of other languages, Lua inside a texture pack, files
over 16 MB, names that differ only by case) and counts them in its notes; changes odd characters in names to `_`; keeps your config
file and **fills in what is missing**: `title` (from the folder name), `version` (`1.0.0`), `author` and `license` (`Unknown`), and
fixes a version like `1.0-beta` to `1.0`. It says which lines it guessed, so check them before you share the package: a license of
`Unknown` is not a license. The id comes from the folder or zip name (`Cool Mod 1.2.zip` becomes `cool_mod_1_2`); a name the game
uses itself gets `_content` added. A zip with several packages side by side (two `mod.conf` files) is refused: convert them one by one.
The result is read back and judged like any other package, so what comes out can be installed.

For creators, the same converter without starting the game (Python 3, nothing to install):

```
python tools/zip2bsmod.py some_mod.zip                      -> some_mod.bsmod next to the zip
python tools/zip2bsmod.py pack.zip -o D:/packages
python tools/zip2bsmod.py thing.zip --kind game --id my_game --author "Me" --license MIT --version 1.2.0
```

Exit code 0 = a package the game can install; 1 = it could not be made (the reason is printed). `--kind mod|texturepack|game`,
`--id`, `--title`, `--author`, `--version`, `--license`, `--description` set what the zip does not say.

## Lua API (engine)

```lua
local info = engine.modpkg_inspect(path)   -- ok, kind, id, title, author, version, license, description, depends, engine, homepage,
                                           -- sha256, files, file_count, bytes, problems = {...}, warnings = {...},
                                           -- installed, installed_from_package, installed_version, update = "new"|"update"|"same"|"older"
local id, kind = engine.modpkg_install(path)   -- or nil + the reason
local ok, err = engine.modpkg_uninstall(id, kind)
local list = engine.modpkg_installed(kind) -- kind = "mod" | "texturepack" | "game": { id = version }
local file, err = engine.modpkg_pack("my_mod", kind, [out_path])   -- makes my_mod.bsmod from mods/my_mod (cache/packages/ by default)
local path = engine.take_dropped_package()  -- a .bsmod or .zip dropped on the window (the Mods screen uses it)
local r = engine.modpkg_convert(zip_path, { keep = true, kind = "mod", id = "my_mod", title = "...", author = "...", version = "1.0.0",
                                           license = "MIT", description = "..." })   -- every option is optional
       -- r.ok, r.kind, r.id, r.out (the .bsmod: packages/ with keep = true, else cache/packages/), r.files, r.notes = { "what was changed", ... }, r.error
local path, why = engine.pick_file(title, what, "bsmod;zip")   -- the system's Open window (several extensions with ";"), nil when cancelled
```
C++: `source/ModPackage.h` (`modpkg::inspect / install / uninstall / pack / convertZip`), no dependencies beyond `Sha256.h`;
`source/FileDialog.h` is the Open window (Windows: the standard dialog; macOS: osascript; Linux: zenity or kdialog).

## Online content (the content list)

**Online content** is a button in the bar at the top of the title screen (and on the Mods screen). It shows mods, texture packs and
games from a **content index** in three tabs: one JSON file you host anywhere the game's online-content rules allow (GitHub raw
files or `<name>.github.io`, see `docs/modding/21-online-content.html`):

```json
{ "format": 1,
  "content": [
    { "type": "mod", "id": "fancy_axes", "title": "Fancy Axes", "author": "Someone", "version": "1.0.0", "license": "MIT",
      "description": "Decorative axes.", "download": "https://github.com/you/fancy_axes/releases/download/v1.0.0/fancy_axes.bsmod",
      "sha256": "<64 hex digits: engine.modpkg_inspect(...).sha256 of the package>" },
    { "type": "texturepack", "id": "tiny_pack", "title": "Tiny Pack", "...": "..." },
    { "type": "game", "id": "mini_game", "title": "Mini Game", "...": "..." } ] }
```
(`type` is `mod`, `texturepack` or `game`; a list called `"mods"` is read too, as mods.)

Point the game at a list with the ui setting `mod_index_url` (or set `OFFICIAL_INDEX` in `mods/base/mod_install.lua`), and the base
mod's `mod.conf` needs `remote_sources = <that address's folder>` (the online-content rule: a mod may only fetch below the
prefixes it declares). A mod can bring its own list with `online_content_set_entries({ ... })`.

**Not built yet:** downloading a package from the list. The online-content system refuses zip files on purpose (it is data
only), so the next step is a separate, deliberate downloader: HTTPS to approved hosts, the size limit, the `sha256` from
the index checked against the download, then the same install card. Until then the list shows what exists and players
download the `.bsmod` themselves and drop it on the window. Also later: ratings, accounts, signatures, moderation.

## Tests

`python3 tests/zip2bsmod_test.py` builds untidy zips the way people share them (GitHub download with a build script and `.git`, a loose
mod with spaces and a DLL, a Minecraft resource pack with `__MACOSX` and a `\u00a7` colour code, Windows-style backslash names, Lua
in a texture pack, a reserved name, `version = 1.0-beta`, two mods side by side, a zip of programs, a text file renamed `.zip`),
converts each with **both** converters (`tools/zip2bsmod.py` and the engine's `convertZip`, judged by `modpkg::inspect`) and checks the
result and that the two agree on files, config text and notes.

`python3 tests/modpkg_test.py` builds over 35 good and hostile packages with Python's zipfile and runs `tests/modpkg_test.cpp`
(140 checks: zip-slip, absolute and drive paths, backslashes, executables, symlinks, case duplicates, texture packs and games in their own folders, two kinds in one package, Lua in a texture pack, bombs, bad CRC, lying sizes,
encryption, truncation, missing license/version, reserved ids, updates, hand-made mods left alone, uninstall, pack round-trip).
