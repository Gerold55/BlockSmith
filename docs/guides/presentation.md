# Particles, sounds and animated textures

Everything you see and hear besides the blocks themselves. Three parts: the pieces that were already in the engine, and what this guide's libraries add.

| | Already in the engine | Added |
|---|---|---|
| **Particles** | `particles.spawn{...}`, `add_spawner`, `register_ambient`: drawn in each player's own game | **named types** (`particles.register`, JSON), and **`particles.emit`**: a server mod shows them to the players near a place |
| **Sounds** | `sound.play(file, opts)`, per-block footstep/dig/place sets | **named sound events** (`sounds.register`, JSON): variants, pitch range, volume group, subtitles; **`sounds.play`** from a server |
| **Animated textures** | `animation = { frame_time }` on blocks and items: world, hotbar, inventory, hand | **frame order and per-frame time**: `frames = { 0, 1, { 2, 0.4 } }` |

Why `emit` and `sounds.play`? Particles and sounds are made by each player's game, and on a server (or for a player who joined it) game mods do not run there. These calls send a small, checked message (data only: names and numbers, never code) to the players who should see or hear it.

## Particle types

```lua
particles.register("mymod:sparkle", { texture = "spark.png", life = 0.8, size = 0.12, size_end = 0.02, gravity = -0.5, glow = true, amount = 6 })
particles.register_json("particles/sparkle.json")      -- the same table as JSON; "name" inside names it
particles.get(id)  particles.has(id)  particles.list()  particles.override(id, { amount = 12 })
```

Fields are those of `particles.spawn` (`pos`, `velocity`, `acceleration`, `gravity`, `drag`, `life`, `size`, `size_end`, `color`, `color_end`,
`texture` or a list of frames, `block`, `glow`, `collide`, `bounce`, `amount`, `spread`, `velocity_spread`; emitters also `rate`, `time`, `follow_player`).

```lua
particles.emit("mymod:sparkle", { pos = {x, y, z} })                                  -- players within 64 blocks
particles.emit(id, { pos = pos, to = "Alex", near = 32, amount = 20, color = "#ff0000", dimension = "overworld" })
local e = particles.add_emitter(id, { pos = pos, rate = 10, time = 30 })  particles.remove_emitter(e)
particles.spawn("mymod:sparkle", { pos = pos })                                       -- in a player's own game: a named type, there only
```

Options you pass override the type's fields. `emit` returns how many players got it. On a server `particles.spawn` is absent on purpose (mods use it to tell "am I in a
player's game?"); use `emit`. A status effect can carry a particle: `effects.register(id, { particle = "mymod:sparkle", particle_every = 0.5 })`.

## Sound events

```lua
sounds.register("mymod:coin", { files = { "coin1", "coin2" }, gain = 1, pitch = { 0.95, 1.05 }, group = "effects", max_distance = 24, subtitle = "Coin chimes" })
sounds.register_json("sounds/coin.json")
sounds.play("mymod:coin", { pos = {x, y, z} })                  -- players within hearing distance (max_distance + 8)
sounds.play(id, { to = "Alex", gain = 0.5, pitch = 1.2 })       -- no pos: heard by `to` (default everyone)
sounds.override("mymod:coin", { files = { "my_own_coin" } })    -- change a game's sound without touching its mods
```

One file is picked each time (the server picks, so everyone hears the same one), with a pitch from the range. `group` is one of master, music, effects, ambient, ui:
the player's volume sliders apply. Sound files are looked up by name in the mods' `sounds/` folders (`.ogg` or `.wav`).

