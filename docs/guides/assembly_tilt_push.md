# Assemblies: pushing and tilting (v58)

## Pushing
An assembly that moves into a player pushes them ahead of it (its own motion decides the side); one that is not moving lets them step out by the nearest side.
Standing on its top is not "inside". Turn it off per assembly: `a:set_option("pushes", false)` (it then passes over/through players), or for all new ones:
`assembly.defaults({ pushes = false })`. Limits: a player pushed against solid blocks is not crushed or hurt (a game can listen to `assembly:blocked` and decide);
mobs and dropped items are not pushed yet (players only).

## Tilting (drawn only)
```lua
a:set_tilt(pitch, roll)   -- degrees: pitch about the world X axis, roll about the Z axis, through its centre
local pitch, roll = a:tilt()
```
The tilt is sent to joined players and eased there. It is what you SEE: collision, standing, pushing and docking still treat the assembly as upright blocks.
A ship that banks, a rocket that pitches over, a door that swings: fine. Players do not slide on a tilted deck. `a:dock()` sets it down upright.
