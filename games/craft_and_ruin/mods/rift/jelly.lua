-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- The Aether Jelly-Drifter: a translucent bell with a glowing Rift core, stinging crystal tentacles and a few floating satellites, drifting
-- through the Rift and its floating islands. It hovers and pulses (the bell squeezes, it surges forward, then drifts).
--
-- Three sizes share one model and one brain (the SIZES table; add your own the same way):
--   rift:jelly_juvenile   Juvenile  about 1 x 1.3 blocks   shy: drifts away from you, harmless; grows up after a while
--   rift:jelly_mature     Mature    3 x 4                   neutral: leaves you alone until hit, then chases and stings; grows up (rarely)
--   rift:jelly_elder      Elder     5 x 6                   neutral but short-tempered (hit from 12 blocks, stings harder); never grows
-- Drops: Aether Gel (rift:aether_gel), Rift Shard (rift:rift_shard), Vessel Filament (rift:vessel_filament; counts as string).
-- Model, texture and pictures are made by tools/jelly.py.
--   R.jelly_cap        most jellies near a player before no more spawn naturally (default 5)
--   R.jelly_spawn      seconds between spawn tries per player (default 7); set 0 for no natural spawns
local R = RIFT
if not (R and entities and entities.register) then return end
local random, sqrt, floor, sin = math.random, math.sqrt, math.floor, math.sin

R.jelly_cap = R.jelly_cap or 5
R.jelly_spawn = R.jelly_spawn or 7

-- ---- items ------------------------------------------------------------------------------------------------------------------
local function item(name, desc, tex, extra)
    local o = { hardness = 0.0, description = desc, transparent = true, walkable = false, inventory_image = tex }
    for k, v in pairs(extra or {}) do o[k] = v end
    engine.register_block("rift:" .. name, 1, 1, 1, "textures/" .. tex, nil, o)
end
item("aether_gel", "Aether Gel", "rift_aether_gel.png", { groups = { aether_gel = 1 } })
item("rift_shard", "Rift Shard", "rift_shard.png", { groups = { rift_shard = 1 } })
item("vessel_filament", "Vessel Filament", "rift_vessel_filament.png", { groups = { vessel_filament = 1 } })
if survival and survival.register_craft then
    survival.register_craft({ id = "rift:string_from_vessel_filament", type = "shapeless", output = "string", count = 2, recipe = { "rift:vessel_filament" } })
end

-- ---- the three sizes ----------------------------------------------------------------------------------------------------------
-- scale: how much bigger than the 1-block model; hitbox {width, height}; sting: damage and reach; reach: how far away a hit wakes it;
-- grow: { seconds until it grows, the kind it becomes } (nil: never); gel/shard/filament: { fewest, most } drops and the chance of a shard
local SIZES = {
    { name = "rift:jelly_juvenile", title = "Juvenile Jelly-Drifter", scale = 1, hitbox = { 1.0, 1.3 }, health = 6, speed = 0.9, sting = 0, reach = 0,
      grow = { 900, "rift:jelly_mature" }, gel = { 0, 1 }, shard = 0.05, filament = { 0, 1 }, egg = "rift_egg_jelly_juvenile.png" },
    { name = "rift:jelly_mature", title = "Mature Jelly-Drifter", scale = 3, hitbox = { 3.0, 4.0 }, health = 30, speed = 1.5, sting = 3, reach = 12,
      grow = { 2400, "rift:jelly_elder" }, gel = { 1, 3 }, shard = 0.3, filament = { 0, 2 }, egg = "rift_egg_jelly_mature.png" },
    { name = "rift:jelly_elder", title = "Elder Jelly-Drifter", scale = 5, hitbox = { 5.0, 6.0 }, health = 70, speed = 1.9, sting = 5, reach = 20,
      grow = nil, gel = { 3, 6 }, shard = 0.8, filament = { 1, 3 }, egg = "rift_egg_jelly_elder.png" },
}
R.JELLY_SIZES = SIZES

local function drop_loot(self)
    local v = self.v
    local x, y, z = self:get_pos()
    local function give(it, n) if n > 0 then entities.drop_item(it, n, x, y + v.hitbox[2] * 0.4, z) end end
    give("rift:aether_gel", random(v.gel[1], v.gel[2]))
    give("rift:vessel_filament", random(v.filament[1], v.filament[2]))
    if random() < v.shard then give("rift:rift_shard", v.scale >= 5 and random(1, 3) or 1) end
