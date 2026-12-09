-- Scaffolding (Craft & Ruin / BlockSmith)

climbing = climbing or {}
local K = climbing
K.blocks = K.blocks or {}
K.speed = K.speed or 3.5
K.slide = K.slide or 0.8
K.move_speed = K.move_speed or 4.3
function K.register(name) K.blocks[name] = true end
function K.is_climbable(name) return K.blocks[name] == true end

local MAX_DIST = 6
local UNSUPPORTED_DIST = 7
local DIRS = { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }
local PROBE_R = 0.36

local physics_active = false
local suppress_place_hook = false

local function me()
    return engine.get_player_name and engine.get_player_name()
end

local function is_scaffold_at(x, y, z)
    return engine.get_block_name(x, y, z) == "scaffolding"
end

local function is_air_like(x, y, z)
    local n = engine.get_block_name(x, y, z)
    if (not n) or n == "" or n == "air" then
        return true
    end
    return engine.is_replaceable and engine.is_replaceable(x, y, z) or false
end

local function is_support(x, y, z)
    local n = engine.get_block_name(x, y, z)
    if n == "scaffolding" then
        return false
    end
    return engine.is_opaque and engine.is_opaque(x, y, z) or false
end

local function touches_scaffold_xz(x, y, z)
    local by = math.floor(y)
    local offsets = {
        { 0, 0 },
        { -PROBE_R, 0 }, { PROBE_R, 0 },
        { 0, -PROBE_R }, { 0, PROBE_R },
        { -PROBE_R, -PROBE_R }, { PROBE_R, -PROBE_R },
        { -PROBE_R, PROBE_R }, { PROBE_R, PROBE_R },
    }
    for _, o in ipairs(offsets) do
        if is_scaffold_at(math.floor(x + o[1]), by, math.floor(z + o[2])) then
            return true
        end
    end
    return false
end

local function is_column_grounded(x, y, z, visited)
    visited = visited or {}
    local key = x .. "," .. y .. "," .. z
    if visited[key] then return false end
    visited[key] = true

    if is_support(x, y - 1, z) then return true end
    if is_scaffold_at(x, y - 1, z) then
        return is_column_grounded(x, y - 1, z, visited)
    end
    return false
end

local function calc_distance(x, y, z, visited)
    visited = visited or {}
    local key = x .. "," .. y .. "," .. z
    if visited[key] then return UNSUPPORTED_DIST end
    visited[key] = true

    if is_support(x, y - 1, z) then return 0 end
    if is_scaffold_at(x, y - 1, z) and is_column_grounded(x, y - 1, z, {}) then
        return 0
    end

    local best = UNSUPPORTED_DIST
    for _, d in ipairs(DIRS) do
        local nx, nz = x + d[1], z + d[2]
        if is_scaffold_at(nx, y, nz) then
            local dist = calc_distance(nx, y, nz, visited) + 1
            if dist < best then best = dist end
        end
    end
    return best
end

local function find_top(x, y, z)
    while is_scaffold_at(x, y, z) do
        y = y + 1
    end
    return x, y, z
end

local function set_block_safe(x, y, z, block_name)
    suppress_place_hook = true
    engine.set_block(x, y, z, block_name)
    suppress_place_hook = false
end

local function drop_scaffold_block(x, y, z)
    set_block_safe(x, y, z, "air")
    if engine.set_block_state then
        engine.set_block_state(x, y, z, nil)
    end
    if engine.drop_item then
        engine.drop_item(x + 0.5, y + 0.5, z + 0.5, "scaffolding", 1)
    end
end

function update_scaffold_network(cx, cy, cz)
    local radius_xz = MAX_DIST + 2
    local min_y, max_y = cy - 2, cy + 64

    for y = min_y, max_y do
        for dx = -radius_xz, radius_xz do
            for dz = -radius_xz, radius_xz do
                local x, z = cx + dx, cz + dz
                if is_scaffold_at(x, y, z) then
                    local dist = calc_distance(x, y, z)
                    local below_name = engine.get_block_name(x, y - 1, z)
                    local has_bottom = (below_name == "scaffolding") or is_support(x, y - 1, z)
                    if engine.set_block_state then
                        engine.set_block_state(x, y, z, {
                            distance = dist,
                            bottom = not has_bottom
                        })
                    end
                    if dist >= UNSUPPORTED_DIST then
                        drop_scaffold_block(x, y, z)
                    end
                elseif engine.set_block_state then
                    engine.set_block_state(x, y, z, nil)
                end
            end
        end
    end
