-- SPDX-License-Identifier: LGPL-2.1-or-later
-- Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
-- accessories.lua - hats, visible backpacks, capes, wings, glasses, tails: models on the player's body that everybody sees.
-- The drawing is the engine's (api/Accessories.h: engine.register_accessory / set_accessory); this library makes it easy:
-- a model from a list of boxes (no model file needed), named anchor points on the body, wearing by slot, rules that put
-- something on automatically ("wear the backpack model while a backpack is in the backpack slot"), and a choice the player keeps.
--
--   local accessories = require("accessories")
--   accessories.register{ name = "mymod:top_hat", slot = "hat", anchor = "hat",
--       boxes = { { from = { -5, 0, -5 }, size = { 10, 1, 10 }, uv = { 0, 0 } },        -- the brim   (pixels, relative to the anchor)
--                 { from = { -3, 1, -3 }, size = { 6, 7, 6 },   uv = { 0, 12 } } },     -- the crown
--       texture = "top_hat.png", texture_size = { 64, 32 } }
--   accessories.wear("mymod:top_hat")           -- on your head (in its slot: `hat`; wearing another hat replaces it)
--   accessories.remove("hat")
--   accessories.bind("back", function() local b = backpack and backpack.worn(); return b and ("backpack:" .. b) end)
--        -- every half second: the accessory that slot should show (nil = none). Another mod can bind the same slot; the higher priority wins.
--   accessories.choose("hat", "mymod:top_hat")  -- the player's own choice (kept with the world); lower priority than binds unless you pass one
--
-- WHERE THINGS GO. Sizes are PIXELS of the player model (16 px = 1 block; the player is 32 px tall, 8 px wide at the shoulder rows),
-- the model faces -Z, so the BACK is +Z. An anchor names a bone and a point on it; the accessory's own coordinates start there:
--   hat (top of the head)   face (middle of the face, front)   head (centre of the head)   back (middle of the back, shoulder height)
--   chest   waist   cape (top of the back, hangs down)   shoulder_left / shoulder_right   hand_left / hand_right   feet (ground, root)
-- Anything can be overridden per accessory with bone = "head", offset = { x, y, z } (pixels), rotation = { x, y, z } (degrees), scale = n.
-- You can also pass `model = engine.load_model("models/x.json", "x.png")` instead of boxes.
--
-- Everything works on a client. A dedicated server has no models: calls there do nothing (`accessories.available()` is false), so
-- the same mod file can load on both. What you wear is sent to the server and on to everyone, so other players see it (their game needs
-- the same accessory registered: a game mod that runs on every client does that).
local A = {}

local defs, binds, chosen, automatic = {}, {}, {}, {}

A.anchors = {
    hat      = { bone = "head",            offset = { 0, 32, 0 } },
    head     = { bone = "head",            offset = { 0, 28, 0 } },
    face     = { bone = "head",            offset = { 0, 28, -4 } },
    back     = { bone = "upper_body",      offset = { 0, 18, 3 } },      -- (the torso is 4 deep and its coat reaches about z = 2.8)
    cape     = { bone = "upper_body",      offset = { 0, 24, 3.1 }, rotation = { -4, 0, 0 } },   -- hangs from the top of the shoulders, a little away from the back
    chest    = { bone = "upper_body",      offset = { 0, 21, -2 } },
    waist    = { bone = "lower_body",      offset = { 0, 12, 0 } },
    shoulder_left  = { bone = "upper_arm_left",  offset = { 4, 24, 0 } },
    shoulder_right = { bone = "upper_arm_right", offset = { -4, 24, 0 } },
    hand_left  = { bone = "lower_arm_left",  offset = { 5.5, 12, 0 } },
    hand_right = { bone = "lower_arm_right", offset = { -5.5, 12, 0 } },
    feet     = { bone = "root",            offset = { 0, 0, 0 } },
}

function A.available() return engine ~= nil and engine.register_accessory ~= nil and engine.load_model ~= nil end

