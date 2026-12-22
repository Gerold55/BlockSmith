-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- Doors: two blocks tall, open and close with right-click, swing toward their hinge.
-- The engine draws a door as a thin panel and knows its collision (pattern = "door", see
-- DoorShape.h); this mod decides how doors are placed, opened and broken.
--
--   doors.register("door_oak", {
--       top = "cw_oak_door_top.png",          -- upper half picture
--       bottom = "cw_oak_door_bottom.png",    -- lower half picture
--       inventory_image = "doors_item_wood.png",
--       hardness = 3, tool = "axe",           -- survival digging (optional)
--       sound_open = "default_wood_dig",      -- optional
--       sound_close = "default_wood_dig",
--   })
--   doors.is_door(name), doors.is_open(x, y, z), doors.set_open(x, y, z, open)
--
-- Metadata of each half (DoorShape.h): bits 0-1 facing, 4 open, 8 upper half, 16 hinge right.

doors = doors or {}
local registered = {}

local FACING, OPEN, UPPER, HINGE_RIGHT = 3, 4, 8, 16
local function has(meta, bit) return math.floor(meta / bit) % 2 == 1 end
local function with(meta, bit, on)
    if has(meta, bit) == on then return meta end
    return on and meta + bit or meta - bit
end

function doors.is_door(name) return registered[name] ~= nil end

function doors.register(name, def)
    def = def or {}
    registered[name] = def
    engine.register_block(name, 1.0, 1.0, 1.0, {
        top = def.top, bottom = def.bottom, sides = def.bottom,
    }, nil, {
        pattern = "door",
        walkable = true,
        selectable = true,
        inventory_image = def.inventory_image,   -- a flat picture in the hotbar, never placed as a cube
        hardness = def.hardness or 3,
        tool = def.tool or "axe",
        in_creative = def.in_creative ~= false,
    })
    -- Two parts of one block: the engine places both, and breaking either removes the other
    -- (engine.register_multiblock, Multiblock.h). The halves differ by metadata bit 8.
    engine.register_multiblock(name, { place = false, parts = {   -- (placed below: double doors need a hinge)
        { block = name, meta_mask = UPPER, meta_value = 0 },
        { block = name, up = 1, meta_mask = UPPER, meta_value = UPPER },
    } })
end

-- Facing from where the player is looking: 0 north (-Z), 1 east (+X), 2 south (+Z), 3 west (-X)
local function player_facing()
    local p = engine.get_player_state and engine.get_player_state()
    local yaw = p and p.yaw or 0
    local fx, fz = math.cos(math.rad(yaw)), math.sin(math.rad(yaw))
    if math.abs(fx) > math.abs(fz) then return fx > 0 and 1 or 3 end
    return fz > 0 and 2 or 0
end

local DIRS = { [0] = { 0, -1 }, [1] = { 1, 0 }, [2] = { 0, 1 }, [3] = { -1, 0 } }

local function free(x, y, z)
    if engine.is_replaceable then return engine.is_replaceable(x, y, z) end
    return engine.get_block_name(x, y, z) == "air"
end

local function play(def, which, x, y, z)
    local name = def["sound_" .. which] or "default_wood_dig"
    local pitch = which == "open" and 1.0 or 0.85
    if sounds and sounds.play and sounds.register then
        -- one sound event per recording (doors:<file>), so players who joined a server hear it as well
        local id = "doors:" .. name
        if not sounds.has(id) then sounds.register(id, { file = name, gain = 0.8, group = "effects", max_distance = 20 }) end
        sounds.play(id, { pos = { x + 0.5, y + 0.5, z + 0.5 }, pitch = pitch })
    elseif sound and sound.play then
        sound.play(name, { pos = { x = x + 0.5, y = y + 0.5, z = z + 0.5 }, gain = 0.8, pitch = pitch })
    end
end

-- The other half of the door at (x, y, z), or nil
local function partner(x, y, z, name, meta)
    local py = has(meta, UPPER) and y - 1 or y + 1
    if engine.get_block_name(x, py, z) == name then return py end
    return nil
