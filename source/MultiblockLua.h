// SPDX-License-Identifier: LGPL-2.1-or-later
// Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
#pragma once
// MultiblockLua.h: engine.register_multiblock & co (Multiblock.h), shared by the game and the dedicated server.
//
//   engine.register_multiblock(name, { parts = { { block = "bed_foot" }, { block = "bed_head", forward = 1 } } })
//       Register the blocks first. The first part is the anchor: where the group is placed, and the
//       cell the others are measured from. A part: block, right / up / forward (cells, default 0),
//       meta_mask / meta_value (which metadata bits tell it from another part using the same block).
//   engine.place_multiblock(name, x, y, z, facing [, extra_meta]) -> true | false, reason
//       Puts every part down at once, or none: all cells must be loaded and free (air, water, plants).
//       facing 0 north (-Z), 1 east (+X), 2 south (+Z), 3 west (-X): the way the placer looks.
//       extra_meta is added to every part's metadata (bits above the facing: a door's hinge...).
//   engine.can_place_multiblock(name, x, y, z, facing) -> true | false, reason
//   engine.multiblock_info(x, y, z) -> nil, or { group, part (1-based), facing, complete,
//       origin = {x,y,z}, parts = { { part, block, x, y, z, present }, ... } }
//   engine.facing_from_yaw(yaw) -> 0..3
//
// Breaking, exploding or replacing one part removes the others (World::multipartChanged).
#include "Multiblock.h"
#include "World.h"
#include "Fluids.h"
#include <sol/sol.hpp>
#include <cmath>
#include <functional>
#include <string>

namespace multiblock {

inline bool cellFree(World& w, const glm::ivec3& p) {
    if (p.y < 0 || p.y >= CHUNK_HEIGHT || !w.isLoaded(p)) return false;
    const BlockId id = w.getBlockAt(p);
    if (id == 0) return true;
    return FluidRegistry::get().forBlock(id) != nullptr || BlockRegistry::getInstance().getBlock(id).pattern == "plantlike";
}

inline bool canPlace(World& w, const Group& g, const glm::ivec3& at, int facing, std::string* why) {
    for (size_t i = 0; i < g.parts.size(); ++i) {
        const glm::ivec3 p = partPos(g, 0, at, static_cast<int>(i), facing);
        if (!cellFree(w, p)) {
            if (why) *why = (p.y < 0 || p.y >= CHUNK_HEIGHT) ? "out of the world" : (w.isLoaded(p) ? "no room" : "not loaded");
            return false;
        }
    }
    return true;
}

// Puts every part down (after canPlace said yes); extra is added to each part's metadata
inline void place(World& w, const Group& g, const glm::ivec3& at, int facing, int extra = 0) {
    for (size_t i = 0; i < g.parts.size(); ++i) {
        const Part& p = g.parts[i];
        w.setBlockWithMetaAt(partPos(g, 0, at, static_cast<int>(i), facing), p.id,
                             static_cast<uint8_t>((facing | p.value | extra) & 0xFF));
    }
}

inline void install(sol::table engine, std::function<World*()> worldOf) {
    engine["register_multiblock"] = [](sol::this_state ts, const std::string& name, sol::table def) {
        sol::state_view lua(ts);
        sol::optional<sol::table> parts = def["parts"];
        if (!parts) luaL_error(ts.L, "register_multiblock(%s): parts = { ... } is missing", name.c_str());
        std::vector<Part> list;
        for (size_t i = 1; i <= parts->size(); ++i) {
            sol::optional<sol::table> t = (*parts)[i];
            if (!t) continue;
            Part p;
            p.block = t->get_or("block", std::string());
            p.right = t->get_or("right", 0);
            p.up = t->get_or("up", 0);
            p.forward = t->get_or("forward", 0);
            p.mask = static_cast<uint8_t>(t->get_or("meta_mask", 0));
            p.value = static_cast<uint8_t>(t->get_or("meta_value", 0));
            list.push_back(std::move(p));
        }
        std::string err;
        if (!Registry::get().define(name, std::move(list), &err, def.get_or("place", true)))
            luaL_error(ts.L, "register_multiblock(%s): %s", name.c_str(), err.c_str());
        (void)lua;
    };

    engine["can_place_multiblock"] = [worldOf](const std::string& name, int x, int y, int z, int facing)
            -> std::tuple<bool, std::string> {
        World* w = worldOf();
        const Group* g = Registry::get().find(name);
        if (!w || !g) return { false, g ? "no world" : "unknown group" };
        std::string why;
        const bool ok = canPlace(*w, *g, glm::ivec3(x, y, z), facing & 3, &why);
        return { ok, why };
    };

    engine["place_multiblock"] = [worldOf](const std::string& name, int x, int y, int z, int facing, sol::optional<int> extra)
            -> std::tuple<bool, std::string> {
        World* w = worldOf();
        const Group* g = Registry::get().find(name);
        if (!w || !g) return { false, g ? "no world" : "unknown group" };
        facing &= 3;
        std::string why;
        if (!canPlace(*w, *g, glm::ivec3(x, y, z), facing, &why)) return { false, why };
        place(*w, *g, glm::ivec3(x, y, z), facing, extra.value_or(0));
        return { true, "" };
    };

    engine["multiblock_info"] = [worldOf](sol::this_state ts, int x, int y, int z) -> sol::object {
        sol::state_view lua(ts);
        World* w = worldOf();
        if (!w) return sol::lua_nil;
        const glm::ivec3 here(x, y, z);
        int gi, pi;
        const uint8_t meta = w->getMetadataAt(here);
        if (!Registry::get().identify(w->getBlockAt(here), meta, gi, pi)) return sol::lua_nil;
        const Group& g = Registry::get().group(gi);
        const int facing = meta & 3;
        sol::table t = lua.create_table();
        t["group"] = g.name;
        t["part"] = pi + 1;
        t["facing"] = facing;
        bool complete = true;
        sol::table list = lua.create_table();
        for (size_t i = 0; i < g.parts.size(); ++i) {
            const glm::ivec3 at = partPos(g, pi, here, static_cast<int>(i), facing);
            const uint8_t m = w->getMetadataAt(at);
            const bool present = w->getBlockAt(at) == g.parts[i].id && (m & 3) == facing && (m & g.parts[i].mask) == g.parts[i].value;
            complete = complete && present;
            sol::table e = lua.create_table();
            e["part"] = static_cast<int>(i) + 1;
            e["block"] = g.parts[i].block;
            e["x"] = at.x; e["y"] = at.y; e["z"] = at.z;
            e["present"] = present;
            list[i + 1] = e;
            if (i == 0) { sol::table o = lua.create_table(); o["x"] = at.x; o["y"] = at.y; o["z"] = at.z; t["origin"] = o; }
        }
        t["parts"] = list;
        t["complete"] = complete;
        return t;
    };

    engine["facing_from_yaw"] = [](double yaw) {
        const double r = yaw * 3.14159265358979323846 / 180.0;
        const double fx = std::cos(r), fz = std::sin(r);
        if (std::fabs(fx) > std::fabs(fz)) return fx > 0 ? 1 : 3;
        return fz > 0 ? 2 : 0;
    };
}

}  // namespace multiblock
