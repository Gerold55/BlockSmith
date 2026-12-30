# Changing things you do not own (overrides)

A standalone mod (one that is not part of a game) can change any block, item, tool or mob registered by the game,
the base API or another mod, without editing their files. This works the same in singleplayer, on a host and on a
dedicated server.

Runnable example: `examples/tweak_pack/`. Tests: `lua tests/override_test.lua`.

```lua
registry.override("stone", { hardness = 3 })                          -- change fields
registry.wrap("chest", "on_rightclick", function(original, ...) ... return original(...) end)   -- change behaviour, keep the old
registry.override("dirt", { drops = registry.REMOVE })                -- delete a field
registry.override("grass", { groups = { soil = 1 } }, { merge = true })   -- merge into a table instead of replacing it
registry.override("bedrock", { hardness = -1 }, { final = true })     -- nobody after you can change it  (or final = { "hardness" })
registry.disable("tnt")                                               -- hidden everywhere, kept in old saves
registry.enable("tnt")
```

## Items, tools and mobs

`registry.override(id, fields)` finds what the id belongs to. An item that is also a tool is split for you: tool fields
(`durability`, `speed`, `level`, `damage`, `tier`, `repair`, `type`, `wear_per_dig`, `wear_per_hit`, `on_use`,
`on_dig`, `on_hit`) go to the tool, everything else to the block/item. To be exact, name the kind:
`registry.override("tool", "ruby_pickaxe", {...})`, or use `registry.get_kind("block").override(id, {...})`.

Kinds so far: `block` (blocks and items), `entity`, `tool`, and every registry made with `registry.kind(...)`
(recipes, loot, tags and others join as they are built). Each kind has the same calls:
`override`, `wrap`, `disable`, `enable`, `explain`, `get` (the finished definition), `original` (as registered).

## When changes happen

A global mod loads before the game's mods, so by-id calls are remembered and applied once **every** mod has loaded
(`registry.on_mods_loaded`). Changes made later (a command, a script) apply at once. Blocks, mobs and tools are
registered again with the finished values; the engine keeps a block's id, so saved worlds are not affected.

## Which change wins?

Layers, lowest to highest: **engine < base < game < mods < world**. A higher layer wins. The `mods` layer is every
mod you installed. The **world** layer is for *world packs*: add `layer = world` to a mod's `mod.conf` and its changes
beat every other mod. Because mods are chosen per world, the same game can run vanilla in one world and modded in another.

Two mods in the same layer changing the same field: the one that loads later wins and a warning names **both** mods
(`mods 'a' (file) and 'b' (file) both change stone.hardness; 'b' loads later and wins`). Order mods with
`depends` in `mod.conf`, or mark one change `final`. A `final` field ignores later changes, with a warning naming who tried.

An override of something nobody registered is a warning with a suggestion, not a crash
(`changes 'ruby_pickaxe', but nothing registered that id - did you mean ruby_pickaxe_lucky?`).

## Seeing what happened

In chat: `/explain stone`. In code: `registry.explain_text("stone")` (lines of text) or `registry.explain("stone")` (data).

```
block stone
  added by core_blocks (game, mods/core_blocks)
  hardness = 3.3   <- set worldpack_demo (world, mods/worldpack_demo)
      was 9.5   (set tweak_pack (mod, mods/tweak_pack))
      was 1.5   (register core_blocks (game, mods/core_blocks))
```

## As data (no code)

```json
{ "set":     { "planks_oak": { "hardness": 1.5 } },
  "kinds":   { "entity": { "creatures:pig": { "health": 30 } } },
  "disable": [ "tnt" ],
  "final":   false }
```
Load it with `registry.load_overrides_file("overrides.json")` from your `init.lua`. Functions (wrap) need Lua.

## Limits to know

- A disabled block already in a world stays there; it is hidden from creative lists, and (once recipes and loot are on the
  registry) cannot be crafted or dropped.
- Item data that lives in other systems (food values, armor slots, tooltips) is not on the registry yet: use those
  systems' own calls. They join the registry as they are migrated.

## Changing whether a block can be walked on or aimed at

`engine.override_block(name, props)` also takes `walkable` and `selectable`:

```lua
engine.override_block("thin_ice", { walkable = false })      -- you fall through it from now on
engine.override_block("barrier", { selectable = true })      -- now it can be aimed at
```

The change is for every block of that name, on the computer that makes it. A game can use this per player: for
example, snow that only someone wearing the right boots stands on.
