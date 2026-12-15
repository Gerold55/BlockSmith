# Physics bodies

`physics.body` gives a mod free physical objects: a thrown ball, a rolling barrel, falling debris, a floating crate. A body is a box with a position,
a velocity and some numbers for how it behaves. The engine moves it through the real blocks, with the same collision as mobs and players: slabs, stairs, doors,
partial blocks, and water. The body is data only: show it with an entity, particles, or nothing at all (a trigger).

What was already there: players (`stepMovement`) and entities (mobs, dropped items) have their own physics. This is for everything else a mod wants to move.
Bodies run where the game rules run (a server, hosting, singleplayer). In a joined player's game they don't move.

## One-off collision test

```lua
local r = physics.move({ x, y, z }, { 0.6, 1.8 }, { 0, -5, 0 }, { dimension = "overworld", step_height = 0 })
-- r.pos = {x,y,z}        where the box ended up
-- r.hit = {x=,y=,z=}     which axes were stopped by something solid
-- r.on_ground, r.submerged (0..1 in a fluid), r.unloaded (the chunk isn't loaded: it did not move)
```

`size` is `{ width, height }` or a number (a cube). The position is the feet, in the middle of the box. A move is swept in small pieces, so nothing
tunnels through a thin shape, whatever the speed (up to 64 blocks at once).

## Bodies

```lua
local ball = physics.body.create{
    pos = { 10, 70, 10 }, size = 0.3,
    velocity = { 4, 8, 0 },
    bounce = 0.7, lifetime = 20,
    on_hit  = function(b, axis, speed) end,       -- axis "x" | "y" | "z"; speed into the wall before bouncing
    on_land = function(b, speed) end,
    on_step = function(b, dt) end,
    on_sleep = function(b) end,
    on_remove = function(b, reason) end,          -- "expired" | "removed" | "cleared"
}
ball:add_velocity(0, 5, 0)   ball:set_velocity(0, 0, 0)   ball:set_pos(x, y, z)   ball:get_pos()
ball:remove()   physics.body.remove(id)   physics.body.get(id)   physics.body.list(filter)   physics.body.count()
```

| Field | Default | |
|---|---|---|
| `pos` | | feet position `{x,y,z}` |
| `size` | 0.5 | number or `{w, h}` (0.05 to 16) |
| `velocity` | 0 | `{x,y,z}` blocks/s |
| `gravity` | 24 | blocks/s² (0 floats, negative rises) |
| `drag` | 0.1 | air resistance, per second |
| `friction` | 8 | slowing down on the ground, per second |
| `bounce` | 0 | 0 dead to 1 perfect; slow impacts don't bounce |
| `step_height` | 0 | ledge it climbs (0.6 climbs a slab) |
| `buoyancy` | 0 | above 0 it floats in a fluid (1 rises, 0.5 sinks slowly) |
| `fluid_drag` | 3 | slowing down in a fluid |
| `lifetime` | forever | seconds |
| `entity` | | an entity id that follows the body (`entities.get(id):set_pos`) |
| `dimension` | overworld | |
| `data` | `{}` | yours |
| `mass`, `collide`, `on_collide` | 1, false | see below |
| `yaw`, `pitch`, `roll`, `spin`, `align`, `rolling` | | see Rotation |

Callbacks run in protected mode: an error in one is not fatal for the others.

## Bodies hitting bodies

Off by default (it costs a little). Give both bodies `collide = true` and they bump:

```lua
local crate = physics.body.create{ pos = {x, y, z}, size = 1, mass = 8, collide = true,
    on_collide = function(b, other, speed) end }    -- speed = how fast they were closing
```

- `mass` (default 1): a heavy body pushes a light one and barely notices it back. Equal masses swap speeds.
- Bounciness between two bodies is the average of their two `bounce` numbers; a gentle touch (closing under 1 block/s) never bounces, so stacks settle.
- They are pushed apart through the blocks, so a crate pushed into a wall stops at the wall and the other body takes up the rest of the gap. A body dropped onto a sleeping one lands on it and wakes it.
- Bodies in different dimensions never meet; bodies without `collide` are ghosts to the others. At most 200 bodies can collide. Boxes are axis-aligned (they do not tumble), so use `rotation` for looks only.

## Friction between bodies

Bodies that collide rub against each other. `grip` (0 ice ... 1 rubber, default 0.5) says how rough a body's surface is; two touching bodies use
the square root of their two values. It is Coulomb friction: the force that can stop the sliding is limited by how hard the surfaces press together
(a hit, or the weight of the body on top), so a light slide over a heavy crate is slowed, a fast one is not stopped dead, and a stack of crates stays a stack.
A sleeping or frozen body is a wall that keeps its own grip. (`friction` is a different number: how fast a body slows on the *ground*.)

