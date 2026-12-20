# Safe spawn (v64)

A player whose spawn would be in water, lava, a lake's bed, on a tree top or on a hazard is put on the nearest safe piece of land instead.

* **Where it applies:** a dedicated server's spawn (new players and `/respawn` without a bed or spawnpoint), a new singleplayer world's first placement, and a
  joiner of a hosted world with no saved position. A saved position (you log out and in again) is left exactly as it was; so are beds and /spawnpoint.
* **What is safe:** the topmost solid thing in the column is a walkable block that is not a fluid, not leaves and not a hazard (lava, fire, cactus, magma ...),
  with two free cells above it, and the columns two blocks to each side are safe too (no one-block islands, no lake rims). If the wanted column is already
  safe nothing changes, apart from a block or two of sideways shift when it sits right on an edge.
* **The search:** rings grow outwards from the wanted place; the nearest safe cell wins (up to 96 blocks on a server, 80 in singleplayer; far out every third
  cell is looked at). A server loads the chunks it reaches. The singleplayer client only sees loaded chunks, so it looks again each frame while more arrive.
  If nothing safe is found (an ocean world) the old placement is used.
* **Switch:** `engine.set_safe_spawn(false)` / `engine.get_safe_spawn()` (game / singleplayer); a dedicated server: environment variable `BS_SAFE_SPAWN=0`.
* **For code:** `safespawn::find(world, x, z, radius[, ensureChunkCallback])` in api/SafeSpawn.h.

Checked (Linux): a dedicated server with the spawn flooded 4 deep over a 29 x 29 area; the player teleported into it and respawned landed on grass about 11
blocks away, on solid ground with air at feet and head. Not checked: the singleplayer first-placement path and the joiner path in game (they compile and use the
same search), Windows / Vulkan, an all-ocean world.
