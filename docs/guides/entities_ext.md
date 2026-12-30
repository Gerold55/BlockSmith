# Mob upgrades: saved data, size and tilt, projectiles, breeding, riding

Small libraries on top of `entities.register`. All are plain Lua in `lualib/`, loaded by the base mod, with no survival mod needed.
Tests: `tests/entity_libs_test.lua`. Example: `examples/mobs_plus/`.

## 1. A table that belongs to one mob, saved: `self.data`

```lua
entities.register("mymod:dog", {
    hitbox = { 0.6, 0.8 },
    on_right_click = function(self, player, item)
        self.data.owner = player           -- remembered after saving and loading the world
        self.data.tamed = true
    end,
})
```
`self.data` is a plain table (numbers, text, true/false, lists, tables - no functions). You do not write `on_save` / `on_spawn`
for it. If you do write them, they keep working: `on_save` returns what it always returned and `on_spawn` gets it back.
Worlds saved before this still load.

## 2. Size and tilt of one mob

```lua
self:set_scale(0.5)        -- half size (1 = as registered). The hitbox stays the type's...
self:set_scale(0.5, true)  -- ...unless you pass true: then the hitbox shrinks too (smaller to hit, fits through 1-block gaps, paths use it)
self:set_hitbox_scale(1.2) -- the hitbox alone;  self:get_hitbox_scale()
self:set_rotation(pitch, roll)   -- degrees: tilt forward/back, lean sideways (90 = lying on its side)
local s = self:get_scale(); local p, r = self:get_rotation()
```
Everybody sees it, also on a server. They are saved with the mob (inside `self.data`'s wrapper).

### A model or texture for one mob

```lua
cow:set_model("pig.geo.json", "pig.png")   -- this one cow now looks like a pig (files as in entities.register)
cow:set_model(nil, "cow_brown.png")        -- only the texture (nil keeps what it has)
cow:set_model("", "")                      -- back to the type's own look
local model, texture = cow:get_model()
```
Everybody sees it, also on a server (protocol 15); the engine builds each model/texture pair once and keeps it. Hitbox, animations
and AI stay the type's: it is a coat of paint, not a new mob. Saved with the mob.

### Attaching one mob to another

```lua
parrot:attach_to(cow, 0, 1.6, 0)     -- (parent, x forwards, y up, z to the right of the parent's facing)
parrot:attach_to(cow, 0, 1.6, 0, false)   -- the offset does not turn with the parent (and the parrot keeps its own yaw)
parrot:detach();  parrot:get_attached() --> parent id, x, y, z (or nil);   cow:get_children() --> list of ids
```
An attached mob does not walk, fall or get pushed by itself: each step it is put at the parent's position (+ the offset, turned
with the parent) and takes its yaw. Chains work (a parrot on a rider on a horse). If the parent dies or goes away the child is free
again. Attachments are not saved: re-attach in `on_spawn` from `self.data` if you want them kept.

## 3. Projectiles

```lua
projectiles.register("mymod:arrow", {
    model = "arrow.geo.json", texture = "arrow.png",      -- like any mob
    speed = 30, gravity = 12, damage = 4, lifetime = 20,
    on_hit_entity = function(self, target, info) end,     -- return false to fly on
    on_hit_player = function(self, name, info) end,
    on_hit_block  = function(self, pos, info) end,
})
projectiles.shoot("mymod:arrow", { x, y, z }, { dx, dy, dz }, { owner = "bob", speed = 40, damage = 6 })
```
It flies in small steps (no tunnelling through thin walls), turns to face where it goes, never hits its owner,
hurts mobs and players by `damage`, and disappears after `lifetime` seconds. Fireballs: `damage = 0` and do the rest in
`on_hit_block` (`explosions.create(...)`). Entities only move near players, like every mob.

## 4. Breeding and babies

```lua
entities.register("mymod:cow", breeding.apply({
    hitbox = { 0.9, 1.4 }, model = "cow.geo.json",
}, {
    food = { "wheat" },        -- items, or "#tag"
    baby_scale = 0.5, love_time = 30, cooldown = 300, grow_time = 1200,
    on_love = function(self, player) end,                -- hearts, a sound ...
    on_baby = function(baby, parent_a, parent_b) end,
}))
breeding.consume = function(player, item) ... remove one from that player's hand ... return true end   -- your inventory mod sets this
```
Right-click with food: it is in love for `love_time` seconds; two in love close together walk to each other and a
baby appears (small, `data.baby = true`); the parents rest for `cooldown` seconds; the baby grows up after `grow_time`.
State is in `self.data` (`love`, `cooldown`, `baby`, `age`).
Your own `on_right_click` and `on_step` still run first.
Until a game sets `breeding.consume`, feeding does not use the item up.

## 5. Riding (singleplayer, hosting, and joined players on a server)

```lua
entities.register("mymod:horse", riding.apply({ hitbox = { 1.3, 1.9 }, model = "horse.geo.json" },
    { seat_height = 1.3, speed = 6.5, sprint_speed = 11, jump = 9,
      can_ride = function(self, player, held) return held == "saddle" end }))
```
A **saddle** (optional): `riding.apply(def, { saddle = "mymod:saddle", saddle_model = "horse_saddled.geo.json", saddle_texture = "horse_saddled.png" })`.
The mob can only be ridden once saddled: right-click with the saddle item puts it on (`breeding.consume` uses one up; babies are refused),
then an empty hand mounts. `riding.saddled(self)`, `riding.set_saddle(self, true|false)` (false drops the saddle and throws the rider off);
event `riding:saddle`. The saddle state lives in `self.data.saddle`, so it is saved, and the saddled look comes back after a reload.

