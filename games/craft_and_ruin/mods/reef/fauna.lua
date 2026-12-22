-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- Reef fauna (stage 2). Needs the creatures mod (it supplies creatures.swimmer, the swimming-mob brain).
--   reef:tide_glider    Abyssal Tide-Glider: a huge bioluminescent ray gliding mid-water. Harmless. Drops pearl dust and abyssal fiber.
--   reef:deep_jelly     Deep Jelly-Drifter: a frosted bell that pulses and drifts; its tentacles sting if you swim into it.
--                       Drops luminous gel (a catalyst at the enchanting bell) and abyssal fiber.
--   reef:guardian       Sunken Reef Guardian: a mossy verdigris construct that stays dormant beside a sunken landmark until you come
--                       within 5 blocks (or hit it), then walks the seabed after you and slams. Goes back to sleep when you leave.
-- Tune:  reef.fauna = { glider_cap = 3, jelly_cap = 6, spawn_every = 6, guardians = true, guardian_damage = 7, wake_radius = 5 }
-- Models / textures come from tools/fauna.py (Python + Pillow); change the script and run it again.
reef.fauna = reef.fauna or { glider_cap = 3, jelly_cap = 6, spawn_every = 6, guardians = true, guardian_damage = 7, wake_radius = 5, deep = 12 }
local F = reef.fauna
if not (entities and entities.register and creatures and creatures.swimmer) then return end
local C = creatures
local random, floor, sqrt = math.random, math.floor, math.sqrt

entities.register("reef:tide_glider", C.swimmer{
    hitbox = { 2.6, 0.9 }, health = 40, model = "tide_glider.geo.json", texture = "tide_glider.png", animations = "tide_glider.animation.json",
    drops = { { "reef:pearl_dust", 0, 2 }, { "reef:abyssal_fiber", 0, 2 } }, speed = 1.6, range = 26, retarget = 7, min_depth = 8, depth_span = 9, surface_gap = 4,
})

local function sting_step(self, dt, x, y, z)
    self.sting_cd = math.max(0, (self.sting_cd or 0) - dt)
    local name, px, py, pz, d = entities.nearest_player(x, y, z, 2.2)
    if name and self.sting_cd <= 0 and math.abs(py + 0.9 - (y + 0.5)) < 1.8 then
        entities.damage_player(name, 2, "was stung by a Deep Jelly-Drifter")
        if effects and effects.apply and effects.get_def and effects.get_def("magic:nausea") then pcall(effects.apply, name, "magic:nausea", { duration = 5, level = 1 }) end
        self.sting_cd = 2
    end
    return false
end
entities.register("reef:deep_jelly", C.swimmer{
    hitbox = { 1.2, 1.6 }, health = 8, model = "deep_jelly.geo.json", texture = "deep_jelly.png", animations = "deep_jelly.animation.json",
    drops = { { "reef:luminous_gel", 0, 2 }, { "reef:abyssal_fiber", 0, 1 } }, speed = 0.8, range = 9, retarget = 5, min_depth = 6, depth_span = 10, surface_gap = 3,
    step = sting_step,
})

