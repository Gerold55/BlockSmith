# PvP API (players hitting players)

The engine does the *detecting* and the *checking*. **What a hit does is the game's rules, in Lua.** With no `on_player_hit` defined,
hitting a player does nothing (the click still doesn't dig or place through them).

## How a hit travels
1. Your game aims at other players (a box 0.6 x 1.8 blocks) as well as mobs and blocks. The nearest thing wins, so a click on a
   player no longer digs the block behind them.
2. The server checks it: both players online and in the **same dimension**, the victim within `reach` (+ a little slack), and not
   faster than one hit per `min_interval` seconds from that player.
3. The server calls your Lua: `on_player_hit(attacker, victim, info)`.

## Server Lua (game mods and server mods)
```lua
function on_player_hit(attacker, victim, info)
    -- info.item          what the attacker holds ("" = nothing)
    -- info.distance      blocks between them
    -- info.dimension     "" = the overworld
    -- info.attacker_pos, info.victim_pos      { x=, y=, z= } (their feet)
    if engine.get_player_mode(victim) == "creative" then return false end
    engine.damage_player(victim, 6, "was slain by " .. attacker)      -- the victim's game applies it (armour, death screen...)
    engine.push_player(victim, 1.5, 0.4, 0)                           -- knockback (a velocity)
end

engine.set_pvp{ reach = 4.5, min_interval = 0.25 }     -- how far a player can hit, least seconds between one player's hits
```
| function | |
|---|---|
| `on_player_hit(attacker, victim, info)` | event; return value is ignored (decide inside) |
| `engine.damage_player(name, amount [, reason])` | hurt a player; `true` if it was passed on |
| `engine.push_player(name, vx, vy, vz)` | knockback, limited to +-40 |
| `engine.set_pvp{ reach, min_interval }` | engine limits (reach 1..8, interval 0..5) |

Anything works as a rule: teams (compare team names), safe zones (check positions), PvP only at night, friendly fire, kill streaks,
weapons that do more damage, a hit that heals, "hit" with a mod's own item... The engine never decides it.

## `lualib/pvp.lua`: a ready-made, Minecraft-like set of rules
```lua
local pvp = require("pvp")
pvp.install()                                   -- defines on_player_hit (another mod's on_player_hit still runs first and can veto with false)
pvp.enabled = true                              -- false: nobody can hurt anybody
pvp.damage = 1                                  -- an empty hand / an item with no value of its own
pvp.set_damage("sword_iron", 6)                 -- or pvp.set_damage{ sword_iron = 6, sword_gold = 4 }
pvp.knockback = 5                               -- 0 = none
pvp.protect_creative = true
pvp.filter(function(attacker, victim, info) return false end)            -- veto (return false)
pvp.modify(function(hit, attacker, victim, info) hit.damage = hit.damage * 2 end)   -- hit = { damage, knockback, reason }
pvp.on_hurt(function(attacker, victim, hit) end)                          -- after the damage (kill feed, score)
pvp.hit(attacker, victim, item)                                           -- a hit by hand (ranged weapons, a mod's own item)
```

## Notes
- Hits are checked by the server; a client can only *ask*. The victim's own game applies the damage (so armour and invulnerability
  frames are the survival mod's, as for mob damage).
- A hosted (LAN) game works the same way: the host can hit guests and guests can hit the host.
- Not included: damage from arrows/projectiles (use `pvp.hit` or `engine.damage_player` from your projectile mod), team API
  (write it with the filter), health display above players.
