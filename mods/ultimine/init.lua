-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- Ultimine - break a whole vein, tree or tunnel at once (a stress test of the engine's modding API)
-- ---------------------------------------------------------------------------------------------
--   Hold ` (Settings > Controls > Other > "Ultimine (hold)"): the blocks that would go are outlined.
--   Break the block you look at: they all go, with drops, tool wear and hunger like digging each by hand.
--   R ("Ultimine: next shape"): shapeless (the connected blocks of the same kind), tunnel 1x1, tunnel 3x3, wall 3x3, wall 5x5.
--   /ultimine            what it does now        /ultimine max <1-256>   most blocks at once (default 64)
--
-- Uses: engine.get_pointed_block, engine.dig_block, engine.register_keybind / is_keybind_down, engine.set_outline,
--       on_block_broken, render_hud, hotbar.get_slot, engine.get_block_def, engine.get/set_ui_setting
-- Runs in your game (singleplayer / hosting). On a server it needs the client-mod version: not done yet.

ultimine = ultimine or {}

-- Needs the engine modules (api/modules, apply_modapi.py). Without them say so instead of failing silently.
if not (engine.register_keybind and engine.get_pointed_block and engine.dig_block) then
    print("[Ultimine] The engine is too old: it needs engine.register_keybind, get_pointed_block and dig_block (run apply_modapi.py and rebuild).")
    return
end

local SHAPES = {
    { id = "shapeless", name = "Shapeless" },
    { id = "tunnel",    name = "Tunnel 1x1" },
    { id = "tunnel3",   name = "Tunnel 3x3" },
    { id = "wall3",     name = "Wall 3x3" },
    { id = "wall5",     name = "Wall 5x5" },
}
local KEY_HOLD, KEY_SHAPE = "ultimine", "ultimine_shape"
local PER_FRAME = 8            -- blocks handed to the engine per frame (it digs them the next frame)
local TUNNEL_LENGTH = 24
local RADIUS = 20              -- shapeless: never further than this from the first block

engine.register_keybind(KEY_HOLD, "Ultimine (hold)", 96)          -- `
engine.register_keybind(KEY_SHAPE, "Ultimine: next shape", 82)    -- R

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

-- A block the shapes may take: it exists, can be dug and belongs to the same tool as the first block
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

-- The connected blocks of the same kind (corners count), nearest first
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

-- Axes: the face you look at points at you (n); digging goes the other way (-n)
local function axes(p)
    local n = { p.nx, p.ny, p.nz }
    local a = (p.nx ~= 0 and 1) or (p.ny ~= 0 and 2) or 3
    local u, v = (a % 3) + 1, ((a + 1) % 3) + 1
    return a, u, v, -(n[a])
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

-- The blocks for the pointed block p (first block included) with the current shape
local function compute(p)
    local limit = max_blocks()
    local origin_def = block_def(p.name)
    local id = SHAPES[shape_index].id
    if id == "shapeless" then return flood(p, limit) end
    if id == "tunnel" then return area(p, 0, math.min(limit, TUNNEL_LENGTH), limit, origin_def) end
    if id == "tunnel3" then return area(p, 1, math.min(math.ceil(limit / 9), TUNNEL_LENGTH), limit, origin_def) end
    if id == "wall3" then return area(p, 1, 1, limit, origin_def) end
    return area(p, 2, 1, limit, origin_def)
end

-- ---------------------------------------------------------------------------------------------
-- Preview, and the break
-- ---------------------------------------------------------------------------------------------
local preview = nil          -- { p = pointed, shape = i, list = { {x,y,z}, ... } } of the block you look at
local drawn = 0              -- outline boxes in the world right now
local pending = {}           -- blocks waiting to be handed to engine.dig_block
local expected = {}          -- "x,y,z" -> true: we asked for it (so on_block_broken doesn't start another ultimine)
local tool_at_start          -- what was in your hand when it started (it stops if that changes: the tool broke)
local last_info              -- "Tunnel 3x3: 27 blocks" for the HUD
local shape_key_was_down = false

local function clear_preview()
    for i = 1, drawn do engine.clear_outline("ultimine_" .. i) end
    drawn = 0
    preview = nil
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
    local name = hotbar.get_slot(hotbar.get_active_slot() + 1)
    return name
end

local function update_preview()
    local p = engine.get_pointed_block(6)
    if not p then clear_preview(); last_info = nil; return end
    if preview and preview.shape == shape_index and preview.p.x == p.x and preview.p.y == p.y and preview.p.z == p.z
       and preview.p.nx == p.nx and preview.p.ny == p.ny and preview.p.nz == p.nz then return end
    local list = compute(p)
    preview = { p = p, shape = shape_index, list = list }
    show(list, p)
    last_info = SHAPES[shape_index].name .. ": " .. #list .. (#list == 1 and " block" or " blocks")
end

events.on("render_hud", function(e)
    local W, H = e.W, e.H

    -- the next shape (a key press, not held)
    local shape_down = engine.is_keybind_down(KEY_SHAPE)
    if shape_down and not shape_key_was_down and engine.is_keybind_down(KEY_HOLD) then
        shape_index = shape_index % #SHAPES + 1
        if engine.set_ui_setting then engine.set_ui_setting("ultimine_shape", tostring(shape_index)) end
        preview = nil
    end
    shape_key_was_down = shape_down

    if engine.is_keybind_down(KEY_HOLD) and not engine.is_paused() and not engine.is_inventory_open() then
        update_preview()
        if last_info then
            local scale = math.max(0.5, H / 720 * 0.6)
            local tw = ui.text_width(last_info, scale)
            ui.draw_text(last_info, (W - tw) / 2, H / 2 + 40 * scale * 2, scale, 1, 0.9, 0.4, 1)
        end
    elseif drawn > 0 then
        clear_preview()
    end

    -- hand over the blocks
    if #pending > 0 then
        if held_tool() ~= tool_at_start and not engine.is_creative() then      -- the tool broke or changed: stop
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
end)

events.on("block_broken", function(e)
    local x = e.x
    local y = e.y
    local z = e.z
    local block = e.block
    local meta = e.meta
    local player = e.player
    local k = x .. "," .. y .. "," .. z
    if expected[k] then expected[k] = nil; return end                       -- one of ours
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
end)

-- /ultimine
chat.register_command("ultimine", "/ultimine [max <1-256>]", "Ultimine: how many blocks at most, and the shape")
events.on("chat_command", function(e)
    local text = e.text
    local player = e.player
    local is_operator = e.is_operator
    local reply = e.reply
    local cmd, arg, num = text:match("^(%S+)%s*(%S*)%s*(%S*)")
    if cmd ~= "ultimine" then
        return false
    end
    local say = reply or function(t) chat.send(t, 0.75, 0.85, 1) end
    if arg == "max" and tonumber(num) then
        local n = math.max(1, math.min(256, math.floor(tonumber(num))))
        engine.set_ui_setting("ultimine_max", tostring(n))
        say("Ultimine breaks up to " .. n .. " blocks.")
    else
        say("Ultimine: hold the key and break a block. Shape: " .. SHAPES[shape_index].name ..
            ", up to " .. max_blocks() .. " blocks. /ultimine max <1-256>")
    end
    return true
end)

ultimine.compute = compute
ultimine.shapes = SHAPES
print("[Ultimine] loaded")
