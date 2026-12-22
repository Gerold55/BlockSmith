-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- Shared helpers for the creatures mod.
creatures = creatures or {}
local C = creatures
C.is_server = engine.is_server and engine.is_server() or false

local floor, sqrt, atan2, random = math.floor, math.sqrt, math.atan or math.atan2, math.random
local function atan(y, x) return (math.atan2 or math.atan)(y, x) end

function C.block(x, y, z) return engine.get_block_name(floor(x), floor(y), floor(z)) end
function C.is_water(x, y, z)
    local n = engine.get_block_name(floor(x), floor(y), floor(z))
    return n == "water" or n == "flowing_water"
end
function C.is_air(x, y, z) return engine.get_block_name(floor(x), floor(y), floor(z)) == "air" end
function C.is_solid(x, y, z) return engine.is_opaque(floor(x), floor(y), floor(z)) end
function C.is_night()
    local t = sky and sky.get_time and sky.get_time() or 0.75
    return t < 0.47
end
function C.dist(ax, ay, az, bx, by, bz)
    local dx, dy, dz = ax - bx, ay - by, az - bz
    return sqrt(dx * dx + dy * dy + dz * dz)
end
function C.yaw_to(dx, dz) return atan(dz, dx) * 180 / math.pi end

-- the first solid block below (x, y, z): its top y, or nil within `max` blocks
function C.ground_below(x, y, z, max)
    local fx, fz = floor(x), floor(z)
    for dy = 0, max or 16 do
        local yy = floor(y) - dy
        if engine.is_opaque(fx, yy, fz) then return yy + 1 end
    end
    return nil
end
-- how many water blocks deep is the water at (x, y, z), counting down from here
function C.water_depth_below(x, y, z, max)
    local d = 0
    local fx, fz = floor(x), floor(z)
    for dy = 0, max or 30 do
        if C.is_water(fx, floor(y) - dy, fz) then d = d + 1 else break end
    end
    return d
end

function C.say(player, text)
    if engine.message_player then engine.message_player(player, text) elseif chat and chat.send then chat.send(text, 1, 1, 1) end
end

-- The held item in the playing client's hand has to go down by one (singleplayer / host only: that's where the hotbar lives)
function C.consume_held(name)
    if not (hotbar and hotbar.get_active_slot) then return end
    local slot = hotbar.get_active_slot()
    local item, count = hotbar.get_slot(slot)
    if item == name then
        if (count or 1) > 1 then hotbar.set_slot(slot, item, count - 1) else hotbar.set_slot(slot, "", 0) end
    end
end
function C.is_creative() return engine.is_creative and engine.is_creative() end

-- Replace an entity with another kind at the same spot (shearing, growing up...)
function C.swap(self, kind, data)
    local x, y, z = self:get_pos()
    local yaw = self:get_yaw()
    local hp = self:get_health()
    self:remove()
    local e = entities.spawn(kind, x, y, z, data)
    if e then
        if yaw then e:set_yaw(yaw) end
    end
    return e
end

-- A random point near, optionally with a filter
function C.rand_around(x, z, r)
    local a, d = random() * 6.2832, 2 + random() * (r - 2)
    return x + math.cos(a) * d, z + math.sin(a) * d
end

function C.nearest_player(self, max)
    local x, y, z = self:get_pos()
    return entities.nearest_player(x, y, z, max or 32)
end

C.FLOWERS = { flower_poppy = 1, flower_daisy = 1, flower_allium = 1, flower_bluebell = 1, flower_red = 1, flower_forest = 1, dandelion = 1, poppy = 1 }
function C.find_flower(x, y, z, r, tries)
    for _ = 1, tries or 12 do
        local fx, fy, fz = floor(x + random(-r, r)), floor(y + random(-3, 3)), floor(z + random(-r, r))
        if C.FLOWERS[engine.get_block_name(fx, fy, fz)] then return fx + 0.5, fy + 0.5, fz + 0.5 end
    end
end

