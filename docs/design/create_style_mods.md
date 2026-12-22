# Can the engine host a Create-style mod?

Short answer: **yes for most of it with what exists plus `kinetics`; two engine features are missing for the rest** (smooth rotation of moving structures, and animated
rotating block pictures). Nothing needs an existing Lua API to change.

| Create feature | Engine today | Status |
|---|---|---|
| Rotational networks: shafts, cogwheels, gearboxes, stress/speed, overstress | `lualib/kinetics.lua` (new) | done, tested |
| Water wheels, windmills, hand cranks, motors as sources | `kinetics` live sources + `world.*` queries | ready to write |
| Presses, mills, saws, mixers, basins, deployers (recipes + inventories) | `containers`, `crafts/recipes`, `capabilities` (item), block data | ready to write |
| Fluid pipes, pumps, tanks | `capabilities` fluid, `world_fluids`, `connect_model` blocks | ready to write |
| Conveyor belts carrying items | entities + `physics`, Copperflow's belts as a model | ready to write |
| Heat (blaze burner), custom resources | `capabilities.define` | ready to write |
| Contraptions that SLIDE: pistons, pulleys, gantries, elevators, carriages | assemblies: `assembly.create/lift/poll`, solid, carry players, quarter turns | works today |
| Contraptions that ROTATE smoothly: mechanical bearing, windmill sails, drills on an arm | assemblies: `set_rotation`, `set_spin`, `set_pivot` (v60) | done, see docs/guides/assembly_rotation.md |
| Trains on tracks, curves | assemblies move along track blocks; a curve can now be a smooth `set_rotation` | ready to write |
| Blocks that visibly spin (shafts, cogs, wheels, fans) | `engine.set_block_spin` + `lualib/blockanim.lua` (v61); kinetics `animate = true` | done, see docs/guides/block_animation.md |
| Schematics / schematicannon | `glue.encode/decode`, `Region` | ready to write |
| Mechanical arm, deployer using tools | entities + `block_placed` simulation; no "fake player" | partly; **gap C: acting as a player** |
| Tooltips, goggles, Ponder-style guides | `forms`, HUD API, `camera` director | ready to write |

## The gaps, and how they would be filled (all additive)
* **A. Free rotation of assemblies.** Done in v60 (orientation, pivot, continuous spin, carried and pushed players, network, save/load): `docs/guides/assembly_rotation.md`.
* **B. Animated block models.** Done in v61: a model block turns about any axis through its middle, one draw call, synced by the server over a mod message.
* **C. Acting as a player.** `engine.fake_player(name)` returning a handle that can `place`, `break` and `use` so deployers and harvesters follow the same protection and event rules as players.

## Order I would do it in
1. `kinetics` (done) + a `mechanics` demo mod: crank, shafts, cogs, press, mill, belts. Uses only what exists.
2. Gap B (spinning parts without one entity each).
3. Gap A (bearings, windmills, smooth train curves).
4. Gap C (deployers, mechanical arms).