end

-- the next spot to drift to: nearby, a little above whatever is below it (or level, over the void)
local function pick_target(self)
    local x, y, z = self:get_pos()
    local r = 6 + self.v.scale * 2
    local a, d = random() * 6.2832, 2 + random() * r
    local tx, tz = x + math.cos(a) * d, z + math.sin(a) * d
    local ty = y + (random() - 0.5) * 4
    local ground
    for dy = 0, 20 do
        if engine.is_opaque(floor(tx), floor(y) - dy, floor(tz)) then ground = floor(y) - dy + 1; break end
    end
    if ground then ty = math.max(ty, ground + 1.5 + self.v.scale * 0.4) end
    if R.void_y then ty = math.max(ty, R.void_y + 6) end
    self.tx, self.ty, self.tz = tx, ty, tz
end

-- move toward a point with the jelly's pulse: a surge on every squeeze, a drift in between
local function drift(self, dt, tx, ty, tz, speed)
    local x, y, z = self:get_pos()
    local dx, dy, dz = tx - x, ty - y, tz - z
    local d = sqrt(dx * dx + dy * dy + dz * dz)
    if d < 0.5 then self:set_velocity(0, 0, 0); return d end
    self.phase = (self.phase or 0) + dt * (self.v.scale >= 3 and 1.3 or 2.2)
    local surge = 0.35 + 0.65 * math.max(0, sin(self.phase))
    local s = speed * surge
    local vx, vy, vz = dx / d * s, dy / d * s, dz / d * s
    if engine.is_opaque(floor(x + vx * 0.6), floor(y + 0.5 + vy * 0.6), floor(z + vz * 0.6)) then vy = speed; vx, vz = vx * 0.3, vz * 0.3 end   -- a wall: up and over
    self:set_velocity(vx, vy, vz)
    if dx * dx + dz * dz > 0.04 then self:set_yaw(math.atan2 and math.atan2(dz, dx) * 180 / math.pi or math.atan(dz, dx) * 180 / math.pi) end
    return d
end

for _, v in ipairs(SIZES) do
    entities.register(v.name, {
        hitbox = v.hitbox, health = v.health, gravity = false, collides = true, solid = false, despawn = true, scale = v.scale,
        model = "jelly_drifter.geo.json", texture = "jelly_drifter.png", animations = "jelly_drifter.animation.json",
        on_spawn = function(self, saved)
            self.v = v; self.age = type(saved) == "table" and saved.age or 0
            self.timer = 0; self.phase = random() * 6.28
        end,
        on_save = function(self) return nil end,
        on_punch = function(self, player, item, damage)
            if self.dying then return true end
            self.hurt_t = 0.4; self.angry = player
            self.alert = 20
        end,
        on_death = function(self)
            if self.dying then return false end
            self.dying = 1.3; self:set_velocity(0, 0, 0); self:set_animation("death", 1, false)
            self:set_health(self:get_max_health())
            return true
        end,
        on_step = function(self, dt)
            self.v = self.v or v
            if self.dying then
                self.dying = self.dying - dt
                if self.dying <= 0 then drop_loot(self); self:remove() end
                return
            end
            if (self.hurt_t or 0) > 0 then self.hurt_t = self.hurt_t - dt; self:set_animation("hurt", 1, false); return end
            -- growing up
            self.age = (self.age or 0) + dt
            if v.grow and self.age > v.grow[1] then
                local x, y, z = self:get_pos()
                self:remove(); entities.spawn(v.grow[2], x, y + 0.5, z, { age = 0 }); return
            end
            local x, y, z = self:get_pos()
            local name, px, py, pz, d = entities.nearest_player(x, y, z, 40)
            self.alert = math.max(0, (self.alert or 0) - dt)
            if v.sting > 0 and name and self.alert > 0 and d < 40 then          -- provoked: chase and sting
                local dd = drift(self, dt, px, py + 1.0, pz, v.speed * 2.2)
                self:set_animation("swim")
                self.sting_cd = math.max(0, (self.sting_cd or 0) - dt)
                if dd < v.hitbox[1] * 0.6 + 1.2 and self.sting_cd <= 0 then
                    entities.damage_player(name, v.sting, "was stung by an Aether Jelly-Drifter")
                    self.sting_cd = 1.5
                end
                return
            end
            if v.sting == 0 and name and d < 7 then                              -- shy: drift away
                local ax, az = x - px, z - pz
                local l = sqrt(ax * ax + az * az) + 0.001
                drift(self, dt, x + ax / l * 6, y + 1, z + az / l * 6, v.speed * 2)
                self:set_animation("swim")
                return
            end
            self.timer = self.timer - dt
            if self.timer <= 0 or not self.tx then self.timer = 4 + random() * 5; pick_target(self) end
            local dd = drift(self, dt, self.tx, self.ty, self.tz, v.speed)
            self:set_animation(dd < 0.6 and "idle" or "swim")
            if dd < 0.6 then self.timer = math.min(self.timer, 1.5) end
        end,
    })
