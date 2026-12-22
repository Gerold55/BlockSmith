# Tags

A tag is a named set of things: every log, every pickaxe, every kind of meat. If you know Luanti's groups, you already
know tags: **a block's `groups` are its tags**, and `"group:wood"` and `"#wood"` mean the same thing everywhere.

Runnable example: `examples/tags_basics/`. Tests: `lua tests/tags_test.lua`.

```lua
-- on the thing itself (as in Luanti)
engine.register_block("ruby", 1, 1, 1, "ruby.png", nil, { groups = { gem = 1 } })   -- now in #gem
-- ... or as a list, handy for mobs and items
entities.register("mymod:wolf", { tags = { "hostile" }, ... })

-- from anywhere, any time (also before the thing exists, also for things other mods own)
tags.add("gems", "ruby", "sapphire")
tags.remove("gems", "sapphire")

-- ask
tags.has("gems", "ruby")          -- true.  "#gems" and "group:gems" are accepted too
tags.list("gems")                 -- sorted ids
tags.of("ruby")                   -- every tag it is in
tags.matches(item, "#gems")       -- recipe-style: "#name", "group:name" or a plain item name
```

## What can be inside

```lua
tags.add("fuel", "#logs", "#planks", "coal", "charcoal_*")
```
`"#logs"` is everything in another tag, `"charcoal_*"` is every registered id starting with `charcoal_`, and a plain id
may be something that is not installed (it simply never matches). Tags that contain each other in a loop are survived
(the loop is ignored with a warning).

## Nothing has to load first

A tag is worked out when you ask. A global mod can `tags.add("logs", "mymod:ebony_log")` before the game has registered a
single block, and `#logs` is right afterwards. Removing works the same way. Adds and removes are applied by layer
(game, then mods, then world packs) and in load order, so a later removal wins.

## Data files

```json
{ "gems": { "title": "Gems", "values": ["ruby", "sapphire"], "remove": ["glass_gem"] } }
```
```lua
tags.load_file("tags.json")      -- in your init.lua
```

## Built in

`#tools` (every registered tool) and `#tool/pickaxe`, `#tool/axe`... (by tool type). Every group (`log`, `planks`, `leaves`,
`flower`...) is a tag too. Craft & Ruin's creatures mod adds `#wool`, `#meat`, `#raw_meat`, `#cooked_meat`, `#fish`.

## How Craft & Ruin uses tags

- **Leaf decay** asks tags, not names: a block counts as leaves if it is in `#leaves`, and as a log (what keeps leaves
  alive) if it is in `#log` (also written `#logs`). Your own tree works by giving its blocks the groups `leaves = 1` and
  `log = 1`, or with `tags.add("leaves", "mymod:foliage")` / `tags.add("log", "mymod:ebony_log")`. A leaf block whose name
  has no "leaves" in it now decays correctly, and removing a block from the tag stops it decaying.
  (Only if nothing at all is in the tag does leaf decay fall back to looking for "leaves" / "log" in the name.)
- `#logs` is the same set as `#log`: the guides use the plural, the groups use the singular, both work.
- Mod authors: prefer `tags.has("log", name)` over `name:find("log")` in your own code.

## Seeing who put what in

In chat: `/explain #meat`. In code: `tags.explain_text("meat")` (lines) or `tags.explain("meat")` (data).

```
tag #meat (Meat)
  cooked_beef   <- creatures (game, mods/creatures)  via #cooked_meat
```

## How this fits with groups

Groups stay what they were: a per-block value with a level (`cracky = 2`) that the engine's hardness and tool rules read.
Tags are the same names seen as sets, plus the things groups cannot do: sets of items that are not blocks (mobs, tools),
nesting, patterns, and adding to another mod's set without touching its files. You do not need to change any existing
`groups = {...}`; there is nothing to migrate.

Tags are also a registry kind (`registry.get_kind("tag")`), so a tag's title and description can be overridden like anything else.
Recipes, loot and tool rules will accept `"#name"` once they move onto the registry (the next tasks).
