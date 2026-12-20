-- SPDX-License-Identifier: LGPL-2.1-or-later
-- Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
-- modkit.lua - lets mods build on the engine AND on each other (what Forge/Fabric give with dependencies, entrypoints and mod APIs).
--
--   local modkit = require("modkit")
--
-- What the engine offers (feature detection, so a mod can use new things and still run on an older engine):
--   modkit.has("assembly")                  true if the engine has that API (assembly, structure, blockstate, blockdata, noise ...)
--   modkit.require_features("assembly", "structure")   an error naming the missing ones (put it first in a mod that needs them)
--
-- What mods offer each other (versioned services):
--   modkit.provide("mymod:machines", "1.2.0", { add = function(...) end })     publish an API (once per name)
--   local m = modkit.use("mymod:machines", ">=1.0")                           the API, or nil + why
--   local m = modkit.need("mymod:machines", "^1")                             the API, or an error that says what to install
--   modkit.version("mymod:machines")  modkit.services()                       what is there
--   Version rules: "1.2" (exactly 1.2.x), ">=1.2", "^1.2" (1.2 up to, not including, 2), "*" (any).
--
-- Entrypoints (a mod lets other mods plug into its moments):
--   modkit.entrypoint("mymod:blocks")                         declare (optional: says it exists)
--   modkit.on("mymod:blocks", function(...) end)              anybody listens, before or after the owner runs it
--   modkit.run("mymod:blocks", registerFn)                    the owner runs every listener (in order they were added); a listener that errors is reported, the rest run
--   Late listeners (added after run) are called at once with the arguments of the last run.
-- Docs: docs/guides/modkit.md   Test: tests/modkit_test.lua

local modkit = {}

local services, listeners, lastArgs, declared = {}, {}, {}, {}

-- ---- versions ----
local function parse(v)
    if type(v) == "number" then v = tostring(v) end
    if type(v) ~= "string" then return nil end
    local a, b, c = v:match("^%s*(%d+)%.?(%d*)%.?(%d*)%s*$")
    if not a then return nil end
    return { tonumber(a), tonumber(b) or 0, tonumber(c) or 0, parts = (b ~= "" and (c ~= "" and 3 or 2) or 1) }
end

local function cmp(x, y)
    for i = 1, 3 do if x[i] ~= y[i] then return x[i] < y[i] and -1 or 1 end end
    return 0
end

-- Does version `have` meet `rule`? true | false, why
function modkit.satisfies(have, rule)
    local h = parse(have)
    if not h then return false, "version '" .. tostring(have) .. "' is not a number like 1.2.3" end
    rule = (rule == nil or rule == "") and "*" or tostring(rule)
    if rule == "*" then return true end
    local op, rest = rule:match("^%s*(>=)%s*(.+)$")
    if not op then op, rest = rule:match("^%s*(%^)%s*(.+)$") end
    if not op then op, rest = rule:match("^%s*(>)%s*(.+)$") end
    if not op then op, rest = "=", rule end
    local r = parse(rest)
    if not r then return false, "the rule '" .. rule .. "' is not understood (try \">=1.2\", \"^1\" or \"1.2\")" end
    if op == ">=" then return cmp(h, r) >= 0 or false, cmp(h, r) < 0 and ("needs " .. rule .. ", has " .. tostring(have)) or nil end
    if op == ">" then return cmp(h, r) > 0 or false, cmp(h, r) <= 0 and ("needs " .. rule .. ", has " .. tostring(have)) or nil end
    if op == "^" then
        local ok = h[1] == r[1] and cmp(h, r) >= 0
        return ok, (not ok) and ("needs " .. rule .. ", has " .. tostring(have)) or nil
    end
    for i = 1, r.parts do if h[i] ~= r[i] then return false, "needs " .. rule .. ", has " .. tostring(have) end end
    return true
end

-- ---- engine features ----
function modkit.has(name)
    local v = rawget(_G, name)
    if type(v) == "table" then return true end
    if type(rawget(_G, "engine")) == "table" and type(name) == "string" then
        local f = rawget(_G.engine, name)       -- (a server's engine answers any name: only a real function or table counts)
        return f ~= nil and (type(f) == "function" or type(f) == "table")
    end
    return false
end

function modkit.require_features(...)
    local missing = {}
    for _, n in ipairs({ ... }) do if not modkit.has(n) then missing[#missing + 1] = n end end
    if #missing > 0 then error("[modkit] this mod needs engine features that are missing: " .. table.concat(missing, ", ") .. " (update BlockSmith)", 2) end
end

-- ---- services ----
function modkit.provide(name, version, api)
    if type(name) ~= "string" or name == "" then error("[modkit] provide(name, version, api): a name like \"mymod:machines\"", 2) end
    if not parse(version) then error("[modkit] provide('" .. name .. "'): the version is a number like \"1.2.0\"", 2) end
    if type(api) ~= "table" then error("[modkit] provide('" .. name .. "'): the api is a table", 2) end
    if services[name] then error("[modkit] provide('" .. name .. "'): already provided (" .. services[name].version .. ")", 2) end
    services[name] = { version = tostring(version), api = api }
    return api
end

function modkit.use(name, rule)
    local s = services[name]
    if not s then return nil, "'" .. tostring(name) .. "' is not installed" end
    local ok, why = modkit.satisfies(s.version, rule)
    if not ok then return nil, "'" .. name .. "' " .. tostring(why) end
    return s.api, nil, s.version
end

function modkit.need(name, rule)
    local api, why = modkit.use(name, rule)
    if not api then error("[modkit] " .. why, 2) end
    return api
end

function modkit.version(name) local s = services[name]; return s and s.version or nil end

function modkit.services()
    local out = {}
    for n, s in pairs(services) do out[#out + 1] = { name = n, version = s.version } end
    table.sort(out, function(a, b) return a.name < b.name end)
    return out
end

-- ---- entrypoints ----
function modkit.entrypoint(name, description)
    if type(name) ~= "string" or name == "" then error("[modkit] entrypoint(name): a name like \"mymod:blocks\"", 2) end
    declared[name] = description or ""
end

local function call(fn, name, ...)
    local ok, err = pcall(fn, ...)
    if not ok then print("[modkit] a listener of '" .. name .. "' failed: " .. tostring(err)) end
    return ok
end

function modkit.on(name, fn)
    if type(fn) ~= "function" then error("[modkit] on('" .. tostring(name) .. "', fn): a function", 2) end
    listeners[name] = listeners[name] or {}
    table.insert(listeners[name], fn)
    if lastArgs[name] then call(fn, name, table.unpack(lastArgs[name], 1, lastArgs[name].n)) end    -- too late for the run: catch up
end

function modkit.run(name, ...)
    lastArgs[name] = table.pack(...)
    local n = 0
    for _, fn in ipairs(listeners[name] or {}) do if call(fn, name, ...) then n = n + 1 end end
    return n
end

function modkit.entrypoints()
    local out = {}
    for n, d in pairs(declared) do out[#out + 1] = { name = n, description = d, listeners = #(listeners[n] or {}) } end
    table.sort(out, function(a, b) return a.name < b.name end)
    return out
end

return modkit
