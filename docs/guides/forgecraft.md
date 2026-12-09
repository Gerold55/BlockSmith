# Forgecraft (stage 1): parts-based tools

`games/craft_and_ruin/mods/forgecraft` is our own take on a Tinkers'-style system. It is written from scratch: the numbers, names, code and pictures are ours.
The plan has five stages; **this is stage 1: materials, parts and tool stats.** The smeltery (stage 2), the part builder and tool station (3),
modifiers and traits (4) and moving the old iron tools over (5) come next. Right now a forged tool can only be had with the `/forge` command
(operators), because the things that make parts do not exist yet.

## The idea

A tool is three parts: a **head** (pickaxe head, axe head, shovel head, sword blade), a **handle** and a **binding**. Each part is made of a **material**.
A material says what it is like in each role:

| Role | Numbers | What it does |
|---|---|---|
| head | `durability, speed, attack, level` | the tool's uses, mining speed, damage and harvest level |
| handle | `modifier, durability` | multiplies speed and durability; adds uses |
| binding | `durability` | adds uses |

```
durability = (head.durability + handle.durability + binding.durability) * handle.modifier     (at least 1)
speed      = head.speed * handle.modifier
attack     = head.attack          level = head.level
```

Worked example: an iron head (250 uses), wood handle (+25) and wood binding (+5) is 280 uses at speed 6; swap the handle for stone
(modifier 0.5, -50 uses) and the same head is (250-50+10) * 0.5 = 105 uses at speed 3.

## The materials that ship

| Material | Tier | Head (uses / speed / attack / level) | Handle (modifier / uses) | Binding (uses) |
|---|---|---|---|---|
| wood | basic | 35 / 2 / 0 / 0 | 1.0 / +25 | +5 |
| stone | basic | 120 / 4 / 1 / 1 | 0.5 / -50 | +10 |
| bone | basic | 190 / 2.5 / 1 / 1 | 1.05 / +50 | +20 |
| copper | smeltery | 180 / 5 / 1 / 1 | 1.05 / +30 | +30 |
| iron | smeltery | 250 / 6 / 2 / 2 | 0.85 / +60 | +60 |
| bronze | smeltery | 400 / 6.5 / 2.5 / 2 | 1.1 / +80 | +80 |
| gold | smeltery | 60 / 12 / 0 / 0 | 0.6 / +25 | +20 |
| steel | smeltery | 700 / 8 / 3.5 / 3 | 1.15 / +150 | +150 |
| diamond | smeltery | 1500 / 8 / 3 / 3 | 1.1 / +100 | +100 |
| riftsteel | smeltery | 1100 / 9 / 4 / 4 | 1.2 / +120 | +120 |

"basic" materials are made by hand from the item (planks, cobble, bone); "smeltery" ones are melted and cast (stage 2). Bronze, steel and riftsteel
are alloys: their metal does not exist as an item yet, only the smeltery will make it. These are first numbers to play-test and tune.

## What the player sees

* A forged tool is called "Forged Iron Pickaxe" etc. and looks like its **head** material (the handle is only in the stats and the tooltip).
* The tooltip lists the head, handle, binding and harvest level, and the durability and speed are the real ones for that tool.
* Anvil-made iron, golden and diamond tools (blacksmith stage 1) are now **weaker than forged ones**: 75 % of the uses and 85 % of the speed, same level.
  Wood and stone tools are unchanged. Set `blacksmith.unforged_durability` / `blacksmith.unforged_speed` to change it.

## For modders

