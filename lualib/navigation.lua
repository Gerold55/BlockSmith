-- SPDX-License-Identifier: LGPL-2.1-or-later
-- Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
-- navigation.lua - moving through air and water: the helpers the creatures mod grew, for every mod.
--
-- Walking mobs use the engine's path-finding (self:go_to). Things that fly (gravity = false) or swim need something simpler:
-- steer straight at a point, go round what is in the way, and (swimmers) never leave the water. Use them from your own on_step:
--
--   on_step = function(self, dt)
--       if nav.arrived(self, dt) then nav.wander_air(self, { range = 8, low = 1, high = 4 }) end   -- a new target now and then
--       self:fly_to(self.nav.x, self.nav.y, self.nav.z, 2.2)
--   end
--
-- Functions (also methods on every mob once this is loaded: self:fly_to(...) = nav.fly_to(self, ...)):
--   nav.fly_to(self, x, y, z, speed) -> distance left      turns to face the way it goes; goes up and round a solid block ahead
--   nav.swim_to(self, x, y, z, speed) -> distance left, ok  ok = false when the next step would leave the water (it stops there)
--   nav.pick_air(self, o) -> x, y, z      a point within o.range (8) horizontally, o.low..o.high (1..4) blocks above the ground there;
--                                          o.home = {x, y, z} picks around that instead (a bee's hive)
--   nav.pick_water(self, o) -> x, y, z | nil   a point of water within o.range (8) that is at least o.min_depth (1) deep; nil if none found
--   nav.wander_air(self, o) / nav.wander_water(self, o)   pick_* and keep it in self.nav = { x, y, z, timer }; true if a target was set
--   nav.arrived(self, dt, o) -> true when it is time for a new target: it got there (within o.reach, 0.3), or o.retarget (3) seconds passed
--   nav.is_water(x, y, z)   nav.is_solid(x, y, z)   nav.ground_below(x, y, z, max)    (water = o.fluids, default water and flowing_water)
--
-- Plain Lua over engine.get_block_name / engine.is_opaque; works on a server and in singleplayer. Tested in tests/navigation_test.lua.

local nav = {}
local floor, sqrt, random = math.floor, math.sqrt, math.random
local atan2 = math.atan2 or math.atan

nav.fluids = { water = true, flowing_water = true }

function nav.is_water(x, y, z) return nav.fluids[engine.get_block_name(floor(x), floor(y), floor(z))] == true end
function nav.is_solid(x, y, z) return engine.is_opaque(floor(x), floor(y), floor(z)) end

-- the top y of the first solid block at or below (x, y, z), within `max` blocks; nil if none
function nav.ground_below(x, y, z, max)
    local fx, fz = floor(x), floor(z)
    for dy = 0, max or 16 do
        local yy = floor(y) - dy
        if engine.is_opaque(fx, yy, fz) then return yy + 1 end
    end
    return nil
end

local function yaw_to(dx, dz) return atan2(dz, dx) * 180 / math.pi end

function nav.fly_to(self, tx, ty, tz, speed)
    local x, y, z = self:get_pos()
    local dx, dy, dz = tx - x, ty - y, tz - z
    local d = sqrt(dx * dx + dy * dy + dz * dz)
    if d < 0.2 then self:set_velocity(0, 0, 0); return d end
    speed = speed or 2
    local vx, vy, vz = dx / d * speed, dy / d * speed, dz / d * speed
    if nav.is_solid(x + vx * 0.25, y + 0.3 + vy * 0.25, z + vz * 0.25) then vy = speed; vx, vz = vx * 0.3, vz * 0.3 end
    self:set_velocity(vx, vy, vz)
    if dx * dx + dz * dz > 0.01 then self:set_yaw(yaw_to(dx, dz)) end
    return d
end

function nav.swim_to(self, tx, ty, tz, speed)
    local x, y, z = self:get_pos()
    local dx, dy, dz = tx - x, ty - y, tz - z
    local d = sqrt(dx * dx + dy * dy + dz * dz)
    if d < 0.3 then self:set_velocity(0, 0, 0); return d, true end
    speed = speed or 1
    local vx, vy, vz = dx / d * speed, dy / d * speed, dz / d * speed
    local mid = y + 0.3
    if not nav.is_water(x + vx * 0.4, mid + vy * 0.4, z + vz * 0.4) or nav.is_solid(x + vx * 0.4, mid + vy * 0.4, z + vz * 0.4) then
        self:set_velocity(0, 0, 0)
        return d, false
    end
    self:set_velocity(vx, vy, vz)
    if dx * dx + dz * dz > 0.01 then self:set_yaw(yaw_to(dx, dz)) end
    return d, true
end

local function around(x, z, r)
    local a, d = random() * 6.2832, 2 + random() * math.max(0, r - 2)
    return x + math.cos(a) * d, z + math.sin(a) * d
end

function nav.pick_air(self, o)
    o = o or {}
    local x, y, z = self:get_pos()
    local cx, cz = x, z
    if o.home then cx, cz = o.home[1], o.home[3] end
    local tx, tz = around(cx, cz, o.range or 8)
    local g = nav.ground_below(tx, y + 6, tz, 24) or floor(y)
    local lo, hi = o.low or 1, o.high or 4
    return tx, g + lo + random() * (hi - lo), tz
end

function nav.pick_water(self, o)
    o = o or {}
    local x, y, z = self:get_pos()
    local min_depth = o.min_depth or 1
    for _ = 1, o.tries or 8 do
        local tx, tz = around(x, z, o.range or 8)
        local top
        for dy = 0, 6 do
            if nav.is_water(tx, y + dy + 1, tz) then top = y + dy + 1 else break end
        end
        local base = top or y
        local depth = 0
        for dy = 0, 40 do
            if nav.is_water(tx, base - dy, tz) then depth = depth + 1 else break end
        end
        if depth >= min_depth then
            local ty = base - random() * math.min(depth - 1, o.dive or depth - 1)
            if nav.is_water(tx, ty, tz) then return tx, ty, tz end
        end
    end
    return nil
end

function nav.wander_air(self, o)
    local x, y, z = nav.pick_air(self, o)
    self.nav = { x = x, y = y, z = z, timer = ((o or {}).retarget or 3) * (0.6 + random() * 0.8) }
    return true
end

function nav.wander_water(self, o)
    local x, y, z = nav.pick_water(self, o)
    if not x then return false end
    self.nav = { x = x, y = y, z = z, timer = ((o or {}).retarget or 3) * (0.6 + random() * 0.8) }
    return true
end

-- true when a new target is wanted: none yet, reached, or the timer ran out
function nav.arrived(self, dt, o)
    local n = self.nav
    if not n then return true end
    n.timer = n.timer - (dt or 0)
    if n.timer <= 0 then return true end
    local x, y, z = self:get_pos()
    local dx, dy, dz = n.x - x, n.y - y, n.z - z
    return sqrt(dx * dx + dy * dy + dz * dz) < ((o or {}).reach or 0.3)
end

-- methods on every mob (only when the engine's method table is reachable)
local methods = rawget(_G, "entities") and entities._methods
if type(methods) == "table" then
    methods.fly_to = function(self, ...) return nav.fly_to(self, ...) end
    methods.swim_to = function(self, ...) return nav.swim_to(self, ...) end
end

_G.nav = nav
return nav
