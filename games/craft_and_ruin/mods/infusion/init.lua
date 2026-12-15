-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- Crystal Infusion (Craft & Ruin): the Crystal Infusion Basin and the Adventurer's Flasks. See docs/guides/infusion.md.
-- It replaces the brewing stand: right-click opens a screen with a liquid slot (water bucket / amber sap), two reagent slots and three flask
-- slots; when they make an essence the crystal glows, the arrow fills, and every empty flask becomes a full flask (3 doses).
-- The rules are in infusion_core.lua (plain Lua, tested); this file has the blocks, models, flasks and the right-click.
local C = dofile(g_CurrentModPath .. "/infusion_core.lua")
local containers = require("containers")
infusion = infusion or {}
infusion.core = C
local function say(text) if chat and chat.send then chat.send(text) end end
local function has(name) return engine.get_block_def and engine.get_block_def(name) ~= nil end

-- ---- flasks ---------------------------------------------------------------------------------------------------------------------
local function item(name, picture, desc) engine.register_block(name, 1, 1, 1, picture, nil, { description = desc, inventory_image = picture }) end
item("infusion:flask", "infusion_flask_empty.png", "Adventurer's Flask")

local function next_item(recipe, n) return n > 1 and C.flask_name(recipe, n - 1) or "infusion:flask" end
local function use_flask(recipe, n)
    local nxt = next_item(recipe, n)
    local function swap_slot(slot)
        local name, count = hotbar.get_slot(slot)
        if (count or 1) > 1 then hotbar.set_slot(slot, name, count - 1); engine.give_item(nxt, 1) else hotbar.set_slot(slot, nxt, 1) end
    end
    if recipe.effect then
        -- one dose of the essence: the flask turns into the next, emptier flask
        effects.register_potion(C.flask_name(recipe, n), { effect = recipe.effect, level = recipe.level, duration = recipe.duration, returns = nxt })
    else
        engine.register_item_use(C.flask_name(recipe, n), function(pointed)
            if pointed and pointed.repeat_click then return false end
            effects.clear(nil, { harmful = true })
            swap_slot(hotbar.get_active_slot())
            say("The essence washes the venom and debuffs away.")
            if engine.swing_hand then engine.swing_hand() end
            return true
        end)
    end
end

-- infusion.register_essence(def): see infusion_core.register_recipe; also makes the three flask items (3, 2 and 1 doses left)
function infusion.register_essence(def)
    C.register_recipe(def)
    for n = 1, C.CHARGES do
        item(C.flask_name(def, n), "infusion_flask_" .. (def.picture or def.id) .. ".png", (def.title:gsub("Essence", "Flask")) .. " (" .. n .. ")")
        use_flask(def, n)
    end
