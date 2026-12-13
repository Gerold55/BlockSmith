-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- Things in and by the water: fish, squid, dolphins, stingrays; penguins, crabs and frogs on the shore.
local C = creatures
if not (entities and entities.register) then return end
local random, floor, sqrt = math.random, math.floor, math.sqrt

-- (exported as creatures.swimmer(p) so other mods, such as the reef, can make swimming mobs the same way)
-- Swimmers never leave the water on purpose: a target is only chosen where there is water, and a step that
-- would take them out of it picks another way. Out of the water they sink (no gravity of their own) and flop.
local function swimmer(p)
    return {
        hitbox = p.hitbox, health = p.health, gravity = false, collides = true, solid = false, model = p.model, texture = p.texture,
        animations = p.animations, drops = p.drops, despawn = true,
        on_spawn = function(self, saved)
            self.timer = 0; self.dry = 0; self.vy_leap = nil
            if p.on_spawn then p.on_spawn(self, saved) end
        end,
        on_punch = function(self, player)
            self.scare = 3
            if p.on_punch then p.on_punch(self, player) end
        end,
        on_step = function(self, dt)
            local x, y, z = self:get_pos()
            local mid = y + p.hitbox[2] * 0.5
            local wet = C.is_water(x, mid, z)
            -- leaping (dolphins): ballistic until back in the water
            if self.leap then
                local vx, vy, vz = self:get_velocity()
                vy = vy - 22 * dt
                self:set_velocity(vx, vy, vz)
                self:set_animation("swim", 1.4)
                if wet and vy < 0 then self.leap = nil end
                return
            end
            if not wet then
                self.dry = self.dry + dt
                self:set_velocity(0, -6, 0)
                if C.ground_below(x, y, z, 1) then
                    self:set_animation(p.flop and "flop" or "idle")
                    self:set_velocity(0, 0, 0)
                    if p.flop and self.dry > 8 then self.dry = 5; self:damage(1) end   -- fish out of water suffocate
                end
                return
            end
            self.dry = 0
            if p.step and p.step(self, dt, x, y, z) then return end
            self.timer = self.timer - dt
            if self.timer <= 0 or not self.tx or (self.scare and self.scare > 0 and not self.fled) then
                self.timer = (p.retarget or 4) * (0.6 + random() * 0.8)
                self.fled = self.scare and self.scare > 0
                self.scare = (self.scare or 0)
                for _ = 1, 8 do
                    local r = self.fled and 12 or (p.range or 10)
                    local tx, tz = C.rand_around(x, z, r)
                    local depth = C.water_depth_below(tx, y + 2, tz, 40)
                    if depth >= (p.min_depth or 1) then
                        -- somewhere between the surface and the floor
                        local top = y
                        for dy = 0, 6 do if C.is_water(tx, y + dy + 1, tz) then top = y + dy + 1 else break end end
                        local ty = top - (p.surface_gap or 0.5) - random() * math.max(0, math.min(depth - 1, p.depth_span or 4))
                        if p.floor_hug then ty = top - depth + 0.4 end
                        if C.is_water(tx, ty, tz) then self.tx, self.ty, self.tz = tx, ty, tz; break end
                    end
                end
                if not self.tx then self.tx, self.ty, self.tz = x, y, z end
            end
            if self.scare and self.scare > 0 then self.scare = self.scare - dt; if self.scare <= 0 then self.fled = false end end
            local dx, dy, dz = self.tx - x, self.ty - y, self.tz - z
            local d = sqrt(dx * dx + dy * dy + dz * dz)
            local speed = (self.fled and p.speed * 1.8) or p.speed
            if d < 0.5 then self.timer = 0; self:set_velocity(0, 0, 0); self:set_animation("idle"); return end
            local vx, vy, vz = dx / d * speed, dy / d * speed, dz / d * speed
            -- stay wet and don't bury yourself in the seabed
            if not C.is_water(x + vx * 0.4, mid + vy * 0.4, z + vz * 0.4) or C.is_solid(x + vx * 0.4, mid + vy * 0.4, z + vz * 0.4) then
                self.timer = 0; vx, vy, vz = 0, 0, 0
            end
            self:set_velocity(vx, vy, vz)
            if dx * dx + dz * dz > 0.01 then self:set_yaw(C.yaw_to(dx, dz)) end
            self:set_animation(p.pulse and "swim" or "swim", self.fled and 1.6 or 1)
        end,
    }
