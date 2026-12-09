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


## The sky itself (palette, nebula, vortex)

A look can also change the **sky** with a `sky` field, handed to `sky.set_palette`, `sky.set_nebula` and `sky.set_vortex` while the look is on (and cleared again on leaving). It snaps; it does not fade. Nothing about it is built into the engine: it is all parameters, so any mod can make its own sky.

```lua
skycolors.register_dimension("rift:rift", {
    fog = {0.36, 0.24, 0.60}, sun = {0.75, 0.55, 1}, ambient = {0.85, 0.72, 1}, ambient_intensity = 1.6, min_light = 0.4,
    sky = {
        palette = { zenith = "#0f0830", mid = "#3a1a78", horizon = "#7a5cc0", below = "#1c1040" },
        nebula  = { strength = 0.6, colors = { "#8a3df0", "#2fb5c4" }, scale = 1, speed = 1 },
        vortex  = { strength = 1, direction = 30, elevation = 38, size = 26, colors = { "#8a2be2", "#ff7be8" }, spin = 1 },
    },
})
```
Without the skycolors mod you can call `sky.set_palette` etc. yourself (see the sky API in the modding guide). Tip: leave the `tint` out of a look that sets a palette - the palette already is the sky's colour.

### Picture layers

`sky.layers = { ["id"] = { texture = "textures/x.png", mode = "dome" | "sprite", ... } }` inside a look's `sky` field hands pictures to `sky.set_layer` (set once when the look comes on, removed when it goes). A dome is a painted sky wrapped round you; a sprite is a moon, planet or vortex you drew. All the fields are in the modding guide under `sky.set_layer`.
