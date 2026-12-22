# Kinetics: rotational power for machine mods

`lualib/kinetics.lua` is the layer a Create-style mod stands on: shafts, cogwheels, gearboxes, cranks, water wheels, motors and the machines they drive.
It works out **who turns how fast** and **whether the network can carry its load**; what a part then does (press, saw, belt, spinning picture)
is your mod's job. It is a new library: no existing API changed.

```lua
local kin = require("kinetics")
kin.register("mech:shaft_y",  { links = kin.shaft("y") })                      -- an axle along y
kin.register("mech:cog_small",{ links = kin.cog("y", 8) })                     -- 8 teeth, turns about y, meshes with cogs beside it
kin.register("mech:cog_large",{ links = kin.cog("y", 16) })                    -- meshing with the small one: half speed, other way
kin.register("mech:gearbox",  { links = kin.corner("x", "y", true) })          -- a right-angle turn that reverses
kin.register("mech:crank",    { links = kin.shaft("x"), source = { speed = 32, capacity = 1024 } })
kin.register("mech:wheel",    { links = kin.shaft("z"), source = function(pos) ... return { speed = 16, capacity = 2048 } end })  -- live source
kin.register("mech:press",    { links = kin.shaft("x"), stress = 8,
                                on_speed = function(pos, speed, net) ... end })   -- called when this part's speed or the network's state changes
kin.start()                       -- server side: watches block_placed / block_broken, refreshes live networks, finds parts after a load
```

* **Speed** is signed turns per minute. **Capacity** (sources) and **stress** (consumers, impact = stress x |speed|) are Create's idea: more load than capacity and the
  whole network stops (`net.overstressed`); two sources or a loop of gears that disagree jam it (`net.jammed`). Capacities of sources turning the same way add up.
* **Links** say which neighbours a part passes the turning to; a link only counts when the neighbour links back. A cog's side links *mesh* (ratio = teeth ratio, direction flips) only with a cog on the same axis.
* **Animated parts:** add `animate = true` to a part and its (model) block turns with its speed, in every player's game: see [block_animation.md](block_animation.md).
* `kin.speed_at(x,y,z)`, `kin.network_at(x,y,z)`, `kin.dirty(x,y,z)`, `kin.track/untrack`, `kin.set_source/clear_source` (a hand crank somebody is turning).
* `kin.solve(get_node, x, y, z)` is the pure solver (no engine): used by `tests/kinetics_test.lua` (24 checks).

Checked: the solver by the stand-alone tests; the in-world layer on a real server (a crank, three shafts and a press placed with `engine.set_block` solved as one network of 5,
the press got speed 20 and load 100 of 500). Not yet checked: parts found again after a save/load via random ticks, multiplayer, big networks under load.
