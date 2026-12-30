-- SPDX-License-Identifier: LGPL-2.1-or-later
-- Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
-- effects.lua - status effects (speed, regeneration, poison, your own) for players.
--
-- An effect is a plain table. You register it once, then apply it to a player for some seconds:
--
--   effects.register("mymod:glow", {
--       title = "Glowing", color = { 1, 1, 0.4 }, icon = "glow.png",
--       harmful = false,                          -- shown in red / cleared by "milk" style items
--       stack = "stronger",                       -- what happens when it is applied again: see below
--       modifiers = { speed = 0.2, jump = 0.1 },  -- per level: +20% walking speed, +10% jump height (see "Numbers")
--       tick_every = 1,                           -- seconds between on_tick calls (omit for none)
--       particle = "mymod:sparkle",               -- a registered particle type (particles.register) shown round the player while it lasts
--       particle_every = 0.5,                     -- seconds between puffs (default 0.5)
--       on_apply  = function(ctx) end,            -- it started (ctx.player, ctx.level, ctx.duration, ctx.data)
--       on_tick   = function(ctx) end,            -- every tick_every seconds
--       on_expire = function(ctx) end,            -- the time ran out
--       on_remove = function(ctx) end,            -- taken away early (effects.remove / clear) - or after on_expire
--   })
--
--   effects.apply("Alex", "mymod:glow", { duration = 30, level = 2 })    -- level 1 is the default (shown as "II" for 2)
--   effects.remove("Alex", "mymod:glow")        effects.clear("Alex")    effects.clear("Alex", { harmful = true })
--   effects.has("Alex", "mymod:glow") -> level or nil     effects.remaining("Alex", "mymod:glow") -> seconds
--   effects.get("Alex", id) -> { id, level, remaining, duration, source, data }     effects.list("Alex") -> { get-like tables }
--
-- The player is a name; leave it out (nil) in single player to mean "me".
--
-- Stacking (`stack` in the definition, or `stack = ...` in the apply call):
--   "stronger" (default, like Minecraft) a higher level replaces; the same level keeps the longer time; a lower level is ignored
--   "refresh"  the time starts over (the level is the higher one)
--   "extend"   the times add up (the level is the higher one)
--   "replace"  the new one always wins
--   "none"     if it is already on, nothing happens
--
-- Numbers other mods can use:
--   effects.value(player, "speed") -> 1.0 normally. Multiplies  (1 + modifiers.speed * level)  of every effect that has that key.
--   `speed`, `jump`, `gravity` and `swim` are special: the engine really moves the player that way (engine.set_player_physics),
--   in single player, hosting and on a dedicated server alike. Any other key ("dig_speed", "luck", "reach") is yours to read
--   with effects.value() - the engine does nothing with it.
--
-- Saving: a player's effects are saved with the world when they change and when they leave, and come back when they join.
-- Showing: effects.show_hud (true by default) puts a small "Effects" list on screen through the hud library when there is one.
--
-- Everything here is optional to the rest of the game: nothing needs the survival mod. Health effects (regeneration,
-- poison) use `effects.heal_fn` / `effects.damage_fn`, which default to the survival mod when it is installed.

local registry = require("registry")
local effects = {}
effects.version = 1
effects.show_hud = true
effects.save = true

local Kind = registry.kind("effect")      -- strict ids: namespace:name
local active = {}                         -- player -> { id -> state }
local last_physics = {}                   -- player -> "speed,jump,gravity" last sent to the engine
local save_clock, hud_clock = 0, 0
local dirty = {}

local STACK = { stronger = true, refresh = true, extend = true, replace = true, none = true }

-- ---- registering -------------------------------------------------------------------------------------------
function effects.register(id, def, opts)
    assert(type(def) == "table", "effects.register(id, def): def is a table")
    if def.stack ~= nil and not STACK[def.stack] then
        error("effects.register: stack must be stronger, refresh, extend, replace or none (got " .. tostring(def.stack) .. ")", 2)
    end
    if def.modifiers ~= nil and type(def.modifiers) ~= "table" then error("effects.register: modifiers is a table like { speed = 0.2 }", 2) end
    return Kind.register(id, def, opts)
end
function effects.get_def(id) return Kind.get(id) end
-- effects.alias("strength", "mymod:strength"): a short name that answers to the full id (for commands and recipes)
function effects.alias(short, full) return Kind.alias(short, full) end
function effects.defs(filter) return Kind.list(filter) end
function effects.override(id, changes) return Kind.override(id, changes) end

