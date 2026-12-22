# Biome Finder (`mods/biomefinder`)

Find the nearest biome of a kind without wandering.

| Command | What it does |
|---|---|
| `/biome` | The biome you stand in, your x/z and the climate numbers (continentalness, temperature, humidity). |
| `/biomes` | Every biome name you can search for. |
| `/findbiome <name>` | Searches outward in square rings (24 blocks apart, out to 6000) and says where the nearest one is, how far, and in which compass direction. A HUD arrow (`<`, `^`, `>`, `v>`) and distance guide you until you are within 12 blocks. |
| `/findbiome <name> tp` | Same, then teleports you onto the spot. Operators and single player only. |
| `/findbiome stop` | Clears the arrow / cancels a search. |
| `/biomehud on\|off` | The biome name at the top of the screen (off by default). |

Names are forgiving: `Deep Ocean`, `deep-ocean`, `deep_ocean` all work, and a unique prefix is enough (`sav` = savanna).

## How it works
`get_biome(x, z)` is a climate lookup, so searching generates no chunks. The search walks rings around you; the first ring containing the biome ends it and the closest hit of that ring wins, so the answer is within about one step (24 blocks) of the true nearest. It is run 300 probes per frame so the game never stalls. Biomes narrower than 24 blocks (rivers, beaches) can slip between probes: search again from another spot or pass a smaller `step`.

## For modders
```lua
-- all in one go (tests, tools):
local x, z, dist = biomefinder.find_now("deep_ocean", px, pz, { step = 24, radius = 6000 })
-- or spread over frames:
local s = biomefinder.find("jungle", px, pz, { per_step = 200 })
events.on("update", function() if s and s:step() then print(s:result()); s = nil end end)
biomefinder.register_name("mymod_crystal_caves")   -- biomes added by other mods become searchable
biomefinder.direction(dx, dz)   -- "north-east" ...
```
Everything runs where the game runs (single player / host); a dedicated server needs `get_biome` in its Lua state, which is unverified.

## Status
Unit-tested with a stubbed world (`lua5.4 mods/biomefinder/tests/biomefinder_test.lua`). Not yet run in the real game; HUD layout, arrow direction and `tp` are unverified. A Biome Compass item is not made.


## The Biome Compass (item `biomefinder:compass`)

Craft: iron ingots in a plus shape with redstone in the middle (also in the creative tab "Biome Finder"). **Hold it** and a dial appears at the top right:

- **The dial.** N / E / S / W turn around it as you turn; the top is where you are looking. Every biome around you (within 480 blocks) is a coloured dot: the *angle* is its direction, the *distance from the centre* is how far it is.
- **The list.** Under the dial: the biome you stand in, then the nearest spot of every other biome with an arrow that points to it and its distance, nearest first.
- **Right-click** the compass to pick the next biome. The picked one is ringed on the dial, its x / z is shown, and the arrow at the top of the screen (the same one `/findbiome` uses) follows it. Right-click while sneaking to stop.
- The survey repeats by itself every 25 seconds or after you walk 48 blocks; it spreads over frames, so it never stutters.

For other mods: `biomefinder.survey(x, z, { radius = 480, step = 32 })` (call `:step(budget)` until it returns true, then `:result()` gives `{ name, x, z, d }` nearest first), `biomefinder.color(name)` (a colour per biome, stable for modded biomes), `biomefinder.compass = { radius, step, rows, refresh, move }` to tune the dial, `biomefinder.compass_held()`, `biomefinder.compass_pick(sneak)`. The texture is made by `tools/make_compass.py`. Tests: `lua5.4 tests/biomefinder_test.lua` from the mod folder.
