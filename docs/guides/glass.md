# Glass, panes and Connected Glass

Craft & Ruin has **Glass** (`glass`) and **Glass Pane** (`glass_pane`), both using the frame picture `cw_glass.png`
(an opaque 1-pixel border around a clear middle).

| What | How |
|------|-----|
| Glass | smelt Sand in a furnace (blacksmith mod); breaking it gives the block back |
| Glass Pane | 6 glass in two rows of three -> 16 panes. A thin sheet that reaches towards glass, panes, walls and solid blocks |

## Settings > Video > Connected Glass

Off (default): every glass block shows its own frame. On: the frame is drawn only round the edge of a whole wall,
window or dome; the sides where two glass blocks touch lose their border. Turning it on or off re-meshes the world.
It is the player's choice only (mods can't switch it) and is saved as `connected_glass = 0|1` in settings.txt.
Panes are models, so they keep their picture either way.

## Making your own connecting glass

```lua
engine.register_block("mymod:green_glass", {
    texture = "green_glass.png", description = "Green Glass",
    transparent = true, connected_texture = true,
})
```

`connected_texture = true` makes the engine build 16 variants of each face picture when the block is registered
(one per combination of left/right/top/bottom neighbour; 16 extra texture layers per picture). The frame can be
any thickness: the engine measures how wide the opaque left edge is on the middle row and clears that strip on every
side that touches the same glass (or any other `connected_texture` block). A corner is cleared only when both of its
sides are joined. Only full cubes use it; a block that turns (`rotation`) or a model keeps its normal picture.

Engine pieces: `g_ConnectedGlass` and `g_ConnectedBase` (GraphicsOptions.h), `makeConnectedLayers` and
`clearConnectedEdges` (EngineCore.h), the choice per face in `ChunkMesh.cpp`.

## Thin sheets (`pattern = "sheet"`)

A block with `pattern = "sheet"` is drawn as a thin panel (2/16 thick) in the middle of the cell, on both faces, blended like glass, with
the block's picture; an animated strip works (`animation = { frame_time = 0.12 }`). Meta 0 runs along x, meta 4 along z. The Rift portal uses it.
Give it a `selection_box` and `walkable = false` if you want to walk through.

## How a pane is built (Minecraft's geometry)

`mods/core_blocks/panes.lua` builds a pane the way Minecraft's multipart models do, from three pieces chosen by which sides join (bit 1 north, 2 east, 4 south, 8 west):

- **Arm** (`<name>_arm`, the engine's `connect_model`): a 2-pixel-thick sheet from the block edge to the *centre* (z 0..8), a long face on each side and a thin rim on top. It has no end face (the end sits against the neighbour; a face there would show as a bar across the join). Arms of a straight run meet exactly at the centre, so the run is one unbroken sheet.
- **Centre** (`<name>_post_<mask>`, `connect_center_models`): the top rim of the 2x2 post plus only the post faces still open. Each of the post's four sides is two 1-pixel halves; a half is drawn only if its own side has no arm and the arm next to that half is missing too. Result: a lone pane is a small post, a straight run shows no post, a corner gets two 1-pixel strips that close the outer corner, a T or a cross shows nothing extra.
- Faces show only the clear middle of `cw_glass_pane_plain.png` (columns 4..12), so a run has just a thin rim at the top and bottom and no frame bars at the block joints.

Chunk meshing is not involved: panes are model blocks drawn in the see-through pass.
