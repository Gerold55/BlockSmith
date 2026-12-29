-- SPDX-License-Identifier: LGPL-2.1-or-later
-- Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
-- ranged.lua: things you throw, shoot and cast - snowballs, arrows from a bow, a fishing rod. Part of the base mod.
--
-- The flight is a physics body (lualib/physics.lua): gravity, drag, hits against the real blocks, arrows that point along
-- their flight and stick in what they hit (saved with the world), a bobber that floats. This file adds the rest:
-- who threw it, what it hurts, using items, drawing a bow, ammo, fishing.
--
--   -- 1. a kind of projectile (what flies)
--   ranged.register_projectile("mymod:arrow", {
--       entity = { model = "arrow.geo.json", texture = "arrow.png", hitbox = { 0.2, 0.2 }, scale = 1 },   -- how it looks (or an entity name)
--       size = 0.15, gravity = 20, drag = 0.02,          -- the physics body
--       damage = 6,                                      -- hurts mobs and players it hits (a shot can change it)
--       stick = true, stuck_lifetime = 60,               -- stays in the block it hit (and is saved) ...
--       pickup = "arrow",                                -- ... and gives this item back to a player who walks up to it
--       lifetime = 30,                                   -- seconds in the air at most
--       on_hit_entity = function(body, target, info) end, -- return false to fly on; info = { pos, owner, damage, speed }
--       on_hit_player = function(body, player, info) end,
--       on_hit_block  = function(body, pos, info) end,    -- return false to fly on
--       (a mob can dodge any shot: self.dodge_projectile = function(self, body) return true end, and it flies on by)
--       on_remove = function(body, reason) end,           -- "hit", "expired", "stuck-expired", "picked-up"
--       trail = "core_blocks:spark",                      -- a particle id along the flight (optional)
--   })
--
--   -- 2. what uses it
--   ranged.register_throwable("snowball", { projectile = "mymod:snowball", speed = 18, cooldown = 0.3, consume = true })
--   ranged.register_ammo("arrow", { projectile = "mymod:arrow", damage = 1 })              -- damage is a multiplier
--   ranged.register_bow("bow", { ammo = { "arrow" }, draw_time = 1.0, speed = 55, damage = 6, spread = 3 })
--   ranged.register_rod("fishing_rod", { bobber = { entity = {...} }, wait = { 5, 25 }, max_line = 30 })
--
--   -- 3. from code (the server, a host, singleplayer):
--   ranged.shoot("mymod:arrow", owner_name, { x, y, z }, { dx, dy, dz }, { speed = 40, damage = 7, spread = 1 }) -> body
--   ranged.shoot_from_player("mymod:arrow", "Alex", { speed = 40 })    -- from the player's eye along where they look
--
-- Where it runs. Using an item is the player's game: it works out how long the bow was drawn, which ammo it takes, and tells
-- the world as plain text (engine.send_to_server("ranged:act", "bow bow arrow 0.85")). The world - the server, a host,
-- singleplayer - checks it (rate, ranges, that the item exists), takes the player's real eye and look from
-- engine.get_player_info, and makes the shot. No Lua ever travels. Ammo must be in the hotbar.
--
-- Weapons beyond the bow (all share ammunition, wear and enchantments, so a gun mod works next to the bow):
--   ranged.register_crossbow(item, { ammo, draw_time, speed, damage })       hold to load, click to fire
--   ranged.register_gun(item, { ammo, cooldown, auto, speed, damage, spread, pellets, recoil, magazine, reload_time, durability })
--   ranged.register_throwable(item, { projectile, ..., durability })       a trident: wears, keeps enchantments, comes back when picked up
--   ranged.register_enchant(name, { max_level, modify, on_shoot, on_hit, keeps_ammo, draw_time })    Power, Flame, Punch, Infinity...
--   ranged.add_ammo_source(id, { find, take, count })                        ammunition kept anywhere (inventory, offhand, backpack, a quiver)
--   ranged.reload([slot])                                                    start a gun's reload (a mod may bind a key to it)
-- Durability and enchantments use the tools API (tools.wear, enchantments.*): give `durability` to a weapon and it is a tool.
-- See docs/guides/ranged.md.
--
-- Settings: ranged.settings.act_rate (acts per second a player may make), eye_height, pickup_radius, max_speed, hit_radius.

ranged = ranged or {}
local R = ranged

