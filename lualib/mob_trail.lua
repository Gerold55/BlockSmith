-- SPDX-License-Identifier: LGPL-2.1-or-later
-- Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
-- mob_trail.lua - chains of bones that follow a mob's turns and climbs: necks, tails, tentacles, the carriages of a
-- long creature. Loaded by the base mod as `mob_trail`. It uses self:set_bone_rotation, so every player sees it.
--
--   on_step = function(self, dt)
--       mob_trail.record(self, dt)                       -- once a step, before the chains
--       mob_trail.chain(self, { "tail0", "tail1", "tail2" }, { delay = 0.05, spacing = 0.05 })
--       mob_trail.chain(self, { "neck0", "neck1" }, { delay = 0.25, spacing = -0.05, reference = 0.3 })
--   end
--
-- Options (all optional):
--   delay      seconds of history the first bone of the chain looks back (0.05)
--   spacing    seconds more for each bone after it (0.05; negative: each bone is nearer the present, as in a neck)
--   reference  seconds back that counts as "straight" (delay - spacing)
--   yaw        how strongly it bends sideways (1.5)         pitch   how strongly it bends up and down, degrees per block (7.5)
--   sway       1, or -1 if the model bends the wrong way     tilt    1, or -1 the same for up and down
--   max        no joint turns further than this, degrees (30)
--   extra      function(i) -> x, y, z: degrees added to bone i (a wave, a nod); these add up along the chain
--
-- The bones must be parented in order (each the child of the one before). The history is not saved.

local trail = {}
local KEEP = 3.0          -- seconds of history

local function wrap(a) return (a + 180) % 360 - 180 end

function trail.record(self, dt)
    local t = self._trail
    if not t then t = { clock = 0 }; self._trail = t end
    t.clock = t.clock + dt
    local _, y = self:get_pos()
    t[#t + 1] = { at = t.clock, yaw = self:get_yaw() or 0, y = y }
    while t[2] and t[2].at <= t.clock - KEEP do table.remove(t, 1) end
end

-- which way it faced and how high it was, `ago` seconds back
function trail.at(self, ago)
    local t = self._trail
    if not t or #t == 0 then local _, y = self:get_pos(); return self:get_yaw() or 0, y end
    local when = t.clock - math.max(0, ago)
    for i = #t, 1, -1 do
        local b = t[i]
        if b.at <= when then
            local a = t[i + 1]
            if not a then return b.yaw, b.y end
            local f = (when - b.at) / math.max(1e-6, a.at - b.at)
            return b.yaw + wrap(a.yaw - b.yaw) * f, b.y + (a.y - b.y) * f
        end
    end
    return t[1].yaw, t[1].y
end

function trail.chain(self, bones, o)
    o = o or {}
    local delay, spacing = o.delay or 0.05, o.spacing or 0.05
    local ref = o.reference or delay - spacing
    local ry, rh = trail.at(self, ref)
    local gy, gp, max = (o.yaw or 1.5) * (o.sway or 1), (o.pitch or 7.5) * (o.tilt or 1), o.max or 30
    local function clamp(a) return a > max and max or a < -max and -max or a end
    local last_yaw, last_pitch = 0, 0
    for i, bone in ipairs(bones) do
        local yaw, h = trail.at(self, delay + spacing * (i - 1))
        local want_yaw, want_pitch = wrap(yaw - ry) * gy, (h - rh) * gp
        local ex, ey, ez = 0, 0, 0
        if o.extra then ex, ey, ez = o.extra(i) end
        self:set_bone_rotation(bone, clamp(want_pitch - last_pitch) + (ex or 0), clamp(want_yaw - last_yaw) + (ey or 0), ez or 0)
        last_yaw, last_pitch = want_yaw, want_pitch
    end
end

return trail
