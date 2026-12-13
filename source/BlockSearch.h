// SPDX-License-Identifier: LGPL-2.1-or-later
// Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
#pragma once
// engine.find_blocks(x1, y1, z1, x2, y2, z2, name [, max]) - the search itself, shared by the game (api/modules/world_query.cpp)
// and the dedicated server (server/ServerMain.cpp), so both answer the same way.
//
// Every block called `name` in the box (at most 32768 blocks; "air" and "*" = anything but air also work), as a list of
// { x=, y=, z= }, at most `max` (default 4096). Only chunks that are loaded count; it is the world of the dimension the code
// runs in. It is the cheap way to ask "which torches are around here?": the scan is C++, not a Lua loop.
#include "World.h"
#include "Block.h"
#include <sol/sol.hpp>
#include <algorithm>
#include <string>

namespace blocksearch {

inline sol::table findInBox(sol::state_view lv, const World* w, int x1, int y1, int z1, int x2, int y2, int z2,
                            const std::string& name, int maxCount) {
    sol::table out = lv.create_table();
    if (!w) return out;
    if (x1 > x2) std::swap(x1, x2);
    if (y1 > y2) std::swap(y1, y2);
    if (z1 > z2) std::swap(z1, z2);
    const long long volume = static_cast<long long>(x2 - x1 + 1) * (y2 - y1 + 1) * (z2 - z1 + 1);
    if (volume > 32768) throw sol::error("engine.find_blocks: at most 32768 blocks in the box");
    const int limit = std::clamp(maxCount, 1, 32768);
    const bool any = name == "*";
    const BlockId want = any ? 0 : BlockRegistry::getInstance().getBlockId(name);
    if (!any && want == 0 && name != "air") return out;
    int n = 0;
    for (int x = x1; x <= x2 && n < limit; ++x)
        for (int y = y1; y <= y2 && n < limit; ++y)
            for (int z = z1; z <= z2 && n < limit; ++z) {
                const BlockId id = w->getBlockAt(glm::ivec3(x, y, z));
                if (any ? id != 0 : id == want) { sol::table c = lv.create_table(); c["x"] = x; c["y"] = y; c["z"] = z; out[++n] = c; }
            }
    return out;
}

} // namespace blocksearch
