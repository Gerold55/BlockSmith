-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- Status effects on screen, the Minecraft way (the effects themselves are the `effects` library; the Magic mod adds many):
--
--   * In the game: a row of small icons in the top right corner, the good ones on the first row, the harmful ones on the second,
--     with the time left under each. An icon blinks while there are less than 10 seconds left.
--   * With the inventory open: a panel on the left of the window, one box per effect with its icon, name (and level) and time left.
--     When the window is too close to the edge, the boxes shrink to icons only and the name/time shows when you point at one.
--
-- An effect's icon is `icon = "picture.png"` in its definition; without one a coloured square with the first letters is drawn
-- (the effect's `color`). Nothing here changes any effect: it only shows them.
--
--   survival.effects_ui.rows(player)                       -> list of { id, title, level, remaining, duration, color, harmful, icon }
--   survival.effects_ui.draw_icons(W, H)                   the corner icons (called from render_hud)
--   survival.effects_ui.draw_panel(x, y, w, h, s, mx, my, W, H)  the inventory panel for a window at x, y (size w x h) at scale s
--   survival.effects_ui.enabled = false                    turn the whole thing off (the library's plain text list comes back)
local U = { enabled = true }
survival.effects_ui = U

-- the plain "Effects" text list of the effects library would show the same thing twice
if effects then effects.show_hud = false end

local function me() return engine.get_player_name and engine.get_player_name() or nil end

function U.rows(player)
    local out = {}
    if not (effects and effects.list) then return out end
    local ok, list = pcall(effects.list, player or me())
    if not ok or type(list) ~= "table" then return out end
    for _, e in ipairs(list) do
        local d = effects.get_def and effects.get_def(e.id) or {}
        out[#out + 1] = { id = e.id, title = d.title or e.id, level = e.level or 1, remaining = e.remaining or 0,
                          duration = e.duration or e.remaining or 0, color = d.color or { 0.7, 0.7, 0.7 },
                          harmful = d.harmful and true or false, icon = d.icon }
    end
    -- good ones first (Minecraft), then the harmful ones, each by name
    table.sort(out, function(a, b)
        if a.harmful ~= b.harmful then return not a.harmful end
        return a.title < b.title
    end)
    return out
end

local function time_text(sec)
    if effects and effects.time_text then return effects.time_text(sec) end
    sec = math.max(0, math.ceil(sec)); return string.format("%d:%02d", sec // 60, sec % 60)
end
local function level_text(level)
    if level <= 1 then return "" end
    return " " .. ((effects and effects.level_text and effects.level_text(level)) or tostring(level))
end
local function initials(title)
    local words, s = {}, ""
    for w in title:gmatch("%a+") do words[#words + 1] = w end
    if #words >= 2 then s = words[1]:sub(1, 1) .. words[2]:sub(1, 1) else s = (words[1] or "?"):sub(1, 3) end
    return s:upper()
end

-- One icon, `size` pixels square, with a frame (red for harmful ones). `alpha` makes it blink.
local function draw_icon(r, x, y, size, alpha)
    alpha = alpha or 1
    local c = r.color
    local edge = r.harmful and { 0.75, 0.2, 0.2 } or { 0.15, 0.15, 0.17 }
    ui.draw_rect(x, y, size, size, edge[1], edge[2], edge[3], alpha)
    local b = math.max(1, math.floor(size / 12))
    if r.icon and ui.draw_image then
        ui.draw_rect(x + b, y + b, size - 2 * b, size - 2 * b, 0.1, 0.1, 0.12, alpha)
        ui.draw_image(r.icon, x + b, y + b, size - 2 * b, size - 2 * b)
        return
    end
    ui.draw_rect(x + b, y + b, size - 2 * b, size - 2 * b, c[1] * 0.45, c[2] * 0.45, c[3] * 0.45, alpha)
    ui.draw_rect(x + b, y + b, size - 2 * b, (size - 2 * b) * 0.5, c[1] * 0.75, c[2] * 0.75, c[3] * 0.75, alpha)   -- a lighter top half
    local t = initials(r.title)
    local scale = size / (#initials(r.title) > 2 and 46 or 36)
    local tw = ui.text_width and ui.text_width(t, scale) or #t * 8 * scale
    local th = ui.text_height and ui.text_height(scale) or 10 * scale
    ui.draw_text(t, x + (size - tw) / 2 + scale, y + (size - th) / 2 + scale, scale, 0.08, 0.08, 0.1)
    ui.draw_text(t, x + (size - tw) / 2, y + (size - th) / 2, scale, 1, 1, 1)
end

local function blink(r)
    if r.remaining >= 10 then return 1 end
    return 0.45 + 0.55 * math.abs(math.sin(r.remaining * 3.1))
end

-- The corner icons while playing
function U.draw_icons(W, H)
    if not U.enabled then return end
    local rows = U.rows()
    if #rows == 0 then return end
    local size = math.floor(math.max(18, H / 20))
    local gap = math.floor(size * 0.12)
    local label = size / 38
    local th = ui.text_height and ui.text_height(label) or 10 * label
    local row_h = size + th + gap * 3
    local nx, hx = 0, 0
    for _, r in ipairs(rows) do
        local idx
        if r.harmful then hx = hx + 1; idx = hx else nx = nx + 1; idx = nx end
        local x = W - gap - idx * (size + gap)
        local y = gap + (r.harmful and row_h or 0)
        draw_icon(r, x, y, size, blink(r))
        local t = time_text(r.remaining)
        local tw = ui.text_width and ui.text_width(t, label) or #t * 8 * label
        local a = blink(r)
        ui.draw_text(t, x + (size - tw) / 2 + 1, y + size + gap + 1, label, 0.1, 0.1, 0.1)
        ui.draw_text(t, x + (size - tw) / 2, y + size + gap, label, 1 * a, 1 * a, 1 * a)
        if r.level > 1 then
            local lt = (effects and effects.level_text and effects.level_text(r.level)) or tostring(r.level)
            ui.draw_text(lt, x + size - (ui.text_width and ui.text_width(lt, label) or 8 * label) - gap, y + gap, label, 1, 1, 1)
        end
    end
end

-- The panel beside the inventory window: x, y, w, h = the window, s = its scale (1 pixel of the picture)
function U.draw_panel(x, y, w, h, win_scale, mx, my, W, H)
    if not U.enabled then return end
    local s = win_scale * 0.7        -- a little smaller than the window's own pixels, so a full list still fits
    local rows = U.rows()
    if #rows == 0 then return end
    local box_w, box_h = 120 * s, 32 * s
    local gapy = 1 * s
    local margin = 2 * s
    local wide = x - margin - box_w >= 0
    local bw = wide and box_w or (box_h)
    local bx = x - margin - bw
    if bx < 0 then bx = 0 end
    -- too many to fit: squeeze the boxes together
    local step = box_h + gapy
    if #rows * step > H then step = math.max(box_h * 0.5, (H - box_h) / math.max(1, #rows - 1)) end
    local top = y
    if top + (#rows - 1) * step + box_h > H then top = math.max(0, H - ((#rows - 1) * step + box_h)) end
    local hover
    for i, r in ipairs(rows) do
        local by = top + (i - 1) * step
        local a = blink(r)
        ui.draw_rect(bx, by, bw, box_h, 0.1, 0.1, 0.12, 0.92)
        ui.draw_rect(bx + s, by + s, bw - 2 * s, box_h - 2 * s, r.harmful and 0.33 or 0.24, r.harmful and 0.17 or 0.24, r.harmful and 0.17 or 0.26, 0.95)
        local isz = 24 * s
        draw_icon(r, bx + (wide and 4 * s or (box_h - isz) / 2), by + (box_h - isz) / 2, isz, a)
        if wide then
            local ts = s * 0.3
            local name = r.title .. level_text(r.level)
            ui.draw_text(name, bx + 32 * s, by + 5 * s, ts, 1, 1, 1)
            local t = time_text(r.remaining)
            ui.draw_text(t, bx + 32 * s, by + 17 * s, ts, 0.75 * a + 0.2, 0.75 * a + 0.2, 0.75 * a + 0.2)
        end
        if mx and mx >= bx and mx < bx + bw and my >= by and my < by + box_h then hover = { r = r, x = bx, y = by } end
    end
    if hover and not wide and survival.draw_tooltip then
        survival.draw_tooltip({ { text = hover.r.title .. level_text(hover.r.level), color = { 1, 1, 1 } },
                                { text = time_text(hover.r.remaining), color = { 0.65, 0.65, 0.65 } } }, mx, my, W, H, win_scale)
    end
end

local events = rawget(_G, "events") or require("events")
events.on("render_hud", function(e)
    local inv = survival.inventory
    if inv and inv.is_open and inv.is_open() then return end      -- the inventory shows them its own way
    local ok, err = pcall(U.draw_icons, e.W, e.H)
    if not ok and not U._warned then U._warned = true; print("[Survival] effects icons: " .. tostring(err)) end
end)
