-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- copperflow/belt_v62.lua - the conveyor belt that really moves: a tread texture that runs (16 frames, engine.set_block_frames), a stopped
-- twin that stands still while a signal holds the belt, and dropped items and blocks that ride the line at one steady speed, held in the
-- belt's lane. Loaded by machines_later.lua (after the belt is registered):  dofile(X.modPath .. "/belt_v62.lua")(X, env)
return function(X, env)
local box, model, reg, callbacks = X.box, X.model, X.reg, X.callbacks
local M = copperflow.machines
M.belt_item_speed = M.belt_item_speed or (M.belt_speed or 3.0) * 0.55      -- blocks a second an item travels (and so how fast the tread runs)
M.belt_travel = 0.6         -- measured: an item set to v moves 0.6 v blocks a second (the engine's drag between two sets). 1.65 gives about 1 block a second
M.belt_frames = 16

-- ---- the picture: 16 models that differ in the tread, and the stopped twin ---------------------------------------------------------
local names = {}
for k = 0, M.belt_frames - 1 do
    names[#names + 1] = "copperflow_belt_f" .. k
    model(names[#names], { top = "copperflow_belt_top_f" .. k, side = "copperflow_belt_side" }, { box({ 0, 0, 0 }, { 16, 4, 16 }, X.tops("#top", "#side")) })
end
local function props() return callbacks({ rotation = "facing", walkable = true, selection_box = { 0, 0, 0, 1, 0.25, 1 }, collision_box = true }) end
reg("copperflow:belt_stopped", "copperflow_belt", props(), "copperflow:belt")            -- the same belt, standing still (a signal holds it)
-- one tread pixel (1/16 block) per frame: the tread keeps up with the items
local fps = M.belt_item_speed * M.belt_travel * 16
if rawget(engine, "set_block_frames") then pcall(engine.set_block_frames, "copperflow:belt", names, fps) end
function M.belt_frames_per_second() return fps end

-- ---- what rides ------------------------------------------------------------------------------------------------------------------
local FACE = { [0] = { 0, -1 }, [1] = { 1, 0 }, [2] = { 0, 1 }, [3] = { -1, 0 } }
local old_push = env.push
-- Mobs and the player are moved as before. A dropped item or block is set to the belt's speed along the belt and eased towards the middle of the
-- lane across it, so a line of items stays a line, goes round corners (the next belt turns it) and drops off the end into a funnel or the next belt.
function env.push(x, y, z, dx, dz, speed)
    old_push(x, y, z, dx, dz, speed)   -- (does the same for items too, with a flat push: the lines below overwrite it with the steady one)
    local E = entities
    if not (E and E._in_radius and E._pos and E._set_vel and E._vel) then return end
    local ok, ids = pcall(E._in_radius, x + 0.5, y + 0.6, z + 0.5, 0.9, "__item")
    if not (ok and type(ids) == "table") then return end
    local v = M.belt_item_speed
    for _, id in ipairs(ids) do
        local px, py, pz = E._pos(id)
        if px and math.floor(px) == x and math.floor(pz) == z and py >= y and py <= y + 1.4 then
            local _, vy = E._vel(id)
            -- across the belt: how far the item is from the lane's middle
            local off = (dx ~= 0) and (z + 0.5 - pz) or (x + 0.5 - px)
            local side = math.max(-0.8, math.min(0.8, off * 5))
            local vx = dx * v + ((dx == 0) and side or 0)
            local vz = dz * v + ((dz == 0) and side or 0)
            E._set_vel(id, vx, vy or 0, vz)
        end
    end
end
end
