-- SPDX-License-Identifier: LGPL-2.1-or-later
-- Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
-- projectiles.lua - arrows, fireballs, snowballs: an entity that flies, hits something, and says so.
--
--   projectiles.register("mymod:arrow", {
--       model = "arrow.geo.json", texture = "arrow.png",       -- anything entities.register takes (looks, hitbox)
--       speed = 30,           -- blocks per second when shot
--       gravity = 12,         -- blocks/s/s pulling it down (0 = flies straight)
--       damage = 4,           -- hurts what it hits (mobs and players); fireballs: 0 and do it yourself
--       lifetime = 20,        -- seconds before it disappears
--       radius = 0.35,        -- how close to a mob it must get to hit
--       on_hit_entity = function(self, target, info) end,   -- target is a mob (self-table); return false to fly on
--       on_hit_player = function(self, name, info) end,
--       on_hit_block  = function(self, pos, info) end,      -- pos = the block hit; default: it stops and disappears
--   })
--   local arrow = projectiles.shoot("mymod:arrow", { x, y, z }, { dx, dy, dz }, { owner = "bob", speed = 40, damage = 6 })
--
-- `info` has: pos (where it is), owner, damage, speed, block (name, for blocks).
-- self.owner is the name of whoever shot it (a player's name, or a mob's id as a number); it never hits its owner.
-- It turns to face where it flies (self:set_yaw / set_rotation), so it needs no animation.
-- Works wherever mobs run: singleplayer, a hosted game and the dedicated server.

local projectiles = {}
local defs = {}

local function norm(dx, dy, dz)
    local l = math.sqrt(dx * dx + dy * dy + dz * dz)
    if l == 0 then return 0, 1, 0 end
    return dx / l, dy / l, dz / l
end

local function solid_at(x, y, z)
    local fx, fy, fz = math.floor(x), math.floor(y), math.floor(z)
    if engine.is_opaque then return engine.is_opaque(fx, fy, fz), engine.get_block_name and engine.get_block_name(fx, fy, fz) end
    local n = engine.get_block_name(fx, fy, fz)
    return n ~= nil and n ~= "air" and n ~= "", n
end

local function finish(self, remove)
    if remove ~= false then self:remove() end
end

local function hit_check(self, def, x, y, z)
    local info = { pos = { x = x, y = y, z = z }, owner = self.owner, damage = self.damage, speed = self.speed }
    -- Candidates are found by distance to the mob's feet (its origin) but HIT by its box: a bolt through the middle of a cow
    -- hits it even though the cow's feet are a metre away. The box is the registered hitbox (times the mob's own scale).
    for _, other in ipairs(entities.in_radius(x, y, z, def.radius + 4)) do
        local oid = other.id
        local hit = false
        if oid ~= self.id and oid ~= self.owner and other.name ~= "__item" and not (defs[other.name]) then
            local w, h = entities.hitbox(other.name)
            local sc = other.get_hitbox_scale and other:get_hitbox_scale() or 1
            w, h = w * sc, h * sc
            local ox, oy, oz = other.x or 0, other.y or 0, other.z or 0
            local r = def.radius
            hit = math.abs(x - ox) <= w / 2 + r and math.abs(z - oz) <= w / 2 + r and y >= oy - r and y <= oy + h + r
        end
        if hit then
            local keep_going = false
            if def.on_hit_entity then keep_going = def.on_hit_entity(self, other, info) == false end
            if (self.damage or 0) > 0 and other.damage then other:damage(self.damage, self.owner) end
            if not keep_going then finish(self) return true end
        end
    end
    for _, p in ipairs(entities.get_players()) do
        if p.name ~= self.owner and (p.x - x) ^ 2 + (p.y + 0.9 - y) ^ 2 + (p.z - z) ^ 2 <= (def.radius + 0.4) ^ 2 then
            local keep_going = false
            if def.on_hit_player then keep_going = def.on_hit_player(self, p.name, info) == false end
            if (self.damage or 0) > 0 then            -- (the fifth thing: where it came from, for shields)
                local vx, _, vz = self:get_velocity()
                entities.damage_player(p.name, self.damage, def.reason or "projectile", nil, { x = x - (vx or 0), y = y, z = z - (vz or 0) })
            end
            if not keep_going then finish(self) return true end
        end
    end
    return false