end

function doors.is_open(x, y, z)
    return has(engine.get_metadata(x, y, z), OPEN)
end

function doors.set_open(x, y, z, open)
    local name = engine.get_block_name(x, y, z)
    local def = registered[name]
    if not def then return false end
    local meta = engine.get_metadata(x, y, z)
    if has(meta, OPEN) == open then return true end
    engine.set_block_meta(x, y, z, name, with(meta, OPEN, open))
    local py = partner(x, y, z, name, meta)
    if py then engine.set_block_meta(x, py, z, name, with(engine.get_metadata(x, py, z), OPEN, open)) end
    play(def, open and "open" or "close", x, y, z)
    return true
end

-- Place a door with its lower half at (x, y, z); the engine puts both halves down or neither
local function place(name, x, y, z)
    if not free(x, y, z) or not free(x, y + 1, z) then return false end
    local facing = player_facing()
    -- Double doors: if there's a left-hinged door on our left, hinge this one on the right
    local d = DIRS[facing]
    local lx, lz = x + d[2], z - d[1]          -- the block to the placer's left
    local meta = facing
    local left_name = engine.get_block_name(lx, y, lz)
    if registered[left_name] then
        local lm = engine.get_metadata(lx, y, lz)
        if lm % 4 == facing and not has(lm, HINGE_RIGHT) then meta = meta + HINGE_RIGHT end
    end
    local ok = engine.place_multiblock(name, x, y, z, facing, meta - facing)
    if not ok then return false end
    play(registered[name], "close", x, y, z)
    return true
end

-- Right-click: open/close a door, or place one from the hotbar.
-- Like Minecraft: sneaking with a block in hand places it against the door instead of opening
-- it, and holding the button doesn't make the door flap open and shut.
events.on("right_click_block", function(e)
    local x = e.x
    local y = e.y
    local z = e.z
    local block = e.block
    local held = e.item
    local sneaking = e.sneaking
    local repeat_click = e.repeating
    if registered[block] then
        local holding_something = held and held ~= "" and held ~= "air"
        if not (sneaking and holding_something) then
            if not repeat_click then doors.set_open(x, y, z, not doors.is_open(x, y, z)) end
            return true
        end
    end
    if registered[held] then
        -- On the floor: on top of the block you clicked (or in place of a plant you clicked)
        local by = free(x, y, z) and y or y + 1
        if place(held, x, by, z) then
            if not (engine.is_creative and engine.is_creative()) then
                local slot = hotbar.get_active_slot()
                local item, count = hotbar.get_slot(slot)
                if item == held then hotbar.set_slot(slot, count > 1 and held or "", count - 1) end
            end
        end
        return true
    end
    return false
end)

-- (Breaking one half removes the other: the engine does that, see register above.)

-- ---------------------------------------------------------------------------
-- Trapdoors
-- ---------------------------------------------------------------------------
--   doors.register_trapdoor("trapdoor_oak", { texture = "cw_trapdoor_wood.png", inventory_image = "x.png", hardness = 3, tool = "axe",
--                                             sound_open = "default_wood_dig", sound_close = "default_wood_dig" })
--   doors.is_trapdoor(name)   doors.trapdoor_open(x, y, z) -> bool   doors.set_trapdoor(x, y, z, open)
-- A trapdoor is four blocks that share one item: `name` (closed, low), `name_top` (closed, high), `name_open` and `name_open_top`
-- (standing up against the side it is hinged on). The block's metadata is its facing (the hinge is on the side away from the player who
-- placed it). Placing on the underside of a block, or on the upper half of a wall, puts it in the upper half of the cell. Right-click opens
-- and closes it; sneaking with a block in hand places against it instead, like doors. Broken, every state gives the one item.
local registered_trapdoors = {}
local traps = {}              -- any of the four names -> { base = name, open = bool, top = bool }
function doors.is_trapdoor(name) return traps[name] ~= nil end

