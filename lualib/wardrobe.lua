-- SPDX-License-Identifier: LGPL-2.1-or-later
-- Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
-- wardrobe.lua - what the Skins screen offers: characters (any player model), and hats, capes and so on (accessories.lua).
--
-- Put a file called cosmetics.lua in a mod. It is run on the title screen (so the Skins screen can show what is in it) and
-- again in the world. Use only wardrobe.* and accessories.register in it; files are found in that mod's models/ and textures/.
--
--   wardrobe.register_model{ name = "mymod:robot", label = "Robot",
--       model = "robot.geo.json", texture = "robot.png",     -- in models/ and textures/
--       height = 32,                  -- pixels, so the preview frames it
--       user_skins = false,           -- true (default): the player's PNG from skins/ replaces the picture
--       animations = "robot.animation.json",                 -- optional: "idle" and "walk"
--       animate = function(model, state) end,                -- or pose it yourself (state.speed, state.dt, state.time)
--       bones = { upper_body = "torso", head = "skull" },    -- only if its bones are named differently: where hats and capes go
--       shift = { skull = { 0, -3, 0 } },                    -- move what hangs on a bone (pixels), for a shorter head and so on
--       first_person_arm = { right = "arm_right", left = "arm_left" } }
--   accessories.register{ name = "mymod:top_hat", slot = "hat", boxes = { ... }, texture = "top_hat.png" }
--
-- A game describes its OWN player model the same way with default = true (label, height, on_preview(model, skin)).
local W = {}
local models, order = {}, {}
local default_def
local game_model, applied                  -- the game's own g_PlayerModel, and the name we put in its place

local function home_file(folder, name)
    local home = rawget(_G, "g_CosmeticsPath")
    return home and name and (home .. "/" .. folder .. "/" .. name) or name
end

function W.register_model(def)
    assert(type(def) == "table" and type(def.name) == "string", "wardrobe.register_model{ name = ... }")
    local d = {}
    for k, v in pairs(def) do d[k] = v end
    d.label = d.label or d.name
    if type(d.model) == "string" then
        local ok, m = pcall(engine.load_model, home_file("models", d.model), d.texture and home_file("textures", d.texture) or nil)
        d.model = ok and m and (not m.is_loaded or m:is_loaded()) and m or nil
    end
    if d.default then default_def = d return d.name end
    if not d.model then
        if engine.load_model then print("[Wardrobe] " .. d.name .. ": the model did not load") end
        return nil
    end
    if type(d.animations) == "string" and engine.load_animations then
        d.clips = engine.load_animations(home_file("models", d.animations))
    end
    if d.bones and engine.set_bone_aliases then engine.set_bone_aliases(d.model, d.bones) end
    if engine.register_player_model then
        engine.register_player_model{ name = d.name, model = d.model, user_skins = d.user_skins ~= false, shift = d.shift }
    end
    if not models[d.name] then order[#order + 1] = d.name end
    models[d.name] = d
    return d.name
end

function W.models() local out = {} for _, n in ipairs(order) do out[#out + 1] = models[n] end return out end
function W.get(name) return models[name] end
function W.default() return default_def end
function W.chosen()
    local n = engine.get_look and engine.get_look("model")
    return n and models[n] and n or nil
end
function W.choose_model(name)
    if engine.set_look then engine.set_look("model", name) end
    W.apply()
end

-- in a world: the game's body is swapped for the chosen one (and back), and everyone is told
function W.apply()
    if not engine.set_player_model or not rawget(_G, "g_PlayerModel") then return end
    local name = W.chosen()
    if name == applied and (not name or g_PlayerModel == models[name].model) then return end
    if not applied then game_model = g_PlayerModel end
    if name then
        g_PlayerModel = models[name].model
        if models[name].first_person_arm and engine.set_first_person_arm then engine.set_first_person_arm(models[name].first_person_arm) end
    else
        g_PlayerModel = game_model
    end
    applied = name
    engine.set_player_model(name)
end

-- ---- moving a character that has its own animations ----
local states = {}
local function now() return engine.get_time and engine.get_time() or (ui and ui.get_time and ui.get_time()) or 0 end
function wardrobe_pose(model, info)
    local d = models[info.model or ""]
    if not d or not (d.animate or d.clips) then return false end
    local key = info.own and "own" or info.id
    local s = states[key] or { time = 0, last = now() }
    states[key] = s
    local t = now()
    local dt = info.dt or math.min(0.1, t - s.last)
    s.last, s.time, s.dt = t, s.time + dt, dt
    local speed = info.speed
    if not speed and engine.get_player_position then
        local x, _, z = engine.get_player_position()
        if x and s.x and dt > 0 then speed = math.sqrt((x - s.x) ^ 2 + (z - s.z) ^ 2) / dt end
        s.x, s.z = x, z
    end
    s.speed = (s.speed or 0) + ((speed or 0) - (s.speed or 0)) * math.min(1, dt * 8)
    model:reset_pose()
    if d.animate then
        d.animate(model, s)
    else
        local clip = d.clips:get(s.speed > 0.5 and "walk" or "idle")
        if clip then clip:apply(model, s.time) end
    end
    return true
end

-- ---- finding every mod's cosmetics.lua ----
local ran = {}
local function run(folder, f)
    local file = folder .. "/cosmetics.lua"
    f = f or loadfile(file)
    if not f then return false end
    local before, before_mod = rawget(_G, "g_CosmeticsPath"), rawget(_G, "g_CurrentModPath")
    g_CosmeticsPath, g_CurrentModPath = folder, folder
    local ok, why = pcall(f)
    g_CosmeticsPath, g_CurrentModPath = before, before_mod
    if not ok then print("[Wardrobe] " .. file .. ": " .. tostring(why)) end
    return true
end

-- on the title screen: the cosmetics of the picked game's mods and of the global mods that are installed
function W.load_title(game)
    models, order, default_def, applied, ran = {}, {}, nil, nil, false    -- (a world reads them again)
    if accessories then accessories.clear_cosmetics() end
    if not (engine.list_mods_for_game and engine.load_cosmetics) then return end
    local ok, list = pcall(engine.list_mods_for_game, game)
    if not ok then return end
    for _, m in ipairs(list) do
        local f, folder = engine.load_cosmetics(game, m.id)
        if f then run(folder, f) end
    end
end

-- in a world: the loaded mods, once
local function load_world()
    ran = true
    for _, m in ipairs(mods and mods.list() or {}) do
        local folder = tostring(m.path or "")
        if folder:sub(-4) == ".lua" then folder = folder:match("^(.*)[/\\]") or folder end
        run(folder)
    end
end

local events = rawget(_G, "events")
if events and events.on then
    events.on("update", function()
        if not (engine.is_in_game == nil or engine.is_in_game()) then return end
        if ran ~= true then load_world() end
        W.apply()
    end)
end

return W
