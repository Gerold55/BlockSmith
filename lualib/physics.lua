-- SPDX-License-Identifier: LGPL-2.1-or-later
-- Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
-- physics.lua: free physical bodies for mods (thrown props, rolling barrels, falling debris, bouncing balls...).
--
-- A body is a box with a position, a velocity and some material numbers. The engine moves it through the real
-- blocks (slabs, stairs, doors and water included - the same collision the mobs and the player use). It is plain
-- data: draw it with an entity (`entity = id` keeps one in step), particles, or nothing at all (a trigger).
--
--   physics.move(pos, size, delta [, opts])      one-off: move a box through the blocks, no body kept
--   physics.body.create{ ... } -> body           a body that moves by itself (see below)
--   physics.body.get(id)  .list([filter])  .remove(id)  .count()
--   body:set_velocity(x,y,z)  body:add_velocity(x,y,z)  body:set_pos(x,y,z)  body:get_pos()  body:wake()  body:remove()
--
-- Definition fields (all optional except pos):
--   pos = {x,y,z}  (feet, middle of the box)     size = {w, h} or one number (a cube)       dimension = "overworld"
--   velocity = {x,y,z}      gravity = 24 (blocks/s^2; 0 floats; negative rises)      drag = 0.1 (air, per second)
--   friction = 8 (on the ground, per second)     bounce = 0 (0 dead .. 1 perfect)      step_height = 0 (ledge it climbs)
--   buoyancy = 0 (>0 floats in fluid: 1 = floats up, 0.5 = sinks slowly)     fluid_drag = 3
--   lifetime = seconds (removed after; nil = forever)    entity = id (an entity that follows the body)
--   data = {}  (yours)
--   on_step(body, dt)  on_hit(body, axis, speed)  on_land(body, speed)  on_sleep(body)  on_remove(body, reason)
--       axis is "x", "y" or "z"; speed is how fast it was going into the wall (before bouncing).
--
-- Bodies hitting bodies (off by default - it costs a little):
--   collide = true      this body bumps into other bodies that also have collide = true (same dimension)
--   mass = 1            heavier bodies push lighter ones; a 10-mass crate barely notices a 1-mass ball
--   on_collide(body, other, speed)   speed = how fast they were closing; either body may be the one that gets it
--   Bounciness between two bodies is the average of their two `bounce` values.
--
-- Friction between bodies (on by default for bodies that collide):
--   grip = 0.5          how rough the body's surface is (0 = ice, 1 = rubber). Two touching bodies use the square root of the two
--                       values (Coulomb friction): a crate pushed along another crate, or a body sliding down one, is slowed, and
--                       a stack of crates no longer slides apart. A sleeping or frozen body is a wall with full grip.
--   (`friction` above is something else: how fast the body slows on the GROUND.)
--
-- Tumbling (rotation that reacts to what happens to the body; off by default):
--   tumble = 1          0 = rotation only does what you set (spin, align, rolling); >0 = hits and rubbing turn the body: it lands on an
--                       edge and topples, scrapes along a wall and spins, is knocked by another body off its middle, and comes to rest
--                       lying flat (pitch and roll settle to the nearest quarter turn: half turns for a box that is not a cube).
--                       The number scales how lively it is (0.5 = heavy, stiff; 2 = bouncy and wild).
--                       The COLLISION shape stays an upright box (w x h): the turning is physically driven but what the world sees
--                       is the box, so it suits cubes and crates best. Use align / rolling for arrows and balls.
--   body:get_spin()  body:add_spin(pitch, yaw, roll)  and  physics.add_world_spin(body, wx, wy, wz)  (radians a second about world axes)
--
-- Rotation (degrees; yaw 0 faces +x, like entities). The numbers are kept on the body and pushed to its entity:
--   yaw, pitch, roll = 0     spin = {pitch, yaw, roll} degrees per second      spin_drag = 1 (spin lost per second)
--   align = "velocity"       the body points along where it is going (arrows, darts, bullets)
--   rolling = true           on the ground it turns around as it moves (balls, barrels): `radius` = size/2 by default
--   body:set_rotation(pitch, yaw, roll)  body:get_rotation()  body:set_spin(pitch, yaw, roll)
--   body:set_saved(true|false)   switch saving on or off for a spawned body (an arrow is only worth saving once it sticks)
--   body:freeze() / body:unfreeze() / body.frozen   a frozen body is pinned in place (an arrow stuck in a wall): it costs nothing,
--       gravity and floors no longer matter, other bodies bounce off it; on_step is not called. It is saved as frozen.
--
-- Bodies that are kept in the world save (so they are still there after a restart):
--   physics.body.register("mymod:crate", { size = 0.8, mass = 4, collide = true, data = {...}, on_hit = ... })
--   local b = physics.body.spawn("mymod:crate", { pos = {x, y, z}, velocity = {...} })     -- saved = true unless you say no
--   physics.body.get(id) / list() as before. A registered type's functions are looked up by name when the world
--   loads, so the saved copy gets its callbacks back; `data` must be plain (numbers, strings, booleans, lists, tables).
--   Saved bodies are written every 10 seconds and when they stop moving, and read when the first update runs.
--   Bodies from physics.body.create{...} are NOT saved (a function cannot be written to disk).
--
-- Bodies run where the game rules run (a server, hosting, singleplayer); in a joined player's game nothing moves.
-- A body that rests on the ground stops costing anything (it "sleeps") until something moves it or the floor changes.
-- Limits: 500 bodies at once (200 of them can collide); a step is at most 0.05 s.

