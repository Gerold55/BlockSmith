-- SPDX-License-Identifier: LGPL-2.1-or-later
-- Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
-- capabilities.lua - one way for blocks, items and entities to say "I can hold items / store energy / contain fluid", so machines
-- from different mods work together without knowing about each other.
--
-- A CAPABILITY is a small contract. The three that ship are:
--   item    slots you can insert into and extract from            (chests, hoppers, machines, backpacks)
--   energy  a charge you can receive and extract, in "units"     (generators, batteries, cables, machines)
--   fluid   tanks you can fill and drain, in millibuckets (mB)    (tanks, pumps, pipes, buckets)   1000 mB = 1 bucket = capabilities.BUCKET
-- You can define your own (heat, mana, pressure...) with capabilities.define.
--
-- A PROVIDER says "this thing has that capability" and how it behaves. It can be attached to a block name, a group of blocks (tag,
-- name pattern, your own test), an item, or an entity. Providers can be added, replaced, patched, wrapped, disabled and removed AT ANY TIME
-- (while the game runs): nothing is cached, the next call sees the change.
--
--   -- 1. say what a block can do (the easy "slot form": you only say where the number lives)
--   capabilities.provide("mymod:battery", "energy", capabilities.store.energy{ capacity = 40000, max_receive = 200, max_extract = 200 })
--
--   -- 2. use it from anywhere (another mod's cable, a wrench, a hopper...)
--   local e = capabilities.get({ x = 10, y = 64, z = 3 }, "energy", "up")   -- the energy capability of that block, seen from its top; nil if none
--   if e then local accepted = e.receive(50) end                             -- (add `true` as the last argument to only ask: a "simulate")
--
--   -- 3. move things between two of them (what pipes, cables and hoppers do)
--   capabilities.transfer.energy(from_handler, to_handler, 100)
--   capabilities.push(pos, "item", { count = 8 })                             -- this block pushes items into every neighbour that takes them
--
-- ---------------------------------------------------------------------------------------------------------------------------------
-- THE CONTRACTS (what a handler `h` offers; quantities are whole numbers; a `simulate` flag as the last argument changes nothing)
-- ---------------------------------------------------------------------------------------------------------------------------------
--   item     h.size() -> n          h.get(slot) -> { name, count, meta } or nil (a copy)
--            h.insert(stack, simulate) -> how many did NOT fit (stack = { name, count, meta })
--            h.extract(slot, count, simulate) -> the stack taken { name, count, meta } or nil
--            h.extract_item(filter, count, simulate) -> stack or nil     filter = an item name, "#tag", or function(stack) -> bool
--            h.find(filter) -> slot or nil     h.count(name) -> total     h.can_insert(stack) -> bool
--   energy   h.stored() -> n        h.capacity() -> n
--            h.receive(n, simulate) -> how many were accepted     h.extract(n, simulate) -> how many were taken
--            h.can_receive() / h.can_extract() -> bool     h.ratio() -> 0..1
--   fluid    h.tanks() -> n         h.tank(i) -> { fluid, amount, capacity } (fluid = nil when empty)
--            h.fill(fluid, amount, simulate) -> how many mB were accepted
--            h.drain(fluid_or_nil, amount, simulate) -> { fluid, amount } or nil     (nil = whatever is in there first)
--            h.can_fill(fluid) / h.can_drain() -> bool
--
-- WRITING A PROVIDER. `impl` is a table of functions; each gets a context `ctx` first (the handler's methods leave it out):
--   ctx.pos / ctx.x ctx.y ctx.z   ctx.block (name)   ctx.side ("down","up","north","south","west","east" or nil)    -- a block
--   ctx.stack = { name, count, meta }   ctx.get(key) / ctx.set(key, value)   -- an item: its own little data (kept in its meta)
--   ctx.id / ctx.entity                                                          -- an entity
-- Either give the FULL contract, or the SLOT FORM and the library fills in the rest:
--   item    size(ctx), get(ctx, slot), set(ctx, slot, stack_or_nil)    [max_stack, accepts(ctx, slot, stack)]
--   energy  stored(ctx), set(ctx, n), capacity(ctx)   [max_receive, max_extract (numbers or functions), can_receive(ctx), can_extract(ctx)]
--   fluid   tanks (a number, or function(ctx)), tank(ctx, i) -> {fluid, amount}, set_tank(ctx, i, fluid, amount),
--           capacity (number or function(ctx, i))   [accepts(ctx, i, fluid), can_drain(ctx)]
-- `impl` may also be a FUNCTION(ctx) returning such a table (or nil: "not here"), for things that depend on the block's state.
-- Ready-made storage so you rarely write any of it: capabilities.store.energy / fluid / items (blocks AND items).
--
-- Targets for provide(target, cap, impl, opts):
--   "mymod:tank"                         one block name            { blocks = { "a", "b" } }    { match = "battery" } (name contains)
--   { tag = "#machines" }  { tag = "group:wood" }                  blocks in a tag/group (see the tags library)
--   { when = function(name, ctx) return ... end }                  your own test
--   { item = "mymod:battery" } / { item = { match = "cell" } }     items (same fields as above, under `item`); entity = "mymod:robot" for entities
-- opts: id (a name; providing again with the same id REPLACES it), priority (default 0; higher wins; at a tie the later wins),
--       sides = { "up", "down" } or function(side) -> bool   (only these faces).
--
-- Changing things on the fly:
--   capabilities.override(id, { impl = { receive = function(ctx, n, sim) ... end }, priority = 5 })    patch some methods of a provider
--   capabilities.wrap(id, "receive", function(orig, n, sim) return orig(math.floor(n * 0.9), sim) end)  put your code around a method (losses, limits)
--   capabilities.wrap_all("energy", "receive", fn)      the same for every provider of a capability
--   capabilities.disable(id) / enable(id) / remove(id)  capabilities.list([cap]) / get_provider(id) / describe(pos)
--   capabilities.on_change(function(kind, id) end)      something changed
-- Moving things:
--   capabilities.transfer.item(src, dst, { count, filter })  .energy(src, dst, n)  .fluid(src, dst, n, fluid)   -> how many moved
--   capabilities.neighbors(pos, cap) -> { { side, pos, handler }, ... }   capabilities.push(pos, cap, { rate / count, sides, filter, fluid })
--   capabilities.network.find(start_pos, is_conduit, { cap = "energy" }) -> net   capabilities.network.flow(cap, net, { rate })  (cables, pipes)
--
-- Where it works: where the world is decided (singleplayer, a host, a dedicated server): block data lives there. In a joined player's game
-- capabilities.get of a block returns nil (ask the server with a message, like the chests do).
-- Docs: docs/guides/capabilities.md. Tests: tests/capabilities_test.lua. Example: examples/machines.

local C = rawget(_G, "capabilities") or {}
capabilities = C
C.version = 1
C.BUCKET = 1000
C.SIDES = { "down", "up", "north", "south", "west", "east" }
C.OFFSET = { down = { 0, -1, 0 }, up = { 0, 1, 0 }, north = { 0, 0, -1 }, south = { 0, 0, 1 }, west = { -1, 0, 0 }, east = { 1, 0, 0 } }
C.OPPOSITE = { down = "up", up = "down", north = "south", south = "north", west = "east", east = "west" }

local floor, min, max = math.floor, math.min, math.max
local HUGE = math.huge
local function tagsmod() return rawget(_G, "tags") end
local function containers()
    local c = rawget(_G, "containers")
    if c then return c end
    local ok, m = pcall(require, "containers")
    return ok and m or nil
end

local function copy(t) local o = {} for k, v in pairs(t or {}) do o[k] = v end return o end
local function xyz(pos, y, z)
    if type(pos) == "number" then return floor(pos), floor(y), floor(z) end
    if type(pos) ~= "table" then return nil end
    local x, yy, zz = pos.x or pos[1], pos.y or pos[2], pos.z or pos[3]
    if type(x) ~= "number" or type(yy) ~= "number" or type(zz) ~= "number" then return nil end
    return floor(x), floor(yy), floor(zz)
end
local function stack_copy(s) if not s then return nil end return { name = s.name, count = s.count, meta = s.meta } end
local function num(v, ctx, ...)
    if type(v) == "function" then local ok, r = pcall(v, ctx, ...); return ok and tonumber(r) or nil end
    return tonumber(v)
end

-- ===========================================================================
-- Capability types
-- ===========================================================================
local types = {}            -- name -> { required = {...}, complete = fn(h) }

-- capabilities.define("heat", { required = { "temperature", "add_heat" }, complete = function(h) end, description = "..." })
function C.define(name, def)
    if type(name) ~= "string" or not name:match("^[%w_:%.]+$") then error("capabilities.define(name, def): a name of letters, digits, _ : .", 2) end
    def = def or {}
    types[name] = { required = def.required or {}, complete = def.complete, description = def.description or name }
    return name
end
function C.types() local out = {} for n in pairs(types) do out[#out + 1] = n end table.sort(out) return out end

-- ---- item ----------------------------------------------------------------------------------------------------------
local function same_stack(a, b) return a.name == b.name and (a.meta or "") == (b.meta or "") end
local function max_stack(h, name)
    if type(h.max_stack) == "number" then return h.max_stack end
    local c = containers()
    if c and c.max_stack then return c.max_stack(name) end
    return 64
end
local function matches_filter(filter, stack)
    if filter == nil then return true end
    if type(filter) == "function" then local ok, r = pcall(filter, stack); return ok and r and true or false end
    if type(filter) == "string" then
        local t = tagsmod()
        if filter:sub(1, 1) == "#" or filter:sub(1, 6) == "group:" then return t and t.matches(stack.name, filter) or false end
        return stack.name == filter
    end
    return false
end

local function complete_item(h)
    if not h.size or not h.get then return end
    if not h.insert then
        if h.set then
            h.insert = function(stack, simulate)
                local left = stack.count
                if left <= 0 then return 0 end
                local limit = max_stack(h, stack.name)
                local plan = {}
                for pass = 1, 2 do
                    for i = 1, h.size() do
                        if left <= 0 then break end
                        local s = h.get(i)
                        if (not h.accepts) or h.accepts(i, stack) then
                            if pass == 1 and s and same_stack(s, stack) and s.count < limit then
                                local n = min(left, limit - s.count); plan[#plan + 1] = { i, s.count + n }; left = left - n
                            elseif pass == 2 and not s then
                                local n = min(left, limit); plan[#plan + 1] = { i, n }; left = left - n
                            end
                        end
                    end
                end
                if not simulate then
                    for _, p in ipairs(plan) do h.set(p[1], { name = stack.name, count = p[2], meta = stack.meta }) end
                end
                return left
            end
        else
            h.insert = function(stack) return stack.count end              -- read only: nothing fits
        end
    end
    if not h.extract then
        if h.set then
            h.extract = function(slot, count, simulate)
                local s = h.get(slot)
                if not s or (count or 0) <= 0 then return nil end
                local n = min(count, s.count)
                if not simulate then
                    if s.count - n <= 0 then h.set(slot, nil) else h.set(slot, { name = s.name, count = s.count - n, meta = s.meta }) end
                end
                return { name = s.name, count = n, meta = s.meta }
            end
        else
            h.extract = function() return nil end
        end
    end
    if not h.find then
        h.find = function(filter)
            for i = 1, h.size() do local s = h.get(i); if s and matches_filter(filter, s) then return i end end
        end
    end
    if not h.count then
        h.count = function(name)
            local n = 0
            for i = 1, h.size() do local s = h.get(i); if s and (name == nil or matches_filter(name, s)) then n = n + s.count end end
            return n
        end
    end
    if not h.extract_item then
        h.extract_item = function(filter, count, simulate)
            local want, out = count or 64, nil
            for i = 1, h.size() do
                if want <= 0 then break end
                local s = h.get(i)
                if s and matches_filter(filter, s) and (not out or same_stack(out, s)) then
                    local got = h.extract(i, want, simulate)
                    if got then
                        if out then out.count = out.count + got.count else out = got end
                        want = want - got.count
                    end
                end
            end
            return out
        end
    end
    if not h.can_insert then h.can_insert = function(stack) return h.insert(stack, true) < stack.count end end
end

-- ---- energy --------------------------------------------------------------------------------------------------------
local function complete_energy(h, ctx)
    if not h.stored then return end
    if not h.capacity then h.capacity = function() return HUGE end end
    local function limit(v) local n = num(v, ctx); return n or HUGE end
    if not h.receive and h.set then
        h.receive = function(n, simulate)
            n = floor(n or 0)
            if n <= 0 or (h.can_receive_fn and not h.can_receive_fn()) then return 0 end
            local room = max(0, h.capacity() - h.stored())
            local accepted = min(n, room, limit(h.max_receive))
            if accepted > 0 and not simulate then h.set(h.stored() + accepted) end
            return accepted
        end
    elseif not h.receive then
        h.receive = function() return 0 end
    end
    if not h.extract and h.set then
        h.extract = function(n, simulate)
            n = floor(n or 0)
            if n <= 0 or (h.can_extract_fn and not h.can_extract_fn()) then return 0 end
            local taken = min(n, h.stored(), limit(h.max_extract))
            if taken > 0 and not simulate then h.set(h.stored() - taken) end
            return taken
        end
    elseif not h.extract then
        h.extract = function() return 0 end
    end
    if not h.can_receive then h.can_receive = function() return h.receive(1, true) > 0 end end
    if not h.can_extract then h.can_extract = function() return h.extract(1, true) > 0 end end
    if not h.ratio then h.ratio = function() local c = h.capacity(); return (c == HUGE or c <= 0) and 0 or min(1, h.stored() / c) end end
end

-- ---- fluid ---------------------------------------------------------------------------------------------------------
local function complete_fluid(h, ctx)
    if h.tanks == nil then return end
    local count = h.tanks
    if type(count) ~= "function" then local n = count; h.tanks = function() return n end end
    if h.tank and h.set_tank then
        local cap = h.capacity
        local function tcap(i) local n = num(cap, ctx, i); return n or HUGE end
        local raw = h.tank
        h.tank = function(i)
            local t = raw(i) or {}
            return { fluid = t.fluid, amount = t.amount or 0, capacity = tcap(i) }
        end
        if not h.fill then
            h.fill = function(fluid, amount, simulate)
                amount = floor(amount or 0)
                if amount <= 0 or not fluid then return 0 end
                local target
                for pass = 1, 2 do
                    for i = 1, h.tanks() do
                        local t = h.tank(i)
                        if (not h.accepts) or h.accepts(i, fluid) then
                            if pass == 1 and t.fluid == fluid and t.amount < t.capacity then target = i break end
                            if pass == 2 and (t.fluid == nil or t.amount <= 0) then target = i break end
                        end
                    end
                    if target then break end
                end
                if not target then return 0 end
                local t = h.tank(target)
                local accepted = min(amount, t.capacity - t.amount)
                if accepted > 0 and not simulate then h.set_tank(target, fluid, t.amount + accepted) end
                return accepted
            end
        end
        if not h.drain then
            h.drain = function(fluid, amount, simulate)
                amount = floor(amount or 0)
                if amount <= 0 or (h.can_drain_fn and not h.can_drain_fn()) then return nil end
                for i = 1, h.tanks() do
                    local t = h.tank(i)
                    if t.fluid and t.amount > 0 and (fluid == nil or t.fluid == fluid) then
                        local taken = min(amount, t.amount)
                        if not simulate then
                            if t.amount - taken <= 0 then h.set_tank(i, nil, 0) else h.set_tank(i, t.fluid, t.amount - taken) end
                        end
                        return { fluid = t.fluid, amount = taken }
                    end
                end
            end
        end
    end
    if not h.fill then h.fill = function() return 0 end end
    if not h.drain then h.drain = function() return nil end end
    if not h.can_fill then h.can_fill = function(fluid) return h.fill(fluid, 1, true) > 0 end end
    if not h.can_drain then h.can_drain = function() return h.drain(nil, 1, true) ~= nil end end
end

C.define("item", { required = { "size", "get", "insert", "extract" }, complete = complete_item, description = "slots that take and give items" })
C.define("energy", { required = { "stored", "receive", "extract" }, complete = complete_energy, description = "a charge in units" })
C.define("fluid", { required = { "tanks", "tank", "fill", "drain" }, complete = complete_fluid, description = "tanks in millibuckets" })

-- ===========================================================================
-- Providers
-- ===========================================================================
local providers, by_cap, dirty, counter = {}, {}, {}, 0
local listeners = {}
local function changed(kind, id)
    for _, fn in ipairs(listeners) do pcall(fn, kind, id) end
end
function C.on_change(fn) listeners[#listeners + 1] = fn end

local function norm_tag(t) if t:sub(1, 1) == "#" or t:sub(1, 6) == "group:" then return t end return "#" .. t end

-- a target: string | table. Returns { kind, names = set|nil, match, tag, when }
local function parse_target(target)
    local t = { kind = "block" }
    local function fill(spec, into)
        if type(spec) == "string" then
            if spec:sub(1, 1) == "#" or spec:sub(1, 6) == "group:" then into.tag = spec else into.names = { [spec] = true } end
        elseif type(spec) == "table" then
            if spec.blocks or spec.names then
                into.names = {}
                for _, n in ipairs(spec.blocks or spec.names) do into.names[n] = true end
            end
            if spec.block then into.names = into.names or {}; into.names[spec.block] = true end
            into.match = spec.match
            if spec.tag then into.tag = norm_tag(spec.tag) end
            into.when = spec.when
        end
    end
    if type(target) == "string" then fill(target, t)
    elseif type(target) == "table" then
        if target.item ~= nil then t.kind = "item"; fill(target.item, t)
        elseif target.entity ~= nil then t.kind = "entity"; fill(target.entity, t)
        else fill(target, t) end
        if target.when and not t.when then t.when = target.when end
    else error("capabilities.provide: the target is a block name or a table (see the header of lualib/capabilities.lua)", 3) end
    if not (t.names or t.match or t.tag or t.when) then error("capabilities.provide: the target names nothing (give a name, blocks, match, tag or when)", 3) end
    return t
end

local function target_matches(t, kind, name, ctx)
    if t.kind ~= kind then return false end
    if t.names and not t.names[name] then return false end
    if t.match and not tostring(name):find(t.match, 1, true) then return false end
    if t.tag then
        local tg = tagsmod()
        if not (tg and tg.matches(name, t.tag)) then return false end
    end
    if t.when then local ok, r = pcall(t.when, name, ctx); if not (ok and r) then return false end end
    return true
end

local function side_ok(p, side)
    if side == nil or p.sides == nil then return true end
    if type(p.sides) == "function" then local ok, r = pcall(p.sides, side); return ok and r and true or false end
    for _, s in ipairs(p.sides) do if s == side then return true end end
    return false
end

function C.provide(target, cap, impl, opts)
    opts = opts or {}
    if type(cap) ~= "string" or not types[cap] then error("capabilities.provide: unknown capability '" .. tostring(cap) .. "' (define it first, or use item, energy, fluid)", 2) end
    if type(impl) ~= "table" and type(impl) ~= "function" then error("capabilities.provide: impl is a table of functions (or a function returning one)", 2) end
    counter = counter + 1
    local id = opts.id or ("capability#" .. counter)
    local old = providers[id]
    local p = { id = id, cap = cap, target = parse_target(target), impl = impl, priority = opts.priority or 0, sides = opts.sides,
                order = counter, wrappers = {}, patch = {}, disabled = false, source = opts.source }
    if old and old.cap ~= cap then dirty[old.cap] = true end
    providers[id] = p
    dirty[cap] = true
    changed(old and "replace" or "add", id)
    return id
end

local function sorted(cap)
    local list = by_cap[cap]
    if list and not dirty[cap] then return list end
    list = {}
    for _, p in pairs(providers) do if p.cap == cap then list[#list + 1] = p end end
    table.sort(list, function(a, b) if a.priority ~= b.priority then return a.priority > b.priority end return a.order > b.order end)
    by_cap[cap], dirty[cap] = list, nil
    return list
end

local function touch(id) local p = providers[id]; if p then dirty[p.cap] = true end end
function C.remove(id) local p = providers[id]; if not p then return false end providers[id] = nil; dirty[p.cap] = true; changed("remove", id); return true end
function C.disable(id) local p = providers[id]; if not p then return false end p.disabled = true; changed("disable", id); return true end
function C.enable(id) local p = providers[id]; if not p then return false end p.disabled = false; changed("enable", id); return true end
function C.get_provider(id) local p = providers[id]; return p and { id = p.id, cap = p.cap, kind = p.target.kind, priority = p.priority, disabled = p.disabled } or nil end

-- patch some methods / settings of a provider that already exists (yours or somebody else's)
function C.override(id, changes)
    local p = providers[id]
    if not p then return false, "no provider " .. tostring(id) end
    changes = changes or {}
    if changes.impl then for k, v in pairs(changes.impl) do p.patch[k] = v end end
    if changes.priority then p.priority = changes.priority; touch(id) end
    if changes.sides ~= nil then p.sides = changes.sides end
    changed("override", id)
    return true
end
function C.reset(id) local p = providers[id]; if p then p.patch, p.wrappers = {}, {} changed("reset", id) return true end return false end

-- wrapper(orig, ...) runs around a method: orig(...) is the method as it was (without ctx)
function C.wrap(id, method, wrapper)
    local p = providers[id]
    if not p then return false, "no provider " .. tostring(id) end
    if type(wrapper) ~= "function" then error("capabilities.wrap(id, method, function(orig, ...) end)", 2) end
    p.wrappers[#p.wrappers + 1] = { method = method, fn = wrapper }
    changed("wrap", id)
    return true
end
local global_wraps = {}
function C.wrap_all(cap, method, wrapper)
    global_wraps[#global_wraps + 1] = { cap = cap, method = method, fn = wrapper }
    changed("wrap_all", cap)
end
function C.clear_wraps(cap)
    for i = #global_wraps, 1, -1 do if not cap or global_wraps[i].cap == cap then table.remove(global_wraps, i) end end
    changed("clear_wraps", cap or "*")
end

function C.list(cap)
    local out = {}
    for _, p in pairs(providers) do
        if not cap or p.cap == cap then
            out[#out + 1] = { id = p.id, cap = p.cap, kind = p.target.kind, priority = p.priority, disabled = p.disabled }
        end
    end
    table.sort(out, function(a, b) return a.id < b.id end)
    return out
end

-- ---- building a handler ------------------------------------------------------------------------------------------
local function build(p, impl, ctx)
    local def = types[p.cap]
    local h = { ctx = ctx, provider = p.id, cap = p.cap }
    local merged = copy(impl)
    for k, v in pairs(p.patch) do merged[k] = v end
    local function bind(f)
        return function(a, ...)
            if a == h then return f(ctx, ...) end        -- (h:method(...) works too)
            return f(ctx, a, ...)
        end
    end
    local pending = {}
    for k, v in pairs(merged) do
        if type(v) == "function" then h[k] = bind(v) else h[k] = v end
    end
    -- slot-form hooks that complete_* reads under another name
    -- (in the slot form, can_receive / can_extract / can_drain are conditions the generated methods check, not the answers)
    if type(merged.can_receive) == "function" and not merged.receive then h.can_receive_fn = h.can_receive; h.can_receive = nil end
    if type(merged.can_extract) == "function" and not merged.extract then h.can_extract_fn = h.can_extract; h.can_extract = nil end
    if type(merged.can_drain) == "function" and not merged.drain then h.can_drain_fn = h.can_drain; h.can_drain = nil end
    if def.complete then def.complete(h, ctx) end
    for _, name in ipairs(def.required) do
        if h[name] == nil then
            return nil, "provider " .. p.id .. " (" .. p.cap .. ") is missing '" .. name .. "'"
        end
    end
    for _, w in ipairs(p.wrappers) do
        local orig = h[w.method]
        if orig then h[w.method] = function(...) return w.fn(orig, ...) end end
    end
    for _, w in ipairs(global_wraps) do
        if w.cap == p.cap and h[w.method] then local orig = h[w.method]; h[w.method] = function(...) return w.fn(orig, ...) end end
    end
    return h
end

local reported = {}
local function resolve(cap, kind, name, ctx, side)
    if not types[cap] then return nil end
    for _, p in ipairs(sorted(cap)) do
        if not p.disabled and side_ok(p, side) and target_matches(p.target, kind, name, ctx) then
            local impl = p.impl
            if type(impl) == "function" then
                local ok, r = pcall(impl, ctx)
                if not ok then
                    if not reported[p.id] then reported[p.id] = true; print("[capabilities] " .. p.id .. ": " .. tostring(r)) end
                    impl = nil
                else impl = r end
            end
            if type(impl) == "table" then
                local h, err = build(p, impl, ctx)
                if h then return h end
                if not reported[p.id] then reported[p.id] = true; print("[capabilities] " .. err) end
            end
        end
    end
end

-- ===========================================================================
-- Asking
-- ===========================================================================
function C.is_available() return engine ~= nil and engine.get_block_name ~= nil and (not engine.is_authority or engine.is_authority()) end

-- C.get(pos, cap [, side]) -> handler | nil          (pos = { x, y, z } or { x =, y =, z = }); also C.get(x, y, z, cap [, side])
function C.get(pos, cap, side, ...)
    local x, y, z
    if type(pos) == "number" then
        x, y, z = floor(pos), floor(cap), floor(side)
        cap, side = ...
    else
        x, y, z = xyz(pos)
    end
    if not x or not engine or not engine.get_block_name then return nil end
    if side ~= nil and not C.OFFSET[side] then return nil end
    local name = engine.get_block_name(x, y, z)
    if not name or name == "" then return nil end
    local ctx = { pos = { x = x, y = y, z = z }, x = x, y = y, z = z, block = name, side = side, cap = cap }
    local c = containers()
    if c and c.at and name ~= "air" then ctx.data = c.at(x, y, z) end   -- (air only has providers that ask for it by name, e.g. world_fluids.pourable)
    return resolve(cap, "block", name, ctx, side)
end
function C.has(pos, cap, side) return C.get(pos, cap, side) ~= nil end

-- a stack { name, count, meta }: the handler works on the stack's own data (ctx.get / ctx.set keep numbers in its meta).
-- h.stack() returns the stack as it is now (after receive / fill ...): put it back where you took it from.
function C.get_stack(stack, cap)
    if type(stack) ~= "table" or not stack.name then return nil end
    local s = stack_copy(stack)
    local ctx = { stack = s, name = s.name, cap = cap }
    local function tools() return rawget(_G, "tools") end
    function ctx.get(key, default)
        local t = tools()
        local v = t and t.read_data and t.read_data(s.meta or "")[key]
        if v == nil then return default end
        return v
    end
    function ctx.set(key, value)
        local t = tools()
        if t and t.with_data then s.meta = t.with_data(s.meta or "", key, value) end
    end
    local h = resolve(cap, "item", s.name, ctx)
    if h then h.stack = function() return stack_copy(s) end end
    return h
end

function C.get_entity(id, cap)
    local e = rawget(_G, "entities") and entities.get and entities.get(id)
    if not e then return nil end
    local ctx = { id = id, entity = e, name = e.name or e.type, cap = cap }
    return resolve(cap, "entity", ctx.name or "", ctx)
end

-- Typed shortcuts
function C.item_at(pos, side) return C.get(pos, "item", side) end
function C.energy_at(pos, side) return C.get(pos, "energy", side) end
function C.fluid_at(pos, side) return C.get(pos, "fluid", side) end

-- What is at a block? A text for debugging: every capability on every side and who provides it.
function C.describe(pos)
    local x, y, z = xyz(pos)
    if not x then return "no position" end
    local lines = { string.format("%s at %d,%d,%d", tostring(engine and engine.get_block_name and engine.get_block_name(x, y, z)), x, y, z) }
    for _, cap in ipairs(C.types()) do
        local sides = {}
        local any = C.get({ x = x, y = y, z = z }, cap, nil)
        for _, s in ipairs(C.SIDES) do
            local h = C.get({ x = x, y = y, z = z }, cap, s)
            if h then sides[#sides + 1] = s .. "=" .. h.provider end
        end
        if any or #sides > 0 then lines[#lines + 1] = "  " .. cap .. ": " .. (any and any.provider or "(by side only)") .. "  [" .. table.concat(sides, " ") .. "]" end
    end
    if #lines == 1 then lines[2] = "  no capabilities" end
    return table.concat(lines, "\n")
end

-- ===========================================================================
-- Ready-made storage (blocks keep their numbers in the block data, items in their meta)
-- ===========================================================================
C.store = {}

local function get_value(ctx, key, default)
    if ctx.stack then return tonumber(ctx.get(key, default)) or default end
    if ctx.data then return ctx.data:number(key, default) end
    return default
end
local function set_value(ctx, key, value)
    if ctx.stack then ctx.set(key, value) return end
    if ctx.data then ctx.data:set(key, value) end
end

-- C.store.energy{ capacity = 10000, max_receive = 100, max_extract = 100, key = "energy", initial = 0, can_receive = false }
function C.store.energy(o)
    o = o or {}
    local key = o.key or "energy"
    local impl = {
        stored = function(ctx) return floor(get_value(ctx, key, o.initial or 0)) end,
        set = function(ctx, n) set_value(ctx, key, floor(n)) end,
        capacity = function() return o.capacity or 10000 end,
        max_receive = o.max_receive, max_extract = o.max_extract,
    }
    if o.can_receive == false then impl.can_receive = function() return false end end
    if o.can_extract == false then impl.can_extract = function() return false end end
    return impl
end

-- C.store.fluid{ tanks = 1, capacity = 4000 (or { 4000, 2000 }), key = "fluid", accepts = { "water" } or function(fluid) }
function C.store.fluid(o)
    o = o or {}
    local key = o.key or "fluid"
    local n = o.tanks or 1
    local function cap_of(i) if type(o.capacity) == "table" then return o.capacity[i] or o.capacity[#o.capacity] end return o.capacity or 4000 end
    local impl = {
        tanks = n,
        capacity = function(_, i) return cap_of(i) end,
        tank = function(ctx, i)
            local text
            if ctx.stack then text = ctx.get(key .. i) elseif ctx.data then text = ctx.data:get(key .. i) end
            if not text or text == "" then return { amount = 0 } end
            local fluid, amount = tostring(text):match("^(.-):(%d+)$")
            if not fluid then return { amount = 0 } end
            return { fluid = fluid, amount = tonumber(amount) }
        end,
        set_tank = function(ctx, i, fluid, amount)
            local v = (fluid and amount > 0) and (fluid .. ":" .. floor(amount)) or ""
            if ctx.stack then ctx.set(key .. i, v ~= "" and v or nil) elseif ctx.data then ctx.data:set(key .. i, v) end
        end,
    }
    if o.accepts then
        impl.accepts = function(_, _, fluid)
            if type(o.accepts) == "function" then return o.accepts(fluid) end
            for _, f in ipairs(o.accepts) do if f == fluid then return true end end
            return false
        end
    end
    if o.can_drain == false then impl.can_drain = function() return false end end
    return impl
end

-- C.store.items{ size = 9, list = "main" }  (a block's slots, in the containers library's list)
function C.store.items(o)
    o = o or {}
    local list = o.list or "main"
    local function cont(ctx) return ctx.data end
    local impl = {
        size = function(ctx) local c = cont(ctx); local n = c and c:size(list) or 0; if n == 0 and o.size and c then c:resize(list, o.size); n = o.size end return n end,
        get = function(ctx, i)
            local c = cont(ctx); if not c then return nil end
            local name, count, meta = c:stack(list, i)
            if name then return { name = name, count = count, meta = meta } end
        end,
        set = function(ctx, i, stack)
            local c = cont(ctx); if not c then return end
            if stack then c:set_stack(list, i, stack.name, stack.count, stack.meta) else c:set_stack(list, i) end
        end,
    }
    if o.accepts then impl.accepts = function(_, i, stack) return o.accepts(stack, i) end end
    if o.max_stack then impl.max_stack = o.max_stack end
    return impl
end

-- Every registered container (chests, furnaces...) is an item inventory by default: all its lists, one after another.
-- It has the lowest priority, so any provider you add for such a block wins.
C.provide({ when = function(name) local c = containers(); return c ~= nil and c.is_container and c.is_container(name) end }, "item", function(ctx)
    local c = containers()
    local def = c and c.defs[ctx.block]
    if not def or not ctx.data then return nil end
    local names = {}
    for l in pairs(def.lists or {}) do names[#names + 1] = l end
    table.sort(names)
    -- a block set by a script was never "placed": give its lists their registered size the first time it is used
    for _, l in ipairs(names) do if ctx.data:size(l) == 0 and (def.lists[l] or 0) > 0 then ctx.data:resize(l, def.lists[l]) end end
    local function locate(slot)
        for _, l in ipairs(names) do
            local n = ctx.data:size(l)
            if slot <= n then return l, slot end
            slot = slot - n
        end
    end
    return {
        size = function() local n = 0 for _, l in ipairs(names) do n = n + ctx.data:size(l) end return n end,
        get = function(_, slot)
            local l, i = locate(slot); if not l then return nil end
            local name, count, meta = ctx.data:stack(l, i)
            if name then return { name = name, count = count, meta = meta } end
        end,
        set = function(_, slot, stack)
            local l, i = locate(slot); if not l then return end
            if stack then ctx.data:set_stack(l, i, stack.name, stack.count, stack.meta) else ctx.data:set_stack(l, i) end
        end,
        accepts = function(_, slot, stack)
            local l = locate(slot)
            local f = l and def.accepts and def.accepts[l]
            return not f or f(stack.name)
        end,
    }
end, { id = "capabilities:containers", priority = -100 })

-- ===========================================================================
-- Moving things
-- ===========================================================================
C.transfer = {}

function C.transfer.energy(src, dst, amount)
    if not (src and dst) then return 0 end
    amount = floor(amount or 0)
    if amount <= 0 then return 0 end
    local out = src.extract(amount, true)
    if out <= 0 then return 0 end
    local into = dst.receive(out, true)
    if into <= 0 then return 0 end
    local taken = src.extract(into, false)
    if taken <= 0 then return 0 end
    local accepted = dst.receive(taken, false)
    if accepted < taken then src.receive(taken - accepted, false) end     -- (what did not fit goes back, if the source takes it)
    return accepted
end

function C.transfer.fluid(src, dst, amount, fluid)
    if not (src and dst) then return 0 end
    amount = floor(amount or 0)
    if amount <= 0 then return 0 end
    local out = src.drain(fluid, amount, true)
    if not out or out.amount <= 0 then return 0 end
    local into = dst.fill(out.fluid, out.amount, true)
    if into <= 0 then return 0 end
    local taken = src.drain(out.fluid, into, false)
    if not taken or taken.amount <= 0 then return 0 end
    local accepted = dst.fill(taken.fluid, taken.amount, false)
    if accepted < taken.amount then src.fill(taken.fluid, taken.amount - accepted, false) end
    return accepted, out.fluid
end

-- items: opts = { count = 64, filter = name | "#tag" | function(stack) }  -> how many moved, which item
function C.transfer.item(src, dst, opts)
    if not (src and dst) then return 0 end
    opts = opts or {}
    local want = floor(opts.count or 64)
    if want <= 0 then return 0 end
    local probe = src.extract_item(opts.filter, want, true)
    if not probe or probe.count <= 0 then return 0 end
    local left = dst.insert(probe, true)
    local n = probe.count - left
    if n <= 0 then return 0 end
    local real = src.extract_item(opts.filter, n, false)
    if not real then return 0 end
    local leftover = dst.insert(real, false)
    if leftover > 0 then
        real.count = leftover
        src.insert(real, false)                      -- (put back what did not fit)
    end
    return real.count - leftover, real.name
end

-- the blocks next to `pos` that have the capability: { side = the side OF THE NEIGHBOUR that faces pos, pos, handler, dir = side of pos }
function C.neighbors(pos, cap)
    local x, y, z = xyz(pos)
    local out = {}
    if not x then return out end
    for _, dir in ipairs(C.SIDES) do
        local o = C.OFFSET[dir]
        local np = { x = x + o[1], y = y + o[2], z = z + o[3] }
        local h = C.get(np, cap, C.OPPOSITE[dir])
        if h then out[#out + 1] = { side = C.OPPOSITE[dir], dir = dir, pos = np, handler = h } end
    end
    return out
end

-- Push out of the block at `pos` into its neighbours. opts: rate (energy/fluid, default 100) or count (items, default 8), sides ({"up"}),
-- filter (items), fluid (a fluid name). Returns how much moved in all.
function C.push(pos, cap, opts)
    opts = opts or {}
    local x, y, z = xyz(pos)
    if not x then return 0 end
    local left = opts.rate or opts.count or (cap == "item" and 8 or 100)
    local moved = 0
    local allowed
    if opts.sides then allowed = {} for _, s in ipairs(opts.sides) do allowed[s] = true end end
    for _, n in ipairs(C.neighbors(pos, cap)) do
        if left <= 0 then break end
        if not allowed or allowed[n.dir] then
            local src = C.get({ x = x, y = y, z = z }, cap, n.dir)
            if src then
                local m
                if cap == "energy" then m = C.transfer.energy(src, n.handler, left)
                elseif cap == "fluid" then m = C.transfer.fluid(src, n.handler, left, opts.fluid)
                elseif cap == "item" then m = C.transfer.item(src, n.handler, { count = left, filter = opts.filter })
                elseif opts.transfer then m = opts.transfer(src, n.handler, left) end
                m = m or 0
                moved, left = moved + m, left - m
            end
        end
    end
    return moved
end

-- ---- networks: cables, pipes, conduits -----------------------------------------------------------------------------
C.network = {}

-- Flood out from `start` through blocks that is_conduit(name, pos) says are part of the network. The net holds the conduit blocks and the
-- ENDPOINTS: non-conduit neighbours that have the capability (opts.cap). Cache it yourself and call find again when a block changes.
-- A conduit's own capability is ignored; it only carries.
function C.network.find(start, is_conduit, opts)
    opts = opts or {}
    local cap = opts.cap or "energy"
    local limit = opts.limit or 1024
    local x, y, z = xyz(start)
    local net = { nodes = {}, endpoints = {}, cap = cap, cursor = 0, truncated = false }
    if not x then return net end
    local seen, queue, qi, ends = {}, {}, 1, {}
    local function k(a, b, c) return a .. "," .. b .. "," .. c end
    local function conduit(a, b, c)
        local name = engine.get_block_name(a, b, c)
        if not name or name == "air" then return false end
        local ok, r = pcall(is_conduit, name, { x = a, y = b, z = c })
        return ok and r and true or false
    end
    if conduit(x, y, z) then queue[1] = { x, y, z }; seen[k(x, y, z)] = true end
    while queue[qi] do
        local p = queue[qi]; qi = qi + 1
        net.nodes[#net.nodes + 1] = { x = p[1], y = p[2], z = p[3] }
        if #net.nodes >= limit then net.truncated = true break end
        for _, dir in ipairs(C.SIDES) do
            local o = C.OFFSET[dir]
            local nx, ny, nz = p[1] + o[1], p[2] + o[2], p[3] + o[3]
            local key = k(nx, ny, nz)
            if conduit(nx, ny, nz) then
                if not seen[key] then seen[key] = true; queue[#queue + 1] = { nx, ny, nz } end
            else
                local ek = key .. "|" .. dir
                if not ends[ek] then
                    local h = C.get({ x = nx, y = ny, z = nz }, cap, C.OPPOSITE[dir])
                    if h then ends[ek] = true; net.endpoints[#net.endpoints + 1] = { pos = { x = nx, y = ny, z = nz }, side = C.OPPOSITE[dir], handler = h } end
                end
            end
        end
    end
    return net
end

-- Move up to opts.rate (default 100; items 8) from the endpoints that can give to the ones that can take, shared out evenly and rotating
-- so nobody starves. Handlers are asked fresh each time (the net lists positions; capabilities may have changed). Returns the amount moved.
function C.network.flow(cap, net, opts)
    opts = opts or {}
    local rate = opts.rate or (cap == "item" and 8 or 100)
    local sources, sinks = {}, {}
    for _, e in ipairs(net.endpoints) do
        local h = C.get(e.pos, cap, e.side)
        if h then
            e.handler = h
            local can_give, can_take
            if cap == "energy" then can_give, can_take = h.can_extract(), h.can_receive()
            elseif cap == "fluid" then can_give, can_take = h.can_drain(), (opts.fluid and h.can_fill(opts.fluid)) or h.tanks() > 0
            else can_give, can_take = true, true end
            if can_give then sources[#sources + 1] = e end
            if can_take then sinks[#sinks + 1] = e end
        end
    end
    if #sources == 0 or #sinks == 0 then return 0 end
    net.cursor = (net.cursor or 0) + 1
    local left, moved = rate, 0
    local share = math.ceil(rate / #sinks)
    for pass = 1, 2 do
        for si = 0, #sinks - 1 do
            local sink = sinks[(si + net.cursor) % #sinks + 1]
            for _, src in ipairs(sources) do
                if left <= 0 then break end
                if not (src.pos.x == sink.pos.x and src.pos.y == sink.pos.y and src.pos.z == sink.pos.z) then
                    local want = min(left, pass == 1 and share or left)
                    local m
                    if cap == "energy" then m = C.transfer.energy(src.handler, sink.handler, want)
                    elseif cap == "fluid" then m = C.transfer.fluid(src.handler, sink.handler, want, opts.fluid)
                    elseif cap == "item" then m = C.transfer.item(src.handler, sink.handler, { count = want, filter = opts.filter })
                    elseif opts.transfer then m = opts.transfer(src.handler, sink.handler, want) end
                    m = m or 0
                    moved, left = moved + m, left - m
                end
            end
        end
        if left <= 0 then break end
    end
    return moved
end

return C
