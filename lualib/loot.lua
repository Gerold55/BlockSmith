-- SPDX-License-Identifier: LGPL-2.1-or-later
-- Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
-- loot.lua - what blocks, mobs and chests give you, in one place.
--
-- The short ways (these keep working exactly as before - nothing to migrate):
--
--   engine.register_block("ruby_ore", ..., { drops = "ruby" })                                   -- one item
--   entities.register("mymod:boar", { drops = { { "pork", 1, 3 }, { "leather", 0, 2 } } })       -- { item, fewest, most }
--
-- Little additions, still one line each:
--
--   drops = { { "ruby", 1, 2 }, { "emerald", 1, 1, chance = 0.1 } }          -- a list; each line has its own chance
--   drops = { { "ruby", 1, 1, tool = "pickaxe", min_level = 2 } }            -- only for a good enough tool
--   drops = { { "ruby", 1, 3, bonus = { enchant = "fortune" } } }            -- more with fortune
--   drops = { { "dirt", 1, 1, enchant = "silk_touch", drops_self = true } }  -- see "conditions" below
--
-- Changing what somebody else's block or mob drops, from any mod:
--
--   loot.add_entry("block:iron_ore", { item = "mymod:nugget", count = { 1, 3 }, chance = 0.25 })
--   loot.add_entry("entity:creatures:pig", { item = "mymod:bacon", chance = 0.5 })
--   loot.remove_item("block:gravel", "flint")            -- (also "#tag")
--   loot.set("block:stone", "cobble")                    -- replace the whole thing
--
-- Targets are "block:<name>", "entity:<name>" or the id of a table of your own ("mymod:chests/dungeon").
--
-- Full tables (Minecraft style: pools, weights, rolls) - for chests, fishing, anything:
--
--   loot.register("mymod:chests/dungeon", {
--       pools = {
--           { rolls = { 2, 4 }, entries = {                       -- roll 2 to 4 times, each time pick ONE entry by weight
--               { item = "bread", count = { 1, 3 }, weight = 10 },
--               { item = "iron_ingot", count = { 1, 2 }, weight = 5 },
--               { item = "diamond", weight = 1 },
--               { empty = true, weight = 4 },                      -- nothing
--           } },
--           { entries = { { item = "torch", count = { 2, 6 } } } }, -- a second pool: always some torches
--       },
--   })
--   local stacks = loot.roll("mymod:chests/dungeon", { luck = 1 })      -- { { item = "bread", count = 2 }, ... }
--
-- An entry: item = "name" | "#tag" (one random member) | loot = "other:table" (roll that table too) | empty = true
--   count = 3 | { min, max }       weight = 1       chance = 0.5  or  { base = 0.05, per_level = 0.02, enchant = "looting" }
-- Conditions (all must hold):
--   tool = "pickaxe" (tool type) | "iron_pickaxe" (that item) | "#tag"       not_tool = ...        min_level = 2 (tool level)
--   enchant = "silk_touch" (or { "a", "b" }: any)   no_enchant = "silk_touch"         killer = "player"
--   when = function(ctx) return true end        -- anything else you can think of
-- Bonus: bonus = { enchant = "fortune", per_level = 1 }   adds 0..level*per_level to the count.
-- A pool: rolls (number or { min, max }), bonus_rolls (per luck), mode = "pick" (default for full tables) or "each"
--   (every entry on its own: the default for the short list form), chance, when, entries.
--
-- ctx (what the caller knows): tool, tool_type, tool_level, enchants = { name = level }, luck, killer_is_player, pos,
--   random (a function returning 0..1; default math.random). The engine fills it in when a block is dug or a mob dies.
--
-- Files: loot.load_file("loot.json") with { "mymod:chests/dungeon": { "pools": [ ... ] }, "block:ruby_ore": [ ["ruby", 1, 2] ] }
-- Seeing: loot.describe("block:iron_ore") -> { { item, min, max, chance }... }      /explain block:iron_ore
-- Everything here is a registry kind ("loot"): registry.override / disable / explain work on tables.

local registry = registry or require("registry")
local tags = rawget(_G, "tags") or require("tags")

local loot = {}
local Kind = registry.kind("loot")
registry.allow_namespace("block")
registry.allow_namespace("entity")

