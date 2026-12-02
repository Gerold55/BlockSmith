-- mods/fireworks/init.lua

local COLORS = {
    { id = "red",    name = "Red",    rgb = { 1.0, 0.2, 0.2 },  hex = "#ff3333" },
    { id = "green",  name = "Green",  rgb = { 0.2, 1.0, 0.3 },  hex = "#33ff4d" },
    { id = "blue",   name = "Blue",   rgb = { 0.25, 0.5, 1.0 }, hex = "#4080ff" },
    { id = "gold",   name = "Gold",   rgb = { 1.0, 0.85, 0.2 }, hex = "#ffd933" },
    { id = "purple", name = "Purple", rgb = { 0.85, 0.3, 1.0 }, hex = "#d94dff" },
}

local COLOR_BY_ID = {}
for _, c in ipairs(COLORS) do
    COLOR_BY_ID[c.id] = c
end

local SHAPES = {}

-- Classic spherical burst (random points on a sphere shell)
SHAPES.sphere = function()
    local pts = {}
    for i = 1, 90 do
        local u = math.random() * 2 - 1
        local theta = math.random() * math.pi * 2
        local r = math.sqrt(1 - u * u)
        pts[#pts + 1] = { x = r * math.cos(theta), y = u, z = r * math.sin(theta) }
    end
    return pts
end

-- 5-pointed star (2D upright silhouette)
SHAPES.star = function()
    local pts = {}
    local spikes = 5
    local vertices = {}
    for i = 0, spikes * 2 - 1 do
        local angle = (i * math.pi / spikes) + (math.pi / 2)
        local rad = (i % 2 == 0) and 1.15 or 0.48
        vertices[#vertices + 1] = { x = math.cos(angle) * rad, y = math.sin(angle) * rad }
    end
    for i = 1, #vertices do
        local a = vertices[i]
        local b = vertices[(i % #vertices) + 1]
        for step = 0, 7 do
            local t = step / 8
            pts[#pts + 1] = {
                x = a.x + (b.x - a.x) * t,
                y = a.y + (b.y - a.y) * t,
                z = 0,
            }
        end
    end
    return pts
end

-- Heart (parametric heart curve)
SHAPES.heart = function()
    local pts = {}
    local count = 72
    for i = 0, count - 1 do
        local t = (i / count) * math.pi * 2
        local hx = 16 * (math.sin(t) ^ 3)
        local hy = 13 * math.cos(t) - 5 * math.cos(2 * t) - 2 * math.cos(3 * t) - math.cos(4 * t)
        pts[#pts + 1] = { x = hx / 14, y = (hy + 2) / 14, z = 0 }
    end
    return pts
end

-- Saturn (central sphere + tilted gold ring)
SHAPES.saturn = function()
    local pts = {}
    for i = 1, 45 do
        local u = math.random() * 2 - 1
        local theta = math.random() * math.pi * 2
        local r = math.sqrt(1 - u * u) * 0.45
        pts[#pts + 1] = { x = r * math.cos(theta), y = u * 0.45, z = r * math.sin(theta) }
    end
    local tilt = 0.42
    local cos_t, sin_t = math.cos(tilt), math.sin(tilt)
    for i = 0, 59 do
        local a = (i / 60) * math.pi * 2
        local rx = math.cos(a) * 1.25
        local rz = math.sin(a) * 1.25
        pts[#pts + 1] = {
            x = rx * cos_t,
            y = rx * sin_t,
            z = rz,
            color = { 1.0, 0.85, 0.2 },
        }
    end
    return pts
end

-- Voxel face pixel-art grid (1 = spawn spark, 0 = empty)
SHAPES.face = function()
    local grid = {
        "11111111",
        "10011001",
        "10011001",
        "11100111",
        "11000011",
        "11000011",
        "11011011",
        "11111111",
    }
    local pts = {}
    local h = #grid
    for row = 1, h do
        local line = grid[row]
        local w = #line
        for col = 1, w do
            if line:sub(col, col) == "1" then
                pts[#pts + 1] = {
                    x = ((col - 0.5) / w - 0.5) * 1.8,
                    y = (0.5 - (row - 0.5) / h) * 1.8,
                    z = 0,
                }
            end
        end
    end
    return pts
end

local SHAPE_NAMES = { "sphere", "star", "heart", "saturn", "face" }

-- Active rockets and light flashes currently simulating in this client's view
local rockets = {}

-- Helper: spawn the visual explosion burst, dynamic flash, and sound
local function explode_firework(x, y, z, color_def, shape_id)
    local r, g, b = color_def.rgb[1], color_def.rgb[2], color_def.rgb[3]

    local snd = sound.exists("firework_bang") and "firework_bang" or "default_place"
    sound.play(snd, { pos = { x, y, z }, gain = 1.0, pitch = 0.7, max_distance = 96 })

    local builder = SHAPES[shape_id] or SHAPES.sphere
    local points = builder()

    -- Random yaw rotation so flat 2D shapes face different directions
    local yaw = math.random() * math.pi * 2
    local cos_y, sin_y = math.cos(yaw), math.sin(yaw)
    local speed = 13.5

    for _, p in ipairs(points) do
        local rx = p.x * cos_y - p.z * sin_y
        local rz = p.x * sin_y + p.z * cos_y
        local p_col = p.color or color_def.rgb

        particles.spawn({
            pos = { x, y, z },
            velocity = { rx * speed, p.y * speed + 1.5, rz * speed },
            velocity_spread = { 0.35, 0.35, 0.35 },
            gravity = 2.2,
            drag = 2.4,
            life = 1.6,
            size = 0.28,
            size_end = 0.04,
            color = { p_col[1], p_col[2], p_col[3] },
            color_end = { 1, 1, 1 },
            texture = "particle_spark.png",
            glow = true,
            collide = false,
            amount = 1,
        })
    end

    -- Secondary white crackling core
    particles.spawn({
        pos = { x, y, z },
        velocity = { 0, 0, 0 },
        velocity_spread = { 4, 4, 4 },
        gravity = 1.8,
        drag = 2.6,
        life = 0.7,
        size = 0.20,
        size_end = 0.01,
        color = { 1, 1, 1 },
        texture = "particle_spark.png",
        glow = true,
        collide = false,
        amount = 20,
    })

    -- Brief dynamic point light illuminating nearby terrain
    local light_id = sky.add_light(x, y, z, r, g, b, 18, 2.5)
    rockets[#rockets + 1] = {
        is_flash = true,
        light_id = light_id,
        life = 0.35,
        max_life = 0.35,
        x = x, y = y, z = z,
        r = r, g = g, b = b,
    }
end

-- Helper: launch a local visual rocket entity
local function launch_local(x, y, z, color_id, fuse, shape_id)
    local c = COLOR_BY_ID[color_id] or COLORS[math.random(#COLORS)]
    local s = SHAPES[shape_id] and shape_id or SHAPE_NAMES[math.random(#SHAPE_NAMES)]
    local snd = sound.exists("firework_launch") and "firework_launch" or "default_place"
    sound.play(snd, { pos = { x, y, z }, gain = 0.8, pitch = 1.5, max_distance = 64 })

    local light_id = sky.add_light(x, y, z, c.rgb[1], c.rgb[2], c.rgb[3], 8, 1.2)
    rockets[#rockets + 1] = {
        x = x,
        y = y,
        z = z,
        vx = (math.random() - 0.5) * 1.5,
        vy = 18 + math.random() * 4,
        vz = (math.random() - 0.5) * 1.5,
        fuse = fuse or (1.1 + math.random() * 0.4),
        color = c,
        shape = s,
        light_id = light_id,
        trail_timer = 0,
    }
end

-- Broadcast launch to all players (runs on authority) or send request to server
local function trigger_launch(x, y, z, color_id, shape_id)
    color_id = color_id or COLORS[math.random(#COLORS)].id
    shape_id = shape_id or SHAPE_NAMES[math.random(#SHAPE_NAMES)]
    local fuse = string.format("%.2f", 1.1 + math.random() * 0.4)
    local payload = string.format("%.2f,%.2f,%.2f,%s,%s,%s", x, y, z, color_id, fuse, shape_id)

    if engine.is_authority() then
        engine.send_to_all("fireworks:launch", payload)
    else
        engine.send_to_server("fireworks:req", payload)
    end
end

-- Networking: server receives client launch requests and broadcasts to everyone
local prev_mod_msg = on_mod_message
function on_mod_message(name, channel, data, ...)
    if channel == "fireworks:req" then
        local x, y, z, cid, fuse, sid = tostring(data):match("^([%-%d%.]+),([%-%d%.]+),([%-%d%.]+),([%a]+),([%d%.]+),([%a]+)$")
        x, y, z, fuse = tonumber(x), tonumber(y), tonumber(z), tonumber(fuse)
        if x and y and z and COLOR_BY_ID[cid] and SHAPES[sid] and fuse then
            local info = engine.get_player_info(name)
            if info then
                local dx, dy, dz = info.x - x, info.y - y, info.z - z
                if (dx * dx + dy * dy + dz * dz) <= 64 then
                    local safe_fuse = math.min(2.5, math.max(0.5, fuse))
                    engine.send_to_all("fireworks:launch", string.format("%.2f,%.2f,%.2f,%s,%.2f,%s", x, y, z, cid, safe_fuse, sid))
                end
            end
        end
        return
    end
    if prev_mod_msg then return prev_mod_msg(name, channel, data, ...) end
end

-- Networking: clients receive broadcast and spawn the rocket visuals
local prev_srv_msg = on_server_message
function on_server_message(channel, data, ...)
    if channel == "fireworks:launch" then
        local x, y, z, cid, fuse, sid = tostring(data):match("^([%-%d%.]+),([%-%d%.]+),([%-%d%.]+),([%a]+),([%d%.]+),([%a]+)$")
        if x then
            launch_local(tonumber(x), tonumber(y), tonumber(z), cid, tonumber(fuse), sid)
        end
        return
    end
    if prev_srv_msg then return prev_srv_msg(channel, data, ...) end
end

-- Update loop: move rockets, emit smoke/spark trails, and detonate
local prev_update = on_update
function on_update(dt, ...)
    if prev_update then pcall(prev_update, dt, ...) end

    for i = #rockets, 1, -1 do
        local r = rockets[i]
        if r.is_flash then
            r.life = r.life - dt
            if r.life <= 0 then
                sky.remove_light(r.light_id)
                table.remove(rockets, i)
            else
                local fade = (r.life / r.max_life) * 2.5
                sky.move_light(r.light_id, r.x, r.y, r.z, r.r, r.g, r.b, 18, fade)
            end
        else
            r.fuse = r.fuse - dt
            r.x = r.x + r.vx * dt
            r.y = r.y + r.vy * dt
            r.z = r.z + r.vz * dt
            r.vy = r.vy - 2.5 * dt

            sky.move_light(r.light_id, r.x, r.y, r.z)

            r.trail_timer = r.trail_timer + dt
            if r.trail_timer >= 0.03 then
                r.trail_timer = 0
                particles.spawn({
                    pos = { r.x, r.y, r.z },
                    velocity = { (math.random() - 0.5) * 1.2, -2.0, (math.random() - 0.5) * 1.2 },
                    life = 0.45,
                    size = 0.14,
                    size_end = 0.02,
                    color = r.color.rgb,
                    texture = "particle_spark.png",
                    glow = true,
                    collide = false,
                })
                particles.spawn({
                    pos = { r.x, r.y, r.z },
                    velocity = { (math.random() - 0.5) * 0.6, -0.5, (math.random() - 0.5) * 0.6 },
                    life = 0.7,
                    size = 0.18,
                    size_end = 0.35,
                    color = { 0.8, 0.8, 0.8 },
                    texture = "particle_smoke_0.png",
                    collide = false,
                })
            end

            local hit_block = engine.is_opaque(math.floor(r.x), math.floor(r.y + 0.5), math.floor(r.z))
            if r.fuse <= 0 or hit_block then
                sky.remove_light(r.light_id)
                explode_firework(r.x, r.y, r.z, r.color, r.shape)
                table.remove(rockets, i)
            end
        end
    end
end

-- Register a Firework Rocket item for each color
for _, c in ipairs(COLORS) do
    local item_name = "firework_" .. c.id
    engine.register_block(item_name, c.rgb[1], c.rgb[2], c.rgb[3], "firework_rocket.png", nil, {
        description = c.name .. " Firework Rocket",
        inventory_image = "firework_rocket.png",
        tint = true,
    })

    engine.register_item_use(item_name, function(pointed)
        if pointed.repeat_click then return false end

        local lx, ly, lz
        if pointed.above then
            lx, ly, lz = pointed.above.x + 0.5, pointed.above.y + 0.2, pointed.above.z + 0.5
        elseif pointed.player then
            lx, ly, lz = pointed.player.x, pointed.player.y + 1.2, pointed.player.z
        else
            local px, py, pz = engine.get_player_position()
            if not px then return false end
            lx, ly, lz = px, py + 1.2, pz
        end

        trigger_launch(lx, ly, lz, c.id, nil)
        engine.swing_hand()

        if not engine.is_creative() and pointed.slot and pointed.count then
            if pointed.count > 1 then
                hotbar.set_slot(pointed.slot, item_name, pointed.count - 1)
            else
                hotbar.set_slot(pointed.slot, "air", 0)
            end
        end
        return true
    end)
end

-- Register a Firework Launcher block (right-click to launch random colors & shapes)
engine.register_block("firework_launcher", 1, 1, 1, "firework_launcher.png", nil, {
    description = "Firework Launcher",
    hardness = 1.5,
    tool = "axe",
})

local prev_right_click = on_right_click_block
function on_right_click_block(x, y, z, block, held, sneaking, repeat_click, ...)
    if block == "firework_launcher" and not sneaking then
        if not repeat_click then
            trigger_launch(x + 0.5, y + 1.1, z + 0.5, nil, nil)
        end
        return true
    end
    if prev_right_click then
        return prev_right_click(x, y, z, block, held, sneaking, repeat_click, ...)
    end
    return false
end

-- Register creative tab if creative inventory mod is loaded
if creative and creative.register_tab then
    creative.register_tab({ name = "Fireworks", icon = "firework_red" })
end

-- Register crafting recipes if survival mod is loaded
if survival then
    for _, c in ipairs(COLORS) do
        survival.register_craft({
            type = "shapeless",
            output = "firework_" .. c.id,
            count = 3,
            recipe = { "coal", "stick" },
        })
    end
    survival.register_craft({
        output = "firework_launcher",
        recipe = {
            { "planks", "coal",   "planks" },
            { "planks", "stick",  "planks" },
            { "planks", "planks", "planks" },
        },
    })
end

-- Chat command: /firework [color|shape|show] [color|shape]
chat.register_command("firework", "/firework [color] [shape] | show", "Launch a shaped firework or a celebratory show")
local prev_cmd = on_chat_command
function on_chat_command(text, player, is_operator, reply, ...)
    local cmd, arg1, arg2 = text:match("^(%S+)%s*(%S*)%s*(%S*)")
    if cmd == "firework" then
        local px, py, pz
        if player and engine.get_player_info then
            local info = engine.get_player_info(player)
            if info then px, py, pz = info.x, info.y, info.z end
        end
        if not px then px, py, pz = engine.get_player_position() end
        if not px then return true end

        if arg1 == "show" then
            for idx = 1, 7 do
                trigger_launch(
                    px + math.random(-8, 8),
                    py + 1,
                    pz + math.random(-8, 8),
                    COLORS[(idx % #COLORS) + 1].id,
                    SHAPE_NAMES[(idx % #SHAPE_NAMES) + 1]
                )
            end
        else
            local cid = COLOR_BY_ID[arg1] and arg1 or (COLOR_BY_ID[arg2] and arg2 or nil)
            local sid = SHAPES[arg1] and arg1 or (SHAPES[arg2] and arg2 or nil)
            trigger_launch(px, py + 1, pz, cid, sid)
        end
        return true
    end
    if prev_cmd then return prev_cmd(text, player, is_operator, reply, ...) end
    return false
end