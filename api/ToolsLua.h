// SPDX-License-Identifier: LGPL-2.1-or-later
// Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
#pragma once
// ToolsLua: the `tools` table mods use (see docs/MODDING.md, "Tools"). Part of the engine: it is
// installed before any mod loads, in the game and on the dedicated server, so every mod can rely
// on it. The dig code calls tools._dig_time / tools._dig itself, the HUD draws the wear bars, and
// entities.get_attack_damage is wrapped so weapons hit for their damage.

#include <sol/sol.hpp>
#include <iostream>
#include <string>

namespace toolslua {

// A dropped item (and a `give`) carries the stack's data in its name: "ruby_pickaxe|wear=12".
// The engine splits it where the item is picked up, drawn, or checked against the block list.
inline std::string itemName(const std::string& full) {
    const size_t bar = full.find('|');
    return bar == std::string::npos ? full : full.substr(0, bar);
}
inline std::string itemMeta(const std::string& full) {
    const size_t bar = full.find('|');
    return bar == std::string::npos ? std::string() : full.substr(bar + 1);
}
inline std::string joinItem(const std::string& name, const std::string& meta) {
    return meta.empty() ? name : name + "|" + meta;
}

// (split in pieces: a compiler limits how long one string literal may be)
inline const char* kToolsLuaPrelude =
R"LUA(-- tools — the engine's tools API (ToolsLua.h). Always there: no require, no mod to enable.
-- ---------------------------------------------------------------------------
-- A tool is whatever a game says it is: a pickaxe, a wand, a drill. The engine ships no tiers, types or tools: a game (or a
-- mod) defines them, and the ones it defines are all there is. A tool has a type (what it is good at), a tier (how hard a
-- block it can harvest, how fast it digs, how long it lasts), an attack damage, and any enchantments it was given.
-- It works through the engine's own digging and attack code and adds nothing else to the engine.
--
--   tools.register_tier("ruby", { level = 3, speed = 9, durability = 2000, damage = 4, repair = "ruby" })
--   tools.register_type("pickaxe", { damage = 2, recipe = function(m, s) return { { m, m, m }, { "", s, "" }, { "", s, "" } } end })
--
--   tools.register{ name = "ruby_pickaxe", type = "pickaxe", tier = "ruby", image = "ruby_pickaxe.png" }
--   tools.register{ name = "drill", type = "pickaxe", level = 2, speed = 20, durability = 500, image = "drill.png",
--                   on_dig = function(info) ... end }            -- anything you like
--   tools.register_set("ruby", { material = "ruby" })             -- one tool for every registered type
--
--   tools.set_requirement("diamond_ore", "pickaxe", 3)           -- needs a pickaxe of level 3 or more to give drops
--   tools.require_levels{ stone = 0, iron_ore = 2, diamond_ore = 3 }
--   tools.set_group_requirement("ore", "pickaxe", 2)             -- every block in a group (see the groups API)
--
-- Looking things up:
--   tools.is_tool(name)   tools.get(name)   tools.type_of(name)   tools.level_of(name)   tools.list([type])   tools.list_types()
--   tools.can_harvest(block, tool_name [, slot])   tools.dig_time(block, tool_name [, slot])   tools.damage_of(tool_name [, slot])
--
-- Wear (a tool wears out by use; `slot` is a hotbar slot number, 1.., the active one if left out):
--   tools.get_wear(slot)   tools.set_wear(slot, uses)   tools.remaining(slot)   tools.max_wear(name)
--   tools.wear(slot, uses) -> true if it broke        tools.repair(slot, uses)  tools.repair_with(slot, item_name)
--
-- Reacting:
--   tools.register_on_use(fn(info))     every time a tool digs or hits: { action = "dig"|"hit", tool, slot, block, target }
--   tools.register_on_wear(fn(slot, name, wear, max))     tools.register_on_break(fn(slot, name))
--
-- Enchantments (anything that changes a tool, defined by mods: see the `enchantments` section below):
--   enchantments.register("sharpness", { max_level = 5, types = { "sword" }, damage = function(level) return level * 1.5 end })
--   enchantments.apply(slot, "sharpness", 3)
--
-- Wear and enchantments are the stack's data (hotbar.get_slot_meta): they move with the tool, are saved with the world and
-- travel with the item when it is dropped.
-- ---------------------------------------------------------------------------

tools = tools or {}
local T = tools

T.config = T.config or {
    durability = true,          -- tools wear out (false: they last for ever)
    hand_time_factor = 1.0,     -- digging by hand: hardness * this
    wrong_tool_factor = 3.3,    -- a block that needs a tool, dug without a good enough one: hardness * this
    show_wear_bar = true,       -- a small bar under a worn tool in the hotbar
}

local tiers, defs, requirements, types = {}, {}, {}, {}
local effect, fire            -- (the enchantments section defines them)
local on_use_fns, on_wear_fns, on_break_fns = {}, {}, {}

local function clamp(v, lo, hi) return math.max(lo, math.min(hi, v)) end

-- ===========================================================================
-- TIERS
-- ===========================================================================

function T.register_tier(name, def)
    assert(type(name) == "string" and type(def) == "table", "tools.register_tier(name, { level, speed, durability, damage, repair })")
    tiers[name] = { name = name, level = def.level or 0, speed = def.speed or 1, durability = def.durability or 0,
                    damage = def.damage or 0, repair = def.repair }
    return tiers[name]
end
function T.get_tier(name) return tiers[name] end
function T.list_tiers()
    local out = {}
    for name in pairs(tiers) do out[#out + 1] = name end
    table.sort(out, function(a, b) return tiers[a].level < tiers[b].level or (tiers[a].level == tiers[b].level and a < b) end)
    return out
end

-- ===========================================================================
-- REGISTERING TOOLS
-- ===========================================================================

-- A base damage for a type when a tool doesn't say (a hand does 1)
local BASE_DAMAGE = {}      -- tool type -> its base attack damage (tools.register_type); 1 when a type has none

function T.register(def)
    assert(type(def) == "table" and type(def.name) == "string" and def.name ~= "", "tools.register needs { name = ..., type = ... }")
    local tier = def.tier and tiers[def.tier]
    if def.tier and not tier then error("tools.register " .. def.name .. ": no tier called " .. tostring(def.tier), 2) end
    local d = {
        name = def.name,
        type = def.type or "tool",
        tier = def.tier,
        level = def.level or (tier and tier.level) or 0,
        speed = def.speed or (tier and tier.speed) or 1,
        durability = def.durability or (tier and tier.durability) or 0,      -- uses; 0 = never wears out
        damage = def.damage or ((BASE_DAMAGE[def.type or ""] or 1) + (tier and tier.damage or 0)),
        repair = def.repair or (tier and tier.repair),
        on_use = def.on_use, on_dig = def.on_dig, on_hit = def.on_hit,
        wear_per_dig = def.wear_per_dig or (types[def.type or ""] or {}).wear_per_dig,
        wear_per_hit = def.wear_per_hit or (types[def.type or ""] or {}).wear_per_hit,
        extra = def,
    }
    defs[d.name] = d
    -- the engine side: an item that digs its type faster (and the picture, if the mod wants the engine to register it)
    if def.image ~= false and engine and engine.register_block and not (engine.get_block_def and engine.get_block_def(d.name)) then
        local ok, err = pcall(engine.register_block, d.name, 1, 1, 1, def.image or (d.name .. ".png"), nil, {
            inventory_image = def.image or (d.name .. ".png"),
            tool_type = d.type, tool_speed = d.speed,
        })
        if not ok then print("[tools] could not register " .. d.name .. ": " .. tostring(err)) end
    end
    if def.recipe and survival and survival.register_craft then
        survival.register_craft({ output = d.name, recipe = def.recipe, count = 1 })
    end
    return d
end

-- ===========================================================================
-- TOOL TYPES AND SETS: a whole Minecraft-style family in one call
-- ===========================================================================

-- A tool type is a kind of tool: its recipe shape, its attack damage and how it wears. The engine ships none:
-- a game says what a "pickaxe" or a "wand" is.
--   tools.register_type("scythe", { damage = 2, wear_per_dig = 1, wear_per_hit = 2,
--                                   recipe = function(m, s) return { { m, m }, { "", s }, { "", s } } end })
function T.register_type(name, def)
    assert(type(name) == "string" and type(def) == "table", "tools.register_type(name, { damage, recipe = function(material, stick), wear_per_dig, wear_per_hit })")
    types[name] = def
    BASE_DAMAGE[name] = def.damage or BASE_DAMAGE[name] or 1
end
function T.list_types()
    local out = {}
    for name in pairs(types) do out[#out + 1] = name end
    table.sort(out)
    return out
end

-- Every tool of a tier, one for each type you registered, named "<tier>_<type>" (picture "<tier>_<type>.png"):
--   tools.register_set("ruby", { material = "ruby" })
--   tools.register_set("ruby", { material = "ruby", types = { "pickaxe", "sword" }, prefix = "gem" })
--   options: material, stick ("stick"), types (default: all), prefix (default: the tier), image ("%s.png": the name goes in),
--            recipes (false: none), and anything else a tool takes (damage = { sword = 9 } sets one type's damage)
function T.register_set(tier, opts)
    opts = opts or {}
    assert(tiers[tier], "tools.register_set: no tier called " .. tostring(tier) .. " (tools.register_tier first)")
    local out = {}
    local list = opts.types or T.list_types()
    for _, kind in ipairs(list) do
        local ty = types[kind]
        if not ty then error("tools.register_set: no tool type called " .. tostring(kind), 2) end
        local name = (opts.prefix or tier) .. "_" .. kind
        local def = {
            name = name, type = kind, tier = tier,
            image = string.format(opts.image or "%s.png", name),
            wear_per_dig = ty.wear_per_dig, wear_per_hit = ty.wear_per_hit,
        }
        if type(opts.damage) == "table" then def.damage = opts.damage[kind] end
        if opts.material and opts.recipes ~= false and ty.recipe then
            def.recipe = ty.recipe(opts.material, opts.stick or "stick")
        end
        T.register(def)
        out[#out + 1] = name
    end
    return out
end

function T.is_tool(name) return defs[name] ~= nil end
function T.get(name)
    local d = defs[name]
    if not d then return nil end
    return { name = d.name, type = d.type, tier = d.tier, level = d.level, speed = d.speed, durability = d.durability,
             damage = d.damage, repair = d.repair }
end
function T.type_of(name) return defs[name] and defs[name].type or nil end
function T.level_of(name) return defs[name] and defs[name].level or nil end
function T.max_wear(name) local d = defs[name]; return d and d.durability or 0 end
function T.list(kind)
    local out = {}
    for name, d in pairs(defs) do if not kind or d.type == kind then out[#out + 1] = name end end
    table.sort(out)
    return out
end

-- ===========================================================================
-- BLOCK REQUIREMENTS
-- ===========================================================================

-- Group requirements: every block in a group needs a tool (see the groups API). A block's own requirement wins.
local group_requirements = {}      -- group -> { type, level }
local function req_of(block)
    local r = requirements[block]
    if r then return r end
    if groups and next(group_requirements) then
        for name, gr in pairs(group_requirements) do
            if groups.has(block, name) then return gr end
        end
    end
    return nil
end

function T.set_group_requirement(group, kind, level)
    assert(type(group) == "string" and type(kind) == "string", "tools.set_group_requirement(group, tool_type, level)")
    group_requirements[group] = { type = kind, level = level or 0 }
    if groups and engine and engine.override_block then
        for _, block in ipairs(groups.list(group)) do pcall(engine.override_block, block, { tool = kind, needs_tool = true }) end
    end
end
function T.get_group_requirement(group)
    local r = group_requirements[group]
    return r and { type = r.type, level = r.level } or nil
end
if groups and groups.register_on_change then       -- a block that joins the group later needs the tool too
    groups.register_on_change(function(block, name, level)
        local gr = group_requirements[name]
        if gr and level and engine and engine.override_block then pcall(engine.override_block, block, { tool = gr.type, needs_tool = true }) end
    end)
end

-- A block that gives drops only to a tool of this type and at least this level (0 = any tool of the type)
function T.set_requirement(block, kind, level)
    requirements[block] = { type = kind, level = level or 0 }
    if engine and engine.override_block then pcall(engine.override_block, block, { tool = kind, needs_tool = true }) end
end
function T.require_levels(map, kind)
)LUA"
R"LUA(    for block, level in pairs(map) do T.set_requirement(block, kind or "pickaxe", level) end
end
function T.get_requirement(block)
    local r = req_of(block)
    return r and { type = r.type, level = r.level } or nil
end

-- Can this tool get the drops from this block?
function T.can_harvest(block, tool_name, slot)
    local r = req_of(block)
    if not r then return true end
    local d = tool_name and defs[tool_name]
    if not d or not ((slot and enchantments and enchantments.has_type and enchantments.has_type(tool_name, slot, r.type)) or d.type == r.type) then return false end
    local bonus = (slot and enchantments and enchantments.harvest_bonus) and enchantments.harvest_bonus(slot) or 0
    return d.level + bonus >= r.level
end

-- ===========================================================================
-- METADATA: wear and modifiers kept with the tool
-- ===========================================================================

local function active_slot() return (hotbar and hotbar.get_active_slot and hotbar.get_active_slot()) or 1 end
local function slot_of(slot) return slot or active_slot() end
local function slot_item(slot)
    if not hotbar or not hotbar.get_slot then return "", 0 end
    local name, count = hotbar.get_slot(slot)
    return name or "", count or 0
end

-- "wear=12,sharpness=3,d.owner=bob" <-> { wear = 12, mods = { sharpness = 3 }, data = { owner = "bob" } }
-- (data: any text a mod wants to keep with the tool; the characters the data text can't hold are written as %XX)
local function esc(v) return (tostring(v):gsub("[^%w_%.%-]", function(c) return string.format("%%%02X", c:byte()) end)) end
local function unesc(v) return (v:gsub("%%(%x%x)", function(h) return string.char(tonumber(h, 16)) end)) end
local function decode(s)
    local m = { wear = 0, mods = {}, data = {} }
    if type(s) ~= "string" then return m end
    for item in s:gmatch("[^,]+") do
        local k, v = item:match("^([^=]+)=(.*)$")
        if k then
            if k:sub(1, 2) == "d." then m.data[k:sub(3)] = unesc(v)
            elseif k == "wear" then m.wear = tonumber(v) or 0
            elseif k:match("^[%w_]+$") and tonumber(v) then m.mods[k] = tonumber(v) end
        end
    end
    return m
end
local function sorted_keys(t)
    local out = {}
    for k in pairs(t) do out[#out + 1] = k end
    table.sort(out)
    return out
end
local function encode(m)
    local parts = {}
    if m.wear and m.wear > 0 then parts[#parts + 1] = "wear=" .. math.floor(m.wear) end
    for _, k in ipairs(sorted_keys(m.mods)) do parts[#parts + 1] = k .. "=" .. m.mods[k] end
    for _, k in ipairs(sorted_keys(m.data or {})) do parts[#parts + 1] = "d." .. k .. "=" .. esc(m.data[k]) end
    return table.concat(parts, ",")
end

local function meta_get(slot)
    if not (hotbar and hotbar.get_slot_meta) then return decode(nil) end      -- (the dedicated server has no hotbar)
    return decode(hotbar.get_slot_meta(slot))
end
local function meta_set_text(slot, text)
    if hotbar and hotbar.set_slot_meta then hotbar.set_slot_meta(slot, text) end
end
local function meta_set(slot, m)
    if hotbar and hotbar.set_slot_meta then hotbar.set_slot_meta(slot, encode(m)) end
end

-- ===========================================================================
-- DATA: anything a mod wants to keep with a tool
-- ===========================================================================
--   tools.set_data(slot, "owner", "bob")     tools.get_data(slot, "owner") -> "bob"     tools.data(slot) -> { owner = "bob" }
--   (a nil value removes it; keys are letters, digits, "_" and "."; values are text or numbers, read back as text)
-- For stacks that aren't in the hotbar, the same on the stack's data text:
--   tools.read_data(meta) -> { key = value }      tools.with_data(meta, key, value_or_nil) -> new meta
--   tools.read_wear(meta) -> uses spent
-- The key "wear" means the stack's real wear in both (read_data(meta).wear, with_data(meta, "wear", uses)).
local function check_key(key)
    assert(type(key) == "string" and key:match("^[%w_%.]+$"), "a data key is letters, digits, \"_\" and \".\"")
end
function T.read_data(meta)
    local m = decode(meta)
    if m.wear > 0 then m.data.wear = tostring(math.floor(m.wear)) end
    return m.data
end
function T.read_wear(meta) return decode(meta).wear or 0 end     -- uses spent, from a stack's data text
function T.with_data(meta, key, value)
    check_key(key)
    local m = decode(meta)
    if key == "wear" then
        m.wear, m.data.wear = math.max(0, math.floor(tonumber(value) or 0)), nil
    else m.data[key] = value ~= nil and tostring(value) or nil end
    return encode(m)
end
function T.data(slot)
    slot = slot_of(slot)
    if not (hotbar and hotbar.get_slot_meta) then return {} end
    return decode(hotbar.get_slot_meta(slot)).data
end
function T.get_data(slot, key) return T.data(slot)[key] end
function T.set_data(slot, key, value)
    slot = slot_of(slot)
    if slot_item(slot) == "" then return false end
    meta_set_text(slot, T.with_data(hotbar.get_slot_meta(slot), key, value))
    return true
end

-- ===========================================================================
-- ENCHANTMENTS: anything that changes a tool, defined by mods
-- ===========================================================================
-- The engine has no enchantments of its own. A mod registers one with a few numbers and/or functions and every tool it
-- applies to gets it: it is kept in the stack's data, saved with the world and carried when the item moves or is dropped.
--
--   enchantments.register("sharpness", {
--       title = "Sharpness", description = "More damage.", max_level = 5,
--       types = { "sword", "axe" },                      -- which tools take it (or applies_to = function(tool) ... end)
--       exclusive = "damage",                            -- only one enchantment of this exclusive group on a tool
--       weight = 10, cost = function(level) return 1 + level * 10 end,        -- for enchanting tables (enchantments.roll)
--       hidden = true,                                   -- does its work but is never listed in tooltips or describe() (for mods that keep stats in a tool)
--       -- numbers (level, ctx):
--       damage = function(level) return level * 1.5 end,       -- added to the attack
--       speed = function(level) return 1 + level * 0.3 end,    -- digging speed multiplier
--       durability = function(level) return 1 + level end,     -- uses before it breaks, multiplier
--       harvest_level = function(level) return 1 end,          -- counts as a tool this many levels better
--       adds_types = { "shovel" },                             -- the tool also counts as these types (or function(level) -> list)
--       sets_type = "shovel",                                  -- the tool counts as this type INSTEAD of its own (or function(level))
--       -- events (ctx has what happened; see below):
--       on_hit = function(ctx) ... end,   on_dig = function(ctx) ... end,   on_wear = function(ctx) ... end,
--       on_break = function(ctx) ... end, on_apply = function(ctx) ... end, on_remove = function(ctx) ... end,
--   })
--
-- ctx for every event: level (of this enchantment), tool (item name), slot, enchants ({ name = level }), and
--   get_data(key) / set_data(key, value): text this enchantment keeps with the tool (a counter, who put it on...).
--   on_hit:   target (entity id), player, damage (the number the hit does: change it)
--   on_dig:   block, pos = { x, y, z }, default_drops ({ { name, count } }), set_drops(list) to say what drops instead
--             (silk touch: ctx.set_drops({ { ctx.block, 1 } }); fortune: more of the default), cancel_drops() for nothing
--   on_wear:  amount (the uses about to be spent: change it, 0 saves the tool)
--   on_break: nothing more (the tool is about to go)
--
-- Using them:
--   enchantments.get(name)  list([tool])  exists(name)  title(name [, level])  roman(n)
--   enchantments.can_apply(slot_or_tool, name [, level]) -> true | false, why
--   enchantments.apply(slot, name [, level])  -> true | false, why        remove(slot, name)    clear(slot)
--   enchantments.of(slot) -> { name = level }    level(slot, name) -> 0 if none    has(slot, name)    describe(slot) -> { "Sharpness III", ... }
--   enchantments.roll(tool, power [, random]) -> { { name, level }, ... }   what an enchanting table could offer
--   enchantments.register_on_apply(fn(slot, name, level, tool))
--   enchantments.types_of(tool_name, slot) -> { "pickaxe", "shovel" }    enchantments.has_type(tool_name, slot, "shovel") -> true | false
--   enchantments.get_data(slot, name, key)    enchantments.set_data(slot, name, key, value)     (an enchantment's own data)
-- For items that aren't in the hotbar (chests, anvils...) the same work on the stack's data text:
--   enchantments.read(meta) -> { name = level }       enchantments.with(meta, name, level_or_nil) -> new meta
--   enchantments.can_apply_meta(meta, tool, name, level) -> true | false, why

local E = {}
enchantments = E
local ench_defs = {}
local on_apply_fns = {}

local function sorted_names(t)
    local out = {}
    for k in pairs(t) do out[#out + 1] = k end
    table.sort(out)
    return out
end

function E.roman(n)
    n = math.floor(tonumber(n) or 0)
    if n <= 0 or n >= 4000 then return tostring(n) end
    local out, vals = "", { { 1000, "M" }, { 900, "CM" }, { 500, "D" }, { 400, "CD" }, { 100, "C" }, { 90, "XC" }, { 50, "L" }, { 40, "XL" },
                            { 10, "X" }, { 9, "IX" }, { 5, "V" }, { 4, "IV" }, { 1, "I" } }
    for _, v in ipairs(vals) do while n >= v[1] do out = out .. v[2]; n = n - v[1] end end
    return out
end

function E.register(name, def)
    assert(type(name) == "string" and name:match("^[%w_]+$") and name ~= "wear",
           "enchantments.register(name, { ... }): the name is letters, digits and _, and not \"wear\"")
    assert(type(def) == "table", "enchantments.register(name, { ... })")
    def.name = name
    def.title = def.title or name
    def.max_level = math.max(1, math.floor(def.max_level or 1))
    ench_defs[name] = def
    return def
end
function E.exists(name) return ench_defs[name] ~= nil end
function E.get(name)
    local d = ench_defs[name]
    if not d then return nil end
    return { name = d.name, title = d.title, description = d.description or "", max_level = d.max_level,
             types = d.types, exclusive = d.exclusive, weight = d.weight or 1, hidden = d.hidden == true }
end
function E.title(name, level)
    local d = ench_defs[name]
    local t = d and d.title or name
    if level and (d == nil or d.max_level > 1 or level > 1) then t = t .. " " .. E.roman(level) end
    return t
end

local function tool_takes(d, tool)
    if not tool then return false end
    if d.applies_to and not d.applies_to(tool) then return false end
    if d.types then
        local ok = false
        for _, ty in ipairs(d.types) do if ty == tool.type then ok = true end end
        if not ok then return false end
    end
    return true
end

function E.list(tool_name)
    local out = {}
    local tool = tool_name and T.get(tool_name)
    for name, d in pairs(ench_defs) do
        if not tool_name or tool_takes(d, tool) then out[#out + 1] = name end
    end
    table.sort(out)
    return out
end

local function exclusive_groups(d)
    if not d.exclusive then return {} end
    return type(d.exclusive) == "table" and d.exclusive or { d.exclusive }
end
local function conflicts(a, b)           -- two enchantments that can't share a tool
    if a == b then return false end
    local da, db = ench_defs[a], ench_defs[b]
    if not da or not db then return false end
    for _, ga in ipairs(exclusive_groups(da)) do
        for _, gb in ipairs(exclusive_groups(db)) do if ga == gb then return true end end
    end
    return false
end

-- the stack's data text <-> { name = level }
function E.read(meta) return decode(meta).mods end
local function write_meta(meta, mods)
    local m = decode(meta)
    m.mods = mods
    return encode(m)
end

function E.can_apply_meta(meta, tool_name, name, level)
    local d = ench_defs[name]
    if not d then return false, "there is no enchantment called " .. tostring(name) end
    local tool = T.get(tool_name)
    if not tool then return false, "that is not a tool" end
    if not tool_takes(d, tool) then return false, d.title .. " doesn't go on that" end
    level = level or 1
    if level < 1 or level > d.max_level then return false, d.title .. " goes up to " .. E.roman(d.max_level) end
    for other in pairs(E.read(meta)) do
)LUA"
R"LUA(        if conflicts(name, other) then return false, d.title .. " doesn't go with " .. E.title(other) end
    end
    return true
end

function E.with(meta, name, level)
    local mods = E.read(meta)
    mods[name] = (level and level > 0) and math.floor(level) or nil
    return write_meta(meta, mods)
end

function E.can_apply(target, name, level)
    if type(target) == "string" then return E.can_apply_meta("", target, name, level) end
    local slot = slot_of(target)
    return E.can_apply_meta(hotbar.get_slot_meta(slot), (slot_item(slot)), name, level)
end

local function ctx_for(slot, tool, mods, extra)
    local c = { slot = slot, tool = tool, enchants = mods or {} }
    for k, v in pairs(extra or {}) do c[k] = v end
    return c
end

function E.apply(slot, name, level)
    slot = slot_of(slot)
    level = level or 1
    local tool = slot_item(slot)
    local meta = hotbar.get_slot_meta(slot)
    -- raising or replacing one it already has is fine; the others must not clash
    local cleaned = E.with(meta, name, nil)
    local ok, why = E.can_apply_meta(cleaned, tool, name, level)
    if not ok then return false, why end
    meta_set_text(slot, E.with(meta, name, level))
    local d = ench_defs[name]
    if d.on_apply then pcall(d.on_apply, ctx_for(slot, tool, E.read(hotbar.get_slot_meta(slot)), { level = level })) end
    for _, fn in ipairs(on_apply_fns) do pcall(fn, slot, name, level, tool) end
    return true
end

function E.remove(slot, name)
    slot = slot_of(slot)
    local mods = E.read(hotbar.get_slot_meta(slot))
    local level = mods[name]
    if not level then return false end
    meta_set_text(slot, E.with(hotbar.get_slot_meta(slot), name, nil))
    local d = ench_defs[name]
    if d and d.on_remove then pcall(d.on_remove, ctx_for(slot, (slot_item(slot)), E.read(hotbar.get_slot_meta(slot)), { level = level })) end
    return true
end
function E.clear(slot)
    for name in pairs(E.of(slot)) do E.remove(slot, name) end
end

function E.of(slot)
    slot = slot_of(slot)
    if not (hotbar and hotbar.get_slot_meta) then return {} end
    return E.read(hotbar.get_slot_meta(slot))
end
function E.level(slot, name) return E.of(slot)[name] or 0 end
function E.has(slot, name) return E.level(slot, name) > 0 end

function E.harvest_bonus(slot)
    local _, _, _, h = effect(E.of(slot), { slot = slot })
    return h
end

-- The types a tool counts as: its own, changed by enchantments with sets_type / adds_types (in name order)
function E.types_of(tool_name, slot)
    local d = defs[tool_name]
    if not d then return {} end
    local out = { d.type }
    if slot then
        local mods = E.of(slot)
        for _, name in ipairs(sorted_names(mods)) do
            local ed = ench_defs[name]
            if ed then
                local lv = mods[name]
                local set = ed.sets_type
                if type(set) == "function" then set = set(lv) end
                if type(set) == "string" then out = { set } end
                local add = ed.adds_types
                if type(add) == "function" then add = add(lv) end
                if type(add) == "table" then for _, t in ipairs(add) do out[#out + 1] = t end end
            end
        end
    end
    return out
end
function E.has_type(tool_name, slot, kind)
    for _, t in ipairs(E.types_of(tool_name, slot)) do if t == kind then return true end end
    return false
end
function T.types_of(tool_name, slot) return E.types_of(tool_name, slot) end
function T.has_type(tool_name, slot, kind) return E.has_type(tool_name, slot, kind) end

function E.get_data(slot, name, key) return T.get_data(slot, name .. "." .. key) end
function E.set_data(slot, name, key, value) return T.set_data(slot, name .. "." .. key, value) end

function E.describe(slot)
    local out = {}
    local mods = E.of(slot)
    for _, name in ipairs(sorted_names(mods)) do
        local d = ench_defs[name]
        if not (d and d.hidden) then out[#out + 1] = E.title(name, mods[name]) end     -- (hidden = true: works, never listed)
    end
    return out
end

function E.register_on_apply(fn) on_apply_fns[#on_apply_fns + 1] = fn end

-- What an enchanting table could offer for a tool at a given power: enchantments that fit, picked by weight, each at the
-- highest level whose cost the power covers. `random` is a function(n) -> 1..n (math.random by default).
function E.roll(tool_name, power, random)
    random = random or math.random
    local picked, chosen = {}, {}
    local pool = {}
    for _, name in ipairs(E.list(tool_name)) do
        local d = ench_defs[name]
        local best = 0
        for lv = 1, d.max_level do
            local cost = d.cost and d.cost(lv) or lv * 10
            if cost <= power then best = lv end
        end
        if best > 0 then pool[#pool + 1] = { name = name, level = best, weight = math.max(1, math.floor(d.weight or 1)) } end
    end
    while #pool > 0 do
        local total = 0
        for _, e in ipairs(pool) do total = total + e.weight end
        local r, acc, idx = random(total), 0, 1
        for i, e in ipairs(pool) do acc = acc + e.weight; if r <= acc then idx = i; break end end
        local e = table.remove(pool, idx)
        local clash = false
        for _, c in ipairs(chosen) do if conflicts(e.name, c) then clash = true end end
        if not clash then
            picked[#picked + 1] = { name = e.name, level = e.level }
            chosen[#chosen + 1] = e.name
        end
        if #picked >= 3 then break end
        power = power / 2                   -- each further one is less likely to fit
        for i = #pool, 1, -1 do
            local d = ench_defs[pool[i].name]
            local cost = d.cost and d.cost(1) or 10
            if cost > power then table.remove(pool, i) end
        end
    end
    return picked
end

-- what a tool's enchantments add up to: { speed = multiplier, damage = added, durability = multiplier, harvest = levels }
effect = function(mods, ctx)
    local speed, damage, dur, harvest = 1, 0, 1, 0
    for name, level in pairs(mods) do
        local d = ench_defs[name]
        if d then
            if d.speed then speed = speed * d.speed(level, ctx) end
            if d.damage then damage = damage + d.damage(level, ctx) end
            if d.durability then dur = dur * d.durability(level, ctx) end
            if d.harvest_level then harvest = harvest + d.harvest_level(level, ctx) end
        end
    end
    return speed, damage, dur, harvest
end

-- Runs one event on every enchantment the tool has (in name order, so it is the same every time)
fire = function(event, slot, tool, ctx)
    local mods = E.of(slot)
    ctx.slot, ctx.tool, ctx.enchants = slot, tool, mods
    for _, name in ipairs(sorted_names(mods)) do
        local d = ench_defs[name]
        if d and d[event] then
            ctx.level = mods[name]
            ctx.get_data = function(key) return E.get_data(slot, name, key) end
            ctx.set_data = function(key, value) return E.set_data(slot, name, key, value) end
            local ok, err = pcall(d[event], ctx)
            if not ok then print("[tools] enchantment " .. name .. " " .. event .. ": " .. tostring(err)) end
        end
    end
    ctx.level = nil
end

-- the old names (before enchantments), kept so nothing breaks
T.register_modifier = E.register
T.get_modifier = E.get
T.get_modifiers = E.of
T.add_modifier = E.apply
T.remove_modifier = E.remove

-- ===========================================================================
-- WEAR
-- ===========================================================================

local function real_max(name, m)
    local d = defs[name]
    if not d or d.durability <= 0 then return 0 end
    local _, _, dur = effect(m.mods, { tool = name })
    return math.max(1, math.floor(d.durability * dur + 0.5))
end

function T.get_wear(slot) return meta_get(slot_of(slot)).wear end
function T.set_wear(slot, uses)
    slot = slot_of(slot)
    local m = meta_get(slot)
    m.wear = math.max(0, math.floor(uses))
    meta_set(slot, m)
end
function T.remaining(slot)
    slot = slot_of(slot)
    local name = slot_item(slot)
    local m = meta_get(slot)
    local max = real_max(name, m)
    if max == 0 then return nil end                  -- never wears out
    return math.max(0, max - m.wear)
end

-- Uses up a tool (enchantments' on_wear can change the amount). Returns true if it broke (and is gone from the slot).
function T.wear(slot, uses)
    slot = slot_of(slot)
    if not T.config.durability then return false end
    local name = slot_item(slot)
    local d = defs[name]
    if not d or d.durability <= 0 then return false end
    local ctx = { amount = uses or 1 }
    fire("on_wear", slot, name, ctx)
    if ctx.amount <= 0 then return false end
    local m = meta_get(slot)
    m.wear = m.wear + ctx.amount
    local max = real_max(name, m)
    if m.wear >= max then
        fire("on_break", slot, name, {})
        if hotbar and hotbar.set_slot then hotbar.set_slot(slot, "", 0) end
        for _, fn in ipairs(on_break_fns) do pcall(fn, slot, name) end
        return true
    end
    meta_set(slot, m)
    for _, fn in ipairs(on_wear_fns) do pcall(fn, slot, name, m.wear, max) end
    return false
end
function T.repair(slot, uses)
    slot = slot_of(slot)
    local m = meta_get(slot)
    m.wear = math.max(0, m.wear - (uses or 0))
    meta_set(slot, m)
end
-- Mends a tool with the material its tier is made of (a tenth of its life for each item; true if it did)
function T.repair_with(slot, item_name)
    slot = slot_of(slot)
    local name = slot_item(slot)
    local d = defs[name]
    if not d or not d.repair or d.repair ~= item_name then return false end
    local m = meta_get(slot)
    if m.wear <= 0 then return false end
    T.repair(slot, math.max(1, math.floor(real_max(name, m) * 0.25)))
    return true
end

function T.register_on_use(fn) on_use_fns[#on_use_fns + 1] = fn end
function T.register_on_wear(fn) on_wear_fns[#on_wear_fns + 1] = fn end
function T.register_on_break(fn) on_break_fns[#on_break_fns + 1] = fn end

-- ===========================================================================
-- SPEED AND DAMAGE
-- ===========================================================================

local function block_info(block)
    local def = engine and engine.get_block_def and engine.get_block_def(block) or nil
    return def
end

-- seconds to dig `block` with `tool_name` (nil: the engine's own rule; slot: counts the tool's modifiers)
function T.dig_time(block, tool_name, slot)
    local def = block_info(block)
    if not def then return nil end
    local hardness = def.hardness
    if hardness == nil or hardness < 0 then return nil end
    if hardness == 0 then return 0 end
    local d = tool_name and defs[tool_name]
    local req = req_of(block)
    local wants = req and req.type or def.tool
    if d and wants and (d.type == wants or (slot and E.has_type(tool_name, slot, wants))) and T.can_harvest(block, tool_name, slot) then
        local speed = d.speed
        if slot then speed = speed * (select(1, effect(E.of(slot), { block = block, tool = tool_name, slot = slot }))) end
        return hardness / math.max(0.1, speed)
    end
    if d and not wants and d.type ~= "sword" then          -- a tool on a block that doesn't care: a little help
        local speed = d.speed
        if slot then speed = speed * (select(1, effect(E.of(slot), { block = block, tool = tool_name, slot = slot }))) end
        return hardness / math.max(1, speed * 0.25)
    end
    if (def.needs_tool or req) then return hardness * T.config.wrong_tool_factor end
    return hardness * T.config.hand_time_factor
end

function T.damage_of(tool_name, slot)
    local d = defs[tool_name]
    if not d then return nil end
    local damage = d.damage
    if slot then damage = damage + (select(2, effect(E.of(slot), { tool = tool_name, slot = slot }))) end
    return damage
end

-- ===========================================================================
-- THE ENGINE'S HOOKS
-- ===========================================================================

)LUA"
R"LUA(-- The engine calls these two itself while digging (so no other mod's hook can get in the way of them):
--   tools._dig_time(block, item)  -> seconds or nil (nil: the engine's own rule / a get_dig_time hook decides)
--   tools._dig(x, y, z, block, item) -> harvest, handled, tool_ok   (tool_ok: a requirement of the tools API was met, so the
--       engine's own "needs the right tool type" rule must not refuse it: an enchantment may have changed the tool's type)
--       harvest = false: the tool is too weak, the block gives no drops.
--       handled = true: a tool's own on_dig dealt with the drops. Also does the wear and the on_use events.
function T._dig_time(block, item)
    local d = item and defs[item]
    local req = req_of(block)
    if d or req then
        return T.dig_time(block, item, d and active_slot() or nil)
    end
end

function T._dig(x, y, z, block, item)
    local d = item and defs[item]
    local slot = active_slot()
    local held = d and slot_item(slot) == item           -- (the tool in the hand is the one that wears and is enchanted)
    local harvest, handled = true, false
    if req_of(block) and not T.can_harvest(block, item, held and slot or nil) then harvest = false end
    if d then
        local info = { action = "dig", tool = item, slot = slot, block = block, pos = { x = x, y = y, z = z } }
        if harvest and d.on_dig then
            local ok, r = pcall(d.on_dig, info)
            if ok and r == true then handled = true end
        end
        if harvest and held then            -- enchantments may change what drops
            local bd = block_info(block)
            local drops
            local ctx = {
                block = block, pos = { x = x, y = y, z = z },
                default_drops = { { (bd and bd.drops and bd.drops ~= "" and bd.drops) or block, 1 } },
                set_drops = function(list) drops = list end,
                cancel_drops = function() drops = {} end,
            }
            fire("on_dig", slot, item, ctx)
            if drops then
                handled = true
                for _, dr in ipairs(drops) do
                    local n = dr[2] or dr.count or 1
                    if engine and engine.drop_item and n > 0 then engine.drop_item(dr[1] or dr.name, n, x + 0.5, y + 0.5, z + 0.5) end
                end
            end
        end
        if d.on_use then pcall(d.on_use, info) end
        for _, fn in ipairs(on_use_fns) do pcall(fn, info) end
        local def = block_info(block)
        if (not def or (def.hardness or 1) ~= 0) and held then
            T.wear(slot, d.wear_per_dig and (type(d.wear_per_dig) == "function" and d.wear_per_dig(block) or d.wear_per_dig) or 1)
        end
    end
    return harvest, handled, harvest and req_of(block) ~= nil
end

-- hitting things: the tool's damage, enchantments' on_hit (which can change it), and wear.
-- The engine passes the target's id as a third argument (entities.get_attack_damage(item, player, target)).
if entities then
    local previous_damage = entities.get_attack_damage
    entities.get_attack_damage = function(item, player, target, ...)
        local d = item and defs[item]
        if d then
            local slot = active_slot()
            local held = slot_item(slot) == item
            local ctx = { target = target, player = player, damage = T.damage_of(item, held and slot or nil) or d.damage }
            if held then fire("on_hit", slot, item, ctx) end
            local info = { action = "hit", tool = item, slot = slot, target = target, damage = ctx.damage }
            if d.on_hit then pcall(d.on_hit, info) end
            if d.on_use then pcall(d.on_use, info) end
            for _, fn in ipairs(on_use_fns) do pcall(fn, info) end
            if held then
                T.wear(slot, d.wear_per_hit and (type(d.wear_per_hit) == "function" and d.wear_per_hit() or d.wear_per_hit) or 1)
            end
            return ctx.damage
        end
        if previous_damage then return previous_damage(item, player, target, ...) end
        return 1
    end
end

-- ===========================================================================
-- THE WEAR BAR
-- ===========================================================================

-- the engine calls this after render_hud, every frame in game
function T._hud(W, H)
    if not T.config.show_wear_bar or not T.config.durability or not hotbar or not hotbar.get_rect then return end
    local bx, by, bw, bh = hotbar.get_rect(W, H)
    if not bx then return end
    local n = hotbar.get_slot_count and hotbar.get_slot_count() or 9
    if n <= 0 then return end
    local cell = bw / n
    for slot = 1, n do
        local name = slot_item(slot)
        local d = defs[name]
        if d and d.durability > 0 then
            local m = meta_get(slot)
            if m.wear > 0 then
                local max = real_max(name, m)
                local f = clamp(1 - m.wear / max, 0, 1)
                local w = cell * 0.62
                local x = bx + (slot - 1) * cell + (cell - w) / 2
                local y = by + bh - 3
                ui.draw_rect(x, y, w, 2, 0, 0, 0, 0.85)
                ui.draw_rect(x, y, w * f, 2, 1 - f, 0.2 + 0.7 * f, 0.15, 1)
            end
        end
    end
end


function __tools_hud(W, H) T._hud(W, H) end      -- (the engine draws the wear bars through this)

)LUA";

// Call once per Lua state, after `entities` is bound and before any mod runs
inline void install(sol::state& lua) {
    auto r = lua.safe_script(kToolsLuaPrelude, sol::script_pass_on_error, "=tools");
    if (!r.valid()) { sol::error e = r; std::cerr << "[Tools] " << e.what() << std::endl; }
}

}  // namespace toolslua
