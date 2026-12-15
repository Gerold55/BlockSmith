# Resonance Forge (mod `resonance`)

A deterministic alternative to enchanting. No random rolls: the shard and the metal decide the result.

## Using it
1. Craft the forge (iron, Prism Focus Lens, obsidian, gold, stone) and place it.
2. Right-click it with a **tool** (hearth), a **shard** (up to four pedestals), a **Prism Focus Lens** (overhead) and **Resonance Motes** (craft 4 from gold ingot + glass). Each item finds its own slot; an empty-hand right-click opens the screen when nothing is ready.
3. With everything in place, an **empty-hand right-click** channels for `ATTUNE_TIME` (6 s). It uses one shard and `MOTE_COST` (3) motes and writes the attunement into the tool.
4. **Sneak + empty hand** lifts the newest attunement back off: the shard returns whole, the price is `RECLAIM_COST` (1) mote.

Attunement slots by metal: copper 1, iron 1, bronze 2, diamond 3.

| Shard | + metal | Attunement | Does |
|---|---|---|---|
| Sun-Fused | iron | Sun-Edge | sets the target alight, +1 damage (blades) |
| Sun-Fused | diamond | Solar Flare | every third hit +4 damage (blades) |
| Verdigris Pearl | bronze | Tide-Stride | faster under water while held |
| Verdigris Pearl | diamond | Abyssal Anchor | effect `resonance:anchor` under water (`knockback` modifier, for your combat code) |
| Void-Rift | iron | Rift-Reach | effect `resonance:reach` (`reach` modifier; the engine has no melee reach setting, so a mod must read `effects.value`) |
| Cyan Lantern | copper | Canopy Swiftness | digs 1.5x faster |

Attunements are ordinary enchantments (saved in the tool's data, shown in its tooltip).

## For modders
```lua
resonance.register_shard({ id = "ember", title = "Ember Shard" })      -- item resonance:shard_ember (picture resonance_shard_ember.png)
resonance.register_attunement({ id = "ember_edge", title = "Ember Edge", shard = "ember", material = "iron", types = { "sword" } })
enchantments.register("ember_edge", { ... })                           -- what it does
resonance.core.set_capacity("netherite", 4)
```
Rules are in `resonance_core.lua` (plain Lua): `plan`, `ready`, `material_of`, `capacity`. Test: `lua tests/resonance_test.lua` from the mod folder (22 checks).

## Status
Verified in the real game: items and the forge place, every item finds its slot, channelling attunes an iron sword (`sun_edge`), shard and motes are consumed. Not verified: the screen's look, sneak-lift, the held-item water effects, the effects of each enchantment in combat, the crafting recipes' shapes.