-- ---- the guardian ----------------------------------------------------------------------------------------------------------
entities.register("reef:guardian", {
    hitbox = { 1.4, 2.9 }, health = 90, gravity = false, collides = true, solid = true, model = "reef_guardian.geo.json", texture = "reef_guardian.png",
    animations = "reef_guardian.animation.json", despawn = false,
    drops = { { "verdigris_masonry", 2, 5 }, { "reef:pearl_dust", 3, 7 }, { "reef:abyssal_fiber", 0, 2 } },
    on_spawn = function(self) self.state = "dormant"; self.t = 0; self.away = 0; self:set_animation("dormant", 1, true) end,
    on_punch = function(self) if self.state == "dormant" then self.state = "waking"; self.t = 1.6; self:set_animation("wake", 1, false) end end,
    on_step = function(self, dt)
        local x, y, z = self:get_pos()
        local name, px, py, pz, d = entities.nearest_player(x, y, z, 34)
        if self.state == "dormant" then
            self:set_velocity(0, 0, 0)
            if name and d < F.wake_radius then self.state = "waking"; self.t = 1.6; self:set_animation("wake", 1, false) end
            return
        elseif self.state == "waking" then
            self:set_velocity(0, 0, 0); self.t = self.t - dt
            if self.t <= 0 then self.state = "awake"; self.away = 0; self:set_animation("walk", 1, true) end
            return
        end
        -- awake
        if not name then
            self.away = self.away + dt
            self:set_velocity(0, 0, 0)
            if self.away > 15 then self.state = "dormant"; self:set_animation("dormant", 1, true) end
            return
        end
        self.away = 0
        self.cd = math.max(0, (self.cd or 0) - dt)
        local dx, dz = px - x, pz - z
        local dh = sqrt(dx * dx + dz * dz)
        if self.slam then
            self.slam = self.slam - dt
            self:set_velocity(0, 0, 0)
            if self.slam <= 0 then
                self.slam = nil
                local n2, _, _, _, d2 = entities.nearest_player(x, y, z, 3.2)
                if n2 and d2 < 3.2 then entities.damage_player(n2, F.guardian_damage, "was crushed by a Sunken Reef Guardian") end
                self:set_animation("walk", 1, true)
            end
            return
        end
        if dh < 2.6 and self.cd <= 0 then
            self.slam = 0.45; self.cd = 2.2; self:set_animation("slam", 1, false); self:set_yaw(C.yaw_to(dx, dz)); return
        end
        -- walk the seabed
        local ground = C.ground_below(x, y + 1, z, 8)
        local vy = ground and math.max(-2, math.min(2, (ground - y) * 4)) or -1
        local s = 2.0
        local vx, vz = 0, 0
        if dh > 1.5 then vx, vz = dx / dh * s, dz / dh * s end
        if engine.is_opaque(floor(x + vx * 0.5), floor(y + 0.5), floor(z + vz * 0.5)) then vy = 3; vx, vz = vx * 0.4, vz * 0.4 end   -- a step up
        self:set_velocity(vx, vy, vz)
        if dh > 0.3 then self:set_yaw(C.yaw_to(dx, dz)) end
        self:set_animation(dh > 1.5 and "walk" or "idle", 1, true)
    end,
})

-- ---- spawning --------------------------------------------------------------------------------------------------------------
local function count(kind, x, y, z, r) local l = entities.in_radius(x, y, z, r, kind); return l and #l or 0 end
local function surface_water(x, z, y0)
    for y = y0 + 20, y0 - 40, -1 do
        if C.is_water(x, y, z) then
            if not C.is_water(x, y + 1, z) then return y end
            return nil
        end
        if C.is_solid(x, y, z) then return nil end
    end
end
local timer, gtimer = 0, 3
local guarded, tries = {}, {}
local return_ok
do
    local s = engine.get_storage and engine.get_storage("reef:guardians")
    if s and s ~= "" then for k in s:gmatch("[^;]+") do guarded[k] = true end end
