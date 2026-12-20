# pstats: hunger kept by the server

Opt-in (`pstats.enable()` after `pinv.enable()`). Eating takes the food out of the player's *server-held* inventory, so it cannot be
duplicated, and a joined player's hunger is saved with the world (`engine.set_storage("pstats:<name>")`).

```lua
pinv.enable(); pstats.enable()
pstats.register_food("honey_bun", 6, 7.2)      -- right-click eats it (food 2 = one drumstick)
pstats.get("Alex")                              -- { food, saturation, exhaustion }
pstats.feed("Alex", 4, 2.4)   pstats.exhaust("Alex", 1.5)   pstats.set("Alex", 20, 5)
pstats.on_change(function(name, food, saturation) end)
```

* The survival mod is **not changed**. Every `survival.register_food` it makes is also known to pstats (pstats wraps the function when the
  mod's table appears), and the eat itself runs on the server through the `pinv:use` channel.
* Hunger drains as in Minecraft: 0.005 exhaustion per block broken (`pstats.exhaust` for the rest); at 4 it costs 1 saturation, then 1 food.
* Creative and spectator players neither eat nor tire.
* The player's game gets `pstats.mirror = { food, saturation }` and `pstats.on_snapshot(fn(food, saturation))` to draw its own bar.

Not here yet: health, damage and starvation (the survival mod still owns them), sprint and jump exhaustion, the hunger bar for a joined
player (a HUD step), and `survival.get_food()` on the player's own game (it still reports the mod's local number).

Test: `tests/pstats_test.lua`.

## Health, damage and starvation (v52)

pstats now keeps hit points too (20), so a joined player's health is decided by the server:

* **Damage:** `engine.damage_player(name, amount, reason)` and every mob/entity attack that reaches a managed player is taken by pstats
  (`pstats.damage(name, amount, reason)`); half a second of grace after a hit, `pstats.damage_modifier = function(name, amount, reason)`
  for armour (return the new amount; 0 cancels). Events: `player_hpchange {player, change, hp, reason}`, `player_died {player, reason, x, y, z}`,
  `player_respawned {player, x, y, z}`; `pstats.on_death(fn)`, `pstats.on_respawn(fn)`.
* **Regeneration** at 18+ food (fast when full with saturation, each point costs exhaustion); **starvation** at 0 food, 1 hp per 4 s down to `pstats.starve_to` (1).
* **Death:** `pstats.keep_inventory` (default true, as in Craft & Ruin) or everything falls at their feet (`pinv.drop_all`).
  The player's game asks to come back with `engine.send_to_server("pstats:respawn", "")`; `pstats.respawn(name)` does it from Lua.
  Where: `pstats.spawn_provider(name) -> x, y, z`, else `engine.get_world_spawn()` if the host has it, else they stay put.
* **Falling:** the server watches positions: more than `pstats.fall_safe` (3) blocks of continuous fall costs the extra blocks in hp;
  water/lava (when `engine.get_block` exists) and teleports do not count. Approximate: it never sees the ground. `pstats.fall_damage = false` turns it off.
* `pstats.get(name)` also gives `hp`, `dead`. The snapshot to the player's game is `food|saturation|hp|dead`
  (`pstats.mirror = {food, saturation, hp, dead}`, `pstats.on_snapshot(fn(food, saturation, hp, dead))`).

Needs `apply_v52.py` (C++: the "damage" action goes through the same hook as give/clear; the LAN host gets the pinv/pstats hooks too).
Still the survival mod's: drowning/air, lava and fire damage (they call `survival.damage` on the player's own game), the death screen, armour values.
Tests: `tests/pstats_test.lua` (38 checks).

## The guest's HUD (v53)

A joined player's game draws the hearts, the hunger bar and the death screen itself (`lualib/pstats_hud.lua`, loaded when the first
`pstats:snap` arrives), so a thin client needs no survival mod. It stays out of the way when the game has its own `survival` mod running there.

```lua
pstats.set_hud_icons{                    -- on the server: picture names (or lists to try in order); media travels to the guests as usual
    heart_full = { "heart_full.png", "survival_heart_full.png" }, heart_half = "heart_half.png", heart_empty = "heart_bg.png",
    hunger_full = "hunger_full.png", hunger_half = "hunger_half.png", hunger_empty = "hunger_bg.png",
}
```
Without icons the rows are coloured pips. The death screen shows the reason and "Click to respawn" (sends `pstats:respawn`); movement is
off while dead; a red flash shows a hit. Replace `pstats_hud.death_text(reason) -> title, subtitle, hint` to change the words.
Not drawn yet: armour, air bubbles, XP bar, the hit/regeneration icon animations of the survival mod.
Tests: `tests/pstats_hud_test.lua` (12 checks).