```lua
-- a new material (all three roles are optional; a part can only be made of a material that has the role)
forgecraft.add_material{ name = "ruby", title = "Ruby", color = { 220, 40, 80 }, source = "ruby", tier = "smeltery",
    head = { durability = 800, speed = 7, attack = 3, level = 3 }, handle = { modifier = 1.1, durability = 60 }, binding = { durability = 60 } }
forgecraft.add_tool_type("hammer", { head = "hammer_head", cost = { head = 3, handle = 1, binding = 1 } })

forgecraft.stats("pickaxe", { head = "iron", handle = "stone", binding = "wood" })   -- numbers only: durability, speed, attack, level
forgecraft.make_tool("pickaxe", { head = "iron", handle = "wood", binding = "bronze" })  -- the item text "forgecraft:pickaxe_iron|..."
forgecraft.give("pickaxe", parts)           -- into the player's hotbar
forgecraft.describe(item_text)              -- what a tool is made of
```
A pictures for the new material's tools: `forgecraft_<type>_<material>.png`. `tools/make_textures.py` draws the shipped ones
(it reuses the blacksmith mod's tool shapes and colours the head). `/forge <type> <head> [handle] [binding]` (operators) hands out a tool.

## How it works inside (for the curious)

* There is one engine tool tier per head material, carrying the head's own numbers, and one tool item per type and head material.
* What the handle and binding change is kept **in the stack** as two percentages (speed, durability) plus the three material names, using the tools API's
  item data. The percentages are two enchantments, `forge_speed` and `forge_durability`, new in this stage with a `hidden = true` flag: they work but never
  show in tooltips or `enchantments.describe`, and nothing can roll or apply them (`applies_to` is false).
  So the dig code, wear bars, saving, dropping and multiplayer need nothing new.
* `enchantments.register` takes `hidden = true` now (ToolsLua.h, engine) and the survival tooltip skips hidden ones (also for the rarity colour).

## Checked
* `tests/forgecraft_test.lua` (plain Lua): the formulas worked by hand, refusals, the per-role rules, the tiers, the hidden enchantments, the item text, `describe`.
  `tests/blacksmith_test.lua` also checks the anvil-made weakening.
* Real Linux client (a build with the engine change): `forgecraft.give` puts tools in the hotbar with the right data; durability left, dig time and damage are right for
  iron/stone/wood, iron/wood/bronze and a riftsteel sword; the tooltip shows the parts; the hidden enchantments are not listed; the pictures draw in the hotbar with wear bars;
  an anvil-made iron pickaxe has 188 uses against the forged 355.
* Not checked: dropping and picking up a forged tool, saving and reloading, a dedicated server or joined game, Windows, OpenBSD, the `/forge` command typed in chat
  (the same function was called by the test), and breaking blocks by hand with these tools (dig times and harvest checks were read from the API).

## What is not here yet
Part items and their recipes, casts for tool parts, the part builder and tool station, modifiers and traits (the `traits` field in a material is stored, not used),
hoes, repair. Those are stages 3-5. The smeltery (stage 2) is described in `docs/guides/smeltery.md`.

## Stage 3: parts, the part builder, casting parts, the tool station

**Parts.** There are 60 part items, `forgecraft:part_<kind>_<material>`: kinds are `pickaxe_head`, `axe_head`, `shovel_head`, `sword_blade`, `handle`, `binding`; a material
that has a head/handle/binding stat can make that part. A pickaxe/axe head and a sword blade cost 2 items of the material (a shovel head, handle and binding cost 1).

**Part builder** (2 planks over 2 logs). Click a part on the left, click a material in your inventory, click the part on the right. Only materials with no liquid are built by hand:
wood (planks), stone (cobblestone), bone (bone), diamond (diamond). Nothing leaves your inventory until you click the finished part.

**Metal parts are cast** in the smeltery (see `smeltery.md`): copper, iron, gold, bronze, steel and riftsteel. Each part has a **cast** (`forgecraft:cast_<kind>`): craft one from a wooden
part of that kind and a gold ingot (the part is used up). Put the cast on a casting table, pour the metal under the faucet: a head takes 288 mB (2 ingots), the others 144 mB.
Right-click the table when it has cooled and the part comes out.

**Tool station** (2 x 3 planks and 4 logs, in a table shape). Choose a tool, click a head, a handle and a binding in your inventory (a head of another tool switches the tool for you),
read the durability, speed, attack and harvest level the formula gives, click the tool to build it. The three parts are taken when you click the finished tool.
The tool is exactly what `forgecraft.make_tool` makes, so `/forge` and the station agree.

### For modders
```lua
forgecraft.add_material{ ... }            -- as before; then
forgecraft.parts.refresh()                 -- rebuilds the kinds and the by-hand material list (call before parts.lua loads, or register the new part items yourself)
forgecraft.parts.part_name("handle", "iron")      -> "forgecraft:part_handle_iron"
forgecraft.parts.parse(item)                       -> kind, material  (nil if it is not a part)
forgecraft.parts.build("pickaxe_head", "cobble", 5) -> part item, cost   (what the part builder would do)
forgecraft.parts.assemble("pickaxe", head, handle, binding) -> { tool_type, parts, stats } or nil, why
forgecraft.parts.build_part(kind, item) / craft_tool(type, head, handle, binding)    -- the same, taking from and giving to the player
```
Pictures: `tools/make_part_textures.py` draws every `part_*`, `cast_*` and the two station blocks. Rules are plain Lua in `parts_core.lua`, tested by `tests/forgecraft_parts_test.lua`.
The two screens share `forge_ui.lua` (a Tinkers'-style panel, slots, buttons and your inventory) which any mod can use for its own station.

### Checked (stage 3)
* Plain Lua (`tests/forgecraft_parts_test.lua`): kinds and costs, what the builder takes and refuses, casting products, tool assembly refusals, 60 part items.
* Real Linux client (`tests/probes/forgecraft_parts`): the blocks and items registered; the builder made a stone pickaxe head, a wooden handle and a bone binding and took the right
  amount (9 cobble -> 7); an iron ingot was refused; the station built an iron pickaxe from an iron head, bronze handle and bone binding (385 uses, level 2, the part data on the stack,
  `describe` agrees); a pickaxe head on an axe was refused; a casting table with a head cast poured 288 mB iron and gave back an iron pickaxe head; one with the ingot cast poured
  144 mB gold and gave a gold ingot (the first time a finished ingot was seen, which stage 2 had not checked); both screens drew.
* Not checked: mouse clicks in either screen (the building functions were called directly), crafting the casts and the two station blocks in the real crafting grid, a dedicated server,
  saving, Windows, OpenBSD.

### Still to come
Modifiers and traits (stage 4; the `traits` field is stored, not used), moving the anvil's iron and better tools onto the smeltery (stage 5), repair, hoes.
