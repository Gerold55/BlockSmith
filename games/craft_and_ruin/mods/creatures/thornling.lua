-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- The Thornling: a lost guardian of the wilds, a withered tree-skeleton wrapped in vines that shoots thorn arrows. It keeps its
-- distance (backs off when you close in, creeps up when you're far), stops to draw its bow and shoots. Comes out in the dark.
-- Four variants share one model and one brain (the VARIANTS table below; add your own the same way):
--   creatures:thornling           Forest Thornling   common in forests, jungles, swamps and overgrown ground
--   creatures:thornling_ruins     Ruins Thornling    found on old stonework; more armour (takes less damage), harder vines
--   creatures:thornling_blossom   Blossom Thornling  rare, covered in flowering vines; the best chance of Ancient Sap
--   creatures:thornling_withered  Withered Thornling barren lands (desert, badlands, savanna); drier, faster, shoots more often, hits harder
local C = creatures
if not (entities and entities.register) then return end
local random, sqrt = math.random, math.sqrt

local ARROW_SPEED, ARROW_GRAVITY, ARROW_DAMAGE = 20, 9, 4          -- (a variant can hit harder: see `damage`)

entities.register("creatures:thorn_arrow", {
    hitbox = { 0.2, 0.2 }, health = 100, gravity = false, collides = false, solid = false, despawn = true, knockback = false,
    model = "thorn_arrow.geo.json", texture = "thorn_arrow.png", animations = "thorn_arrow.animation.json",
    on_spawn = function(self, data)
        data = type(data) == "table" and data or {}
        self.vx, self.vy, self.vz = data.vx or 0, data.vy or 0, data.vz or 0
        self.life = 6; self.stuck = nil; self.shooter = data.shooter; self.damage = data.damage or ARROW_DAMAGE
        self:set_yaw(C.yaw_to(self.vx, self.vz))
    end,
    on_punch = function() return true end,
    on_step = function(self, dt)
        if self.stuck then
            self.stuck = self.stuck - dt
            if self.stuck <= 0 then self:remove() end
            return
        end
        self.life = self.life - dt
        if self.life <= 0 then self:remove(); return end
        local x, y, z = self:get_pos()
        self.vy = self.vy - ARROW_GRAVITY * dt
        local nx, ny, nz = x + self.vx * dt, y + self.vy * dt, z + self.vz * dt
        local dist = sqrt((nx - x) ^ 2 + (ny - y) ^ 2 + (nz - z) ^ 2)
        local steps = math.max(1, math.ceil(dist / 0.4))
        for i = 1, steps do
            local t = i / steps
            local sx, sy, sz = x + (nx - x) * t, y + (ny - y) * t, z + (nz - z) * t
            if C.is_solid(sx, sy, sz) then                                   -- hit a block: stick in it for a moment
                self:set_pos(sx, sy, sz); self:set_velocity(0, 0, 0); self.stuck = 4
                return
            end
            local name, px, py, pz, d = entities.nearest_player(sx, sy - 0.9, sz, 1.4)
            if name and math.abs(sy - (py + 0.9)) < 1.0 then
                entities.damage_player(name, self.damage or ARROW_DAMAGE, "was shot by a Thornling")
                self:remove(); return
            end
        end
        self:set_velocity(self.vx, self.vy, self.vz)
        self:set_yaw(C.yaw_to(self.vx, self.vz))
    end,
})

local function shoot(self, px, py, pz)
    local x, y, z = self:get_pos()
    local ex, ey, ez = x, y + 1.9, z                                                  -- (the archer is tall: arrows leave at its bow hand)
    local tx, ty, tz = px, py + 1.2, pz
    local dx, dy, dz = tx - ex, ty - ey, tz - ez
    local d = sqrt(dx * dx + dy * dy + dz * dz)
    local t = d / ARROW_SPEED
    dy = dy + 0.5 * ARROW_GRAVITY * t * t                                      -- aim up for the drop
    local spread = 0.05 + d * 0.004
    dx, dy, dz = dx + (random() - 0.5) * spread * d, dy + (random() - 0.5) * spread * d * 0.5, dz + (random() - 0.5) * spread * d
    local l = sqrt(dx * dx + dy * dy + dz * dz)
    entities.spawn("creatures:thorn_arrow", ex + dx / l * 0.8, ey + dy / l * 0.8, ez + dz / l * 0.8,
        { vx = dx / l * ARROW_SPEED, vy = dy / l * ARROW_SPEED, vz = dz / l * ARROW_SPEED, damage = self.v.damage })
end

-- ---- the variants ------------------------------------------------------------------------------------------------------------------
-- health, damage (of each arrow), cooldown {min, max} seconds between shots, walk (speed), close (backs off under this many blocks),
-- far (creeps up beyond this), armour (share of each hit it shrugs off), sap (chance of Ancient Sap), egg name
local VARIANTS = {
    { name = "creatures:thornling",          texture = "thornling.png",          health = 20, damage = 4, cooldown = { 1.6, 2.8 }, walk = 2.2, run = 3.2, close = 6, far = 15, armour = 0,    sap = 0.06, title = "Forest Thornling" },
    { name = "creatures:thornling_ruins",    texture = "thornling_ruins.png",    health = 30, damage = 4, cooldown = { 1.6, 2.8 }, walk = 2.2, run = 3.2, close = 6, far = 15, armour = 0.3,  sap = 0.15, title = "Ruins Thornling" },
    { name = "creatures:thornling_blossom",  texture = "thornling_blossom.png",  health = 20, damage = 4, cooldown = { 1.6, 2.8 }, walk = 2.2, run = 3.2, close = 6, far = 15, armour = 0,    sap = 0.30, title = "Blossom Thornling" },
    { name = "creatures:thornling_withered", texture = "thornling_withered.png", health = 24, damage = 5, cooldown = { 1.0, 1.9 }, walk = 2.6, run = 3.8, close = 4, far = 12, armour = 0,    sap = 0.10, title = "Withered Thornling" },
}
C.THORNLING_VARIANTS = VARIANTS
C.THORNLING_KINDS = {}
for _, v in ipairs(VARIANTS) do C.THORNLING_KINDS[#C.THORNLING_KINDS + 1] = v.name end

-- What a Thornling leaves behind: Vine Fiber (common), Thorn, Leaf Cluster (sometimes), Ancient Sap (rare; the chance depends on the variant)
local function drop_loot(self)
    local x, y, z = self:get_pos()
    local function give(item, n) if n > 0 then entities.drop_item(item, n, x, y + 0.6, z) end end
    give("vine_fiber", random(1, 3))
    give("thorn_shard", random(0, 2))
    if random() < 0.5 then give("leaf_cluster", 1) end
    if random() < self.v.sap then give("ancient_sap", 1) end
end

for _, v in ipairs(VARIANTS) do
    entities.register(v.name, {
        hitbox = { 0.6, 2.2 }, health = v.health, despawn = true,
        model = "thornling.geo.json", texture = v.texture, animations = "thornling.animation.json",
        on_spawn = function(self) self.v = v; self.cd = 1.5 + random(); self.drawing = 0; self.timer = 0 end,
        on_punch = function(self, player, item, damage)
            if self.dying then return true end                              -- already falling apart: no more hits
            self.alert = 15; self.hurt_t = 0.4
            if v.armour > 0 and damage then                                  -- armour: it shrugs off part of the hit
                self:set_health(math.min(self:get_max_health(), self:get_health() + damage * v.armour))
            end
        end,
        on_death = function(self)
            if self.dying then return false end
            self.dying = 1.3; self:stop(); self:set_animation("death", 1, false)    -- play the collapse, then drop the loot (below)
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
            if (self.hurt_t or 0) > 0 then                                   -- flinch
                self.hurt_t = self.hurt_t - dt
                self:set_animation("hurt", 1, false)
                return
            end
            self.cd = self.cd - dt
            local x, y, z = self:get_pos()
            local name, px, py, pz, d = entities.nearest_player(x, y, z, 26)
            local sees = name and self:can_see(px, py + 1.4, pz)
            if name and (sees or (self.alert or 0) > 0) then
                if self.alert then self.alert = self.alert - dt end
                self.last = { px, py, pz }
                if self.drawing > 0 then                                       -- holding the bow drawn: stand and aim
                    self.drawing = self.drawing - dt
                    self:stop(); self:look_at(px, pz)
                    self:set_animation("aim")
                    if self.drawing <= 0 then
                        shoot(self, px, py, pz); self:set_animation("shoot", 1, false)
                        self.cd = v.cooldown[1] + random() * (v.cooldown[2] - v.cooldown[1])
                    end
                    return
                end
                if d < v.close then                                            -- too close: back off
                    local ax, az = x - px, z - pz
                    local l = sqrt(ax * ax + az * az) + 0.001
                    self:go_to(x + ax / l * 8, y, z + az / l * 8, v.run)
                    self:set_animation("run")
                elseif d > v.far and sees then
                    self:go_to(px, py, pz, v.walk); self:set_animation("walk")
                else
                    self:stop(); self:look_at(px, pz)
                    self:set_animation("aim")
                    if self.cd <= 0 and sees then self.drawing = 0.9 end
                end
                return
            end
            if self.last and self:path_state() ~= "arrived" then               -- lost sight: go to where it was
                self:go_to(self.last[1], self.last[2], self.last[3], v.walk)
                self:set_animation("walk")
                if self:path_state() ~= "following" then self.last = nil end
                return
            end
            self.timer = self.timer - dt
            if self.timer <= 0 and self:path_state() ~= "following" then
                self.timer = random(4, 9); if random() < 0.6 then self:wander(10, 1) end
            end
            self:set_animation(self:path_state() == "following" and "walk" or "idle")
        end,
    })
end

-- Caves and dark places: the Forest Thornling still turns up on stone in the dark, as it always did
if entities.register_spawn then
    entities.register_spawn({ name = "creatures:thornling", on = { "stone" }, max_light = 7, chance = 0.05, group = { 1, 1 }, max_nearby = 4 })
end

-- ---- Where they come from (the surface, in the dark) --------------------------------------------------------------------------
-- Forest Thornlings in forests, jungles, swamps and taigas; rare Blossom ones among the flowers; Withered ones in barren lands;
-- Ruins ones where old stonework is. Every few seconds each player gets one try at a spot 24-44 blocks away.
local FOREST = { forest = 1, birch_forest = 1, dark_forest = 1, flower_forest = 1, jungle = 1, swamp = 1, taiga = 1, mangrove_swamp = 1 }
local FLOWERY = { forest = 0.06, birch_forest = 0.06, flower_forest = 0.3 }
local BARREN = { desert = 1, badlands = 1, savanna = 1, eroded_badlands = 1, wooded_badlands = 1, basalt_hills = 1, sulfur_flats = 1 }
local RUIN_BLOCKS = { stonebricks = true }
local NATURAL_CAP = 3
local clock_t = 0
local function try_spawn(player)
    local ang, dist = random() * 2 * math.pi, 24 + random() * 20
    local x, z = math.floor(player.x + math.cos(ang) * dist), math.floor(player.z + math.sin(ang) * dist)
    local top = get_surface_height and get_surface_height(x, z)
    if not top then return end
    local y = top
    for dy = 3, -3, -1 do                                                   -- the ground near that height (trees and roofs: skip if none)
        local g = engine.get_block_name(x, top + dy, z)
        if g ~= "air" and g ~= "water" and g ~= "flowing_water" and engine.get_block_name(x, top + dy + 1, z) == "air"
            and engine.get_block_name(x, top + dy + 2, z) == "air" and engine.get_block_name(x, top + dy + 3, z) == "air" then
            y = top + dy; break
        end
        if dy == -3 then return end
    end
    if engine.get_light_level and engine.get_light_level(x, y + 1, z) > 7 then return end
    local ground = engine.get_block_name(x, y, z)
    local biome = get_biome and get_biome(x, z) or ""
    local kind
    if RUIN_BLOCKS[ground] then kind = "creatures:thornling_ruins"
    elseif BARREN[biome] then kind = "creatures:thornling_withered"
    elseif FOREST[biome] then kind = (FLOWERY[biome] and random() < FLOWERY[biome]) and "creatures:thornling_blossom" or "creatures:thornling"
    else return end
    local n = 0
    for _, k in ipairs(C.THORNLING_KINDS) do local l = entities.in_radius(player.x, player.y, player.z, 48, k); n = n + (l and #l or 0) end
    if n >= NATURAL_CAP then return end
    entities.spawn(kind, x + 0.5, y + 1, z + 0.5, { natural = true })
end
events.on("update", function(e)
    if engine.is_authority and not engine.is_authority() then return end
    if C.is_server == false and engine.is_in_game and not engine.is_in_game() then return end
    clock_t = clock_t + (e.dt or 0)
    if clock_t < 6 then return end
    clock_t = 0
    local ok, players = pcall(entities.get_players)
    if not ok or not players then return end
    for _, p in ipairs(players) do if random() < 0.35 then pcall(try_spawn, p) end end
end)
