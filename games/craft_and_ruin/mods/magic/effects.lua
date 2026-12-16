-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- Effects for Craft & Ruin. Every effect is `effects.register(id, {...})`; the ones here need no engine support, only the hooks below.
-- Apply them with  effects.apply(name, "night_vision", { duration = 120, level = 1 })  or the /effect command.
-- Ids are short ("strength") and also answer to "magic:strength".
local function me() return engine.get_player_name and engine.get_player_name() end
local function lvl(player, id) return effects.has(player, id) or 0 end
local function mine() return lvl(me(), "magic:strength") end

local function reg(id, def)
    def.stack = def.stack or "stronger"
    effects.register("magic:" .. id, def, { override = true })
    if effects.alias then pcall(effects.alias, id, "magic:" .. id) end
end
magic.effect_ids = {}
local function add(id, def) reg(id, def); magic.effect_ids[#magic.effect_ids + 1] = id end

-- ---------------------------------------------------------------------------------------------------------------------------
-- The effects
-- ---------------------------------------------------------------------------------------------------------------------------
add("night_vision",   { title = "Night Vision",   color = { 0.6, 0.6, 1.0 } })               -- seen by the screen code below
add("strength",       { title = "Strength",       color = { 0.7, 0.15, 0.15 } })             -- +3 attack damage per level (hook below)
add("weakness",       { title = "Weakness",       color = { 0.4, 0.4, 0.4 }, harmful = true }) -- -2 attack damage per level
add("resistance",     { title = "Resistance",     color = { 0.6, 0.35, 0.2 } })              -- 20% less damage per level
add("fire_resistance",{ title = "Fire Resistance",color = { 1.0, 0.6, 0.1 } })               -- fire and lava hurt nothing
add("water_breathing",{ title = "Water Breathing",color = { 0.2, 0.5, 0.9 } })               -- no drowning
-- Invisibility: mobs only notice you from very close (hook 4 below), your own hand and what it holds vanish from your view, and a faint
-- chill frames the screen so you can tell it is on. (Other players on a server still see your model: that needs an engine flag.)
magic._ghost = false
local function ghost(on)
    if magic._ghost == on then return end
    magic._ghost = on
    if engine.set_first_person_hand then pcall(engine.set_first_person_hand, not on) end
    if engine.set_third_person_item then pcall(engine.set_third_person_item, not on) end
end
add("invisibility",   { title = "Invisibility",   color = { 0.8, 0.8, 0.9 },
    on_apply  = function(c) if c.player == me() then ghost(true) end end,
    on_remove = function(c) if c.player == me() then ghost(false) end end })
pcall(function() if engine.set_first_person_hand then engine.set_first_person_hand(true) end end)   -- a hand hidden by an earlier session comes back
add("glowing",        { title = "Glowing",        color = { 1.0, 1.0, 0.6 },
    on_apply = function(c) if c.player == me() and sky and sky.add_light and not magic._glow then
        local x, y, z = engine.get_player_position(); magic._glow = sky.add_light(x, y + 1, z, 1.0, 0.95, 0.7, 7, 0.9) end end,
    on_remove = function(c) if c.player == me() and magic._glow then pcall(sky.remove_light, magic._glow); magic._glow = nil end end })
add("hunger",         { title = "Hunger",         color = { 0.5, 0.6, 0.2 }, harmful = true, tick_every = 1,
    on_tick = function(c) if survival and survival.feed and c.player == me() then survival.feed(-0.4 * c.level, -0.4 * c.level) end end })
add("saturation",     { title = "Saturation",     color = { 1.0, 0.8, 0.4 }, tick_every = 1,
    on_tick = function(c) if survival and survival.feed and c.player == me() then survival.feed(1, 1) end end })
add("blindness",      { title = "Blindness",      color = { 0.1, 0.1, 0.1 }, harmful = true })
add("nausea",         { title = "Nausea",         color = { 0.4, 0.6, 0.2 }, harmful = true })
-- gravity off (the library's modifier), and the update hook below lifts you 1.6 blocks a second per level (single player / hosting)
add("levitation",     { title = "Levitation",     color = { 0.8, 0.9, 1.0 }, modifiers = { gravity = -1.0 }, harmful = true })
add("mining_fatigue", { title = "Mining Fatigue", color = { 0.5, 0.5, 0.35 }, harmful = true, modifiers = { dig_speed = -0.25 } })
add("wither",         { title = "Wither",         color = { 0.2, 0.2, 0.2 }, harmful = true, tick_every = 1.5,
    on_tick = function(c) effects.damage_fn(c.player, c.level, "withered away") end })
add("absorption",     { title = "Absorption",     color = { 1.0, 0.85, 0.2 },
    on_apply = function(c) magic.absorb = (c.level or 1) * 4 end,
    on_remove = function(c) magic.absorb = 0 end })
add("luck",           { title = "Luck",           color = { 0.3, 0.8, 0.3 }, modifiers = { luck = 1 } })
add("bad_luck",       { title = "Bad Luck",       color = { 0.5, 0.4, 0.2 }, harmful = true, modifiers = { luck = -1 } })
add("instant_health", { title = "Instant Health", color = { 1.0, 0.3, 0.4 }, stack = "replace", instant = true,
    on_apply = function(c) effects.heal_fn(c.player, 4 * (2 ^ ((c.level or 1) - 1))); effects.remove(c.player, "magic:instant_health") end })
add("instant_damage", { title = "Instant Damage", color = { 0.5, 0.1, 0.1 }, harmful = true, stack = "replace", instant = true,
    on_apply = function(c) effects.damage_fn(c.player, 6 * (2 ^ ((c.level or 1) - 1)), "was hurt by magic"); effects.remove(c.player, "magic:instant_damage") end })
magic.absorb = magic.absorb or 0

-- Swiftness: the library's "speed" (+20% per level) is too little to feel, so here a level is +30%, and the screen widens like
-- running does (see "What you see" below). Same id, so /effect give speed and old potions keep working.
pcall(effects.override, "base:speed", { title = "Swiftness", modifiers = { speed = 0.3 } })

-- The library's own ones belong in the list too
for _, id in ipairs({ "speed", "slowness", "haste", "jump_boost", "slow_falling", "regeneration", "poison" }) do
    table.insert(magic.effect_ids, id)
end
magic.has = function(player, id) return effects.has(player or me(), id) end

-- ---------------------------------------------------------------------------------------------------------------------------
-- Hooks: what the effects do to the rules of the game
-- ---------------------------------------------------------------------------------------------------------------------------
-- 1. Damage you TAKE (the survival mod's survival.damage): resistance, fire resistance, water breathing, absorption.
if survival and survival.damage and not magic._damage_wrapped then
    magic._damage_wrapped = true
    local base = survival.damage
    survival.damage = function(amount, reason, ...)
        local who = me()
        reason = reason or ""
        if effects.has(who, "magic:fire_resistance") and (reason:find("fire") or reason:find("burn") or reason:find("lava") or reason:find("flame")) then return false end
        if effects.has(who, "magic:water_breathing") and reason:find("drown") then return false end
        local r = lvl(who, "magic:resistance")
        if r > 0 and reason ~= "starved" then amount = amount * math.max(0, 1 - 0.2 * r) end
        if (magic.absorb or 0) > 0 and amount > 0 then
            local soak = math.min(magic.absorb, amount); magic.absorb = magic.absorb - soak; amount = amount - soak
            if amount <= 0 then return false end
        end
        return base(amount, reason, ...)
    end
end

-- 2. Damage you DEAL (entities.get_attack_damage, which the tools library already wraps): strength and weakness.
if entities and entities.get_attack_damage and not magic._attack_wrapped then
    magic._attack_wrapped = true
    local base = entities.get_attack_damage
    entities.get_attack_damage = function(...)
        local dmg = base(...) or 1
        dmg = dmg + 3 * lvl(me(), "magic:strength") - 2 * lvl(me(), "magic:weakness")
        return math.max(0.5, dmg)
    end
end

-- 3. Digging speed (haste / mining fatigue): the engine asks tools._dig_time for the seconds a block takes.
if tools and tools._dig_time and not magic._dig_wrapped then
    magic._dig_wrapped = true
    local base = tools._dig_time
    tools._dig_time = function(block, item)
        local t = base(block, item)
        local f = effects.value(me(), "dig_speed")
        if t and f and f ~= 1 and f > 0 then return t / f end
        return t
    end
end

-- 4. Invisibility: monsters only notice you from very close (entities.nearest_player is what every mob asks).
if entities and entities.nearest_player and not magic._near_wrapped then
    magic._near_wrapped = true
    local base = entities.nearest_player
    entities.nearest_player = function(x, y, z, max, ...)
        if effects.has(me(), "magic:invisibility") then max = math.min(max or 32, 3) end
        return base(x, y, z, max, ...)
    end
end

-- 5. What you see: night vision (full brightness), blindness (dark screen), nausea (wobbling view). Only the local player's screen.
local NORMAL_BRIGHTNESS, NORMAL_MIN_LIGHT, seeing, t_nausea = 0.35, 0.02, false, 0
local fov_base, fov_kick = nil, 0
local function base_fov()
    local ok, v = pcall(function() return engine.get_video_settings().fov end)
    return (ok and tonumber(v)) or 70
end
if events and events.on then
    events.on("update", function(e)
        if engine.is_server and engine.is_server() then return end
        local who = me()
        if not who then return end
        -- Night vision: bright AND a high floor for the light, so a night or a cave is no longer black (Minecraft blinks the last 10 s)
        local nv = effects.has(who, "magic:night_vision")
        if nv then
            local left = effects.remaining(who, "magic:night_vision")
            -- the floor is high at night and in caves, lower in the daytime (it only needs to lift the dark)
            local day = (sky and sky.get_time) and math.max(0, math.sin(((sky.get_time() or 0.5) - 0.25) * 2 * math.pi)) or 0
            local full = 1.0 - 0.65 * day
            local floor = full
            if left < 10 then floor = 0.02 + (full - 0.02) * (0.5 + 0.5 * math.sin(left * 3.1)) * (left / 10) end
            if sky and sky.set_brightness then sky.set_brightness(1.0) end
            if sky and sky.set_min_light then sky.set_min_light(floor) end
            seeing = true
        elseif seeing then
            seeing = false
            if sky and sky.set_brightness then sky.set_brightness(NORMAL_BRIGHTNESS) end
            if sky and sky.set_min_light then sky.set_min_light(NORMAL_MIN_LIGHT) end
        end
        -- Levitation: rise (not for a joined player: the engine only lets a mod push the player in single player / hosting)
        local lev = effects.has(who, "magic:levitation")
        if lev and engine.get_player_state and engine.add_player_velocity then
            local st = engine.get_player_state()
            local want = 1.6 * lev
            if st and st.vy and st.vy < want then pcall(engine.add_player_velocity, 0, math.min(want - st.vy, 12 * (e.dt or 0.016) * 4), 0) end
        end
        -- the field of view: it widens with Swiftness (a kick of up to 14 degrees) and wobbles with Nausea; it goes back when both end
        local sp = effects.value and effects.value(who, "speed") or 1
        local kick = sp > 1.01 and math.min(14, (sp - 1) * 40) or 0
        local wob = 0
        if effects.has(who, "magic:nausea") then
            t_nausea = t_nausea + (e.dt or 0.016)
            wob = math.sin(t_nausea * 1.7) * 9 + math.sin(t_nausea * 0.6) * 5
        else t_nausea = 0 end
        local want = kick + wob
        fov_kick = fov_kick + (want - fov_kick) * math.min(1, 5 * (e.dt or 0.016))
        if math.abs(fov_kick) > 0.05 then
            if not fov_base then fov_base = base_fov() end
            if engine.set_fov then engine.set_fov(fov_base + fov_kick) end
        elseif fov_base then
            if engine.set_fov then engine.set_fov(fov_base) end
            fov_base, fov_kick = nil, 0
        end
        if not effects.has(who, "magic:invisibility") and magic._ghost then ghost(false) end   -- (an effect that ended while the game was closed)
        -- a glowing player carries the light along
        if magic._glow and sky and sky.move_light then local x, y, z = engine.get_player_position(); sky.move_light(magic._glow, x, y + 1, z) end
    end)
    events.on("render_hud", function(e)
        local who = me()
        if who and ui and ui.draw_rect and e and e.W then
            if effects.has(who, "magic:blindness") then ui.draw_rect(0, 0, e.W, e.H, 0, 0, 0, 0.9)
            elseif effects.has(who, "magic:nausea") then ui.draw_rect(0, 0, e.W, e.H, 0.2, 0.5, 0.1, 0.12) end
            if effects.has(who, "magic:invisibility") then      -- a cold, ghostly frame: soft bands that thicken toward the edges
                for i = 1, 7 do
                    local a, th = 0.035 * (8 - i) / 7 * 2, math.floor(e.H * 0.012 * i)
                    ui.draw_rect(0, 0, e.W, th, 0.72, 0.85, 1.0, a); ui.draw_rect(0, e.H - th, e.W, th, 0.72, 0.85, 1.0, a)
                    ui.draw_rect(0, 0, th, e.H, 0.72, 0.85, 1.0, a); ui.draw_rect(e.W - th, 0, th, e.H, 0.72, 0.85, 1.0, a)
                end
            end
        end
    end)
end
