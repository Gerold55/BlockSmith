# Recipes

**What this guide is for.** You want a new item to be craftable, a furnace to smelt something, a recipe removed or made
harder, or your own kind of machine with its own recipes. Everything here works in plain Lua *and* in JSON files, and
none of it needs a particular crafting screen: the base API knows every recipe in the game, and a crafting screen
(Craft & Ruin's survival inventory, a workbench, a machine of yours) simply asks "what does this grid make?".

- Runnable example: `examples/recipes_basics/` (copy it into `mods/` and read the console)
- Tests (they double as more examples): `lua tests/recipes_test.lua`
- Code: `lualib/recipes.lua` (one file; the header comment lists every call)
- Related guides: `tags.md` (`#planks`-style ingredients), `registry.md` (ids, layers, `/explain`), `loot.md` (what blocks drop)

Contents: [In five minutes](#in-five-minutes) · [Ids](#ids-the-one-idea-to-learn) · [Writing a recipe](#writing-a-recipe) ·
[Every field](#every-field-of-a-recipe) · [The kinds](#the-kinds-of-recipe) · [JSON](#recipes-as-data-json) ·
[Changing and removing](#changing-and-removing-recipes-also-other-mods) · [Cookbook](#cookbook) ·
[Finding recipes](#finding-recipes) · [Crafting screens](#for-a-crafting-screen) · [New kinds](#making-a-new-kind-of-recipe) ·
[Craft & Ruin's recipes](#craft--ruins-own-recipes-and-their-ids) · [Moving old code over](#moving-old-code-over) ·
[Troubleshooting](#troubleshooting)

---

## In five minutes

Make a folder `mods/ruby/` with a `mod.conf` (`title = Ruby`, `depends = base`) and this `init.lua`:

```lua
-- 1. an item (any block registered with an inventory image is an item)
engine.register_block({ name = "ruby", inventory_image = "ruby.png", stackable = true })

-- 2. a recipe for it, with an id
recipes.register("ruby:ruby_from_ore", {
    type = "shapeless", ingredients = { "ruby_ore" }, output = "ruby 2",
})

-- 3. a pickaxe: letters stand for items, spaces are empty cells
recipes.register("ruby:pickaxe", {
    type = "shaped",
    pattern = { "rrr",
                " s ",
                " s " },
    key = { r = "ruby", s = "stick" },
    output = "ruby_pickaxe",
})
```

That is all. Start the game, open the crafting grid, put three rubies over two sticks and the pickaxe appears. If it does
not, jump to [Troubleshooting](#troubleshooting): the console says why in plain words.

---

## Ids: the one idea to learn

Every recipe has an **id** of the form `mod:name`, for example `survival:planks_oak` or `ruby:pickaxe`.

- The part before the colon is the name of **your mod** (the folder name). That keeps two mods from fighting over a name.
- The part after it names the recipe, not necessarily the item. One item can have many recipes
  (`survival:sticks_from_planks_oak`, `survival:sticks_from_planks_birch`...), so put what makes this one different
  into the name: `bed_red_from_reed`, `cooked_fish_from_raw_salmon`.
- Use only letters, digits and `_`, in lower case.
- **Pick ids once and never change them.** Other mods remove or change your recipe by its id, and so do modpacks.

Why it matters: with an id anybody (you, a modpack author, a server owner) can later write
`recipes.remove("ruby:pickaxe")` or `recipes.override(...)`, and `/explain ruby:pickaxe` shows who added, changed or
removed it. A recipe **without** an id still works, but the name made for it is only a guess (`yourmod:output_name`, or
`_runtime_:output_name` if it was registered after loading finished), and removing it is awkward.
**Always give recipes an id.**

Two ways to write the same recipe:

```lua
-- With the id as the first argument and a pattern (recommended).
recipes.register("ruby:pickaxe", { type = "shaped", pattern = { "rrr", " s ", " s " }, key = { r = "ruby", s = "stick" }, output = "ruby_pickaxe" })

-- Luanti style: rows of names. Pass id = "..." so it has a stable id too.
recipes.register_craft{ id = "ruby:pickaxe", output = "ruby_pickaxe",
                        recipe = { { "ruby", "ruby", "ruby" }, { "", "stick", "" }, { "", "stick", "" } } }
```

Both produce exactly the same recipe. Pick whichever reads better to you. (Registering the same id twice makes the
second one replace the first.)

---

## Writing a recipe

### Output

```lua
output = "planks_oak 4"                       -- name and amount in one string
output = "planks_oak", count = 4              -- the same, in two fields
output = { item = "planks_oak", count = 4 }   -- the same, as a table
output = "stick"                              -- an amount of 1 is the default
```

### Ingredients

An ingredient can be:

| You write | It means |
|---|---|
| `"log_oak"` | exactly that item |
| `"#planks"` | any item with the tag `planks` (see `tags.md`; `tags.add("planks", "planks_ruby")` makes yours count) |
| `"group:wool"` | any item in the group `wool` (Luanti spelling; works the same as a tag) |
| `""` (or a space in a `pattern`) | an empty cell |

Prefer tags when "any kind of X" is what you mean. A recipe with exact names is tried **before** one with tags, so a
specific recipe wins over a general one.

### Shaped: pattern and key

```lua
recipes.register("mymod:bucket", {
    type = "shaped",
    pattern = { "i i",
                " i " },
    key = { i = "iron_ingot" },
    output = "bucket",
})
```
Each string is a row. Each letter is looked up in `key`. A space is an empty cell. Rows may be different lengths (short
rows are padded with empties). The recipe matches **anywhere** in the grid, so a 2x2 inventory grid and a 3x3 workbench
grid both accept it as long as it fits, and it also matches **mirrored** (set `mirror = false` for recipes that must not).

The Luanti way is the same thing as rows of names: `recipe = { { "iron", "", "iron" }, { "", "iron", "" } }`.

### Shapeless

```lua
recipes.register("mymod:torch", { type = "shapeless", ingredients = { "coal", "stick" }, output = "torch 4" })
```
Order and position do not matter. Using the same item twice means you need two of it (`{ "ice", "ice", "ice" }`).

### Needing a workbench: `station`

```lua
recipes.register("mymod:chest", { ..., station = "workbench" })                  -- one place
recipes.register("mymod:anvil", { ..., station = { "workbench", "smithy" } })    -- any of these
```
A recipe without a station can be made anywhere (including the 2x2 inventory grid). With a station it only matches
when the crafting screen says it is that station. Stations are just names: a screen of yours can pass
`station = "smithy"`, and then the smithy recipes (and the no-station ones) apply.

### Things that stay behind: `replacements`

```lua
recipes.register("mymod:cake", {
    type = "shapeless", ingredients = { "bucket_milk", "sugar", "egg", "wheat" }, output = "cake",
    replacements = { bucket_milk = "bucket" },          -- the bucket is given back
})
```
Luanti's `{ { "bucket_milk", "bucket" } }` is accepted too. The crafting screen hands the replacement to the player.

---

## Every field of a recipe

| Field | Used by | Meaning |
|---|---|---|
| `type` | all | `"shaped"`, `"shapeless"`, `"cooking"`, `"fuel"`, or a type you registered. If left out it is guessed from the other fields. |
| `output` | all but fuel | `"item N"`, or `{ item=, count= }` (`result` is accepted as another spelling). |
| `count` | all but fuel | Amount, when `output` is only a name. |
| `pattern` + `key` | shaped | Rows of letters, and what each letter is. |
| `recipe` | shaped, shapeless, cooking, fuel | Luanti spelling: rows of names (shaped), a list (shapeless), one name (cooking/fuel). |
| `ingredients` | shapeless | List of names. |
| `mirror` | shaped | `true` by default. `false` = only this exact orientation. |
| `station` / `stations` | all | Where it can be made (see above). Missing = anywhere. |
| `replacements` | shaped, shapeless | What is given back, as `{ [used_item] = given_item }`. |
| `input` (or `ingredient`) | cooking, fuel | The one item that is cooked or burnt. |
| `cooktime` (or `time`) | cooking | Seconds in a furnace (default 10). |
| `burntime` (or `time`) | fuel | Seconds it burns (default 10). |
| `id` | `register_craft` only | A stable id (with `recipes.register` the id is the first argument). |
| anything else | all | Kept as written (for example `title`, `notes`, `experience`). Your own machine can read it. |

---

## The kinds of recipe

### Cooking (furnaces and the like)
```lua
recipes.register("mymod:glass_from_sand", { type = "cooking", input = "sand", output = "glass", cooktime = 8 })
```
A furnace asks `recipes.cooking_for("sand")`, which gives `{ output = { item, count }, time, id }`.

### Fuel
```lua
recipes.register("mymod:coal_fuel", { type = "fuel", input = "coal", burntime = 80 })
recipes.register("mymod:log_fuel",  { type = "fuel", input = "#logs", burntime = 15 })   -- tags work here too
```
`recipes.fuel_time("coal")` is `80`; an item that is not a fuel gives `0`.

### Your own kinds
See [Making a new kind of recipe](#making-a-new-kind-of-recipe).

---

## Recipes as data (JSON)

Put recipes in a `.json` file instead of Lua. Good for large sets, for modpacks, and for people who do not write Lua.
Use the **same field names** as in Lua. The file is a map of id to recipe:

```json
{
  "ruby:pickaxe": {
    "type": "shaped",
    "pattern": ["rrr", " s ", " s "],
    "key": { "r": "ruby", "s": "stick" },
    "output": "ruby_pickaxe"
  },
  "ruby:ruby_block": {
    "type": "shaped",
    "pattern": ["rrr", "rrr", "rrr"],
    "key": { "r": "ruby" },
    "output": { "item": "ruby_block", "count": 1 }
  },
  "ruby:ruby_from_block": {
    "type": "shapeless",
    "ingredients": ["ruby_block"],
    "output": "ruby 9"
  },
  "ruby:smelt_ore": { "type": "cooking", "input": "ruby_ore", "output": "ruby", "cooktime": 12 }
}
```

Load it from your `init.lua`:

```lua
recipes.load_file("recipes.json")      -- a file inside your mod's folder
```

Or from a table you built: `recipes.load({ ["ruby:x"] = { ... } })`. (A JSON *list* of recipes also works if each one has an
`"id"` field.) A mistake in a recipe is an error that names the recipe id and what is wrong, so you find it straight away.

---

## Changing and removing recipes (also other mods')

All of these take effect for every crafting screen at once.

```lua
recipes.remove("survival:sign_oak")                 -- hide one recipe by its id
recipes.restore("survival:sign_oak")                -- bring it back
recipes.remove_output("tnt")                        -- hide every recipe that makes tnt
recipes.override("farming:bread", { output = "bread 2" })            -- change fields of one recipe
recipes.override("survival:workbench_from_planks_oak", { station = "workbench", count = 2 })
recipes.override("ruby:pickaxe", { pattern = { "rrr", " s " }, key = { r = "ruby", s = "stick" } })   -- a new shape
```

Details worth knowing:

- **`override` takes fields the way you write a recipe**: `output = "bread 2"`, `count = 2`, `station = "..."`,
  `cooktime` / `burntime`, `pattern` + `key`, `recipe = ...`, `ingredients = ...`. Anything you do not mention stays as it
  was. An explicit `count` wins over a number inside `output = "name N"`.
- **`remove` and `override` by id work from a mod that loads before the game's mods too**: the change is remembered
  and applied when the recipe appears, so load order is not something to worry about.
- **`remove_output(item)` is order-aware on purpose.** It hides the recipes for that item that were registered *before* the
  call (by lower layers, or earlier in your own mod). A recipe your mod registers afterwards stays. So "remove the old
  one and add mine" works in either order and never removes your own.
- Removed recipes are not deleted: `/explain mymod:id` still shows them, marked removed, and by whom.
- Layers: engine < base < game < mods < world. A later layer wins over an earlier one, so a mod can change the game's
  recipes and a world's own overrides can change the mod's. `registry.override` and friends work the same on recipes
  (see `registry.md`).
- You change *recipes* here, not items. To change an item itself (durability, stack size) see `registry.md`.

---

## Cookbook

**Make a vanilla recipe harder (tools cost more).**
```lua
recipes.override("farming:stone_hoe", { pattern = { "ss", " i", " s" }, key = { s = "stone", i = "iron_ingot" } })
```

**Remove a recipe, and give it a replacement of your own.**
```lua
recipes.remove("survival:sign_oak")
recipes.register("mymod:sign_oak", { type = "shaped", pattern = { "ppp", "ppp", " s " }, key = { p = "planks_oak", s = "stick" },
                                      output = "sign_oak 2" })
```

**An alternative way to craft something (both work).** Add a second recipe with a different id.
```lua
recipes.register("mymod:sticks_from_bamboo", { type = "shaped", pattern = { "b", "b" }, key = { b = "bamboo" }, output = "stick 2" })
```

**Make a custom wood work with recipes written with tags.** Do not copy every recipe. Add your planks to the tag:
```lua
tags.add("planks", "planks_ruby")
```
Craft & Ruin's own recipes name each wood exactly (`planks_oak`), so for them add a recipe per wood with your own id.

**Get an ingredient back (not consumed).**
```lua
recipes.register("mymod:book_and_quill", { type = "shapeless", ingredients = { "book", "ink", "feather" }, output = "writable_book",
                                            replacements = { ink = "glass_bottle" } })
```

**Block every way to make something.** `recipes.remove_output("tnt")` in a mod that loads after the one that adds it.

**Change how fast something cooks or how long fuel lasts.**
```lua
recipes.override("mymod:glass_from_sand", { cooktime = 4 })
recipes.override("mymod:coal_fuel", { burntime = 120 })
```

**List everything a mod added** (handy to check your work):
```lua
for _, r in ipairs(recipes.list{ owner = "ruby" }) do print(r.id, r.output and r.output.item) end
```

---

## Finding recipes

```lua
recipes.get("survival:planks_oak")                     -- one recipe (a copy) or nil
recipes.for_output("planks_oak")                       -- every recipe that makes it
recipes.uses_of("log_oak")                             -- every recipe that uses it (tags and groups included)
recipes.list{ type = "shaped", output = "stick", owner = "mymod", station = "workbench", uses = "coal" }   -- all filters optional
```
Every result has its `id`, `type`, `output` (`{ item, count }`) and the other fields. Removed recipes are not listed.
Results are copies: changing them does nothing, use `override`.

---

## For a crafting screen

You do not need survival's screen. Any screen, machine or command can ask:

```lua
-- Which recipe does this grid make?
local r = recipes.match{ w = 3, h = 3, cells = { "log_oak", "", "", "", "", "", "", "", "" }, station = "workbench" }
-- r = { id = "survival:planks_oak", output = { item = "planks_oak", count = 4 }, replacements = { ... } } or nil

-- Or: what must I take out of the grid, and what do I hand the player?
local plan = recipes.craft{ w = 2, h = 2, cells = { ... } }
--   plan.take = cell numbers that lose one item      plan.give = { { item = "...", count = n }, ... }   (output + replacements)
recipes.cooking_for("iron_ore")     --> { output = { item, count }, time, id }  or nil
recipes.fuel_time("coal")           --> seconds (0 = not a fuel)
```
`cells` is a flat list, row by row, `""` for empty. The grid may be any size and the recipe may be smaller than it. Pass
`station = "..."` for the place the player is at (omit it for the plain inventory grid).

---

## Making a new kind of recipe

For a grinder, a brewing stand, an anvil: register a type, then add recipes of that type. The library stores and
validates them; **your machine** decides what to do with them.

```lua
recipes.register_type("grinding", { title = "Grinding" })
recipes.register("mymod:flour", { type = "grinding", input = "wheat", output = "flour 2", time = 5, experience = 0.3 })

-- in your machine's code:
for _, r in ipairs(recipes.list{ type = "grinding" }) do
    if r.input == held_item then start_grinding(r.output.item, r.output.count, r.time) end
end
```
Unknown types are rejected with the list of known ones, which catches typos like `"shapless"`.

---

## Craft & Ruin's own recipes and their ids

Every recipe in the game has an id, so you can remove or change any of them. The namespace is the mod that adds it.

| Id | Makes | Notes |
|---|---|---|
| `survival:planks_<wood>` | 4 planks | from a log; woods: `oak birch spruce jungle` (and any other wood the game has) |
| `survival:workbench_from_planks_<wood>` | workbench | 2x2 planks, fits the inventory grid |
| `survival:sticks_from_planks_<wood>` | 4 sticks | two planks, stacked |
| `survival:slab_<wood or stone>` | 6 slabs | `stone` and `andesite` too |
| `survival:stairs_<wood or stone>` | 4 stairs | the staircase shape |
| `survival:sign_<wood>` | 3 signs | six planks over a stick |
| `doors:door_oak` | 3 doors | 2x3 planks |
| `beds:bed_<colour>` | a bed | wool over planks; `beds:bed_red_from_reed` uses reeds |
| `farming:wooden_hoe`, `farming:stone_hoe`, `farming:scythe`, `farming:bread` | | |
| `snow:snow_block`, `snow:snowball_from_block`, `snow:snow_layers`, `snow:packed_ice`, `snow:blue_ice` | | |
| `creatures:cooked_<food>_from_<raw>` | cooked food | raw food + a stick, e.g. `creatures:cooked_fish_from_raw_salmon` |
| `creatures:shears` | shears | |
| `mirrors:*` | mirrors | from the mirrors library |

To see them all: `for _, r in ipairs(recipes.list()) do print(r.id) end`.

Examples:
```lua
recipes.remove("beds:bed_red_from_reed")                          -- beds only from wool
recipes.override("creatures:cooked_beef_from_raw_beef", { output = "cooked_beef 2" })
recipes.remove_output("shears")                                   -- no shears at all
```

---

## Moving old code over

If your mod still calls `survival.register_craft` (Craft & Ruin's old name), it keeps working: it forwards to
`recipes.register_craft`. To get the benefits of ids:

| Before | After |
|---|---|
| `survival.register_craft({ output = "x", recipe = {...} })` | `recipes.register_craft{ id = "mymod:x", output = "x", recipe = {...} }` (or `survival.register_craft({ id = "mymod:x", ... })`, which is the same) |
| two recipes for the same output | give each its own id: `mymod:x_from_a`, `mymod:x_from_b` |
| recipes made inside `on_update` or after loading | fine; give them an id, otherwise the id is `_runtime_:name` |
| `survival.find_recipe`, `survival.list_recipes` | `recipes.match`, `recipes.list` |
| `furnaces.register_recipe`, `furnaces.register_fuel` | still work (stored in `recipes`); new code: `type = "cooking"` / `"fuel"` |

From **Luanti**: `minetest.register_craft` becomes `recipes.register_craft` with the same table. Shaped `recipe` rows,
`type = "shapeless"`, `"cooking"` (with `cooktime`), `"fuel"` (with `burntime`), `replacements` and `group:name` all work.
`minetest.clear_craft{ output = "x" }` is `recipes.remove_output("x")`. (The compatibility layer, `luanti_compat.md`, maps
these for you when you import a mod.)

From **Minecraft data packs**: `pattern` and `key` are the same, `ingredients` is the same, and the result is `output`
with `item` and `count`. Use `#tag` where a data pack writes a tag.

---

## Troubleshooting

The console prints a line starting with `[Recipes]` for the usual mistakes, naming the recipe id and the mod.

| Symptom | Likely cause and fix |
|---|---|
| Nothing happens when I put the items in | An item name is wrong. After loading the game prints `recipe 'mymod:x' (mod mymod) uses 'sandd', which no mod registered - did you mean sand?`. Fix the name. |
| It works at the workbench, not in the 2x2 grid | The recipe is bigger than 2x2, or has `station = "workbench"`. |
| It works one way round but not mirrored | You set `mirror = false`. |
| `pattern letter 'x' has no entry in key` | A letter in `pattern` is missing from `key` (a space is the only letter that needs no entry). |
| `unknown recipe type 'brewing'` | Call `recipes.register_type("brewing", {...})` before registering recipes of that type. |
| `[Registry] ... registers ids in the 'x' namespace` | The id's namespace is not your mod's name. Use your mod's folder name, or `registry.allow_namespace("x")` if it is on purpose. |
| `remove_output` did not remove my own recipe | It only hides recipes registered before the call. Call it before your own `register`. |
| A second recipe replaced the first | Same id twice. Give each recipe its own id. |
| `recipes.override` seems to do nothing | The id is probably wrong (a typo is silent, because the change may be for a recipe that appears later). `/explain the:id` tells you whether the recipe exists and which changes apply. |
| My general recipe never wins | A recipe with exact names is tried before one with tags. Make the special one exact and the general one a tag. |
| I do not know which mod added a recipe | `/explain survival:planks_oak` (or `registry.explain_text(id)`): who registered it, and every change since. |

Still unclear? `print(#recipes.list{ output = "your_item" })` and print the ids that come back: that is exactly what the game sees.

---

## For authors of crafting screens (porting note)

Replace your own recipe table with these calls: `recipes.match` (or `craft`, which also tells you what stays behind) to ask,
`recipes.list` to show a recipe book. In Craft & Ruin's survival mod `survival.register_craft` forwards to
`recipes.register_craft`, and `survival.find_recipe` / `list_recipes` read from `recipes`. `lualib/furnaces.lua` keeps
its calls (`furnaces.register_recipe`, `register_fuel`) but stores them here, and `lualib/crafts.lua` (the recipe list screens
like JEI show) reads from here too.

## When something is wrong while the mods load

Loading must never freeze or stop half way because of one bad recipe, so:

* A recipe that cannot be read (`recipes.register_craft{...}` / `recipes.register(...)` with a missing output, a broken pattern, a taken id...) is **skipped**: the problem is printed, shown on the **loading screen** (orange lines under the progress bar: a count and the latest few) and the rest of your mod file keeps running. After loading, the same mistakes raise a Lua error as before.
* Recipes that name an item nobody registered are listed once the mods have loaded (first 25 in the log, with "did you mean"; the rest only counted). The check shows its progress ("Checking recipes 40 / 3217") and keeps the window alive.
* Any mod file that runs longer than 60 s (a loop that never ends) is stopped with an error naming the file; the game goes on without the rest of it. The world generator threads, which run the same mod files, have the same limit.
* Your own mods can use the same channel: `engine.report_load_problem("MyMod", "what is wrong")` (log + loading screen), `engine.get_load_problems()` (list of strings), and, from inside a long job, `engine.loading_tick("what I am doing")` to redraw the loading screen. In `lualib` code: `registry.report_problem(source, text)`.

Note: `mods/base/recipes.lua` and `lualib/recipes.lua` are two copies of this module; the one in `mods/base/` is the one `require("recipes")` finds first. Keep them in step (the `lualib` copy also has the "disabled block" check that the `mods/base` copy lacks).


### How the problems look on the loading screen

Problems reported while the mods load (`engine.report_load_problem(source, text)`, or `registry.report_problem`) are shown on the loading screens in a card under the progress bar: an amber header with the count, then the latest rows, each with a coloured chip naming the source (the colour comes from the source name, so one mod always has the same colour) and the message. Long messages are shortened, and "+ N more" points at the log, which has everything. Both the engine's own loading screen (while mods load) and `mods/base/loading.lua` (while the world opens) draw it. A custom `render_loading` can read the list with `engine.get_load_problems()`.
