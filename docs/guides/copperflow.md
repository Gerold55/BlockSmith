# Copperflow: Craft & Ruin's power mod

**CopperFlow is the Lost Network of the Ruins.** Signals travel through copper veins, relay towers, crystals and ancient machinery.
Where Minecraft's redstone is about circuits, Copperflow is about communication, restoring forgotten infrastructure and wireless
technology. It does the jobs redstone does (wire, switches, lamps, delays, logic, actuators) and adds its own: wireless channels, a hand
controller, sensors that hear and see, a latch you step on, a wire you string across a gap.

It lives in `games/craft_and_ruin/mods/copperflow`, written only with the public modding API. `/copperflow` gives you a stack of every
part; `/copperflow_demo` builds a working machine next to you (wire and lamps, a wireless lamp, an automatic door, and behind them item pipes with a sorter, a funnel line, a dropper, a dispenser, a belt, a drawbridge, an elevator and a quarry; the machines are powered by charged blocks, swap one for a switch to control it). The block lineup follows the design sheet
*"CopperFlow System - Full Block Lineup for Craft & Ruin"*; this guide says which parts exist now (**Stage 1**) and which come later.

## How the wire looks and moves

Dust and conduit are drawn like redstone: a dot in the middle and **one arm towards every neighbour they join** (another piece of wire,
a switch, a torch, a plate, a transmitter ...). Place or break a neighbour and the picture changes at once; nothing is stored. The colour
shows the power: dull copper at 0, brighter green up to 15. A piece of wire gives power in the directions it joins; a lone piece gives to
all four sides; wire climbs a one-block step unless a solid block sits above the lower piece. Power also passes **through solid blocks**
(a switch touching stone powers the stone, and anything touching the stone feels it; wire does not hop wire-to-wire through a block).
One redstone tick = 2 game ticks (20 a second); Copperflow keeps that clock so Java designs keep their timing.

**Steps.** Wire climbs and descends a one-block step and the arms follow it: the engine joins a neighbour one block up or down
(block options `connect_steps` and `update_diagonals`, see the modder guide) and draws a climbing piece up the wall of the step. A solid
block above the lower piece stops the climb (as in redstone), and breaking or placing a piece on a step updates the wire next to it.

## The lineup