local adds = {}            -- target -> list of { op, ..., owner, layer, source, seq }
local seq = 0
local cache = {}           -- target -> normalized table (with the additions applied)

local function invalidate() cache = {} end

-- ---- reading what a mod wrote ------------------------------------------------------------------------------------
local function count_of(v)
    if type(v) == "number" then return { v, v } end
    if type(v) == "table" then return { v[1] or v.min or 1, v[2] or v.max or v[1] or v.min or 1 } end
    return { 1, 1 }
end

-- { "ruby", 1, 3, chance = 0.5 }  or  { item = "ruby", count = {1,3} }  ->  an entry
local function entry_of(e)
    if type(e) == "string" then return { item = e, count = { 1, 1 } } end
    if type(e) ~= "table" then return nil, "an entry is a name, { \"item\", fewest, most } or { item = ..., count = ... }" end
    local out = {}
    for k, v in pairs(e) do if type(k) ~= "number" then out[k] = v end end
    if e[1] ~= nil then
        out.item = e[1]
        out.count = { e[2] or 1, e[3] or e[2] or 1 }
    else
        out.count = count_of(e.count or (e.min and { e.min, e.max }) or 1)
        out.min, out.max = nil, nil
    end
    if out.empty then out.item = nil end
    if not out.item and not out.loot and not out.empty then
        return nil, "an entry needs item = \"name\" (or loot = \"table\", or empty = true)"
    end
    out.weight = out.weight or 1
    return out
end

