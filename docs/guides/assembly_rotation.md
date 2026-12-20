# Assemblies: free rotation (v60)

Until now an assembly moved and turned in quarter turns (`a:rotate(n)`), and could be *drawn* tilted (`set_tilt`). Free rotation adds a real orientation, a pivot and a
continuous spin: windmill sails, a turntable, a mechanical bearing, a swinging bridge, a rocket that pitches over. Everything old works as before; these are new calls.

```lua
a:rotation() -> yaw, pitch, roll                  -- degrees. yaw: clockwise seen from above (the way quarter turns count), pitch: about X, roll: about Z
a:set_rotation(yaw, pitch, roll [, force])        -- true | false, why. Refuses if the turned blocks would hit the world; force = turn anyway
a:set_spin(ax, ay, az, deg_per_second)            -- keep turning about the world axis (ax,ay,az) through the pivot; 0 stops
a:spin() -> ax, ay, az, deg_per_second
a:pivot() -> x, y, z                              -- body space (blocks from its corner); default: its centre
a:set_pivot([x, y, z])                            -- no arguments: back to the centre. The picture does not jump
a:dock([{ snap = true }])                         -- a turned body docks if it is level on a quarter turn; { snap = true } rounds to the nearest one
```

* **A windmill:** `local m = assembly.lift(...)`, `m:set_spin(0, 0, 1, 25)`. A turntable: `a:set_spin(0, 1, 0, 30)`. An arm that swings round its shoulder: `a:set_pivot(0.5, 0.5, 0.5)` then spin.
* **A spin stops itself** when the turning body meets something solid: `assembly.poll()` then reports `{ kind = "blocked", axis = "spin" }`. (`collides = false` makes it pass through.)
* **Players** standing on a spinning body are carried round its pivot; a blade swinging into a player pushes them ahead of it (same `pushes` option as before). They do not turn their view with it.
* **`a:rotate(n)` (quarter turns)** is for bodies at rest: it refuses while the body is freely turned or spinning (the message says so). `set_rotation(0, 0, 0)` first.
* **Joined players** are told the orientation, pivot and spin, keep the body turning by themselves between messages (a pose a second corrects them), and ease to the server's word.
* **Saved with the world** by `lualib/assembly_persist.lua` (orientation, pivot, spin); a body that is spinning is not re-saved every second.

## What is approximate
While a body is turned its collision is a set of world-aligned boxes cut from its blocks in halves (so corners of a turned block stick out by up to ~0.2 block). A body at rest on a
quarter turn has exact boxes. A player standing on a *tilted* deck stands on those boxes, so a slanted deck is stepped, not smooth. Not done: turning the player's view with a turntable,
mobs and dropped items being carried or pushed (players only, as before), a hit-ray against the turned blocks (clicking a block of a turned body), culling of a turned body at the screen edge.

## Checked
On a Linux server and a joined Linux client (software OpenGL): angles round-trip (including negative and past 90 degrees pitch within range), a free 90 degree turn docks exactly like `rotate(1)`,
a 90 deg/s spin is 180 degrees after 2 s, a wall in the way stops the spin and reports `blocked / spin`, an odd angle refuses to dock and `snap` docks it, a player on a 30 deg/s turntable stays at
radius 2.00 and height 2.00 while the angle advances, four windmills spin on screen and the client keeps them turning between server poses. Not checked: Windows / Vulkan drawing, a slow connection,
save and load of a spinning body, many large bodies at once.
