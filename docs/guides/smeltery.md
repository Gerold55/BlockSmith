# The Smeltery (Forgecraft stage 2)

The smeltery works like the one in Tinkers' Construct, so Minecraft players know it already: you build a hollow box of seared blocks,
put a controller in one wall, feed it lava, and drop ores and ingots inside. They heat up, melt into liquid metal, and mix into alloys on
their own. A drain in the wall and a faucet pour the metal into a casting table or basin.

## Building one

| Block | Made from |
|---|---|
| Grout | clay, sand, gravel in a row (gives 2) |
| Seared Brick | grout, cooked in a furnace |
| Seared Bricks | 2 x 2 seared brick |
| Seared Glass | 4 seared brick in a plus around a glass |
| Seared Tank | 8 seared glass in a ring (holds lava, 4000 mB) |
| Seared Drain | 7 seared brick in an "H" |
| Seared Faucet | 3 seared brick in a "V" (2 on top, 1 below) |
| Smeltery Controller | 8 seared brick in a ring around a blacksmith furnace |
| Casting Table | 7 seared brick, a table shape (top row and two legs) |
| Casting Basin | 7 seared brick in a "U" |
| Ingot Cast | 1 gold ingot + 1 seared brick |

The structure:

1. A **floor** of seared blocks (bricks, glass, tank, drain).
2. **Walls** of seared blocks all round, at least one layer high, **up to 9 wide and 12 high inside**. The corners need no blocks. The top is open.
3. The **controller** sits in one wall with its front facing out. Place it by looking at the wall; the front turns to face you.
4. A **seared tank** with lava in it, touching the walls anywhere (a bucket of lava is 1000 mB; right-click the tank with a lava bucket to fill it, with an empty bucket to take 1000 mB back).
5. Nothing else inside (air, lava and water are fine).

Right-click the controller. If something is wrong, chat lists the first problems with their **coordinates** ("a wall is missing here (12, 64, -3)").
When it is right, the controller lights up and the smeltery is formed. Right-click it again for the screen. If a wall block is broken later the smeltery
falls apart and the contents drop out.

## The screen
Like Tinkers' Construct's: the item slots in a column at the left (a heat bar beside each), the liquid tank in the middle with the liquids stacked and a scale on its edge, the
fuel tank with its flames at the right, and your inventory underneath. Click an item in your inventory to put it in (right-click: one); click a smeltery slot to take its item out;
click a liquid in the tank to choose what the faucet pours (it also moves to the bottom of the tank, so clicking swaps the order). The two bucket slots are drawn but do nothing yet.

## Melting

* The screen has one slot per block of inside space (a 3 x 3 x 3 smeltery has 27). Click a meltable item in your inventory (whole stack; right-click for one).
* Every slot heats up by itself while the tank has fuel; a bar under each item shows how close it is to melting. Each metal has its own melting point (tin 500, gold 600, copper 700,
  iron 800 ... riftsteel 1000 degrees); lava heats to 1000.
* Amounts are in mB: an ingot is 144, a block 1296, an ore gives **two** ingots. Metal blocks, ingots and ores all melt.
* The tank holds 576 mB (4 ingots) per inside block. When it is full, melting waits.
* Fuel is only burned while something is melting. Without fuel the slots slowly cool.

## Alloys

Alloys form by themselves whenever the right liquids are in the tank together, in portions:

| Alloy | Mix |
|---|---|
| Bronze | 3 copper + 1 tin -> 4 bronze |
| Steel | 2 iron + 1 obsidian -> 2 steel |
| Riftsteel | 2 steel + 1 rift crystal -> 2 riftsteel |