-- anything a mod can write -> { pools = { { rolls, bonus_rolls, mode, entries } } }
local function normalize(spec)
    if type(spec) == "string" then spec = { { spec } } end
    if type(spec) == "function" then return { fn = spec, pools = {} } end
    if type(spec) ~= "table" then return nil, "a drop is a name, a list of { item, fewest, most } lines, or a table with pools" end
    local pools = {}
    if spec.pools then
        for i, p in ipairs(spec.pools) do
            local entries = {}
            for j, e in ipairs(p.entries or {}) do
                local ne, err = entry_of(e)
                if not ne then return nil, "pool " .. i .. ", entry " .. j .. ": " .. err end
                entries[#entries + 1] = ne
            end
            pools[#pools + 1] = { rolls = count_of(p.rolls or 1), bonus_rolls = p.bonus_rolls or 0,
                                  mode = p.each and "each" or p.mode or "pick", chance = p.chance, when = p.when, entries = entries }
        end
    elseif spec.entries then
        local entries = {}
        for j, e in ipairs(spec.entries) do
            local ne, err = entry_of(e)
            if not ne then return nil, "entry " .. j .. ": " .. err end
            entries[#entries + 1] = ne
        end
        pools[1] = { rolls = count_of(spec.rolls or 1), bonus_rolls = 0, mode = spec.mode or "pick", entries = entries }
    else
        local entries = {}
        for j, e in ipairs(spec) do
            local ne, err = entry_of(e)
            if not ne then return nil, "line " .. j .. ": " .. err end
            entries[#entries + 1] = ne
        end
        pools[1] = { rolls = { 1, 1 }, bonus_rolls = 0, mode = "each", entries = entries }
    end
    return { pools = pools, fn = spec.fn }
end

-- ---- registering --------------------------------------------------------------------------------------------------
function loot.register(id, spec)
    local norm, err = normalize(spec)
    if not norm then error("[Loot] '" .. tostring(id) .. "': " .. tostring(err), 2) end
    Kind.register(id, norm)
    invalidate()
    return id
end

local pending_sets = {}
-- loot.set("block:stone", "cobble"): this target's table, made or replaced
function loot.set(target, spec)
    local norm, err = normalize(spec)
    if not norm then error("[Loot] '" .. tostring(target) .. "': " .. tostring(err), 2) end
    if Kind.exists(target) then
        Kind.override(target, norm)
    elseif registry.loading() and not target:match("^block:") and not target:match("^entity:") then
        -- A table of somebody's own ("creatures:shear/white") that a mod loaded LATER may still register: do not make it now
        -- (that would make their register call fail). Keep this as a change on top of it, and make the table ourselves
        -- once everything has loaded if nobody did.
        Kind.override(target, norm)
        pending_sets[target] = norm
    else
        Kind.register(target, norm, { legacy = true })
    end
    invalidate()
end

local function record(target, op, extra)
    if type(target) ~= "string" or target == "" then error("[Loot] " .. op .. ": a target like \"block:iron_ore\"", 3) end
    local owner, layer = registry.who()
    seq = seq + 1
    adds[target] = adds[target] or {}
    extra.op, extra.owner, extra.layer, extra.source, extra.seq = op, owner, layer, registry.caller_source(), seq
    adds[target][#adds[target] + 1] = extra
    invalidate()
end

-- loot.add_entry("block:iron_ore", { item = "nugget", chance = 0.25 } [, pool_number])
function loot.add_entry(target, entry, pool)
    local ne, err = entry_of(entry)
    if not ne then error("[Loot] add_entry('" .. tostring(target) .. "'): " .. tostring(err), 2) end
    record(target, "add", { entry = ne, pool = pool or 1 })
end

function loot.remove_item(target, item)
    if type(item) ~= "string" then error("[Loot] remove_item(target, item)", 2) end
    record(target, "remove", { item = item })
end

-- ---- tables as they are now (own entries + everyone's additions) ---------------------------------------------------------
-- the table a block or mob has when nobody wrote one: what its own `drops` says
local function default_spec(target)
    local kind, name = target:match("^(%w+):(.+)$")
    if kind == "block" then
        local K = registry.get_kind("block")
        local def = K and K.raw(name)
        if def == nil then return nil end
        if type(def.drops) == "string" then return def.drops ~= "" and { { def.drops } } or { pools = {} } end
        return { { name } }                                   -- drops itself
    elseif kind == "entity" then
        local K = registry.get_kind("entity")
        local def = K and K.raw(name)
        if def == nil then return nil end
        if type(def.drops) == "table" then return def.drops end
        return { pools = {} }
    end
    return nil
end

local function layer_rank(l) return registry.LAYERS[l] or 4 end

local function build(target)
    if cache[target] then return cache[target] end
    local base
    if Kind.has(target) then base = Kind.get(target) end
    if not base and Kind.exists(target) and Kind.is_disabled(target) then
        cache[target] = { pools = {}, disabled = true }
        return cache[target]
    end
    if not base then
        local spec = default_spec(target)
        if spec == nil and not adds[target] then return nil end
        local norm = normalize(spec or { pools = {} })
        base = norm or { pools = {} }
    end
    local t = registry.deep_copy(base)
    local list = adds[target]
    if list then
        local sorted = {}
        for i, a in ipairs(list) do sorted[i] = a end
        table.sort(sorted, function(a, b)
            if layer_rank(a.layer) ~= layer_rank(b.layer) then return layer_rank(a.layer) < layer_rank(b.layer) end
            return a.seq < b.seq
        end)
        for _, a in ipairs(sorted) do
            if a.op == "add" then
                t.pools[a.pool] = t.pools[a.pool] or { rolls = { 1, 1 }, bonus_rolls = 0, mode = "each", entries = {} }
                local p = t.pools[a.pool]
                p.entries[#p.entries + 1] = registry.deep_copy(a.entry)
                p.entries[#p.entries].by = { owner = a.owner, layer = a.layer, source = a.source }
            else
                for _, p in ipairs(t.pools) do
                    local keep = {}
                    for _, e in ipairs(p.entries) do
                        local hit = e.item and (e.item == a.item or (a.item:sub(1, 1) == "#" and tags.matches(e.item, a.item)))
                        if not hit then keep[#keep + 1] = e end
                    end
                    p.entries = keep
                end
            end
        end
    end
    cache[target] = t
    return t
end

function loot.exists(target) return build(target) ~= nil end
function loot.has_changes(target) return adds[target] ~= nil or Kind.exists(target) end

-- ---- rolling ---------------------------------------------------------------------------------------------------------------------
local function level_of(ctx, name)
    return (ctx.enchants and ctx.enchants[name]) or 0
end

local function names(v) if type(v) == "string" then return { v } end return v or {} end

local function tool_matches(spec, ctx)
    if not ctx.tool or ctx.tool == "" then return false end
    if spec:sub(1, 1) == "#" or spec:sub(1, 6) == "group:" then return tags.matches(ctx.tool, spec) end
    return ctx.tool == spec or ctx.tool_type == spec
end

-- an entry that gives a disabled block (registry.disable("block", name)) gives nothing
local function item_disabled(name)
    if type(name) ~= "string" then return false end
    local K = registry.get_kind("block")
    return K ~= nil and K.exists(name) and K.is_disabled(name)
end

local function passes(e, ctx)
    if e.item and item_disabled(e.item) then return false end
    if e.tool and not tool_matches(e.tool, ctx) then return false end
    if e.not_tool and tool_matches(e.not_tool, ctx) then return false end
    if e.min_level and (ctx.tool_level or 0) < e.min_level then return false end
    if e.enchant then
        local ok = false
        for _, n in ipairs(names(e.enchant)) do if level_of(ctx, n) > 0 then ok = true end end
        if not ok then return false end
    end
    if e.no_enchant then
        for _, n in ipairs(names(e.no_enchant)) do if level_of(ctx, n) > 0 then return false end end
    end
    if e.killer == "player" and not ctx.killer_is_player then return false end
    if e.chance ~= nil then
        local c = e.chance
        if type(c) == "table" then c = (c.base or 0) + (c.per_level or 0) * level_of(ctx, c.enchant or "looting") end
        if ctx.random() >= c then return false end
    end
    if e.when and not e.when(ctx) then return false end
    return true
end

local function rint(ctx, lo, hi)
    if hi <= lo then return lo end
    return lo + math.floor(ctx.random() * (hi - lo + 1))
end

local roll_into

local function emit_entry(e, ctx, out, depth)
    if e.empty then return end
    if e.loot then roll_into(e.loot, ctx, out, depth + 1) return end
    local item = e.item
    if item:sub(1, 1) == "#" or item:sub(1, 6) == "group:" then
        local list = tags.expand(item)
        if #list == 0 then return end
        item = list[rint(ctx, 1, #list)]
    end
    local n = rint(ctx, e.count[1], e.count[2])
    if e.bonus then
        local lv = level_of(ctx, e.bonus.enchant or "fortune")
        if lv > 0 then n = n + rint(ctx, 0, lv * (e.bonus.per_level or 1)) end
    end
    if e.drops_self and ctx.block then item = ctx.block end
    if n > 0 then out[#out + 1] = { item = item, count = n } end
end

roll_into = function(target, ctx, out, depth)
    if depth > 8 then
        print("[Loot] '" .. target .. "' includes tables too deep (a loop?) - stopped")
        return
    end
    local t = build(target)
    if not t then return end
    if t.fn then
        local ok, list = pcall(t.fn, ctx)
        if ok and type(list) == "table" then
            for _, s in ipairs(list) do
                local item, n = s.item or s[1] or s.name, s.count or s[2] or 1
                if item then out[#out + 1] = { item = item, count = n } end
            end
        elseif not ok then print("[Loot] the function of '" .. target .. "' failed: " .. tostring(list)) end
    end
    for _, p in ipairs(t.pools) do
        local go = true
        if p.chance and ctx.random() >= p.chance then go = false end
        if go and p.when and not p.when(ctx) then go = false end
        if go then
            local rolls = rint(ctx, p.rolls[1], p.rolls[2]) + math.floor((p.bonus_rolls or 0) * (ctx.luck or 0))
            for _ = 1, rolls do
                if p.mode == "each" then
                    for _, e in ipairs(p.entries) do
                        if passes(e, ctx) then emit_entry(e, ctx, out, depth) end
                    end
                else
                    local ok, total = {}, 0
                    for _, e in ipairs(p.entries) do
                        if passes(e, ctx) then ok[#ok + 1] = e; total = total + (e.weight or 1) end
                    end
                    if total > 0 then
                        local r = ctx.random() * total
                        for _, e in ipairs(ok) do
                            r = r - (e.weight or 1)
                            if r < 0 then emit_entry(e, ctx, out, depth) break end
                        end
                    end
                end
            end
        end
    end
end

-- loot.roll(target, ctx) -> { { item, count }, ... } (the same item merged), or nil when nothing is known about the target
function loot.roll(target, ctx)
    ctx = ctx or {}
    ctx.random = ctx.random or math.random
    local out = {}
    if not build(target) then return nil end
    roll_into(target, ctx, out, 0)
    local merged, order = {}, {}
    for _, s in ipairs(out) do
        if merged[s.item] then merged[s.item] = merged[s.item] + s.count
        else merged[s.item] = s.count; order[#order + 1] = s.item end
    end
    local res = {}
    for _, item in ipairs(order) do res[#res + 1] = { item = item, count = merged[item] } end
    return res
end

-- loot.fill(x, y, z, target [, opts]) -> how many stacks were stored, or nil when the target is unknown / there is no container there
-- Fills the container block at x,y,z (containers.lua; a chest, barrel...) from a loot table, the way a dungeon chest is filled:
-- the stacks go into random free slots of the list. opts: list = "main", ctx = (extra roll context, e.g. { luck = 1 }),
-- random = function (default math.random; give your own seeded one to make a chest the same every time).
-- Needs the world (it writes block data), so call it from a running game or a structure marker, not from a world generator.
function loot.fill(x, y, z, target, opts)
    opts = opts or {}
    local ok, containers = pcall(require, "containers")
    if not ok then return nil end
    local ctx = opts.ctx or {}
    ctx.random = ctx.random or opts.random or math.random
    local stacks = loot.roll(target, ctx)
    if not stacks then return nil end
    local rnd = ctx.random
    local c = containers.at(x, y, z)
    local list = opts.list or "main"
    local n = c:size(list)
    if n == 0 then
        -- a container block that was just placed by a script has no slots yet: make them from its definition
        local def = containers.defs and engine.get_block_name and containers.defs[engine.get_block_name(math.floor(x), math.floor(y), math.floor(z))]
        local want = def and def.lists and def.lists[list]
        if type(want) == "number" and want > 0 then c:resize(list, want); n = c:size(list) end
    end
    if n == 0 then return nil end
    local free = {}
    for i = 1, n do if not c:stack(list, i) then free[#free + 1] = i end end
    local stored = 0
    for _, s in ipairs(stacks) do
        -- a stack bigger than one slot is split
        local left, per = s.count, containers.max_stack(s.item)
        while left > 0 and #free > 0 do
            local k = math.min(left, per)
            local at = table.remove(free, rnd(1, #free))
            c:set_stack(list, at, s.item, k)
            left = left - k; stored = stored + 1
        end
    end
    return stored
end

-- loot.fish([opts]) -> { { item, count }, ... } or nil: what a fishing line pulls out. Fishing is three tables the game registers,
-- loot.fishing .. "/fish", "/junk" and "/treasure" (default loot.fishing = "gameplay:fishing"); like Java Edition the kind is picked
-- first (fish 85, junk 10, treasure 5; luck_of_the_sea / opts.luck moves 1 point of chance from junk to treasure per level), then
-- the item inside that table by weight. opts: luck = 0, ctx = (extra roll context), random.
-- This is only the catch: the rod, the bobber and the bite are the game's (call this when the bite happens).
loot.fishing = "gameplay:fishing"
function loot.fish(opts)
    opts = opts or {}
    local rnd = opts.random or math.random
    local luck = opts.luck or 0
    local fish, junk, treasure = 85 - luck * 1.0, math.max(0, 10 - luck * 2.0), 5 + luck * 2.0
    fish = math.max(0, fish)
    local total = fish + junk + treasure
    local r = rnd() * total
    local kind = r < fish and "fish" or (r < fish + junk and "junk" or "treasure")
    local ctx = opts.ctx or {}
    ctx.random = ctx.random or rnd
    ctx.luck = luck
    local stacks = loot.roll(loot.fishing .. "/" .. kind, ctx)
    if not stacks then
        for _, k in ipairs({ "fish", "junk", "treasure" }) do   -- a game without one of the tables still gets a catch
            stacks = loot.roll(loot.fishing .. "/" .. k, ctx)
            if stacks then break end
        end
    end
    return stacks
end

-- loot.describe(target) -> { { item, min, max, chance, weight, note }... }  what can come out (for a recipe book or tooltip)
function loot.describe(target)
    local t = build(target)
    if not t then return nil end
    local out = {}
    for _, p in ipairs(t.pools) do
        local total = 0
        for _, e in ipairs(p.entries) do total = total + (e.weight or 1) end
        for _, e in ipairs(p.entries) do
            if (e.item or e.loot) and not item_disabled(e.item) then
                local chance = type(e.chance) == "number" and e.chance or (e.chance and (e.chance.base or 0)) or 1
                if p.mode == "pick" and total > 0 then chance = chance * (e.weight or 1) / total end
                local note = {}
                if e.tool then note[#note + 1] = "with " .. e.tool end
                if e.enchant then note[#note + 1] = "needs " .. table.concat(names(e.enchant), "/") end
                if e.bonus then note[#note + 1] = "more with " .. (e.bonus.enchant or "fortune") end
                out[#out + 1] = { item = e.item or ("loot " .. e.loot), min = e.count[1], max = e.count[2], chance = chance,
                                  note = #note > 0 and table.concat(note, ", ") or nil, by = e.by }
            end
        end
    end
    return out
end

function loot.targets()
    local seen, out = {}, {}
    for _, id in ipairs(Kind.list({ include_disabled = true })) do seen[id] = true end
    for t in pairs(adds) do seen[t] = true end
    for t in pairs(seen) do out[#out + 1] = t end
    table.sort(out)
    return out
end


-- loot.where(item) -> { target, ... }   every loot table that can give this item (a recipe book's "where do I find it")
function loot.where(item)
    local out = {}
    for _, t in ipairs(loot.targets()) do
        local rows = loot.describe(t)
        for _, r in ipairs(rows or {}) do
            if r.item == item then out[#out + 1] = t; break end
        end
    end
    return out
end

local function pct(c) c = c * 100; return (c >= 10 or c == math.floor(c)) and string.format("%d%%", math.floor(c + 0.5)) or string.format("%.1f%%", c) end

-- loot.browse(query) -> { lines }   text for a chat or a console. query: nil/"" = the list of tables, "item:<name>" = where an
-- item comes from, anything else = the tables whose name contains it (exactly one match shows what it drops).
function loot.browse(query)
    query = tostring(query or ""):lower()
    local lines = {}
    local function show(t)
        lines[#lines + 1] = t .. ":"
        local rows = loot.describe(t) or {}
        if #rows == 0 then lines[#lines + 1] = "  (nothing)" end
        for _, r in ipairs(rows) do
            local n = r.min == r.max and tostring(r.min) or (r.min .. "-" .. r.max)
            lines[#lines + 1] = string.format("  %s x%s  %s%s", r.item, n, pct(r.chance), r.note and ("  (" .. r.note .. ")") or "")
        end
    end
    local item = query:match("^item:(.+)$")
    if item then
        local where = loot.where(item)
        if #where == 0 then return { "Nothing drops '" .. item .. "'." } end
        lines[#lines + 1] = "'" .. item .. "' comes from: " .. table.concat(where, ", ")
        return lines
    end
    local found = {}
    for _, t in ipairs(loot.targets()) do
        if query == "" or t:lower():find(query, 1, true) then found[#found + 1] = t end
    end
    if #found == 0 then return { "No loot table matches '" .. query .. "'." } end
    local exact
    for _, t in ipairs(found) do if t:lower() == query then exact = t end end
    if exact or #found == 1 then show(exact or found[1]); return lines end
    lines[#lines + 1] = #found .. " loot tables (/loot <name> shows one, /loot item:<item> finds where an item comes from):"
    for _, t in ipairs(found) do lines[#lines + 1] = "  " .. t end
    return lines
end

-- ---- data ------------------------------------------------------------------------------------------------------------------------
function loot.load(t, label)
    if type(t) ~= "table" then error("[Loot] load: expected a table (" .. tostring(label) .. ")", 2) end
    local keys = {}
    for k in pairs(t) do keys[#keys + 1] = k end
    table.sort(keys)
    for _, id in ipairs(keys) do
        if id:match("^block:") or id:match("^entity:") then loot.set(id, t[id]) else loot.register(id, t[id]) end
    end
end

function loot.load_file(path)
    local ok, json = pcall(require, "json")
    if not ok or not engine.read_mod_file then error("[Loot] load_file: json support is missing", 2) end
    local text, why = engine.read_mod_file(path)
    if not text then error("[Loot] load_file(" .. tostring(path) .. "): " .. tostring(why or "file not found"), 2) end
    local t, err = json.decode(text)
    if type(t) ~= "table" then error("[Loot] load_file(" .. path .. "): " .. tostring(err or "not a JSON object"), 2) end
    loot.load(t, path)
end

-- ---- blocks and mobs say what they drop -----------------------------------------------------------------------------------------
-- A block registered with drops = { ... } (a list or a table with pools) gets a loot table; the engine itself gets
-- drops = "" for it (it only understands one name) and the digging code asks this module first.
if rawget(engine, "register_block") and not loot._wrapped_blocks then
    loot._wrapped_blocks = true
    local previous = engine.register_block
    engine.register_block = function(name, r, g, b, tex, overlay, props)
        if type(props) == "table" and type(props.drops) == "table" then
            local c = {}
            for k, v in pairs(props) do c[k] = v end
            local norm, err = normalize(props.drops)
            if norm then
                pcall(loot.set, "block:" .. name, props.drops)
                c.drops = ""
            else
                print("[Loot] block '" .. name .. "': drops - " .. tostring(err) .. " (using the block itself)")
                c.drops = nil
            end
            props = c
        end
        return previous(name, r, g, b, tex, overlay, props)
    end
end

Kind.on_register(invalidate, false)
registry.on_change(invalidate)
registry.on_mods_loaded(function()
    for target, norm in pairs(pending_sets) do
        if not Kind.exists(target) then Kind.register(target, norm, { legacy = true }) end
    end
    pending_sets = {}
    invalidate()
end)
for _, kname in ipairs({ "block", "entity" }) do
    local K = registry.get_kind(kname)
    if K then K.on_register(invalidate, false) end
end

-- ---- what the engine asks -------------------------------------------------------------------------------------------------------
local function tool_info(name)
    local info = { tool = name }
    if name and name ~= "" and rawget(_G, "tools") and type(tools.get) == "function" then
        local ok, d = pcall(tools.get, name)
        if ok and d then info.tool_type, info.tool_level = d.type, d.level end
    end
    return info
end

local function current_enchants()
    if rawget(_G, "enchantments") and rawget(_G, "hotbar") and type(hotbar.get_active_slot) == "function" and type(enchantments.of) == "function" then
        local ok, slot = pcall(hotbar.get_active_slot)
        if ok and slot then
            local ok2, e = pcall(enchantments.of, slot)
            if ok2 and type(e) == "table" then return e end
        end
    end
    return {}
end

-- a block was dug (called by the engine's digging code before it drops the block's own item)
-- returns { { name, count }, ... } when this module has something to say, nil to let the engine do its usual
function loot._block_drops(x, y, z, block, meta, tool)
    -- a disabled block (registry.disable("block", name)) drops nothing, and neither does one whose `drops` item is disabled
    if item_disabled(block) then return {} end
    local K = registry.get_kind("block")
    local def = K and K.exists(block) and K.get(block)
    if type(def) == "table" and type(def.drops) == "string" and item_disabled(def.drops) then return {} end
    local target = "block:" .. block
    if not loot.has_changes(target) then return nil end
    local ctx = tool_info(tool)
    ctx.enchants = current_enchants()
    ctx.luck = ctx.enchants.fortune or 0
    ctx.block, ctx.pos, ctx.meta = block, { x = x, y = y, z = z }, meta
    local stacks = loot.roll(target, ctx)
    if not stacks then return nil end
    local out = {}
    for i, s in ipairs(stacks) do out[i] = { s.item, s.count } end
    return out
end

-- a mob died (called by the entities code): same idea. killer = a player's name or ""
function loot._entity_drops(kind, id, killer)
    local target = "entity:" .. kind
    if not loot.has_changes(target) and not loot.exists(target) then return nil end
    local ctx = { killer_is_player = killer ~= nil and killer ~= "" }
    ctx.enchants = ctx.killer_is_player and current_enchants() or {}
    ctx.luck = ctx.enchants.looting or 0
    local stacks = loot.roll(target, ctx)
    if not stacks then return nil end
    local out = {}
    for i, s in ipairs(stacks) do out[i] = { s.item, s.count } end
    return out
end

_G.loot = loot
return loot
