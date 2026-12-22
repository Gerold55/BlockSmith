-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- The Biome Compass (item "biomefinder:compass"). Hold it and a dial appears at the top right of the screen:
--   * the letters N E S W turn around the dial as you turn, so the top of the dial is where you are looking;
--   * a coloured dot for the nearest spot of every biome around you: the direction on the dial, the distance as how far from the centre;
--   * a list under the dial: biome, an arrow pointing to it, how far, and its x / z.
--   * right-click with the compass in your hand to pick the next biome on the list; the picked one is ringed on the dial and
--     the normal /findbiome arrow at the top of the screen follows it. Right-click while sneaking to switch the picking off.
-- Settings for other mods:  biomefinder.compass = { radius = 480, step = 32, rows = 8, refresh = 25 }  (blocks, blocks, lines, seconds)
biomefinder = biomefinder or {}
local floor, sqrt, sin, cos, rad = math.floor, math.sqrt, math.sin, math.cos, math.rad
biomefinder.compass = biomefinder.compass or { radius = 480, step = 32, rows = 8, refresh = 25, move = 48 }
local C = biomefinder.compass
local ITEM = "biomefinder:compass"

if engine and engine.register_block then
    engine.register_block(ITEM, 1, 1, 1, "biome_compass.png", nil, { description = "Biome Compass\nHold it to see every nearby biome.\nRight-click: pick the next one.", inventory_image = "biome_compass.png" })
end
if survival and survival.register_craft then
    survival.register_craft({ id = "biomefinder:compass", output = ITEM, count = 1,
        recipe = { { "", "iron_ingot", "" }, { "iron_ingot", "redstone", "iron_ingot" }, { "", "iron_ingot", "" } } })
end
if creative and creative.register_tab then pcall(creative.register_tab, { name = "Biome Finder", icon = ITEM, items = { ITEM } }) end

-- colours (0..1) per biome; unknown (modded) biomes get a stable colour made from the name
local COL = {
    plains = { .55, .85, .35 }, forest = { .15, .6, .2 }, birch_forest = { .55, .8, .45 }, dark_forest = { .1, .35, .15 },
    flower_forest = { .95, .5, .8 }, taiga = { .2, .5, .4 }, snowy_plains = { .92, .96, 1 }, snowy_taiga = { .7, .85, .9 },
    windswept_hills = { .6, .65, .6 }, meadow = { .6, .9, .6 }, snowy_grove = { .8, .9, 1 }, mountains = { .72, .72, .78 },
    savanna = { .85, .75, .3 }, desert = { .95, .85, .5 }, badlands = { .85, .45, .2 }, jungle = { .1, .8, .25 }, swamp = { .35, .45, .25 },
    basalt_hills = { .35, .35, .4 }, sulfur_flats = { .85, .8, .3 }, beach = { .95, .9, .65 }, river = { .3, .55, 1 }, frozen_river = { .6, .8, .95 },
    ocean = { .15, .35, .85 }, deep_ocean = { .08, .18, .55 }, cold_ocean = { .2, .45, .8 }, warm_ocean = { .1, .75, .8 }, frozen_ocean = { .65, .8, 1 },
}
function biomefinder.color(name)
    if COL[name] then return COL[name] end
    local h = 0; for i = 1, #name do h = (h * 31 + name:byte(i)) % 997 end
    local a = h / 997 * 6.2832
    return { .55 + .4 * sin(a), .55 + .4 * sin(a + 2.1), .55 + .4 * sin(a + 4.2) }
end

local state = { survey = nil, list = {}, cx = nil, cz = nil, age = 1e9, pick = nil, listed_at = nil }
local function title(n) return (n:gsub("_", " ")) end

local function holding()
    if not (hotbar and hotbar.get_active_slot and hotbar.get_slot_block) then return false end
    return hotbar.get_slot_block(hotbar.get_active_slot()) == ITEM
end
biomefinder.compass_held = holding

-- the list refreshes by itself: after C.refresh seconds or when you have walked C.move blocks
local function keep_fresh(px, pz, dt)
    state.age = state.age + dt
    if state.survey then
        if state.survey:step(240) then
            state.list = state.survey:result(); state.cx, state.cz = state.survey.cx, state.survey.cz; state.age = 0
            if state.pick and not state.list_has(state.pick) then state.pick = nil end
            state.survey = nil
        end
        return
    end
    local moved = state.cx and sqrt((px - state.cx) ^ 2 + (pz - state.cz) ^ 2) or 1e9
    if state.age > C.refresh or moved > C.move then
        state.survey = biomefinder.survey(px, pz, { radius = C.radius, step = C.step })
    end
end
function state.list_has(name) for _, b in ipairs(state.list) do if b.name == name then return true end end return false end

