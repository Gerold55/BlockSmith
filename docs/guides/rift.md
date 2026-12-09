# The Rift (Craft & Ruin)

A fractured dimension of floating islands, waterfalls and forgotten ruins under a violet aurora. Mod: `games/craft_and_ruin/mods/rift`.

## Playing
*The sky:* the moon is an eclipse (`sky.set_moon_size` makes it 2.6x), the sea of cloud lies at y 22-35 and waterfalls from the pooled islands pour down into it. Giant and large islands (half of them) carry a ruined castle: a broken wall ring with a gate, four towers, a keep.

1. **Find crystals.** Rift Crystal Clusters stand on Runed Pedestals in the overworld's ruined portals (`rift:ruined_portal`, `rift:overgrown_portal` in forests/jungles/swamps/taigas, rarely a whole `rift:dormant_portal`), and on many Rift islands.
2. **Craft a Rift Core:** crystals in the corners, Copperflow dust in the sides, a rare material (diamond, else gold ore) in the middle and a Charged Block at the bottom.
3. **Build the frame:** 7x7 of Riftstone / Riftstone Bricks / Mossy Riftstone (5x5 opening), standing either way, with an **Ancient Keystone** in the top row. A frame without a Keystone stays silent.
4. **Use the Rift Core** on the inside. The frame *wakes* for 2.5 seconds (the opening crackles, the Keystone flickers; nothing can pass), then the animated portal opens. The core is spent (not in creative).
5. Stand in it for 3 seconds (at once in creative). You arrive at the same x/z; on the far side a small floating island with a finished portal and two pedestals is built if there isn't one.
`/rift` gives one of every part. Falling out of the Rift (below y = -24) carries you back to the spawn island.

## The dimension
`rift:rift`: **five sizes of island**, each on its own grid, layered in height so the sky is full of them: *giant* (radius 44-62, up to 3 waterfalls, a ruined castle or several relics), *large* (22-34), *medium* (10-19), *small* (4-9) and *tiny* rocks (2-4), floating between y 56 and 190 with a tapering underside, hills, irregular and often elongated outlines, grass (or biome) top, trees, crystal clusters, lakes with waterfalls off the rim, relics (cabin, well, road, arch, ruined tower, shrine), rope bridges between neighbouring big islands, and loose debris cubes in the air. Where a small island would pierce a bigger one it is lifted above it or slid under its belly. The spawn island at 0,0 is always there. The sky is a violet dusk with stars, a violet-pink aurora and an **eclipse** in place of the moon (a black disc with a bright ring, `textures/rift_moon.png`); the ordinary moon comes back when you leave. All set by `on_dimension_change` in the player's own game. The moon's size can't be changed from Lua yet.

## Changing it (top of `init.lua`)
`RIFT.layers` (a list of `{ name, cell, chance, r0, r1, y0, y1, seed, bridge }`: edit it to make the sky sparser, denser or taller; `bridge` = the longest gap a rope bridge crosses, nil = none), `RIFT.island_of(layer, cx, cz)` (the island of a grid cell, for tools), `RIFT.cell` (the cumulus and debris grid), `RIFT.min_y/max_y` (debris height), `RIFT.void_y`, `RIFT.portal_delay`, `RIFT.ruin_structures`, `RIFT.castle_chance`, `RIFT.cloud_y`, `RIFT.moon_size`, `RIFT.wake_time`. Frame blocks are the `FRAME` list; the arrival portal is built by `arrive_builder`. Recipes use `survival.register_craft` ids `rift:rift_core`, `rift:riftstone_bricks`, `rift:pedestal`. Textures: `tools/make_textures.py`.

## Verified / not verified
Verified in a real Linux client: the islands, sky and aurora; a hand-built frame wakes and refuses without a Keystone; travel both ways with the arrival portal built; both ruined structures place. **Not verified:** the recipe in survival crafting, natural generation in a normal world (placed by hand in tests), joined servers, save/reload, mobs in the Rift (none spawn yet), Windows/OpenBSD.
**Not done yet:** the Monumental variation, Rift-only mobs, Rift Crystal drops from the stone itself, waterfall mist, flowing (non-static) waterfall water. The castle and the cloud sea were checked on screen only; the walls are not yet filled with chests or loot.

## Portal particles
The portal, the charging portal, lit keystones and clusters shed particles (`rift:spark`, `rift:mote`, `rift:crackle`, `rift:burst`; pictures `rift_particle_*.png`). They are spawned on the two faces of the portal plane, because particles inside a see-through block are dimmed by it. The portal's facing is read from its block metadata (0 = along x, 1 = along z). Dedicated servers send them with `particles.emit` near players. Bursts play when the portal begins waking and when it finishes.