### Core signal blocks
| Part | Stage 1 | What it does |
|---|---|---|
| **CopperFlow Dust** | yes | Basic signal carrier. Power 0-15, loses 1 per block (15 blocks). |
| **Copper Conduit** | yes | Advanced wire: keeps half steps (0-30), loses a half step per block, so it **carries twice as far (30 blocks)**. Thicker pipe. Dust and conduit join each other (levels are converted). |
| **Relay** | yes | One way: input at its back, output at its front, **refreshes the signal to 15** (that is how you extend range) and delays it 1-4 steps (right-click). It is drawn as a copper coil on a base plate; the coil is taller the longer the delay. It is Copperflow's own take on the "repeater" job: the lineup has no separate delay block, so the Relay does both (refresh and delay). |
| **Analyzer** | yes | Compares signals. Back = main input, the two sides = comparison inputs. *Compare* mode passes the back signal unless a side is stronger; *subtract* mode outputs back minus the stronger side. Right-click switches mode. Output 0-15 at its front. (Unlike Java's comparator it does not read chest contents yet.) |
| **Signal Router** | yes | One input at the back, three outputs (front, left, right). *Split* mode sends the signal to all three; *rotate* mode sends each new pulse to the **next** output (front, left, right, front ...). Right-click switches mode. |

### Logic and detection
| Part | Stage 1 | What it does |
|---|---|---|
| **Resonance Sensor** | yes | Observer/BUD: a 2-tick pulse out of its back when the block it faces changes. |
| **Echo Sensor** | yes | Detects vibrations: a short pulse when a **block is broken or placed** by a player within 8 blocks (`copperflow.core.vibration(x,y,z)` lets your own mod make a vibration too). Footsteps, explosions and mobs are not heard yet. |
| **Pressure Plate** | yes | On while a player stands on it. |
| **Signal Plate** | yes | A latch: **each step** flips it on or off, and it stays. A hand-operated switch you can build into a floor. |
| **Tripline Hook** | yes | Place two hooks in a straight line up to 8 blocks apart with only air between; both turn on while a player crosses the line. |
| Proximity / Door Sensor | yes (extra) | On while a player is within 4 blocks / while **no** player is. The door sensor drives the automatic door. |
| Switch, Button, Copper Torch (inverter), Inverter, Charged Block | yes (extra) | The basics: a lever, a one-second pulse, a NOT on a block that burns out if toggled 8 times in 3 s, a one-block NOT gate, an always-on source. |

### Mechanical blocks
| Part | Stage 1 | What it does |
|---|---|---|
| **Actuator** | yes | Piston: pushes up to 12 blocks. |
| **Gripping Actuator** | yes | Sticky piston: pulls one block back when power stops. |
| **Heavy Actuator** | yes | Pushes up to **36** blocks (it is not sticky). |
| **Rotary Actuator** | yes | Each time it gets power it **turns the block in front a quarter turn** (blocks that have a facing: stairs-like blocks, logs by axis are not turned, copperflow parts). |

Actuators will not move chests (blocks holding items or text), extended actuators, bedrock or obsidian.

### Lighting
| Part | Stage 1 | What it does |
|---|---|---|
| **Copper Lamp** | yes | Lights from power on any side; goes dark 4 game ticks later. |
| **Beacon Lamp** | yes | While powered it **blinks slowly** (14 ticks on, 14 off) and is bright: a marker for routes through the ruins. |
| **Warning Lamp** | yes | While powered it **flashes fast and red** (4 ticks). |
| **Crystal Lantern** | yes | The wireless lamp: lights while its channel is on. No wire. Right-click picks the channel. |

*(Beacon and Warning Lamp are my reading of the names: a flasher for each. Tell me if you meant something else, for example a lamp with a light beam.)*

### Wireless network
| Part | Stage 1 | What it does |
|---|---|---|
| **Signal Transmitter** | yes | On while powered. 16 channels (right-click), colour shows the channel. |
| **Signal Receiver** | yes | Gives power 15 to its neighbours while any transmitter of its channel in range is on. |
| **Hand Controller** | yes | Right-click holds its channel on, right-click again lets go. **There is one item per channel** (`copperflow:hand_controller` is channel 1, `hand_controller_2` ... `_16`), so every remote keeps its own channel. **Craft a remote on its own to turn its dial to the next channel** (16 goes to 1). `/copperflow_channel <n>` gives you the remote for channel n. When you are joined to a server the click is sent to the server (`copperflow:hand`). A player who leaves lets go of what they held. |
| **Relay Tower** | yes | Extends the wireless range. A tower is fed by any transmitter of the channel within range, or by a fed tower within range, and every receiver within range of a fed tower hears the channel. Chain towers to cross any distance. Needs no power and no channel of its own: it carries whatever is sent. |
| **Resonance Crystal** | yes | Touching a Transmitter, Beacon, Nexus or Tower it doubles that part's range (`crystal_boost`). |
| **Ancient Network Core** | yes | Every Relay Tower within 64 blocks of it (`netcore_radius`) is one network: a signal reaching one tower reaches them all, whatever the distance between them. |
| **World Signal Nexus** | yes | A transmitter with no range: every receiver and lantern of its channel in its dimension hears it, however far (the chunk of the receiver still has to be loaded). 16 channels, right-click. |
| **Dimensional Beacon** | yes | A transmitter that also sends through the rift to Rift Receivers in every dimension. For ordinary receivers beside it, it works like a Transmitter. |
| **Rift Receiver** | yes | On while any Dimensional Beacon of its channel, in ANY dimension, is on. It checks once a second, so it lags up to one second behind. Ordinary transmitters never cross a dimension. |

Wireless lists are kept per dimension (the same x,y,z in the Nether and the overworld are different blocks). A beacon in a dimension nobody
is in is frozen with that dimension, and after a restart Rift Receivers only hear it once its dimension has been loaded again.

Range is 128 blocks by default (setting `copperflow_range`, 0 = unlimited); the transmitter's chunk must be loaded.

### Machines
All of these use the public part API and the `capabilities` library (items), so they double as examples (`machines.lua`).

| Part | What it does |
|---|---|
| **Item Pipe** | Joins containers into one network. Carries nothing by itself. |
| **Pipe Intake** | Takes items out of the container it touches and puts them into **every other** container on the pipe network, 8 items per pass, 4 passes a second (`machines.pipe_rate`). A signal shuts it (like a hopper). A container touching an open intake only gives; every other container on the network only takes. |
| **Item Sorter** | Items put into it go forward when they match its filter and left, then right, when they do not. Right-click with an item sets the filter (kept with the world); right-click with an empty hand clears it (then everything goes forward). To a pipe it is a container: intake - pipe - sorter - chests. Facing = how you placed it. |
| **Conveyor Belt** | Pushes what stands on it along its facing: mobs, **dropped items and blocks** (they ride it and can fall into a funnel or chest at the end), and a player in singleplayer or as host. A signal stops it. |
| **Drawbridge Controller** | Powered, it lays Bridge blocks in front of it, one every 2 ticks, up to its length (4/8/12/16, right-click) or the first thing in the way; unpowered it takes them back, farthest first. |
| **Elevator Controller** + **Lift Platform** | Put a Lift Platform in the cell above the controller. Powered, the platform rises up to the height (4/8/16/32, right-click), one block every 3 ticks, carrying the players on it; it stops under anything in the way; unpowered it comes back down. |
| **Quarry Drill Controller** | Powered, it mines the square below it (radius 2/4/6, right-click), top layer first, one block every 10 ticks, and puts what the block drops (by its loot table) into containers beside it. It waits when they are full and never mines bedrock, anything in `copperflow.immovable`, fluids or blocks that hold items. |

### Logistics: Funnel, Dropper, Dispenser
Copperflow's own take on the hopper, dropper and dispenser (`logistics.lua`, `logistics_later.lua`). All three are containers with 9 slots (right-click to open),
so a Pipe Intake, another funnel or any `capabilities` item handler can feed or empty them.

| Part | What it does |
|---|---|
| **Funnel** | Moves ONE item every 4 ticks (`logistics.funnel_period`; it also catches dropped items and blocks that land on it or fall into its opening): first from itself into the container its spout points at, then from the container above it (or a dropped item lying above it) into itself. A signal shuts it. Spout down by default; sneak + right-click with an empty hand turns it to the side (north/east/south/west) and back. Chain funnels for item lines. Recipe: 5 copper ore + a chest (V shape). |
| **Dropper** | One random item once per rising signal: into the container in front of it, or thrown out into the world when the front is free. Facing like the sorter (up/down too). Recipe: 8 cobblestone + a Pipe. |
| **Dispenser** | Like the dropper, but an item with a behaviour does that instead (a block is placed in the front cell). Add behaviours with `copperflow.logistics.behave["mymod:item"] = function(info) ... return true end`. Recipe: shapeless Dropper + Actuator. |

* Blocks are named `copperflow:funnel_open/_shut/_side_open/_side_shut`, `dropper_off/_on`, `dispenser_off/_on`; the contents survive the state change (`containers.swap`).
* `logistics.lua` is plain rules with an environment table (`W, cap, swap, pickup, eject, can_place, sneaking, say, random`), so it can be unit tested (`tests/logistics_test.lua`, 35 checks).
* `engine.is_placeable(name)` (new) tells a dispenser whether an item is a block it can put down.
* Checked in a real dedicated-server run (`tests/probes/copperflow_logistics`): funnel chain moved 30/30 items down, side funnel moved 10 iron north, dropper put one apple into a chest and kept the other 4, dispenser placed planks, dropper threw an item out, funnel picked up a dropped item. **Not checked:** the screens for a joined client (they say "can't be opened from a joined game yet"), how the textures look in game, a real GPU.

## Adding your own part (the part API)

```lua
copperflow.register_kind("toggler", {
    prefix = "mymod:",                 -- your blocks' prefix; leave out for "copperflow:" parts
    match  = function(rest) ... return number, on end,      -- is this block name mine? (rest = name without the prefix)
    joins  = true,                                          -- wire reaches out to it
    out       = function(ctx, x, y, z, d, number, on) return power, direct end,
    on_change = function(ctx, x, y, z, info, number, on) end,   -- a neighbour changed; info == nil: just placed
    on_tick   = function(ctx, x, y, z, number, on) end,         -- ctx.W.schedule(x, y, z, ticks) came due
    on_use    = function(ctx, x, y, z, number, on, held, who) return true end,   -- right-click
})
```

`ctx` is the core: `ctx.W` (the world adapter), `ctx.input(x,y,z)` (power received, 0-15), `ctx.put(x,y,z,name,meta)` (change a block and
tell everyone), `ctx.set_name`, `ctx.kind_at`, `ctx.at`. A block's state is part of its name, so a part has names such as `mymod:toggler_off`
and `_on`; `match` turns a name into `number, on`. Register your blocks with `on_neighbor_change`, `on_state_change` and `on_construct`
callbacks that call `copperflow.core.on_change(pos.x, pos.y, pos.z, info)`, and `on_scheduled_tick` calling `copperflow.core.on_tick(...)`
if you schedule. The working example is `examples/copperflow_part` (a T flip-flop); `machines.lua` is a bigger one (six parts).
Wire options for your own blocks: `joins = "copperflow_wire"`; wire that should climb steps to your part: nothing to do, steps are on for all wire.
Tests: `tests/copperflow_test.lua` section 14 registers a part from another mod on the fake world; copy that to test yours.

## Recipes

Craft & Ruin has no ingots, so recipes use the ores directly. `Cu` copper ore, `Co` coal ore, `St` stick, `Cb` cobble, `D` dust, `T` copper torch.

| Part | Recipe |
|---|---|
| 6 dust | `Cu Cu Cu` in a row |
| 3 conduit | `D D D` over `Cu Cu Cu` |
| switch | stick over cobble |  
| button | 1 copper ore |
| pressure plate | cobble + copper ore side by side |
| signal plate | pressure plate + switch side by side |
| 2 copper torch | copper ore over stick |
| lamp | `Cu Co Cu` in a row |
| relay | 2 torches over 2 cobble |
| inverter | torch + cobble side by side |
| analyzer | `T Cu T` over `Cb Cb Cb` |
| router | `Cu Relay Cu` over `Cb Cb Cb` |
| resonance sensor | `Cb Cb Cb` over `Cu Cu Co` |
| echo sensor | `Cb Cu Cb` over `Cb Resonance Cb` |
| 2 tripline hooks | `St Cu St` in a row |
| charged block | 2 x 2 copper ore |
| actuator | `planks x3` / `Cb Cu Cb` / `Cb St Cb` |
| gripping actuator | clay over an actuator |
| heavy actuator | `Cu Cu Cu` over `Cu Actuator Cu` |
| rotary actuator | `Cu Cb` over `Actuator Cu` |
| beacon lamp | lamp + relay side by side |
| warning lamp | lamp + inverter side by side |
| transmitter | `Cu St Cu` over `Cb Cb Cb` |
| receiver | `Cb Cb Cb` over `Cu St Cu` |
| crystal lantern | lamp + receiver side by side |
| hand controller | transmitter over stick |
| proximity sensor | `Cu Co Cu` over `Cb Cb Cb` |
| door sensor | proximity sensor + torch side by side |

Copper ore did not exist in the world before; Copperflow adds `terrain.register_ore("copper", ...)` (7 patches a chunk, y 2-70) for
chunks generated from now on. `/copperflow` gives you the parts without crafting.

## Disguising parts (camouflage)

Right-click a cube part (**copper lamp, proximity / door sensor, crystal lantern, echo sensor, charged block, beacon and warning
lamp**) while **holding a plain block** (stone, planks, bricks...) and the part is drawn as that block, so it vanishes into the wall
around it: smaller contraptions and nicer homes. It still works, only the picture changes. Right-click with an **empty hand** to show it
again (which is also how you retune a disguised lantern). Logs, stairs, slabs, glass and items cannot be worn. Engine API and rules:
`docs/guides/block_skins.md`. Transmitters, receivers and the thin parts (switch, plate, torch, relay) cannot be disguised yet.

## Automatic doors

A sliding door is two gripping actuators, two panels and two door sensors in a wall (`/copperflow_demo` builds one):

1. Two **gripping actuators** stand one above the other at x=1, both facing east, each holding a **panel** (any movable block) at x=2.
2. A **door sensor** above the top one and another below the bottom one (touching an actuator powers it).
3. Nobody near: the sensors are on, the actuators are **extended**, so the panels sit in the doorway at x=3. **Shut.**
4. A player comes within 4 blocks: the sensors turn off, the actuators retract and pull the panels back. **Open.**
5. The player leaves: it shuts again.

Variations: wire a **switch** or **signal plate** instead of the sensors; a **relay** (delay 4) between sensor and actuator for a slow door; a
**transmitter + receiver** to open it from afar or with the **hand controller**; a **tripline** across the hallway as a trap; a **heavy
actuator** for a drawbridge of 36 blocks.

## Modder guide

Everything is built so you can add parts or change the rules.

```
copperflow/
  mod.conf          title, depends
  core.lua          THE RULES. No engine calls. C.new(W, opts) returns core.on_change / on_tick / on_use ...
  init.lua          models, blocks, the adapter W, recipes, ore, load hook, commands
  tests/copperflow_test.lua   151 checks on a fake world; tests/machines_test.lua 37 (real capabilities library); run:  cd tests && lua copperflow_test.lua
  tools/make_textures.py      draws all 194 textures (PIL); python3 make_textures.py
  textures/
```

* **A block's state is part of its name.** `copperflow:relay_3_on` is a relay with delay 3, powered. The picture comes from
  the name. Facing is the block's metadata (0 north, 1 east, 2 south, 3 west). `C.kind(name)` parses a name into `kind, number, on [, extra]` (an analyzer's number is its output level and `on` means subtract mode; a router's number is its mode and `extra` its selected output).
* **The adapter `W`.** `core.lua` never calls the engine. It asks `W.name / meta / set / opaque / replaceable / schedule / now / has_data /
  player_near / occupied / update_around`. `init.lua` binds them to the engine; the test binds them to a fake world. A rule bug shows
  up in the 0.2-second fake world test instead of in a game.
* **Add your own part.** Register your blocks in your own mod and call `copperflow.core` ... or, to give a part a rule, add a `kind` to
  `C.kind` in `core.lua`, an `out()` clause (what it gives to its neighbours) and an `on_change`/`on_tick` clause (when it reacts).
* **Make something immovable for actuators:** `copperflow.immovable["mymod:vault"] = true`. Chests and anything with block data are already immovable.
* **Settings (read with `engine.get_setting`):** `copperflow_push_limit` (12), `copperflow_range` (128, 0 = unlimited),
  `copperflow_sensor_radius` (4), plus options of `C.new(W, opts)`: `heavy_limit` (36), `echo_radius` (8), `tripline_length` (8).
* **Read the state from your mod:** `copperflow.core.input(x, y, z)` is the power a block receives (0-15); `copperflow.core.channel_active(ch, x, y, z)`
  tells whether channel `ch` is on for that position.
* **Wire and connections:** every part wire attaches to carries `joins = "copperflow_wire"`; dust and conduit list that label in `connects_to` and draw one arm per joined side (`copperflow_dustdot_<L>` + `copperflow_dustarm_<L>` models). Give your own block `joins = "copperflow_wire"` and wire will reach out to it.
* **Wireless for your own mod:** place `copperflow:transmitter_<ch>_off` blocks or call `copperflow.core.broadcast(ch)` after you change a transmitter yourself; `copperflow.core.set_hand(ch, true/false)` holds a channel on like the hand controller.

## What was checked, and what was not

* `tests/copperflow_test.lua`: **151 checks pass** on a fake world (every part above: wire fall-off, conduit range and dust/conduit conversion,
  lamp and relay delays, torch, wireless channels/range/retuning, analyzer compare+subtract, router split+rotate, echo, both plates,
  tripline, actuators incl. heavy limit 36 and rotary, flashers, hand controller, the automatic door).
* A **real dedicated server** run (`tests/probes/copperflow`, a pretend player stands in for a real one): the demo built in a real world gave
  dust 15..10, a conduit run reaching a lamp 29 blocks away, wireless channel 1 on and 2 off, the door shut / open / shut, tripline hooks both
  on with the warning lamp flashing, the signal plate latching the beacon, a heavy actuator pushing 20 blocks, the rotary actuator turning
  an analyzer from facing 1 to 2, the hand controller lighting channel 9, an echo sensor hearing a block change, and no errors at load.
* **Later stages (this round):** wire steps, towers, crystal, network core, nexus, beacon, rift, per-channel hand controllers and the machines
  are covered by `copperflow_test.lua` (sections 12-14) and `machines_test.lua` (items moving through pipes and a sorter with the real capabilities library,
  drawbridge, elevator, quarry). A **real dedicated server** run (`tests/probes/copperflow_later`) showed: wire up a step 15,12 / 11,8 and back to 0; a
  nexus lighting a receiver 29 blocks away and not another channel; a held hand-controller channel lighting its receiver and releasing; pipes with a sorter
  (iron forward, the rest to the side chest, nothing lost); a drawbridge laying 4 blocks and taking them back; the elevator reaching +4 and coming down; the
  quarry filling its chest from the loot table. **Not exercised in a real run:** towers, crystal, network core and the Rift Receiver (unit tests only: the
  probe world had one dimension), the belt and riders (no player), the quarry and pipes with a joined client, how the new blocks and step arms LOOK.
* **Not checked:** how anything looks on screen (the arms of the new redstone-style wire, the textures), clicking parts with the mouse, the
  pressure/signal plate with a real player, the echo sensor with a real player breaking a block (the engine event is hooked, the probe
  called `vibration()` directly), copper ore in newly generated chunks, survival crafting of the recipes, the hand controller as an item
  in a real hand, a joined client, Windows/OpenBSD.
* **Known limits:** the pressure plates, signal plate and tripline ignore mobs; the analyzer does not
  read chests; the echo sensor hears blocks only; a gripping actuator pulls one block.

## Note blocks

A **Note Block** plays a note each time it gets power (a rising edge: it sounds once, then again after the power goes off and on). It is a full block, so it carries power like stone.
- **Tune it:** right-click. It steps 0 → 24 and round (two octaves), and plays the note so you can hear it. The note is saved in the block.
- **Instrument:** the block **under** it picks the sound: planks/logs = bass, stone/cobble/brick/ore/obsidian = bass drum, sand/gravel = snare, glass = click, gold/copper/charged block = bell, anything else = harp.
- **Add your own instrument:** `table.insert(copperflow.instruments, 1, { "slime", "bell" })` (a piece of the block name below, and the sound: harp, bass, drum, snare, click or bell). `copperflow.instrument_below(x, y, z)` tells you what a spot would play.
- **Craft:** a copper ore ringed by 8 planks. `/copperflow` gives one.
- The sounds are six synthesised samples (`sounds/copperflow_note_*.ogg`, made by `tools/make_sounds.py`), registered as sound events `copperflow:note_harp` ... and played at pitch `2^((note-12)/12)`, so note 12 is the sample as written. Dedicated servers play them with `sounds.play` and show a `copperflow:note` particle above the block.

## The Copperflow creative tab

Every Copperflow part now has its own **Copperflow** tab in the creative inventory (its items are not repeated in the other tabs). The tab lists the same parts as `/copperflow`.
