# Ranged: throwing, bows and fishing

`ranged` (base mod, `mods/base/ranged.lua`) turns the physics bodies into things players use: a snowball you throw, an arrow
you shoot with a bow, a bobber you cast. The flight is a [physics body](physics.md) (gravity, drag, hits against the real
blocks, arrows that point along their flight and stick in what they hit); `ranged` adds who threw it, what it hurts, the
items, drawing a bow, ammo and fishing.

Craft & Ruin's `ranged_weapons` mod (`games/craft_and_ruin/mods/ranged_weapons`) is the worked example: snowball throwing,
`bow` + `arrow`, `fishing_rod`, with textures, models, sounds, particles and recipes.

## Holding and letting go: `engine.register_item_release`

A bow needs to know when the button is let go. The engine now has the other half of `engine.register_item_use`:

```lua
engine.register_item_release("bow", function(info)
    -- info = { item, slot, count, held = seconds the button was held, cancelled = bool, sneaking, player = {x,y,z} }
    if info.cancelled then return end            -- the slot was changed or a screen opened: nothing to loose
    local power = math.min(1, info.held / 1.0)
end)
engine.get_item_hold()      -- seconds the right button has been held on such an item (0 = not holding): for a draw bar
```

- The hold starts on the right-click press with an item that has a release handler in the active slot. It ends once: the
  handler runs when the button is let go, or with `cancelled = true` when something breaks the hold (another hotbar slot,
  a menu, chat, the game paused).
- It works next to `register_item_use`: the use handler still runs on the press (and on every repeat while it is held).
- It is the **player's game** that sees the button, like `register_item_use`: send the result to the world yourself
  (`engine.send_to_server`). `ranged` does that for you.

## Registering things

```lua
-- 1. what flies
ranged.register_projectile("mymod:arrow", {
    entity = { model = "arrow.geo.json", texture = "arrow.png", hitbox = { 0.2, 0.2 } },   -- how it looks (or an entity name)
    size = 0.12, gravity = 16, drag = 0.015,          -- the physics body
    damage = 6, speed = 50, lifetime = 20,
    stick = true, stuck_lifetime = 120,               -- stays in the block (and is saved with the world) ...
    pickup = "arrow",                                 -- ... and gives this item to a player who walks up to it
    hit_sound = "mymod:thud", stick_sound = "mymod:thud", hit_particle = "mymod:splash", trail = "mymod:trail",
    on_hit_entity = function(body, mob, info) end,    -- return false to fly on; info = { pos, owner, damage, speed }
    on_hit_player = function(body, player_name, info) end,
    on_hit_block  = function(body, pos, info) end,    -- return false to fly on
    on_remove     = function(body, reason) end,       -- "hit" | "expired" | "stuck-expired" | "picked-up"
})

-- 2. what uses it
ranged.register_throwable("snowball", { projectile = "mymod:snowball", speed = 18, cooldown = 0.25, spread = 1, consume = true })
ranged.register_ammo("arrow", { projectile = "mymod:arrow", damage = 1 })            -- damage = a multiplier
ranged.register_bow("bow", { ammo = { "arrow" }, draw_time = 1.0, speed = 58, damage = 6, spread = 4, min_power = 0.12,
                             sound = "mymod:twang", on_shoot = function(player, body, power) end })
ranged.register_rod("fishing_rod", {
    bobber = { entity = { model = "bobber.geo.json", texture = "bobber.png" }, size = 0.22 },
    cast_speed = 14, max_line = 28, wait = { 5, 22 }, bite_time = { 0.9, 1.7 }, lure = 0, luck = 0,
    line = "mymod:line", splash = "mymod:splash",                       -- particles
    sound_cast = "...", sound_bite = "...", sound_catch = "...", sound_reel = "...", sound_snap = "...",
    loot = function(player, bobber) return { { item = "raw_fish", count = 1 } } end,   -- default: loot.fish({ luck = luck })
    on_catch = function(player, stacks) end, on_cast = function(player, bobber) end,
})
```

