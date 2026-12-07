# Circuits: a redstone-like mod (a stress test)

`mods/circuits` is a separate mod, **not part of the game**, written only with the public API. It exists to answer one question:
can the engine's block-update primitives carry a Minecraft-style logic system? It can, with the gaps listed in
`docs/CIRCUITS_FINDINGS.md`. Turn it on in the Mods screen of a world; `/circuits` gives you the parts and `/circuits_demo`
builds a small machine next to you.

## Parts

| part | behaviour |
|---|---|
| wire | carries 0-15, loses 1 per block; 16 blocks `circuits:wire_0` .. `wire_15` (a block's picture cannot depend on its meta yet) |
| lever, button | a power source (button: a short pulse) |
| torch | inverts the block it stands on; 2 game ticks of delay; burns out after 8 toggles in 60 game ticks |
| lamp | lights from any power; goes dark 4 game ticks after it loses it |
| repeater | refreshes to 15, delay 1-4 (right-click), one way |
| observer | a 2-tick pulse when the block in front changes |
| piston, sticky piston | pushes up to 12 blocks, the sticky one pulls one back; refuses chests and immovable blocks |

One redstone tick is two game ticks (the engine runs 20 a second).

## How it is built

* `core.lua` holds every rule and calls the engine only through a small adapter `W` (get block, schedule a tick, update neighbours...).
  That is why the same file is tested on a fake world (`tests/circuits_test.lua`, 51 checks) and runs in the real engine.
* `init.lua` registers the blocks and binds `W` to `engine.*`.
* The state of a part is its **name** (`circuits:lamp_on`); the facing is the meta.
* Delays are `engine.schedule_tick`; neighbours wake through `on_neighbor_change`.
* Power travels through solid blocks, but the engine's updates stop at the neighbour, so the core calls `update_around` after every change.

## Build your own

Copy the pattern: keep rules in a file with no engine calls, give it an adapter, and test it with a fake world first. The
`tests/` folder shows a ~100 line fake world.

## Not verified

Only run on Linux. The observer, the facing direction of placed pistons and all visuals were not checked in the real game.
Contraptions that rely on Java Edition's exact update order (flying machines, tileable clocks) are not claimed to work.
