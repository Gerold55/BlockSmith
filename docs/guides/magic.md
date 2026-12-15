# Magic: effects, potions, enchantments and their commands (Craft & Ruin)

Mod: `games/craft_and_ruin/mods/magic/`. It is built on the base libraries `effects` (see `effects.md`) and `enchantments` (MODDING.md, 28d), so everything here is
plain Lua you can copy.

## Commands

| Command | Does |
|---|---|
| `/effect give <effect> [seconds] [level] [player]` | give an effect (operators; in single player that is you). Defaults: 30 s, level 1 |
| `/effect clear [effect] [player]` | remove one effect, or all |
| `/effect list` | every effect you can give |
| `/effects` | what is on you now, with the time left |
| `/enchant <name> [level]` | enchant the tool in your hand |
| `/enchant list` / `/enchant clear` | what fits the tool in your hand and what is on it / remove all |

## Effects and what they really do

| Effect | What it does |
|---|---|
| `night_vision` | the world is bright: the light floor and brightness go up (high at night and in caves, lower by day), and it blinks in the last 10 seconds (your screen only) |
| `strength` / `weakness` | +3 / -2 attack damage per level |
| `resistance` | 20% less damage per level (not starving) |
| `fire_resistance` | fire and lava do nothing |
| `water_breathing` | you do not drown |
| `invisibility` | monsters notice you only from 3 blocks. (Your own model is not hidden yet.) |
| `glowing` | you carry a light |
| `hunger` / `saturation` | food drains / fills |
| `blindness` / `nausea` | black screen / a wobbling green-tinted view |
| `levitation` | gravity is off and you rise 1.6 blocks a second per level (single player and hosting; a joined player only hovers) |
| `mining_fatigue` / `haste` | blocks take longer / less time to dig (25% per level, 20% for haste) |
| `wither` | damage over time |
| `absorption` | soaks 4 damage per level before health is touched |
| `luck` / `bad_luck` | a number for your mods: `effects.value(player, "luck")` |
| `instant_health` / `instant_damage` | heal 4 / hurt 6 at once, doubled per level |
| `speed slowness jump_boost slow_falling regeneration poison` | the library's own |

The hooks: damage you take (`survival.damage`), damage you deal (`entities.get_attack_damage`), digging time (`tools._dig_time`), and what mobs
see (`entities.nearest_player`) are wrapped once when the mod loads. Day and night colours, other players' view of you, and servers: see "Not done".

## Seeing your effects (survival screens)

* **While playing:** small icons in the top right corner (good effects on the first row, harmful ones with a red frame on the second), the time left under each,
  the level in the corner of the icon. An icon blinks when less than 10 seconds are left.
* **Inventory open:** a panel on the left of the window like Minecraft's: an icon, the name with its level (`Strength II`) and the time left (`1:35`) for each effect.
  When there is no room on the left the boxes shrink to icons and the name and time show when you point at one.
* Code: `games/craft_and_ruin/mods/survival/effects_ui.lua` (`survival.effects_ui.rows()`, `.draw_icons()`, `.draw_panel()`, `.enabled = false`).
  An effect's picture is `icon = "name.png"` in `effects.register`; without one a coloured square with its first letters is drawn.
  The effects library's plain text list (`effects.show_hud`) is switched off by the survival mod because this replaces it.

## Potions

Craft `3 glass bottles` from glass (V shape, at the workbench). A bottle plus its ingredients (shapeless, fits the 2x2 grid) makes a potion; right-click to drink, the empty bottle comes back.
night vision = gold ingot + wheat seeds, strength = iron ingot + coal, regeneration = golden apple, speed = feather + wheat, invisibility = feather + gold ingot,
fire resistance = coal + gunpowder, water breathing = raw fish + bone meal, jump boost = feather + wheat seeds, slow falling = feather + bone meal,
instant health = golden apple + bone meal, poison = bone meal + gunpowder, weakness = bone meal + coal.
(The first version asked for carrots, redstone, apples and fish, items this game does not have, so those potions could not be crafted. Fixed.)
Your own: `magic.register_potion("luck", { duration = 300, ingredients = { "diamond", "wheat" } })` (needs `magic_potion_luck.png`).

## Enchantments

`sharpness` (sword, axe: +1.5 damage per level), `fire_aspect` (sword), `lifesteal` (sword, axe: a chance to heal), `efficiency` (digging tools),
`unbreaking`, `silk_touch`, `fortune` (pickaxe), `lumberjack` (axe: faster). Names: `/enchant list`.

## Not done (honest list)
* No enchanting table / anvil / brewing stand: enchants come from `/enchant`, potions from crafting. Next step if you want it.
* Your own player model does not turn invisible and other players do not see invisibility (no engine hook for player models yet).
* Armour enchantments (protection, thorns) and bow enchantments: the enchantment library only covers tools so far.
* Night vision, blindness and nausea change only the screen of the player whose game runs them (single player and hosting). On a dedicated server the damage, digging and mob rules work; screen effects need the client part.
* Windows and dedicated-server runs were not tested. Tested on Linux in single player: the commands, the damage/attack/dig numbers, night vision (screenshots before and after), levitation (rose 5.7 blocks in 5 s), the corner icons and the inventory panel (screenshots). Not seen in a run: drinking a potion at the crafting screen, glowing's light, nausea and blindness on screen, and the effects on a joined player. Night vision uses the existing `sky.set_min_light` and `sky.set_brightness`, so it needs no shader change (the Vulkan renderer was not run here).
* Absorption has no golden hearts yet, and `luck` only provides a number (`effects.value(player, "luck")`).

## HUD effects: animations for hearts and hunger (new)

The hearts and hunger bar run on a small effect registry (`survival.hud`), the same way Minecraft shakes, waves and recolours them:

```lua
survival.hud.register_effect("mymod:burning", {
    rows = { "heart" },                                  -- "heart", "hunger", "armor" or "*"
    active = function(S, row) return S.hp < 6 end,       -- asked once per row each frame
    offset = function(i, row, t) return 0, -math.abs(math.sin(t * 8 + i)) * row.size * 0.2 end,   -- dx, dy of icon i
    tint = { 1, 0.5, 0.2 },                              -- or function(i, row, t) -> { r, g, b, a }
    icons = { full = "my_heart.png", half = "my_half.png" },   -- other pictures
    overlay = "spark.png", overlay_alpha = 0.6, order = 100 })
survival.hud.unregister_effect(id)   survival.hud.set_enabled(id, false)   survival.hud.list()
```
Built in: `survival:low_health_shake`, `survival:hunger_shake`, `survival:regeneration_wave` (one heart after the other hops up), `survival:poisoned_hearts`, `survival:withered_hearts`, `survival:sick_hunger` (green-yellow, dark and sickly pictures, `survival/tools/make_hud_variants.py`), `survival:hurt_blink`. Turn one off with `set_enabled`, or replace it by registering the same id.

