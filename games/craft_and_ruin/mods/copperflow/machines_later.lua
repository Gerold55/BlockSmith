-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- copperflow/machines_later.lua - blocks, models and recipes of the machines (rules: machines.lua). Loaded by init.lua with X.
local X = ...
local C = X.C
local box, all, model, reg, callbacks, DISPLAY = X.box, X.all, X.model, X.reg, X.callbacks, X.DISPLAY

-- ---- what the machines need from the engine ----------------------------------------------------------------------------------------
local function chat_say(m) if engine.message_player and X.last_user then engine.message_player(X.last_user, m) elseif print then print("[Copperflow] " .. m) end end
local filters_cache
function X.filters()
    if filters_cache then return filters_cache end
    filters_cache = {}
    local raw = engine.get_storage and engine.get_storage("copperflow:filters")
    if raw then for k, v in tostring(raw):gmatch("([^=;]+)=([^;]+)") do filters_cache[k] = v end end
    return filters_cache
end
function X.save_filters(f)
    local parts = {}
    for k, v in pairs(f) do parts[#parts + 1] = k .. "=" .. v end
    table.sort(parts)
    if engine.set_storage then engine.set_storage("copperflow:filters", #parts > 0 and table.concat(parts, ";") or nil) end
end
local env = {
    W = X.W, cap = rawget(_G, "capabilities"), immovable = copperflow.immovable,
    -- the sorter's filter: kept with the world (engine.get_storage), "x,y,z=item;..."  (block data is only kept for real containers)
    data = function(x, y, z) return X.filters()[x .. "," .. y .. "," .. z] end,
    set_data = function(x, y, z, s) local f = X.filters(); f[x .. "," .. y .. "," .. z] = (s ~= "" and s or nil); X.save_filters(f) end,
    say = function(m) if engine.send_chat then pcall(engine.send_chat, m) end end,
    is_fluid = function(name) return engine.list_fluids and (function() for _, f in ipairs(engine.list_fluids() or {}) do if f == name or (type(f) == "table" and f.name == name) then return true end end end)() or false end,
    drops = function(name)                           -- what mining this block gives, by its loot table (the game's own rules)
        if loot and loot.roll then
            local ok, stacks = pcall(loot.roll, "block:" .. name, {})
            if ok and type(stacks) == "table" and #stacks > 0 then
                local out = {}
                for _, st in ipairs(stacks) do out[#out + 1] = { item = st.item or st.name, count = st.count or 1 } end
                return out
            end
        end
        return { { item = name, count = 1 } }
    end,
    -- players standing on the block (x, y, z) go up or down with it
    carry = function(x, y, z, dy)
        local ok, list = pcall(entities.get_players)
        if not (ok and list) then return end
        for _, p in ipairs(list) do
            if math.floor(p.x) == x and math.floor(p.z) == z and p.y >= y + 0.5 and p.y <= y + 2.2 then
                if engine.teleport_player and p.name then engine.teleport_player(p.name, p.x, p.y + dy, p.z)
                elseif engine.set_player_position then engine.set_player_position(p.x, p.y + dy, p.z) end
            end
        end
    end,
    -- what stands on a belt is pushed along it (mobs always; a player where the game lets a mod move them: singleplayer and the host)
    push = function(x, y, z, dx, dz, speed)
        local ok, found = pcall(entities.in_radius, x + 0.5, y + 0.6, z + 0.5, 1.0)
        if ok and found then
            for _, e in ipairs(found) do
                if e.add_velocity and not e.is_player then pcall(e.add_velocity, e, dx * speed * 0.3, 0, dz * speed * 0.3) end
            end
        end
        -- dropped items and blocks (entities "__item") ride the belt too: their sideways speed is set along it every pass
        if entities and entities._in_radius and entities._pos and entities._set_vel and entities._vel then
            local ok2, ids = pcall(entities._in_radius, x + 0.5, y + 0.6, z + 0.5, 0.9, "__item")
            if ok2 and type(ids) == "table" then
                for _, id in ipairs(ids) do
                    local px2, py2, pz2 = entities._pos(id)
                    if px2 and math.floor(px2) == x and math.floor(pz2) == z and py2 >= y and py2 <= y + 1.4 then
                        local _, vy = entities._vel(id)
                        entities._set_vel(id, dx * speed * 0.55, vy or 0, dz * speed * 0.55)
                    end
                end
            end
        end
        local px, py, pz                                    -- (engine.get_player_position gives x, y, z: three numbers, nil on a server)
        if engine.get_player_position then px, py, pz = engine.get_player_position() end
        if type(px) == "number" and engine.add_player_velocity and math.floor(px) == x and math.floor(pz) == z and py >= y - 0.1 and py <= y + 1.6 then
            pcall(engine.add_player_velocity, dx * speed * 0.3, 0, dz * speed * 0.3)
        end
    end,
}
copperflow.machines = dofile(X.modPath .. "/machines.lua")(C, env)
copperflow.machines_env = env                       -- change what the machines see:  copperflow.machines_env.drops = function(name) ... end

-- ---- models ------------------------------------------------------------------------------------------------------------------------
model("copperflow_pipedot", { ["0"] = "copperflow_pipe" }, { box({ 5, 5, 5 }, { 11, 11, 11 }, all("#0")) })
model("copperflow_pipearm", { ["0"] = "copperflow_pipe" }, { box({ 5.5, 5.5, 0 }, { 10.5, 10.5, 5 }, all("#0")) })
model("copperflow_belt", { top = "copperflow_belt_top", side = "copperflow_belt_side" }, {
    box({ 0, 0, 0 }, { 16, 4, 16 }, X.tops("#top", "#side")) })
local function facing_cube(id, front, side, back)
    model(id, { front = front, side = side, back = back or side }, {
        box({ 0, 0, 0 }, { 16, 16, 16 }, { north = { texture = "#front" }, south = { texture = "#back" }, east = { texture = "#side" },
            west = { texture = "#side" }, up = { texture = "#side" }, down = { texture = "#side" } }) })
end
facing_cube("copperflow_sorter", "copperflow_sorter_front", "copperflow_sorter_side", "copperflow_sorter_back")
for _, st in ipairs({ "off", "on" }) do facing_cube("copperflow_drawbridge_" .. st, "copperflow_drawbridge_front_" .. st, "copperflow_drawbridge_side") end

-- ---- blocks ------------------------------------------------------------------------------------------------------------------------
local function pipe_piece(p) p.joins = "copperflow_pipe"; p.connect_model = "copperflow_pipearm"; p.connects_to = { "copperflow_pipe", "solid" }; return p end
local pp = pipe_piece(callbacks({ walkable = true })); reg("copperflow:pipe", "copperflow_pipedot", pp, nil)
X.cube("copperflow:intake_open", "copperflow_intake_open.png", { }, nil)
X.cube("copperflow:intake_shut", "copperflow_intake_shut.png", { }, "copperflow:intake_open")
reg("copperflow:sorter", "copperflow_sorter", callbacks({ rotation = "facing", walkable = true }), nil)
-- (the belt is 4 pixels high: collision_box makes a player and a dropped item stand ON that top, not on an invisible full block)
reg("copperflow:belt", "copperflow_belt", callbacks({ rotation = "facing", walkable = true, selection_box = { 0, 0, 0, 1, 0.25, 1 }, collision_box = true }), nil)
X.cube("copperflow:bridge", "copperflow_bridge.png", {}, nil)
X.cube("copperflow:lift", "copperflow_lift.png", {}, nil)
local function describe(kind, label, unit, n) return label .. " (" .. unit .. " " .. n .. ")" end
for _, st in ipairs({ "off", "on" }) do
    local on = st == "on"
    for _, len in ipairs(copperflow.machines.lengths) do
        local p = callbacks({ rotation = "facing", walkable = true }); p.description = describe("drawbridge", "Drawbridge Controller", "length", len)
        reg("copperflow:drawbridge_" .. len .. "_" .. st, "copperflow_drawbridge_" .. st, p, (len == 4 and not on) and nil or "copperflow:drawbridge_4_off")
    end
    for _, h in ipairs(copperflow.machines.heights) do
        X.cube("copperflow:elevator_" .. h .. "_" .. st, "copperflow_elevator_" .. st .. ".png", { light = on and 4 or 0, description = describe("elevator", "Elevator Controller", "height", h) }, (h == 4 and not on) and nil or "copperflow:elevator_4_off")
    end
    for _, r in ipairs(copperflow.machines.radii) do
        X.cube("copperflow:quarry_" .. r .. "_" .. st, "copperflow_quarry_" .. st .. ".png", { light = on and 4 or 0, description = describe("quarry", "Quarry Drill Controller", "radius", r) }, (r == 2 and not on) and nil or "copperflow:quarry_2_off")
    end
end
DISPLAY.pipe, DISPLAY.intake, DISPLAY.sorter, DISPLAY.belt = "Item Pipe", "Pipe Intake", "Item Sorter", "Conveyor Belt"
DISPLAY.bridge, DISPLAY.lift = "Bridge", "Lift Platform"

-- ---- after a load ---------------------------------------------------------------------------------------------------------------------
dofile(X.modPath .. "/belt_v62.lua")(X, env)      -- v62: the tread runs, items ride the line, a held belt stands still
local names = { "copperflow:intake_open", "copperflow:intake_shut", "copperflow:belt", "copperflow:belt_stopped" }
for _, st in ipairs({ "off", "on" }) do
    for _, len in ipairs(copperflow.machines.lengths) do names[#names + 1] = "copperflow:drawbridge_" .. len .. "_" .. st end
    for _, h in ipairs(copperflow.machines.heights) do names[#names + 1] = "copperflow:elevator_" .. h .. "_" .. st end
    for _, r in ipairs(copperflow.machines.radii) do names[#names + 1] = "copperflow:quarry_" .. r .. "_" .. st end
end
engine.register_lbm({ name = "copperflow:machines_start", nodenames = names, run_at_every_load = true,
    action = function(x, y, z) X.core().on_change(x, y, z, nil) end })

-- ---- recipes ------------------------------------------------------------------------------------------------------------------------
local done = false
events.on("update", function()
    if done then return end
    done = true
    if not (survival and survival.register_craft) then return end
    local function have(...) for _, n in ipairs({ ... }) do if engine.get_block_id(n) == 0 then return false end end return true end
    local function craft(id, out, count, grid, ...)
        if have(...) then survival.register_craft({ id = "copperflow:" .. id, output = out, count = count, recipe = grid }) end
    end
    local Cu, St, Cb, Co, Pl = "ore_copper", "stick", "cobble", "ore_coal", "planks_oak"
    local Pi, Ac, Hv = "copperflow:pipe", "copperflow:actuator", "copperflow:heavy"
    craft("pipe",       "copperflow:pipe", 4, { { Cu }, { Cb }, { Cu } }, Cu, Cb)
    craft("intake",     "copperflow:intake_open", 1, { { Cb, Cu, Cb }, { Cb, Pi, Cb } }, Cb, Cu)
    craft("sorter",     "copperflow:sorter", 1, { { Cb, Pi, Cb }, { Cu, Cu, Cu } }, Cb, Cu)
    craft("belt",       "copperflow:belt", 4, { { St, St, St }, { Cb, Cu, Cb } }, St, Cb, Cu)
    craft("drawbridge", "copperflow:drawbridge_4_off", 1, { { Pl, Pl, Pl }, { Cb, Ac, Cb } }, Pl, Cb)
    craft("lift",       "copperflow:lift", 1, { { Pl, Pl }, { Cb, Cb } }, Pl, Cb)
    craft("elevator",   "copperflow:elevator_4_off", 1, { { Cb, Cb, Cb }, { Cu, Hv, Cu } }, Cb, Cu)
    craft("quarry",     "copperflow:quarry_2_off", 1, { { Cu, Cu, Cu }, { Cb, Hv, Cb }, { St, Co, St } }, Cu, Cb, St, Co)
end, { name = "copperflow_recipes_machines" })
