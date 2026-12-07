# The stress pack

`mods/stress_pack` is a modpack (one toggle in the Mods screen) that runs 44 tests against the **running engine**: real chunks,
real ticks, real entities. Unit tests prove a library; this proves they still work together.

## Run it

| command | what |
|---|---|
| `/stress` | run all (about 50 s) |
| `/stress list` | list the tests |
| `/stress <prefix>` | e.g. `/stress physics` |
| `/stress report` | show the last result |

On a server, set world storage `stress:autorun` to `1`: it runs once and prints `[STRESS] RESULT passed=.. failed=.. skipped=..`.
Use a throwaway world: tests build a floor and clear air above it (x 86-110, z 88-111 near spawn).

## Writing a test

```lua
stress.test("mymod.thing", function(t)
    local x, y, z = t.area(10, 4, 10)          -- a cleared box next to the player (or the spawn area)
    engine.set_block(x, y, z, "stone")
    t.wait(0.5)                                 -- seconds of game time; the test is a coroutine
    t.eq(engine.get_block_name(x, y, z), "stone", "it stayed")
    t.note("took " .. math.floor(t.time(function() ... end)) .. " ms")
    t.skip("needs a player")                    -- SKIP, not FAIL
end)
```

`t.check(cond, msg)`, `t.eq(got, want, msg)`, `t.need("global")`, `t.note`, `t.time(fn)` (uses `engine.clock`). A failing check does
not stop the test; an error does.

## Result of the last full run (dedicated server, Linux)

42 passed, 0 failed, 1 skipped (`entities.projectile`: mobs freeze with no player). See `docs/CIRCUITS_FINDINGS.md` for what it found.
The Windows build was not run.