## Mobs walking through
Mobs standing in an active portal can travel (`mobs = true`, 30 s cooldown). `RIFT.mob_chance` (default 0.25) is the chance per roll; a mob rolls once every `RIFT.mob_reroll` seconds (20). Add an entity name to `RIFT.mob_block` to forbid it. `R.mob_can_travel(entity)` is the hook, so Rift mobs added later can be given their own rules there or in `can_use`.

## Waterfalls, mist, cloud, chests, lit undersides
- **Waterfalls are Rift water.** A fall is a column of `rift:flowing_water` with the fluid's *falling* bit (metadata 8) set, placed by the mapgen (`fall()` in `rift/init.lua`). It is part of the water code (swimmable, same picture, internal faces culled, lava turns it to stone), not a separate block. The old `rift:waterfall`, `rift:foam` blocks stay registered only so worlds saved earlier still load; the mapgen no longer places them. Full width only for the first 6 blocks below the pool, then a thin 1-2 block stream that thins to strands further down (a 180x180 area went from 8068 to 1527 flowing-water blocks, so far fewer water faces to draw).
- **Spray (kept cheap).** No mist or foam blocks are placed at a fall's foot any more. One ambient effect (`particles.register_ambient` on `rift:flowing_water`) emits a `rift:spray` puff, 1 in 4 samples, only within 24 blocks of you and only where falling water has no water below it. The fog banks (`rift:mist`) have no particles at all now.
- **Cloud sea.** Now billowing: broad swells plus round puffs (noise squared), a brighter 8-frame cumulus picture, light 10 so it glows.
- **Castle chests.** Each castle has a chest in the keep and one in each tower (`R.castle_loot = false` turns them off). They are `@loot` markers resolved near a player into `rift:chest`, filled from the tables `rift:chests/castle` (crystals, bread, arrows, gold, diamond, bricks, 35% a Rift Core) and `rift:chests/tower`. Craft & Ruin has no chest screen yet, so right-clicking a `rift:chest` bursts it open and the contents pop out as items. Change the tables with `loot.add_entry("rift:chests/castle", {...})`.
- **Lit undersides.** `rift:glowrock` (light 10) is set into the bottom of the islands and ends hanging spikes, and the Rift's minimum light is raised to 0.4. The stone textures were brightened.

## Islands of every size and kind, relics, fog, beacon
- **Sizes:** five layers (`R.layers`): tiny, small, medium, large and giant islands; no more "satellites".
- **Biomes:** each island has one (`R.biome_names`): lush, birch, jungle, snow, desert, badlands, crystal, **citadel** (mossy dark stone with tall broken spires: the Sunken Citadel) and **void** (barren obsidian-dark stone thick with crystal shards: the Abyssal Void). Ground, trees (cactus, spruce, jungle giants, dead bushes) and crystals follow it. A block missing from the game falls back to another.
- **Relics of past worlds:** about half the islands carry a ruin: a broken cabin (planks floor, walls worn down, a torch), a well, a worn cobbled road or an archway (`I.relic`).
- **Clouds and fog:** the cloud sea is now separate banks with gaps, over it a deep uneven haze of `rift:mist` that thickens downwards, and lone cumulus clouds drift between the islands.
- **Beacon:** on the spawn island a glowing core stands on a brick base and a beam of light (`rift:beam`, animated, light 15) rises to y 250, visible from everywhere. The beam, waterfalls, foam and mist are not selectable: the crosshair passes through them, so they can't be targeted or broken (like water), and the beam is a thin 3-pixel centred column (model `rift_beam`, texture `rift_beam_thin.png`) like a Minecraft beacon's.
- **Sky colours** now come from the `skycolors` mod (see `skycolors.md`); the Rift registers its look there. The portal pictures now tile exactly, so the swirl runs unbroken across all 25 portal blocks.
- Waterfalls are wider (5 blocks), with froth (`rift:foam`) at the foot and bubbles (`rift:bubble`) drifting up.

- **A real archipelago (layers):** `R.layers` gives each size its own grid, density, radius, height range and bridge length. Islands of different sizes overlap in the plan view but are moved clear in height. Giants have hills, several lakes and up to three waterfalls and up to four relics; rope bridges (3 planks wide, posts and rails, sagging in the middle) join neighbouring big islands. Debris: ten loose pieces per cell, some with a crystal on top.


## Rift materials, waterfalls and the abyss (latest pass)

