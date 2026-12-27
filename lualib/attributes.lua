-- SPDX-License-Identifier: LGPL-2.1-or-later
-- Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
-- attributes.lua - numbers that belong to a player (or any named thing) and that many mods change together.
--
-- A "speed", a "max_health", a "reach" or a "luck" is one number that armour, enchantments, potions and your own mod all want to push
-- up or down. Without a shared place they overwrite each other. Here every mod adds a *modifier* under its own source name and the
-- library combines them, the same way for everybody:
--
--   value = ( base + sum of "add" ) * ( 1 + sum of "mul_base" ) * product of ( 1 + "mul_total" ),   then clamped to min..max
--
--   attributes.register("mymod:mana", { title = "Mana", default = 20, min = 0, max = 1000,
--       on_change = function(player, value, old) ... end })        -- describe your own number (optional: unknown ids work too)
--   attributes.add_modifier("Alex", "base:speed", "mymod:boots", { op = "mul_base", value = 0.2 })   -- +20 % while the boots are on
--   attributes.remove_modifier("Alex", "base:speed", "mymod:boots")
--   attributes.get("Alex", "base:speed")  -> 1.2
--
-- Built-in attributes (ids are "base:<name>", the short name works too):
--   speed, jump, gravity, swim  really move the player (engine.set_player_physics, together with effects.lua). default 1.
--   max_health                default 20. The number is kept for you to read; the engine's own health bar does not follow it yet.
--   reach, dig_speed, attack_damage, luck, knockback_resistance
--                             defaults 4.5 / 1 / 1 / 0 / 0. Kept for mods to read: a mod that makes the player dig or hit reads them.
--
--   attributes.register(id, def)               def: title, default (0), min, max, on_change(player, value, old), apply(player, value)
--   attributes.get(player, id)                 the combined value                 attributes.get_base / set_base(player, id, n)
--   attributes.add_modifier(player, id, source, { op = "add"|"mul_base"|"mul_total", value = n })   (same source again replaces it)
--   attributes.remove_modifier(player, id, source)     attributes.remove_source(player, source) -> how many were removed
--   attributes.modifiers(player, id) -> { { source=, op=, value= }, ... }          attributes.list(player) -> { id = value }
--   attributes.describe(id) -> { id, title, default, min, max }                    attributes.ids() -> sorted ids
--   attributes.on_change(fn)    fn(player, id, value, old) for every change of any attribute
--   attributes.of(entity) (a creature's own numbers), attributes.item_modifiers / with_item / apply_items (modifiers on items)
--   attributes.clear(player)    forget a player's modifiers (called when they leave); the base values are kept
-- Modifiers are meant to be re-added by whatever causes them (the boots, the potion) when it becomes active again, so only the base
-- values are saved with the world (engine.set_storage "attributes:<player>"). Docs: docs/guides/attributes.md. Test: tests/attributes_test.lua

local A = rawget(_G, "attributes") or {}
_G.attributes = A
A.version = 1

local defs = {}               -- id -> def
local players = {}            -- player -> { base = { id = n }, mods = { id = { source = {op,value} } }, last = { id = n } }
local listeners = {}
local OPS = { add = true, mul_base = true, mul_total = true }

local function full(id)
    id = tostring(id)
    if id:find(":", 1, true) then return id end
    return "base:" .. id
end

local function P(player)
    local p = players[player]
    if not p then p = { base = {}, mods = {}, last = {} }; players[player] = p end
    return p
end

function A.register(id, def)
    id = full(id)
    def = def or {}
    if def.min and def.max and def.min > def.max then error("attributes.register: min is larger than max for " .. id, 2) end
    local d = { id = id, title = def.title or id:match(":(.*)$") or id, default = def.default or 0, min = def.min, max = def.max,
                on_change = def.on_change, apply = def.apply }
    defs[id] = d
    return d
end

local function def_of(id) return defs[id] or { id = id, default = 0 } end

local function clamp(d, v)
    if d.min and v < d.min then v = d.min end
    if d.max and v > d.max then v = d.max end
    return v
end

local function compute(player, id)
    local p = P(player)
    local d = def_of(id)
    local base = p.base[id]
    if base == nil then base = d.default end
    local add, mb, mt = 0, 0, 1
    for _, m in pairs(p.mods[id] or {}) do
        if m.op == "add" then add = add + m.value
        elseif m.op == "mul_base" then mb = mb + m.value
        else mt = mt * (1 + m.value) end
    end
    return clamp(d, (base + add) * (1 + mb) * mt)
end

-- tell the ones who care, when the number really changed
local function changed(player, id)
    local p = P(player)
    local v, old = compute(player, id), p.last[id]
    if old == nil then old = def_of(id).default end
    if v == old then return v end
    p.last[id] = v
    local d = def_of(id)
    if d.apply then pcall(d.apply, player, v, old) end
    if d.on_change then local ok, err = pcall(d.on_change, player, v, old); if not ok then print("[attributes] on_change of " .. id .. ": " .. tostring(err)) end end
    for _, fn in ipairs(listeners) do
        local ok, err = pcall(fn, player, id, v, old)
        if not ok then print("[attributes] listener: " .. tostring(err)) end
    end
    return v
end

function A.get(player, id) return compute(player, full(id)) end
function A.get_base(player, id)
    id = full(id)
    local b = P(player).base[id]
    if b == nil then b = def_of(id).default end
    return b
end

local function save(player)
    if not (engine and engine.set_storage) then return end
    local parts = {}
    for id, v in pairs(P(player).base) do parts[#parts + 1] = id .. "=" .. tostring(v) end
    table.sort(parts)
    engine.set_storage("attributes:" .. player, table.concat(parts, ";"))
end

function A.set_base(player, id, n)
    id = full(id)
    if type(n) ~= "number" or n ~= n then error("attributes.set_base: a number, please", 2) end
    P(player).base[id] = n
    save(player)
    return changed(player, id)
end

function A.add_modifier(player, id, source, mod)
    id = full(id)
    if type(source) ~= "string" or source == "" then error("attributes.add_modifier: give the source a name (your mod's id), so it can be removed again", 2) end
    if type(mod) ~= "table" or type(mod.value) ~= "number" then error("attributes.add_modifier: mod is { op = \"add\"|\"mul_base\"|\"mul_total\", value = number }", 2) end
    local op = mod.op or "add"
    if not OPS[op] then error("attributes.add_modifier: op '" .. tostring(op) .. "' is not add, mul_base or mul_total", 2) end
    local p = P(player)
    p.mods[id] = p.mods[id] or {}
    p.mods[id][source] = { op = op, value = mod.value }
    return changed(player, id)
end

function A.remove_modifier(player, id, source)
    id = full(id)
    local p = P(player)
    if p.mods[id] and p.mods[id][source] then
        p.mods[id][source] = nil
        changed(player, id)
        return true
    end
    return false
end

function A.remove_source(player, source)
    local p, n = P(player), 0
    local touched = {}
    for id, set in pairs(p.mods) do
        if set[source] then set[source] = nil; n = n + 1; touched[#touched + 1] = id end
    end
    table.sort(touched)
    for _, id in ipairs(touched) do changed(player, id) end
    return n
end

function A.modifiers(player, id)
    local out = {}
    for source, m in pairs(P(player).mods[full(id)] or {}) do out[#out + 1] = { source = source, op = m.op, value = m.value } end
    table.sort(out, function(a, b) return a.source < b.source end)
    return out
end

function A.list(player)
    local out, seen = {}, {}
    for id in pairs(defs) do seen[id] = true end
    local p = P(player)
    for id in pairs(p.base) do seen[id] = true end
    for id in pairs(p.mods) do seen[id] = true end
    for id in pairs(seen) do out[id] = compute(player, id) end
    return out
end

function A.describe(id)
    id = full(id)
    local d = defs[id]
    if not d then return nil end
    return { id = d.id, title = d.title, default = d.default, min = d.min, max = d.max }
end

function A.ids()
    local out = {}
    for id in pairs(defs) do out[#out + 1] = id end
    table.sort(out)
    return out
end

function A.on_change(fn)
    if type(fn) ~= "function" then error("attributes.on_change: a function, please", 2) end
    listeners[#listeners + 1] = fn
end

function A.clear(player)
    local p = players[player]
    if not p then return end
    local ids = {}
    for id in pairs(p.mods) do ids[#ids + 1] = id end
    table.sort(ids)
    p.mods = {}
    for _, id in ipairs(ids) do changed(player, id) end
end

-- a player's saved base values come back when they are first asked about
local loaded = {}
local function load_player(player)
    if loaded[player] then return end
    loaded[player] = true
    if not (engine and engine.get_storage) then return end
    local text = engine.get_storage("attributes:" .. player)
    if type(text) ~= "string" or text == "" then return end
    local p = P(player)
    for pair in text:gmatch("[^;]+") do
        local id, v = pair:match("^(.-)=(.*)$")
        if id and tonumber(v) then p.base[id] = tonumber(v) end
    end
end
local get0, getb0 = A.get, A.get_base
function A.get(player, id) load_player(player); return get0(player, id) end
function A.get_base(player, id) load_player(player); return getb0(player, id) end
local setb0, addm0 = A.set_base, A.add_modifier
function A.set_base(player, id, n) load_player(player); return setb0(player, id, n) end
function A.add_modifier(player, id, source, mod) load_player(player); return addm0(player, id, source, mod) end

-- ---- creatures and other things --------------------------------------------------------------------------
-- attributes.of(entity) -> the same numbers for one creature, kept in its self.data (so they are saved with it):
--   local a = attributes.of(self)
--   a.get("movement_speed", 6)        -- 6 = its own base when none has been set
--   a.set_base("jump_strength", 0.8)
--   a.add_modifier("max_health", "mymod:boss", { op = "add", value = 20 })     a.remove_modifier("max_health", "mymod:boss")
--   a.modifiers("max_health")
function A.of(entity)
    local function store(make)
        local d = entity and entity.data
        if type(d) ~= "table" then return nil end
        if not d.attr and make then d.attr = { base = {}, mods = {} } end
        return d.attr
    end
    local h = {}
    function h.get(id, base)
        id = full(id)
        local def, s = def_of(id), store(false)
        local b = s and s.base[id]
        if b == nil then b = base ~= nil and base or def.default end
        local add, mb, mt = 0, 0, 1
        for _, m in pairs(s and s.mods[id] or {}) do
            if m.op == "add" then add = add + m.value elseif m.op == "mul_base" then mb = mb + m.value else mt = mt * (1 + m.value) end
        end
        return clamp(def, (b + add) * (1 + mb) * mt)
    end
    function h.set_base(id, n) local s = store(true); if s then s.base[full(id)] = n end end
    function h.add_modifier(id, source, mod)
        assert(type(source) == "string" and type(mod) == "table" and OPS[mod.op or "add"] and type(mod.value) == "number",
            "attributes.of(e).add_modifier(id, source, { op, value })")
        local s = store(true)
        if not s then return end
        id = full(id)
        s.mods[id] = s.mods[id] or {}
        s.mods[id][source] = { op = mod.op or "add", value = mod.value }
    end
    function h.remove_modifier(id, source)
        local s = store(false)
        if s and s.mods[full(id)] then s.mods[full(id)][source] = nil end
    end
    function h.modifiers(id)
        local out, s = {}, store(false)
        for source, m in pairs(s and s.mods[full(id)] or {}) do out[#out + 1] = { source = source, op = m.op, value = m.value } end
        table.sort(out, function(a, b) return a.source < b.source end)
        return out
    end
    return h
end

-- ---- modifiers carried by an item ------------------------------------------------------------------------
-- An item's data text can carry modifiers; they count while a mod says the item is in use (held, worn...).
--   meta = attributes.with_item(meta, "speed", "mul_base", 0.2)    (value nil takes it off)
--   attributes.item_modifiers(meta) -> { { id=, op=, value= }, ... }
--   attributes.apply_items(player, "mymod:worn", { meta1, meta2 })  -- replaces what that source gave before
--   attributes.describe_modifier({ id=, op=, value= }) -> "+20% Speed"
function A.item_modifiers(meta)
    local out = {}
    if not (tools and tools.read_data) or type(meta) ~= "string" or meta == "" then return out end
    for part in tostring(tools.read_data(meta).attr or ""):gmatch("[^;]+") do
        local id, op, v = part:match("^([^|]+)|([^|]+)|([%-%d%.]+)$")
        if id and OPS[op] and tonumber(v) then out[#out + 1] = { id = id, op = op, value = tonumber(v) } end
    end
    return out
end

function A.with_item(meta, id, op, value)
    id, op = full(id), op or "add"
    assert(OPS[op], "attributes.with_item: add, mul_base or mul_total")
    local parts = {}
    for _, m in ipairs(A.item_modifiers(meta)) do
        if not (m.id == id and m.op == op) then parts[#parts + 1] = m.id .. "|" .. m.op .. "|" .. m.value end
    end
    if value then parts[#parts + 1] = id .. "|" .. op .. "|" .. value end
    return tools.with_data(meta or "", "attr", #parts > 0 and table.concat(parts, ";") or nil)
end

local given = {}                                    -- player -> source -> { key = { id, op, value } }
function A.apply_items(player, source, metas)
    local sum = {}
    for _, meta in ipairs(metas) do
        for _, m in ipairs(A.item_modifiers(meta)) do
            local key = m.id .. "|" .. m.op
            sum[key] = sum[key] or { id = m.id, op = m.op, value = 0 }
            sum[key].value = sum[key].value + m.value
        end
    end
    given[player] = given[player] or {}
    local was = given[player][source] or {}
    for key, m in pairs(was) do
        if not sum[key] then A.remove_modifier(player, m.id, source .. ":" .. m.op) end
    end
    for key, m in pairs(sum) do
        if not was[key] or was[key].value ~= m.value then A.add_modifier(player, m.id, source .. ":" .. m.op, { op = m.op, value = m.value }) end
    end
    given[player][source] = sum
end

function A.describe_modifier(m)
    local d = def_of(full(m.id))
    local title = d.title or full(m.id):match(":(.*)$")
    local sign = m.value >= 0 and "+" or "-"
    local v = math.abs(m.value)
    if m.op == "add" then return sign .. (v == math.floor(v) and string.format("%d", v) or string.format("%.2f", v)) .. " " .. title end
    return sign .. math.floor(v * 100 + 0.5) .. "% " .. title
end

-- ---- built-in attributes ---------------------------------------------------------------------------------
local function physics(player)
    local fx = rawget(_G, "effects")
    if fx and fx._push_physics then fx._push_physics(player)
    elseif engine and engine.set_player_physics then
        engine.set_player_physics(player, { speed = A.get(player, "speed"), jump = A.get(player, "jump"), gravity = A.get(player, "gravity"),
                                            swim = A.get(player, "swim") })
    end
end
A.register("base:speed",   { title = "Speed",   default = 1, min = 0, max = 10, apply = physics })
A.register("base:jump",    { title = "Jump",    default = 1, min = 0, max = 10, apply = physics })
A.register("base:gravity", { title = "Gravity", default = 1, min = 0, max = 10, apply = physics })
A.register("base:swim",    { title = "Swim Speed", default = 1, min = 0, max = 10, apply = physics })
A.register("base:max_health",  { title = "Max health",  default = 20, min = 1, max = 1024 })
A.register("base:reach",       { title = "Reach",       default = 4.5, min = 0, max = 64 })
A.register("base:dig_speed",   { title = "Dig speed",   default = 1, min = 0, max = 100 })
A.register("base:attack_damage", { title = "Attack damage", default = 1, min = 0, max = 1024 })
A.register("base:luck",        { title = "Luck",        default = 0, min = -1024, max = 1024 })
A.register("base:knockback_resistance", { title = "Knockback resistance", default = 0, min = 0, max = 1 })
A.register("base:movement_speed",  { title = "Movement speed", default = 4, min = 0, max = 100 })   -- creatures, blocks a second
A.register("base:follow_range",    { title = "Follow range", default = 32, min = 0, max = 2048 })
A.register("base:jump_strength",   { title = "Jump strength", default = 0.7, min = 0, max = 2 })
A.register("base:spawn_reinforcements", { title = "Reinforcements", default = 0, min = 0, max = 1 })

local ev = rawget(_G, "events")
if ev and ev.on then
    ev.on("player_leave", function(e) A.clear(e.player); loaded[e.player] = nil; players[e.player] = nil end, { name = "attributes" })
end

return A
