# Block rules: what the engine guesses, as data

If a block is registered without `hardness`, `tool`, `light`, `tint` or `waving`, the engine used to judge it by its **name** in C++
(`stone` took 1.5 seconds and a pickaxe, `torch` gave light 14, `leaves` swayed). Those habits now live in one table of **rules**
(`source/BlockRules.h`). The engine starts with rules that give exactly the old answers, so nothing changes for a game that does
not touch them, and **a game can change or drop them**, so BlockSmith assumes no particular game.

A property a block sets itself in `engine.register_block` always wins over a rule.

```lua
-- your own materials: crystals are hard, glow purple, and need a "pick"
engine.add_block_rule{ id = "mygame:crystals", words = { "crystal", "gem" },
    hardness = 4, tool = "pick", needs_tool = true, light = 9, light_color = { 0.6, 0.4, 1.0 } }

-- no guessing from names at all (your blocks say everything themselves)
engine.clear_block_rules()

-- take the engine's own rules back / look at the table / ask what a name would get
engine.reset_block_rules()
for _, r in ipairs(engine.list_block_rules()) do print(r.id, r.builtin, r.hardness, r.tool) end
local info = engine.explain_block("oak_leaves")        -- { hardness = 0, tint = "foliage", waving = "leaves", light_absorb = 1, ... }
engine.remove_block_rule("mygame:crystals")
```

| call | |
|---|---|
| `engine.add_block_rule(def)` → id | add (or replace, same `id`) a rule. Needs `words`, `exact` or `patterns`. |
| `engine.remove_block_rule(id)` → bool | remove one, the engine's own included (`engine:stone`, `engine:ore`, ...; see `list_block_rules`). |
| `engine.clear_block_rules()` | remove all of them: only what blocks say themselves counts. |
| `engine.reset_block_rules()` | the engine's starting rules again. |
| `engine.list_block_rules()` | every rule, in the order they are tried. |
| `engine.explain_block(name [, pattern])` | what a block of that name would get, and nothing else. |

**Matching** (`def`): `words = {...}` the name contains one; `exact = {...}` the name is one; `patterns = {...}` the block's shape
(`"plantlike"`, `"cube"`, `"slab"` ...) is one. Narrow it with `except = {...}` (name contains none), `only_patterns = {...}` and
`cutout = true/false`.

**Properties** (all optional): `hardness` (seconds by hand, `-1` = unbreakable), `tool`, `needs_tool`, `light` (0..15) with
`light_color` `{r,g,b}` 0..1, `light_absorb` (0..15), `tint` (`"grass"`, `"foliage"`, `"none"`), `tinted` (takes a biome colour),
`waving` (`"water"`, `"leaves"`, `"plant"`, `"none"`).

**Order:** for each property the first matching rule that says it wins; higher `priority` first (yours default to 10, the engine's
are 0), then the one added first.

**When:** hardness, tool and light are looked up when needed, so rules can be added at any time. `tint` and `waving` are decided when
a block is registered, so add those rules before the game's blocks. Rules are set by every mod and are the same on a dedicated server
(it checks digging with them); put them in a mod the game's server runs too.

Everything else here is unchanged; this only adds functions.
