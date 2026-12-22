# Render tests

* `greedy_equivalence.sh` - greedy meshing must not change the picture (renders a fixed scene with and without it and compares the pixels).
* `scene_probe.lua` - the Lua probe it uses: creates a fixed-seed world, parks the camera, freezes the clock, prints `[SHOT] scene 1`.
* `walk_probe.lua` - walks 12 blocks/second across new terrain for 50 s so chunk meshing keeps happening; use it with `BS_PROFILE=1`
  (see docs/guides/profiling.md): append it to `mods/base/init.lua`, run, then put `init.lua` back.
