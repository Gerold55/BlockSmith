-- SPDX-License-Identifier: LGPL-2.1-or-later
-- Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
-- ranged.lua: things you throw, shoot and cast - snowballs, arrows from a bow, a fishing rod. Part of the base mod.
--
-- The flight is a physics body (lualib/physics.lua): gravity, drag, hits against the real blocks, arrows that point along
-- their flight and stick in what they hit (saved with the world), a bobber that floats. This file adds the rest:
-- who threw it, what it hurts, using items, drawing a bow, ammo, fishing.
--
--   -- 1. a kind of projectile (what flies)
--   ranged.register_projectile("mymod:arrow", {
--       entity = { model = "arrow.geo.json", texture = "arrow.png", hitbox = { 0.2, 0.2 }, scale = 1 },   -- how it looks (or an entity name)
--       size = 0.15, gravity = 20, drag = 0.02,          -- the physics body
--       damage = 6,                                      -- hurts mobs and players it hits (a shot can change it)
--       stick = true, stuck_lifetime = 60,               -- stays in the block it hit (and is saved) ...
--       pickup = "arrow",                                -- ... and gives this item back to a player who walks up to it
--       lifetime = 30,                                   -- seconds in the air at most
--       on_hit_entity = function(body, target, info) end, -- return false to fly on; info = { pos, owner, damage, speed }
--       on_hit_player = function(body, player, info) end,
--       on_hit_block  = function(body, pos, info) end,    -- return false to fly on
--       on_remove = function(body, reason) end,           -- "hit", "expired", "stuck-expired", "picked-up"
--       trail = "core_blocks:spark",                      -- a particle id along the flight (optional)
--   })
--
--   -- 2. what uses it
--   ranged.register_throwable("snowball", { projectile = "mymod:snowball", speed = 18, cooldown = 0.3, consume = true })
--   ranged.register_ammo("arrow", { projectile = "mymod:arrow", damage = 1 })              -- damage is a multiplier
--   ranged.register_bow("bow", { ammo = { "arrow" }, draw_time = 1.0, speed = 55, damage = 6, spread = 3 })
--   ranged.register_rod("fishing_rod", { bobber = { entity = {...} }, wait = { 5, 25 }, max_line = 30 })
--
--   -- 3. from code (the server, a host, singleplayer):
--   ranged.shoot("mymod:arrow", owner_name, { x, y, z }, { dx, dy, dz }, { speed = 40, damage = 7, spread = 1 }) -> body
--   ranged.shoot_from_player("mymod:arrow", "Alex", { speed = 40 })    -- from the player's eye along where they look
--
-- Where it runs. Using an item is the player's game: it works out how long the bow was drawn, which ammo it takes, and tells
-- the world as plain text (engine.send_to_server("ranged:act", "bow bow arrow 0.85")). The world - the server, a host,
-- singleplayer - checks it (rate, ranges, that the item exists), takes the player's real eye and look from
-- engine.get_player_info, and makes the shot. No Lua ever travels. Ammo must be in the hotbar.
--
-- Settings: ranged.settings.act_rate (acts per second a player may make), eye_height, pickup_radius, max_speed, hit_radius.

ranged = ranged or {}
local R = ranged

R.settings = R.settings or {
    act_rate = 6,            -- a player's acts a second the world accepts
    eye_height = 1.62,
    max_speed = 90,          -- no shot is faster
    max_damage = 40,
    pickup_radius = 1.4,     -- a stuck arrow is picked up this close to a player
    pickup_delay = 0.6,      -- seconds after it sticks
    hit_radius = 0.5,        -- how close to a mob or a player centre a projectile must get
    draw_slow = true,        -- (reserved) drawing a bow slows the player
}
local S = R.settings

R.projectiles, R.throwables, R.ammo, R.bows, R.rods = {}, {}, {}, {}, {}

local floor, sqrt, max, min, random = math.floor, math.sqrt, math.max, math.min, math.random
local function clamp(v, lo, hi) return max(lo, min(hi, v)) end
local function authority() return not engine or not engine.is_authority or engine.is_authority() end
local function copy(t) local o = {} for k, v in pairs(t or {}) do o[k] = v end return o end
local function norm(x, y, z)
    local l = sqrt(x * x + y * y + z * z)
    if l < 1e-9 then return 0, 1, 0 end
    return x / l, y / l, z / l
