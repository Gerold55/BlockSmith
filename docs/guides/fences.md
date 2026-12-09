# Fences, walls and iron bars (mods/fences)

Four wooden fences and gates (oak, birch, spruce, jungle), cobblestone and stone-brick walls, and iron bars. All are model blocks that reach out to what they join (`connect_model`, see MODDING.md "Models that join their neighbours").

| Block | Recipe (workbench) | Joins |
|---|---|---|
| `fence_<wood>` | 4 planks + 2 sticks -> 3 | solid blocks, fences, gates, walls |
| `fence_<wood>_gate` (+ `_gate_open`, not in creative) | 2 planks + 4 sticks -> 1 | fences |
| `wall_cobble`, `wall_stonebricks` | 6 blocks -> 6 | solid blocks, walls, fences, bars |
| `iron_bars` | 6 iron ingots -> 16 | solid blocks, bars, walls |

- **You can't jump over them.** New block property `collision_height` (with `collision_box = true`): `1.5` makes the block's own box 1.5 tall for walking, jumping and mobs (the part above the cell comes from the block below, `api/BlockShape.h` `worldBoxes`). Fences, gates and walls use 1.5, bars 1.0.
- **Gates** swap between two blocks (closed and open) on right-click, keeping which way they face (`rotation = "facing"`).
- **Your own:** `fences.register_fence("mymod:fence", { texture = "x.png", description = "...", hardness = 2 })` (also registers the gate), `fences.register_wall(...)`, `fences.register_bars(...)`. Labels: fences `joins = "fence"`, walls `"wall"`, bars `"pane"`.
- Textures: `tools/make_textures.py` (iron bars sheet and the inventory pictures).
- **Checked in the real client:** the blocks register; a row of fences with a gate, a corner, a stacked fence, walls, bars next to stone all drew and joined (screenshots); the four recipes are found at the workbench. **Not checked:** that you really can't jump a fence (the push I used to test it did not move the player at all, so the test says nothing), the gate's click toggle, bars thickness against Minecraft's, walls growing taller posts when another wall is above, servers, Windows/OpenBSD. The engine change (C++) was built on Linux only.
