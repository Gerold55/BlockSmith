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
| `night_vision` | the world is fully bright (your screen only) |
| `strength` / `weakness` | +3 / -2 attack damage per level |
| `resistance` | 20% less damage per level (not starving) |
| `fire_resistance` | fire and lava do nothing |
| `water_breathing` | you do not drown |
| `invisibility` | monsters notice you only from 3 blocks. (Your own model is not hidden yet.) |
| `glowing` | you carry a light |
| `hunger` / `saturation` | food drains / fills |
| `blindness` / `nausea` | black screen / a wobbling green-tinted view |
| `levitation` | you float upwards |
| `mining_fatigue` / `haste` | blocks take longer / less time to dig (25% per level, 20% for haste) |
| `wither` | damage over time |
| `absorption` | soaks 4 damage per level before health is touched |
| `luck` / `bad_luck` | a number for your mods: `effects.value(player, "luck")` |
| `instant_health` / `instant_damage` | heal 4 / hurt 6 at once, doubled per level |
| `speed slowness jump_boost slow_falling regeneration poison` | the library's own |

The hooks: damage you take (`survival.damage`), damage you deal (`entities.get_attack_damage`), digging time (`tools._dig_time`), and what mobs
see (`entities.nearest_player`) are wrapped once when the mod loads. Day and night colours, other players' view of you, and servers: see "Not done".

## Potions

Craft `3 glass bottles` from glass (V shape). A bottle plus two ingredients (shapeless) makes a potion; right-click to drink, the empty bottle comes back.
night vision = carrot + gold ingot, strength = iron ingot + redstone, regeneration = apple + gold ingot, speed = feather + redstone, invisibility = feather + gold ingot,
fire resistance = coal + gunpowder, water breathing = fish + bone meal, jump boost = feather + carrot, slow falling = feather + bone meal,
instant health = apple + redstone, poison = bone meal + gunpowder, weakness = bone meal + coal.
Your own: `magic.register_potion("luck", { duration = 300, ingredients = { "diamond", "apple" } })` (needs `magic_potion_luck.png`).

## Enchantments

`sharpness` (sword, axe: +1.5 damage per level), `fire_aspect` (sword), `lifesteal` (sword, axe: a chance to heal), `efficiency` (digging tools),
`unbreaking`, `silk_touch`, `fortune` (pickaxe), `lumberjack` (axe: faster). Names: `/enchant list`.

## Not done (honest list)
* No enchanting table / anvil / brewing stand: enchants come from `/enchant`, potions from crafting. Next step if you want it.
* Your own player model does not turn invisible and other players do not see invisibility (no engine hook for player models yet).
* Armour enchantments (protection, thorns) and bow enchantments: the enchantment library only covers tools so far.
* Night vision, blindness and nausea change only the screen of the player whose game runs them (single player and hosting). On a dedicated server the damage, digging and mob rules work; screen effects need the client part.
* Windows and dedicated-server runs were not tested. Tested here: Linux, single player, the commands and numbers above (printed results), not how the screen effects look.