```lua
local crate = { size = 0.9, mass = 4, collide = true, grip = 0.8 }
local ice   = { size = 0.9, mass = 4, collide = true, grip = 0.02 }   -- slides over anything
```

## Tumbling boxes

`tumble = 1` makes the rotation react to what happens to the body instead of only following `spin`/`align`/`rolling`:
* landing or hitting a wall scrapes it and knocks it off its middle, so it topples and spins;
* rubbing against another body (friction above) turns both;
* on the ground it comes to rest lying flat: pitch and roll settle to the nearest quarter turn (half turn for a box that is not a cube), then it sleeps.

`tumble` scales how lively it is (0.5 heavy and stiff, 2 wild). Spin is capped at 1080 degrees a second per axis.
`physics.add_world_spin(body, wx, wy, wz)` adds an angular velocity about the world axes in radians a second (an explosion, a kick);
`body:add_spin(p, y, r)` and `body:get_spin()` work in degrees a second like `spin`.

**Honest limit:** the collision shape stays an upright box of `w x h`. The turning is physically driven, but the world and other bodies still
see the upright box, so it looks right for cubes and crates and wrong for long things (use `align = "velocity"` for arrows, `rolling` for balls).
Entities show the rotation through `pitch`/`roll`; make the model's turning point its middle.

```lua
physics.body.register("mymod:crate", { size = 1, mass = 4, collide = true, grip = 0.8, tumble = 1.2, bounce = 0.2, entity_type = "mymod:crate" })
physics.body.spawn("mymod:crate", { pos = { x, y + 3, z }, velocity = { 2, 3, 0 } })
```

Example: `examples/physics_tumble`. Test: `tests/physics_tumble_test.lua`.

## Rotation

Degrees; yaw 0 faces +x like entities (`yaw = atan(z, x)`).

| Field | | |
|---|---|---|
| `yaw`, `pitch`, `roll` | 0 | the pose the entity is given each time it changes (`e:set_yaw`, `e:set_rotation(pitch, roll)`) |
| `spin` | 0 | `{pitch, yaw, roll}` degrees per second |
| `spin_drag` | 1 | spin lost per second (a spun body at rest sleeps once it stops) |
| `align = "velocity"` | | the body points along its flight: yaw and pitch follow the velocity (arrows, darts) |
| `rolling = true` | | on the ground it faces its travel direction and turns its pitch by distance / `radius` (balls, barrels) |
| `radius` | size / 2 | for `rolling` |

`body:set_rotation(pitch, yaw, roll)`, `body:get_rotation()`, `body:set_spin(pitch, yaw, roll)`. The physics box itself never turns.

## Bodies that are saved with the world

A function cannot be written to disk, so a saved body is made from a **registered type**: the numbers are stored, the functions are looked up by the type's name when the world loads.

```lua
physics.body.register("mymod:crate", {
    size = 0.8, mass = 4, collide = true, friction = 6,
    data = { color = "red" },                       -- defaults, merged with the spawn's data
    entity_type = "mymod:crate_entity",             -- optional: spawned (and re-spawned after a restart) to draw it
    on_collide = function(b, other, speed) ... end,
})
local b = physics.body.spawn("mymod:crate", { pos = {x, y, z}, velocity = {0, 5, 0}, data = { n = 3 } })
```

- Saved: position, velocity, rotation, spin, age, dimension and `data` (data must be plain: numbers, strings, booleans, lists, tables).
- Written to world storage (`physics:bodies`) every 10 seconds while a saved body is moving, and when one falls asleep; `physics.save()` writes at once (do it before you shut down). A crash loses at most the last 10 seconds of movement.
- Read when the first update of a session runs, so register your types at load time (not later). A body whose type is not registered (a mod that was removed) is **kept in the file** and comes back when the mod does.
- `spawn(name, { saved = false })` makes a body that is not saved. `physics.body.create{...}` bodies are never saved. Call `physics.body.remove(id)` to delete a saved body for good.
- Recreate a body's entity yourself (or use `entity_type`): entities have their own saving, and a leftover entity of an earlier session is not tied to the new body.

## Cost
- A body at rest on the ground **sleeps** (no cost) until something moves it. A sleeping body looks at its floor twice a second, and wakes if it's gone.
- A body whose chunk isn't loaded is frozen, like a mob. Numbers are clamped (speed 100 blocks/s, 500 bodies at once, a step is at most 0.05 s).

## Limits
- Boxes do not tumble: rotation is for how it looks, the collision box stays upright. Collisions are between boxes only (no friction between two bodies, no stacking physics beyond landing on top).
- Aim it with `engine.get_player_info(name).look`. Needs `entities.move_box`, added with this library (`EntityManager::moveBox` in the engine).

Example: `examples/physics_basics`. Tests: `tests/physics_test.lua`.