end
local builtin = {}
for _, r in ipairs(C.recipes) do builtin[#builtin + 1] = r end
for _, r in ipairs(builtin) do infusion.register_essence(r) end

-- ---- models: a limestone pedestal with a pool, bronze brackets and the floating crystal ------------------------------------------------
local function boxed(from, to, tex)
    local faces = {}
    for _, s in ipairs({ "north", "east", "south", "west", "up", "down" }) do faces[s] = { texture = tex } end
    return { from = from, to = to, faces = faces }
end
-- Like the poster: a carved limestone pedestal (runes on every side), a raised rim with bronze corner blocks, a glowing pool sunk inside it,
-- and two bronze brackets that rise from opposite corners and bend in over the pool to hold the floating Prism Focus Crystal.
local function basin_model(pool)
    local els = {
        boxed({ 0, 0, 0 }, { 16, 9, 16 }, "#side"),                                                    -- the pedestal
        boxed({ 0, 9, 3 }, { 3, 12, 13 }, "#top"), boxed({ 13, 9, 3 }, { 16, 12, 13 }, "#top"),         -- the rim: four walls round the pool
        boxed({ 3, 9, 0 }, { 13, 12, 3 }, "#top"), boxed({ 3, 9, 13 }, { 13, 12, 16 }, "#top"),
        boxed({ 3, 9, 3 }, { 13, 9.5, 13 }, "#top"),                                                    -- the pool's floor
        boxed({ 0, 0, 0 }, { 3, 4, 3 }, "#corner"), boxed({ 13, 0, 0 }, { 16, 4, 3 }, "#corner"),       -- bronze corner blocks, low
        boxed({ 0, 0, 13 }, { 3, 4, 16 }, "#corner"), boxed({ 13, 0, 13 }, { 16, 4, 16 }, "#corner"),
        boxed({ 0, 9, 0 }, { 3, 12, 3 }, "#corner"), boxed({ 13, 9, 0 }, { 16, 12, 3 }, "#corner"),     -- ... and high, round the rim
        boxed({ 0, 9, 13 }, { 3, 12, 16 }, "#corner"), boxed({ 13, 9, 13 }, { 16, 12, 16 }, "#corner"),
        boxed({ 0.5, 12, 0.5 }, { 2.5, 16, 2.5 }, "#bronze"), boxed({ 13.5, 12, 13.5 }, { 15.5, 16, 15.5 }, "#bronze"),   -- the brackets: up ...
        boxed({ 2.5, 14, 0.5 }, { 6, 16, 2.5 }, "#bronze"), boxed({ 10, 14, 13.5 }, { 13.5, 16, 15.5 }, "#bronze"),      -- ... and in to the crystal
        boxed({ 6, 13, 6 }, { 10, 16, 10 }, "#crystal"),                                                 -- the Prism Focus Crystal
        boxed({ 5, 14, 0.5 }, { 6.8, 16, 6 }, "#bronze"), boxed({ 9.2, 14, 10 }, { 11, 16, 15.5 }, "#bronze"),
    }
    if pool then els[#els + 1] = boxed({ 3, 10.4, 3 }, { 13, 10.5, 13 }, "#pool") end                   -- the pool, sunk below the rim top
    return { textures = { side = "infusion_side", top = "infusion_top", corner = "infusion_bronze_corner", bronze = "infusion_bronze",
                          crystal = "infusion_crystal", pool = pool or "infusion_top" }, elements = els }
end
engine.register_model("infusion_basin", basin_model(nil))
engine.register_model("infusion_basin_water", basin_model("infusion_pool"))
engine.register_model("infusion_basin_infused", basin_model("infusion_essence"))

-- ---- the blocks: a brewing stand's screen ---------------------------------------------------------------------------------------------
-- Right-click opens the screen (the same screens furnaces and chests use): the LIQUID slot (a water bucket or amber sap), two REAGENT slots,
-- and up to three FLASK slots (empty Adventurer's Flasks). Shift-click sends an item to the right slot. When the liquid and the reagents
-- make an essence the crystal glows and the arrow fills (BREW_TIME seconds); then every empty flask in the flask slots becomes a full
-- flask (3 doses) of that essence, the reagents are used up and the liquid is spent (a bucket stays behind, empty).
local lists = { liquid = 1, reagent = 2, flask = 3 }
local function is_flask(item) return item == "infusion:flask" end
local function stack_item(h, list, i) local it = h:stack(list, i); return it end
local function reagent_items(h)
    local out = {}
    for i = 1, lists.reagent do local it = stack_item(h, "reagent", i); if it then out[#out + 1] = it end end
    return out
end
local function current_recipe(h)
    local liquid = stack_item(h, "liquid", 1)
    local rec = C.match(liquid, reagent_items(h))
    if not rec then return nil end
    for i = 1, lists.flask do if is_flask(stack_item(h, "flask", i)) then return rec end end    -- (nothing to fill: nothing brews)
end
local function ensure_lists(h)           -- (a basin set by a script or structure has no slots yet: placing it by hand makes them)
    for name, n in pairs(lists) do if h:size(name) == 0 then h:resize(name, n) end end
end
local last_step = {}
local function brew_step(x, y, z, dt)
    local h = containers.at(x, y, z)
    ensure_lists(h)
    local name = engine.get_block_name(x, y, z)
    local rec = current_recipe(h)
    local progress = h:number("progress", 0)
    if rec then
        progress = progress + dt
        if progress >= C.BREW_TIME then
            for i = 1, lists.reagent do                                 -- the reagents are used up
                local it, n = h:stack("reagent", i)
                if it then if n > 1 then h:set_stack("reagent", i, it, n - 1) else h:set_stack("reagent", i) end end
            end
            local liquid, n = h:stack("liquid", 1)                      -- the liquid is spent (a bucket stays, empty)
            local _, back = C.liquid_of_item(liquid)
            if back then h:set_stack("liquid", 1, back, 1)
            elseif n > 1 then h:set_stack("liquid", 1, liquid, n - 1) else h:set_stack("liquid", 1) end
            for i = 1, lists.flask do
                if is_flask(stack_item(h, "flask", i)) then h:set_stack("flask", i, C.take_flask(rec), 1) end
            end
            progress = 0
        end
    else
        progress = math.max(0, progress - dt * 2)
    end
    h:set("progress", progress)
    local want = rec and "infusion:basin_infused" or (C.liquid_of_item(stack_item(h, "liquid", 1)) and "infusion:basin_water" or "infusion:basin")
    if name ~= want then containers.swap(x, y, z, want) end
end
infusion.progress = function(x, y, z) return containers.at(x, y, z):number("progress", 0) / C.BREW_TIME end

-- Right-click with an item in hand drops it straight into the pool (the poster's way): water bucket / amber sap into the liquid slot,
-- a reagent into a free reagent slot, an empty flask into a free flask slot. With an empty hand (or anything else) the screen opens.
local function held_stack()
    if not (hotbar and hotbar.get_active_slot and hotbar.get_slot) then return nil end
    local slot = hotbar.get_active_slot()
    local name, count = hotbar.get_slot(slot)
    if not name or name == "" or name == "air" then return nil end
    return name, count or 1, slot
end
local function quick_put(x, y, z)
    local h = containers.at(x, y, z)
    ensure_lists(h)
    local held, count, slot = held_stack()
    if not held then return false end
    local list = C.liquid_of_item(held) and "liquid" or is_flask(held) and "flask" or C.is_reagent(held) and "reagent" or nil
    if not list then return false end
    for i = 1, lists[list] do
        if not h:stack(list, i) and h:set_stack(list, i, held, 1) then
            if not (engine.is_creative and engine.is_creative()) then
                if count <= 1 then hotbar.set_slot(slot, "", 0) else hotbar.set_slot(slot, held, count - 1) end
            end
            say(list == "liquid" and "The pool fills." or list == "flask" and "The flask is set in the pool." or "The reagent sinks into the pool.")
            return true
        end
    end
    return false                                              -- (all slots of that kind are taken: show the screen)
end
local function slot_screen()
    return {
        title = "Crystal Infusion Basin", height = 84,
        slots = { { "liquid", 1, 20, 35 }, { "reagent", 1, 60, 17 }, { "reagent", 2, 82, 17 },
                  { "flask", 1, 50, 58 }, { "flask", 2, 72, 58 }, { "flask", 3, 94, 58 } },
        draw = function(c)
            local s, u = c.s, c.ui or {}
            -- the arrow, with bubbles rising as it fills
            local ax, ay = c.x + 120 * s, c.y + 38 * s
            ui.draw_rect(ax, ay + 4 * s, 24 * s, 8 * s, 0.35, 0.35, 0.35, 1)
            local w = math.floor(24 * s * (u.arrow or 0))
            if w > 0 then ui.draw_rect(ax, ay + 4 * s, w, 8 * s, 0.45, 0.9, 0.95, 1) end
            -- the Prism Focus Crystal over the reagents: dim, bright while it works
            local g = (u.arrow or 0) > 0 and (0.7 + 0.3 * math.sin(ui.get_time() * 6)) or 0.35
            ui.draw_rect(c.x + 72 * s, c.y + 3 * s, 8 * s, 8 * s, 0.6 * g, 0.9 * g, 1.0 * g, 1)
            if (u.arrow or 0) > 0 then
                for i = 0, 3 do
                    local t = (ui.get_time() * 0.8 + i * 0.25) % 1
                    ui.draw_rect(c.x + (58 + i * 7) * s, c.y + (52 - t * 16) * s, 2 * s, 2 * s, 0.7, 0.95, 1, 1 - t)
                end
            end
        end,
    }
end
local function variant(name, light, creative)
    containers.register(name, { description = "Crystal Infusion Basin", texture = "infusion_limestone.png", hardness = 2.5, tool = "pickaxe",
        drops = "infusion:basin", in_creative = creative,
        on_open = function(x, y, z) return quick_put(x, y, z) end, groups = { container = 1, stone = 1 }, light = light, lists = lists,
        accepts = { liquid = function(item) return C.liquid_of_item(item) ~= nil end, reagent = function(item) return C.is_reagent(item) end,
                    flask = function(item) return is_flask(item) end },
        quick_list = function(item)
            if C.liquid_of_item(item) then return "liquid" elseif is_flask(item) then return "flask" elseif C.is_reagent(item) then return "reagent" end
        end,
        ui_state = function(x, y, z) return { arrow = infusion.progress(x, y, z) } end,
        screen = slot_screen(),
        props = { model = "infusion_" .. name:match("[^:]+$"), transparent = true } })
end
variant("infusion:basin", nil, true)
variant("infusion:basin_water", nil, false)
variant("infusion:basin_infused", 11, false)
if engine.register_abm then
    engine.register_abm({ label = "infusion basin brews", nodenames = { "infusion:basin", "infusion:basin_water", "infusion:basin_infused" }, interval = 1, chance = 1,
        action = function(x, y, z)
            if engine.is_authority and not engine.is_authority() then return end
            local k = x .. "," .. y .. "," .. z
            local now = containers.now()
            local dt = last_step[k] and math.min(5, now - last_step[k]) or 1
            last_step[k] = now
            if dt > 0 then brew_step(x, y, z, dt) end
        end })
end

-- ---- recipes ----------------------------------------------------------------------------------------------------------------------
if survival and survival.register_craft then
    survival.register_craft({ id = "infusion:basin", output = "infusion:basin",
        recipe = { { "copper_ingot", "prism:focus_lens", "copper_ingot" }, { "prism:limestone_brick", "", "prism:limestone_brick" },
                   { "prism:limestone_brick", "prism:limestone_brick", "prism:limestone_brick" } } })
    survival.register_craft({ id = "infusion:flask", output = "infusion:flask", count = 2,
        recipe = { { "glass", "iron_ingot", "glass" }, { "glass", "", "glass" }, { "", "glass", "" } } })
end
print("[Infusion] Ready: " .. #C.recipes .. " essences")
