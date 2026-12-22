# Blacksmith (stage 1)

`games/craft_and_ruin/mods/blacksmith` gives Craft & Ruin what it was missing: **smelting, a furnace, an anvil, and the basic tools**.
Before this mod the game had ores but no ingots, no furnace and no pickaxe, axe, shovel or sword at all (stone and ore blocks ask for a
pickaxe). The mod needs only `core_blocks` and `survival`; `farming`, `inventory` and `creatures` are optional.

## What a player does

```
ore --(furnace + fuel)--> ingot --(anvil, with sticks)--> iron / golden / diamond tools
planks / cobble --(workbench)--> wooden / stone tools
```

| Step | How |
|---|---|
| Furnace | 8 cobble in a ring at a workbench. Right-click it holding an ore (it goes in) or coal / planks / sticks (fuel). With an empty hand, right-click to take the finished items. If a container screen is installed, any other click opens it. |
| Ingots | `ore_iron` -> Iron Ingot, `ore_gold` -> Gold Ingot, `ore_copper` -> Copper Ingot (10 s each). Coal burns 80 s, planks 15 s, sticks 5 s. Coal and diamond ore now drop **coal** and **diamond**. |
| Anvil | 6 iron ingots (3 across the top, 1 in the middle, 3 across the bottom) at a workbench. Right-click it for the **Forging** screen: a 3x3 grid like the workbench. |
| Wooden and stone tools | At a workbench or the anvil. |
| Iron, golden, diamond tools and hoes | **Only at the anvil** (recipes carry `station = "anvil"`). |

Tool numbers (the tools API's): wooden level 0 / speed 2 / 59 uses, stone 1 / 4 / 131, iron 2 / 6 / 250, golden 0 / 12 / 32, diamond 3 / 8 / 1561.
Pickaxe, axe, shovel, sword in every material; iron, golden and diamond also get a hoe (the farming mod's wooden and stone hoes stay as they are).
Shapes: pickaxe `MMM/ S /` ` S `, axe `MM/MS/ S`, shovel `M/S/S`, sword `M/M/S`, hoe `MM/ S/ S`.

## For modders

```lua
-- another material, with all its tools, recipes and the anvil requirement:
blacksmith.add_material{ name = "ruby", title = "Ruby", item = "ruby", level = 3, speed = 9, durability = 2000, damage = 3,
                         anvil = true, hoes = true }          -- pictures: ruby_pickaxe.png, ruby_axe.png, ... ruby_hoe.png
```

`anvil = true` puts `station = "anvil"` on every recipe; `item` may be a tag (`"#planks"`). Pictures are 16x16; `tools/make_textures.py`
draws the ones this mod ships (change `MATERIALS` and run it).

Your own anvil-style station: `survival.register_workbench("mymod:forge", "anvil")` makes right-clicking that block open the anvil screen
(screens live in `survival/inventory.lua`; `"workbench"` and `"anvil"` exist). Recipes with `station = "anvil"` then work there and nowhere else.
`survival.register_workbench(block)` with no screen is the old behaviour.

Furnace data is the engine's: `furnaces.register_recipe{ input, output, time }`, `furnaces.register_fuel(item, seconds)`.

## Checked
- `tests/blacksmith_test.lua` (plain Lua): 5 tiers, 20 tools, every recipe's station, furnace/anvil, smelting and fuel tables, `add_material`, every picture exists.
- Real Linux client: the mod loads, every item and block exists, the crafting grid gives an iron pickaxe **only at the anvil**, wooden/stone tools and
  the anvil/furnace at the workbench, a stone pickaxe can harvest iron ore and a wooden one cannot, an iron pickaxe can harvest diamond ore, two iron
  ore smelt to two ingots in a furnace and the furnace turns lit, the blocks draw correctly, coal and diamond ore drop the items.
- Not checked: clicking things by hand (right-click feeding, taking output, the Forging screen with a real mouse), tool wear in play, a dedicated
  server or joined game, Windows, OpenBSD. Placing a furnace by hand sets up its slots (the containers library does that); the test placed one with
  code and set the slots up itself.

## Next stages
2. **Repair and combine** at the anvil (two damaged tools, or a tool plus its material, made whole again).
3. **Strengthening**: forge upgrades that raise a tool's tier numbers or give modifier slots.
4. **Enchanting** through the engine's enchantment API (`enchantments.register/apply`), with item data and effects (#128).

## Update: anvil-made iron and better is weaker (forgecraft)
Iron, golden and diamond tools made at the anvil now have 75 % of their old uses and 85 % of their speed (same harvest level), so they are the "no smeltery" version.
The same metals made through forgecraft's parts-based tools (docs/guides/forgecraft.md) are not weakened. The numbers are `blacksmith.unforged_durability` / `blacksmith.unforged_speed`;
a material opts in with `unforged = true` in `blacksmith.add_material`. Wood and stone are unchanged.
