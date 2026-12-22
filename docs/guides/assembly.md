# Assemblies: blocks that move as one thing

An assembly is a set of blocks that left the world and now travels as one body: a boat, a lift, an airship, a rocket.
Everyone in the world sees it move, players stand on it, bump into it and ride it. Engine code is header-only
(`api/Assembly*.h`); the Lua API is additive: nothing existing changed.

## Make one (only where the world runs: a server, a LAN host, single player)
```lua
local a, why = assembly.lift({x1,y1,z1}, {x2,y2,z2}, { tag = "boat" })   -- the blocks in a box become one thing
local a, why = assembly.lift_cells({ {x,y,z}, ... })                    -- only those cells (see lualib/glue.lua)
local a, why = assembly.create(structure, x, y, z)                      -- from a structure
```
## Use it
```lua
a:set_velocity(2, 0, 0)     -- moves by itself, stops against what it hits
a:move(dx, dy, dz)          -- one move now -> whole, mx, my, mz
a:rotate(1)                 -- quarter turns, clockwise from above; stairs/doors/logs turn with it
a:teleport(x, y, z)         a:dock()  -- set it down into the world again (fails if blocks are in the way)
a:block(lx,ly,lz)  a:set_block(lx,ly,lz,"name")  a:structure()  a:remove()
assembly.list()  assembly.get(id)  assembly.at(x,y,z)  assembly.count()
```
Joined players can read (`list/get/at/count`, `a:position()` ...) but not change anything.

## Limits (v1, honest)
* Axis-aligned: free movement, quarter-turn rotation only. No tilting/banking yet.
* A player standing on it is carried; in the air (jumping) they are not. Players are not yet pushed by it when it moves into them.
* Light on the client is full sky (an assembly in a cave looks bright).
* Not saved: assemblies vanish when the server stops. Dock them (`a:dock()`) or save `a:structure()` yourself first.
* 64 assemblies per world, 262144 blocks each, speed capped at 120 blocks/s.
* Network: opcodes 100-102 (older games ignore them; they will just not see assemblies).
* Per-dimension gravity already exists (`world.dimensionType().gravity`): no new engine field is needed for planets.
