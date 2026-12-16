-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- Crystal Infusion (Craft & Ruin): the Crystal Infusion Cauldron, resonant essences and the Adventurer's Flasks. See docs/guides/infusion.md.
--   1. FILL    right-click the cauldron with a water bucket, amber sap or verdigris brine
--   2. ADD     right-click with reagents, one at a time; when they make an essence the crystal activates and the pool changes colour
--   3. DIP     right-click with an empty Adventurer's Flask: it comes back with 5 doses and the cauldron is empty again
--   Empty hand: tells you what is in the cauldron. Sneak + empty hand: tips it out. No fire, no distilling, no screen.
-- The rules are in infusion_core.lua (plain Lua, tested); this file has the blocks, models, flasks, reagent items and where they come from.
local C = dofile(g_CurrentModPath .. "/infusion_core.lua")
local containers = require("containers")
infusion = infusion or {}
infusion.core = C
local function say(text) if chat and chat.send then chat.send(text) end end
local function item(name, picture, desc) engine.register_block(name, 1, 1, 1, picture, nil, { description = desc, inventory_image = picture }) end

-- ---- reagents, brine and flasks ----------------------------------------------------------------------------------------------------
item("infusion:flask", "infusion_flask_empty.png", "Adventurer's Flask")
infusion.reagents = {
    { id = "truffle",             title = "Truffle" },
    { id = "honey",               title = "Honey" },
    { id = "gloom_moth_dust",     title = "Gloom-Moth Dust" },
    { id = "bramble_resin",       title = "Bramble Resin" },
    { id = "cinder_beetle_gland", title = "Cinder-Beetle Gland" },
    { id = "amber_venom",         title = "Amber Venom" },
    { id = "verdigris_brine",     title = "Verdigris Brine" },
}
for _, r in ipairs(infusion.reagents) do item("infusion:" .. r.id, "infusion_" .. r.id .. ".png", r.title) end

local function next_item(recipe, n) return n > 1 and C.flask_name(recipe, n - 1) or C.EMPTY_FLASK end
local function use_flask(recipe, n)
    local nxt = next_item(recipe, n)
    if recipe.effect then
        -- one dose of the essence: the flask turns into the next, emptier flask
        effects.register_potion(C.flask_name(recipe, n), { effect = recipe.effect, level = recipe.level, duration = recipe.duration, returns = nxt })
    else
        engine.register_item_use(C.flask_name(recipe, n), function(pointed)
            if pointed and pointed.repeat_click then return false end
            effects.clear(nil, { harmful = true })
            local slot = hotbar.get_active_slot()
            local name, count = hotbar.get_slot(slot)
            if (count or 1) > 1 then hotbar.set_slot(slot, name, count - 1); engine.give_item(nxt, 1) else hotbar.set_slot(slot, nxt, 1) end
            say("The essence washes the venom and debuffs away.")
            if engine.swing_hand then engine.swing_hand() end
            return true
        end)
    end
end

-- ---- models: a hollow limestone cauldron with bronze bands and a floating crystal -----------------------------------------------------
local function boxed(from, to, tex)
    local faces = {}
    for _, s in ipairs({ "north", "east", "south", "west", "up", "down" }) do faces[s] = { texture = tex } end
    return { from = from, to = to, faces = faces }
