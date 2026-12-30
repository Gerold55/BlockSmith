# Luanti and BlockSmith side by side

Left: how you write it in the original (Minetest). Right: how you write it here today. Where BlockSmith has no equivalent yet, it says so.
The Luanti-named wrappers (`core.register_*`) are in the optional mod `mods/luanti_compat/luanti.lua`: see `luanti_compat.md` for what works and the audit of what does not.

## A block

```lua
-- Luanti
core.register_node("mymod:ruby_ore", {
    description = "Ruby Ore",
    tiles = {"mymod_ruby_ore.png"},
    groups = {cracky = 2},
    drop = "mymod:ruby",
    on_construct = function(pos) end,
    on_rightclick = function(pos, node, clicker, itemstack, pointed_thing) end,
})
```
```lua
-- BlockSmith
engine.register_block("ruby_ore", 0.8, 0.3, 0.3, "ruby_ore.png", nil, {   -- r, g, b is the fallback colour
    groups = { cracky = 2 },
    drops = "ruby",
    on_construct = function(pos) end,
    on_rightclick = function(pos, node, clicker, itemstack, pointed) end,   -- same callback names and arguments
})
```
Same: callback names and arguments, `groups`. Different: the register call is positional (name, colour, texture, overlay, props);
block names are not namespaced yet (the registry accepts `mymod:ruby_ore`-style ids, see registry guide).

## A recipe

```lua
-- Luanti                                    -- BlockSmith (identical spelling)
core.register_craft({                         recipes.register_craft({
    output = "mymod:pick",                        output = "pick",
    recipe = {                                    recipe = {
        {"mymod:ruby","mymod:ruby"},                  {"ruby","ruby"},
        {"", "default:stick"},                        {"", "stick"},
    },                                            },
})                                            })
```
Also here: shapeless, cooking, fuel, `#tag` and `group:` ingredients, `replacements`, ids, JSON files, `recipes.remove(id)`.

## Changing something another mod made

```lua
-- Luanti
core.override_item("default:stone", { groups = {cracky = 1}, drop = "default:cobble 2" })
```
```lua
-- BlockSmith
registry.override("stone", { groups = { cracky = 1 }, drops = "cobble" })          -- any mod, even one outside the game
registry.wrap("workbench", "on_rightclick", function(original,...) return original(...) end)
registry.explain_text("stone")                                                     -- who changed what (/explain stone)
```
Extra here: override layers (engine < base < game < mods < world), `final = {...}` to protect a field, `disable`.

## Reacting to the world

```lua
-- Luanti
core.register_on_dignode(function(pos, oldnode, digger) core.chat_send_all(digger:get_player_name()) end)
core.register_globalstep(function(dtime) end)
core.register_on_joinplayer(function(player) end)
core.register_on_chat_message(function(name, message) return true end)   -- true = handled
```
```lua
-- BlockSmith
events.on("block_broken", function(e) chat.send(e.player) end)           -- e.pos, e.block, e.player
events.on("update", function(e) local dt = e.dt end)
events.on("player_join", function(e) local who = e.player end)           -- a name, not an object (yet)
events.on("player_chat", function(e) e:cancel() end)                     -- or change e.text
```
Same idea, one table `e` with named fields. Cancelling: `e:cancel()` or `return false`.

## Chat commands

```lua
-- Luanti
core.register_chatcommand("hello", {
    params = "<name>", description = "Greets",
    privs = {shout = true},
    func = function(name, param) return true, "Hello ".. param end,
})
```
```lua
-- BlockSmith
chat.register_command("hello", "/hello <name>", "Greets")
events.on("chat_command", function(e)
    local cmd, arg = e.text:match("^(%S+)%s*(.*)")
    if cmd ~= "hello" then return end
    e.reply("Hello ".. arg)
    e:handle()
end)
```
Different: no privilege system yet (use `e.is_operator`), one event instead of a table per command.

## Timers, ticks, neighbours

```lua
-- Luanti
core.get_node_timer(pos):start(5)            -- on_timer(pos, elapsed) in the node definition
core.after(2, function() end)
-- (no neighbour callback: mods use core.check_for_falling, ABMs, or `on_neighbor...` hacks)
```
```lua
-- BlockSmith
engine.start_block_timer(x, y, z, 5)         -- on_timer(pos, elapsed)   (seconds, not saved)
engine.schedule_tick(x, y, z, 10)            -- on_scheduled_tick(pos)   (game ticks, saved, ordered)
-- in the block: on_neighbor_change(pos, info), on_state_change(pos, info)
```
Luanti has no neighbour-change callback; this is new here.

## ABMs, LBMs

```lua
core.register_abm({ nodenames = {"default:dirt_with_grass"}, interval = 6, chance = 50, action = function(pos, node) end })
```
```lua
engine.register_abm({ nodenames = {"grass"}, interval = 6, chance = 50, action = function(x, y, z, name, meta) end })
engine.register_random_tick({ nodenames = {"wheat"}, action = function(x, y, z, name, meta) end })   -- Minecraft style, also there
```
Same fields; the action gets x, y, z instead of a pos table.

## Drops

```lua
-- Luanti
drop = { max_items = 1, items = { { items = {"default:sapling"}, rarity = 20 }, { items = {"default:leaves"} } } }
```
```lua
-- BlockSmith (the short way and the long way)
drops = "cobble"
drops = { { "stick", 1, 2 }, { "apple", 1, 1, chance = 0.05 } }
loot.add_entry("block:gravel", { item = "flint", chance = 0.1 })                -- from any mod
```

## Mobs

```lua
-- Luanti
core.register_entity("mymod:dog", {
    initial_properties = { visual = "mesh", mesh = "dog.obj", textures = {"dog.png"}, collisionbox = {-0.3,0,-0.3,0.3,0.8,0.3} },
    on_activate = function(self, staticdata) self.owner = staticdata end,
    get_staticdata = function(self) return self.owner end,
    on_step = function(self, dtime) end,
    on_rightclick = function(self, clicker) end,
})
```
```lua
-- BlockSmith
entities.register("mymod:dog", {
    model = "dog.geo.json", texture = "dog.png", hitbox = { 0.6, 0.8 },
    on_spawn = function(self, saved) end,           -- self.data is already restored: no staticdata juggling
    on_step = function(self, dt) end,
    on_right_click = function(self, player, item) self.data.owner = player end,
})
self:set_scale(0.5)                                  -- Luanti: obj:set_properties{visual_size = {x=.5, y=.5}}
```

## Things Luanti has that BlockSmith does not (yet)

Privileges, player objects with `get_inventory()` and `set_properties`, detached inventories, formspecs (we use `ui` / `ui_kit`),
`core.register_on_dieplayer` / `on_respawnplayer` / `on_punchnode` / `on_craft`, mod storage per mod, `core.after`, `core.get_meta(pos)`
(block data is the equivalent), mapgen aliases and decorations (structures are #129).

## Things BlockSmith has that Luanti does not

Override layers and `explain`, tags with JSON files, loot tables, neighbour and observer callbacks, saved scheduled ticks and `/ticks`,
the event bus with cancellable events, saved mob `self.data`, projectile / breeding / riding libraries, a data-first JSON form of recipes, tags, loot and overrides.
