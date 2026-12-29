-- vitals.lua - health, food, saturation and absorption for a game's own survival rules, and the bars that show them.
--
--   local body = vitals.new(me)            -- `me` is your own table with hp and food; the rest is added to it
--   body:eat(food, saturation)             -- false when there was no room
--   body:exhaust(amount)                   -- tiring things: every 4 costs 1 saturation, or 1 food once that is gone
--   body:absorb(amount)                    -- extra hearts that are lost first
--   amount = body:soak(amount)             -- take a hit out of the extra hearts: what is left over
--   body:tick(dt, { starve_floor = 1,      -- starving stops at this health (nil: nobody starves)
--                   starve = function(n) end, healed = function() end, natural = false })  -- (no healing by itself)
--   body:draw_hearts(x, y, size, look)     -- left to right from x
--   body:draw_food(right, y, size, look)   -- right to left, ending at `right`
--   body:reset()                           -- a new life
--
-- look = {
--     sprites = { image = "icons.png", sheet = 256, size = 9,          -- every entry is { u, v } in the picture
--         heart = { empty = {16,0}, blink = {25,0}, full = {52,0}, half = {61,0},
--                   flash_full = {70,0}, flash_half = {79,0},       -- health just lost, shown pale
--                   variants = { poison = { full = {88,0}, half = {97,0}, flash_full = ..., flash_half = ... } } },
--         absorb = { full = {160,0}, half = {169,0} },
--         food = { empty = {16,27}, full = {52,27}, half = {61,27}, variants = { ... } } },
--     variant = "poison",                  -- which variant of the bar (nil: the plain one)
--     row = 45,                            -- added to v for hearts (e.g. a second set of pictures lower down)
--     wave = true,                         -- a wave runs along the hearts (healing)
-- }
-- Drawing also does what players expect: hearts flash after a hit and shake when health is low, and the food icons hop
-- once the saturation has run out. Everything here is optional: a game without hunger never calls tick or draw_food.
-- (For health kept by the server in multiplayer see pstats.lua.)

local M = {}
local Body = {}
Body.__index = function(b, k) return Body[k] end

local floor, ceil, max, min = math.floor, math.ceil, math.max, math.min

function M.new(state, options)
    state = state or {}
    options = options or {}
    state.max_hp = state.max_hp or options.max_hp or 20
    state.max_food = state.max_food or options.max_food or 20
    state.hp = state.hp or state.max_hp
    state.food = state.food or state.max_food
    local body = setmetatable({ s = state, first_saturation = options.saturation or 5, regen = 0, starve_t = 0 }, Body)
    state.saturation = state.saturation or body.first_saturation
    state.exhaustion = state.exhaustion or 0
    state.absorption = state.absorption or 0
    return body
end

function Body:reset()
    local s = self.s
    s.hp, s.food, s.saturation, s.exhaustion, s.absorption = s.max_hp, s.max_food, self.first_saturation, 0, 0
    self.regen, self.starve_t, self.seen, self.flash_until, self.hurt_at, self.hit = 0, 0, nil, nil, nil, nil
end

function Body:eat(food, saturation)
    local s = self.s
    if s.food >= s.max_food and s.saturation >= s.food then return false end
    s.food = min(s.max_food, s.food + (food or 0))
    s.saturation = min(s.food, s.saturation + (saturation or 0))
    return true
end

function Body:exhaust(amount)
    local s = self.s
    s.exhaustion = s.exhaustion + amount
    while s.exhaustion >= 4 do
        s.exhaustion = s.exhaustion - 4
        if s.saturation > 0 then s.saturation = max(0, s.saturation - 1) else s.food = max(0, s.food - 1) end
    end
end

function Body:absorb(amount) self.s.absorption = max(self.s.absorption, amount) end

function Body:soak(amount)
    local s = self.s
    local taken = min(s.absorption, amount)
    if taken > 0 then
        s.absorption = s.absorption - taken
        self.hit = true                                  -- (the bar flashes)
    end
    return amount - taken
end

-- Healing from a full stomach (quickly while there is saturation, slowly from 18 food up) and starving from an empty one
function Body:tick(dt, o)
    local s = self.s
    if o and o.natural == false then self.regen = 0
    elseif s.hp > 0 and s.hp < s.max_hp and s.food >= s.max_food and s.saturation > 0 then
        self.regen = self.regen + dt
        local every = 3 / max(min(s.saturation, 6), 1)          -- (6 saturation: a point every half second)
        if self.regen >= every then
            self.regen = 0
            s.hp = s.hp + 1
            self:exhaust(min(s.saturation, 6))
            if o and o.healed then o.healed() end
        end
    elseif s.hp > 0 and s.hp < s.max_hp and s.food >= s.max_food - 2 then
        self.regen = self.regen + dt
        if self.regen >= 4 then
            self.regen = 0
            s.hp = s.hp + 1
            self:exhaust(6)
            if o and o.healed then o.healed() end
        end
    else self.regen = 0 end

    if s.food <= 0 and o and o.starve_floor and s.hp > o.starve_floor then
        self.starve_t = self.starve_t + dt
        if self.starve_t >= 4 then
            self.starve_t = 0
            if o.starve then o.starve(1) end
        end
    else self.starve_t = 0 end
