# The Rift (Craft & Ruin)

A fractured dimension of floating islands, waterfalls and forgotten ruins under a violet aurora. Mod: `games/craft_and_ruin/mods/rift`.

## Playing
*The sky:* the moon is an eclipse (`sky.set_moon_size` makes it 2.6x), the sea of cloud lies at y 22-35 and waterfalls from the pooled islands pour down into it. Big islands (30%) carry a ruined castle: a broken wall ring with a gate, four towers, a keep.

1. **Find crystals.** Rift Crystal Clusters stand on Runed Pedestals in the overworld's ruined portals (`rift:ruined_portal`, `rift:overgrown_portal` in forests/jungles/swamps/taigas, rarely a whole `rift:dormant_portal`), and on many Rift islands.
2. **Craft a Rift Core:** crystals in the corners, Copperflow dust in the sides, a rare material (diamond, else gold ore) in the middle and a Charged Block at the bottom.
3. **Build the frame:** 7x7 of Riftstone / Riftstone Bricks / Mossy Riftstone (5x5 opening), standing either way, with an **Ancient Keystone** in the top row. A frame without a Keystone stays silent.
4. **Use the Rift Core** on the inside. The frame *wakes* for 2.5 seconds (the opening crackles, the Keystone flickers; nothing can pass), then the animated portal opens. The core is spent (not in creative).
5. Stand in it for 3 seconds (at once in creative). You arrive at the same x/z; on the far side a small floating island with a finished portal and two pedestals is built if there isn't one.
`/rift` gives one of every part. Falling out of the Rift (below y = -24) carries you back to the spawn island.

## The dimension
`rift:rift`: islands in a grid of 40x40 squares (80% have one), 6-18 blocks wide, floating between y 64 and 170 with a tapering underside, grass top, small trees, crystal clusters, pillar ruins, pools with a waterfall off the rim, and loose cubes of old stonework in the air. The spawn island at 0,0 is always there. The sky is a violet dusk with stars, a violet-pink aurora and an **eclipse** in place of the moon (a black disc with a bright ring, `textures/rift_moon.png`); the ordinary moon comes back when you leave. All set by `on_dimension_change` in the player's own game. The moon's size can't be changed from Lua yet.

## Changing it (top of `init.lua`)
`RIFT.cell`, `RIFT.island_chance`, `RIFT.min_y/max_y`, `RIFT.void_y`, `RIFT.portal_delay`, `RIFT.ruin_structures`, `RIFT.castle_chance`, `RIFT.cloud_y`, `RIFT.moon_size`, `RIFT.wake_time`. Frame blocks are the `FRAME` list; the arrival portal is built by `arrive_builder`. Recipes use `survival.register_craft` ids `rift:rift_core`, `rift:riftstone_bricks`, `rift:pedestal`. Textures: `tools/make_textures.py`.

## Verified / not verified
Verified in a real Linux client: the islands, sky and aurora; a hand-built frame wakes and refuses without a Keystone; travel both ways with the arrival portal built; both ruined structures place. **Not verified:** the recipe in survival crafting, natural generation in a normal world (placed by hand in tests), joined servers, save/reload, mobs in the Rift (none spawn yet), Windows/OpenBSD.
**Not done yet:** the Monumental variation, Rift-only mobs, Rift Crystal drops from the stone itself, waterfall mist, flowing (non-static) waterfall water. The castle and the cloud sea were checked on screen only; the walls are not yet filled with chests or loot.
