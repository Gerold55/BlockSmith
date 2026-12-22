-- SPDX-License-Identifier: LGPL-2.1-or-later
-- Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
-- goals.lua - mob behaviour as a list of goals, the way Minecraft / Forge mods do it, instead of one big on_step.
--
-- A GOAL is one small behaviour: wander, follow the owner, run from wolves, bite the target. A mob has a list of them,
-- each with a PRIORITY (lower number = more important). Every tenth of a second the mob looks down its list: a goal that
-- wants to start (can_start) and is not blocked by a more important one runs; goals that share a FLAG (move, look, jump,
-- target) cannot run together, so "panic" (priority 1) pushes "wander" (priority 5) out of the way and wander comes back
-- when the panic is over. Goals know nothing about each other: add one, take one away, change its number.
--
--   entities.register("mymod:deer", {
--       ...the usual model / texture / hitbox / health...
--       goals = {                                        -- { priority, goal, options }
--           { 0, "float" },                              -- swim up when in water
--           { 1, "panic",          { speed = 1.8 } },    -- run when hurt
--           { 2, "avoid",          { players = true, range = 7, speed = 1.4 } },
--           { 6, "wander",         { radius = 8 } },
--           { 7, "look_at_player", { range = 6 } },
--           { 8, "look_around" },
--       },
--       targets = {                                      -- who it goes for (the "target" flag; the goal "melee_attack" then bites it)
--           { 1, "hurt_by_target", { alert = 16 } },     -- fights back, and so does its pack
--           { 2, "target_nearest_player", { range = 14, see = true } },
--       },
--   })
--
-- Your own goal (a table in the list, or goals.register(name, def) to use it by name):
--
--   goals.register("mymod:sneak_up", {
--       flags = { "move", "look" },                      -- what it uses; goals with a common flag exclude each other
--       can_start    = function(self, g) return g.o.target_ok end,    -- g = this goal's state for this mob; g.o = its options
--       can_continue = function(self, g) return true end,             -- default: can_start again
--       start = function(self, g) end,   tick = function(self, g, dt) end,   stop = function(self, g) end,
--       interruptible = true,                            -- false: nothing less important may push it out (default true)
--   })
--
-- Also on mobs that are already registered (any mod's): goals.attach(self, goals_list, targets_list), goals.detach(self),
-- goals.add(self, priority, goal, options), goals.remove(self, name), goals.running(self) -> list of the names now running.
-- Targets: goals.set_target(self, "player", name) / (self, "entity", id), goals.get_target(self) -> x, y, z, kind, ref (nil when gone),
-- goals.clear_target(self). The built-in goals are in goals.builtin below (read them: they are short, and a good start for your own).
--
-- Plain Lua over the entity methods (go_to, wander, look_at, get_pos, damage ...): runs on the server like every mob,
-- nothing here is saved (a mob made again picks its goals up from its definition). A goal that raises an error is switched
-- off for that mob and the error printed once. Tested in tests/goals_test.lua; guide docs/guides/goals.md.

local goals = {}
local floor, sqrt, random, max = math.floor, math.sqrt, math.random, math.max
local atan2 = math.atan2 or math.atan

goals.defs = {}             -- name -> definition (goals.register)
goals.think = 0.1           -- seconds between "who should be running?" rounds (running goals tick every step)

function goals.register(name, def)
    assert(type(name) == "string" and type(def) == "table", "goals.register(name, def)")
    goals.defs[name] = def
    return def
end

-- ---------------------------------------------------------------------------------------------- small helpers
local function dist(ax, ay, az, bx, by, bz) return sqrt((ax - bx) ^ 2 + (ay - by) ^ 2 + (az - bz) ^ 2) end

local function players()
    if entities and entities.get_players then return entities.get_players() end
    return {}
end

local function player_pos(name)
    for _, p in ipairs(players()) do if p.name == name then return p.x, p.y, p.z end end
end

local function nearest_player(self, range)
    local x, y, z = self:get_pos()
    if not x then return nil end
    local best, bd
    for _, p in ipairs(players()) do
        local d = dist(x, y, z, p.x, p.y, p.z)
        if d <= range and (not bd or d < bd) then best, bd = p, d end
    end
    return best, bd
end

local function opt(g, key, default)
    local v = g.o[key]
    if v == nil then return default end
    return v
end

local function warn(self, entry, err)
    entry.disabled = true
    print(string.format("[goals] %s: goal '%s' switched off for this mob: %s", tostring(self.name), tostring(entry.name), tostring(err)))
end

-- ---------------------------------------------------------------------------------------------- targets
-- self.goal_target = { kind = "player" | "entity", ref = name | id }
function goals.set_target(self, kind, ref) self.goal_target = { kind = kind, ref = ref } end
function goals.clear_target(self) self.goal_target = nil end
function goals.get_target(self)
    local t = self.goal_target
    if not t then return nil end
    if t.kind == "player" then
        local x, y, z = player_pos(t.ref)
        if x then return x, y, z, "player", t.ref end
    elseif t.kind == "entity" then
        local e = entities.get and entities.get(t.ref)
        if e and (not e.is_alive or e:is_alive()) then
            local x, y, z = e:get_pos()
            if x then return x, y, z, "entity", e end
        end
    end
    self.goal_target = nil
    return nil
end

-- ---------------------------------------------------------------------------------------------- the selector
local function flags_of(def)
    local f = {}
    for _, name in ipairs(def.flags or {}) do f[name] = true end
    return f
end

local function share(a, b)
    for k in pairs(a) do if b[k] then return true end end
    return false
end

local function safe(self, entry, fn, ...)
    if entry.disabled or not fn then return true end
    local ok, res = pcall(fn, self, entry.g, ...)
    if not ok then warn(self, entry, res) return false end
    return res
end

local function can_continue(self, entry)
    local def = entry.def
    if def.can_continue then return safe(self, entry, def.can_continue) end
    return safe(self, entry, def.can_start)
end

local function stop_entry(self, entry)
    if not entry.running then return end
    entry.running = false
    local def = entry.def
    if def.stop and not entry.disabled then
        local ok, err = pcall(def.stop, self, entry.g)
        if not ok then warn(self, entry, err) end
    end
end

local function can_use(sel, entry)
    for _, other in ipairs(sel.list) do
        if other ~= entry and other.running and share(entry.flags, other.flags) then
            if other.priority <= entry.priority then return false end      -- as important or more: it stays
            if other.def.interruptible == false then return false end
        end
    end
    return true
end

local function think(self, sel)
    -- 1. running goals that are over
    for _, e in ipairs(sel.list) do
        if e.running and not can_continue(self, e) then stop_entry(self, e) end
    end
    -- 2. goals that want to start, most important first
    for _, e in ipairs(sel.list) do
        if not e.running and not e.disabled and safe(self, e, e.def.can_start) and can_use(sel, e) then
            for _, other in ipairs(sel.list) do
                if other ~= e and other.running and share(e.flags, other.flags) then stop_entry(self, other) end
            end
            e.running = true
            if e.def.start and not e.disabled then
                local ok, err = pcall(e.def.start, self, e.g)
                if not ok then warn(self, e, err); e.running = false end
            end
        end
    end
end

local function new_selector() return { list = {}, timer = 0 } end

local function make_entry(priority, goal, options)
    local def, name
    if type(goal) == "string" then
        def = goals.defs[goal] or goals.builtin[goal]
        name = goal
        assert(def, "goals: no goal called '" .. goal .. "' (goals.register it first)")
    else
        def = goal
        name = def.name or "(inline)"
    end
    local e = { name = name, def = def, priority = priority, flags = flags_of(def), running = false }
    e.g = { o = options or {}, self = nil }
    return e
end

local function insert(sel, entry)
    sel.list[#sel.list + 1] = entry
    table.sort(sel.list, function(a, b)
        if a.priority ~= b.priority then return a.priority < b.priority end
        return (a.order or 0) < (b.order or 0)
    end)
end

local counter = 0
local function add_to(sel, spec_priority, goal, options)
    local e = make_entry(spec_priority, goal, options)
    counter = counter + 1
    e.order = counter
    insert(sel, e)
    return e
end

-- list entries: { priority, goal, options }  or  { priority = n, goal = g, options = {...} }
local function load_list(sel, list)
    for _, spec in ipairs(list or {}) do
        local p, g, o = spec[1] or spec.priority, spec[2] or spec.goal, spec[3] or spec.options
        add_to(sel, p or 5, g, o)
    end
end

local function selectors(self)
    local s = self._goal_sel
    if not s then s = { main = new_selector(), target = new_selector(), clock = 0 }; self._goal_sel = s end
    return s
end

function goals.attach(self, goal_list, target_list)
    local s = selectors(self)
    load_list(s.main, goal_list)
    load_list(s.target, target_list)
    return self
end

function goals.add(self, priority, goal, options)
    local s = selectors(self)
    local sel = s.main
    if type(goal) == "string" and (goals.builtin[goal] or goals.defs[goal]) then
        local def = goals.defs[goal] or goals.builtin[goal]
        if share(flags_of(def), { target = true }) then sel = s.target end
    end
    return add_to(sel, priority, goal, options)
end

function goals.remove(self, name)
    local s = self._goal_sel
    if not s then return false end
    local found = false
    for _, sel in ipairs({ s.main, s.target }) do
        for i = #sel.list, 1, -1 do
            if sel.list[i].name == name then stop_entry(self, sel.list[i]); table.remove(sel.list, i); found = true end
        end
    end
    return found
end

function goals.detach(self)
    local s = self._goal_sel
    if not s then return end
    for _, sel in ipairs({ s.main, s.target }) do for _, e in ipairs(sel.list) do stop_entry(self, e) end end
    self._goal_sel = nil
end

function goals.running(self)
    local out = {}
    local s = self._goal_sel
    if not s then return out end
    for _, sel in ipairs({ s.main, s.target }) do
        for _, e in ipairs(sel.list) do if e.running then out[#out + 1] = e.name end end
    end
    return out
end

-- remembers being hurt (health went down) and who was nearest: what hurt_by_target and panic read
local function watch_health(self, s, dt)
    s.clock = s.clock + dt
    local h = self:get_health()
    if s.health and h < s.health then
        s.hurt_at = s.clock
        local p = nearest_player(self, 8)
        if p then s.attacker = p.name; s.attacker_at = s.clock end
    end
    s.health = h
end

function goals.hurt_recently(self, seconds)
    local s = self._goal_sel
    return s ~= nil and s.hurt_at ~= nil and s.clock - s.hurt_at <= (seconds or 3)
end

-- The mob's step (the register wrapper calls it; goals.attach'ed mobs call goals.step(self, dt) from their own on_step)
function goals.step(self, dt)
    local s = self._goal_sel
    if not s then return end
    watch_health(self, s, dt)
    s.main.timer = s.main.timer + dt
    local round = s.main.timer >= goals.think
    if round then s.main.timer = 0 end
    for _, sel in ipairs({ s.target, s.main }) do
        if round then think(self, sel) end
        for _, e in ipairs(sel.list) do
            if e.running and e.def.tick and not e.disabled then
                local ok, err = pcall(e.def.tick, self, e.g, dt)
                if not ok then warn(self, e, err); stop_entry(self, e) end
            end
        end
    end
end

-- ---------------------------------------------------------------------------------------------- built-in goals
local B = {}
goals.builtin = B

-- swim up when in water
B.float = {
    flags = { "jump" },
    can_start = function(self) return self:is_in_water() end,
    tick = function(self, g, dt)
        local vx, vy, vz = self:get_velocity()
        if vy < (g.o.speed or 2.0) then self:set_velocity(vx, g.o.speed or 2.0, vz) end
    end,
}

-- walk to a random place now and then.   options: radius 8, speed 1, chance 0.04 (per tenth of a second: about every 2 s)
B.wander = {
    flags = { "move" },
    can_start = function(self, g) return random() < opt(g, "chance", 0.04) end,
    can_continue = function(self, g) return g.ok and self:is_moving() end,
    start = function(self, g) g.ok = self:wander(opt(g, "radius", 8), opt(g, "speed", 1)) end,
    stop = function(self) self:stop() end,
}

-- stand and look at a player nearby for a few seconds.   options: range 6, chance 0.02
B.look_at_player = {
    flags = { "look", "move" },
    can_start = function(self, g)
        if random() >= opt(g, "chance", 0.02) then return false end
        local p = nearest_player(self, opt(g, "range", 6))
        if p then g.who = p.name end
        return p ~= nil
    end,
    can_continue = function(self, g)
        if g.time <= 0 then return false end
        local x, y, z = player_pos(g.who)
        if not x then return false end
        local sx, sy, sz = self:get_pos()
        return dist(sx, sy, sz, x, y, z) <= opt(g, "range", 6) + 2
    end,
    start = function(self, g) g.time = 2 + random() * 2; self:stop() end,
    tick = function(self, g, dt)
        g.time = g.time - dt
        local x, _, z = player_pos(g.who)
        if x then self:look_at(x, z) end
    end,
}

-- turn on the spot to look around.   options: chance 0.02
B.look_around = {
    flags = { "look", "move" },
    can_start = function(self, g) return random() < opt(g, "chance", 0.02) end,
    can_continue = function(self, g) return g.time > 0 end,
    start = function(self, g) g.time = 1 + random() * 1.5; g.yaw = self:get_yaw() + (random() * 160 - 80); self:stop() end,
    tick = function(self, g, dt) g.time = g.time - dt; self:set_yaw(g.yaw) end,
}

-- run about for a few seconds after being hurt.   options: speed 1.6, seconds 3, radius 8
B.panic = {
    flags = { "move" },
    can_start = function(self, g) return goals.hurt_recently(self, opt(g, "seconds", 3)) end,
    can_continue = function(self, g) return goals.hurt_recently(self, opt(g, "seconds", 3)) end,
    start = function(self, g) g.again = 0 end,
    tick = function(self, g, dt)
        g.again = g.again - dt
        if g.again <= 0 or not self:is_moving() then
            self:wander(opt(g, "radius", 8), opt(g, "speed", 1.6))
            g.again = 0.8
        end
    end,
    stop = function(self) self:stop() end,
}

-- keep away from players and / or other mobs.   options: players false, types { "mod:wolf" }, range 8, speed 1.4, flee 10
local function threat(self, g)
    local x, y, z = self:get_pos()
    local range = opt(g, "range", 8)
    local bx, by, bz, bd
    if g.o.players then
        for _, p in ipairs(players()) do
            local d = dist(x, y, z, p.x, p.y, p.z)
            if d <= range and (not bd or d < bd) then bx, by, bz, bd = p.x, p.y, p.z, d end
        end
    end
    for _, kind in ipairs(g.o.types or {}) do
        for _, e in ipairs(entities.in_radius(x, y, z, range, kind)) do
            if e.id ~= self.id then
                local ex, ey, ez = e:get_pos()
                if ex then
                    local d = dist(x, y, z, ex, ey, ez)
                    if not bd or d < bd then bx, by, bz, bd = ex, ey, ez, d end
                end
            end
        end
    end
    return bx, by, bz, bd
end
B.avoid = {
    flags = { "move" },
    can_start = function(self, g) return threat(self, g) ~= nil end,
    can_continue = function(self, g) return threat(self, g) ~= nil end,
    start = function(self, g) g.again = 0 end,
    tick = function(self, g, dt)
        g.again = g.again - dt
        if g.again > 0 and self:is_moving() then return end
        local x, y, z = self:get_pos()
        local tx, _, tz = threat(self, g)
        if not tx then return end
        local dx, dz = x - tx, z - tz
        local len = sqrt(dx * dx + dz * dz)
        if len < 0.01 then dx, dz, len = random() - 0.5, random() - 0.5, 1 end
        local far = opt(g, "flee", 10)
        self:go_to(x + dx / len * far, y, z + dz / len * far, opt(g, "speed", 1.4))
        g.again = 0.6
    end,
    stop = function(self) self:stop() end,
}

-- walk after the owner (self.data.owner, or options.owner(self) -> player name) and catch up.
-- options: speed 1.2, start 10 (starts when farther than this), stop 2.5, teleport 24 (0 = never)
local function owner_of(self, g)
    if g.o.owner then return g.o.owner(self) end
    return self.data and self.data.owner
end
local function sitting(self, g)
    if g.o.sitting then return g.o.sitting(self) end
    return self.data and self.data.sitting
end
B.follow_owner = {
    flags = { "move", "look" },
    can_start = function(self, g)
        if sitting(self, g) then return false end
        local who = owner_of(self, g)
        if not who then return false end
        local ox, oy, oz = player_pos(who)
        if not ox then return false end
        local x, y, z = self:get_pos()
        return dist(x, y, z, ox, oy, oz) > opt(g, "start", 10)
    end,
    can_continue = function(self, g)
        if sitting(self, g) then return false end
        local ox, oy, oz = player_pos(owner_of(self, g) or "")
        if not ox then return false end
        local x, y, z = self:get_pos()
        return dist(x, y, z, ox, oy, oz) > opt(g, "stop", 2.5)
    end,
    start = function(self, g) g.again = 0 end,
    tick = function(self, g, dt)
        local ox, oy, oz = player_pos(owner_of(self, g) or "")
        if not ox then return end
        local x, y, z = self:get_pos()
        local tp = opt(g, "teleport", 24)
        if tp > 0 and dist(x, y, z, ox, oy, oz) > tp then self:set_pos(ox + 1, oy, oz + 1) return end
        g.again = g.again - dt
        if g.again <= 0 then
            self:go_to(ox, oy, oz, opt(g, "speed", 1.2))
            g.again = 0.4
        end
    end,
    stop = function(self) self:stop() end,
}

-- stay put while sitting (self.data.sitting, or options.sitting(self)). Give it a low number: it must beat the walking goals.
-- options: animation "sit" (played while sitting; "" for none), stand_animation "idle"
B.sit = {
    flags = { "move", "jump", "look" },
    can_start = function(self, g) return sitting(self, g) and true or false end,
    can_continue = function(self, g) return sitting(self, g) and true or false end,
    start = function(self, g)
        self:stop()
        local a = opt(g, "animation", "sit")
        if a ~= "" then self:set_animation(a, 1, true) end
    end,
    stop = function(self, g)
        local a = opt(g, "stand_animation", "idle")
        if a ~= "" then self:set_animation(a, 1, true) end
    end,
}

-- go back to a home place when too far from it (self.data.home = { x, y, z }, or options.home(self)).   options: radius 24, speed 1.1
local function home_of(self, g)
    if g.o.home then return g.o.home(self) end
    return self.data and self.data.home
end
B.return_home = {
    flags = { "move" },
    can_start = function(self, g)
        local h = home_of(self, g)
        if not h then return false end
        local x, y, z = self:get_pos()
        return dist(x, y, z, h.x or h[1], h.y or h[2], h.z or h[3]) > opt(g, "radius", 24)
    end,
    can_continue = function(self, g)
        local h = home_of(self, g)
        if not h then return false end
        local x, y, z = self:get_pos()
        return dist(x, y, z, h.x or h[1], h.y or h[2], h.z or h[3]) > 4
    end,
    start = function(self, g) g.again = 0 end,
    tick = function(self, g, dt)
        g.again = g.again - dt
        if g.again > 0 then return end
        local h = home_of(self, g)
        if h then self:go_to(h.x or h[1], h.y or h[2], h.z or h[3], opt(g, "speed", 1.1)) end
        g.again = 1.0
    end,
    stop = function(self) self:stop() end,
}

-- walk to the player holding one of options.items (names) and stay near.  options: items {...}, range 10, speed 1.1, stop 2.5,
-- holding(self, playerName) -> bool (your own check; the default reads engine.get_held_item() and so only sees THE LOCAL player)
local function holds(self, g, name)
    if g.o.holding then return g.o.holding(self, name) end
    if engine and engine.get_held_item and engine.get_player_name and engine.get_player_name() == name then
        local h = engine.get_held_item()
        if h then for _, it in ipairs(g.o.items or {}) do if h.name == it then return true end end end
    end
    return false
end
local function tempter(self, g)
    local x, y, z = self:get_pos()
    local range = opt(g, "range", 10)
    for _, p in ipairs(players()) do
        if dist(x, y, z, p.x, p.y, p.z) <= range and holds(self, g, p.name) then return p end
    end
end
B.tempt = {
    flags = { "move", "look" },
    can_start = function(self, g) return tempter(self, g) ~= nil end,
    can_continue = function(self, g)
        local p = tempter(self, g)
        if not p then return false end
        local x, y, z = self:get_pos()
        return dist(x, y, z, p.x, p.y, p.z) > opt(g, "stop", 2.5)
    end,
    start = function(self, g) g.again = 0 end,
    tick = function(self, g, dt)
        g.again = g.again - dt
        if g.again > 0 then return end
        local p = tempter(self, g)
        if p then self:go_to(p.x, p.y, p.z, opt(g, "speed", 1.1)) end
        g.again = 0.4
    end,
    stop = function(self) self:stop() end,
}

-- chase the target and hit it.   options: speed 1.3, reach 1.8, damage 3, cooldown 1, reason "was attacked", animation "attack"
B.melee_attack = {
    flags = { "move", "look" },
    can_start = function(self) return goals.get_target(self) ~= nil end,
    can_continue = function(self) return goals.get_target(self) ~= nil end,
    start = function(self, g) g.again = 0; g.cool = 0.3 end,
    tick = function(self, g, dt)
        local tx, ty, tz, kind, ref = goals.get_target(self)
        if not tx then return end
        local x, y, z = self:get_pos()
        local d = dist(x, y, z, tx, ty, tz)
        g.cool = g.cool - dt
        g.again = g.again - dt
        if d > opt(g, "reach", 1.8) then
            if g.again <= 0 then self:go_to(tx, ty, tz, opt(g, "speed", 1.3)); g.again = 0.25 end
        else
            self:stop()
            self:look_at(tx, tz)
            if g.cool <= 0 then
                g.cool = opt(g, "cooldown", 1)
                local a = opt(g, "animation", "attack")
                if a ~= "" then self:set_animation(a, 1, false) end
                local dmg = opt(g, "damage", 3)
                if kind == "player" then entities.damage_player(ref, dmg, opt(g, "reason", "was attacked"))
                else ref:damage(dmg, self.name) end
            end
        end
    end,
    stop = function(self) self:stop() end,
}

-- TARGET goals: they only choose who (goals.set_target); melee_attack / your own goals do something about it.
local function keep_target(self, g)
    local x, y, z, kind, ref = goals.get_target(self)
    if not x then return false end
    local sx, sy, sz = self:get_pos()
    if dist(sx, sy, sz, x, y, z) > opt(g, "range", 16) * 1.5 then return false end
    if kind == "player" and g.o.ignore and g.o.ignore(self, ref) then return false end
    return true
end

-- the nearest player in range becomes the target.   options: range 16, see false (must see it to start), when(self) -> bool
-- (e.g. only at night), ignore(self, playerName) -> bool (creative players, friends), chance 0.1
B.target_nearest_player = {
    flags = { "target" },
    can_start = function(self, g)
        if g.o.when and not g.o.when(self) then return false end
        if random() >= opt(g, "chance", 0.1) then return false end
        local p = nearest_player(self, opt(g, "range", 16))
        if not p then return false end
        if g.o.ignore and g.o.ignore(self, p.name) then return false end
        if g.o.see and not self:can_see(p.x, p.y + 1.6, p.z) then return false end
        g.pick = p.name
        return true
    end,
    can_continue = function(self, g) return keep_target(self, g) end,
    start = function(self, g) goals.set_target(self, "player", g.pick) end,
    stop = function(self) goals.clear_target(self) end,
}

-- the nearest mob of one of options.types becomes the target (wolves and sheep).   options: types {...}, range 12, chance 0.1, see false
B.target_entities = {
    flags = { "target" },
    can_start = function(self, g)
        if g.o.when and not g.o.when(self) then return false end
        if random() >= opt(g, "chance", 0.1) then return false end
        local x, y, z = self:get_pos()
        local best, bd
        for _, kind in ipairs(g.o.types or {}) do
            for _, e in ipairs(entities.in_radius(x, y, z, opt(g, "range", 12), kind)) do
                if e.id ~= self.id then
                    local ex, ey, ez = e:get_pos()
                    if ex and (not g.o.see or self:can_see(ex, ey + 0.5, ez)) then
                        local d = dist(x, y, z, ex, ey, ez)
                        if not bd or d < bd then best, bd = e, d end
                    end
                end
            end
        end
        if not best then return false end
        g.pick = best.id
        return true
    end,
    can_continue = function(self, g) return keep_target(self, g) end,
    start = function(self, g) goals.set_target(self, "entity", g.pick) end,
    stop = function(self) goals.clear_target(self) end,
}

-- whoever hurt it becomes the target, and the others of its kind within options.alert (16) blocks join in. (0 = it fights alone)
-- options: memory 8 (seconds it remembers the hit), alert 16
B.hurt_by_target = {
    flags = { "target" },
    can_start = function(self, g)
        local s = self._goal_sel
        return s ~= nil and s.attacker ~= nil and s.clock - s.attacker_at <= opt(g, "memory", 8)
    end,
    can_continue = function(self, g)
        local s = self._goal_sel
        return keep_target(self, g) and s.clock - s.attacker_at <= opt(g, "memory", 8) + 6
    end,
    start = function(self, g)
        local s = self._goal_sel
        goals.set_target(self, "player", s.attacker)
        local r = opt(g, "alert", 16)
        if r > 0 then
            local x, y, z = self:get_pos()
            for _, other in ipairs(entities.in_radius(x, y, z, r, self.name)) do
                if other.id ~= self.id and not other.goal_target then goals.set_target(other, "player", s.attacker) end
            end
        end
    end,
    stop = function(self) goals.clear_target(self) end,
}

-- ---------------------------------------------------------------------------------------------- registering mobs
-- entities.register(name, { goals = {...}, targets = {...} }): the lists are read from the definition, and the selectors
-- run inside the mob's on_step (your own on_step still runs, after them).
local function wrap_register()
    if not (rawget(_G, "entities") and entities.register) or entities._goals_wrapped then return end
    entities._goals_wrapped = true
    local register = entities.register
    entities.register = function(name, def, ...)
        if type(def) ~= "table" or not (def.goals or def.targets) then return register(name, def, ...) end
        local c = {}
        for k, v in pairs(def) do c[k] = v end
        local user_step = def.on_step
        c.on_step = function(self, dt, ...)
            if not self._goal_sel then goals.attach(self, def.goals, def.targets) end
            goals.step(self, dt)
            if user_step then return user_step(self, dt, ...) end
        end
        return register(name, c, ...)
    end
end
wrap_register()
goals._wrap_register = wrap_register      -- (a test installs a stub entities table first, then calls this)

return goals
