# Assemblies: the engine gives the mechanism, your game decides

Nothing here is a mod and nothing is forced on a game. Every behaviour below is off, neutral or yours to set.

## Rules (per assembly, or the default for new ones)
| rule | default | meaning |
|---|---|---|
| `solid` | true | players/mobs stand on it and bump into it; false = they pass through |
| `carries` | true | a player standing on it is carried along; false = it slides out from under them |
| `collides` | true | it stops on the world's blocks; false = a ghost that passes through terrain |
| `gravity` | 0 | blocks/s^2 pulling it down while it moves by itself (a planet, a ship's own gravity; negative lifts) |
| `drag` | 0 | fraction of its speed lost per second (air, water, space = 0) |
| `max_speed` | 120 | blocks/s, never above 120 |
```lua
assembly.defaults({ gravity = 9.8, drag = 0.2 })                    -- what new ones start with (this world)
local a = assembly.lift(p1, p2, { tag = "ship", carries = false })   -- or per assembly, when made
a:set_option("gravity", 0)   a:option("gravity")                    -- change / read later (joined players hear about solid/carries/collides)
```
## Your own notes on an assembly (kept when saved)
```lua
a:set_data("pilot", "Ann")  a:data("pilot")  a:data_all()  a:set_data("pilot", nil)   -- text, 64 notes, 4096 characters each
```
## Events (the engine only tells; you decide)
```lua
require("assembly_events").enable()
events.on("assembly:blocked", function(e) if e.axis == "y" then --[[ landed ]] end end)   -- also assembly:created / :removed / :docked
```
Raw form: `assembly.poll()` -> list of `{ kind, id, axis }` since the last call.
## Saving is yours too
`require("assembly_persist").enable{ filter = function(a) return a:data("temp") == nil end, on_restore = function(a, saved) end, interval = 5 }`
Do not call `enable` and nothing is saved. Rules and notes are saved with the blocks.
