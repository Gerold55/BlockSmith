-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- Scaffolding (Craft & Ruin): a light building frame you can climb and stack, and a small climbing library.
--
-- SCAFFOLDING   Craft 6 sticks + 1 string -> 6 scaffolding. Place one, then keep placing on top of it (or on its side) to build
--               a tower; walk into it and hold Space or W to climb, hold Shift to hold on, let go to slide down slowly.
--               You can stand on the top plate. Breaking one is instant and gives it back. Villager builders put it up
--               around a house while they build and take it down again afterwards.
--
-- CLIMBING      climbing.register("mymod:ladder")   -> the block can be climbed the same way (ladders, vines, ropes...)
--               climbing.is_climbable(name)          climbing.speed = 3.2 (blocks/second up)
--               Works for the player who runs the game (singleplayer, LAN host). On a server you joined, the server checks your
--               movement, so climbing there needs the server to run it (see docs/guides/scaffolding.md).
--
-- Everything here is plain Lua on the public API: copy it into your own mod.

climbing = climbing or {}
local K = climbing
K.blocks = K.blocks or {}
K.speed = K.speed or 4.0     -- Minecraft: 0.2 blocks per tick going up
K.slide = K.slide or 3.0     -- ... and it never falls faster than 0.15 per tick (3 blocks/s) while in it
function K.register(name) K.blocks[name] = true end
function K.is_climbable(name) return K.blocks[name] == true end

local floor = math.floor
local clinging = false

local function me() return engine.get_player_name and engine.get_player_name() end
local function cell_has(x, y, z) return K.blocks[engine.get_block_name(floor(x), floor(y), floor(z))] end
-- a block you'd stand on (not air, not a climbable, not a fluid or plant): used so sliding down never pushes you into the floor
local function solid_at(x, y, z)
    local n = engine.get_block_name(floor(x), floor(y), floor(z))
    if not n or n == "air" or K.blocks[n] then return false end
    local d = engine.get_block_def and engine.get_block_def(n)
    if type(d) == "table" and d.walkable ~= nil then return d.walkable and true or false end
    return engine.is_opaque and engine.is_opaque(floor(x), floor(y), floor(z)) or false
end

-- Minecraft's scaffolding is solid ONLY when you are above it: you walk into it from the side, and you stand on its top plate.
-- A fixed collision box can't do both (a plate at the top of every cell stops you walking into a column), so the block has no
-- collision and this code is the floor: when your feet come down onto the top of a scaffolding cell you rest on it (unless you
-- sneak), Space jumps off it, and everything inside the frame is climbed.
local standing = false      -- resting on a plate (gravity is held at 0 meanwhile)
local last_y, last_jump, grace = nil, false, 0
local JUMP_V = K.jump_velocity or 8.5

local function set_gravity(name, g)
    if engine.set_player_physics then engine.set_player_physics(name, { gravity = g }) end
end

