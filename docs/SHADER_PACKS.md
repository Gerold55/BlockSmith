# Shader packs

A shader pack changes how the world looks: colour, glow, outlines and haze over the finished picture, and the way
water, waving plants and sun shadows are drawn. It works with every game and every mod, on both renderers (OpenGL and
Vulkan), and needs no rebuild.

The player picks one in Settings. It is their choice alone: mods, including a server's, can't switch one on.
The HUD and menus are drawn afterwards, so they stay sharp.

Shader packs made for Minecraft (BSL, Complementary and the like) don't load: they are written for a different engine.

## Where packs go

| Folder | Who sees it |
|---|---|
| `shaderpacks/<name>/` or `shaderpacks/<name>.zip` | every game |
| `games/<game>/shaderpacks/<name>/` | that game only (a game can ship its own looks; the player still picks) |

A `.zip` is unpacked into a folder of the same name the first time it is seen. To update it, delete that folder.

A game packed into a single release file (`tools/make_release`) doesn't find the packs in its own folder yet: ship
those as loose files in `shaderpacks/` beside the program.

## A pack

For an effect over the picture, two files are enough (the [world files](#the-world-water-waving-and-shadows) are optional).

`pack.conf`:

```
title = Night Goggles
author = You
description = Everything green.
version = 1.0
passes = effect.glsl
option.strength = Strength | 0 | 1 | 0.8
toggle.lines = Scan Lines | on
```

`effect.glsl`:

```glsl
vec3 effect(vec2 uv) {
    vec3 c = scene(uv);
    float l = dot(c, vec3(0.3, 0.6, 0.1));
    vec3 green = vec3(0.1, 1.0, 0.2) * sqrt(l);
    if (option_lines > 0.5) green *= 0.85 + 0.15 * sin(uv.y * screenSize.y * 1.6);
    return mix(c, green, option_strength);
}
```

You write only `effect` (and any helper functions above it). The engine adds everything else, so the same file works on
OpenGL and Vulkan. Don't write `#version`, `uniform`, `in`, `out` or `main`.

`uv` runs from (0, 0) at the bottom left to (1, 1) at the top right. Return the colour of that point, 0 to 1.

## What you can read

| Name | What it is |
|---|---|
| `scene(uv)` | the picture so far (what the pass before drew) |
| `original(uv)` | the picture before the first pass |
| `depthAt(uv)` | the raw depth value, 0 near to 1 far |
| `distanceAt(uv)` | how far away that point is, in blocks (the sky is about 500) |
| `screenSize` | width and height in pixels |
| `time` | seconds since the game started |
| `sunHeight` | the sun: 1 overhead, 0 at the horizon, below 0 at night |
| `rain` | 0 dry to 1 pouring |
| `underwater` | 0 above water to 1 under it |
| `option_<id>` | the player's value of one of your options |

The hand and held item are in `scene`. Where the first-person hand is, `depthAt` is 0, right up at the eye, so an effect based on distance does not draw the world behind it over the hand.

## pack.conf

| Line | Meaning |
|---|---|
| `title`, `author`, `description`, `version` | shown in Settings |
| `passes = a.glsl, b.glsl` | up to 4 files, run in order (default `effect.glsl`) |
| `lighting = low` or `high` | the pack needs the engine's sun shadows |
| `option.<id> = Label \| min \| max \| default` | a slider |
| `toggle.<id> = Label \| on` or `off` | a switch (`option_<id>` is 1 or 0) |

Up to 16 options and toggles. An id is letters, numbers and `_`.

## The world: water, waving and shadows

Add any of these files to a pack. A pack can have them with or without an `effect.glsl`. Each has one function, and the
options, `time`, `sunDir` (toward the sun), `sunHeight` and `rain` can be used in all of them.
`shaderpacks/lively_world` uses all three.

### waving.glsl

```glsl
// pos: the point in the world. kind: 1 water, 2 leaves, 3 plants, 4 tall stalks.
// top: 0 at the bottom of the block's picture, 1 at the top. height: the same, counted up from the ground for stalks.
// Return how far to move the point.
vec3 wave(vec3 pos, int kind, float top, float height) {
    return engineWave(pos, kind, top, height) * 2.0;      // the engine's own waving, twice as strong
}
```

Waving is on while such a pack is in use, whatever the Waving setting says. Move a point by where it is and the time
only, so two blocks that share a corner stay joined. Water should only move down.

### water.glsl

```glsl
// color: the water as the engine drew it (rgb, and how solid). pos, normal: the point and which way it faces.
// toEye: toward the camera. sky: the sky's colour as mirrored in that face.
vec4 water(vec4 color, vec3 pos, vec3 normal, vec3 toEye, vec3 sky) {
    if (normal.y < 0.5) return color;
    return vec4(mix(color.rgb, sky, 0.5), color.a);
}
```

It runs on flowing liquids whose picture is bluer than it is red, so lava is left alone.

### shadows.glsl

```glsl
// lit: how much of the sun reaches the point, 0 to 1. Change any of the three.
void shadows(inout vec3 sunColor, inout vec3 skyColor, inout float lit, vec3 pos) {
    lit = mix(0.4, 1.0, lit);                             // lighter shadows
}
```

The shadows themselves are the engine's sun shadows, so this needs Shaders Low or High. A pack with `shadows.glsl`
turns Low on while it is in use (the saved setting is not changed), and `lighting = low` or `high` in `pack.conf` asks
for it by hand. On a graphics card that can't run it, the shadows file does nothing and the rest still works.
Blocks cast these shadows; creatures, players and held items don't.

## When something is wrong

A pack that doesn't compile is not used: the game carries on, Settings says why, and the console shows the full message
with the line number in your file.

- Starting the game with the environment variable `BS_NO_SHADERPACKS=1` switches all packs off.
- Removing the `shader_pack` line from `settings.txt` does the same.
- A very heavy shader lowers the frame rate. The engine can't limit that, so loop sensibly.

## For game and mod makers

| Function | What it does |
|---|---|
| `engine.list_shader_packs()` | `{ {id, title, author, description, version, game, active}, ... }` |
| `engine.get_shader_pack()` | the chosen id (`""` for none), and why it isn't running (`""` if it is) |
| `engine.get_shader_pack_options()` | `{ {id, label, toggle, min, max, default, value}, ... }` |
| `engine.set_shader_pack(id)` | `true`, or `false` and the reason. Only from a click in Settings |
| `engine.set_shader_pack_option(id, value)` | changes an option. Only from a click in Settings |
| `engine.open_shader_packs_folder()` | opens the folder |

A game with its own settings screen uses these to add a Shader Packs page. The base screen already has one (Video).
Because the two `set` functions only work from a click, make option sliders set on click, not by dragging.

## Building

On Vulkan the engine compiles packs with [glslang](https://github.com/KhronosGroup/glslang), which CMake downloads
the first time it configures. `-DBLOCKSMITH_SHADER_COMPILER=OFF` leaves it out; packs then work on OpenGL only.
