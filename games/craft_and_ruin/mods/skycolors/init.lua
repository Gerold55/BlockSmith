-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- Sky Colours: the sky, sunlight, ambient light and fog follow the biome and the dimension.
--
--   skycolors.register_dimension("rift:rift", { tint = {0.6, 0.18, 0.95, 0.7}, fog = {0.34, 0.2, 0.62}, sun = {0.75, 0.55, 1}, ambient = {0.85, 0.72, 1}, ambient_intensity = 1.6, min_light = 0.4 })
--   skycolors.register_biome("desert", { tint = {1, 0.6, 0.2, 0.14}, sun = {1, 0.9, 0.65} })
--
-- Every field is optional:
--   tint               {r, g, b, a}  a colour laid over the sky (a = how strongly: 0 none .. 1 solid)
--   sun                {r, g, b}     the colour of sunlight (engine default 1, 0.95, 0.8)
--   ambient            {r, g, b}     the colour of the light in the shade (default 0.2, 0.2, 0.25)
--   ambient_intensity  number        how strong the ambient light is (default 1)
--   min_light          number        the darkest anything gets (default 0.02)
--   sky                { palette = {...}, nebula = {...}, vortex = {...} }   the sky ITSELF, handed to sky.set_palette / sky.set_nebula /
--                                    sky.set_vortex while the look is on (see the sky API in the modding guide). It snaps; it does not fade.
--                                    `sky.layers = { id = { texture = "textures/x.png", mode = "dome", ... } }` are picture layers
--                                    (sky.set_layer): set once when the look comes on, removed when it goes.
--   fog                {r, g, b}     a fixed fog colour. (The engine's own fog follows the time of day and cannot be faded to, so a
--                                    look with a fog snaps to it. Use it for dimensions; biomes are better off with a tint.)
-- A dimension's look wins over a biome's. Biomes are only asked in the overworld ("overworld" is the name of the normal dimension).
-- When you move between looks the colours fade over skycolors.fade seconds. The weather mod lays its own tint over this one.
--
--   skycolors.current()        -> the look on screen now (a table with every field)
--   skycolors.tint()           -> r, g, b, a      (what the weather mod mixes in)
--   skycolors.look_for(dim, biome) -> the look that applies there
--   skycolors.set_enabled(false)   -> stop touching the sky (a mod doing its own)
skycolors = skycolors or {}
local S = skycolors
S.fade = S.fade or 5
S.enabled = S.enabled ~= false
S.dimensions, S.biomes = S.dimensions or {}, S.biomes or {}

local NEUTRAL = { tint = { 0, 0, 0, 0 }, sun = { 1.0, 0.95, 0.8 }, ambient = { 0.2, 0.2, 0.25 }, ambient_intensity = 1, min_light = 0.02 }
local function copy3(t, n) local o = {}; for i = 1, n do o[i] = t[i] or 0 end; return o end
local function normalise(look)
    local l = {}
    if look.tint then l.tint = copy3(look.tint, 4) end
    if look.sun then l.sun = copy3(look.sun, 3) end
    if look.ambient then l.ambient = copy3(look.ambient, 3) end
    if look.fog then l.fog = copy3(look.fog, 3) end
    l.ambient_intensity, l.min_light = look.ambient_intensity, look.min_light
    l.sky = look.sky
    return l
end
function S.register_dimension(name, look) S.dimensions[name] = normalise(look) end
function S.register_biome(name, look) S.biomes[name] = normalise(look) end
function S.set_enabled(on) S.enabled = on and true or false end

function S.look_for(dim, biome)
    return S.dimensions[dim or "overworld"] or (biome and S.biomes[biome]) or nil
end

-- what is on screen (every field filled in)
local cur = { tint = { 0, 0, 0, 0 }, sun = { 1.0, 0.95, 0.8 }, ambient = { 0.2, 0.2, 0.25 }, ambient_intensity = 1, min_light = 0.02 }
local fog_on, fog_cur = false, { 0.5, 0.5, 0.6 }
function S.current() return cur end
function S.tint() return cur.tint[1], cur.tint[2], cur.tint[3], cur.tint[4] end

