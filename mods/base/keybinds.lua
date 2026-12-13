-- SPDX-License-Identifier: LGPL-2.1-or-later
-- Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
-- keybinds.lua — controls that game mods add to Settings > Controls
-- ---------------------------------------------------------------------------
-- A game mod registers a control and the player can change its key in Settings > Controls, under the
-- heading you give (like Minecraft's mod categories). Client mods have the same thing as
-- client.register_keybind.
--
--   keybinds.register(id, { label = "Open Backpack", default = ui.keys.B, category = "Backpacks" }, function(action, mods)
--       if action == ui.actions.PRESS then ... end
--   end)                    -> a handle { key() = the key code now, name() = its name }
--
--   keybinds.get(id)        the key code now (nil: no such control)        keybinds.name(id)   its name, "B"
--   keybinds.list()         { { action, label, key, key_name, default_key, mod, mod_title, id }, ... } (the Controls screen)
--   keybinds.set(id, key)   -> true, or false + why      keybinds.reset()   every control back to its default
--
-- `id` is a short name (letters, digits, _); make it unique to your mod. The functions run only while playing
-- (not in a menu, not while typing in chat), from the engine's on_key hook. Keyboard keys only; Escape is reserved.
-- ---------------------------------------------------------------------------

keybinds = keybinds or {}
local K = keybinds

local binds, order = {}, {}

local function setting_key(id) return "kb_" .. id:sub(1, 29) end

local function current(b)
    local v = engine.get_ui_setting and tonumber(engine.get_ui_setting(setting_key(b.id)))
    return v and math.floor(v) or b.default
end

function K.register(id, def, fn)
    if type(id) ~= "string" or not id:match("^[%w_]+$") then error("keybinds.register needs an id of letters, digits and _", 2) end
    if type(def) ~= "table" or type(def.default) ~= "number" then error("keybinds.register needs { label = ..., default = a key }", 2) end
    if type(fn) ~= "function" then error("keybinds.register needs a function(action, mods)", 2) end
    if not binds[id] then order[#order + 1] = id end
    local mod_id = (engine and engine.get_current_modname and engine.get_current_modname()) or nil
    local b = { id = id, label = tostring(def.label or id), default = math.floor(def.default),
                category = tostring(def.category or "Mods"), source_mod = mod_id, fn = fn }
    binds[id] = b
    return { key = function() return current(b) end,
             name = function() return engine.key_name and engine.key_name(current(b)) or tostring(current(b)) end }
end

function K.get(id) local b = binds[id]; return b and current(b) or nil end
function K.name(id) local k = K.get(id); return k and engine.key_name and engine.key_name(k) or (k and tostring(k)) or nil end

function K.list()
    local out = {}
    for _, id in ipairs(order) do
        local b = binds[id]
        local key = current(b)
        out[#out + 1] = { action = "gamemod:" .. id, id = id, label = b.label, key = key,
                          key_name = engine.key_name and engine.key_name(key) or tostring(key), default_key = b.default,
                          mod = b.category, mod_title = b.category, source_mod = b.source_mod }
    end
    return out
end

function K.set(id, key)
    local b = binds[id]
    if not b then return false, "Unknown control." end
    if type(key) ~= "number" then return false, "That key can't be used." end
    if key == 256 then return false, "Escape is reserved for menus." end
    if key >= 1000 then return false, "That control needs a keyboard key." end
    if key < 32 or key > 348 then return false, "That key can't be used." end
    if engine.set_ui_setting then engine.set_ui_setting(setting_key(id), key == b.default and nil or tostring(math.floor(key))) end
    return true
end

function K.reset()
    for _, id in ipairs(order) do if engine.set_ui_setting then engine.set_ui_setting(setting_key(id), nil) end end
end

local previous_on_key = on_key
function on_key(key, action, mods, ...)
    for _, id in ipairs(order) do
        local b = binds[id]
        if b and not b.dead and current(b) == key then
            local ok, err = pcall(b.fn, action, mods)
            if not ok then
                b.dead = true
                print("[keybinds] " .. id .. ": " .. tostring(err))
            end
        end
    end
    if previous_on_key then return previous_on_key(key, action, mods, ...) end
end

print("[UI] keybinds.lua loaded")
