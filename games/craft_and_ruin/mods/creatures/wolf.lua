-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- Wolves (model + textures + animations made by tools/gen_creatures.py: walk, run, idle, sit, attack).
-- Like Minecraft's:
--   * a wild wolf ignores you until you hit it; then it and every wolf within 16 blocks (its pack) go for you;
--   * wolves hunt sheep nearby (switch off with `creatures.wolves_hunt = false`);
--   * right-click a wild wolf holding a BONE: one try in three tames it (it gets a red collar);
--   * a tame wolf follows its owner (catches up, or teleports to them if far behind); right-click it to make it
--     sit / follow again. (It does not fight for its owner yet - when hit it just runs a few steps.)
-- Wolves give way to each other like every other creature (creatures.give_way).
local C = creatures
if not (entities and entities.register) then return end
local random = math.random

if creatures.wolves_hunt == nil then creatures.wolves_hunt = true end

local function bite(self, name, d, dt)
    self.hit_cd = self.hit_cd - dt
    if d < 2.0 and self.hit_cd <= 0 then
        self.hit_cd = 1.0
        self:set_animation("attack", 1, false)
        entities.damage_player(name, 4, "was bitten by a wolf")
    end
end

entities.register("creatures:wolf", {
    hitbox = { 0.6, 0.85 }, health = 8, model = "wolf.geo.json", texture = "wolf.png", animations = "wolf.animation.json",
    drops = { { "bone", 0, 1 } },
    on_spawn = function(self) self.timer = random(2, 6); self.rage = 0; self.hit_cd = 0; self.prey = nil end,
    on_punch = function(self, player)
        self.rage = 30
        local x, y, z = self:get_pos()
        for _, o in ipairs(entities.in_radius(x, y, z, 16, "creatures:wolf") or {}) do
            if o ~= self then o.rage = 30 end
        end
    end,
    on_right_click = function(self, player, held)
        if held ~= "bone" then return end
        C.consume_held("bone")
        if random() < 1 / 3 then
            C.say(player, "The wolf is tame!")
            C.swap(self, "creatures:wolf_tame", type(player) == "string" and player or (player and player.name) or "")
        else
            C.say(player, "The wolf didn't trust you this time.")
        end
    end,
    on_step = function(self, dt)
        self.hit_cd = self.hit_cd - dt
        if self.rage > 0 then
            self.rage = self.rage - dt
            local name, px, py, pz, d = C.nearest_player(self, 24)
            if name then
                self:go_to(px, py, pz, 5.0)
                bite(self, name, d, dt)
                if self.hit_cd < 0.7 then self:set_animation("run", 1.2) end
                return
            end
        end
        -- hunting: sheep within 12 blocks
        if creatures.wolves_hunt then
            local x, y, z = self:get_pos()
            local best, bd = nil, 144
            for _, o in ipairs(entities.in_radius(x, y, z, 12) or {}) do
                if o.name and o.name:sub(1, 6) == "sheep:" then
                    local ox, _, oz = o:get_pos()
                    local dd = (ox - x) ^ 2 + (oz - z) ^ 2
                    if dd < bd then best, bd = o, dd end
                end
            end
            if best then
                local bx, by, bz = best:get_pos()
                self:go_to(bx, by, bz, 4.5)
                if bd < 4 and self.hit_cd <= 0 then
                    self.hit_cd = 1.5
                    self:set_animation("attack", 1, false)
                    best:damage(2)
                end
                self:set_animation("run", 1)
                return
            end
        end
        if C.give_way(self, dt, 1) then self:set_animation("idle"); return end
        self.timer = self.timer - dt
        if self.timer <= 0 and self:path_state() ~= "following" then
            self.timer = random(4, 10)
            if random() < 0.6 then self:wander(10, 1) end
        end
        self:set_animation(self:path_state() == "following" and "walk" or "idle")
    end,
})

-- Tame wolf: remembers its owner's name.
entities.register("creatures:wolf_tame", {
    hitbox = { 0.6, 0.85 }, health = 20, model = "wolf.geo.json", texture = "wolf_tame.png", animations = "wolf.animation.json",
    drops = { { "bone", 0, 1 } },
    on_spawn = function(self, saved)
        self.owner = type(saved) == "string" and saved:match("^[^|]*") or ""
        self.sit = type(saved) == "string" and saved:find("|sit", 1, true) ~= nil
        self.timer = random(2, 5)
    end,
    on_save = function(self) return (self.owner or "") .. (self.sit and "|sit" or "") end,
    on_right_click = function(self, player, held)
        self.sit = not self.sit
        if self.sit then self:stop() end
        C.say(player, self.sit and "The wolf sits." or "The wolf follows you.")
    end,
    on_punch = function(self) self:wander(8, 4) end,
    on_step = function(self, dt)
        if self.sit then self:set_animation("sit"); return end
        local x, y, z = self:get_pos()
        local owner
        for _, p in ipairs(entities.get_players() or {}) do if p.name == self.owner then owner = p end end
        if owner then
            local d = C.dist(x, y, z, owner.x, owner.y, owner.z)
            if d > 20 then self:set_pos(owner.x, owner.y + 0.5, owner.z); return end
            if d > 6 then
                self:go_to(owner.x, owner.y, owner.z, d > 12 and 5.5 or 4)
                self:set_animation(d > 12 and "run" or "walk", 1.2)
                return
            end
        end
        if C.give_way(self, dt, 1) then self:set_animation("idle"); return end
        self.timer = self.timer - dt
        if self.timer <= 0 and self:path_state() ~= "following" then
            self.timer = random(3, 8)
            if random() < 0.5 then self:wander(4, 1) end
        end
        self:set_animation(self:path_state() == "following" and "walk" or "idle")
    end,
})

if entities.register_spawn then
    entities.register_spawn({ name = "creatures:wolf", on = { "grass", "snowy_grass" }, min_light = 6, sky = true, chance = 0.03, group = { 2, 4 }, max_nearby = 5 })
end
