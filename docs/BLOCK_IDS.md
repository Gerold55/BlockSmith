# 16-bit block ids

Block ids were one byte (255 blocks at most). They are 16 bits now: **up to 65,535 kinds of block**, the same range as Luanti.

What changed
- `BlockId` (Types.h) is the type for a block's id. Storage, the registry, the world, light, meshing, fluids, structures, regions, the hotbar,
  particles and the server all use it. Tables that were `[256]` are sized by the registry.
- Saves: a chunk file is version 2 (u16 ids in the palette and the runs). Version 1 files still load; a chunk is rewritten as version 2 when it is saved.
  Saves were already keyed by block NAME, so mods can come and go as before.
- Network: protocol 12 (the region palettes use u16 indices). Block edits, chunks and falling blocks already used names / the chunk format.
  Server-sent definitions and files: one file up to 64 MB, up to 20000 files per server (it was 16 MB / 4000).
- Textures: the block texture array is now up to 8192 layers (what the graphics card allows; it was capped at 1024).
- Lua: nothing changes for mods (blocks are used by name). `engine.get_block_id(name)` can return numbers above 255.
- Memory: a loaded chunk's block array is 128 KB instead of 64 KB.

Not changed
- Metadata (`meta`, 8 bits per block) and mods per server (256).