**Subtitles** (like Minecraft's captions): `sounds.set_subtitles(true)` in a player's game lists the last few sounds they hear. `sounds.on_played(function(id, info) end)` runs for each one (info: `file`, `pos`, `subtitle`), e.g. to draw a directional hint.

## Animated textures

```lua
engine.register_block("mymod:lamp", 1, 1, 1, "lamp_strip.png", nil, {
    animation = { frame_time = 0.1, frames = { 0, 1, { 2, 0.4 }, 1 } },
})
```

The picture is a vertical strip of square frames, top first. Without `frames` they play in strip order, each for `frame_time`. With `frames`, each entry is a frame number
(0 = top) or `{ number, seconds }` to show it longer: frames are repeated to fill the time (rounded to whole `frame_time` steps), up to 64 steps in all. A frame number past the end of the strip wraps round.
It animates everywhere the block is drawn: in the world, hotbar, inventory, the hand and dropped items.

**Interpolated frames** (Minecraft's `interpolate`): add `interpolate = true` to `animation` and the picture fades from each frame into the next
instead of jumping (`animation = { frame_time = 0.5, interpolate = true }`). The fade is done by the world shader on the base picture, so it
costs one extra texture read for such blocks only. The hotbar/inventory pictures drawn without that shader still step from frame to frame.

## Event sounds (server side)

`event_sounds` (lualib/event_sounds.lua) plays a registered sound event when something happens, for every player who is near, singleplayer included:

```lua
event_sounds.bind("mymod:cow_hurt", { event = "entity_hurt", kind = "cow", sound = "mymod:moo", group = "hurt" })
event_sounds.bind("mymod:chest_thunk", { event = "block_placed", block = "chest", sound = "mymod:thunk", gain = 0.5 })
```

Filters: `kind`, `block`, `when(e)`, `chance`, `cooldown`; `sound` may be a function. Bindings with the same `group` play only the first match.
Craft & Ruin binds a hurt and a death sound for every creature (stand-in recordings: override `sounds:creature_hurt` / `sounds:creature_die`).
Test: `tests/event_sounds_test.lua`.

## Effects that blocks make by themselves: `ambient_fx`

A torch flickers, lava pops, a lit furnace smokes. `particles.register_ambient` does this in each player's own game, so a player who **joined a server** saw nothing (their game runs none of your Lua). `ambient_fx` does it where the rules run: it looks at the blocks around every player once a second and starts a particle emitter *for that player*; only the particle type's name and a position travel. The emitter is removed when the block goes, the player walks off, or they leave.

Two more options: `needs_air_below = true` (only blocks with air underneath, e.g. leaves that can shed a leaf) and `when = function(x, y, z, name) ... end` (your own test, run on the server). Craft & Ruin uses both for falling leaves and ceiling drips, so those show for joined players too. **Rule of thumb for a mod that shows effects: call `particles.emit` (or `particle_effects.*`), never the raw `particles.spawn{...}` - the raw call exists only inside a player's own game, so on a dedicated server it is missing and nobody joined would see it.**

```lua
particles.register("mymod:candle_flame", { texture = "particle_flame.png", life = 0.6, size = 0.1, glow = true, collide = false })
ambient_fx.register("mymod:candles", {
    nodenames = { "candle", "candle_lit" },          -- exact block names ...
    match = "candle",                                 -- ... and/or every block whose name contains this text
    needs_air_above = false,                          -- true: only blocks with air on top (lava surface, furnace top)
    skip_local = false,                               -- true: leave the player of THIS game to particles.register_ambient
    emitters = { { type = "mymod:candle_flame", offset = { 0.5, 0.7, 0.5 }, rate = 4 } },   -- offset from the block corner
})
```

| Call | What it does |
|---|---|
| `ambient_fx.register(id, def)` | adds an effect (`id` is `mod:name`; `emitters` needs at least one `{ type, offset, rate, ... }`; extra fields are `particles.add_emitter` options) |
| `ambient_fx.get / has / list / override / disable` | the usual registry calls: change or silence another mod's effect, e.g. `ambient_fx.disable("core_blocks:lava")` |
| `ambient_fx.settings` | `{ range = 15, interval = 1.0, max_per_player = 40 }`: how far, how often, how many emitters one player gets (nearest blocks first) |

**Limits:** a box of 15 blocks sideways and 10 up and down around each player, one look per `interval`; at most `max_per_player` emitters each; a joined player's game keeps 64 emitters from all mods together. `match` needs the block list, which the server provides through `engine.list_blocks()`. Block names are looked up with `engine.find_blocks`, the box search the game already has (now on servers too).

**Craft & Ruin** uses it for torches (`core_blocks:torches`), lava (`core_blocks:lava`) and lit furnaces (`core_blocks:lit_furnaces`). They have `skip_local = true`: the player on the machine that runs the game keeps the richer local version, everyone who joined gets the server version.

**Sounds the same way:** doors (`doors:<file>` events) and the water splash (`sounds:water_splash`, worked out from how fast a joined player's position drops into water) now play through `sounds.play`, so joined players hear them. Override them like any sound event: `sounds.override("sounds:water_splash", { files = { "my_splash" } })`.

## Waving water, leaves and plants

The world shader moves water surfaces, leaves and plants in the wind and waves. Players switch it in **Settings > Video > Shaders > Waving Water, Leaves & Plants**
(on by default; only the player can change it, like the other shader settings). It works at every Shaders level, also with the traced lighting off.

What moves is decided per block when it is registered:

| Block | Motion |
|---|---|
| `water`, `flowing_water`, any block with `behavior = "liquid"`, `lily_pad` | the surface sinks and rises a little (never above its block); the bottom stays |
| a block named `...leaves...` with the normal cube shape | the whole block drifts a few centimetres |
| a `pattern = "plantlike"` block (not torches, lanterns, signs) | the top sways, the bottom stays in the ground |
| `<name>` + `<name>_top` plants (roses, tall grass, kelp) | the two halves sway as one plant |

Change it for one block with a property: `engine.register_block("mymod:fern", ..., { pattern = "plantlike", waving = "none" })`.
Values: `"none"`, `"water"`, `"leaves"`, `"plant"`.

Why it does not tear or flicker: every motion is a smooth function of the world position and the clock only. Two corners in the same place
(chunk borders, two faces of a block, the halves of a tall plant) always move together, so there are no cracks and coplanar faces stay coplanar (no z-fighting).
Only the picture on screen moves: collision, lighting, shadows, fog and the voxel light use the block's real position. Water never rises, plants never
move at their base, so nothing is pushed into the ground. Held items, dropped items and the inventory never wave.

## Limits worth knowing
- A server sends sounds by file name: the file must exist in the players' mods (a mod the server provides to its players brings its sounds).
- An emitter is shown to the players near it when you create it; players who arrive later do not see it.
- Particle and sound numbers from a server are clamped by the receiving game (at most 64 particles per call, 60 s lives, volumes up to 4x), and file names must look like file names.
- Per-frame timing uses whole multiples of `frame_time`, so a 0.4 s frame with `frame_time = 0.1` becomes four steps.

Example: `examples/fx_basics` (and `examples/ambient_candles` for `ambient_fx`). Tests: `tests/fx_test.lua`, `tests/ambient_fx_test.lua`; real-server probe: `tests/probes/ambient_fx`.