- **Only Rift blocks.** No grass, oak, cobblestone, sand or snow shows up in the dimension any more. Island tops and soil are `rift:moss` (Luminescent Moss, glows teal), `rift:soil`, `rift:riftstone`, `rift:riftstone_mossy`; trees are **Void Timber** (`rift:timber`) with `rift:glowleaf`; ruins, towers, arches and shrines are Riftstone Bricks / Mossy Riftstone; cabins and rope bridges use `rift:timber_planks`, thin `rift:post` and `rift:rail` (not full logs); hanging `rift:root` blocks dangle from the rims. The whole mapping is the `ids.bio` table in `load_ids()` (`mods/rift/init.lua`): change a biome's `top`/`sub`/`tree` there to re-skin it. Textures: `tools/make_textures.py`.
- **Structures only on solid ground.** Relics stay inside 85% of an island's radius, castles inside 88%, so nothing hangs over an edge.
- **No cloud sea by default.** The white stepped slabs are gone. Below the islands you now see the sky's own dark abyss (the palette's `below` colour and the fog). `RIFT.cloud_sea = true` (set before the mod loads) brings the carpet back at `RIFT.cloud_y` (now 8).
- **Waterfalls** are wider on big islands (`1.6 + R/9` blocks, up to 5 wide each side), pour all the way down into the void (`RIFT.fall_floor`, default 3; `RIFT.fall_len` = 400 caps the length) with the odd patch of mist along the fall; spray particles only show within 40 blocks of you.
- **Silhouettes:** stalactites are longer on bigger islands and tipped with glowing riftstone; roots hang from the rim; the fog colour is darker so far islands show as dark shapes against the aurora.

## Loading screen and bones

- **Loading screen:** travelling to the Rift shows "Entering The Rift": a violet gradient, drifting motes, a violet-and-teal progress bar and lore tips, until the islands around you are built. See `loading.register_dimension` in docs/MODDING.md.
- **Bones:** `bone` and `bone_meal` (3 per bone, crafted) are new. Bones drop from pigs, cows, sheep, horses (0-2) and polar bears (1-3), and are found in the Rift's castle and tower chests. A skeleton mob would be the natural next source.

## Getting to the Rift from a fresh world, and Copperflow parts from the Rift

- **Rift Crystals come from the Hollow Abyss**, a rare underground biome of the OVERWORLD (see below). Ordinary stone no longer holds them. `rift:crystal_ore` (mine it with an iron-level pickaxe) and `rift:cluster` both drop Rift Crystals.
- **Riftstone:** obsidian, Rift Crystal, obsidian in a row make 4 Riftstone (plain stone if the game has no obsidian). **Riftstone Bricks:** 2x2 Riftstone (existing). **Ancient Keystone:** a Rift Crystal on top of five Riftstone Bricks (top row: brick, crystal, brick; bottom row: three bricks). With the Rift Core (crystals + Copperflow dust + a Charged Block + gold/diamond) you can now build the whole portal without ever having been in the Rift. Digging Riftstone in the Rift itself also gives Riftstone.
- **Copperflow parts from the Rift:** the castle and tower chests now also hold Resonance Blocks, Conduit Boosters, Transmitters, Receivers, Charged Blocks, Hand Controllers and Copper Dust (only if Copperflow is in the game). Copperflow's own recipes are unchanged; the Rift is a second source, and the way to rare parts when you do not want to craft them. Rift-only Copperflow parts (Relay Tower, Rift Receiver and others in the roadmap) are not built yet.

## The Hollow Abyss (rare underground biome in the overworld)

A great cavern deep under dry land, roughly one in five cells of 176 blocks (`RIFT.abyss_chance`, `RIFT.abyss_cell`; chance 0 turns it off), y about 5-40, radius 26-40 blocks, so only a long dig or a cave that breaks into it finds it. Inside: a lake of lava in the middle (lava, with obsidian at its edge and steam over the shore), ledges of Luminescent Moss and stone that rise towards the walls, a three-wide rope bridge across the lake with torch-topped posts, two waterfalls (`rift:waterfall`) that end in pools with foam and mist, glowing Rift Crystal clusters on the ledges, veins of Rift Crystal Ore in the ceiling and walls, stalactites with glowing tips, and on one ledge a sunken bastion (a ruined square keep with torches and a loot chest, `rift:chests/abyss`: crystals, obsidian, gold, diamonds, bones, sometimes a Rift Core). It is carved by one terrain stage, `rift_hollow_abyss` (order 1250); replace or remove it with `terrain.register_stage` / `terrain.remove_stage`. `RIFT.abyss_of(ix, iz)` returns the cavern of a cell (or nil) for tools.

**Landmarks added from the design sheet:** the **Molten Forge** (a brick furnace round a pool of lava, a chimney, hot basalt, lantern posts, on the ledge opposite the bastion), the **Great Crystal Geode** (a hollow dome of raw crystal on a ledge, open on one side, with a Runed Pedestal and a crystal inside), a **lava fall** pouring from the ceiling onto a basalt apron, **steam vents** (cracked basalt with a column of steam), **giant glowing mushrooms** and small glow-spore mushrooms on the damp ledges.
**Light:** crystals near the lava are the *lava-lit* kind (`rift:cluster_hot`, `rift:crystal_ore_hot`: pink-orange glow, light 12 / 9) and the far ones are plain violet; raw crystal, mushroom caps, moss (6), spores and the new **Rift Lantern** (`rift:lantern`, light 14) light the rest. Lanterns top the bridge posts, ring the waterfall pools, and stand in the bastion, forge and geode.
Not done: the lava-crusted burrower (a mob), a plain-text sign and anvil in the forge, and the Abyss is still a dark place by design.

