# Attributes: numbers many mods change together

`attributes` (`lualib/attributes.lua`, global, loaded by the base mod) holds the numbers that belong to a player: speed, max health,
reach, luck, your own "mana". Armour, enchantments, potions and your mod all want to push them up or down. Instead of overwriting each
other, every mod adds a **modifier under its own source name**, and the library combines them the same way for everybody.

```
value = ( base + sum of "add" ) * ( 1 + sum of "mul_base" ) * product of ( 1 + "mul_total" )      then clamped to min..max
```

## Using it

```lua
-- boots: +20 % speed while worn
attributes.add_modifier("Alex", "base:speed", "mymod:boots", { op = "mul_base", value = 0.2 })
attributes.get("Alex", "speed")                       --> 1.2   (the short name means "base:speed")
attributes.remove_modifier("Alex", "speed", "mymod:boots")      -- boots taken off
attributes.remove_source("Alex", "mymod:boots")                 -- everything those boots did, on any attribute
```
The same source adding again **replaces** its modifier, it does not stack: call `add_modifier` as often as you like (every tick is fine).
Different sources stack. Three kinds of modifier (`op`):

| op | meaning | example |
|---|---|---|
| `add` | added to the base first | `+4` max health |
| `mul_base` | all of these are summed, then multiply (base + adds) | two `0.5` = x2 |
| `mul_total` | each one multiplies the result on its own | `-0.5` halves it |

## Your own attribute

```lua
attributes.register("mymod:mana", { title = "Mana", default = 20, min = 0, max = 1000,
    on_change = function(player, value, old) hud_update(player, value) end })
attributes.set_base("Alex", "mymod:mana", 50)
```
An attribute you did not register still works (default 0, no limits). `register` adds a title, limits and a change callback.
`attributes.on_change(function(player, id, value, old) ... end)` hears every attribute.

## Built in

| id | default | does |
|---|---|---|
| `base:speed`, `base:jump`, `base:gravity` | 1 | really move the player (through `engine.set_player_physics`, multiplied with `effects.lua`'s speed/jump/gravity) |
| `base:max_health` | 20 | kept for you to read; the engine's health bar does not follow it yet |
| `base:reach` 4.5, `base:dig_speed` 1, `base:attack_damage` 1, `base:luck` 0, `base:knockback_resistance` 0 | | kept for mods to read: whatever digs or hits reads them |

## Saving

Only **base** values are saved with the world (`engine.set_storage "attributes:<player>"`). Modifiers are not: whatever causes them (the
worn boots, the potion) adds them again when it is active, and they are dropped when the player leaves. So do not rely on a modifier
surviving a restart; re-add it from the thing that owns it.

## All calls

`register(id, def)` `get(player, id)` `get_base` `set_base(player, id, n)` `add_modifier(player, id, source, { op, value })`
`remove_modifier(player, id, source)` `remove_source(player, source)` `modifiers(player, id)` `list(player)` `describe(id)` `ids()`
`on_change(fn)` `clear(player)`.

Mistakes (no source name, unknown op, not a number) raise an error that says what to fix.

## Not done yet

* The engine's own melee, digging and reach code does not read `reach`, `dig_speed` or `attack_damage` yet, and the health bar does not
  follow `max_health`. They are shared numbers for mods now; wiring the engine to them is the next step.
* Effects (`effects.lua` `modifiers`) are not mirrored into attributes yet; use `attributes` directly for new things.

Test: `tests/attributes_test.lua` (plain Lua, the engine faked).
