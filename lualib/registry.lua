-- SPDX-License-Identifier: LGPL-2.1-or-later
-- Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
-- registry.lua - one way to register, find and list anything a mod adds.
--
--   local items = registry.kind("example:item")        -- a registry for one kind of thing (made once, shared by every mod)
--   items.register("mymod:ruby", { title = "Ruby" })    -- add: ids are  namespace:name , the namespace is your mod's name
--   items.get("mymod:ruby")       -> a COPY of the definition (change things with override, not by editing the copy)
--   items.has(id)   items.count()   items.list()   items.list({ owner = "mymod" })   items.list(function(id, def) return ... end)
--   items.on_register(function(id, def, info) end)     -- called for every thing registered now and later
--   items.owner(id)               -> { owner = "mymod", layer = "mod", source = "mymod/init.lua:12", order = 7 }
--   items.alias("mymod:old_name", "mymod:ruby")         -- the old id keeps working
--
-- Who is registering is worked out for you: the mod whose file is running. Every entry remembers its mod, its
-- layer (base, game or mod) and the file:line of the register call, so a mistake or a clash names the culprit.
--
-- Rules
--   * New kinds are strict: `ruby` is refused, `mymod:ruby` is accepted (the error suggests the fix).
--   * Kinds the engine already had (blocks, items, entities) are "legacy": plain names like `log_oak` still work.
--   * Registering an id twice is an error naming both mods; pass { override = true } to replace on purpose.
--   * A mod's own namespace is its folder name. Registering under someone else's namespace prints a warning once.
--
-- The `mods` table answers "what is installed":
--   mods.list()  mods.get("farming")  mods.loaded("farming")  mods.version("base")  mods.current()
--   mods.check("base >= 1.2")  -> true / false      (the same version tests mod.conf's `depends` understands)
--
-- Moments
--   registry.on_mods_loaded(fn)   fn() runs once, after EVERY mod has run. Use it to change things registered by mods
--                                 that load after yours (a global mod loads before the game's mods).
--   registry.loading()            true until that moment
--   registry.deprecated("old_call", "new_call")   prints "mod X (file:line) uses old_call, use new_call" once per place
--
-- The base API's own version is registry.version. mods/base/mod.conf carries the same number.

local registry = {}
registry.version = "1.0.0"

local kinds = {}              -- name -> kind object
registry._change_listeners = {}  -- fn(kind, id): something was overridden (other modules keep their caches fresh with it)
function registry.on_change(fn) registry._change_listeners[#registry._change_listeners + 1] = fn end
local kind_order = {}
local load_fns = {}           -- on_mods_loaded callbacks
local is_loading = true
local warned = {}             -- messages already printed
local order_counter = 0

-- ---- small helpers ---------------------------------------------------------------------------------------
-- Something is wrong but the game can carry on: print it AND show it on the mod loading screen (engine.report_load_problem)
function registry.report_problem(source, text)
    print("[" .. tostring(source) .. "] " .. tostring(text))
    local report = rawget(engine or {}, "report_load_problem")
    if report then pcall(report, tostring(source), tostring(text)) end
end

local function warn_once(key, text)
    if warned[key] then return end
    warned[key] = true
    registry.report_problem("Registry", text)
end

local function deep_copy(v, seen)
    if type(v) ~= "table" then return v end
    seen = seen or {}
    if seen[v] then return seen[v] end
    local out = {}
    seen[v] = out
    for k, x in pairs(v) do out[deep_copy(k, seen)] = deep_copy(x, seen) end
    return out
end
registry.deep_copy = deep_copy
function registry._order() return order_counter end

local function levenshtein(a, b)
    if a == b then return 0 end
    local la, lb = #a, #b
    if la == 0 then return lb end
    if lb == 0 then return la end
    local prev, cur = {}, {}
    for j = 0, lb do prev[j] = j end
    for i = 1, la do
        cur[0] = i
        local ca = a:byte(i)
        for j = 1, lb do
            local cost = (ca == b:byte(j)) and 0 or 1
            cur[j] = math.min(prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + cost)
        end
        prev, cur = cur, prev
    end
    return prev[lb]
end

-- "did you mean ...?" : the closest ids in a table of id -> something
local function suggest(id, pool, limit)
    local scored = {}
    local base = tostring(id):match(":(.*)$") or tostring(id)
    for other in pairs(pool) do
        local o = tostring(other):match(":(.*)$") or tostring(other)
        local limit_d = math.max(2, math.floor(#base / 3))
        local d = (math.abs(#o - #base) > limit_d and math.abs(#tostring(other) - #tostring(id)) > limit_d) and (limit_d + 1) or math.min(levenshtein(tostring(id), tostring(other)), levenshtein(base, o))
        if d <= math.max(2, math.floor(#base / 3)) then scored[#scored + 1] = { other, d } end
    end
    table.sort(scored, function(a, b) if a[2] ~= b[2] then return a[2] < b[2] end return a[1] < b[1] end)
    local out = {}
    for i = 1, math.min(limit or 3, #scored) do out[i] = scored[i][1] end
    return out
end
registry.suggest = suggest

-- file:line of whoever called us (the first frame outside this file)
local function caller_source()
    if not (debug and debug.getinfo) then            -- sandboxed: no line numbers, but the mod is known
        local m = g_CurrentModPath and tostring(g_CurrentModPath):gsub("\\", "/"):match("([^/]+/[^/]+)$")
        return m or "?"
    end
    for level = 3, 12 do
        local ok, info = pcall(debug.getinfo, level, "Sl")
        if not ok or not info then break end
        if not info.short_src and not info.source then break end
        local src = info.short_src or info.source or "?"
        if not (src:find("registry.lua", 1, true) or src:find("tags.lua", 1, true) or src:find("events.lua", 1, true)
                or src:find("loot.lua", 1, true) or src:find("recipes.lua", 1, true)) then
            src = src:gsub("\\", "/")
            local short = src:match("([^/]+/[^/]+)$") or src
            return short .. ":" .. tostring(info.currentline or 0)
        end
    end
    return "?"
end
registry.caller_source = caller_source

-- ---- mods ------------------------------------------------------------------------------------------------
local mods = {}
local mod_cache, mod_by_name

local function load_mods()
    if mod_cache then return end
    mod_cache, mod_by_name = {}, {}
    local list = (engine and engine._mod_info and engine._mod_info()) or {}
    for _, m in ipairs(list) do
        mod_cache[#mod_cache + 1] = m
        mod_by_name[m.name] = m
    end
    for _, m in ipairs(list) do          -- a mod that replaces others answers to their names too
        for old in tostring(m.replaces or ""):gmatch("[^%s,]+") do mod_by_name[old] = mod_by_name[old] or m end
    end
end

function mods.list() load_mods(); return mod_cache end
function mods.get(name) load_mods(); return mod_by_name[name] end
function mods.loaded(name) load_mods(); return mod_by_name[name] ~= nil end
-- mods.problems(name) -> { "depends on X, which isn't installed", ... } as the engine found them when the mods were put in order;
-- nil when this game has not loaded that mod (the Mods screen then works the problems out from mod.conf itself)
function mods.problems(name)
    local m = mods.get(name)
    if not m then return nil end
    local out = {}
    for _, p in ipairs(m.problems or {}) do out[#out + 1] = p end
    return out
end
function mods.version(name) local m = mods.get(name); return m and m.version or nil end

local function version_parts(v)
    local out = {}
    for part in tostring(v or ""):gmatch("[^%.]+") do out[#out + 1] = part end
    while #out > 0 and (out[#out] == "0" or out[#out] == "") do out[#out] = nil end
    return out
end

function mods.compare(a, b)
    local pa, pb = version_parts(a), version_parts(b)
    for i = 1, math.max(#pa, #pb) do
        local x, y = pa[i] or "0", pb[i] or "0"
        local nx, ny = tonumber(x), tonumber(y)
        local c
        if nx and ny then c = nx < ny and -1 or (nx > ny and 1 or 0)
        else c = x < y and -1 or (x > y and 1 or 0) end
        if c ~= 0 then return c end
    end
    return 0
end

local function satisfies(have, constraint)
    local toks = {}
    for t in tostring(constraint or ""):gmatch("%S+") do toks[#toks + 1] = t end
    local i = 1
    while i <= #toks do
        local op, ver = toks[i]:match("^([<>=]+)(.*)$")
        if not op then op, ver = "=", toks[i] end
        if ver == "" then i = i + 1; ver = toks[i] end
        if ver then
            local c = mods.compare(have, ver)
            local ok = (op == ">=" and c >= 0) or (op == "<=" and c <= 0) or (op == ">" and c > 0)
                or (op == "<" and c < 0) or ((op == "=" or op == "==") and c == 0)
            if not ok then return false end
        end
        i = i + 1
    end
    return true
end

-- mods.check("base >= 1.2")  /  mods.check("farming")  (installed at all?)
function mods.check(spec)
    local name, rest = tostring(spec):match("^%s*([%w_%-]+)%s*(.*)$")
    if not name then return false end
    local m = mods.get(name)
    if not m then return false end
    if rest == "" then return true end
    return m.version ~= "" and satisfies(m.version, rest)
end

local function current_mod_name()
    local path = g_CurrentModPath
    if type(path) ~= "string" or path == "" then return nil end
    path = path:gsub("\\", "/"):gsub("/+$", "")
    return path:match("([^/]+)$")
end

function mods.current() return current_mod_name() end

-- who is running right now: owner name + layer
local forced_who = nil     -- {owner, layer} while a mod's on_mods_loaded callback runs
local function who()
    if forced_who then return forced_who[1], forced_who[2] end
    if not is_loading then return "(runtime)", "mod" end
    local name = current_mod_name()
    if not name then return "engine", "engine" end
    local m = mods.get(name)
    if m then return name, m.layer end
    local path = tostring(g_CurrentModPath):gsub("\\", "/")
    return name, path:find("/games/", 1, true) and "game" or "mod"
end
registry.who = who

registry.LAYERS = { engine = 1, base = 2, game = 3, mod = 4, world = 5 }

-- ---- kinds -----------------------------------------------------------------------------------------------
local Kind = {}

local function split_id(id)
    local ns, name = tostring(id):match("^([%w_%-]+):([%w_%-%./]+)$")
    return ns, name
end
registry.split_id = split_id

-- registry.kind("item", { legacy = true, validate = function(def, id) return nil or "what is wrong" end })
function registry.kind(name, opts)
    assert(type(name) == "string" and name ~= "", "registry.kind(name): name must be a string")
    if kinds[name] then return kinds[name] end
    opts = opts or {}
    local entries = {}        -- id -> { id, def, owner, layer, source, order, history }
    local aliases = {}        -- old id -> new id
    local listeners = {}
    local K = { name = name, legacy = opts.legacy and true or false }

    local function resolve(id)
        local seen = 0
        while aliases[id] and seen < 8 do id = aliases[id]; seen = seen + 1 end
        return id
    end

    -- overrides are kept per id (see the override calls below)
    local patches = {}        -- id -> list of patch records
    local cache = {}          -- id -> { def, prov, disabled, disabled_by }
    local seq = 0

    local function invalidate() cache = {} end

    local function fail(msg)
        error("[Registry] " .. name .. ": " .. msg, 3)
    end

    function K.register(id, def, o)
        o = o or {}
        if type(id) ~= "string" or id == "" then fail("register(id, def): id must be a non-empty string, got " .. type(id)) end
        if type(def) ~= "table" then fail("register('" .. id .. "', def): def must be a table, got " .. type(def)) end
        local owner, layer = who()
        local ns, short = split_id(id)
        if not ns then
            if not (K.legacy or o.legacy) then
                local hint = owner ~= "engine" and owner ~= "(runtime)" and (owner .. ":" .. id) or ("mymod:" .. id)
                fail("'" .. id .. "' needs a namespace: use '" .. hint .. "' (ids look like  mymod:thing )")
            end
        elseif not o.mirror and owner ~= ns and owner ~= "engine" and owner ~= "(runtime)" and layer ~= "base"
            and not (registry._namespaces and registry._namespaces[ns]) then
            warn_once("ns:" .. owner .. ":" .. ns, "mod '" .. owner .. "' registers ids in the '" .. ns ..
                "' namespace (" .. id .. "). Use your own mod's name as namespace so ids stay unique, " ..
                "or call registry.allow_namespace('" .. ns .. "') if this is on purpose.")
        end
        if opts.validate then
            local bad = opts.validate(def, id)
            if bad then fail("register('" .. id .. "'): " .. tostring(bad) .. "  (" .. caller_source() .. ")") end
        end
        local source = caller_source()
        order_counter = order_counter + 1
        local prev = entries[id]
        if prev and not o.override and not o.mirror then
            fail("'" .. id .. "' is already registered by mod '" .. prev.owner .. "' at " .. prev.source ..
                 ". " .. owner .. " (" .. source .. ") tried to register it again. " ..
                 "Use the override call to change it, or { override = true } to replace it.")
        end
        local entry = { id = id, def = def, owner = owner, layer = layer, source = source, order = order_counter,
                        history = prev and prev.history or {}, mirror = o.mirror and true or nil }
        entry.history[#entry.history + 1] = { owner = owner, layer = layer, source = source, action = prev and "replace" or "register" }
        entries[id] = entry
        invalidate()
        for _, fn in ipairs(listeners) do
            local ok, err = pcall(fn, id, def, K.owner(id))
            if not ok then print("[Registry] " .. name .. ".on_register listener failed for " .. id .. ": " .. tostring(err)) end
        end
        return id
    end

    -- ---- patches (overrides): kept per id, applied in layer order -------------------------------------
    -- resolved definition: the registered one with every patch applied, lowest layer first.
    -- prov[field] = { by = {owner,layer,source,action}, history = {...}, final = bool }
    local function resolved(id)
        id = resolve(id)
        if cache[id] then return cache[id] end
        local e = entries[id]
        local def = e and deep_copy(e.def) or {}
        local prov = {}
        if e then
            for f in pairs(def) do
                prov[f] = { by = { owner = e.owner, layer = e.layer, source = e.source, action = "register" }, history = {} }
            end
        end
        local out = { def = def, prov = prov, disabled = false, disabled_by = nil, exists = e ~= nil }
        local list = patches[id]
        if list and #list > 0 then
            local sorted = {}
            for i, p in ipairs(list) do sorted[i] = p end
            table.sort(sorted, function(x, y)
                local lx, ly = registry.LAYERS[x.layer] or 4, registry.LAYERS[y.layer] or 4
                if lx ~= ly then return lx < ly end
                return x.seq < y.seq
            end)
            local function set_field(f, v, p)
                local pr = prov[f]
                if pr and pr.final and pr.by.owner ~= p.owner then
                    warn_once("final:" .. name .. id .. f .. p.owner, "mod '" .. p.owner .. "' (" .. p.source .. ") tried to change " ..
                        id .. "." .. f .. ", but mod '" .. pr.by.owner .. "' (" .. pr.by.source .. ") marked it final. Ignored.")
                    return
                end
                if pr and pr.by.action ~= "register" and pr.by.layer == p.layer and pr.by.owner ~= p.owner then
                    warn_once("clash:" .. name .. id .. f .. pr.by.owner .. p.owner, "mods '" .. pr.by.owner .. "' (" .. pr.by.source ..
                        ") and '" .. p.owner .. "' (" .. p.source .. ") both change " .. id .. "." .. f ..
                        "; '" .. p.owner .. "' loads later and wins. Use mod.conf depends to choose, or mark one final.")
                end
                local hist = pr and pr.history or {}
                if pr then hist[#hist + 1] = { by = pr.by, value = def[f] } end
                if v == registry.REMOVE then def[f] = nil
                elseif p.merge and type(v) == "table" and type(def[f]) == "table" then
                    local merged = deep_copy(def[f])
                    for k, x in pairs(v) do merged[k] = deep_copy(x) end
                    def[f] = merged
                else def[f] = deep_copy(v) end
                prov[f] = { by = { owner = p.owner, layer = p.layer, source = p.source, action = p.op },
                            history = hist, final = (p.final == true) or (type(p.final) == "table" and (p.final[f] or (function() for _, x in ipairs(p.final) do if x == f then return true end end end)())) or nil }
            end
            for _, p in ipairs(sorted) do
                if p.op == "set" then
                    local keys = {}
                    for f in pairs(p.fields) do keys[#keys + 1] = f end
                    table.sort(keys, function(x, y) return tostring(x) < tostring(y) end)
                    for _, f in ipairs(keys) do set_field(f, p.fields[f], p) end
                elseif p.op == "wrap" then
                    local original = def[p.field]
                    local fn = p.fn
                    local inner = type(original) == "function" and original or function() end
                    local hist = prov[p.field] and prov[p.field].history or {}
                    if prov[p.field] then hist[#hist + 1] = { by = prov[p.field].by, value = original } end
                    def[p.field] = function(...) return fn(inner, ...) end
                    prov[p.field] = { by = { owner = p.owner, layer = p.layer, source = p.source, action = "wrap" }, history = hist }
                elseif p.op == "disable" then
                    out.disabled, out.disabled_by = true, { owner = p.owner, layer = p.layer, source = p.source }
                elseif p.op == "enable" then
                    out.disabled, out.disabled_by = false, nil
                end
            end
        end
        cache[id] = out
        return out
    end

    function K.exists(id) return entries[resolve(id)] ~= nil end

    function K.has(id)
        id = resolve(id)
        return entries[id] ~= nil and not resolved(id).disabled
    end

    function K.is_disabled(id) return resolved(id).disabled end

    -- a copy of the finished definition (every override applied): nobody can change it by accident
    function K.get(id)
        id = resolve(id)
        if not entries[id] then return nil end
        local r = resolved(id)
        if r.disabled then return nil end
        return deep_copy(r.def)
    end

    -- the definition as the mod registered it, before any override
    function K.original(id)
        local e = entries[resolve(id)]
        return e and deep_copy(e.def) or nil
    end

    -- the finished table itself (for the engine side; mods should use get)
    function K.raw(id)
        id = resolve(id)
        if not entries[id] then return nil end
        return resolved(id).def
    end

    -- like get, but an unknown id is an error with suggestions
    function K.require(id)
        local e = entries[resolve(id)]
        if e and K.has(id) then return K.get(id) end
        local msg = "unknown " .. name .. " '" .. tostring(id) .. "'"
        local near = suggest(id, entries)
        if #near > 0 then msg = msg .. " - did you mean " .. table.concat(near, ", ") .. "?" end
        msg = msg .. " (is the mod that registers it loaded before this one? add it to depends in mod.conf)"
        error("[Registry] " .. msg, 2)
    end

    function K.owner(id)
        local e = entries[resolve(id)]
        if not e then return nil end
        return { owner = e.owner, layer = e.layer, source = e.source, order = e.order }
    end

    function K.history(id)
        local e = entries[resolve(id)]
        return e and deep_copy(e.history) or {}
    end

    function K.count() local n = 0; for _ in pairs(entries) do n = n + 1 end; return n end

    function K.list(filter)
        local out = {}
        local with_disabled = type(filter) == "table" and filter.include_disabled
        for id, e in pairs(entries) do
            local keep = with_disabled or not resolved(id).disabled
            if not keep then
                -- disabled: left out
            elseif type(filter) == "function" then
                keep = filter(id, resolved(id).def) and true or false
            elseif type(filter) == "table" then
                if filter.owner and e.owner ~= filter.owner then keep = false end
                if filter.layer and e.layer ~= filter.layer then keep = false end
                if filter.namespace and (split_id(id)) ~= filter.namespace then keep = false end
                if filter.prefix and id:sub(1, #filter.prefix) ~= filter.prefix then keep = false end
            end
            if keep then out[#out + 1] = id end
        end
        table.sort(out)
        return out
    end

    -- fn(id, def, info) for everything registered so far (unless replay == false) and everything after
    function K.on_register(fn, replay)
        assert(type(fn) == "function", "on_register(fn): fn must be a function")
        listeners[#listeners + 1] = fn
        if replay ~= false then
            local ids = K.list()
            table.sort(ids, function(a, b) return entries[a].order < entries[b].order end)
            for _, id in ipairs(ids) do
                local ok, err = pcall(fn, id, entries[id].def, K.owner(id))
                if not ok then print("[Registry] " .. name .. ".on_register listener failed for " .. id .. ": " .. tostring(err)) end
            end
        end
    end

    -- ---- the override calls --------------------------------------------------------------------------
    local function add_patch(id, rec)
        id = resolve(id)
        rec.owner, rec.layer = who()
        if rec.layer_override then rec.layer = rec.layer_override end
        rec.source = registry._forced_source or caller_source()
        seq = seq + 1
        rec.seq = seq
        patches[id] = patches[id] or {}
        patches[id][#patches[id] + 1] = rec
        invalidate()
        for _, fn in ipairs(registry._change_listeners) do pcall(fn, K.name, id) end
        if not is_loading then registry._apply_one(K, id) end
    end

    -- K.override(id, { field = value, ... }, { final = true | {"field"}, merge = true })
    function K.override(id, fields, o)
        if type(id) ~= "string" then error("[Registry] " .. name .. ".override(id, fields): id must be a string", 2) end
        if type(fields) ~= "table" then error("[Registry] " .. name .. ".override('" .. id .. "', fields): fields must be a table", 2) end
        o = o or {}
        add_patch(id, { op = "set", fields = fields, final = o.final, merge = o.merge, layer_override = o.layer })
    end

    -- K.wrap(id, "on_open", function(original, ...) return original(...) end)
    function K.wrap(id, field, fn)
        if type(field) ~= "string" or type(fn) ~= "function" then
            error("[Registry] " .. name .. ".wrap(id, field, fn): a field name and a function(original, ...)", 2)
        end
        add_patch(id, { op = "wrap", field = field, fn = fn })
    end

    function K.disable(id) add_patch(id, { op = "disable" }) end
    function K.enable(id) add_patch(id, { op = "enable" }) end

    -- what happened to this id, layer by layer
    function K.explain(id)
        id = resolve(id)
        local e = entries[id]
        local r = resolved(id)
        local out = { kind = name, id = id, exists = e ~= nil, disabled = r.disabled, disabled_by = r.disabled_by,
                      registered_by = e and { owner = e.owner, layer = e.layer, source = e.source } or nil, fields = {}, patches = {} }
        for f, pr in pairs(r.prov) do
            out.fields[f] = { value = r.def[f], by = pr.by, history = pr.history, final = pr.final }
        end
        for _, p in ipairs(patches[id] or {}) do
            out.patches[#out.patches + 1] = { op = p.op, owner = p.owner, layer = p.layer, source = p.source,
                field = p.field, fields = p.fields and (function() local l = {} for f in pairs(p.fields) do l[#l + 1] = f end table.sort(l) return l end)() or nil,
                final = p.final }
        end
        return out
    end

    function K.patched_ids()
        local out = {}
        for id in pairs(patches) do out[#out + 1] = id end
        table.sort(out)
        return out
    end

    function K.patch_count(id) return #(patches[resolve(id)] or {}) end
    function K.set_adapter(adapter) K._adapter = adapter end

    function K.alias(old, new)
        assert(type(old) == "string" and type(new) == "string", "alias(old, new): two ids")
        aliases[old] = new
    end

    -- used by the override layer (tasks after this one) - kept here so every kind has the same shape
    K._entries = entries
    K._aliases = aliases
    K._resolved = resolved
    K._patches = patches
    K._invalidate = invalidate

    kinds[name] = K
    kind_order[#kind_order + 1] = name
    return K
end

function registry.kinds() local out = {}; for i, n in ipairs(kind_order) do out[i] = n end; return out end
function registry.get_kind(name) return kinds[name] end

-- registry.allow_namespace("farming"): this mod really is allowed to register farming:... ids
function registry.allow_namespace(ns)
    registry._namespaces = registry._namespaces or {}
    registry._namespaces[ns] = true
end

-- ---- moments ---------------------------------------------------------------------------------------------
function registry.loading() return is_loading end

function registry.on_mods_loaded(fn)
    assert(type(fn) == "function", "registry.on_mods_loaded(fn): fn must be a function")
    if not is_loading then
        local ok, err = pcall(fn)
        if not ok then print("[Registry] on_mods_loaded callback failed: " .. tostring(err)) end
        return
    end
    local owner, layer = who()
    load_fns[#load_fns + 1] = { fn = fn, owner = owner, layer = layer, source = caller_source() }
end

-- called by the engine once every mod file has run
function registry._mods_loaded()
    if not is_loading then return end
    for _, item in ipairs(load_fns) do
        forced_who = { item.owner, item.layer }          -- overrides made inside the callback belong to that mod
        local ok, err = pcall(item.fn)
        forced_who = nil
        if not ok then
            registry.report_problem("Registry", "on_mods_loaded callback from mod '" .. tostring(item.owner) .. "' (" .. item.source .. ") failed: " .. tostring(err))
        end
    end
    load_fns = {}
    local ok1, err1 = pcall(registry._flush_pending)
    if not ok1 then registry.report_problem("Registry", "applying the registrations stopped: " .. tostring(err1)) end
    local ok2, err2 = pcall(registry._apply_all)
    if not ok2 then registry.report_problem("Registry", "applying the overrides stopped: " .. tostring(err2)) end
    is_loading = false
    local n = 0
    for _, k in pairs(kinds) do n = n + k.count() end
    print("[Registry] " .. #kind_order .. " kinds, " .. n .. " entries; " .. #mods.list() .. " mods loaded")
end

-- registry.deprecated("survival.old_call", "registry call name")  -> one warning per place that calls it
function registry.deprecated(old, new, extra)
    local owner = who()
    local src = caller_source()
    warn_once("dep:" .. old .. ":" .. src, "mod '" .. owner .. "' (" .. src .. ") uses " .. old ..
        ", which is deprecated" .. (new and (" - use " .. new) or "") .. (extra and (". " .. extra) or ""))
end

-- ---- overriding things you do not own ---------------------------------------------------------------------
-- Three ways to name what you change:
--   registry.override("iron_pickaxe", { durability = 500 })          -- by id: the registry finds the kind(s) for you
--   registry.override("block", "iron_ore", { hardness = 9 })         -- by kind and id
--   local blocks = registry.get_kind("block");  blocks.override("iron_ore", { ... })
-- A global mod loads BEFORE the game's mods, so by-id calls wait until every mod has run, then find their target.
registry.REMOVE = setmetatable({}, { __tostring = function() return "<remove field>" end })   -- override value: delete the field

local pending = {}            -- by-id calls made before the target could be known
local routed_fields = {}      -- kind name -> set of field names that belong to that kind (see set_fields)

-- registry.set_fields("tool", { "durability", "speed", ... }): fields a by-id override sends to that kind;
-- all other fields go to the id's main kind (block, for items)
function registry.set_fields(kindname, list)
    local set = {}
    for _, f in ipairs(list) do set[f] = true end
    routed_fields[kindname] = set
end

local MAIN_ORDER = { "block", "entity" }

local function kinds_with(id, include_disabled)
    local out = {}
    for _, n in ipairs(kind_order) do
        local K = kinds[n]
        if K.exists(id) then out[#out + 1] = K end
    end
    return out
end

local function route(rec)
    local owners = kinds_with(rec.id)
    if #owners == 0 then
        local pool = {}
        for _, n in ipairs(kind_order) do for id in pairs(kinds[n]._entries) do pool[id] = true end end
        local near = suggest(rec.id, pool)
        warn_once("orphan:" .. rec.id .. rec.owner, "mod '" .. rec.owner .. "' (" .. rec.source .. ") changes '" .. rec.id ..
            "', but nothing registered that id" .. (#near > 0 and (" - did you mean " .. table.concat(near, ", ") .. "?") or "") ..
            " (is that mod installed, and does yours depend on it?)")
        return
    end
    local function with_owner(K, fn)
        local sw = forced_who
        forced_who = { rec.owner, rec.layer }
        registry._forced_source = rec.source
        local ok, err = pcall(fn)
        registry._forced_source = nil
        forced_who = sw
        if not ok then print("[Registry] " .. tostring(err)) end
    end
    if rec.op == "disable" or rec.op == "enable" then
        for _, K in ipairs(owners) do with_owner(K, function() K[rec.op](rec.id) end) end
    elseif rec.op == "wrap" then
        local target = owners[1]
        for _, K in ipairs(owners) do
            if routed_fields[K.name] and routed_fields[K.name][rec.field] then target = K break end
        end
        if #owners > 1 and not (routed_fields[target.name] and routed_fields[target.name][rec.field]) then
            for _, n in ipairs(MAIN_ORDER) do if kinds[n] and kinds[n].exists(rec.id) then target = kinds[n] break end end
        end
        with_owner(target, function() target.wrap(rec.id, rec.field, rec.fn) end)
    else
        -- split the fields between the kinds that own them
        local by_kind, main = {}, nil
        for _, n in ipairs(MAIN_ORDER) do if kinds[n] and kinds[n].exists(rec.id) then main = kinds[n] break end end
        main = main or owners[1]
        for f, v in pairs(rec.fields) do
            local target = main
            for _, K in ipairs(owners) do
                if routed_fields[K.name] and routed_fields[K.name][f] then target = K break end
            end
            by_kind[target] = by_kind[target] or {}
            by_kind[target][f] = v
        end
        for K, fields in pairs(by_kind) do
            with_owner(K, function() K.override(rec.id, fields, { final = rec.final, merge = rec.merge, layer = rec.layer }) end)
        end
    end
end

local function by_id(rec)
    rec.owner, rec.layer = who()
    if rec.layer_override then rec.layer = rec.layer_override end
    rec.source = caller_source()
    if is_loading then pending[#pending + 1] = rec else route(rec) end
end

function registry._flush_pending()
    local list = pending
    pending = {}
    for _, rec in ipairs(list) do route(rec) end
end

-- registry.override(id, fields [, opts])   or   registry.override(kind, id, fields [, opts])
function registry.override(a, b, c, d)
    if type(b) == "string" then
        local K = kinds[a]
        if not K then error("[Registry] override: no kind called '" .. tostring(a) .. "' (kinds: " .. table.concat(kind_order, ", ") .. ")", 2) end
        return K.override(b, c, d)
    end
    if type(a) ~= "string" or type(b) ~= "table" then
        error("[Registry] override(id, { field = value }) or override(kind, id, { field = value })", 2)
    end
    local o = c or {}
    by_id({ op = "set", id = a, fields = b, final = o.final, merge = o.merge, layer_override = o.layer })
end

function registry.wrap(a, b, c, d)
    if kinds[a] and type(b) == "string" and type(c) == "string" then return kinds[a].wrap(b, c, d) end
    if type(a) ~= "string" or type(b) ~= "string" or type(c) ~= "function" then
        error("[Registry] wrap(id, field, function(original, ...) ... end)", 2)
    end
    by_id({ op = "wrap", id = a, field = b, fn = c })
end

function registry.disable(a, b)
    if kinds[a] and type(b) == "string" then return kinds[a].disable(b) end
    by_id({ op = "disable", id = a })
end

function registry.enable(a, b)
    if kinds[a] and type(b) == "string" then return kinds[a].enable(b) end
    by_id({ op = "enable", id = a })
end

-- registry.explain(id) -> { { kind, id, registered_by, fields = { name = { value, by, history, final } }, patches, disabled }, ... }
function registry.explain(id)
    local out = {}
    for _, n in ipairs(kind_order) do
        local K = kinds[n]
        if K.exists(id) or K.patch_count(id) > 0 then out[#out + 1] = K.explain(id) end
    end
    return out
end

-- registry.changes_by("mymod") -> { added = { { kind, id }... }, changed = { { kind, id, fields, action } ... },
--                                    disabled = { { kind, id } ... } }
-- Everything one mod put into the game or changed in it (the Mods screen's "What changed this?"). Only what the registry knows:
-- things made with the registry-aware calls (blocks, entities, tools, recipes, loot, tags, effects, items, ...).
function registry.changes_by(modname)
    local out = { added = {}, changed = {}, disabled = {} }
    for _, n in ipairs(kind_order) do
        local K = kinds[n]
        for _, id in ipairs(K.list({ include_disabled = true })) do
            local o = K.owner(id)
            if o and o.owner == modname then out.added[#out.added + 1] = { kind = n, id = id } end
        end
        for _, id in ipairs(K.patched_ids()) do
            local ex = K.explain(id)
            local fields, action = {}, nil
            for _, p in ipairs(ex.patches) do
                if p.owner == modname then
                    if p.op == "disable" then out.disabled[#out.disabled + 1] = { kind = n, id = id }
                    else
                        action = action or p.op
                        for _, f in ipairs(p.fields or { p.field }) do fields[#fields + 1] = f end
                    end
                end
            end
            if #fields > 0 or action then out.changed[#out.changed + 1] = { kind = n, id = id, fields = fields, action = action } end
        end
    end
    return out
end

local function describe(by)
    return by.owner .. " (" .. by.layer .. ", " .. tostring(by.source) .. ")"
end

-- the same, as lines of text a person can read (chat, console)
function registry.explain_text(id)
    if type(id) == "string" and id:sub(1, 1) == "#" and rawget(_G, "tags") then return tags.explain_text(id) end
    local lines = {}
    local all = registry.explain(id)
    if #all == 0 then return { "'" .. tostring(id) .. "': nothing is registered or changed under that id" } end
    for _, ex in ipairs(all) do
        lines[#lines + 1] = ex.kind .. " " .. ex.id .. (ex.disabled and "  [DISABLED by " .. describe(ex.disabled_by) .. "]" or "")
        if ex.registered_by then lines[#lines + 1] = "  added by " .. describe(ex.registered_by) end
        local names = {}
        for f, info in pairs(ex.fields) do
            if #info.history > 0 or info.by.action ~= "register" then names[#names + 1] = f end
        end
        table.sort(names)
        for _, f in ipairs(names) do
            local info = ex.fields[f]
            local v = type(info.value) == "table" and "{...}" or tostring(info.value)
            lines[#lines + 1] = ("  %s = %s   <- %s %s%s"):format(f, v, info.by.action, describe(info.by), info.final and "  [final]" or "")
            for i = #info.history, 1, -1 do
                local h = info.history[i]
                local hv = type(h.value) == "table" and "{...}" or tostring(h.value)
                lines[#lines + 1] = ("      was %s   (%s %s)"):format(hv, h.by.action, describe(h.by))
            end
        end
        if #names == 0 and not ex.disabled then lines[#lines + 1] = "  (no changes)" end
    end
    return lines
end

-- A kind can have an adapter: how a finished definition reaches the engine (blocks are registered again with the
-- merged values, entities and tools likewise). Kinds without one just answer get() with the finished definition.
--   registry.get_kind("block").set_adapter{ apply = function(id, def, info) ... end }
function registry._apply_one(K, id)
    local ad = K._adapter
    if not ad or not K.exists(id) then return end
    local r = K._resolved(id)
    local ok, err = pcall(ad.apply, id, r.def, { disabled = r.disabled })
    if not ok then print("[Registry] could not apply the overrides of " .. K.name .. " '" .. id .. "': " .. tostring(err)) end
end

function registry._apply_all()
    local applied = 0
    for _, n in ipairs(kind_order) do
        local K = kinds[n]
        if K._adapter then
            for _, id in ipairs(K.patched_ids()) do
                if K.exists(id) then registry._apply_one(K, id); applied = applied + 1
                else
                    local near = suggest(id, K._entries)
                    warn_once("orphan2:" .. n .. id, "an override of " .. n .. " '" .. id .. "' found nothing registered under that id" ..
                        (#near > 0 and (" - did you mean " .. table.concat(near, ", ") .. "?") or ""))
                end
            end
        end
    end
    if applied > 0 then print("[Registry] applied overrides to " .. applied .. " things") end
end

-- Overrides written as data. A file (in the mod's own folder) like:
--   { "set":     { "iron_pickaxe": { "durability": 500 } },        -- by id
--     "kinds":   { "block": { "iron_ore": { "hardness": 9 } } },   -- by kind and id
--     "disable": [ "tnt" ],
--     "final":   false }
--   registry.load_overrides_file("overrides.json")   -- in your init.lua
function registry.load_overrides(t, label)
    if type(t) ~= "table" then error("[Registry] load_overrides: expected a table (" .. tostring(label) .. ")", 2) end
    local fin = t.final and true or nil
    for id, fields in pairs(t.set or {}) do registry.override(id, fields, { final = fin }) end
    for kind, list in pairs(t.kinds or {}) do
        for id, fields in pairs(list) do registry.override(kind, id, fields, { final = fin }) end
    end
    for _, id in ipairs(t.disable or {}) do registry.disable(id) end
end

function registry.load_overrides_file(path)
    local ok, json = pcall(require, "json")
    if not ok or not engine.read_mod_file then error("[Registry] load_overrides_file: json support is missing", 2) end
    local text, why = engine.read_mod_file(path)
    if not text then error("[Registry] load_overrides_file(" .. tostring(path) .. "): " .. tostring(why or "file not found"), 2) end
    local t, err = json.decode(text)
    if type(t) ~= "table" then error("[Registry] load_overrides_file(" .. path .. "): " .. tostring(err or "not a JSON object"), 2) end
    registry.load_overrides(t, path)
end

-- ---- the kinds the engine already had (plain names are fine) -----------------------------------------------
registry.kind("block", { legacy = true })      -- blocks AND items (the engine has one table for both)
registry.kind("entity", { legacy = true })
registry.kind("tool", { legacy = true })

-- By-id overrides send these fields to the tool, everything else of an item to its block
registry.set_fields("tool", { "tier", "level", "speed", "durability", "damage", "repair", "type",
                              "wear_per_dig", "wear_per_hit", "on_use", "on_dig", "on_hit" })

-- Calls to engine.register_block / entities.register / tools.register are recorded (who added what), and each
-- kind gets an adapter so an override reaches the engine: the thing is registered again with the finished values.
-- (The engine keeps a re-registered block's id and updates its settings; saved worlds are not affected.)
local originals = {}

local function mirror(tbl, fname, kindname, picker, key)
    key = key or kindname
    if type(tbl) ~= "table" or type(rawget(tbl, fname)) ~= "function" or originals[key] then return end
    local original = tbl[fname]
    originals[key] = original
    local K = kinds[kindname]
    tbl[fname] = function(...)
        local ok, id, def = pcall(picker, ...)
        if ok and type(id) == "string" and type(def) == "table" then
            pcall(K.register, id, def, { mirror = true, override = true })
        end
        return original(...)
    end
end

local item_ids = {}      -- ids made with engine.register_item (a flat item, never put down): an override must register them the same way

-- one table for both spellings: register_block(name, def), and the old (name, r, g, b, texture, overlay, props)
local function table_form(def)
    local d = {}
    for k, v in pairs(def) do d[k] = v end
    local col = def.color
    if type(col) == "table" then d.tint = { col[1] or col.r or 1, col[2] or col.g or 1, col[3] or col.b or 1 } end
    d.color = nil
    if d.texture == nil then d.texture = def.textures end
    return d
end

mirror(engine, "register_block", "block", function(name, r, g, b, tex, overlay, props)
    if type(name) == "string" then item_ids[name] = nil end
    if type(r) == "table" then return name, table_form(r) end
    local def = {}
    if type(props) == "table" then for k, v in pairs(props) do def[k] = v end end
    def.texture, def.overlay = tex, overlay
    def.tint = { r, g, b }
    return name, def
end)
-- engine.register_item is the same table with a flat picture: recipes, tags and overrides must see it as well
mirror(engine, "register_item", "block", function(name, def)
    if type(name) ~= "string" or type(def) ~= "table" then return nil end
    item_ids[name] = true
    return name, table_form(def)
end, "item")
mirror(entities, "register", "entity", function(name, def) return name, def end)
mirror(tools, "register", "tool", function(def)
    if type(def) ~= "table" then return nil end
    local c = {}
    for k, v in pairs(def) do c[k] = v end
    return def.name, c
end)

kinds.block.set_adapter({ apply = function(id, def, info)
    local props = {}
    for k, v in pairs(def) do if k ~= "texture" and k ~= "overlay" and k ~= "tint" then props[k] = v end end
    if info.disabled then props.creative_hidden = true; props.disabled = true end
    local t = def.tint or { 1, 1, 1 }
    if item_ids[id] and originals.item then
        -- an item stays an item: the table form, with its picture
        local d = {}
        for k, v in pairs(props) do d[k] = v end
        d.color = { t[1], t[2], t[3] }
        d.image = d.image or d.inventory_image or def.texture
        originals.item(id, d)
        return
    end
    originals.block(id, t[1], t[2], t[3], def.texture, def.overlay, props)
end })

kinds.entity.set_adapter({ apply = function(id, def, info)
    if info.disabled then return end                    -- (entities already in a world finish their natural life)
    originals.entity(id, def)
end })

kinds.tool.set_adapter({ apply = function(id, def, info)
    if info.disabled then return end
    local d = {}
    for k, v in pairs(def) do d[k] = v end
    d.recipe = nil                                     -- the recipe was registered once already
    d.image = false                                    -- and so was the item
    originals.tool(d)
end })

-- ---- globals ---------------------------------------------------------------------------------------------
registry.mods = mods
_G.registry = registry
_G.mods = mods
return registry
