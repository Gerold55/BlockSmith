# Capabilities: items, energy and fluids

`capabilities` (global, `lualib/capabilities.lua`) is one way for blocks, items and entities to say *"I can hold items / store
energy / contain fluid"*. A generator from one mod can then charge a battery from another, a pipe can empty any tank, and a
wrench can read any machine, without any of them knowing about the others. Everything can be changed **while the game runs**:
nothing is cached, the next call sees the change.

It works where the game rules run (singleplayer, a hosted game, a dedicated server). On a joined client `capabilities.get`
returns nil; ask the server with a mod message (`engine.send_to_server`) like any other rule.

## The three contracts

Quantities are whole numbers. The last argument `simulate = true` asks "what would happen" and changes nothing.

| capability | handler `h` offers |
|---|---|
| `item` | `size()`, `get(slot)` (a copy `{name,count,meta}`), `insert(stack, simulate)` → **how many did not fit**, `extract(slot,count,simulate)` → stack, `extract_item(filter,count,simulate)`, `find(filter)`, `count(name)`, `can_insert(stack)` |
| `energy` | `stored()`, `capacity()`, `receive(n,simulate)` → accepted, `extract(n,simulate)` → taken, `can_receive()`, `can_extract()`, `ratio()` |
| `fluid` | `tanks()`, `tank(i)` → `{fluid,amount,capacity}`, `fill(fluid,amount,simulate)` → accepted, `drain(fluid_or_nil,amount,simulate)` → `{fluid,amount}`, `can_fill(fluid)`, `can_drain()` |

Fluids are in millibuckets: `capabilities.BUCKET` = 1000. `filter` is an item name, a `"#tag"`, or `function(stack)`.

## Saying what a block can do

```lua
-- the easy way: ready-made storage, you only give the numbers
capabilities.provide("mymod:battery", "energy",
    capabilities.store.energy{ capacity = 40000, max_receive = 200, max_extract = 200 })
capabilities.provide("mymod:tank", "fluid", capabilities.store.fluid{ capacity = 8000, accepts = { "water" } })
capabilities.provide("mymod:crate", "item", capabilities.store.items{ size = 18 })

-- the slot form: say where the number lives, the library writes receive/extract/insert/fill/drain for you
capabilities.provide("mymod:furnace", "energy", {
    stored = function(ctx) return engine.get_block_data(ctx.x, ctx.y, ctx.z):number("heat", 0) end,
    set = function(ctx, n) engine.get_block_data(ctx.x, ctx.y, ctx.z):set("heat", n) end,
    capacity = function() return 5000 end,
    can_extract = function() return false end,     -- a consumer
})
```

Each method receives a context `ctx` first (handlers leave it out): `ctx.pos/x/y/z`, `ctx.block`, `ctx.side`; for items
`ctx.stack`, `ctx.get(key)`, `ctx.set(key,value)`; for entities `ctx.id`, `ctx.entity`. An `impl` can be a function
`impl(ctx)` that returns a table or `nil` ("not here"), for behaviour that depends on state.

**Every container registered with `containers.register` is already an `item` inventory** (default provider
`capabilities:containers`, priority -100), so hoppers and pipes work on chests with no extra code.

### Targets

`"mymod:tank"` · `{ blocks = {...} }` · `{ match = "battery" }` (name contains) · `{ tag = "#machines" }` / `{ tag = "group:wood" }` ·
`{ when = function(name, ctx) ... end }` · items `{ item = "mymod:cell" }` (the data lives in the stack's meta) ·
`{ entity = "mymod:robot" }`. Options: `id` (providing again with the same id **replaces** it), `priority` (higher wins, default 0),
`sides = { "up" }` (only those faces; `get(pos, cap, side)` honours them).

## Using it

```lua
local e = capabilities.get(pos, "energy", "up")        -- nil if that block has none (from its top face)
if e then e.receive(50) end
local fl = capabilities.get_stack(stack, "fluid")      -- items: a bucket, a battery pack
capabilities.energy_at(pos) / item_at(pos) / fluid_at(pos)   -- shortcuts
```

Moving things (what cables, pipes and hoppers do):

```lua
capabilities.transfer.energy(from, to, 100)     -- returns how much moved; also .fluid(from,to,n,fluid) and .item(from,to,{count,filter})
capabilities.push(pos, "item", { count = 8, sides = { "down" } })      -- from this block into every neighbour that takes it
local net = capabilities.network.find(cable_pos, function(name) return name == "mymod:cable" end, { cap = "energy" })
capabilities.network.flow("energy", net, { rate = 100 })   -- one step: sources -> sinks, shared fairly, nothing created or lost
```

A machine does nothing by itself: call these from your own tick (`events.on("update", ...)`). See `examples/machines`.

## Changing it on the fly

```lua
capabilities.override("mymod:battery", { impl = { capacity = function() return 100000 end } })   -- patch single methods
capabilities.wrap("mymod:generator", "extract", function(orig, n, sim) return orig(n // 2, sim) end)  -- run around a method
capabilities.wrap_all("energy", "receive", function(orig, n, sim) return orig(n, sim) end)         -- every energy provider
capabilities.disable("mymod:battery"); capabilities.enable("mymod:battery")
capabilities.provide("mymod:battery", "energy", other, { id = "mymod:battery", priority = 10 })    -- replace / out-rank
capabilities.reset("mymod:battery")      -- drop the patches and wraps
capabilities.remove("mymod:battery")
capabilities.on_change(function(kind, id) end)   -- tell your GUI to refresh
capabilities.list("energy")                      -- what is registered
```

Another mod (or a server operator's mod) can therefore rebalance, add losses, or swap out your machines without editing them.

## Your own capability

```lua
capabilities.define("heat", { required = { "temperature" }, complete = function(h) h.add_heat = h.add_heat or function() return 0 end end })
capabilities.provide("mymod:forge", "heat", { temperature = function(ctx) return 300 + ctx.y end })
```

A provider that misses a required method is reported once and skipped.

## World water and lava

The fluids that flow in the world are tanks too: see [world_fluids.md](world_fluids.md) (`require("world_fluids")`).

## Tests and example

`tests/capabilities_test.lua` runs the real library and `containers.lua` on a stub world (energy, items, fluids, sides,
factories, tags, override/wrap/priority/disable/remove, custom capabilities, cable and pipe networks).
`examples/machines` is a generator, battery, cable and tank with a chat command that tweaks them live.
