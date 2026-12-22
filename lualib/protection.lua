-- SPDX-License-Identifier: LGPL-2.1-or-later
-- Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
-- protection.lua - who may change what, where: claimed areas, flags and rules any mod can add.
--
-- The engine already asks "may this player change this block?" (the before_block_edit event). This library answers it, so servers,
-- adventure maps and claim mods do not each have to invent their own system. Two parts you can use alone or together:
--
--   AREAS   a box with an owner, members and flags:
--       local id = protection.add_area({ owner = "Alex", min = { 0, 0, 0 }, max = { 31, 255, 31 }, name = "Alex's house",
--                                        members = { "Bea" }, flags = { interact = true } })
--       protection.check(10, 64, 10, "Cy")            -->  false, "This area belongs to Alex."
--       protection.check(10, 64, 10, "Bea")           -->  true
--   RULES   your own functions, asked before the areas:
--       protection.register_rule("mymod:spawn", function(x, y, z, player, action)
--           if x*x + z*z < 16*16 then return false, "Spawn is protected." end      -- false: no  /  true: yes  /  nil: no opinion
--       end)
--
-- Actions are words. The engine asks about "edit" (placing or breaking a block). Mods can ask about their own: "interact" (chests, doors),
-- "pickup", "pvp", "explode", "fire", "myplugin:harvest" ...  protection.check(x, y, z, player, "interact").
-- In an area an action is allowed for everybody when the area's flag for it is true (flags = { interact = true }), otherwise only for the
-- owner and members. "explode" and "fire" have no player: pass nil as the player and only a true flag allows them.
--
--   protection.check(x, y, z, player [, action])  -> allowed (boolean), reason, area      "edit" by default; asks the rules, then the areas
--   protection.is_protected(x, y, z, player [, action])   -> true when it is NOT allowed (Luanti's way round)
--   protection.add_area(def) -> id            def: owner, min, max (two corners, any order), name, members (list), flags (table), priority
--   protection.get_area(id) / protection.remove_area(id) / protection.update_area(id, { name=, members=, flags=, owner=, min=, max= })
--   protection.areas_at(x, y, z) -> list      protection.areas_of(player) -> list      protection.list() -> every area
--   protection.add_member(id, player) / remove_member(id, player) / set_flag(id, flag, true|false|nil)
--   protection.claim(player, min, max [, name]) -> id | nil, why     like add_area, but obeys protection.config (limits, no overlaps)
--   protection.register_rule(name, fn [, { priority = n }])     protection.unregister_rule(name)     (lower priority runs first; default 0)
--   protection.set_bypass(player, true|false|nil)     this player ignores everything (operators do too, see config.operators_bypass)
--   protection.config   a table you can change:  max_areas_per_player = 10, max_volume = 1000000, operators_bypass = true,
--                       allow_overlap = false (claims), message = "This area belongs to %s."
--   protection.save()   write the areas now (they are also saved when they change)
--
-- Event for your mod: "protection:denied" (e.player, e.x, e.y, e.z, e.action, e.reason, e.area) - the engine's own refusal still happens.
-- Chat commands (any player): /area list | info | here | claim <x1 y1 z1 x2 y2 z2> | trust <id> <name> | untrust <id> <name> | remove <id>
-- (operators: /area flag <id> <flag> <true|false|clear>, and everything on any area).
-- Areas are saved with the world (engine.set_storage "protection:areas"); on a joined game the server's copy is the one that counts.
-- Docs: docs/guides/protection.md. Test: tests/protection_test.lua

local json = rawget(_G, "json") or require("json")
local P = rawget(_G, "protection") or {}
_G.protection = P
P.version = 1

P.config = P.config or {
    max_areas_per_player = 10,
    max_volume = 1000000,
    operators_bypass = true,
    allow_overlap = false,
    message = "This area belongs to %s.",
}

local areas = {}          -- id -> area
local order = {}          -- ids in creation order
local grid = {}           -- "cx,cz" -> { id = true }
local next_id = 1
local loaded = false
local rules = {}          -- { name, fn, priority }
local bypass = {}
local CELL = 16

local function fl(v) return math.floor(v) end
local function cells(a, fn)
    for cx = fl(a.min[1] / CELL), fl(a.max[1] / CELL) do
        for cz = fl(a.min[3] / CELL), fl(a.max[3] / CELL) do fn(cx .. "," .. cz) end
    end
end

local function index(a) cells(a, function(k) grid[k] = grid[k] or {}; grid[k][a.id] = true end) end
local function unindex(a) cells(a, function(k) if grid[k] then grid[k][a.id] = nil end end) end

local function norm_box(min, max)
    if type(min) ~= "table" or type(max) ~= "table" then error("protection: min and max are corners like { x, y, z }", 3) end
    local lo, hi = {}, {}
    for i = 1, 3 do
        local a, b = tonumber(min[i] or min[({ "x", "y", "z" })[i]]), tonumber(max[i] or max[({ "x", "y", "z" })[i]])
        if not a or not b then error("protection: a corner needs three numbers { x, y, z }", 3) end
        lo[i], hi[i] = fl(math.min(a, b)), fl(math.max(a, b))
    end
    return lo, hi
end

local function volume(lo, hi) return (hi[1] - lo[1] + 1) * (hi[2] - lo[2] + 1) * (hi[3] - lo[3] + 1) end

local function copy_area(a)
    local m, f = {}, {}
    for n in pairs(a.members) do m[#m + 1] = n end
    table.sort(m)
    for k, v in pairs(a.flags) do f[k] = v end
    return { id = a.id, name = a.name, owner = a.owner, min = { a.min[1], a.min[2], a.min[3] }, max = { a.max[1], a.max[2], a.max[3] },
             members = m, flags = f, priority = a.priority }
end

-- ---- saving ----------------------------------------------------------------------------------------------
function P.save()
    if not (engine and engine.set_storage) then return end
    local list = {}
    for _, id in ipairs(order) do
        local a = copy_area(areas[id])
        a.members = a.members
        list[#list + 1] = a
    end
    engine.set_storage("protection:areas", json.encode({ next_id = next_id, areas = list }))
end

local function load()
    if loaded then return end
    loaded = true
    if not (engine and engine.get_storage) then return end
    local text = engine.get_storage("protection:areas")
    if type(text) ~= "string" or text == "" then return end
    local data = json.decode(text)
    if type(data) ~= "table" then return end
    next_id = tonumber(data.next_id) or 1
    for _, d in ipairs(data.areas or {}) do
        local m = {}
        for _, n in ipairs(d.members or {}) do m[n] = true end
        local a = { id = d.id, name = d.name or "", owner = d.owner or "", min = d.min, max = d.max, members = m, flags = d.flags or {}, priority = d.priority or 0 }
        if type(a.id) == "number" and a.min and a.max then
            areas[a.id] = a; order[#order + 1] = a.id; index(a)
            if a.id >= next_id then next_id = a.id + 1 end
        end
    end
end

-- ---- areas -----------------------------------------------------------------------------------------------
function P.add_area(def)
    load()
    if type(def) ~= "table" then error("protection.add_area: give a table { owner =, min =, max = }", 2) end
    local lo, hi = norm_box(def.min, def.max)
    local members = {}
    for _, n in ipairs(def.members or {}) do members[n] = true end
    local flags = {}
    for k, v in pairs(def.flags or {}) do flags[k] = v and true or false end
    local a = { id = next_id, name = def.name or "", owner = def.owner or "", min = lo, max = hi, members = members, flags = flags, priority = def.priority or 0 }
    next_id = next_id + 1
    areas[a.id] = a; order[#order + 1] = a.id; index(a)
    P.save()
    return a.id
end

function P.get_area(id) load(); local a = areas[id]; return a and copy_area(a) or nil end

function P.remove_area(id)
    load()
    local a = areas[id]
    if not a then return false end
    unindex(a); areas[id] = nil
    for i, v in ipairs(order) do if v == id then table.remove(order, i); break end end
    P.save()
    return true
end

function P.update_area(id, patch)
    load()
    local a = areas[id]
    if not a then return false end
    patch = patch or {}
    if patch.min or patch.max then
        local lo, hi = norm_box(patch.min or a.min, patch.max or a.max)
        unindex(a); a.min, a.max = lo, hi; index(a)
    end
    if patch.name ~= nil then a.name = patch.name end
    if patch.owner ~= nil then a.owner = patch.owner end
    if patch.priority ~= nil then a.priority = patch.priority end
    if patch.members then a.members = {}; for _, n in ipairs(patch.members) do a.members[n] = true end end
    if patch.flags then a.flags = {}; for k, v in pairs(patch.flags) do a.flags[k] = v and true or false end end
    P.save()
    return true
end

function P.add_member(id, player) load(); local a = areas[id]; if not a then return false end; a.members[player] = true; P.save(); return true end
function P.remove_member(id, player) load(); local a = areas[id]; if not a then return false end; a.members[player] = nil; P.save(); return true end
function P.set_flag(id, flag, value) load(); local a = areas[id]; if not a then return false end
    if value == nil then a.flags[flag] = nil else a.flags[flag] = value and true or false end
    P.save(); return true end

function P.areas_at(x, y, z)
    load()
    local out = {}
    for id in pairs(grid[fl(x / CELL) .. "," .. fl(z / CELL)] or {}) do
        local a = areas[id]
        if a and x >= a.min[1] and x < a.max[1] + 1 and y >= a.min[2] and y < a.max[2] + 1 and z >= a.min[3] and z < a.max[3] + 1 then out[#out + 1] = a end
    end
    table.sort(out, function(p, q) if p.priority ~= q.priority then return p.priority > q.priority end return p.id < q.id end)
    local copies = {}
    for i, a in ipairs(out) do copies[i] = copy_area(a) end
    return copies
end

function P.areas_of(player)
    load()
    local out = {}
    for _, id in ipairs(order) do if areas[id].owner == player then out[#out + 1] = copy_area(areas[id]) end end
    return out
end

function P.list() load(); local out = {}; for _, id in ipairs(order) do out[#out + 1] = copy_area(areas[id]) end; return out end

-- ---- rules and the question ------------------------------------------------------------------------------
function P.register_rule(name, fn, opts)
    if type(name) ~= "string" or name == "" then error("protection.register_rule: the first argument is the rule's name (your mod's id)", 2) end
    if type(fn) ~= "function" then error("protection.register_rule: the second argument is a function(x, y, z, player, action)", 2) end
    P.unregister_rule(name)
    rules[#rules + 1] = { name = name, fn = fn, priority = opts and opts.priority or 0, seq = #rules + 1 }
    table.sort(rules, function(a, b) if a.priority ~= b.priority then return a.priority < b.priority end return a.seq < b.seq end)
end

function P.unregister_rule(name)
    for i, r in ipairs(rules) do if r.name == name then table.remove(rules, i); return true end end
    return false
end

function P.set_bypass(player, on) bypass[player] = on or nil end

local function is_op(player)
    return engine and engine.is_player_operator and engine.is_player_operator(player) or false
end

function P.check(x, y, z, player, action)
    load()
    action = action or "edit"
    if player and (bypass[player] or (P.config.operators_bypass and is_op(player))) then return true end
    for _, r in ipairs(rules) do
        local ok, a, b = pcall(r.fn, x, y, z, player, action)
        if not ok then print("[protection] rule " .. r.name .. ": " .. tostring(a))
        elseif a == true then return true
        elseif a == false then return false, b or "This is protected.", nil end
    end
    for _, a in ipairs(P.areas_at(x, y, z)) do
        if a.flags[action] == true then return true end
        local member = player ~= nil and (a.owner == player or a.members[player] ~= nil or (function() for _, n in ipairs(a.members) do if n == player then return true end end end)())
        if not member then
            return false, string.format(P.config.message, a.owner ~= "" and a.owner or "nobody"), a
        end
    end
    return true
end

function P.is_protected(x, y, z, player, action)
    local ok = P.check(x, y, z, player, action)
    return not ok
end

-- ---- claiming --------------------------------------------------------------------------------------------
local function overlaps(lo, hi, a)
    for i = 1, 3 do if hi[i] < a.min[i] or lo[i] > a.max[i] then return false end end
    return true
end

function P.claim(player, min, max, name)
    load()
    local lo, hi = norm_box(min, max)
    local cfg = P.config
    local op = P.config.operators_bypass and is_op(player)
    if not op then
        if volume(lo, hi) > cfg.max_volume then return nil, "That is too big (limit " .. cfg.max_volume .. " blocks)." end
        local mine = 0
        for _, id in ipairs(order) do if areas[id].owner == player then mine = mine + 1 end end
        if mine >= cfg.max_areas_per_player then return nil, "You already have " .. mine .. " areas (limit " .. cfg.max_areas_per_player .. ")." end
        if not cfg.allow_overlap then
            for _, id in ipairs(order) do
                local a = areas[id]
                if a.owner ~= player and overlaps(lo, hi, a) then return nil, "That overlaps " .. (a.owner ~= "" and a.owner or "someone") .. "'s area #" .. a.id .. "." end
            end
        end
    end
    return P.add_area({ owner = player, min = lo, max = hi, name = name })
end

-- ---- the engine's question -------------------------------------------------------------------------------
local ev = rawget(_G, "events")
if ev and ev.on then
    ev.on("before_block_edit", function(e)
        local ok, reason, area = P.check(e.x, e.y, e.z, e.player, "edit")
        if not ok then
            if ev.emit then pcall(ev.emit, "protection:denied", { player = e.player, x = e.x, y = e.y, z = e.z, action = "edit", reason = reason, area = area }) end
            e:cancel(reason)
        end
    end, { name = "protection", priority = "early" })

    ev.on("chat_command", function(e)
        local cmd, rest = e.text:match("^area%s*(%S*)%s*(.*)$")
        if not cmd then return end
        P._command(e, cmd, rest)
    end, { name = "protection" })
end

local function words(s) local t = {}; for w in tostring(s):gmatch("%S+") do t[#t + 1] = w end; return t end

local function can_manage(player, a, is_operator) return is_operator or a.owner == player end

function P._command(e, cmd, rest)
    local player, say = e.player, function(t) if e.reply then e.reply(t) end end
    local op = e.is_operator or is_op(player)
    local w = words(rest)
    e:handle()
    if cmd == "" or cmd == "help" then
        say("/area list | info <id> | here | claim x1 y1 z1 x2 y2 z2 | trust <id> <name> | untrust <id> <name> | remove <id>")
    elseif cmd == "list" then
        local mine = P.areas_of(player)
        if #mine == 0 then say("You have no areas.") end
        for _, a in ipairs(mine) do say(("#%d %s  (%d,%d,%d) - (%d,%d,%d)"):format(a.id, a.name, a.min[1], a.min[2], a.min[3], a.max[1], a.max[2], a.max[3])) end
    elseif cmd == "here" or cmd == "info" then
        local list
        if cmd == "info" and w[1] then local a = P.get_area(tonumber(w[1])); list = a and { a } or {}
        else
            local pl = rawget(_G, "players") and players.get(player)
            local x, y, z
            if pl then x, y, z = pl:pos() end
            if not x then say("I can't tell where you are."); return end
            list = P.areas_at(x, y, z)
        end
        if #list == 0 then say("No area there.") end
        for _, a in ipairs(list) do
            local fs = {}
            for k, v in pairs(a.flags) do fs[#fs + 1] = k .. "=" .. tostring(v) end
            table.sort(fs)
            say(("#%d \"%s\" owner %s, members: %s, flags: %s"):format(a.id, a.name, a.owner, table.concat(a.members, ","), table.concat(fs, ",")))
        end
    elseif cmd == "claim" then
        local n = {}
        for i = 1, 6 do n[i] = tonumber(w[i]) end
        if #n < 6 then say("Usage: /area claim x1 y1 z1 x2 y2 z2 [name]"); return end
        local id, why = P.claim(player, { n[1], n[2], n[3] }, { n[4], n[5], n[6] }, table.concat(w, " ", 7))
        say(id and ("Area #" .. id .. " is yours.") or why)
    elseif cmd == "trust" or cmd == "untrust" or cmd == "remove" or cmd == "flag" then
        local a = P.get_area(tonumber(w[1]))
        if not a then say("There is no area with that number."); return end
        if cmd == "flag" and not op then say("Only operators change flags."); return end
        if not can_manage(player, a, op) then say("That is not your area."); return end
        if cmd == "trust" and w[2] then P.add_member(a.id, w[2]); say(w[2] .. " may build in #" .. a.id .. ".")
        elseif cmd == "untrust" and w[2] then P.remove_member(a.id, w[2]); say(w[2] .. " may not build in #" .. a.id .. " any more.")
        elseif cmd == "remove" then P.remove_area(a.id); say("Area #" .. a.id .. " removed.")
        elseif cmd == "flag" and w[2] and w[3] then
            local v = w[3] == "true" and true or w[3] == "false" and false or nil
            P.set_flag(a.id, w[2], v); say("Flag " .. w[2] .. " is now " .. tostring(v) .. " on #" .. a.id .. ".")
        else say("Usage: /area " .. cmd .. " <id>" .. (cmd == "flag" and " <flag> <true|false|clear>" or (cmd ~= "remove" and " <name>" or ""))) end
    else
        say("Unknown: /area " .. cmd .. " (try /area help)")
    end
end

return P