The `entity` table is what `entities.register` takes (model, texture, hitbox, scale...). The visual is created and kept in
step with the body for you (it is not saved: after a restart a stuck arrow gets a new one). Sound and particle ids are
events from `sounds.register` / `particles.register`, so players on a server hear and see them too.

### From code

```lua
local body = ranged.shoot("mymod:arrow", "Alex", { x, y, z }, { dx, dy, dz }, { speed = 40, damage = 7, spread = 1 })
ranged.shoot_from_player("mymod:arrow", "Alex", { speed = 40 })   -- from the player's eye, along where they look
ranged.get_bobber("Alex")                                          -- their bobber body (or nil)
ranged.projectiles["mymod:arrow"].damage = 8                       -- everything is a plain table: tune it from another mod
```

## Guns and other weapons (crossbows, tridents, ender pearls...)

The bow is one weapon among several. A **gun mod** registers its guns the same way and gets ammunition, wear and enchantments for free.

```lua
ranged.register_projectile("mygun:bullet", { size = 0.08, gravity = 0, drag = 0, damage = 5, speed = 120, stick = false })
ranged.register_ammo("bullet", { projectile = "mygun:bullet", damage = 1 })
ranged.register_gun("rifle", { ammo = { "bullet" }, cooldown = 0.12, auto = true, speed = 140, damage = 5, spread = 1.2,
                               recoil = 0.8, magazine = 30, reload_time = 2.0, durability = 900 })
ranged.register_gun("shotgun", { ammo = { "shell" }, pellets = 8, spread = 6, cooldown = 0.9 })
ranged.register_crossbow("crossbow", { ammo = { "arrow" }, draw_time = 1.25, damage = 8 })      -- hold to load, click to fire
ranged.register_throwable("trident", { projectile = "mygun:trident", durability = 250 })        -- wears, keeps its enchantments
```

* **Gun**: a click shoots; `auto = true` keeps shooting while the button is held; `pellets` makes a shotgun; `recoil` kicks the view up (degrees).
  `magazine = n` makes it load n rounds first (an empty magazine reloads by itself after `reload_time`; `ranged.reload()` starts one by hand,
  bind it to a key); without a magazine every shot takes a round from the player's ammunition. The magazine is kept in the item's data.
