-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- Things that fly: bees, butterflies, fireflies, bats, parrots.
local C = creatures
if not (entities and entities.register) then return end
local random, floor, sqrt = math.random, math.floor, math.sqrt

-- Move toward a point at `speed`, turning to face the way it goes. Returns the distance left.
local function fly_toward(self, tx, ty, tz, speed)
    local x, y, z = self:get_pos()
    local dx, dy, dz = tx - x, ty - y, tz - z
    local d = sqrt(dx * dx + dy * dy + dz * dz)
    if d < 0.2 then self:set_velocity(0, 0, 0); return d end
    local vx, vy, vz = dx / d * speed, dy / d * speed, dz / d * speed
    -- something solid straight ahead? go up and round instead
    if C.is_solid(x + vx * 0.25, y + 0.3 + vy * 0.25, z + vz * 0.25) then vy = speed; vx, vz = vx * 0.3, vz * 0.3 end
    self:set_velocity(vx, vy, vz)
    if dx * dx + dz * dz > 0.01 then self:set_yaw(C.yaw_to(dx, dz)) end
    return d
end
C.fly_toward = fly_toward

-- A new target near here: horizontally within r, between lo and hi blocks above the ground
local function pick_target(self, r, lo, hi, home)
    local x, y, z = self:get_pos()
    local cx, cz = x, z
    if home then cx, cz = home[1], home[3] end
    local tx, tz = C.rand_around(cx, cz, r)
    local g = C.ground_below(tx, y + 6, tz, 24) or floor(y)
    self.tx, self.ty, self.tz = tx, g + lo + random() * (hi - lo), tz
end

local function flyer(p)
    return {
        hitbox = p.hitbox, health = p.health, gravity = false, collides = true, solid = false, model = p.model, texture = p.texture,
        animations = p.animations, despawn = p.despawn, drops = p.drops,
        on_spawn = function(self, saved)
            self.timer = 0; self.rest = 0
            local x, y, z = self:get_pos(); self.home = { x, y, z }
            if p.on_spawn then p.on_spawn(self, saved) end
        end,
        on_punch = p.on_punch,
        on_right_click = p.on_right_click,
        on_step = function(self, dt)
            if p.step and p.step(self, dt) then return end
            -- perched
            if self.rest > 0 then
                self.rest = self.rest - dt
                self:set_velocity(0, 0, 0)
                self:set_animation("idle")
                return
            end
            self.timer = self.timer - dt
            if self.timer <= 0 or not self.tx then
                self.timer = (p.retarget or 3) * (0.6 + random() * 0.8)
                if p.pick then p.pick(self) else pick_target(self, p.range or 8, p.lo or 1, p.hi or 4, p.stay_home and self.home or nil) end
            end
            local d = fly_toward(self, self.tx, self.ty, self.tz, p.speed)
            self:set_animation("fly")
            if d < 0.3 then
                self.timer = 0
                if p.arrive then p.arrive(self) end
            end
        end,
    }
end

-- Bees: drift between flowers; sting (once) whoever hurt them, then die.
entities.register("creatures:bee", flyer{
    hitbox = { 0.5, 0.5 }, health = 6, model = "bee.geo.json", texture = "bee.png", animations = "bee.animation.json", speed = 2.2,
    retarget = 4, despawn = false,
    pick = function(self)
        local x, y, z = self:get_pos()
        local fx, fy, fz = C.find_flower(x, y, z, 8, 16)
        if fx then self.tx, self.ty, self.tz = fx, fy + 0.4, fz; self.at_flower = true
        else pick_target(self, 8, 1.5, 4); self.at_flower = false end
    end,
    arrive = function(self) if self.at_flower then self.rest = 2 + random() * 3; self.at_flower = false end end,
    on_punch = function(self, player) self.angry = player end,
    step = function(self, dt)
        if not self.angry then return false end
        local x, y, z = self:get_pos()
        local name, px, py, pz, d = entities.nearest_player(x, y, z, 20)
        if not name then self.angry = nil; return false end
        fly_toward(self, px, py + 1.0, pz, 4)
        self:set_animation("fly", 1.5)
        if d < 1.3 then
            entities.damage_player(name, 2, "was stung by a bee")
            self:remove()       -- a bee dies when it stings
        end
        return true
    end,
})