local function trap_model(id, texture, from, to)
    local f = {}
    for _, side in ipairs({ "north", "east", "south", "west", "up", "down" }) do f[side] = { texture = "#0" } end
    engine.register_model(id, { textures = { ["0"] = texture }, elements = { { from = from, to = to, faces = f } } })
end

function doors.register_trapdoor(name, def)
    def = def or {}
    local tex = def.texture or "cw_trapdoor_wood.png"
    local mdl = name:gsub("[^%w_]", "_")
    -- drawn for meta 0 with the panel on the south side (+Z): a player looking north gets meta 2, which turns it to the far side
    trap_model(mdl .. "_low", tex, { 0, 0, 0 }, { 16, 3, 16 })
    trap_model(mdl .. "_high", tex, { 0, 13, 0 }, { 16, 16, 16 })
    trap_model(mdl .. "_up", tex, { 0, 0, 13 }, { 16, 16, 16 })
    local variants = {
        { name, mdl .. "_low", false, false }, { name .. "_top", mdl .. "_high", false, true },
        { name .. "_open", mdl .. "_up", true, false }, { name .. "_open_top", mdl .. "_up", true, true },
    }
    for _, v in ipairs(variants) do
        local vname, vmodel, open, top = v[1], v[2], v[3], v[4]
        traps[vname] = { base = name, open = open, top = top }
        engine.register_block(vname, 1, 1, 1, tex, nil, {
            model = vmodel, rotation = "facing", collision_box = true, transparent = true, walkable = true,
            description = def.description or "Trapdoor", inventory_image = def.inventory_image or tex, placeable = true,
            hardness = def.hardness or 3, tool = def.tool or "axe",
            drops = name, pick = name, in_creative = vname == name and def.in_creative ~= false,
            on_rightclick = function(pos, node, who, item)
                local held = item and item.name
                if held and held ~= "" and held ~= "air" and traps[held] == nil and who and engine.player_input then
                    local ok, i = pcall(engine.player_input, who)
                    if ok and i and i.sneak then return false end        -- sneaking with a block: place it against the trapdoor
                end
                doors.set_trapdoor(pos.x, pos.y, pos.z, not traps[engine.get_block_name(pos.x, pos.y, pos.z)].open)
                return true
            end,
            on_place = vname == name and function(itemstack, who, pointed)
                return doors._place_trapdoor(name, pointed)
            end or nil,
        })
    end
    registered_trapdoors[name] = def
end

local function trap_variant(base, open, top)
    return base .. (open and "_open" or "") .. (top and "_top" or "")
end

function doors.trapdoor_open(x, y, z)
    local t = traps[engine.get_block_name(x, y, z)]
    return t ~= nil and t.open
end

function doors.set_trapdoor(x, y, z, open)
    local cur = engine.get_block_name(x, y, z)
    local t = traps[cur]
    if not t then return false end
    if t.open == open then return true end
    local meta = engine.get_metadata(x, y, z)
    engine.set_block_meta(x, y, z, trap_variant(t.base, open, t.top), meta)
    play(registered_trapdoors[t.base] or {}, open and "open" or "close", x, y, z)
    return true
end

-- Is the upper half of the cell meant? Looking at the underside of a block, or at the upper half of a wall.
local function wants_top(under, above)
    if above.y < under.y then return true end
    if above.y > under.y then return false end
    local st = engine.get_player_state and engine.get_player_state()
    if not st then return false end
    local nx, nz = above.x - under.x, above.z - under.z              -- which wall face was clicked
    local yaw, pitch = math.rad(st.yaw or 0), math.rad(st.pitch or 0)
    local dx, dy, dz = math.cos(yaw) * math.cos(pitch), math.sin(pitch), math.sin(yaw) * math.cos(pitch)
    local ex, ey, ez = st.x, st.y + 1.62, st.z
    local t
    if nx ~= 0 and dx ~= 0 then t = ((nx > 0 and under.x + 1 or under.x) - ex) / dx
    elseif nz ~= 0 and dz ~= 0 then t = ((nz > 0 and under.z + 1 or under.z) - ez) / dz end
    if not t or t <= 0 then return false end
    local hit_y = ey + t * dy
    return (hit_y - under.y) >= 0.5
