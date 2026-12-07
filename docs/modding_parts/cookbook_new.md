## C29. React to the game without chaining hooks

You want: when a player breaks a diamond ore, tell everyone, and make a creeper-free zone around the spawn.

```lua
-- mods/proud/init.lua
-- 1. A "notify" event: something happened, nothing to answer.
events.on("block_broken", function(e)
    if e.block == "ore_diamond" then
        engine.send_chat(e.player .. " found diamonds!")      -- a message to everyone
    end
end)

-- 2. A "veto" event: say no. Nobody may change blocks within 8 blocks of the spawn (0, y, 0).
events.on("before_block_edit", function(e)
    if math.abs(e.x) < 8 and math.abs(e.z) < 8 then
        e:cancel("This is the spawn: no building here.")      -- or: return false
    end
end)

-- 3. Run first, so you see the event before other mods change it:
events.on("player_chat", function(e)
    e.text = e.text:gsub("darn", "****")
end, { priority = "early" })
```

What to know:

- You never write `local old = on_block_broken` or call it. Any number of mods listen at once.
- The listener gets **one table**, `e`, with the values by name (`e.x`, `e.player`...). `events.describe("block_broken")`
  lists them; `events.list()` lists every event.
- Return values: in a *veto* event `return false` (or `e:cancel(reason)`) says no. In a *handled* event `return true`
  (or `e:handle()`) says "I took care of it" and later listeners are skipped. Returning nothing, or `false` in a handled
  event, means "not mine". Pass `{ always = true }` to run even after somebody handled it.
- An error in your listener is reported with your mod's name and the others carry on.
- Make your own events: `events.register("mymod:ruby_found", { description = "...", fields = { "player", "x", "y", "z" } })`
  then `events.emit("mymod:ruby_found", { player = name, x = 1, y = 2, z = 3 })`. Others listen with `events.on`.

More in chapter N3.

## C30. Change another mod's recipes and drops

You want: no TNT, stone hoes that cost iron, saplings dropping from every kind of leaf more often, and two wool from shearing.
You do not want to edit anybody's files, and you want it to work on a server.

```lua
-- mods/hardcore/init.lua   (mod.conf: depends = base)

-- Recipes are found by id (list them: for _, r in ipairs(recipes.list()) do print(r.id) end)
recipes.remove_output("tnt")                                       -- no TNT, however it was added
recipes.override("farming:stone_hoe", {                            -- Craft & Ruin's recipe, made harder
    pattern = { "ss", " i", " s" }, key = { s = "stone", i = "iron_ingot" },
})
recipes.register("hardcore:iron_hoe", {                            -- and a new one
    type = "shaped", pattern = { "ii", " s", " s" }, key = { i = "iron_ingot", s = "stick" }, output = "iron_hoe",
})

-- Loot is a table per block, mob or event (leaf decay, shearing...)
loot.add_entry("leafdecay:decay/leaves_oak", { item = "sapling_oak", chance = 0.05 })    -- 5% more
loot.set("creatures:shear/white", { { "wool_white", 2, 2 } })                           -- shearing: exactly 2
loot.remove_item("block:gravel", "flint")                                                -- no flint from gravel

-- Tags: one line makes a block count everywhere "any planks" is meant
tags.add("planks", "hardcore:cedar_planks")
```

What to know:

- `override` takes the fields the way you would write a recipe or loot line. Anything you do not mention stays as it was.
- A wrong id is not an error (the thing may arrive later). Check with `/explain farming:stone_hoe` in chat.
- `remove_output` only removes recipes registered *before* it; recipes your own mod adds afterwards stay.
- All of this works from a mod that loads *before* the game's mods too.

Details: N5 (recipes), N6 (loot), N4 (tags), N2 (overrides).

## C31. A recipe pack in JSON, no Lua logic at all

You want: a pack that adds recipes and tags without any code beyond three lines. People who do not write Lua can then edit it.

```
mods/ruby_pack/
  mod.conf          title = Ruby pack / depends = base
  init.lua          the three lines below
  recipes.json
  tags.json
```

`init.lua`:
```lua
recipes.load_file("recipes.json")
tags.load_file("tags.json")
```

`recipes.json` (the same fields as in Lua; the key is the recipe's id):
```json
{
  "ruby_pack:pickaxe": { "type": "shaped", "pattern": ["rrr", " s ", " s "], "key": { "r": "ruby", "s": "stick" }, "output": "ruby_pickaxe" },
  "ruby_pack:block":   { "type": "shaped", "pattern": ["rrr", "rrr", "rrr"], "key": { "r": "ruby" }, "output": "ruby_block" },
  "ruby_pack:smelt":   { "type": "cooking", "input": "ruby_ore", "output": "ruby", "cooktime": 12 },
  "ruby_pack:fuel":    { "type": "fuel", "input": "#gems_burnable", "burntime": 40 }
}
```

`tags.json`:
```json
{ "gems": { "values": ["ruby", "sapphire"], "title": "Gems" },
  "gems_burnable": { "values": ["#gems"] } }
```

What to know:

- A typo in an item name is reported after loading, with the recipe id, the mod and a guess: `recipe 'ruby_pack:block' (mod ruby_pack) uses 'rubi', which no mod registered - did you mean ruby?`
- The same recipes can be changed later by anybody: `recipes.remove("ruby_pack:block")`.
- Loot tables work the same way: `loot.load_file("loot.json")`.

Details: N5 (recipes), N4 (tags), N6 (loot).


## C32. A block that flickers and smokes for every player

Goal: a candle block with a flame and a thread of smoke that players who **joined a server** see too (`particles.register_ambient` only works in the game of the player who runs your mod).

`init.lua`:
```lua
engine.register_block("candle", 0.95, 0.9, 0.7, nil, nil, { light = 12 })

particles.register("candles:flame", { texture = "particle_flame.png", velocity = { 0, 0.03, 0 },
                                     life = 0.6, size = 0.08, size_end = 0.02, glow = true, collide = false })
particles.register("candles:smoke", { texture = "particle_smoke_4.png", velocity = { 0, 0.3, 0 }, gravity = -0.2,
                                     life = 1.5, size = 0.12, size_end = 0.05, color = { 0.5, 0.5, 0.5 }, collide = false })

ambient_fx.register("candles:candle", {
    nodenames = { "candle" },                                   -- or  match = "candle"  for every block with that in its name
    emitters = {
        { type = "candles:flame", offset = { 0.5, 1.0, 0.5 }, rate = 4 },     -- offset from the block's corner
        { type = "candles:smoke", offset = { 0.5, 1.1, 0.5 }, rate = 1 },
    },
})
```

What to know:

- It runs on the server (or the host / singleplayer game): it looks at the blocks around each player once a second and starts an emitter *for that player*. When the block is broken, the player walks off or leaves, the emitter is removed.
- Only a particle type's name and a position travel over the network, never code.
- At most 40 emitters per player (the nearest blocks win); change `ambient_fx.settings`. `needs_air_above = true` limits an effect to blocks with air on top (lava surfaces, furnace tops).
- Silence or change another mod's effect: `ambient_fx.disable("core_blocks:lava")`, `ambient_fx.override(id, { ... })`.
- Sounds work the same way: register a sound event and call `sounds.play(id, { pos = ... })` from your server code.

Example mod: `examples/ambient_candles`. Details: the particles guide (presentation).
