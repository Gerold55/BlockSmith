-- SPDX-License-Identifier: LGPL-2.1-or-later
-- Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
-- tags.lua - named sets of things: "every log", "every pickaxe", "every flower".
--
-- Written to feel like Luanti's groups, because it is built on them:
--
--   groups = { wood = 1 }                       -- on a block, as always: the block is now in #wood
--   tags = { "logs", "flammable_things" }       -- the same, spelled as a list (blocks and mobs)
--   "group:wood"  and  "#wood"                  -- mean the same thing wherever a name is asked for
--
-- The calls (short on purpose):
--   tags.add("gems", "ruby", "sapphire")        -- put things in a tag (made if new). Also tags.add("gems", { "ruby", "sapphire" })
--   tags.remove("gems", "sapphire")
--   tags.has("gems", "ruby")  -> true           -- also tags.has("#gems", "ruby"), tags.has("group:gems", "ruby")
--   tags.list("gems")         -> { "ruby" }     -- everything in it, sorted
--   tags.of("ruby")           -> { "gems" }     -- every tag a thing is in
--   tags.matches("ruby", "#gems")               -- a recipe-style test: "#name", "group:name" or a plain item name
--   tags.expand("#gems")      -> { "ruby" }
--   tags.names()
--
-- A tag can hold other tags, patterns and ids that do not exist (yet):
--   tags.add("fuel", "#logs", "#planks", "coal", "charcoal_*")        -- "#x" = everything in tag x, "word*" = every id that starts so
-- Nothing has to be installed or loaded first: a tag is worked out when you ask, so mods can add to each other's tags in any order.
--
-- Changing a tag you do not own is the same call - add or remove. Nobody has to replace the whole list:
--   tags.add("logs", "mymod:ebony_log")            -- from your mod, any time (also in your init.lua before the game loads)
--
-- As data (no code), a file like tags.json next to your init.lua:
--   { "gems":  { "values": [ "ruby", "sapphire" ] },
--     "fuel":  { "values": [ "#logs", "coal" ], "title": "Fuel", "description": "Burns in a furnace" } }
--   tags.load_file("tags.json")
--
-- Built in: #tools (every tool), #tool/pickaxe, #tool/axe ... (by tool type).
-- Who put something in a tag: tags.explain("logs") (data) / tags.explain_text("logs") (lines), or /explain #logs in chat.

local registry = registry or require("registry")
local tags = {}

local Kind = registry.kind("tag", { legacy = true })     -- registered tags (title / description / values) are overridable like anything else

local ops = {}               -- tag name -> list of { op, values, owner, layer, source, seq }
local seq = 0
local cache = {}             -- tag name -> { members = { id -> provenance }, ... }
local universe = nil         -- every registered id (for patterns), built when needed
local warned = {}

local function warn_once(key, text)
    if warned[key] then return end
    warned[key] = true
    print("[Tags] " .. text)
end

local function invalidate() cache = {}; universe = nil end

local function bare(name)
    name = tostring(name)
    return (name:gsub("^#", ""):gsub("^group:", ""))
end