* **Crossbow**: hold to load (kept in the item's data, so it stays loaded when you change slot or save), then click to fire.
* **Trident**: a throwable with `durability`. The thrown stack keeps its wear and enchantments; they travel with the projectile and come back
  when someone picks it up (`pickup = "trident"` on its projectile).
* **Ender pearl**: a throwable whose projectile moves its owner in `on_remove` (see Craft & Ruin's `ranged_weapons/init.lua`).
* A weapon with `durability` becomes a *tool* (tools API): `tools.wear` wears it by `wear_per_shot` (1) a shot, it shows a wear bar and a tooltip,
  Unbreaking works, and it takes enchantments. It breaks at its limit like any tool. Creative players never wear it.

### Ammunition from anywhere

Ammunition is looked for in every **ammo source** in order (lower `priority` first). The hotbar is built in; Craft & Ruin adds the offhand (10),
the survival inventory (60) and the worn backpack (70). Add your own (a quiver, a magazine pouch, a bandolier):

```lua
ranged.add_ammo_source("mymod:quiver", {
    priority = 30,
    find  = function(wanted) ... return "arrow", token end,   -- wanted = { "arrow", ... }; nil when you have none
    take  = function(token) ... return true end,              -- use one up
    count = function(wanted) return 12 end,                   -- (optional) the number shown in the ammunition line
})
```
`ranged.find_ammo(list)` and `ranged.count_ammo(list)` give any mod the same answer. A line at the bottom right shows the ammunition (or `12 / 30`, `Reloading...`,
`Loaded`) while a ranged weapon is in the hand (`ranged.status_text = false` turns it off).

### Enchantments

```lua
ranged.register_enchant("power", { max_level = 5, types = { "bow", "crossbow" },
    modify   = function(ctx, level) ctx.damage = ctx.damage * (1 + 0.25 * (level + 1)) end,     -- before the shot (ctx.speed, damage, spread, pellets, pierce, power, ammo...)
    on_shoot = function(ctx, level, shot) end,                                                   -- each projectile made
    on_hit   = function(ctx) ctx.target:set_fire(5) end,                                         -- a projectile hit (ctx.damage can be changed)
    keeps_ammo = function(level, ammo) return ammo == "arrow" end,                               -- Infinity
    draw_time  = function(level) return 1 - 0.2 * level end,                                     -- Quick Charge (bows and crossbows)
    reload_time = function(level) return 0.8 end })                                              -- guns
```
This also makes the `enchantments` library entry (so `/enchant power 3` works on the weapon in hand; tool types are `bow`, `crossbow`, `gun`, `thrown`).
Craft & Ruin ships Power, Punch, Flame, Infinity, Quick Charge, Multishot and Piercing (`mods/ranged_weapons/enchants.lua`).

**What is trusted.** The player's game reads its own item (wear, enchantments, ammunition) and tells the world what was fired; the world makes
the shot. The world checks the weapon exists, the ammunition fits it, the rate, and that every enchantment exists and its level is within its
maximum; it never takes the ammunition or wear itself. This is the same trust the rest of the inventory has (the inventory lives in the player's game).

Example: `examples/gun_mod`. Tests: `tests/ranged_weapons_test.lua`.

## How a shot happens

| Where | What |
|---|---|
| The player's game | Right-click (throw), or draw + release (bow): works out the power from `engine.get_item_hold()`, finds the ammo in the **hotbar**, takes it out of the stack (not in creative) and sends one line of text on the `ranged:act` channel: `bow bow arrow 0.85 dx dy dz`. A draw bar is shown while a bow is drawn. |
| The world (server, host, singleplayer) | Checks the line (the item and the ammo exist and fit each other, power 0..1, a rate limit, a cooldown that grows with the draw time), takes the player's real eye position and look from `engine.get_player_info(name)` (the player's own look is only used when the world has none), and makes the body. |
| Hits | Every step the body's path is checked in 0.3-block pieces against mobs (their feet-to-head box), players and the blocks, so a fast arrow cannot skip a thin target. The owner is ignored for the first quarter second. |
| Sticking | An arrow that hits a block at speed is pushed in a little, **frozen** (it costs nothing), and saved with the world. After `pickup_delay` seconds a player within `pickup_radius` is given the item (their game adds it to the hotbar; creative players get nothing). |

The numbers come from `ranged.settings`: `act_rate`, `eye_height`, `max_speed`, `max_damage`, `pickup_radius`, `pickup_delay`, `hit_radius`.

Damage of a bow shot = `bow.damage * (0.3 + 0.7 * power) * ammo.damage`, +30 % for a full draw; speed =
`bow.speed * (0.25 + 0.75 * power)`; the aim gets wobblier the shorter the draw.

## Fishing

1. Right-click with the rod: the bobber is cast along your look (a physics body with buoyancy, so it floats).
2. While it floats in water a bite comes after a random wait (`wait`, shortened by `lure`): the float dips, there is a
   splash and a "Something bit!" line. You have `bite_time` seconds.
3. Right-click again: a bite gives a catch from `loot.fish({ luck })` (the three fishing tables the game registers under
   `loot.fishing`), thrown towards you as a dropped item; with no bite the line just comes in. A mob the hook is touching is
   dragged to you.
4. The line breaks past `max_line` blocks; changing the hotbar slot or leaving the game reels it in.

## Limits

- Ammo has to be in the hotbar (the engine has no inventory API beyond the hotbar).
- The world cannot see how long a bow was drawn: it limits shots by a cooldown tied to the claimed power and by the rate
  limit. A modified client can shoot at full power straight away; it cannot shoot faster than that or from another place.
- A body in a chunk that is not loaded is frozen (like mobs), so an arrow shot beyond the loaded distance does not land
  until it times out.
- Bows have no durability and no enchantments yet (items-with-data is its own module: `lualib/itemdata.lua`).

Example: `examples/ranged_basics`. Tests: `tests/ranged_test.lua`.
