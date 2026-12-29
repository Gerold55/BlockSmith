# Creatures in depth

This chapter follows one creature from registration to death. The chapters "Mobs and other entities" and "Mob upgrades" show the
ideas; the full list of calls is in the Engine reference.

## Who runs the code

Creature code runs on the **authority**: singleplayer, the host, or a dedicated server. A player who joined sees the creature move
and animate, but `on_step` and the other callbacks do not run on their computer. So:

* Change the world, give items and spawn things freely inside callbacks.
* For something only one player should see (a screen, a sound just for them), send it to that player rather than calling it
  directly from the callback.
* `entities.spawn` returns `nil` on a joined player's computer.

## The definition

```lua
entities.register("garden:snail", {
    model = "snail.geo.json", texture = "snail.png", animations = "snail.animation.json",
    hitbox = { 0.6, 0.4 },        -- width, height in blocks
    health = 6, scale = 1.0, eye_height = 0.3,
    step_height = 0.5,            -- ledges it walks up without jumping
    auto_jump = false,            -- walking into a 1-block step does not jump it
    max_drop = 2,                 -- paths never step off higher ledges than this
    gravity = true, collides = true,
    sinks = true,                 -- walks on the bottom of water instead of floating
    knockback = true,             -- pushed back when hit
    solid = true,                 -- bumps into players and other creatures
    despawn = false,              -- true: removed when no player is near
    drops = { { "slimeball", 0, 2 } },   -- item, fewest, most
})
```

## Callbacks

| Callback | When | What returning a value does |
|---|---|---|
| `on_spawn(self, data)` | it appears, and again when the world loads it | `data` is what you passed to `spawn`, or what `on_save` returned |
| `on_step(self, dt)` | every update while a player is near | |
| `on_right_click(self, player, item)` | a player uses it | |
| `on_punch(self, player, item, damage)` | a player hits it | `true`: you dealt with it, no damage. A number: deal that much instead |
| `on_death(self, killer)` | health reaches 0 | `true`: it lives after all |
| `on_save(self)` | the world is saved | a **string**, kept with the creature |
| `on_entity_pick(self, player)` | pick block is used on it | |

`self` is the same table for the creature's whole life, so keep your own fields on it. Fields are **not** saved by themselves:
put what matters into `on_save` and read it back in `on_spawn`.

```lua
on_save = function(self) return tostring(self.hunger or 0) end,
on_spawn = function(self, data)
    if type(data) == "string" then self.hunger = tonumber(data) or 0 end
end,
```

## Moving

```lua
on_step = function(self, dt)
    self.think = (self.think or 0) - dt
    if self.think > 0 then return end
    self.think = 1.0                      -- think once a second, not every update
    local x, y, z = self:get_pos()
    local who, px, py, pz, far = entities.nearest_player(x, y, z, 12)
    if who and far > 2 then self:go_to(px, py, pz, 1.2)
    elseif not self:is_moving() then self:wander(8, 0.6) end
end,
```

`walk(speed)` goes straight ahead, `walk_to(x, z, speed, near)` heads for a point, and `go_to(x, y, z, speed)` finds a path
around walls. Ask `path_state()` how a `go_to` is doing.

## Natural spawning

```lua
entities.register_spawn{
    name = "garden:snail", on = { "grass_block" },
    min_light = 9, chance = 0.4, group = { 1, 3 }, max_nearby = 4,
    when = "day",                 -- "day", "night" or "any"
    sky = true,                   -- only under open sky
    category = "animals",
    dimensions = { "overworld" }, -- or "*" for every dimension
    can_spawn = function(x, y, z) return y > 50 end,   -- your last word
}
entities.set_spawning{ interval = 2, attempts = 3, min_distance = 24, max_distance = 48,
                       cap = 40, caps = { animals = 12 } }
```

## When something goes wrong

* **It never appears:** check `on` names real blocks, the light range fits the time of day, and `cap` is not already full.
* **It forgets things after reloading:** the field is not returned by `on_save`.
* **It does nothing for a joined player:** that is expected for callbacks; see "Who runs the code".
