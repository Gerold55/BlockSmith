# Scaffolding and climbing (`mods/scaffolding`)

**Scaffolding** looks like Minecraft's: a 2-pixel bamboo lattice plate on top and four thin legs with nothing between them (no braces). You walk through the frame and stand on the plate.

- **Craft:** 6 sticks + 1 string makes 6 (sticks in the left, right and bottom two rows, string top middle).
- **Place:** like any block. Stack them upwards or sideways to build towers and platforms. Breaking one is instant and gives it back.
- **Climb:** walk into it. Hold **Space** or **W** to go up (4 blocks per second), **Shift** to hold on, nothing to slide down (never faster than 3 b/s, as in Minecraft). Climbing over the top puts you on the plate; **Shift** while standing on it sinks you back into the frame.
- **Build up:** right-click a scaffolding with scaffolding in hand and the new one goes on the **top of that column** (up to 7 along), so you can keep clicking to build upward, even from inside it. Right-click the **top face** and it goes out along the way you look. **Sneak** and click to place against the face you aimed at, like any block.
- **Support:** like Minecraft, scaffolding must be held up. One resting on a solid block is held; one above a held one is held; one beside a held one is held up to 7 blocks sideways from the ground. **Break the bottom of a tower and everything it was holding collapses** (each piece drops as an item in survival). Breaking the block under a tower does the same. `climbing`-style API: `climbing.settle(x, y, z)` (call it after taking a block away at x, y, z), `climbing.max_distance = 7`.
- Villager builders put scaffolding around a house while they build it and take it down afterwards.

Not done yet (compared with Minecraft): collapsing scaffolding drops items straight away instead of falling as blocks.

## For modders: `climbing`
```lua
climbing.register("mymod:rope")     -- the block can be climbed exactly like scaffolding
climbing.is_climbable("scaffolding") --> true
climbing.speed = 4.0                 -- blocks per second going up
climbing.slide = 3.0                 -- blocks per second going down when you let go
```
The block should have no collision (`walkable = false`) so you can enter its cell. Scaffolding itself has none either: like Minecraft's it is solid only when you are *above* it, which a fixed collision box can't express, so `mods/scaffolding/init.lua` is its floor: when your feet come down on the top of a scaffolding cell you rest on the plate, **Space** jumps off it, **Shift** sinks you into the frame, and walking off its edge makes you fall. Mobs and dropped items do not stand on the plate yet. The library runs in the game of the player who is playing (singleplayer, LAN host): it reads their keys with `engine.player_input` and moves them with `engine.set_player_position`, switching their gravity off while they cling (`engine.set_player_physics`).
**Limits:** on a dedicated server a joined player's movement is checked by the server, so climbing is not applied there yet. That needs a server-side version.

Files: `mods/scaffolding/init.lua`, pictures made by `tools/make_assets.py`.

## Collapse order and the top plate

When a scaffolding loses its support, the pieces it held come down **one by one from the bottom to the top**, `climbing.collapse_delay` seconds apart (default 0.12; set 0 for all at once). Each piece drops as an item. Climbing out over the top puts you on the plate automatically.

## Entities that climb (new)

Any entity can climb scaffolding, ladders and everything registered with `climbing.register`: set `entity.climb = { to = y }` (the height its feet should reach) and clear it with `entity.climb = nil`. While it is inside a climbable cell it rises or sinks at `climbing.entity_speed` (3 blocks/s) and holds on; at the top it rests on the scaffolding plate (plates have no collision, so the code holds the entity up). Runs where the world is decided (single player, hosting). Village builders use it: they climb the corner pole for high work and climb down before the scaffolding is taken away.

