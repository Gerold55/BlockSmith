# XP (survival.xp)

> **XP is switched off for now** (the game does not use it): nothing is earned and the bar and level are not drawn. Turn it back on with
> `survival.xp_enabled = true` before `survival/xp.lua` loads, or `survival.xp.enabled = true` at any time. The API below is unchanged.

Craft & Ruin's survival mod has Minecraft-style experience: points fill a bar, levels follow Minecraft's curve
(2L+7 up to level 15, 5L-38 up to 30, 9L-158 above).

## Earning
* Ores: coal 0-2, lapis 2-5, redstone 1-5, diamond/emerald 3-7. Add your own with `survival.xp.register_block(name, lo, hi)`.
* Kills: an entity definition may set `xp = 12` or `xp = {10, 12}`. Without it a creature that hits back gives 5, others 1-3.
* Creative players earn nothing. In a hosted or dedicated game the world works out the award and sends it to the player
  (`survival:xp` message), so it works for joined players too.
* Dying without keepInventory resets XP to 0.

## API
`points() level() progress() next_cost() total_for(L) level_for(points) set_points(n) set_level(L) add(n, reason) take_levels(n)`
`on_gain(fn(n, reason))`, `on_level(fn(level, old))`, `give(player, n, reason)` (world side), `/xp` shows it
(`/xp add|set` for operators).

## Saving
Singleplayer: the world storage key `survival:xp`. Joined: the server keeps it as the playerdata piece `survival:xp`
(see playerdata.md), so XP survives leaving and rejoining.

Test: `games/craft_and_ruin/mods/survival/tests/xp_test.lua`.

# Advancements in multiplayer
Progress is kept per player in the server's world storage (not duplicated into playerdata). Fixes in `mods/base/advancements.lua`:
a joined game now receives its state (it listened on the wrong hook before) and asks for it when it joins;
inventory, location (biome) and item-use triggers are read by the client and sent as `advancements:report`;
the server accepts only those three, rate limits them and refuses a location more than 16 blocks from the player's real position.
The `tick` trigger runs per online player on a server. Test: `mods/base/tests/advancements_net_test.lua`.
