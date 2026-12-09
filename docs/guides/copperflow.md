# Copperflow: Craft & Ruin's power mod

**CopperFlow is the Lost Network of the Ruins.** Signals travel through copper veins, relay towers, crystals and ancient machinery.
Where Minecraft's redstone is about circuits, Copperflow is about communication, restoring forgotten infrastructure and wireless
technology. It does the jobs redstone does (wire, switches, lamps, delays, logic, actuators) and adds its own: wireless channels, a hand
controller, sensors that hear and see, a latch you step on, a wire you string across a gap.

It lives in `games/craft_and_ruin/mods/copperflow`, written only with the public modding API. `/copperflow` gives you a stack of every
part; `/copperflow_demo` builds a working machine next to you. The block lineup follows the design sheet
*"CopperFlow System - Full Block Lineup for Craft & Ruin"*; this guide says which parts exist now (**Stage 1**) and which come later.

## How the wire looks and moves

Dust and conduit are drawn like redstone: a dot in the middle and **one arm towards every neighbour they join** (another piece of wire,
a switch, a torch, a plate, a transmitter ...). Place or break a neighbour and the picture changes at once; nothing is stored. The colour
shows the power: dull copper at 0, brighter green up to 15. A piece of wire gives power in the directions it joins; a lone piece gives to
all four sides; wire climbs a one-block step unless a solid block sits above the lower piece. Power also passes **through solid blocks**
(a switch touching stone powers the stone, and anything touching the stone feels it; wire does not hop wire-to-wire through a block).
One redstone tick = 2 game ticks (20 a second); Copperflow keeps that clock so Java designs keep their timing.

*Known limit:* the arm is drawn only towards a neighbour at the same height. Where wire climbs a step the logic works but the arm toward the
upper or lower piece is not drawn yet (the engine's join check looks at the six touching cells only).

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
| **Hand Controller** | yes | Right-click holds a whole channel on, right-click again lets go. `/copperflow_channel <1-16>` picks the channel (one channel for the world for now: the item callback cannot tell who clicked and an item cannot carry its own number yet). |
| Relay Tower | later | Extends the wireless range. |
| Rift Receiver | later | Receives across dimensions. |

Range is 128 blocks by default (setting `copperflow_range`, 0 = unlimited); the transmitter's chunk must be loaded.

### Machines and endgame (not built yet)
Conveyor Belt, Item Pipe, Item Sorter, Elevator Controller, Drawbridge Controller, Quarry Drill Controller; Resonance Crystal, Ancient
Network Core, Dimensional Beacon, World Signal Nexus. These are whole systems (moving items, structures, dimensions) and come in later
stages; see the roadmap.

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
  tests/copperflow_test.lua   97 checks on a fake world; run:  cd tests && lua copperflow_test.lua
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

* `tests/copperflow_test.lua`: **97 checks pass** on a fake world (every part above: wire fall-off, conduit range and dust/conduit conversion,
  lamp and relay delays, torch, wireless channels/range/retuning, analyzer compare+subtract, router split+rotate, echo, both plates,
  tripline, actuators incl. heavy limit 36 and rotary, flashers, hand controller, the automatic door).
* A **real dedicated server** run (`tests/probes/copperflow`, a pretend player stands in for a real one): the demo built in a real world gave
  dust 15..10, a conduit run reaching a lamp 29 blocks away, wireless channel 1 on and 2 off, the door shut / open / shut, tripline hooks both
  on with the warning lamp flashing, the signal plate latching the beacon, a heavy actuator pushing 20 blocks, the rotary actuator turning
  an analyzer from facing 1 to 2, the hand controller lighting channel 9, an echo sensor hearing a block change, and no errors at load.
* **Not checked:** how anything looks on screen (the arms of the new redstone-style wire, the textures), clicking parts with the mouse, the
  pressure/signal plate with a real player, the echo sensor with a real player breaking a block (the engine event is hooked, the probe
  called `vibration()` directly), copper ore in newly generated chunks, survival crafting of the recipes, the hand controller as an item
  in a real hand, a joined client, Windows/OpenBSD.
* **Known limits:** wire arms are not drawn up or down a step; the pressure plates, signal plate and tripline ignore mobs; the analyzer does not
  read chests; one hand-controller channel per world; the echo sensor hears blocks only; a gripping actuator pulls one block.

## Note blocks

A **Note Block** plays a note each time it gets power (a rising edge: it sounds once, then again after the power goes off and on). It is a full block, so it carries power like stone.
- **Tune it:** right-click. It steps 0 → 24 and round (two octaves), and plays the note so you can hear it. The note is saved in the block.
- **Instrument:** the block **under** it picks the sound: planks/logs = bass, stone/cobble/brick/ore/obsidian = bass drum, sand/gravel = snare, glass = click, gold/copper/charged block = bell, anything else = harp.
- **Add your own instrument:** `table.insert(copperflow.instruments, 1, { "slime", "bell" })` (a piece of the block name below, and the sound: harp, bass, drum, snare, click or bell). `copperflow.instrument_below(x, y, z)` tells you what a spot would play.
- **Craft:** a copper ore ringed by 8 planks. `/copperflow` gives one.
- The sounds are six synthesised samples (`sounds/copperflow_note_*.ogg`, made by `tools/make_sounds.py`), registered as sound events `copperflow:note_harp` ... and played at pitch `2^((note-12)/12)`, so note 12 is the sample as written. Dedicated servers play them with `sounds.play` and show a `copperflow:note` particle above the block.

## The Copperflow creative tab

Every Copperflow part now has its own **Copperflow** tab in the creative inventory (its items are not repeated in the other tabs). The tab lists the same parts as `/copperflow`.
