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