end

-- ---- spawn eggs (singleplayer / hosting) --------------------------------------------------------------------------------------
if engine.register_item_use then
    for _, v in ipairs(SIZES) do
        local egg = "rift:egg_jelly_" .. v.name:match("jelly_(%a+)")
        item(egg:sub(6), v.title .. " Spawn Egg", v.egg)
        engine.register_item_use(egg, function(pointed)
            if pointed.repeat_click or not pointed.above then return false end
            local a = pointed.above
            local made = entities.spawn(v.name, a.x + 0.5, a.y + 1, a.z + 0.5, { egg = true })
            if made == nil and not (engine.is_server and engine.is_server()) then return false end
            if creatures and creatures.consume_held and not creatures.is_creative() then creatures.consume_held(egg) end
            return true
        end)
    end
end
if creative and creative.register_tab then
    creative.register_tab({ name = "Rift Creatures", icon = "rift:rift_shard", items = { "rift:aether_gel", "rift:rift_shard", "rift:vessel_filament",
        "rift:egg_jelly_juvenile", "rift:egg_jelly_mature", "rift:egg_jelly_elder" } })
end

-- ---- natural spawns: only in the Rift, in the open air near an island ---------------------------------------------------------
local clock_t = 0
local function try_spawn(player)
    local ang, dist = random() * 2 * math.pi, 16 + random() * 22
    local x = floor(player.x + math.cos(ang) * dist)
    local z = floor(player.z + math.sin(ang) * dist)
    local y = floor(player.y + random(-6, 10))
    if R.void_y and y < R.void_y + 8 then return end
    for dx = -1, 1 do for dy = 0, 2 do for dz = -1, 1 do                         -- room for a juvenile at least
        if engine.get_block_name(x + dx, y + dy, z + dz) ~= "air" then return end
    end end end
    local n = 0
    for _, v in ipairs(SIZES) do local l = entities.in_radius(player.x, player.y, player.z, 64, v.name); n = n + (l and #l or 0) end
    if n >= R.jelly_cap then return end
    local roll = random()
    local kind = roll < 0.65 and SIZES[1] or (roll < 0.95 and SIZES[2] or SIZES[3])
    if kind.scale > 1 then                                                          -- big ones need much more air
        local r = kind.scale
        for dx = -r, r, r do for dy = 0, kind.hitbox[2], 2 do for dz = -r, r, r do
            if engine.is_opaque(x + dx, y + floor(dy), z + dz) then kind = SIZES[1]; break end
        end end end
    end
    entities.spawn(kind.name, x + 0.5, y, z + 0.5, { natural = true })
end
events.on("update", function(e)
    if R.jelly_spawn <= 0 then return end
    if engine.is_authority and not engine.is_authority() then return end
    if engine.is_in_game and not engine.is_in_game() and not (engine.is_server and engine.is_server()) then return end
    if not (dimensions and dimensions.current and dimensions.current() == "rift:rift") then return end
    clock_t = clock_t + (e.dt or 0)
    if clock_t < R.jelly_spawn then return end
    clock_t = 0
    local ok, players = pcall(entities.get_players)
    if not ok or not players then return end
    for _, p in ipairs(players) do if random() < 0.5 then pcall(try_spawn, p) end end
end)
print("[Rift] Aether Jelly-Drifters ready")