end

C.swimmer = swimmer

for _, kind in ipairs({ "cod", "salmon", "clownfish", "tang" }) do
    local raw = (kind == "cod" and "raw_fish") or (kind == "salmon" and "raw_salmon") or nil
    entities.register("creatures:fish_" .. kind, swimmer{
        hitbox = { 0.4, 0.4 }, health = 3, model = "fish.geo.json", texture = "fish_" .. kind .. ".png", animations = "fish.animation.json",
        drops = raw and { { raw, 1, 1 } } or nil, speed = 1.2, range = 8, retarget = 3, flop = true, min_depth = 2, depth_span = 3,
    })
end

entities.register("creatures:squid", swimmer{
    hitbox = { 0.9, 1.1 }, health = 10, model = "squid.geo.json", texture = "squid.png", animations = "squid.animation.json",
    drops = { { "ink_sac", 1, 3 } }, speed = 1.0, range = 10, retarget = 6, min_depth = 5, depth_span = 8,
    on_punch = function(self, player)
        -- jet away
        local x, y, z = self:get_pos()
        local ang = random() * 6.28
        self.tx, self.ty, self.tz = x + math.cos(ang) * 10, y - 2, z + math.sin(ang) * 10
    end,
})

entities.register("creatures:dolphin", swimmer{
    hitbox = { 1.2, 0.8 }, health = 24, model = "dolphin.geo.json", texture = "dolphin.png", animations = "dolphin.animation.json",
    drops = { { "raw_fish", 0, 1 } }, speed = 3.2, range = 18, retarget = 7, min_depth = 6, depth_span = 6, surface_gap = 1,
    step = function(self, dt, x, y, z)
        -- Dolphins swim up to a player in the water, and leap now and then.
        local name, px, py, pz, d = entities.nearest_player(x, y, z, 14)
        if name and C.is_water(px, py + 0.5, pz) and d > 3 then
            local dx, dy, dz = px - x, (py - y), pz - z
            local dd = sqrt(dx * dx + dy * dy + dz * dz)
            self:set_velocity(dx / dd * 3.5, dy / dd * 2, dz / dd * 3.5)
            self:set_yaw(C.yaw_to(dx, dz)); self:set_animation("swim", 1.4)
            return true
        end
        self.leap_cd = (self.leap_cd or random(8, 25)) - dt
        if self.leap_cd <= 0 and (C.is_air(x, y + 1, z) or C.is_air(x, y + 1.6, z)) then
            self.leap_cd = random(10, 30)
            local yaw = (self:get_yaw() or 0) * math.pi / 180
            self.leap = true
            self:set_velocity(math.cos(yaw) * 4, 9, math.sin(yaw) * 4)
            return true
        end
        return false
    end,
})

entities.register("creatures:stingray", swimmer{
    hitbox = { 1.3, 0.4 }, health = 14, model = "stingray.geo.json", texture = "stingray.png", animations = "stingray.animation.json",
    drops = { { "ray_barb", 0, 1 } }, speed = 1.0, range = 12, retarget = 6, min_depth = 3, floor_hug = true,
    on_punch = function(self, player)
        -- the barb: hurts whoever hits it
        entities.damage_player(player, 3, "was stung by a stingray")
    end,
})