local function approach(a, b, k) return a + (b - a) * k end
local function step(look, dt)
    look = look or {}
    local k = 1 - math.exp(-dt / math.max(0.05, S.fade * 0.4))
    local function vec(name, n)
        local goal = look[name] or NEUTRAL[name]
        for i = 1, n do cur[name][i] = approach(cur[name][i], goal[i], k) end
    end
    -- the tint fades its strength to 0 when the look has none (its colour stays, so it doesn't swirl through other colours)
    if look.tint then for i = 1, 3 do cur.tint[i] = approach(cur.tint[i], look.tint[i], k) end; cur.tint[4] = approach(cur.tint[4], look.tint[4], k)
    else cur.tint[4] = approach(cur.tint[4], 0, k) end
    vec("sun", 3); vec("ambient", 3)
    cur.ambient_intensity = approach(cur.ambient_intensity, look.ambient_intensity or 1, k)
    cur.min_light = approach(cur.min_light, look.min_light or NEUTRAL.min_light, k)
    if look.fog then
        if not fog_on then fog_on = true end
        for i = 1, 3 do fog_cur[i] = approach(fog_cur[i], look.fog[i], k) end
    end
end

local sky_on = false
local layers_on, layers_key = {}, nil          -- picture layers set by the current look (set again only when the look changes)
local function apply_layers(def)
    local want = def and def.layers
    if want == layers_key then return end
    layers_key = want
    local keep = {}
    if want then for id, l in pairs(want) do keep[id] = true end end
    for id in pairs(layers_on) do if not keep[id] and sky.remove_layer then sky.remove_layer(id) end end
    layers_on = keep
    if want and sky.set_layer then
        for id, l in pairs(want) do
            local ok, err = pcall(sky.set_layer, id, l)
            if not ok then print("[skycolors] layer " .. tostring(id) .. ": " .. tostring(err)) end
        end
    end
end
local function apply_sky_shapes(look)
    local def = look and look.sky
    apply_layers(def)
    if def then
        sky_on = true
        if def.palette and sky.set_palette then sky.set_palette(def.palette) elseif sky.clear_palette then sky.clear_palette() end
        if sky.set_nebula then sky.set_nebula(def.nebula or 0) end
        if sky.set_vortex then sky.set_vortex(def.vortex or 0) end
    elseif sky_on then
        sky_on = false
        if sky.clear_palette then sky.clear_palette() end
        if sky.set_nebula then sky.set_nebula(0) end
        if sky.set_vortex then sky.set_vortex(0) end
    end
end

local function apply(look)
    if not sky then return end
    apply_sky_shapes(look)
    if sky.set_sun_color then sky.set_sun_color(cur.sun[1], cur.sun[2], cur.sun[3]) end
    if sky.set_ambient_color then sky.set_ambient_color(cur.ambient[1], cur.ambient[2], cur.ambient[3]) end
    if sky.set_ambient_intensity then sky.set_ambient_intensity(cur.ambient_intensity) end
    if sky.set_min_light then sky.set_min_light(cur.min_light) end
    if look and look.fog then
        if sky.set_fog_color then sky.set_fog_color(fog_cur[1], fog_cur[2], fog_cur[3]) end
    elseif fog_on then
        fog_on = false
        if sky.clear_fog_color then sky.clear_fog_color() end
    end
    -- the tint is laid by the weather mod (it mixes this one in); with no weather mod, set it here
    if weather and weather.reapply_sky then weather.reapply_sky()
    elseif sky.set_sky_tint then sky.set_sky_tint(cur.tint[1], cur.tint[2], cur.tint[3], cur.tint[4]) end
end

local last_dim, last_look
local timer, snap = 0, true
local function biome_here()
    if type(get_biome) ~= "function" or not engine.get_player_position then return nil end
    local x, _, z = engine.get_player_position()
    if not x then return nil end
    local ok, b = pcall(get_biome, math.floor(x), math.floor(z))
    return ok and b or nil
end

if not (engine.is_server and engine.is_server()) then
    local prev = on_update
    function on_update(dt, ...)
        dt = tonumber(dt) or 0
        if S.enabled and engine.is_in_game and engine.is_in_game() then
            timer = timer + dt
            if timer >= 0.1 then
                local d = timer; timer = 0
                local dim = dimensions and dimensions.current and dimensions.current() or "overworld"
                local look = S.look_for(dim, dim == "overworld" and biome_here() or nil)
                if dim ~= last_dim then snap = true end                  -- a new dimension: no slow fade across worlds
                if snap then
                    local save = S.fade; S.fade = 0.05; step(look, 1); S.fade = save; snap = false
                    if look and look.fog then for i = 1, 3 do fog_cur[i] = look.fog[i] end end
                else step(look, d) end
                last_dim, last_look = dim, look
                apply(look)
            end
        end
        if prev then return prev(dt, ...) end
    end
end

-- ---- the looks that ship with Craft & Ruin ------------------------------------------------------------------------------------
-- Biomes: a tint over the sky and a warmer or cooler sun, nothing that changes how well you see.
local B = S.register_biome
B("desert",          { tint = { 1.0, 0.62, 0.22, 0.16 }, sun = { 1.0, 0.92, 0.62 } })
B("badlands",        { tint = { 1.0, 0.45, 0.18, 0.2 },  sun = { 1.0, 0.86, 0.6 }, ambient = { 0.26, 0.2, 0.2 } })
B("savanna",         { tint = { 1.0, 0.75, 0.3, 0.1 },   sun = { 1.0, 0.92, 0.7 } })
B("jungle",          { tint = { 0.3, 0.9, 0.45, 0.12 },  ambient = { 0.18, 0.24, 0.2 } })
B("swamp",           { tint = { 0.4, 0.55, 0.3, 0.22 },  sun = { 0.9, 0.95, 0.75 }, ambient = { 0.18, 0.22, 0.2 } })
B("snowy_plains",    { tint = { 0.65, 0.8, 1.0, 0.14 },  sun = { 0.92, 0.96, 1.0 } })
B("snowy_taiga",     { tint = { 0.6, 0.78, 1.0, 0.16 },  sun = { 0.9, 0.95, 1.0 } })
B("taiga",           { tint = { 0.55, 0.75, 0.9, 0.08 } })
B("dark_forest",     { tint = { 0.15, 0.2, 0.15, 0.2 },  ambient = { 0.16, 0.18, 0.18 } })
B("mountains",       { tint = { 0.7, 0.8, 1.0, 0.07 } })
B("ocean",           { tint = { 0.3, 0.55, 0.9, 0.07 } })
B("deep_ocean",      { tint = { 0.2, 0.4, 0.85, 0.1 } })
B("mushroom_fields", { tint = { 0.85, 0.5, 1.0, 0.14 } })
