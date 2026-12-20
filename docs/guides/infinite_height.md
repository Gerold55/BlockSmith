# Infinite height (v65, phase 1: storage)

Blocks can now exist at any y, not only 0..255. Nothing existing changes: y 0..255 is stored and saved exactly as before.

* **Lua:** `engine.set_block`, `set_block_meta`, `get_block_name`, `get_metadata` and everything built on the world's block accessors work at any y (-70000 and 123456 were tested).
* **Storage:** a chunk column keeps its 256 cells as "band 0". Any other y is in a *band* of 256 cells (band 1 = y 256..511, band -1 = y -256..-1 ...) that is only allocated when
  something non-air is put there. Reading where there is no band gives air. Memory per extra band is ~190 KB, paid only by columns that use it.
* **Saves and network:** a chunk with extra bands gets one extra section `BAND` in its file (and in the chunk the server sends); chunks without bands are byte-for-byte what they were.
  Old worlds load unchanged.
* **Chunk loading is still by column** (x, z): a column's bands load and unload with it.

## Not done yet (the next phases)
* Drawing: only band 0 is meshed and drawn. Blocks above 255 or below 0 exist, save and reload, but cannot be seen yet (phase 2: mesh and render bands, light across the seams).
* Block text and block data (signs, chests) still only work in band 0 (their saved position holds one byte of y).
* Mapgen only generates band 0; many scans (falling blocks, fluids, ABMs, weather, structures, assemblies) still stop at 0..255 (phase 4).
* Loading bands on demand by vertical distance (phase 3): today a column has a band only if something wrote there.

Checked (Linux, dedicated server + joined client): blocks and metadata at y = -1, 0, 255, 256, -257, -300, 600, 1000, 5000, -70000 and 123456 read back right, survived the
chunk being unloaded (the player sent 900 blocks away and back) and the chunk file contains the BAND section. The client joined and drew the normal world as before.
Not checked: Windows / Vulkan; loading an old world (the format is unchanged for chunks without bands; no old world was opened in this test).
Test: `tests/band_probe.lua`.

---

## Phase 2: drawing the bands (v66)

Blocks above y=255 and below y=0 are now **visible**. A column's bands are meshed one by one: the mesher is handed a *band view*
(`api/BandView.h`), a copy of the column whose own blocks are that band's, whose real neighbours above and below are shown to it as its
+1 and -1 band (so faces on the seam between two bands are culled like any other), and the mesh is drawn moved up by `band * 256`.
No shader, vertex format or Vulkan blob changed.

- `WorldRenderer` keeps `m_bandMeshes` keyed by (column x, column z, band). A column whose blocks changed is queued again; bands are meshed on the
  main thread, a couple of columns a frame (bands are rare).
- Clients: a block change above/below the normal range now reaches the client (`World::applyNetworkBlock` no longer drops it) and whole bands
  arrive with the chunk (`BAND` section, v65).
- **Light:** bands are not lit by the light engine yet. Bands at 0 and above are drawn with open-sky light, bands below 0 are dark. Edits in a band
  do not move light. (Phase 3/4.)
- **Not in bands yet:** block models (`model =`), mirrors, block text/data, players *editing* above/below the world from a client (the server's
  reach checks still refuse y outside 0..255 for players; mods can place anything with `engine.set_block`), falling blocks, fluids.

## Chunk tickets: mods that work across unloaded chunks (v66)

Applied-Energistics-style networks, mail routes and courier birds need chunks to keep running with nobody near. `api/ChunkTickets.h`:

```lua
chunks.force_load(key, x, z [, radius [, dimension]])   -- keep the chunks within `radius` (0..4, default 1) chunks of block x, z loaded and running
                                                        -- the same key again MOVES the ticket (a courier updates it every few chunks)
chunks.release(key)                                     -- true if there was one
chunks.list()                                           -- { {key=, dimension=, x=, z=, radius=}, ... }
chunks.is_forced(x, z [, dimension])                    -- is that chunk covered by a ticket?
```

A forced chunk is an ordinary loaded chunk: block updates, fluids, ABMs, machines (`on_tick`), furnaces and mobs there keep running, and its blocks and
block data can be read and written like next to the player. The ticket's dimension stays loaded too. Tickets are saved in the world's folder
(`chunk_tickets.txt`) and come back after a restart. Limits: 256 tickets (`BS_MAX_TICKETS`), radius 4.

How a mod uses it: a storage network keeps a ticket per controller/drive (`chunks.force_load("net:"..id, x, z, 0)`); a mail carrier moves its ticket
along its flight path and releases it on arrival. Nothing existing changed; the `chunks` table is new.