-- Penguins: waddle on land, belly-slide on snow and ice, swim.
entities.register("creatures:penguin", {
    hitbox = { 0.6, 1.1 }, health = 10, model = "penguin.geo.json", texture = "penguin.png", animations = "penguin.animation.json",
    drops = { { "feather", 0, 2 }, { "raw_fish", 0, 1 } },
    on_spawn = function(self) self.timer = random(1, 4) end,
    on_punch = function(self) self.panic = 4; self:stop() end,
    on_step = function(self, dt)
        local x, y, z = self:get_pos()
        if self:is_in_water() then
            self.timer = self.timer - dt
            if self.timer <= 0 then self.timer = 4; self:wander(10, 1.8) end
            self:set_animation("swim"); return
        end
        local under = C.block(x, y - 0.5, z)
        local on_ice = under == "snow_block" or under == "ice" or under == "snow" or under == "packed_ice" or under == "snowy_grass"
        if self.panic and self.panic > 0 then
            self.panic = self.panic - dt
            if self:path_state() ~= "following" then self:wander(12, 4) end
            self:set_animation(on_ice and "slide" or "walk", 2); return
        end
        self.timer = self.timer - dt
        if self.timer <= 0 and self:path_state() ~= "following" then
            self.timer = random(3, 9)
            if random() < 0.6 then self:wander(10, on_ice and 1.8 or 1) end
        end
        if self:path_state() == "following" then self:set_animation(on_ice and random() < 2 and "slide" or "walk") else self:set_animation("idle") end
    end,
})

-- Crabs: scuttle sideways on sand and beaches, nip if hit.
entities.register("creatures:crab", {
    hitbox = { 1.0, 0.6 }, health = 8, model = "crab.geo.json", texture = "crab.png", animations = "crab.animation.json",
    drops = { { "raw_crab", 0, 2 } },
    on_spawn = function(self) self.timer = random(1, 4); self.cd = 0 end,
    on_punch = function(self, player) self.mad = 8; self.target = player end,
    on_step = function(self, dt)
        self.cd = self.cd - dt
        if self.mad and self.mad > 0 then
            self.mad = self.mad - dt
            local name, px, py, pz, d = C.nearest_player(self, 6)
            if name then
                self:go_to(px, py, pz, 2.2)
                if d < 1.4 and self.cd <= 0 then self.cd = 1.5; entities.damage_player(name, 2, "was pinched by a crab") end
                self:set_animation("walk", 1.6); return
            end
        end
        self.timer = self.timer - dt
        if self.timer <= 0 and self:path_state() ~= "following" then
            self.timer = random(2, 7)
            if random() < 0.7 then self:wander(6, 1.2) end
        end
        self:set_animation(self:path_state() == "following" and "walk" or "idle")
    end,
})

-- Frogs: hop about, into the water too.
for _, kind in ipairs({ "temperate", "cold", "warm" }) do
    entities.register("creatures:frog_" .. kind, {
        hitbox = { 0.5, 0.5 }, health = 6, model = "frog.geo.json", texture = "frog_" .. kind .. ".png", animations = "frog.animation.json",
        on_spawn = function(self) self.timer = random(1, 3) end,
        on_punch = function(self) self.timer = 0; self.scared = 2 end,
        on_step = function(self, dt)
            self.timer = self.timer - dt
            if self.timer <= 0 and (self:is_on_ground() or self:is_in_water()) then
                self.timer = (self.scared and self.scared > 0) and 0.7 or (1.5 + random() * 4)
                if self.scared then self.scared = self.scared - 1 end
                if random() < 0.8 then
                    local a = random() * 6.2832
                    local sp = 3
                    local vx, vz = math.cos(a) * sp, math.sin(a) * sp
                    -- try not to hop straight into a wall
                    local x, y, z = self:get_pos()
                    if not C.is_solid(x + vx * 0.4, y + 0.5, z + vz * 0.4) then
                        self:set_yaw(a * 180 / math.pi)
                        self:set_velocity(vx, 5.2, vz)
                        self:set_animation("hop", 1, false)
                    end
                end
            elseif self:is_on_ground() and self.timer > 0.4 then
                self:set_animation("idle")
            end
        end,
    })
end