local function resolve(id) return Kind._aliases[id] or id end
local function canon(id)
    local def = Kind.get(id)
    if not def then error("effects: no effect called '" .. tostring(id) .. "' (register it with effects.register first)", 3) end
    return resolve(id), def
end

local function me()
    if engine and engine.get_player_name then return engine.get_player_name() end
    return nil
end
local function who(player)
    player = player or me()
    if type(player) ~= "string" or player == "" then error("effects: which player? (a name)", 3) end
    return player
end

-- ---- numbers ----------------------------------------------------------------------------------------------
function effects.value(player, key)
    player = player or me()
    local mul = 1.0
    for id, st in pairs(active[player] or {}) do
        local def = Kind.get(id)
        local m = def and def.modifiers and def.modifiers[key]
        if type(m) == "number" then mul = mul * math.max(0, 1 + m * st.level) end
    end
    return mul
end

local function push_physics(player)
    if not (engine and engine.set_player_physics) then return end
    local s, j, g = effects.value(player, "speed"), effects.value(player, "jump"), effects.value(player, "gravity")
    local at = rawget(_G, "attributes")            -- attributes.lua: armour, enchantments... also push speed / jump / gravity
    if at and at.get then s, j, g = s * at.get(player, "speed"), j * at.get(player, "jump"), g * at.get(player, "gravity") end
    local w = effects.value(player, "swim")                              -- (speed in water and other fluids)
    if at and at.get then w = w * (at.get(player, "swim") or 1) end
    local lift = math.max(0, effects.value(player, "lift") - 1)          -- (levitation: blocks a second upward)
    local max_fall                                                       -- (an effect may cap how fast you fall)
    for id in pairs(active[player] or {}) do
        local def = Kind.get(id)
        if def and def.max_fall then max_fall = math.min(max_fall or math.huge, def.max_fall) end
    end
    local key = string.format("%.3f,%.3f,%.3f,%.3f,%.3f,%.3f", s, j, g, w, lift, max_fall or 0)
    if last_physics[player] == key then return end
    last_physics[player] = key
    engine.set_player_physics(player, { speed = s, jump = j, gravity = g, swim = w, lift = lift, max_fall = max_fall or 0 })
end

effects._push_physics = push_physics   -- attributes.lua asks for a fresh push when speed / jump / gravity change

-- ---- saving ----------------------------------------------------------------------------------------------
local function storage_key(player) return "effects:" .. player end

