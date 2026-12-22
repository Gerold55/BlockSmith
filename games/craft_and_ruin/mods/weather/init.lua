-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- Weather: decides the weather and makes it look right. The engine only draws effects
-- (sky.set_precipitation, set_sky_tint, set_light, flash...); everything about WHICH
-- weather, WHEN and HOW it changes is here, so games and mods can change any of it.
--
-- Feels like Minecraft out of the box: long clear spells, rain now and then, sometimes a
-- thunderstorm, snow instead of rain where it's cold. Mods add or change weathers Luanti
-- style:
--
--   weather.register("sandstorm", {
--       light = 0.7,                                   -- sunlight on the world (1 = normal)
--       sky_tint = { 0.8, 0.65, 0.45, 0.6 },           -- r, g, b, how much (0..1)
--       rain = 0.6,                                    -- 0..1 thickens the fog
--       precipitation = { type = "dust", texture = "sand_grain.png", intensity = 0.7,
--                         fall_speed = 3, size = 0.06, streaks = false },
--       wind = { 6, 1 },                               -- blocks/s, x and z
--       lightning = 0,                                 -- flashes per minute
--       clouds = nil,                                  -- optional: clouds.set_weather(name): "clear" (none),
--                                                      -- "cloudy", "rain", "thunder", "snow", "blizzard"
--       chance = 5,                                    -- how often the cycle picks it (0 = never)
--       duration = { 120, 300 },                       -- seconds, min and max
--       fade = 15,                                     -- seconds to fade in
--       cold_variant = nil,                            -- weather to show instead where it's cold
--   })
--
--   More ways to register (all optional keys of weather.register):
--       requires = function(x, z) return ... end,     -- can this weather happen here? (the cycle skips it where false)
--       variants = { { when = function(x, z) return ... end, use = "snow" }, ... },  -- another weather shown here instead
--       on_start = function(previous) end,  on_end = function(next) end,   -- the weather began / ended
--       on_tick  = function(dt) end,                                        -- every update while it lasts
--   weather.register_variant("rain", function(x, z) return desert(x, z) end, "dust")   -- add a variant to a weather
--   weather.register_alias("storm", "thunder")                           -- another name for a weather
--
--   WEATHER GLASS and other blocks that react to the weather:
--       weather.register_reaction("glass", {
--           blocks = { default = "glass", rain = "glass_wet", thunder = "glass_wet", snow = "glass_frosted", blizzard = "glass_frosted" },
--           exposed_only = true,          -- only blocks with open sky above change (a roof of glass, not a window indoors)
--           radius = 24, interval = 2,    -- around the player; seconds between checks
--       })
--   and on the block side: a block with weather = "pass" in its definition lets rain and snow fall through it.
--
--   More for weather glass (see weather.register_reaction below for every option):
--       weather.register_block("glass", { rain = "glass_wet", snow = "glass_frosted" }, { chance = 0.3, exposed_only = true })
--       weather.at(x, z) -> the weather shown at a place (cold and other variants)    weather.is_precipitating(x, y, z) -> bool
--       weather.register_exposure(id, function(x, y, z) ... end)   weather.reactions()   weather.unregister_reaction(id)
--   weather.set("rain" [, fade_seconds [, duration_seconds]])   -- start a weather now
--   weather.get()                       -- current weather name
--   weather.list()                      -- every registered name
--   weather.set_cycle(false)            -- stop changing by itself (e.g. for a minigame)
--   weather.on_change(function(old, new) ... end)
--   weather.on_lightning(function(x, z) ... end)    -- a flash near the player (client side)
--   weather.is_cold = function(x, z) return ... end -- where rain should be snow
--
-- Multiplayer: whoever runs the world (singleplayer, the host or the dedicated server)
-- decides, using engine.set_shared("weather", ...); every player sees the same weather.

weather = weather or {}

