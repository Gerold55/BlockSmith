-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- infusion_core.lua: the rules of the Crystal Infusion Cauldron as plain Lua (no engine calls), so they can be tested and copied.
--   state = { liquid = nil | "spring_water" | "amber_sap" | "verdigris_brine", reagents = { "item", ... }, essence = nil | recipe }
--   C.pour(state, liquid)        -> true | false, reason        (step 1: fill the water base)
--   C.add_reagent(state, item)   -> "accepted" | "infused", recipe | "rejected", reason     (step 2: reagents; the crystal activates)
--   C.dip(state)                 -> flask item name, recipe | nil, reason                    (step 3: an empty flask takes the essence)
--   C.flask_name(recipe, n)      -> "infusion:flask_<id>_<n>"  (n doses left)
-- Add your own essence:  infusion_core.register_recipe({ id = "my_essence", liquid = "spring_water", reagents = { "a", "b" }, effect = "speed", ... })
local C = {}
C.liquids = {
    spring_water    = { title = "Spring Water",    items = { water_bucket = "bucket" } },        -- item -> what you get back
    amber_sap       = { title = "Amber Sap",       items = { ["prism:amber_sap"] = false, amber_sap = false } },   -- (the Prism Chasm's sap block is prism:amber_sap)
    verdigris_brine = { title = "Verdigris Brine", items = { ["infusion:verdigris_brine"] = false } },
}
C.recipes, C.by_id = {}, {}
C.CHARGES = 5        -- doses one dipped flask holds (the poster: 3-5; set it before the flask items are made, or per recipe: def.charges)
C.EMPTY_FLASK = "infusion:flask"

-- def = { id, title, liquid, reagents = { one or more item names }, effect (an effects id) | cleanse = true, level, duration (s), color = { r, g, b }, charges, text }
function C.register_recipe(def)
    assert(def.id and def.liquid and def.reagents and #def.reagents >= 1, "register_recipe needs id, liquid and reagents")
    if C.by_id[def.id] then for i, r in ipairs(C.recipes) do if r.id == def.id then table.remove(C.recipes, i) break end end end
    def.level, def.duration = def.level or 1, def.duration or 90
    C.by_id[def.id] = def; C.recipes[#C.recipes + 1] = def
    return def
end
function C.charges(recipe) return recipe and recipe.charges or C.CHARGES end

function C.liquid_of_item(item)
    for name, l in pairs(C.liquids) do if l.items[item] ~= nil then return name, l.items[item] end end
end
function C.new_state() return { liquid = nil, reagents = {}, essence = nil } end

function C.pour(state, liquid)
    if state.essence then return false, "The cauldron is full of " .. state.essence.title .. ". Dip a flask first." end
    if state.liquid then return false, "The cauldron already holds " .. C.liquids[state.liquid].title .. "." end
    if not C.liquids[liquid] then return false, "That is not a liquid the cauldron takes." end
    state.liquid, state.reagents = liquid, {}
    return true
end
C.add_liquid = C.pour       -- (the basin's old name)

local function wanted(liquid, item)
    for _, r in ipairs(C.recipes) do
        if r.liquid == liquid then for _, w in ipairs(r.reagents) do if w == item then return true end end end
    end
    return false
end
function C.accepts(state, item) return state.liquid ~= nil and state.essence == nil and wanted(state.liquid, item) end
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
    if state.essence then return "rejected", "The essence is ready: dip a flask." end
    if not state.liquid then return "rejected", "Pour a liquid into the cauldron first." end
    if not wanted(state.liquid, item) then return "rejected", "The crystal does not react to that." end
    for _, have in ipairs(state.reagents) do if have == item then return "rejected", "That reagent is already in the pool." end end
    state.reagents[#state.reagents + 1] = item
    for _, r in ipairs(C.recipes) do
        if r.liquid == state.liquid and #r.reagents == #state.reagents and has_all(state.reagents, r.reagents) then
            state.essence = r
            return "infused", r
        end
    end
    -- a pool that can no longer become any recipe is cleared at once (the reagents are lost, the liquid stays)
    local still = false
    for _, r in ipairs(C.recipes) do
        if r.liquid == state.liquid and #r.reagents > #state.reagents and has_all(r.reagents, state.reagents) then still = true end
    end
    if not still then state.reagents = {}; return "rejected", "The pool turns cloudy: those reagents do not go together. (They are lost.)" end
    return "accepted"
end
function C.dip(state)
    if not state.essence then
        return nil, state.liquid and "The crystal has nothing to infuse yet: add reagents." or "The cauldron is empty."
    end
    local r = state.essence
    state.liquid, state.reagents, state.essence = nil, {}, nil
    return C.flask_name(r, C.charges(r)), r
end
-- what to tell a player who looks into the cauldron
function C.describe(state)
    if state.essence then return state.essence.title .. " is ready: dip an Adventurer's Flask (" .. C.charges(state.essence) .. " doses)." end
    if not state.liquid then return "The cauldron is empty. Pour in water, amber sap or verdigris brine." end
    local t = C.liquids[state.liquid].title
    if #state.reagents == 0 then return t .. ". Add reagents." end
    return t .. " and " .. #state.reagents .. " reagent(s). The crystal waits for the rest."
end

function C.is_reagent(item)
    for _, r in ipairs(C.recipes) do for _, w in ipairs(r.reagents) do if w == item then return true end end end
    return false
end
function C.flask_name(recipe, charges) return "infusion:flask_" .. recipe.id .. "_" .. charges end
function C.take_flask(recipe) return C.flask_name(recipe, C.charges(recipe)) end

-- The six essences of the poster. Reagent items named infusion:* are made by this mod (init.lua says where they come from).
C.register_recipe({ id = "hearty",       title = "Hearty Essence",       liquid = "spring_water",    reagents = { "infusion:truffle", "infusion:honey" },
    effect = "regeneration",    duration = 90,  color = { 0.95, 0.35, 0.5 },  text = "Gradual health regeneration and saturation." })
C.register_recipe({ id = "cave_glow",    title = "Cave-Glow Essence",    liquid = "spring_water",    reagents = { "infusion:gloom_moth_dust" },
    effect = "night_vision",    duration = 240, color = { 0.3, 0.8, 1.0 },    text = "Highlights the dark of caves and what lurks in it." })
C.register_recipe({ id = "ironbark",     title = "Ironbark Essence",     liquid = "amber_sap",       reagents = { "infusion:bramble_resin" },
    effect = "resistance",      duration = 120, color = { 0.85, 0.6, 0.2 },   text = "Sturdier armour and less knockback." })
C.register_recipe({ id = "ember_shield", title = "Ember-Shield Essence", liquid = "amber_sap",       reagents = { "infusion:cinder_beetle_gland" },
    effect = "fire_resistance", duration = 240, color = { 1.0, 0.5, 0.15 },   text = "Protects against heat, embers and lava." })
C.register_recipe({ id = "tide_stride",  title = "Tide-Stride Essence",  liquid = "verdigris_brine", reagents = { "star_coral" },
    effect = "water_breathing", duration = 240, color = { 0.3, 0.9, 0.85 },   text = "Underwater respiration and swift swimming." })
C.register_recipe({ id = "purging",      title = "Purging Essence",      liquid = "spring_water",    reagents = { "infusion:amber_venom" },
    cleanse = true,                                                            color = { 0.85, 0.9, 0.5 },  text = "Instantly cleanses venom, snares and debuffs." })
return C
