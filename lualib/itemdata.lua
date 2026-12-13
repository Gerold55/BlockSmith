-- SPDX-License-Identifier: LGPL-2.1-or-later
-- Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
-- itemdata.lua - a name, a description, and your own numbers on one item (not on all items of that kind).
--
-- Every stack of items can carry a little text: its "data". The tools API already keeps wear, enchantments and your own
-- keys in it (tools.get_data / set_data, enchantments.apply). This library gives that text names:
--
--   local meta = itemdata.new()                                   -- an empty data text
--   meta = itemdata.with_name(meta, "Excalibur")                  -- shown instead of the item's own name
--   meta = itemdata.with_lore(meta, { "Pulled from a stone.", "Once." })     -- extra grey lines under the name
--   meta = itemdata.with(meta, "owner", "Alex")                    -- your own key (letters, digits, _ and .)
--   itemdata.get(meta) -> { wear = 0, enchantments = { sharpness = 3 }, name = "Excalibur", lore = {...}, data = { owner = "Alex" } }
--
-- Or on a stack in the hotbar (nil = the selected slot):
--
--   itemdata.set_name(slot, "Excalibur")     itemdata.name(slot)
--   itemdata.set_lore(slot, { "line 1", "line 2" })     itemdata.lore(slot)
--   itemdata.set(slot, "owner", "Alex")      itemdata.value(slot, "owner")
--
-- Stacking: two stacks of the same item join only when their data is the same, so a renamed sword never merges
-- with a plain one and 64 sealed bottles of the same potion still stack:
--
--   itemdata.same(meta_a, meta_b) -> true / false           itemdata.stackable(name_a, meta_a, name_b, meta_b)
--   itemdata.set_unstackable("mymod:sword")                  these items never stack with anything but have 1 per slot
--
-- Everything is saved with the world, travels when the item is dropped or put in a chest, and works without the survival
-- mod. If the survival mod IS there, name and lore show in its tooltip (itemdata.install_tooltip does that for you).

local itemdata = {}
itemdata.version = 1

local function T()
    assert(tools and tools.read_data and tools.with_data, "itemdata needs the tools API (the base mod loads it first)")
    return tools
end

function itemdata.new() return "" end

-- ---- data text -------------------------------------------------------------------------------------------------
function itemdata.with(meta, key, value) return T().with_data(meta or "", key, value) end
function itemdata.read(meta) return T().read_data(meta or "") end

function itemdata.with_name(meta, name)
    if name ~= nil then
        if type(name) ~= "string" then error("itemdata.with_name: the name is text", 2) end
        name = name:sub(1, 80)
        if name == "" then name = nil end
    end
    return itemdata.with(meta, "name", name)
end

-- lore: up to 16 lines of up to 120 characters; lines are kept apart by a line feed character (never typed by a player)
function itemdata.with_lore(meta, lines)
    if lines == nil or (type(lines) == "table" and #lines == 0) then return itemdata.with(meta, "lore", nil) end
    if type(lines) == "string" then lines = { lines } end
    if type(lines) ~= "table" then error("itemdata.with_lore: a list of lines", 2) end
    local out = {}
    for i = 1, math.min(#lines, 16) do out[#out + 1] = tostring(lines[i]):sub(1, 120):gsub("[\r\n]", " ") end
    return itemdata.with(meta, "lore", table.concat(out, "\n"))
end

function itemdata.get(meta)
    local d = itemdata.read(meta)
    local own = {}
    for k, v in pairs(d) do if k ~= "name" and k ~= "lore" then own[k] = v end end
    local lore = {}
    if d.lore then for line in (d.lore .. "\n"):gmatch("(.-)\n") do lore[#lore + 1] = line end end
    local wear = tools.read_wear and tools.read_wear(meta or "") or 0
    local ench = enchantments and enchantments.read and enchantments.read(meta) or {}
    return { wear = wear, enchantments = ench, name = d.name, lore = lore, data = own }
end

-- ---- the stack in a slot --------------------------------------------------------------------------------------
local function meta_of(slot)
    if not (hotbar and hotbar.get_slot_meta) then return "" end
    if slot == nil then slot = hotbar.get_active_slot() end
    return hotbar.get_slot_meta(slot) or ""
end
function itemdata.name(slot) return itemdata.get(meta_of(slot)).name end
function itemdata.lore(slot) return itemdata.get(meta_of(slot)).lore end
function itemdata.value(slot, key) return T().get_data(slot, key) end
function itemdata.set(slot, key, value) return T().set_data(slot, key, value) end
function itemdata.set_name(slot, name) return T().set_data(slot, "name", itemdata.read(itemdata.with_name("", name)).name) end
function itemdata.set_lore(slot, lines) return T().set_data(slot, "lore", itemdata.read(itemdata.with_lore("", lines)).lore) end

-- ---- stacking ---------------------------------------------------------------------------------------------------
local unstackable = {}
function itemdata.set_unstackable(item, yes) unstackable[item] = (yes ~= false) or nil end

function itemdata.same(a, b)
    a, b = a or "", b or ""
    if a == b then return true end
    -- the same content written in another order is still the same
    local ra, rb = itemdata.get(a), itemdata.get(b)
    if ra.name ~= rb.name or ra.wear ~= rb.wear then return false end
    if table.concat(ra.lore, "\n") ~= table.concat(rb.lore, "\n") then return false end
    for _, pair in ipairs({ { ra.data, rb.data }, { ra.enchantments, rb.enchantments } }) do
        for k, v in pairs(pair[1]) do if pair[2][k] ~= v then return false end end
        for k in pairs(pair[2]) do if pair[1][k] == nil then return false end end
    end
    return true
end

function itemdata.stackable(name_a, meta_a, name_b, meta_b)
    if name_a ~= name_b or unstackable[name_a] then return false end
    return itemdata.same(meta_a, meta_b)
end

-- ---- tooltip (only if a survival mod with tooltips is installed) -------------------------------------------
local installed = false
function itemdata.install_tooltip()
    if installed or not (survival and survival.register_tooltip) then return installed end
    installed = true
    survival.register_tooltip(function(stack)
        local slot = stack.slot
        if slot == nil or type(slot) ~= "string" then return end
        local lines = itemdata.lore(slot:match("^h(%d+)$") and tonumber(slot:match("^h(%d+)$")) - 1 or nil)
        if #lines == 0 then return end
        local out = {}
        for i, line in ipairs(lines) do out[i] = { text = line, color = { 0.65, 0.65, 0.7 }, gap = (i == 1) } end
        return out
    end)
    return true
end

return itemdata
