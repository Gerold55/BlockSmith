-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- copperflow/logistics_later.lua - blocks, models, screens and recipes of the Funnel, Dropper and Dispenser (rules: logistics.lua).
-- Loaded by init.lua with X.
local X = ...
local C = X.C
local box, all, model, callbacks, DISPLAY, SOLID = X.box, X.all, X.model, X.callbacks, X.DISPLAY, X.SOLID
local cont = rawget(_G, "containers") or select(2, pcall(require, "containers"))
if type(cont) ~= "table" then print("[Copperflow] lualib/containers.lua is missing: no funnels, droppers or dispensers"); return end
cont.install()

-- ---- what the machines need from the engine ---------------------------------------------------------------------------------------
local function sneaking(who)
    if engine.player_input and who then
        local ok, i = pcall(engine.player_input, who)
        if ok and type(i) == "table" then return i.sneak and true or false end
    end
    local ok, st = pcall(function() return engine.get_player_state and engine.get_player_state() end)
    return ok and st and st.sneaking and true or false
end
local env = {
    W = X.W, cap = rawget(_G, "capabilities"),
    swap = function(x, y, z, name, meta)             -- another block name, the contents (and the facing) stay
        cont.swap(x, y, z, name)
        if meta ~= nil and engine.set_block_meta then engine.set_block_meta(x, y, z, name, meta) end
    end,
    pickup = function(x, y, z, fn)                   -- dropped items lying in this cell: the first stack the machine takes
        if not (entities and entities._in_radius and entities._item and entities._remove) then return false end
        -- (a funnel catches what lies on it and what falls or lands just over it: its whole opening, a block and a half up)
        local ok, ids = pcall(entities._in_radius, x + 0.5, y + 0.7, z + 0.5, 1.3, "__item")
        if not (ok and type(ids) == "table") then return false end
        for _, id in ipairs(ids) do
            local px, py, pz = entities._pos(id)
            if px and math.abs(px - (x + 0.5)) <= 0.75 and math.abs(pz - (z + 0.5)) <= 0.75 and py >= y - 0.1 and py <= y + 1.5 then
                local ok2, name, count = pcall(entities._item, id)
                if ok2 and name and fn(name, count or 1) then pcall(entities._remove, id); return true end
            end
        end
        return false
    end,
    eject = function(name, x, y, z, vx, vy, vz)
        if engine.drop_item then
            if engine.drop_item(name, 1, x, y, z, vx, vy, vz, 0.5) then return true end
        end
        if entities and entities.drop_item then entities.drop_item(name, 1, x, y, z) end
    end,
    can_place = function(name)
        if name:find("^copperflow:dust") then return false end
        if engine.is_placeable then return engine.is_placeable(name) end
        local d = engine.get_block_def and engine.get_block_def(name)
        return d ~= nil and not d.item
    end,
    sneaking = sneaking,
    say = function(m) if engine.send_chat then pcall(engine.send_chat, m) end end,
}
copperflow.logistics = dofile(X.modPath .. "/logistics.lua")(C, env)
copperflow.logistics_env = env                       -- change what they see:  copperflow.logistics_env.can_place = function(name) ... end

-- ---- models ---------------------------------------------------------------------------------------------------------------------------
local function side_faces(top, side)
    return { north = { texture = side }, south = { texture = side }, east = { texture = side }, west = { texture = side }, up = { texture = top }, down = { texture = side } }
end
for _, v in ipairs({ { "down", box({ 6, 0, 6 }, { 10, 4, 10 }, all("#spout")) }, { "side", box({ 6, 4, 12 }, { 10, 8, 16 }, all("#spout")) } }) do
    model("copperflow_funnel_" .. v[1], { top = "copperflow_funnel_top", side = "copperflow_funnel_side", spout = "copperflow_funnel_spout" }, {
        box({ 0, 10, 0 }, { 16, 16, 16 }, side_faces("#top", "#side")),
        box({ 4, 4, 4 }, { 12, 10, 12 }, all("#side")),
        v[2] })
end
for _, kind in ipairs({ "dropper", "dispenser" }) do
    for _, st in ipairs({ "off", "on" }) do
        model("copperflow_" .. kind .. "_" .. st, { front = "copperflow_" .. kind .. "_front_" .. st, side = "copperflow_machine_side" }, {
            box({ 0, 0, 0 }, { 16, 16, 16 }, { north = { texture = "#front" }, south = { texture = "#side" }, east = { texture = "#side" },
                west = { texture = "#side" }, up = { texture = "#side" }, down = { texture = "#side" } }) })
    end
end

