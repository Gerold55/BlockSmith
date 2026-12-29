-- SPDX-License-Identifier: LGPL-2.1-or-later
-- Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
-- death_screen: a full-screen "you died" (or game over, or round lost) screen for any game - a tint over the world,
-- a large title, a few lines, and buttons one under another.
--
--   local screen = require("death_screen")
--   screen.open{
--       title = "You Died!",
--       lines = { "Sam fell from a high place", "Every death is a lesson." },
--       buttons = {
--           { label = "Respawn",      action = function() ... end },
--           { label = "Title Screen", action = function() engine.quit_to_menu() end },
--       },
--       on_close = function(chosen) end,     -- the label of the button used, or nil (closed some other way)
--       delay = 1,                           -- seconds before the buttons work (so nobody clicks through it)
--       tint = { { 0.31, 0, 0, 0.38 }, { 0.5, 0.19, 0.19, 0.63 } },      -- top and bottom colours
--   }
--   screen.close()        screen.is_open()
-- A button's action returning false keeps the screen open (to ask "are you sure?": change its `label` there).

local kit = require("ui_kit")
local floor = math.floor
local M = {}
local now, form, chosen, pressed = nil, nil, nil, nil

local TINT = { { 0.31, 0, 0, 0.38 }, { 0.5, 0.19, 0.19, 0.63 } }

local cap1
local function centred(s, cx, y, cap, r, g, b)          -- y is the baseline, with a drop shadow
    cap1 = cap1 or math.max(0.01, ui.text_height(1))
    local scale, o = cap / cap1, math.max(1, floor(cap / 7))
    local x = floor(cx - ui.text_width(s, scale) / 2)
    ui.draw_text(s, x + o, floor(y) + o, scale, r * 0.22, g * 0.22, b * 0.22, 1)
    ui.draw_text(s, x, floor(y), scale, r, g, b, 1)
end

local function draw(f)
    local d = now
    if not d then return end
    local W, H = f.W, f.H
    local k = math.max(1, math.min(4, floor(math.min(W / 320, H / 240) * 2) / 2))
    local top, bottom = (d.tint or TINT)[1], (d.tint or TINT)[2]
    local bands = 32
    for i = 0, bands - 1 do
        local t, y0, y1 = i / (bands - 1), floor(H * i / bands), floor(H * (i + 1) / bands)
        ui.draw_rect(0, y0, W, y1 - y0, top[1] + (bottom[1] - top[1]) * t, top[2] + (bottom[2] - top[2]) * t,
                     top[3] + (bottom[3] - top[3]) * t, top[4] + (bottom[4] - top[4]) * t)
    end
    centred(d.title or "You Died!", W / 2, H * 0.22, 15 * k, 1, 1, 1)
    local y = floor(H * 0.22 + 22 * k)
    for _, line in ipairs(d.lines or {}) do
        centred(line, W / 2, y, 7.5 * k, 1, 1, 1)
        y = y + 17 * k
    end
    local ready = ui.get_time() - d.at >= (d.delay or 1)
    local mx, my = ui.get_mouse()
    local w, h = floor(200 * k), floor(20 * k)
    local x = floor(W / 2 - w / 2)
    y = floor(math.max(H * 0.62, y + 8 * k))
    for _, b in ipairs(d.buttons or {}) do
        local hover = ready and mx >= x and mx < x + w and my >= y and my < y + h
        local state = not ready and "disabled" or hover and "hover" or "normal"
        if not (ui.draw_button and ui.draw_button(x, y, w, h, state)) then
            local v = hover and 0.48 or not ready and 0.18 or 0.34
            ui.draw_rect(x, y, w, h, v, v, v, 1)
        end
        local g = ready and 1 or 0.6
        centred(b.label or "", W / 2, y + (h + 7.5 * k) / 2, 7.5 * k, g, g, hover and 0.63 or g)
        if hover and ui.set_cursor then ui.set_cursor("hand") end
        if f:take_click(x / f.u, y / f.u, w / f.u, h / f.u) and ready then pressed = b end
        -- (on letting go, so the same click can't go on to press something on the screen that follows)
        if pressed == b and f.host_ref.released then
            pressed = nil
            local label = b.label
            if hover and (not b.action or b.action(b) ~= false) then
                chosen = label
                f:close()
                return
            end
        end
        y = y + 24 * k
    end
end

form = kit.form{
    id = "engine:death_screen", fullscreen = true, dim = false, background = false, draw = draw,
    on_close = function()
        local d, what = now, chosen
        now, chosen = nil, nil
        if d and d.on_close then d.on_close(what) end
    end,
}

function M.open(def)
    now, chosen, pressed = def, nil, nil
    def.at = ui.get_time()
    form:open({})
end
function M.close() form:close() end
function M.is_open() return form:is_open() end

return M
