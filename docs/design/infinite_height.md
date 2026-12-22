# Truly infinite height (design; phase 1 built in v65)

Note (v65): the bands live INSIDE the (cx, cz) column (a sparse map in ChunkData), not as separate world-keyed chunks. That keeps loading, neighbours, networking and the
renderer column-based for phase 1; phases 2-3 give each band its own mesh and loading by vertical distance.

## Where we are (checked in the code)
* Sideways the world is infinite (chunks are keyed by integer cx, cz; the mapgen noise has no limit).
* Vertically it is one fixed column: `BlockId blocks[16][256][16]` + `metadata[16][256][16]` in `ChunkData`, `CHUNK_HEIGHT = 256` (`source/Types.h`), y 0..255.
* `CHUNK_HEIGHT` is used ~100 times: ~45 of them are "y < 0 || y >= CHUNK_HEIGHT -> out of the world" guards in the accessors (`World.cpp` 28, `Net.cpp`, `Entities.cpp`,
  `MultiblockLua.h`, `StructureAPI.h`, `AssemblyLua.h`, `Fluids.cpp`...), the rest are per-column loops (`Light.cpp`, `CaveGenerator.cpp`, `ChunkMesh.cpp`, `BlockModifiers.cpp`),
  the save/net format (`kChunkCells`, the header's height field), the renderer's culling box and `textKey` (y packed in bits 8..15+).
* Block storage is private to `ChunkData` and only ~14 lines touch the arrays directly (`ChunkData.cpp` 7, `Block.cpp` 6): the storage can change without a ripple.
* `ChunkData::neighbors[6]` has slots 2 and 3 (down/up) reserved and unused.

## Two ways
**A. Cubic chunks** (16 x 16 x 16 keyed by cx, cy, cz). Cleanest end state, but every system (storage, light, mesh, net, save, mapgen, renderer, ABMs) is rewritten around cubes.

**B. Bands (recommended).** Keep today's 256-tall chunk as a *band*: band 0 = y 0..255 (exactly what exists), band 1 = 256..511, band -1 = -256..-1, and so on without end.
Each band is an ordinary `ChunkData` with local y 0..255, keyed (cx, band, cz). All existing per-chunk code (meshing, light, saving, network, generation) keeps working per band.
The work is the seams:
1. **World storage and accessors:** `getBlockAt(loc)` picks band = floor(y / 256), local y = y mod 256; the "out of the world" guards go away. Empty bands are never allocated
   (reads give air; the first write or generation allocates one). Neighbour slots 2/3 link a band to the one below and above.
2. **Saves:** band 0 is written exactly as today (existing worlds load untouched); other bands get their own record. The header gains an optional band field (format version bump, old files still load).
3. **Light:** sky light enters a band from the band above (its bottom layer) instead of "the top of the world is open sky"; the topmost loaded band is open sky. Block light crosses
   band seams like it crosses side seams today.
4. **Meshing:** a face at a band's top or bottom looks at the neighbouring band (like the side faces look at the neighbouring chunk). Mesh origin gets a y offset; the renderer's
   culling box uses the band's origin instead of 0..256.
5. **Network:** chunk messages carry the band index (new message field, old clients of the same version never see bands because band 0 is unchanged). The client asks/loads bands
   in a sphere (vertical view distance a setting) instead of columns.
6. **Mapgen:** `generate_chunk(chunk, cx, cz)` keeps working and fills band 0 only (nothing changes for any game). New optional hook `generate_band(chunk, cx, band, cz)`; without it the
   engine fills by a setting `vertical_fill = { below = "stone", above = "air" }` (a game can make caves go on, or a sky world). `chunk:set_block` accepts any y of its band.
7. **Everything that scans y:** falling blocks, fluids, ABMs, weather, structures, assemblies, multiblocks, entities, `safespawn`, `groundHeightAt`: ask the world accessors and
   a vertical limit from the *loaded* bands, not a constant. `engine.get_world_height()`-style questions answer "unbounded" (a new function; nothing existing changes).
8. **Lua API:** no existing function changes name, arguments or behaviour. Calls that used to refuse y outside 0..255 now work (additive).
9. **Precision:** positions are floats; sideways the engine already goes far from the origin, so rendering is already relative to the camera/chunk origin. Practical limit
   ~ +/-1,000,000 blocks vertically (the same as sideways) unless the renderer is made fully camera-relative; coordinates themselves are 32-bit ints.

## Phases (each testable on the Linux harness: server + joined client)
0. Tests that pin today's behaviour (accessor round trips, save/load of band 0, light at the top) so nothing regresses.
1. Band storage + accessors + save format + dedicated server running with a band above and below (blocks written at y = -300 and y = 600 survive a save/reload).
2. Light and mesh seams + renderer: a tower 600 blocks high and a pit 300 deep look right (no seams, no black faces).
3. Network + client loading by band + vertical view distance.
4. Mapgen hook, default fill, docs; entities, fluids, falling blocks, ABMs, structures, assemblies, safe spawn.
5. Performance: empty bands cost nothing, unload bands far above/below, measure meshing time and memory against today.

Risks: light across seams (the most intricate part), fluid simulation and ABM scans that assume a floor, the Vulkan path (vertex data only; no shader change expected),
and saves (never rewrite band 0's format; test loading an old world first).

Not decided: how much of "infinite" the game wants below y 0 (solid stone forever is pointless; a game decides what lies there).