if events and events.on and engine.set_player_position and engine.get_player_position then
    events.on("update", function(e)
        if not (engine.is_in_game and engine.is_in_game()) then clinging, standing, last_y = false, false, nil; return end
        if engine.is_paused and engine.is_paused() then return end
        local name = me()
        local dt = math.min(e.dt or 0.016, 0.1)
        local x, y, z = engine.get_player_position()
        local flying = engine.is_flying and engine.is_flying()
        local inp = (engine.player_input and engine.player_input(name)) or {}
        local jump_edge = inp.jump and not last_jump
        last_jump = inp.jump and true or false
        if grace > 0 then grace = grace - dt end
        local prev_y = last_y
        last_y = y
        if flying then
            if clinging or standing then clinging, standing = false, false; set_gravity(name, 1) end
            return
        end

        -- falling fast (or a slow frame) can carry the feet through a plate in one step: catch the plane they crossed
        if not standing and not inp.sneak and prev_y and y < prev_y and grace <= 0.3 then
            for top = floor(prev_y + 0.05), math.ceil(y - 0.1), -1 do
                if prev_y >= top - 0.05 and y < top + 0.1
                    and K.blocks[engine.get_block_name(floor(x), top - 1, floor(z))]
                    and not K.blocks[engine.get_block_name(floor(x), top, floor(z))] then
                    y = top
                    engine.set_player_position(x, top, z)
                    last_y = top
                    break
                end
            end
        end

        -- the body spans feet..head; touching a climbable cell at the feet or at the chest counts
        local inside = cell_has(x, y + 0.1, z) or cell_has(x, y + 0.9, z)

        if not inside then
            local arrived = clinging       -- climbed out of the top of the frame on this very frame
            if clinging then
                clinging = false
                grace = 0.35            -- (just climbed out over the top: Space must not fling you off at once)
                if engine.set_player_physics then engine.set_player_physics(name, { speed = 1, jump = 1, gravity = 1 }) end
            end
            -- the plate: feet at the top of a scaffolding cell, coming from above (or already resting there)
            local cy = floor(y - 0.02)
            if arrived then cy = floor(y + 0.15) - 1 end    -- just climbed out: the feet may still be a hair under the plate - settle onto it, however you stand
            local top = cy + 1
            local on_plate = K.blocks[engine.get_block_name(floor(x), cy, floor(z))] and not inp.sneak and (grace <= 0.3 or arrived)
                and y <= top + 0.1 and (arrived or standing or (prev_y or y) >= top - 0.05 or y >= top - 0.02)
            if on_plate then
                if jump_edge and grace <= 0 then
                    standing, grace = false, 0.25
                    set_gravity(name, 1)
                    if engine.add_player_velocity then engine.add_player_velocity(0, JUMP_V, 0) end
                    return
                end
                if not standing then standing = true; set_gravity(name, 0) end
                if math.abs(y - top) > 0.001 then engine.set_player_position(x, top, z) end
                return
            end
            if standing then standing = false; set_gravity(name, 1) end
            return
        end

        if standing then standing = false end
        if not clinging then clinging = true end
        if engine.set_player_physics then engine.set_player_physics(name, { speed = 0.5, jump = 0, gravity = 0 }) end
        local dy
        if inp.jump or inp.forward then dy = K.speed * dt
        elseif inp.sneak then dy = 0
        else dy = -K.slide * dt end
        -- never lift the head into a solid block
        if dy > 0 and engine.is_opaque and engine.is_opaque(floor(x), floor(y + 1.95 + dy), floor(z)) then dy = 0 end
        -- sliding down stops at the floor (pushing into it and being pushed back out is what made you jitter)
        if dy < 0 then
            local fy = floor(y + 1e-4)
            if solid_at(x, fy - 1, z) and y + dy < fy then dy = fy - y end
            if dy > -1e-4 then dy = 0 end
        end
        if dy ~= 0 then engine.set_player_position(x, y + dy, z) end
    end)
end
K.register("scaffolding")

-- ---------------------------------------------------------------------------------------------------------------------------
-- The block: a deck on top, four poles, a cross-brace on each side (drawn by a model)
-- ---------------------------------------------------------------------------------------------------------------------------
-- Minecraft's stable scaffolding: a 2-pixel plate on top (y 14..16, the lattice picture on its top and underside, the bamboo picture on its
-- edges) and four 2x14x2 legs with nothing between them. Pictures are cut from the texture where the part sits, as Minecraft does.
local function box(from, to, tex, top)
    local x0, y0, z0, x1, y1, z1 = from[1], from[2], from[3], to[1], to[2], to[3]
    local uv = {
        north = { x0, 16 - y1, x1, 16 - y0 }, south = { x0, 16 - y1, x1, 16 - y0 },
        east = { z0, 16 - y1, z1, 16 - y0 }, west = { z0, 16 - y1, z1, 16 - y0 },
        up = { x0, z0, x1, z1 }, down = { x0, z0, x1, z1 },
    }
    local faces = {}
    for _, s in ipairs({ "north", "east", "south", "west" }) do faces[s] = { texture = tex, uv = uv[s] } end
    local tt = top or tex
    faces.up, faces.down = { texture = tt, uv = uv.up }, { texture = tt, uv = uv.down }
    return { from = from, to = to, faces = faces }