local physics = {}
local body_mt = {}
body_mt.__index = body_mt

local MAX_BODIES = 500
local MAX_SPIN = 1080               -- degrees a second, any axis
local MAX_STEP = 0.05
local SLEEP_SPEED = 0.08          -- slower than this for SLEEP_TIME on the ground: sleep
local SLEEP_TIME = 0.5
local RECHECK = 0.5               -- a sleeping body looks again at its floor this often

local MAX_COLLIDERS = 200
local CELL = 2                -- body-to-body broad phase grid size (blocks)

local bodies, order, next_id, count = {}, {}, 1, 0
local collide_count = 0
local dirty = false           -- something saved changed since the last write
local clock = 0

local function authority()
    return not engine or not engine.is_authority or engine.is_authority()
end

local function num(v, lo, hi, default)
    if type(v) ~= "number" or v ~= v or v == math.huge or v == -math.huge then return default end
    if v < lo then return lo elseif v > hi then return hi end
    return v
end

local function vec(t, default)
    if type(t) ~= "table" then return { default or 0, default or 0, default or 0 } end
    local x = t.x or t[1]
    local y = t.y or t[2]
    local z = t.z or t[3]
    return { num(x, -1e7, 1e7, 0), num(y, -1e7, 1e7, 0), num(z, -1e7, 1e7, 0) }
end

local function move_box(dim, x, y, z, w, h, dx, dy, dz, step)
    if not (entities and entities.move_box) then error("physics: the engine has no entities.move_box") end
    return entities.move_box(dim, x, y, z, w, h, dx, dy, dz, step)
end

-- One-off move. size = {w, h} or a number. Returns a table:
--   { pos = {x,y,z}, hit = {x=,y=,z=}, on_ground = bool, submerged = 0..1, unloaded = bool }
function physics.move(pos, size, delta, opts)
    opts = opts or {}
    local p, d = vec(pos), vec(delta)
    local w, h
    if type(size) == "table" then w, h = size[1] or size.w or size.width, size[2] or size.h or size.height else w, h = size, size end
    w, h = num(w, 0.05, 16, 0.5), num(h, 0.05, 16, 0.5)
    local nx, ny, nz, hx, hy, hz, ground, sub, unloaded =
        move_box(opts.dimension, p[1], p[2], p[3], w, h, d[1], d[2], d[3], num(opts.step_height, 0, 1.5, 0))
    return { pos = { nx, ny, nz }, hit = { x = hx, y = hy, z = hz }, on_ground = ground, submerged = sub, unloaded = unloaded }
end

physics.body = {}
local B = physics.body

