-- SPDX-License-Identifier: LGPL-2.1-or-later
-- Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
-- explosions.lua: explosions that can be attached to any block or item. Part of the base mod.
--
-- An EXPLOSION is a blast with a power (its radius in blocks), that can break blocks, set fires,
-- hurt and push mobs and players, and set off other explosive blocks. An explosion COMPONENT is
-- what you attach to a block or an item: which TRIGGERS set it off, and what the blast is like.
--
--   explosions.register_block("mymod:tnt", {
--       block = { texture = "tnt_side.png", hardness = 0, description = "TNT" },  -- (or attach to a block you made yourself)
--       explosion = { power = 4, breaks_blocks = true, fire = false },
--       fuse = 4,                                       -- seconds between the trigger and the blast (0: at once)
--       triggers = {
--           interact = { requires_item = "flint_and_steel" },   -- right-click
--           projectile_hit = true,                              -- hit by an arrow, a thrown stick of dynamite...
--           ["break"] = false,                                  -- (explodes when a player breaks it)
--       },
--   })
--
--   explosions.register_item("mymod:dynamite", {
--       item = { texture = "dynamite.png", description = "Dynamite" },
--       explosion = { power = 3, fire = true },
--       triggers = { use = { mode = "throw", speed = 16, fuse = 3, impact = "bounce", consume = true } },
--   })
--
-- Triggers (a list { "interact", "break" } or a table of settings per trigger; true = defaults):
--   interact        a player right-clicks the block (optionally holding requires_item, which can be
--                   consumed). Hold Sneak to place a block against it instead, unless it needs an item.
--   break           a player breaks the block (after it's gone: the blast is where it was)
--   projectile_hit  a projectile hits the block (explosions.launch, or any mod's, see projectile_hit)
--   use             an ITEM is used (right-click). mode = "throw" (a projectile that explodes when it
--                   hits something or its fuse runs out), "point" (a blast where you look, within range),
--                   "place" (a primed block at the face you click) or "self" (a blast at your feet).
--   chain           (blocks; true by default) the block is set off by another blast that reaches it
--
-- The explosion (all optional):
--   power           the radius, in blocks (default 4; at most settings.max_power)
--   breaks_blocks   true: blocks inside the blast go, unless their blast resistance stops it (default true)
--   drops           the chance (0-1) a broken block drops its item (default 1 / power)
--   fire            true / a chance 0-1: fire where blocks went, on solid ground (default false)
--   damage          a factor for the harm to mobs and players (default 1; 0 = none)
--   knockback       a factor for the push (default 1; 0 = none)
--   sound, effects  false: no boom, no flash
--   source          who to blame: a player's name, shown when someone dies of it
--
-- Settings of a trigger or a component: fuse, explosion (overrides the component's), requires_item,
-- consume_item, can_trigger = function(ctx) -> false to refuse.
--
-- Functions:
--   explosions.explode(x, y, z, opts) -> { blocks = n, mobs = n, players = n } (opts = an explosion)
--   explosions.prime(x, y, z, opts)   a primed (fused) explosive: opts.fuse seconds, then opts (an explosion)
--   explosions.launch(x, y, z, vx, vy, vz, spec)  a projectile: spec = { explosion = {...}, fuse, impact
--                     = "explode" | "bounce" | "stick", gravity, owner, texture, scale }
--   explosions.register_block(name, def), register_item(name, def)  make (def.block / def.item) and attach
--   explosions.attach(name, component), detach(name), get(name)   for blocks and items you made elsewhere
--   explosions.register_json(path)    the same, from a JSON file in your mod (see docs)
--   explosions.projectile_hit(x, y, z, info)   a mod's own projectile hit the block at x, y, z
--   explosions.set_resistance(block, n)  how hard a block is to blast (default: from its hardness)
--   explosions.on_explode(fn(ctx))    before a blast: return false to cancel; ctx can be changed
--   explosions.on_blast_block(fn(x, y, z, block, ctx))   for each block about to go: return false to keep it
--   explosions.settings               max_power, damage_players, damage_mobs, fire_block, chain, effects...
--
-- Where it runs: blasts happen where the world is decided (singleplayer, a host, the server). A
-- player's game that joined a server sends only what they did (which block, which item, which way
-- they look) as data; the server checks it (reach, rate) and decides. No Lua is ever sent.

explosions = explosions or {}
local X = explosions

X.settings = X.settings or {
    max_power         = 32,      -- bigger blasts are made this size
    max_blocks        = 12000,   -- most blocks one blast may break
    damage_players    = true,
    damage_mobs       = true,
    break_blocks      = true,    -- false: no blast breaks anything (a game rule)
    harm              = 1,       -- a factor for how hard every blast hits players and mobs (a game's balance)
    fire_block        = "fire",  -- the block fire puts down (skipped if the game has none)
    chain             = true,    -- explosive blocks reached by a blast are set off
    chain_fuse        = { 0.4, 1.4 },   -- the fuse of a block set off that way, in seconds, at most
    effects           = true,    -- sound and light (players' games)
    reach             = 7,       -- how far from a block a player may set it off (the server checks)
    act_rate          = 5,       -- a player's acts a second (the server checks)
    projectile_speed  = 20,
    gravity           = 18,      -- for projectiles, blocks/s/s
    projectile_life   = 20,      -- seconds, then it's gone
}
local S = X.settings

local floor, sqrt, random, cos, sin, pi = math.floor, math.sqrt, math.random, math.cos, math.sin, math.pi
local huge = math.huge

local components = {}     -- block or item name -> component
local resistance = { bedrock = huge, water = 100, lava = 100, obsidian = 1200 }
local listeners, block_listeners = {}, {}
local json = (function() local ok, m = pcall(require, "json"); return ok and m or nil end)()

local function clamp(v, lo, hi) return math.max(lo, math.min(hi, v)) end
local function is_air(name) return name == nil or name == "" or name == "air" end
local function copy(t) local o = {} for k, v in pairs(t or {}) do o[k] = v end return o end
local function merge(a, b) local o = copy(a); for k, v in pairs(b or {}) do o[k] = v end return o end
local function authority() return engine.is_authority == nil or engine.is_authority() end
local function pack(x, y, z) return (x + 33554432) * 4503599627370496 + (y + 2048) * 67108864 + (z + 33554432) end

-- ===========================================================================
-- Blast resistance of blocks
-- ===========================================================================
function X.set_resistance(block, n) resistance[block] = tonumber(n) end

local resistance_cache = {}
local function block_resistance(name)
    if is_air(name) then return 0 end
    local r = resistance[name]
    if r ~= nil then return r end
    r = resistance_cache[name]
    if r == nil then
        local def = engine.get_block_def and engine.get_block_def(name)
        local h = def and tonumber(def.hardness) or 1
        if h < 0 then r = huge else r = clamp(h * 1.5, 0.1, 100) end   -- (stone 1.5 -> 2.25: like a soft rock; obsidian is set above)
        resistance_cache[name] = r
    end
    return r
end

-- ===========================================================================
-- Components: what's attached to which block or item
-- ===========================================================================
local TRIGGERS = { interact = true, ["break"] = true, projectile_hit = true, use = true }

local function normalise_triggers(t)
    local out = {}
    if type(t) ~= "table" then return out end
    for k, v in pairs(t) do
        if type(k) == "number" then                          -- { "interact", "break" }
            if TRIGGERS[v] then out[v] = {} end
        elseif TRIGGERS[k] and v then
            out[k] = (type(v) == "table") and copy(v) or {}
        end
    end
    return out
end

-- name: a block or an item; comp: { explosion, fuse, triggers, chain, primed_texture, ... }
function X.attach(name, comp)
    assert(type(name) == "string" and type(comp) == "table", "explosions.attach(name, component)")
    local c = copy(comp)
    c.name = name
    c.explosion = copy(c.explosion)
    c.fuse = tonumber(c.fuse) or 0
    c.triggers = normalise_triggers(c.triggers)
    if c.chain == nil then c.chain = true end
    components[name] = c
    -- a component whose block triggers anything needs a primed entity to show the fuse burning
    X._ensure_primed(c)
    -- an item that is used: its right-click
    if c.triggers.use and engine.register_item_use and not c._use_registered then
        c._use_registered = true
        engine.register_item_use(name, function(pointed) return X._client_use(name, pointed) end)
    end
    return c
end
function X.detach(name) components[name] = nil end
function X.get(name) return components[name] end

function X.register_block(name, def)
    assert(type(def) == "table", "explosions.register_block(name, def)")
    if def.block then
        -- block = { texture = "tnt.png" | { top =, bottom =, sides = }, description, hardness, ...any block property }
        local b = def.block
        local tex = b.texture or (name:gsub("^.-:", "") .. ".png")
        local props = copy(b)
        props.texture = nil
        props.description = props.description or name
        if props.hardness == nil then props.hardness = 0 end
        engine.register_block(name, 1, 1, 1, tex, nil, props)
    end
    local comp = copy(def); comp.block = nil
    return X.attach(name, comp)
end

function X.register_item(name, def)
    assert(type(def) == "table", "explosions.register_item(name, def)")
    if def.item then
        -- item = { texture = "dynamite.png", description, ...any block property }
        local i = def.item
        local tex = i.texture or (name:gsub("^.-:", "") .. ".png")
        local props = copy(i)
        props.texture = nil
        props.inventory_image = props.inventory_image or tex
        props.description = props.description or name
        engine.register_block(name, 1, 1, 1, tex, nil, props)
    end
    local comp = copy(def); comp.item = nil
    return X.attach(name, comp)
end

-- ===========================================================================
-- The blast
-- ===========================================================================
local function directions(n)           -- n points spread evenly over a sphere (Fibonacci)
    local out = {}
    local golden = pi * (3 - sqrt(5))
    for i = 0, n - 1 do
        local y = 1 - (i / (n - 1)) * 2
        local r = sqrt(1 - y * y)
        local t = golden * i
        out[#out + 1] = { cos(t) * r, y, sin(t) * r }
    end
    return out
end
local dir_cache = {}
local function ray_dirs(power)
    local n = clamp(floor(power * power * 24), 96, 6000)
    local d = dir_cache[n]
    if not d then d = directions(n); dir_cache[n] = d end
    return d
end

-- which blocks a blast at (cx, cy, cz) breaks: a list of { x, y, z, name }
local function blast_shape(cx, cy, cz, power)
    local found, list = {}, {}
    local step = 0.3
    for _, d in ipairs(ray_dirs(power)) do
        local intensity = power * (0.7 + random() * 0.6)
        local x, y, z = cx, cy, cz
        local steps = 0
        while intensity > 0 and steps < 200 do
            steps = steps + 1
            local bx, by, bz = floor(x), floor(y), floor(z)
            local name = engine.get_block_name(bx, by, bz)
            if not is_air(name) then
                local r = block_resistance(name)
                intensity = intensity - (r + 0.3) * step
                if intensity > 0 and r ~= huge then
                    local key = pack(bx, by, bz)
                    if not found[key] then found[key] = true; list[#list + 1] = { x = bx, y = by, z = bz, name = name } end
                end
            end
            intensity = intensity - 0.225
            x, y, z = x + d[1] * step, y + d[2] * step, z + d[3] * step
        end
    end
    return list
end

local function players_here()
    return (entities and entities.get_players and entities.get_players()) or {}
end

-- the share of a body a blast can "see" (0-1): a few points from feet to head
local function exposure(cx, cy, cz, px, py, pz, height)
    if not (entities and entities.line_of_sight) then return 1 end
    local seen = 0
    local pts = { 0.1, height * 0.5, height - 0.1 }
    for _, o in ipairs(pts) do
        if entities.line_of_sight(cx, cy, cz, px, py + o, pz) then seen = seen + 1 end
    end
    return seen / #pts
end

local function push_player(name, vx, vy, vz)
    local me = engine.get_player_name and engine.get_player_name()
    if me == name and engine.add_player_velocity and not (engine.is_server and engine.is_server()) then
        engine.add_player_velocity(vx, vy, vz)
    elseif engine.push_player then
        engine.push_player(name, vx, vy, vz)
    end
end

-- Sound and a flash, in the games of players near enough (and here, if this is a game with a screen)
local fx_lights = {}
local function play_fx(kind, x, y, z, power)
    if not S.effects then return end
    if kind == "f" then
        if sound and sound.play then pcall(sound.play, "fuse", { pos = { x, y, z }, gain = 0.8, max_distance = 24 }) end
        return
    end
    if sound and sound.play then
        pcall(sound.play, "explosion", { pos = { x, y, z }, gain = clamp(0.6 + power * 0.1, 0.6, 2.0),
                                          pitch = clamp(1.3 - power * 0.04, 0.6, 1.2) + (random() - 0.5) * 0.1,
                                          max_distance = 24 + power * 12 })
    end
    if sky and sky.add_light then
        local ok, id = pcall(sky.add_light, x, y, z, 1.0, 0.75, 0.4, math.min(24, 5 + power * 2), 2.5)
        if ok and id then fx_lights[#fx_lights + 1] = { id = id, left = 0.3 } end
    end
end

local function send_fx(kind, x, y, z, power)
    if not (engine.is_server and engine.is_server()) then play_fx(kind, x, y, z, power) end
    if engine.send_to_all then
        local dim = dimensions and dimensions.current and dimensions.current() or ""
        pcall(engine.send_to_all, "explosions:fx", string.format("%s %.2f %.2f %.2f %.2f %s", kind, x, y, z, power, dim))
    end
end

local function blame_text(source)
    return source and ("was blown up by " .. source) or "was blown up"
end

function X.explode(x, y, z, opts)
    opts = opts or {}
    local power = clamp(tonumber(opts.power) or 4, 0.5, S.max_power)
    local ctx = { x = x, y = y, z = z, power = power, breaks_blocks = opts.breaks_blocks ~= false and S.break_blocks,
                  drops = opts.drops, fire = opts.fire, damage = tonumber(opts.damage) or 1,
                  knockback = tonumber(opts.knockback) or 1, sound = opts.sound ~= false, effects = opts.effects ~= false,
                  source = opts.source, cause = opts.cause }
    for _, fn in ipairs(listeners) do
        local ok, res = pcall(fn, ctx)
        if not ok then print("[Explosions] on_explode: " .. tostring(res))
        elseif res == false then return { blocks = 0, mobs = 0, players = 0, cancelled = true } end
    end
    power = clamp(ctx.power, 0.5, S.max_power)
    local result = { blocks = 0, mobs = 0, players = 0 }
    if not authority() then return result end

    -- blocks
    local destroyed = {}
    if ctx.breaks_blocks then
        local shape = blast_shape(x, y, z, power)
        local limit = S.max_blocks
        for _, b in ipairs(shape) do
            if #destroyed >= limit then break end
            local keep = false
            -- the block's own on_blast(pos) (engine.register_block): true = it handled the blast and stays
            if engine.call_block_callback then
                local ok, res = pcall(engine.call_block_callback, "on_blast", b.x, b.y, b.z, b.name)
                if ok and res == true then keep = true end
            end
            if not keep then
                for _, fn in ipairs(block_listeners) do
                    local ok, res = pcall(fn, b.x, b.y, b.z, b.name, ctx)
                    if ok and res == false then keep = true break end
                end
            end
            if not keep then destroyed[#destroyed + 1] = b end
        end
        local drop_chance = ctx.drops
        if drop_chance == nil then drop_chance = 1 / power end
        local set_off = {}
        for _, b in ipairs(destroyed) do
            local comp = components[b.name]
            engine.set_block(b.x, b.y, b.z, "air")
            if comp and comp.chain and S.chain and comp.triggers and next(comp.triggers) then
                set_off[#set_off + 1] = { b = b, comp = comp }
            elseif drop_chance > 0 and random() < drop_chance and entities and entities.drop_item then
                local def = engine.get_block_def and engine.get_block_def(b.name)
                local item = def and def.drops
                if item == nil then item = b.name end
                if item ~= "" then entities.drop_item(item, 1, b.x + 0.5, b.y + 0.5, b.z + 0.5) end
            end
        end
        result.blocks = #destroyed
        -- explosive blocks reached by the blast catch: a short, random fuse
        for _, s in ipairs(set_off) do
            local lo, hi = S.chain_fuse[1], S.chain_fuse[2]
            local fuse = lo + random() * (hi - lo)
            if s.comp.fuse > 0 then fuse = math.min(fuse, s.comp.fuse) end
            X.prime(s.b.x, s.b.y, s.b.z, merge(s.comp.explosion, { fuse = fuse, source = ctx.source, block = s.b.name }))
        end
        -- fire on solid ground
        local fire_chance = ctx.fire
        if fire_chance == true then fire_chance = 1 / 3 end
        local fire_block = S.fire_block
        if fire_chance and fire_chance > 0 and fire_block and engine.get_block_id(fire_block) and engine.get_block_id(fire_block) > 0 then
            for _, b in ipairs(destroyed) do
                if random() < fire_chance and is_air(engine.get_block_name(b.x, b.y, b.z))
                   and not is_air(engine.get_block_name(b.x, b.y - 1, b.z)) then
                    engine.set_block(b.x, b.y, b.z, fire_block)
                end
            end
        end
    end

    -- mobs and players
    local reach = power * 2
    local function hurt(px, py, pz, height, apply, push)
        local dx, dy, dz = px - x, (py + height * 0.5) - y, pz - z
        local dist = sqrt(dx * dx + dy * dy + dz * dz)
        if dist >= reach then return false end
        local impact = (1 - dist / reach) * exposure(x, y, z, px, py, pz, height)
        if impact <= 0 then return false end
        local dmg = floor((impact * impact + impact) / 2 * 7 * power * (S.harm or 1) + 1) * ctx.damage
        local k = impact * 9 * ctx.knockback
        local len = math.max(dist, 0.001)
        apply(dmg, dx / len * k, (dy / len * k) + (ctx.knockback > 0 and 3 * impact or 0), dz / len * k)
        return true
    end
    if S.damage_mobs and entities and entities.in_radius and ctx.damage >= 0 then
        for _, e in ipairs(entities.in_radius(x, y, z, reach)) do
            if e.name and e.name:sub(1, 2) ~= "__" and e.name ~= "explosions:projectile" and not tostring(e.name):find("^explosions:primed") then
                local px, py, pz = e:get_pos()
                local h = (e.hitbox and e.hitbox[2]) or 1.5
                if hurt(px, py, pz, h, function(dmg, vx, vy, vz)
                    if dmg > 0 then e:damage(dmg) end
                    if ctx.knockback > 0 and e.add_velocity and e.is_alive and e:is_alive() then e:add_velocity(vx, vy, vz) end
                end) then result.mobs = result.mobs + 1 end
            end
        end
    end
    if S.damage_players then
        for _, p in ipairs(players_here()) do
            if hurt(p.x, p.y, p.z, 1.8, function(dmg, vx, vy, vz)
                if dmg > 0 and entities and entities.damage_player then
                    entities.damage_player(p.name, dmg, blame_text(ctx.source), nil, { x = x, y = y, z = z })   -- (where from)
                end
                if ctx.knockback > 0 then push_player(p.name, vx, vy, vz) end
            end) then result.players = result.players + 1 end
        end
    end

    if ctx.sound and ctx.effects then send_fx("b", x, y, z, power) end
    return result
end

-- ===========================================================================
-- Primed explosives (a block with its fuse lit) and projectiles: entities
-- ===========================================================================
local PRIMED_DEFAULT = "explosions:primed"
local function primed_kind_for(texture)
    return texture and ("explosions:primed:" .. texture:gsub("[^%w]", "_")) or PRIMED_DEFAULT
end
local registered_kinds = {}

local function register_primed_kind(kind, texture)
    if registered_kinds[kind] or not (entities and entities.register) then return end
    registered_kinds[kind] = true
    entities.register(kind, {
        hitbox = { 0.98, 0.98 }, health = 1000, gravity = true, collides = true, knockback = false,
        despawn = true, model = "explosives_cube.geo.json", texture = texture or "explosives_primed.png",
        on_spawn = function(self, data)
            self.fuse = tonumber(data and data.fuse) or 4
            self.opts = data and data.opts or {}
            self:set_velocity(0, 3, 0)
            if not (data and data.silent) then local fx, fy, fz = self:get_pos(); send_fx("f", fx, fy, fz, 0) end
        end,
        on_punch = function() return true end,
        on_step = function(self, dt)
            self.fuse = self.fuse - dt
            if self.fuse <= 0 then
                local x, y, z = self:get_pos()
                self:remove()
                X.explode(x, y + 0.5, z, self.opts)
            end
        end,
    })
end
X._ensure_primed = function(c)
    local kind = primed_kind_for(c.primed_texture)
    register_primed_kind(kind, c.primed_texture)
end
register_primed_kind(PRIMED_DEFAULT, nil)

-- A primed explosive: a block-sized entity that burns for opts.fuse seconds and explodes.
-- opts: an explosion's settings, plus fuse and block (the explosive it came from, for its picture).
function X.prime(x, y, z, opts)
    opts = copy(opts)
    local fuse = tonumber(opts.fuse) or 4
    if fuse <= 0 then return X.explode(x + 0.5, y + 0.5, z + 0.5, opts) end
    if not (entities and entities.spawn) then return nil end
    local comp = opts.block and components[opts.block]
    local kind = primed_kind_for(comp and comp.primed_texture)
    return entities.spawn(kind, x + 0.5, y, z + 0.5, { fuse = fuse, opts = opts })
end

-- Projectiles: they fly on their own, in straight lines with gravity, and stop at the first block
-- or creature. (The engine's physics aren't used, so a fast one can't tunnel through a wall.)
local function projectile_step(self, dt)
    local spec = self.spec
    self.life = self.life - dt
    self.fuse = self.fuse and (self.fuse - dt) or nil
    local x, y, z = self:get_pos()
    local vx, vy, vz = self.vx, self.vy - (spec.gravity or S.gravity) * dt, self.vz
    self.vy = vy
    local speed = sqrt(vx * vx + vy * vy + vz * vz)
    local dist = speed * dt
    local nx, ny, nz = x + vx * dt, y + vy * dt, z + vz * dt
    -- march from here to the next position in small steps, looking for something solid
    local steps = math.max(1, math.ceil(dist / 0.25))
    local hit, hx, hy, hz
    local px, py, pz = x, y, z
    for i = 1, steps do
        local t = i / steps
        local sx, sy, sz = x + (nx - x) * t, y + (ny - y) * t, z + (nz - z) * t
        local bx, by, bz = floor(sx), floor(sy + 0.15), floor(sz)
        local name = engine.get_block_name(bx, by, bz)
        if not is_air(name) and engine.is_opaque == nil or (not is_air(name) and (engine.is_opaque and engine.is_opaque(bx, by, bz))) then
            hit, hx, hy, hz = name, bx, by, bz
            break
        end
        -- a creature in the way
        if entities and entities.in_radius and i % 2 == 0 then
            for _, e in ipairs(entities.in_radius(sx, sy, sz, 0.7)) do
                if e.id ~= self.id and e.name and e.name:sub(1, 2) ~= "__" and e.name ~= "explosions:projectile"
                   and not tostring(e.name):find("^explosions:primed") then
                    hit, hx, hy, hz = "@mob", floor(sx), floor(sy), floor(sz)
                    break
                end
            end
            if hit then break end
        end
        px, py, pz = sx, sy, sz
    end
    if hit then
        local impact = spec.impact or "explode"
        if hit ~= "@mob" then X.projectile_hit(hx, hy, hz, { projectile = self, owner = spec.owner, x = px, y = py, z = pz }) end
        if impact == "bounce" and hit ~= "@mob" and (self.fuse == nil or self.fuse > 0) then
            -- bounce off whichever face we came through: flip the axis that changed
            local ox, oy, oz = floor(x), floor(y), floor(z)
            if hx ~= ox then self.vx = -vx * 0.4 else self.vx = vx * 0.7 end
            if hy ~= oy then self.vy = -vy * 0.4 else self.vy = vy * 0.7 end
            if hz ~= oz then self.vz = -vz * 0.4 else self.vz = vz * 0.7 end
            self:set_pos(px, py, pz)
            return
        elseif impact == "stick" and hit ~= "@mob" then
            self.vx, self.vy, self.vz = 0, 0, 0
            self:set_pos(px, py, pz)
            self.stuck = true
            return
        end
        self:remove()
        X.explode(px, py, pz, spec.explosion)
        return
    end
    if self.stuck then self.vx, self.vy, self.vz = 0, 0, 0 else self:set_pos(nx, ny, nz) end
    self:set_velocity(0, 0, 0)
    if self.fuse and self.fuse <= 0 then
        self:remove()
        X.explode(nx, ny, nz, spec.explosion)
    elseif self.life <= 0 then
        self:remove()
    end
end

if entities and entities.register then
    entities.register("explosions:projectile", {
        hitbox = { 0.3, 0.3 }, health = 1000, gravity = false, collides = false, knockback = false, solid = false,
        despawn = true, model = "explosives_cube.geo.json", texture = "explosives_primed.png", scale = 0.3,
        on_spawn = function(self, data)
            self.spec = data and data.spec or { explosion = {} }
            self.vx, self.vy, self.vz = data.vx or 0, data.vy or 0, data.vz or 0
            self.life = S.projectile_life
            self.fuse = tonumber(self.spec.fuse)
            self:set_velocity(0, 0, 0)
        end,
        on_punch = function() return true end,
        on_step = projectile_step,
    })
end

function X.launch(x, y, z, vx, vy, vz, spec)
    if not (entities and entities.spawn) or not authority() then return nil end
    spec = copy(spec)
    spec.explosion = copy(spec.explosion)
    return entities.spawn("explosions:projectile", x, y, z, { spec = spec, vx = vx, vy = vy, vz = vz })
end

-- ===========================================================================
-- Triggers
-- ===========================================================================
-- the settings of a trigger, with the component's under them
local function settings_of(comp, kind)
    local t = comp.triggers[kind] or {}
    local c = {
        explosion = merge(comp.explosion, t.explosion),
        fuse = (t.fuse ~= nil) and tonumber(t.fuse) or comp.fuse,
    }
    return c, t
end

local function held_matches(req, held)
    if req == nil then return true end
    if type(req) == "string" then return held == req end
    for _, name in ipairs(req) do if held == name then return true end end
    return false
end

-- Set off the explosive `name` at the block x, y, z. kind: "interact" | "break" | "projectile_hit".
-- Runs where the world is decided. `ctx` = { player = name, item = what they hold, x, y, z, projectile }.
local function ignite(name, kind, x, y, z, ctx)
    local comp = components[name]
    if not comp or not comp.triggers[kind] then return false end
    local cfg, t = settings_of(comp, kind)
    ctx = ctx or {}
    ctx.kind, ctx.block, ctx.x, ctx.y, ctx.z = kind, name, x, y, z
    if t.can_trigger and t.can_trigger(ctx) == false then return false end
    if comp.can_trigger and comp.can_trigger(ctx) == false then return false end
    local opts = copy(cfg.explosion)
    opts.source = opts.source or ctx.player or (ctx.owner)
    opts.block = name
    opts.fuse = cfg.fuse
    -- the block itself goes (broken: it's gone already)
    if kind ~= "break" and not is_air(engine.get_block_name(x, y, z)) then engine.set_block(x, y, z, "air") end
    if (cfg.fuse or 0) > 0 then X.prime(x, y, z, opts) else X.explode(x + 0.5, y + 0.5, z + 0.5, opts) end
    return true
end

function X.projectile_hit(x, y, z, info)
    if not authority() then return false end
    local name = engine.get_block_name(x, y, z)
    local comp = components[name]
    if comp and comp.triggers.projectile_hit then
        local t = comp.triggers.projectile_hit
        local speed = info and info.projectile and sqrt(info.projectile.vx ^ 2 + info.projectile.vy ^ 2 + info.projectile.vz ^ 2) or math.huge
        if speed >= (tonumber(t.min_speed) or 0) then
            return ignite(name, "projectile_hit", x, y, z, { owner = info and info.owner, player = info and info.owner })
        end
    end
    return false
end

-- the server's view of a player: where they are (for reach), by name
local function player_pos(name)
    for _, p in ipairs(players_here()) do if p.name == name then return p.x, p.y, p.z end end
end
local function in_reach(name, x, y, z)
    local px, py, pz = player_pos(name)
    if not px then return false end
    local dx, dy, dz = px - (x + 0.5), (py + 1) - (y + 0.5), pz - (z + 0.5)
    return dx * dx + dy * dy + dz * dz <= S.reach * S.reach
end

-- A player's act, decided where the world is: kind "interact" (a block) or "use" (an item)
local function do_act(player, kind, item, x, y, z, dx, dy, dz, slot)
    if kind == "interact" then
        local name = engine.get_block_name(x, y, z)
        local comp = components[name]
        if not comp or not comp.triggers.interact then return false end
        local t = comp.triggers.interact
        if not held_matches(t.requires_item, item) then return false end
        local ok = ignite(name, "interact", x, y, z, { player = player, item = item })
        return ok
    elseif kind == "use" then
        local comp = components[item]
        if not comp or not comp.triggers.use then return false end
        local cfg, t = settings_of(comp, "use")
        local ctx = { player = player, item = item, kind = "use", x = x, y = y, z = z }
        if t.can_trigger and t.can_trigger(ctx) == false then return false end
        local opts = copy(cfg.explosion); opts.source = opts.source or player
        local px, py, pz = player_pos(player)
        local ex, ey, ez = px or x, (py or y) + 1.6, pz or z
        local mode = t.mode or "throw"
        if mode == "throw" then
            local speed = tonumber(t.speed) or S.projectile_speed
            local len = sqrt(dx * dx + dy * dy + dz * dz); if len < 0.01 then return false end
            X.launch(ex + dx / len * 0.6, ey - 0.2 + dy / len * 0.6, ez + dz / len * 0.6, dx / len * speed, dy / len * speed + 2, dz / len * speed,
                     { explosion = opts, fuse = cfg.fuse, impact = t.impact or "explode", gravity = t.gravity, owner = player })
        elseif mode == "point" then
            local len = sqrt(dx * dx + dy * dy + dz * dz); if len < 0.01 then return false end
            local range = tonumber(t.range) or 40
            local rx, ry, rz = ex, ey, ez
            for s = 0.5, range, 0.5 do
                local bx, by, bz = floor(ex + dx / len * s), floor(ey + dy / len * s), floor(ez + dz / len * s)
                if not is_air(engine.get_block_name(bx, by, bz)) then break end
                rx, ry, rz = ex + dx / len * s, ey + dy / len * s, ez + dz / len * s
            end
            if (cfg.fuse or 0) > 0 then opts.fuse = cfg.fuse; X.prime(floor(rx), floor(ry), floor(rz), opts)
            else X.explode(rx, ry, rz, opts) end
        elseif mode == "place" then
            opts.fuse = cfg.fuse > 0 and cfg.fuse or 4
            X.prime(x, y, z, opts)
        elseif mode == "self" then
            if (cfg.fuse or 0) > 0 then opts.fuse = cfg.fuse; X.prime(floor(ex), floor(ey - 1.6), floor(ez), opts)
            else X.explode(ex, ey - 1, ez, opts) end
        else
            return false
        end
        return true
    end
    return false
end

-- per-player rate limit and cooldowns (where the world is decided)
local clock = 0                     -- seconds, counted in on_update (a sandbox has no os.clock)
local acts, cooldown = {}, {}
local function allowed(player, item)
    local now = clock
    local a = acts[player] or { tokens = S.act_rate * 2, at = now }
    a.tokens = math.min(S.act_rate * 2, a.tokens + (now - a.at) * S.act_rate); a.at = now
    acts[player] = a
    if a.tokens < 1 then return false end
    a.tokens = a.tokens - 1
    local comp = item and components[item]
    local cd = comp and comp.triggers.use and tonumber(comp.triggers.use.cooldown)
    if cd then
        local key = player .. "|" .. item
        if cooldown[key] and now - cooldown[key] < cd then return false end
        cooldown[key] = now
    end
    return true
end

-- ---- the player's game: right-click on a block, using an item --------------------------
local function consume_held(slot, item, count)
    if engine.is_creative and engine.is_creative() then return end
    if hotbar and hotbar.set_slot and slot then
        if (count or 1) > 1 then hotbar.set_slot(slot, item, count - 1) else hotbar.set_slot(slot, "", 0) end
    end
end

local function look()
    local yaw, pitch = 0, 0
    if engine.get_player_look then yaw, pitch = engine.get_player_look() end
    yaw, pitch = math.rad(yaw or 0), math.rad(pitch or 0)
    return cos(yaw) * cos(pitch), sin(pitch), sin(yaw) * cos(pitch)
end

function X._client_use(item, pointed)
    local comp = components[item]
    if not comp or not comp.triggers.use then return false end
    local t = comp.triggers.use
    local at = pointed and (pointed.above or pointed.under)
    local dx, dy, dz = look()
    local x, y, z = at and at.x or 0, at and at.y or 0, at and at.z or 0
    if (t.mode or "throw") == "place" and not at then return false end
    if authority() then
        local me = engine.get_player_name and engine.get_player_name() or ""
        if not allowed(me, item) then return true end
        if do_act(me, "use", item, x, y, z, dx, dy, dz, pointed and pointed.slot) and t.consume ~= false and (t.mode or "throw") ~= "self" or false then
            consume_held(pointed and pointed.slot, item, pointed and pointed.count)
        end
        return true
    end
    if engine.send_to_server then
        engine.send_to_server("explosions:act", string.format("use %s %d %d %d %.3f %.3f %.3f", item, x, y, z, dx, dy, dz))
        if t.consume ~= false then consume_held(pointed and pointed.slot, item, pointed and pointed.count) end
    end
    return true
end

local previous_right_click = on_right_click_block
function on_right_click_block(x, y, z, block, held, sneaking, is_repeat, ...)
    local comp = components[block]
    local t = comp and comp.triggers.interact
    if t and not is_repeat and held_matches(t.requires_item, held) and not (sneaking and t.requires_item == nil and t.sneak_places ~= false) then
        local used = false
        if authority() then
            local me = engine.get_player_name and engine.get_player_name() or ""
            if allowed(me, nil) then used = do_act(me, "interact", held, x, y, z) end
        elseif engine.send_to_server then
            engine.send_to_server("explosions:act", string.format("interact %s %d %d %d", held or "", x, y, z))
            used = true
        end
        if used then
            -- a lighter or tool may be used up
            local need = t.requires_item
            if need ~= nil and t.consume_item and hotbar and hotbar.get_active_slot then
                local slot = hotbar.get_active_slot()
                local name, count = hotbar.get_slot(slot)
                consume_held(slot, name, count)
            end
            return true
        end
    end
    if previous_right_click then return previous_right_click(x, y, z, block, held, sneaking, is_repeat, ...) end
end

local previous_broken = on_block_broken
function on_block_broken(x, y, z, block, meta, player, ...)
    local comp = components[block]
    if comp and comp.triggers["break"] and authority() then
        ignite(block, "break", x, y, z, { player = player })
    end
    if previous_broken then return previous_broken(x, y, z, block, meta, player, ...) end
end

-- ---- the server: what players' games ask for -----------------------------------------------
local previous_mod_message = on_mod_message
function on_mod_message(name, channel, data, ...)
    if channel == "explosions:act" and authority() and type(data) == "string" then
        local kind, rest = data:match("^(%a+) (.*)$")
        if kind == "interact" then
            local item, x, y, z = rest:match("^(%S*) (-?%d+) (-?%d+) (-?%d+)$")
            if x then
                x, y, z = tonumber(x), tonumber(y), tonumber(z)
                if in_reach(name, x, y, z) and allowed(name, nil) then do_act(name, "interact", item, x, y, z) end
            end
        elseif kind == "use" then
            local item, x, y, z, dx, dy, dz = rest:match("^(%S+) (-?%d+) (-?%d+) (-?%d+) (-?[%d%.]+) (-?[%d%.]+) (-?[%d%.]+)$")
            if item then
                local comp = components[item]
                if comp and allowed(name, item) then
                    local mode = comp.triggers.use and comp.triggers.use.mode or "throw"
                    x, y, z = tonumber(x), tonumber(y), tonumber(z)
                    if mode ~= "place" or in_reach(name, x, y, z) then
                        do_act(name, "use", item, x, y, z, tonumber(dx), tonumber(dy), tonumber(dz))
                    end
                end
            end
        end
    end
    if previous_mod_message then return previous_mod_message(name, channel, data, ...) end
end

-- ---- the player's game: what the server tells it ----------------------------------------------
local previous_server_message = on_server_message
function on_server_message(channel, data, ...)
    if channel == "explosions:fx" and type(data) == "string" then
        local kind, x, y, z, power, dim = data:match("^(%a) (%S+) (%S+) (%S+) (%S+) ?(.*)$")
        if kind and (dim == "" or not dimensions or not dimensions.current or dimensions.current() == dim) then
            play_fx(kind, tonumber(x), tonumber(y), tonumber(z), tonumber(power) or 4)
        end
    end
    if previous_server_message then return previous_server_message(channel, data, ...) end
end

local previous_update = on_update
function on_update(dt, ...)
    clock = clock + dt
    for i = #fx_lights, 1, -1 do
        local l = fx_lights[i]
        l.left = l.left - dt
        if l.left <= 0 then
            if sky and sky.remove_light then pcall(sky.remove_light, l.id) end
            table.remove(fx_lights, i)
        end
    end
    if previous_update then return previous_update(dt, ...) end
end

-- ===========================================================================
-- Hooks other mods use
-- ===========================================================================
function X.on_explode(fn) listeners[#listeners + 1] = fn end
function X.on_blast_block(fn) block_listeners[#block_listeners + 1] = fn end

-- ===========================================================================
-- JSON: the same thing, as data
-- ===========================================================================
--   { "target": "mymod:tnt", "kind": "block" | "item",
--     "block": { "texture": "tnt.png", "description": "TNT", "hardness": 0 },      (optional: makes the block)
--     "explosion": { "power": 4, "breaks_blocks": true, "fire": false },
--     "fuse": 4, "chain": true,
--     "triggers": { "interact": { "requires_item": "flint_and_steel" }, "projectile_hit": true } }
function X.register_json(path, text)
    text = text or (engine.read_mod_file and engine.read_mod_file(path))
    if type(text) ~= "string" then return nil, "no such file: " .. tostring(path) end
    if not json then return nil, "lualib/json.lua is missing" end
    local def, err = json.decode(text)
    if type(def) ~= "table" then return nil, "bad JSON in " .. tostring(path) .. ": " .. tostring(err) end
    if type(def.target) ~= "string" then return nil, path .. ": \"target\" (the block or item's name) is needed" end
    if def.kind == "item" then
        def.item = def.item or def.block; def.block = nil
        return X.register_item(def.target, def)
    end
    return X.register_block(def.target, def)
end

-- ===========================================================================
-- /explode [power] [fuse]: a blast where you look (operators)
-- ===========================================================================
if chat and chat.register_command then
    chat.register_command("explode", "/explode [power] [fuse]", "Make an explosion where you stand (operators)")
end
local previous_command = on_chat_command
function on_chat_command(text, player, is_operator, reply, ...)
    local cmd, args = tostring(text):match("^/?(%S+)%s*(.*)$")
    if cmd == "explode" then
        if not is_operator then reply("You need to be an operator to do that."); return true end
        local power, fuse = args:match("^(%S*)%s*(%S*)$")
        local px, py, pz = player_pos(player)
        if not px then
            if engine.get_player_position then px, py, pz = engine.get_player_position() end
        end
        if not px then reply("Can't tell where you are."); return true end
        local opts = { power = tonumber(power) or 4, source = player, fire = false }
        local f = tonumber(fuse) or 0
        if f > 0 then opts.fuse = f; X.prime(floor(px), floor(py), floor(pz), opts)
        else X.explode(px, py + 1, pz, opts) end
        reply(string.format("Boom (power %s).", tostring(opts.power)))
        return true
    end
    if previous_command then return previous_command(text, player, is_operator, reply, ...) end
    return false
end

print("[Explosions] ready")
