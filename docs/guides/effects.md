# Status effects, potions and item data

Three small libraries, all in the base mod, none of them needs the survival mod:

| You want | Use |
|---|---|
| Speed, poison, regeneration, your own timed buffs | `effects` (`lualib/effects.lua`) |
| A bottle that gives an effect when drunk | `effects.register_potion` |
| A custom name, lore or your own numbers on one item | `itemdata` (`lualib/itemdata.lua`) |
| Enchantments on tools | `enchantments` (already existed, see `docs/MODDING.md`, "Tools") |

Runnable example: `examples/effects_basics/`. Tests: `tests/effects_test.lua`, `tests/itemdata_test.lua`.

## Effects

```lua
effects.register("mymod:glow", {
    title = "Glowing", color = { 1, 1, 0.4 },
    harmful = false,
    stack = "stronger",                       -- see "Stacking"
    modifiers = { speed = 0.2, jump = 0.1 },  -- per level, see "Numbers"
    tick_every = 1,
    on_apply  = function(ctx) end,            -- ctx.player, ctx.level, ctx.duration, ctx.data (your own table)
    on_tick   = function(ctx) end,
    on_expire = function(ctx) end,            -- time ran out
    on_remove = function(ctx) end,            -- gone for any reason (also runs after on_expire)
})

effects.apply("Alex", "mymod:glow", { duration = 30, level = 2 })
effects.remove("Alex", "mymod:glow")     effects.clear("Alex", { harmful = true })
effects.has("Alex", id) -> level | nil   effects.remaining("Alex", id)   effects.get / effects.list
```

The player is a name. Leave it out (`nil`) in single player to mean yourself. Ids need a namespace (`mymod:glow`); the built-in ones
(`speed`, `slowness`, `jump_boost`, `slow_falling`, `haste`, `regeneration`, `poison`) also answer to their short name.

### Stacking

| `stack =` | applying it again while it is already on |
|---|---|
| `"stronger"` (default) | higher level replaces; same level keeps the longer time; lower level is ignored |
| `"refresh"` | the time starts over |
| `"extend"` | the times add up |
| `"replace"` | the new one always wins |
| `"none"` | nothing happens |

Put it in the definition, or in one `apply` call (`{ stack = "extend" }`).

### Numbers

`modifiers = { speed = 0.2 }` means +20% per level. With two effects the factors multiply. Read the result with
`effects.value(player, "speed")` (1.0 when nothing is on).

* `speed`, `jump`, `gravity` are moved by the **engine**: it calls `engine.set_player_physics(name, {speed=, jump=, gravity=})`.
  This works in single player, when hosting, and on a dedicated server (the server's own movement simulation uses the same numbers
  and tells the client with every position update, so there is no rubber-banding).
* Every other key (`dig_speed`, `luck`, `reach`...) is yours: read it with `effects.value()` where it matters
  (the engine does nothing with it).

You can call `engine.set_player_physics("Alex", { speed = 1.5 })` yourself, but then the effects library and you both write the same
numbers: use an effect instead.

### Saving and showing

Effects are saved with the world (`engine.set_storage("effects:<name>")`) when they change and when the player leaves, and come back
when they join. If the `hud` library is there, a small "Effects" list shows level and time left; `effects.show_hud = false` turns it off (Craft & Ruin does, and draws Minecraft-style icons and an inventory panel instead: see `magic.md`).

### Health effects

`regeneration` and `poison` call `effects.heal_fn(player, n)` and `effects.damage_fn(player, n, reason)`. By default heal goes to
`survival.heal` (when survival is installed) and damage to `engine.damage_player`. Replace either function to plug in your own health.

### Changing another mod's effect

```lua
effects.override("base:speed", { modifiers = { speed = 0.3 } })      -- the same override layers as everything else
```

## Potions

```lua
-- a bottle item that gives speed II for 90 s, whatever its data says:
effects.register_potion("mymod:bottle", { effect = "base:speed", level = 2, duration = 90, returns = "glass_bottle" })

-- one item, many potions: the effect is in the stack's data
local meta = effects.potion_meta("base:regeneration", { level = 2, duration = 20 })
-- give a stack of "mymod:bottle" with that data text; drinking reads it
effects.drink("Alex", meta)             -- or apply it yourself without an item
```

Drinking (right click) uses the player's hotbar, so it runs where the items are: single player and hosting. On a dedicated server, call
`effects.apply` from your server mod instead (for example when your own item event fires).

## Item data (`itemdata`)

```lua
local meta = itemdata.with_name("", "Excalibur")
meta = itemdata.with_lore(meta, { "Pulled from a stone.", "Once." })
meta = itemdata.with(meta, "owner", "Alex")
itemdata.get(meta) -> { wear, enchantments, name, lore, data }

itemdata.set_name(nil, "Excalibur")     -- the selected hotbar slot (or a slot number)
itemdata.set_lore(nil, { "line one" })  itemdata.set(nil, "owner", "Alex")  itemdata.value(nil, "owner")
```

* The data text is the same one that holds durability (`wear`) and enchantments, so one item carries all of it and it moves with the item
  (dropped, in chests, saved).
* **Stacking:** `itemdata.same(a, b)` / `itemdata.stackable(nameA, metaA, nameB, metaB)`: stacks join only if name, lore, wear,
  enchantments and data match. `itemdata.set_unstackable(item)` for items that must never stack.
* Names are cut to 80 characters, lore to 16 lines of 120. Keys are letters, digits, `_` and `.`.
* With the survival mod, `itemdata.install_tooltip()` shows lore in its tooltip.

## Coming from Luanti or Minecraft

| Luanti | BlockSmith |
|---|---|
| `itemstack:get_meta():set_string("description", "X")` | `itemdata.set_name(slot, "X")` |
| `meta:set_string("owner", name)` | `itemdata.set(slot, "owner", name)` |
| `player:set_physics_override({speed = 1.5})` | `effects.apply(name, "speed", ...)`, or `engine.set_player_physics(name, { speed = 1.5 })` |
| `/effect @s speed 30 2` | `effects.apply(name, "speed", { duration = 30, level = 2 })` (Minecraft amplifier 1 = level 2) |
| `NBT: Enchantments`, `display.Name`, `display.Lore` | `enchantments`, `itemdata.name`, `itemdata.lore` |

## Known limits

* Effects are for players. Mobs can use your own timers; entity effects are a later step.
* Death does not clear effects by itself: call `effects.clear(name)` from your death handling (the survival mod will do this when it is migrated).
* Particle swirls and effect icons in the inventory screen wait for the particle API (#130).
