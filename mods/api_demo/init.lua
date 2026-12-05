-- New API demo. Copy what you need.

-- 1) A model written in the code: no model file, no entity. (Bedrock style: bones and cubes, 16 units per block.)
engine.register_block("demo_slab", 0.8, 0.8, 0.8, "stone.png", nil, {
    model = { bones = { { name = "main", cubes = { { origin = {-8, 0, -8}, size = {16, 8, 16}, uv = {0, 0} } } } } },
})

-- ...or Minecraft block-model style (elements, 0..16), named once and used by name
engine.register_model("demo_pillar", {
    textures = { ["0"] = "stone" },
    elements = {
        { from = {6, 0, 6}, to = {10, 16, 10},
          faces = { north = {texture = "#0"}, east = {texture = "#0"}, south = {texture = "#0"},
                    west = {texture = "#0"}, up = {texture = "#0"}, down = {texture = "#0"} } },
    },
})
engine.register_block("demo_pillar", 0.8, 0.8, 0.8, "stone.png", nil, { model = "demo_pillar" })

-- 2) Luanti-style callbacks in the definition
engine.register_block("demo_button", 0.9, 0.2, 0.2, "stone.png", nil, {
    on_construct     = function(pos) print("button built at", pos.x, pos.y, pos.z) end,
    after_place_node = function(pos, placer, itemstack) print(placer .. " placed " .. itemstack.name) end,
    on_rightclick    = function(pos, node, clicker, itemstack, pointed)
        chat.send(clicker .. " pressed the button at " .. pos.x .. "," .. pos.y .. "," .. pos.z, 1, 1, 0.4)
        engine.start_block_timer(pos.x, pos.y, pos.z, 2)       -- on_timer runs in 2 seconds
        return true                                            -- handled: nothing is placed against it
    end,
    on_timer         = function(pos, elapsed) chat.send("the button popped back up", 0.7, 0.7, 0.7) return false end,
    on_punch         = function(pos, node, puncher) end,
    can_dig          = function(pos, player) return true end,   -- false would make it unbreakable
    on_destruct      = function(pos) end,
    after_destruct   = function(pos, oldnode) end,
    on_blast         = function(pos) return false end,         -- true: the explosion does not destroy it
})

-- 3) Weather glass: glass that gets wet in rain and frosted in snow, and one that lets rain through
engine.register_block("demo_glass",         0.8, 0.9, 1.0, "glass.png", nil, { transparent = true })
engine.register_block("demo_glass_wet",     0.6, 0.7, 0.9, "glass.png", nil, { transparent = true })
engine.register_block("demo_glass_frosted", 0.9, 0.95, 1.0, "glass.png", nil, { transparent = true })
engine.register_block("demo_grate",         0.4, 0.4, 0.4, "stone.png", nil, { weather = "pass" })   -- rain falls through it
if weather and weather.register_reaction then
    weather.register_reaction("demo_glass", {
        blocks = { default = "demo_glass", rain = "demo_glass_wet", thunder = "demo_glass_wet",
                   snow = "demo_glass_frosted", blizzard = "demo_glass_frosted" },
        exposed_only = true,
    })
    -- a weather of your own, only where `requires` says so
    weather.register("ashfall", {
        light = 0.75, sky_tint = { 0.4, 0.38, 0.36, 0.5 }, rain = 0.2,
        precipitation = { type = "ash", intensity = 0.6, fall_speed = 2.5, streaks = false, size = 0.05, color = { 0.5, 0.5, 0.5, 0.8 } },
        chance = 0, duration = { 60, 120 },
        on_start = function(previous) print("ash begins to fall") end,
    })
end

-- 4) An API other mods can use
engine.register_api("demo", { greet = function(name) return "hello " .. name end }, "demo mod: demo.greet(name)")
local demo = engine.get_api("demo")
if demo then print("API demo loaded:", demo.greet("you")) end