Right-click mounts; W/S/A/D move, the mouse steers, Ctrl gallops, Space jumps, Shift gets off.

**On a dedicated server or a LAN host** it works the same for joined players: the server reads the rider's held keys and look direction
(`engine.player_input(name)` -> `{ forward, back, left, right, jump, sneak, sprint, yaw, pitch }`, also usable for your own mods),
holds the rider still (`engine.set_player_physics(name, { speed = 0, jump = 0, gravity = 0 })`; the rider's own keys still reach the server)
and puts them at the mob's seat every step (`engine.teleport_player`). Getting off (or leaving the game, or the mob dying) restores their movement.
Note: riding resets that player's `set_player_physics` multipliers to 1 when they get off (it does not remember a speed potion).
`riding.mount(self, player)`, `riding.dismount(self)`, `riding.rider(self)`; events `riding:mount` / `riding:dismount`
(`events.on("riding:mount", function(e) e.mob, e.player end)`). Saddles: `can_ride` decides.

## 6. Flying and swimming: `nav`

Walking mobs use `self:go_to`. Things with `gravity = false` (birds, bees, fish) use `lualib/navigation.lua` (global `nav`; the creatures mod's
own helpers, made general):

```lua
on_step = function(self, dt)
    if nav.arrived(self, dt) then nav.wander_air(self, { range = 8, low = 1, high = 4 }) end   -- or nav.wander_water(self, { range = 8, min_depth = 2 })
    self:fly_to(self.nav.x, self.nav.y, self.nav.z, 2.2)                                       -- or self:swim_to(...): stops at the water's edge
end
```
`nav.fly_to / swim_to` steer straight at the point (flyers go up and round a block in the way; swimmers return `false` as the 2nd value
when the next step would leave the water). `nav.pick_air / pick_water` give a point; `nav.is_water / is_solid / ground_below` are the checks.

## Luanti comparison

| Luanti | Here |
|---|---|
| `luaentity` fields / `get_staticdata` + `on_activate(staticdata)` | `self.data` saved for you; `on_save` / `on_spawn` also still there |
| `obj:set_properties{visual_size=...}` | `self:set_scale(f)` |
| `obj:set_rotation{x,y,z}` | `self:set_rotation(pitch, roll)` + `self:set_yaw(deg)` |
| `obj:set_attach(parent, ...)` | `riding.mount` (player on a mob), `mob:attach_to(parent, x, y, z)` (mob on mob) |
| a bow in `mobs_redo` / `arrow` entities | `projectiles.register` / `projectiles.shoot` |

## Not yet (honest list)

* The creatures mod still uses its own copies of the flying/swimming helpers (moving it onto `nav` is part of #132).
* Projectiles are not saved (they live a few seconds).


## Two (or more) people on one vehicle: `seats`

`riding.apply(def, { seats = 2, seat_spacing = 0.8, ... })` gives a vehicle more than one seat. The first person to right-click drives; the next right-click sits behind them (the driver sits a little forward, passengers behind, `seat_spacing` blocks apart). Sneak to get off. If the driver gets off, the first passenger takes the controls. `riding.dismount(self, name)` removes one person, `riding.dismount_all(self)` everybody (it is called when the vehicle dies or loses its saddle), `riding.riders(self)` lists everyone on board (driver first) and `self.passengers` is the list behind the driver. The event `riding:mount` now carries `passenger = true|false`. All boats (`transport.register_boat`, so the reef skiff and raft too) are made with `seats = 2`.


## More for mobs: health, speed, pushing, paths, names

- `self:set_max_health(h)` changes what a mob can hold (its health is set separately with `self:set_health`).
- `self:set_speed_factor(f)` scales how fast it walks: 1 is its own speed, 0.5 half. It applies until changed.
- `self:set_damage_scale(f)` multiplies every hit this one takes, from players and from `self:damage`: 0.8 is a fifth
  less (a resistance effect), 0 takes nothing, 2 twice as much.
- `self:set_absorption(points)` gives it points that soak up damage before its health; `self:get_absorption()` says how
  many are left. Neither is saved with the world: set them again when the creature is loaded.
- `self:set_push_rule(group, rule)` puts the mob in a group and says how it pushes others: `"always"` (the default), `"never"`, `"own"` (only its own group) or `"others"` (only other groups).
- `self:set_path_through(names)` lets `go_to` plan its way through those blocks even though they are solid, for creatures that open doors. `nil` clears it. Opening the door is still your code.
- In a mob's definition: `float_depth` (how deep in blocks it sits when floating; small values stand high on a liquid) and `despawn_distance` (how far from every player it must be before it may despawn).
- Name tags: `self:set_nametag(text)`. A game may put colour around a team's prefix and suffix in the text.

## Entities that shine

`full_bright = true` in `entities.register` draws the entity at full brightness however dark its surroundings are
(its own picture only: it does not light up the blocks around it).