R.settings = R.settings or {
    act_rate = 6,            -- a player's acts a second the world accepts
    eye_height = 1.62,
    max_speed = 160,         -- no shot is faster (a gun's bullet may be fast: the flight is checked along its path)
    max_damage = 40,
    pickup_radius = 1.4,     -- a stuck arrow is picked up this close to a player
    pickup_delay = 0.6,      -- seconds after it sticks
    hit_radius = 0.5,        -- how close to a mob or a player centre a projectile must get
    draw_slow = true,        -- (reserved) drawing a bow slows the player
    inherit_velocity = false,   -- a player's shot or throw carries the speed they are moving at
    bounce_off_creative = false, -- a shot that reaches a creative player drops away instead of passing through
}
local S = R.settings

R.projectiles, R.throwables, R.ammo, R.bows, R.rods = {}, {}, {}, {}, {}

local floor, sqrt, max, min, random = math.floor, math.sqrt, math.max, math.min, math.random
local function clamp(v, lo, hi) return max(lo, min(hi, v)) end
local function authority() return not engine or not engine.is_authority or engine.is_authority() end
local function copy(t) local o = {} for k, v in pairs(t or {}) do o[k] = v end return o end
local function norm(x, y, z)
    local l = sqrt(x * x + y * y + z * z)
    if l < 1e-9 then return 0, 1, 0 end
    return x / l, y / l, z / l
end
local clock = 0               -- seconds, counted in on_update (a sandbox has no os.clock)

local function listpos(pos)
    if pos and pos.x then return { pos.x, pos.y, pos.z } end
    return pos
end
local function play(id, pos, gain, pitch)
    pos = listpos(pos)
    if id and sounds and sounds.has and sounds.has(id) then
        pcall(sounds.play, id, { pos = pos, gain = gain, pitch = pitch })
    end
end
local function puff(id, pos, amount)
    pos = listpos(pos)
    if id and particles and particles.emit then
        pcall(particles.emit, id, { pos = pos, amount = amount or 1, near = 48 })
    end
end

-- ===========================================================================
-- Telling a player's game something (plain text on "ranged:msg")
-- ===========================================================================
local handle_msg
local function tell(player, text)
    if engine.send_to_player and engine.send_to_player(player, "ranged:msg", text) then return end
    if engine.get_player_name and player == engine.get_player_name() and handle_msg then handle_msg(text) end
end

-- ===========================================================================
-- Who is where and which way they look (the world's own numbers)
-- ===========================================================================
-- how fast each player is moving (from where they were), for settings.inherit_velocity
R.moving = R.moving or {}
if events and events.on then
    events.on("update", function(ev)
        local dt = ev and ev.dt or 0
        if not S.inherit_velocity or dt <= 0 or not entities.get_players then return end
        for _, p in ipairs(entities.get_players()) do
            local m = R.moving[p.name]
            if m then
                local vx, vz = (p.x - m.x) / dt, (p.z - m.z) / dt
                if vx * vx + vz * vz > 900 then vx, vz = 0, 0 end            -- (a teleport, not a run)
                m.vx, m.vz, m.x, m.z = vx, vz, p.x, p.z
            else R.moving[p.name] = { x = p.x, z = p.z, vx = 0, vz = 0 } end
        end
    end)
end

local function pose(name, client_dir)
    local info = engine.get_player_info and engine.get_player_info(name)
    if not info then return nil end
    local lx, ly, lz
    if info.look then lx, ly, lz = info.look.x, info.look.y, info.look.z
    elseif client_dir then lx, ly, lz = client_dir[1], client_dir[2], client_dir[3] end
    if not lx then return nil end
    lx, ly, lz = norm(lx, ly, lz)
    return { x = info.x, y = info.y + S.eye_height, z = info.z, dx = lx, dy = ly, dz = lz, dim = info.dimension }
end

-- ===========================================================================
-- Projectiles
-- ===========================================================================
local visual_names = {}

local function find_target(b, def, x, y, z)
    local d = b.data
    if d.spent then return nil end
    local grace = b.age < 0.25
    local r = S.hit_radius + (def.radius or 0)
    -- (looked for well beyond the hit radius: in_radius measures to a mob's feet, and tall ones are hit far above them)
    for _, other in ipairs(entities.in_radius(x, y, z, r + 4)) do
        if other.name ~= "__item" and not visual_names[other.name] and other.damage and other.id ~= d.owner_id then
            -- the box of the mob: horizontal reach 'r' around its feet, from its feet to its head
            local ex, ey, ez = other:get_pos()
            local w, h = 0.4, 1.0
            if entities.hitbox then
                local hw, hh = entities.hitbox(other.name)
                local sc = other.get_hitbox_scale and other:get_hitbox_scale() or 1
                if hw then w, h = hw * sc, hh * sc end
            end
            if (ex - x) ^ 2 + (ez - z) ^ 2 <= (r + w / 2) ^ 2 and y >= ey - 0.15 and y <= ey + h + 0.1 then
                return "entity", other
            end
        end
    end
    for _, p in ipairs(entities.get_players()) do
        if not (grace and p.name == d.owner) and p.name ~= nil then
            if (p.x - x) ^ 2 + (p.z - z) ^ 2 <= (r + 0.15) ^ 2 and y >= p.y - 0.2 and y <= p.y + 1.9 then
                if p.name ~= d.owner or b.age > 0.25 then return "player", p.name end
            end
        end
    end
end

local function impact(b, def, kind, target, x, y, z)
    local d = b.data
    local tid = kind == "entity" and target.id or target
    if d.hit_ids and d.hit_ids[tid] then return false end            -- (a piercing shot does not hit the same one twice)
    if kind == "entity" and target.dodge_projectile and target:dodge_projectile(b) then return false end
    if kind == "player" and S.bounce_off_creative and engine.get_player_mode and engine.get_player_mode(target) == "creative" then
        d.spent = true
        b:set_velocity(-(d.dx or 0) * 2, 2, -(d.dz or 0) * 2)
        return true
    end
    local info = { pos = { x = x, y = y, z = z }, owner = d.owner, damage = d.damage, speed = d.speed }
    if kind == "entity" then
        if def.on_hit_entity and def.on_hit_entity(b, target, info) == false then return false end
    else
        if def.on_hit_player and def.on_hit_player(b, target, info) == false then return false end
    end
    -- enchantments on the weapon that made this shot (Flame, Punch...): they may change the damage
    local ctx = { kind = kind, target = target, owner = d.owner, damage = d.damage or 0, body = b, pos = info.pos, weapon = d.weapon }
    if type(d.ench) == "table" then
        local names = {}
        for name in pairs(d.ench) do names[#names + 1] = name end
        table.sort(names)
        for _, name in ipairs(names) do
            local e = R.enchants[name]
            if e and e.on_hit then ctx.level = d.ench[name]; pcall(e.on_hit, ctx) end
        end
    end
    if kind == "entity" then
        if ctx.damage > 0 then target:damage(ctx.damage, d.owner) end
    else
        -- a game can spare some players (team mates): ranged.can_hit_player(owner, victim) returns false
        local spared = R.can_hit_player and R.can_hit_player(d.owner, target) == false
        if ctx.damage > 0 and entities.damage_player and not spared then
            if R.on_player_hit then R.on_player_hit(d.owner, target) end
            entities.damage_player(target, ctx.damage, R.hit_reason and R.hit_reason(d.owner, target, def.reason or "projectile")
                or def.reason or "projectile")
        end
    end
    play(def.hit_sound, info.pos, 1, 0.9 + random() * 0.2)
    puff(def.hit_particle, info.pos, 3)
    if (d.pierce or 0) > 0 then
        d.pierce = d.pierce - 1
        d.hit_ids = d.hit_ids or {}
        d.hit_ids[tid] = true
        return false                                                   -- flies on through
    end
    physics.body.remove(b)
    if def.on_remove then pcall(def.on_remove, b, "hit") end
    return true
end

local function flight_step(b, dt)
    local def = R.projectiles[b.type_name]
    local d = b.data
    if not def then physics.body.remove(b); return end
    local x, y, z = b.pos[1], b.pos[2] + b.h / 2, b.pos[3]
    local px, py, pz = d.px or x, d.py or y, d.pz or z
    local len = sqrt((x - px) ^ 2 + (y - py) ^ 2 + (z - pz) ^ 2)
    local n = max(1, math.ceil(len / 0.3))
    for i = 1, n do
        local t = i / n
        local sx, sy, sz = px + (x - px) * t, py + (y - py) * t, pz + (z - pz) * t
        local kind, target = find_target(b, def, sx, sy, sz)
        if kind and impact(b, def, kind, target, sx, sy, sz) then return end
    end
    d.px, d.py, d.pz = x, y, z
    if def.trail and random() < 0.5 then puff(def.trail, { x, y, z }, 1) end
    if def.on_step then pcall(def.on_step, b, dt) end
end

local function stick(b, def, speed)
    local d = b.data
    local vx, vy, vz = norm(d.dx or 0, d.dy or 0, d.dz or 0)
    b:set_pos(b.pos[1] + vx * 0.12, b.pos[2] + vy * 0.12, b.pos[3] + vz * 0.12)
    b:freeze()
    d.stuck = true
    d.stuck_at = clock
    b.lifetime = b.age + (def.stuck_lifetime or 60)
    b:set_saved(true)
    play(def.stick_sound, { b.pos[1], b.pos[2], b.pos[3] }, 0.8, 0.9 + random() * 0.3)
end

local function block_hit(b, axis, speed)
    local def = R.projectiles[b.type_name]
    local d = b.data
    if not def or d.stuck or speed < 1.5 then return end
    local vx, vy, vz = norm(d.dx or 0, d.dy or 0, d.dz or 0)
    local pos = { x = floor(b.pos[1] + vx * 0.3), y = floor(b.pos[2] + b.h / 2 + vy * 0.3), z = floor(b.pos[3] + vz * 0.3) }
    local info = { pos = { x = b.pos[1], y = b.pos[2], z = b.pos[3] }, owner = d.owner, damage = d.damage, speed = speed,
                   block = engine.get_block_name and engine.get_block_name(pos.x, pos.y, pos.z) }
    if def.on_hit_block and def.on_hit_block(b, pos, info) == false then return end
    if def.stick then
        stick(b, def, speed)
    else
        play(def.hit_sound, info.pos, 0.8, 0.9 + random() * 0.2)
        puff(def.hit_particle, info.pos, 4)
        physics.body.remove(b)
        if def.on_remove then pcall(def.on_remove, b, "hit") end
    end
end

-- Registers a kind of projectile. See the header of this file for the fields.
function R.register_projectile(name, def)
    if type(name) ~= "string" or type(def) ~= "table" then error("ranged.register_projectile(name, def)", 2) end
    def = copy(def)
    def.size = def.size or 0.2
    def.damage = def.damage or 0
    R.projectiles[name] = def
    local visual
    if type(def.entity) == "table" and entities and entities.register then
        visual = name .. "_visual"
        local e = copy(def.entity)
        e.hitbox = e.hitbox or { 0.2, 0.2 }
        e.health, e.gravity, e.collides, e.solid, e.knockback, e.despawn = 100, false, false, false, false, true
        e.on_punch = function() return true end
        e.on_save = function() return nil end
        entities.register(visual, e)
        visual_names[visual] = true
    elseif type(def.entity) == "string" then
        visual = def.entity
        visual_names[visual] = true
    end
    local body = {
        size = def.size, gravity = def.gravity or 20, drag = def.drag or 0.02, friction = def.friction or 6,
        bounce = def.bounce or 0, align = "velocity", entity_type = visual, lifetime = def.lifetime or 30,
        buoyancy = def.buoyancy or 0, fluid_drag = def.fluid_drag or 4,
        on_step = flight_step, on_hit = block_hit,
        on_remove = function(b, reason)
            if reason == "expired" and def.on_remove then pcall(def.on_remove, b, b.data.stuck and "stuck-expired" or "expired") end
            if b.entity and entities and entities.get then
                local en = entities.get(b.entity)
                if en then en:remove() end
            end
        end,
    }
    for _, k in ipairs({ "mass", "spin", "rolling", "radius" }) do if def[k] ~= nil then body[k] = def[k] end end
    physics.body.register(name, body)
end

-- ranged.shoot(name, owner, pos, dir [, opts]) -> body. opts: speed, damage, spread (degrees), owner_id
function R.shoot(name, owner, pos, dir, opts)
    opts = opts or {}
    local def = R.projectiles[name]
    if not def then error("ranged.shoot: no projectile called " .. tostring(name), 2) end
    local dx, dy, dz = norm(dir[1] or dir.x, dir[2] or dir.y, dir[3] or dir.z)
    local spread = (opts.spread or def.spread or 0)
    if spread > 0 then
        local a = math.rad(spread)
        dx, dy, dz = norm(dx + (random() - 0.5) * 2 * a, dy + (random() - 0.5) * 2 * a, dz + (random() - 0.5) * 2 * a)
    end
    local speed = clamp(opts.speed or def.speed or 20, 0.5, S.max_speed)
    local carried = S.inherit_velocity and owner and R.moving[owner]
    local b, err = physics.body.spawn(name, {
        pos = { pos[1] or pos.x, (pos[2] or pos.y) - def.size / 2, pos[3] or pos.z },
        velocity = { dx * speed + (carried and carried.vx or 0), dy * speed, dz * speed + (carried and carried.vz or 0) },
        dimension = opts.dimension, saved = false,
        data = { owner = owner, owner_id = opts.owner_id, damage = clamp(opts.damage or def.damage, 0, S.max_damage),
                 speed = speed, dx = dx, dy = dy, dz = dz },
    })
    if not b then return nil, err end
    b.yaw, b.pitch = math.atan(dz, dx) * 180 / math.pi, math.atan(dy, sqrt(dx * dx + dz * dz)) * 180 / math.pi
    b.rot_dirty = true
    return b
end

-- ranged.shoot_from_player(name, player [, opts]) -> body: from their eye, a little to the side and down, along their look
function R.shoot_from_player(name, player, opts)
    opts = opts or {}
    local p = pose(player, opts.dir)
    if not p then return nil, "unknown player" end
    local sx, sz = -p.dz, p.dx                       -- to their right, level
    local l = sqrt(sx * sx + sz * sz); if l > 1e-6 then sx, sz = sx / l, sz / l end
    local o = { p.x + p.dx * 0.5 - sx * 0.15, p.y - 0.15 + p.dy * 0.5, p.z + p.dz * 0.5 - sz * 0.15 }
    opts = copy(opts); opts.dimension = opts.dimension or p.dim
    return R.shoot(name, player, o, { p.dx, p.dy, p.dz }, opts)
end

-- ===========================================================================
-- Items: throwables, ammo, bows, crossbows, guns
-- ===========================================================================
R.guns, R.crossbows, R.enchants, R.ammo_sources = {}, {}, {}, {}

-- ---- tools: durability and enchantments come from the tools API (wear and enchantments live in the stack's data) ----
local function ensure_tool(item, kind, def)
    if not (tools and tools.register and tools.register_type and tools.is_tool) then return end
    if tools.is_tool(item) then return end
    pcall(tools.register_type, kind, { damage = 1 })
    -- image = false: the item itself is registered by its mod, the tool only adds wear and enchantments
    local ok, err = pcall(tools.register, { name = item, type = kind, durability = def.durability or 0, damage = 1,
                                            repair = def.repair, image = false })
    if not ok then print("[ranged] could not make " .. item .. " a tool: " .. tostring(err)) end
end

-- ---- enchantments ----------------------------------------------------------------------------------------------
-- ranged.register_enchant("power", {
--     title = "Power", max_level = 5, types = { "bow", "crossbow" },        -- (the enchantments library entry, made for you)
--     modify = function(ctx, level) ctx.damage = ctx.damage * (1 + 0.25 * (level + 1)) end,    -- before the shot leaves
--     on_shoot = function(ctx, level, shot) end,                            -- once for every projectile that was made
--     on_hit = function(ctx) end,       -- a projectile hit: ctx = { level, kind = "entity"|"player", target, owner, damage (change it), body, pos }
--     keeps_ammo = function(level, ammo_item) return true end,              -- shooting does not use the ammo up (Infinity)
--     draw_time = function(level) return 1 - 0.2 * level end,               -- multiplies how long a bow or crossbow takes to draw
--     reload_time = function(level) return 0.8 end,                         -- multiplies a gun's reload
-- })
-- modify's ctx: player, weapon, kind ("bow"|"crossbow"|"gun"|"throw"), ammo, power, speed, damage, spread, pellets, projectile, pierce.
function R.register_enchant(name, def)
    if type(name) ~= "string" or not name:match("^[%w_%.]+$") or type(def) ~= "table" then
        error("ranged.register_enchant(name, def): a name of letters, digits, _ and .", 2)
    end
    def = copy(def)
    def.max_level = def.max_level or 1
    R.enchants[name] = def
    if enchantments and enchantments.register and enchantments.exists and not enchantments.exists(name) then
        enchantments.register(name, { title = def.title or name, max_level = def.max_level,
                                      types = def.types or { "bow", "crossbow", "gun" }, exclusive = def.exclusive })
    end
end

-- the player's game: which ranged enchantments the weapon in this slot has, as { name = level } and as text for the world
local function slot_enchants(slot)
    local out = {}
    if slot and enchantments and enchantments.of then
        local ok, all = pcall(enchantments.of, slot)
        if ok and type(all) == "table" then
            for name, level in pairs(all) do if R.enchants[name] then out[name] = level end end
        end
    end
    return out
end
local function ench_text(t)
    local names = {}
    for name in pairs(t) do names[#names + 1] = name end
    table.sort(names)
    if #names == 0 then return "-" end
    local parts = {}
    for _, n in ipairs(names) do parts[#parts + 1] = n .. "=" .. floor(t[n]) end
    return table.concat(parts, ",")
end
-- the world: the same text back, checked (a name that exists, a level that is allowed)
local function parse_ench(text)
    local out = {}
    if type(text) ~= "string" or text == "-" then return out end
    for name, level in text:gmatch("([%w_%.]+)=(%d+)") do
        local e = R.enchants[name]
        if e then out[name] = clamp(tonumber(level) or 1, 1, e.max_level or 1) end
    end
    return out
end
local function ench_factor(ench, field)
    local f = 1
    for name, level in pairs(ench) do
        local fn = R.enchants[name][field]
        if type(fn) == "function" then local ok, v = pcall(fn, level); if ok and type(v) == "number" then f = f * v end end
    end
    return max(0.1, f)
end

-- ---- ammo: from anywhere the player keeps it ---------------------------------------------------------------------
-- ranged.add_ammo_source("mymod:quiver", {
--     priority = 40,                                            -- lower is looked at first (offhand 10, hotbar 50, inventory 60, backpack 70)
--     find = function(wanted) return item_name, token end,      -- wanted = { "arrow", ... }; the first stack you have of one of them, or nil
--     take = function(token) return true end,                   -- use one up (the token is what find gave)
--     count = function(wanted) return n end,                    -- (optional) how many in all, for the status text
-- })
-- This runs in the player's game, where the player's inventory is. Craft & Ruin adds the survival inventory, the offhand and the worn
-- backpack; the hotbar is built in. A gun mod's magazines, a quiver mod's quiver: one more source and every weapon uses it.
function R.add_ammo_source(id, def)
    if type(id) ~= "string" or type(def) ~= "table" or type(def.find) ~= "function" or type(def.take) ~= "function" then
        error("ranged.add_ammo_source(id, { find = function(wanted), take = function(token) })", 2)
    end
    for i, s in ipairs(R.ammo_sources) do if s.id == id then table.remove(R.ammo_sources, i) break end end
    local s = copy(def); s.id = id; s.priority = def.priority or 50
    R.ammo_sources[#R.ammo_sources + 1] = s
    table.sort(R.ammo_sources, function(a, b) if a.priority ~= b.priority then return a.priority < b.priority end return a.id < b.id end)
end
function R.remove_ammo_source(id)
    for i, s in ipairs(R.ammo_sources) do if s.id == id then table.remove(R.ammo_sources, i) return true end end
    return false
end
local function listed(list, name) for _, a in ipairs(list) do if a == name then return true end end return false end
-- -> item, take (call take() to use one up), source id.  nil if the player has none.
function R.find_ammo(wanted)
    for _, s in ipairs(R.ammo_sources) do
        local ok, item, token = pcall(s.find, wanted)
        if ok and item and item ~= "" and listed(wanted, item) then
            return item, function() local ok2, res = pcall(s.take, token); return ok2 and res ~= false end, s.id
        end
    end
end
function R.count_ammo(wanted)
    local n = 0
    for _, s in ipairs(R.ammo_sources) do
        if s.count then local ok, c = pcall(s.count, wanted); if ok and type(c) == "number" then n = n + c end end
    end
    return n
end

local function creative() return engine.is_creative and engine.is_creative() end
local function consume_slot(slot, item)
    if creative() or not (hotbar and hotbar.get_slot and hotbar.set_slot) then return end
    local name, count = hotbar.get_slot(slot)
    if name ~= item then return end
    if (count or 1) > 1 then hotbar.set_slot(slot, item, count - 1) else hotbar.set_slot(slot, "", 0) end
end

R.add_ammo_source("ranged:hotbar", {
    priority = 50,
    find = function(wanted)
        if not (hotbar and hotbar.get_slot) then return nil end
        for i = 1, (hotbar.get_size and hotbar.get_size() or 9) do
            local name, count = hotbar.get_slot(i)
            if name and name ~= "" and (count or 0) > 0 and listed(wanted, name) then return name, { slot = i, item = name } end
        end
    end,
    take = function(t) consume_slot(t.slot, t.item) return true end,
    count = function(wanted)
        local n = 0
        if hotbar and hotbar.get_slot then
            for i = 1, (hotbar.get_size and hotbar.get_size() or 9) do
                local name, count = hotbar.get_slot(i)
                if name and listed(wanted, name) then n = n + (count or 0) end
            end
        end
        return n
    end,
})

-- what to shoot: real ammo, or in creative mode anything (a free one of the first kind)
local function acquire(wanted)
    local item, take = R.find_ammo(wanted)
    if creative() then return item or wanted[1], function() return true end end
    return item, take
end

-- ---- the stack in the hand: wear, and a little state a weapon keeps (loaded crossbow, gun magazine) ----------
local memory = {}                   -- when the tools API is missing: item name -> key -> value
local function state_get(slot, item, key)
    if tools and tools.get_data then local ok, v = pcall(tools.get_data, slot, key); if ok then return v end end
    return memory[item .. "|" .. key]
end
local function state_set(slot, item, key, value)
    if tools and tools.set_data then local ok = pcall(tools.set_data, slot, key, value); if ok then return end end
    memory[item .. "|" .. key] = value ~= nil and tostring(value) or nil
end
-- uses up some of the weapon's life; true if it broke (and is gone from the hand)
local function wear_weapon(slot, def, amount)
    if creative() or not def.durability or def.durability <= 0 or not (tools and tools.wear) then return false end
    local ok, broke = pcall(tools.wear, slot, amount or def.wear_per_shot or 1)
    return ok and broke == true
end

-- ---- registering ------------------------------------------------------------------------------------------------
function R.register_throwable(item, def)
    def = copy(def)
    if not def.projectile then error("ranged.register_throwable needs a projectile", 2) end
    def.speed = def.speed or 16
    def.cooldown = def.cooldown or 0.3
    def.consume = def.consume ~= false
    R.throwables[item] = def
    if def.durability then ensure_tool(item, "thrown", def) end
    if engine.register_item_use then
        engine.register_item_use(item, function(pointed) return R._client_throw(item, pointed) end)
    end
end

function R.register_ammo(item, def)
    def = copy(def)
    if not def.projectile then error("ranged.register_ammo needs a projectile", 2) end
    def.damage = def.damage or 1
    R.ammo[item] = def
end

function R.register_bow(item, def)
    def = copy(def)
    def.ammo = def.ammo or { "arrow" }
    def.draw_time = def.draw_time or 1.0
    def.min_power = def.min_power or 0.12
    def.speed = def.speed or 55
    def.damage = def.damage or 6
    def.spread = def.spread or 3
    R.bows[item] = def
    ensure_tool(item, "bow", def)
    if engine.register_item_release then
        engine.register_item_release(item, function(info) return R._client_release(item, info) end)
    end
end

-- A crossbow: hold to load it (draw_time), it stays loaded (kept in the item's data, so it survives a slot change and a save),
-- and the next click fires it. Fields as a bow, plus pellets (multishot-style extra bolts come from enchantments).
function R.register_crossbow(item, def)
    def = copy(def)
    def.ammo = def.ammo or { "arrow" }
    def.draw_time = def.draw_time or 1.25
    def.speed = def.speed or 75
    def.damage = def.damage or 9
    def.spread = def.spread or 1
    R.crossbows[item] = def
    ensure_tool(item, "crossbow", def)
    if engine.register_item_release then
        engine.register_item_release(item, function(info) return R._client_load(item, info) end)
    end
    if engine.register_item_use then
        engine.register_item_use(item, function(pointed) return R._client_crossbow_fire(item, pointed) end)
    end
end

-- A gun: a click shoots (hold to keep shooting with auto = true). The ammo is whatever register_ammo made (a bullet), taken from
-- any ammo source, or loaded into a magazine first.
--   ranged.register_gun("mymod:rifle", {
--       ammo = { "mymod:bullet" }, cooldown = 0.25, auto = false,     -- seconds between shots
--       speed = 110, damage = 5, spread = 1.2, pellets = 1,           -- a shotgun: pellets = 8, spread = 6
--       recoil = 1.2,                                                 -- degrees the view kicks up
--       magazine = 8, reload_time = 1.6,                              -- optional: shots before it must be reloaded (empty = reloads by itself)
--       durability = 600, wear_per_shot = 1, repair = "iron_ingot",   -- optional: wears out like a tool, and can be enchanted
--       sound = "mymod:bang", sound_empty = "mymod:click", sound_reload = "mymod:reload",
--       on_shoot = function(player, shot, ctx) end,
--   })
function R.register_gun(item, def)
    def = copy(def)
    def.ammo = def.ammo or { "bullet" }
    def.cooldown = def.cooldown or 0.25
    def.speed = def.speed or 110
    def.damage = def.damage or 5
    def.spread = def.spread or 1.5
    def.pellets = def.pellets or 1
    def.reload_time = def.reload_time or 1.5
    R.guns[item] = def
    ensure_tool(item, "gun", def)
    if engine.register_item_use then
        engine.register_item_use(item, function(pointed) return R._client_gun(item, pointed) end)
    end
end

-- every weapon: which kind and its definition
local function weapon_def(item) return R.bows[item] or R.crossbows[item] or R.guns[item] or R.throwables[item] end

-- ---- the player's game ------------------------------------------------------------------------------------------
local function look_dir()
    local yaw, pitch = 0, 0
    if engine.get_player_look then yaw, pitch = engine.get_player_look() end
    yaw, pitch = math.rad(yaw or 0), math.rad(pitch or 0)
    return { math.cos(yaw) * math.cos(pitch), math.sin(pitch), math.sin(yaw) * math.cos(pitch) }
end

local function send_act(text)
    if authority() then
        R._act(engine.get_player_name and engine.get_player_name() or "", text, look_dir())
    elseif engine.send_to_server then
        local d = look_dir()
        engine.send_to_server("ranged:act", string.format("%s %.3f %.3f %.3f", text, d[1], d[2], d[3]))
    end
end

local last_throw = {}
function R._client_throw(item, pointed)
    local def = R.throwables[item]
    if not def then return false end
    if pointed and pointed.repeat_click and not def.repeat_throw then return true end
    local now = clock
    if last_throw[item] and now - last_throw[item] < def.cooldown then return true end
    last_throw[item] = now
    local slot = pointed and pointed.slot
    local ench = slot and slot_enchants(slot) or {}
    local wear = 0
    if def.durability and slot then
        -- a trident that is thrown keeps its wear and enchantments: they travel with it and come back when it is picked up
        if wear_weapon(slot, def, 1) then return true end
        wear = (tools and tools.get_wear and tools.get_wear(slot)) or 0
    end
    send_act("throw " .. item .. " " .. ench_text(ench) .. " " .. floor(wear))
    if def.consume and pointed then consume_slot(pointed.slot, item) end
    return true
end

function R.draw_fraction(weapon_item)
    local def = R.bows[weapon_item] or R.crossbows[weapon_item]
    if not def then return 0 end
    local held = engine.get_item_hold and engine.get_item_hold() or 0
    local factor = 1
    if hotbar and hotbar.get_active_slot then factor = ench_factor(slot_enchants(hotbar.get_active_slot()), "draw_time") end
    return clamp(held / (def.draw_time * factor), 0, 1)
end

function R._client_release(item, info)
    local def = R.bows[item]
    if not def or info.cancelled then return end
    local ench = slot_enchants(info.slot)
    local power = clamp(info.held / (def.draw_time * ench_factor(ench, "draw_time")), 0, 1)
    if power < def.min_power then return end
    local ammo, take = acquire(def.ammo)
    if not ammo then R._no_ammo(def); return end
    send_act(string.format("bow %s %s %.3f %s", item, ammo, power, ench_text(ench)))
    local keeps = false
    for name, level in pairs(ench) do
        local fn = R.enchants[name].keeps_ammo
        if type(fn) == "function" then local ok, v = pcall(fn, level, ammo); if ok and v then keeps = true end end
    end
    if not keeps then take() end
    if info.slot then wear_weapon(info.slot, def) end
end

function R._no_ammo(def)
    if def and def.sound_empty then play(def.sound_empty, nil, 0.6, 1) end
    if hud and hud.show_here then
        pcall(hud.show_here, "ranged:noammo", { type = "actionbar", text = def and def.no_ammo_text or "Out of ammunition", duration = 1.0, position = "bottom" })
    end
end

local function keeps_ammo(ench, ammo)
    for name, level in pairs(ench) do
        local fn = R.enchants[name].keeps_ammo
        if type(fn) == "function" then local ok, v = pcall(fn, level, ammo); if ok and v then return true end end
    end
    return false
end

-- crossbow: let go after a long enough hold = loaded
function R._client_load(item, info)
    local def = R.crossbows[item]
    if not def or info.cancelled or not info.slot then return end
    if state_get(info.slot, item, "loaded") then return end
    local ench = slot_enchants(info.slot)
    if info.held < def.draw_time * ench_factor(ench, "draw_time") then return end
    local ammo, take = acquire(def.ammo)
    if not ammo then R._no_ammo(def); return end
    state_set(info.slot, item, "loaded", ammo)
    if not keeps_ammo(ench, ammo) then take() else state_set(info.slot, item, "kept", 1) end
    if def.sound_load then play(def.sound_load, nil, 0.8, 1) end
end
-- crossbow: a click fires a loaded one
function R._client_crossbow_fire(item, pointed)
    local def = R.crossbows[item]
    if not def or not pointed or not pointed.slot or pointed.repeat_click then return true end
    local slot = pointed.slot
    local ammo = state_get(slot, item, "loaded")
    if not ammo or ammo == "" then return true end
    local ench = slot_enchants(slot)
    state_set(slot, item, "loaded", nil); state_set(slot, item, "kept", nil)
    send_act(string.format("xbow %s %s %s", item, ammo, ench_text(ench)))
    wear_weapon(slot, def)
    return true
end

-- gun: shooting, the magazine, reloading
local gun_last, reloading = {}, nil
local function mag_of(slot, item) return tonumber(state_get(slot, item, "mag")) or 0 end

function R.reload(slot)
    slot = slot or (hotbar and hotbar.get_active_slot and hotbar.get_active_slot())
    if not slot then return false end
    local item = hotbar.get_slot(slot)
    local def = R.guns[item]
    if not def or not def.magazine or reloading then return false end
    if mag_of(slot, item) >= def.magazine then return false end
    if not creative() and not R.find_ammo(def.ammo) then R._no_ammo(def); return false end
    local ench = slot_enchants(slot)
    reloading = { slot = slot, item = item, done = clock + def.reload_time * ench_factor(ench, "reload_time") }
    if def.sound_reload then play(def.sound_reload, nil, 0.8, 1) end
    return true
end
local function finish_reload()
    local r = reloading
    reloading = nil
    local def = R.guns[r.item]
    local have = mag_of(r.slot, r.item)
    local kind = state_get(r.slot, r.item, "mag_ammo")
    while have < def.magazine do
        local ammo, take = acquire(def.ammo)
        if not ammo or (kind and kind ~= ammo) then break end
        kind = ammo
        take()
        have = have + 1
    end
    state_set(r.slot, r.item, "mag", have)
    if kind then state_set(r.slot, r.item, "mag_ammo", kind) end
end

function R._client_gun(item, pointed)
    local def = R.guns[item]
    if not def or not pointed or not pointed.slot then return true end
    if pointed.repeat_click and not def.auto then return true end
    if reloading or clock - (gun_last[item] or -9) < def.cooldown then return true end
    local slot = pointed.slot
    local ench = slot_enchants(slot)
    local ammo, take
    if def.magazine then
        if mag_of(slot, item) <= 0 then R.reload(slot); return true end
        ammo = state_get(slot, item, "mag_ammo") or def.ammo[1]
    else
        ammo, take = acquire(def.ammo)
        if not ammo then gun_last[item] = clock; R._no_ammo(def); return true end
    end
    gun_last[item] = clock
    send_act(string.format("gun %s %s %s", item, ammo, ench_text(ench)))
    if def.magazine then state_set(slot, item, "mag", mag_of(slot, item) - 1)
    elseif not keeps_ammo(ench, ammo) then take() end
    wear_weapon(slot, def)
    if (def.recoil or 0) > 0 and engine.get_player_look and engine.set_player_look then
        local yaw, pitch = engine.get_player_look()
        pcall(engine.set_player_look, yaw, clamp(pitch + def.recoil, -89, 89))
    end
    if def.magazine and mag_of(slot, item) <= 0 and def.auto_reload ~= false then R.reload(slot) end
    return true
end

-- ---- the world: what players' games ask for ------------------------------------------------------
local acts, cooldown = {}, {}
local function allowed(player, key, cd)
    local a = acts[player] or { tokens = S.act_rate * 2, at = clock }
    a.tokens = min(S.act_rate * 2, a.tokens + (clock - a.at) * S.act_rate); a.at = clock
    acts[player] = a
    if a.tokens < 1 then return false end
    if key and cd then
        local k = player .. "|" .. key
        if cooldown[k] and clock - cooldown[k] < cd then return false end
        cooldown[k] = clock
    end
    a.tokens = a.tokens - 1
    return true
end

local bobbers = {}            -- player -> body
local do_rod

-- One trigger pull / release / throw: works out the numbers (enchantments change them) and makes the projectiles.
-- kind: "bow" | "crossbow" | "gun" | "throw".  Returns the first projectile.
local function fire(player, kind, item, wdef, ammo_item, ammo_def, power, ench, dir, extra)
    local base_speed, base_damage, base_spread
    if kind == "throw" then
        base_speed, base_damage, base_spread = wdef.speed, wdef.damage, wdef.spread or 0
    elseif kind == "bow" then
        base_speed = wdef.speed * (0.25 + 0.75 * power) * (ammo_def.speed or 1)
        base_damage = wdef.damage * (0.3 + 0.7 * power) * ammo_def.damage * (power >= 0.97 and 1.3 or 1)
        base_spread = wdef.spread * (1 - power) + 0.3
    else
        base_speed = wdef.speed * (ammo_def.speed or 1)
        base_damage = wdef.damage * ammo_def.damage
        base_spread = wdef.spread
    end
    local ctx = { player = player, weapon = item, kind = kind, ammo = ammo_item, power = power, ench = ench,
                  speed = base_speed, damage = base_damage, spread = base_spread, pellets = wdef.pellets or 1,
                  projectile = ammo_def and ammo_def.projectile or wdef.projectile, pierce = 0 }
    local names = {}
    for name in pairs(ench) do names[#names + 1] = name end
    table.sort(names)
    for _, name in ipairs(names) do
        local e = R.enchants[name]
        if e.modify then pcall(e.modify, ctx, ench[name]) end
    end
    local first
    local n = clamp(floor(ctx.pellets), 1, 24)
    for i = 1, n do
        local shot = R.shoot_from_player(ctx.projectile, player,
            { speed = ctx.speed, damage = ctx.damage, spread = ctx.spread + (n > 1 and i > 1 and 2 or 0), dir = dir })
        if shot then
            shot.data.ench = ench
            shot.data.weapon = item
            shot.data.pierce = ctx.pierce
            if extra and extra.meta then shot.data.pickup_meta = extra.meta end
            for _, name in ipairs(names) do
                local e = R.enchants[name]
                if e.on_shoot then pcall(e.on_shoot, ctx, ench[name], shot) end
            end
            if wdef.on_shoot then pcall(wdef.on_shoot, player, shot, ctx) end
            first = first or shot
        end
    end
    if first then
        play(wdef.sound, { first.pos[1], first.pos[2], first.pos[3] },
             kind == "bow" and (0.5 + 0.5 * power) or 1, kind == "bow" and (0.9 + power * 0.3) or (0.95 + random() * 0.1))
    end
    return first
end

-- text: "throw item ench wear" | "bow item ammo power ench" | "xbow item ammo ench" | "gun item ammo ench" | "rod item" | "rodcancel"
-- dir = the look the player's game saw (used only when the world has none for that player)
function R._act(player, text, dir)
    local t = {}
    for w in text:gmatch("%S+") do t[#t + 1] = w end
    local kind = t[1]
    if kind == "throw" then
        local def = R.throwables[t[2]]
        if def and allowed(player, t[2], def.cooldown * 0.8) then
            local ench = parse_ench(t[3])
            local meta
            if def.durability then
                local parts = { "wear=" .. clamp(floor(tonumber(t[4]) or 0), 0, 100000) }
                for name, level in pairs(ench) do parts[#parts + 1] = name .. "=" .. level end
                meta = table.concat(parts, ",")
            end
            local shot = fire(player, "throw", t[2], def, nil, nil, 1, ench, dir, { meta = meta })
        end
    elseif kind == "bow" or kind == "xbow" or kind == "gun" then
        local wdef = (kind == "bow" and R.bows or kind == "xbow" and R.crossbows or R.guns)[t[2]]
        local ammo_item = t[3]
        local ammo = ammo_item and R.ammo[ammo_item]
        if not (wdef and ammo and listed(wdef.ammo, ammo_item)) then return end
        local ench = parse_ench(kind == "bow" and t[5] or t[4])
        local power = 1
        if kind == "bow" then
            power = clamp(tonumber(t[4]) or 0, 0, 1)
            if power < wdef.min_power then return end
        end
        local cd = kind == "bow" and wdef.draw_time * 0.35 * power or kind == "gun" and wdef.cooldown * 0.8 or 0.2
        if allowed(player, t[2], cd) then
            fire(player, kind == "bow" and "bow" or kind == "xbow" and "crossbow" or "gun", t[2], wdef, ammo_item, ammo, power, ench, dir)
        end
    elseif kind == "rod" then
        local rod = R.rods[t[2]]
        if rod and allowed(player, t[2], 0.35) then do_rod(player, t[2], rod, dir) end
    elseif kind == "rodcancel" then
        local bob = bobbers[player]
        if bob then physics.body.remove(bob); bobbers[player] = nil end
    end
end

local previous_mod_message = on_mod_message
function on_mod_message(name, channel, data, ...)
    if channel == "ranged:act" and authority() and type(data) == "string" and #data < 200 then
        local text, x, y, z = data:match("^(.-) (-?[%d%.e%-]+) (-?[%d%.e%-]+) (-?[%d%.e%-]+)$")
        if text then R._act(name, text, { tonumber(x) or 0, tonumber(y) or 0, tonumber(z) or 0 }) end
    end
    if previous_mod_message then return previous_mod_message(name, channel, data, ...) end
end

-- ===========================================================================
-- Fishing
-- ===========================================================================
-- ranged.register_rod(item, {
--     bobber = { entity = { model, texture, hitbox }, size = 0.25 },    -- looks of the float (or the same fields as a projectile)
--     cast_speed = 14,  max_line = 30,  wait = { 5, 25 } (seconds until a bite), bite_time = { 0.8, 1.6 },
--     lure = 0 (seconds knocked off the wait),  luck = 0 (for loot.fish) - either may be function(player) -> number,
--     on_wait = function(player, bobber, seconds_left) every step while the float waits for a bite,
--     loot = function(player, bobber) -> { { item, count }, ... }   (default: loot.fish)
--     line = "core_blocks:spark" (the particle along the line), splash = particle for bites, sound_* = sound event ids
--     on_catch = function(player, stacks) end, on_cast = function(player, bobber) end,
--     cast_item = "mymod:rod_cast" (an item whose picture the rod shows while its line is out) })
-- Using the rod casts. Using it again reels in: a catch if something bit, a mob or item that the hook caught is pulled in,
-- or just the line. Put the rod away (change slot) and the line comes in.
function R.register_rod(item, def)
    def = copy(def)
    def.cast_speed = def.cast_speed or 14
    def.max_line = def.max_line or 30
    def.wait = def.wait or { 5, 25 }
    def.bite_time = def.bite_time or { 0.8, 1.6 }
    def.lure = def.lure or 0
    def.luck = def.luck or 0
    R.rods[item] = def
    local bdef = copy(def.bobber or {})
    bdef.size = bdef.size or 0.22
    bdef.stick = false
    local kind = item .. "_bobber"
    local visual
    if type(bdef.entity) == "table" and entities and entities.register then
        visual = kind .. "_visual"
        local e = copy(bdef.entity)
        e.hitbox = e.hitbox or { 0.2, 0.2 }
        e.health, e.gravity, e.collides, e.solid, e.knockback, e.despawn = 100, false, false, false, false, true
        e.on_punch = function() return true end
        e.on_save = function() return nil end
        entities.register(visual, e)
        visual_names[visual] = true
    end
    def._kind = kind
    physics.body.register(kind, {
        size = bdef.size, gravity = 18, drag = 0.4, friction = 7, bounce = 0, buoyancy = 1.6, fluid_drag = 7,
        entity_type = visual, lifetime = 600,
        on_step = function(b, dt) R._bobber_step(b, dt, def) end,
        on_remove = function(b)
            if b.entity and entities and entities.get then
                local en = entities.get(b.entity)
                if en then en:remove() end
            end
        end,
    })
    if engine.register_item_use then
        engine.register_item_use(item, function(pointed)
            if pointed and pointed.repeat_click then return true end
            send_act("rod " .. item)
            return true
        end)
    end
    R._rod_items[item] = true
end
R._rod_items = {}

local function roll(a, b) return a + random() * (b - a) end

function R._bobber_step(b, dt, def)
    local d = b.data
    local owner = d.owner
    local info = owner and engine.get_player_info and engine.get_player_info(owner)
    if not info then physics.body.remove(b); bobbers[owner or ""] = nil; return end
    local ex, ey, ez = info.x, info.y + S.eye_height, info.z
    local bx, by, bz = b.pos[1], b.pos[2], b.pos[3]
    local dist = sqrt((ex - bx) ^ 2 + (ey - by) ^ 2 + (ez - bz) ^ 2)
    if dist > def.max_line then
        play(def.sound_snap, { bx, by, bz })
        physics.body.remove(b); bobbers[owner] = nil
        tell(owner, "rod in")
        return
    end
    -- the line
    d.line_t = (d.line_t or 0) - dt
    if d.line_t <= 0 and def.line then
        d.line_t = 0.12
        local n = max(2, floor(dist / 1.2))
        for i = 1, n do
            local t = i / (n + 1)
            -- sag: the line hangs a little in the middle
            puff(def.line, { ex + (bx - ex) * t, ey - 0.4 + (by - ey + 0.4) * t - math.sin(t * math.pi) * 0.25 * min(1, dist / 8), ez + (bz - ez) * t }, 1)
        end
    end
    -- hooked something: ride with it
    if d.hooked then
        local target = entities.get(d.hooked)
        if target then
            local tx, ty, tz = target:get_pos()
            b:set_pos(tx, ty + 0.6, tz); b:set_velocity(0, 0, 0)
        else d.hooked = nil end
        return
    end
    if b.submerged > 0.05 then
        d.dry = 0
        -- waiting for a bite (the float bobs at the surface, so a moment out of the water does not count)
        if not d.wait_left and not d.bite_left then
            local lure = type(def.lure) == "function" and (def.lure(owner) or 0) or def.lure
            d.wait_left = max(1.5, roll(def.wait[1], def.wait[2]) - lure)
        end
        if d.wait_left then
            d.wait_left = d.wait_left - dt
            if def.on_wait and d.wait_left > 0 then def.on_wait(owner, b, d.wait_left) end
            if d.wait_left <= 0 then
                d.wait_left = nil
                d.bite_left = roll(def.bite_time[1], def.bite_time[2])
                b:add_velocity(0, -3.5, 0)
                puff(def.splash, { bx, by + 0.1, bz }, 6)
                play(def.sound_bite, { bx, by, bz }, 0.8, 0.9 + random() * 0.2)
                tell(owner, "bite")
            end
        elseif d.bite_left then
            d.bite_left = d.bite_left - dt
            if random() < 0.15 then b:add_velocity((random() - 0.5) * 0.6, -0.8, (random() - 0.5) * 0.6) end
            if d.bite_left <= 0 then d.bite_left = nil end        -- it got away; the wait starts over
        end
    else
        d.dry = (d.dry or 0) + dt
        if d.dry > 0.6 then d.wait_left, d.bite_left = nil, nil end
        -- a mob under the hook gets caught (while it flies or lies there)
        for _, other in ipairs(entities.in_radius(bx, by, bz, 0.7)) do
            -- (def.hook_items: the hook picks up dropped items too, and reeling in draws them to you)
            if (other.name ~= "__item" and other.damage or other.name == "__item" and def.hook_items)
               and not visual_names[other.name] and other.id ~= d.owner_id then
                d.hooked = other.id
                break
            end
        end
    end
end

do_rod = function(player, item, def, dir)
    local bob = bobbers[player]
    if bob and physics.body.get(bob.id) == bob then
        -- reel in
        local d = bob.data
        local bx, by, bz = bob.pos[1], bob.pos[2], bob.pos[3]
        local info = engine.get_player_info(player)
        if d.bite_left and info then
            local stacks
            if def.loot then stacks = def.loot(player, bob)
            elseif loot and loot.fish then
                stacks = loot.fish({ luck = type(def.luck) == "function" and def.luck(player) or def.luck })
            end
            for _, s in ipairs(stacks or {}) do
                local id = entities.drop_item(s.item, s.count or 1, bx, by + 0.3, bz)
                local e = id and entities.get(id)
                if e then
                    local vx, vy, vz = info.x - bx, (info.y + 1.0) - by, info.z - bz
                    local l = sqrt(vx * vx + vz * vz)
                    e:set_velocity(vx / max(l, 0.1) * min(7, l * 1.4 + 2), 6 + vy * 0.4, vz / max(l, 0.1) * min(7, l * 1.4 + 2))
                end
            end
            puff(def.splash, { bx, by + 0.1, bz }, 10)
            play(def.sound_catch, { bx, by, bz })
            if def.on_catch then pcall(def.on_catch, player, stacks) end
        elseif d.hooked and info then
            local target = entities.get(d.hooked)
            if target then
                local tx, ty, tz = target:get_pos()
                local vx, vy, vz = info.x - tx, info.y - ty, info.z - tz
                local l = max(0.5, sqrt(vx * vx + vy * vy + vz * vz))
                target:set_velocity(vx / l * 9, 5 + vy / l * 3, vz / l * 9)
            end
        end
        play(def.sound_reel, { bx, by, bz })
        physics.body.remove(bob); bobbers[player] = nil
        tell(player, "rod in")
        return
    end
    -- cast
    local p = pose(player, dir)
    if not p then return end
    local b = physics.body.spawn(def._kind, {
        pos = { p.x + p.dx * 0.6, p.y - 0.2, p.z + p.dz * 0.6 },
        velocity = { p.dx * def.cast_speed, p.dy * def.cast_speed + 2, p.dz * def.cast_speed },
        dimension = p.dim, saved = false,
        data = { owner = player },
    })
    if b then
        bobbers[player] = b
        play(def.sound_cast, { p.x, p.y, p.z }, 1, 0.9 + random() * 0.2)
        if def.on_cast then pcall(def.on_cast, player, b) end
        tell(player, "rod out")
    end
end

function R.get_bobber(player) return bobbers[player] end

-- ===========================================================================
-- The player's game: messages from the world, the bow's draw bar, the rod put away
-- ===========================================================================
local rod_out = nil           -- the rod item whose line is out (this player's game)

handle_msg = function(text)
    local kind, rest = text:match("^(%a+) ?(.*)$")
    if kind == "give" then
        local item, count, meta = rest:match("^(%S+) (%d+) ?(%S*)$")
        if item and not creative() and engine.give_item then
            -- (a stack's data travels in its name: "trident|wear=12,flame=1", see the tools API)
            engine.give_item((meta and meta ~= "") and (item .. "|" .. meta) or item, tonumber(count))
        end
    elseif kind == "rod" then
        if rest:sub(1, 3) == "out" then
            local active = hotbar and hotbar.get_active_slot and select(1, hotbar.get_slot(hotbar.get_active_slot()))
            rod_out = active
            local rod = R.rods[active or ""]
            if rod and rod.cast_item and engine.set_item_picture then engine.set_item_picture(active, rod.cast_item) end
        else
            if rod_out and engine.set_item_picture then engine.set_item_picture(rod_out) end
            rod_out = nil
        end
    elseif kind == "bite" then
        if hud and hud.show_here then
            hud.show_here("ranged:bite", { type = "actionbar", text = "Something bit!", duration = 1.2, position = "bottom" })
        end
    end
end

local previous_server_message = on_server_message
function on_server_message(channel, data, ...)
    if channel == "ranged:msg" and type(data) == "string" then handle_msg(data) end
    if previous_server_message then return previous_server_message(channel, data, ...) end
end

-- ---- stuck arrows are picked up where the world is decided ----------------------------------------
local pick_t = 0
local function pickups(dt)
    pick_t = pick_t - dt
    if pick_t > 0 then return end
    pick_t = 0.25
    local players = entities.get_players()
    if #players == 0 then return end
    for _, b in ipairs(physics.body.list(function(x) return x.data and x.data.stuck end)) do
        local def = R.projectiles[b.type_name]
        if def and def.pickup and not b.data.no_pickup and clock - (b.data.stuck_at or 0) >= S.pickup_delay then
            for _, p in ipairs(players) do
                if (p.x - b.pos[1]) ^ 2 + (p.y + 0.9 - b.pos[2]) ^ 2 + (p.z - b.pos[3]) ^ 2 <= S.pickup_radius ^ 2 then
                    tell(p.name, "give " .. def.pickup .. " 1" .. ((b.data.pickup_meta and b.data.pickup_meta ~= "") and (" " .. b.data.pickup_meta) or ""))
                    play(def.pickup_sound, { b.pos[1], b.pos[2], b.pos[3] }, 0.6, 1.2)
                    physics.body.remove(b)
                    if def.on_remove then pcall(def.on_remove, b, "picked-up") end
                    break
                end
            end
        end
    end
end

-- draw bar (a hud piece in this player's game only)
if hud and hud.register_type then
    hud.register_type("ranged_draw", {
        size = function(p, ctx) return 90, 7 end,
        draw = function(p, x, y, w, h, ctx)
            ui.draw_rounded_rect(x, y, w, h, 3, 0, 0, 0, 0.55 * ctx.alpha)
            local f = clamp(tonumber(p.progress) or 0, 0, 1)
            if f > 0 then
                local r, g, bl = 0.9, 0.85, 0.3
                if f >= 0.97 then r, g, bl = 0.5, 1, 0.45 end
                ui.draw_rounded_rect(x + 1, y + 1, max(3, (w - 2) * f), h - 2, 2, r, g, bl, ctx.alpha)
            end
        end,
    })
end

local drawing = false
local status_shown, status_t = false, 0

-- A line of text for the weapon in hand: ammunition, the magazine, reloading, a loaded crossbow
local function status_text(slot, item)
    local def = R.guns[item] or R.crossbows[item] or R.bows[item]
    if not def then return nil end
    if R.guns[item] then
        if reloading then return "Reloading..." end
        if def.magazine then
            return string.format("%d / %d   (%d spare)", mag_of(slot, item), def.magazine, R.count_ammo(def.ammo))
        end
        return "Ammo: " .. R.count_ammo(def.ammo)
    elseif R.crossbows[item] then
        local loaded = state_get(slot, item, "loaded")
        if loaded and loaded ~= "" then return "Loaded" end
        return "Ammo: " .. R.count_ammo(def.ammo)
    end
    return "Ammo: " .. R.count_ammo(def.ammo)
end

local previous_update = on_update
function on_update(dt, ...)
    clock = clock + dt
    if authority() then pickups(dt) end
    -- the player's game: a bar while a bow is drawn, the line in when the rod is put away
    if hotbar and hotbar.get_active_slot then
        local slot = hotbar.get_active_slot()
        local active = hotbar.get_slot(slot)
        local hold = engine.get_item_hold and engine.get_item_hold() or 0
        local drawn = R.bows[active] or R.crossbows[active]
        -- a reload finishes (or is dropped when the gun is put away)
        if reloading then
            local cur = hotbar.get_slot(reloading.slot)
            if cur ~= reloading.item or slot ~= reloading.slot then reloading = nil
            elseif clock >= reloading.done then finish_reload() end
        end
        if not (hud and hud.show_here) then
            drawn = nil; hold = 0; status_t = 1e9
        end
        if drawn and hold > 0.05 and not (R.crossbows[active] and (state_get(slot, active, "loaded") or "") ~= "") then
            local f = R.draw_fraction(active)
            if f >= (drawn.min_power or 0.05) then
                if not drawing then
                    hud.show_here("ranged:draw", { type = "ranged_draw", progress = f, position = "center", order = 5 })
                    drawing = true
                else
                    hud.update_here("ranged:draw", { progress = f })     -- (show_here again would restart the fade-in)
                end
            end
        elseif drawing then
            hud.hide_here("ranged:draw"); drawing = false
        end
        -- the ammunition line
        status_t = status_t - dt
        if status_t <= 0 then
            status_t = 0.2
            local text = (R.status_text ~= false) and status_text(slot, active) or nil
            if text then
                if status_shown then hud.update_here("ranged:status", { text = text })
                else hud.show_here("ranged:status", { type = "text", text = text, position = "bottom_right", order = 6 }); status_shown = true end
            elseif status_shown then hud.hide_here("ranged:status"); status_shown = false end
        end
        if rod_out and active ~= rod_out then
            if engine.set_item_picture then engine.set_item_picture(rod_out) end
            rod_out = nil
            if authority() then R._act(engine.get_player_name(), "rodcancel", nil)
            elseif engine.send_to_server then engine.send_to_server("ranged:act", "rodcancel 0 0 0") end
        end
    end
    if previous_update then return previous_update(dt, ...) end
end