function B.create(def)
    if type(def) ~= "table" then error("physics.body.create needs a table", 2) end
    if count >= MAX_BODIES then return nil, "too many bodies (" .. MAX_BODIES .. ")" end
    local size = def.size
    local w, h
    if type(size) == "number" then w, h = size, size
    elseif type(size) == "table" then w, h = size[1] or size.w or size.width, size[2] or size.h or size.height
    else w, h = 0.5, 0.5 end
    if def.collide and collide_count >= MAX_COLLIDERS then return nil, "too many colliding bodies (" .. MAX_COLLIDERS .. ")" end
    local b = setmetatable({
        id = next_id,
        pos = vec(def.pos),
        velocity = vec(def.velocity),
        w = num(w, 0.05, 16, 0.5), h = num(h, 0.05, 16, 0.5),
        dimension = type(def.dimension) == "string" and def.dimension or nil,
        gravity = num(def.gravity, -200, 200, 24),
        drag = num(def.drag, 0, 100, 0.1),
        friction = num(def.friction, 0, 200, 8),
        bounce = num(def.bounce, 0, 1, 0),
        step_height = num(def.step_height, 0, 1.5, 0),
        buoyancy = num(def.buoyancy, -10, 10, 0),
        fluid_drag = num(def.fluid_drag, 0, 100, 3),
        lifetime = def.lifetime and num(def.lifetime, 0.05, 1e7, nil) or nil,
        entity = def.entity,
        data = type(def.data) == "table" and def.data or {},
        mass = num(def.mass, 0.01, 1e6, 1),
        collide = def.collide == true,
        yaw = num(def.yaw, -1e6, 1e6, 0), pitch = num(def.pitch, -1e6, 1e6, 0), roll = num(def.roll, -1e6, 1e6, 0),
        spin = vec(def.spin), spin_drag = num(def.spin_drag, 0, 100, 1),
        align = def.align == "velocity" and "velocity" or nil,
        rolling = def.rolling == true,
        grip = num(def.grip, 0, 4, 0.5), tumble = num(def.tumble, 0, 10, 0),
        radius = num(def.radius, 0.01, 8, nil) or num(w, 0.05, 16, 0.5) / 2,
        type_name = type(def.type_name) == "string" and def.type_name or nil,
        saved = def.saved == true,
        frozen = def.frozen == true,
        on_collide = type(def.on_collide) == "function" and def.on_collide or nil,
        on_step = type(def.on_step) == "function" and def.on_step or nil,
        on_hit = type(def.on_hit) == "function" and def.on_hit or nil,
        on_land = type(def.on_land) == "function" and def.on_land or nil,
        on_sleep = type(def.on_sleep) == "function" and def.on_sleep or nil,
        on_remove = type(def.on_remove) == "function" and def.on_remove or nil,
        age = 0, still = 0, asleep = false, recheck = 0, on_ground = false, submerged = 0,
    }, body_mt)
    next_id = next_id + 1
    bodies[b.id] = b
    order[#order + 1] = b.id
    count = count + 1
    if b.collide then collide_count = collide_count + 1 end
    if b.saved then dirty = true end
    return b
end

function B.get(id) return bodies[id] end
function B.count() return count end
function B.list(filter)
    local out = {}
    for _, id in ipairs(order) do
        local b = bodies[id]
        if b and (not filter or filter(b)) then out[#out + 1] = b end
    end
    return out
end

local function drop(b, reason)
    if not bodies[b.id] then return end
    bodies[b.id] = nil
    count = count - 1
    if b.collide then collide_count = collide_count - 1 end
    if b.saved then dirty = true end
    if b.on_remove then pcall(b.on_remove, b, reason or "removed") end
end
function B.remove(id)
    local b = type(id) == "table" and id or bodies[id]
    if b then drop(b, "removed") end
end
function B.clear() for _, b in pairs(bodies) do drop(b, "cleared") end end

function body_mt:get_pos() return self.pos[1], self.pos[2], self.pos[3] end
function body_mt:set_pos(x, y, z)
    self.pos = vec({ x, y, z }); self:wake()
end
function body_mt:get_velocity() return self.velocity[1], self.velocity[2], self.velocity[3] end
function body_mt:set_velocity(x, y, z)
    self.velocity = vec({ x, y, z }); self:wake()
end
function body_mt:add_velocity(x, y, z)
    local v = vec({ x, y, z })
    self.velocity = { self.velocity[1] + v[1], self.velocity[2] + v[2], self.velocity[3] + v[3] }
    self:wake()
end
function body_mt:wake() self.asleep = false; self.still = 0 end
function body_mt:set_saved(on)          -- keep this body in the world save from now on (needs a registered type)
    self.saved = on == true and self.type_name ~= nil; dirty = true
end
function body_mt:freeze()
    self.frozen = true; self.velocity = { 0, 0, 0 }; self.spin = { 0, 0, 0 }; self.rot_dirty = true
    if self.saved then dirty = true end
end
function body_mt:unfreeze() self.frozen = false; self:wake(); if self.saved then dirty = true end end
function body_mt:set_rotation(pitch, yaw, roll)
    self.pitch, self.yaw, self.roll = num(pitch, -1e6, 1e6, 0), num(yaw, -1e6, 1e6, 0), num(roll, -1e6, 1e6, 0)
    self.rot_dirty = true
end
function body_mt:get_rotation() return self.pitch, self.yaw, self.roll end
function body_mt:get_spin() return self.spin[1], self.spin[2], self.spin[3] end
function body_mt:add_spin(pitch, yaw, roll)
    local d = vec({ pitch, yaw, roll })
    for i = 1, 3 do self.spin[i] = math.max(-MAX_SPIN, math.min(MAX_SPIN, self.spin[i] + d[i])) end
    self.rot_dirty = true; self:wake()
end
function body_mt:set_spin(pitch, yaw, roll)
    self.spin = vec({ pitch, yaw, roll }); self:wake()
end
function body_mt:remove() drop(self, "removed") end
function body_mt:is_asleep() return self.asleep end

local AXES = { "x", "y", "z" }
local DEG = 180 / math.pi

-- Adds an angular velocity given about the WORLD axes (radians a second). The body's pitch turns about its sideways axis
-- and roll about its forward axis (yaw 0 faces +x), so the world vector is rotated by the body's yaw first.
local function add_world_spin(b, wx, wy, wz)
    local yaw = b.yaw / DEG
    local fx, fz = math.cos(yaw), math.sin(yaw)
    local fwd = wx * fx + wz * fz                  -- about the forward axis -> roll
    local side = -wx * fz + wz * fx                -- about the sideways axis -> pitch (turning forward is negative side)
    local sp = b.spin
    sp[1] = math.max(-MAX_SPIN, math.min(MAX_SPIN, sp[1] - side * DEG))
    sp[2] = math.max(-MAX_SPIN, math.min(MAX_SPIN, sp[2] + wy * DEG))
    sp[3] = math.max(-MAX_SPIN, math.min(MAX_SPIN, sp[3] + fwd * DEG))
    b.rot_dirty = true
    b:wake()
end
physics.add_world_spin = add_world_spin

-- A tumbling body lying on the ground eases to the nearest flat position and stops turning.
local function settle(b, dt)
    local s = b.spin
    local k = math.max(0, 1 - 5 * b.spin_drag * dt)
    s[1], s[3] = s[1] * k, s[3] * k
    if math.abs(s[1]) > 90 or math.abs(s[3]) > 90 then return end       -- still going over: let it
    local quarter = math.abs(b.w - b.h) < 0.05 and 90 or 180
    local done = true
    for _, key in ipairs({ "pitch", "roll" }) do
        local a = b[key] % 360
        local target = math.floor(a / quarter + 0.5) * quarter
        local d = target - a
        if math.abs(d) < 0.25 then a = target % 360 else a = a + d * math.min(1, 8 * dt); done = false end
        b[key] = a
    end
    if done then s[1], s[3] = 0, 0 end
    b.rot_dirty = true
end

-- Turns the body: aligned with its flight, rolling along the ground, or just spinning.
local function update_rotation(b, dt)
    local v = b.velocity
    if b.align == "velocity" then
        local hs = math.sqrt(v[1] * v[1] + v[3] * v[3])
        if hs * hs + v[2] * v[2] > 0.09 then
            b.yaw, b.pitch = math.atan(v[3], v[1]) * DEG, math.atan(v[2], hs) * DEG
            b.rot_dirty = true
        end
        return
    end
    if b.rolling and b.on_ground then
        local hs = math.sqrt(v[1] * v[1] + v[3] * v[3])
        if hs > 0.05 then
            b.yaw = math.atan(v[3], v[1]) * DEG
            b.pitch = (b.pitch + hs * dt / b.radius * DEG) % 360
            b.rot_dirty = true
        end
    end
    local s = b.spin
    if b.tumble > 0 and b.on_ground and (math.abs(b.velocity[1]) < 3 and math.abs(b.velocity[3]) < 3) then
        settle(b, dt)
    end
    if s[1] ~= 0 or s[2] ~= 0 or s[3] ~= 0 then
        local k = math.max(0, 1 - b.spin_drag * dt)
        for i = 1, 3 do
            s[i] = s[i] * k
            if math.abs(s[i]) < 0.5 then s[i] = 0 end
        end
        b.pitch = (b.pitch + s[1] * dt) % 360
        b.yaw = (b.yaw + s[2] * dt) % 360
        b.roll = (b.roll + s[3] * dt) % 360
        b.rot_dirty = true
    end
end

local function step_body(b, dt)
    b.age = b.age + dt
    if b.lifetime and b.age >= b.lifetime then drop(b, "expired"); return end
    if b.frozen then
        if b.rot_dirty and b.entity and entities and entities.get then
            local e = entities.get(b.entity)
            if e then
                b.rot_dirty = false
                e:set_pos(b.pos[1], b.pos[2], b.pos[3]); e:set_yaw(b.yaw); e:set_rotation(b.pitch, b.roll)
            else b.entity = nil end
        end
        return
    end

    if b.asleep then
        b.recheck = b.recheck - dt
        if b.recheck > 0 then return end
        b.recheck = RECHECK
        -- Is the floor still there?
        local _, _, _, _, _, _, ground = move_box(b.dimension, b.pos[1], b.pos[2], b.pos[3], b.w, b.h, 0, -0.05, 0, 0)
        if ground then return end
        b:wake()
    end

    local v = b.velocity
    -- forces
    local g = b.gravity
    local drag = b.drag
    if b.submerged > 0 then
        g = g * (1 - b.buoyancy * b.submerged * 1.5)
        drag = drag + b.fluid_drag * b.submerged
    end
    v[2] = v[2] - g * dt
    local k = math.max(0, 1 - drag * dt)
    v[1], v[2], v[3] = v[1] * k, v[2] * k, v[3] * k
    if b.on_ground then
        local f = math.max(0, 1 - b.friction * dt)
        v[1], v[3] = v[1] * f, v[3] * f
    end
    for i = 1, 3 do v[i] = num(v[i], -100, 100, 0) end

    local pre = { v[1], v[2], v[3] }
    local nx, ny, nz, hx, hy, hz, ground, sub, unloaded = move_box(
        b.dimension, b.pos[1], b.pos[2], b.pos[3], b.w, b.h, v[1] * dt, v[2] * dt, v[3] * dt, b.step_height)
    if unloaded then return end           -- its chunk is not loaded: frozen, like mobs
    b.pos[1], b.pos[2], b.pos[3] = nx, ny, nz
    b.submerged = sub

    local hits = { hx, hy, hz }
    local landed = false
    for i = 1, 3 do
        if hits[i] then
            local into = math.abs(pre[i])
            if i == 2 and pre[2] < 0 then landed = into > 0.5 and not b.on_ground end
            if b.bounce > 0 and into > 1.0 and not (i == 2 and b.on_ground and into < 3) then v[i] = -pre[i] * b.bounce else v[i] = 0 end
            if b.on_hit and into > 0.01 then pcall(b.on_hit, b, AXES[i], into) end
            if b.tumble > 0 and into > 0.5 and not (i == 2 and b.on_ground) then   -- (resting on the floor is not an impact)
                -- what a real box does: rubbing along the surface rolls it, and the impact knocks it off its middle
                local n = { 0, 0, 0 }
                n[i] = pre[i] > 0 and -1 or 1
                local t = { pre[1], pre[2], pre[3] }
                t[i] = 0
                local k = b.tumble * (0.3 + 0.4 * math.min(1, b.grip)) / b.radius
                add_world_spin(b, (n[2] * t[3] - n[3] * t[2]) * k, (n[3] * t[1] - n[1] * t[3]) * k, (n[1] * t[2] - n[2] * t[1]) * k)
                local wob = b.tumble * math.min(into, 20) * 0.2 / b.radius
                add_world_spin(b, (math.random() - 0.5) * wob, 0, (math.random() - 0.5) * wob)
            end
        end
    end
    local was_ground = b.on_ground
    b.on_ground = ground
    if ground and not was_ground and b.on_land then pcall(b.on_land, b, math.abs(pre[2])) end

    update_rotation(b, dt)
    if b.entity and entities and entities.get then
        local e = entities.get(b.entity)
        if e then
            e:set_pos(nx, ny, nz)
            if b.rot_dirty then
                b.rot_dirty = false
                e:set_yaw(b.yaw)
                e:set_rotation(b.pitch, b.roll)
            end
        else b.entity = nil end
    end
    if b.on_step then pcall(b.on_step, b, dt) end

    -- rest
    local speed = math.sqrt(v[1] * v[1] + v[2] * v[2] + v[3] * v[3])
    local sp = b.spin
    if b.on_ground and speed < SLEEP_SPEED and b.submerged == 0 and sp[1] == 0 and sp[2] == 0 and sp[3] == 0 then
        b.still = b.still + dt
        if b.still >= SLEEP_TIME then
            v[1], v[2], v[3] = 0, 0, 0
            b.asleep = true
            if b.saved then dirty = true end
            b.recheck = RECHECK
            if b.on_sleep then pcall(b.on_sleep, b) end
        end
    else
        b.still = 0
    end
end

-- ---- body against body ---------------------------------------------------------------------------------------
local function overlap_pair(a, b)
    if a.dimension ~= b.dimension then return end
    local hw = (a.w + b.w) / 2
    local dx, dz = b.pos[1] - a.pos[1], b.pos[3] - a.pos[3]
    local px, pz = hw - math.abs(dx), hw - math.abs(dz)
    if px <= 0 or pz <= 0 then return end
    local ay0, ay1, by0, by1 = a.pos[2], a.pos[2] + a.h, b.pos[2], b.pos[2] + b.h
    local py = math.min(ay1, by1) - math.max(ay0, by0)
    if py <= 0 then return end
    local nx, ny, nz, pen = 0, 0, 0, px
    if px <= pz and px <= py then nx = dx >= 0 and 1 or -1
    elseif pz <= py then nz, pen = (dz >= 0 and 1 or -1), pz
    else ny, pen = ((by0 + by1) >= (ay0 + ay1) and 1 or -1), py end
    return nx, ny, nz, pen
end

-- Slides a body along the normal (through the blocks, so a crate pushed into a wall stops at it).
local function nudge(b, dx, dy, dz)
    if dx == 0 and dy == 0 and dz == 0 then return 0 end
    local ox, oy, oz = b.pos[1], b.pos[2], b.pos[3]
    local nx, ny, nz, _, _, _, ground, _, unloaded =
        move_box(b.dimension, ox, oy, oz, b.w, b.h, dx, dy, dz, 0)
    if unloaded then return 0 end
    b.pos[1], b.pos[2], b.pos[3] = nx, ny, nz
    if ground then b.on_ground = true end
    if b.entity and entities and entities.get then
        local e = entities.get(b.entity)
        if e then e:set_pos(nx, ny, nz) end
    end
    return (nx - ox) * dx + (ny - oy) * dy + (nz - oz) * dz      -- how far it really went (along the push)
end

local STEP_DT = MAX_STEP           -- the step being simulated (set by physics.step)
local function collide_pair(a, b)
    local nx, ny, nz, pen = overlap_pair(a, b)
    if not nx then return end
    -- a sleeping body is a wall until something really hits it
    local ia, ib = (a.asleep or a.frozen) and 0 or 1 / a.mass, (b.asleep or b.frozen) and 0 or 1 / b.mass
    local av, bv = a.velocity, b.velocity
    local vn = (av[1] - bv[1]) * nx + (av[2] - bv[2]) * ny + (av[3] - bv[3]) * nz     -- closing speed
    if vn > 0.3 then
        if a.asleep and not a.frozen then a:wake(); ia = 1 / a.mass end
        if b.asleep and not b.frozen then b:wake(); ib = 1 / b.mass end
    end
    local sum = ia + ib
    if sum == 0 then return end
    if vn > 0 then
        local e = (a.bounce + b.bounce) / 2
        if vn < 1.0 then e = 0 end
        local j = (1 + e) * vn / sum
        av[1], av[2], av[3] = av[1] - j * ia * nx, av[2] - j * ia * ny, av[3] - j * ia * nz
        bv[1], bv[2], bv[3] = bv[1] + j * ib * nx, bv[2] + j * ib * ny, bv[3] + j * ib * nz
        if vn > 0.3 then
            if a.on_collide then pcall(a.on_collide, a, b, vn) end
            if b.on_collide then pcall(b.on_collide, b, a, vn) end
        end
    end
    -- friction between the two surfaces (Coulomb): how hard they press together limits how much sliding it can stop
    local mu = math.sqrt(a.grip * b.grip)
    if mu > 0 then
        local rx, ry, rz = av[1] - bv[1], av[2] - bv[2], av[3] - bv[3]
        local rn = rx * nx + ry * ny + rz * nz
        local tx, ty, tz = rx - rn * nx, ry - rn * ny, rz - rn * nz
        local tl = math.sqrt(tx * tx + ty * ty + tz * tz)
        if tl > 1e-3 then
            local jn = 0
            if vn > 0 then jn = (1 + ((a.bounce + b.bounce) / 2)) * vn / sum end
            if ny ~= 0 then
                -- one rests on the other: its weight presses the surfaces together even when nothing hits
                local upper = ny > 0 and b or a
                jn = math.max(jn, upper.mass * math.abs(upper.gravity) * STEP_DT)
            end
            local jt = math.min(mu * jn, tl / sum)
            tx, ty, tz = tx / tl, ty / tl, tz / tl
            av[1], av[2], av[3] = av[1] - jt * ia * tx, av[2] - jt * ia * ty, av[3] - jt * ia * tz
            bv[1], bv[2], bv[3] = bv[1] + jt * ib * tx, bv[2] + jt * ib * ty, bv[3] + jt * ib * tz
            -- rubbing turns tumbling bodies: torque = (contact point) x (friction), moment of inertia ~ 0.4 m r^2
            local cx, cy, cz = ny * tz - nz * ty, nz * tx - nx * tz, nx * ty - ny * tx       -- n x t
            if a.tumble > 0 and ia > 0 then
                local f = -jt * ia * a.tumble / (0.4 * a.radius)
                add_world_spin(a, cx * f, cy * f, cz * f)
            end
            if b.tumble > 0 and ib > 0 then
                local f = -jt * ib * b.tumble / (0.4 * b.radius)
                add_world_spin(b, cx * f, cy * f, cz * f)
            end
        end
    end
    -- push them apart by the share of the overlap each one gives way
    -- (if one is blocked by a wall or the floor, the other takes up the rest)
    local ka, kb = pen * ia / sum, pen * ib / sum
    local moved_a, moved_b = 0, 0
    if ka > 0 then moved_a = nudge(a, -nx * ka, -ny * ka, -nz * ka) / ka end     -- nudge returns distance * ka
    if kb > 0 then moved_b = nudge(b, nx * kb, ny * kb, nz * kb) / kb end
    local rest = pen - moved_a - moved_b
    if rest > 0.001 then
        if ib > 0 then nudge(b, nx * rest, ny * rest, nz * rest)
        elseif ia > 0 then nudge(a, -nx * rest, -ny * rest, -nz * rest) end
    end
end

local function collide_all()
    if collide_count < 2 then return end
    local grid, list = {}, {}
    for _, id in ipairs(order) do
        local b = bodies[id]
        if b and b.collide then
            list[#list + 1] = b
            local key = math.floor(b.pos[1] / CELL) * 73856093 + math.floor(b.pos[3] / CELL) * 19349663
            local cell = grid[key]
            if not cell then cell = {}; grid[key] = cell end
            cell[#cell + 1] = b
        end
    end
    for _, a in ipairs(list) do
        if bodies[a.id] then
            local cx, cz = math.floor(a.pos[1] / CELL), math.floor(a.pos[3] / CELL)
            for ox = -1, 1 do
                for oz = -1, 1 do
                    local cell = grid[(cx + ox) * 73856093 + (cz + oz) * 19349663]
                    if cell then
                        for _, b in ipairs(cell) do
                            -- each pair once: only when a's id is lower
                            if b.id > a.id and bodies[b.id] and bodies[a.id] and not ((a.asleep or a.frozen) and (b.asleep or b.frozen)) then
                                collide_pair(a, b)
                            end
                        end
                    end
                end
            end
        end
    end
end

-- ---- saved bodies ------------------------------------------------------------------------------------------
local types = {}
local STORE_KEY = "physics:bodies"
local SAVE_EVERY = 10
local save_timer, loaded, orphans = 0, false, {}
local json_ok, json = pcall(require, "json")

-- physics.body.register(name, def): a body type. def is the same table as create{} (functions included).
function B.register(name, def)
    if type(name) ~= "string" or name == "" then error("physics.body.register needs a name", 2) end
    if type(def) ~= "table" then error("physics.body.register needs a definition table", 2) end
    types[name] = def
end
function B.registered(name) return types[name] end

-- physics.body.spawn(name, overrides) -> body: a registered type, kept in the world save unless saved = false.
function B.spawn(name, over)
    local t = types[name]
    if not t then error("physics.body.spawn: no body type called " .. tostring(name), 2) end
    over = over or {}
    local def = {}
    for k, v in pairs(t) do def[k] = v end
    for k, v in pairs(over) do def[k] = v end
    def.type_name = name
    def.saved = over.saved ~= false and t.saved ~= false
    local data = {}
    for k, v in pairs(t.data or {}) do data[k] = v end
    for k, v in pairs(over.data or {}) do data[k] = v end
    def.data = data
    local b, err = B.create(def)
    if b and t.entity_type and not b.entity and entities and entities.spawn and authority() then
        local e = entities.spawn(t.entity_type, b.pos[1], b.pos[2], b.pos[3])
        if e then b.entity = e.id; b.rot_dirty = true end
    end
    return b, err
end

local function snapshot(b)
    return {
        type = b.type_name, dim = b.dimension, pos = b.pos, vel = b.velocity, age = b.age,
        rot = { b.pitch, b.yaw, b.roll }, spin = b.spin, data = b.data, frozen = b.frozen or nil,
    }
end

function physics.save()
    if not (json_ok and engine and engine.set_storage) then return false end
    local out = {}
    for _, id in ipairs(order) do
        local b = bodies[id]
        if b and b.saved and b.type_name then out[#out + 1] = snapshot(b) end
    end
    for _, o in ipairs(orphans) do out[#out + 1] = o end
    local ok, text = pcall(json.encode, out)
    if not ok then print("[Physics] could not save bodies: " .. tostring(text)); return false end
    engine.set_storage(STORE_KEY, text)
    dirty = false
    return true
end

function physics.load()
    loaded = true
    if not (json_ok and engine and engine.get_storage) then return 0 end
    local text = engine.get_storage(STORE_KEY)
    if type(text) ~= "string" or text == "" then return 0 end
    local ok, list = pcall(json.decode, text)
    if not ok or type(list) ~= "table" then print("[Physics] saved bodies are unreadable"); return 0 end
    local n = 0
    for _, s in ipairs(list) do
        if type(s) == "table" and types[s.type] then
            local b = B.spawn(s.type, {
                pos = s.pos, velocity = s.vel, dimension = s.dim, data = s.data,
                pitch = s.rot and s.rot[1], yaw = s.rot and s.rot[2], roll = s.rot and s.rot[3], spin = s.spin, frozen = s.frozen == true,
            })
            if b then b.age = tonumber(s.age) or 0; n = n + 1 end
        elseif type(s) == "table" then
            orphans[#orphans + 1] = s        -- its mod is not loaded now; keep it for when it is
        end
    end
    return n
end

function physics.step(dt)
    dt = math.min(num(dt, 0, 10, 0), MAX_STEP)
    if dt <= 0 then return end
    clock = clock + dt
    STEP_DT = dt
    local keep = {}
    for _, id in ipairs(order) do
        local b = bodies[id]
        if b then
            step_body(b, dt)
            if bodies[id] then
                keep[#keep + 1] = id
                if b.saved and not b.asleep then dirty = true end
            end
        end
    end
    order = keep
    collide_all()
    save_timer = save_timer + dt
    if save_timer >= SAVE_EVERY then
        save_timer = 0
        if dirty then physics.save() end
    end
end

local prev_update = on_update
function on_update(dt, ...)
    if not loaded and authority() and engine and engine.get_storage then physics.load() end
    if count > 0 and authority() then
        -- a long frame is several steps, so nothing tunnels or floats
        local left = math.min(num(dt, 0, 10, 0), 0.25)
        while left > 1e-6 do
            local s = math.min(left, MAX_STEP)
            physics.step(s)
            left = left - s
        end
    end
    if prev_update then return prev_update(dt, ...) end
end

return physics
