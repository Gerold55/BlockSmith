# Sky particles (meteors, storms, far-away effects)

Normal particles are small world-space pictures that share the world's fog and one 6000-particle budget. That is right for sparks and
smoke, but wrong for something hundreds of blocks away: it is fogged out at the edge of the view distance, shrinks below one pixel,
and stops spawning whenever rain or snow has used up the budget.

Add `sky = true` to any particle (`particles.spawn`, `add_spawner`, `particles.register` / `emit`):

| What | Sky particle |
|---|---|
| Fog | none: still visible past the view distance |
| Brightness | always full (like `glow`) |
| Budget | its own 3000, so weather cannot starve a meteor trail |
| Size | never smaller than `min_pixels` (default 2) on screen; `size` up to 64 blocks; `velocity` up to 600 |
| Settings > Particles | "Decreased" keeps 70% of them, "Minimal" 15% (normal particles: 50% / 15%) |
| `particles.emit` reach | 300 blocks by default (normal: 64); `near` up to 512 |

`particles.line{ from = {x,y,z}, to = {x,y,z}, step = 0.5, ...same fields as spawn }` puts one particle every `step` blocks
along the line (at most 400 per call): a fast meteor leaves an unbroken trail instead of one puff per frame.

```lua
-- a meteor: call every frame with where it was and where it is now
particles.line{ from = last, to = now, step = 2, texture = "flame.png", size = 3, size_end = 0.2,
                life = 4, glow = true, collide = false, sky = true, min_pixels = 3 }
```

Cost: nothing for games that do not use it. Sky particles are drawn in a second pass only when at least one exists
(one more draw call); the per-particle work is one extra distance and multiply.

Rain and snow near the player should keep using `sky.set_precipitation` (it is drawn by the engine around the camera, not as
particles). For a storm in the distance use `sky = true` particles or the sky layers, not thousands of ordinary particles.