-- the model as text (Bedrock geometry), from boxes
local function geometry(def)
    local cubes = {}
    for _, b in ipairs(def.boxes) do
        cubes[#cubes + 1] = { origin = b.from, size = b.size, uv = b.uv or { 0, 0 }, inflate = b.inflate }
    end
    local ts = def.texture_size or { 64, 64 }
    return {
        format_version = "1.12.0",
        ["minecraft:geometry"] = { {
            description = { identifier = "geometry.accessory", texture_width = ts[1], texture_height = ts[2] },
            bones = { { name = "accessory", pivot = { 0, 0, 0 }, cubes = cubes } },
        } },
    }
end

-- accessories.register{ name, slot, anchor | bone+offset, boxes | model, texture, texture_size, rotation, scale }
function A.register(def)
    assert(type(def) == "table" and type(def.name) == "string", "accessories.register{ name = ..., slot = ..., boxes = ... }")
    local anchor = A.anchors[def.anchor or def.slot or "hat"] or {}
    local d = {
        name = def.name, slot = def.slot or def.anchor or "hat", description = def.description or def.name,
        bone = def.bone or anchor.bone or "upper_body", offset = def.offset or anchor.offset or { 0, 0, 0 },
        rotation = def.rotation or anchor.rotation, scale = def.scale, texture = def.texture, source = def,
        label = def.label or def.description or def.name:gsub("^.-:", ""):gsub("_", " "),
        menu = def.menu,
    }
    d.cosmetic = rawget(_G, "g_CosmeticsPath") ~= nil
    -- registered by a cosmetics.lua (lualib/wardrobe.lua): listed on the Skins screen, files found in that mod's folder
    local home = rawget(_G, "g_CosmeticsPath")
    local texture = def.texture
    if home then
        if d.menu == nil then d.menu = true end
        if texture then texture = home .. "/textures/" .. texture end
        d.texture = nil                  -- (the model carries its picture)
    end
    assert(def.model or (def.boxes and #def.boxes > 0), "accessories.register: give boxes = { { from, size, uv } } or a model")
    defs[d.name] = d
    if not A.available() then return d.name end
    local model = def.model
    if not model then
        model = engine.load_model(geometry(def), texture)
    end
    engine.register_accessory{ name = d.name, model = model, bone = d.bone, offset = d.offset, rotation = d.rotation or { 0, 0, 0 },
                               scale = d.scale or 1, texture = d.texture, swing = def.swing }
    return d.name
end

function A.get(name) return defs[name] end
function A.list(slot)
    local out = {}
    for n, d in pairs(defs) do if not slot or d.slot == slot then out[#out + 1] = n end end
    table.sort(out)
    return out
end

-- wearing -----------------------------------------------------------------------------------------------------------------------
local worn = {}      -- slot -> name, what WE set
function A.wear(name, slot)
    local d = defs[name]
    if not d then return false, "no accessory " .. tostring(name) end
    slot = slot or d.slot
    worn[slot] = name
    if engine and engine.set_accessory then return engine.set_accessory(slot, name) end
    return true
end
function A.remove(slot)
    worn[slot] = nil
    if engine and engine.set_accessory then engine.set_accessory(slot, nil) end
    return true
end
function A.worn(slot)
    if engine and engine.get_accessory then return engine.get_accessory(slot) end
    return worn[slot]
end

-- automatic rules --------------------------------------------------------------------------------------------------------------
-- accessories.bind(slot, fn, { priority = 10, id = "mymod:pack" }): fn() -> the accessory name that slot should show, or nil.
-- Checked every half second on a client. Rebinding the same id replaces it. accessories.unbind(slot, id).
function A.bind(slot, fn, opts)
    opts = opts or {}
    local id = opts.id or tostring(fn)
    local list = binds[slot] or {}
    binds[slot] = list
    for i, b in ipairs(list) do if b.id == id then table.remove(list, i) break end end
    list[#list + 1] = { id = id, fn = fn, priority = opts.priority or 10 }
    table.sort(list, function(a, b) return a.priority > b.priority end)
    return id
end
function A.unbind(slot, id)
    local list = binds[slot] or {}
    for i, b in ipairs(list) do if b.id == id then table.remove(list, i) return true end end
    return false
end

-- the player's own choice, kept with the world (engine.get_storage); `priority` default 0: any bind wins over it
local KEY = "accessories:chosen"
local function load_choice()
    local raw = engine and engine.get_storage and engine.get_storage(KEY)
    chosen = {}
    if raw then for slot, name in tostring(raw):gmatch("([^=;]+)=([^;]+)") do chosen[slot] = name end end
end
function A.choose(slot, name)
    load_choice()
    chosen[slot] = name
    local parts = {}
    for s, n in pairs(chosen) do parts[#parts + 1] = s .. "=" .. n end
    table.sort(parts)
    if engine and engine.set_storage then engine.set_storage(KEY, #parts > 0 and table.concat(parts, ";") or nil) end
    A.update()
    return true
end

-- what was picked on the Skins screen: the same in every world, the weakest say (a rule or choose() wins over it)
function A.pick(slot, name)
    if engine and engine.set_look then engine.set_look(slot, name) end
    A.update()
    return true
end
function A.picked(slot) return engine and engine.get_look and engine.get_look(slot) or nil end
-- the slots the Skins screen offers, and what is in each
function A.menu_slots()
    local by = {}
    for n, d in pairs(defs) do
        if d.menu then by[d.slot] = by[d.slot] or {}; table.insert(by[d.slot], n) end
    end
    for _, list in pairs(by) do table.sort(list) end
    return by
end
-- forget what cosmetics.lua files registered (the title screen changed game); what mods registered themselves stays
function A.clear_cosmetics()
    for n, d in pairs(defs) do if d.cosmetic then defs[n] = nil end end
end

-- (slots a rule or choice filled are `automatic`: only those are emptied again; what you wear() by hand stays until you remove() it)
-- decide, for every slot that anything cares about, what is worn right now
function A.update()
    local seen = {}
    for slot, list in pairs(binds) do seen[slot] = true end
    for slot in pairs(chosen) do seen[slot] = true end
    for slot in pairs(worn) do seen[slot] = true end
    for _, d in pairs(defs) do if d.menu then seen[d.slot] = true end end
    for slot in pairs(seen) do
        local want
        for _, b in ipairs(binds[slot] or {}) do
            local ok, name = pcall(b.fn)
            if ok and name and defs[name] then want = name break end
        end
        if not want and chosen[slot] and defs[chosen[slot]] then want = chosen[slot] end
        local mine = A.picked(slot)
        if not want and mine and defs[mine] and defs[mine].menu then want = mine end
        if want then
            if A.worn(slot) ~= want then A.wear(want, slot) end
            automatic[slot] = true
        elseif automatic[slot] then
            automatic[slot] = nil
            A.remove(slot)           -- what a rule or a choice put there goes when the rule or choice does (the backpack was taken off)
        end
    end
end

local events = rawget(_G, "events")
if events and events.on then
    local clock, loaded = 0, false
    events.on("update", function(e)
        if not A.available() then return end
        clock = clock + e.dt
        if clock < 0.5 then return end
        clock = 0
        if not loaded then loaded = true; load_choice() end
        A.update()
    end)
end

return A
