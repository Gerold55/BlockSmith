-- SPDX-License-Identifier: LGPL-2.1-or-later
-- Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
-- animsync.lua: sounds and effects that stay in step with an animated block picture.
--
--   local animsync = require("animsync")
--   animsync.frame("mymod:tv")                 --> frame (1..n), seconds until the next frame, frames, frame_time
--   animsync.on_frame("mymod:tv", 1, fn)       -- fn(frame) each time the picture reaches frame 1 (nil = every frame)
--   animsync.attach_sound("mymod:tv", { sound = "tv_static", frame = 1, radius = 20 })
--       -- plays the sound at every placed TV near the player, each time the picture reaches `frame`
--
-- It follows the clock the pictures use (engine.get_animation_time), so a click on frame 3 happens when frame 3 is
-- drawn. A sound can't start in the middle: one that is as long as the whole animation starts with the next cycle.
-- Runs on any player's game (it uses render_hud, which also runs after joining a server).

local A = {}
local watchers, attached = {}, {}
local last_step = {}                      -- block -> the frame step last seen
local hooked = false

local function info(block)
    if not engine.get_animation then return nil end
    return engine.get_animation(block)
end
A.info = info

-- The frame showing now: frame (1-based), seconds until the next one, how many frames there are, the frame time
function A.frame(block)
    local a = info(block)
    if not a then return nil end
    local t = engine.get_animation_time()
    local step = math.floor(t / a.frame_time)
    return step % a.frames + 1, (step + 1) * a.frame_time - t, a.frames, a.frame_time, step
end

-- Seconds until the picture next starts its first frame (0 when it just did)
function A.until_cycle(block)
    local f, left, frames, ft = A.frame(block)
    if not f then return nil end
    if f == 1 then return 0 end
    return left + (frames - f) * ft
end

function A.on_frame(block, frame, fn)
    watchers[#watchers + 1] = { block = block, frame = frame, fn = fn }
    A.install()
end

-- sounds at the placed blocks. spec: sound, frame (default 1), radius (default 24), gain, pitch, max_distance, every (play on every n-th
-- time the frame comes round, default 1)
function A.attach_sound(block, spec)
    spec = spec or {}
    attached[#attached + 1] = { block = block, spec = spec, count = 0 }
    A.install()
end

local function near(block, radius)
    if not (engine.find_blocks and engine.get_player_position) then return {} end
    local px, py, pz = engine.get_player_position()
    if not px then return {} end
    px, py, pz = math.floor(px), math.floor(py), math.floor(pz)
    local out = engine.find_blocks(px - radius, py - radius, pz - radius, px + radius, py + radius, pz + radius, block, 64)
    return out or {}
end

local function tick()
    for _, w in ipairs(watchers) do
        local f, _, _, _, step = A.frame(w.block)
        if f and last_step[w] ~= step then
            local first = last_step[w] == nil
            last_step[w] = step
            if not first and (w.frame == nil or w.frame == f) then
                local ok, err = pcall(w.fn, f, w.block)
                if not ok then print("[animsync] " .. tostring(err)) end
            end
        end
    end
    for _, s in ipairs(attached) do
        local f, _, _, _, step = A.frame(s.block)
        if f and last_step[s] ~= step then
            local first = last_step[s] == nil
            last_step[s] = step
            if not first and f == (s.spec.frame or 1) then
                s.count = s.count + 1
                if s.count % (s.spec.every or 1) == 0 and sound and sound.play then
                    for _, p in ipairs(near(s.block, s.spec.radius or 24)) do
                        sound.play(s.spec.sound, { pos = { p.x + 0.5, p.y + 0.5, p.z + 0.5 }, gain = s.spec.gain,
                            pitch = s.spec.pitch, max_distance = s.spec.max_distance or s.spec.radius or 24 })
                    end
                end
            end
        end
    end
end

local events = rawget(_G, "events") or require("events")
function A.install()
    if hooked then return end
    hooked = true
    events.on("render_hud", function() tick() end)
end

return A