local function save(player)
    dirty[player] = nil
    if not (effects.save and engine and engine.set_storage) then return end
    local parts = {}
    for id, st in pairs(active[player] or {}) do
        parts[#parts + 1] = string.format("%s|%d|%.2f|%.2f", id, st.level, st.remaining, st.duration)
    end
    table.sort(parts)
    engine.set_storage(storage_key(player), table.concat(parts, ";"))
end

local function load_saved(player)
    if not (effects.save and engine and engine.get_storage) then return end
    local text = engine.get_storage(storage_key(player))
    if type(text) ~= "string" or text == "" then return end
    for piece in text:gmatch("[^;]+") do
        local id, level, remaining, duration = piece:match("^(.-)|(%d+)|([%d%.]+)|([%d%.]+)$")
        if id and Kind.has(id) then
            effects.apply(player, id, { level = tonumber(level), duration = tonumber(remaining), restored = true })
            local st = active[player] and active[player][resolve(id)]
            if st then st.duration = tonumber(duration) end
        end
    end
end

-- ---- applying and removing ---------------------------------------------------------------------------------------
local function ctx_of(player, id, st)
    return { player = player, id = id, level = st.level, duration = st.duration, remaining = st.remaining, data = st.data, source = st.source }
end

local function call(def, fn, ctx)
    if type(def[fn]) ~= "function" then return end
    local ok, err = pcall(def[fn], ctx)
    if not ok then print("[Effects] " .. tostring(ctx.id) .. "." .. fn .. ": " .. tostring(err)) end
end

function effects.apply(player, id, opts)
    player = who(player)
    opts = opts or {}
    local cid, def = canon(id)
    local level = math.max(1, math.floor(opts.level or 1))
    local duration = opts.duration or def.duration or 30
    if type(duration) ~= "number" or duration <= 0 then error("effects.apply: duration is a number of seconds above 0", 2) end
    duration = math.min(duration, 1e6)
    local stack = opts.stack or def.stack or "stronger"
    active[player] = active[player] or {}
    local cur = active[player][cid]
    if cur then
        if stack == "none" then return false end
        if stack == "stronger" then
            -- effects.keep_hidden = true: the one overruled is kept, and comes back when the other runs out
            if effects.keep_hidden and level < cur.level and duration > cur.remaining then
                local h = cur.hidden
                if not h or level > h.level or (level == h.level and duration > h.remaining) then
                    cur.hidden = { level = level, remaining = duration }
                end
                return false
            end
            if effects.keep_hidden and level > cur.level and cur.remaining > duration then
                cur.hidden = { level = cur.level, remaining = cur.remaining }
            end
            if level < cur.level then return false end
            if level == cur.level then
                if duration <= cur.remaining then return false end
                cur.remaining, cur.duration = duration, duration
            else
                cur.level, cur.remaining, cur.duration = level, duration, duration
            end
        elseif stack == "refresh" then
            cur.level = math.max(cur.level, level); cur.remaining, cur.duration = duration, duration
        elseif stack == "extend" then
            cur.level = math.max(cur.level, level); cur.remaining = cur.remaining + duration; cur.duration = cur.remaining
        else
            cur.level, cur.remaining, cur.duration = level, duration, duration
        end
        cur.source = opts.source or cur.source
    else
        active[player][cid] = { level = level, remaining = duration, duration = duration, source = opts.source, data = {}, tick = 0 }
        local st = active[player][cid]
        if not opts.restored then call(def, "on_apply", ctx_of(player, cid, st)) end
    end
    dirty[player] = true
    push_physics(player)
    return true
end

local function drop(player, cid, expired)
    local st = active[player] and active[player][cid]
    if not st then return false end
    local def = Kind.get(cid) or {}
    active[player][cid] = nil
    if expired then call(def, "on_expire", ctx_of(player, cid, st)) end
    call(def, "on_remove", ctx_of(player, cid, st))
    dirty[player] = true
    push_physics(player)
    return true
end

function effects.remove(player, id)
    player = who(player)
    local cid = canon(id)
    return drop(player, cid, false)
end

function effects.clear(player, filter)
    player = who(player)
    local n = 0
    for cid in pairs(active[player] or {}) do
        local def = Kind.get(cid) or {}
        local ok = true
        if filter and filter.harmful ~= nil then ok = (def.harmful and true or false) == filter.harmful end
        if ok and drop(player, cid, false) then n = n + 1 end
    end
    return n
end

local function view(cid, st)
    return { id = cid, level = st.level, remaining = st.remaining, duration = st.duration, source = st.source, data = st.data }
end
function effects.get(player, id)
    player = player or me()
    local cid = canon(id)
    local st = active[player] and active[player][cid]
    return st and view(cid, st) or nil
end
function effects.has(player, id) local e = effects.get(player, id); return e and e.level or nil end
function effects.remaining(player, id) local e = effects.get(player, id); return e and e.remaining or 0 end
function effects.list(player)
    player = player or me()
    local out = {}
    for cid, st in pairs(active[player] or {}) do out[#out + 1] = view(cid, st) end
    table.sort(out, function(a, b) return a.id < b.id end)
    return out
end

-- ---- health helpers (optional survival) -----------------------------------------------------------------------
function effects.heal_fn(player, amount)
    if survival and survival.heal and player == me() then survival.heal(amount) end
end
function effects.damage_fn(player, amount, reason)
    if engine and engine.damage_player then engine.damage_player(player, amount, reason or "was poisoned") end
end

-- ---- the clock ---------------------------------------------------------------------------------------------
local ROMAN = { "I", "II", "III", "IV", "V", "VI", "VII", "VIII", "IX", "X" }
function effects.level_text(level) return ROMAN[level] or tostring(level) end
function effects.time_text(seconds)
    seconds = math.max(0, math.ceil(seconds))
    return string.format("%d:%02d", seconds // 60, seconds % 60)
end

local function show_hud(player)
    if not (effects.show_hud and hud and hud.sidebar and hud.hide) then return end
    local rows = {}
    for _, e in ipairs(effects.list(player)) do
        local def = Kind.get(e.id) or {}
        rows[#rows + 1] = { (def.title or e.id) .. (e.level > 1 and (" " .. effects.level_text(e.level)) or ""), effects.time_text(e.remaining) }
    end
    if #rows == 0 then hud.hide(player, "effects") else hud.sidebar(player, "Effects", rows, { id = "effects" }) end
end

function effects._step(dt)
    for player, list in pairs(active) do
        for cid, st in pairs(list) do
            local def = Kind.get(cid) or {}
            st.remaining = st.remaining - dt
            if st.hidden then
                st.hidden.remaining = st.hidden.remaining - dt
                if st.remaining <= 0 and st.hidden.remaining > 0 then
                    st.level, st.remaining, st.duration = st.hidden.level, st.hidden.remaining, st.hidden.remaining
                    st.hidden = nil
                    dirty[player] = true
                    push_physics(player)
                end
            end
            if def.particle and particles and particles.emit then
                st.pt = (st.pt or 0) + dt
                if st.pt >= (def.particle_every or 0.5) then
                    st.pt = 0
                    local info = engine.get_player_info and player and engine.get_player_info(player)
                    if info then
                        particles.emit(def.particle, { pos = { info.x, info.y + 1.0, info.z }, near = 48, dimension = info.dimension })
                    end
                end
            end
            if def.tick_every and def.tick_every > 0 then
                st.tick = st.tick + dt
                while st.tick >= def.tick_every do
                    st.tick = st.tick - def.tick_every
                    call(def, "on_tick", ctx_of(player, cid, st))
                end
            end
            if st.remaining <= 0 then drop(player, cid, true) end
        end
    end
    save_clock = save_clock + dt
    if save_clock >= 5 then
        save_clock = 0
        for player in pairs(dirty) do save(player) end
    end
    hud_clock = hud_clock + dt
    if hud_clock >= 1 then
        hud_clock = 0
        for player in pairs(active) do show_hud(player) end
    end
end

local ev = events or require("events")
ev.on("update", function(e) effects._step(e.dt or 0) end)
ev.on("player_join", function(e)
    last_physics[e.player] = nil
    load_saved(e.player)
    push_physics(e.player)
end)
ev.on("player_leave", function(e)
    save(e.player)
    active[e.player] = nil
    last_physics[e.player] = nil
end)

-- ---- icons on screen (opt-in) ------------------------------------------------------------------------------
-- A game that wants pictures in place of the text list sets effects.show_hud = false, gives each effect an `icon`
-- (effects.override("base:poison", { icon = "poison.png" })) and draws them itself:
--   effects.look = { box = { image = "sheet.png", u = 0, v = 0, w = 24, h = 24, sheet = 256 },    -- behind an icon
--                    row = { image = "sheet.png", u = 0, v = 32, w = 120, h = 32, sheet = 256 },   -- behind a list entry
--                    icon = 18 }                                                                   -- icon size, in the same units
--   effects.draw_icons(W, H, k)          in render_hud: top right, helpful ones above, harmful ones below (k = size of a unit)
--   effects.draw_list(right, y, k)       beside a screen: one row each with name and time, ending at x = right
-- Without `look` (or an icon) plain coloured boxes are drawn. An effect about to run out blinks.
effects.look = {}

local function picture(def, x, y, size, alpha)
    if def.icon then ui.draw_image(def.icon, x, y, size, size, { alpha = alpha })
    else
        local c = def.color or { 0.7, 0.7, 0.7 }
        ui.draw_rect(x, y, size, size, c[1], c[2], c[3], alpha)
    end
end

local function backing(part, x, y, w, h)
    if part then
        local sheet = part.sheet or 256
        ui.draw_image(part.image, x, y, w, h, part.u / sheet, part.v / sheet, (part.u + part.w) / sheet, (part.v + part.h) / sheet)
    else ui.draw_rect(x, y, w, h, 0.08, 0.08, 0.08, 0.75) end
end

local function blink(remaining)
    if remaining > 10 then return 1 end
    local speed = 3 + (10 - remaining) * 0.5              -- faster as it runs out
    return 0.35 + 0.65 * math.abs(math.sin((ui.get_time and ui.get_time() or 0) * speed))
end

function effects.draw_icons(W, H, k, player)
    if not ui then return end
    local box, size = 24 * k, (effects.look.icon or 18) * k
    local good, bad = 0, 0
    for _, e in ipairs(effects.list(player)) do
        local def = Kind.get(e.id) or {}
        local n, y
        if def.harmful then bad = bad + 1; n, y = bad, box + 3 * k else good = good + 1; n, y = good, k end
        local x = math.floor(W - n * (box + k))
        backing(effects.look.box, x, y, box, box)
        picture(def, x + (box - size) / 2, y + (box - size) / 2, size, blink(e.remaining))
    end
end

function effects.draw_list(right, y, k, player)
    if not (ui and ui.draw_text) then return end
    local list = effects.list(player)
    if #list == 0 then return end
    local w, h, size = 120 * k, 32 * k, (effects.look.icon or 18) * k
    local x = math.floor(right - w)
    local scale = 7 * k / math.max(0.01, ui.text_height(1))
    local function words(text, tx, ty, v)
        local o = math.max(1, math.floor(k))
        ui.draw_text(text, tx + o, ty + o, scale, 0.1, 0.07, 0.05, 1)
        ui.draw_text(text, tx, ty, scale, v, v, v, 1)
    end
    local step = math.min(h + k, #list > 1 and 134 * k / (#list - 1) or h + k)   -- (many of them overlap, to fit)
    for i, e in ipairs(list) do
        local def = Kind.get(e.id) or {}
        local ry = math.floor(y + (i - 1) * step)
        backing(effects.look.row, x, ry, w, h)
        picture(def, x + 7 * k, ry + (h - size) / 2, size, 1)
        local name = (def.title or e.id) .. (e.level > 1 and (" " .. effects.level_text(e.level)) or "")
        words(name, x + 30 * k, ry + 13 * k, 1)
        words(effects.time_text(e.remaining), x + 30 * k, ry + 24 * k, 0.8)
    end
end

-- ---- potions: bottles that carry an effect ----------------------------------------------------------------------
--   effects.potion_meta("base:speed", { level = 2, duration = 90 }) -> the item data text of such a bottle
--   effects.drink(player, meta) -> true: apply the effect written in that data text
--   effects.register_potion("mymod:speed_potion", { effect = "base:speed", level = 1, duration = 60, returns = "glass_bottle" })
--       a drinkable item: right click uses it up (one item), gives back `returns` and applies the effect. A stack's own data
--       (from effects.potion_meta) wins over these defaults, so one item can be potions of many kinds.
-- (Drinking works where the player's items are: single player and hosting. Server-run mods call effects.apply themselves.)
function effects.potion_meta(id, opts)
    opts = opts or {}
    canon(id)
    local meta = tools.with_data("", "effect", id)
    meta = tools.with_data(meta, "effect_level", opts.level or 1)
    meta = tools.with_data(meta, "effect_time", opts.duration or 30)
    return meta
end

function effects.drink(player, meta, defaults)
    defaults = defaults or {}
    local d = tools and tools.read_data and tools.read_data(meta or "") or {}
    local id = d.effect or defaults.effect
    if not id or not Kind.has(id) then return false end
    return effects.apply(player, id, {
        level = tonumber(d.effect_level) or defaults.level or 1,
        duration = tonumber(d.effect_time) or defaults.duration,
        source = "potion",
    })
end

function effects.register_potion(item, def)
    assert(type(def) == "table", "effects.register_potion(item, { effect = ..., duration = ... })")
    if not (engine and engine.register_item_use) then return false end
    engine.register_item_use(item, function(pointed)
        if pointed and pointed.repeat_click then return false end
        local slot = hotbar.get_active_slot()
        local meta = hotbar.get_slot_meta and hotbar.get_slot_meta(slot) or ""
        if not effects.drink(nil, meta, def) then return false end
        local name, count = hotbar.get_slot(slot)
        if count and count > 1 then hotbar.set_slot(slot, name, count - 1) else hotbar.set_slot(slot, "", 0) end
        if def.returns and engine.give_item then engine.give_item(def.returns, 1) end
        if engine.swing_hand then engine.swing_hand() end
        return true
    end)
    return true
end

-- ---- the effects every game gets -------------------------------------------------------------------------
local function builtin(id, def) def.stack = def.stack or "stronger"; Kind.register("base:" .. id, def, { override = true }); Kind.alias(id, "base:" .. id) end
builtin("speed",        { title = "Speed",        color = { 0.5, 0.8, 1.0 }, modifiers = { speed = 0.2 } })
builtin("slowness",     { title = "Slowness",     color = { 0.4, 0.4, 0.6 }, harmful = true, modifiers = { speed = -0.15 } })
builtin("jump_boost",   { title = "Jump Boost",   color = { 0.6, 1.0, 0.6 }, modifiers = { jump = 0.25 } })
builtin("slow_falling", { title = "Slow Falling", color = { 0.9, 0.9, 1.0 }, max_fall = 3, modifiers = { gravity = -0.8 } })
builtin("haste",        { title = "Haste",        color = { 1.0, 0.9, 0.4 }, modifiers = { dig_speed = 0.2 } })
builtin("regeneration", { title = "Regeneration", color = { 1.0, 0.5, 0.6 }, tick_every = 2,
    on_tick = function(c) effects.heal_fn(c.player, c.level) end })
builtin("poison",       { title = "Poison",       color = { 0.5, 0.8, 0.2 }, harmful = true, tick_every = 1.5,
    on_tick = function(c) effects.damage_fn(c.player, c.level, "was poisoned") end })

return effects
