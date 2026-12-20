# Copperflow machines: clocks, gauges and the machine hall

Copperflow's wire and logic parts are the *redstone* side; this guide covers the parts that make machines run **by themselves**
and the **machine hall** that shows six working designs. Everything here is built with the public part API
(`copperflow.register_kind`) and the `capabilities` library, so you can read it as an example and change it.

## Try it first

| Command | What it does |
|---|---|
| `/copperflow_hall` | Builds six machines east of you, each with a sign. Press the button at bay 4, right-click the clocks. |
| `/copperflow_check` | Builds the hall, runs it for 35 seconds and prints PASS / FAIL for every machine in the chat. If something does not work on your computer, this tells you which part. |
| `/copperflow_demo` | The older demo (wire, wireless, automatic door, pipes, belts, bridge, elevator, quarry). |

## The new parts

| Part | Names | What it does |
|---|---|---|
| **Pulse Clock** | `copperflow:clock_<n>_off/on`, n = 1, 2, 4, 10, 20 | On for n redstone ticks, off for n ticks, forever (a redstone clock in one block). A signal into it holds it off. Right-click: next period. |
| **Toggler** | `copperflow:toggler_off/on` | A T flip-flop (a lever you press with a signal): every time its input goes from off to on it flips. Has a front like a relay (arrow on top): input from the back and sides, output only out of the front. Placing it next to a live signal does not flip it. |
| **Fill Gauge** | `copperflow:gauge_0` .. `gauge_15` | The comparator. Reads the container its front touches (chest, furnace, funnel, dropper, any `capabilities` "item" handler) and gives 0 for empty up to 15 for completely full, 1 as soon as anything is in there. Right-click turns it. |

Recipes: clock = `T Rl T` over `Cb Cu Cb` (T = copper torch, Rl = relay), toggler = `T Cb` over `Cu Cb`, gauge = `Cu Co Cu` over `Cb Chest Cb`. `/copperflow` gives them.

A dropper or dispenser fires **once when its signal arrives**, like in Minecraft. Stock it first, then switch it on; or drive it with a clock.

## Furnaces and hoppers (funnels)

Furnaces now offer different slots to different faces, like Minecraft's hopper rules (`lualib/furnaces.lua`, `furnaces.provide_items`):
the **top** reaches the input slot, the **sides** the fuel slot, the **bottom** only the finished items. So a funnel above feeds ore,
a side funnel feeds coal and a funnel underneath takes the result without stealing the coal. Change it with
`capabilities.override("furnaces:<furnace name>", ...)`.

## Belts

The conveyor belt is 4 pixels high and now *collides* like that (`collision_box`): dropped items and players stand on its top. It carries
dropped items and blocks, mobs and the player. A signal stops it. A belt ending above a funnel drops its load into the funnel. v62: the tread runs, a held belt stands still, items ride one steady line (see copperflow_belts.md).

## The machine hall

`copperflow.demo.build(x0, y0, z0)` builds it and returns the list of machines `{ name, what, check }`; `copperflow.demo.run_check(x0, y0, z0, say)` runs the self-test.

1. **Item conveyor** - clock > dropper (fed by a funnel from a chest) > belt > funnel > chest.
2. **Auto smelter** - ore chest > funnel > furnace, coal chest > side funnel > furnace, furnace > funnel > result chest.
3. **Fill meter** - a chest fills slowly; a gauge reads it and lights lamps.
4. **Toggle lamp** - button > dust > toggler > dust > lamp. Press once: on. Press again: off.
5. **Breathing bridge** - clock > drawbridge: the bridge grows and shrinks by itself.
6. **Dispenser clock** - a funnel feeds a dispenser, a clock makes it place blocks.

## Adding a part of your own

`automation.lua` is the template: `C.register_kind(name, { match, out, on_change, on_tick, on_use })`, state in the block name, `W.schedule`
for time, `ctx.input(x, y, z, skip)` for the power received (skip a side so the part's own output cannot come back), `capabilities.get(pos, "item", side)`
for containers. Tests: `tests/automation_test.lua` (fake world, 30 checks).