end
local function save_guarded() local t = {}; for k in pairs(guarded) do t[#t + 1] = k end; if engine.set_storage then engine.set_storage("reef:guardians", table.concat(t, ";")) end end

local function spawn_wildlife(pl)
    local a, dist = random() * 6.2832, 20 + random() * 24
    local x, z = floor(pl.x + math.cos(a) * dist), floor(pl.z + math.sin(a) * dist)
    local sy = surface_water(x, z, floor(pl.y))
    if not sy then return end
    local depth = C.water_depth_below(x, sy, z, 60)
    if depth < F.deep then return end
    if random() < 0.35 then
        if count("reef:tide_glider", x, sy, z, 70) >= F.glider_cap then return end
        local ty = sy - 5 - random() * math.min(depth - 8, 10)
        if C.is_water(x, ty, z) then entities.spawn("reef:tide_glider", x + 0.5, ty, z + 0.5) end
    else
        if count("reef:deep_jelly", x, sy, z, 60) >= F.jelly_cap then return end
        for _ = 1, random(2, 4) do
            local ty = sy - 4 - random() * math.min(depth - 6, 12)
            local tx, tz = x + random(-3, 3) + 0.5, z + random(-3, 3) + 0.5
            if C.is_water(tx, ty, tz) and C.is_water(tx, ty + 1, tz) then entities.spawn("reef:deep_jelly", tx, ty, tz) end
        end
    end
end

function reef.spawn_guardians(pl) return reef._spawn_guardians(pl) end
local function spawn_guardians(pl)
    if not (F.guardians and reef.landmark_chunk and get_surface_height) then return end
    local pcx, pcz = floor(pl.x / 16), floor(pl.z / 16)
    for cx = pcx - 3, pcx + 3 do for cz = pcz - 3, pcz + 3 do
        local key = cx .. "," .. cz
        if not guarded[key] and reef.landmark_chunk(cx, cz) then
            local cxm, czm = cx * 16 + 8, cz * 16 + 8
            local fy = get_surface_height(cxm, czm)
            if fy and fy < (terrain and terrain.SEA or 62) - 16 then               -- deep enough: it is a reef chunk
                tries[key] = (tries[key] or 0) + 1
                if tries[key] > 4 then guarded[key] = true; save_guarded() end
                -- beside the landmark (it covers about 7 blocks around the centre): try a ring of spots
                for _, rad in ipairs({ 9, 11, 13 }) do for k = 0, 7 do
                    local gx = floor(cxm + math.cos(k * 0.7854) * rad); local gz = floor(czm + math.sin(k * 0.7854) * rad)
                    local gy = C.ground_below(gx, (terrain and terrain.SEA or 62) - 3, gz, 70)
                    if gy and C.is_water(gx, gy + 0.5, gz) and C.is_water(gx, gy + 3.2, gz) then
                        entities.spawn("reef:guardian", gx + 0.5, gy, gz + 0.5)
                        guarded[key] = true; save_guarded(); return_ok = true; break
                    end
                end if guarded[key] then break end end
            end
        end
    end end
end

reef._spawn_guardians = spawn_guardians
events.on("update", function(e)
    if engine.is_authority and not engine.is_authority() then return end
    if not (entities.get_players and entities.spawn) then return end
    local ok, gm = pcall(function() return game and game.get_rule and game.get_rule("doMobSpawning") end)
    if ok and gm == false then return end
    timer = timer - e.dt; gtimer = gtimer - e.dt
    if timer > 0 and gtimer > 0 then return end
    local players = entities.get_players()
    if not players or #players == 0 then return end
    local pl = players[random(#players)]
    if timer <= 0 then timer = F.spawn_every; local ok, err = pcall(spawn_wildlife, pl); if not ok then print('[Reef] wildlife spawn: ' .. tostring(err)) end end
    if gtimer <= 0 then gtimer = 8; local ok, err = pcall(spawn_guardians, pl); if not ok then print('[Reef] guardian spawn: ' .. tostring(err)) end end
end)

-- spawn eggs (single player / hosting), like the creatures mod's
if engine.register_item_use then
    for _, k in ipairs({ { "tide_glider", "Tide-Glider" }, { "deep_jelly", "Deep Jelly-Drifter" }, { "guardian", "Reef Guardian" } }) do
        local egg = "reef:egg_" .. k[1]
        engine.register_block(egg, 1, 1, 1, "reef_luminous_gel.png", nil, { description = k[2] .. " Spawn Egg", hardness = 0, transparent = true, walkable = false, inventory_image = "reef_luminous_gel.png" })
        engine.register_item_use(egg, function(pointed)
            if pointed.repeat_click or not (pointed.above or pointed.fluid) then return false end
            local a = pointed.fluid or pointed.above
            local made = entities.spawn("reef:" .. k[1], a.x + 0.5, a.y + 0.5, a.z + 0.5, { egg = true })
            if made == nil and not (engine.is_server and engine.is_server()) then return false end
            if creatures.consume_held and not (creatures.is_creative and creatures.is_creative()) then creatures.consume_held(egg) end
            return true
        end)
    end
    if creative and creative.register_tab then
        pcall(creative.register_tab, { name = "Reef Creatures", icon = "reef:luminous_gel", items = { "reef:egg_tide_glider", "reef:egg_deep_jelly", "reef:egg_guardian" } })
    end
end
print("[Reef] fauna ready")
