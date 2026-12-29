-- SPDX-License-Identifier: LGPL-2.1-or-later
-- Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
-- particles_ext.lua - named particle types, and particles from the server.
--
-- The engine already draws particles in each player's game (particles.spawn / add_spawner, see the modding guide). This adds:
--
--   particles.register("mymod:sparkle", { texture = "sparkle.png", life = 0.8, size = 0.15, gravity = -1, glow = true, amount = 4 })
--   particles.register_json("particles/sparkle.json" [, "mymod:sparkle"])   -- the same table as JSON ("name" inside names it)
--   particles.get(id) / has(id) / list() / override(id, changes)              -- a registry like every other (docs: registry.lua)
--
--   particles.emit("mymod:sparkle", { pos = {x, y, z} })                      -- shows them to the players near pos (64 blocks)
--   particles.emit(id, { pos = ..., to = "Alex", near = 32, amount = 10, color = "#ff0000", dimension = "overworld" })
--   particles.add_emitter(id, { pos = ..., rate = 20, time = 5, near = 48 }) -> an id;   particles.remove_emitter(id)
--   particles.spawn("mymod:sparkle", { pos = ... })                           -- in a player's own game: the named type, there only
--
-- emit / add_emitter work anywhere: on a server, hosting or in singleplayer they send the particles to the players' games (where
-- they're drawn); in a client mod they just draw them here. A type is the same fields as particles.spawn takes (pos, velocity,
-- gravity, drag, life, size, size_end, color, color_end, texture or { frames... }, block, glow, collide, bounce, amount, spread,
-- velocity_spread; for emitters also rate, time, follow_player). Options you pass override the type's fields.

local registry = require("registry")
local fxnet = require("fxnet")

particles = particles or {}
local P = particles
P.version = 1

local Kind = registry.kind("particle")
local CHANNEL = "fx_particles"
local native_spawn, native_add, native_remove = P.spawn, P.add_spawner, P.remove_spawner   -- only in a player's game

local ROUTING = { to = true, near = true, dimension = true }

-- ---- checking a particle spec (a type from a mod, or one that came over the network) ----------------------------
local function vec(v, lim)
    if type(v) ~= "table" then return nil end
    local x, y, z = fxnet.num(v[1], -lim, lim, nil), fxnet.num(v[2], -lim, lim, nil), fxnet.num(v[3], -lim, lim, nil)
    if x and y and z then return { x, y, z } end
end
-- (spread and velocity_spread: a single number means the same in every direction)
local function around(v, lim)
    if type(v) == "number" then v = { v, v, v } end
    return vec(v, lim)
end
local function range(v, lo, hi)          -- a number, or { min, max }
    if type(v) == "number" then return fxnet.num(v, lo, hi, nil) end
    if type(v) == "table" then
        local a, b = fxnet.num(v.min or v[1], lo, hi, nil), fxnet.num(v.max or v[2], lo, hi, nil)
        if a and b then return { min = a, max = b } end
    end
end
local function color(v)
    if type(v) == "string" and #v <= 16 and v:match("^#?%x+$") then return v end
    if type(v) == "table" then
        local r, g, b = fxnet.num(v[1], 0, 255, nil), fxnet.num(v[2], 0, 255, nil), fxnet.num(v[3], 0, 255, nil)
        if r and g and b then return { r, g, b } end
    end
end

