// SPDX-License-Identifier: LGPL-2.1-or-later
// Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
#pragma once
// BlockCallbacks.h: Luanti-style per-block callbacks, written right in the block's definition:
//
//   engine.register_block("lamp", 1, 1, 0.5, "lamp.png", nil, {
//       on_construct     = function(pos) end,                                  -- it was placed (any way)
//       after_place_node = function(pos, placer, itemstack) end,               -- a player placed it
//       on_place         = function(itemstack, placer, pointed) return true end,-- replaces the normal placing
//       on_rightclick    = function(pos, node, clicker, itemstack, pointed) return true end,
//       on_punch         = function(pos, node, puncher) end,                   -- left-click (start of digging)
//       can_dig          = function(pos, player) return false end,            -- false: it can't be dug
//       on_dig           = function(pos, node, digger) return true end,        -- true: you handled the drops
//       on_destruct      = function(pos) end,                                  -- about to go
//       after_destruct   = function(pos, oldnode) end,                         -- gone
//       on_blast         = function(pos) end,                                  -- an explosion reached it
//       on_timer         = function(pos, elapsed) return true end,             -- blocks.get_timer(pos):start(secs)
//   })
//
//   pos = {x=, y=, z=}; node = {name=, param2=} (param2 = the block's meta); placer/clicker/digger = the player's name;
//   itemstack = {name=, count=}; pointed = {type="node", under=pos, above=pos}.
//   engine.registered_blocks[name] holds each definition, like Luanti's minetest.registered_nodes.
#include <sol/sol.hpp>
#include <glm/glm.hpp>
#include <iostream>
#include <string>

namespace blockcb {

inline sol::table posTable(sol::state_view lua, const glm::ivec3& p) {
    sol::table t = lua.create_table();
    t["x"] = p.x; t["y"] = p.y; t["z"] = p.z;
    return t;
}
inline sol::table nodeTable(sol::state_view lua, const std::string& name, int meta) {
    sol::table t = lua.create_table();
    t["name"] = name; t["param2"] = meta; t["meta"] = meta;
    return t;
}
inline sol::table itemTable(sol::state_view lua, const std::string& name, int count = 1) {
    sol::table t = lua.create_table();
    t["name"] = name; t["count"] = count;
    return t;
}
inline sol::table pointedTable(sol::state_view lua, const glm::ivec3& under, const glm::ivec3& above) {
    sol::table t = lua.create_table();
    t["type"] = "node";
    t["under"] = posTable(lua, under);
    t["above"] = posTable(lua, above);
    return t;
}

// The callback `cb` of block `name`, or an invalid function
inline sol::protected_function find(sol::state_view lua, const std::string& name, const char* cb) {
    sol::object reg = lua["engine"]["registered_blocks"];
    if (!reg.is<sol::table>()) return sol::protected_function();
    sol::object def = reg.as<sol::table>()[name];
    if (!def.is<sol::table>()) return sol::protected_function();
    sol::object f = def.as<sol::table>()[cb];
    if (f.get_type() != sol::type::function) return sol::protected_function();
    return f.as<sol::protected_function>();
}

// Calls the callback; returns what it returned first (nil if none or it failed)
template <typename... Args>
inline sol::object call(sol::state_view lua, const std::string& name, const char* cb, Args&&... args) {
    sol::protected_function f = find(lua, name, cb);
    if (!f.valid()) return sol::object();
    sol::protected_function_result r = f(std::forward<Args>(args)...);
    if (!r.valid()) {
        sol::error err = r;
        std::cerr << "[Lua] " << name << "." << cb << ": " << err.what() << std::endl;
        return sol::object();
    }
    return r.get<sol::object>(0);
}
inline bool truthy(const sol::object& o) { return o.valid() && o.get_type() == sol::type::boolean && o.as<bool>(); }
inline bool has(sol::state_view lua, const std::string& name, const char* cb) { return find(lua, name, cb).valid(); }

// ---- the events (main.cpp and the server call these) ----
// true = handled (the normal right-click use / placing is skipped)
inline bool onRightClick(sol::state_view lua, const glm::ivec3& pos, const std::string& block, int meta, const std::string& who,
                         const std::string& heldItem, const glm::ivec3& above) {
    if (!has(lua, block, "on_rightclick")) return false;
    return truthy(call(lua, block, "on_rightclick", posTable(lua, pos), nodeTable(lua, block, meta), who,
                       itemTable(lua, heldItem), pointedTable(lua, pos, above)));
}
inline bool onPlace(sol::state_view lua, const std::string& block, const std::string& who, const glm::ivec3& under, const glm::ivec3& above) {
    if (!has(lua, block, "on_place")) return false;
    return truthy(call(lua, block, "on_place", itemTable(lua, block), who, pointedTable(lua, under, above)));
}
inline void onPlaced(sol::state_view lua, const glm::ivec3& pos, const std::string& block, int meta, const std::string& who, bool byPlayer) {
    call(lua, block, "on_construct", posTable(lua, pos));
    if (byPlayer) call(lua, block, "after_place_node", posTable(lua, pos), who, itemTable(lua, block));
    (void)meta;
}
inline void onPunch(sol::state_view lua, const glm::ivec3& pos, const std::string& block, int meta, const std::string& who) {
    call(lua, block, "on_punch", posTable(lua, pos), nodeTable(lua, block, meta), who);
}
inline bool canDig(sol::state_view lua, const glm::ivec3& pos, const std::string& block, const std::string& who) {
    sol::object r = call(lua, block, "can_dig", posTable(lua, pos), who);
    return !(r.valid() && r.get_type() == sol::type::boolean && !r.as<bool>());
}
inline bool onDig(sol::state_view lua, const glm::ivec3& pos, const std::string& block, int meta, const std::string& who) {
    return truthy(call(lua, block, "on_dig", posTable(lua, pos), nodeTable(lua, block, meta), who));
}
inline void onDestruct(sol::state_view lua, const glm::ivec3& pos, const std::string& block) {
    call(lua, block, "on_destruct", posTable(lua, pos));
}
inline void afterDestruct(sol::state_view lua, const glm::ivec3& pos, const std::string& block, int meta) {
    call(lua, block, "after_destruct", posTable(lua, pos), nodeTable(lua, block, meta));
}
// An explosion reached the block: true = the block handled it (it isn't destroyed)
inline bool onBlast(sol::state_view lua, const glm::ivec3& pos, const std::string& block) {
    return truthy(call(lua, block, "on_blast", posTable(lua, pos)));
}

}   // namespace blockcb
