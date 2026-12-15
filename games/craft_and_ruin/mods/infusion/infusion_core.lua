-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- infusion_core.lua: the rules of the Crystal Infusion Basin as plain Lua (no engine calls), so they can be tested and copied.
--   state = { liquid = nil | "spring_water" | "amber_sap", reagents = { "item", ... } }
--   C.add_liquid(state, liquid) -> true | false, reason
--   C.add_reagent(state, item)  -> "accepted" | "brewed", recipe | "rejected", reason
--   C.take_flask(recipe)        -> the flask item name for a full flask of that essence
-- Add your own essence:  infusion_core.register_recipe({ id = "my_essence", liquid = "spring_water", reagents = { "a", "b" }, effect = "speed", ... })
local C = {}
C.liquids = {
    spring_water = { title = "Spring Water", items = { water_bucket = "bucket" } },     -- item -> what you get back
    amber_sap    = { title = "Amber Sap",    items = { amber_sap = false } },
}
C.recipes, C.by_id = {}, {}
C.CHARGES = 3

-- def = { id, title, liquid, reagents = { two or more item names }, effect (an effects id) | cleanse = true, level, duration (s), color = { r, g, b } }
function C.register_recipe(def)
    assert(def.id and def.liquid and def.reagents and #def.reagents >= 1, "register_recipe needs id, liquid and reagents")
    if C.by_id[def.id] then for i, r in ipairs(C.recipes) do if r.id == def.id then table.remove(C.recipes, i) break end end end
    def.level, def.duration = def.level or 1, def.duration or 90
    C.by_id[def.id] = def; C.recipes[#C.recipes + 1] = def
    return def
end

function C.liquid_of_item(item)
    for name, l in pairs(C.liquids) do if l.items[item] ~= nil then return name, l.items[item] end end
end
function C.new_state() return { liquid = nil, reagents = {} } end
function C.add_liquid(state, liquid)
    if state.liquid then return false, "The basin already holds " .. C.liquids[state.liquid].title .. "." end
    if not C.liquids[liquid] then return false, "That is not a liquid the basin takes." end
    state.liquid, state.reagents = liquid, {}
    return true
end
local function wanted(liquid, item)
    for _, r in ipairs(C.recipes) do
        if r.liquid == liquid then for _, w in ipairs(r.reagents) do if w == item then return true end end end
    end
    return false
end
function C.accepts(state, item) return state.liquid ~= nil and wanted(state.liquid, item) end
local function has_all(list, need)
    local count = {}
    for _, i in ipairs(list) do count[i] = (count[i] or 0) + 1 end
    for _, n in ipairs(need) do
        if (count[n] or 0) <= 0 then return false end
        count[n] = count[n] - 1
    end
    return true
end
function C.add_reagent(state, item)
    if not state.liquid then return "rejected", "Pour water or amber sap into the basin first." end
    if not wanted(state.liquid, item) then return "rejected", "The crystal does not react to that." end
    for _, have in ipairs(state.reagents) do if have == item then return "rejected", "That reagent is already in the pool." end end
    state.reagents[#state.reagents + 1] = item
    for _, r in ipairs(C.recipes) do
        if r.liquid == state.liquid and #r.reagents == #state.reagents and has_all(state.reagents, r.reagents) then return "brewed", r end
    end
    -- a pool that can no longer become any recipe is cleared at once (the reagents are lost, the liquid stays)
    local still = false
    for _, r in ipairs(C.recipes) do
        if r.liquid == state.liquid and #r.reagents > #state.reagents and has_all(r.reagents, state.reagents) then still = true end
    end
    if not still then state.reagents = {}; return "rejected", "The pool turns cloudy: those reagents do not go together. (They are lost.)" end
    return "accepted"
end
-- The brewing-stand way (the basin's screen): one liquid item and the reagent items in the slots, all at once.
--   C.match(liquid_item, { "item", ... }) -> recipe | nil       C.is_reagent(item) -> bool       C.BREW_TIME seconds per batch
C.BREW_TIME = 12
function C.is_reagent(item)
    for _, r in ipairs(C.recipes) do for _, w in ipairs(r.reagents) do if w == item then return true end end end
    return false
end
function C.match(liquid_item, items)
    local liquid = liquid_item and C.liquid_of_item(liquid_item)
    if not liquid then return nil end
    for _, r in ipairs(C.recipes) do
        if r.liquid == liquid and #r.reagents == #items and has_all(items, r.reagents) then return r end
    end
end
function C.flask_name(recipe, charges) return "infusion:flask_" .. recipe.id .. "_" .. charges end
function C.take_flask(recipe) return C.flask_name(recipe, C.CHARGES) end

-- the essences of the poster (items are ones Craft & Ruin has; swap them with recipes.* style overrides or register_recipe again)
C.register_recipe({ id = "hearty",     title = "Hearty Essence",     liquid = "spring_water", reagents = { "golden_apple", "wheat_seeds" }, effect = "regeneration",    duration = 60,  color = { 0.95, 0.35, 0.5 } })
C.register_recipe({ id = "cave_glow",  title = "Cave-Glow Essence",  liquid = "spring_water", reagents = { "gold_ingot", "wheat_seeds" },        effect = "night_vision",    duration = 240, color = { 0.3, 0.8, 1.0 } })
C.register_recipe({ id = "ironbark",   title = "Ironbark Essence",   liquid = "amber_sap",    reagents = { "iron_ingot", "wheat_seeds" },       effect = "resistance",      duration = 120, color = { 0.85, 0.6, 0.2 } })
C.register_recipe({ id = "ember_shield", title = "Ember-Shield Essence", liquid = "amber_sap", reagents = { "coal", "gunpowder" },              effect = "fire_resistance", duration = 240, color = { 1.0, 0.5, 0.15 } })
C.register_recipe({ id = "tide_stride", title = "Tide-Stride Essence", liquid = "spring_water", reagents = { "star_coral", "raw_fish" },         effect = "water_breathing", duration = 240, color = { 0.3, 0.9, 0.85 } })
C.register_recipe({ id = "purging",    title = "Purging Essence",    liquid = "spring_water", reagents = { "bone_meal", "feather" },            cleanse = true,                             color = { 0.85, 0.9, 0.5 } })
return C