local function check(spec)
    if type(spec) ~= "table" then return nil end
    local c = {}
    c.pos = vec(spec.pos, 1e7)
    c.velocity = vec(spec.velocity, spec.sky == true and 600 or 200)
    c.acceleration = vec(spec.acceleration, 200)
    c.spread = around(spec.spread, 64)
    c.velocity_spread = around(spec.velocity_spread, 64)
    c.gravity = fxnet.num(spec.gravity, -100, 100, nil)
    c.drag = fxnet.num(spec.drag, 0, 50, nil)
    c.life = range(spec.life, 0.05, 60)
    local sky = spec.sky == true
    local smax = sky and 64 or 8
    c.size = range(spec.size, 0.005, smax)
    c.size_end = fxnet.num(spec.size_end, 0, smax, nil)
    if sky then c.min_pixels = fxnet.num(spec.min_pixels, 0, 16, nil) end
    c.amount = fxnet.num(spec.amount, 1, 64, nil)
    c.rate = fxnet.num(spec.rate, 0, 200, nil)
    c.time = fxnet.num(spec.time, 0, 600, nil)
    c.color = color(spec.color)
    c.color_end = color(spec.color_end)
    if type(spec.texture) == "string" then c.texture = fxnet.clean_name(spec.texture)
    elseif type(spec.texture) == "table" then
        local t = {}
        for i = 1, math.min(#spec.texture, 32) do t[#t + 1] = fxnet.clean_name(spec.texture[i]) end
        if #t > 0 then c.texture = t end
    end
    c.block = fxnet.clean_name(spec.block)
    for _, k in ipairs({ "glow", "collide", "bounce", "follow_player", "sky" }) do
        if type(spec[k]) == "boolean" then c[k] = spec[k] end
    end
    if not (c.texture or c.block) then return nil end
    return c
end
P._check = check

-- ---- the registry ---------------------------------------------------------------------------------------------------
function P.register(id, def, opts)
    if type(def) ~= "table" then error("particles.register: the definition must be a table", 2) end
    local probe = {}
    for k, v in pairs(def) do probe[k] = v end
    probe.pos = probe.pos or { 0, 0, 0 }
    if not check(probe) then error("particles.register '" .. tostring(id) .. "': it needs a texture (or a block) and sane numbers", 2) end
    return Kind.register(id, def, opts)
end
function P.get(id) return Kind.get(id) end
function P.has(id) return Kind.has(id) end
function P.list(filter) return Kind.list(filter) end
function P.override(id, changes) return Kind.override(id, changes) end

function P.register_json(file, id)
    local ok, json = pcall(require, "json")
    if not ok or not engine.read_mod_file then error("particles.register_json: JSON support is missing", 2) end
    local text, why = engine.read_mod_file(file)
    if not text then error("particles.register_json: cannot read " .. tostring(file) .. " (" .. tostring(why) .. ")", 2) end
    local t, err = json.decode(text)
    if not t then error("particles.register_json " .. tostring(file) .. ": " .. tostring(err), 2) end
    local list = (t.name == nil and #t > 0) and t or { t }
    for _, d in ipairs(list) do
        local name = id or d.name
        d.name = nil
        if not name then error("particles.register_json " .. tostring(file) .. ": give it a name", 2) end
        P.register(name, d)
    end
end

-- what a type + options come to
local function build(what, opts)
    local base
    if type(what) == "string" then
        base = Kind.get(what)
        if not base then return nil, "no particle type called '" .. what .. "'" end
    elseif type(what) == "table" then
        base = what
    else
        return nil, "particles: expected a type name or a table"
    end
    local spec = {}
    for k, v in pairs(base) do spec[k] = v end
    for k, v in pairs(opts or {}) do if not ROUTING[k] then spec[k] = v end end
    return spec
end

-- ---- showing them in this game --------------------------------------------------------------------------------------
-- (in a player's game: the engine draws them)
local function show_here(spec)
    local c = check(spec)
    if not c or not native_spawn then return false end
    local ok, err = pcall(native_spawn, c)
    if not ok then print("[Particles] " .. tostring(err)) end
    return ok
end

local remote = {}      -- id from the server -> this game's spawner id
local function add_here(spec)
    local c = check(spec)
    if not c or not native_add then return nil end
    local ok, id = pcall(native_add, c)
    return ok and id or nil
end

fxnet.listen(CHANNEL, function(msg)
    if msg.op == "spawn" then
        show_here(msg.spec)
    elseif msg.op == "add" then
        local id = type(msg.id) == "string" and #msg.id < 32 and msg.id or nil
        if id then
            local nid = add_here(msg.spec)
            if nid then
                local count = 0
                for _ in pairs(remote) do count = count + 1 end
                if count < 64 then remote[id] = nid end
            end
        end
    elseif msg.op == "remove" then
        local nid = remote[msg.id]
        if nid and native_remove then native_remove(nid); remote[msg.id] = nil end
    end
end)

-- ---- the calls mods use ---------------------------------------------------------------------------------------------
-- A named type, in this game (a player's own): particles.spawn("mymod:sparkle", { pos = ... })
if native_spawn then
    P.spawn = function(a, opts)
        if type(a) == "string" then
            local spec, err = build(a, opts)
            if not spec then print("[Particles] " .. tostring(err)); return end
            return native_spawn(spec)
        end
        return native_spawn(a)
    end
end

-- Shown to the players near `pos`: returns how many players got it
function P.emit(what, opts)
    opts = opts or {}
    local spec, err = build(what, opts)
    if not spec then print("[Particles] " .. tostring(err)); return 0 end
    local c = check(spec)
    if not c or not c.pos then print("[Particles] emit needs a pos and a texture"); return 0 end
    if not fxnet.authority() then return show_here(c) and 1 or 0 end
    local names = fxnet.recipients(opts.to, c.pos, fxnet.num(opts.near, 0, 512, c.sky and 300 or 64), opts.dimension)
    return fxnet.send(CHANNEL, names, { op = "spawn", spec = c })
end

local emitters, emitter_count = {}, 0
function P.add_emitter(what, opts)
    opts = opts or {}
    local spec, err = build(what, opts)
    if not spec then print("[Particles] " .. tostring(err)); return nil end
    local c = check(spec)
    if not c or not c.pos then print("[Particles] add_emitter needs a pos and a texture"); return nil end
    emitter_count = emitter_count + 1
    local id = "e" .. emitter_count
    if not fxnet.authority() then
        local nid = add_here(c)
        if not nid then return nil end
        emitters[id] = { here = nid }
        return id
    end
    local names = fxnet.recipients(opts.to, c.pos, fxnet.num(opts.near, 0, 512, c.sky and 300 or 64), opts.dimension)
    emitters[id] = { names = names }
    fxnet.send(CHANNEL, names, { op = "add", id = id, spec = c })
    return id
end

function P.remove_emitter(id)
    local e = emitters[id]
    if not e then return false end
    emitters[id] = nil
    if e.here then
        if native_remove then native_remove(e.here) end
    else
        fxnet.send(CHANNEL, e.names, { op = "remove", id = id })
    end
    return true
end

-- (on a server `particles.spawn` stays absent on purpose: mods use it to ask "am I in a player's game?"; use particles.emit there)

return P