end
local clock = 0               -- seconds, counted in on_update (a sandbox has no os.clock)

local function listpos(pos)
    if pos and pos.x then return { pos.x, pos.y, pos.z } end
    return pos
end
local function play(id, pos, gain, pitch)
    pos = listpos(pos)
    if id and sounds and sounds.has and sounds.has(id) then
        pcall(sounds.play, id, { pos = pos, gain = gain, pitch = pitch })
    end
end
local function puff(id, pos, amount)
    pos = listpos(pos)
    if id and particles and particles.emit then
        pcall(particles.emit, id, { pos = pos, amount = amount or 1, near = 48 })
    end
end

-- ===========================================================================
-- Telling a player's game something (plain text on "ranged:msg")
-- ===========================================================================
local handle_msg
local function tell(player, text)
    if engine.send_to_player and engine.send_to_player(player, "ranged:msg", text) then return end
    if engine.get_player_name and player == engine.get_player_name() and handle_msg then handle_msg(text) end
end

-- ===========================================================================
-- Who is where and which way they look (the world's own numbers)
-- ===========================================================================
local function pose(name, client_dir)
    local info = engine.get_player_info and engine.get_player_info(name)
    if not info then return nil end
    local lx, ly, lz
    if info.look then lx, ly, lz = info.look.x, info.look.y, info.look.z
    elseif client_dir then lx, ly, lz = client_dir[1], client_dir[2], client_dir[3] end
    if not lx then return nil end
    lx, ly, lz = norm(lx, ly, lz)
    return { x = info.x, y = info.y + S.eye_height, z = info.z, dx = lx, dy = ly, dz = lz, dim = info.dimension }
end

-- ===========================================================================
-- Projectiles
-- ===========================================================================
local visual_names = {}

local function find_target(b, def, x, y, z)
    local d = b.data
    local grace = b.age < 0.25
    local r = S.hit_radius + (def.radius or 0)
    for _, other in ipairs(entities.in_radius(x, y, z, r + 0.6)) do
        if other.name ~= "__item" and not visual_names[other.name] and other.damage and other.id ~= d.owner_id then
            -- the box of the mob: horizontal reach 'r' around its feet, from its feet to its head
            local ex, ey, ez = other:get_pos()
            local hb = other.hitbox or (other.def and other.def.hitbox) or {}
            local hh = (hb[2] or 1.0) + 0.1
            if (ex - x) ^ 2 + (ez - z) ^ 2 <= (r + (hb[1] or 0.4) / 2) ^ 2 and y >= ey - 0.15 and y <= ey + hh then
                return "entity", other
            end
        end
    end
    for _, p in ipairs(entities.get_players()) do
        if not (grace and p.name == d.owner) and p.name ~= nil then
            if (p.x - x) ^ 2 + (p.z - z) ^ 2 <= (r + 0.15) ^ 2 and y >= p.y - 0.2 and y <= p.y + 1.9 then
                if p.name ~= d.owner or b.age > 0.25 then return "player", p.name end
            end
        end
    end
end

local function impact(b, def, kind, target, x, y, z)
    local d = b.data
    local info = { pos = { x = x, y = y, z = z }, owner = d.owner, damage = d.damage, speed = d.speed }
    if kind == "entity" then
        if def.on_hit_entity and def.on_hit_entity(b, target, info) == false then return false end
        if (d.damage or 0) > 0 then target:damage(d.damage, d.owner) end
    else
        if def.on_hit_player and def.on_hit_player(b, target, info) == false then return false end
        if (d.damage or 0) > 0 and entities.damage_player then
            entities.damage_player(target, d.damage, def.reason or "projectile")
        end
    end
    play(def.hit_sound, info.pos, 1, 0.9 + random() * 0.2)
    puff(def.hit_particle, info.pos, 3)
    physics.body.remove(b)
    if def.on_remove then pcall(def.on_remove, b, "hit") end
    return true
end

local function flight_step(b, dt)
    local def = R.projectiles[b.type_name]
    local d = b.data
    if not def then physics.body.remove(b); return end
    local x, y, z = b.pos[1], b.pos[2] + b.h / 2, b.pos[3]
    local px, py, pz = d.px or x, d.py or y, d.pz or z
    local len = sqrt((x - px) ^ 2 + (y - py) ^ 2 + (z - pz) ^ 2)
    local n = max(1, math.ceil(len / 0.3))
    for i = 1, n do
        local t = i / n
        local sx, sy, sz = px + (x - px) * t, py + (y - py) * t, pz + (z - pz) * t
        local kind, target = find_target(b, def, sx, sy, sz)
        if kind and impact(b, def, kind, target, sx, sy, sz) then return end
    end
    d.px, d.py, d.pz = x, y, z
    if def.trail and random() < 0.5 then puff(def.trail, { x, y, z }, 1) end
    if def.on_step then pcall(def.on_step, b, dt) end
end

local function stick(b, def, speed)
    local d = b.data
    local vx, vy, vz = norm(d.dx or 0, d.dy or 0, d.dz or 0)
    b:set_pos(b.pos[1] + vx * 0.12, b.pos[2] + vy * 0.12, b.pos[3] + vz * 0.12)
    b:freeze()
    d.stuck = true
    d.stuck_at = clock
    b.lifetime = b.age + (def.stuck_lifetime or 60)
    b:set_saved(true)
    play(def.stick_sound, { b.pos[1], b.pos[2], b.pos[3] }, 0.8, 0.9 + random() * 0.3)
end

local function block_hit(b, axis, speed)
    local def = R.projectiles[b.type_name]
    local d = b.data
    if not def or d.stuck or speed < 1.5 then return end
    local vx, vy, vz = norm(d.dx or 0, d.dy or 0, d.dz or 0)
    local pos = { x = floor(b.pos[1] + vx * 0.3), y = floor(b.pos[2] + b.h / 2 + vy * 0.3), z = floor(b.pos[3] + vz * 0.3) }
    local info = { pos = { x = b.pos[1], y = b.pos[2], z = b.pos[3] }, owner = d.owner, damage = d.damage, speed = speed,
                   block = engine.get_block_name and engine.get_block_name(pos.x, pos.y, pos.z) }
    if def.on_hit_block and def.on_hit_block(b, pos, info) == false then return end
    if def.stick then
        stick(b, def, speed)
    else
        play(def.hit_sound, info.pos, 0.8, 0.9 + random() * 0.2)
        puff(def.hit_particle, info.pos, 4)
        physics.body.remove(b)
        if def.on_remove then pcall(def.on_remove, b, "hit") end
    end
end

-- Registers a kind of projectile. See the header of this file for the fields.
function R.register_projectile(name, def)
    if type(name) ~= "string" or type(def) ~= "table" then error("ranged.register_projectile(name, def)", 2) end
    def = copy(def)
    def.size = def.size or 0.2
    def.damage = def.damage or 0
    R.projectiles[name] = def
    local visual
    if type(def.entity) == "table" and entities and entities.register then
        visual = name .. "_visual"
        local e = copy(def.entity)
        e.hitbox = e.hitbox or { 0.2, 0.2 }
        e.health, e.gravity, e.collides, e.solid, e.knockback, e.despawn = 100, false, false, false, false, true
        e.on_punch = function() return true end
        e.on_save = function() return nil end
        entities.register(visual, e)
        visual_names[visual] = true
    elseif type(def.entity) == "string" then
        visual = def.entity
        visual_names[visual] = true
    end
    local body = {
        size = def.size, gravity = def.gravity or 20, drag = def.drag or 0.02, friction = def.friction or 6,
        bounce = def.bounce or 0, align = "velocity", entity_type = visual, lifetime = def.lifetime or 30,
        buoyancy = def.buoyancy or 0, fluid_drag = def.fluid_drag or 4,
        on_step = flight_step, on_hit = block_hit,
        on_remove = function(b, reason)
            if reason == "expired" and def.on_remove then pcall(def.on_remove, b, b.data.stuck and "stuck-expired" or "expired") end
            if b.entity and entities and entities.get then
                local en = entities.get(b.entity)
                if en then en:remove() end
            end
        end,
    }
    for _, k in ipairs({ "mass", "spin", "rolling", "radius" }) do if def[k] ~= nil then body[k] = def[k] end end
    physics.body.register(name, body)
end

-- ranged.shoot(name, owner, pos, dir [, opts]) -> body. opts: speed, damage, spread (degrees), owner_id
function R.shoot(name, owner, pos, dir, opts)
    opts = opts or {}
    local def = R.projectiles[name]
    if not def then error("ranged.shoot: no projectile called " .. tostring(name), 2) end
    local dx, dy, dz = norm(dir[1] or dir.x, dir[2] or dir.y, dir[3] or dir.z)
    local spread = (opts.spread or def.spread or 0)
    if spread > 0 then
        local a = math.rad(spread)
        dx, dy, dz = norm(dx + (random() - 0.5) * 2 * a, dy + (random() - 0.5) * 2 * a, dz + (random() - 0.5) * 2 * a)
    end
    local speed = clamp(opts.speed or def.speed or 20, 0.5, S.max_speed)
    local b, err = physics.body.spawn(name, {
        pos = { pos[1] or pos.x, (pos[2] or pos.y) - def.size / 2, pos[3] or pos.z },
        velocity = { dx * speed, dy * speed, dz * speed },
        dimension = opts.dimension, saved = false,
        data = { owner = owner, owner_id = opts.owner_id, damage = clamp(opts.damage or def.damage, 0, S.max_damage),
                 speed = speed, dx = dx, dy = dy, dz = dz },
    })
    if not b then return nil, err end
    b.yaw, b.pitch = math.atan(dz, dx) * 180 / math.pi, math.atan(dy, sqrt(dx * dx + dz * dz)) * 180 / math.pi
    b.rot_dirty = true
    return b
end

-- ranged.shoot_from_player(name, player [, opts]) -> body: from their eye, a little to the side and down, along their look
function R.shoot_from_player(name, player, opts)
    opts = opts or {}
    local p = pose(player, opts.dir)
    if not p then return nil, "unknown player" end
    local sx, sz = -p.dz, p.dx                       -- to their right, level
    local l = sqrt(sx * sx + sz * sz); if l > 1e-6 then sx, sz = sx / l, sz / l end
    local o = { p.x + p.dx * 0.5 - sx * 0.15, p.y - 0.15 + p.dy * 0.5, p.z + p.dz * 0.5 - sz * 0.15 }
    opts = copy(opts); opts.dimension = opts.dimension or p.dim
    return R.shoot(name, player, o, { p.dx, p.dy, p.dz }, opts)
end

-- ===========================================================================
-- Items: throwables, ammo, bows
-- ===========================================================================
function R.register_throwable(item, def)
    def = copy(def)
    if not def.projectile then error("ranged.register_throwable needs a projectile", 2) end
    def.speed = def.speed or 16
    def.cooldown = def.cooldown or 0.3
    def.consume = def.consume ~= false
    R.throwables[item] = def
    if engine.register_item_use then
        engine.register_item_use(item, function(pointed) return R._client_throw(item, pointed) end)
    end
end

function R.register_ammo(item, def)
    def = copy(def)
    if not def.projectile then error("ranged.register_ammo needs a projectile", 2) end
    def.damage = def.damage or 1
    R.ammo[item] = def
end

function R.register_bow(item, def)
    def = copy(def)
    def.ammo = def.ammo or { "arrow" }
    def.draw_time = def.draw_time or 1.0
    def.min_power = def.min_power or 0.12
    def.speed = def.speed or 55
    def.damage = def.damage or 6
    def.spread = def.spread or 3
    R.bows[item] = def
    if engine.register_item_release then
        engine.register_item_release(item, function(info) return R._client_release(item, info) end)
    end
end

-- ---- the player's game ------------------------------------------------------------------------
local function creative() return engine.is_creative and engine.is_creative() end

local function consume_slot(slot, item)
    if creative() or not (hotbar and hotbar.get_slot and hotbar.set_slot) then return end
    local name, count = hotbar.get_slot(slot)
    if name ~= item then return end
    if (count or 1) > 1 then hotbar.set_slot(slot, item, count - 1) else hotbar.set_slot(slot, "", 0) end
end

local function find_ammo(list)
    if not (hotbar and hotbar.get_slot) then return nil end
    for i = 1, (hotbar.get_size and hotbar.get_size() or 9) do
        local name, count = hotbar.get_slot(i)
        if name and name ~= "" and (count or 0) > 0 then
            for _, a in ipairs(list) do if a == name then return i, name end end
        end
    end
end

local function look_dir()
    local yaw, pitch = 0, 0
    if engine.get_player_look then yaw, pitch = engine.get_player_look() end
    yaw, pitch = math.rad(yaw or 0), math.rad(pitch or 0)
    return { math.cos(yaw) * math.cos(pitch), math.sin(pitch), math.sin(yaw) * math.cos(pitch) }
end

local function send_act(text)
    if authority() then
        R._act(engine.get_player_name and engine.get_player_name() or "", text, look_dir())
    elseif engine.send_to_server then
        local d = look_dir()
        engine.send_to_server("ranged:act", string.format("%s %.3f %.3f %.3f", text, d[1], d[2], d[3]))
    end
end

local last_throw = {}
function R._client_throw(item, pointed)
    local def = R.throwables[item]
    if not def then return false end
    if pointed and pointed.repeat_click and not def.repeat_throw then return true end
    local now = clock
    if last_throw[item] and now - last_throw[item] < def.cooldown then return true end
    last_throw[item] = now
    send_act("throw " .. item)
    if def.consume and pointed then consume_slot(pointed.slot, item) end
    return true
end

function R.draw_fraction(bow_item)
    local def = R.bows[bow_item]
    local held = engine.get_item_hold and engine.get_item_hold() or 0
    return def and clamp(held / def.draw_time, 0, 1) or 0
end

function R._client_release(item, info)
    local def = R.bows[item]
    if not def or info.cancelled then return end
    local power = clamp(info.held / def.draw_time, 0, 1)
    if power < def.min_power then return end
    local slot, ammo = find_ammo(def.ammo)
    if not slot then
        if creative() then ammo = def.ammo[1] else return end
    end
    send_act(string.format("bow %s %s %.3f", item, ammo, power))
    if slot then consume_slot(slot, ammo) end
end

-- ---- the world: what players' games ask for ------------------------------------------------------
local acts, cooldown = {}, {}
local function allowed(player, key, cd)
    local a = acts[player] or { tokens = S.act_rate * 2, at = clock }
    a.tokens = min(S.act_rate * 2, a.tokens + (clock - a.at) * S.act_rate); a.at = clock
    acts[player] = a
    if a.tokens < 1 then return false end
    if key and cd then
        local k = player .. "|" .. key
        if cooldown[k] and clock - cooldown[k] < cd then return false end
        cooldown[k] = clock
    end
    a.tokens = a.tokens - 1
    return true
end

local bobbers = {}            -- player -> body
local do_rod

-- text: "throw item" | "bow bow ammo power" | "rod item" | "rodcancel"; dir = the look the player's game saw
function R._act(player, text, dir)
    local kind, a, b, c = text:match("^(%a+) ?(%S*) ?(%S*) ?(%S*)")
    if kind == "throw" then
        local def = R.throwables[a]
        if def and allowed(player, a, def.cooldown * 0.8) then
            R.shoot_from_player(def.projectile, player, { speed = def.speed, damage = def.damage, spread = def.spread, dir = dir })
            play(def.sound, nil, 1, 0.9 + random() * 0.2)
        end
    elseif kind == "bow" then
        local bow, ammo, power = R.bows[a], R.ammo[b], tonumber(c)
        if bow and ammo and power then
            local listed = false
            for _, n in ipairs(bow.ammo) do if n == b then listed = true end end
            power = clamp(power, 0, 1)
            if listed and power >= bow.min_power and allowed(player, a, bow.draw_time * 0.35 * power) then
                local speed = bow.speed * (0.25 + 0.75 * power) * (ammo.speed or 1)
                local crit = power >= 0.97
                local damage = bow.damage * (0.3 + 0.7 * power) * ammo.damage * (crit and 1.3 or 1)
                local shot = R.shoot_from_player(ammo.projectile, player,
                    { speed = speed, damage = damage, spread = bow.spread * (1 - power) + 0.3, dir = dir })
                if shot then
                    if bow.on_shoot then pcall(bow.on_shoot, player, shot, power) end
                    play(bow.sound, { shot.pos[1], shot.pos[2], shot.pos[3] }, 0.5 + 0.5 * power, 0.9 + power * 0.3)
                end
            end
        end
    elseif kind == "rod" then
        local rod = R.rods[a]
        if rod and allowed(player, a, 0.35) then do_rod(player, a, rod, dir) end
    elseif kind == "rodcancel" then
        local bob = bobbers[player]
        if bob then physics.body.remove(bob); bobbers[player] = nil end
    end
end

local previous_mod_message = on_mod_message
function on_mod_message(name, channel, data, ...)
    if channel == "ranged:act" and authority() and type(data) == "string" and #data < 200 then
        local text, x, y, z = data:match("^(.-) (-?[%d%.e%-]+) (-?[%d%.e%-]+) (-?[%d%.e%-]+)$")
        if text then R._act(name, text, { tonumber(x) or 0, tonumber(y) or 0, tonumber(z) or 0 }) end
    end
    if previous_mod_message then return previous_mod_message(name, channel, data, ...) end
end

-- ===========================================================================
-- Fishing
-- ===========================================================================
-- ranged.register_rod(item, {
--     bobber = { entity = { model, texture, hitbox }, size = 0.25 },    -- looks of the float (or the same fields as a projectile)
--     cast_speed = 14,  max_line = 30,  wait = { 5, 25 } (seconds until a bite), bite_time = { 0.8, 1.6 },
--     lure = 0 (seconds knocked off the wait),  luck = 0 (for loot.fish),
--     loot = function(player, bobber) -> { { item, count }, ... }   (default: loot.fish)
--     line = "core_blocks:spark" (the particle along the line), splash = particle for bites, sound_* = sound event ids
--     on_catch = function(player, stacks) end, on_cast = function(player, bobber) end })
-- Using the rod casts. Using it again reels in: a catch if something bit, a mob or item that the hook caught is pulled in,
-- or just the line. Put the rod away (change slot) and the line comes in.
function R.register_rod(item, def)
    def = copy(def)
    def.cast_speed = def.cast_speed or 14
    def.max_line = def.max_line or 30
    def.wait = def.wait or { 5, 25 }
    def.bite_time = def.bite_time or { 0.8, 1.6 }
    def.lure = def.lure or 0
    def.luck = def.luck or 0
    R.rods[item] = def
    local bdef = copy(def.bobber or {})
    bdef.size = bdef.size or 0.22
    bdef.stick = false
    local kind = item .. "_bobber"
    local visual
    if type(bdef.entity) == "table" and entities and entities.register then
        visual = kind .. "_visual"
        local e = copy(bdef.entity)
        e.hitbox = e.hitbox or { 0.2, 0.2 }
        e.health, e.gravity, e.collides, e.solid, e.knockback, e.despawn = 100, false, false, false, false, true
        e.on_punch = function() return true end
        e.on_save = function() return nil end
        entities.register(visual, e)
        visual_names[visual] = true
    end
    def._kind = kind
    physics.body.register(kind, {
        size = bdef.size, gravity = 18, drag = 0.4, friction = 7, bounce = 0, buoyancy = 1.6, fluid_drag = 7,
        entity_type = visual, lifetime = 600,
        on_step = function(b, dt) R._bobber_step(b, dt, def) end,
        on_remove = function(b)
            if b.entity and entities and entities.get then
                local en = entities.get(b.entity)
                if en then en:remove() end
            end
        end,
    })
    if engine.register_item_use then
        engine.register_item_use(item, function(pointed)
            if pointed and pointed.repeat_click then return true end
            send_act("rod " .. item)
            return true
        end)
    end
    R._rod_items[item] = true
end
R._rod_items = {}

local function roll(a, b) return a + random() * (b - a) end

function R._bobber_step(b, dt, def)
    local d = b.data
    local owner = d.owner
    local info = owner and engine.get_player_info and engine.get_player_info(owner)
    if not info then physics.body.remove(b); bobbers[owner or ""] = nil; return end
    local ex, ey, ez = info.x, info.y + S.eye_height, info.z
    local bx, by, bz = b.pos[1], b.pos[2], b.pos[3]
    local dist = sqrt((ex - bx) ^ 2 + (ey - by) ^ 2 + (ez - bz) ^ 2)
    if dist > def.max_line then
        play(def.sound_snap, { bx, by, bz })
        physics.body.remove(b); bobbers[owner] = nil
        tell(owner, "rod in")
        return
    end
    -- the line
    d.line_t = (d.line_t or 0) - dt
    if d.line_t <= 0 and def.line then
        d.line_t = 0.12
        local n = max(2, floor(dist / 1.2))
        for i = 1, n do
            local t = i / (n + 1)
            -- sag: the line hangs a little in the middle
            puff(def.line, { ex + (bx - ex) * t, ey - 0.4 + (by - ey + 0.4) * t - math.sin(t * math.pi) * 0.25 * min(1, dist / 8), ez + (bz - ez) * t }, 1)
        end
    end
    -- hooked something: ride with it
    if d.hooked then
        local target = entities.get(d.hooked)
        if target then
            local tx, ty, tz = target:get_pos()
            b:set_pos(tx, ty + 0.6, tz); b:set_velocity(0, 0, 0)
        else d.hooked = nil end
        return
    end
    if b.submerged > 0.05 then
        d.dry = 0
        -- waiting for a bite (the float bobs at the surface, so a moment out of the water does not count)
        if not d.wait_left and not d.bite_left then
            d.wait_left = max(1.5, roll(def.wait[1], def.wait[2]) - def.lure)
        end
        if d.wait_left then
            d.wait_left = d.wait_left - dt
            if d.wait_left <= 0 then
                d.wait_left = nil
                d.bite_left = roll(def.bite_time[1], def.bite_time[2])
                b:add_velocity(0, -3.5, 0)
                puff(def.splash, { bx, by + 0.1, bz }, 6)
                play(def.sound_bite, { bx, by, bz }, 0.8, 0.9 + random() * 0.2)
                tell(owner, "bite")
            end
        elseif d.bite_left then
            d.bite_left = d.bite_left - dt
            if random() < 0.15 then b:add_velocity((random() - 0.5) * 0.6, -0.8, (random() - 0.5) * 0.6) end
            if d.bite_left <= 0 then d.bite_left = nil end        -- it got away; the wait starts over
        end
    else
        d.dry = (d.dry or 0) + dt
        if d.dry > 0.6 then d.wait_left, d.bite_left = nil, nil end
        -- a mob under the hook gets caught (while it flies or lies there)
        for _, other in ipairs(entities.in_radius(bx, by, bz, 0.7)) do
            if other.name ~= "__item" and not visual_names[other.name] and other.damage and other.id ~= d.owner_id then
                d.hooked = other.id
                break
            end
        end
    end
end

do_rod = function(player, item, def, dir)
    local bob = bobbers[player]
    if bob and physics.body.get(bob.id) == bob then
        -- reel in
        local d = bob.data
        local bx, by, bz = bob.pos[1], bob.pos[2], bob.pos[3]
        local info = engine.get_player_info(player)
        if d.bite_left and info then
            local stacks
            if def.loot then stacks = def.loot(player, bob) elseif loot and loot.fish then stacks = loot.fish({ luck = def.luck }) end
            for _, s in ipairs(stacks or {}) do
                local id = entities.drop_item(s.item, s.count or 1, bx, by + 0.3, bz)
                local e = id and entities.get(id)
                if e then
                    local vx, vy, vz = info.x - bx, (info.y + 1.0) - by, info.z - bz
                    local l = sqrt(vx * vx + vz * vz)
                    e:set_velocity(vx / max(l, 0.1) * min(7, l * 1.4 + 2), 6 + vy * 0.4, vz / max(l, 0.1) * min(7, l * 1.4 + 2))
                end
            end
            puff(def.splash, { bx, by + 0.1, bz }, 10)
            play(def.sound_catch, { bx, by, bz })
            if def.on_catch then pcall(def.on_catch, player, stacks) end
        elseif d.hooked and info then
            local target = entities.get(d.hooked)
            if target then
                local tx, ty, tz = target:get_pos()
                local vx, vy, vz = info.x - tx, info.y - ty, info.z - tz
                local l = max(0.5, sqrt(vx * vx + vy * vy + vz * vz))
                target:set_velocity(vx / l * 9, 5 + vy / l * 3, vz / l * 9)
            end
        end
        play(def.sound_reel, { bx, by, bz })
        physics.body.remove(bob); bobbers[player] = nil
        tell(player, "rod in")
        return
    end
    -- cast
    local p = pose(player, dir)
    if not p then return end
    local b = physics.body.spawn(def._kind, {
        pos = { p.x + p.dx * 0.6, p.y - 0.2, p.z + p.dz * 0.6 },
        velocity = { p.dx * def.cast_speed, p.dy * def.cast_speed + 2, p.dz * def.cast_speed },
        dimension = p.dim, saved = false,
        data = { owner = player },
    })
    if b then
        bobbers[player] = b
        play(def.sound_cast, { p.x, p.y, p.z }, 1, 0.9 + random() * 0.2)
        if def.on_cast then pcall(def.on_cast, player, b) end
        tell(player, "rod out")
    end
end

function R.get_bobber(player) return bobbers[player] end

-- ===========================================================================
-- The player's game: messages from the world, the bow's draw bar, the rod put away
-- ===========================================================================
local rod_out = nil           -- the rod item whose line is out (this player's game)

handle_msg = function(text)
    local kind, rest = text:match("^(%a+) ?(.*)$")
    if kind == "give" then
        local item, count = rest:match("^(%S+) (%d+)$")
        if item and not creative() and engine.give_item then engine.give_item(item, tonumber(count)) end
    elseif kind == "rod" then
        if rest:sub(1, 3) == "out" then
            local active = hotbar and hotbar.get_active_slot and select(1, hotbar.get_slot(hotbar.get_active_slot()))
            rod_out = active
        else rod_out = nil end
    elseif kind == "bite" then
        if hud and hud.show_here then
            hud.show_here("ranged:bite", { type = "actionbar", text = "Something bit!", duration = 1.2, position = "bottom" })
        end
    end
end

local previous_server_message = on_server_message
function on_server_message(channel, data, ...)
    if channel == "ranged:msg" and type(data) == "string" then handle_msg(data) end
    if previous_server_message then return previous_server_message(channel, data, ...) end
end

-- ---- stuck arrows are picked up where the world is decided ----------------------------------------
local pick_t = 0
local function pickups(dt)
    pick_t = pick_t - dt
    if pick_t > 0 then return end
    pick_t = 0.25
    local players = entities.get_players()
    if #players == 0 then return end
    for _, b in ipairs(physics.body.list(function(x) return x.data and x.data.stuck end)) do
        local def = R.projectiles[b.type_name]
        if def and def.pickup and clock - (b.data.stuck_at or 0) >= S.pickup_delay then
            for _, p in ipairs(players) do
                if (p.x - b.pos[1]) ^ 2 + (p.y + 0.9 - b.pos[2]) ^ 2 + (p.z - b.pos[3]) ^ 2 <= S.pickup_radius ^ 2 then
                    tell(p.name, "give " .. def.pickup .. " 1")
                    play(def.pickup_sound, { b.pos[1], b.pos[2], b.pos[3] }, 0.6, 1.2)
                    physics.body.remove(b)
                    if def.on_remove then pcall(def.on_remove, b, "picked-up") end
                    break
                end
            end
        end
    end
end

-- draw bar (a hud piece in this player's game only)
if hud and hud.register_type then
    hud.register_type("ranged_draw", {
        size = function(p, ctx) return 90, 7 end,
        draw = function(p, x, y, w, h, ctx)
            ui.draw_rounded_rect(x, y, w, h, 3, 0, 0, 0, 0.55 * ctx.alpha)
            local f = clamp(tonumber(p.progress) or 0, 0, 1)
            if f > 0 then
                local r, g, bl = 0.9, 0.85, 0.3
                if f >= 0.97 then r, g, bl = 0.5, 1, 0.45 end
                ui.draw_rounded_rect(x + 1, y + 1, max(3, (w - 2) * f), h - 2, 2, r, g, bl, ctx.alpha)
            end
        end,
    })
end

local drawing = false
local previous_update = on_update
function on_update(dt, ...)
    clock = clock + dt
    if authority() then pickups(dt) end
    -- the player's game: a bar while a bow is drawn, the line in when the rod is put away
    if hotbar and hotbar.get_active_slot and hud and hud.show_here then
        local active = hotbar.get_slot(hotbar.get_active_slot())
        local hold = engine.get_item_hold and engine.get_item_hold() or 0
        if R.bows[active] and hold > 0.05 then
            local f = R.draw_fraction(active)
            if f >= R.bows[active].min_power then
                if not drawing then
                    hud.show_here("ranged:draw", { type = "ranged_draw", progress = f, position = "center", order = 5 })
                    drawing = true
                else
                    hud.update_here("ranged:draw", { progress = f })     -- (show_here again would restart the fade-in)
                end
            end
        elseif drawing then
            hud.hide_here("ranged:draw"); drawing = false
        end
        if rod_out and active ~= rod_out then
            rod_out = nil
            if authority() then R._act(engine.get_player_name(), "rodcancel", nil)
            elseif engine.send_to_server then engine.send_to_server("ranged:act", "rodcancel 0 0 0") end
        end
    end
    if previous_update then return previous_update(dt, ...) end
end
