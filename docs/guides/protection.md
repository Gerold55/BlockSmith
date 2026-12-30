# Protection: who may change what, where

`protection` (`lualib/protection.lua`, global, loaded by the base mod) answers the engine's question "may this player change this
block?" (the `before_block_edit` event) and gives every mod one place to ask the same question for its own actions. You can use
**areas** (claimed boxes), **rules** (your own functions) or both.

```lua
local id = protection.add_area({ owner = "Alex", min = { 0, 0, 0 }, max = { 31, 255, 31 }, name = "Alex's house",
                                 members = { "Bea" }, flags = { interact = true } })
protection.check(10, 64, 10, "Cy")        --> false, "This area belongs to Alex.", <the area>
protection.check(10, 64, 10, "Bea")       --> true
protection.check(10, 64, 10, "Cy", "interact")   --> true   (the area's flag opens it to everybody)
```

## Actions
An action is a word. The engine asks about `"edit"` (placing or breaking). Your mod can ask about its own: `"interact"` (chests,
doors), `"pickup"`, `"pvp"`, `"explode"`, `"fire"`, `"mymod:harvest"`. In an area an action is allowed when the area's **flag** for it is
`true`, or the player is the owner or a member. Pass `nil` as the player for things nobody caused (fire, explosions): only a true flag
allows them.

## Rules (your own logic)
```lua
protection.register_rule("mymod:spawn", function(x, y, z, player, action)
    if x*x + z*z < 16*16 then return false, "Spawn is protected." end   -- false: no.  true: yes.  nil: no opinion
end, { priority = -10 })                                                -- lower runs first, default 0
```
Rules run first, in priority order; the first `true`/`false` wins; then the areas. A rule that errors is reported and skipped.
`protection.unregister_rule(name)` removes it. A rule can also **allow** (a VIP rule, a "creative builders" rule) because it runs before
the areas.

## Who skips everything
Operators (turn off with `protection.config.operators_bypass = false`) and players you flag with `protection.set_bypass(name, true)`.

## Claims and limits
`protection.claim(player, min, max [, name])` is `add_area` with the server's rules, `protection.config`:
`max_areas_per_player = 10`, `max_volume = 1000000`, `allow_overlap = false`, `operators_bypass = true`, `message = "This area belongs to %s."`.
It returns the id, or `nil` and a sentence explaining why not. Change the config table to taste; it is yours.

## All calls
`check(x,y,z,player[,action])` `is_protected(...)` (true = refused, the usual way) `add_area(def)` `get_area(id)` `update_area(id, patch)`
`remove_area(id)` `areas_at(x,y,z)` `areas_of(player)` `list()` `add_member` `remove_member` `set_flag(id, flag, true|false|nil)`
`claim` `register_rule` `unregister_rule` `set_bypass` `save()`. Areas returned are copies: change them with the calls above.

## Events and commands
* The event `protection:denied` (`e.player, e.x, e.y, e.z, e.action, e.reason, e.area`) fires when the library refuses an edit.
* `/area list | info <id> | here | claim x1 y1 z1 x2 y2 z2 [name] | trust <id> <name> | untrust <id> <name> | remove <id>`;
  operators also `/area flag <id> <flag> <true|false|clear>` and may manage any area.

## Saving
Areas are saved with the world (`engine.set_storage "protection:areas"`), and the lookup uses a 16x16 column grid, so thousands of
areas stay fast.

## Limits right now
* The engine asks `before_block_edit` on servers and LAN hosts (see events.md); a pure singleplayer game does not ask it, so areas only
  bite there for mods that call `protection.check` themselves.
* The engine's explosions, fire spread, pistons, fluids and mob griefing do not ask yet. Mods can ask `"explode"` / `"fire"` themselves.
* Areas are boxes. No sub-areas inheritance beyond "any area covering the block can refuse", no per-dimension areas.

Test: `tests/protection_test.lua` (plain Lua, the engine faked).