end
engine.register_model("scaffolding_frame", {
    textures = { ["0"] = "scaffold_deck.png", ["1"] = "scaffold_pole.png" },
    elements = {
        box({ 0, 14, 0 }, { 16, 16, 16 }, "#1", "#0"),                                              -- the plate
        box({ 0, 0, 0 }, { 2, 14, 2 }, "#1"), box({ 14, 0, 0 }, { 16, 14, 2 }, "#1"),              -- the four legs
        box({ 0, 0, 14 }, { 2, 14, 16 }, "#1"), box({ 14, 0, 14 }, { 16, 14, 16 }, "#1"),
    } })

engine.register_block("scaffolding", 0.78, 0.69, 0.36, "scaffold_item.png", nil, {
    description = "Scaffolding", inventory_image = "scaffold_item.png", placeable = true, model = "scaffolding_frame",
    selection_box = { 0, 0, 0, 1, 1, 1 }, walkable = false,     -- no collision: you walk into the frame; the code above is the floor of the deck
    transparent = true, hardness = 0, drops = "scaffolding", on_place = function(item, who, pointed) return climbing.on_place(item, who, pointed) end, groups = { scaffolding = 1, climbable = 1, oddly_breakable_by_hand = 3 },
})

-- ---------------------------------------------------------------------------------------------------------------------------
-- Support, like Minecraft: a scaffolding stands only while it is held up. One that rests on a solid block is held up; one above
-- a held-up scaffolding is held up; one beside a held-up one is held up too, but only up to K.max_distance (7) blocks sideways
-- from the ground. Break the bottom of a tower and everything it was holding collapses (each piece drops as an item).
-- ---------------------------------------------------------------------------------------------------------------------------
K.max_distance = K.max_distance or 7
K.collapse_delay = K.collapse_delay or 0.12     -- seconds between two pieces falling (0 = all at once)
K.pending, K.pending_keys, K.pending_timer = K.pending or {}, K.pending_keys or {}, K.pending_timer or 0

local DIRS = { { 1, 0, 0 }, { -1, 0, 0 }, { 0, 0, 1 }, { 0, 0, -1 }, { 0, 1, 0 }, { 0, -1, 0 } }