-- ---------------------------------------------------------------------------
-- Spawning in the water and along shores (the engine's spawner only knows ground)
-- ---------------------------------------------------------------------------
local WATER_RULES = {
    -- kind, chance, group, min_depth, max_nearby
    { "creatures:fish_cod", 0.5, { 3, 6 }, 2, 12 }, { "creatures:fish_salmon", 0.25, { 2, 4 }, 2, 8 },
    { "creatures:fish_clownfish", 0.12, { 2, 3 }, 2, 6 }, { "creatures:fish_tang", 0.12, { 1, 3 }, 2, 6 },
    { "creatures:squid", 0.22, { 1, 2 }, 6, 4 }, { "creatures:dolphin", 0.08, { 2, 4 }, 8, 4 },
    { "creatures:stingray", 0.12, { 1, 1 }, 3, 3 },
}
local SHORE_RULES = {
    { "creatures:frog_temperate", 0.3, { 1, 2 }, "grass", 4 }, { "creatures:frog_cold", 0.1, { 1, 2 }, "snowy_grass", 3 },
    { "creatures:crab", 0.4, { 1, 3 }, "sand", 5 }, { "creatures:penguin", 0.5, { 2, 4 }, "snow_block", 5 },
}
local function surface_at(x, z, y0)
    -- the topmost water block of a column near y0 (search 24 up, 40 down)
    for y = y0 + 24, y0 - 40, -1 do
        if C.is_water(x, y, z) then
            if not C.is_water(x, y + 1, z) and C.is_air(x, y + 1, z) then return y end
            return nil
        end
        if C.is_solid(x, y, z) then return nil end
    end
end
local function count_near(kind, x, y, z, r)
    local list = entities.in_radius(x, y, z, r, kind)
    return list and #list or 0
end
local timer = 0
events.on("update", function(e)
    local dt = e.dt
    if not (entities and entities.get_players and entities.spawn) then return end
    timer = timer - dt
    if timer > 0 then return end
    timer = 4
    local ok, gm = pcall(function() return game and game.get_rule and game.get_rule("doMobSpawning") end)
    if ok and gm == false then return end
    local players = entities.get_players()
    if not players or #players == 0 then return end
    local pl = players[random(#players)]
    for _ = 1, 3 do
        local a, dist = random() * 6.2832, 22 + random() * 22
        local x, z = floor(pl.x + math.cos(a) * dist), floor(pl.z + math.sin(a) * dist)
        local sy = surface_at(x, z, floor(pl.y))
        if sy then
            local depth = C.water_depth_below(x, sy, z, 40)
            local rule = WATER_RULES[random(#WATER_RULES)]
            if depth >= rule[4] and random() < rule[2] and count_near(rule[1], x, sy, z, 48) < rule[5] then
                local n = type(rule[3]) == "table" and random(rule[3][1], rule[3][2]) or 1
                for _ = 1, n do
                    local ty = sy + 0.2 - random() * math.min(depth - 1, 3)
                    if rule[1] == "creatures:stingray" then ty = sy - depth + 1.4 end
                    if rule[1] == "creatures:squid" or rule[1] == "creatures:dolphin" then ty = sy - 1 - random() * math.min(depth - 2, 4) end
                    local tx, tz = x + random(-2, 2) + 0.5, z + random(-2, 2) + 0.5
                    if C.is_water(tx, ty, tz) then entities.spawn(rule[1], tx, ty, tz) end
                end
                return
            end
            -- a shore: find dry land a few blocks off the water's edge
            local rule2 = SHORE_RULES[random(#SHORE_RULES)]
            if random() < rule2[2] then
                for _ = 1, 6 do
                    local lx, lz = x + random(-6, 6), z + random(-6, 6)
                    local gy = C.ground_below(lx, sy + 3, lz, 8)
                    if gy and C.block(lx, gy - 1, lz) == rule2[4] and C.is_air(lx, gy, lz) and count_near(rule2[1], lx, gy, lz, 48) < rule2[5] then
                        local n = random(rule2[3][1], rule2[3][2])
                        for _ = 1, n do entities.spawn(rule2[1], lx + random() , gy, lz + random()) end
                        return
                    end
                end
            end
        end
    end
end)

-- Penguins and polar bears also turn up on snow by themselves
if entities.register_spawn then
    entities.register_spawn({ name = "creatures:penguin", on = { "snow_block", "ice", "snowy_grass" }, min_light = 6, sky = true, chance = 0.05, group = { 2, 5 }, max_nearby = 8 })
end
