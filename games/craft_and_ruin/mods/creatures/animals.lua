-- Land animals: pig, cow, golden apple cow, horse, polar bear.
local C = creatures
if not (entities and entities.register) then return end
local random = math.random

-- Grazers: wander, stop to eat, run when hit.
local function grazer(p)
    return {
        hitbox = p.hitbox, health = p.health, model = p.model, texture = p.texture, animations = p.animations,
        drops = p.drops, step_height = p.step_height,
        on_spawn = function(self, saved)
            self.timer = random(1, 4); self.graze = 0
            if p.on_spawn then p.on_spawn(self, saved) end
        end,
        on_step = function(self, dt)
            if p.on_step and p.on_step(self, dt) then return end
            if self.panic and self.panic > 0 then
                self.panic = self.panic - dt
                if self:path_state() ~= "following" then self:wander(10, p.run_speed or 3.5) end
                self:set_animation(p.has_run and "run" or "walk", p.has_run and 1 or 1.8)
                return
            end
            if self.graze > 0 then
                self.graze = self.graze - dt
                self:set_animation("graze")
                return
            end
            self.timer = self.timer - dt
            if self.timer <= 0 and self:path_state() ~= "following" then
                self.timer = random(3, 8)
                local r = random()
                if r < (p.graze_chance or 0.3) then self:stop(); self.graze = 3
                elseif r < 0.75 then self:wander(10, p.speed or 1) end
            end
            self:set_animation(self:path_state() == "following" and "walk" or "idle")
        end,
        on_punch = function(self)
            self.panic = 3; self.graze = 0; self:stop()
        end,
        on_right_click = p.on_right_click,
        on_death = p.on_death,
    }
end

entities.register("creatures:pig", grazer{ hitbox = { 0.9, 0.9 }, health = 10, model = "pig.geo.json", texture = "pig.png",
    animations = "pig.animation.json", drops = { { "raw_porkchop", 1, 3 } } })

entities.register("creatures:cow", grazer{ hitbox = { 0.9, 1.4 }, health = 10, model = "cow.geo.json", texture = "cow.png",
    animations = "cow.animation.json", drops = { { "raw_beef", 1, 3 }, { "leather", 0, 2 } } })
entities.register("creatures:cow_brown", grazer{ hitbox = { 0.9, 1.4 }, health = 10, model = "cow.geo.json", texture = "cow_brown.png",
    animations = "cow.animation.json", drops = { { "raw_beef", 1, 3 }, { "leather", 0, 2 } } })

-- The golden apple cow: five golden apples grow on its back. Shear them off (right-click with shears) and they
-- grow back after a few minutes. Hurt it and it drops beef, leather and (if it still has them) the apples.
local REGROW = 300
local function golden(bare)
    local def = grazer{ hitbox = { 0.9, 1.4 }, health = 10, model = "golden_cow.geo.json",
        texture = bare and "golden_cow_bare.png" or "golden_cow.png", animations = "golden_cow.animation.json",
        drops = bare and { { "raw_beef", 1, 3 }, { "leather", 0, 2 } } or { { "raw_beef", 1, 3 }, { "leather", 0, 2 }, { "golden_apple", 1, 3 } },
        on_spawn = function(self, saved)
            if bare then self.regrow = tonumber(saved) or REGROW end
        end,
        on_step = function(self, dt)
            if bare then
                self.regrow = (self.regrow or REGROW) - dt
                if self.regrow <= 0 then C.swap(self, "creatures:golden_cow") end
            end
        end,
        on_right_click = function(self, player, held)
            if held ~= "shears" then return end
            if bare then C.say(player, "Its apples haven't grown back yet."); return end
            local x, y, z = self:get_pos()
            C.drop("golden_apple", random(2, 4), x, y + 1.2, z)
            C.swap(self, "creatures:golden_cow_bare", REGROW)
        end,
    }
    if bare then def.on_save = function(self) return tostring(self.regrow or REGROW) end end
    return def
end
entities.register("creatures:golden_cow", golden(false))
entities.register("creatures:golden_cow_bare", golden(true))


