-- SPDX-License-Identifier: LGPL-2.1-or-later
-- Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
-- entity_ext.lua - two small upgrades for every entity (mob), loaded by the base mod:
--
--   self.data      a table that belongs to this one mob and is SAVED with the world (numbers, text, booleans, lists, tables).
--                  No on_save / on_spawn needed:   self.data.owner = player;  self.data.tamed = true
--   self:set_scale(0.5)        a smaller or bigger model (1 = as registered; the hitbox stays the same)
--   self:set_rotation(pitch, roll)    tilt in degrees (an arrow in flight, a dead mob on its side)
--
-- Your own on_save / on_spawn keep working exactly as before: whatever on_save returns is still what on_spawn gets back.
-- (Scale, tilt and data are kept in front of it, in a small wrapper; worlds saved before this still load.)
-- Plain tables only in self.data: no functions, no entities (store ids).

local json = require("json")
local MARK = "\1ed1:"

local function wrap_register()
    if not (rawget(_G, "entities") and entities.register) or entities._ext_wrapped then return end
    entities._ext_wrapped = true
    local register = entities.register
    entities.hitboxes = entities.hitboxes or {}     -- name -> { width, height } as registered (entities.hitbox(name) reads it)
    function entities.hitbox(name) local h = entities.hitboxes[name]; if h then return h[1], h[2] end return 0.6, 1.8 end
    entities.register = function(name, def, ...)
        if type(def) ~= "table" then return register(name, def, ...) end
        entities.hitboxes[name] = { (def.hitbox and def.hitbox[1]) or 0.6, (def.hitbox and def.hitbox[2]) or 1.8 }
        local c = {}
        for k, v in pairs(def) do c[k] = v end
        local user_spawn, user_save = def.on_spawn, def.on_save
        c.on_spawn = function(self, d, ...)
            self.data = {}
            if type(d) == "string" and d:sub(1, #MARK) == MARK then
                local ok, t = pcall(json.decode, d:sub(#MARK + 1))
                if ok and type(t) == "table" then
                    self.data = type(t.d) == "table" and t.d or {}
                    if t.s or t.p or t.r then
                        if t.s and self.set_scale then self:set_scale(t.s) end
                        if (t.p or t.r) and self.set_rotation then self:set_rotation(t.p or 0, t.r or 0) end
                    end
                    d = t.u
                end
            end
            if user_spawn then return user_spawn(self, d, ...) end
        end
        c.on_save = function(self, ...)
            local u = user_save and user_save(self, ...) or nil
            local s = self.get_scale and self:get_scale() or 1
            local p, r = 0, 0
            if self.get_rotation then p, r = self:get_rotation() end
            local d = self.data
            local has_data = type(d) == "table" and next(d) ~= nil
            if not has_data and s == 1 and (p or 0) == 0 and (r or 0) == 0 then return u end
            local t = { u = u }
            if has_data then t.d = d end
            if s ~= 1 then t.s = s end
            if (p or 0) ~= 0 then t.p = p end
            if (r or 0) ~= 0 then t.r = r end
            return MARK .. json.encode(t)
        end
        return register(name, c, ...)
    end
end

wrap_register()
return { wrap = wrap_register }
