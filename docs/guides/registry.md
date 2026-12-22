# Registries and ids

Everything a mod adds (blocks, items, mobs, recipes, loot, tags, effects...) is kept in a **registry**. Every registry
works the same way, so once you know one you know them all.

```lua
local spells = registry.kind("example:spell")          -- made once, shared by every mod
spells.register("mymod:spark", { title = "Spark" })    -- add
spells.get("mymod:spark")                              -- a copy of the definition
spells.has(id)   spells.count()   spells.list()   spells.owner(id)
spells.on_register(function(id, def, info) end)        -- everything now and later
spells.alias("mymod:old_name", "mymod:spark")          -- an old id keeps working
```

Runnable example: `examples/registry_basics/`. Tests: `lua tests/registry_test.lua`.

## Ids

`namespace:name`, lower case. The namespace is your mod's folder name, so two mods can never clash by accident.
New kinds are **strict**: `ruby` is refused and the error tells you to write `mymod:ruby`.
The kinds the engine had before registries (blocks, items, entities) are **legacy**: plain names like `log_oak`
keep working everywhere. New content should still use `mymod:name`.

## Who added this?

The registry works out who is registering: the mod whose file is running. Every entry keeps its mod, its layer
(`base`, `game` or `mod`) and the file it came from:

```lua
spells.owner("mymod:spark")   -- { owner = "mymod", layer = "mod", source = "mymod/init.lua", order = 12 }
```

Registering an id that already exists is an error naming **both** mods. Pass `{ override = true }` only if replacing
it is what you mean. To change something another mod added, do not re-register it: use the override calls (next guide).

## Which mods are installed?

```lua
mods.list()   mods.get("farming")   mods.loaded("farming")   mods.version("base")   mods.current()
mods.check("base >= 1.2")                                   -- true / false
```

`mod.conf` understands the same version tests:

```
version = 1.3.0
depends = base >= 1.0, farming >= 2.1 < 3
optional_depends = creatures
```

A mod whose dependency is missing or too old still loads, and the console (and later the Mods screen) says why.

## When is everything loaded?

Mods run in a fixed order (global mods, then the game's mods, each alphabetical, dependencies first). A mod that loads
early cannot see what a later mod registers. For that, wait until **all** mods have run:

```lua
registry.on_mods_loaded(function()
    -- every mod has registered everything now
end)
registry.loading()   -- true until then
```

## Deprecations

```lua
registry.deprecated("survival.old_call", "survival.new_call")
```
prints one warning per calling place: `mod 'x' (file:line) uses survival.old_call, which is deprecated - use ...`.

## Reading the engine's registrations

Calls to `engine.register_block` and `entities.register` are also recorded, so
`registry.get_kind("block").owner("wool_red")` tells you which mod added a block. The engine still does the real work.

## Base API version

`registry.version` (and `mods.version("base")`) is the base API's version. Mods can require it with
`depends = base >= 1.2`.
