# Weather glass: blocks that react to the weather

The weather mod (`games/craft_and_ruin/mods/weather`) can change blocks with the weather: glass that gets wet in the rain and frosted in a blizzard, sand that
darkens, a lamp that turns on in a storm. Every key is optional.

```lua
-- shortcut: glass becomes glass_wet in rain, glass_frosted in snow, and comes back by itself
weather.register_block("glass", { rain = "glass_wet", thunder = "glass_wet", snow = "glass_frosted" },
                       { chance = 0.3, exposed_only = true })

-- the full form
weather.register_reaction("greenhouse", {
    blocks = { default = "glass", rain = "glass_wet",
               snow = function(pos, w) return pos.y > 100 and "glass_frosted" or "glass_wet" end },   -- a function can decide per block
    watch = { "glass_cracked" },          -- more names to look for (needed when a value is a function)
    when = { "rain", "snow" },            -- only while it is one of these (or function(weather_name) -> bool)
    chance = 0.2,                         -- per block per check: it wets by degrees
    exposed_only = "sky",                 -- true/"sky" | "any" | "indoors" | your own id | function(x, y, z)
    use_variants = true,                  -- the weather AT the block (a desert's rain is dust)
    on_change = function(pos, from, to, w) end,
    radius = 24, height = 5, interval = 2,        -- around every player (a dedicated server too)
    areas = { { 0, 60, 0, 40, 80, 40 } },         -- fixed boxes, which also work with nobody near; around = false: ONLY these
})
```

More: `weather.at(x, z)` (the weather shown at a place, with cold and other variants), `weather.is_precipitating(x, y, z)`,
`weather.register_exposure(id, fn)`, `weather.reactions()`, `weather.unregister_reaction(id)`.
Old calls (`register_reaction` with `blocks`, `exposed_only = true`, `radius`, `interval`) work as before. A block with `weather = "pass"` still lets rain fall through.

Verified (Linux dedicated server, no player near the box): `stone` turned to `sand` in rain, back to `stone` when it cleared, and `weather.at` returned the weather.
Not verified: wet-glass textures (none ship), the variant and function forms, a joined client.
