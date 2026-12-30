# World fluids as a capability

`world_fluids` (`lualib/world_fluids.lua`) shows the water and lava of the world (and any `engine.register_fluid` fluid) as the
`fluid` capability of [capabilities](capabilities.md), so a pump, pipe, tank or bucket mod can take from and pour into the world.

```lua
local wf = require("world_fluids")
wf.at(pos)                    -- { fluid = "water", source = true, level = 0, amount = 1000 } or nil
wf.scoop(pos, simulate)       -- "water": a source block was taken out of the world
wf.pour(pos, "lava", simulate) -- true: a source was put there

local lake = capabilities.get(pos, "fluid")       -- a water/lava block is a tank with one tank
local tank = capabilities.get(tank_pos, "fluid")
capabilities.transfer.fluid(lake, tank, 1000)      -- a pump: one bucket from the lake into the tank
capabilities.push(tank_pos, "fluid", { rate = 1000, sides = { "up" } })     -- the tank pours out (needs wf.pourable(true))
```

Rules (the same as the buckets): a source block is exactly one bucket (`capabilities.BUCKET` = 1000 mB).
* **Drain** takes a source and only a whole bucket at a time; the block is removed. Water refills by itself (the engine's `infinite`
  rule). Flowing fluid shows an amount for display and cannot be drained.
* **Fill** puts a source into air, a plant or flowing fluid, a whole bucket at a time. Lava on water etc. is the engine's own
  `engine.register_fluid_reaction`.
* **Air is not a tank** until you turn it on: `wf.pourable(true)`. (Otherwise every empty block next to a pipe would look like a tank.)
  More "empty enough" blocks: `wf.extra_pourable["tall_grass"] = true`.

It is an ordinary provider (`capabilities:world_fluid`, priority -200), so you can `override`, `wrap` (e.g. a pump that only
works for water) or `disable` it at any time. It works where the rules run; on a joined client the capability returns nil.
Test: `tests/world_fluids_test.lua`.

## Flow that carries creatures and items

A fluid can push whatever stands in its flowing cells, downhill along the flow. It is off until a game asks for it:

```lua
engine.set_fluid_push("water", 1.39)                                -- blocks per second
engine.set_fluid_push("lava", 0.47, { ["mymod:deep"] = 1.39 })      -- and another strength in one dimension
```

It returns false if no fluid has that name, and 0 turns it off again. Still water (no difference in level around it)
pushes nothing. It moves entities, dropped items included, not players.