end

local function get_horizontal_step_dir()
    local yaw = 0
    if engine.get_player_look then
        local look_yaw = engine.get_player_look()
        if type(look_yaw) == "number" then
            yaw = look_yaw
        end
    end
    local dx = -math.sin(yaw)
    local dz = -math.cos(yaw)
    if math.abs(dx) >= math.abs(dz) then
        return (dx >= 0) and 1 or -1, 0
    else
        return 0, (dz >= 0) and 1 or -1
    end
end

local function stack_up_column(col_x, start_y, col_z)
    local _, ty, _ = find_top(col_x, start_y, col_z)
    if is_air_like(col_x, ty, col_z) and calc_distance(col_x, ty, col_z) <= MAX_DIST then
        set_block_safe(col_x, ty, col_z, "scaffolding")
        update_scaffold_network(col_x, ty, col_z)
        return true
    end
    return false
end

function on_block_placed(x, y, z, block, player)
    if suppress_place_hook or block ~= "scaffolding" then
        return
    end
    update_scaffold_network(x, y, z)
end

function on_block_broken(x, y, z, block, meta, player)
    if block ~= "scaffolding" then
        return
    end
    update_scaffold_network(x, y, z)
end

function on_right_click_block(x, y, z, block, held_item, sneaking, repeat_click)
    if block ~= "scaffolding" or held_item ~= "scaffolding" then
        return false
    end

    if sneaking then
        local sx, sz = get_horizontal_step_dir()
        local tx, tz = x, z
        for _ = 1, MAX_DIST do
            tx = tx + sx
            tz = tz + sz
            if not is_scaffold_at(tx, y, tz) then
                break
            end
        end
        if is_air_like(tx, y, tz) and calc_distance(tx, y, tz) <= MAX_DIST then
            set_block_safe(tx, y, tz, "scaffolding")
            update_scaffold_network(tx, y, tz)
            return true
        end
        return false
    else
        return stack_up_column(x, y, z)
    end
end

function engine.scheduled_tick(x, y, z)
    if engine.get_block_name(x, y, z) ~= "scaffolding" then
        return
    end

    local state = engine.get_block_state and engine.get_block_state(x, y, z)
    if (state and state.distance and state.distance >= UNSUPPORTED_DIST) or calc_distance(x, y, z) >= UNSUPPORTED_DIST then
        drop_scaffold_block(x, y, z)
    end
end

local function box(from, to, tex, top)
    local faces = {}
    for _, s in ipairs({ "north", "east", "south", "west", "up", "down" }) do
        faces[s] = { texture = tex }
    end
    if top then
        faces.up, faces.down = { texture = top }, { texture = top }
    end
    return { from = from, to = to, faces = faces }
end

if engine.register_model then
    engine.register_model("scaffolding_frame", {
        textures = { ["0"] = "scaffold_deck.png", ["1"] = "scaffold_pole.png" },
        elements = {
            box({ 0, 14, 0 }, { 16, 16, 16 }, "#1", "#0"),
            box({ 0, 0, 0 }, { 2, 14, 2 }, "#1"),
            box({ 14, 0, 0 }, { 16, 14, 2 }, "#1"),
            box({ 0, 0, 14 }, { 2, 14, 16 }, "#1"),
            box({ 14, 0, 14 }, { 16, 14, 16 }, "#1"),
        }
    })
end

engine.register_block(
    "scaffolding",
    0.78, 0.69, 0.36,
    "scaffold_item.png",
    nil,
    {
        description = "Scaffolding",
        inventory_image = "scaffold_item.png",
        model = "scaffolding_frame",
        transparent = true,
        hardness = 0,
        drops = "scaffolding",
        placeable = true,
        walkable = false,
        groups = {
            scaffolding = 1,
            climbable = 1,
            oddly_breakable_by_hand = 3
        },
        selection_box = { 0, 0, 0, 1, 1, 1 },
        collision_box = { 0, 0, 0, 0, 0, 0 },
        walk_through = true
    }
)

K.register("scaffolding")

local function reset_physics(name)
    if physics_active and name and engine.set_player_physics then
        engine.set_player_physics(name, {
            speed = 1,
            jump = 1,
            gravity = 1
        })
    end
    physics_active = false
