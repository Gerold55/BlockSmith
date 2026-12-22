# Resonance Table (mod `resonance`)

Crystal enchanting and runic attunement: a deterministic alternative to enchanting. No random rolls - the shard and the metal decide the result. (The mod and guide keep the name `resonance` / `resonance_forge.md`; the block is now the **Resonance Table**.)

The compact 1x1 station: a carved obsidian-and-limestone block with glowing runes, gold-capped **corner crystal sockets** (x4), violet runic cloth round a gold-framed **central Attunement Hearth**, and over it a **levitating Runic Tome**. A tall coloured crystal stands on each of the four corner sockets.

### The Runic Tome (an entity)
The book is its own animated entity `resonance:tome` (model `models/resonance_tome.geo.json`, animations `resonance_tome.animation.json`, textures `resonance_tome.png` / `_lit.png`; all drawn by `tools/make_tome.py`, nothing borrowed). It floats over the hearth, bobs and sways, its covers breathe, and two pages turn over and back. It **turns smoothly to face the nearest player** within `resonance.tome_range` (12) blocks. While the table channels it flips quickly and its pages glow cyan. Clicking the book is the same as clicking the table, and the book removes itself when its table is broken (the table's tick spawns it, one per table).
Tune it in `init.lua`: `TOME_Y` (hover height), `TOME_YAW_OFFSET`; or edit the keyframes in `tools/make_tome.py` and run it again.

## Using it
1. **Craft** the table (2 gold ingots, a Prism Focus Lens, a Carved Limestone Brick, 5 obsidian) and place it.
2. **Place the gear and a catalyst**: right-click with a **tool** (it goes on the Attunement Hearth). The tool's metal sets its capacity: copper and iron 1 attunement, bronze 2, diamond 3.
3. **Socket shards**: right-click with a **dimensional shard** (Sun-Fused, Verdigris Pearl, Void-Rift, Cyan Lantern); up to four sockets. Right-click with **Resonance Motes** (craft 4 from gold ingot + glass) to store them in the table.
4. **Channel**: with everything in place an **empty-hand right-click** channels for `ATTUNE_TIME` (6 s). It uses one shard and `MOTE_COST` (3) motes and writes the attunement into the tool. Right-click with something that doesn't fit, or an empty hand when something is missing, opens the screen (or tells you what is missing).
5. **Reclaim**: sneak + empty hand lifts the newest attunement back off; the shard returns to a socket whole, the price is `RECLAIM_COST` (1) mote (the "slight resonance penalty").

| Shard + metal | Attunement | Does |
|---|---|---|
| Sun-Fused + iron | Sun-Edge | sets the target alight, +1 damage (blades); lights dark caves |
| Sun-Fused + diamond | Solar Flare | every third hit bursts for +4 damage (blades) |
| Verdigris Pearl + bronze | Tide-Stride | faster under water while held |
| Verdigris Pearl + diamond | Abyssal Anchor | effect `resonance:anchor` under water (`knockback` modifier, for your combat code) |
| Void-Rift + iron | Rift-Reach | effect `resonance:reach` (`reach` modifier; the engine has no melee reach setting, so a mod must read `effects.value`) |
| Cyan Lantern + copper | Canopy Swiftness | digs 1.5x faster |

Attunements are ordinary enchantments (saved in the tool's data, shown in its tooltip).

## For modders
```lua
resonance.register_shard({ id = "ember", title = "Ember Shard" })      -- item resonance:shard_ember (picture resonance_shard_ember.png)
resonance.register_attunement({ id = "ember_edge", title = "Ember Edge", shard = "ember", material = "iron", types = { "sword" } })
enchantments.register("ember_edge", { ... })                           -- what it does
resonance.core.set_capacity("netherite", 4)
```
Rules are in `resonance_core.lua` (plain Lua): `plan`, `ready`, `material_of`, `capacity`. Test: `lua tests/resonance_test.lua` from the mod folder (22 checks). Textures: `tools/make_textures.py`, then `tools/make_table_textures.py`.

## Changes from the Resonance Forge
* New model and textures (see above); the focus is built in, so the separate **lens slot is gone** (a lens is now part of the crafting recipe).
* Block ids are `resonance:table` / `resonance:table_lit`. Old `resonance:forge` blocks stay valid and turn into tables by themselves, keeping their tool, shards and motes.
* The table recipe changed (gold + lens + limestone brick + obsidian).

## Status
Verified in the real game (software GL): the book spawns, floats, turns to the player (checked from two sides), flips pages, and swaps to the quick glowing look while channelling; the table places, channels, attunes an iron sword (`sun_edge`), uses the shard and 3 motes, lights up while channelling, and old forge blocks turn into tables. Not verified: the screen's look, sneak-lift, the held-item water effects, each enchantment in combat, multiplayer (the table uses the same container data as chests), Windows/Vulkan.
