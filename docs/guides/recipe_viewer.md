# Recipe viewer (JEI for BlockSmith)

`mods/recipe_viewer` is a **separate mod** (not part of Craft & Ruin; it works with any game). It looks and works like Minecraft's JEI: an item list on the right, and the recipes of the chosen item in a grey crafting-style window with a tab per kind of recipe.

Turn it on in **Mods** (or add `recipe_viewer = true` to `mods/game_mods_<game>.txt`). Open it with **K** (recipes of the item in your hand), **U** (what it is used for), or `/recipes [item]`, `/uses [item]`. Keys can be changed in Settings > Controls.

## Using it
- Item list (right): arrows change the page, the box at the bottom searches. Words must all match the name or description; `@mymod` shows one mod's items, `#tag` the members of a tag. The `o`/`*` button next to the search shows only items that have recipes or uses.
- **Favourites**: the bookmark button beside the item's name favourites the item; the one in the corner of a recipe favourites that recipe (JEI style). They collect in the column on the left (recipes carry a small bookmark); click one to jump to it, shift click to remove. Up to 30, kept between games in your own settings (`rv_favs1..10`). API: `recipe_viewer.favorites()`, `favorite_item(name)`, `favorite_recipe(recipe)`, `is_favorite(name)`, `show_recipe(entry)`.
- **Left click** an item: how it is made. **Right click**: what it is used for. **Shift click**: bookmark it (the column on the left; shift click again to remove).
- The window: tabs along the top are the kinds of recipe (crafting, smelting, anything a mod added); the two bars switch the kind and the page; two recipes per page. Crafting recipes are always drawn in a 3x3 grid (a smaller recipe sits in its top-left corner, a shapeless one fills in reading order); other kinds use their own size, and `register_category` can set `grid = { w, h }` as the least size. An ingredient that is a tag (`#logs`) cycles through its items; point at it for the name. Click any ingredient or result to go on from there; **<** **>** top left go back and forward.
- **+**: moves the recipe's ingredients into the crafting grid (the workbench screen when the recipe is 3x3). It is **red** when you do not have everything; point at it to see what is missing.

## For mod authors
```lua
recipe_viewer.show("iron_ingot", "recipes")            -- or "uses"; opens the screen
recipe_viewer.register_category("brewing", {            -- a recipe type you made with recipes.register_type / crafts.add
    icon = "bottle",                                    -- the tab's picture (default: the recipe's result)
    transfer = true,                                    -- show the + button for this type
    draw = function(f, recipe, x, y, w) end,            -- your own picture of a recipe (ui_kit frame, in units); default is grid -> result
})
recipe_viewer.hide_item("debug_block"); recipe_viewer.add_filter(function(name) return true end)
recipe_viewer.set_transfer(function(recipe) return true end)   -- what + does (return false, "why")
recipe_viewer.set_inventory(function(ingredient) return n end) -- how many you hold (for the red +)
recipe_viewer.bookmarks(), recipe_viewer.refresh()
```
Recipes come from `lualib/crafts.lua`, so anything registered with the recipes module, or added with `crafts.add` / `crafts.add_source`, shows up. The list of items is the creative inventory's.

**The + button and Craft & Ruin:** it needs `survival.inventory.fill_grid(cells, w, h)`. That is a small function to paste into the survival inventory (`fill_grid_hunk.lua` in the delivery); without it, + says "This game has no crafting screen to fill". Another game sets its own with `recipe_viewer.set_transfer`.

## Pictures and licence
The small icons (arrows, plus, wrench, shuffle, fire, bookmark...) are JEI's own, from the Just Enough Items repository, which is MIT licensed (Copyright (c) 2014-2015 mezz). They are in `mods/recipe_viewer/textures/rv_*.png`; the licence text that must travel with them is `textures/LICENSE-JEI-icons.txt` (keep it with the pictures). `rv_plus_red.png` is a recoloured copy of the plus. A modder can use them too: `engine.find_texture("rv_plus.png")`. In `register_category` you can give `image = "fire"` (one of arrow_left, arrow_right, plus, plus_red, shuffle, wrench, wrench_red, fire, bookmark, info) instead of an `icon`.

## What was checked
`tests/viewer_test.lua` (23 checks: search, `@mod`, `#tag`, uses through tags, categories, filters, refresh). In the real game (software GL): the screen in the layout of the reference picture, recipes and uses, page and tab switching, and + moving 7 planks into the workbench grid (and reporting the missing eighth). Not checked: real clicks on the list (the probe opened items by code), the search field typed by hand, bookmarks, the K and U keys, very wide or very small windows, controllers.