-- Butterflies (four kinds): flutter a little above the flowers and grass, resting now and then.
for _, kind in ipairs({ "monarch", "azure", "cabbage", "sulphur" }) do
    entities.register("creatures:butterfly_" .. kind, flyer{
        hitbox = { 0.3, 0.3 }, health = 2, model = "butterfly.geo.json", texture = "butterfly_" .. kind .. ".png",
        animations = "butterfly.animation.json", speed = 0.9, retarget = 2, lo = 0.6, hi = 2.5, range = 6, despawn = true,
        arrive = function(self) if random() < 0.35 then self.rest = 3 + random() * 6 end end,
        step = function(self, dt) if C.is_night() and random() < dt * 0.05 then self:remove(); return true end return false end,
    })
end

-- Fireflies: come out at night over the grass, drifting slowly and flashing their tail; gone by day.
entities.register("creatures:firefly", flyer{
    hitbox = { 0.2, 0.2 }, health = 1, model = "firefly.geo.json", texture = "firefly.png", animations = "firefly.animation.json",
    speed = 0.5, retarget = 3, lo = 0.8, hi = 3, range = 5, despawn = true, stay_home = true,
    step = function(self, dt)
        if not C.is_night() and random() < dt * 0.3 then self:remove(); return true end
        return false
    end,
})

-- Bats: erratic, in the dark. They roost on the ceiling in the daytime (dark places only).
entities.register("creatures:bat", flyer{
    hitbox = { 0.5, 0.9 }, health = 6, model = "bat.geo.json", texture = "bat.png", animations = "bat.animation.json", speed = 3.2,
    retarget = 1, lo = 0, hi = 6, range = 9, despawn = true,
    pick = function(self)
        local x, y, z = self:get_pos()
        self.tx, self.ty, self.tz = x + random(-6, 6), y + random(-3, 3), z + random(-6, 6)
        if C.is_solid(self.tx, self.ty, self.tz) then self.ty = y + 2 end
    end,
})

-- Parrots: perch (on the ground or in leaves), flit up and away when you come close.
for _, col in ipairs({ "scarlet", "blue", "green", "grey" }) do
    local p
    p = {
        hitbox = { 0.5, 0.9 }, health = 6, model = "parrot.geo.json", texture = "parrot_" .. col .. ".png",
        animations = "parrot.animation.json", drops = { { "feather", 1, 2 } }, speed = 3, retarget = 3, lo = 2, hi = 7, range = 12,
    }
    local def = flyer(p)
    def.gravity = true; def.collides = true                      -- parrots rest on the ground; flying lifts them
    local step = def.on_step
    def.on_step = function(self, dt)
        local name, px, py, pz, d = C.nearest_player(self, 6)
        if self.flying_for and self.flying_for > 0 then
            self.flying_for = self.flying_for - dt
            if not self.tx or self.timer <= 0 then self.timer = 2; pick_target(self, 12, 2, 7) end
            self.timer = self.timer - dt
            local x, y, z = self:get_pos()
            local dd = fly_toward(self, self.tx, self.ty, self.tz, 3.2)
            self:set_animation("fly")
            if dd < 0.5 then self.timer = 0 end
            return
        end
        if name and d < 3.5 then self.flying_for = 6 + random() * 6; self.tx = nil; return end
        self:set_animation("idle")
        self.timer = (self.timer or 0) - dt
        if self.timer <= 0 then self.timer = 4 + random() * 6; if random() < 0.5 then self:wander(5, 1) end end
    end
    entities.register("creatures:parrot_" .. col, def)
end

-- Spawning
if entities.register_spawn then
    entities.register_spawn({ name = "creatures:bee", on = { "grass" }, min_light = 12, sky = true, when = "day", chance = 0.05, group = { 1, 3 }, max_nearby = 4 })
    for _, k in ipairs({ "monarch", "azure", "cabbage", "sulphur" }) do
        entities.register_spawn({ name = "creatures:butterfly_" .. k, on = { "grass" }, min_light = 12, sky = true, when = "day", chance = 0.06, group = { 1, 2 }, max_nearby = 4 })
    end
    entities.register_spawn({ name = "creatures:firefly", on = { "grass" }, sky = true, when = "night", chance = 0.2, group = { 3, 6 }, max_nearby = 10 })
    entities.register_spawn({ name = "creatures:bat", on = { "stone" }, max_light = 4, chance = 0.08, group = { 1, 3 }, max_nearby = 5, max_y = 50 })
    for _, c in ipairs({ "scarlet", "blue", "green", "grey" }) do
        entities.register_spawn({ name = "creatures:parrot_" .. c, on = { "leaves_jungle" }, min_light = 10, sky = true, chance = 0.04, group = { 1, 2 }, max_nearby = 4 })
    end
end
