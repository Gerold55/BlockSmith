# Library reference

Every base library (`lualib/*.lua`) starts with a comment that lists its calls. This chapter is that comment, copied word for word by `docs/tools/gen_lib_reference.py`, so it cannot drift from the code. For the *why* and worked examples, read the chapter named in the contents; for every call of one library, read it here.


## `ambient_fx`

*ambient_fx.lua - effects that blocks make by themselves (a torch's flame and smoke, a lava pop, a smoking furnace),*

```text
shown to EVERY player: the one playing here, one who joined a server, or a LAN guest.

Why it exists. The engine's `particles.register_ambient` runs in the game of the player who looks at the block, and a
player who joined a server does not run the game's Lua, so nothing happened for them. `ambient_fx` runs where the game
rules run (a server, a host, singleplayer), finds the blocks around each player and starts a particle emitter for that
player. Only data goes over the network (a particle type's name and a position), and an emitter lasts until the player walks
away or the block goes, so a torch costs one message, not one per flame.

  ambient_fx.register("mymod:candle", {
      nodenames = { "candle", "candle_lit" },      -- block names ...
      match = "candle",                             -- ... and/or: every block whose name contains this text
      emitters = {                                  -- one or more particle emitters (the type is a particles.register name)
          { type = "mymod:candle_flame", offset = { 0.5, 0.6, 0.5 }, rate = 4 },     -- offset from the block's corner
          { type = "mymod:candle_smoke", offset = { 0.5, 0.8, 0.5 }, rate = 1 },
      },
      needs_air_above = false,                      -- only blocks with air on top (a lava surface, not deep lava)
      needs_air_below = false,                      -- only blocks with air underneath (leaves that can shed a leaf)
      when = function(x, y, z, name) return true end,  -- your own test, run on the server; false = no effect here
      skip_local = false,                           -- true: the player of THIS game already has these some other way
  })
  ambient_fx.list() / ambient_fx.get(id) / ambient_fx.override(id, { ... }) / ambient_fx.disable(id)     -- a registry
  ambient_fx.settings = { range = 15, interval = 1.0, max_per_player = 40 }

Emitter fields: type (required), offset (default the block's middle), rate (per second, default the type's), and any other
particles.add_emitter option (amount, color, near ...). Options you give win over the particle type.
A player in another dimension is handled in that dimension. The player of this game (singleplayer / host) gets the same
effects unless skip_local = true (Craft & Ruin's torches and lava keep the engine's richer local version).
Limits: at most `max_per_player` emitters per player at once (the nearest blocks win), a look around every `interval`
seconds, blocks within `range` (at most 15; it looks 10 blocks up and down). A joined player's game keeps at most 64 emitters from all mods together.
```

Source: `lualib/ambient_fx.lua`.


## `animsync`

*animsync.lua: sounds and effects that stay in step with an animated block picture.*

```text

  local animsync = require("animsync")
  animsync.frame("mymod:tv")                 --> frame (1..n), seconds until the next frame, frames, frame_time
  animsync.on_frame("mymod:tv", 1, fn)       -- fn(frame) each time the picture reaches frame 1 (nil = every frame)
  animsync.attach_sound("mymod:tv", { sound = "tv_static", frame = 1, radius = 20 })
      -- plays the sound at every placed TV near the player, each time the picture reaches `frame`

It follows the clock the pictures use (engine.get_animation_time), so a click on frame 3 happens when frame 3 is
drawn. A sound can't start in the middle: one that is as long as the whole animation starts with the next cycle.
Runs on any player's game (it uses render_hud, which also runs after joining a server).
```

Source: `lualib/animsync.lua`.


## `basic_mapgen`

*basic_mapgen.lua - the built-in "simple" terrain generator and its modding API.*

```text

WHAT IT IS FOR
  A game does not have to write a terrain generator. If it registers biomes (engine.register_biome) and has no
  generate_chunk function of its own, this file generates hills, oceans, a climate map and biome surfaces for it.
  A game that DOES define generate_chunk (like Craft & Ruin) keeps full control; this file stays out of the way.
  The world's chosen style ("v6", "v7", "superflat", set on the New World screen) can force this generator.

WHAT IT ADDS TO `engine` (all of it is called from a game's or mod's init.lua):
  engine.set_mapgen_style("v6" | "v7" | "superflat")  -- the game's preferred look; returns true, or false + why.
       A style the player saved with the world wins over the game's choice. "normal" means "no override".
  engine.set_superflat_layers({ {node="grass_block", depth=1}, {node="dirt", depth=2}, ... })  -- bottom to top, 1-16 layers
  engine.register_biome{ name=, node_top=, node_filler=, node_stone=, node_water=, depth_top=, depth_filler=,
                         heat_point=0..100, humidity_point=0..100, y_min=, y_max=, parameters={axis=range},
                         tags={...}, trees={...}, tree_chance=0.01 }
       The biome whose heat/humidity point is nearest to the spot's climate wins (see choose_biome).
       Registering the same name again replaces the biome. Returns true, or false + the reason.

HOW A COLUMN IS DECIDED (read in this order below)
  hash / value_noise  -> smooth pseudo-random numbers from the world seed (same seed, same world)
  surface_height(x,z) -> how high the ground is
  climate(x,z)        -> heat and humidity, 0..100
  choose_biome(x,z)   -> which registered biome fits that climate and height
  build_biome_generator -> fills a chunk: stone, filler, top block, water below sea level, trees

Everything is deterministic: never use math.random here, or a chunk would differ each time it is generated.
```

Source: `lualib/basic_mapgen.lua`.


## `biomes`

*biomes.lua - what biomes exist, where they like to be, and what they are called.*

```text

A game's terrain code decides which biome a place gets. This registry is the shared, DATA side of it, so other mods
(structures, mob spawns, plants, weather) can ask "what is this biome like?" without knowing the game's mapgen:

  biomes.register("mymod:cherry_grove", {
      title = "Cherry Grove",
      temperature = { 0.0, 0.5 },          -- climate, each -1..1 : a number (a point) or { min, max } (a range)
      humidity = { 0.1, 0.6 },
      continentalness = { 0.1, 1 },        -- sea (-1) .. inland (1)       (optional)
      erosion = { -1, 0.3 },               -- flat (-1) .. rugged (1)      (optional)
      y = { 55, 140 },                     -- heights it can occur at      (optional)
      tags = { "forest", "overworld" },    -- anything you like; "#forest" is how rules ask for it
      weight = 1,                          -- picks between biomes that fit equally well
      surface = { top = "grass", filler = "dirt", stone = "stone", depth = 3 },   -- optional: used by the simple mapgen
  })

  biomes.get(id)  biomes.list()  biomes.list({ tag = "forest" })  biomes.has_tag(id, "forest")  biomes.tags(id)
  biomes.matches(id, "plains") / biomes.matches(id, "#forest") / biomes.matches(id, { "plains", "#snowy" })
  biomes.pick({ temperature = 0.2, humidity = 0.4, continentalness = 0.5 }, { tag = "overworld" }) -> "mymod:cherry_grove"

Ids: a mod's own biomes are namespaced (`mymod:cherry_grove`). A game that already names biomes plainly ("plains",
"desert") may declare them under those names with biomes.declare (same fields) - no namespace needed.

A biome registered with a `surface` is also given to the engine's simple mapgen (engine.register_biome), with
heat_point / humidity_point worked out from its climate. Games with their own generate_chunk ignore that.
```

Source: `lualib/biomes.lua`.


## `breeding`

*breeding.lua - feed two animals and a baby appears; babies grow up.*

```text

  entities.register("mymod:cow", breeding.apply({
      hitbox = { 0.9, 1.4 }, model = "cow.geo.json", on_step = function(self, dt) ... end,   -- your mob, as always
  }, {
      food = { "wheat" },            -- items that put it "in love" (names or "#tag")
      baby = "mymod:cow",            -- what is born (default: the same kind, small)
      baby_scale = 0.5,              -- how small a baby looks
      love_time = 30,                -- seconds in love
      cooldown = 300,                -- seconds before it can breed again
      grow_time = 1200,              -- seconds until a baby is an adult
      on_baby = function(baby, parent_a, parent_b) end,
      on_love = function(self, player) end,       -- hearts, a sound...
  }))

It adds on_right_click and on_step to the mob (yours still run first). Use it from the game:
  breeding.consume = function(player, item) ... remove one `item` from that player's hand ... return true end
Without that, feeding does not use the item up (the game that owns inventories sets it).
State is in self.data (saved): data.love, data.cooldown, data.baby / data.age.
It needs entity_ext (the base mod loads it).
```

Source: `lualib/breeding.lua`.


## `chisel`

*chisel.lua - sub-block shapes: every block can be cut into an 8 x 8 x 8 grid of small cubes ("bits"), each one empty or made of*

```text
some material (another block). The base of mods like Chisel & Bits: a chisel removes bits, a "bit" item puts one back.

The engine draws, collides with and aims at the shape by itself (a block registered with pattern = "chisel"); this library is the
easy way to read and change it. It runs where the world runs (singleplayer, a host, a dedicated server): players' games get the
shape with the chunk, like a sign's text.

  local chisel = require("chisel")

  chisel.block                 the block name chiseled blocks have (default "chiseled", registered here; a game can change it BEFORE
                                this library registers it, see chisel.register_block)
  chisel.N = 8                 bits along each edge

  chisel.is_chiseled(x, y, z)                      -> bool
  chisel.can_chisel(name)                          -> bool   a plain full block (not a plant, fluid, door, sign...). chisel.disallow(name) /
                                                               chisel.allow(name) change the answer for one block.
  chisel.convert(x, y, z)                          -> bool   turn the full block there into a chiseled one (all bits its own material)

  chisel.get(x, y, z)                              -> shape or nil   the shape of a chiseled block
  chisel.shape_full(material)                      -> shape  a new shape: all bits that material
  chisel.shape_empty()                             -> shape
  chisel.set(x, y, z, shape [, opts])              -> bool   write a shape. Empty -> air; one material filling the whole cell -> that plain
                                                               block again; else a chiseled block. opts.keep = true: keep an empty one.

  shape:get(bx, by, bz)  -> material name or nil      bits are 0..7 on each axis (x east, y up, z south)
  shape:put(bx, by, bz, material | nil)               nil removes the bit. Out of range does nothing.
  shape:count() -> bits   shape:is_empty()   shape:is_full()   shape:materials() -> { name = bits }   shape:copy()
  shape:fill(x1, y1, z1, x2, y2, z2 [, material])    a box of bits (inclusive); no material = remove them

  chisel.remove_bit(x, y, z, bx, by, bz)           -> material name or nil   take one bit out (converts a plain block first)
  chisel.add_bit(x, y, z, bx, by, bz, material)    -> bool   put one bit in (the block must be chiseled, air, or the same material)
  chisel.bit_at(hit [, mode])                      -> x, y, z, bx, by, bz   the bit the player points at. `hit` is what
                                                               engine.get_pointed_block() / engine.raycast() gave (it has hx, hy, hz and nx, ny, nz).
                                                               mode "remove" (default): the bit that was hit. mode "add": the empty spot in front of it
                                                               (may be in the next block).
  chisel.cut(x, y, z, bx, by, bz [, size])         -> { material = bits }  remove a size x size x size brush (default 1) starting at that bit
  chisel.place(x, y, z, bx, by, bz, material [, size])  -> bits placed   the same, adding

Events (events.on): "chisel:changed" { x, y, z, bits }  after a change made through this library.
Limits: at most 12 different materials in one block (the shape is stored with the chunk: see api/ChiselShape.h).
```

Source: `lualib/chisel.lua`.


## `clock`

*clock.lua - the engine's own clock for mods: one place to ask "what time is it?", to time your own work,*

```text
and to run something later or on repeat. Every mod can use it (the base mod makes it the global `clock`).

Two kinds of time, and you choose:
  REAL time   seconds that pass on the wall, whatever the game does. Use it to measure speed (profiling, timeouts).
  GAME time   game ticks (20 a second). It follows the world: it stops when the tick clock is frozen
              (engine.tick_control{frozen=true}), runs faster or slower with the tick rate, and is what
              block updates and redstone-like machines use. Use it for gameplay (cooldowns, delays, cooking).

  clock.now()                 real seconds since the engine started (monotonic; says nothing about the date)
  clock.ms()                  the same in milliseconds
  clock.ticks()               game ticks so far (a whole number)         clock.tick_rate()   ticks per second (20)
  clock.game_seconds()        game ticks / 20
  clock.day() / clock.time_of_day() / clock.clock_text()   the sky's day number, 0..1 time of day, "07:30"
  clock.time(fn, ...)         run fn, return milliseconds, then fn's results
  local w = clock.stopwatch() w:elapsed() (seconds)  w:ms()  w:lap() (seconds since the last lap)  w:reset()
  clock.after(seconds, fn [, { real = true }])    run fn once later   -> handle
  clock.every(seconds, fn [, { real = true, first = seconds }])      -> handle   (fn returns false to stop)
  clock.after_ticks(n, fn)    clock.every_ticks(n, fn)   the same, counted in game ticks
  handle:cancel()   handle.active   handle:remaining()   (seconds)
  local cd = clock.cooldown(seconds [, { real = true }])  cd:ready()  cd:use() (true if it was ready)  cd:left()

Timers need the "update" event of the events library (every tick). A callback that errors is reported and
a repeating timer carries on. Timers are not saved: after a restart, start them again (mods usually do it on load).
```

Source: `lualib/clock.lua`.


## `containers`

*containers.lua - blocks that hold things: chests, furnaces, shelves, a mod's own storage.*

```text

  local containers = require("containers")
  containers.register("chest", { description = "Chest", texture = { top = "chest_top.png", sides = "chest_side.png" },
                                 lists = { main = 27 } })       -- a block with 27 slots in a list called "main"
  containers.install()                                          -- once: breaking drops the contents, placing sets it up

  local c = containers.at(x, y, z)          -- a handle on any block's data (the block need not be registered here)
  c:add("main", "cobble", 70)               -> how many did not fit (70 - 64 fit in one stack...)
  c:take("main", "cobble", 10)              -> how many were taken
  c:stack("main", 1)                        -> item, count, meta   (nil when the slot is empty)
  c:set_stack("main", 1, "iron", 3)         c:set_stack("main", 1)  empties it
  c:contents("main")                        -> { { item, count, meta, slot }, ... }
  c:count("main", "cobble")  c:is_empty("main")  c:size("main")  c:resize("main", 9)  c:clear()
  c:get("owner") / c:set("owner", "Gerold") / c:number("fuel", 0)    -- text values (numbers and booleans are saved as text)
  c:drop_all()                              -- everything on the ground (what breaking a chest does)

Data lives where the world is decided: singleplayer, a hosted game, the dedicated server (engine.get_block_data /
set_block_data). On a joined game the functions do nothing and return nil / false. The data is saved with the chunk and goes
when the block is replaced - set_block of another block. To swap a block for a variant AND keep the data (a lit furnace), use
containers.swap(x, y, z, "other_block").

Screens: the containers mod draws them (screen.lua). When a player right-clicks a container block it calls  containers.on_open(fn)  listeners:
  fn(x, y, z, block_name, player)   -> return true to say "I opened a screen"
so a UI mod can draw the slots. containers.default_open writes the contents in chat when nothing else answers.
```

Source: `lualib/containers.lua`.


## `crafts`

*crafts.lua: one list of every recipe in the game, whichever mod owns it.*

```text

  local crafts = require("crafts")
  crafts.list()                  -> every recipe:  { type, title, w, h, cells, output = { item, count }, note, stations }
  crafts.list("smelting")        -> only one kind ("crafting", "smelting", or a kind a mod made up)
  crafts.for_output("bread")     -> the recipes that make an item
  crafts.uses_of("wheat")        -> the recipes an item goes into
  crafts.add({ type = "brewing", title = "Brewing", cells = { "water_bottle", "nether_wart" }, w = 2, h = 1,
               output = { item = "potion", count = 1 }, note = "20 s" })
  crafts.add_source("mymod", function(emit) emit{ ... } end)    -- a mod that keeps its own recipe table
  crafts.remove_source("mymod");   crafts.refresh();   crafts.on_change(function() end)

A recipe's cells are the grid row by row (w * h names, nil or "" = empty). Nothing here crafts anything: it is the
read-only list that screens like JEI draw from. It reads the base recipes module (lualib/recipes.lua), which holds every
recipe: crafting grids, furnaces and any kind a mod made up.
```

Source: `lualib/crafts.lua`.


## `effects`

*effects.lua - status effects (speed, regeneration, poison, your own) for players.*

```text

An effect is a plain table. You register it once, then apply it to a player for some seconds:

  effects.register("mymod:glow", {
      title = "Glowing", color = { 1, 1, 0.4 }, icon = "glow.png",
      harmful = false,                          -- shown in red / cleared by "milk" style items
      stack = "stronger",                       -- what happens when it is applied again: see below
      modifiers = { speed = 0.2, jump = 0.1 },  -- per level: +20% walking speed, +10% jump height (see "Numbers")
      tick_every = 1,                           -- seconds between on_tick calls (omit for none)
      particle = "mymod:sparkle",               -- a registered particle type (particles.register) shown round the player while it lasts
      particle_every = 0.5,                     -- seconds between puffs (default 0.5)
      on_apply  = function(ctx) end,            -- it started (ctx.player, ctx.level, ctx.duration, ctx.data)
      on_tick   = function(ctx) end,            -- every tick_every seconds
      on_expire = function(ctx) end,            -- the time ran out
      on_remove = function(ctx) end,            -- taken away early (effects.remove / clear) - or after on_expire
  })

  effects.apply("Alex", "mymod:glow", { duration = 30, level = 2 })    -- level 1 is the default (shown as "II" for 2)
  effects.remove("Alex", "mymod:glow")        effects.clear("Alex")    effects.clear("Alex", { harmful = true })
  effects.has("Alex", "mymod:glow") -> level or nil     effects.remaining("Alex", "mymod:glow") -> seconds
  effects.get("Alex", id) -> { id, level, remaining, duration, source, data }     effects.list("Alex") -> { get-like tables }

The player is a name; leave it out (nil) in single player to mean "me".

Stacking (`stack` in the definition, or `stack = ...` in the apply call):
  "stronger" (default, like Minecraft) a higher level replaces; the same level keeps the longer time; a lower level is ignored
  "refresh"  the time starts over (the level is the higher one)
  "extend"   the times add up (the level is the higher one)
  "replace"  the new one always wins
  "none"     if it is already on, nothing happens

Numbers other mods can use:
  effects.value(player, "speed") -> 1.0 normally. Multiplies  (1 + modifiers.speed * level)  of every effect that has that key.
  `speed`, `jump` and `gravity` are special: the engine really moves the player that way (engine.set_player_physics),
  in single player, hosting and on a dedicated server alike. Any other key ("dig_speed", "luck", "reach") is yours to read
  with effects.value() - the engine does nothing with it.

Saving: a player's effects are saved with the world when they change and when they leave, and come back when they join.
Showing: effects.show_hud (true by default) puts a small "Effects" list on screen through the hud library when there is one.

Everything here is optional to the rest of the game: nothing needs the survival mod. Health effects (regeneration,
poison) use `effects.heal_fn` / `effects.damage_fn`, which default to the survival mod when it is installed.
```

Source: `lualib/effects.lua`.


## `entity_ext`

*entity_ext.lua - two small upgrades for every entity (mob), loaded by the base mod:*

```text

  self.data      a table that belongs to this one mob and is SAVED with the world (numbers, text, booleans, lists, tables).
                 No on_save / on_spawn needed:   self.data.owner = player;  self.data.tamed = true
  self:set_scale(0.5)        a smaller or bigger model (1 = as registered; the hitbox stays the same)
  self:set_rotation(pitch, roll)    tilt in degrees (an arrow in flight, a dead mob on its side)

Your own on_save / on_spawn keep working exactly as before: whatever on_save returns is still what on_spawn gets back.
(Scale, tilt and data are kept in front of it, in a small wrapper; worlds saved before this still load.)
Plain tables only in self.data: no functions, no entities (store ids).
```

Source: `lualib/entity_ext.lua`.


## `events`

*events.lua - one place to listen to what happens in the game.*

```text

  events.on("block_broken", function(e)
      print(e.player .. " broke " .. e.block .. " at " .. e.x .. "," .. e.y .. "," .. e.z)
  end)

That is all most mods need. Why use it instead of the old global hooks (function on_block_broken(...) end)?
Any number of mods can listen at once and nobody overwrites anybody; the names of the values are in the table (e.player,
e.block), so no counting arguments; and "before" events can say no.
The old global hooks keep working exactly as before: they are called first, then the listeners.

  events.on(name, fn [, options])   -> handle        listen. options: priority, once, always, name
  events.once(name, fn [, options]) -> handle        listen for the first one only
  events.off(handle)                                  stop listening (or events.off(name, fn))
  events.emit(name, fields)         -> e              make your own event happen (see "Your own events")
  events.register(name, { description=, fields={...}, mode= })   describe an event of yours (shows up in events.list)
  events.list([filter]) / events.describe(name) / events.handlers(name)     look at what exists

What a listener receives is ONE table, e:
  e.event        the event's name            e.<field>   the event's values (see events.describe or the guide)
  e:cancel(reason)    say no  (same as `return false` from your function)   - events that ask: before_block_edit, player_chat...
  e:handle()          "I took care of it" (same as `return true`)           - events like right_click_block, chat_command
  e.cancelled, e.handled, e.reason                  what happened so far
Listeners run in order: priority "first" ... "early", "normal" (the default), "late" ... "last"; then the order they were added.
Once somebody cancels or handles an event, the later listeners are skipped, unless they ask for options.always = true.
A listener that errors is reported (with the mod's name) and the rest carry on.
```

Source: `lualib/events.lua`.


## `furnaces`

*furnaces.lua - furnace definitions: what cooks into what, what burns, and furnace blocks that do it.*

```text

  local furnaces = require("furnaces")
  furnaces.register_recipe({ input = "iron_ore", output = "iron_ingot", time = 10 })      -- seconds to cook one
  furnaces.register_recipe({ input = "sand", output = "glass", count = 1, time = 8 })
  furnaces.register_fuel("coal", 80)                                                      -- seconds one item burns
  furnaces.register("furnace", {                                                          -- a furnace block (and "furnace_lit")
      description = "Furnace", texture = { top = "furnace_top.png", sides = "furnace_side.png" },
      lit_texture = { top = "furnace_top.png", sides = "furnace_side_on.png" },
      speed = 1,                -- how fast it cooks (2 = twice as fast)   fuel_efficiency = 1  (2 = fuel lasts twice as long)
      light = 13,               -- light while lit
  })
  furnaces.install()          -- (also containers.install(): once)

A furnace has three one-slot lists - "input", "fuel", "output" - in its block data (containers.lua), and these values:
  burn (seconds of fuel left), burn_total (what the current fuel gave), cook (seconds into the current item).
It works once a second while a player is near, like grass spreading: the world's ABM. furnaces.step(x, y, z, dt) does
one step by hand (tests, a faster furnace, a mod that cooks while nobody is near).

  furnaces.recipe_for(item) -> { output, count, time }      furnaces.fuel_time(item) -> seconds or 0
  furnaces.is_lit(x, y, z)  furnaces.progress(x, y, z) -> 0..1 (the arrow)  furnaces.burn_left(x, y, z) -> 0..1 (the flame)
  furnaces.on_smelt(fn)     fn(x, y, z, input_item, output_item, output_count) after each item is done
  furnaces.insert(x, y, z, list, item, count) -> leftover      furnaces.take_output(x, y, z) -> item, count
```

Source: `lualib/furnaces.lua`.


## `fxnet`

*fxnet.lua - how effects (particles, sounds) travel from a server mod to the players' games.*

```text
Used by particles_ext.lua and sounds.lua; mods rarely call it directly.

  fxnet.authority()                       -> true where the game rules run (a server, hosting, singleplayer)
  fxnet.recipients(to, pos, near, dim)    -> { player names }: to = "*" / a name / a list of names (nil = everyone);
                                             pos + near: only players within `near` blocks; dim: only that dimension
  fxnet.send(channel, names, message)     -> how many were sent to (message: a table of strings, numbers, booleans)
  fxnet.listen(channel, fn)               -> fn(message) runs in a player's game for each message from the server
  fxnet.clean_name(s)                     -> s if it is a safe picture / sound file name, else nil
  fxnet.num(v, lo, hi, default)           -> v as a finite number between lo and hi

Everything sent is data (text, numbers, booleans, tables of them); a server never sends code, and the receiving
game checks every field (numbers are clamped, names must look like file names).
```

Source: `lualib/fxnet.lua`.


## `itemdata`

*itemdata.lua - a name, a description, and your own numbers on one item (not on all items of that kind).*

```text

Every stack of items can carry a little text: its "data". The tools API already keeps wear, enchantments and your own
keys in it (tools.get_data / set_data, enchantments.apply). This library gives that text names:

  local meta = itemdata.new()                                   -- an empty data text
  meta = itemdata.with_name(meta, "Excalibur")                  -- shown instead of the item's own name
  meta = itemdata.with_lore(meta, { "Pulled from a stone.", "Once." })     -- extra grey lines under the name
  meta = itemdata.with(meta, "owner", "Alex")                    -- your own key (letters, digits, _ and .)
  itemdata.get(meta) -> { wear = 0, enchantments = { sharpness = 3 }, name = "Excalibur", lore = {...}, data = { owner = "Alex" } }

Or on a stack in the hotbar (nil = the selected slot):

  itemdata.set_name(slot, "Excalibur")     itemdata.name(slot)
  itemdata.set_lore(slot, { "line 1", "line 2" })     itemdata.lore(slot)
  itemdata.set(slot, "owner", "Alex")      itemdata.value(slot, "owner")

Stacking: two stacks of the same item join only when their data is the same, so a renamed sword never merges
with a plain one and 64 sealed bottles of the same potion still stack:

  itemdata.same(meta_a, meta_b) -> true / false           itemdata.stackable(name_a, meta_a, name_b, meta_b)
  itemdata.set_unstackable("mymod:sword")                  these items never stack with anything but have 1 per slot

Everything is saved with the world, travels when the item is dropped or put in a chest, and works without the survival
mod. If the survival mod IS there, name and lore show in its tooltip (itemdata.install_tooltip does that for you).
```

Source: `lualib/itemdata.lua`.


## `items`

*items.lua - items as data: what an item is, what it does when eaten or worn, and what its tooltip says.*

```text

Before: an item was a block with no shape (engine.register_block), and food, armour and tooltips were three separate calls of the
survival mod (survival.register_food / register_equipment / set_tooltip). Now one table says it all, and it sits in the registry
like everything else (kind "item"), so other mods can change or remove it with registry.override / disable and
registry.explain tells who did what.

  items.register("mymod:apple_pie", {
      description = "Apple Pie",
      texture = "apple_pie.png",                      -- makes the item (no texture: the item already exists, see items.set)
      food = { hunger = 8, saturation = 4.8 },        -- eat it with right click (hunger 2 = one drumstick)
      tooltip = { "Still warm.", { text = "Grandma's recipe", color = { 1, 0.8, 0.3 } } },     -- extra grey lines
      rarity = "uncommon",                            -- common | uncommon | rare | epic (the name's colour)
  })
  items.register("mymod:ruby_helmet", { texture = "ruby_helmet.png", equip = { slot = "head", armor = 3 } })
     equip.slot: head | chest | legs | feet | glove_left | glove_right | backpack | pet, or a list ({ "glove_left", "glove_right" }
     = fits either); equip.armor = armour points (a full bar shows 20)

  items.set("bread", { tooltip = { "Baked fresh." } })        data for an item that already exists (yours or another mod's)
  items.get(id) / items.has(id) / items.list() / items.food(id) / items.equip(id)
  registry.override("item", "mymod:apple_pie", { food = { hunger = 10 } })      another mod changes it;  items.disable(id) takes the data away

Where the data goes: eating and armour need a game that does something with them. In Craft & Ruin the survival mod does (food, armour
slots, tooltips); in a game without it the data just waits in the registry and mods can read it with items.get.
Errors name the mod and the field. Everything here also works on a dedicated server (nothing here draws).
```

Source: `lualib/items.lua`.


## `json`

*json.lua - reads and writes JSON (data only: it never runs anything).*

```text
  local json = require("json")
  local t, err = json.decode(text)     -- a table / string / number / boolean, or nil + why
  local s = json.encode(value [, true]) -- text (true: indented); tables with 1..n keys become lists
  json.null                             -- what a JSON null reads as (nil can't sit in a table)
Limits: 64 levels deep. Numbers are Lua numbers (whole numbers stay integers).
```

Source: `lualib/json.lua`.


## `layers`

*layers.lua - layered blocks (snow, and anything like it) for every mod.*

```text

  local layers = require("layers")
  layers.register("moss_carpet_thick", {
      description = "Thick Moss", texture = "textures/moss.png",
      max = 8,              -- how many layers fit in one block (1..16, default 8)
      soft = true,          -- you sink into the top layer, like Minecraft's snow (default); false = solid shape
      hardness = 0.1, tool = "shovel",
      drops = "moss_clump", -- item dropped PER LAYER (default: the block itself)
      support = "solid",    -- "solid" (default: needs a full block below), "any", or function(x, y, z, below) -> bool
      melt = { light = 12, interval = 8, chance = 4, to = "water" },  -- optional: block light that melts it
  })

Placing a layer on top of the same layer block adds one (the engine does that when you click the top of it),
breaking it gives back every layer. The functions below let a mod do the same by script:
  layers.is_layers(name)        layers.max(name)
  layers.get(x, y, z)           -> name, count          (nil when there are no layers there)
  layers.set(x, y, z, name, n)  n layers (0 = air, more than max = max)
  layers.add(x, y, z, name, n)  adds layers, returns the ones that did not fit; starts a new block from air
  layers.remove(x, y, z, n)     takes layers away (the block goes at 0), returns how many were taken
  layers.on_melt(fn)            fn(x, y, z, name, count_left) after a layer melted

The game mod wires two hooks so breaking returns all the layers (on a server the hook sees the layer count only
from can_edit_block):
  local prev_edit = can_edit_block
  function can_edit_block(...) local ok, why = layers.can_edit_block(...) if ok == false then return false, why end
      if prev_edit then return prev_edit(...) end end
  local prev_broken = on_block_broken
  function on_block_broken(...) layers.on_block_broken(...) if prev_broken then return prev_broken(...) end end
```

Source: `lualib/layers.lua`.


## `loot`

*loot.lua - what blocks, mobs and chests give you, in one place.*

```text

The short ways (these keep working exactly as before - nothing to migrate):

  engine.register_block("ruby_ore", ..., { drops = "ruby" })                                   -- one item
  entities.register("mymod:boar", { drops = { { "pork", 1, 3 }, { "leather", 0, 2 } } })       -- { item, fewest, most }

Little additions, still one line each:

  drops = { { "ruby", 1, 2 }, { "emerald", 1, 1, chance = 0.1 } }          -- a list; each line has its own chance
  drops = { { "ruby", 1, 1, tool = "pickaxe", min_level = 2 } }            -- only for a good enough tool
  drops = { { "ruby", 1, 3, bonus = { enchant = "fortune" } } }            -- more with fortune
  drops = { { "dirt", 1, 1, enchant = "silk_touch", drops_self = true } }  -- see "conditions" below

Changing what somebody else's block or mob drops, from any mod:

  loot.add_entry("block:iron_ore", { item = "mymod:nugget", count = { 1, 3 }, chance = 0.25 })
  loot.add_entry("entity:creatures:pig", { item = "mymod:bacon", chance = 0.5 })
  loot.remove_item("block:gravel", "flint")            -- (also "#tag")
  loot.set("block:stone", "cobble")                    -- replace the whole thing

Targets are "block:<name>", "entity:<name>" or the id of a table of your own ("mymod:chests/dungeon").

Full tables (Minecraft style: pools, weights, rolls) - for chests, fishing, anything:

  loot.register("mymod:chests/dungeon", {
      pools = {
          { rolls = { 2, 4 }, entries = {                       -- roll 2 to 4 times, each time pick ONE entry by weight
              { item = "bread", count = { 1, 3 }, weight = 10 },
              { item = "iron_ingot", count = { 1, 2 }, weight = 5 },
              { item = "diamond", weight = 1 },
              { empty = true, weight = 4 },                      -- nothing
          } },
          { entries = { { item = "torch", count = { 2, 6 } } } }, -- a second pool: always some torches
      },
  })
  local stacks = loot.roll("mymod:chests/dungeon", { luck = 1 })      -- { { item = "bread", count = 2 }, ... }

An entry: item = "name" | "#tag" (one random member) | loot = "other:table" (roll that table too) | empty = true
  count = 3 | { min, max }       weight = 1       chance = 0.5  or  { base = 0.05, per_level = 0.02, enchant = "looting" }
Conditions (all must hold):
  tool = "pickaxe" (tool type) | "iron_pickaxe" (that item) | "#tag"       not_tool = ...        min_level = 2 (tool level)
  enchant = "silk_touch" (or { "a", "b" }: any)   no_enchant = "silk_touch"         killer = "player"
  when = function(ctx) return true end        -- anything else you can think of
Bonus: bonus = { enchant = "fortune", per_level = 1 }   adds 0..level*per_level to the count.
A pool: rolls (number or { min, max }), bonus_rolls (per luck), mode = "pick" (default for full tables) or "each"
  (every entry on its own: the default for the short list form), chance, when, entries.

ctx (what the caller knows): tool, tool_type, tool_level, enchants = { name = level }, luck, killer_is_player, pos,
  random (a function returning 0..1; default math.random). The engine fills it in when a block is dug or a mob dies.

Files: loot.load_file("loot.json") with { "mymod:chests/dungeon": { "pools": [ ... ] }, "block:ruby_ore": [ ["ruby", 1, 2] ] }
Seeing: loot.describe("block:iron_ore") -> { { item, min, max, chance }... }      /explain block:iron_ore
Everything here is a registry kind ("loot"): registry.override / disable / explain work on tables.
```

Source: `lualib/loot.lua`.


## `navigation`

*navigation.lua - moving through air and water: the helpers the creatures mod grew, for every mod.*

```text

Walking mobs use the engine's path-finding (self:go_to). Things that fly (gravity = false) or swim need something simpler:
steer straight at a point, go round what is in the way, and (swimmers) never leave the water. Use them from your own on_step:

  on_step = function(self, dt)
      if nav.arrived(self, dt) then nav.wander_air(self, { range = 8, low = 1, high = 4 }) end   -- a new target now and then
      self:fly_to(self.nav.x, self.nav.y, self.nav.z, 2.2)
  end

Functions (also methods on every mob once this is loaded: self:fly_to(...) = nav.fly_to(self, ...)):
  nav.fly_to(self, x, y, z, speed) -> distance left      turns to face the way it goes; goes up and round a solid block ahead
  nav.swim_to(self, x, y, z, speed) -> distance left, ok  ok = false when the next step would leave the water (it stops there)
  nav.pick_air(self, o) -> x, y, z      a point within o.range (8) horizontally, o.low..o.high (1..4) blocks above the ground there;
                                         o.home = {x, y, z} picks around that instead (a bee's hive)
  nav.pick_water(self, o) -> x, y, z | nil   a point of water within o.range (8) that is at least o.min_depth (1) deep; nil if none found
  nav.wander_air(self, o) / nav.wander_water(self, o)   pick_* and keep it in self.nav = { x, y, z, timer }; true if a target was set
  nav.arrived(self, dt, o) -> true when it is time for a new target: it got there (within o.reach, 0.3), or o.retarget (3) seconds passed
  nav.is_water(x, y, z)   nav.is_solid(x, y, z)   nav.ground_below(x, y, z, max)    (water = o.fluids, default water and flowing_water)

Plain Lua over engine.get_block_name / engine.is_opaque; works on a server and in singleplayer. Tested in tests/navigation_test.lua.
```

Source: `lualib/navigation.lua`.


## `particles_ext`

*particles_ext.lua - named particle types, and particles from the server.*

```text

The engine already draws particles in each player's game (particles.spawn / add_spawner, see the modding guide). This adds:

  particles.register("mymod:sparkle", { texture = "sparkle.png", life = 0.8, size = 0.15, gravity = -1, glow = true, amount = 4 })
  particles.register_json("particles/sparkle.json" [, "mymod:sparkle"])   -- the same table as JSON ("name" inside names it)
  particles.get(id) / has(id) / list() / override(id, changes)              -- a registry like every other (docs: registry.lua)

  particles.emit("mymod:sparkle", { pos = {x, y, z} })                      -- shows them to the players near pos (64 blocks)
  particles.emit(id, { pos = ..., to = "Alex", near = 32, amount = 10, color = "#ff0000", dimension = "overworld" })
  particles.add_emitter(id, { pos = ..., rate = 20, time = 5, near = 48 }) -> an id;   particles.remove_emitter(id)
  particles.spawn("mymod:sparkle", { pos = ... })                           -- in a player's own game: the named type, there only

emit / add_emitter work anywhere: on a server, hosting or in singleplayer they send the particles to the players' games (where
they're drawn); in a client mod they just draw them here. A type is the same fields as particles.spawn takes (pos, velocity,
gravity, drag, life, size, size_end, color, color_end, texture or { frames... }, block, glow, collide, bounce, amount, spread,
velocity_spread; for emitters also rate, time, follow_player). Options you pass override the type's fields.
```

Source: `lualib/particles_ext.lua`.


## `physics`

*physics.lua: free physical bodies for mods (thrown props, rolling barrels, falling debris, bouncing balls...).*

```text

A body is a box with a position, a velocity and some material numbers. The engine moves it through the real
blocks (slabs, stairs, doors and water included - the same collision the mobs and the player use). It is plain
data: draw it with an entity (`entity = id` keeps one in step), particles, or nothing at all (a trigger).

  physics.move(pos, size, delta [, opts])      one-off: move a box through the blocks, no body kept
  physics.body.create{ ... } -> body           a body that moves by itself (see below)
  physics.body.get(id)  .list([filter])  .remove(id)  .count()
  body:set_velocity(x,y,z)  body:add_velocity(x,y,z)  body:set_pos(x,y,z)  body:get_pos()  body:wake()  body:remove()

Definition fields (all optional except pos):
  pos = {x,y,z}  (feet, middle of the box)     size = {w, h} or one number (a cube)       dimension = "overworld"
  velocity = {x,y,z}      gravity = 24 (blocks/s^2; 0 floats; negative rises)      drag = 0.1 (air, per second)
  friction = 8 (on the ground, per second)     bounce = 0 (0 dead .. 1 perfect)      step_height = 0 (ledge it climbs)
  buoyancy = 0 (>0 floats in fluid: 1 = floats up, 0.5 = sinks slowly)     fluid_drag = 3
  lifetime = seconds (removed after; nil = forever)    entity = id (an entity that follows the body)
  data = {}  (yours)
  on_step(body, dt)  on_hit(body, axis, speed)  on_land(body, speed)  on_sleep(body)  on_remove(body, reason)
      axis is "x", "y" or "z"; speed is how fast it was going into the wall (before bouncing).

Bodies hitting bodies (off by default - it costs a little):
  collide = true      this body bumps into other bodies that also have collide = true (same dimension)
  mass = 1            heavier bodies push lighter ones; a 10-mass crate barely notices a 1-mass ball
  on_collide(body, other, speed)   speed = how fast they were closing; either body may be the one that gets it
  Bounciness between two bodies is the average of their two `bounce` values.

Rotation (degrees; yaw 0 faces +x, like entities). The numbers are kept on the body and pushed to its entity:
  yaw, pitch, roll = 0     spin = {pitch, yaw, roll} degrees per second      spin_drag = 1 (spin lost per second)
  align = "velocity"       the body points along where it is going (arrows, darts, bullets)
  rolling = true           on the ground it turns around as it moves (balls, barrels): `radius` = size/2 by default
  body:set_rotation(pitch, yaw, roll)  body:get_rotation()  body:set_spin(pitch, yaw, roll)
  body:set_saved(true|false)   switch saving on or off for a spawned body (an arrow is only worth saving once it sticks)
  body:freeze() / body:unfreeze() / body.frozen   a frozen body is pinned in place (an arrow stuck in a wall): it costs nothing,
      gravity and floors no longer matter, other bodies bounce off it; on_step is not called. It is saved as frozen.

Bodies that are kept in the world save (so they are still there after a restart):
  physics.body.register("mymod:crate", { size = 0.8, mass = 4, collide = true, data = {...}, on_hit = ... })
  local b = physics.body.spawn("mymod:crate", { pos = {x, y, z}, velocity = {...} })     -- saved = true unless you say no
  physics.body.get(id) / list() as before. A registered type's functions are looked up by name when the world
  loads, so the saved copy gets its callbacks back; `data` must be plain (numbers, strings, booleans, lists, tables).
  Saved bodies are written every 10 seconds and when they stop moving, and read when the first update runs.
  Bodies from physics.body.create{...} are NOT saved (a function cannot be written to disk).

Bodies run where the game rules run (a server, hosting, singleplayer); in a joined player's game nothing moves.
A body that rests on the ground stops costing anything (it "sleeps") until something moves it or the floor changes.
Limits: 500 bodies at once (200 of them can collide); a step is at most 0.05 s.
```

Source: `lualib/physics.lua`.


## `players`

*players.lua - player objects: one handle per player, instead of passing names around.*

```text

  local players = require("players")           (the base mod also puts it in the global `players`)
  local p = players.get("Gerold")              -- nil when nobody has that name online
  p.name                                       -- "Gerold"
  p:pos() -> x, y, z      p:position() -> { x=, y=, z= }      p:look() -> { x=, y=, z= } (where the head points)
  p:dimension()   p:mode() ("survival"/"creative"/...)   p:is_operator()   p:is_online()
  p:message("text")       p:kick("why")          p:teleport(x, y, z)
  players.list() -> every online player object          players.names() -> { "Gerold", ... }
  players.each(function(p) ... end)

In events the object is e.who:   events.on("block_broken", function(e) e.who:message("you broke " .. e.block) end)
(e.player stays the plain name, as before). Handles are cheap and always ask the engine, so they never go stale: p:pos() is
where the player is NOW. On a joined game (no server API) get/list return nil/{} - the server is the one that knows its players.

Everything comes from the server API (engine.get_online_players, get_player_info, message_player, kick_player...); a function the
engine lacks returns nil instead of failing.
```

Source: `lualib/players.lua`.


## `projectiles`

*projectiles.lua - arrows, fireballs, snowballs: an entity that flies, hits something, and says so.*

```text

  projectiles.register("mymod:arrow", {
      model = "arrow.geo.json", texture = "arrow.png",       -- anything entities.register takes (looks, hitbox)
      speed = 30,           -- blocks per second when shot
      gravity = 12,         -- blocks/s/s pulling it down (0 = flies straight)
      damage = 4,           -- hurts what it hits (mobs and players); fireballs: 0 and do it yourself
      lifetime = 20,        -- seconds before it disappears
      radius = 0.35,        -- how close to a mob it must get to hit
      on_hit_entity = function(self, target, info) end,   -- target is a mob (self-table); return false to fly on
      on_hit_player = function(self, name, info) end,
      on_hit_block  = function(self, pos, info) end,      -- pos = the block hit; default: it stops and disappears
  })
  local arrow = projectiles.shoot("mymod:arrow", { x, y, z }, { dx, dy, dz }, { owner = "bob", speed = 40, damage = 6 })

`info` has: pos (where it is), owner, damage, speed, block (name, for blocks).
self.owner is the name of whoever shot it (a player's name, or a mob's id as a number); it never hits its owner.
It turns to face where it flies (self:set_yaw / set_rotation), so it needs no animation.
Works wherever mobs run: singleplayer, a hosted game and the dedicated server.
```

Source: `lualib/projectiles.lua`.


## `pvp`

*pvp.lua: the rules for players hitting players, in Lua. The ENGINE only does the hit detection and the checks (they*

```text
are in the same dimension, within reach, not faster than engine.set_pvp{ min_interval }) and then calls your
on_player_hit(attacker, victim, info). What happens next is up to the game; this library is a ready-made answer
(Minecraft-like) that a game can use as it is, or change piece by piece, or replace.

  local pvp = require("pvp")
  pvp.install()                                       -- defines on_player_hit (chained) with the rules below

  pvp.enabled = true                                  -- false: nobody can hurt anybody
  pvp.damage = 1                                      -- a hit with an empty hand or an item with no value of its own
  pvp.set_damage("sword_iron", 6)                     -- damage of a held item (or pvp.set_damage{ sword_iron = 6, ... })
  pvp.knockback = 5                                   -- how hard they are pushed away (0 = not at all)
  pvp.protect_creative = true                         -- hitting a player in creative mode does nothing
  pvp.filter(function(attacker, victim, info) return false end)     -- veto: return false (or false, "why") to cancel
  pvp.modify(function(hit, attacker, victim, info) hit.damage = hit.damage * 2 end)    -- change damage / knockback / reason
  pvp.on_hurt(function(attacker, victim, hit) ... end)             -- after the damage was dealt (kill feed, scores...)
  pvp.hit(attacker, victim, item)                     -- do the whole thing by hand (a mod's own weapon, a ranged hit)

info (what the engine gives on_player_hit): item, distance, dimension, attacker_pos {x,y,z}, victim_pos {x,y,z}.
```

Source: `lualib/pvp.lua`.


## `recipes`

*recipes.lua - every recipe of the game, in one place, independent of any crafting screen.*

```text

This module only KNOWS recipes. A crafting screen (the survival mod's, or one of your own) asks it what a grid makes.
Any mod can add recipes whether or not a survival mod is installed.

Registering - the Luanti way (an id is made for you):

  recipes.register_craft{ output = "planks 4", recipe = { { "log" } } }                       -- shaped (rows of names)
  recipes.register_craft{ output = "stick 4", recipe = { { "planks" }, { "planks" } } }
  recipes.register_craft{ type = "shapeless", output = "dye_red", recipe = { "poppy" } }
  recipes.register_craft{ type = "cooking", output = "iron_ingot", recipe = "iron_ore", cooktime = 10 }   -- furnace
  recipes.register_craft{ type = "fuel", recipe = "coal", burntime = 80 }
  recipes.register_craft{ output = "bucket", recipe = { {"iron", "", "iron"}, {"", "iron", ""} },
                          replacements = { { "bucket_water", "bucket" } } }                     -- what stays behind
  recipes.register_craft{ output = "chest", recipe = ..., station = "workbench" }              -- only at a workbench
  output = "name N" or output = "name", count = N.   Names can be an item, "#tag", or "group:name".

With an id (so it can be found, replaced or removed - the Minecraft way):

  recipes.register("mymod:ruby_pickaxe", {
      type = "shaped",
      pattern = { "rrr", " s ", " s " },  key = { r = "ruby", s = "stick" },                  -- letters stand for items
      output = { item = "ruby_pickaxe", count = 1 },
  })
  recipes.register("mymod:torch", { type = "shapeless", ingredients = { "coal", "stick" }, output = "torch 4" })

Taking recipes away or changing them:

  recipes.remove("mymod:ruby_pickaxe")          -- by id (it stays in explain, marked removed)
  recipes.remove_output("tnt")                  -- every recipe that makes tnt, from anything registered before
  recipes.override("base:bread", { output = "bread 2" })       -- change fields of one recipe
  recipes.get(id)  recipes.list{ type = "shaped", output = "planks" }  recipes.for_output("planks")  recipes.uses_of("log")

For a crafting screen:

  local r = recipes.match{ w = 3, h = 3, cells = { "log", "", "", ... }, station = "workbench" }
  -- r = { id, output = { item, count }, replacements = { [item] = what_it_leaves } }  or nil
  local plan = recipes.craft{ w = 2, h = 2, cells = ..., station = nil }
  -- plan = { recipe, output = { item, count }, take = { cell numbers, one of each }, give = { { item, count } ... } }
  recipes.cooking_for("iron_ore") -> { output = { item, count }, time }      recipes.fuel_time("coal") -> seconds (0 if not fuel)

As data: recipes.load_file("recipes.json") with { "mymod:id": { ...same fields... }, ... }  (or a list of them)

New kinds of recipe (a brewing stand, an anvil): recipes.register_type("brewing", { title = "Brewing" }) and then
recipes.register("mymod:x", { type = "brewing", ... any fields ..., output = "potion" }); your machine finds them with
recipes.list{ type = "brewing" }. Crafting grids, cooking and fuel are built in.
```

Source: `lualib/recipes.lua`.


## `registry`

*registry.lua - one way to register, find and list anything a mod adds.*

```text

  local items = registry.kind("example:item")        -- a registry for one kind of thing (made once, shared by every mod)
  items.register("mymod:ruby", { title = "Ruby" })    -- add: ids are  namespace:name , the namespace is your mod's name
  items.get("mymod:ruby")       -> a COPY of the definition (change things with override, not by editing the copy)
  items.has(id)   items.count()   items.list()   items.list({ owner = "mymod" })   items.list(function(id, def) return ... end)
  items.on_register(function(id, def, info) end)     -- called for every thing registered now and later
  items.owner(id)               -> { owner = "mymod", layer = "mod", source = "mymod/init.lua:12", order = 7 }
  items.alias("mymod:old_name", "mymod:ruby")         -- the old id keeps working

Who is registering is worked out for you: the mod whose file is running. Every entry remembers its mod, its
layer (base, game or mod) and the file:line of the register call, so a mistake or a clash names the culprit.

Rules
  * New kinds are strict: `ruby` is refused, `mymod:ruby` is accepted (the error suggests the fix).
  * Kinds the engine already had (blocks, items, entities) are "legacy": plain names like `log_oak` still work.
  * Registering an id twice is an error naming both mods; pass { override = true } to replace on purpose.
  * A mod's own namespace is its folder name. Registering under someone else's namespace prints a warning once.

The `mods` table answers "what is installed":
  mods.list()  mods.get("farming")  mods.loaded("farming")  mods.version("base")  mods.current()
  mods.check("base >= 1.2")  -> true / false      (the same version tests mod.conf's `depends` understands)

Moments
  registry.on_mods_loaded(fn)   fn() runs once, after EVERY mod has run. Use it to change things registered by mods
                                that load after yours (a global mod loads before the game's mods).
  registry.loading()            true until that moment
  registry.deprecated("old_call", "new_call")   prints "mod X (file:line) uses old_call, use new_call" once per place

The base API's own version is registry.version. mods/base/mod.conf carries the same number.
```

Source: `lualib/registry.lua`.


## `riding`

*riding.lua - sit on a mob and steer it: singleplayer, hosting, and joined players on a dedicated server or LAN host.*

```text

  entities.register("mymod:horse", riding.apply({
      hitbox = { 1.3, 1.9 }, model = "horse.geo.json",
      -- your own on_step, on_right_click, on_death keep working
  }, { seat_height = 1.3, speed = 6.5, sprint_speed = 11, jump = 9, can_ride = function(self, player, held) return held == "" end }))

  Right-click mounts. W/S forward/back, A/D sidestep, the mouse steers, Ctrl gallops, Space jumps, Shift gets off.
  riding.mount(self, player)  riding.dismount(self)  riding.rider(self) -> player name or nil
  Mods can listen: events.on("mymod:mounted", ...) is emitted as events.emit("riding:mount" / "riding:dismount", { mob = self, player = name }).

A saddle (optional): riding.apply(def, { saddle = "mymod:saddle" }) - the mob can only be ridden once saddled.
  Right-click with the saddle item in hand to put it on (one is used up), right-click with an empty hand to get on.
  riding.saddled(self) -> true/false    riding.set_saddle(self, true|false)  (false drops the saddle item if `drop_saddle` isn't false)
  saddle_model / saddle_texture (optional): the look the mob gets while saddled (self:set_model); saddled mobs keep it after a reload.
  events: "riding:saddle" { mob, player, on = true|false }

While you ride, your own movement is switched off (engine.set_player_physics with speed, jump and gravity 0), your keys still reach
the engine / server (engine.player_input) and steer the mob, and the mob puts you at its seat every step (engine.teleport_player).
A mob with the saddle rule: can_ride(self, player, held) -> true/false (default: empty hand).
```

Source: `lualib/riding.lua`.


## `setblock`

*setblock.lua - a flag on engine.set_block and engine.set_block_meta: change a block WITHOUT telling the neighbours.*

```text

  engine.set_block(x, y, z, "stone", { update = false })              nobody is notified (no on_neighbor_change / events)
  engine.set_block_meta(x, y, z, "lever", 1, { update = false })
  engine.set_block(x, y, z, "stone", { update = true })               the default: same as leaving the flag out

It is the one-call form of engine.without_updates(function() ... end), which stays the way to do many edits at once:
  engine.without_updates(function() for x = 1, 100 do engine.set_block(x, 5, 5, "stone") end end)
The flag only silences the block update queue (neighbour callbacks, on_state_change, the block_changed event); the world still
lights, meshes and saves the change. Where the engine has no update queue (the world generators' own Lua states) the flag is ignored.
```

Source: `lualib/setblock.lua`.


## `sounds`

*sounds.lua - named sound events: one name, several recordings, a little variety, played for the players who should hear it.*

```text

The engine already plays sound files (sound.play, per-block dig/step sounds). This adds names for them:

  sounds.register("mymod:coin", {
      files = { "coin1", "coin2", "coin3" },     -- one is picked each time (or  file = "coin" )
      gain = 1, pitch = { 0.95, 1.05 },          -- a number, or { min, max } picked each time
      group = "effects",                         -- master / music / effects / ambient / ui (the player's volume sliders)
      max_distance = 24,                         -- how far it carries
      subtitle = "Coin chimes",                  -- shown to players who turn subtitles on
  })
  sounds.register_json("sounds/coin.json" [, "mymod:coin"])     -- the same table as JSON ("name" inside names it)
  sounds.get / has / list / override                              -- a registry like every other

  sounds.play("mymod:coin", { pos = { x, y, z } })               -- the players within hearing distance hear it
  sounds.play(id, { pos = ..., to = "Alex", gain = 0.5, pitch = 1.2, near = 40, dimension = "overworld" })
  sounds.play(id)                                                 -- no pos: heard everywhere by `to` (default everyone)

Works anywhere: on a server, hosting or in singleplayer it sends the sound to the players' games (each one plays it with the
volume settings they chose); in a client mod it just plays it here. Replace a game's sounds by overriding the event:
  sounds.override("mymod:coin", { files = { "my_own_coin" } })
Subtitles: sounds.subtitles = true in a player's game (or sounds.set_subtitles(true)) lists what they're hearing, like captions.
sounds.on_played(function(id, info) end) runs in a player's game for each sound that plays there (info: file, pos, subtitle).
```

Source: `lualib/sounds.lua`.


## `structures`

*structures.lua - buildings, ruins and villages: drawn as text or JSON, placed by hand or by the world generator.*

```text

A STRUCTURE is a template (the blocks) plus rules (where it may appear):

  structures.register("mymod:hut", {
      template = {
          palette = { ["#"] = "planks", ["."] = "air", ["g"] = "glass", ["D"] = { "door_s", "door_w", "door_n", "door_e" } },
          layers = {                      -- from the floor up; each layer is rows (north to south) of characters (west to east)
              { "#####", "#####", "#####" },                    -- layer 1: the floor
              { "#####", "#...D", "#####" },                    -- layer 2: walls
              { "#ggg#", "#...#", "#ggg#" },
              { "#####", "#####", "#####" },                    -- roof
          },
      },
      -- or:  file = "structures/hut.json"   (the same table as JSON, path inside your mod)
      generate = {                        -- leave this out for a structure you only place by hand
          biomes = { "plains", "#forest" },  -- names or #tags (see biomes.lua); nil = anywhere
          spacing = 96,                   -- one chance in every 96 x 96 block square...
          separation = 24,                -- ...never nearer than 24 blocks to the next square's
          chance = 0.5,                   -- ...and only half the squares get one
          rotate = true,                  -- random turn (4 ways);  mirror = true also flips left-right
          max_slope = 3,                  -- how uneven the ground may be under it (blocks)
          foundation = "cobble",          -- what fills the gap under it on a slope
          ground = "surface",             -- "surface" (default), or "underground" with y = { 10, 40 }
      },
  })

Characters: a palette entry is a block name, "air" (clears), a list of FOUR names (one per turn: north/east/south/west
facing blocks, so doors and stairs follow the building), or "@kind" (a spawn marker, see "Spawns"). A character that is not
in the palette (use a space) leaves whatever was there.  The template faces +z (south) with its front, turn 0.

By hand, in a running world:

  structures.place("mymod:hut", x, y, z, { rotation = 1, mirror = false })    -- (x, y, z) = the corner, y = the floor layer
  structures.size("mymod:hut") -> w, h, d          structures.blocks("mymod:hut") -> list of { x, y, z, name }

Villages (many buildings round a centre, paths between them):

  structures.register_village("mymod:village", {
      center = "mymod:well",                                 -- a structure id
      buildings = { { "mymod:house", 6 }, { "mymod:farm", 3 }, { "mymod:hut", 2 } },     -- { id, weight }
      count = { 5, 10 },  radius = 36,  path = "gravel",
      generate = { biomes = { "plains", "savanna", "desert" }, spacing = 320, separation = 160, chance = 0.6 },
      styles = { { biomes = { "desert" }, swap = { planks = "sandstone", log_oak = "sandstone" } } },   -- other looks, by biome
  })

In the world generator (once, at the end of your generate_chunk):

  structures.generate(chunk, chunk_x, chunk_z, { seed = world_seed, height = get_surface_height, biome = get_biome })

A chunk builds the parts of every nearby structure that fall inside it, from the same dice, so a house on a chunk border is
whole and nothing is cut off. The same structure always appears in the same place for a seed.

Finding them:  structures.find("mymod:village", x, z [, radius]) -> { x, z, rotation } or nil     (what /locate uses)

Chests: "@loot:chest/village" in the palette puts a container block there (structures.loot_container, default "chest") and fills it from
the loot table "chest/village" (loot.lua) the first time the area is loaded near a player - so every chest differs.

Spawns: a "@kind" in a template places a marker block; the first time the area is loaded near a player the marker turns
into air and structures.on_marker(kind, function(x, y, z) ... end) runs (spawn villagers, fill a chest...).
```

Source: `lualib/structures.lua`.


## `tags`

*tags.lua - named sets of things: "every log", "every pickaxe", "every flower".*

```text

Written to feel like Luanti's groups, because it is built on them:

  groups = { wood = 1 }                       -- on a block, as always: the block is now in #wood
  tags = { "logs", "flammable_things" }       -- the same, spelled as a list (blocks and mobs)
  "group:wood"  and  "#wood"                  -- mean the same thing wherever a name is asked for

The calls (short on purpose):
  tags.add("gems", "ruby", "sapphire")        -- put things in a tag (made if new). Also tags.add("gems", { "ruby", "sapphire" })
  tags.remove("gems", "sapphire")
  tags.has("gems", "ruby")  -> true           -- also tags.has("#gems", "ruby"), tags.has("group:gems", "ruby")
  tags.list("gems")         -> { "ruby" }     -- everything in it, sorted
  tags.of("ruby")           -> { "gems" }     -- every tag a thing is in
  tags.matches("ruby", "#gems")               -- a recipe-style test: "#name", "group:name" or a plain item name
  tags.expand("#gems")      -> { "ruby" }
  tags.names()

A tag can hold other tags, patterns and ids that do not exist (yet):
  tags.add("fuel", "#logs", "#planks", "coal", "charcoal_*")        -- "#x" = everything in tag x, "word*" = every id that starts so
Nothing has to be installed or loaded first: a tag is worked out when you ask, so mods can add to each other's tags in any order.

Changing a tag you do not own is the same call - add or remove. Nobody has to replace the whole list:
  tags.add("logs", "mymod:ebony_log")            -- from your mod, any time (also in your init.lua before the game loads)

As data (no code), a file like tags.json next to your init.lua:
  { "gems":  { "values": [ "ruby", "sapphire" ] },
    "fuel":  { "values": [ "#logs", "coal" ], "title": "Fuel", "description": "Burns in a furnace" } }
  tags.load_file("tags.json")

Built in: #tools (every tool), #tool/pickaxe, #tool/axe ... (by tool type).
Who put something in a tag: tags.explain("logs") (data) / tags.explain_text("logs") (lines), or /explain #logs in chat.
```

Source: `lualib/tags.lua`.


## `textedit`

*textedit: a text box's caret, for any screen that draws its own text fields.*

```text

  local te = require("textedit")

Each box has an id (any string). The text itself stays wherever your screen keeps it; this
module keeps where the caret is (and how far long text is scrolled), and does the editing:

  te.focus(id, text [, rel_x, scale, mask])   the box was clicked: caret at the click (rel_x =
                                              pixels from where the text starts), or at the end
  text, used = te.key(id, text, key, action, mods [, opts])
       Left / Right, Home / End, Backspace / Delete; with Ctrl: by whole words. `mods` is the
       number key hooks get (or true/false for Ctrl). used = false: not an editing key.
  text = te.insert(id, text, str [, max_chars])  typed characters, at the caret
  shown, caret_x = te.view(id, text, width_px, scale [, mask])
       the part of the text to draw in a box `width_px` wide (long text scrolls so the caret
       stays in view), and the caret's x from where `shown` starts. mask = "*" for passwords.
  te.draw_caret(id, x, y, h [, r, g, b, a])    the blinking caret (after the screen's text)
  te.reset(id)                                 forget the box (caret back to the end)

Works in characters, not bytes, so accented letters and other UTF-8 text edit correctly.
```

Source: `lualib/textedit.lua`.


## `ui_kit`

*ui_kit: screens, windows and drag & drop for BlockSmith mods.*

```text

  local kit = require("ui_kit")
  local board = kit.form{
      id = "mymod:board", width = 12, height = 7, title = "Notice board",
      draw = function(f, state)
          f:label(0, 0, "No digging under the church.")
          state.name = f:field("name", 0, 1.5, 7, 1, state.name, { placeholder = "Your name" })
          if f:button("sign", 8, 1.5, 3.5, 1, "Sign") then f:close() end
      end,
  }
  board:open({})

Each frame, while a form is open, its draw(f, state) runs and describes the whole screen;
widgets draw themselves and return what the player did. Positions and sizes are "units": the
kit picks a unit size in pixels that fits the window. (0, 0) is the top-left under the title.

Beyond forms (see docs/MODDING.md, section 14.5):
  f:window(...)                  movable, resizable, stacking windows (a desktop / an "OS")
  f:draggable / f:drop_target    drag & drop anything (f:item does it for inventories)
  f:scroll_area(...)             a scrolling region with anything inside
  f:icon, f:popup                desktop icons (double-click) and menus
  kit.embed{...}                 all of the above inside ANY screen: the HUD, the creative
                                 inventory, a menu - not only the mod-screen slot
```

Source: `lualib/ui_kit.lua`.
