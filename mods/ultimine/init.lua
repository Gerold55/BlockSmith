-- Ultimine - break a whole vein, tree or tunnel at once (a stress test of the engine's modding API)
-- ---------------------------------------------------------------------------------------------
--   Hold ` (Settings > Controls > Other > "Ultimine (hold)"): outlines target blocks & opens the left side menu.
--   Hold ` + tap Shift ("Ultimine: next shape"): cycles through shapes in the side menu.
--   Break the block you look at: they all go, with drops, tool wear and hunger like digging each by hand.
--   /ultimine            what it does now        /ultimine max <1-256>   most blocks at once (default 64)

ultimine = ultimine or {}

if not (engine.register_keybind and engine.get_pointed_block and engine.dig_block) then
    print("[Ultimine] The engine is too old: it needs engine.register_keybind, get_pointed_block and dig_block (run apply_modapi.py and rebuild).")
    return
end

local SHAPES = {
    { id = "shapeless",   name = "Shapeless",   tag = "Vein" },
    { id = "tunnel",      name = "Tunnel 1x1",  tag = "1x1"  },
    { id = "tunnel3",     name = "Tunnel 3x3",  tag = "3x3"  },
    { id = "wall3",       name = "Wall 3x3",    tag = "3x3"  },
    { id = "wall5",       name = "Wall 5x5",    tag = "5x5"  },
    { id = "stairs_down", name = "Stairs Down", tag = "Step" },
}
local KEY_HOLD, KEY_SHAPE = "ultimine", "ultimine_shape"
local PER_FRAME = 8
local TUNNEL_LENGTH = 24
local RADIUS = 20

engine.register_keybind(KEY_HOLD, "Ultimine (hold)", 96)           -- `
engine.register_keybind(KEY_SHAPE, "Ultimine: next shape", 340)   -- Left Shift (GLFW_KEY_LEFT_SHIFT = 340)

local function setting(name, default)
    local v = engine.get_ui_setting and tonumber(engine.get_ui_setting(name) or "")
    return v or default
end
local function max_blocks() return math.max(1, math.min(256, math.floor(setting("ultimine_max", 64)))) end

local shape_index = math.max(1, math.min(#SHAPES, math.floor(setting("ultimine_shape", 1))))

-- ---------------------------------------------------------------------------------------------
-- What would be dug
-- ---------------------------------------------------------------------------------------------
local def_cache = {}
local function block_def(name)
    local d = def_cache[name]
    if d == nil then d = engine.get_block_def(name) or false; def_cache[name] = d end
    return d
end

local function takeable(x, y, z, origin_def)
    local name = engine.get_block_name(x, y, z)
    if name == "air" then return false end
    local d = block_def(name)
    if not d or d.hardness < 0 then return false end
    if origin_def and d.tool ~= origin_def.tool then return false end
    return name, d
end

local function by_distance(list, ox, oy, oz)
    table.sort(list, function(a, b)
        local da = (a[1] - ox) ^ 2 + (a[2] - oy) ^ 2 + (a[3] - oz) ^ 2
        local db = (b[1] - ox) ^ 2 + (b[2] - oy) ^ 2 + (b[3] - oz) ^ 2
        return da < db
    end)
    return list
end

local function flood(p, limit)
    local out, seen, queue, head = {}, {}, { { p.x, p.y, p.z } }, 1
    local function key(x, y, z) return x .. "," .. y .. "," .. z end
    seen[key(p.x, p.y, p.z)] = true
    while head <= #queue and #out < limit do
        local c = queue[head]; head = head + 1
        out[#out + 1] = c
        for dx = -1, 1 do for dy = -1, 1 do for dz = -1, 1 do
            if dx ~= 0 or dy ~= 0 or dz ~= 0 then
                local x, y, z = c[1] + dx, c[2] + dy, c[3] + dz
                local k = key(x, y, z)
                if not seen[k] and math.abs(x - p.x) <= RADIUS and math.abs(y - p.y) <= RADIUS and math.abs(z - p.z) <= RADIUS then
                    seen[k] = true
                    if engine.get_block_name(x, y, z) == p.name then queue[#queue + 1] = { x, y, z } end
                end
            end
        end end end
    end
    return out
end

local function axes(p)
    local n = { p.nx, p.ny, p.nz }
    local a = (p.nx ~= 0 and 1) or (p.ny ~= 0 and 2) or 3
    local u, v = (a % 3) + 1, ((a + 1) % 3) + 1
    return a, u, v, -(n[a])
end

local function horizontal_dir(p)
    if p.nx ~= 0 or p.nz ~= 0 then
        return -p.nx, -p.nz
    end
    local yaw = (engine.get_player_yaw and engine.get_player_yaw()) or 0
    local fx, fz = -math.sin(yaw), math.cos(yaw)
    if math.abs(fx) > math.abs(fz) then
        return (fx >= 0 and 1 or -1), 0
    else
        return 0, (fz >= 0 and 1 or -1)
    end
end

local function area(p, half, depth, limit, origin_def)
    local a, u, v, dir = axes(p)
    local out = {}
    for k = 0, depth - 1 do
        for i = -half, half do for j = -half, half do
            local c = { p.x, p.y, p.z }
            c[a] = c[a] + dir * k; c[u] = c[u] + i; c[v] = c[v] + j
            if takeable(c[1], c[2], c[3], origin_def) then out[#out + 1] = c end
        end end
    end
    by_distance(out, p.x, p.y, p.z)
    while #out > limit do out[#out] = nil end
    return out
end

local function stairs_down(p, limit, origin_def)
    local dx, dz = horizontal_dir(p)
    local out = {}
    local steps = math.min(TUNNEL_LENGTH, math.ceil(limit / 3))
    for k = 0, steps - 1 do
        local bx = p.x + dx * k
        local bz = p.z + dz * k
        local by = p.y - k
        for h = 0, 2 do
            if takeable(bx, by + h, bz, origin_def) then
                out[#out + 1] = { bx, by + h, bz }
            end
        end
    end
    by_distance(out, p.x, p.y, p.z)
    while #out > limit do out[#out] = nil end
    return out
end

local function compute(p)
    local limit = max_blocks()
    local origin_def = block_def(p.name)
    local id = SHAPES[shape_index].id
    if id == "shapeless" then return flood(p, limit) end
    if id == "tunnel" then return area(p, 0, math.min(limit, TUNNEL_LENGTH), limit, origin_def) end
    if id == "tunnel3" then return area(p, 1, math.min(math.ceil(limit / 9), TUNNEL_LENGTH), limit, origin_def) end
    if id == "wall3" then return area(p, 1, 1, limit, origin_def) end
    if id == "wall5" then return area(p, 2, 1, limit, origin_def) end
    return stairs_down(p, limit, origin_def)
end

-- ---------------------------------------------------------------------------------------------
-- Side Menu HUD, Preview, and Break
-- ---------------------------------------------------------------------------------------------
local preview = nil
local drawn = 0
local pending = {}
local expected = {}
local tool_at_start
local last_count = 0
local shape_key_was_down = false

local function draw_panel(x, y, w, h, r, g, b, a)
    if ui.draw_rect then
        ui.draw_rect(x, y, w, h, r, g, b, a)
    elseif ui.fill_rect then
        ui.fill_rect(x, y, w, h, r, g, b, a)
    elseif ui.draw_box then
        ui.draw_box(x, y, w, h, r, g, b, a)
    end
end

local function draw_side_menu(W, H)
    local scale = math.max(0.5, H / 720 * 0.55)
    local pad = math.floor(10 * scale)
    local row_h = math.floor(28 * scale)
    local header_h = math.floor(30 * scale)
    local footer_h = math.floor(24 * scale)
    local menu_w = math.floor(215 * scale)
    local menu_h = header_h + (#SHAPES * row_h) + footer_h + pad

    local x0 = math.floor(16 * scale)
    local y0 = math.floor((H - menu_h) / 2)

    -- Outer dark translucent frame + top gold accent line
    draw_panel(x0, y0, menu_w, menu_h, 0.08, 0.09, 0.11, 0.84)
    draw_panel(x0, y0, menu_w, math.max(2, math.floor(3 * scale)), 1.0, 0.84, 0.28, 0.95)

    -- Title
    ui.draw_text("ULTIMINE", x0 + pad, y0 + math.floor(7 * scale), scale * 0.95, 1.0, 0.85, 0.30, 1.0)

    -- Shape list
    local list_y = y0 + header_h
    for i, s in ipairs(SHAPES) do
        local ry = list_y + (i - 1) * row_h
        local active = (i == shape_index)

        if active then
            -- Highlighted row background + left selection indicator bar
            draw_panel(x0 + 4, ry, menu_w - 8, row_h - 2, 1.0, 0.82, 0.25, 0.22)
            draw_panel(x0 + 4, ry, math.max(3, math.floor(4 * scale)), row_h - 2, 1.0, 0.84, 0.28, 1.0)
            ui.draw_text(s.name, x0 + pad + 4, ry + math.floor(5 * scale), scale * 0.9, 1.0, 0.92, 0.45, 1.0)
        else
            ui.draw_text(s.name, x0 + pad + 4, ry + math.floor(5 * scale), scale * 0.9, 0.82, 0.85, 0.90, 0.88)
        end

        -- Right-aligned short badge tag
        local tag_w = ui.text_width(s.tag, scale * 0.78)
        ui.draw_text(s.tag, x0 + menu_w - pad - tag_w, ry + math.floor(7 * scale), scale * 0.78,
                     active and 1.0 or 0.55, active and 0.85 or 0.60, active and 0.35 or 0.68, 0.9)
    end

    -- Footer: active block count & Shift + ` hint
    local fy = list_y + (#SHAPES * row_h) + math.floor(4 * scale)
    draw_panel(x0 + pad, fy - 3, menu_w - pad * 2, 1, 1.0, 1.0, 1.0, 0.15)
    local status = (last_count > 0) and (last_count .. "/" .. max_blocks() .. " blks") or "No target"
    ui.draw_text(status, x0 + pad, fy + 2, scale * 0.78, 0.70, 0.88, 1.0, 0.95)

    local hint = "[Shift + `]"
    local hw = ui.text_width(hint, scale * 0.78)
    ui.draw_text(hint, x0 + menu_w - pad - hw, fy + 2, scale * 0.78, 0.75, 0.78, 0.82, 0.85)
end

local function clear_preview()
    for i = 1, drawn do engine.clear_outline("ultimine_" .. i) end
    drawn = 0
    preview = nil
    last_count = 0
end

local function show(list, p)
    for i, c in ipairs(list) do
        local first = c[1] == p.x and c[2] == p.y and c[3] == p.z
        engine.set_outline("ultimine_" .. i, { x = c[1], y = c[2], z = c[3] }, { x = c[1], y = c[2], z = c[3] },
                           first and "#ffd54a" or "#ffffff")
    end
    for i = #list + 1, drawn do engine.clear_outline("ultimine_" .. i) end
    drawn = #list
end

local function held_tool()
    return hotbar.get_slot(hotbar.get_active_slot() + 1)
end

local function update_preview()
    local p = engine.get_pointed_block(6)
    if not p then clear_preview(); return end
    if preview and preview.shape == shape_index and preview.p.x == p.x and preview.p.y == p.y and preview.p.z == p.z
       and preview.p.nx == p.nx and preview.p.ny == p.ny and preview.p.nz == p.nz then return end
    local list = compute(p)
    preview = { p = p, shape = shape_index, list = list }
    show(list, p)
    last_count = #list
end

local previous_hud = render_hud
function render_hud(W, H)
    if previous_hud then previous_hud(W, H) end

    local holding = engine.is_keybind_down(KEY_HOLD)
    local shape_down = engine.is_keybind_down(KEY_SHAPE)

    -- Cycle shape when holding ` and pressing Left Shift
    if shape_down and not shape_key_was_down and holding then
        shape_index = (shape_index % #SHAPES) + 1
        if engine.set_ui_setting then engine.set_ui_setting("ultimine_shape", tostring(shape_index)) end
        preview = nil
    end
    shape_key_was_down = shape_down

    if holding and not engine.is_paused() and not engine.is_inventory_open() then
        update_preview()
        draw_side_menu(W, H)
    elseif drawn > 0 then
        clear_preview()
    end

    -- Hand over queued blocks
    if #pending > 0 then
        if held_tool() ~= tool_at_start and not engine.is_creative() then
            pending = {}
        else
            for _ = 1, PER_FRAME do
                local c = table.remove(pending, 1)
                if not c then break end
                if engine.get_block_name(c[1], c[2], c[3]) ~= "air" then
                    expected[c[1] .. "," .. c[2] .. "," .. c[3]] = true
                    engine.dig_block(c[1], c[2], c[3])
                end
            end
        end
    end
end

local previous_broken = on_block_broken
function on_block_broken(x, y, z, block, meta, player)
    if previous_broken then previous_broken(x, y, z, block, meta, player) end
    local k = x .. "," .. y .. "," .. z
    if expected[k] then expected[k] = nil; return end
    if player ~= engine.get_player_name() or not engine.is_keybind_down(KEY_HOLD) then return end
    local list
    if preview and preview.p.x == x and preview.p.y == y and preview.p.z == z then
        list = preview.list
    end
    if not list then return end
    tool_at_start = held_tool()
    pending = {}
    for _, c in ipairs(list) do
        if not (c[1] == x and c[2] == y and c[3] == z) then pending[#pending + 1] = c end
    end
    preview = nil
    clear_preview()
end

-- /ultimine
chat.register_command("ultimine", "/ultimine [max <1-256>]", "Ultimine: how many blocks at most, and the shape")
local previous_command = on_chat_command
function on_chat_command(text, player, is_operator, reply)
    local cmd, arg, num = text:match("^(%S+)%s*(%S*)%s*(%S*)")
    if cmd ~= "ultimine" then
        if previous_command then return previous_command(text, player, is_operator, reply) end
        return false
    end
    local say = reply or function(t) chat.send(t, 0.75, 0.85, 1) end
    if arg == "max" and tonumber(num) then
        local n = math.max(1, math.min(256, math.floor(tonumber(num))))
        engine.set_ui_setting("ultimine_max", tostring(n))
        say("Ultimine breaks up to " .. n .. " blocks.")
    else
        say("Ultimine: hold ` and break a block (Shift + ` to change shape). Current: " ..
            SHAPES[shape_index].name .. ", up to " .. max_blocks() .. " blocks. /ultimine max <1-256>")
    end
    return true
end

ultimine.compute = compute
ultimine.shapes = SHAPES
print("[Ultimine] loaded")