## Aurora leak fix and waterfalls to the void
- **Aurora:** the engine keeps every `sky.set_aurora` setting you don't pass. The Rift sets `night_only=false`, haze 1.6, light 0.8, speed 0.6, and the overworld aurora mod never reset them, so the overworld aurora showed by day with Rift settings. Now the aurora mod passes `night_only` every time (`aurora.set_options{ night_only = false }` to allow daytime) and leaving the Rift restores all defaults. Rule for mods: pass *every* field you care about to `sky.set_aurora`.
- **Waterfalls** fall to `RIFT.fall_floor` (3, the bottom of the world) instead of ending in the cloud layer. Not verified in a fresh client after this change; floating water I could not reproduce (no unsupported source water within 70 blocks of spawn).

## Sky pirate ships (new)
- Now and then an old wooden ship hangs in the open sky between the islands (`RIFT.ship_chance`, default 0.6 per 72-block grid cell; 0 turns them off). 17-24 blocks long, a pointed bow with a crystal figurehead, a rail, a mast with a masthead lantern and a tattered sail (`rift:sailcloth`, new block, see-through, walk-through), hanging rope (`rift:root`), a broken stern cabin with a loot marker (the tower loot table, becomes a chest when you come near) and a lantern, and a crystal "sky engine" under the keel. Up to 10 spots are tried per ship so none sits inside an island; a ship is a pure function of its grid cell (`RIFT.ship_for(ix, iz)` gives `{ cx, cy, cz, L, half, ax, flip }` for tools and tests).
- **Checked in the real client:** 3 ships in 81 cells (before the chance was raised), the hull, mast, sail, cabin and lantern are there, seen from four sides and above. Not checked: the loot chest turning into a real chest on a ship, flying round it for a long time, dedicated server.
- **Two real bugs fixed on the way:** an island moved clear of a bigger one could get a fractional top, which made a few chunks fail with "number has no integer representation" (holes in the sky); and the Rift's sky leftovers (see below).

## Coming back from the Rift (sky and weather)
- The Rift left behind: a forced moon phase (the moon froze on one phase), the star brightness (1.0 instead of 0.9) and, worst, **the weather still ran in it** (grey light and fog from the overworld's rain, the engine only hid the drops). Now `weather.suppress_in("rift:rift", true)` keeps the weather's light, fog and tint off in the Rift, the weather mod puts everything back the moment you change dimension (`on_dimension_change`), and leaving restores moon phase (-1 = automatic), stars (0.06, 0.9) and the aurora.
- Checked in the real client with rain on: before the trip light 0.68 / rain 0.75; in the Rift light 1.0 / rain 0; after coming back light 0.68 / rain 0.75, stars 0.9, aurora off and night-only again, time of day carried on.

## Rift water, and falls that fade (new)

The Rift now has its own fluid, `rift:water` / `rift:flowing_water`, registered with `engine.register_fluid` (spreads, swims and is infinite like water; lava turns it to stone/obsidian like water). Why a separate block: the mesher tints a *block*, not a dimension, so the same `water` block could not look different in the Rift. Pools, wells and the fall channels use it; the overworld keeps plain `water`. Mods that check `water` by name should also accept `rift:water` (group `water` covers both).

Waterfalls still reach the void (`R.fall_len`), but only the first 40 blocks below the pool are a solid curtain; further down they break into streaks (5-block segments, fewer the lower you go, never below 20%) with drifting mist between, so they no longer read as a floating column. Change the 40 / 220 numbers in the fall loop of `generate_rift`.

## The sky after leaving the Rift to the main menu (fix)
Going Rift -> overworld by a portal already put the sky back (checked: a clear-sky picture before and after the round trip differs by 0.13 of 255 on average,
and rain/light values come back the same). **Quitting to the main menu while in the Rift did not**: the engine kept the Rift's stars (0.22), moon size (2.6),
non-night aurora, palette/nebula/vortex, picture layers, weather tint and light, so the next world, or the same world's overworld, started in them.
Now `engine.quit_to_menu()` resets all of that to the engine's own (aurora, sky look, layers, stars, moon size and phase, light settings, fog, weather tint/light/precipitation,
clouds to clear, lighting colours), and the Rift mod also puts its sky back once when a world opens outside the Rift. Mods that set a look do it again when their world loads.
Not checked: a dedicated server or joined game (the client side is the same code), Windows, OpenBSD, rain active while quitting.
