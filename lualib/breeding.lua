-- SPDX-License-Identifier: LGPL-2.1-or-later
-- Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
-- breeding.lua - feed two animals and a baby appears; babies grow up.
--
--   entities.register("mymod:cow", breeding.apply({
--       hitbox = { 0.9, 1.4 }, model = "cow.geo.json", on_step = function(self, dt) ... end,   -- your mob, as always
--   }, {
--       food = { "wheat" },            -- items that put it "in love" (names or "#tag")
--       baby = "mymod:cow",            -- what is born (default: the same kind, small)
--       baby_scale = 0.5,              -- how small a baby looks
--       love_time = 30,                -- seconds in love
--       cooldown = 300,                -- seconds before it can breed again
--       grow_time = 1200,              -- seconds until a baby is an adult
--       on_baby = function(baby, parent_a, parent_b) end,
--       on_love = function(self, player) end,       -- hearts, a sound...
--   }))
--
-- It adds on_right_click and on_step to the mob (yours still run first). Use it from the game:
--   breeding.consume = function(player, item) ... remove one `item` from that player's hand ... return true end
-- Without that, feeding does not use the item up (the game that owns inventories sets it).
-- State is in self.data (saved): data.love, data.cooldown, data.baby / data.age.
-- It needs entity_ext (the base mod loads it).

local breeding = {}
local defs = {}   -- (unused: kept for tools that list breeding settings)

breeding.consume = function() return true end

local function has_food(def, item)
    for _, f in ipairs(def.food or {}) do
        if f == item then return true end
        if f:sub(1, 1) == "#" and tags and tags.has and tags.has(item, f) then return true end
    end
    return false
end

local function make_baby(self, mate, def)
    local x, y, z = self:get_pos()
    local kind = def.baby or self.name
    local baby = entities.spawn(kind, x, y, z)
    if not baby then return end
    baby.data.baby = true
    baby.data.age = 0
    baby:set_scale(def.baby_scale or 0.5, def.baby_hitbox ~= false)   -- the hitbox shrinks too (baby_hitbox = false keeps the adult's)
    if def.on_baby then def.on_baby(baby, self, mate) end
    return baby
end

local function find_mate(self, def)
    local x, y, z = self:get_pos()
    for _, other in ipairs(entities.in_radius(x, y, z, 6, self.name)) do
        if other.id ~= self.id and other.data and (other.data.love or 0) > 0 and not other.data.baby then return other end
    end
end

-- breeding.apply(entdef, options) -> entdef : adds breeding to a mob definition (call it around the table you give to entities.register)
function breeding.apply(entdef, def)
    local prev_click, prev_step = entdef.on_right_click, entdef.on_step
    entdef.on_right_click = function(self, player, item)
        if prev_click then prev_click(self, player, item) end
        local data = self.data
        if not data or data.baby then return end
        if has_food(def, item) and (data.love or 0) <= 0 and (data.cooldown or 0) <= 0 then
            if breeding.consume(player, item) then
                data.love = def.love_time or 30
                if def.on_love then def.on_love(self, player) end
            end
        end
    end
    entdef.on_step = function(self, dt)
        if prev_step then prev_step(self, dt) end
        local data = self.data
        if not data then return end
        if data.baby then
            data.age = (data.age or 0) + dt
            if data.age >= (def.grow_time or 1200) then
                data.baby = nil; data.age = nil
                self:set_scale(1, true)
            end
            return
        end
        if (data.cooldown or 0) > 0 then data.cooldown = data.cooldown - dt end
        if (data.love or 0) > 0 then
            data.love = data.love - dt
            local mate = find_mate(self, def)
            if mate then
                local mx, my, mz = mate:get_pos()
                self:walk_to(mx, mz, 1.2, 1.5)
                if self:distance_to(mx, my, mz) < 1.8 then
                    data.love, mate.data.love = 0, 0
                    data.cooldown, mate.data.cooldown = def.cooldown or 300, def.cooldown or 300
                    make_baby(self, mate, def)
                end
            end
        end
    end
    return entdef
end

breeding.defs = defs
_G.breeding = breeding
return breeding
