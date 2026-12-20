# Assemblies and space: ships, aircraft, rockets, and other planets

Goal: players glue blocks together and the result *moves* - a boat, a plane, a rocket - and a rocket can leave the planet and land on another.
BlockSmith is the engine; the blocks, engines and fuel are a game's (Craft & Ruin's, or anyone's). Everything below is additive: no existing Lua API changes.

## What the engine already has (checked in the source)
* **Dimensions** (`dimensions.register`, `api/DimensionsLua.h`): own generator, sky, fog, fixed time, ambient light, coordinate scale. A planet is a dimension.
* **Per-player physics multipliers** (`engine.set_player_physics(name, {speed, jump, gravity})`): per-planet gravity needs no engine work.
* **Riding** (`lualib/riding.lua`): a player seated on a moving entity, on a server too (the seat teleports the rider every step).
* **Entities with models**, **falling blocks / tumble physics**, **multiblock**, **structure.*** (schematics), **server-authoritative inventory/health** (pinv/pstats, v48-v53).
* **Not there:** a group of blocks that moves as one thing. Entities draw a model file, not a voxel grid; the player collides with the world grid only.

## The missing piece: the assembly body (engine, C++)
A server-owned rigid body whose shape is a small voxel grid (palette + dense array, up to ~64x64x64 to begin with).

| Part | Design |
|---|---|
| State | `id, grid, position, yaw/pitch/roll (quaternion later), velocity, angular velocity, owner dimension`. Saved with the world. |
| Rendering | Reuse the chunk mesher on the local grid; draw with a model matrix, interpolated between pose updates. Lighting: sample the world light at its centre at first, then its own light grid. |
| Collision | **Player vs assembly:** move the player's box into the assembly's local space and test its voxels (works for decks, stairs, cockpits). **Assembly vs world:** sample the hull's boundary cells against the world grid (swept, per step). Riders standing on it are carried by its motion. |
| Interaction | Ray cast in local space; place/break edits the local grid; doors, seats, levers, chests use the same block callbacks with the assembly as the "world". |
| Network | `S_ASSEMBLY_CREATE` (grid + palette), `S_ASSEMBLY_POSE` (20 Hz, interpolated), `S_ASSEMBLY_BLOCK` (deltas), `C_ASSEMBLY_INTERACT`. The server is authoritative; a pilot's keys arrive as `engine.player_input` already does for riding. |
| Lua (sketch) | `assembly.from_structure(s, { dim, x, y, z })`, `a:set_velocity`, `a:apply_force(fx,fy,fz [, at])`, `a:rotate_to`, `a:dock(x,y,z)` (write the blocks back into the world), `assembly.at(x,y,z)`, events `assembly:created / moved / docked / crashed`. |

## Steps, each shippable on its own
0. **`lualib/glue.lua` (this package):** find the glued structure, mass, centre of mass, thrust, fuel, seats, blueprint text, "does it fit here". Pure Lua, tested. Games can already build "is this a rocket?" rules, weight limits and blueprints on it.
1. **Kinematic assembly, yaw only:** lift a structure into an assembly, drive it with the pilot's keys at a set speed, carry riders, set it back down (dock). Boats and trains work; no physics yet.
2. **Forces:** gravity, buoyancy (water blocks under the hull), thrust per engine from `glue` (thrust-to-weight is already computed), drag, lift for wings. Aircraft and rockets.
3. **Free rotation** (pitch/roll), tilt-correct riders and collision.
4. **Edit from inside, damage, fuel use, crashes** (blocks break off on impact: an assembly splits into two with the same flood fill).
5. **Multiplayer polish:** several pilots/seats, interpolation, join-in-progress, saving, anti-cheat limits (size, speed, forces).

## Space (mostly game-side, on top of step 2)
* **Each planet is a dimension** with its own `generate_chunk`, sky and fog; **gravity** per dimension through `engine.set_player_physics` and the assembly forces; **thin air / vacuum** a game rule (a suit item and `pstats` damage "suffocated").
* **Leaving a planet:** climbing past the atmosphere height of a dimension hands the assembly (serialised with `glue.encode`) to a **space dimension** (void, skybox with planets, no skylight); **landing** is the reverse onto the destination's surface, at a chosen or random spot.
* **A star map form** (the forms API) lists destinations; fuel is `glue`'s `fuel` minus what the trip costs. True orbital mechanics are *not* the plan: hops between dimensions keep it playable and cheap on a server.
* **Engine additions for this, small:** a skybox/planet-billboard hook per dimension (`effects = ...` exists), a per-dimension `gravity` field for `dimensions.register` (so mobs and items fall right too), and teleporting an assembly between dimensions.

## Honest scope
Steps 1-2 are a core feature of roughly the size of the fluid system: C++ in the mesher, collision, protocol and saving, plus tests on a real client. It is not a patch to ship blind, and it should be developed with in-game testing at each step (the headless harness here can drive a server and a guest, but flight feel needs a player). Space is cheap once step 2 works.
The Craft & Ruin side (engine blocks, fuel, rocket parts, planets) is ordinary game content and can be built in parallel against `glue`.