-- Item pickups for drops: entities' `drops` lists use names that must exist, so only list items this mod made
function C.drop(item, n, x, y, z) if entities.drop_item then entities.drop_item(item, n, x, y, z) end end

-- ---------------------------------------------------------------------------
-- Living together: mobs give way to each other and walk round, instead of shoving
-- ---------------------------------------------------------------------------
-- (The engine also pushes overlapping bodies apart - entity.solid - but that is the last resort. These helpers make a
-- walking mob see a body in its way early and either wait a moment or step round it, like Minecraft's path finding does.)

-- Is something at (ox, oz) in the way of a mob at (x, z) walking along the unit vector (dx, dz)?
-- Returns how far ahead it is and how far to the left (+) or right (-) of the path, or nil when it is behind us.
function C.in_the_way(x, z, dx, dz, ox, oz, reach, half_width)
    local rx, rz = ox - x, oz - z
    local ahead = rx * dx + rz * dz
    local side = rx * (-dz) + rz * dx
    if ahead > 0.05 and ahead < (reach or 2.0) and math.abs(side) < (half_width or 1.1) then return ahead, side end
    return nil
end

-- Call it every step of a mob that walks about. Returns true while the mob is waiting for another to pass (the caller
-- should do nothing else that step except an idle animation).
--   self.yield_t   seconds left to wait        speed   the mob's walking speed (for the detour)
function C.give_way(self, dt, speed)
    if (self.yield_t or 0) > 0 then
        self.yield_t = self.yield_t - dt
        if self.yield_t <= 0 then self.timer = 0 end           -- done waiting: choose a new errand
        return true
    end
    self.look_t = (self.look_t or random() * 0.3) - dt
    if self.look_t > 0 then return false end
    self.look_t = 0.2 + random() * 0.1                          -- look around 4-5 times a second, not every step
    if self:path_state() ~= "following" then return false end
    local vx, _, vz = self:get_velocity()
    local sp = sqrt(vx * vx + vz * vz)
    if sp < 0.1 then return false end
    local x, y, z = self:get_pos()
    local dx, dz = vx / sp, vz / sp
    for _, o in ipairs(entities.in_radius(x, y, z, 2.4)) do
        local d = entities._defs and entities._defs[o.name]
        if o.id ~= self.id and not (d and d.gravity == false) then   -- (fish and birds are in other layers)
            local ox, oy, oz = o:get_pos()
            if ox and math.abs(oy - y) < 1.3 then
                local ahead, side = C.in_the_way(x, z, dx, dz, ox, oz, 2.0, 1.1)
                if ahead then
                    local ovx, _, ovz = o:get_velocity()
                    local moving = sqrt(ovx * ovx + ovz * ovz) > 0.15
                    if moving and self.id > o.id then           -- both walking: the one with the bigger id waits, the other goes first
                        self:stop(); self.yield_t = 0.5 + random() * 0.9
                        return true
                    end
                    -- the other one stands still (or goes first): walk round it, to the side away from it
                    local ax, az = dz, -dx                       -- right of the path
                    if side < 0 then ax, az = -dz, dx end
                    self:go_to(x + dx * 2.6 + ax * 2.2, y, z + dz * 2.6 + az * 2.2, speed or 1)
                    self.look_t = 0.6
                    return false
                end
            end
        end
    end
    return false
end

-- Is the mob standing on grass (so it can eat)?
function C.on_grass(self)
    local x, y, z = self:get_pos()
    return C.block(x, y - 0.5, z) == "grass"
end

-- A grazer finished its meal: the grass it stood on is eaten (sheep only; creatures.eat_grass.<kind> = true to add more)
creatures.eat_grass = creatures.eat_grass or { sheep = true }
function C.eat_ground(self)
    local x, y, z = self:get_pos()
    local fx, fy, fz = floor(x), floor(y - 0.5), floor(z)
    if C.block(fx, fy, fz) == "grass" and engine.set_block then engine.set_block(fx, fy, fz, "dirt") end
end