Melt obsidian (a block gives 2 ingots' worth) and rift crystals like any other item. Bronze, steel and riftsteel ingots can be melted again.

## Casting

1. Put a **drain** in a wall (it counts as wall) and a **faucet** against it on the outside.
2. Put a **casting table** under the faucet. Right-click the table holding an **Ingot Cast** to put the cast on it (right-click again to take it back).
   A **basin** under the faucet needs no cast and makes a **block** (1296 mB).
3. Click a liquid in the screen to choose what the faucet pours. Right-click the faucet: it pours until the cast is full (144 mB), then stops. Right-click again to stop early.
4. Wait a few seconds for it to cool (chat says "Still cooling..." if you are early), then right-click the table to take the ingot.

## Tin ore

`ore_tin` now generates underground (y 2 to 60) next to copper. It melts into 2 ingots' worth of tin, and cooks in an ordinary furnace to one ingot.

## For modders

Everything is plain tables on `forgecraft.smeltery` (`S`):

```lua
S.add_fluid{ name = "ruby", title = "Molten Ruby", color = { 220, 40, 80 }, ingot = "ruby_ingot", block = "ruby_block" }
S.add_melting("ruby_ingot", "ruby", 144, 800)          -- item, liquid, mB, melting point
S.add_melting("ore_ruby", "ruby", 288, 800)
S.add_alloy("rubybronze", { ruby = 1, bronze = 3 }, 4)  -- parts in -> parts out
S.add_fuel("blaze", 1300, 8)                            -- a liquid a seared tank can burn: temperature, mB per second
S.add_cast("mymod:gear_cast", { amount = 288, time = 6, product = function(fluid) return fluid .. "_gear" end })
S.add_wall_block("mymod:seared_pane")                   -- another block that counts as a smeltery wall
```

* `S.check_structure(get, cx, cy, cz, fx, fz)` is plain Lua: give it a function that returns the block name at a position.
* `S.new / insert / take / step / heating / fill / drain / amount / total / pick_fluid / encode / decode` are the smeltery rules without any world;
  `tests/smeltery_test.lua` shows them in use. The state of a smeltery is one string kept in the controller's block data.
* Order of events: **melt** (slot reaches its point and the tank has room) -> **alloys** are checked after every change.
* Casts: `S.casts[cast_item]`; the basin is the cast `forgecraft:basin`.

## What is not done yet

Part builder, tool station, casts for tool parts and the modifiers come in stages 3 to 5. Iron-and-up tools are still made at the anvil for now (weaker). Not done: more than one
seared tank looked after separately in the screen, liquid pipes, a second faucet position, fuel other than lava, an animated flowing liquid in the tank.

## Checked
* `tests/smeltery_test.lua` (plain Lua): structure rules and error coordinates, melting, alloys, saving, casting amounts.
* A real Linux client (Xvfb, software GL, `tests/probes/smeltery`): a 3x3x3 smeltery with a lava tank, drain, faucet and table was built; right-clicking the controller formed it
  (it became the lit controller), 27 slots; iron ore, copper and tin ingots melted into liquid, bronze mixed itself, fuel was burned (4000 -> 3688 mB in 45 s); the screen drew with slots,
  heat bars, liquids, fuel and heat; the faucet poured tin into the table, which changed to its tin-filled model.
* Not checked: real mouse clicks in the screen (insert/take/choose liquid were written but only the drawing was seen), real buckets on the tank, placing the controller by hand
  (its facing came from a probe), a full ingot coming out of the table, a basin, breaking walls so it collapses, saving and reloading a world, a dedicated server or joined game,
  Windows, OpenBSD.

## Molten metal inside the box

The smeltery shows what it holds. Inside the box, empty cells fill from the floor with glowing liquid blocks
(`forgecraft:liquid_<fluid>_1..4`, quarter-block heights). One layer holds `width x depth x 576` mB, and each
layer is drawn with the metal that sits on top of it. You see it through Seared Glass, from above (the box is open
at the top) and through the controller window. The blocks are decoration: not solid, not selectable, never drop
anything, and the structure check treats them as air. They vanish when the smeltery collapses, the controller is
broken or the liquid is drained. Mods adding a fluid with `S.add_fluid` get their liquid blocks automatically
(texture `molten_<name>.png`).

## The pour

While a faucet pours, you see it. The faucet swaps to `forgecraft:seared_faucet_<fluid>` (a thin column of the
molten metal falling from its spout) and a basin underneath swaps to `forgecraft:basin_<fluid>_pour` (the stream
continues into the basin, whose liquid rises as it fills). A casting table is directly under the faucet, so the
stream ends on its surface. When the pour stops (the cast is full, the smeltery runs dry, or you click the faucet
again) both go back to their normal look. The extra blocks are hidden from creative and drop the normal block.
`S.pour_into(x, y, z, fluid, amount, stream)` takes a new last argument `stream` for mods that pour their own way.

### Faucet shape and direction

The faucet is built from the model you supplied (`forgecraft/faucet.geo.json`): a base 8 x 2 x 8 with a 2 x 2 rail along each
side, which makes a low open channel. It runs from the seared drain to the middle of its block, where it is open. While it
pours, the molten metal runs along the channel and falls from the open end onto the cast below. It turns when placed
(`rotation = "facing"`): stand facing the smeltery wall, place it against the drain, and the open end points back toward you.
Put the casting table or basin under the faucet block. Faucets placed before this change point north; break and place them again.

## Dropping items in (like Tinkers' Construct)
Items thrown (dropped) into the open top of a working smeltery fall in and are melted like items you put in through the screen. Only things that melt are taken; the rest stays on the floor of the smeltery. Checked in a real run: a dropped iron ingot was absorbed and started heating.

## How a smeltery is saved (limits)
Block data holds 256 bytes per value, 64 slots per list, 24 values and 6 lists. A smeltery's state is therefore packed (runs of empty slots as `~N`), split into `state1`, `state2` ... and its items are mirrored in lists `items`, `items2` ... A smeltery has room for 384 stacks at most; bigger ones keep working but the extra slots are not saved.
