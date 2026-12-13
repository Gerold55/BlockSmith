// SPDX-License-Identifier: LGPL-2.1-or-later
// Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
#pragma once
// GroupsLua: the `groups` and `hardness` tables mods use (see docs/MODDING.md, "Block groups and hardness").
// Part of the engine: installed before any mod loads, in the game and on the dedicated server. It also
// wraps engine.register_block / engine.override_block so a block can be registered with { groups = { ... } }.

#include <sol/sol.hpp>
#include <iostream>

namespace groupslua {

// (split in pieces: a compiler limits how long one string literal may be)
inline const char* kGroupsLuaPrelude =
R"LUA(-- groups and hardness — the engine's block groups and hardness API (GroupsLua.h). Always there.
-- ---------------------------------------------------------------------------
-- A group is a name a block can carry, with a level: "wood", "ore", "cracky". Mods use groups to say what a block IS,
-- instead of listing blocks by name: all wood burns, all ore needs a good pickaxe, everything "soft" digs fast.
--
--   engine.register_block("ruby_ore", 1, 1, 1, "ruby_ore.png", nil, { groups = { ore = 1, stone = 1 }, tool = "pickaxe", harvest_level = 2 })
--       -- at registration (harvest_level: the lowest tool level that gets the drops; see the tools API)
--   groups.set("oak_planks", { wood = 1, flammable = 3 })      replace all of a block's groups
--   groups.add("stone", { cracky = 2 })                         add (or change) some
--   groups.remove("stone", "cracky")                            take one (or a list of them) away
--   groups.get("stone") -> { stone = 1, cracky = 2 }            a copy
--   groups.level("stone", "cracky") -> 2   (0 = not in it)      groups.has("stone", "cracky" [, min_level]) -> true / false
--   groups.list("ore" [, min_level]) -> { "coal_ore", ... }     every block in a group, sorted
--   groups.names() -> { "ore", "wood", ... }                    every group that is in use or registered
--   groups.register("ore", { title = "Ore", description = "..." })   optional: a name and text for the group
--   groups.title("ore")                                         its title (the name itself when none)
--   groups.matches(item, "group:wood")  / groups.matches(item, "planks")      a recipe ingredient: "group:name[,name2]" or a name
--   groups.expand("group:wood") -> { "oak_planks", ... }        what an ingredient can be
--   groups.register_on_change(fn(block, name, level_or_nil))    a block gained, changed or lost a group
--
-- Hardness is how long a block takes to dig by hand, in seconds (the engine's own number; tools speed it up).
--
--   hardness.get("stone") -> 1.5          hardness.set("stone", 3)          hardness.set("bedrock", -1)  (-1: can't be dug)
--   hardness.is_unbreakable("bedrock")    hardness.reset("stone")           back to what it was registered with
--   hardness.scale("stone", 2)            twice as long (a block, a list of blocks, or "group:ore")
--   hardness.set_group("ore", 4 [, min_level])    every block in the group, now and any registered later
--   hardness.get_group("ore")             the value set for the group, or nil
--   hardness.time("stone", "iron_pickaxe") -> seconds with that tool (the tools API's number; "" = by hand)
-- ---------------------------------------------------------------------------

groups = groups or {}
hardness = hardness or {}
local G, H = groups, hardness

local block_groups = {}      -- block -> { name = level }
local members = {}           -- group -> { block = level }
local meta = {}              -- group -> { title, description }
local listeners = {}

local function sorted_keys(t)
    local out = {}
    for k in pairs(t) do out[#out + 1] = k end
    table.sort(out)
    return out
end

local function fire(block, name, level)
    for _, fn in ipairs(listeners) do pcall(fn, block, name, level) end
end

-- ===========================================================================
-- hardness: what was registered, what mods changed, what a group asks for
-- ===========================================================================
local original = {}          -- block -> hardness before the first change
local group_hardness = {}    -- group -> { value, min }

local function raw_hardness(block)
    local d = engine and engine.get_block_def and engine.get_block_def(block)
    return d and d.hardness or nil
end

local function write_hardness(block, value)
    if original[block] == nil then original[block] = raw_hardness(block) end
    if engine and engine.override_block then pcall(engine.override_block, block, { hardness = value }) end
end

-- ===========================================================================
-- groups
-- ===========================================================================
local function apply_group_hardness(block)
    for name, h in pairs(group_hardness) do
        local lv = (block_groups[block] or {})[name]
        if lv and lv >= (h.min or 1) then write_hardness(block, h.value) end
    end
end

local function set_level(block, name, level)
    if type(name) ~= "string" or name == "" then return end
    level = tonumber(level)
    local g = block_groups[block]
    local old = g and g[name]
    if level == nil or level <= 0 then
        if old == nil then return end
        g[name] = nil
        if members[name] then members[name][block] = nil end
        if next(g) == nil then block_groups[block] = nil end
        fire(block, name, nil)
        return
    end
    if not g then g = {}; block_groups[block] = g end
    if old == level then return end
    g[name] = level
    members[name] = members[name] or {}
    members[name][block] = level
    fire(block, name, level)
end

function G.set(block, map)
    assert(type(block) == "string", "groups.set(block, { name = level })")
    for name in pairs(block_groups[block] or {}) do
        if not (map and map[name]) then set_level(block, name, nil) end
    end
    for name, level in pairs(map or {}) do set_level(block, name, level) end
    apply_group_hardness(block)
end

function G.add(block, map)
    assert(type(block) == "string" and type(map) == "table", "groups.add(block, { name = level })")
    for name, level in pairs(map) do set_level(block, name, level) end
    apply_group_hardness(block)
end

function G.remove(block, what)
    if type(what) == "string" then what = { what } end
    for _, name in ipairs(what or {}) do set_level(block, name, nil) end
end

function G.get(block)
    local out = {}
    for k, v in pairs(block_groups[block] or {}) do out[k] = v end
    return out
end

function G.level(block, name) return (block_groups[block] or {})[name] or 0 end
function G.has(block, name, min) return G.level(block, name) >= (min or 1) end

function G.list(name, min)
    local out = {}
    for block, level in pairs(members[name] or {}) do
        if level >= (min or 1) then out[#out + 1] = block end
    end
    table.sort(out)
    return out
end

function G.names()
    local seen = {}
    for name, m in pairs(members) do if next(m) then seen[name] = true end end
    for name in pairs(meta) do seen[name] = true end
    return sorted_keys(seen)
end

function G.register(name, def)
    assert(type(name) == "string" and name ~= "", "groups.register(name, { title, description })")
    meta[name] = { title = def and def.title or name, description = def and def.description or "" }
end
function G.title(name) return meta[name] and meta[name].title or name end
function G.description(name) return meta[name] and meta[name].description or "" end
function G.register_on_change(fn) listeners[#listeners + 1] = fn end

-- "group:wood" or "group:wood,flammable" (all of them) or a plain block name
function G.matches(item, spec)
    if type(spec) ~= "string" then return false end
    local list = spec:match("^group:(.+)$")
    if not list then return item == spec end
    for name in list:gmatch("[^,]+") do
        if not G.has(item, name) then return false end
    end
    return true
end

function G.expand(spec)
    local list = type(spec) == "string" and spec:match("^group:(.+)$")
    if not list then return { spec } end
    local first = list:match("[^,]+")
    local out = {}
    for _, block in ipairs(G.list(first)) do
        if G.matches(block, spec) then out[#out + 1] = block end
    end
    return out
end

-- Blocks registered with  { groups = { ... } }  and overridden with it
if engine and engine.register_block then
    local raw_register = engine.register_block
    engine.register_block = function(name, ...)
        local result = raw_register(name, ...)
        for i = 1, select("#", ...) do
            local a = select(i, ...)
            if type(a) == "table" and type(a.groups) == "table" then G.set(name, a.groups) end
            if type(a) == "table" and a.harvest_level ~= nil then H.require_level(name, a.tool, a.harvest_level) end
        end
        return result
    end
end
if engine and engine.override_block then
    local raw_override = engine.override_block
    engine.override_block = function(name, props, ...)
        if type(props) == "table" and type(props.groups) == "table" then G.add(name, props.groups) end
        if type(props) == "table" and props.harvest_level ~= nil then H.require_level(name, props.tool, props.harvest_level) end
        return raw_override(name, props, ...)
    end
end

-- ===========================================================================
-- hardness API
-- ===========================================================================
-- A block's own "harvest_level = 2": the tools API's requirement (a tool of its `tool` type, level 2 or more, gets the drops)
function H.require_level(block, kind, level)
    if tools and tools.set_requirement then
        local d = engine.get_block_def and engine.get_block_def(block)
        tools.set_requirement(block, kind or (d and d.tool ~= "" and d.tool) or "pickaxe", level)
    end
end

function H.get(block) return raw_hardness(block) end
function H.is_unbreakable(block) local h = raw_hardness(block); return h ~= nil and h < 0 end

function H.set(block, value)
    assert(type(block) == "string" and type(value) == "number", "hardness.set(block, seconds)  (-1: can't be dug)")
    write_hardness(block, value < 0 and -1 or value)
end

function H.reset(block)
    if original[block] ~= nil then write_hardness(block, original[block]); original[block] = nil end
end

local function targets(what)
    if type(what) == "table" then return what end
    if type(what) == "string" then
        if what:find("^group:") then return G.expand(what) end
        return { what }
    end
    return {}
end

function H.scale(what, factor)
    assert(type(factor) == "number" and factor >= 0, "hardness.scale(block | { blocks } | \"group:name\", factor)")
    for _, block in ipairs(targets(what)) do
        local h = raw_hardness(block)
        if h and h > 0 then write_hardness(block, h * factor) end
    end
end

function H.set_group(name, value, min_level)
    assert(type(name) == "string" and type(value) == "number", "hardness.set_group(group, seconds [, min_level])")
    group_hardness[name] = { value = value < 0 and -1 or value, min = min_level or 1 }
    for _, block in ipairs(G.list(name, min_level or 1)) do write_hardness(block, group_hardness[name].value) end
end
function H.get_group(name) local h = group_hardness[name]; return h and h.value or nil end

function H.time(block, tool)
    if tools and tools.dig_time then
        local t = tools.dig_time(block, tool ~= "" and tool or nil)
        if t then return t end
    end
    return raw_hardness(block)
end

)LUA";

// Call once per Lua state, before ToolsLua's install and before any mod runs
inline void install(sol::state& lua) {
    auto r = lua.safe_script(kGroupsLuaPrelude, sol::script_pass_on_error, "=groups");
    if (!r.valid()) { sol::error e = r; std::cerr << "[Groups] " << e.what() << std::endl; }
}

}  // namespace groupslua