end
-- Like the poster: four short feet, a carved limestone body with an engraved bronze band round it, a raised rim round a hollow basin whose
-- pool glows, and the Prism Focus Crystal hanging over the middle.
local function cauldron_model(pool)
    local els = {
        boxed({ 0, 0, 0 }, { 4, 3, 4 }, "#stone"), boxed({ 12, 0, 0 }, { 16, 3, 4 }, "#stone"),            -- feet
        boxed({ 0, 0, 12 }, { 4, 3, 16 }, "#stone"), boxed({ 12, 0, 12 }, { 16, 3, 16 }, "#stone"),
        boxed({ 1, 3, 1 }, { 15, 12, 15 }, "#stone"),                                                         -- the body
        boxed({ 0.5, 5, 0.5 }, { 15.5, 8, 15.5 }, "#band"),                                                   -- the engraved bronze band
        boxed({ 0, 12, 0 }, { 16, 13, 16 }, "#stone"),                                                        -- the rim ...
        boxed({ 0, 13, 0 }, { 2, 14, 16 }, "#stone"), boxed({ 14, 13, 0 }, { 16, 14, 16 }, "#stone"),
        boxed({ 2, 13, 0 }, { 14, 14, 2 }, "#stone"), boxed({ 2, 13, 14 }, { 14, 14, 16 }, "#stone"),
        boxed({ 0, 13, 0 }, { 3, 14.5, 3 }, "#corner"), boxed({ 13, 13, 0 }, { 16, 14.5, 3 }, "#corner"),    -- ... with bronze corner blocks
        boxed({ 0, 13, 13 }, { 3, 14.5, 16 }, "#corner"), boxed({ 13, 13, 13 }, { 16, 14.5, 16 }, "#corner"),
        boxed({ 6, 14.5, 6 }, { 10, 16, 10 }, "#crystal"),                                                    -- the Prism Focus Crystal
    }
    if pool then els[#els + 1] = boxed({ 2, 13, 2 }, { 14, 13.4, 14 }, "#pool") end                           -- the pool, just under the rim top
    els[#els + 1] = boxed({ 2, 12.2, 2 }, { 14, 12.8, 14 }, "#floor")                                         -- the basin floor
    return { textures = { stone = "infusion_limestone", band = "infusion_band", corner = "infusion_bronze_corner", crystal = "infusion_crystal",
                          pool = pool or "infusion_water", floor = "infusion_side" }, elements = els }
end

-- ---- the cauldron block (one variant per liquid and per essence, so the pool shows what is inside) --------------------------------------
-- The block's data (containers.at): liquid = a C.liquids name, reagents = "a,b", essence = a recipe id. containers.swap changes the look and keeps it.
local function load(h)
    local st = C.new_state()
    local l = h:get("liquid", "")
    if l ~= "" and C.liquids[l] then st.liquid = l end
    local rs = h:get("reagents", "")
    for r in rs:gmatch("[^,]+") do st.reagents[#st.reagents + 1] = r end
    local e = h:get("essence", "")
    if e ~= "" and C.by_id[e] then st.essence = C.by_id[e] end
    return st
end
local function save(h, st)
    h:set("liquid", st.liquid or ""); h:set("reagents", table.concat(st.reagents, ",")); h:set("essence", st.essence and st.essence.id or "")
end
local function variant_for(st)
    if st.essence then return "infusion:cauldron_e_" .. st.essence.id end
    if st.liquid then return "infusion:cauldron_l_" .. st.liquid end
    return "infusion:cauldron"
end
local function refresh(x, y, z, h, st)
    save(h, st)
    local want = variant_for(st)
    if engine.get_block_name(x, y, z) ~= want then containers.swap(x, y, z, want) end
end

local function held_stack()
    if not (hotbar and hotbar.get_active_slot and hotbar.get_slot) then return nil end
    local slot = hotbar.get_active_slot()
    local name, count = hotbar.get_slot(slot)
    if not name or name == "" or name == "air" then return nil end
    return name, count or 1, slot
end
local function creative() return engine.is_creative and engine.is_creative() end
local function use_up(held, count, slot, give_back)        -- one of the held item is spent; give_back (a bucket) goes to the hand or the bag
    if creative() then return end
    if count <= 1 then hotbar.set_slot(slot, give_back or "", give_back and 1 or 0)
    else hotbar.set_slot(slot, held, count - 1); if give_back then engine.give_item(give_back, 1) end end
end
local function sneaking() local st = engine.get_player_state and engine.get_player_state(); return st and st.sneaking end

-- Right-click on the cauldron. Returns true when it did something (the engine then shows nothing else).
function infusion.interact(x, y, z)
    local h = containers.at(x, y, z)
    local st = load(h)
    local held, count, slot = held_stack()
    if held then
        local liquid, back = C.liquid_of_item(held)
        if liquid then                                                                  -- step 1: fill
            local ok, why = C.pour(st, liquid)
            if not ok then say(why); return true end
            use_up(held, count, slot, back or nil)
            refresh(x, y, z, h, st); say(C.liquids[liquid].title .. " fills the cauldron.")
            return true
        elseif held == C.EMPTY_FLASK then                                               -- step 3: dip
            local flask, why = C.dip(st)
            if not flask then say(why); return true end
            use_up(held, count, slot)
            engine.give_item(flask, 1)
            refresh(x, y, z, h, st); say("You dip the flask: " .. C.by_id[flask:match("flask_(.+)_%d+$")].title .. ".")
            return true
        elseif C.is_reagent(held) then                                                  -- step 2: add a reagent
            local res, info = C.add_reagent(st, held)
            if res == "rejected" and not (info and info:find("cloudy")) then say(info); return true end
            use_up(held, count, slot)
            refresh(x, y, z, h, st)
            if res == "infused" then say("The crystal activates: " .. info.title .. ". Dip an empty flask.")
            elseif res == "accepted" then say("The reagent sinks into the pool.")
            else say(info) end
            return true
        end
    end
    if sneaking() and not held then
        if st.liquid then say("You tip the cauldron out."); h:set("liquid", ""); h:set("reagents", ""); h:set("essence", ""); refresh(x, y, z, h, C.new_state()) end
        return true
    end
    say(C.describe(st))
    return true
end

local function register_cauldron(name, pool, light, creative_tab)
    local model = name:gsub("[:]", "_")
    engine.register_model(model, cauldron_model(pool))
    containers.register(name, { description = "Crystal Infusion Cauldron", texture = "infusion_limestone.png", hardness = 2.5, tool = "pickaxe",
        drops = "infusion:cauldron", in_creative = creative_tab, light = light, groups = { container = 1, stone = 1 },
        on_open = function(x, y, z) return infusion.interact(x, y, z) end,
        props = { model = model, transparent = true } })
end
register_cauldron("infusion:cauldron", nil, nil, true)
for liquid in pairs(C.liquids) do register_cauldron("infusion:cauldron_l_" .. liquid, "infusion_pool_" .. liquid, nil, false) end

-- infusion.register_essence(def): see infusion_core.register_recipe. Makes the flask items (one per dose left) and a cauldron look for it.
local registered = {}
function infusion.register_essence(def)
    C.register_recipe(def)
    if registered[def.id] then return def end
    registered[def.id] = true
    for n = 1, C.charges(def) do
        item(C.flask_name(def, n), "infusion_flask_" .. (def.picture or def.id) .. ".png", (def.title:gsub("Essence", "Flask")) .. " (" .. n .. ")")
        use_flask(def, n)
    end
    register_cauldron("infusion:cauldron_e_" .. def.id, "infusion_pool_e_" .. (def.picture or def.id), 11, false)
    return def
end
local builtin = {}
for _, r in ipairs(C.recipes) do builtin[#builtin + 1] = r end
for _, r in ipairs(builtin) do infusion.register_essence(r) end

-- ---- the old Crystal Infusion Basin (a brewing-stand screen): kept so old worlds do not lose blocks; it turns into a cauldron ---------------
for _, name in ipairs({ "infusion:basin", "infusion:basin_water", "infusion:basin_infused" }) do
    containers.register(name, { description = "Crystal Infusion Basin (old)", texture = "infusion_limestone.png", hardness = 2.5, tool = "pickaxe",
        drops = "infusion:cauldron", in_creative = false, groups = { container = 1, stone = 1 }, props = { model = "infusion_infusion_cauldron", transparent = true } })
end
if engine.register_abm then
    engine.register_abm({ label = "old infusion basin becomes a cauldron", nodenames = { "infusion:basin", "infusion:basin_water", "infusion:basin_infused" },
        interval = 2, chance = 1,
        action = function(x, y, z)
            if engine.is_authority and not engine.is_authority() then return end
            containers.swap(x, y, z, "infusion:cauldron")
        end })
end

-- ---- where the reagents come from ---------------------------------------------------------------------------------------------------
-- infusion.add_source{ item, chance (0-1), count = { min, max }, block = function(name, y) -> bool  |  entity = function(kind) -> bool }
-- A block source fires when a player breaks a matching block, an entity source when a matching creature dies. The built-in ones use broad name
-- matches so they work with whatever biomes and creatures the game has; replace them with infusion.sources = {} and your own add_source calls.
infusion.sources = {}
function infusion.add_source(def) infusion.sources[#infusion.sources + 1] = def; return def end
local function roll(def)
    if math.random() > (def.chance or 0.05) then return 0 end
    local c = def.count or { 1, 1 }
    return math.random(c[1], c[2])
end
local function put(item_name, n, x, y, z)           -- (the game has engine.drop_item; the dedicated server uses the entities library)
    local f = engine.drop_item or (rawget(_G, "entities") and entities.drop_item)
    if f then f(item_name, n, x, y, z) end
end
local function has(s, ...) for _, w in ipairs({ ... }) do if s:find(w, 1, true) then return true end end return false end
infusion.add_source({ item = "infusion:truffle",       chance = 0.05, block = function(n) return has(n, "dirt", "grass", "mycelium", "podzol") end })
infusion.add_source({ item = "infusion:honey",         chance = 0.06, block = function(n) return has(n, "flower", "dandelion", "poppy", "tulip", "sunflower") end })
infusion.add_source({ item = "infusion:bramble_resin", chance = 0.04, block = function(n) return has(n, "leaves", "bramble", "thorn") end })
infusion.add_source({ item = "infusion:gloom_moth_dust", chance = 0.03, block = function(n, y) return y and y < 30 and has(n, "stone", "deepslate") end })
infusion.add_source({ item = "infusion:cinder_beetle_gland", chance = 0.04, block = function(n) return has(n, "magma", "basalt", "blackstone") end })
infusion.add_source({ item = "infusion:amber_venom", chance = 0.5, entity = function(k) return has(k, "spider", "snake", "thornling", "scorpion") end })
infusion.add_source({ item = "infusion:gloom_moth_dust", chance = 1, count = { 1, 3 }, entity = function(k) return has(k, "moth") end })
infusion.add_source({ item = "infusion:cinder_beetle_gland", chance = 1, count = { 1, 2 }, entity = function(k) return has(k, "cinder", "beetle") end })
events.on("block_broken", function(e)
    if engine.is_authority and not engine.is_authority() then return end
    if not e.block then return end
    for _, s in ipairs(infusion.sources) do
        if s.block and s.block(e.block, e.y) then
            local n = roll(s)
            if n > 0 then put(s.item, n, e.x + 0.5, e.y + 0.5, e.z + 0.5) end
        end
    end
end)
events.on("entity_died", function(e)
    if engine.is_authority and not engine.is_authority() then return end
    for _, s in ipairs(infusion.sources) do
        if s.entity and e.kind and s.entity(e.kind) then
            local n = roll(s)
            if n > 0 then put(s.item, n, e.x, e.y, e.z) end
        end
    end
end)

-- ---- recipes ----------------------------------------------------------------------------------------------------------------------
if survival and survival.register_craft then
    survival.register_craft({ id = "infusion:cauldron", output = "infusion:cauldron",
        recipe = { { "copper_ingot", "prism:focus_lens", "copper_ingot" }, { "prism:limestone_brick", "", "prism:limestone_brick" },
                   { "prism:limestone_brick", "prism:limestone_brick", "prism:limestone_brick" } } })
    survival.register_craft({ id = "infusion:flask", output = "infusion:flask", count = 2,
        recipe = { { "glass", "iron_ingot", "glass" }, { "glass", "", "glass" }, { "", "glass", "" } } })
    survival.register_craft({ id = "infusion:verdigris_brine", output = "infusion:verdigris_brine",
        recipe = { { "water_bucket", "verdigris_masonry" } } })
    -- stand-ins until creatures drop these: infusion.standin_recipes = false (set before this mod loads, or ignore the crafts) turns them off
    if infusion.standin_recipes ~= false then
        survival.register_craft({ id = "infusion:gloom_moth_dust", output = "infusion:gloom_moth_dust", count = 2, recipe = { { "bone_meal", "glass" } } })
        survival.register_craft({ id = "infusion:cinder_beetle_gland", output = "infusion:cinder_beetle_gland", recipe = { { "coal", "magma_block" } } })
        survival.register_craft({ id = "infusion:amber_venom", output = "infusion:amber_venom", recipe = { { "amber_sap", "bone_meal" } } })
    end
end
print("[Infusion] Ready: " .. #C.recipes .. " essences")
