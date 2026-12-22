-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- Sheep and wool.
--   * wool_<colour> blocks in sixteen colours (also what beds are crafted from).
--   * sheep:<colour> mobs (models/sheep.geo.json + sheep.animation.json, textures/sheep_<colour>.png). Mostly white,
--     now and then another colour. They wander, stop to graze, run when hit, and drop their wool.
--   * textures/sheep_shorn.png is a sheep with no wool, for a shearing mod: the wool layer is see-through in it.
--
--   sheep.COLOURS (list), sheep.spawn(colour, x, y, z)

sheep = sheep or {}

local COLOURS = {
    { "white", "White", 0.94, 0.94, 0.93 }, { "orange", "Orange", 0.98, 0.5, 0.11 },
    { "magenta", "Magenta", 0.78, 0.31, 0.74 }, { "light_blue", "Light Blue", 0.23, 0.7, 0.85 },
    { "yellow", "Yellow", 1.0, 0.85, 0.24 }, { "lime", "Lime", 0.5, 0.78, 0.12 },
    { "pink", "Pink", 0.95, 0.55, 0.67 }, { "gray", "Gray", 0.28, 0.31, 0.32 },
    { "light_gray", "Light Gray", 0.62, 0.62, 0.59 }, { "cyan", "Cyan", 0.09, 0.61, 0.61 },
    { "purple", "Purple", 0.54, 0.2, 0.72 }, { "blue", "Blue", 0.24, 0.27, 0.67 },
    { "brown", "Brown", 0.51, 0.33, 0.2 }, { "green", "Green", 0.37, 0.49, 0.09 },
    { "red", "Red", 0.69, 0.18, 0.15 }, { "black", "Black", 0.11, 0.11, 0.13 },
}
sheep.COLOURS = COLOURS

-- ---------------------------------------------------------------------------
-- Wool
-- ---------------------------------------------------------------------------
for _, c in ipairs(COLOURS) do
    engine.register_block("wool_" .. c[1], c[3], c[4], c[5], "wool_" .. c[1] .. ".png", nil, {
        description = c[2] .. " Wool",
        hardness = 0.8,
    })
    -- what shearing a sheep of this colour gives: 1-3 wool (change it with loot.add_entry / loot.set)
    if loot and loot.register then loot.register("creatures:shear/" .. c[1], { { "wool_" .. c[1], 1, 3 } }) end
end

-- ---------------------------------------------------------------------------
-- Sheep
-- ---------------------------------------------------------------------------
if entities and entities.register then
    for _, c in ipairs(COLOURS) do
        local colour = c[1]
        entities.register("sheep:" .. colour, {
            hitbox = { 0.9, 1.3 },
            health = 8,
            model = "sheep.geo.json",
            texture = "sheep_" .. colour .. ".png",
            animations = "sheep.animation.json",
            drops = { { "wool_" .. colour, 1, 1 }, { "raw_mutton", 1, 2 }, { "bone", 0, 1 } },

            on_spawn = function(self)
                self.timer = math.random(1, 4)
                self.graze = 0
            end,

            on_step = function(self, dt)
                if self.panic and self.panic > 0 then            -- hit: run
                    self.panic = self.panic - dt
                    if self:path_state() ~= "following" then self:wander(8, 3) end
                    self:set_animation("walk", 2)
                    return
                end
                if self.graze > 0 then                            -- head down, eating
                    self.graze = self.graze - dt
                    self:set_animation("graze")
                    -- the grass under it is eaten when the meal is over (creatures.eat_grass.sheep = false turns that off)
                    if self.graze <= 0 and creatures.eat_grass and creatures.eat_grass.sheep then creatures.eat_ground(self) end
                    return
                end
                if creatures.give_way(self, dt, 1) then self:set_animation("idle"); return end
                self.timer = self.timer - dt
                if self.timer <= 0 and self:path_state() ~= "following" then
                    self.timer = math.random(3, 8)
                    if math.random() < 0.3 and creatures.on_grass(self) then   -- only where there is grass to eat
                        self:stop()
                        self.graze = creatures.GRAZE_TIME or 4
                    elseif math.random() < 0.6 then
                        self:wander(10, 1)
                    end
                end
                self:set_animation(self:path_state() == "following" and "walk" or "idle")
            end,

            on_punch = function(self)
                self.panic = 3
                self.graze = 0
                self:stop()
            end,

            -- right-click with shears: 1-3 wool, and the sheep stands bare until its wool grows back
            on_right_click = function(self, player, held)
                if held ~= "shears" then return end
                local x, y, z = self:get_pos()
                -- what shearing gives is a loot table ("creatures:shear/<colour>"): loot.add_entry / loot.set change it
                local stacks = loot and loot.roll("creatures:shear/" .. colour, {}) or { { item = "wool_" .. colour, count = math.random(1, 3) } }
                for _, st in ipairs(stacks) do
                    if entities.drop_item then entities.drop_item(st.item, st.count, x, y + 1, z) end
                end
                local yaw = self:get_yaw()
                self:remove()
                local e = entities.spawn("sheep:shorn", x, y, z, colour)
                if e and yaw then e:set_yaw(yaw) end
            end,
        })
    end

    -- A shorn sheep (remembers its colour; the wool grows back after a while, quicker if it eats grass)
    entities.register("sheep:shorn", {
        hitbox = { 0.9, 1.3 }, health = 8, model = "sheep.geo.json", texture = "sheep_shorn.png", animations = "sheep.animation.json",
        drops = { { "raw_mutton", 1, 2 }, { "bone", 0, 1 } },
        on_spawn = function(self, saved)
            self.colour = (type(saved) == "string" and saved:match("^%a[%a_]*") or "white")
            self.regrow = 240; self.timer = math.random(1, 4); self.graze = 0
        end,
        on_save = function(self) return self.colour end,
        on_step = function(self, dt)
            self.regrow = self.regrow - dt
            if self.regrow <= 0 then
                local x, y, z = self:get_pos()
                local yaw = self:get_yaw()
                local colour = self.colour
                self:remove()
                local e = entities.spawn("sheep:" .. colour, x, y, z)
                if e and yaw then e:set_yaw(yaw) end
                return
            end
            if self.graze > 0 then self.graze = self.graze - dt; self:set_animation("graze"); return end
            self.timer = self.timer - dt
            if self.timer <= 0 and self:path_state() ~= "following" then
                self.timer = math.random(3, 8)
                if math.random() < 0.3 then self:stop(); self.graze = 3; self.regrow = self.regrow - 20
                elseif math.random() < 0.6 then self:wander(10, 1) end
            end
            self:set_animation(self:path_state() == "following" and "walk" or "idle")
        end,
        on_punch = function(self) self.graze = 0; self:wander(8, 3) end,
    })

    -- Mostly white; the others now and then (about as often as Minecraft's)
    local share = { white = 0.81, black = 0.05, gray = 0.05, light_gray = 0.05, brown = 0.03, pink = 0.01 }
    if entities.register_spawn then
        for colour, p in pairs(share) do
            entities.register_spawn({ name = "sheep:" .. colour, on = { "grass" }, min_light = 9, sky = true,
                                      chance = 0.2 * p, group = { 2, 4 }, max_nearby = 5 })
        end
    end

    function sheep.spawn(colour, x, y, z) return entities.spawn("sheep:" .. colour, x, y, z) end
end


