# Items (food, armour, tooltips)

An item used to be a block with no shape, and its food value, armour slot and tooltip lived in three separate calls of the
survival mod. Now **one table says it all**, and it sits in the registry (kind `"item"`) like everything else: another mod can change
or remove it, and `registry.explain` tells who did what.

Tests: `lua tests/items_test.lua`. Library: `lualib/items.lua` (loaded by the base mod as `items`).

```lua
items.register("mymod:apple_pie", {
    description = "Apple Pie",
    texture = "apple_pie.png",                       -- makes the item. No texture: the item already exists (use items.set)
    food = { hunger = 8, saturation = 4.8 },         -- right click to eat; hunger 2 = one drumstick
    tooltip = { "Still warm.", { text = "Grandma's recipe", color = { 1, 0.8, 0.3 } } },
    rarity = "uncommon",                             -- common | uncommon | rare | epic (the colour of the name)
})
items.register("mymod:ruby_helmet", { texture = "ruby_helmet.png", equip = { slot = "head", armor = 3 } })
-- slot: head | chest | legs | feet | glove_left | glove_right | backpack | pet, or a list = fits any of them

items.set("bread", { tooltip = { "Baked fresh." } })   -- data for an item that already exists (yours or another mod's)
items.get(id)  items.has(id)  items.list()  items.food(id)  items.equip(id)
items.disable(id)  items.enable(id)
registry.override("item", "mymod:apple_pie", { food = { hunger = 10 } })   -- another mod changes it
```

Mistakes name the mod and the field ("equip.slot: 'hed' is not a slot - try head, chest, legs, feet ...").

## Where the data goes

Eating and armour need a game that does something with them. In **Craft & Ruin** the survival mod does: it reads the registry after
all mods are loaded and again whenever an item changes. In a game without it the data waits in the registry and mods can read it
with `items.get`.

Limit: `survival.register_food(item, nil)` clears food, but survival has no way to un-register equipment or tooltips, so
disabling an item's `equip` or `tooltip` takes effect after the next world load.

## Disabled blocks and items

`registry.disable("block", "mymod:ruby")` (or `items.disable`) now also makes the thing vanish from **recipes** (any recipe using
it as an ingredient or result is not offered) and from **loot tables** (entries naming it are skipped, `loot.describe` leaves them out).

## Who changed what

`registry.changes_by("mymod")` returns `{ added = {{kind,id}}, changed = {{kind,id,fields,action}}, disabled = {{kind,id}} }`.
The Mods screen shows it behind the **What changed?** button of each mod, and shows a mod's dependency problems
(`mods.problems(name)` in Lua) in the warning colour.

Limits: "What changed?" only lists what the registry knows (mods that only use older calls show "nothing"); it fills in once a
game has loaded its mods, so on the title screen it shows what the base mods registered at start-up.

## Item cooldowns (hotbar)

An item that was just used can be put on cooldown: it cannot be used or placed until it is ready, and its hotbar slot shows a grey sweep running down. The cooldown belongs to the item name, so every stack of it cools together (like Minecraft's ender pearls).

```lua
hotbar.set_cooldown("magic:wand", 3.0)      -- seconds; 0 ends it
local left, total = hotbar.get_cooldown("magic:wand")   -- 0, 0 when ready
hotbar.clear_cooldown("magic:wand")         -- one item; clear_cooldown() with no argument clears all
-- or let the engine do it: starts after a use that returned true
engine.register_item_use("magic:wand", function(pointed) fire() return true end, { cooldown = 3 })
```
The engine blocks right-click use and placing while cooling. Attacks with the item are not blocked by the engine: check `hotbar.get_cooldown(name)` in your own damage code. (Engine side: `source/ItemCooldowns.h`.)

## Full screen

F11 toggles full screen on any screen (title, game, menus) and back to the old window size and position (`source/Fullscreen.h`).
