-- SPDX-License-Identifier: LGPL-2.1-or-later
-- Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
-- invcore.lua - the rules of an item screen (pick up, put down, swap, split, shift-move, drag-spread, craft output) as pure
-- functions on plain tables, plus the transaction protocol that makes a screen feel instant while the SERVER stays in charge.
--
--   local invcore = require("invcore")
--   local m = invcore.new(rules)            -- one open screen for one player
--   m:set("s1", { name = "cobble", count = 12 })
--   invcore.click(m, "s1", "left", false)   -- the same code runs on the server (the truth) and in the client (the prediction)
--
-- Slots are named by id (any string: "s1".."s27" storage, "h1".. hotbar, "e:head" equipment, "g1".. crafting grid, "out").
-- A stack is { name, count, meta }. The pointer's stack is m.cursor.
--
-- rules (all optional; a table of plain data can travel to the client, see invcore.rules_from_data):
--   max(name, id)          -> biggest stack in that slot (default 64)
--   accepts(id, stack)     -> may this stack go in that slot (default yes)
--   readonly[id] = true    -> clicks on it do nothing
--   output[id]  = function(m, button, shift) -> true   a slot you can only TAKE from (crafting result); the game decides
--   shift_to(id, stack, m) -> { id, id, ... }          where shift+click sends a stack (default: none)
--   on_change(id, stack_or_nil)                         called after a slot changed (save, armour, ...)
--
-- Prediction protocol (Minecraft's "state id" scheme):
--   client: local action = invcore.predict(m, { op = "click", id = "s3", button = "left" })  -> applies it now, queues it, returns the
--           message to send:  { rev = m.rev, op = ..., ... }
--   server: invcore.serve(m, msg) -> ok, reply     reply = { rev = <new rev>, snapshot = <only when msg was refused> }
--   client: invcore.confirm(m, reply)   takes the server's word: on a refusal the screen is replaced by the snapshot, then the
--           actions still waiting are replayed on top, so a fast player never sees the screen jump back and forth.
-- Output slots and anything the client can't know (rules that are code) are not predicted: predict() returns nil for them and the
-- player's click waits for the server (one round trip).

local invcore = {}
invcore.version = 1

local Model = {}
Model.__index = Model

local function copy(s) return s and { name = s.name, count = s.count, meta = s.meta } or nil end
local function same(a, b) return a.name == b.name and (a.meta or "") == (b.meta or "") end

function invcore.new(rules)
    return setmetatable({ slots = {}, cursor = nil, rev = 0, rules = rules or {}, pending = {}, order = {} }, Model)
end

function Model:get(id) return self.slots[id] end
function Model:set(id, stack)
    if stack and (stack.count or 0) <= 0 then stack = nil end
    if stack and self.slots[id] == nil then self.order[#self.order + 1] = id end
    self.slots[id] = stack and copy(stack) or nil
    local f = self.rules.on_change
    if f then f(id, self.slots[id]) end
end
function Model:max(name, id)
    local r = self.rules
    if r.max then return r.max(name, id) or 64 end
    return 64
end
function Model:accepts(id, stack)
    local f = self.rules.accepts
    return not stack or not f or f(id, stack) ~= false
end
local function limit(m, id, name) return m:max(name, id) end

-- ---------------------------------------------------------------------------------------------------------------------
-- The rules of a click
-- ---------------------------------------------------------------------------------------------------------------------
local function shift_move(m, id, s)
    local targets = m.rules.shift_to and m.rules.shift_to(id, s, m)
    if not targets then return false end
    local moved = false
    for pass = 1, 2 do                                   -- matching stacks first, then empty slots
        for _, tid in ipairs(targets) do
            if s.count <= 0 then break end
            if tid ~= id and m:accepts(tid, s) then
                local t = m.slots[tid]
                local max = limit(m, tid, s.name)
                if pass == 1 and t and same(t, s) and t.count < max then
                    local n = math.min(s.count, max - t.count)
                    t.count, s.count = t.count + n, s.count - n
                    m:set(tid, t); moved = true
                elseif pass == 2 and not t then
                    local n = math.min(s.count, max)
                    m:set(tid, { name = s.name, count = n, meta = s.meta })
                    s.count = s.count - n; moved = true
                end
            end
        end
    end
    m:set(id, s.count > 0 and s or nil)
    return moved
end

-- One click. Returns true if anything changed.
function invcore.click(m, id, button, shift)
    local r = m.rules
    if r.readonly and r.readonly[id] then return false end
    if r.output and r.output[id] then
        local f = r.output[id]
        if type(f) == "function" then return f(m, button, shift) == true end
        return false
    end
    local s = copy(m.slots[id])
    if shift and button == "left" then
        if not s then return false end
        return shift_move(m, id, s)
    end
    local held = m.cursor
    if button == "left" then
        if not held then
            if s then m.cursor = s; m:set(id, nil); return true end
            return false
        elseif not s then
            if not m:accepts(id, held) then return false end
            local n = math.min(held.count, limit(m, id, held.name))
            m:set(id, { name = held.name, count = n, meta = held.meta })
            held.count = held.count - n
            if held.count <= 0 then m.cursor = nil end
            return true
        elseif same(s, held) then
            local n = math.min(held.count, limit(m, id, s.name) - s.count)
            if n <= 0 then return false end
            s.count, held.count = s.count + n, held.count - n
            m:set(id, s)
            if held.count <= 0 then m.cursor = nil end
            return true
        else
            if not m:accepts(id, held) or held.count > limit(m, id, held.name) then return false end
            m:set(id, held); m.cursor = s
            return true
        end
    else                                                    -- right click
        if not held then
            if not s then return false end
            local take = math.ceil(s.count / 2)
            m.cursor = { name = s.name, count = take, meta = s.meta }
            s.count = s.count - take
            m:set(id, s)
            return true
        elseif not s then
            if not m:accepts(id, held) then return false end
            m:set(id, { name = held.name, count = 1, meta = held.meta })
            held.count = held.count - 1
            if held.count <= 0 then m.cursor = nil end
            return true
        elseif same(s, held) and s.count < limit(m, id, s.name) then
            s.count = s.count + 1
            m:set(id, s)
            held.count = held.count - 1
            if held.count <= 0 then m.cursor = nil end
            return true
        end
    end
    return false
end

-- Drag-spread: the pointer holds a stack, the player drags over `ids`. left = share evenly, right = one in each.
function invcore.drag(m, button, ids)
    local held = m.cursor
    if not held or #ids < 2 then return false end
    local usable = {}
    local seen = {}
    for _, id in ipairs(ids) do
        local r = m.rules
        local s = m.slots[id]
        if not seen[id] and not (r.readonly and r.readonly[id]) and not (r.output and r.output[id])
           and (not s or same(s, held)) and m:accepts(id, held) then
            usable[#usable + 1] = id; seen[id] = true
        end
    end
    if #usable < 2 then return false end
    local each = button == "right" and 1 or math.floor(held.count / #usable)
    if each < 1 then return false end
    local changed = false
    for _, id in ipairs(usable) do
        if held.count < each then break end
        local s = m.slots[id]
        local room = limit(m, id, held.name) - (s and s.count or 0)
        local n = math.min(each, room)
        if n > 0 then
            m:set(id, { name = held.name, count = (s and s.count or 0) + n, meta = held.meta })
            held.count = held.count - n; changed = true
        end
    end
    if held.count <= 0 then m.cursor = nil end
    return changed
end

-- The bin: left throws away what the pointer holds, right one of it
function invcore.bin(m, button)
    local h = m.cursor
    if not h then return false end
    if button == "right" then h.count = h.count - 1 else h.count = 0 end
    if h.count <= 0 then m.cursor = nil end
    return true
end

-- A whole transaction message ({ op = "click"|"drag"|"bin", ... }) applied once
local function run(m, a)
    if a.op == "click" and type(a.id) == "string" then return invcore.click(m, a.id, a.button == "right" and "right" or "left", a.shift == true) end
    if a.op == "drag" and type(a.ids) == "table" and #a.ids <= 64 then return invcore.drag(m, a.button == "right" and "right" or "left", a.ids) end
    if a.op == "bin" then return invcore.bin(m, a.button == "right" and "right" or "left") end
    return false
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Snapshots (what travels back after a refusal) - plain data
-- ---------------------------------------------------------------------------------------------------------------------
function invcore.snapshot(m)
    local s = { rev = m.rev, slots = {}, cursor = copy(m.cursor) }
    for id, st in pairs(m.slots) do s.slots[id] = copy(st) end
    return s
end
function invcore.restore(m, snap)
    m.slots, m.order = {}, {}
    for id, st in pairs(snap.slots or {}) do m.slots[id] = copy(st); m.order[#m.order + 1] = id end
    table.sort(m.order)
    m.cursor = copy(snap.cursor)
    m.rev = snap.rev or m.rev
    local f = m.rules.on_change
    if f then for id in pairs(m.slots) do f(id, m.slots[id]) end end
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Server side: the truth
-- ---------------------------------------------------------------------------------------------------------------------
-- A message is accepted when it was made against the screen's current revision. Otherwise it is refused and the player gets the
-- real screen back (their game then replays whatever it still has waiting).
function invcore.serve(m, msg)
    if type(msg) ~= "table" then return false, { rev = m.rev, snapshot = invcore.snapshot(m) } end
    if msg.rev ~= m.rev then return false, { rev = m.rev, snapshot = invcore.snapshot(m) } end
    local before = invcore.snapshot(m)
    local ok = run(m, msg)
    if not ok then return false, { rev = m.rev, snapshot = before } end   -- nothing happened: the client must undo its guess
    m.rev = m.rev + 1
    return true, { rev = m.rev }
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Client side: the guess
-- ---------------------------------------------------------------------------------------------------------------------
-- Rules a client can run, from plain data: { max = { default = 64, name = n }, readonly = {id=true}, output = {id=true},
--   accepts = { id = { item = true, ... } }, shift = { id = { targets... } } }
function invcore.rules_from_data(d)
    d = d or {}
    local rules = { readonly = d.readonly or {}, predict_blocked = d.output or {} }
    rules.max = function(name) return (d.max and (d.max[name] or d.max.default)) or 64 end
    if d.accepts then rules.accepts = function(id, st) local a = d.accepts[id]; return a == nil or a[st.name] == true end end
    if d.shift then rules.shift_to = function(id) return d.shift[id] end end
    rules.output = {}                                  -- (taking a result: the server only)
    return rules
end

-- Apply an action now and remember it. Returns the message to send, or nil when the client can't know the answer (wait for the server).
function invcore.predict(m, a)
    local r = m.rules
    if r.predict_blocked and a.id and r.predict_blocked[a.id] then return nil end
    if a.op == "click" and a.shift and not r.shift_to then return nil end
    local msg = { rev = m.rev, op = a.op, id = a.id, ids = a.ids, button = a.button, shift = a.shift }
    local ok = run(m, a)
    if not ok then return nil end
    m.pending[#m.pending + 1] = msg
    m.rev = m.rev + 1                                  -- (the server's number after it accepts this one)
    return msg
end

-- The server answered one message. reply = { rev, snapshot? }.
-- Accepted: the guess was right, drop it from the queue. Refused (or the server changed the screen itself - invcore.touch):
-- the screen is replaced by the snapshot and the guesses still waiting are dropped; the server refuses those too (they were made
-- against an older state), so the player sees the true screen at once and just clicks again. (Only happens on a refused click.)
function invcore.confirm(m, reply)
    if type(reply) ~= "table" then return end
    if reply.snapshot then
        m.pending = {}
        invcore.restore(m, reply.snapshot)
    else
        table.remove(m.pending, 1)
    end
end

-- The server changed the screen itself (a machine finished, an item was given): new revision + the snapshot to send the player
function invcore.touch(m)
    m.rev = m.rev + 1
    return { rev = m.rev, snapshot = invcore.snapshot(m) }
end

-- Items for a forms `slots` widget, in the order of `ids` (false = empty slot)
function invcore.items(m, ids)
    local out = {}
    for i, id in ipairs(ids) do
        local s = m.slots[id]
        out[i] = s and { name = s.name, count = s.count } or false
    end
    return out
end

return invcore