local function pick_next(sneak)
    if sneak then state.pick = nil; biomefinder.target = nil; return end
    if #state.list == 0 then return end
    local px, _, pz = engine.get_player_position()
    local here = px and get_biome(floor(px), floor(pz))
    local others = {}                                  -- (the biome you stand in is not a destination)
    for _, b in ipairs(state.list) do if b.name ~= here then others[#others + 1] = b end end
    if #others == 0 then return end
    local idx = 0
    for i, b in ipairs(others) do if b.name == state.pick then idx = i end end
    local nxt = others[idx % #others + 1]
    state.pick = nxt.name
    biomefinder.target = { name = nxt.name, x = nxt.x, z = nxt.z }
end
biomefinder.compass_pick = pick_next

if engine and engine.register_item_use then
    engine.register_item_use(ITEM, function(pointed)
        if pointed and pointed.repeat_click then return false end
        local sneak = false
        if engine.player_input then local i = engine.player_input(engine.get_player_name and engine.get_player_name()); sneak = i and i.sneak or false end
        pick_next(sneak)
        return true
    end)
end

local function arrow(cx, cy, a, size, r, g, b, al)       -- a triangle pointing at angle a (degrees; 0 = up, positive = clockwise)
    local s, c = sin(rad(a)), cos(rad(a))
    local function pt(f, side) return cx + s * f + c * side, cy - c * f + s * side end
    local x1, y1 = pt(size, 0); local x2, y2 = pt(-size * .7, size * .6); local x3, y3 = pt(-size * .35, 0); local x4, y4 = pt(-size * .7, -size * .6)
    ui.draw_triangle(x1, y1, x2, y2, x3, y3, r, g, b, al or 1); ui.draw_triangle(x1, y1, x3, y3, x4, y4, r, g, b, al or 1)
end

local last_t = nil
if events and events.on then
    events.on("render_hud", function(e)
        if not (ui and ui.draw_circle and ui.draw_text and e and e.W and holding()) then return end
        local px, _, pz = engine.get_player_position()
        if not px then return end
        local now = ui.get_time and ui.get_time() or 0
        local dt = last_t and math.min(0.25, math.max(0, now - last_t)) or 0.016; last_t = now
        keep_fresh(px, pz, dt)
        local yaw = engine.get_player_look and engine.get_player_look() or 0
        local R = 58
        local cx, cy = e.W - R - 24, R + 24
        -- the dial
        ui.draw_circle(cx, cy, R + 5, 0.20, 0.14, 0.05, 0.95)
        ui.draw_ring(cx, cy, R + 4, 3, 0.85, 0.66, 0.25, 1)
        ui.draw_circle(cx, cy, R, 0.10, 0.15, 0.18, 0.92)
        ui.draw_ring(cx, cy, R * 0.5, 1, 0.35, 0.45, 0.5, 0.6)
        ui.draw_ring(cx, cy, R * 0.99, 1, 0.35, 0.45, 0.5, 0.6)
        -- N E S W (north is -z): they turn as you turn
        for _, p in ipairs({ { "N", 0, -1, 1, .3, .25 }, { "E", 1, 0, .9, .9, .8 }, { "S", 0, 1, .9, .9, .8 }, { "W", -1, 0, .9, .9, .8 } }) do
            local a = rad(biomefinder.turn(p[2], p[3], yaw))
            local lx, ly = cx + sin(a) * (R - 9), cy - cos(a) * (R - 9)
            ui.draw_text(p[1], lx - 3, ly + 5, 1.5, p[4], p[5], p[6], 1)
        end
        -- where you are looking
        ui.draw_triangle(cx, cy - R - 12, cx - 5, cy - R - 3, cx + 5, cy - R - 3, 1, 1, 1, 0.95)
        -- a dot per biome: direction = angle on the dial, distance = how far out
        for _, b in ipairs(state.list) do
            local dx, dz = b.x - px, b.z - pz
            local d = sqrt(dx * dx + dz * dz)
            local a = rad(biomefinder.turn(dx, dz, yaw))
            local rr = sqrt(math.min(1, d / C.radius)) * (R - 16)      -- (square root: the near ones do not all pile up in the middle)
            local x, y = cx + sin(a) * rr, cy - cos(a) * rr
            local col = biomefinder.color(b.name)
            if b.name == state.pick then ui.draw_ring(x, y, 7, 2, 1, 1, 1, 1) end
            ui.draw_circle(x, y, 4, 0, 0, 0, 0.9); ui.draw_circle(x, y, 3, col[1], col[2], col[3], 1)
        end
        ui.draw_circle(cx, cy, 2.5, 1, 1, 1, 1)
        -- the list: colour, arrow, name, distance (and x / z), nearest first
        local y = cy + R + 16
        local here = get_biome(floor(px), floor(pz))
        local rows = 0
        local x0 = e.W - 262
        ui.draw_rect(x0 - 6, y - 6, 256, 6 + (C.rows + 1) * 18, 0, 0, 0, 0.5)
        local col = biomefinder.color(here or "plains")
        ui.draw_text("You: " .. title(here or "?"), x0 + 4, y + 11, 1.5, col[1], col[2], col[3], 1)
        y = y + 18
        for _, b in ipairs(state.list) do
            if b.name ~= here and rows < C.rows then
                rows = rows + 1
                local dx, dz = b.x - px, b.z - pz
                local c2 = biomefinder.color(b.name)
                local a = biomefinder.turn(dx, dz, yaw)
                local sel = b.name == state.pick
                ui.draw_rect(x0, y + 2, 5, 11, c2[1], c2[2], c2[3], 1)
                arrow(x0 + 18, y + 8, a, 6, 1, 0.85, 0.3, 1)
                local label = string.format("%s  %d m", title(b.name), floor(sqrt(dx * dx + dz * dz) + 0.5))
                ui.draw_text(label, x0 + 30, y + 12, 1.25, sel and 1 or .9, sel and .85 or .9, sel and .3 or .85, 1)
                y = y + 18
            end
        end
        if #state.list == 0 then ui.draw_text("Looking around...", x0 + 4, y + 12, 1.3, .8, .8, .8, 1) end
        if state.pick then
            local t = biomefinder.target
            if t then ui.draw_text(string.format("Heading: %s  x %d  z %d", title(t.name), t.x, t.z), x0 + 4, cy + R + 16 + (C.rows + 1) * 18 + 14, 1.2, 1, .85, .3, 1) end
        end
    end)
end