end

local function compute_horizontal_step(x, y, z, inp, dt)
    local forward = (inp.forward and 1 or 0) - (inp.back and 1 or 0)
    local strafe = (inp.right and 1 or 0) - (inp.left and 1 or 0)
    if forward == 0 and strafe == 0 then
        return 0, 0
    end

    local yaw = 0
    if engine.get_player_look then
        local look_yaw = engine.get_player_look()
        if type(look_yaw) == "number" then
            yaw = look_yaw
        end
    end

    local fx, fz = -math.sin(yaw), -math.cos(yaw)
    local rx, rz = math.cos(yaw), -math.sin(yaw)

    local vx = fx * forward + rx * strafe
    local vz = fz * forward + rz * strafe
    local len = math.sqrt(vx * vx + vz * vz)
    if len > 0 then
        vx, vz = vx / len, vz / len
    end

    local step_x = vx * K.move_speed * dt
    local step_z = vz * K.move_speed * dt

    local nx, nz = x + step_x, z + step_z
    local cell_x, cell_y, cell_z = math.floor(nx), math.floor(y + 0.1), math.floor(nz)

    if not is_scaffold_at(cell_x, cell_y, cell_z) and not touches_scaffold_xz(x, y + 0.1, z) then
        return 0, 0
    end

    if engine.is_opaque and engine.is_opaque(cell_x, cell_y, cell_z) and not is_scaffold_at(cell_x, cell_y, cell_z) then
        return 0, 0
    end

    return step_x, step_z
end

function on_update(dt)
    local name = me()
    if not name then
        reset_physics(nil)
        return
    end
    if engine.is_in_game and not engine.is_in_game() then
        reset_physics(name)
        return
    end
    if engine.is_paused and engine.is_paused() then
        return
    end

    local x, y, z = engine.get_player_position()
    if not x then return end

    local inp = engine.player_input and engine.player_input(name) or {}
    local step_dt = math.min(dt or 0.016, 0.1)

    local in_scaffold =
        touches_scaffold_xz(x, y + 0.1, z)
        or touches_scaffold_xz(x, y + 0.8, z)
        or touches_scaffold_xz(x, y + 1.5, z)

    local standing_on_top =
        touches_scaffold_xz(x, y - 0.05, z)
        and not touches_scaffold_xz(x, y + 0.1, z)

    local dx, dz = compute_horizontal_step(x, y, z, inp, step_dt)
    local stepping_into_scaffold = (dx ~= 0 or dz ~= 0) and touches_scaffold_xz(x + dx, y + 0.1, z + dz)

    if not in_scaffold and not standing_on_top and not stepping_into_scaffold then
        reset_physics(name)
        return
    end

    if engine.set_player_physics then
        engine.set_player_physics(name, {
            speed = 1,
            jump = 1,
            gravity = 0
        })
    end
    physics_active = true

    local dy = 0

    if inp.jump then
        dy = K.speed * step_dt
    elseif inp.sneak then
        dy = -K.speed * step_dt
    elseif standing_on_top then
        local deck_y = math.floor(y - 0.05) + 1.0
        if y < deck_y then
            dy = deck_y - y
        end
    elseif not inp.forward then
        dy = -K.slide * step_dt
    end

    if dy > 0 then
        local hx, hy, hz = math.floor(x + dx), math.floor(y + 1.85 + dy), math.floor(z + dz)
        if not is_scaffold_at(hx, hy, hz) and engine.is_opaque and engine.is_opaque(hx, hy, hz) then
            dy = 0
        end
    end

    if dy < 0 then
        local fx, fy, fz = math.floor(x + dx), math.floor(y + dy), math.floor(z + dz)
        if not is_scaffold_at(fx, fy, fz) and engine.is_opaque and engine.is_opaque(fx, fy, fz) then
            dy = 0
        end
    end

    if dx ~= 0 or dy ~= 0 or dz ~= 0 then
        engine.set_player_position(x + dx, y + dy, z + dz)
    end
end

if survival and survival.register_craft then
    survival.register_craft({
        id = "scaffolding:scaffolding",
        output = "scaffolding",
        count = 6,
        recipe = {
            { "stick", "string", "stick" },
            { "stick", "",       "stick" },
            { "stick", "",       "stick" }
        }
    })
end