-- ---- blocks ---------------------------------------------------------------------------------------------------------------------------
local MACHINE = {}                                   -- block name -> description (they are all 9-slot containers)
local function machine(name, mdl, base, desc, opts)
    opts = opts or {}
    local p = callbacks({ rotation = opts.rotation, walkable = true })
    p.model = mdl
    p.joins = "copperflow_wire"                       -- dust attaches to it, like to the other machines
    p.pick = base or name
    p.description = desc
    p.hardness = 2.5
    if opts.solid then SOLID[name] = true end
    MACHINE[name] = desc
    cont.register(name, { description = desc, texture = "copperflow_machine_side.png", lists = { main = copperflow.logistics.slots },
        hardness = 2.5, tool = "pickaxe", drops = base or name, in_creative = not base, props = p })
end
machine("copperflow:funnel_open", "copperflow_funnel_down", nil, "Funnel")
machine("copperflow:funnel_shut", "copperflow_funnel_down", "copperflow:funnel_open", "Funnel (locked)")
machine("copperflow:funnel_side_open", "copperflow_funnel_side", "copperflow:funnel_open", "Funnel (side)", { rotation = "facing" })
machine("copperflow:funnel_side_shut", "copperflow_funnel_side", "copperflow:funnel_open", "Funnel (side, locked)", { rotation = "facing" })
for _, kind in ipairs({ "dropper", "dispenser" }) do
    local label = kind == "dropper" and "Dropper" or "Dispenser"
    machine("copperflow:" .. kind .. "_off", "copperflow_" .. kind .. "_off", kind == "dropper" and nil or nil, label, { rotation = "facing_all", solid = true })
    machine("copperflow:" .. kind .. "_on", "copperflow_" .. kind .. "_on", "copperflow:" .. kind .. "_off", label .. " (on)", { rotation = "facing_all", solid = true })
end
DISPLAY.funnel, DISPLAY.dropper, DISPLAY.dispenser = "Funnel", "Dropper", "Dispenser"

-- ---- the screen: nine slots, like a chest of one row --------------------------------------------------------------------------------
local function open_screen(x, y, z, block)
    if engine.is_authority and not engine.is_authority() then
        if chat and chat.send then chat.send("This machine's slots can't be opened from a joined game yet (they work, you just cannot look inside).", 1, 0.8, 0.4) end
        return true
    end
    local inv = survival and survival.inventory
    if not (inv and inv.open_container) then return false end
    local h = cont.at(x, y, z)
    if h:size("main") == 0 then h:resize("main", copperflow.logistics.slots) end
    return inv.open_container({
        title = (MACHINE[block] or "Machine"):gsub(" %(.*%)", ""), size = copperflow.logistics.slots,
        get = function(i)
            local item, count, meta = h:stack("main", i)
            if not item then return nil end
            return { name = item, count = count, meta = meta }
        end,
        set = function(i, s)
            if s and s.count > 0 then h:set_stack("main", i, s.name, s.count, s.meta) else h:set_stack("main", i) end
        end,
    })
end
cont.on_open(function(x, y, z, block) if MACHINE[block] then return open_screen(x, y, z, block) end return false end)
copperflow.logistics.open = open_screen

-- ---- after a load: take up the work again ---------------------------------------------------------------------------------------------
local names = {}
for n in pairs(MACHINE) do names[#names + 1] = n end
table.sort(names)
engine.register_lbm({ name = "copperflow:logistics_start", nodenames = names, run_at_every_load = true,
    action = function(x, y, z) X.core().on_change(x, y, z, nil) end })

-- ---- recipes --------------------------------------------------------------------------------------------------------------------------
local done = false
events.on("update", function()
    if done then return end
    done = true
    if not (survival and survival.register_craft) then return end
    local function have(...) for _, n in ipairs({ ... }) do if engine.get_block_id(n) == 0 then return false end end return true end
    local Cu, Cb, Pl = "ore_copper", "cobble", "planks_oak"
    local Chest = (engine.get_block_id("chest") or 0) ~= 0 and "chest" or Pl
    if have(Cu, Chest) then
        survival.register_craft({ id = "copperflow:funnel", output = "copperflow:funnel_open", count = 1,
                                  recipe = { { Cu, "", Cu }, { Cu, Chest, Cu }, { "", Cu, "" } } })
    end
    if have(Cb, "copperflow:pipe") then
        survival.register_craft({ id = "copperflow:dropper", output = "copperflow:dropper_off", count = 1,
                                  recipe = { { Cb, Cb, Cb }, { Cb, "copperflow:pipe", Cb }, { Cb, Cb, Cb } } })
    end
    if have("copperflow:actuator") then
        survival.register_craft({ id = "copperflow:dispenser", output = "copperflow:dispenser_off", count = 1,
                                  type = "shapeless", recipe = { "copperflow:dropper_off", "copperflow:actuator" } })
    end
end, { name = "copperflow_recipes_logistics" })