end

-- ---- the bars ----
local function now() return ui.get_time and ui.get_time() or os.clock() end

local function icon(sprites, at, x, y, size, row)
    local sheet, n = sprites.sheet or 256, sprites.size or 9
    local u, v = at[1], at[2] + (row or 0)
    ui.draw_image(sprites.image, x, y, size, size, u / sheet, v / sheet, (u + n) / sheet, (v + n) / sheet)
end

local function pick(set, variant, key)
    local v = variant and set.variants and set.variants[variant]
    return v and v[key] or set[key]
end

-- the bars move in steps, twenty a second, so a shake looks the same on every machine
local TICKS = 20
local function jitter(tick, i, n)               -- a number 0..n-1 that stays put for one tick
    local h = (tick * 312871 + i * 1274126177) & 0x7fffffff
    h = ((h ~ (h >> 13)) * 1103515245) & 0x7fffffff
    return (h >> 8) % n
end

-- health went down: flash for a second; back up straight after a hit: flash for half
function Body:watch(t)
    local total = self.s.hp
    if not self.seen then self.seen, self.before = total, total end
    if total < self.seen or self.hit then
        self.flash_until, self.hurt_at, self.hit = t + 1.0, t, nil
    elseif total > self.seen and self.hurt_at and t - self.hurt_at < 0.5 then
        self.flash_until = t + 0.5
    end
    self.seen = total
    if not self.hurt_at or t - self.hurt_at > 1.0 then self.before = total end   -- (what the pale hearts show)
end

function Body:draw_hearts(x, y, size, look)
    local s, sprites = self.s, look.sprites
    local t = now()
    local tick = floor(t * TICKS)
    self:watch(t)
    local left = (self.flash_until or 0) - t
    local lit = left > 0 and floor(left * TICKS / 3) % 2 == 1

    local px = max(1, floor(size / 9 + 0.5))
    local count = ceil(s.max_hp / 2)
    local per = min(count, 10)                              -- (more than ten hearts stack in rows)
    local low = s.hp + s.absorption <= 4
    local wave = look.wave and tick % (s.max_hp + 5)
    local set = sprites.heart
    local function place(i, hx, hy)
        if low then hy = hy + jitter(tick, i, 2) * px end
        if wave == i then hy = hy - 2 * px end
        return hx, hy
    end
    for i = 0, count - 1 do
        local hx, hy = place(i, x + (i % per) * size, y - floor(i / per) * (size + px))
        icon(sprites, (lit and set.blink) or set.empty, hx, hy, size, look.row)
        if lit and self.before > i * 2 then                 -- the pale shape of what was there before
            local ghost = pick(set, look.variant, self.before >= i * 2 + 2 and "flash_full" or "flash_half")
            if ghost then icon(sprites, ghost, hx, hy, size, look.row) end
        end
        if s.hp >= i * 2 + 2 then icon(sprites, pick(set, look.variant, "full"), hx, hy, size, look.row)
        elseif s.hp >= i * 2 + 1 then icon(sprites, pick(set, look.variant, "half"), hx, hy, size, look.row) end
    end
    -- the extra hearts, in their own row above (they flash, shake and ride the wave with the rest)
    if s.absorption > 0 and sprites.absorb then
        for i = 0, ceil(s.absorption / 2) - 1 do
            local hx, hy = place(count + i, x + (i % per) * size, y - (ceil(count / per) + floor(i / per)) * (size + px))
            icon(sprites, (lit and set.blink) or set.empty, hx, hy, size, look.row)
            icon(sprites, s.absorption >= i * 2 + 2 and sprites.absorb.full or sprites.absorb.half, hx, hy, size, look.row)
        end
    end
end

-- how much room the extra hearts take above the bar, for whatever is drawn over it
function Body:extra_height(size)
    local per = min(ceil(self.s.max_hp / 2), 10)
    local rows = ceil(ceil(self.s.absorption / 2) / per) + ceil(ceil(self.s.max_hp / 2) / per) - 1
    return rows * (size + max(1, floor(size / 9)))
end

function Body:draw_food(right, y, size, look)
    local s, set = self.s, look.sprites.food
    local px = max(1, floor(size / 9 + 0.5))
    local tick = floor(now() * TICKS)
    -- out of saturation: every icon hops about, more often the emptier the bar
    local tremble = s.saturation <= 0 and tick % (floor(s.food) * 3 + 1) == 0
    for i = 0, ceil(s.max_food / 2) - 1 do
        local x = right - (i + 1) * size
        local fy = y + (tremble and (jitter(tick, i, 3) - 1) * px or 0)
        icon(look.sprites, pick(set, look.variant, "empty"), x, fy, size)
        if s.food >= i * 2 + 2 then icon(look.sprites, pick(set, look.variant, "full"), x, fy, size)
        elseif s.food >= i * 2 + 1 then icon(look.sprites, pick(set, look.variant, "half"), x, fy, size) end
    end
end

return M
