# The clock: time, timers and cooldowns

BlockSmith has its own clock for mods, the global `clock` (`lualib/clock.lua`, loaded by the base mod). The sandbox has no `os`,
so this is how every mod asks the time, measures its own work and runs things later. It builds on one engine call, `engine.clock()`
(monotonic seconds since the engine started; it says nothing about the real date).

## Two kinds of time

| | counts | use it for |
|---|---|---|
| **real** time | wall-clock seconds | speed: profiling, timeouts |
| **game** time | game ticks, 20 a second | gameplay: cooldowns, delays, cooking, machines |

Game time follows the world: it stops when you freeze the tick clock (`engine.tick_control{ frozen = true }`) and speeds up or slows
down with the tick rate. Real time never stops. **`after` / `every` / `cooldown` are game time unless you pass `{ real = true }`.**

## Reading the time

```lua
clock.now()            -- real seconds since the engine started        clock.ms()  -- the same in milliseconds
clock.ticks()          -- game ticks so far                            clock.tick_rate()  -- 20 normally
clock.game_seconds()   -- ticks / 20
clock.day()  clock.time_of_day()  clock.clock_text()    -- the sky: day number, 0..1, "07:30"
```

## Measuring

```lua
local ms, result = clock.time(function() return build_big_thing() end)     -- milliseconds first, then the results
local w = clock.stopwatch()
...
print(w:elapsed(), w:lap(), w:ms())      -- seconds since start, seconds since last lap, milliseconds
w:reset()
```

## Doing something later

```lua
local h = clock.after(5, function() chat.say("five seconds passed") end)    -- once, 5 game seconds from now
h:cancel()                                                                  -- changed my mind
clock.every(10, function() spawn_wave() end)                                -- repeats; return false from it to stop
clock.every(1, tick_fn, { real = true, first = 0 })                         -- real seconds; first run after `first`
clock.after_ticks(1, fn)  clock.every_ticks(20, fn)                         -- counted in ticks
print(h.active, h:remaining())
```

An error in a callback is printed (`[clock] a timer callback failed: ...`) and the other timers carry on; a repeating timer keeps
repeating. A repeat is planned from the previous planned time, so it does not drift. Timers are **not saved**: start them again when
your mod loads. They need the `update` event, so they run at most once per tick (a 0.01 s timer fires once per tick).

## Cooldowns

```lua
local fire = clock.cooldown(3)             -- 3 game seconds
events.on("item_used", function(e) if fire:use() then shoot() else say("ready in " .. fire:left()) end end)
```

`ready()`, `left()` (seconds), `use()` (true if it was ready, and starts the cooldown again).

## Notes

* Needs only `engine.clock`; `tick_info` and the `sky` functions are used when they exist, with safe defaults when they do not.
* Test: `tests/clock_test.lua` (plain Lua with a fake engine); stress: `updates.clock_library` in the stress pack.