end

function doors._place_trapdoor(base, pointed)
    if not (pointed and pointed.above and pointed.under) then return false end
    local a, u = pointed.above, pointed.under
    if not free(a.x, a.y, a.z) then return false end
    local top = wants_top(u, a)
    local meta = (player_facing() + 2) % 4
    local vname = trap_variant(base, false, top)
    engine.set_block(a.x, a.y, a.z, vname)
    engine.set_block_meta(a.x, a.y, a.z, vname, meta)
    play(registered_trapdoors[base] or {}, "close", a.x, a.y, a.z)
    if not (engine.is_creative and engine.is_creative()) then
        local slot = hotbar.get_active_slot()
        local item, count = hotbar.get_slot(slot)
        if item == base then hotbar.set_slot(slot, count > 1 and base or "", count - 1) end
    end
    return true
end

-- ---------------------------------------------------------------------------
-- Craft & Ruin's doors
-- ---------------------------------------------------------------------------
doors.register("door_oak", {
    top = "cw_oak_door_top.png",
    bottom = "cw_oak_door_bottom.png",
    inventory_image = "doors_item_wood.png",
})

for _, t in ipairs({ { "trapdoor_oak", "cw_trapdoor_wood.png", "doors_item_trapdoor_oak.png", "planks_oak", "Oak Trapdoor" },
                     { "trapdoor_birch", "cw_trapdoor_birch.png", "doors_item_trapdoor_birch.png", "planks_birch", "Birch Trapdoor" },
                     { "trapdoor_spruce", "cw_trapdoor_spruce.png", "doors_item_trapdoor_spruce.png", "planks_spruce", "Spruce Trapdoor" },
                     { "trapdoor_iron", "cw_trapdoor_iron.png", "doors_item_trapdoor_iron.png", "iron_ingot", "Iron Trapdoor" } }) do
    doors.register_trapdoor(t[1], { texture = t[2], inventory_image = t[3], description = t[5], hardness = t[1] == "trapdoor_iron" and 5 or 3,
                                    tool = t[1] == "trapdoor_iron" and "pickaxe" or "axe" })
end

-- 6 oak planks at a workbench -> 3 doors. Added on the first update, once every mod has
-- loaded (the survival mod, which does crafting, loads after this one).
local recipes_added = false
events.on("update", function(e)
    local dt = e.dt
    if recipes_added then return end
    recipes_added = true
    if survival and survival.register_craft and engine.get_block_id("planks_oak") ~= 0 then
        -- 6 oak planks, 2 wide and 3 tall, at a workbench -> 3 doors (like Minecraft)
        survival.register_craft({ id = "doors:door_oak", output = "door_oak", count = 3,
                                  recipe = { { "planks_oak", "planks_oak" },
                                             { "planks_oak", "planks_oak" },
                                             { "planks_oak", "planks_oak" } } })
    end
    -- trapdoors: 6 planks in two rows of three -> 2 (like Minecraft); iron: 4 ingots, 2 by 2 -> 1
    if survival and survival.register_craft then
        for _, t in ipairs({ { "trapdoor_oak", "planks_oak" }, { "trapdoor_birch", "planks_birch" }, { "trapdoor_spruce", "planks_spruce" } }) do
            if engine.get_block_id(t[2]) ~= 0 then
                survival.register_craft({ id = "doors:" .. t[1], output = t[1], count = 2, recipe = { { t[2], t[2], t[2] }, { t[2], t[2], t[2] } } })
            end
        end
        if engine.get_block_id("iron_ingot") ~= 0 then
            survival.register_craft({ id = "doors:trapdoor_iron", output = "trapdoor_iron", count = 1, recipe = { { "iron_ingot", "iron_ingot" }, { "iron_ingot", "iron_ingot" } } })
        end
    end
end)

print("[Doors] Ready")