-- ---------------------------------------------------------------------------
-- Riding (singleplayer / hosting: the rider's game moves the player). Right-click an empty-handed horse to mount.
-- W/S go forward/back, A/D sidestep, the mouse steers, Ctrl gallops, Space jumps, Shift gets off.
-- While you ride, your own movement keys are switched off and the horse carries you.
-- ---------------------------------------------------------------------------
local function key(name)
    if not (ui and ui.is_key_down and ui.keys and ui.keys[name]) then return false end
    return ui.is_key_down(ui.keys[name])
end
local function dismount(self)
    if not self.rider then return end
    self.rider = nil
    local x, y, z = self:get_pos()
    if engine.set_player_controls then engine.set_player_controls{ move = true, jump = true, sprint = true, sneak = true } end
    if engine.set_player_position then engine.set_player_position(x + 1.2, y + 0.3, z) end
end
creatures.dismount = dismount
local function ride_step(self, dt)
    if not self.rider then return false end
    self.mount_t = (self.mount_t or 0) + dt
    if self.mount_t > 0.5 and key("LEFT_SHIFT") then dismount(self); return true end
    local yaw = engine.get_player_look and engine.get_player_look() or 0
    self:set_yaw(yaw)
    local fwd = (key("W") and 1 or 0) - (key("S") and 0.4 or 0)
    local side = (key("D") and 1 or 0) - (key("A") and 1 or 0)
    local speed = key("LEFT_CONTROL") and 11 or 6.5
    local r = yaw * math.pi / 180
    local vx = math.cos(r) * fwd * speed + (-math.sin(r)) * side * speed * 0.6
    local vz = math.sin(r) * fwd * speed + math.cos(r) * side * speed * 0.6
    local _, vy = self:get_velocity()
    if key("SPACE") and self:is_on_ground() then vy = 9 end
    self:set_velocity(vx, vy, vz)
    self:set_animation((fwd ~= 0 or side ~= 0) and (speed > 8 and "run" or "walk") or "idle", speed > 8 and 1 or 1)
    local x, y, z = self:get_pos()
    engine.set_player_position(x, y + 1.3, z)
    return true
end
local function horse_click(self, player, held)
    if self.rider then return end
    if held ~= "" and held ~= nil then return end                    -- empty hand: ride
    if not (engine.set_player_position and engine.set_player_controls) then return end
    self.rider = player; self.mount_t = 0; self.panic = 0; self.graze = 0
    engine.set_player_controls{ move = false, jump = false, sprint = false, sneak = false }
end

-- Horses (six coats)
for _, coat in ipairs({ "chestnut", "bay", "black", "white", "palomino", "gray" }) do
    entities.register("creatures:horse_" .. coat, grazer{ hitbox = { 1.3, 1.9 }, health = 22, step_height = 1.0, has_run = true,
        model = "horse.geo.json", texture = "horse_" .. coat .. ".png", animations = "horse.animation.json",
        drops = { { "leather", 0, 2 } }, run_speed = 6, speed = 1.4, graze_chance = 0.4,
        on_step = ride_step, on_right_click = horse_click, on_death = function(self) dismount(self) end })
end

-- Polar bear: leaves you alone until you hurt it (or come very close to a hurt one); then it chases you.
entities.register("creatures:polar_bear", {
    hitbox = { 1.4, 1.4 }, health = 30, model = "polar_bear.geo.json", texture = "polar_bear.png", animations = "polar_bear.animation.json",
    drops = { { "raw_fish", 0, 2 } },
    on_spawn = function(self) self.timer = random(2, 6); self.rage = 0; self.hit_cd = 0 end,
    on_punch = function(self, player) self.rage = 30; self.target = player end,
    on_step = function(self, dt)
        self.hit_cd = self.hit_cd - dt
        if self.rage > 0 then
            self.rage = self.rage - dt
            local name, px, py, pz, d = C.nearest_player(self, 24)
            if name then
                self:go_to(px, py, pz, 4.2)
                if d < 2.6 and self.hit_cd <= 0 then
                    self.hit_cd = 1.2
                    self:set_animation("stand", 1, false)
                    entities.damage_player(name, 6, "was mauled by a polar bear")
                end
                if self.hit_cd < 0.9 then self:set_animation(d < 3 and "stand" or "walk", 1.6) end
                return
            end
        end
        self.timer = self.timer - dt
        if self.timer <= 0 and self:path_state() ~= "following" then
            self.timer = random(4, 10)
            if random() < 0.6 then self:wander(10, 1) end
        end
        self:set_animation(self:path_state() == "following" and "walk" or "idle")
    end,
})

-- Natural spawning
if entities.register_spawn then
    entities.register_spawn({ name = "creatures:pig", on = { "grass" }, min_light = 9, sky = true, chance = 0.18, group = { 2, 4 }, max_nearby = 5 })
    entities.register_spawn({ name = "creatures:cow", on = { "grass" }, min_light = 9, sky = true, chance = 0.14, group = { 2, 4 }, max_nearby = 5 })
    entities.register_spawn({ name = "creatures:cow_brown", on = { "grass" }, min_light = 9, sky = true, chance = 0.04, group = { 1, 3 }, max_nearby = 4 })
    entities.register_spawn({ name = "creatures:golden_cow", on = { "grass" }, min_light = 9, sky = true, chance = 0.006, group = 1, max_nearby = 1 })
    for coat, p in pairs({ chestnut = 0.05, bay = 0.05, black = 0.025, white = 0.015, palomino = 0.02, gray = 0.025 }) do
        entities.register_spawn({ name = "creatures:horse_" .. coat, on = { "grass" }, min_light = 9, sky = true, chance = p, group = { 2, 4 }, max_nearby = 6 })
    end
    entities.register_spawn({ name = "creatures:polar_bear", on = { "snow_block", "snowy_grass", "snow", "ice" }, min_light = 6, sky = true, chance = 0.05, group = { 1, 2 }, max_nearby = 3 })
end
creatures.zoo_land = { "creatures:pig", "creatures:cow", "creatures:cow_brown", "creatures:golden_cow", "creatures:horse_chestnut", "creatures:horse_white", "creatures:polar_bear" }