-- ---- what a mod can ask -----------------------------------------------------------------------------------
local function collect(...)
    local out = {}
    for i = 1, select("#", ...) do
        local v = select(i, ...)
        if type(v) == "table" then
            for _, x in ipairs(v) do out[#out + 1] = x end
        elseif v ~= nil then
            out[#out + 1] = v
        end
    end
    return out
end

local function record(name, op, values)
    if type(name) ~= "string" or name == "" then error("[Tags] tags." .. op .. "(name, ...): name must be a string", 3) end
    local list = collect(table.unpack(values))
    for _, v in ipairs(list) do
        if type(v) ~= "string" then error("[Tags] tags." .. op .. "('" .. name .. "'): things are named with strings, got " .. type(v), 3) end
    end
    local owner, layer = registry.who()
    seq = seq + 1
    name = bare(name)
    ops[name] = ops[name] or {}
    ops[name][#ops[name] + 1] = { op = op, values = list, owner = owner, layer = layer,
                                  source = registry.caller_source(), seq = seq }
    invalidate()
end

function tags.add(name, ...) record(name, "add", { ... }) end
function tags.remove(name, ...) record(name, "remove", { ... }) end

-- tags.register("fuel", { title = "Fuel", description = "...", values = { "#logs", "coal" } })
-- (makes the tag known with a name and text; values are optional, same as tags.add)
function tags.register(name, def)
    if type(name) ~= "string" or name == "" then error("[Tags] tags.register(name, { title, description, values })", 2) end
    def = def or {}
    name = bare(name)
    local values = def.values
    local meta = { title = def.title, description = def.description }
    if Kind.exists(name) then
        Kind.override(name, meta)
    else
        Kind.register(name, meta, { legacy = true })
    end
    if values then record(name, "add", { values }) end
    invalidate()
end

function tags.title(name)
    name = bare(name)
    local d = Kind.get(name)
    return d and d.title or name
end
function tags.description(name)
    local d = Kind.get(bare(name))
    return d and d.description or ""
end

-- ---- resolving ---------------------------------------------------------------------------------------------
local function ids_universe()
    if universe then return universe end
    universe = {}
    for _, kname in ipairs(registry.kinds()) do
        if kname ~= "tag" then
            local K = registry.get_kind(kname)
            for id in pairs(K._entries) do universe[id] = true end
        end
    end
    return universe
end

local function glob_to_pattern(glob)
    return "^" .. glob:gsub("[%^%$%(%)%%%.%[%]%+%-%?]", "%%%0"):gsub("%*", ".*") .. "$"
end

local resolve   -- forward

-- one value -> { id = provenance } (values can be "#tag", "group:name", "prefix*" or a plain id)
local function expand_value(value, prov, visiting, out)
    local nested = value:match("^#(.+)$") or value:match("^group:(.+)$")
    if nested then
        for list in nested:gmatch("[^,]+") do
            local members = resolve(list, visiting)
            for id, p in pairs(members) do
                if out[id] == nil then out[id] = { owner = prov.owner, layer = prov.layer, source = prov.source, via = "#" .. list } end
            end
        end
    elseif value:find("*", 1, true) then
        local pat = glob_to_pattern(value)
        for id in pairs(ids_universe()) do
            if id:match(pat) then
                if out[id] == nil then out[id] = { owner = prov.owner, layer = prov.layer, source = prov.source, via = value } end
            end
        end
    else
        if out[value] == nil then out[value] = prov end
    end
end

-- built-in tags made from the registry itself
local function builtin(name, out)
    local tool = registry.get_kind("tool")
    if not tool then return false end
    local prov = { owner = "base", layer = "base", source = "built in" }
    if name == "tools" then
        for id in pairs(tool._entries) do out[id] = prov end
        return true
    end
    local ttype = name:match("^tool/(.+)$")
    if ttype then
        for id in pairs(tool._entries) do
            local d = tool.raw(id)
            if d and d.type == ttype then out[id] = prov end
        end
        return true
    end
    return false
end

local function layer_rank(l) return registry.LAYERS[l] or 4 end

resolve = function(name, visiting)
    name = bare(name)
    if cache[name] then return cache[name] end
    visiting = visiting or {}
    if visiting[name] then
        warn_once("cycle:" .. name, "the tag '" .. name .. "' contains itself (through #" .. name .. "). The loop is ignored.")
        return {}
    end
    visiting[name] = true
    local out = {}

    -- 1. blocks and mobs that say so themselves: groups = { name = 1 } or tags = { "name" }
    if rawget(_G, "groups") and type(groups.list) == "function" then
        local ok, list = pcall(groups.list, name)
        if ok and type(list) == "table" then
            for _, id in ipairs(list) do out[id] = { owner = "groups", layer = "game", source = "groups = { " .. name .. " = ... }" } end
        end
    end
    for _, kname in ipairs({ "block", "entity" }) do
        local K = registry.get_kind(kname)
        if K then
            for id, e in pairs(K._entries) do
                local t = e.def.tags
                if type(t) == "table" then
                    for _, tn in ipairs(t) do
                        if bare(tn) == name then out[id] = { owner = e.owner, layer = e.layer, source = e.source, via = "tags = {...}" } end
                    end
                end
            end
        end
    end
    -- 2. built in
    builtin(name, out)
    -- 3. adds and removes, lowest layer first, in the order they were made
    local list = ops[name]
    if list then
        local sorted = {}
        for i, o in ipairs(list) do sorted[i] = o end
        table.sort(sorted, function(a, b)
            local la, lb = layer_rank(a.layer), layer_rank(b.layer)
            if la ~= lb then return la < lb end
            return a.seq < b.seq
        end)
        for _, o in ipairs(sorted) do
            local prov = { owner = o.owner, layer = o.layer, source = o.source }
            if o.op == "add" then
                for _, v in ipairs(o.values) do expand_value(v, prov, visiting, out) end
            else
                local gone = {}
                for _, v in ipairs(o.values) do expand_value(v, prov, visiting, gone) end
                for id in pairs(gone) do out[id] = nil end
            end
        end
    end
    visiting[name] = nil
    cache[name] = out
    return out
end

-- ---- the questions ----------------------------------------------------------------------------------------
function tags.has(name, id)
    return resolve(name)[id] ~= nil
end

function tags.list(name)
    local out = {}
    for id in pairs(resolve(name)) do out[#out + 1] = id end
    table.sort(out)
    return out
end

function tags.names()
    local seen = {}
    for name in pairs(ops) do seen[name] = true end
    for _, id in ipairs(Kind.list()) do seen[id] = true end
    if rawget(_G, "groups") and type(groups.names) == "function" then
        local ok, list = pcall(groups.names)
        if ok and type(list) == "table" then for _, n in ipairs(list) do seen[n] = true end end
    end
    for _, kname in ipairs({ "block", "entity" }) do
        local K = registry.get_kind(kname)
        if K then
            for _, e in pairs(K._entries) do
                if type(e.def.tags) == "table" then for _, tn in ipairs(e.def.tags) do seen[bare(tn)] = true end end
            end
        end
    end
    if registry.get_kind("tool") and next(registry.get_kind("tool")._entries) then seen.tools = true end
    local out = {}
    for n in pairs(seen) do out[#out + 1] = n end
    table.sort(out)
    return out
end

function tags.of(id)
    local out = {}
    for _, name in ipairs(tags.names()) do
        if resolve(name)[id] ~= nil then out[#out + 1] = name end
    end
    return out
end

-- "#name", "group:name" (several: "group:a,b" = in all of them) or a plain item name
function tags.matches(item, spec)
    if type(spec) ~= "string" then return false end
    local list = spec:match("^#(.+)$") or spec:match("^group:(.+)$")
    if not list then return item == spec end
    for name in list:gmatch("[^,]+") do
        if not tags.has(name, item) then return false end
    end
    return true
end

function tags.expand(spec)
    if type(spec) ~= "string" then return {} end
    local list = spec:match("^#(.+)$") or spec:match("^group:(.+)$")
    if not list then return { spec } end
    local first = list:match("[^,]+")
    local out = {}
    for _, id in ipairs(tags.list(first)) do
        if tags.matches(id, spec) then out[#out + 1] = id end
    end
    return out
end

-- ---- who put what in a tag ----------------------------------------------------------------------------------
function tags.explain(name)
    name = bare(name)
    local members = resolve(name)
    local out = { name = name, title = tags.title(name), members = {}, changes = {} }
    for id, p in pairs(members) do out.members[id] = { owner = p.owner, layer = p.layer, source = p.source, via = p.via } end
    for _, o in ipairs(ops[name] or {}) do
        out.changes[#out.changes + 1] = { op = o.op, values = o.values, owner = o.owner, layer = o.layer, source = o.source }
    end
    return out
end

function tags.explain_text(name)
    local ex = tags.explain(name)
    local lines = { "tag #" .. ex.name .. (ex.title ~= ex.name and (" (" .. ex.title .. ")") or "") }
    local ids = tags.list(ex.name)
    if #ids == 0 then lines[#lines + 1] = "  (empty)" end
    for _, id in ipairs(ids) do
        local m = ex.members[id]
        lines[#lines + 1] = ("  %s   <- %s (%s, %s)%s"):format(id, m.owner, m.layer, tostring(m.source), m.via and ("  via " .. m.via) or "")
    end
    for _, c in ipairs(ex.changes) do
        if c.op == "remove" then
            lines[#lines + 1] = ("  removed %s   by %s (%s, %s)"):format(table.concat(c.values, ", "), c.owner, c.layer, tostring(c.source))
        end
    end
    return lines
end

-- ---- data files ----------------------------------------------------------------------------------------------
-- { "gems": { "values": [...], "title": "...", "remove": [...] }, ... }   or one tag: { "name": "gems", "values": [...] }
function tags.load(t, label)
    if type(t) ~= "table" then error("[Tags] load: expected a table (" .. tostring(label) .. ")", 2) end
    if type(t.name) == "string" and (t.values or t.remove) then t = { [t.name] = t } end
    for name, def in pairs(t) do
        if type(def) == "table" then
            if def.title or def.description then tags.register(name, { title = def.title, description = def.description }) end
            if def.values then tags.add(name, def.values) end
            if def.remove then tags.remove(name, def.remove) end
        end
    end
end

function tags.load_file(path)
    local ok, json = pcall(require, "json")
    if not ok or not engine.read_mod_file then error("[Tags] load_file: json support is missing", 2) end
    local text, why = engine.read_mod_file(path)
    if not text then error("[Tags] load_file(" .. tostring(path) .. "): " .. tostring(why or "file not found"), 2) end
    local t, err = json.decode(text)
    if type(t) ~= "table" then error("[Tags] load_file(" .. path .. "): " .. tostring(err or "not a JSON object"), 2) end
    tags.load(t, path)
end

-- ---- keeping the answers fresh -------------------------------------------------------------------------------------
for _, kname in ipairs({ "block", "entity", "tool" }) do
    local K = registry.get_kind(kname)
    if K then K.on_register(invalidate, false) end
end
if rawget(_G, "groups") and type(groups.register_on_change) == "function" then
    groups.register_on_change(invalidate)
end
registry.on_mods_loaded(invalidate)
registry.on_change(invalidate)

_G.tags = tags
return tags
