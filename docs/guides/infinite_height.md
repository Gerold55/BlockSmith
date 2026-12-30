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
* Bands are created where something writes, or by a band generator (phase 4, below).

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
- **Light:** (v66: flat) now lit per band, see Phase 3.
- **Not in bands yet:** block models (`model =`), mirrors, block text/data, (players editing above/below the world works since v68), falling blocks, fluids.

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


## Phase 3: players edit bands, bands are lit, far bands are not drawn (v68)

- **Editing:** the server's reach checks no longer refuse y outside 0..255. A player can place and break blocks at any height within reach
  (`engine.player_set_block` too); `can_edit_block`, game modes and spawn protection apply as usual. The edit creates the band on demand.
- **Light (per band):** `api/BandView.h` works light out for each band view: sky light falls straight down through the band wherever the band is at or
  above y=0 and no band above holds an opaque block in that column (so a roofed hut in the sky is dark inside); sky and the three block-light colours
  (torches, lava, anything with `light`) spread sideways and down, losing 1 per block, and water / leaves dim sky light as in `Light.h`. Bands below 0 get
  no sky light. Limits: light does not cross a column's border between band views, and light does not flow between two bands (a lamp at the very top
  of a band does not light the band above).
- **Distance:** a band mesh is drawn only within the view distance (sideways and up/down, plus half a band), so a tower far above or below costs nothing.
- **Verified (Linux, dedicated server + joined client, software GL):** `player_set_block` at y=302 and 303 succeeded and read back; at y=900 (out of reach)
  it was refused; a sealed stone hut at y=300 with a torch inside was dark with warm light near the torch (before: bright flat sky light).
- **Not verified:** Windows / Vulkan; performance with many bands; fall damage and block text/data above 255 (phase 4).


## Phase 4 (first part): band mapgen and falling blocks (v69)

```lua
structure.register_band_generator(min_band, max_band, function(chunk, cx, cz, band, dimension, seed)
    -- `chunk` is a scratch chunk: y 0..255 is this band's own height (band 1 = world y 256..511, band -1 = y -256..-1).
    -- Place blocks with chunk:set_block(x, y, z, id) as in generate_chunk. An empty result stores nothing.
end)
```

Runs once per band in the range for every NEW chunk, after the terrain, caves and `register_on_generated` callbacks, on the generator threads. At most 64 bands per
generator; band 0 is skipped (that is the normal terrain). Chunks that already exist are not touched. The bands are saved with the chunk and sent to joined players like any others.

**Falling blocks** (sand, gravel, anything with gravity) now fall across y=0 and y=255 and land on bands above/below. A column falls only as far as the lowest band it has
(so the void below a world with no bands under it still stops a falling block at y=0, and nothing falls forever).

Verified (Linux, dedicated server + client): a generator for bands -1..2 put stone at y=266 and y=-6 in new chunks and `engine.get_block_name` read them back; sand set at y=310
and y=520 fell and landed at 301 and 302 on a stone at y=300.

Still open in phase 4: fluids, ABMs, weather, structure placement and safe spawn across bands, fall damage.

## Phase 4b: block text and data at any height (v70)

`engine.get_block_text / set_block_text / edit_block_text` and `engine.get_block_data / set_block_data` now work at any y (signs, chests, mod data above 255 or below 0). They are
kept per chunk with the band in the key, go when the block there is replaced, and are saved in two new chunk sections (`TXTB`, `BDTB`: an i32 band, then the usual entries with the local y).
Old saves and old readers are unaffected: height 0..255 still uses `TEXT` / `BDAT`. Text is sent to joined players with the chunk like any other.

Verified (Linux dedicated server): text and data set at y=300 and y=-20 read back, vanish when the block is replaced, and survive stop + restart.
Not tested: a joined client reading band text/data from the chunk packet (same writer/reader as the save), signs drawn above 255 on screen.

## A deeper main world (v71)

`world.set_height(min_y, max_y)` (see docs/MODDING.md) makes the bands inside that range part of the normal world: they are
generated with the chunk, lit together with y 0..255, meshed like it, and fluids, mobs, spawning and the void follow
`world.minY()`. The "not done yet" notes above about lighting between bands do not apply inside the game's range.
