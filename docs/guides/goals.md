# Goals: mob behaviour without one giant `on_step`

`lualib/goals.lua` (loaded by the base mod as the global `goals`). The idea is the one Minecraft and Forge mods use: a mob has a **list of small behaviours**
(goals), each with a **priority**, and the engine decides every tenth of a second which of them run.

* A goal says when it wants to start (`can_start`), when it should go on (`can_continue`), and what to do each step (`tick`).
* Lower number = more important. Goals that share a **flag** (`move`, `look`, `jump`, `target`) cannot run together: a more important one pushes a less important one out, and the
  less important one comes back when the other is done. Goals with different flags run side by side (swimming up *and* walking).
* Goals know nothing about each other. Add one, remove one, change a number: the rest keeps working. That is what makes mobs easy to tweak for other mods.

## 1. In a mob's definition

```lua
entities.register("mymod:deer", {
    hitbox = { 0.7, 1.4 }, health = 10, model = "deer.geo.json", texture = "deer.png",
    goals = {                                      -- { priority, goal, options }
        { 0, "float" },                            -- swim up in water
        { 1, "panic",          { speed = 1.8 } },  -- run about after being hurt
        { 2, "avoid",          { players = true, range = 7, speed = 1.4 } },
        { 6, "wander",         { radius = 8 } },
        { 7, "look_at_player", { range = 6 } },
        { 8, "look_around" },
    },
})

entities.register("mymod:bandit", {
    hitbox = { 0.6, 1.8 }, health = 20,
    goals   = { { 2, "melee_attack", { damage = 3, reach = 1.8 } }, { 6, "wander" } },
    targets = {                                    -- who to go for (the `target` flag): kept apart from the goals so a mob
        { 1, "hurt_by_target", { alert = 16 } },   -- can have both a fight and a walk
        { 2, "target_nearest_player", { range = 14, see = true, when = function(self) return my_is_night() end } },
    },
    on_step = function(self, dt) end,              -- your own on_step still runs, after the goals
})
```

Goals are not saved: a mob loaded from the world gets its list from its definition again.

## 2. The built-in goals

| goal | flags | what it does | options (defaults) |
|---|---|---|---|
| `float` | jump | swims up while in water | `speed` (2) |
| `wander` | move | walks to a random place now and then | `radius` (8), `speed` (1), `chance` (0.04 per tenth of a second) |
| `look_at_player` | look, move | stands and looks at a player nearby for 2-4 s | `range` (6), `chance` (0.02) |
| `look_around` | look, move | turns on the spot | `chance` (0.02) |
| `panic` | move | runs about for a few seconds after being hurt | `speed` (1.6), `seconds` (3), `radius` (8) |
| `avoid` | move | keeps away from players and/or other mobs | `players` (false), `types` ({}), `range` (8), `speed` (1.4), `flee` (10) |
| `follow_owner` | move, look | walks after the owner and catches up, teleports when far | `owner(self)` (`self.data.owner`), `start` (10), `stop` (2.5), `teleport` (24, 0 = never), `speed` (1.2) |
| `sit` | move, jump, look | stays put while `self.data.sitting` (give it a low number) | `sitting(self)`, `animation` ("sit"), `stand_animation` ("idle") |
| `return_home` | move | goes back to `self.data.home = {x,y,z}` when farther than `radius` | `home(self)`, `radius` (24), `speed` (1.1) |
| `tempt` | move, look | follows a player holding one of `items` | `items`, `holding(self, name)`, `range` (10), `speed` (1.1), `stop` (2.5) |
| `melee_attack` | move, look | chases the target and hits it on a cooldown | `speed` (1.3), `reach` (1.8), `damage` (3), `cooldown` (1), `reason`, `animation` ("attack") |
| `target_nearest_player` | target | picks the nearest player in range | `range` (16), `see`, `when(self)`, `ignore(self, name)`, `chance` (0.1) |
| `target_entities` | target | picks the nearest mob of `types` | `types`, `range` (12), `see`, `when(self)`, `chance` (0.1) |
| `hurt_by_target` | target | whoever hurt it becomes the target, and the mobs of its kind within `alert` blocks join in | `memory` (8 s), `alert` (16, 0 = alone) |

Notes:

* "Hurt" is noticed when the mob's health goes down; the culprit is guessed as the nearest player within 8 blocks. (A projectile from far away is not blamed on anyone: set the
  target yourself with `goals.set_target(self, "player", name)` from your `on_punch` / projectile code.)
* `tempt`'s default check only sees the **local** player's hand (`engine.get_held_item`). On a server pass `holding = function(self, playerName) ... end`
  with your own way of reading what a player holds.
* The goals read their numbers from the options table: `{ 6, "wander", { radius = 3, chance = 0.01 } }` is a mob that barely moves.

## 3. Your own goal

```lua
goals.register("mymod:steal", {
    flags = { "move", "look" },
    interruptible = true,                                          -- false: nothing less important may push it out
    can_start    = function(self, g) return nearest_chest(self) ~= nil end,
    can_continue = function(self, g) return g.chest ~= nil end,    -- default: can_start again
    start = function(self, g) g.chest = nearest_chest(self) end,   -- g = this goal's state for this mob, g.o = its options
    tick  = function(self, g, dt) self:go_to(g.chest.x, g.chest.y, g.chest.z, g.o.speed or 1) end,
    stop  = function(self, g) self:stop() end,
})
-- then:  goals = { { 3, "mymod:steal", { speed = 1.3 } } }
-- or inline, without a name:  { 3, { flags = { "move" }, can_start = ..., tick = ... } }
```

`can_start` is called about ten times a second for goals that are not running, so keep it cheap (use `chance` like `wander` does, or look at one thing).

## 4. On mobs that already exist

You can give goals to any registered mob, also another mod's:

```lua
-- from the mob type's own on_spawn (or the on_entity_spawned hook), once per mob
goals.attach(self, { { 3, "avoid", { types = { "mymod:wolf" }, range = 10 } } })
-- a mob that was not registered with goals needs the step called from its own on_step:
--    goals.step(self, dt)
goals.add(self, 4, "wander", { radius = 12 })    goals.remove(self, "wander")    goals.detach(self)
goals.running(self)                              -- { "wander", "target_nearest_player" } (for debugging)
goals.set_target(self, "player", "Ann")  goals.set_target(self, "entity", id)  goals.get_target(self)  goals.clear_target(self)
```

Changing the thinking rate: `goals.think = 0.1` (seconds). Errors: a goal that raises an error is switched off for that mob and the error printed once with the mob's name,
so one bad goal does not stop the others.

## 5. Tests and limits

`tests/goals_test.lua` (plain Lua, stub mobs): priorities and flags, a stubborn goal, follow/sit, avoid, melee with cooldown, targets, pack alert, entity targets, errors.
Not there yet: pathing in tight spaces (goals use `go_to`), flying/swimming goals (use `lualib/navigation.lua` from your own goal), ranged attacks (call `projectiles.shoot` in a goal's `tick`).
