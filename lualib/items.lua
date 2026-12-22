-- SPDX-License-Identifier: LGPL-2.1-or-later
-- Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
-- items.lua - items as data: what an item is, what it does when eaten or worn, and what its tooltip says.
--
-- Before: an item was a block with no shape (engine.register_block), and food, armour and tooltips were three separate calls of the
-- survival mod (survival.register_food / register_equipment / set_tooltip). Now one table says it all, and it sits in the registry
-- like everything else (kind "item"), so other mods can change or remove it with registry.override / disable and
-- registry.explain tells who did what.
--
--   items.register("mymod:apple_pie", {
--       description = "Apple Pie",
--       texture = "apple_pie.png",                      -- makes the item (no texture: the item already exists, see items.set)
--       food = { hunger = 8, saturation = 4.8 },        -- eat it with right click (hunger 2 = one drumstick)
--       tooltip = { "Still warm.", { text = "Grandma's recipe", color = { 1, 0.8, 0.3 } } },     -- extra grey lines
--       rarity = "uncommon",                            -- common | uncommon | rare | epic (the name's colour)
--   })
--   items.register("mymod:ruby_helmet", { texture = "ruby_helmet.png", equip = { slot = "head", armor = 3 } })
--      equip.slot: head | chest | legs | feet | glove_left | glove_right | backpack | pet, or a list ({ "glove_left", "glove_right" }
--      = fits either); equip.armor = armour points (a full bar shows 20)
--
--   items.set("bread", { tooltip = { "Baked fresh." } })        data for an item that already exists (yours or another mod's)
--   items.get(id) / items.has(id) / items.list() / items.food(id) / items.equip(id)
--   registry.override("item", "mymod:apple_pie", { food = { hunger = 10 } })      another mod changes it;  items.disable(id) takes the data away
--
-- Where the data goes: eating and armour need a game that does something with them. In Craft & Ruin the survival mod does (food, armour
-- slots, tooltips); in a game without it the data just waits in the registry and mods can read it with items.get.
-- Errors name the mod and the field. Everything here also works on a dedicated server (nothing here draws).

local registry = rawget(_G, "registry") or require("registry")

local items = {}
items.version = 1

local Kind = registry.kind("item", { legacy = true })       -- plain names are fine: "bread"

local RARITY = { common = true, uncommon = true, rare = true, epic = true }
local SLOTS = { head = true, chest = true, legs = true, feet = true, glove_left = true, glove_right = true, glove = true,
                backpack = true, pet = true }

local function check(id, def, where)
    local function bad(msg) error("[Items] " .. where .. "('" .. tostring(id) .. "'): " .. msg, 3) end
    if type(id) ~= "string" or id == "" then error("[Items] " .. where .. "(id, def): id must be a text", 3) end
    if type(def) ~= "table" then bad("def must be a table") end
    if def.food ~= nil then
        if type(def.food) ~= "table" or type(def.food.hunger) ~= "number" or def.food.hunger <= 0 then
            bad("food = { hunger = <number above 0>, saturation = <number> }") end
        if def.food.saturation ~= nil and type(def.food.saturation) ~= "number" then bad("food.saturation must be a number") end
    end
    if def.equip ~= nil then
        local e = def.equip
        if type(e) ~= "table" then bad("equip = { slot = \"head\", armor = 3 }") end
        local slots = type(e.slot) == "table" and e.slot or { e.slot }
        if #slots == 0 then bad("equip.slot is missing (one of: head, chest, legs, feet, glove_left, glove_right, backpack, pet)") end
        for _, s in ipairs(slots) do
            if type(s) ~= "string" then bad("equip.slot must be a name or a list of names") end
            if not SLOTS[s] then
                local near = registry.suggest and registry.suggest(s, SLOTS, 2) or {}
                bad("equip.slot '" .. s .. "' is not a slot" .. (#near > 0 and (" - did you mean " .. table.concat(near, ", ") .. "?") or ""))
            end
        end
        if e.armor ~= nil and type(e.armor) ~= "number" then bad("equip.armor must be a number") end
    end
    if def.tooltip ~= nil and type(def.tooltip) ~= "table" and type(def.tooltip) ~= "string" then bad("tooltip = { \"line\", ... }") end
    if def.rarity ~= nil and not RARITY[def.rarity] then bad("rarity must be common, uncommon, rare or epic") end
end

-- The fields that make the item itself (everything else is data above and goes to the registry only)
local DATA = { food = true, equip = true, tooltip = true, rarity = true }

function items.register(id, def, opts)
    check(id, def, "items.register")
    local d = {}
    for k, v in pairs(def) do d[k] = v end
    if d.texture and engine and engine.register_block then
        local props = { inventory_image = d.texture, description = d.description or id }
        for k, v in pairs(d) do
            if not DATA[k] and k ~= "texture" and k ~= "description" then props[k] = v end
        end
        engine.register_block(id, 1, 1, 1, d.texture, nil, props)
    end
    return Kind.register(id, d, opts)
end

-- data for an item that exists already
function items.set(id, data, opts)
    check(id, data, "items.set")
    local d = {}
    for k, v in pairs(data) do d[k] = v end
    d.existing = true
    return Kind.register(id, d, opts)
end

function items.get(id) return Kind.get(id) end
function items.has(id) return Kind.has(id) end
function items.list(filter) return Kind.list(filter) end
function items.override(id, changes) return Kind.override(id, changes) end
function items.disable(id) return Kind.disable(id) end
function items.enable(id) return Kind.enable(id) end
function items.food(id) local d = Kind.get(id); return d and d.food or nil end
function items.equip(id) local d = Kind.get(id); return d and d.equip or nil end

-- ---- handing the data to the game --------------------------------------------------------------------------------------------
-- Craft & Ruin's survival mod eats, wears and shows tooltips. Done once everything has loaded (the survival mod comes after the base),
-- and again whenever somebody changes an item afterwards.
local given = {}                 -- id -> what we gave the game, so a change or a disable can take it back

local function give(id)
    local d = Kind.get(id)                                   -- nil when disabled
    local old = given[id] or {}
    local new = {}
    if rawget(_G, "survival") then
        if d and d.food then
            survival.register_food(id, d.food.hunger, d.food.saturation); new.food = true
        elseif old.food and survival.register_food then survival.register_food(id, nil) end
        if d and d.equip and survival.register_equipment then
            survival.register_equipment(id, d.equip.slot, { armor = d.equip.armor or 0 }); new.equip = true
        end
        if d and d.tooltip and survival.set_tooltip then
            survival.set_tooltip(id, type(d.tooltip) == "string" and { d.tooltip } or d.tooltip); new.tooltip = true
        elseif old.tooltip and survival.set_tooltip then survival.set_tooltip(id, nil) end
        if d and d.rarity and survival.set_rarity then survival.set_rarity(id, d.rarity); new.rarity = true
        elseif old.rarity and survival.set_rarity then survival.set_rarity(id, "common") end
    end
    given[id] = new
end

local ready = false
local function give_all()
    for _, id in ipairs(Kind.list({ include_disabled = true })) do
        local ok, err = pcall(give, id)
        if not ok then print("[Items] '" .. id .. "': " .. tostring(err)) end
    end
end
registry.on_mods_loaded(function() ready = true; give_all() end)
registry.on_change(function(kind, id)
    if ready and (kind == "item" or kind == nil) then
        if id then pcall(give, id) else give_all() end
    end
end)
Kind.on_register(function(id) if ready then pcall(give, id) end end, false)

return items
