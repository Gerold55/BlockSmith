# Sky Colours (mods/skycolors)

The colour of the sky, sunlight, shade and fog follows the **biome** you stand in and the **dimension** you are in, and fades smoothly when you cross a border (`skycolors.fade`, 5 s). Desert skies are amber, snowy ones cool blue, swamps greenish, the Rift violet.

```lua
skycolors.register_biome("desert", { tint = {1.0, 0.62, 0.22, 0.16}, sun = {1.0, 0.92, 0.62} })
skycolors.register_dimension("rift:rift", { tint = {0.6, 0.18, 0.95, 0.7}, fog = {0.34, 0.2, 0.62},
    sun = {0.75, 0.55, 1}, ambient = {0.85, 0.72, 1}, ambient_intensity = 1.6, min_light = 0.4 })
```
Fields (all optional): `tint {r,g,b,a}`, `sun {r,g,b}`, `ambient {r,g,b}`, `ambient_intensity`, `min_light`, `fog {r,g,b}`.
A dimension's look wins over a biome's; biomes are asked only in the overworld. The **fog** is special: the engine's own fog follows the time of day and can't be faded to, so a look with a fog snaps to it and `sky.clear_fog_color()` hands it back on leaving. Use `fog` for dimensions, a `tint` for biomes.
The weather mod mixes its own tint over this one (`weather.reapply_sky`). `skycolors.current()`, `skycolors.tint()`, `skycolors.look_for(dim, biome)`, `skycolors.set_enabled(false)` are there for other mods.
Shipped biome looks: desert, badlands, savanna, jungle, swamp, snowy_plains, snowy_taiga, taiga, dark_forest, mountains, ocean, deep_ocean, mushroom_fields. Test: `lua5.4 mods/skycolors/tests/skycolors_test.lua`.