-- after a block at gx, gy, gz was taken away: pull down every scaffolding near it that has lost its support
function K.settle(gx, gy, gz)
    local function name(x, y, z)
        if x == gx and y == gy and z == gz then return "air" end
        return engine.get_block_name(x, y, z)
    end
    local function is_s(x, y, z) return name(x, y, z) == "scaffolding" end
    local function key(x, y, z) return x .. "," .. y .. "," .. z end
    -- 1. the connected scaffolding around the gap
    local cells, order = {}, {}
    local stack = {}
    for _, d in ipairs(DIRS) do
        local x, y, z = gx + d[1], gy + d[2], gz + d[3]
        if is_s(x, y, z) and not cells[key(x, y, z)] then
            cells[key(x, y, z)] = { x = x, y = y, z = z }; order[#order + 1] = cells[key(x, y, z)]; stack[#stack + 1] = cells[key(x, y, z)]
        end
    end
    if #order == 0 then return 0 end
    while #stack > 0 and #order < 600 do
        local c = table.remove(stack)
        for _, d in ipairs(DIRS) do
            local x, y, z = c.x + d[1], c.y + d[2], c.z + d[3]
            if is_s(x, y, z) and not cells[key(x, y, z)] then
                local n = { x = x, y = y, z = z }
                cells[key(x, y, z)] = n; order[#order + 1] = n; stack[#stack + 1] = n
            end
        end
    end
    -- 2. how far each is from the ground (0 = rests on something solid; passing up costs nothing, passing sideways costs 1)
    local queue, head = {}, 1
    for _, c in ipairs(order) do
        local under = name(c.x, c.y - 1, c.z)
        local solid = under ~= "air" and under ~= "scaffolding" and solid_at(c.x, c.y - 1, c.z) and not (c.x == gx and c.y - 1 == gy and c.z == gz)
        if solid then c.dist = 0; queue[#queue + 1] = c end
    end
    local function offer(x, y, z, dist)
        local n = cells[key(x, y, z)]
        if n and (n.dist == nil or dist < n.dist) and dist < K.max_distance then n.dist = dist; queue[#queue + 1] = n end
    end
    while head <= #queue do
        local c = queue[head]; head = head + 1
        offer(c.x, c.y + 1, c.z, c.dist)
        offer(c.x + 1, c.y, c.z, c.dist + 1); offer(c.x - 1, c.y, c.z, c.dist + 1)
        offer(c.x, c.y, c.z + 1, c.dist + 1); offer(c.x, c.y, c.z - 1, c.dist + 1)
    end
    -- 3. whatever is not held up falls, one piece at a time from the bottom to the top (K.collapse_delay seconds apart)
    local falling = {}
    for _, c in ipairs(order) do if c.dist == nil then falling[#falling + 1] = c end end
    table.sort(falling, function(a, b)
        if a.y ~= b.y then return a.y < b.y end
        if a.x ~= b.x then return a.x < b.x end
        return a.z < b.z
    end)
    for _, c in ipairs(falling) do
        local k = key(c.x, c.y, c.z)
        if not K.pending_keys[k] then K.pending_keys[k] = true; K.pending[#K.pending + 1] = c end
    end
    if K.collapse_delay <= 0 then K.step_collapse(math.huge) end
    return #falling
end

-- one piece collapses: it becomes air and drops as an item
local function collapse_piece(c)
    if engine.get_block_name(c.x, c.y, c.z) ~= "scaffolding" then return end
    engine.set_block(c.x, c.y, c.z, "air")
    if not (engine.is_creative and engine.is_creative()) and engine.drop_item then
        engine.drop_item("scaffolding", 1, c.x + 0.5, c.y + 0.5, c.z + 0.5)
    end
    if sound and sound.play then pcall(sound.play, "default_dig", { x = c.x + 0.5, y = c.y + 0.5, z = c.z + 0.5 }) end
end

-- called every frame with the time passed (the update handler below); math.huge = finish everything now
function K.step_collapse(dt)
    if #K.pending == 0 then return end
    K.pending_timer = K.pending_timer + dt
    while #K.pending > 0 and (K.pending_timer >= K.collapse_delay or dt == math.huge) do
        K.pending_timer = K.pending_timer - K.collapse_delay
        local c = table.remove(K.pending, 1)
        K.pending_keys[c.x .. "," .. c.y .. "," .. c.z] = nil
        collapse_piece(c)
        if dt == math.huge then K.pending_timer = math.huge end
    end
    if #K.pending == 0 then K.pending_timer = 0 end
end

if events and events.on then
    events.on("block_broken", function(e)
        if not e or not e.x then return end
        if engine.is_authority and not engine.is_authority() then return end
        K.settle(e.x, e.y, e.z)
    end)
    events.on("update", function(e)
        if #K.pending > 0 and (not engine.is_authority or engine.is_authority()) then K.step_collapse(math.min(e.dt or 0.016, 0.1)) end
    end)
end

-- ---------------------------------------------------------------------------------------------------------------------------
-- Placing like Minecraft: right-click a scaffolding with scaffolding in your hand and the new one goes on the TOP of that column
-- ("up and up"); right-click its top face and it goes out along the way you look (up to 7 along). Sneak to place against the face
-- you clicked, like any block.
-- ---------------------------------------------------------------------------------------------------------------------------
local function consume_one()
    if engine.is_creative and engine.is_creative() then return end
    if hotbar and hotbar.get_active_slot and hotbar.get_slot and hotbar.set_slot then
        local slot = hotbar.get_active_slot()
        local name, count = hotbar.get_slot(slot)
        if name == "scaffolding" or name == nil then
            if (count or 1) > 1 then hotbar.set_slot(slot, "scaffolding", count - 1) else hotbar.set_slot(slot, "", 0) end
        end
    end
end

K.reach = K.reach or 7
function K.on_place(item, who, pointed)
    local u, a = pointed and pointed.under, pointed and pointed.above
    if not (u and a) or engine.get_block_name(u.x, u.y, u.z) ~= "scaffolding" then return false end
    local inp = (engine.player_input and engine.player_input(who)) or {}
    if inp.sneak then return false end                       -- sneaking: the ordinary placing, against the face you aimed at
    local dx, dy, dz = 0, 1, 0
    if a.y - u.y == 1 then                                   -- the top face: out along the way you look
        local yaw = math.rad((engine.get_player_look and (engine.get_player_look())) or 0)
        local lx, lz = math.cos(yaw), math.sin(yaw)
        dy = 0
        if math.abs(lx) > math.abs(lz) then dx = lx > 0 and 1 or -1 else dz = lz > 0 and 1 or -1 end
    end
    local x, y, z = u.x, u.y, u.z
    for _ = 1, K.reach do
        x, y, z = x + dx, y + dy, z + dz
        local n = engine.get_block_name(x, y, z)
        if n ~= "scaffolding" then
            if engine.is_replaceable and engine.is_replaceable(x, y, z) then
                engine.set_block(x, y, z, "scaffolding")
                consume_one()
                if sound and sound.play then pcall(sound.play, "default_place", { x = x + 0.5, y = y + 0.5, z = z + 0.5 }) end
                return true
            end
            return true                                      -- something solid is in the way: nothing happens (and nothing is used up)
        end
    end
    return true                                              -- the run is longer than 7: nothing happens
end

if survival and survival.register_craft then
    survival.register_craft({ id = "scaffolding:scaffolding", output = "scaffolding", count = 6,
        recipe = { { "stick", "string", "stick" }, { "stick", "", "stick" }, { "stick", "", "stick" } } })
end
if creative and creative.register_tab then
    creative.register_tab({ name = "Scaffolding", icon = "scaffolding", items = { "scaffolding" } })
end

-- ---- entities that climb -----------------------------------------------------------------------------------------------------------
-- Any entity (a villager builder, a mod's creature) can climb scaffolding, ladders and everything registered with climbing.register:
--   entity.climb = { to = y }         the height its feet should reach; set it to nil when done
-- While `climb` is set and the entity is inside a climbable cell it rises (or sinks) at K.entity_speed blocks a second and holds on
-- (no falling); at the top it rests on the scaffolding plate as the player does. Runs where the world is decided (single player, host).
K.entity_speed = K.entity_speed or 3.0
if events and events.on then
    local acc = 0
    events.on("update", function(e)
        acc = acc + (e.dt or 0)
        if acc < 0.05 then return end
        if not (entities and entities.get_all) then return end
        acc = 0
        if engine.is_authority and not engine.is_authority() then return end
        for _, en in ipairs(entities.get_all() or {}) do
            local c = en.climb
            if c then
                local x, y, z = en:get_pos()
                local vx, vy, vz = en:get_velocity()
                vx, vy, vz = vx or 0, vy or 0, vz or 0
                local inside = cell_has(x, y + 0.1, z) or cell_has(x, y + 0.9, z)
                if K.debug then print("[Climb]", en.id, y, inside, c.to, vy) end
                if inside and c.to then
                    if c.to > y + 0.2 then en:set_velocity(vx, K.entity_speed, vz)
                    elseif c.to < y - 0.2 then en:set_velocity(vx, -K.entity_speed, vz)
                    else en:set_velocity(vx, 0, vz) end
                elseif cell_has(x, y - 0.25, z) and vy < 0 then
                    en:set_velocity(vx, 0, vz)                 -- standing on a scaffolding plate: the plate has no collision, so hold the entity up
                end
            end
        end
    end)
end
