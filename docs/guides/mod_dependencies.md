# Mod dependencies (mod.conf)
Already in the engine before v59: `depends = a, b >= 1.2, c < 3` and `optional_depends = ...` load a mod after the ones it needs (anywhere, global or game),
compare versions (`1.10 > 1.9`), tolerate loops, list problems in `engine._mod_info()` (`problems`) and print them to the console.

New in v59:
```
depends = engine >= 0.1          # the engine's own version is a dependency too ("0.1-alpha" counts as 0.1)
strict_depends = true            # do not run this mod if something it needs is missing or too old
```
With `strict_depends = true` a mod whose required dependency is not installed (or switched off), has no version when a version is asked for, or is too old
is NOT loaded; the console says `[Mod] name is not loaded: it needs ...`; strict mods that need *that* mod are left out too.
Mods without `strict_depends` load exactly as before (they only get the console warning), so nothing existing changes.
Dependencies on engine *parts* (not versions) are still `require("modkit").require_features("assembly")` at the top of the mod.
Same code in the game and the dedicated server. Files: source/ModOrder.h (`dropUnmet`), source/ModInfoLua.h.
