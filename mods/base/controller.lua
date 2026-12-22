-- SPDX-License-Identifier: LGPL-2.1-or-later
-- Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
-- controller.lua - the controller's pointer, and its settings (Settings > Controller)
-- ---------------------------------------------------------------------------
-- Game controller support itself is in the engine (engine.gamepad, api/Gamepad.h). This file:
--   * draws the pointer shown in menus while a controller is used (like the legacy console editions: a pixel arrow
--     that dips when A is held). Replace render_gamepad_cursor to give it another look.
--   * ControllerSettings: the list of choices for the Controller tab, and saving them (settings.txt, ui_gp_*).
--
-- C++ calls: render_gamepad_cursor(W, H)   (asks ui.get_mouse() for the pointer's place)
-- ---------------------------------------------------------------------------

print("[UI] controller.lua loaded")

-- ===========================================================================
-- THE POINTER
-- ===========================================================================
local ARROW = {   -- X = white, O = outline
    "O...........",
    "OO..........",
    "OXO.........",
    "OXXO........",
    "OXXXO.......",
    "OXXXXO......",
    "OXXXXXO.....",
    "OXXXXXXO....",
    "OXXXXXXXO...",
    "OXXXXXXXXO..",
    "OXXXXXOOOOO.",
    "OXXOXXO.....",
    "OXO.OXXO....",
    "OO..OXXO....",
    "O....OXXO...",
    ".....OXXO...",
    "......OO....",
}

function render_gamepad_cursor(W, H)
    if not ui or not ui.draw_rect or not ui.get_mouse then return end
    local x, y, pressed = ui.get_mouse()
    local u = math.max(2, math.floor(H / 300 + 0.5))
    local ox, oy = math.floor(x), math.floor(y)
    if pressed then oy = oy + u end
    local fill = pressed and 0.72 or 1.0
    for pass = 1, 2 do                                   -- pass 1: a soft shadow, pass 2: the arrow
        local dx, dy = pass == 1 and u or 0, pass == 1 and u or 0
        for row, line in ipairs(ARROW) do
            local col = 1
            while col <= #line do
                local ch = line:sub(col, col)
                if ch ~= "." then
                    local last = col
                    while last < #line and line:sub(last + 1, last + 1) == ch do last = last + 1 end
                    if pass == 1 then
                        ui.draw_rect(ox + dx + (col - 1) * u, oy + dy + (row - 1) * u, (last - col + 1) * u, u, 0, 0, 0, 0.35)
                    elseif ch == "O" then
                        ui.draw_rect(ox + (col - 1) * u, oy + (row - 1) * u, (last - col + 1) * u, u, 0.06, 0.06, 0.06, 1)
                    else
                        ui.draw_rect(ox + (col - 1) * u, oy + (row - 1) * u, (last - col + 1) * u, u, fill, fill, fill, 1)
                    end
                    col = last + 1
                else
                    col = col + 1
                end
            end
        end
    end
end

-- ===========================================================================
-- SETTINGS
-- ===========================================================================
ControllerSettings = {}
local CS = ControllerSettings

local BUTTONS = { "a", "b", "x", "y", "lb", "rb", "lt", "rt", "l3", "r3", "up", "down", "left", "right", "start", "back" }

local GAME_ACTIONS = {
    { "none", "Not used" }, { "jump", "Jump" }, { "attack", "Attack / Break" }, { "use", "Use / Place" },
    { "sneak", "Sneak (hold)" }, { "sneak_toggle", "Sneak (toggle)" }, { "sprint", "Sprint (hold)" },
    { "sprint_toggle", "Sprint (toggle)" }, { "pick_block", "Pick Block" }, { "drop", "Drop Item" }, { "swap_offhand", "Swap Hands" },
    { "inventory", "Inventory" }, { "chat", "Chat" }, { "command", "Command" }, { "third_person", "Camera View" },
    { "hide_hud", "Hide HUD" }, { "debug_info", "Debug Info" }, { "player_list", "Player List" },
    { "pause", "Pause" }, { "hotbar_prev", "Previous Hotbar Slot" }, { "hotbar_next", "Next Hotbar Slot" },
}
local UI_ACTIONS = {
    { "none", "Not used" }, { "click", "Click" }, { "right_click", "Right Click" }, { "back", "Back / Close" },
    { "scroll_up", "Scroll Up" }, { "scroll_down", "Scroll Down" }, { "inventory", "Close Inventory" },
    { "player_list", "Player List" },
}
local function options_of(list)
    local o = {}
    for _, a in ipairs(list) do o[#o + 1] = { label = a[2], value = a[1] } end
    return o
end
local GAME_OPTS, UI_OPTS = options_of(GAME_ACTIONS), options_of(UI_ACTIONS)

local function pad()   -- (the dedicated server has no controller: nil there)
    local g = engine and engine.gamepad
    return type(g) == "table" and g or nil
end

-- Is any controller there (one the game knows, or one that still needs setting up)? Without one the tab is hidden.
function CS.present()
    local g = pad()
    if not g then return false end
    if g.is_connected() then return true end
    return #g.devices() > 0
end
local function save(key, value) if engine.set_ui_setting then engine.set_ui_setting(key, tostring(value)) end end
local function saved(key) return engine.get_ui_setting and engine.get_ui_setting(key) end

-- Options: id -> { setting name, engine option, to engine, default shown }
local OPTIONS = {
    gp_look   = { key = "gp_look",   opt = "look_speed",   conv = function(v) return v end,       def = 160 },
    gp_dead   = { key = "gp_dead",   opt = "deadzone",     conv = function(v) return v / 100 end, def = 20 },
    gp_cursor = { key = "gp_cursor", opt = "cursor_speed", conv = function(v) return v end,       def = 1000 },
    gp_inv    = { key = "gp_inverty", opt = "invert_y",    conv = function(v) return v ~= 0 end,  def = 0 },
    gp_swap   = { key = "gp_swap",   opt = "swap_sticks",  conv = function(v) return v ~= 0 end,  def = 0 },
    gp_adapt  = { key = "gp_adapt",  opt = "adaptive_triggers", conv = function(v) return v ~= 0 end, def = 1 },
}

local function current_option(id)
    local o = OPTIONS[id]
    local v = tonumber(saved(o.key) or "")
    return v or o.def
end

-- Applies everything saved (called when the game starts and after a reset)
function CS.load()
    local g = pad()
    if not g then return end
    for _, ctx in ipairs({ "game", "ui" }) do
        for _, b in ipairs(BUTTONS) do
            local v = saved("gp_" .. ctx .. "_" .. b)
            if v then
                if v == "none" then g.unbind(b, ctx) else g.bind(b, v, ctx) end
            end
        end
    end
    for id, o in pairs(OPTIONS) do g.set_option(o.opt, o.conv(current_option(id))) end
    if g.set_layout then g.set_layout(saved("gp_layout") or "auto") end
    local dev = saved("gp_device")
    if dev and dev ~= "" then g.use_device(dev) else g.use_device(nil) end
    local on = saved("gp_vib")
    g.set_vibration(on ~= "0", (tonumber(saved("gp_vibs") or "") or 100) / 100)
end

function CS.reset()
    local g = pad()
    if not g then return end
    for _, ctx in ipairs({ "game", "ui" }) do
        for _, b in ipairs(BUTTONS) do if engine.set_ui_setting then engine.set_ui_setting("gp_" .. ctx .. "_" .. b, nil) end end
    end
    for _, o in pairs(OPTIONS) do if engine.set_ui_setting then engine.set_ui_setting(o.key, nil) end end
    if engine.set_ui_setting then
        engine.set_ui_setting("gp_vib", nil); engine.set_ui_setting("gp_vibs", nil)
        engine.set_ui_setting("gp_device", nil); engine.set_ui_setting("gp_layout", nil)
    end
    g.reset_bindings()
    CS.load()
end

-- What the Controller tab shows: { { title, items }, ... } in the settings screen's own item format
function CS.sections()
    local g = pad()
    local out = {}
    if not g then return out end
    local info = g.is_connected() and g.info and g.info() or nil
    local name = info and info.model or (g.is_connected() and g.name() or nil)
    local devices = g.devices and g.devices() or {}
    local features = {}
    if info then
        if info.vibration then features[#features + 1] = "vibration" end
        if info.adaptive_triggers then features[#features + 1] = "adaptive triggers" end
        if info.lightbar then features[#features + 1] = "light bar" end
    end
    local detected = info and (info.model .. (info.connection ~= "unknown" and (", " .. info.connection) or "")
        .. (#features > 0 and (" - " .. table.concat(features, ", ")) or " - no vibration from the game")) or nil
    local head = name and ("Controller: " .. name .. (info and info.connection ~= "unknown" and (" (" .. info.connection .. ")") or ""))
        or "Controller: none found (plug one in or turn it on)"

    local function mode(title, ctx, opts)
        local binds = g.get_bindings(ctx)
        local items = {}
        for _, b in ipairs(BUTTONS) do
            if ctx == "game" or b == "a" or b == "b" or b == "x" or b == "y" or b == "lb" or b == "rb" or b == "start" or b == "back" then
                items[#items + 1] = { id = "gp_" .. ctx .. "_" .. b, gp = true, kind = "dropdown", label = g.button_label(b),
                                      options = opts, value = binds[b] or "none", ctx = ctx, button = b }
            end
        end
        out[#out + 1] = { title = title, items = items }
    end
    -- Which controller, and how its buttons are read. No set-up: pick the controller; if its buttons come out wrong,
    -- pick another layout.
    local setup = {}
    if #devices > 0 then
        local opts = { { label = "Automatic", value = -1 } }
        local cur = -1
        local want = saved("gp_device")
        for _, dv in ipairs(devices) do
            if dv.usable or dv.is_gamepad or dv.active then
                opts[#opts + 1] = { label = dv.name, value = dv.id }
                if want and want ~= "" and dv.guid == want then cur = dv.id end
            end
        end
        setup[#setup + 1] = { id = "gp_device", gp = true, kind = "dropdown", label = "Controller", options = opts, value = cur,
                              note = detected and ("Detected: " .. detected) or nil }
        local lay = saved("gp_layout") or "auto"
        setup[#setup + 1] = { id = "gp_layout", gp = true, kind = "dropdown", label = "Button Layout", value = lay,
                              options = { { label = "Automatic", value = "auto" }, { label = "Xbox", value = "xbox" },
                                          { label = "PlayStation", value = "playstation" }, { label = "Nintendo", value = "nintendo" } },
                              note = "If a button does something else than it says, choose another layout." }
    end
    out[#out + 1] = { title = head, items = setup }
    mode("In the world", "game", GAME_OPTS)
    mode("In menus", "ui", UI_OPTS)

    local function slider(id, label, mn, mx, step, suffix)
        return { id = id, gp = true, label = label, min = mn, max = mx, step = step, suffix = suffix, value = current_option(id) }
    end
    local function toggle(id, label, note)
        return { id = id, gp = true, kind = "toggle", label = label, value = current_option(id), note = note }
    end
    out[#out + 1] = { title = "Sticks", items = {
        slider("gp_look", "Look Speed", 60, 360, 10, " deg/s"),
        toggle("gp_inv", "Invert Look (Y)"),
        toggle("gp_swap", "Swap Sticks (southpaw)"),
        slider("gp_dead", "Dead Zone", 5, 50, 1, "%"),
        slider("gp_cursor", "Pointer Speed", 300, 2400, 100, " px/s"),
    } }
    local vib = saved("gp_vib") ~= "0"
    out[#out + 1] = { title = "Vibration & Triggers", items = {
        { id = "gp_vib", gp = true, kind = "toggle", label = "Vibration", value = vib and 1 or 0,
          note = g.vibration_available() and "Xbox controllers, and PlayStation controllers on USB or Bluetooth." or "Vibration needs Windows." },
        { id = "gp_vibs", gp = true, label = "Vibration Strength", min = 10, max = 100, step = 10, suffix = "%",
          value = tonumber(saved("gp_vibs") or "") or 100 },
    } }
    if info and info.adaptive_triggers then    -- only a DualSense has them
        local sec = out[#out]
        sec.items[#sec.items + 1] = toggle("gp_adapt", "Adaptive Triggers", "The triggers click like real triggers while you play.")
    end
    return out
end

-- A choice was made in the settings screen
function CS.set(item, value)
    local g = pad()
    if not g then return false end
    if item.ctx then                                           -- a button's action
        save(item.id, value)
        if value == "none" then g.unbind(item.button, item.ctx) else g.bind(item.button, value, item.ctx) end
        return true
    end
    if item.id == "gp_device" then
        if value == nil or value == -1 then
            g.use_device(nil); save("gp_device", "")
        else
            for _, dv in ipairs(g.devices()) do
                if dv.id == value then g.use_device(dv.guid ~= "" and dv.guid or dv.id); save("gp_device", dv.guid) end
            end
        end
        return true
    end
    if item.id == "gp_layout" then g.set_layout(value); save("gp_layout", value); return true end
    if item.id == "gp_vib" then save("gp_vib", (value ~= 0 and value ~= false) and 1 or 0); CS.load(); return true end
    if item.id == "gp_vibs" then save("gp_vibs", value); CS.load(); return true end
    local o = OPTIONS[item.id]
    if o then
        save(o.key, value)
        g.set_option(o.opt, o.conv(value))
        return true
    end
    return false
end

CS.load()
