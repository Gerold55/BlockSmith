
## Saving (v56)
`require("assembly_persist").enable()` (the patcher adds it to `mods/base/init.lua`) keeps every assembly with the world:
blocks (signs and all), position, speed and tag. They are written every few seconds when something changed and when the server stops,
and come back about two seconds after the world starts. Only the world the game runs in (not other dimensions yet); blocks the game no
longer has come back as air; `a:turns()` starts again at 0 (the blocks are already turned). Edits made with `a:set_block` that change
nothing else are saved at the next stop or move. Test: `tests/assembly_persist_test.lua`.
