-- SPDX-License-Identifier: LGPL-2.1-or-later
-- Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
-- assembly_persist.lua - assemblies (the native `assembly.*`) survive a restart.
--   local persist = require("assembly_persist")
--   persist.enable()            once, where the world runs (a server, a LAN host, single player); safe to call twice
--   persist.save()              now (done by itself: every few seconds when something changed, and when the server stops)
--   persist.interval = 5        seconds between checks
--   persist.filter = function(a) return a:tag() ~= "temporary" end     which assemblies are kept (default: all)
--   persist.on_restore = function(a, saved) ... end                   after one came back (saved: { tag, data, options })
--   persist.enable{ filter = ..., on_restore = ..., interval = ... }    the same, in one call
-- Each assembly is saved with the world (engine.set_storage "assembly:v1"): its blocks (signs and all), where it is, how fast
-- it was going and its tag. They come back a moment after the world starts (when the ground under them has loaded).
-- Only the world this game runs in; blocks of a type the game no longer has come back as air. Docs: docs/guides/assembly.md
-- Test: tests/assembly_persist_test.lua

local json = require("json")
local persist = { interval = 5, delay = 2, key = "assembly:v1" }

local enabled, loaded, clock, sinceCheck, lastSig = false, false, 0, 0, nil

local function authority()
    return engine and engine.is_authority and engine.is_authority() and assembly and assembly.count ~= nil
end

local OPTIONS = { "solid", "carries", "collides", "gravity", "drag", "max_speed" }

local function kept(a) return persist.filter == nil or persist.filter(a) ~= false end

local function snapshot()
    local out = {}
    for _, a in ipairs(assembly.list()) do
        if kept(a) then
            local x, y, z = a:position()
            local vx, vy, vz = a:velocity()
            local ok, text = pcall(function() return a:structure():to_text() end)
            if ok and text then
                local o = {}
                for _, n in ipairs(OPTIONS) do o[n] = a:option(n) end
                local e = { tag = a:tag(), p = { x, y, z }, v = { vx, vy, vz }, t = text, o = o, d = a:data_all() }
                if a.rotation then       -- free rotation (v60): how it is turned, where it turns about, and its spin
                    local yaw, pitch, roll = a:rotation(); local px, py, pz = a:pivot(); local sx, sy, sz, sr = a:spin()
                    e.rot = { yaw, pitch, roll }; e.pivot = { px, py, pz }; e.spin = { sx, sy, sz, sr }
                end
                out[#out + 1] = e
            end
        end
    end
    return out
end

local function signature()
    local parts = {}
    for _, a in ipairs(assembly.list()) do
      if kept(a) then
        local x, y, z = a:position()
        local vx, vy, vz = a:velocity()
        local turn = ""
        if a.rotation then       -- (a spinning body's angle changes all the time: only its rate counts, so it is not saved every second)
            local sx, sy, sz, sr = a:spin()
            if sr ~= 0 then turn = table.concat({ sx, sy, sz, sr }, ",") else turn = table.concat({ a:rotation() }, ",") end
        end
        parts[#parts + 1] = table.concat({ a:id(), a:tag(), a:count(), a:turns(), x, y, z, vx, vy, vz, turn }, ",")
      end
    end
    return table.concat(parts, ";")
end

function persist.save()
    if not (loaded and authority() and engine.set_storage) then return false end
    local list = snapshot()
    engine.set_storage(persist.key, #list > 0 and json.encode(list) or nil)
    lastSig = signature()
    return true
end

-- Brings them back (once). Returns how many.
function persist.load()
    if loaded or not authority() or not engine.get_storage then return 0 end
    loaded = true
    local raw = engine.get_storage(persist.key)
    lastSig = nil
    if not raw or raw == "" then lastSig = signature(); return 0 end
    local list, err = json.decode(raw)
    if type(list) ~= "table" then print("[assembly_persist] saved assemblies unreadable: " .. tostring(err)); return 0 end
    local n = 0
    for _, e in ipairs(list) do
        local s, why = structure.from_text(e.t or "")
        if s and type(e.p) == "table" then
            local opts = { tag = e.tag, data = e.d }
            if type(e.o) == "table" then for k, v in pairs(e.o) do opts[k] = v end end
            local a, why2 = assembly.create(s, e.p[1], e.p[2], e.p[3], opts)
            if a then
                if type(e.v) == "table" then a:set_velocity(e.v[1] or 0, e.v[2] or 0, e.v[3] or 0) end
                if a.set_rotation and type(e.rot) == "table" then       -- free rotation (v60)
                    if type(e.pivot) == "table" and e.pivot[1] then a:set_pivot(e.pivot[1], e.pivot[2], e.pivot[3]) end
                    a:set_rotation(e.rot[1] or 0, e.rot[2] or 0, e.rot[3] or 0, true)
                    if type(e.spin) == "table" and (e.spin[4] or 0) ~= 0 then a:set_spin(e.spin[1], e.spin[2], e.spin[3], e.spin[4]) end
                end
                n = n + 1
                if persist.on_restore then persist.on_restore(a, e) end
            else
                print("[assembly_persist] could not bring one back: " .. tostring(why2))
            end
        else
            print("[assembly_persist] a saved assembly was unreadable: " .. tostring(why))
        end
    end
    lastSig = signature()
    if n > 0 then print("[assembly_persist] " .. n .. " assemblies came back") end
    return n
end

function persist.enable(opts)
    if type(opts) == "table" then
        for _, k in ipairs({ "filter", "on_restore", "interval", "delay", "key" }) do if opts[k] ~= nil then persist[k] = opts[k] end end
    end
    if enabled then return end
    enabled = true
    events.on("update", function(e)
        if not authority() then return end
        clock = clock + (e.dt or 0)
        if not loaded then
            if clock >= persist.delay then persist.load() end
            return
        end
        sinceCheck = sinceCheck + (e.dt or 0)
        if sinceCheck >= persist.interval then
            sinceCheck = 0
            if signature() ~= lastSig then persist.save() end
        end
    end)
    events.on("server_stop", function() persist.save() end)
end

return persist