end

function projectiles.register(name, def)
    local d = {}
    for k, v in pairs(def) do d[k] = v end
    d.speed = d.speed or 20
    d.gravity = d.gravity or 0
    d.damage = d.damage or 0
    d.lifetime = d.lifetime or 20
    d.radius = d.radius or 0.35
    defs[name] = d
    local reg = {}
    for k, v in pairs(def) do
        if k ~= "speed" and k ~= "gravity" and k ~= "damage" and k ~= "lifetime" and k ~= "radius"
           and k ~= "on_hit_entity" and k ~= "on_hit_player" and k ~= "on_hit_block" and k ~= "reason" then reg[k] = v end
    end
    reg.gravity = false; reg.collides = false; reg.solid = false; reg.pushable = false
    reg.hitbox = reg.hitbox or { 0.25, 0.25 }
    reg.health = reg.health or 1
    reg.on_spawn = function(self, data)
        self.age = 0
        self.vx, self.vy, self.vz = 0, 0, 0
        self.speed = d.speed
        self.damage = d.damage
        if type(data) == "table" then
            self.owner = data.owner
            self.speed = data.speed or d.speed
            self.damage = data.damage or d.damage
            self.vx, self.vy, self.vz = data.vx or 0, data.vy or 0, data.vz or 0
        end
    end
    reg.on_save = function() return nil end        -- projectiles are not worth saving
    reg.on_step = function(self, dt)
        self.age = self.age + dt
        if self.age > d.lifetime then self:remove() return end
        local steps = math.max(1, math.ceil(self.speed * dt / 0.4))
        local h = dt / steps
        for _ = 1, steps do
            local x, y, z = self:get_pos()
            self.vy = self.vy - d.gravity * h
            local nx, ny, nz = x + self.vx * h, y + self.vy * h, z + self.vz * h
            local solid, block = solid_at(nx, ny + 0.1, nz)
            if solid then
                local info = { pos = { x = x, y = y, z = z }, owner = self.owner, damage = self.damage, speed = self.speed, block = block }
                local blockpos = { x = math.floor(nx), y = math.floor(ny + 0.1), z = math.floor(nz) }
                local keep = d.on_hit_block and d.on_hit_block(self, blockpos, info) == false
                if not keep then self:remove() end
                return
            end
            self:set_pos(nx, ny, nz)
            if hit_check(self, d, nx, ny, nz) then return end
        end
        local fx, fy, fz = norm(self.vx, self.vy, self.vz)
        self:set_yaw(math.deg(math.atan(fz, fx)))
        if self.set_rotation then self:set_rotation(-math.deg(math.asin(math.max(-1, math.min(1, fy)))), 0) end
    end
    entities.register(name, reg)
end

-- projectiles.shoot(name, pos, direction [, options]) -> the projectile (nil when mobs do not run here)
-- options: owner, speed, damage
function projectiles.shoot(name, pos, dir, options)
    options = options or {}
    local d = defs[name]
    if not d then error("[Projectiles] '" .. tostring(name) .. "' is not registered with projectiles.register", 2) end
    local dx, dy, dz = norm(dir[1] or dir.x, dir[2] or dir.y, dir[3] or dir.z)
    local speed = options.speed or d.speed
    return entities.spawn(name, pos[1] or pos.x, pos[2] or pos.y, pos[3] or pos.z, {
        owner = options.owner, speed = speed, damage = options.damage,
        vx = dx * speed, vy = dy * speed, vz = dz * speed })
end

projectiles.defs = defs
_G.projectiles = projectiles
return projectiles
