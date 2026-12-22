# Making BlockSmith expandable: where it stands and what is missing (corrected in v59)
CORRECTION: v58's version of this file said mod.conf had no `depends`. That was wrong: `depends`/`optional_depends` with version tests and load ordering
already existed (source/ModOrder.h). v59 adds `depends = engine >= x` and `strict_depends`. Evidence below is from the repo's files, not a full audit; "?" = not checked.

## What exists
* ~193 `engine.*` functions on the client, ~29 more on the server; 40 built-in events plus namespaced mod events.
* Registries, tags, recipes, loot, effects, attributes, capabilities, containers, furnaces, itemdata, worldgen/biomes/structures/dimensions, mob AI, forms/UI kit/HUD,
  sounds/particles/animated models, block states/data/ticks, noise, assemblies, thin-client mod sync, client mods.
* mod.conf: depends / optional_depends with version tests, load ordering, loop handling, `engine._mod_info()` problems, `layer = world`; v59: `engine` dependency, `strict_depends`.
* v58 modkit: feature detection, versioned mod-to-mod services, entrypoints.

## Missing or unchecked, ranked
1. **Native extension point** (code-level mods): (a) in-tree header-only modules like assemblies (recommended); (b) runtime-loaded shared libraries (unsandboxed: conflicts with the protected thin-client design).
2. **Rendering hooks** from mods (shaders/post effects/entity renderers): "?".
3. **Enchantments / brewing as registries**: "?".
4. **File-based data packs** (JSON recipes exist per docs/modding c31; loot/tags/worldgen as files: "?").
5. **API-compat test** that fails if an existing Lua function changes (guards "the Lua API stays untouched").
6. **Dependency UI**: show `problems` in the mods screen and on join (the data exists in `_mod_info`; the screen: "?").
