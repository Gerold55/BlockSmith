-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- forgecraft/forge_ui.lua: the look the Forgecraft screens share (Tinkers'-style: a light grey panel, sunken slots, your inventory underneath).
--   local fui = require("forge_ui")
--   fui.form{ id, width = 11, height = 10, draw = function(D, f, state) ... end }   -- D draws in slot units, centred and scaled to fit
--   D.panel(x, y, w, h)  D.sunken(x, y, w, h)  D.rect(...)  D.label(x, y, text, size, color)  D.slot(x, y, size, item, count, tooltip) -> click
--   D.button(x, y, w, h, text, enabled) -> true when clicked      fui.inventory(D, x, y, on_click(name, count, button))
local kit = require("ui_kit")
local fui = {}
fui.PANEL, fui.SLOT_BG, fui.DARK, fui.LIGHT = { 0.776, 0.776, 0.776, 1 }, { 0.545, 0.545, 0.545, 1 }, { 0.22, 0.22, 0.22, 1 }, { 1, 1, 1, 1 }

function fui.drawer(f, bx, by, k)
    local D = { k = k, f = f }
    function D.rect(x, y, w, h, c) f:rect(bx + x * k, by + y * k, w * k, h * k, c) end
    function D.label(x, y, text, size, c) f:label(bx + x * k, by + y * k, text, { size = (size or 0.45) * 0.72 * k, color = c or { 0.25, 0.25, 0.25 } }) end
    function D.panel(x, y, w, h)
        D.rect(x - 0.04, y - 0.04, w + 0.08, h + 0.08, { 0, 0, 0, 1 })
        D.rect(x, y, w, h, fui.PANEL)
        D.rect(x, y, w, 0.05, fui.LIGHT); D.rect(x, y, 0.05, h, fui.LIGHT)
        D.rect(x, y + h - 0.05, w, 0.05, { 0.33, 0.33, 0.33, 1 }); D.rect(x + w - 0.05, y, 0.05, h, { 0.33, 0.33, 0.33, 1 })
    end
    function D.sunken(x, y, w, h, c)
        D.rect(x, y, w, h, c or fui.SLOT_BG)
        D.rect(x, y, w, 0.05, fui.DARK); D.rect(x, y, 0.05, h, fui.DARK)
        D.rect(x, y + h - 0.05, w, 0.05, fui.LIGHT); D.rect(x + w - 0.05, y, 0.05, h, fui.LIGHT)
    end
    function D.hovered(x, y, w, h) return f:hovered(bx + x * k, by + y * k, w * k, h * k) end
    function D.click(x, y, w, h) return f:take_click(bx + x * k, by + y * k, w * k, h * k, "any") end
    function D.slot(x, y, w, name, count, tip, opts)
        opts = opts or {}
        D.sunken(x, y, w, w, opts.selected and { 0.7, 0.62, 0.3, 1 } or nil)
        local hot = D.hovered(x, y, w, w)
        if name and name ~= "" then
            local px, py = f:px(bx + (x + w * 0.08) * k, by + (y + w * 0.08) * k)
            if ui.draw_block_icon then ui.draw_block_icon(name, px, py, w * 0.84 * k * f.u) end
            if opts.dim then D.rect(x + 0.05, y + 0.05, w - 0.1, w - 0.1, { 0.5, 0.5, 0.5, 0.55 }) end
            if count and count > 1 then
                local s = 0.36 * k
                local tw = f:text_width(tostring(count), s)
                f:label(bx + (x + w) * k - tw - 0.06 * k, by + (y + w - 0.38) * k, tostring(count), { size = s, color = { 1, 1, 1 } })
            end
            if hot and tip then f:tooltip(bx + x * k, by + y * k, w * k, w * k, tip) end
        end
        if hot then D.rect(x + 0.05, y + 0.05, w - 0.1, w - 0.1, { 1, 1, 1, 0.35 }) end
        return D.click(x, y, w, w)
    end
    function D.button(x, y, w, h, text, enabled, selected)
        local c = enabled == false and { 0.62, 0.62, 0.62, 1 } or selected and { 0.7, 0.62, 0.3, 1 } or { 0.5, 0.5, 0.55, 1 }
        D.sunken(x, y, w, h, c)
        if enabled ~= false and D.hovered(x, y, w, h) then D.rect(x + 0.05, y + 0.05, w - 0.1, h - 0.1, { 1, 1, 1, 0.25 }) end
        local tw = f:text_width(text, 0.42 * 0.72 * k) / k
        D.label(x + (w - tw) / 2, y + h / 2 - 0.15, text, 0.42, enabled == false and { 0.4, 0.4, 0.4 } or { 1, 1, 1 })
        local c2 = D.click(x, y, w, h)
        return enabled ~= false and c2 ~= nil
    end
    return D
end

-- A form of LW x LH slot units, centred in the window and scaled to fit
function fui.form(def)
    local LW, LH = def.width, def.height
    return kit.form{ id = def.id, fullscreen = true, draw = function(f, state)
        local k = math.min(f.w_units * 0.94 / LW, f.h_units * 0.94 / LH)
        local D = fui.drawer(f, (f.w_units - LW * k) / 2, (f.h_units - LH * k) / 2, k)
        def.draw(D, f, state)
    end }
end

-- Your inventory (27 slots and the hotbar) at x, y (slot units); on_click(name, count, button, shift) when you click an item
function fui.inventory(D, x, y, on_click, label)
    D.label(x, y - 0.55, label or "Inventory", 0.42)
    local inv = survival and survival.inventory
    if inv and inv.size then
        for i = 1, inv.size() do
            local cx, cy = x + ((i - 1) % 9), y + math.floor((i - 1) / 9)
            local name, count = inv.get(i)
            local c = D.slot(cx, cy, 1.0, name, count, name)
            if c and name and name ~= "" then on_click(name, count, c.button, c.shift) end
        end
    end
    for i = 1, hotbar.get_slot_count() do
        local name, count = hotbar.get_slot(i)
        if name == "" then name = nil end
        local c = D.slot(x + (i - 1), y + 3.23, 1.0, name, count, name)
        if c and name then on_click(name, count, c.button, c.shift) end
    end
end
return fui