local types, order = {}, {}
weather.fade_scale = 1      -- multiplies every weather's fade time (the clouds, rain and light blend over this long)
local change_callbacks, lightning_callbacks = {}, {}
local cycle_enabled = true
local current = nil          -- name everyone agreed on (from the shared value)
local remaining = 0          -- seconds until the cycle picks again (authority only)
local started = false

local is_server = engine.is_server and engine.is_server() or false

-- ---------------------------------------------------------------------------
-- Registry
-- ---------------------------------------------------------------------------
local function color4(c, default)
    c = c or default
    return { c[1] or 0, c[2] or 0, c[3] or 0, c[4] or 0 }
end

function weather.register(name, def)
    def = def or {}
    def.name = name
    def.light = def.light or 1.0
    def.rain = def.rain or 0.0
    def.sky_tint = color4(def.sky_tint, { 0.5, 0.55, 0.6, 0 })
    def.wind = def.wind or { 0, 0 }
    def.lightning = def.lightning or 0
    def.chance = def.chance or 0
    def.duration = def.duration or { 300, 900 }
    def.fade = def.fade or 12
    def.variants = def.variants or {}
    if not types[name] then order[#order + 1] = name end
    types[name] = def
end

function weather.register_variant(name, when, use)
    local def = types[name]
    if not def then return false end
    def.variants[#def.variants + 1] = { when = when, use = use }
    return true
end
function weather.register_alias(alias, name)
    if types[alias] or not types[name] then return false end
    types[alias] = types[name]
    return true
end
function weather.get() return current end
function weather.get_def(name) return types[name] end
function weather.list() local l = {} for i, n in ipairs(order) do l[i] = n end return l end
function weather.set_cycle(on) cycle_enabled = on and true or false end
function weather.is_cycling() return cycle_enabled end
function weather.time_left() return remaining end
function weather.on_change(fn) change_callbacks[#change_callbacks + 1] = fn end
function weather.on_lightning(fn) lightning_callbacks[#lightning_callbacks + 1] = fn end

-- Games override this to make rain fall as snow in cold places, e.g.
--   weather.is_cold = function(x, z) local _, temp = get_biome_parameters(x, z) return temp < 0.25 end
function weather.is_cold(x, z) return false end

local function random_duration(def)
    local lo, hi = def.duration[1] or 300, def.duration[2] or def.duration[1] or 900
    return lo + math.random() * math.max(0, hi - lo)
end

-- Start a weather. Only whoever runs the world can (when joined, the server decides).
function weather.set(name, fade, duration)
    local def = types[name]
    if not def then return false, "Unknown weather '" .. tostring(name) .. "'" end
    if not engine.is_authority() then return false, "Only the server can change the weather" end
    remaining = duration or random_duration(def)
    engine.set_shared("weather", name .. ";" .. tostring(fade or def.fade))
    return true
end

-- ---------------------------------------------------------------------------
-- Minecraft-like defaults (games can re-register any of these to change them)
-- ---------------------------------------------------------------------------
weather.register("clear", {
    chance = 0,                     -- the cycle comes back to clear by itself (see pick_next)
    duration = { 600, 1500 },       -- 10 - 25 minutes
    fade = 90,
    clouds = "clear",               -- the clouds melt away
})
weather.register("cloudy", {
    light = 0.85, rain = 0.1, sky_tint = { 0.62, 0.66, 0.7, 0.3 },
    chance = 30, duration = { 240, 600 }, fade = 70,
    clouds = "cloudy",
})
weather.register("rain", {
    light = 0.68, rain = 0.75, sky_tint = { 0.45, 0.5, 0.55, 0.55 },
    precipitation = { type = "rain", intensity = 0.75 },
    wind = { 0.6, 0.3 },
    chance = 45, duration = { 180, 540 }, fade = 55,
    cold_variant = "snow",
    sound = "weather_rain", sound_gain = 0.55,   -- looped, fades with the weather
    clouds = "rain",
})
weather.register("thunder", {
    -- a huge dark storm cloud overhead; it gets dark out, and lightning strikes from it
    light = 0.3, rain = 1.0, sky_tint = { 0.16, 0.18, 0.22, 0.85 },
    clouds = "thunder",
    precipitation = { type = "rain", intensity = 1.0, fall_speed = 17 },
    wind = { 2.5, 1.2 },
    lightning = 7,
    sound = "weather_rain", sound_gain = 0.9,
    chance = 12, duration = { 120, 360 }, fade = 40,
    cold_variant = "blizzard",
})
weather.register("snow", {
    light = 0.82, rain = 0.45, sky_tint = { 0.78, 0.8, 0.84, 0.45 },
    precipitation = { type = "snow", intensity = 0.7 },
    wind = { 0.4, 0.2 },
    chance = 0, duration = { 240, 600 }, fade = 60,      -- comes from rain's cold_variant
    clouds = "snow",                                     -- the clouds bunch together
})
weather.register("blizzard", {
    light = 0.6, rain = 0.9, sky_tint = { 0.8, 0.82, 0.86, 0.75 },
    precipitation = { type = "snow", intensity = 1.0, fall_speed = 4, sway = 1.2 },
    wind = { 5, 2 },
    chance = 0, duration = { 120, 300 }, fade = 35,
    clouds = "blizzard",
})

-- Clear most of the time; after bad weather it usually clears up again.
local function pick_next()
    if current ~= "clear" and types.clear and math.random() < 0.8 then return "clear" end
    local px, pz
    if engine.get_player_position then local x, _, z = engine.get_player_position() px, pz = x, z end
    local function allowed(n)
        local req = types[n].requires
        if not req then return true end
        local ok, res = pcall(req, px, pz)
        return not ok or res ~= false
    end
    local total = 0
    for _, n in ipairs(order) do
        if n ~= current and types[n].name == n and allowed(n) then total = total + (types[n].chance or 0) end
    end
    if total <= 0 then return "clear" end
    local r = math.random() * total
    for _, n in ipairs(order) do
        if n ~= current and types[n].name == n and allowed(n) then
            r = r - (types[n].chance or 0)
            if r <= 0 then return n end
        end
    end
    return "clear"
end

-- ---------------------------------------------------------------------------
-- Looks: fade between the old and the new weather's values
-- ---------------------------------------------------------------------------
local vis_from, vis_to = nil, nil   -- the two looks being blended
local vis_t, vis_fade = 1, 0
local shown_name = nil              -- the look on screen (may be a cold_variant)
local cold_check = 0
local next_flash, double_flash = nil, nil

local function look_of(def)
    local p = def.precipitation
    return {
        light = def.light, rain = def.rain,
        tint = { def.sky_tint[1], def.sky_tint[2], def.sky_tint[3], def.sky_tint[4] },
        wind = { def.wind[1] or 0, def.wind[2] or 0 },
        lightning = def.lightning,
        precip = p, precip_amount = p and (p.intensity or 0.7) or 0,
        sound = def.sound, sound_gain = def.sound_gain or 1,
    }
end

local function lerp(a, b, t) return a + (b - a) * t end

-- The look part-way (t = 0..1) from look a to look b
local function blend(a, b, t)
    local r = { light = lerp(a.light, b.light, t), rain = lerp(a.rain, b.rain, t),
                wind = { lerp(a.wind[1], b.wind[1], t), lerp(a.wind[2], b.wind[2], t) },
                lightning = lerp(a.lightning, b.lightning, t), tint = {} }
    -- tint: blend the colours and the amount (a tint that's off takes the other's colour)
    for i = 1, 4 do r.tint[i] = lerp(a.tint[i], b.tint[i], t) end
    if a.tint[4] == 0 then for i = 1, 3 do r.tint[i] = b.tint[i] end end
    if b.tint[4] == 0 then for i = 1, 3 do r.tint[i] = a.tint[i] end end
    -- precipitation: same kind -> blend the amount; different kinds -> old fades out, new fades in
    local pa, pb = a.precip, b.precip
    if pa and pb and pa.type == pb.type then
        r.precip, r.precip_amount = pb, lerp(a.precip_amount, b.precip_amount, t)
    elseif pb and not pa then                         -- starting to rain: over the whole fade
        r.precip, r.precip_amount = pb, b.precip_amount * t
    elseif pa and not pb then                         -- stopping
        r.precip, r.precip_amount = pa, a.precip_amount * (1 - t)
    elseif t < 0.5 and pa then
        r.precip, r.precip_amount = pa, a.precip_amount * (1 - t * 2)
    elseif pb then
        r.precip, r.precip_amount = pb, b.precip_amount * math.max(0, t * 2 - 1)
    else
        r.precip, r.precip_amount = nil, 0
    end
    -- looped sounds: the old one fades out as the new one fades in
    r.sounds = {}
    for _, side in ipairs({ { a, 1 - t }, { b, t } }) do
        local look, w = side[1], side[2]
        if look.sounds then
            for name, g in pairs(look.sounds) do r.sounds[name] = (r.sounds[name] or 0) + g * w end
        elseif look.sound then
            r.sounds[look.sound] = (r.sounds[look.sound] or 0) + (look.sound_gain or 1) * w
        end
    end
    return r
end

local function on_screen()
    if not vis_to then return nil end
    return blend(vis_from or vis_to, vis_to, vis_t)
end

-- Dimensions where the weather must not touch the sky (the Rift: no rain, no grey light, no fog). weather.suppress_in(dim, true)
local suppressed = {}
function weather.suppress_in(dim, on) suppressed[dim] = on and true or nil end
local CLEAR_LOOK = { light = 1, rain = 0, tint = { 0, 0, 0, 0 }, wind = { 0, 0 }, precip_amount = 0 }

local function apply_look()
    if is_server or not vis_to then return end
    local l = on_screen()
    if next(suppressed) and dimensions and dimensions.current and suppressed[dimensions.current()] then l = CLEAR_LOOK end
    sky.set_light(l.light)
    sky.set_rain_intensity(l.rain)
    -- the biome's / dimension's sky colour (the skycolors mod) is mixed under the weather's own tint
    local t1, t2, t3, ta = l.tint[1], l.tint[2], l.tint[3], l.tint[4]
    if skycolors and skycolors.tint then
        local r, g, b, a = skycolors.tint()
        local out = 1 - (1 - ta) * (1 - a)
        if out > 0.001 then
            local w = ta / out
            t1, t2, t3 = t1 * w + r * (1 - w), t2 * w + g * (1 - w), t3 * w + b * (1 - w)
        end
        ta = out
    end
    sky.set_sky_tint(t1, t2, t3, ta)
    if l.precip then
        local s = {}
        for k, v in pairs(l.precip) do s[k] = v end
        s.intensity, s.wind_x, s.wind_z = l.precip_amount, l.wind[1], l.wind[2]
        sky.set_precipitation(s)
    else
        sky.set_precipitation{ intensity = 0 }
    end
end

local clouds_shown = nil   -- the cloud look last applied (nil: not yet)

-- Show weather `name` (or its cold variant here), fading over `fade` seconds
local function show(name, fade)
    local def = types[name]
    if not def then return end
    local px, _, pz = 0, 0, 0
    if engine.get_player_position then px, _, pz = engine.get_player_position() end
    if def.cold_variant and types[def.cold_variant] and weather.is_cold(px, pz) then
        def = types[def.cold_variant]
    else
        for _, v in ipairs(def.variants or {}) do
            local ok, res = pcall(v.when, px, pz)
            if ok and res and types[v.use] then def = types[v.use] break end
        end
    end
    if def.name == shown_name and vis_to then return end
    -- start from exactly what's on screen right now (even mid-fade)
    vis_from = on_screen() or look_of(types.clear or def)
    vis_to = look_of(def)
    shown_name = def.name
    vis_fade = math.max((fade or 0) * (weather.fade_scale or 1), 0)     -- weather.fade_scale = 0.5 makes every change twice as fast
    vis_t = vis_fade > 0 and 0 or 1
    clouds_shown = nil
    if def.clouds and clouds and clouds.set_weather then
        -- (false = the clouds don't exist yet - the world is still loading: tried again each update)
        if clouds.set_weather(def.clouds, vis_fade) ~= false then clouds_shown = def.clouds end
    end
    if def.cloud_color and clouds and clouds.set_color then
        clouds.set_color(def.cloud_color[1], def.cloud_color[2], def.cloud_color[3])
    end
    apply_look()
end

-- The agreed weather changed (set here, or sent by the server)
local function on_weather_value(value)
    local name, fade = value:match("^([^;]+);?([%d%.]*)")
    if not name or not types[name] then return end
    local old = current
    current = name
    -- the very first weather after joining/loading shows straight away
    show(name, started and tonumber(fade) or 0)
    started = true
    if old ~= name then
        if old and types[old] and types[old].on_end then pcall(types[old].on_end, name) end
        if types[name].on_start then pcall(types[name].on_start, old) end
        for _, fn in ipairs(change_callbacks) do
            local ok, err = pcall(fn, old, name)
            if not ok then print("[Weather] on_change callback failed: " .. tostring(err)) end
        end
    end
end

-- Weather sounds (rain...): looped in the "ambient" group, following the fade, and
-- quieter with a roof over your head (like Minecraft)
local loops = {}
local roof = 1
local function weather_sounds(dt)
    if is_server or not vis_to or not sound or not sound.play then return end
    local l = on_screen()
    local px, py, pz = 0, 0, 0
    if engine.get_player_position then px, py, pz = engine.get_player_position() end
    local outside = (not engine.is_outdoors) or engine.is_outdoors(math.floor(px), math.floor(py + 1.6), math.floor(pz))
    roof = roof + ((outside and 1 or 0.3) - roof) * math.min(1, dt * 3)
    local want = l.sounds or {}
    for name, g in pairs(want) do
        local gain = g * roof
        if gain > 0.01 then
            if not loops[name] or not sound.is_playing(loops[name]) then
                loops[name] = sound.play(name, { loop = true, group = "ambient", gain = gain })
            elseif loops[name] then
                sound.set_gain(loops[name], gain)
            end
        end
    end
    for name, h in pairs(loops) do
        if not want[name] or want[name] * roof <= 0.01 then sound.stop(h); loops[name] = nil end
    end
end

-- The clouds for what's on screen, once they exist (the first weather often comes while the
-- world is still loading)
local function catch_up_clouds()
    if is_server or clouds_shown or not shown_name or not (clouds and clouds.set_weather) then return end
    local def = types[shown_name]
    if not def or not def.clouds then clouds_shown = true return end
    if clouds.set_weather(def.clouds, 0) ~= false then clouds_shown = def.clouds end
end

local function lightning(dt)
    if is_server or not vis_to then return end
    local rate = on_screen().lightning   -- flashes per minute
    if double_flash then
        double_flash = double_flash - dt
        if double_flash <= 0 then sky.flash(0.6, 0.25); double_flash = nil end
    end
    if rate <= 0 or math.random() > rate / 60 * dt then return end
    sky.flash(0.7 + math.random() * 0.3, 0.35)
    if math.random() < 0.4 then double_flash = 0.12 + math.random() * 0.1 end
    local px, _, pz = 0, 0, 0
    if engine.get_player_position then px, _, pz = engine.get_player_position() end
    local ang, dist = math.random() * 6.283, 20 + math.random() * 80
    local lx, lz = px + math.cos(ang) * dist, pz + math.sin(ang) * dist
    -- the bolt itself, from the storm cloud down to the ground there
    if sky.lightning_bolt then sky.lightning_bolt(lx, lz, nil, double_flash and 0.6 or 0.45) end
    for _, fn in ipairs(lightning_callbacks) do pcall(fn, lx, lz) end
end

-- ---------------------------------------------------------------------------
-- Blocks that react to the weather (weather glass: wet when it rains, frosted in a blizzard...)
-- ---------------------------------------------------------------------------
local reactions, reaction_order, exposure_tests = {}, {}, {}

-- Exposure tests decide which blocks "feel" the weather: function(x, y, z) -> true. Register your own
-- (weather.register_exposure("cave_mouth", fn)) and name it in a reaction: exposed_only = "cave_mouth".
function weather.register_exposure(id, fn) exposure_tests[id] = fn end
weather.register_exposure("sky", function(x, y, z)
    if engine.is_outdoors then return engine.is_outdoors(x, y + 1, z) and true or false end
    return true
end)
weather.register_exposure("any", function() return true end)
weather.register_exposure("indoors", function(x, y, z) return not exposure_tests.sky(x, y, z) end)

-- The weather as it is AT a place: this weather's cold variant or the first variant whose test says yes (a desert's rain
-- is dust, a mountain's is snow). Works on a dedicated server too, for any x, z. weather.at(x, z [, name]) -> name
function weather.at(x, z, name)
    name = name or current
    local def = types[name]
    if not def then return name end
    if def.cold_variant and types[def.cold_variant] and weather.is_cold(x, z) then return def.cold_variant end
    for _, v in ipairs(def.variants or {}) do
        local ok, res = pcall(v.when, x, z)
        if ok and res and types[v.use] then return v.use end
    end
    return name
end

-- Is precipitation (rain, snow, dust...) falling on this block right now? Uses the weather at that place and the
-- exposure test (default "sky": open sky above).
function weather.is_precipitating(x, y, z, exposure)
    local def = types[weather.at(x, z)]
    local p = def and def.precipitation
    if not (p and (p.intensity or 1) > 0) then return false end
    local test = exposure_tests[exposure or "sky"]
    return test == nil or test(x, y, z) and true or false
end

-- Blocks that react to the weather (weather glass: wet when it rains, frosted in a blizzard...).
--   weather.register_reaction(id, {
--       blocks = { default = "glass", rain = "glass_wet", snow = "glass_frosted",       -- weather name -> block
--                  thunder = function(pos, w) return "glass_wet" end },                  -- or a function(pos, weather) -> name | nil
--       watch = { "glass_cracked" },    -- more block names to look for (needed when a value is a function)
--       when = { "rain", "snow" },      -- only react while it is one of these (or function(w) -> bool); the rest = back to default
--       chance = 0.2,                   -- each block changes with this chance per check (wet by degrees, not all at once)
--       exposed_only = true,            -- true / "sky": open sky above;  "any";  "indoors";  a registered exposure id;  or function(x, y, z)
--       use_variants = true,            -- use the weather AT the block (a desert's rain is dust)   [default true]
--       on_change = function(pos, from, to, w) end,   -- one block changed
--       radius = 24, height = 5, interval = 2,       -- around each player (radius max 25); seconds between checks
--       areas = { { x1, y1, z1, x2, y2, z2 } },      -- instead of / as well as around players: fixed boxes (loaded chunks only)
--       max_blocks = 512,                            -- most blocks looked at per name per check
--   })
function weather.register_reaction(id, def)
    def.id = id
    def.radius = math.min(def.radius or 24, 25)
    def.height = def.height or 5
    def.interval = def.interval or 2
    def.max_blocks = def.max_blocks or 512
    def.timer = 0
    if not reactions[id] then reaction_order[#reaction_order + 1] = id end
    reactions[id] = def
end

-- Shortcut: weather.register_block("glass", { rain = "glass_wet", snow = "glass_frosted" }, { chance = 0.3 })
-- Makes `name` turn into the listed blocks in that weather and back again when it ends.
function weather.register_block(name, states, opts)
    local blocks = { default = name }
    for w, b in pairs(states or {}) do blocks[w] = b end
    local def = {}
    for k, v in pairs(opts or {}) do def[k] = v end
    def.blocks = blocks
    weather.register_reaction(def.id or ("block:" .. name), def)
end
function weather.unregister_reaction(id) reactions[id] = nil end
function weather.reactions() local l = {} for _, id in ipairs(reaction_order) do if reactions[id] then l[#l + 1] = id end end return l end

local function player_positions()
    local out = {}
    if engine.get_online_players and engine.get_player_info then
        for _, pl in ipairs(engine.get_online_players() or {}) do
            local n = type(pl) == "table" and pl.name or pl
            local ok, inf = pcall(engine.get_player_info, n)
            if ok and inf and inf.x then out[#out + 1] = { inf.x, inf.y, inf.z } end
        end
    end
    if #out == 0 and engine.get_player_position then
        local px, py, pz = engine.get_player_position()
        if px then out[1] = { px, py, pz } end
    end
    return out
end

local function is_active(def, w)
    local when = def.when
    if when == nil then return true end
    if type(when) == "function" then local ok, r = pcall(when, w); return ok and r and true or false end
    for _, n in ipairs(when) do if n == w then return true end end
    return false
end

local function exposed(def, x, y, z)
    local e = def.exposed_only
    if e == nil or e == false then return true end
    if e == true then e = "sky" end
    if type(e) == "function" then local ok, r = pcall(e, x, y, z); return ok and r and true or false end
    local test = exposure_tests[e]
    return test == nil or (test(x, y, z) and true or false)
end

local function react_box(def, names, x1, y1, z1, x2, y2, z2)
    local seen = {}
    for name in pairs(names) do
        local found = engine.find_blocks(x1, y1, z1, x2, y2, z2, name, def.max_blocks)
        for _, p in ipairs(found or {}) do
            local k = p.x .. "," .. p.y .. "," .. p.z
            if not seen[k] then
                seen[k] = true
                local w = def.use_variants == false and current or weather.at(p.x, p.z)
                local wanted
                if exposed(def, p.x, p.y, p.z) and is_active(def, w) then
                    wanted = def.blocks[w] or def.blocks[current] or def.blocks.default
                else
                    wanted = def.blocks.default
                end
                if type(wanted) == "function" then
                    local ok, r = pcall(wanted, { x = p.x, y = p.y, z = p.z }, w)
                    wanted = ok and r or nil
                end
                if wanted and wanted ~= name and (not def.chance or def.chance >= 1 or math.random() < def.chance) then
                    engine.set_block(p.x, p.y, p.z, wanted)
                    if def.on_change then pcall(def.on_change, { x = p.x, y = p.y, z = p.z }, name, wanted, w) end
                end
            end
        end
    end
end

local function react_once(def)
    if not current then return end
    local names = {}
    for _, b in pairs(def.blocks) do if type(b) == "string" then names[b] = true end end
    for _, b in ipairs(def.watch or {}) do names[b] = true end
    local r, h = def.radius, def.height
    if def.areas then
        for _, a in ipairs(def.areas) do react_box(def, names, a[1], a[2], a[3], a[4], a[5], a[6]) end
    end
    if def.areas and def.around == false then return end
    for _, p in ipairs(player_positions()) do
        local x, y, z = math.floor(p[1]), math.floor(p[2]), math.floor(p[3])
        react_box(def, names, x - r, y - h, z - r, x + r, y + h, z + r)
    end
end

function weather._react(dt)
    if not next(reactions) or not engine.is_authority() or not engine.find_blocks then return end
    for _, id in ipairs(reaction_order) do
        local def = reactions[id]
        if def then
            def.timer = def.timer + dt
            if def.timer >= def.interval then
                def.timer = 0
                local ok, err = pcall(react_once, def)
                if not ok then print("[Weather] reaction " .. def.id .. ": " .. tostring(err)) end
            end
        end
    end
end

-- ---------------------------------------------------------------------------
-- Hooks (each keeps any other mod's version working)
-- ---------------------------------------------------------------------------
events.on("shared_changed", function(e)
    local key = e.key
    local value = e.value
    if key == "weather" then on_weather_value(value) end
end)

events.on("update", function(e)
    local dt = e.dt

    -- Whoever runs the world decides
    if engine.is_authority() then
        if engine.get_shared("weather") == "" then
            weather.set("clear", 0)                       -- a new world starts clear
        elseif cycle_enabled then
            remaining = remaining - dt
            if remaining <= 0 then weather.set(pick_next()) end
        end
    end

    if current and types[current] and types[current].on_tick then pcall(types[current].on_tick, dt) end
    weather._react(dt)

    if is_server then return end
    -- Walking into a cold place turns rain into snow (checked every 2 s)
    cold_check = cold_check - dt
    if cold_check <= 0 and current then
        cold_check = 2
        show(current, 6)
    end
    if vis_t < 1 then
        vis_t = math.min(1, vis_t + dt / math.max(vis_fade, 0.01))
        apply_look()
    end
    catch_up_clouds()
    lightning(dt)
    weather_sounds(dt)
end)

-- /weather [type [seconds]] | list | cycle on|off
chat.register_command("weather", "/weather [type [seconds]] | list | cycle on|off", "Show or change the weather")
events.on("chat_command", function(e)
    local text = e.text
    local player = e.player
    local is_operator = e.is_operator
    local reply = e.reply
    local args = {}
    for w in text:gmatch("%S+") do args[#args + 1] = w end
    if args[1] ~= "weather" then
        return false
    end
    if not engine.is_authority() then return false end      -- joined: the server answers
    local say = reply or function(t) chat.send(t, 0.75, 0.85, 1) end

    local sub = args[2]
    if not sub then
        say(string.format("Weather: %s (%s, next change in %d s)", tostring(current),
            cycle_enabled and "changes by itself" or "cycle off", math.max(0, math.floor(remaining))))
        return true
    end
    if sub == "list" then say("Weathers: " .. table.concat(order, ", ")); return true end
    if is_operator == false then say("Only operators can change the weather"); return true end
    if sub == "cycle" then
        weather.set_cycle(args[3] ~= "off")
        say("Weather cycle " .. (cycle_enabled and "on" or "off"))
        return true
    end
    local ok, err = weather.set(sub, nil, tonumber(args[3]))
    if ok then
        say("Weather set to " .. sub .. (args[3] and (" for " .. args[3] .. " s") or ""))
    else
        say(err)
    end
    return true
end)

-- Tab completion: /weather <type|list|cycle>, /weather cycle on|off
local events = rawget(_G, "events") or require("events")
events.on("chat_complete", function(e)
    local words, out = e.words, {}
    if (words[1] or ""):lower() == "weather" then
        if #words == 1 then
            for _, n in ipairs(order) do out[#out + 1] = n end
            out[#out + 1] = "list"; out[#out + 1] = "cycle"
        elseif #words == 2 and words[2] == "cycle" then
            out[#out + 1] = "on"; out[#out + 1] = "off"
        end
    end
    e:add(out)
end)

-- ---------------------------------------------------------------------------
-- The game's moon: its 8 phase pictures (the sky cycles through them, one per day)
-- ---------------------------------------------------------------------------
if not is_server and sky and sky.set_moon_textures then
    sky.set_moon_textures({
        "textures/moon_1_classic.png",
        "textures/moon_2_classic.png",
        "textures/moon_3_classic.png",
        "textures/moon_4_classic.png",
        "textures/moon_5_classic.png",
        "textures/moon_6_classic.png",
        "textures/moon_7_classic.png",
        "textures/moon_8_classic.png"
    })
end

print("[Weather] Ready: " .. table.concat(order, ", "))
-- (the skycolors mod calls this as its colours fade, so the mixed tint follows)
weather.reapply_sky = apply_look
-- coming back from a dimension that hid the weather: put it back at once (nothing else re-applies a look that is not changing)
if not is_server then
    local prev_dim_change = on_dimension_change
    function on_dimension_change(to, from, ...)
        apply_look()
        if prev_dim_change then return prev_dim_change(to, from, ...) end
    end
end
