-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- Chickens (model + textures + animations made by tools/gen_creatures.py: walk, idle, peck, flap).
-- Like Minecraft's: they wander in small flocks, stop to peck at the grass, flap their wings and float down slowly when they fall,
-- lay an egg now and then, run when hit, and drop feathers and raw chicken. They give way to each other (creatures.give_way).
local C = creatures
if not (entities and entities.register) then return end
local random = math.random

local EGG_EVERY = { 300, 600 }          -- seconds between eggs (creatures.chicken_egg_every = { min, max } changes it)

entities.register("creatures:chicken", {
    hitbox = { 0.4, 0.7 }, health = 4, model = "chicken.geo.json", texture = "chicken.png", animations = "chicken.animation.json",
    drops = { { "feather", 0, 2 }, { "raw_chicken", 1, 1 } },
    on_spawn = function(self, saved)
        self.timer = random(1, 4); self.peck = 0; self.panic = 0
        local e = creatures.chicken_egg_every or EGG_EVERY
        self.egg_t = random(e[1], e[2])
    end,
    on_step = function(self, dt)
        -- in the air (a fall or a jump off a ledge): wings out, and it drifts down slowly
        if not self:is_on_ground() and not self:is_in_water() then
            local vx, vy, vz = self:get_velocity()
            if vy < -1.0 then self:set_velocity(vx, -1.0, vz) end
            self:set_animation("flap")
            return
        end
        if self.panic > 0 then
            self.panic = self.panic - dt
            if self:path_state() ~= "following" then self:wander(8, 3.2) end
            self:set_animation("walk", 2.2)
            return
        end
        if self.peck > 0 then                                      -- head down, three quick pecks
            self.peck = self.peck - dt
            self:set_animation("peck")
            return
        end
        if C.give_way(self, dt, 1) then self:set_animation("idle"); return end
        self.egg_t = self.egg_t - dt
        if self.egg_t <= 0 then
            local e = creatures.chicken_egg_every or EGG_EVERY
            self.egg_t = random(e[1], e[2])
            local x, y, z = self:get_pos()
            C.drop("egg", 1, x, y + 0.3, z)
        end
        self.timer = self.timer - dt
        if self.timer <= 0 and self:path_state() ~= "following" then
            self.timer = random(2, 6)
            local r = random()
            if r < 0.35 and C.on_grass(self) then self:stop(); self.peck = 1.3
            elseif r < 0.8 then self:wander(8, 1) end
        end
        self:set_animation(self:path_state() == "following" and "walk" or "idle", 1.4)
    end,
    on_punch = function(self) self.panic = 3; self.peck = 0; self:stop() end,
})

if entities.register_spawn then
    entities.register_spawn({ name = "creatures:chicken", on = { "grass" }, min_light = 9, sky = true, chance = 0.12, group = { 2, 4 }, max_nearby = 6 })
end
