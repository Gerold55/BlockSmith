# Scaffolding and climbing (`mods/scaffolding`)

**Scaffolding** looks like Minecraft's: a 2-pixel bamboo lattice plate on top and four thin legs with nothing between them (no braces). You walk through the frame and stand on the plate.

- **Craft:** 6 sticks + 1 string makes 6 (sticks in the left, right and bottom two rows, string top middle).
- **Place:** like any block. Stack them upwards or sideways to build towers and platforms. Breaking one is instant and gives it back.
- **Climb:** walk into it. Hold **Space** or **W** to go up (4 blocks per second), **Shift** to hold on, nothing to slide down (never faster than 3 b/s, as in Minecraft). Climbing over the top puts you on the plate; **Shift** while standing on it sinks you back into the frame.
- Villager builders put scaffolding around a house while they build it and take it down afterwards.

Not done yet (compared with Minecraft): scaffolding does not collapse when it has no support, and you can't place it from a distance by right-clicking its top.

## For modders: `climbing`
```lua
climbing.register("mymod:rope")     -- the block can be climbed exactly like scaffolding
climbing.is_climbable("scaffolding") --> true
climbing.speed = 4.0                 -- blocks per second going up
climbing.slide = 3.0                 -- blocks per second going down when you let go
```
The block should have no collision box (or a thin one at the top, as scaffolding does) so you can enter its cell. The library runs in the game of the player who is playing (singleplayer, LAN host): it reads their keys with `engine.player_input` and moves them with `engine.set_player_position`, switching their gravity off while they cling (`engine.set_player_physics`).
**Limits:** on a dedicated server a joined player's movement is checked by the server, so climbing is not applied there yet. That needs a server-side version.

Files: `mods/scaffolding/init.lua`, pictures made by `tools/make_assets.py`.
